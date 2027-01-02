import SwiftUI
import Network
import UserNotifications

private final class IosNetworkMonitor: ObservableObject {
    @Published var isOnline: Bool = true
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "com.huyenhan.qltb.network.monitor")

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let online = (path.status == .satisfied)
            DispatchQueue.main.async {
                if self?.isOnline != online {
                    self?.isOnline = online
                }
            }
        }
        monitor.start(queue: queue)
    }

    deinit {
        monitor.cancel()
    }
}

private struct IosOtaUpdateInfo {
    let versionName: String
    let versionCode: Int
    let releaseNotes: String
    let downloadUrl: String
    let forceUpdate: Bool
}

@MainActor
private final class IosOtaUpdateManager: ObservableObject {
    @Published var availableUpdate: IosOtaUpdateInfo? = nil
    @Published var dismissedVersionCode: Int = 0
    private var dismissedAt: Date? = nil
    private var lastPendingUpdate: IosOtaUpdateInfo? = nil
    private var reminderTask: Task<Void, Never>? = nil
    private var lastCheckedAt: Date = .distantPast
    private var isChecking: Bool = false
    private let remindIntervalSec: TimeInterval = 2 * 60 * 60 // Nhắc lại sau 2 giờ nếu người dùng bấm "Để sau"

    var currentBuildCode: Int {
        Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0") ?? 0
    }

    var currentVersionName: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.6.2"
    }

    func checkForUpdate(companyId: String, idToken: String, forceCheck: Bool = false) {
        if isChecking { return }
        if !forceCheck && Date().timeIntervalSince(lastCheckedAt) < 300 { return }
        isChecking = true
        lastCheckedAt = Date()

        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let base = ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let urls: [String] = [
            "\(base)/v1/projects/qltb-81f4c/databases/(default)/documents/system_config/ios_version",
            cleanComp.isEmpty ? "" : "\(base)/v1/projects/qltb-81f4c/databases/(default)/documents/companies/\(cleanComp)/system_config/ios_version"
        ].filter { !$0.isEmpty }

        Task {
            defer { Task { @MainActor in self.isChecking = false } }
            for uStr in urls {
                guard let url = URL(string: uStr) else { continue }
                var req = URLRequest(url: url)
                req.setValue("application/json", forHTTPHeaderField: "Accept")
                req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
                if !idToken.isEmpty {
                    req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
                }
                guard let (data, resp) = await DatabaseHelper.executeSafeRequest(req),
                      (200...299).contains(resp.statusCode),
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let fields = json["fields"] as? [String: Any] else { continue }

                let vCode = DatabaseHelper.getInt(fields["versionCode"] as? [String: Any])
                let vName = DatabaseHelper.getString(fields["versionName"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)
                let notes = DatabaseHelper.getString(fields["releaseNotes"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)
                let rawUrl = DatabaseHelper.getString(fields["downloadUrl"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)
                let forceUp = DatabaseHelper.getBool(fields["forceUpdate"] as? [String: Any])

                let safeUrl: String = {
                    if rawUrl.contains("apps.apple.com") || rawUrl.contains("testflight.apple.com") {
                        return rawUrl
                    }
                    return "https://apps.apple.com/vn/app/id6848920641"
                }()

                if vCode > self.currentBuildCode {
                    let info = IosOtaUpdateInfo(
                        versionName: vName.isEmpty ? "Mới" : vName,
                        versionCode: vCode,
                        releaseNotes: notes.isEmpty ? "Cải thiện hiệu năng, đồng bộ nghiệp vụ và vá lỗi." : notes,
                        downloadUrl: safeUrl,
                        forceUpdate: forceUp
                    )
                    await MainActor.run {
                        self.lastPendingUpdate = info
                        let dismissExpired = self.dismissedAt.map { Date().timeIntervalSince($0) >= self.remindIntervalSec } ?? true
                        if info.forceUpdate || self.dismissedVersionCode != info.versionCode || dismissExpired {
                            self.availableUpdate = info
                        }
                    }
                    return
                }
            }
        }
    }

    func dismiss() {
        if let up = availableUpdate, !up.forceUpdate {
            dismissedVersionCode = up.versionCode
            dismissedAt = Date()
            lastPendingUpdate = up
            availableUpdate = nil

            // Lên lịch thông báo cục bộ iOS sau 2 giờ (nhắc cả khi app đang ở nền) + tự bật lại popup nếu app còn mở
            let content = UNMutableNotificationContent()
            content.title = "🚀 Có phiên bản mới v\(up.versionName)"
            content.body = "Chạm để mở ứng dụng và cập nhật bản IT Service & Assets mới nhất."
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: remindIntervalSec, repeats: false)
            let req = UNNotificationRequest(identifier: "qltb_ios_ota_reminder_\(up.versionCode)", content: content, trigger: trigger)
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["qltb_ios_ota_reminder_\(up.versionCode)"])
            UNUserNotificationCenter.current().add(req)

            reminderTask?.cancel()
            let waitNs = UInt64(remindIntervalSec * 1_000_000_000)
            reminderTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: waitNs)
                guard let self = self, !Task.isCancelled else { return }
                if let pending = self.lastPendingUpdate, pending.versionCode == up.versionCode, pending.versionCode > self.currentBuildCode {
                    self.availableUpdate = pending
                }
            }
        }
    }

    func openUpdateLink() {
        guard let up = availableUpdate, let url = URL(string: up.downloadUrl) else { return }
        UIApplication.shared.open(url)
    }
}

private struct IosOtaUpdateOverlayView: View {
    let update: IosOtaUpdateInfo
    let currentVersion: String
    let currentBuild: Int
    let onUpdate: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()
                .onTapGesture {
                    if !update.forceUpdate { onDismiss() }
                }

            VStack(spacing: 14) {
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(Color(hex: "#E11D48").opacity(0.14))
                            .frame(width: 44, height: 44)
                        Image(systemName: "arrow.down.app.fill")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundColor(Color(hex: "#E11D48"))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Đã có phiên bản mới!")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.primary)
                        Text("v\(update.versionName) (Build \(update.versionCode)) • Hiện tại: v\(currentVersion) (\(currentBuild))")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                }

                ScrollView {
                    Text(update.releaseNotes)
                        .font(.system(size: 13))
                        .foregroundColor(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 150)
                .padding(10)
                .background(Color(.secondarySystemBackground))
                .cornerRadius(10)

                Text(update.downloadUrl.contains("testflight.apple.com")
                     ? "Mở Apple TestFlight để cài đặt bản cập nhật mới nhất."
                     : "Mở Apple App Store để cập nhật phiên bản mới nhất.")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 10) {
                    if !update.forceUpdate {
                        Button(action: onDismiss) {
                            Text("Để sau")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(Color(.tertiarySystemFill))
                                .cornerRadius(10)
                        }
                    }
                    Button(action: onUpdate) {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.up.circle.fill")
                            Text("Cập nhật ngay")
                        }
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Color(hex: "#E11D48"))
                        .cornerRadius(10)
                    }
                }
            }
            .padding(18)
            .background(Color(.systemBackground))
            .cornerRadius(18)
            .shadow(color: .black.opacity(0.25), radius: 18, x: 0, y: 8)
            .padding(.horizontal, 24)
        }
        .zIndex(90)
    }
}

// Bộ giữ vòng đời ViewModel con KHÔNG phát @Published lên MainContainerView
// -> Ngăn việc polling/SSE từ SupportViewModel, DeviceViewModel, AdminViewModel, ShiftViewModel làm vẽ lại toàn bộ khung điều hướng gốc & gây đơ cảm ứng trên iOS 18/26
@MainActor
private final class SessionViewModelsHolder: ObservableObject {
    let supportViewModel = SupportViewModel(user: User(), companyId: "SGCOOP", idToken: "")
    let adminViewModel = AdminViewModel(user: User(), companyId: "SGCOOP", idToken: "")
    let deviceViewModel = DeviceViewModel(user: User(), companyId: "SGCOOP", idToken: "")
    let shiftViewModel = ShiftViewModel(user: User(), companyId: "SGCOOP", idToken: "")
}

private enum MainFullScreenCover: Identifiable {
    case call
    case ticketChat(SupportTicket)

    var id: String {
        switch self {
        case .call: return "incoming_call_cover"
        case .ticketChat(let t): return "ticket_chat_\(t.id)"
        }
    }
}

// Bộ định tuyến điều hướng độc lập dùng ObservableObject (@Published) thay vì @State trên Root View:
// Miễn nhiễm 100% với lỗi đơ @State tầng gốc trên iOS 18/26/27 khi vuốt tắt app mở lại (auto-login).
@MainActor
private final class AppNavigationRouter: ObservableObject {
    @Published var currentDestination: DrawerDestination = .home
    @Published var isDrawerOpen: Bool = false
    @Published var selectedTicketForChat: SupportTicket? = nil
    @Published var activeFullScreenCover: MainFullScreenCover? = nil
    @Published var pendingNavTicketId: String? = nil
    @Published var showAddDeviceSheet: Bool = false
}

// MARK: - MAIN CONTAINER VIEW (ĐỒNG BỘ 1:1 THEO MAINACTIVITY.KT TRÊN ANDROID)
@MainActor
private final class IosExecutiveModeState: ObservableObject {
    @Published var isExecutiveMode: Bool = false
    private var lastCheckedKey: String = ""

    func checkIfNeeded(companyId: String, user: User, token: String) {
        let roleUp = user.role.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if user.isAdmin || ["ADMIN", "SUPER_ADMIN", "SUPERADMIN", "ADMIN_OPS", "HELPDESK", "HELP_DESK"].contains(roleUp) {
            isExecutiveMode = false
            return
        }
        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let key = "\(cleanComp)_\(user.email.lowercased())"
        if key == lastCheckedKey || cleanComp.isEmpty || token.isEmpty { return }
        lastCheckedKey = key
        let base = ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(base)/api/companies/\(cleanComp)/boss/approvals") else { return }
        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        Task {
            guard let (data, resp) = await DatabaseHelper.executeSafeRequest(req),
                  (200...299).contains(resp.statusCode),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            let isExec = (json["isExecutiveMode"] as? Bool) ?? false
            await MainActor.run { self.isExecutiveMode = isExec }
        }
    }
}

private struct IosExecApprovalItem: Identifiable {
    let id: String
    let kind: String
    let title: String
    let subtitle: String
    let requesterName: String
    let unitOrTeam: String
    let reason: String
    let metaText: String
    let status: String
    let createdAt: Int64
    let decidedBy: String
}

private struct IosExecutiveApprovalView: View {
    let companyId: String
    let user: User
    let token: String
    let onLogout: () -> Void

    @State private var selectedTab: Int = 0
    @State private var subTab: Int = 0
    @State private var loading: Bool = true
    @State private var pending: [IosExecApprovalItem] = []
    @State private var history: [IosExecApprovalItem] = []
    @State private var alertMessage: String? = nil
    @State private var rejectTarget: IosExecApprovalItem? = nil
    @State private var rejectReason: String = ""
    @State private var showRejectPrompt: Bool = false

    private var cleanComp: String {
        let c = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return c.isEmpty ? "SGCOOP" : c
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationView {
                VStack(spacing: 0) {
                    Picker("", selection: $subTab) {
                        Text("⏳ Chờ duyệt (\(pending.count))").tag(0)
                        Text("📋 Lịch sử (\(history.count))").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .padding()

                    let items = subTab == 0 ? pending : history
                    if loading && items.isEmpty {
                        Spacer()
                        ProgressView("Đang tải...")
                        Spacer()
                    } else if items.isEmpty {
                        Spacer()
                        VStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 44))
                                .foregroundColor(.green)
                            Text(subTab == 0 ? "Không có đề xuất nào đang chờ duyệt" : "Chưa có lịch sử phê duyệt")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                    } else {
                        List(items, id: \.id) { item in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(item.title)
                                    .font(.subheadline.weight(.bold))
                                if !item.subtitle.isEmpty {
                                    Text(item.subtitle)
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(.primary)
                                }
                                Text("👤 \(item.requesterName)" + (item.unitOrTeam.isEmpty ? "" : " • 🏢 \(item.unitOrTeam)"))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                if !item.reason.isEmpty {
                                    Text("Lý do: \(item.reason)")
                                        .font(.caption)
                                        .padding(6)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(Color(.secondarySystemBackground))
                                        .cornerRadius(6)
                                }
                                if subTab == 0 {
                                    HStack(spacing: 10) {
                                        Button("✅ Phê duyệt") {
                                            sendDecision(item: item, decision: "APPROVE", reason: "")
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .tint(.green)
                                        Button("❌ Từ chối") {
                                            rejectTarget = item
                                            rejectReason = ""
                                            showRejectPrompt = true
                                        }
                                        .buttonStyle(.bordered)
                                        .tint(.red)
                                    }
                                    .padding(.top, 4)
                                } else {
                                    Text(item.status == "APPROVED" ? "✅ Đã duyệt" : "❌ Đã từ chối")
                                        .font(.caption.weight(.bold))
                                        .foregroundColor(item.status == "APPROVED" ? .green : .red)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .listStyle(.plain)
                        .refreshable { loadData() }
                    }
                }
                .navigationTitle("Phê duyệt Trưởng phòng")
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button(action: loadData) { Image(systemName: "arrow.clockwise") }
                    }
                }
            }
            .navigationViewStyle(.stack)
            .tabItem {
                Label("Phê duyệt", systemImage: "checkmark.seal.fill")
            }
            .badge(pending.count)
            .tag(0)

            SystemNotificationsView(
                companyId: cleanComp,
                idToken: token,
                userEmail: user.email,
                userRole: user.role,
                userDept: user.departmentId,
                userTeam: user.toNghiepVu,
                userFullName: user.fullName,
                isAdmin: false,
                isHelpDesk: false,
                isManager: true,
                companyBannerText: "",
                companyBannerType: "INFO",
                isCompanyBannerActive: false,
                onBack: { selectedTab = 0 }
            )
            .tabItem {
                Label("Thông báo", systemImage: "bell.fill")
            }
            .tag(1)

            NavigationView {
                List {
                    Section("Tài khoản Trưởng phòng") {
                        Text(user.fullName.isEmpty ? user.email : user.fullName).font(.headline)
                        Text(user.email).font(.subheadline).foregroundColor(.secondary)
                    }
                    Section("Thông tin ứng dụng") {
                        let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.6.54"
                        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "310"
                        Text("IT Service & Assets • Saigon Co.op")
                        Text("Phiên bản: v\(ver) (Build \(build))")
                        Text("Chế độ: Cổng Phê Duyệt Tối Giản").foregroundColor(.secondary)
                    }
                    Section {
                        Button("Đăng xuất tài khoản", role: .destructive, action: onLogout)
                    }
                }
                .navigationTitle("Thông tin")
            }
            .navigationViewStyle(.stack)
            .tabItem {
                Label("Thông tin", systemImage: "info.circle.fill")
            }
            .tag(2)
        }
        .onAppear { loadData() }
        .alert("Thông báo", isPresented: Binding(get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })) {
            Button("Đóng", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
        .alert("Từ chối đề xuất", isPresented: $showRejectPrompt) {
            TextField("Lý do từ chối (tùy chọn)", text: $rejectReason)
            Button("Hủy", role: .cancel) {}
            Button("Xác nhận từ chối", role: .destructive) {
                if let t = rejectTarget {
                    sendDecision(item: t, decision: "REJECT", reason: rejectReason)
                }
            }
        }
    }

    private func loadData() {
        loading = true
        let base = ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(base)/api/companies/\(cleanComp)/boss/approvals") else {
            loading = false
            return
        }
        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        Task {
            defer { Task { @MainActor in loading = false } }
            guard let (data, resp) = await DatabaseHelper.executeSafeRequest(req),
                  (200...299).contains(resp.statusCode),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            func parseArr(_ key: String) -> [IosExecApprovalItem] {
                guard let arr = json[key] as? [[String: Any]] else { return [] }
                return arr.map { o in
                    IosExecApprovalItem(
                        id: "\(o["kind"] as? String ?? "")_\(o["id"] as? String ?? "")",
                        kind: o["kind"] as? String ?? "",
                        title: o["title"] as? String ?? "",
                        subtitle: o["subtitle"] as? String ?? "",
                        requesterName: o["requesterName"] as? String ?? "",
                        unitOrTeam: o["unitOrTeam"] as? String ?? "",
                        reason: o["reason"] as? String ?? "",
                        metaText: o["metaText"] as? String ?? "",
                        status: o["status"] as? String ?? "",
                        createdAt: (o["createdAt"] as? NSNumber)?.int64Value ?? 0,
                        decidedBy: o["decidedBy"] as? String ?? ""
                    )
                }
            }
            let p = parseArr("pending")
            let h = parseArr("history")
            await MainActor.run {
                self.pending = p
                self.history = h
            }
        }
    }

    private func sendDecision(item: IosExecApprovalItem, decision: String, reason: String) {
        let base = ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let rawId = item.id.replacingOccurrences(of: "\(item.kind)_", with: "")
        guard let url = URL(string: "\(base)/api/companies/\(cleanComp)/boss/approvals/decision") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "kind": item.kind,
            "itemId": rawId,
            "decision": decision,
            "reason": reason
        ])
        Task {
            guard let (data, resp) = await DatabaseHelper.executeSafeRequest(req) else { return }
            let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
            let ok = (200...299).contains(resp.statusCode) && ((json["ok"] as? Bool) ?? false)
            let msg = (json["message"] as? String) ?? (json["error"] as? String) ?? (ok ? "Thành công" : "Lỗi phê duyệt")
            await MainActor.run {
                self.alertMessage = msg
                if ok { loadData() }
            }
        }
    }
}

public struct MainContainerView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var authViewModel = AuthViewModel()
    @StateObject private var router = AppNavigationRouter()
    @StateObject private var homeViewModel = HomeViewModel(user: User(), companyId: "SGCOOP", idToken: "")
    @StateObject private var sessionVMs = SessionViewModelsHolder()
    @StateObject private var networkMonitor = IosNetworkMonitor()
    @StateObject private var otaUpdateManager = IosOtaUpdateManager()
    @StateObject private var execModeState = IosExecutiveModeState()
    @ObservedObject private var incomingCallManager = IncomingCallManager.shared
    private var supportViewModel: SupportViewModel { sessionVMs.supportViewModel }
    private var adminViewModel: AdminViewModel { sessionVMs.adminViewModel }
    private var deviceViewModel: DeviceViewModel { sessionVMs.deviceViewModel }
    private var shiftViewModel: ShiftViewModel { sessionVMs.shiftViewModel }
    private var currentDestination: DrawerDestination {
        get { router.currentDestination }
        nonmutating set { router.currentDestination = newValue }
    }
    private var isDrawerOpen: Bool {
        get { router.isDrawerOpen }
        nonmutating set { router.isDrawerOpen = newValue }
    }
    private var selectedTicketForChat: SupportTicket? {
        get { router.selectedTicketForChat }
        nonmutating set { router.selectedTicketForChat = newValue }
    }
    private var activeFullScreenCover: MainFullScreenCover? {
        get { router.activeFullScreenCover }
        nonmutating set { router.activeFullScreenCover = newValue }
    }
    private var pendingNavTicketId: String? {
        get { router.pendingNavTicketId }
        nonmutating set { router.pendingNavTicketId = newValue }
    }
    private var showAddDeviceSheet: Bool {
        get { router.showAddDeviceSheet }
        nonmutating set { router.showAddDeviceSheet = newValue }
    }
    @State private var wasInBackground: Bool = false       // Chỉ phục hồi phiên khi thực sự từ nền trở lại (tránh bão khi kéo Control Center)
    @State private var resumeTask: Task<Void, Never>? = nil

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
                if authViewModel.isBootstrappingSession {
                    VStack(spacing: 14) {
                        Image("logo_app")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 72, height: 72)
                            .cornerRadius(16)
                        ProgressView()
                            .tint(.white)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(hex: "#0F172A").ignoresSafeArea())
                } else if !authViewModel.isAuthenticated {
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
                    } else if execModeState.isExecutiveMode {
                        IosExecutiveApprovalView(
                            companyId: compId,
                            user: user,
                            token: token,
                            onLogout: {
                                incomingCallManager.stopListening()
                                execModeState.isExecutiveMode = false
                                authViewModel.logout()
                            }
                        )
                    } else {
                        ZStack(alignment: .leading) {
                            // MÀN HÌNH CHÍNH THEO DESTINATION + BOTTOM BAR + FAB
                            ZStack(alignment: .bottomTrailing) {
                                VStack(spacing: 0) {
                                    // Nội dung màn hình (cắt gọn trong khung, không gắn DragGesture toàn màn hình tránh xung đột cảm ứng với nút & ScrollView trên iOS 18/26)
                                    destinationView(for: currentDestination, user: user, compId: compId, token: token)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                        .clipped()
                                        .zIndex(0)

                                    // 1. THANH ĐIỀU HƯỚNG DƯỚI (PRO BOTTOM NAVIGATION BAR - LUÔN NẰM TRÊN CÙNG, KHÔNG BỊ CHE TOUCH)
                                    if isMainTab {
                                        proBottomBar(user: homeViewModel.user.email.isEmpty ? user : homeViewModel.user, bottomInset: SafeAreaHelper.bottom(geometry))
                                            .zIndex(15)
                                            .allowsHitTesting(!isDrawerOpen)
                                    }
                                }
                                .disabled(isDrawerOpen)
                            }

                            // (Đã gỡ bỏ lớp Color.clear + DragGesture mép trái để tuyệt đối không cản cảm ứng tab/card trên iOS 18/26; mở menu qua nút ☰ trên TopBar)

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
                                    currentDestination = dest
                                    withAnimation(.easeInOut(duration: 0.22)) {
                                        isDrawerOpen = false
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
                            .gesture(
                                DragGesture(minimumDistance: 20)
                                    .onEnded { value in
                                        let dx = value.translation.width
                                        let dy = value.translation.height
                                        if dx < -40 && abs(dx) > abs(dy) * 1.5 {
                                            withAnimation(.easeInOut(duration: 0.25)) {
                                                isDrawerOpen = false
                                            }
                                        }
                                    }
                            )
                        }

                        // 3.5. THANH CẢNH BÁO MẤT KẾT NỐI MẠNG TOÀN CỤC (KHÔNG CHẶN CHẠM BÊN DƯỚI)
                        if !networkMonitor.isOnline {
                            VStack {
                                HStack(spacing: 6) {
                                    Image(systemName: "wifi.slash")
                                        .font(.system(size: 12, weight: .bold))
                                    Text("Đang mất kết nối mạng — tự kết nối lại khi có mạng")
                                        .font(.system(size: 12, weight: .semibold))
                                        .lineLimit(1)
                                }
                                .foregroundColor(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Color(hex: "#DC2626"))
                                .cornerRadius(20)
                                .shadow(radius: 4)
                                .padding(.top, SafeAreaHelper.top(geometry) + 6)
                                Spacer()
                            }
                            .allowsHitTesting(false)
                            .zIndex(40)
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

                        // 5. OVERLAY THÔNG BÁO CẬP NHẬT OTA iOS (ĐỌC system_config/ios_version — MỞ TESTFLIGHT / APP STORE)
                        if let otaUpdate = otaUpdateManager.availableUpdate {
                            IosOtaUpdateOverlayView(
                                update: otaUpdate,
                                currentVersion: otaUpdateManager.currentVersionName,
                                currentBuild: otaUpdateManager.currentBuildCode,
                                onUpdate: { otaUpdateManager.openUpdateLink() },
                                onDismiss: { otaUpdateManager.dismiss() }
                            )
                        }
                    }
                    // Hợp nhất 1 trình quản lý fullScreenCover duy nhất (tuyệt đối không gắn fullScreenCover trên .background(Color.clear) gây kẹt UIPresentationController/đơ cảm ứng trên iOS 18/26)
                    .fullScreenCover(item: $router.activeFullScreenCover, onDismiss: {
                        if incomingCallManager.isCallPresented {
                            incomingCallManager.isCallPresented = false
                        }
                        if selectedTicketForChat != nil {
                            selectedTicketForChat = nil
                        }
                    }) { cover in
                        switch cover {
                        case .call:
                            CallView()
                        case .ticketChat(let ticket):
                            TicketChatDetailView(
                                viewModel: supportViewModel,
                                ticket: ticket,
                                onBack: {
                                    selectedTicketForChat = nil
                                    activeFullScreenCover = nil
                                }
                            )
                        }
                    }
                    .onChange(of: incomingCallManager.isCallPresented) { presented in
                        if presented {
                            activeFullScreenCover = .call
                        } else if case .call = activeFullScreenCover {
                            if let pendingTicket = selectedTicketForChat {
                                activeFullScreenCover = .ticketChat(pendingTicket)
                            } else {
                                activeFullScreenCover = nil
                            }
                        }
                    }
                    .onChange(of: selectedTicketForChat) { ticket in
                        if let t = ticket {
                            if !incomingCallManager.isCallPresented {
                                activeFullScreenCover = .ticketChat(t)
                            }
                        } else if case .ticketChat = activeFullScreenCover {
                            activeFullScreenCover = nil
                        }
                    }
                    .onChange(of: authViewModel.isAuthenticated) { authenticated in
                        if !authenticated {
                            isDrawerOpen = false
                            selectedTicketForChat = nil
                            activeFullScreenCover = nil
                            showAddDeviceSheet = false
                        }
                    }
                    .onAppear {
                        execModeState.checkIfNeeded(companyId: compId, user: user, token: token)
                        SseRealtimeClient.shared.start(idToken: token)
                        otaUpdateManager.checkForUpdate(companyId: compId, idToken: token, forceCheck: true)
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
                            otaUpdateManager.checkForUpdate(companyId: authViewModel.currentCompanyId, idToken: authViewModel.currentIdToken)
                            supportViewModel.fetchTickets()
                            supportViewModel.startAutoPolling()
                        }

                        adminViewModel.currentUser = user
                        adminViewModel.companyId = compId
                        adminViewModel.idToken = token
                        if user.isAdmin || user.isManager || user.isHelpDesk || user.isClusterLeader {
                            adminViewModel.fetchAllDataIfNeeded()
                        }

                        deviceViewModel.user = user
                        deviceViewModel.companyId = compId.isEmpty || compId == "DEFAULT" ? "SGCOOP" : compId
                        deviceViewModel.idToken = token
                    }
                    .onChange(of: authViewModel.currentUser) { newUser in
                        if let u = newUser {
                            let cid = authViewModel.currentCompanyId
                            let tok = authViewModel.currentIdToken
                            let sameSession = (homeViewModel.user.email.caseInsensitiveCompare(u.email) == .orderedSame)
                                && (homeViewModel.companyId.caseInsensitiveCompare(cid) == .orderedSame)
                                && !homeViewModel.user.email.isEmpty

                            SseRealtimeClient.shared.start(idToken: tok)
                            incomingCallManager.startListening(user: u, companyId: cid, idToken: tok)
                            WebRtcCallManager.shared.companyId = cid
                            WebRtcCallManager.shared.idToken = tok

                            homeViewModel.user = u
                            homeViewModel.companyId = cid
                            homeViewModel.idToken = tok
                            supportViewModel.user = u
                            supportViewModel.companyId = cid
                            supportViewModel.idToken = tok
                            adminViewModel.currentUser = u
                            adminViewModel.companyId = cid
                            adminViewModel.idToken = tok
                            deviceViewModel.user = u
                            deviceViewModel.companyId = cid.isEmpty || cid == "DEFAULT" ? "SGCOOP" : cid
                            deviceViewModel.idToken = tok
                            shiftViewModel.user = u
                            shiftViewModel.companyId = cid.isEmpty || cid == "DEFAULT" ? "SGCOOP" : cid
                            shiftViewModel.idToken = tok

                            // Chỉ tải lại toàn bộ đợt 2 nếu thực sự đổi user/company (tránh nạp trùng 2 lần lúc cold-start)
                            if !sameSession {
                                homeViewModel.loadDashboardData()
                                supportViewModel.refreshAllConfigs()
                                otaUpdateManager.checkForUpdate(companyId: authViewModel.currentCompanyId, idToken: authViewModel.currentIdToken)
                                supportViewModel.fetchTickets()
                                supportViewModel.startAutoPolling()
                                if u.isAdmin || u.isManager || u.isHelpDesk || u.isClusterLeader {
                                    adminViewModel.fetchAllDataIfNeeded()
                                }
                            }
                        } else {
                            SseRealtimeClient.shared.stop()
                            incomingCallManager.stopListening()
                            supportViewModel.stopAutoPolling()
                            homeViewModel.stopRealtimeSync()
                            IosTripTrackingManager.shared.stop()
                            BackgroundKeepAliveService.shared.stop()
                        }
                    }
                    .onChange(of: homeViewModel.user) { updatedUser in
                        guard !updatedUser.email.isEmpty else { return }
                        supportViewModel.user = updatedUser
                        adminViewModel.currentUser = updatedUser
                        deviceViewModel.user = updatedUser
                        shiftViewModel.user = updatedUser
                    }
                    .onChange(of: homeViewModel.isAccountDisabled) { disabled in
                        if disabled {
                            homeViewModel.isAccountDisabled = false
                            authViewModel.logout()
                        }
                    }
                    .onChange(of: authViewModel.currentIdToken) { newToken in
                        guard !newToken.isEmpty, authViewModel.isAuthenticated else { return }
                        SseRealtimeClient.shared.start(idToken: newToken)
                        PresenceHelper.shared.updateToken(newToken)
                        WebRtcCallManager.shared.idToken = newToken
                        homeViewModel.idToken = newToken
                        supportViewModel.idToken = newToken
                        adminViewModel.idToken = newToken
                        deviceViewModel.idToken = newToken
                        shiftViewModel.idToken = newToken
                        if supportViewModel.tickets.isEmpty {
                            supportViewModel.fetchTicketsSilent()
                        }
                    }
                    .onReceive(NotificationCenter.default.publisher(for: DatabaseHelper.didRefreshAuthTokenNotification)) { notif in
                        if let newTok = notif.userInfo?["idToken"] as? String, !newTok.isEmpty, authViewModel.currentIdToken != newTok {
                            authViewModel.currentIdToken = newTok
                        }
                        if let newRef = notif.userInfo?["refreshToken"] as? String, !newRef.isEmpty, authViewModel.currentRefreshToken != newRef {
                            authViewModel.currentRefreshToken = newRef
                        }
                    }
                    .onReceive(NotificationCenter.default.publisher(for: DatabaseHelper.didExpireSessionNotification)) { _ in
                        if authViewModel.isAuthenticated {
                            authViewModel.logout()
                        }
                    }
                    .onChange(of: scenePhase) { newPhase in
                        guard authViewModel.isAuthenticated, let user = authViewModel.currentUser else { return }
                        switch newPhase {
                        case .active:
                            // Chỉ thực hiện phục hồi kết nối khi thực sự vừa quay lại từ .background (không chạy lại khi kéo Notification/Control Center)
                            guard wasInBackground else { return }
                            wasInBackground = false
                            resumeTask?.cancel()
                            let activeComp = authViewModel.currentCompanyId
                            let activeTok = authViewModel.currentIdToken
                            // Giãn nhịp phục hồi (staggered resume) để khung hình chuyển cảnh & cảm ứng phản hồi tức thì 0ms, tránh bão MainActor/HTTP khi iOS vừa thức dậy
                            resumeTask = Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 250_000_000)
                                guard !Task.isCancelled, authViewModel.isAuthenticated else { return }
                                SseRealtimeClient.shared.start(idToken: activeTok)
                                homeViewModel.startRealtimeSync(startSse: false)
                                await homeViewModel.fetchCompanyBanner()
                                incomingCallManager.startListening(user: user, companyId: activeComp, idToken: activeTok)

                                try? await Task.sleep(nanoseconds: 400_000_000)
                                guard !Task.isCancelled, authViewModel.isAuthenticated else { return }
                                PresenceHelper.shared.startHeartbeat(
                                    companyId: activeComp,
                                    email: user.email,
                                    idToken: activeTok
                                )
                                supportViewModel.startAutoPolling(interval: 60.0)
                                supportViewModel.fetchTicketsSilent()

                                try? await Task.sleep(nanoseconds: 600_000_000)
                                guard !Task.isCancelled, authViewModel.isAuthenticated else { return }
                                supportViewModel.refreshAllConfigs()
                                otaUpdateManager.checkForUpdate(companyId: activeComp, idToken: activeTok)
                            }
                        case .background:
                            // Background: Hủy mọi tác vụ đang dở, đóng sạch socket SSE, reset drawer tránh kẹt .disabled(isDrawerOpen) & xả HTTP/2 pool
                            wasInBackground = true
                            if isDrawerOpen { isDrawerOpen = false }
                            resumeTask?.cancel()
                            resumeTask = nil
                            SseRealtimeClient.shared.stop()
                            DatabaseHelper.resetConnectionsOnBackground()
                            homeViewModel.stopRealtimeSync()
                            PresenceHelper.shared.stopHeartbeat()
                            incomingCallManager.stopListening()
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
                    // Theo dõi biến đếm phiên bản danh sách ticket qua Publisher (không ép MainContainerView re-render mỗi lần danh sách ticket cập nhật)
                    .onReceive(supportViewModel.$ticketsRevision) { _ in
                        if let tid = pendingNavTicketId,
                           let found = supportViewModel.tickets.first(where: { $0.id == tid }) {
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
            .task {
                await authViewModel.bootstrapSavedSessionIfNeeded()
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

            let isSupportSelected = currentDestination == .supportHub || currentDestination == .staffSupport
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
                    title: "Điểm danh",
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
            .frame(maxWidth: .infinity, minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
                .sheet(isPresented: $router.showAddDeviceSheet) {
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

        case .ktvMonitor:
            if (user.isSpecialist && !user.isAdmin && !user.isHelpDesk && !user.isManager) || (user.isEndUser && !user.hasPermission("ACCESS_PERSONNEL")) {
                AccessRestrictedView(
                    title: "Giám Sát KTV Online Đã Bị Khóa",
                    message: "Tính năng giám sát KTV Online chỉ dành cho HelpDesk, Trưởng Cụm KTV và Cấp Quản lý.",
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
            if (user.isSpecialist && !user.isAdmin && !user.isHelpDesk && !user.isManager) || (user.isEndUser && !user.hasPermission("ACCESS_PERSONNEL")) {
                AccessRestrictedView(
                    title: "Lịch Trực Phân Ca Đã Bị Khóa",
                    message: "Lịch trực phân ca chỉ dành cho Kỹ thuật viên, HelpDesk và Cấp quản lý.",
                    onBack: { currentDestination = .home }
                )
            } else {
                ShiftScheduleView(
                    viewModel: shiftViewModel,
                    onBack: { currentDestination = .home }
                )
            }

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
            if user.isSuperAdmin {
                SuperAdminPortalView(authViewModel: authViewModel, onBack: { currentDestination = .home })
            } else {
                AccessRestrictedView(title: "Quản trị hệ thống", message: "Chỉ dành cho SuperAdmin.", onBack: { currentDestination = .home })
            }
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

