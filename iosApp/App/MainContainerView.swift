import SwiftUI

// MARK: - MAIN CONTAINER VIEW (ĐỒNG BỘ 1:1 THEO MAINACTIVITY.KT TRÊN ANDROID)
public struct MainContainerView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var authViewModel = AuthViewModel()
    @StateObject private var homeViewModel = HomeViewModel(user: User(), companyId: "SGCOOP", idToken: "")
    @StateObject private var supportViewModel = SupportViewModel(user: User(), companyId: "SGCOOP", idToken: "")
    @StateObject private var adminViewModel = AdminViewModel(user: User(), companyId: "SGCOOP", idToken: "")
    @StateObject private var deviceViewModel = DeviceViewModel(user: User(), companyId: "SGCOOP", idToken: "")
    @StateObject private var incomingCallManager = IncomingCallManager.shared
    @State private var currentDestination: DrawerDestination = .home
    @State private var isDrawerOpen: Bool = false
    @State private var selectedTicketForChat: SupportTicket? = nil
    @State private var pendingNavTicketId: String? = nil   // Điều hướng từ notification "Tiếp nhận"

    // Sheets mở từ khắp nơi
    @State private var showAddDeviceSheet: Bool = false
    @State private var showPrintSheet: Bool = false
    @State private var showRatingReportSheet: Bool = false

    // FAB Draggable Position (Cho phép người dùng kéo thả di chuyển nút nổi bất cứ đâu)
    @AppStorage("floating_fab_offset_x") private var fabOffsetX: Double = 0.0
    @AppStorage("floating_fab_offset_y") private var fabOffsetY: Double = 0.0
    @State private var dragTranslation: CGSize = .zero
    @State private var isDragging: Bool = false

    public init() {}

    // Các tab chính hiển thị Bottom Navigation Bar
    private var isMainTab: Bool {
        switch currentDestination {
        case .home, .deviceList, .supportHub, .staffSupport, .attendance:
            return true
        default:
            return false
        }
    }

    public var body: some View {
        GeometryReader { geometry in
            Group {
                if !authViewModel.isAuthenticated {
                    LoginView(viewModel: authViewModel) {
                        currentDestination = .home
                    }
                } else if let user = authViewModel.currentUser {
                    let compId = authViewModel.currentCompanyId
                    let token = authViewModel.currentIdToken

                    if user.status == "PENDING" {
                        VStack(spacing: 16) {
                            Image(systemName: "clock.badge.exclamationmark")
                                .font(.system(size: 60))
                                .foregroundColor(.orange)
                            Text("Tài khoản chưa được kích hoạt")
                                .font(.headline)
                            Text("Vui lòng liên hệ Quản trị viên để được kích hoạt tài khoản.")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal)
                            Button("Đăng xuất") {
                                incomingCallManager.stopListening()
                                authViewModel.logout()
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(.systemBackground))
                    } else if user.mustChangePassword {
                        IosForceChangePasswordView(
                            user: user,
                            idToken: token,
                            onSuccess: { newToken in
                                if !newToken.isEmpty {
                                    authViewModel.currentIdToken = newToken
                                }
                                if var u = authViewModel.currentUser {
                                    u.mustChangePassword = false
                                    authViewModel.currentUser = u
                                }
                            },
                            onLogout: {
                                incomingCallManager.stopListening()
                                authViewModel.logout()
                            }
                        )
                    } else if homeViewModel.isMaintenanceMode && !user.isAdmin {
                        VStack(spacing: 16) {
                            Image(systemName: "wrench.and.screwdriver.fill")
                                .font(.system(size: 56))
                                .foregroundColor(.orange)
                            Text("Hệ Thống Đang Bảo Trì")
                                .font(.title3.bold())
                            Text(homeViewModel.maintenanceMessage)
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 24)
                            Button("Kiểm tra lại") {
                                homeViewModel.loadDashboardData()
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(.systemBackground))
                    } else {
                        ZStack(alignment: .leading) {
                            // MÀN HÌNH CHÍNH THEO DESTINATION + BOTTOM BAR + FAB
                            ZStack(alignment: .bottomTrailing) {
                                VStack(spacing: 0) {
                                    // Nội dung màn hình
                                    destinationView(for: currentDestination, user: user, compId: compId, token: token)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                                // 1. THANH ĐIỀU HƯỚNG DƯỚI (PRO BOTTOM NAVIGATION BAR - TINH GỌN THEO VAI TRÒ)
                                if isMainTab {
                                    proBottomBar(user: homeViewModel.user.email.isEmpty ? user : homeViewModel.user, bottomInset: SafeAreaHelper.bottom(geometry))
                                }
                            }
                            .disabled(isDrawerOpen)
                        }

                        // 3. NỀN MỜ VÀ THANH BÊN DRAWER TRƯỢT TỪ BÊN TRÁI
                        if isDrawerOpen {
                            Color.black.opacity(0.45)
                                .ignoresSafeArea()
                                .onTapGesture {
                                    withAnimation(.easeInOut(duration: 0.25)) {
                                        isDrawerOpen = false
                                    }
                                }
                                .zIndex(20)

                            AppSidebarDrawer(
                                user: homeViewModel.user.email.isEmpty ? user : homeViewModel.user,
                                allowHelpdeskUserManagement: homeViewModel.allowHelpdeskUserManagement,
                                enableDeviceManagement: homeViewModel.enableDeviceManagement,
                                enableAttendance: homeViewModel.enableAttendance,
                                pendingStaffCount: homeViewModel.pendingStaffCount,
                                openTicketsCount: homeViewModel.openTicketsCount,
                                currentDestination: currentDestination,
                                onSelect: { dest in
                                    withAnimation(.easeInOut(duration: 0.25)) {
                                        isDrawerOpen = false
                                        currentDestination = dest
                                    }
                                },
                                onLogout: {
                                    withAnimation {
                                        isDrawerOpen = false
                                        incomingCallManager.stopListening()
                                        authViewModel.logout()
                                    }
                                },
                                onCloseDrawer: {
                                    withAnimation(.easeInOut(duration: 0.25)) {
                                        isDrawerOpen = false
                                    }
                                }
                            )
                            .transition(.move(edge: .leading))
                            .zIndex(30)
                        }

                        // 4. OVERLAY CUỘC GỌI ĐẾN (INCOMING CALL POPUP BANNER TOÀN CỤC)
                        if let incomingCall = incomingCallManager.activeIncomingCall {
                            IncomingCallBannerView(
                                call: incomingCall,
                                onAccept: {
                                    incomingCallManager.acceptCall()
                                },
                                onReject: {
                                    incomingCallManager.rejectCall()
                                }
                            )
                        }
                    }
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 15)
                            .onEnded { value in
                                guard isMainTab else { return }
                                let startX = value.startLocation.x
                                let dx = value.translation.width
                                let dy = value.translation.height
                                
                                if isDrawerOpen {
                                    // Đang mở Drawer: Vuốt ngược sang trái để đóng Drawer
                                    if dx < -40 && abs(dx) > abs(dy) * 1.5 {
                                        withAnimation(.easeInOut(duration: 0.25)) {
                                            isDrawerOpen = false
                                        }
                                    }
                                } else {
                                    // Đang đóng Drawer:
                                    // 1. Chỉ nhận cử chỉ bắt đầu từ mép trái màn hình (startX <= 120pt)
                                    // 2. Phải là vuốt sang PHẢI (dx > 50pt)
                                    // 3. TUYỆT ĐỐI NGĂN CHẶN cuộn dọc: abs(dx) phải lớn hơn 2 lần abs(dy)
                                    if startX <= 120 && dx > 50 && abs(dx) > abs(dy) * 2.0 {
                                        withAnimation(.easeInOut(duration: 0.25)) {
                                            isDrawerOpen = true
                                        }
                                    }
                                }
                            }
                    )
                    .fullScreenCover(isPresented: $incomingCallManager.isCallPresented) {
                        CallView()
                    }
                    .onAppear {
                        SseRealtimeClient.shared.start(idToken: token)
                        incomingCallManager.startListening(user: user, companyId: compId, idToken: token)
                        WebRtcCallManager.shared.companyId = compId
                        WebRtcCallManager.shared.idToken = token

                        homeViewModel.user = user
                        homeViewModel.companyId = compId
                        homeViewModel.idToken = token
                        homeViewModel.loadDashboardData()

                        supportViewModel.user = user
                        supportViewModel.companyId = compId
                        supportViewModel.idToken = token
                        if authViewModel.isAuthenticated {
                            supportViewModel.refreshAllConfigs()
                            supportViewModel.fetchTickets()
                            supportViewModel.startAutoPolling()
                        }

                        adminViewModel.currentUser = user
                        adminViewModel.companyId = compId
                        adminViewModel.idToken = token
                        adminViewModel.fetchAllDataIfNeeded()

                        deviceViewModel.user = user
                        deviceViewModel.companyId = compId.isEmpty || compId == "DEFAULT" ? "SGCOOP" : compId
                        deviceViewModel.idToken = token
                    }
                    .onChange(of: authViewModel.currentUser) { newUser in
                        if let u = newUser {
                            let cid = authViewModel.currentCompanyId
                            let tok = authViewModel.currentIdToken

                            SseRealtimeClient.shared.start(idToken: tok)
                            incomingCallManager.startListening(user: u, companyId: cid, idToken: tok)
                            WebRtcCallManager.shared.companyId = cid
                            WebRtcCallManager.shared.idToken = tok

                            homeViewModel.user = u
                            homeViewModel.companyId = cid
                            homeViewModel.idToken = tok
                            homeViewModel.loadDashboardData()

                            supportViewModel.user = u
                            supportViewModel.companyId = cid
                            supportViewModel.idToken = tok
                            supportViewModel.refreshAllConfigs()
                            supportViewModel.fetchTickets()
                            supportViewModel.startAutoPolling()

                            adminViewModel.currentUser = u
                            adminViewModel.companyId = cid
                            adminViewModel.idToken = tok
                            adminViewModel.fetchAllDataIfNeeded()

                            deviceViewModel.user = u
                            deviceViewModel.companyId = cid.isEmpty || cid == "DEFAULT" ? "SGCOOP" : cid
                            deviceViewModel.idToken = tok
                        } else {
                            SseRealtimeClient.shared.stop()
                            incomingCallManager.stopListening()
                            supportViewModel.stopAutoPolling()
                            BackgroundKeepAliveService.shared.stop()
                        }
                    }
                    .onChange(of: scenePhase) { newPhase in
                        guard authViewModel.isAuthenticated, let user = authViewModel.currentUser else { return }
                        switch newPhase {
                        case .active:
                            // Foreground: Nối lại SSE realtime, cập nhật trạng thái online và nạp lại vé mới nhất
                            SseRealtimeClient.shared.start(idToken: authViewModel.currentIdToken)
                            PresenceHelper.shared.setPresence(
                                companyId: authViewModel.currentCompanyId,
                                email: user.email,
                                isOnline: true,
                                idToken: authViewModel.currentIdToken
                            )
                            supportViewModel.refreshAllConfigs()
                            supportViewModel.fetchTickets()
                            supportViewModel.startAutoPolling(interval: 60.0)
                        case .background:
                            // Background: Dừng hoàn toàn SSE, polling và Keep-Alive âm thanh để tối ưu pin
                            // Việc nhận lệnh khi app đóng/nền được đảm nhiệm 100% bởi Apple Push Notification (APNs/FCM)
                            SseRealtimeClient.shared.stop()
                            supportViewModel.keepPollingInBackground()
                        case .inactive:
                            break
                        @unknown default:
                            break
                        }
                    }
                    // MARK: - XỬ LÝ ĐIỀU HƯỚNG TỪ THÔNG BÁO "TIẾP NHẬN" (ĐỒNG BỘ ANDROID MainActivity.handleNotificationIntent)
                    .onReceive(NotificationCenter.default.publisher(for: Notification.Name("QLTB_NavigateToTicket"))) { note in
                        guard let tid = note.userInfo?["ticketId"] as? String, !tid.isEmpty else { return }
                        // Chuyển về đúng hub Hỗ trợ theo vai trò (KTV/Chuyên viên/HelpDesk/Admin -> .supportHub)
                        let activeUser = homeViewModel.user.email.isEmpty ? user : homeViewModel.user
                        currentDestination = activeUser.isEndUser ? .staffSupport : .supportHub
                        // Tìm ticket trong cache hiện tại
                        if let found = supportViewModel.tickets.first(where: { $0.id == tid }) {
                            selectedTicketForChat = found
                        } else {
                            // Chưa có trong cache → lưu pending, sau khi fetch xong sẽ mở
                            pendingNavTicketId = tid
                            supportViewModel.fetchTickets()
                        }
                    }
                    // Theo dõi danh sách ticket: nếu đang pending điều hướng từ notification thì mở ngay khi có
                    .onChange(of: supportViewModel.tickets) { newTickets in
                        if let tid = pendingNavTicketId,
                           let found = newTickets.first(where: { $0.id == tid }) {
                            pendingNavTicketId = nil
                            selectedTicketForChat = found
                        }
                    }
                    .onChange(of: homeViewModel.enableDeviceManagement) { enabled in
                        if !enabled {
                            switch currentDestination {
                            case .deviceList, .addDevice, .deviceTypes, .printBarcode, .statistics, .lichSu:
                                currentDestination = .home
                            default:
                                break
                            }
                        }
                    }
                    }
                }
            }
        }
        .ignoresSafeArea()
    }

    // MARK: - PRO BOTTOM BAR (TINH GỌN THEO VAI TRÒ CHUẨN ANDROID)
    private func proBottomBar(user: User, bottomInset: CGFloat) -> some View {
        let canShowDeviceTab = homeViewModel.enableDeviceManagement && (!user.isSpecialist || user.hasPermission("ACCESS_DEVICES"))
        let canShowAttendanceTab = homeViewModel.enableAttendance && (!user.isEndUser || user.hasPermission("ACCESS_PERSONNEL"))
        return HStack(spacing: 0) {
            bottomNavItem(
                title: "Trang chủ",
                icon: "house.fill",
                isSelected: currentDestination == .home
            ) {
                currentDestination = .home
            }

            if canShowDeviceTab {
                bottomNavItem(
                    title: user.isStaff ? "Thiết bị ĐV" : "Danh sách TB",
                    icon: "laptopcomputer.and.iphone",
                    isSelected: currentDestination == .deviceList
                ) {
                    currentDestination = .deviceList
                }
            }

            let isSupportSelected = currentDestination == .supportHub || currentDestination == .staffSupport || currentDestination == .adminTicketList
            let ticketBadge: String? = homeViewModel.openTicketsCount > 0 ? (homeViewModel.openTicketsCount > 99 ? "99+" : "\(homeViewModel.openTicketsCount)") : nil
            bottomNavItem(
                title: "Hỗ trợ",
                icon: "headphones",
                badgeText: ticketBadge,
                isSelected: isSupportSelected
            ) {
                currentDestination = .supportHub
            }

            if canShowAttendanceTab {
                bottomNavItem(
                    title: "Chấm công",
                    icon: "clock.fill",
                    isSelected: currentDestination == .attendance
                ) {
                    currentDestination = .attendance
                }
            }
        }
        .padding(.top, 8)
        .padding(.bottom, max(bottomInset, 16))
        .padding(.horizontal, 6)
        .background(Color.appBottomBarBackground)
        .shadow(color: Color.black.opacity(0.15), radius: 8, x: 0, y: -2)
    }

    private func bottomNavItem(
        title: String,
        icon: String,
        badgeText: String? = nil,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: icon)
                        .font(.system(size: 20, weight: isSelected ? .bold : .regular))
                        .foregroundColor(isSelected ? Color.appBottomBarSelected : Color.appBottomBarUnselected)
                        .frame(width: 28, height: 28)

                    if let badge = badgeText {
                        Text(badge)
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Color(hex: "#E11D48"))
                            .clipShape(Capsule())
                            .offset(x: 10, y: -4)
                    }
                }

                Text(title)
                    .font(.system(size: 10.5, weight: isSelected ? .bold : .medium))
                    .foregroundColor(isSelected ? Color.appBottomBarSelected : Color.appBottomBarUnselected)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - FLOATING ACTION BUTTON (DRAGGABLE GREEN SUPPORT FAB WITH BADGE - DI CHUYỂN BẤT CỨ ĐÂU)
    private func floatingSupportButton(geometry: GeometryProxy) -> some View {
        let currentX = CGFloat(fabOffsetX) + dragTranslation.width
        let currentY = CGFloat(fabOffsetY) + dragTranslation.height

        let fabSize: CGFloat = 56
        let margin: CGFloat = 16
        let topSafe = SafeAreaHelper.top(geometry)
        let bottomSafe = SafeAreaHelper.bottom(geometry)

        // Tính toán giới hạn màn hình để nút không bị kéo ra ngoài
        let minX = -(geometry.size.width - fabSize - margin * 2)
        let maxX: CGFloat = 8
        let minY = -(geometry.size.height - (bottomSafe + 64 + fabSize) - topSafe - margin)
        let maxY = CGFloat(bottomSafe + 40)

        return ZStack(alignment: .topTrailing) {
            Circle()
                .fill(Color.appFabGreen)
                .frame(width: fabSize, height: fabSize)
                .shadow(color: Color.appFabGreen.opacity(isDragging ? 0.6 : 0.4), radius: isDragging ? 12 : 8, x: 0, y: isDragging ? 6 : 4)

            Image(systemName: "headphones")
                .font(.system(size: 24, weight: .bold))
                .foregroundColor(.white)
                .frame(width: fabSize, height: fabSize)

            if homeViewModel.openTicketsCount > 0 {
                Text(homeViewModel.openTicketsCount > 99 ? "99+" : "\(homeViewModel.openTicketsCount)")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color(hex: "#E11D48"))
                    .clipShape(Capsule())
                    .offset(x: 4, y: -2)
            }
        }
        .contentShape(Circle())
        .scaleEffect(isDragging ? 1.08 : 1.0)
        .offset(x: currentX, y: currentY)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    isDragging = true
                    dragTranslation = value.translation
                }
                .onEnded { value in
                    let distance = hypot(value.translation.width, value.translation.height)
                    if distance < 7 {
                        // Thao tác Click / Chạm mở Hub hỗ trợ
                        dragTranslation = .zero
                        isDragging = false
                        currentDestination = .supportHub
                    } else {
                        // Thao tác Kéo thả di chuyển nút FAB
                        let finalX = CGFloat(fabOffsetX) + value.translation.width
                        let finalY = CGFloat(fabOffsetY) + value.translation.height
                        dragTranslation = .zero
                        isDragging = false

                        let clampedX = min(max(finalX, minX), maxX)
                        let clampedY = min(max(finalY, minY), maxY)

                        withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
                            fabOffsetX = Double(clampedX)
                            fabOffsetY = Double(clampedY)
                        }
                    }
                }
        )
    }

    // MARK: - ROUTER ĐIỀU HƯỚNG MÀN HÌNH (TOÀN BỘ CHỨC NĂNG 1:1 THEO ANDROID)
    @ViewBuilder
    private func destinationView(for dest: DrawerDestination, user: User, compId: String, token: String) -> some View {
        switch dest {
        case .home:
            HomeScreenView(
                viewModel: homeViewModel,
                onOpenDrawer: {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        isDrawerOpen = true
                    }
                },
                onNavigate: { target in
                    currentDestination = target
                },
                onLogout: {
                    authViewModel.logout()
                }
            )

        case .deviceList:
            if !homeViewModel.enableDeviceManagement {
                AccessRestrictedView(
                    title: "Phân Hệ Thiết Bị Đã Tắt",
                    message: "Tính năng Quản lý Thiết bị & Tài sản đang tạm tắt theo cấu hình doanh nghiệp hoặc hệ thống.",
                    onBack: { currentDestination = .home }
                )
            } else {
                DeviceListView(
                    viewModel: deviceViewModel,
                    onBack: { currentDestination = .home },
                    onNavigateToAdd: { showAddDeviceSheet = true },
                    onNavigateToPrint: { currentDestination = .printBarcode }
                )
                .sheet(isPresented: $showAddDeviceSheet) {
                    AddDeviceView(
                        viewModel: deviceViewModel,
                        onDismiss: {
                            showAddDeviceSheet = false
                            deviceViewModel.fetchDevices(isRefresh: true)
                        },
                        onSuccess: { _ in
                            showAddDeviceSheet = false
                            deviceViewModel.fetchDevices(isRefresh: true)
                        }
                    )
                }
            }

        case .liquidationRequests:
            if !homeViewModel.enableDeviceManagement {
                AccessRestrictedView(
                    title: "Phân Hệ Thiết Bị Đã Tắt",
                    message: "Tính năng Đề nghị thanh lý thiết bị đang tạm tắt theo cấu hình doanh nghiệp.",
                    onBack: { currentDestination = .home }
                )
            } else {
                LiquidationRequestView(
                    deviceViewModel: deviceViewModel,
                    onBack: { currentDestination = .deviceList }
                )
            }

        case .addDevice:
            if !homeViewModel.enableDeviceManagement {
                AccessRestrictedView(
                    title: "Phân Hệ Thiết Bị Đã Tắt",
                    message: "Tính năng Quản lý Thiết bị & Tài sản đang tạm tắt theo cấu hình doanh nghiệp hoặc hệ thống.",
                    onBack: { currentDestination = .home }
                )
            } else {
                AddDeviceView(
                    viewModel: deviceViewModel,
                    onDismiss: { currentDestination = .deviceList },
                    onSuccess: { _ in
                        currentDestination = .deviceList
                        deviceViewModel.fetchDevices(isRefresh: true)
                    }
                )
            }

        case .printBarcode:
            if !homeViewModel.enableDeviceManagement {
                AccessRestrictedView(
                    title: "Phân Hệ Thiết Bị Đã Tắt",
                    message: "Tính năng Quản lý Thiết bị & Tài sản đang tạm tắt theo cấu hình doanh nghiệp hoặc hệ thống.",
                    onBack: { currentDestination = .home }
                )
            } else {
                PrintQrLabelView(
                    viewModel: deviceViewModel,
                    onBack: { currentDestination = .home }
                )
            }

        case .deviceTypes:
            if !homeViewModel.enableDeviceManagement {
                AccessRestrictedView(
                    title: "Phân Hệ Thiết Bị Đã Tắt",
                    message: "Tính năng Quản lý Thiết bị & Tài sản đang tạm tắt theo cấu hình doanh nghiệp hoặc hệ thống.",
                    onBack: { currentDestination = .home }
                )
            } else {
                DeviceTypeManagerView(
                    authViewModel: authViewModel,
                    onBack: { currentDestination = .home }
                )
            }

        case .statistics:
            if !homeViewModel.enableDeviceManagement {
                AccessRestrictedView(
                    title: "Phân Hệ Thiết Bị Đã Tắt",
                    message: "Tính năng Quản lý Thiết bị & Tài sản đang tạm tắt theo cấu hình doanh nghiệp hoặc hệ thống.",
                    onBack: { currentDestination = .home }
                )
            } else {
                AssetStatisticsView(
                    viewModel: homeViewModel,
                    onBack: { currentDestination = .home },
                    onNavigateToPrint: { currentDestination = .printBarcode }
                )
            }

        case .staffSupport:
            StaffSupportView(
                viewModel: supportViewModel,
                authViewModel: authViewModel,
                onBack: { currentDestination = .home }
            )

        case .supportHub:
            SupportHubView(
                viewModel: supportViewModel,
                authViewModel: authViewModel,
                onBack: { currentDestination = .home },
                onSelectTicket: { ticket in
                    selectedTicketForChat = ticket
                },
                onOpenRatingReport: {
                    currentDestination = .supportRating
                }
            )
            .sheet(item: $selectedTicketForChat) { ticket in
                TicketChatDetailView(
                    viewModel: supportViewModel,
                    ticket: ticket,
                    onBack: { selectedTicketForChat = nil }
                )
            }

        case .supportRating:
            if user.isEndUser && !user.hasPermission("ACCESS_REPORTS") {
                AccessRestrictedView(
                    title: "Truy Cập Bị Giới Hạn",
                    message: "Báo cáo đánh giá chất lượng hỗ trợ KTV/chuyên viên chỉ dành riêng cho Cấp Quản lý và Đội ngũ Kỹ thuật.",
                    onBack: { currentDestination = .home }
                )
            } else {
                SupportRatingReportView(
                    viewModel: supportViewModel,
                    onBack: { currentDestination = .supportHub }
                )
            }

        case .specialistTeams:
            SpecialistTeamManagerView(
                viewModel: adminViewModel,
                onBack: { currentDestination = .home }
            )

        case .ktvMonitor:
            if user.isEndUser && !user.hasPermission("ACCESS_PERSONNEL") {
                AccessRestrictedView(
                    title: "Phân Hệ Chấm Công Đã Bị Khóa",
                    message: "Tính năng giám sát KTV chỉ dành cho Cấp Quản lý và Bộ phận điều phối.",
                    onBack: { currentDestination = .home }
                )
            } else {
                OnlineKtvMonitorView(
                    supportVM: supportViewModel,
                    onBack: { currentDestination = .home }
                )
            }

        case .peripherals:
            PeripheralsView(onBack: { currentDestination = .home })

        case .attendanceHistory:
            if user.isEndUser && !user.hasPermission("ACCESS_PERSONNEL") {
                AccessRestrictedView(
                    title: "Phân Hệ Chấm Công Đã Bị Khóa",
                    message: "Phân hệ Chấm công và Lịch trực đã được quản trị viên khóa đối với tài khoản Người dùng.",
                    onBack: { currentDestination = .home }
                )
            } else {
                AttendanceHistoryView(authViewModel: authViewModel, onBack: { currentDestination = .home })
            }

        case .attendance:
            if user.isEndUser && !user.hasPermission("ACCESS_PERSONNEL") {
                AccessRestrictedView(
                    title: "Phân Hệ Chấm Công Đã Bị Khóa",
                    message: "Phân hệ Chấm công và Lịch trực đã được quản trị viên khóa đối với tài khoản Người dùng.",
                    onBack: { currentDestination = .home }
                )
            } else {
                AttendanceCheckInView(
                    user: user,
                    companyId: compId,
                    idToken: token,
                    onBack: { currentDestination = .home },
                    onNavigateToHistory: { currentDestination = .attendanceHistory },
                    onNavigateToReport: { currentDestination = .attendanceReport }
                )
            }

        case .attendanceReport:
            if user.isEndUser && !user.hasPermission("ACCESS_PERSONNEL") {
                AccessRestrictedView(
                    title: "Phân Hệ Chấm Công Đã Bị Khóa",
                    message: "Phân hệ Chấm công và Báo cáo công tác phí đã được quản trị viên khóa đối với tài khoản Người dùng.",
                    onBack: { currentDestination = .home }
                )
            } else {
                AttendanceReportView(
                    authViewModel: authViewModel,
                    onBack: { currentDestination = .home },
                    onNavigateToSettings: { currentDestination = .systemSettings }
                )
            }

        case .employeeKpiReport:
            if user.isEndUser && !user.hasPermission("ACCESS_REPORTS") {
                AccessRestrictedView(
                    title: "Truy Cập Bị Giới Hạn",
                    message: "Báo cáo KPI Tổng hợp 21 chỉ số chỉ dành cho Ban Quản trị, HelpDesk, Quản lý phòng, Kỹ thuật viên và Chuyên viên.",
                    onBack: { currentDestination = .home }
                )
            } else {
                EmployeeKpiReportView(
                    authViewModel: authViewModel,
                    onBack: { currentDestination = .home }
                )
            }

        case .shiftSchedule:
            if user.isEndUser && !user.hasPermission("ACCESS_PERSONNEL") {
                AccessRestrictedView(
                    title: "Lịch Trực Phân Ca Đã Bị Khóa",
                    message: "Lịch trực phân ca chỉ dành cho Kỹ thuật viên và Cấp quản lý.",
                    onBack: { currentDestination = .home }
                )
            } else {
                ShiftScheduleView(
                    viewModel: ShiftViewModel(user: user, companyId: compId, idToken: token),
                    onBack: { currentDestination = .home }
                )
            }

        case .userManagement:
            if user.isEndUser || (!user.isAdmin && !user.isManager && !user.isHelpDesk) {
                AccessRestrictedView(
                    title: "Truy Cập Bị Giới Hạn",
                    message: "Quản lý người dùng chỉ dành cho Quản trị viên, Trưởng phòng và Helpdesk.",
                    onBack: { currentDestination = .home }
                )
            } else {
                UserManagementView(
                    viewModel: adminViewModel,
                    onBack: { currentDestination = .home }
                )
            }

        case .departmentManagement:
            DepartmentManagerView(
                viewModel: adminViewModel,
                onBack: { currentDestination = .home }
            )

        case .unitManagement:
            UnitManagerView(
                viewModel: adminViewModel,
                onBack: { currentDestination = .home }
            )

        case .regionManagement:
            RegionManagerView(
                viewModel: adminViewModel,
                onBack: { currentDestination = .home }
            )

        case .systemSettings:
            if user.isSystemAdmin {
                SystemSettingsView(
                    viewModel: adminViewModel,
                    onBack: { currentDestination = .home }
                )
            } else {
                AccessRestrictedView(
                    title: "Cấu hình hệ thống",
                    message: "Cấu hình hệ thống cốt lõi chỉ dành cho Quản trị viên hệ thống gốc (Admin).",
                    onBack: { currentDestination = .home }
                )
            }

        case .appInfo:
            InfoView(
                authViewModel: authViewModel,
                onBack: { currentDestination = .home },
                onLogout: { authViewModel.logout() }
            )

        case .paywallLicense:
            PaywallLicenseView(companyId: compId, token: token, onBack: { currentDestination = .home })

        case .adminTicketList:
            let adminSupportVM = SupportViewModel(user: user, companyId: compId, idToken: token)
            AdminTicketListView(
                viewModel: adminSupportVM,
                onBack: { currentDestination = .home },
                onTicketClick: { ticketId, subject in
                    if let t = adminSupportVM.tickets.first(where: { $0.id == ticketId }) {
                        selectedTicketForChat = t
                    }
                },
                onOpenRatingReport: {
                    currentDestination = .supportRating
                }
            )
            .sheet(item: $selectedTicketForChat) { ticket in
                TicketChatDetailView(
                    viewModel: adminSupportVM,
                    ticket: ticket,
                    onBack: { selectedTicketForChat = nil }
                )
            }

        case .help:
            HelpView(authViewModel: authViewModel, onBack: { currentDestination = .home })

        case .lichSu:
            if !homeViewModel.enableDeviceManagement {
                AccessRestrictedView(
                    title: "Phân Hệ Thiết Bị Đã Tắt",
                    message: "Tính năng Quản lý Thiết bị & Tài sản đang tạm tắt theo cấu hình doanh nghiệp hoặc hệ thống.",
                    onBack: { currentDestination = .home }
                )
            } else {
                LichSuView(authViewModel: authViewModel, thietBiId: "", onBack: { currentDestination = .home })
            }

        case .superAdmin:
            SuperAdminPortalView(authViewModel: authViewModel, onBack: { currentDestination = .home })
        }
    }
}

// MARK: - ACCESS RESTRICTED VIEW
private struct AccessRestrictedView: View {
    let title: String
    let message: String
    let onBack: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.fill")
                .font(.system(size: 56))
                .foregroundColor(Color(hex: "#EF4444"))
            Text(title)
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(Color.appTextPrimary)
            Text(message)
                .font(.system(size: 14))
                .foregroundColor(Color.appTextSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button(action: onBack) {
                Text("Quay Về Trang Chủ")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(Color(hex: "#002A8F"))
                    .cornerRadius(12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.appBackground)
    }
}

// MARK: - FORCE FIRST-LOGIN PASSWORD CHANGE VIEW (BẮT BUỘC ĐỔI MẬT KHẨU LẦN ĐẦU)
private struct IosForceChangePasswordView: View {
    let user: User
    let idToken: String
    let onSuccess: (String) -> Void
    let onLogout: () -> Void

    @State private var newPassword: String = ""
    @State private var confirmPassword: String = ""
    @State private var isSubmitting: Bool = false
    @State private var errorMsg: String? = nil

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Image(systemName: "key.fill")
                    .font(.system(size: 52))
                    .foregroundColor(Color(hex: "#002A8F"))
                    .padding(.top, 28)

                Text("Yêu Cầu Đổi Mật Khẩu Lần Đầu")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(Color.appTextPrimary)
                    .multilineTextAlignment(.center)

                Text("Tài khoản \(user.email) đang dùng mật khẩu mặc định ban đầu. Vui lòng đặt mật khẩu mới (tối thiểu 6 ký tự, khác Coop@MaNV / Mã nhân viên) để tiếp tục sử dụng và chấm công GPS.")
                    .font(.system(size: 13))
                    .foregroundColor(Color.appTextSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)

                if let err = errorMsg, !err.isEmpty {
                    Text("⛔ \(err)")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.red)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.red.opacity(0.08))
                        .cornerRadius(10)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Mật khẩu mới *").font(.system(size: 12, weight: .semibold))
                    SecureField("Tối thiểu 6 ký tự", text: $newPassword)
                        .textFieldStyle(.roundedBorder)
                        .autocapitalization(.none)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Xác nhận mật khẩu mới *").font(.system(size: 12, weight: .semibold))
                    SecureField("Nhập lại mật khẩu mới", text: $confirmPassword)
                        .textFieldStyle(.roundedBorder)
                        .autocapitalization(.none)
                }

                Button(action: submit) {
                    HStack {
                        if isSubmitting { ProgressView().tint(.white) }
                        Text(isSubmitting ? "Đang cập nhật..." : "Đổi mật khẩu & Vào hệ thống")
                            .font(.system(size: 15, weight: .bold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(Color(hex: "#002A8F"))
                    .foregroundColor(.white)
                    .cornerRadius(12)
                }
                .disabled(isSubmitting || newPassword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button("Đăng xuất", role: .destructive, action: onLogout)
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.top, 4)
            }
            .padding(24)
        }
        .background(Color(.systemBackground))
    }

    private func submit() {
        let cleanNew = newPassword.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanConfirm = confirmPassword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanNew.count >= 6 else {
            errorMsg = "Mật khẩu mới phải có ít nhất 6 ký tự!"
            return
        }
        guard cleanNew == cleanConfirm else {
            errorMsg = "Xác nhận mật khẩu mới không khớp!"
            return
        }
        let mnv = user.maNhanVien.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let upperNew = cleanNew.uppercased()
        if upperNew == "123456" || upperNew == "PASS@123" || (!mnv.isEmpty && (upperNew == mnv || upperNew == "COOP@\(mnv)")) {
            errorMsg = "Mật khẩu mới không được trùng mật khẩu mặc định ban đầu (Coop@MaNV / MNV / 123456)!"
            return
        }

        isSubmitting = true
        errorMsg = nil
        Task {
            guard let url = URL(string: ServerConfig.authUpdateUrl) else {
                await MainActor.run { isSubmitting = false; errorMsg = "Cấu hình máy chủ không hợp lệ." }
                return
            }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if !idToken.isEmpty {
                req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            }
            let body: [String: Any] = ["idToken": idToken, "password": cleanNew, "returnSecureToken": true]
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)

            if let (data, http) = await DatabaseHelper.executeSafeRequest(req) {
                if (200...299).contains(http.statusCode) {
                    var nextToken = idToken
                    if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let t = json["idToken"] as? String, !t.isEmpty {
                        nextToken = t
                    }
                    await MainActor.run {
                        isSubmitting = false
                        onSuccess(nextToken)
                    }
                } else {
                    var msg = "Đổi mật khẩu thất bại (HTTP \(http.statusCode))."
                    if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let err = json["error"] as? [String: Any],
                       let m = err["message"] as? String, !m.isEmpty {
                        msg = m
                    }
                    await MainActor.run { isSubmitting = false; errorMsg = msg }
                }
            } else {
                await MainActor.run { isSubmitting = false; errorMsg = "Không thể kết nối máy chủ." }
            }
        }
    }
}

