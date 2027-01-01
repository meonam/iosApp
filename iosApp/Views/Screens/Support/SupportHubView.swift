import SwiftUI

// MARK: - ENUM SHEET QUẢN LÝ TẬP TRUNG (TRÁNH XUNG ĐỘT SHEET TRÊN IOS)
enum SupportHubActiveSheet: Identifiable {
    case createTicket
    case chatbot
    case ktvMonitor
    case liveTracking(SupportTicket)

    var id: String {
        switch self {
        case .createTicket: return "createTicket"
        case .chatbot: return "chatbot"
        case .ktvMonitor: return "ktvMonitor"
        case .liveTracking(let t): return "liveTracking_\(t.id)"
        }
    }
}

// MARK: - MÀN HÌNH DANH SÁCH PHIẾU HỖ TRỢ TRỰC TUYẾN & XỬ LÝ SỰ CỐ (ĐỒNG BỘ 1:1 VỚI DESKTOP SUPPORT TICKET LIST)
public struct SupportHubView: View {
    @ObservedObject var viewModel: SupportViewModel
    var authViewModel: AuthViewModel?
    var onBack: () -> Void
    var onSelectTicket: (SupportTicket) -> Void
    var onOpenRatingReport: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    // Chỉ dùng timer dự phòng 30s khi SSE tạm ngắt (khi SSE ổn định server đẩy realtime <0.3s, tránh tải 1.500 phiếu mỗi 6s gây lag)
    private let autoRefreshTimer = Timer.publish(every: 30.0, on: .main, in: .common).autoconnect()

    // Dialog & Sheet States
    @State private var activeSheet: SupportHubActiveSheet? = nil
    @State private var draftFromChatbot: ChatbotDraft? = nil
    @State private var manuallyExpandedGroups: Set<String> = []
    @State private var manuallyCollapsedGroups: Set<String> = []
    @State private var ticketToDelete: SupportTicket? = nil
    @State private var showDeleteSingleConfirm: Bool = false
    @State private var returnedPulse: Bool = false

    public init(
        viewModel: SupportViewModel,
        authViewModel: AuthViewModel? = nil,
        onBack: @escaping () -> Void,
        onSelectTicket: @escaping (SupportTicket) -> Void,
        onOpenRatingReport: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.authViewModel = authViewModel
        self.onBack = onBack
        self.onSelectTicket = onSelectTicket
        self.onOpenRatingReport = onOpenRatingReport
    }

    // MARK: - DATE GROUPING HELPER (reuses cached DateFormatter for fast scroll)
    private static let cachedDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "dd/MM/yyyy"
        return df
    }()

    private func dateGroupKey(for timestamp: Int64) -> String {
        guard timestamp > 0 else { return "Khác" }
        let date = Date(timeIntervalSince1970: TimeInterval(timestamp) / 1000.0)
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return "Hôm nay"
        } else if calendar.isDateInYesterday(date) {
            return "Hôm qua"
        } else {
            return Self.cachedDateFormatter.string(from: date)
        }
    }

    private var groupedTickets: [(key: String, tickets: [SupportTicket])] {
        let filtered = viewModel.filteredTickets
        var groups: [String: [SupportTicket]] = [:]
        var keyOrder: [String] = []
        for t in filtered {
            let k = dateGroupKey(for: t.effectiveSortTime)
            if groups[k] == nil { keyOrder.append(k) }
            groups[k, default: []].append(t)
        }
        return keyOrder.map { key in (key, groups[key] ?? []) }
    }

    private func isGroupCollapsed(key: String, openCountInGroup: Int) -> Bool {
        if manuallyExpandedGroups.contains(key) { return false }
        if manuallyCollapsedGroups.contains(key) { return true }
        // Tự động thu gọn nếu không có ticket đang mở và không phải hôm nay (chuẩn Desktop/Android)
        return openCountInGroup == 0 && key != "Hôm nay"
    }

    private func toggleGroupCollapse(key: String, openCountInGroup: Int) {
        let currentlyCollapsed = isGroupCollapsed(key: key, openCountInGroup: openCountInGroup)
        if currentlyCollapsed {
            manuallyExpandedGroups.insert(key)
            manuallyCollapsedGroups.remove(key)
        } else {
            manuallyCollapsedGroups.insert(key)
            manuallyExpandedGroups.remove(key)
        }
    }

    public var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.appBackground
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                VStack(spacing: 0) {
                    topBarView(safeAreaTop: SafeAreaHelper.top(geometry))
                    desktopHeaderAndFilterBar
                    ticketListView
                }
            }
            .ignoresSafeArea(edges: .top)
        }
        .onAppear {
            if let pending = ChatbotPendingDraftStore.shared.draft {
                ChatbotPendingDraftStore.shared.draft = nil
                if authViewModel != nil && viewModel.user.canCreateTicket {
                    draftFromChatbot = pending
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        activeSheet = .createTicket
                    }
                }
            }
            if let u = authViewModel?.currentUser {
                viewModel.user = u
            }
            if let c = authViewModel?.currentCompanyId, !c.isEmpty {
                viewModel.companyId = c.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            }
            if let t = authViewModel?.currentIdToken, !t.isEmpty {
                viewModel.idToken = t
            }
            if viewModel.tickets.isEmpty {
                viewModel.fetchTickets()
            } else {
                viewModel.fetchTicketsSilently()
            }
        }
        .refreshable {
            if viewModel.tickets.isEmpty {
                viewModel.fetchTickets()
            } else {
                viewModel.fetchTicketsSilently()
            }
        }
        .onReceive(autoRefreshTimer) { _ in
            if scenePhase == .active && !SseRealtimeClient.shared.isConnected {
                viewModel.fetchTicketsSilently()
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .createTicket:
                if let authVM = authViewModel {
                    CreateTicketSheetView(
                        supportVM: viewModel,
                        authViewModel: authVM,
                        initialSubject: draftFromChatbot?.subject ?? "",
                        initialMessage: draftFromChatbot?.message ?? "",
                        initialCategory: draftFromChatbot?.category ?? "OTHER",
                        initialPriority: draftFromChatbot?.priority ?? "NORMAL",
                        onSuccess: {
                            activeSheet = nil
                            draftFromChatbot = nil
                            viewModel.fetchTickets()
                        },
                        onCancel: {
                            activeSheet = nil
                            draftFromChatbot = nil
                        }
                    )
                }
            case .chatbot:
                ChatbotSheetView(
                    isGuest: false,
                    onDismiss: { activeSheet = nil },
                    onCreateTicket: { draft in
                        activeSheet = nil
                        guard authViewModel != nil && viewModel.user.canCreateTicket else { return }
                        draftFromChatbot = draft
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            activeSheet = .createTicket
                        }
                    },
                    onOpenTicket: { tid in
                        activeSheet = nil
                        if let found = viewModel.tickets.first(where: { $0.id == tid || $0.ticketCode == tid }) {
                            onSelectTicket(found)
                        }
                    }
                )
            case .ktvMonitor:
                OnlineKtvMonitorView(supportVM: viewModel, onBack: {
                    activeSheet = nil
                })
            case .liveTracking(let t):
                LiveTrackingMapView(
                    ticket: t,
                    viewModel: viewModel,
                    onDismiss: {
                        activeSheet = nil
                    },
                    onSelfResolved: {
                        activeSheet = nil
                        viewModel.fetchTickets()
                    },
                    onTechResolve: {
                        activeSheet = nil
                        viewModel.fetchTickets()
                    }
                )
            }
        }
        // Alert xóa 1 ticket (Admin database permanent delete)
        .alert("Xác nhận xóa vĩnh viễn yêu cầu?", isPresented: $showDeleteSingleConfirm) {
            Button("Hủy", role: .cancel) { ticketToDelete = nil }
            Button("Xóa vĩnh viễn", role: .destructive) {
                if let t = ticketToDelete {
                    viewModel.deleteTicketPermanently(id: t.id)
                    ticketToDelete = nil
                }
            }
        } message: {
            Text("Hành động này sẽ xóa vĩnh viễn yêu cầu '\(ticketToDelete?.subject ?? "")' khỏi hệ thống Database. Bạn có chắc chắn không?")
        }
    }

    private var emptyStateText: String {
        if viewModel.scopedTickets.isEmpty {
            return viewModel.user.canCreateTicket ? "Bạn chưa gửi yêu cầu hỗ trợ nào" : "Bạn chưa có yêu cầu hỗ trợ nào"
        }
        switch viewModel.filterTab {
        case "OPEN": return "Không có sự cố nào đang chờ xử lý"
        case "CLOSED": return "Chưa có sự cố nào được đóng"
        default: return "Không tìm thấy yêu cầu hỗ trợ phù hợp"
        }
    }

    // MARK: - DESKTOP HEADER & FILTER BAR (ĐỒNG BỘ 1:1 ANDROID IMAGE 3 & DESKTOP)
    @ViewBuilder
    private var desktopHeaderAndFilterBar: some View {
        VStack(spacing: 8) {
            // Hàng 0: Bộ chọn Tháng (Mặc định Tháng hiện tại + giữ phiếu tồn chưa đóng)
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    Button(action: { viewModel.shiftSelectedMonth(by: -1) }) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(Color.appSecondaryDarkBlue)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                    }
                    Text("📅 \(viewModel.selectedMonthLabel)")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Color.appSecondaryDarkBlue)
                    let canNext = viewModel.selectedMonthKey != "ALL" && viewModel.selectedMonthKey < viewModel.currentVnMonthKey
                    Button(action: { if canNext { viewModel.shiftSelectedMonth(by: 1) } }) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(canNext ? Color.appSecondaryDarkBlue : Color.gray.opacity(0.35))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                    }
                    .disabled(!canNext)
                }
                Spacer()
                if viewModel.selectedMonthKey != viewModel.currentVnMonthKey {
                    Button(action: { viewModel.selectedMonthKey = viewModel.currentVnMonthKey }) {
                        Text("Tháng này")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(Color(hex: "#0284C7"))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color(hex: "#E0F2FE"))
                            .cornerRadius(6)
                    }
                }
                Button(action: {
                    viewModel.selectedMonthKey = viewModel.selectedMonthKey == "ALL" ? viewModel.currentVnMonthKey : "ALL"
                }) {
                    Text(viewModel.selectedMonthKey == "ALL" ? "Tất cả ✓" : "Tất cả")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(viewModel.selectedMonthKey == "ALL" ? .white : Color.appTextSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(viewModel.selectedMonthKey == "ALL" ? Color.appSecondaryDarkBlue : Color.appSurfaceVariant)
                        .cornerRadius(6)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.appSurface)
            .cornerRadius(9)
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.appCardBorder, lineWidth: 1))
            .padding(.horizontal, 12)
            .padding(.top, 6)

            // Hàng 1: 3 Tabs Trạng thái
            statusTabsRow

            // Hàng 2: Omni-Channel Filter Chips (Tất cả, App, Email, Phòng ban - bỏ Zalo)
            omniChannelChipsRow

            // Hàng 2b: Bộ lọc nâng cao SLA / Ưu tiên / Cụm cho Admin, HelpDesk & Trưởng cụm
            if viewModel.user.isAdmin || viewModel.user.isSuperAdmin || viewModel.user.isHelpDesk || viewModel.user.isClusterLeader {
                advancedFilterChipsRow
            }

            // Hàng 3: Ô tìm kiếm
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(Color.appTextSecondary)
                TextField("Tìm mã phiếu, tiêu đề, người gửi, đơn vị...", text: $viewModel.searchQuery)
                    .font(.system(size: 13))
                    .foregroundColor(Color.appTextPrimary)
                if !viewModel.searchQuery.isEmpty {
                    Button(action: { viewModel.searchQuery = "" }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(Color.appTextSecondary)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.appSurfaceVariant)
            .cornerRadius(8)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.appCardBorder, lineWidth: 1))
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
        }
        .background(Color.appSurface)
        .shadow(color: Color.black.opacity(0.04), radius: 3, x: 0, y: 2)
    }

    // MARK: - 4 STATUS TABS (ĐỒNG BỘ 1:1 ANDROID IMAGE 3)
    // MARK: - 3 STATUS TABS
    private var statusTabsRow: some View {
        HStack(spacing: 4) {
            statusTabButton(title: "Tất cả", count: viewModel.allCount, tag: "ALL")
            statusTabButton(title: "Đang mở", count: viewModel.openCount, tag: "OPEN")
            statusTabButton(title: "Đã đóng", count: viewModel.closedCount, tag: "CLOSED")
        }
        .padding(3)
        .background(Color.appSurfaceVariant)
        .cornerRadius(10)
        .padding(.horizontal, 12)
    }

    private func statusTabButton(title: String, count: Int, tag: String) -> some View {
        let isSelected = viewModel.filterTab == tag
        let activeBg: Color = {
            switch tag {
            case "OPEN": return Color(hex: "#DCFCE7")
            case "CLOSED": return Color.appSurface
            default: return Color.appSurface
            }
        }()
        let activeFg: Color = {
            switch tag {
            case "OPEN": return Color(hex: "#16A34A")
            case "CLOSED": return Color.appTextPrimary
            default: return Color.appSecondaryDarkBlue
            }
        }()

        return Button(action: {
            withAnimation(.easeInOut(duration: 0.15)) {
                viewModel.filterTab = tag
            }
        }) {
            HStack(spacing: 3) {
                Text(title)
                    .font(.system(size: 12, weight: isSelected ? .bold : .medium))
                Text("(\(count))")
                    .font(.system(size: 11, weight: isSelected ? .bold : .regular))
            }
            .foregroundColor(isSelected ? activeFg : Color.appTextSecondary)
            .frame(maxWidth: .infinity)
            .frame(height: 34)
            .background(isSelected ? activeBg : Color.clear)
            .cornerRadius(7)
            .shadow(color: isSelected ? Color.black.opacity(0.06) : Color.clear, radius: 1, y: 1)
        }
    }

    // MARK: - ADVANCED SLA / PRIORITY / CLUSTER CHIPS
    @ViewBuilder
    private var advancedFilterChipsRow: some View {
        let isHelpDeskOrAdmin = viewModel.user.isAdmin || viewModel.user.isSuperAdmin || viewModel.user.isHelpDesk
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Button(action: {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        viewModel.filterSlaBreached.toggle()
                    }
                }) {
                    Text("⏰ Trễ SLA")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(viewModel.filterSlaBreached ? .white : Color(hex: "#DC2626"))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(viewModel.filterSlaBreached ? Color(hex: "#DC2626") : Color(hex: "#FEF2F2"))
                        .cornerRadius(16)
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(hex: "#FCA5A5"), lineWidth: 1))
                }

                ForEach([("URGENT", "🔥 Khẩn", "#BE123C"), ("HIGH", "🟠 Cao", "#D97706"), ("NORMAL", "🔵 TB", "#2563EB"), ("LOW", "⚪ Thấp", "#475569")], id: \.0) { code, label, hexColor in
                    let sel = viewModel.filterPriority == code
                    Button(action: {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            viewModel.filterPriority = sel ? "ALL" : code
                        }
                    }) {
                        Text(label)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(sel ? .white : Color(hex: hexColor))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(sel ? Color(hex: hexColor) : Color.appSurfaceVariant)
                            .cornerRadius(16)
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(hex: hexColor).opacity(0.35), lineWidth: 1))
                    }
                }

                if isHelpDeskOrAdmin {
                    ForEach(["HCM1", "HCM2", "HCM3", "HO", "L2"], id: \.self) { cl in
                        let sel = viewModel.filterCluster == cl
                        Button(action: {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                viewModel.filterCluster = sel ? "ALL" : cl
                            }
                        }) {
                            Text(cl)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(sel ? .white : Color(hex: "#003087"))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(sel ? Color(hex: "#003087") : Color(hex: "#EFF6FF"))
                                .cornerRadius(16)
                                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(hex: "#93C5FD"), lineWidth: 1))
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 3)
        }
    }

    // MARK: - OMNI-CHANNEL FILTER CHIPS (Ẩn các kênh = 0 đối với vai trò không phải Admin/HelpDesk)
    @ViewBuilder
    private var omniChannelChipsRow: some View {
        let isHelpDeskOrAdmin = viewModel.user.isAdmin || viewModel.user.isSuperAdmin || viewModel.user.isHelpDesk
        let nonZeroCount = (viewModel.appCount > 0 ? 1 : 0) + (viewModel.emailCount > 0 ? 1 : 0) + (viewModel.zaloCount > 0 ? 1 : 0)
        if isHelpDeskOrAdmin || nonZeroCount > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    // Tất cả (đồng bộ theo tab Trạng thái đang chọn)
                    channelChip(
                        title: "Tất cả (\(viewModel.statusScopedCount))",
                        icon: nil,
                        tag: "ALL",
                        activeBg: Color(hex: "#0B2545"),
                        activeFg: .white,
                        inactiveBg: Color(hex: "#F1F5F9"),
                        inactiveFg: Color(hex: "#475569")
                    )

                    // App
                    if isHelpDeskOrAdmin || viewModel.appCount > 0 || viewModel.filterSource == "APP" {
                        channelChip(
                            title: "App (\(viewModel.appCount))",
                            icon: "iphone",
                            tag: "APP",
                            activeBg: Color(hex: "#0F766E"),
                            activeFg: .white,
                            inactiveBg: Color(hex: "#F0FDFA"),
                            inactiveFg: Color(hex: "#0F766E"),
                            borderColor: Color(hex: "#99F6E4")
                        )
                    }

                    // Email
                    if isHelpDeskOrAdmin || viewModel.emailCount > 0 || viewModel.filterSource == "EMAIL" {
                        channelChip(
                            title: "Email (\(viewModel.emailCount))",
                            icon: "envelope.fill",
                            tag: "EMAIL",
                            activeBg: Color(hex: "#EA4335"),
                            activeFg: .white,
                            inactiveBg: Color(hex: "#FFF1F2"),
                            inactiveFg: Color(hex: "#EA4335"),
                            borderColor: Color(hex: "#FECDD3")
                        )
                    }

                    // Zalo (nếu có dữ liệu)
                    if viewModel.zaloCount > 0 {
                        channelChip(
                            title: "Zalo (\(viewModel.zaloCount))",
                            icon: "message.fill",
                            tag: "ZALO",
                            activeBg: Color(hex: "#0068FF"),
                            activeFg: .white,
                            inactiveBg: Color(hex: "#EFF6FF"),
                            inactiveFg: Color(hex: "#0068FF"),
                            borderColor: Color(hex: "#BFDBFE")
                        )
                    }

                    // Phiếu đang Tạm ngưng SLA
                    if viewModel.slaPausedCount > 0 || viewModel.filterSource == "SLA_PAUSED" {
                        let isPausedSelected = viewModel.filterSource == "SLA_PAUSED"
                        Button(action: {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                viewModel.filterSource = isPausedSelected ? "ALL" : "SLA_PAUSED"
                            }
                        }) {
                            Text("⏸️ Tạm ngưng (\(viewModel.slaPausedCount))")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundColor(isPausedSelected ? .white : Color(hex: "#5B21B6"))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(isPausedSelected ? Color(hex: "#5B21B6") : Color(hex: "#EDE9FE"))
                                .cornerRadius(16)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16)
                                        .stroke(Color(hex: "#C4B5FD"), lineWidth: 1)
                                )
                        }
                    }

                    // Phiếu bị L2 / Trưởng cụm trả về HelpDesk (nhấp nháy nhắc HelpDesk khi còn phiếu trả về)
                    if isHelpDeskOrAdmin && (viewModel.returnedCount > 0 || viewModel.filterSource == "RETURNED") {
                        let isRetSelected = viewModel.filterSource == "RETURNED"
                        let hasPendingReturned = viewModel.returnedCount > 0
                        Button(action: {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                viewModel.filterSource = isRetSelected ? "ALL" : "RETURNED"
                            }
                        }) {
                            HStack(spacing: 5) {
                                if hasPendingReturned {
                                    Circle()
                                        .fill(isRetSelected ? Color(hex: "#FCD34D") : Color(hex: "#7C3AED"))
                                        .frame(width: 6.5, height: 6.5)
                                        .opacity(returnedPulse ? 0.35 : 1.0)
                                }
                                Text("↩️ Trả về (\(viewModel.returnedCount))")
                                    .font(.system(size: 11.5, weight: .bold))
                            }
                            .foregroundColor(isRetSelected ? .white : Color(hex: "#6D28D9"))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(isRetSelected ? Color(hex: "#6D28D9") : Color(hex: "#F5F3FF"))
                            .cornerRadius(16)
                            .overlay(
                                RoundedRectangle(cornerRadius: 16)
                                    .stroke(Color(hex: "#7C3AED").opacity(hasPendingReturned && returnedPulse ? 0.35 : 0.9), lineWidth: 1.2)
                                    .animation(
                                        returnedPulse ? .easeInOut(duration: 0.75).repeatForever(autoreverses: true) : nil,
                                        value: returnedPulse
                                    )
                            )
                        }
                        .onAppear {
                            returnedPulse = (scenePhase == .active && hasPendingReturned)
                        }
                        .onDisappear {
                            returnedPulse = false
                        }
                        .onChange(of: viewModel.returnedCount) { newVal in
                            returnedPulse = (scenePhase == .active && newVal > 0)
                        }
                        .onChange(of: scenePhase) { phase in
                            returnedPulse = (phase == .active && viewModel.returnedCount > 0)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 2)
            }
        }
    }

    private func channelChip(
        title: String,
        icon: String?,
        tag: String,
        activeBg: Color,
        activeFg: Color,
        inactiveBg: Color,
        inactiveFg: Color,
        borderColor: Color? = nil
    ) -> some View {
        let isSelected = viewModel.filterSource == tag
        return Button(action: {
            withAnimation(.easeInOut(duration: 0.15)) {
                if tag == "RETURNED" && viewModel.filterSource == "RETURNED" {
                    viewModel.filterSource = "ALL"
                } else {
                    viewModel.filterSource = tag
                }
            }
        }) {
            HStack(spacing: 4) {
                if let icon = icon {
                    Image(systemName: icon)
                        .font(.system(size: 11))
                }
                Text(title)
                    .font(.system(size: 11.5, weight: isSelected ? .bold : .semibold))
            }
            .foregroundColor(isSelected ? activeFg : inactiveFg)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(isSelected ? activeBg : inactiveBg)
            .cornerRadius(16)
            .overlay(
                Group {
                    if let border = borderColor, !isSelected {
                        RoundedRectangle(cornerRadius: 16).stroke(border, lineWidth: 1)
                    }
                }
            )
        }
    }

    // MARK: - GROUP HEADER (ĐỒNG BỘ 1:1 ANDROID IMAGE 3: v 📅 Hôm nay (30) [ 30 đang mở ])
    private func groupHeader(title: String, totalCount: Int, openCount: Int, isCollapsed: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(openCount > 0 ? Color(hex: "#D97706") : Color.appTextMuted)
                .frame(width: 14)

            Text("📅")
                .font(.system(size: 12))

            Text("\(title) (\(totalCount))")
                .font(.system(size: 12.5, weight: .bold))
                .foregroundColor(openCount > 0 ? Color.appTextPrimary : Color.appTextSecondary)

            if openCount > 0 {
                Text("\(openCount) đang mở")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundColor(Color(hex: "#B45309"))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color(hex: "#FEF3C7"))
                    .cornerRadius(6)
            } else {
                Text("✓ Đã xong")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(Color.appTextSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.appSurfaceVariant)
                    .cornerRadius(6)
            }

            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.appSurface.opacity(0.95))
        .cornerRadius(8)
    }

    // MARK: - TOP BAR (ĐỒNG BỘ 1:1 ANDROID IMAGE 3: Hỗ trợ kỹ thuật • 💡 • 🚲 • 🗑️ • 📊 • 🔄)
    @ViewBuilder
    private func topBarView(safeAreaTop: CGFloat) -> some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: safeAreaTop)

            HStack(spacing: 2) {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 38, height: 40)
                        .contentShape(Rectangle())
                }

                Text("Hỗ trợ sự cố")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(.white)

                Spacer()

                // Nút Trợ lý IT nhanh
                Button(action: { activeSheet = .chatbot }) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(Color(hex: "#FDE047"))
                        .frame(width: 36, height: 40)
                        .contentShape(Rectangle())
                }

                // Nút Tạo yêu cầu hỗ trợ mới (Chỉ hiển thị cho Nhân viên/Người dùng & Quản lý, ẩn đối với Admin, HelpDesk, KTV, Chuyên viên)
                if authViewModel != nil && viewModel.user.canCreateTicket {
                    Button(action: { activeSheet = .createTicket }) {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 19, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 38, height: 40)
                            .contentShape(Rectangle())
                    }
                }

                // Nút Báo cáo SLA / Đánh giá 📊 (Chỉ dành cho Admin, HelpDesk, Quản lý, KTV / Chuyên viên)
                let canViewRatingReport = viewModel.user.isAdmin || viewModel.user.isSuperAdmin || viewModel.user.isHelpDesk || viewModel.user.isManager || viewModel.user.isTechnician || viewModel.user.isSpecialist
                if canViewRatingReport {
                    Button(action: onOpenRatingReport) {
                        Image(systemName: "chart.bar.fill")
                            .font(.system(size: 16))
                            .foregroundColor(.white)
                            .frame(width: 38, height: 40)
                            .contentShape(Rectangle())
                    }
                }

                // Nút 5: Làm mới 🔄
                Button(action: { viewModel.fetchTickets() }) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 38, height: 40)
                        .contentShape(Rectangle())
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
        }
        .background(Color.appTopBarColor)
    }

    // MARK: - TICKET LIST
    @ViewBuilder
    private var ticketListView: some View {
        if viewModel.isLoading && viewModel.rawTickets.isEmpty {
            Spacer()
            ProgressView("Đang tải dữ liệu...")
                .font(.system(size: 14))
            Spacer()
        } else if viewModel.filteredTickets.isEmpty {
            VStack(spacing: 12) {
                Spacer()
                Image(systemName: "tray.fill")
                    .font(.system(size: 48))
                    .foregroundColor(Color.appTextSecondary.opacity(0.6))
                Text(emptyStateText)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Color.appTextSecondary)
                Spacer()
            }
        } else {
            ScrollView {
                LazyVStack(spacing: 10, pinnedViews: [.sectionHeaders]) {
                    ForEach(groupedTickets, id: \.key) { group in
                        let openInGroup = group.tickets.filter { $0.isOpen && $0.closedAt <= 0 }.count
                        let isCollapsed = isGroupCollapsed(key: group.key, openCountInGroup: openInGroup)

                        Section(
                            header: groupHeader(
                                title: group.key,
                                totalCount: group.tickets.count,
                                openCount: openInGroup,
                                isCollapsed: isCollapsed
                            )
                            .onTapGesture {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    toggleGroupCollapse(key: group.key, openCountInGroup: openInGroup)
                                }
                            }
                        ) {
                            if !isCollapsed {
                                ForEach(group.tickets) { ticket in
                                    TicketItemView(
                                        ticket: ticket,
                                        onClick: {
                                            onSelectTicket(ticket)
                                        },
                                        onDelete: (viewModel.user.isAdmin || viewModel.user.isSuperAdmin) ? {
                                            ticketToDelete = ticket
                                            showDeleteSingleConfirm = true
                                        } : nil,
                                        onOpenTracking: (ticket.tracking?.status == "EN_ROUTE" || ticket.tracking?.status == "ARRIVED") ? {
                                            activeSheet = .liveTracking(ticket)
                                        } : nil
                                    )
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .refreshable {
                viewModel.fetchTickets()
            }
        }
    }
}
