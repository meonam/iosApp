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
    // Chỉ dùng timer dự phòng 30s khi SSE tạm ngắt (tránh bão tải mỗi 6s gây lag)
    private let autoRefreshTimer = Timer.publish(every: 30.0, on: .main, in: .common).autoconnect()

    private static let cachedDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "dd/MM/yyyy"
        return f
    }()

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

            // Channel filter (gộp Phòng ban vào App)
            let isEm = ticket.source.uppercased() == "EMAIL" || ticket.externalSenderId.contains("@")
            let isZa = ticket.source.uppercased() == "ZALO" || ticket.externalChannelName.localizedCaseInsensitiveContains("zalo")
            let isAp = !isEm && !isZa

            if selectedChannel == "APP" && !isAp { return false }
            if selectedChannel == "ZALO" && !isZa { return false }
            if selectedChannel == "EMAIL" && !isEm { return false }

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

    // Date grouping (Ngày mới nhất hiển thị phía trên — tái sử dụng static DateFormatter & không parse ngày trong .sorted)
    private var groupedTickets: [(String, [SupportTicket])] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today

        let sorted = visibleTickets.sorted { $0.createdAt > $1.createdAt }
        var dict: [String: [SupportTicket]] = [:]
        var keyOrder: [String] = []

        for ticket in sorted {
            let tDate = Date(timeIntervalSince1970: TimeInterval(ticket.createdAt) / 1000)
            let start = calendar.startOfDay(for: tDate)

            let groupKey: String
            if start == today {
                groupKey = "Hôm nay"
            } else if start == yesterday {
                groupKey = "Hôm qua"
            } else {
                groupKey = Self.cachedDayFormatter.string(from: tDate)
            }

            if dict[groupKey] == nil {
                dict[groupKey] = []
                keyOrder.append(groupKey)
            }
            dict[groupKey]?.append(ticket)
        }

        // Vì `sorted` đã sắp giảm dần theo createdAt nên `keyOrder` đã đúng thứ tự từ mới nhất đến cũ nhất
        return keyOrder.map { key in (key, dict[key] ?? []) }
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
            if scenePhase == .active && !SseRealtimeClient.shared.isConnected {
                supportVM.fetchTicketsSilently()
            }
        }
        // Gộp 2 .sheet thành 1 trình điều phối đơn lẻ tránh kẹt UIPresentationController trên iOS 18/26
        .sheet(item: Binding<ModalToken?>(
            get: {
                if showingCreateSheet { return ModalToken("create") }
                if let t = selectedTrackingTicket { return ModalToken("track:\(t.id)") }
                return nil
            },
            set: { newVal in
                if newVal == nil {
                    showingCreateSheet = false
                    selectedTrackingTicket = nil
                }
            }
        )) { token in
            if token.id == "create" {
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
            } else if let ticket = selectedTrackingTicket {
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
        .fullScreenCover(item: $selectedTicketForChat) { ticket in
            TicketChatDetailView(
                viewModel: supportVM,
                ticket: ticket,
                onBack: { selectedTicketForChat = nil }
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
        let isAp = { (t: SupportTicket) in !isEm(t) && !isZa(t) }

        let activeTickets = myScopedTickets
        let appCount = activeTickets.filter { isAp($0) }.count
        let zaloCount = activeTickets.filter { isZa($0) }.count
        let emailCount = activeTickets.filter { isEm($0) }.count
        let nonZeroCount = (appCount > 0 ? 1 : 0) + (zaloCount > 0 ? 1 : 0) + (emailCount > 0 ? 1 : 0)

        if nonZeroCount > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    channelChip(title: "Tất cả (\(activeTickets.count))", tag: "ALL")
                    if appCount > 0 || selectedChannel == "APP" {
                        channelChip(title: "📱 App (\(appCount))", tag: "APP")
                    }
                    if zaloCount > 0 || selectedChannel == "ZALO" {
                        channelChip(title: "💬 Zalo (\(zaloCount))", tag: "ZALO")
                    }
                    if emailCount > 0 || selectedChannel == "EMAIL" {
                        channelChip(title: "✉️ Email (\(emailCount))", tag: "EMAIL")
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
    public var initialSubject: String = ""
    public var initialMessage: String = ""
    public var initialCategory: String = "OTHER"
    public var initialPriority: String = "NORMAL"
    public var onSuccess: () -> Void
    public var onCancel: () -> Void

    public init(
        supportVM: SupportViewModel,
        authViewModel: AuthViewModel? = nil,
        initialAssetId: String = "",
        initialAssetName: String = "",
        initialSubject: String = "",
        initialMessage: String = "",
        initialCategory: String = "OTHER",
        initialPriority: String = "NORMAL",
        onSuccess: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.supportVM = supportVM
        self.authViewModel = authViewModel
        self.initialAssetId = initialAssetId
        self.initialAssetName = initialAssetName
        self.initialSubject = initialSubject
        self.initialMessage = initialMessage
        self.initialCategory = initialCategory
        self.initialPriority = initialPriority
        self.onSuccess = onSuccess
        self.onCancel = onCancel
        _subject = State(initialValue: initialSubject)
        _message = State(initialValue: initialMessage)
        _category = State(initialValue: initialCategory.isEmpty ? "OTHER" : initialCategory)
        _priority = State(initialValue: initialPriority.isEmpty ? "NORMAL" : initialPriority)
    }

    @State private var ticketScope: String = "UNIT" // "UNIT" or "DEPARTMENT"
    @State private var category: String = "OTHER"
    @State private var priority: String = "NORMAL"
    @State private var selectedSpecialistTeamId: String = ""
    @State private var selectedApplication: String = ""
    @State private var assetId: String = ""
    @State private var assetName: String = ""
    @State private var contactName: String = ""
    @State private var phone: String = ""
    @State private var subject: String = ""
    @State private var message: String = ""
    @State private var botSuggest: ChatbotApiResponse? = nil
    @State private var botSuggestTask: Task<Void, Never>? = nil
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

    private var requiresSpecialistApp: Bool {
        ticketScope == "DEPARTMENT" && !supportVM.specialistTeams.isEmpty
    }

    private var isContactValid: Bool {
        let trimmedName = contactName.trimmingCharacters(in: .whitespacesAndNewlines)
        let digitsCount = phone.filter { $0.isNumber }.count
        return trimmedName.count >= 2 && digitsCount >= 9 && digitsCount <= 12
    }

    public var body: some View {
        NavigationView {
            ticketFormView
            .navigationTitle("Gửi yêu cầu hỗ trợ")
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarItems(
                leading: Button("Hủy", action: onCancel),
                trailing: Button("Gửi yêu cầu") {
                    submitTicket()
                }
                .font(.system(size: 14, weight: .bold))
                .disabled(subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                          message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                          !isContactValid ||
                          (requiresSpecialistApp && selectedApplication.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) ||
                          isSubmitting)
            )
            // Gộp 4 .sheet trong CreateTicketSheetView vào 1 trình điều phối đơn lẻ tránh treo iOS 18/26
            .sheet(item: Binding<ModalToken?>(
                get: {
                    if showCameraPicker { return ModalToken("camera") }
                    if showImagePicker { return ModalToken("image") }
                    if showDocPicker { return ModalToken("docPicker") }
                    if let d = previewDocAttachment { return ModalToken("previewDoc:\(d.id)") }
                    return nil
                },
                set: { newVal in
                    if newVal == nil {
                        showCameraPicker = false
                        showImagePicker = false
                        showDocPicker = false
                        previewDocAttachment = nil
                    }
                }
            )) { token in
                switch token.id {
                case "camera":
                    ChatCameraPicker { img in
                        if pendingImages.count + pendingDocs.count < 5 {
                            pendingImages.append(img)
                        }
                    }
                case "image":
                    ChatImagePicker(maxSelection: max(1, 5 - (pendingImages.count + pendingDocs.count))) { images in
                        for img in images {
                            if pendingImages.count + pendingDocs.count < 5 {
                                pendingImages.append(img)
                            }
                        }
                    }
                case "docPicker":
                    ChatDocumentPicker { urls in
                        Task {
                            for url in urls {
                                let fileName = url.lastPathComponent
                                let ext = url.pathExtension.lowercased()
                                let data: Data? = await Task.detached(priority: .userInitiated) {
                                    guard url.startAccessingSecurityScopedResource() else { return nil }
                                    defer { url.stopAccessingSecurityScopedResource() }
                                    return try? Data(contentsOf: url)
                                }.value
                                if let data = data {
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
                default:
                    if let doc = previewDocAttachment {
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
                        .navigationViewStyle(.stack)
                    }
                }
            }
            .fullScreenCover(isPresented: Binding(
                get: { previewImage != nil },
                set: { if !$0 { previewImage = nil } }
            )) {
                if let img = previewImage {
                    ZoomableFullscreenImageView(uiImage: img) {
                        previewImage = nil
                    }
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
            if !initialAssetId.isEmpty {
                assetId = initialAssetId
            }
            if !initialAssetName.isEmpty {
                assetName = initialAssetName
            }
            if !initialCategory.isEmpty && initialCategory != "OTHER" {
                category = initialCategory
            }
            if u.isTechnician {
                ticketScope = "DEPARTMENT"
                if category == "HARDWARE" || category == "OTHER" { category = "SOFTWARE" }
                supportVM.fetchStaffAndSpecialistTeams()
            } else if u.isSpecialist {
                ticketScope = "UNIT"
            }
        }
    }

    // MARK: - FORM 1 MÀN HÌNH DUY NHẤT (ĐÃ BỎ 2 TAB PHÂN LOẠI / CHI TIẾT)
    private var ticketFormView: some View {
        Form {
            Section(header: Text("Tiêu đề sự cố *")) {
                TextField("Ví dụ: Máy in bill không nhận lệnh, mất mạng POS...", text: $subject)
                    .font(.system(size: 14))
            }

            Section(header: Text("Mô tả chi tiết *")) {
                TextEditor(text: $message)
                    .frame(minHeight: 96)
                    .font(.system(size: 13.5))
            }
            .onChange(of: "\(subject) \(message)") { combined in
                botSuggestTask?.cancel()
                let trimmed = combined.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.count < 6 {
                    botSuggest = nil
                    return
                }
                botSuggestTask = Task {
                    try? await Task.sleep(nanoseconds: 550_000_000)
                    if Task.isCancelled { return }
                    if let res = try? await ChatbotApiService.ask(isGuest: false, message: trimmed, mode: "pre_ticket"),
                       !(res.cards ?? []).isEmpty || (res.intent != nil && res.intent != "UNANSWERED" && res.intent != "DISABLED") {
                        botSuggest = res
                    } else {
                        botSuggest = nil
                    }
                }
            }
            .onDisappear {
                botSuggestTask?.cancel()
                botSuggestTask = nil
            }

            if let suggest = botSuggest, let card = suggest.cards?.first {
                Section(header: Text("💡 Trợ lý IT gợi ý xử lý nhanh")) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(card.title)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(Color(hex: "#002A8F"))
                        if let steps = card.steps {
                            ForEach(Array(steps.prefix(3).enumerated()), id: \.offset) { idx, st in
                                Text("\(idx + 1). \(st)")
                                    .font(.system(size: 12))
                                    .foregroundColor(Color(hex: "#334155"))
                            }
                        }
                        Button(action: onCancel) {
                            Text("Đã tự xử lý được ✓ (Đóng)")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(Color(hex: "#059669"))
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            Section(header: Text("Thông tin liên hệ *")) {
                TextField("Tên người liên hệ (*) — VD: Nguyễn Văn A", text: $contactName)
                    .font(.system(size: 14))
                TextField("SĐT liên hệ (*) — VD: 0901234567", text: $phone)
                    .keyboardType(.phonePad)
                    .font(.system(size: 14))
            }
            .onAppear {
                let emailKey = supportVM.user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if contactName.isEmpty {
                    let savedName = UserDefaults.standard.string(forKey: "qltb_last_contact_name_\(emailKey)") ?? ""
                    if !savedName.isEmpty {
                        contactName = savedName
                    }
                }
                if phone.isEmpty {
                    let savedPhone = UserDefaults.standard.string(forKey: "qltb_last_contact_phone_\(emailKey)") ?? ""
                    if !savedPhone.isEmpty {
                        phone = savedPhone
                    }
                }
            }

            Section(header: Text("Mức độ ưu tiên & Cam kết SLA")) {
                if ticketScope == "DEPARTMENT" && !supportVM.specialistTeams.isEmpty {
                    Menu {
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
                        Divider()
                        Button("❓ Không rõ thuộc nhóm nào (Để HelpDesk phân loại)") {
                            selectedSpecialistTeamId = ""
                            selectedApplication = "__UNSURE__"
                        }
                    } label: {
                        HStack {
                            Text("Nhóm nghiệp vụ (*)")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(Color(hex: "#0F766E"))
                            Spacer()
                            Text(
                                selectedApplication == "__UNSURE__"
                                    ? "❓ Để HelpDesk phân loại"
                                    : (!selectedApplication.isEmpty ? selectedApplication : "Chọn nhóm (*)")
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
            }

            // TÀI LIỆU & HÌNH ẢNH ĐÍNH KÈM (CHỤP ẢNH + ĐÍNH KÈM TỆP + THUMBNAIL XEM LẠI)
            Section(header: Text("Tài liệu & Hình ảnh đính kèm (Tối đa 5 tệp • Không gửi Video)")) {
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
              !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !(requiresSpecialistApp && selectedApplication.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) else { return }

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
            let emailKey = supportVM.user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let cleanContactName = contactName.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanContactPhone = phone.trimmingCharacters(in: .whitespacesAndNewlines)
            UserDefaults.standard.set(cleanContactName, forKey: "qltb_last_contact_name_\(emailKey)")
            UserDefaults.standard.set(cleanContactPhone, forKey: "qltb_last_contact_phone_\(emailKey)")
            let finalMessageWithContact = "👤 Người liên hệ: \(cleanContactName) • 📞 \(cleanContactPhone)\n\(message.trimmingCharacters(in: .whitespacesAndNewlines))"
            supportVM.createTicket(
                subject: subject.trimmingCharacters(in: .whitespacesAndNewlines),
                message: finalMessageWithContact,
                category: category,
                priority: priority,
                assetId: assetId.trimmingCharacters(in: .whitespacesAndNewlines),
                assetName: assetName.trimmingCharacters(in: .whitespacesAndNewlines),
                phone: cleanContactPhone,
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
