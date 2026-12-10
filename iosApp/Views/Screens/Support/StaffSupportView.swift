import SwiftUI
import CoreLocation

// MARK: - MÀN HÌNH HỖ TRỢ KỸ THUẬT DÀNH CHO NHÂN VIÊN (ĐỒNG BỘ 1:1 VỚI STAFFSUPPORTSCREEN.KT TRÊN ANDROID)
public struct StaffSupportView: View {
    @ObservedObject var authViewModel: AuthViewModel
    @StateObject private var supportVM: SupportViewModel
    var onBack: () -> Void
    var onTicketClick: ((String, String) -> Void)?

    @State private var filterStatus: String = "ALL" // "ALL", "OPEN", "CLOSED"
    @State private var selectedChannel: String = "ALL" // "ALL", "APP", "ZALO", "EMAIL"
    @State private var searchQuery: String = ""
    @State private var collapsedGroups: Set<String> = []
    @State private var showingCreateSheet: Bool = false
    @State private var selectedTicketForChat: SupportTicket? = nil
    @State private var selectedTrackingTicket: SupportTicket? = nil

    @Environment(\.scenePhase) private var scenePhase
    private let autoRefreshTimer = Timer.publish(every: 6.0, on: .main, in: .common).autoconnect()

    public init(
        authViewModel: AuthViewModel,
        onBack: @escaping () -> Void,
        onTicketClick: ((String, String) -> Void)? = nil
    ) {
        self.authViewModel = authViewModel
        self.onBack = onBack
        self.onTicketClick = onTicketClick

        let user = authViewModel.currentUser ?? User(
            maNhanVien: "",
            email: "",
            role: "STAFF",
            fullName: "",
            companyId: authViewModel.currentCompanyId
        )
        self._supportVM = StateObject(wrappedValue: SupportViewModel(
            user: user,
            companyId: authViewModel.currentCompanyId,
            idToken: authViewModel.currentIdToken
        ))
    }

    public init(
        viewModel: SupportViewModel,
        authViewModel: AuthViewModel,
        onBack: @escaping () -> Void,
        onTicketClick: ((String, String) -> Void)? = nil
    ) {
        self.authViewModel = authViewModel
        self._supportVM = StateObject(wrappedValue: viewModel)
        self.onBack = onBack
        self.onTicketClick = onTicketClick
    }

    private var myScopedTickets: [SupportTicket] {
        let myEmail = (authViewModel.currentUser?.email ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let myId = (authViewModel.currentUser?.id ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        return supportVM.tickets.filter { t in
            let cEmail = t.creatorEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let cId = t.creatorUserId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return (!myEmail.isEmpty && cEmail == myEmail) || (!myId.isEmpty && cId == myId)
        }
    }

    private func isClosedTicket(_ t: SupportTicket) -> Bool {
        t.isClosed || t.isRejected || t.status.uppercased() == "CLOSED" || t.status.uppercased() == "REJECTED" || t.status.uppercased() == "TU_CHOI" || t.isInvalid || !t.invalidReason.isEmpty
    }

    private var visibleTickets: [SupportTicket] {
        myScopedTickets.filter { ticket in
            let isClosed = isClosedTicket(ticket)
            if filterStatus == "OPEN" && isClosed { return false }
            if filterStatus == "CLOSED" && !isClosed { return false }

            // Channel filter
            let isEm = ticket.source.uppercased() == "EMAIL" || ticket.externalSenderId.contains("@")
            let isZa = ticket.source.uppercased() == "ZALO" || ticket.externalChannelName.localizedCaseInsensitiveContains("zalo")
            let isDept = !isEm && !isZa && supportVM.isDeptTicket(ticket)
            let isAp = !isEm && !isZa && !isDept

            if selectedChannel == "APP" && !isAp { return false }
            if selectedChannel == "ZALO" && !isZa { return false }
            if selectedChannel == "EMAIL" && !isEm { return false }
            if selectedChannel == "DEPARTMENT" && !isDept { return false }

            // Search query
            if !searchQuery.isEmpty {
                let q = searchQuery.lowercased()
                let match = ticket.subject.lowercased().contains(q) ||
                            ticket.id.lowercased().contains(q) ||
                            ticket.ticketCode.lowercased().contains(q) ||
                            ticket.assetName.lowercased().contains(q) ||
                            ticket.donVi.lowercased().contains(q)
                if !match { return false }
            }

            return true
        }
    }

    // Date grouping (Ngày mới nhất hiển thị phía trên)
    private var groupedTickets: [(String, [SupportTicket])] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let formatter = DateFormatter()
        formatter.dateFormat = "dd/MM/yyyy"

        let sorted = visibleTickets.sorted { $0.createdAt > $1.createdAt }
        var dict: [String: [SupportTicket]] = [:]

        for ticket in sorted {
            let tDate = Date(timeIntervalSince1970: TimeInterval(ticket.createdAt) / 1000)
            let start = calendar.startOfDay(for: tDate)

            let groupKey: String
            if start == today {
                groupKey = "Hôm nay"
            } else if start == yesterday {
                groupKey = "Hôm qua"
            } else {
                groupKey = formatter.string(from: tDate)
            }

            if dict[groupKey] == nil {
                dict[groupKey] = []
            }
            dict[groupKey]?.append(ticket)
        }

        // Sắp xếp nhóm: Hôm nay -> Hôm qua -> dd/MM/yyyy mới nhất đến cũ hơn
        let sortedKeys = dict.keys.sorted { k1, k2 in
            if k1 == "Hôm nay" { return true }
            if k2 == "Hôm nay" { return false }
            if k1 == "Hôm qua" { return true }
            if k2 == "Hôm qua" { return false }
            let d1 = formatter.date(from: k1) ?? Date.distantPast
            let d2 = formatter.date(from: k2) ?? Date.distantPast
            return d1 > d2
        }

        return sortedKeys.map { key in
            let sortedTickets = (dict[key] ?? []).sorted { $0.createdAt > $1.createdAt }
            return (key, sortedTickets)
        }
    }

    public var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.appBackground.ignoresSafeArea()

                VStack(spacing: 0) {
                    // ── 1. TOP BAR ──────────────────────────────────────
                    topBar(safeAreaTop: SafeAreaHelper.top(geometry))

                    // ── 2. CHANNEL FILTER CHIPS ────────────────────────
                    channelFilterChips

                    // ── 3. SEGMENTED TABS: Tất cả | Đang mở | Đã đóng | Đã ẩn ──
                    segmentedTabsBar

                    // ── 4. SEARCH BAR ──────────────────────────────────
                    searchBar

                    // ── 5. TICKETS LIST WITH DATE STICKY HEADERS ───────
                    if supportVM.isLoading && myScopedTickets.isEmpty {
                        Spacer()
                        ProgressView("Đang tải dữ liệu...")
                            .foregroundColor(Color.appSecondaryDarkBlue)
                        Spacer()
                    } else if visibleTickets.isEmpty {
                        emptyStateView
                    } else {
                        ticketListView
                    }
                }
            }
            .ignoresSafeArea(edges: .top)
        }
        .onAppear {
            supportVM.fetchTickets()
        }
        .refreshable {
            supportVM.fetchTickets()
        }
        .onReceive(autoRefreshTimer) { _ in
            if scenePhase == .active {
                supportVM.fetchTicketsSilently()
            }
        }
        .onChange(of: scenePhase) { newPhase in
            if newPhase == .active {
                supportVM.fetchTicketsSilently()
            }
        }
        .sheet(isPresented: $showingCreateSheet) {
            CreateTicketSheetView(
                supportVM: supportVM,
                authViewModel: authViewModel,
                onSuccess: {
                    supportVM.fetchTickets()
                    showingCreateSheet = false
                },
                onCancel: {
                    showingCreateSheet = false
                }
            )
        }
        .fullScreenCover(item: $selectedTicketForChat) { ticket in
            TicketChatDetailView(
                viewModel: supportVM,
                ticket: ticket,
                onBack: { selectedTicketForChat = nil }
            )
        }
        .sheet(item: $selectedTrackingTicket) { ticket in
            LiveTrackingMapView(
                ticket: ticket,
                viewModel: supportVM,
                onDismiss: { selectedTrackingTicket = nil },
                onSelfResolved: {
                    selectedTrackingTicket = nil
                    supportVM.fetchTickets()
                },
                onTechResolve: {
                    selectedTrackingTicket = nil
                    supportVM.fetchTickets()
                }
            )
        }
    }

    // MARK: - TOP BAR
    private func topBar(safeAreaTop: CGFloat) -> some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: safeAreaTop)

            HStack(spacing: 8) {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 40, height: 40)
                        .contentShape(Rectangle())
                }

                Text("Hỗ trợ Kỹ thuật (\(visibleTickets.count))")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)

                Spacer()

                // Nút Giám sát lộ trình KTV đang di chuyển (Đồng bộ 1:1 Android StaffSupportScreen)
                let movingTicket = myScopedTickets.first(where: { $0.tracking?.status == "EN_ROUTE" })
                if let moving = movingTicket {
                    Button(action: { selectedTrackingTicket = moving }) {
                        Image(systemName: "bicycle")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundColor(Color(hex: "#10B981"))
                            .frame(width: 40, height: 40)
                            .contentShape(Rectangle())
                    }
                }

                // Nút Gửi yêu cầu mới (Chỉ hiển thị cho Người dùng/Nhân viên/Quản lý, ẩn đối với Admin, HelpDesk, KTV, Chuyên viên)
                if supportVM.user.canCreateTicket {
                    Button(action: { showingCreateSheet = true }) {
                        HStack(spacing: 4) {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 14))
                            Text("Tạo mới")
                                .font(.system(size: 12.5, weight: .bold))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.2))
                        .cornerRadius(8)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
        }
        .background(Color.appTopBarColor)
    }

    // MARK: - CHANNEL FILTER CHIPS (Ẩn các kênh = 0 để giao diện Nhân viên gọn sạch)
    @ViewBuilder
    private var channelFilterChips: some View {
        let isEm = { (t: SupportTicket) in t.source.uppercased() == "EMAIL" || t.externalSenderId.contains("@") }
        let isZa = { (t: SupportTicket) in t.source.uppercased() == "ZALO" || t.externalChannelName.localizedCaseInsensitiveContains("zalo") }
        let isDept = { (t: SupportTicket) in !isEm(t) && !isZa(t) && supportVM.isDeptTicket(t) }
        let isAp = { (t: SupportTicket) in !isEm(t) && !isZa(t) && !isDept(t) }

        let activeTickets = myScopedTickets
        let appCount = activeTickets.filter { isAp($0) }.count
        let zaloCount = activeTickets.filter { isZa($0) }.count
        let emailCount = activeTickets.filter { isEm($0) }.count
        let deptCount = activeTickets.filter { isDept($0) }.count
        let nonZeroCount = (appCount > 0 ? 1 : 0) + (zaloCount > 0 ? 1 : 0) + (emailCount > 0 ? 1 : 0) + (deptCount > 0 ? 1 : 0)

        if nonZeroCount > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    channelChip(title: "Tất cả (\(activeTickets.count))", tag: "ALL")
                    if appCount > 0 || selectedChannel == "APP" {
                        channelChip(title: "📱 Ứng dụng (\(appCount))", tag: "APP")
                    }
                    if zaloCount > 0 || selectedChannel == "ZALO" {
                        channelChip(title: "💬 Zalo (\(zaloCount))", tag: "ZALO")
                    }
                    if emailCount > 0 || selectedChannel == "EMAIL" {
                        channelChip(title: "✉️ Email (\(emailCount))", tag: "EMAIL")
                    }
                    if deptCount > 0 || selectedChannel == "DEPARTMENT" {
                        channelChip(title: "🏢 Phòng ban (\(deptCount))", tag: "DEPARTMENT")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
        }
    }

    private func channelChip(title: String, tag: String) -> some View {
        let isSel = selectedChannel == tag
        return Button(action: {
            withAnimation(.easeInOut(duration: 0.15)) {
                selectedChannel = tag
            }
        }) {
            Text(title)
                .font(.system(size: 11, weight: isSel ? .bold : .medium))
                .foregroundColor(isSel ? Color.white : Color.appSecondaryDarkBlue)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(isSel ? Color.appPrimaryPink : Color.appSurface)
                .cornerRadius(14)
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(isSel ? Color.clear : Color.appCardBorder, lineWidth: 1))
        }
    }

    // MARK: - SEGMENTED TABS BAR
    private var segmentedTabsBar: some View {
        HStack(spacing: 4) {
            tabButton(title: "Tất cả", count: myScopedTickets.count, tag: "ALL")
            tabButton(
                title: "Đang mở",
                count: myScopedTickets.filter { !isClosedTicket($0) }.count,
                tag: "OPEN",
                activeColor: Color(hex: "#16A34A"),
                activeBg: Color(hex: "#DCFCE7")
            )
            tabButton(
                title: "Đã đóng",
                count: myScopedTickets.filter { isClosedTicket($0) }.count,
                tag: "CLOSED"
            )
        }
        .padding(4)
        .background(Color.appSurfaceVariant)
        .cornerRadius(12)
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }

    private func tabButton(
        title: String,
        count: Int,
        tag: String,
        activeColor: Color = Color.appSecondaryDarkBlue,
        activeBg: Color = Color.appSurface
    ) -> some View {
        let isSel = filterStatus == tag
        return Button(action: {
            withAnimation(.easeInOut(duration: 0.15)) {
                filterStatus = tag
            }
        }) {
            HStack(spacing: 3) {
                Text(title)
                    .font(.system(size: 11.5, weight: isSel ? .bold : .medium))
                if count > 0 {
                    Text("(\(count))")
                        .font(.system(size: 10, weight: isSel ? .bold : .regular))
                }
            }
            .foregroundColor(isSel ? activeColor : Color.appTextSecondary)
            .frame(maxWidth: .infinity)
            .frame(height: 32)
            .background(isSel ? activeBg : Color.clear)
            .cornerRadius(8)
            .shadow(color: isSel ? Color.black.opacity(0.06) : Color.clear, radius: 2, y: 1)
        }
    }

    // MARK: - SEARCH BAR
    private var searchBar: some View {
        HStack {
            Image(systemName: "magnifyingglass")
                .foregroundColor(Color.gray)
                .font(.system(size: 14))

            TextField("Tìm theo tiêu đề, thiết bị, đơn vị...", text: $searchQuery)
                .font(.system(size: 13))

            if !searchQuery.isEmpty {
                Button(action: { searchQuery = "" }) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.gray)
                        .font(.system(size: 14))
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.appSurface)
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.appCardBorder, lineWidth: 1))
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }

    // MARK: - TICKET LIST VIEW
    private var ticketListView: some View {
        ScrollView {
            LazyVStack(spacing: 8, pinnedViews: [.sectionHeaders]) {
                ForEach(groupedTickets, id: \.0) { dateGroup, ticketsInGroup in
                    Section(
                        header: dateHeaderView(dateGroup: dateGroup, count: ticketsInGroup.count)
                    ) {
                        if !collapsedGroups.contains(dateGroup) {
                            ForEach(ticketsInGroup) { ticket in
                                TicketItemView(
                                    ticket: ticket,
                                    onClick: {
                                        if let onTicketClick = onTicketClick {
                                            onTicketClick(ticket.id, ticket.subject)
                                        } else {
                                            selectedTicketForChat = ticket
                                        }
                                    },
                                    onOpenTracking: (ticket.tracking?.status == "EN_ROUTE" || ticket.tracking?.status == "ARRIVED") ? {
                                        selectedTrackingTicket = ticket
                                    } : nil
                                )
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
    }

    private func dateHeaderView(dateGroup: String, count: Int) -> some View {
        let isCollapsed = collapsedGroups.contains(dateGroup)
        return Button(action: {
            withAnimation(.easeInOut(duration: 0.15)) {
                if isCollapsed {
                    collapsedGroups.remove(dateGroup)
                } else {
                    collapsedGroups.insert(dateGroup)
                }
            }
        }) {
            HStack(spacing: 6) {
                Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(Color.gray)

                Image(systemName: "calendar")
                    .font(.system(size: 11))
                    .foregroundColor(Color.gray)

                Text("\(dateGroup) (\(count))")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundColor(Color.gray)

                Rectangle()
                    .fill(Color(hex: "#E2E8F0"))
                    .frame(height: 1)
            }
            .padding(.vertical, 6)
            .background(Color.appBackground.opacity(0.95))
        }
        .buttonStyle(PlainButtonStyle())
    }

    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "ticket.fill")
                .font(.system(size: 48))
                .foregroundColor(Color(hex: "#CBD5E1"))

            Text("Bạn chưa gửi yêu cầu hỗ trợ nào")
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(Color.appSecondaryDarkBlue)

            Text("Nhấn 'Tạo mới' ở góc trên để gửi mô tả sự cố kỹ thuật đến đội ngũ chuyên trách.")
                .font(.system(size: 12))
                .foregroundColor(Color.gray)
                .multilineTextAlignment(.center)
            Spacer()
        }
        .padding(24)
    }


}

// MARK: - SHEET TẠO YÊU CẦU HỖ TRỢ MỚI ĐẦY ĐỦ 1:1 VỚI ANDROID
public struct CreateTicketSheetView: View {
    @ObservedObject var supportVM: SupportViewModel
    var authViewModel: AuthViewModel? = nil
    public var initialAssetId: String = ""
    public var initialAssetName: String = ""
    public var initialCategory: String = "HARDWARE"
    public var onSuccess: () -> Void
    public var onCancel: () -> Void

    public init(
        supportVM: SupportViewModel,
        authViewModel: AuthViewModel? = nil,
        initialAssetId: String = "",
        initialAssetName: String = "",
        initialCategory: String = "HARDWARE",
        onSuccess: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.supportVM = supportVM
        self.authViewModel = authViewModel
        self.initialAssetId = initialAssetId
        self.initialAssetName = initialAssetName
        self.initialCategory = initialCategory
        self.onSuccess = onSuccess
        self.onCancel = onCancel
    }

    @State private var currentStep: Int = 0 // 0: Phân loại & Thiết bị, 1: Chi tiết sự cố
    @State private var ticketScope: String = "UNIT" // "UNIT" or "DEPARTMENT"
    @State private var category: String = "HARDWARE"
    @State private var priority: String = "NORMAL"
    @State private var selectedSpecialistTeamId: String = ""
    @State private var selectedApplication: String = ""
    @State private var assetId: String = ""
    @State private var assetName: String = ""
    @State private var phone: String = ""
    @State private var subject: String = ""
    @State private var message: String = ""
    @State private var donVi: String = ""
    @State private var isSubmitting: Bool = false
    @State private var errorMessage: String? = nil
    @State private var showErrorAlert: Bool = false

    // Đính kèm hình ảnh & tệp tài liệu (đồng bộ 100% Android)
    @State private var pendingImages: [UIImage] = []
    @State private var pendingDocs: [ChatPendingAttachment] = []
    @State private var showCameraPicker: Bool = false
    @State private var showImagePicker: Bool = false
    @State private var showDocPicker: Bool = false
    @State private var previewImage: UIImage? = nil
    @State private var previewDocAttachment: ChatPendingAttachment? = nil

    let categories = [
        ("HARDWARE", "🖥️ Phần cứng / Thiết bị"),
        ("SOFTWARE", "💾 Phần mềm / Ứng dụng"),
        ("NETWORK", "🌐 Mạng / Internet"),
        ("OTHER", "➕ Khác")
    ]

    public var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                // Segment Step Header
                HStack(spacing: 8) {
                    stepHeaderPill(title: "1. Thiết bị & Phân loại", step: 0)
                    stepHeaderPill(title: "2. Chi tiết sự cố", step: 1)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color(.secondarySystemBackground))

                if currentStep == 0 {
                    step0View
                } else {
                    step1View
                }
            }
            .navigationTitle("Gửi yêu cầu hỗ trợ")
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarItems(
                leading: Button("Hủy", action: onCancel),
                trailing: Group {
                    if currentStep == 0 {
                        Button("Nhập nội dung") {
                            withAnimation { currentStep = 1 }
                        }
                        .font(.system(size: 14, weight: .bold))
                    } else {
                        Button("Gửi yêu cầu") {
                            submitTicket()
                        }
                        .font(.system(size: 14, weight: .bold))
                        .disabled(subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                                  message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                                  isSubmitting)
                    }
                }
            )
            .sheet(isPresented: $showCameraPicker) {
                ChatCameraPicker { img in
                    if pendingImages.count + pendingDocs.count < 5 {
                        pendingImages.append(img)
                    }
                }
            }
            .sheet(isPresented: $showImagePicker) {
                ChatImagePicker(maxSelection: max(1, 5 - (pendingImages.count + pendingDocs.count))) { images in
                    for img in images {
                        if pendingImages.count + pendingDocs.count < 5 {
                            pendingImages.append(img)
                        }
                    }
                }
            }
            .sheet(isPresented: $showDocPicker) {
                ChatDocumentPicker { urls in
                    Task {
                        for url in urls {
                            if url.startAccessingSecurityScopedResource() {
                                defer { url.stopAccessingSecurityScopedResource() }
                                if let data = try? Data(contentsOf: url) {
                                    let fileName = url.lastPathComponent
                                    let ext = url.pathExtension.lowercased()
                                    if ["png", "jpg", "jpeg", "webp", "bmp", "heic"].contains(ext), let uiImg = UIImage(data: data) {
                                        if pendingImages.count + pendingDocs.count < 5 {
                                            pendingImages.append(uiImg)
                                        }
                                    } else {
                                        let attachment = ChatPendingAttachment(
                                            data: data,
                                            fileName: fileName,
                                            fileSize: Int64(data.count),
                                            type: ext.isEmpty ? "file" : ext
                                        )
                                        if pendingImages.count + pendingDocs.count < 5 && !pendingDocs.contains(where: { $0.fileName == attachment.fileName }) {
                                            pendingDocs.append(attachment)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .fullScreenCover(isPresented: Binding(
                get: { previewImage != nil },
                set: { if !$0 { previewImage = nil } }
            )) {
                if let img = previewImage {
                    ZStack(alignment: .topTrailing) {
                        Color.black.ignoresSafeArea()
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        Button(action: { previewImage = nil }) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 30))
                                .foregroundColor(.white)
                                .padding(20)
                        }
                    }
                }
            }
            .sheet(item: $previewDocAttachment) { doc in
                NavigationView {
                    VStack(spacing: 16) {
                        Image(systemName: "doc.text.fill")
                            .font(.system(size: 48))
                            .foregroundColor(Color.appSecondaryDarkBlue)
                        Text(doc.fileName)
                            .font(.system(size: 16, weight: .bold))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                        Text("Dung lượng: \(max(1, doc.fileSize / 1024)) KB")
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                        if let textPreview = String(data: doc.data.prefix(8192), encoding: .utf8),
                           ["txt", "log", "json", "csv", "xml", "html", "htm"].contains(doc.type.lowercased()) {
                            ScrollView {
                                Text(textPreview)
                                    .font(.system(size: 12, design: .monospaced))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding()
                            }
                            .background(Color(.secondarySystemBackground))
                            .cornerRadius(10)
                            .padding(.horizontal)
                        }
                        Spacer()
                    }
                    .padding(.top, 24)
                    .navigationTitle("Xem tệp đính kèm")
                    .navigationBarTitleDisplayMode(.inline)
                    .navigationBarItems(trailing: Button("Đóng") { previewDocAttachment = nil })
                }
            }
            .overlay {
                if isSubmitting {
                    Color.black.opacity(0.3).ignoresSafeArea()
                    ProgressView("Đang gửi yêu cầu...").tint(.white).foregroundColor(.white)
                }
            }
        }
        .alert(isPresented: $showErrorAlert) {
            Alert(
                title: Text("Không thể gửi yêu cầu"),
                message: Text(errorMessage ?? "Đã có lỗi xảy ra khi tạo yêu cầu hỗ trợ. Vui lòng kiểm tra lại kết nối mạng."),
                dismissButton: .default(Text("Đóng"))
            )
        }
        .onAppear {
            if let authVM = authViewModel {
                if !authVM.currentCompanyId.isEmpty {
                    supportVM.companyId = authVM.currentCompanyId
                }
                if !authVM.currentIdToken.isEmpty {
                    supportVM.idToken = authVM.currentIdToken
                }
                if let u = authVM.currentUser {
                    supportVM.user = u
                }
            }
            if supportVM.idToken.isEmpty {
                if let saved = UserDefaults.standard.string(forKey: "saved_auth_token"), !saved.isEmpty {
                    supportVM.idToken = saved
                }
            }
            let u = authViewModel?.currentUser ?? supportVM.user
            phone = u.phone
            donVi = u.donVi
            if u.isTechnician {
                ticketScope = "DEPARTMENT"
                if category == "HARDWARE" { category = "SOFTWARE" }
            } else if u.isSpecialist {
                ticketScope = "UNIT"
            }
            if !initialAssetId.isEmpty {
                assetId = initialAssetId
            }
            if !initialAssetName.isEmpty {
                assetName = initialAssetName
            }
            if !initialCategory.isEmpty {
                category = initialCategory
            }
        }
    }

    private func stepHeaderPill(title: String, step: Int) -> some View {
        let isSel = currentStep == step
        return Button(action: {
            withAnimation { currentStep = step }
        }) {
            Text(title)
                .font(.system(size: 12, weight: isSel ? .bold : .medium))
                .foregroundColor(isSel ? Color.white : Color.secondary)
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(isSel ? Color.appPrimaryPink : Color(.tertiarySystemBackground))
                .cornerRadius(8)
        }
    }

    // MARK: - STEP 0 VIEW
    private var step0View: some View {
        Form {
            Section(header: Text("Bộ phận tiếp nhận hỗ trợ (*)")) {
                let currentActor = authViewModel?.currentUser ?? supportVM.user
                let lockedScope: String? = currentActor.isTechnician ? "DEPARTMENT" : (currentActor.isSpecialist ? "UNIT" : nil)
                let unitDisabled = lockedScope == "DEPARTMENT"
                let deptDisabled = lockedScope == "UNIT"

                VStack(alignment: .leading, spacing: 6) {
                    if let locked = lockedScope {
                        HStack {
                            Spacer()
                            Text(locked == "DEPARTMENT" ? "🔒 KTV → Chuyên viên" : "🔒 Chuyên viên → KTV")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundColor(Color(hex: "#92400E"))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color(hex: "#FFFBEB"))
                                .cornerRadius(999)
                        }
                    }

                    HStack(spacing: 8) {
                        Button(action: { if !unitDisabled { ticketScope = "UNIT" } }) {
                            HStack(spacing: 6) {
                                Image(systemName: "bicycle")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(unitDisabled ? .secondary.opacity(0.45) : (ticketScope == "UNIT" ? .blue : .secondary))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("KTV Đơn vị")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(unitDisabled ? .secondary : (ticketScope == "UNIT" ? .blue : .primary))
                                        .lineLimit(1)
                                    Text(unitDisabled ? "Không gửi cùng khối KTV" : "Đến đơn vị/Từ xa")
                                        .font(.system(size: 10))
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 8)
                            .background(unitDisabled ? Color(.tertiarySystemGroupedBackground) : (ticketScope == "UNIT" ? Color.blue.opacity(0.10) : Color(.secondarySystemGroupedBackground)))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(unitDisabled ? Color(.separator) : (ticketScope == "UNIT" ? Color.blue : Color(.separator)), lineWidth: ticketScope == "UNIT" ? 1.5 : 0.8)
                            )
                            .cornerRadius(8)
                        }
                        .buttonStyle(PlainButtonStyle())
                        .disabled(unitDisabled)
                        .opacity(unitDisabled ? 0.55 : 1.0)

                        Button(action: {
                            if !deptDisabled {
                                ticketScope = "DEPARTMENT"
                                if category == "HARDWARE" { category = "SOFTWARE" }
                            }
                        }) {
                            HStack(spacing: 6) {
                                Image(systemName: "building.2.fill")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(deptDisabled ? .secondary.opacity(0.45) : (ticketScope == "DEPARTMENT" ? .purple : .secondary))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Chuyên viên phòng ban")
                                        .font(.system(size: 11.5, weight: .bold))
                                        .foregroundColor(deptDisabled ? .secondary : (ticketScope == "DEPARTMENT" ? .purple : .primary))
                                        .lineLimit(2)
                                    Text(deptDisabled ? "Không gửi cùng khối CV" : "Khối ứng dụng")
                                        .font(.system(size: 10))
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 8)
                            .background(deptDisabled ? Color(.tertiarySystemGroupedBackground) : (ticketScope == "DEPARTMENT" ? Color.purple.opacity(0.10) : Color(.secondarySystemGroupedBackground)))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(deptDisabled ? Color(.separator) : (ticketScope == "DEPARTMENT" ? Color.purple : Color(.separator)), lineWidth: ticketScope == "DEPARTMENT" ? 1.5 : 0.8)
                            )
                            .cornerRadius(8)
                        }
                        .buttonStyle(PlainButtonStyle())
                        .disabled(deptDisabled)
                        .opacity(deptDisabled ? 0.55 : 1.0)
                    }
                }
                .listRowInsets(EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8))
                .listRowBackground(Color.clear)
            }

            Section(header: Text("Phân loại sự cố")) {
                Picker("Danh mục", selection: $category) {
                    ForEach(categories, id: \.0) { cat in
                        Text(cat.1).tag(cat.0)
                    }
                }

                if (ticketScope == "DEPARTMENT" || category == "SOFTWARE") && !supportVM.specialistTeams.isEmpty {
                    Menu {
                        if ticketScope != "DEPARTMENT" {
                            Button("-- Không chọn (KTV Đơn vị) --") {
                                selectedSpecialistTeamId = ""
                                selectedApplication = ""
                            }
                        }
                        ForEach(supportVM.specialistTeams, id: \.teamId) { team in
                            Section("📂 \(team.teamName)") {
                                ForEach(team.applications, id: \.self) { app in
                                    Button(app) {
                                        selectedSpecialistTeamId = team.teamId
                                        selectedApplication = app
                                    }
                                }
                            }
                        }
                        if ticketScope == "DEPARTMENT" {
                            Divider()
                            Button("❓ Không rõ thuộc nhóm nào (Để HelpDesk phân loại)") {
                                selectedSpecialistTeamId = ""
                                selectedApplication = "__UNSURE__"
                            }
                        }
                    } label: {
                        HStack {
                            Text(ticketScope == "DEPARTMENT" ? "Nhóm nghiệp vụ (*)" : "Phần mềm / Ứng dụng")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(Color(hex: "#0F766E"))
                            Spacer()
                            Text(
                                selectedApplication == "__UNSURE__"
                                    ? "❓ Để HelpDesk phân loại"
                                    : (!selectedApplication.isEmpty
                                       ? selectedApplication
                                       : (ticketScope == "DEPARTMENT" ? "Chọn nhóm (*)" : "Không chọn"))
                            )
                            .font(.system(size: 13))
                            .foregroundColor(selectedApplication.isEmpty ? .gray : Color.appTextPrimary)
                            .lineLimit(1)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 11))
                                .foregroundColor(Color(hex: "#0F766E"))
                        }
                    }
                }

                let slaCfg = LiveSlaConfigHolder.current
                let fmtSla: (Int) -> String = { mins in
                    if mins >= 60 && mins % 60 == 0 { return "\(mins / 60)h" }
                    if mins >= 60 { return "\(mins / 60)h\(mins % 60)p" }
                    return "\(mins)p"
                }
                Picker("Mức độ khẩn cấp", selection: $priority) {
                    Text("⚪ Thấp (\(fmtSla(slaCfg.resolveMinutesLow)))").tag("LOW")
                    Text("🟢 Bình thường (\(fmtSla(slaCfg.resolveMinutesNormal)))").tag("NORMAL")
                    Text("🟡 Cần gấp (\(fmtSla(slaCfg.resolveMinutesHigh)))").tag("HIGH")
                    Text("🔴 Khẩn cấp (\(fmtSla(slaCfg.resolveMinutesUrgent)))").tag("URGENT")
                }
                // Đã tách biệt Hỗ trợ trực tuyến & Quản lý Thiết bị: bỏ mục nhập thiết bị khi gửi yêu cầu hỗ trợ
            }

            Section(header: HStack {
                Text("Thông tin liên hệ (*)")
                Spacer()
                HStack(spacing: 3) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 8))
                    Text("Cố định tài khoản")
                        .font(.system(size: 9.5, weight: .semibold))
                }
                .foregroundColor(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .background(Color(.tertiarySystemFill))
                .cornerRadius(5)
            }) {
                // Đã ẩn mục Đơn vị / Chi nhánh cố định tài khoản để form gọn gàng (tự gắn ngầm donVi + fallback GPS nếu trống)

                // Số điện thoại liên hệ (Cố định tài khoản)
                HStack(spacing: 8) {
                    Image(systemName: "phone.fill")
                        .foregroundColor(Color(hex: "#10B981"))
                        .font(.system(size: 13))
                        .frame(width: 20)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Số điện thoại liên hệ")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.secondary)
                        Text(phone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Chưa có SĐT đăng ký trong hồ sơ" : phone)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundColor(phone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .secondary : .primary)
                    }

                    Spacer()

                    Image(systemName: "lock.fill")
                        .font(.system(size: 12))
                        .foregroundColor(Color(hex: "#94A3B8"))
                }
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: - STEP 1 VIEW
    private var step1View: some View {
        Form {
            Section(header: Text("Tiêu đề sự cố *")) {
                TextField("Ví dụ: Máy in bill không nhận lệnh, mất mạng POS...", text: $subject)
                    .font(.system(size: 14))
            }

            Section(header: Text("Mô tả chi tiết *")) {
                TextEditor(text: $message)
                    .frame(minHeight: 100)
                    .font(.system(size: 13.5))
            }

            // 5. TÀI LIỆU & HÌNH ẢNH ĐÍNH KÈM (CHỤP ẢNH + ĐÍNH KÈM TỆP + THUMBNAIL XEM LẠI)
            Section(header: Text("5. Tài liệu & Hình ảnh đính kèm (Tối đa 5 tệp • Không gửi Video)")) {
                let totalCount = pendingImages.count + pendingDocs.count
                HStack(spacing: 10) {
                    Button(action: { showCameraPicker = true }) {
                        HStack(spacing: 6) {
                            Image(systemName: "camera.fill")
                                .font(.system(size: 14, weight: .semibold))
                            Text("Chụp ảnh")
                                .font(.system(size: 13, weight: .bold))
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .foregroundColor(Color.appSecondaryDarkBlue)
                        .background(Color.appSecondaryDarkBlue.opacity(0.08))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.appSecondaryDarkBlue, lineWidth: 1.2))
                        .cornerRadius(10)
                    }
                    .buttonStyle(PlainButtonStyle())
                    .disabled(totalCount >= 5)

                    Menu {
                        Button(action: { showImagePicker = true }) {
                            Label("Chọn ảnh từ thư viện", systemImage: "photo.on.rectangle")
                        }
                        Button(action: { showDocPicker = true }) {
                            Label("Chọn tệp tài liệu (PDF, Word, Excel...)", systemImage: "doc.fill")
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "paperclip")
                                .font(.system(size: 14, weight: .semibold))
                            Text("Đính kèm tệp")
                                .font(.system(size: 13, weight: .bold))
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .foregroundColor(.white)
                        .background(totalCount >= 5 ? Color.gray : Color.appPrimaryPink)
                        .cornerRadius(10)
                    }
                    .disabled(totalCount >= 5)
                }
                .padding(.vertical, 4)

                if totalCount > 0 {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Tệp đã chọn (\(totalCount)/5):")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(Color.appSecondaryDarkBlue)
                            Spacer()
                            Text("Nhấn thumbnail để xem lại")
                                .font(.system(size: 10))
                                .foregroundColor(.secondary)
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(Array(pendingImages.enumerated()), id: \.offset) { index, img in
                                    ZStack(alignment: .topTrailing) {
                                        VStack(spacing: 0) {
                                            Image(uiImage: img)
                                                .resizable()
                                                .scaledToFill()
                                                .frame(width: 82, height: 64)
                                                .clipped()
                                            Text("Ảnh #\(index + 1)")
                                                .font(.system(size: 10, weight: .medium))
                                                .lineLimit(1)
                                                .padding(.horizontal, 4)
                                                .padding(.vertical, 3)
                                        }
                                        .frame(width: 82)
                                        .background(Color(.secondarySystemGroupedBackground))
                                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(.separator), lineWidth: 0.8))
                                        .cornerRadius(8)
                                        .onTapGesture { previewImage = img }

                                        Button(action: { pendingImages.remove(at: index) }) {
                                            Image(systemName: "xmark.circle.fill")
                                                .font(.system(size: 18))
                                                .foregroundColor(.red)
                                                .background(Color.white.clipShape(Circle()))
                                        }
                                        .buttonStyle(PlainButtonStyle())
                                        .padding(3)
                                    }
                                }

                                ForEach(Array(pendingDocs.enumerated()), id: \.offset) { index, doc in
                                    ZStack(alignment: .topTrailing) {
                                        VStack(spacing: 2) {
                                            ZStack {
                                                Color.appSecondaryDarkBlue.opacity(0.1)
                                                VStack(spacing: 2) {
                                                    Image(systemName: "doc.text.fill")
                                                        .font(.system(size: 22))
                                                        .foregroundColor(Color.appSecondaryDarkBlue)
                                                    Text(doc.type.uppercased())
                                                        .font(.system(size: 9, weight: .bold))
                                                        .foregroundColor(Color.appSecondaryDarkBlue)
                                                }
                                            }
                                            .frame(width: 82, height: 64)
                                            Text(doc.fileName)
                                                .font(.system(size: 9.5, weight: .medium))
                                                .lineLimit(1)
                                                .padding(.horizontal, 4)
                                                .padding(.vertical, 3)
                                        }
                                        .frame(width: 82)
                                        .background(Color(.secondarySystemGroupedBackground))
                                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(.separator), lineWidth: 0.8))
                                        .cornerRadius(8)
                                        .onTapGesture { previewDocAttachment = doc }

                                        Button(action: { pendingDocs.remove(at: index) }) {
                                            Image(systemName: "xmark.circle.fill")
                                                .font(.system(size: 18))
                                                .foregroundColor(.red)
                                                .background(Color.white.clipShape(Circle()))
                                        }
                                        .buttonStyle(PlainButtonStyle())
                                        .padding(3)
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }

            Section(footer: Text("Yêu cầu sẽ được tự động điều phối tới bộ phận kỹ thuật / chuyên viên phụ trách.")) {
                EmptyView()
            }
        }
    }

    private func submitTicket() {
        guard !subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

        // Đồng bộ token, companyId và thông tin user mới nhất trước khi gửi
        if let authVM = authViewModel {
            if !authVM.currentCompanyId.isEmpty {
                supportVM.companyId = authVM.currentCompanyId
            }
            if !authVM.currentIdToken.isEmpty {
                supportVM.idToken = authVM.currentIdToken
            }
            if let u = authVM.currentUser {
                supportVM.user = u
            }
        }
        if supportVM.idToken.isEmpty {
            if let saved = UserDefaults.standard.string(forKey: "saved_auth_token"), !saved.isEmpty {
                supportVM.idToken = saved
            }
        }

        isSubmitting = true
        Task {
            // 1. Tải ảnh sự cố (đồng bộ Android StaffSupportScreen.kt & FirebaseStorageHelper.kt)
            var uploadedImageUrls: [String] = []
            for (idx, img) in pendingImages.enumerated() {
                if let data = img.jpegData(compressionQuality: 0.8) {
                    let imgFileName = "ticket_img_\(idx + 1)_\(Int(Date().timeIntervalSince1970)).jpg"
                    if let url = await FirebaseStorageService.uploadTicketAttachment(
                        data: data,
                        companyId: supportVM.companyId,
                        ticketId: "temp_ticket_\(Int(Date().timeIntervalSince1970))",
                        fileName: imgFileName,
                        mimeType: "image/jpeg",
                        idToken: supportVM.idToken
                    ) {
                        uploadedImageUrls.append(url)
                    }
                }
            }

            // 2. Tải tệp tài liệu đính kèm (đồng bộ Android FirebaseStorageHelper.kt)
            var uploadedAttachments: [AttachmentItem] = []
            for doc in pendingDocs {
                let ext = (doc.fileName as NSString).pathExtension.lowercased()
                let typeStr = ["pdf", "doc", "docx", "xls", "xlsx", "txt", "zip", "rar"].contains(ext) ? ext : "file"
                let mime = FirebaseStorageService.resolveMimeType(fileName: doc.fileName)
                if let url = await FirebaseStorageService.uploadTicketAttachment(
                    data: doc.data,
                    companyId: supportVM.companyId,
                    ticketId: "temp_ticket_\(Int(Date().timeIntervalSince1970))",
                    fileName: doc.fileName,
                    mimeType: mime,
                    idToken: supportVM.idToken
                ) {
                    let item = AttachmentItem(
                        id: "att_\(Int64(Date().timeIntervalSince1970 * 1000))_\(UUID().uuidString.prefix(6))",
                        name: doc.fileName,
                        url: url,
                        size: doc.fileSize,
                        type: typeStr,
                        uploadedAt: Int64(Date().timeIntervalSince1970 * 1000)
                    )
                    uploadedAttachments.append(item)
                }
            }

            // 3. Tạo ticket trên Firestore (tự động gắn tọa độ GPS dự phòng nếu tài khoản trống đơn vị)
            let trimmedDonVi = donVi.trimmingCharacters(in: .whitespacesAndNewlines)
            var fallbackLat = 0.0
            var fallbackLng = 0.0
            var finalDonVi = trimmedDonVi
            if finalDonVi.isEmpty, let coord = CLLocationManager().location?.coordinate {
                fallbackLat = coord.latitude
                fallbackLng = coord.longitude
                if fallbackLat != 0.0 || fallbackLng != 0.0 {
                    finalDonVi = String(format: "GPS (%.5f, %.5f)", fallbackLat, fallbackLng)
                }
            }
            supportVM.createTicket(
                subject: subject.trimmingCharacters(in: .whitespacesAndNewlines),
                message: message.trimmingCharacters(in: .whitespacesAndNewlines),
                category: category,
                priority: priority,
                assetId: assetId.trimmingCharacters(in: .whitespacesAndNewlines),
                assetName: assetName.trimmingCharacters(in: .whitespacesAndNewlines),
                phone: phone.trimmingCharacters(in: .whitespacesAndNewlines),
                images: uploadedImageUrls,
                donVi: finalDonVi,
                gpsLat: fallbackLat,
                gpsLng: fallbackLng,
                scope: ticketScope,
                attachments: uploadedAttachments,
                assignedApplication: selectedApplication.trimmingCharacters(in: .whitespacesAndNewlines),
                requestedSpecialistTeamId: selectedSpecialistTeamId.trimmingCharacters(in: .whitespacesAndNewlines)
            ) { success in
                DispatchQueue.main.async {
                    self.isSubmitting = false
                    if success {
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        self.onSuccess()
                    } else {
                        UINotificationFeedbackGenerator().notificationOccurred(.error)
                        self.errorMessage = "Không thể gửi yêu cầu hỗ trợ tới hệ thống. Vui lòng kiểm tra lại kết nối hoặc thử lại sau."
                        self.showErrorAlert = true
                    }
                }
            }
        }
    }
}
