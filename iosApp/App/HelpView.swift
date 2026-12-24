import SwiftUI
import SafariServices
import WebKit

private struct SafariURLItem: Identifiable {
    let id = UUID()
    let url: URL
}

private struct AvailableGuideItem: Identifiable, Equatable {
    let id: String
    let code: String
    let title: String
    let htmlUrl: String
    let pdfUrl: String
}

private struct HelpRemoteWebView: UIViewRepresentable {
    let url: URL

    class Coordinator {
        var lastRequestedUrl: String = ""
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.allowsBackForwardNavigationGestures = true
        context.coordinator.lastRequestedUrl = url.absoluteString
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        // Chỉ tải lại khi prop `url` thực sự thay đổi (tránh vòng lặp reload khi server redirect hoặc bấm link #anchor)
        if context.coordinator.lastRequestedUrl != url.absoluteString {
            context.coordinator.lastRequestedUrl = url.absoluteString
            uiView.load(URLRequest(url: url))
        }
    }
}

// MARK: - MÀN HÌNH TRỢ GIÚP (HELP VIEW)
public struct HelpView: View {
    @ObservedObject var authViewModel: AuthViewModel
    var onBack: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedArticle: HelpArticle? = nil
    @State private var expandedCategories: [String: Bool] = [:]
    @State private var showFeedbackForm: Bool = false
    @State private var feedbackTitle: String = ""
    @State private var feedbackContent: String = ""
    @State private var isSendingFeedback: Bool = false
    @State private var feedbackMessage: String? = nil
    @State private var feedbackError: Bool = false
    @State private var safariItem: SafariURLItem? = nil
    @State private var selectedRoleFilter: String = "ADMIN"
    @State private var helpDeskRoleFilter: String = "HELPDESK"
    @State private var openingGuide: String? = nil
    @State private var guideError: String? = nil
    @State private var showOfflineSummary: Bool = false
    @State private var embedUrl: URL? = nil
    @State private var embedLoading: Bool = false
    @State private var embedError: String? = nil
    @State private var availableGuides: [AvailableGuideItem] = []
    @State private var portalSignedUrl: String? = nil

    private func loadEmbeddedGuide(fileName: String? = nil) {
        guard !normRole.isEmpty else {
            showOfflineSummary = true
            return
        }
        let token = authViewModel.currentIdToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            embedError = "Vui lòng đăng nhập lại để xem tài liệu trực quan."
            return
        }
        embedLoading = true
        embedError = nil
        let base = ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let query: String
        if let f = fileName, !f.isEmpty, let enc = f.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            query = "?file=\(enc)"
        } else {
            query = ""
        }
        guard let reqUrl = URL(string: "\(base)/api/guides/access\(query)") else {
            embedLoading = false
            return
        }
        var request = URLRequest(url: reqUrl)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                self.embedLoading = false
                if let error = error {
                    self.embedError = error.localizedDescription
                    return
                }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 500
                guard (200...299).contains(status),
                      let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let relUrl = json["url"] as? String else {
                    self.embedError = "Không thể tải tài liệu trực quan (HTTP \(status))."
                    return
                }
                let resolveFull: (String) -> String = { rel in
                    rel.hasPrefix("http") ? rel : "\(base)\(rel)"
                }
                if let target = URL(string: resolveFull(relUrl)) {
                    self.embedUrl = target
                }
                if let pUrl = json["portalUrl"] as? String, !pUrl.isEmpty {
                    self.portalSignedUrl = resolveFull(pUrl)
                }
                if let arr = json["availableGuides"] as? [[String: Any]] {
                    self.availableGuides = arr.compactMap { item in
                        guard let code = item["code"] as? String,
                              let title = item["title"] as? String,
                              let hUrl = item["htmlUrl"] as? String else { return nil }
                        let pUrl = (item["pdfUrl"] as? String) ?? ""
                        return AvailableGuideItem(
                            id: code,
                            code: code,
                            title: title,
                            htmlUrl: resolveFull(hUrl),
                            pdfUrl: pUrl.isEmpty ? "" : resolveFull(pUrl)
                        )
                    }
                }
            }
        }.resume()
    }

    private let allCategories = HelpRepository.getHelpCategories()

    private var normRole: String {
        guard let user = authViewModel.currentUser else { return "" }
        if user.isSuperAdmin || user.isAdmin { return "ADMIN" }
        if user.isHelpDesk { return "HELPDESK" }
        if user.isWarehouse { return "WAREHOUSE" }
        if user.isSpecialist { return "SPECIALIST" }
        if user.isManager { return "MANAGER" }
        if user.isTechnician { return "TECH" }
        if user.isDeptStaff { return "DEPT_STAFF" }

        let r = user.role.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        switch r {
        case "SUPER_ADMIN", "SUPERADMIN", "ADMIN", "DEVELOPER", "QUANTRI", "QUANTRIVIEN": return "ADMIN"
        case "HELPDESK", "HELP_DESK", "HD": return "HELPDESK"
        case "WAREHOUSE", "KHO", "THUKHO", "QUANLYKHO": return "WAREHOUSE"
        case "SPECIALIST", "CHUYENVIEN", "CHUYEN_VIEN": return "SPECIALIST"
        case "MANAGER", "QUANLY", "PHONGBAN", "LEADER", "TRUONGPHONG", "PHOPHONG": return "MANAGER"
        case "TECHNICIAN", "KYTHUAT", "KYTHUATVIEN", "KTV", "KY_THUAT", "TECH", "INCIDENT_HANDLER": return "TECH"
        case "DEPT_STAFF", "NHANVIEN_PHONGBAN", "NV_PHONGBAN", "PHONGBAN_STAFF": return "DEPT_STAFF"
        case "STAFF", "NHANVIEN", "USER", "EMPLOYEE": return "STAFF"
        default: return user.isStaff ? "STAFF" : ""
        }
    }

    // Chỉ Quản trị viên (Admin / Super Admin) mới có quyền lọc xem tài liệu của các vai trò khác
    private var isAdminOnly: Bool {
        return normRole == "ADMIN"
    }

    private var isHelpDeskOrMgr: Bool {
        return normRole == "HELPDESK" || normRole == "MANAGER"
    }

    private var visualManualSpec: (code: String, base: String) {
        let activeRole = isAdminOnly ? selectedRoleFilter : (isHelpDeskOrMgr ? helpDeskRoleFilter : normRole)
        switch activeRole {
        case "ADMIN", "ALL": return ("HDSD-05", "HDSD_05_Quan_Tri_Admin")
        case "HELPDESK", "MANAGER": return ("HDSD-04", "HDSD_04_Dieu_Phoi_HelpDesk")
        case "TECH", "WAREHOUSE": return ("HDSD-02", "HDSD_02_Ky_Thuat_Vien_KTV")
        case "SPECIALIST": return ("HDSD-03", "HDSD_03_Chuyen_Vien_Email")
        default: return ("HDSD-01", "HDSD_01_Nguoi_Dung_Don_Vi")
        }
    }

    private func openSecureGuide(fileName: String) {
        guard !normRole.isEmpty else { return }
        let token = authViewModel.currentIdToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            guideError = "Vui lòng đăng nhập lại để xem tài liệu."
            return
        }
        openingGuide = fileName
        guideError = nil
        let base = ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let encoded = fileName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? fileName
        guard let url = URL(string: "\(base)/api/guides/access?file=\(encoded)") else {
            openingGuide = nil
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                self.openingGuide = nil
                if let error = error {
                    self.guideError = error.localizedDescription
                    return
                }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 500
                guard (200...299).contains(status),
                      let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let relUrl = json["url"] as? String else {
                    self.guideError = "Không đủ quyền truy cập tài liệu này (HTTP \(status))."
                    return
                }
                let fullUrlStr = relUrl.hasPrefix("http") ? relUrl : "\(base)\(relUrl)"
                if let target = URL(string: fullUrlStr) {
                    self.safariItem = SafariURLItem(url: target)
                }
            }
        }.resume()
    }

    private var filteredCategories: [HelpCategory] {
        if normRole.isEmpty {
            return allCategories.filter { $0.targetRoles.contains("PUBLIC") }
        }
        if isAdminOnly {
            if selectedRoleFilter == "ALL" {
                return allCategories
            }
            return allCategories.filter { cat in
                cat.targetRoles.contains("PUBLIC") || cat.targetRoles.contains(selectedRoleFilter)
            }
        }
        if isHelpDeskOrMgr {
            return allCategories.filter { cat in
                cat.targetRoles.contains("PUBLIC") || cat.targetRoles.contains(helpDeskRoleFilter)
            }
        }
        return allCategories.filter { cat in
            cat.targetRoles.contains("PUBLIC") || cat.targetRoles.contains(normRole)
        }
    }

    public init(authViewModel: AuthViewModel, onBack: @escaping () -> Void) {
        self.authViewModel = authViewModel
        self.onBack = onBack
    }

    public var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.appBackground.ignoresSafeArea()

                VStack(spacing: 0) {
                    // TOP BAR TRÀN TAI THỎ VỚI SAFE AREA
                    VStack(spacing: 0) {
                        Color.clear.frame(height: SafeAreaHelper.top(geometry))

                        HStack(spacing: 12) {
                            Button(action: {
                                if selectedArticle != nil {
                                    selectedArticle = nil
                                } else {
                                    onBack()
                                }
                            }) {
                                Image(systemName: "arrow.left")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(width: 40, height: 40)
                            }

                            Text(selectedArticle?.title ?? "Cẩm nang trợ giúp")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundColor(.white)
                                .lineLimit(1)

                            Spacer()

                            if !normRole.isEmpty {
                                Button(action: {
                                    selectedArticle = nil
                                    showOfflineSummary.toggle()
                                }) {
                                    Text(showOfflineSummary ? "Trực quan" : "Offline")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(Color.white.opacity(0.18))
                                        .cornerRadius(7)
                                }

                                if !showOfflineSummary, let currentEmbed = embedUrl {
                                    Button(action: {
                                        safariItem = SafariURLItem(url: currentEmbed)
                                    }) {
                                        Image(systemName: "safari")
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundColor(.white)
                                            .frame(width: 34, height: 34)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 10)
                    }
                    .background(Color.appSecondaryDarkBlue)

                    // CONTENT
                    if !normRole.isEmpty && !showOfflineSummary {
                        VStack(spacing: 0) {
                            if availableGuides.count > 1 || portalSignedUrl != nil {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        ForEach(availableGuides) { g in
                                            let isActive = embedUrl?.absoluteString == g.htmlUrl
                                            Button(action: {
                                                if let u = URL(string: g.htmlUrl) { embedUrl = u }
                                            }) {
                                                Text("\(g.code) • \(g.title)")
                                                    .font(.system(size: 11.5, weight: isActive ? .bold : .medium))
                                                    .foregroundColor(isActive ? .white : Color.appTextPrimary)
                                                    .padding(.horizontal, 10)
                                                    .padding(.vertical, 6)
                                                    .background(isActive ? Color.appSecondaryDarkBlue : Color(.secondarySystemBackground))
                                                    .cornerRadius(8)
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 8)
                                                            .stroke(isActive ? Color.appSecondaryDarkBlue : Color.gray.opacity(0.25), lineWidth: 1)
                                                    )
                                            }
                                        }
                                        if let pStr = portalSignedUrl {
                                            let isPortal = embedUrl?.absoluteString == pStr
                                            Button(action: {
                                                if let u = URL(string: pStr) { embedUrl = u }
                                            }) {
                                                Text("📚 Cổng 6 quyển")
                                                    .font(.system(size: 11.5, weight: isPortal ? .bold : .medium))
                                                    .foregroundColor(isPortal ? .white : Color.appTextPrimary)
                                                    .padding(.horizontal, 10)
                                                    .padding(.vertical, 6)
                                                    .background(isPortal ? Color.appSecondaryDarkBlue : Color(.secondarySystemBackground))
                                                    .cornerRadius(8)
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 8)
                                                            .stroke(isPortal ? Color.appSecondaryDarkBlue : Color.gray.opacity(0.25), lineWidth: 1)
                                                    )
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                }
                                .background(Color.appBackground)
                                Divider()
                            }

                            if embedLoading {
                                VStack(spacing: 10) {
                                    Spacer()
                                    ProgressView()
                                    Text("Đang tải Hướng dẫn trực quan...")
                                        .font(.system(size: 13))
                                        .foregroundColor(Color.appTextSecondary)
                                    Spacer()
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            } else if let err = embedError {
                                VStack(spacing: 12) {
                                    Spacer()
                                    Text(err)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(.red)
                                        .multilineTextAlignment(.center)
                                        .padding(.horizontal, 20)
                                    HStack(spacing: 10) {
                                        Button(action: { loadEmbeddedGuide() }) {
                                            Text("Thử lại")
                                                .font(.system(size: 13, weight: .bold))
                                                .foregroundColor(.white)
                                                .padding(.horizontal, 16)
                                                .padding(.vertical, 8)
                                                .background(Color.appSecondaryDarkBlue)
                                                .cornerRadius(8)
                                        }
                                        Button(action: { showOfflineSummary = true }) {
                                            Text("Xem bản Offline")
                                                .font(.system(size: 13, weight: .bold))
                                                .foregroundColor(Color.appSecondaryDarkBlue)
                                                .padding(.horizontal, 14)
                                                .padding(.vertical, 8)
                                                .background(Color.appSecondaryDarkBlue.opacity(0.1))
                                                .cornerRadius(8)
                                        }
                                    }
                                    Spacer()
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            } else if let targetUrl = embedUrl {
                                HelpRemoteWebView(url: targetUrl)
                                    .id(targetUrl.absoluteString)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }
                        .onAppear {
                            if embedUrl == nil && !embedLoading {
                                loadEmbeddedGuide()
                            }
                        }
                    } else if let article = selectedArticle {
                        HelpArticleWebView(htmlContent: article.htmlContent, isDark: colorScheme == .dark)
                    } else {
                        ScrollView {
                            VStack(spacing: 14) {
                                // Header Card
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack(spacing: 12) {
                                        Image(systemName: "book.pages")
                                            .font(.system(size: 30))
                                            .foregroundColor(Color.appSecondaryDarkBlue)

                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack(spacing: 8) {
                                                Text("TÀI LIỆU HƯỚNG DẪN")
                                                    .font(.system(size: 15, weight: .bold))
                                                    .foregroundColor(Color.appTextPrimary)

                                                if !normRole.isEmpty {
                                                    let roleLabel: String = {
                                                        switch normRole {
                                                        case "ADMIN": return "Quản trị viên"
                                                        case "HELPDESK": return "HelpDesk"
                                                        case "WAREHOUSE": return "Quản lý Kho"
                                                        case "MANAGER": return "Quản lý"
                                                        case "TECH": return "Kỹ thuật viên"
                                                        case "SPECIALIST": return "Chuyên viên"
                                                        case "DEPT_STAFF": return "NV Phòng ban"
                                                        case "STAFF": return "NV Đơn vị"
                                                        default: return normRole
                                                        }
                                                    }()
                                                    Text(roleLabel)
                                                        .font(.system(size: 10, weight: .bold))
                                                        .foregroundColor(Color.appSecondaryDarkBlue)
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 2)
                                                        .background(Color.appSecondaryDarkBlue.opacity(0.12))
                                                        .cornerRadius(4)
                                                }
                                            }

                                            Text(isAdminOnly
                                                ? "Chế độ Admin — mặc định tài liệu Admin, có thể lọc vai trò"
                                                : (normRole.isEmpty
                                                   ? "Hướng dẫn đăng nhập & bảo mật tài khoản"
                                                   : "Tài liệu hiển thị riêng theo đúng vai trò của bạn"))
                                                .font(.system(size: 12))
                                                .foregroundColor(Color.appTextSecondary)
                                        }
                                        Spacer()
                                    }

                                    // Nút mở Tài liệu Trực quan (HTML dạng cây + PDF A4) theo đúng vai trò (Signed URL 15 phút)
                                    if !normRole.isEmpty {
                                        ScrollView(.horizontal, showsIndicators: false) {
                                            HStack(spacing: 8) {
                                                Button(action: {
                                                    openSecureGuide(fileName: "\(visualManualSpec.base).html")
                                                }) {
                                                    Text(openingGuide == "\(visualManualSpec.base).html" ? "Đang mở..." : "📖 HTML trực quan (\(visualManualSpec.code))")
                                                        .font(.system(size: 12, weight: .bold))
                                                        .foregroundColor(.white)
                                                        .padding(.horizontal, 12)
                                                        .padding(.vertical, 7)
                                                        .background(Color.appSecondaryDarkBlue)
                                                        .cornerRadius(8)
                                                }
                                                .disabled(openingGuide != nil)

                                                Button(action: {
                                                    openSecureGuide(fileName: "\(visualManualSpec.base).pdf")
                                                }) {
                                                    Text("📥 Tải PDF (A4)")
                                                        .font(.system(size: 12, weight: .bold))
                                                        .foregroundColor(Color(red: 0.75, green: 0.07, blue: 0.24))
                                                        .padding(.horizontal, 11)
                                                        .padding(.vertical, 7)
                                                        .background(Color(red: 1.0, green: 0.94, blue: 0.95))
                                                        .cornerRadius(8)
                                                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(red: 0.99, green: 0.64, blue: 0.69), lineWidth: 1))
                                                }
                                                .disabled(openingGuide != nil)

                                                if isHelpDeskOrMgr {
                                                    let hdBooks: [(label: String, file: String)] = [
                                                        ("HDSD-06 Trưởng cụm", "HDSD_06_Truong_Cum.html"),
                                                        ("HDSD-01 Đơn vị", "HDSD_01_Nguoi_Dung_Don_Vi.html"),
                                                        ("HDSD-02 KTV", "HDSD_02_Ky_Thuat_Vien_KTV.html"),
                                                        ("HDSD-03 Chuyên viên", "HDSD_03_Chuyen_Vien_Email.html")
                                                    ]
                                                    ForEach(hdBooks, id: \.file) { item in
                                                        Button(action: {
                                                            openSecureGuide(fileName: item.file)
                                                        }) {
                                                            Text(item.label)
                                                                .font(.system(size: 11.5, weight: .bold))
                                                                .foregroundColor(Color.appSecondaryDarkBlue)
                                                                .padding(.horizontal, 10)
                                                                .padding(.vertical, 7)
                                                                .background(Color.appSurfaceVariant)
                                                                .cornerRadius(8)
                                                        }
                                                        .disabled(openingGuide != nil)
                                                    }
                                                } else if !isAdminOnly && availableGuides.contains(where: { $0.code == "HDSD-06" }) {
                                                    Button(action: {
                                                        openSecureGuide(fileName: "HDSD_06_Truong_Cum.html")
                                                    }) {
                                                        Text("👑 HDSD-06 Trưởng cụm")
                                                            .font(.system(size: 11.5, weight: .bold))
                                                            .foregroundColor(Color.appSecondaryDarkBlue)
                                                            .padding(.horizontal, 10)
                                                            .padding(.vertical, 7)
                                                            .background(Color.appSurfaceVariant)
                                                            .cornerRadius(8)
                                                    }
                                                    .disabled(openingGuide != nil)
                                                }

                                                if isAdminOnly {
                                                    Button(action: {
                                                        openSecureGuide(fileName: "index.html")
                                                    }) {
                                                        Text("Cổng 6 quyển")
                                                            .font(.system(size: 11.5, weight: .bold))
                                                            .foregroundColor(Color.appTextPrimary)
                                                            .padding(.horizontal, 10)
                                                            .padding(.vertical, 7)
                                                            .background(Color.appSurfaceVariant)
                                                            .cornerRadius(8)
                                                    }
                                                    .disabled(openingGuide != nil)
                                                }
                                            }
                                        }
                                        if let gErr = guideError {
                                            Text("⚠️ \(gErr)")
                                                .font(.system(size: 11.5))
                                                .foregroundColor(.red)
                                        }
                                    }

                                    // Lọc vai trò cho Admin (Tất cả) hoặc HelpDesk/Quản lý (4 vai trò vận hành — khóa Admin)
                                    if isAdminOnly || isHelpDeskOrMgr {
                                        ScrollView(.horizontal, showsIndicators: false) {
                                            HStack(spacing: 8) {
                                                let filterOptions: [(key: String, label: String)] = isAdminOnly ? [
                                                    ("ADMIN", "Admin"),
                                                    ("HELPDESK", "HelpDesk"),
                                                    ("TECH", "KTV"),
                                                    ("SPECIALIST", "Chuyên viên"),
                                                    ("MANAGER", "Quản lý"),
                                                    ("WAREHOUSE", "Kho"),
                                                    ("DEPT_STAFF", "NV Phòng ban"),
                                                    ("STAFF", "NV Đơn vị"),
                                                    ("ALL", "Tất cả")
                                                ] : [
                                                    ("HELPDESK", "HelpDesk"),
                                                    ("MANAGER", "Quản lý"),
                                                    ("TECH", "KTV"),
                                                    ("SPECIALIST", "Chuyên viên"),
                                                    ("STAFF", "NV Đơn vị")
                                                ]
                                                let curFilter = isAdminOnly ? selectedRoleFilter : helpDeskRoleFilter
                                                ForEach(filterOptions, id: \.key) { opt in
                                                    let isSelected = curFilter == opt.key
                                                    Button(action: {
                                                        if isAdminOnly {
                                                            selectedRoleFilter = opt.key
                                                        } else {
                                                            helpDeskRoleFilter = opt.key
                                                        }
                                                    }) {
                                                        Text(opt.label)
                                                            .font(.system(size: 11.5, weight: isSelected ? .bold : .medium))
                                                            .foregroundColor(isSelected ? .white : Color.appTextPrimary)
                                                            .padding(.horizontal, 10)
                                                            .padding(.vertical, 5)
                                                            .background(isSelected ? Color.appSecondaryDarkBlue : Color.appSurfaceVariant)
                                                            .cornerRadius(14)
                                                    }
                                                }
                                            }
                                            .padding(.top, 4)
                                        }
                                    }
                                }
                                .padding(16)
                                .background(Color.appSurface)
                                .cornerRadius(12)
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.appCardBorder, lineWidth: 1))
                                .shadow(color: Color.black.opacity(0.04), radius: 2, y: 1)

                                // Categories List
                                ForEach(filteredCategories) { category in
                                    let isExpanded = expandedCategories[category.title] ?? category.defaultExpanded

                                    VStack(spacing: 0) {
                                        Button(action: {
                                            withAnimation(.easeInOut(duration: 0.2)) {
                                                expandedCategories[category.title] = !isExpanded
                                            }
                                        }) {
                                            HStack(spacing: 12) {
                                                Image(systemName: category.iconName)
                                                    .font(.system(size: 18))
                                                    .foregroundColor(Color.appSecondaryDarkBlue)
                                                    .frame(width: 24, height: 24)

                                                Text(category.title)
                                                    .font(.system(size: 14, weight: .bold))
                                                    .foregroundColor(Color.appTextPrimary)
                                                    .multilineTextAlignment(.leading)

                                                Spacer()

                                                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                                    .font(.system(size: 13, weight: .semibold))
                                                    .foregroundColor(Color.appTextSecondary)
                                            }
                                            .padding(16)
                                        }

                                        if isExpanded {
                                            Divider()
                                                .background(Color.appCardBorder)
                                                .padding(.horizontal, 16)

                                            VStack(spacing: 8) {
                                                ForEach(category.articles) { article in
                                                    Button(action: { selectedArticle = article }) {
                                                        HStack(spacing: 8) {
                                                            Text(article.title)
                                                                .font(.system(size: 13, weight: .medium))
                                                                .foregroundColor(Color.dynamic(light: "#0369A1", dark: "#38BDF8"))
                                                                .multilineTextAlignment(.leading)
                                                            Spacer()
                                                            Image(systemName: "chevron.right")
                                                                .font(.system(size: 12, weight: .semibold))
                                                                .foregroundColor(Color.dynamic(light: "#0369A1", dark: "#38BDF8"))
                                                        }
                                                        .padding(.vertical, 10)
                                                        .padding(.horizontal, 12)
                                                        .background(Color.appSurfaceVariant)
                                                        .cornerRadius(8)
                                                    }
                                                }
                                            }
                                            .padding(16)
                                        }
                                    }
                                    .background(Color.appSurface)
                                    .cornerRadius(12)
                                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.appCardBorder, lineWidth: 1))
                                    .shadow(color: Color.black.opacity(0.03), radius: 2, y: 1)
                                }

                                // Gửi phản hồi / Hỗ trợ
                                VStack(spacing: 10) {
                                    Button(action: {
                                        showFeedbackForm = true
                                    }) {
                                        HStack {
                                            Image(systemName: "envelope.fill")
                                                .foregroundColor(Color.appPrimaryPink)
                                            Text("Gửi phản hồi / Báo lỗi kỹ thuật")
                                                .font(.system(size: 13.5, weight: .bold))
                                                .foregroundColor(Color.appTextPrimary)
                                            Spacer()
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 12))
                                                .foregroundColor(Color.appTextSecondary)
                                        }
                                        .padding()
                                        .frame(maxWidth: .infinity)
                                        .background(Color.appSurface)
                                        .cornerRadius(12)
                                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.appCardBorder, lineWidth: 1))
                                    }

                                    Text("Phiên bản ứng dụng v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.5.7") (Build \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "157"))")
                                        .font(.system(size: 11.5))
                                        .foregroundColor(Color.appTextSecondary)
                                        .padding(.top, 4)
                                }
                                .padding(.top, 6)
                            }
                            .padding(16)
                        }
                    }
                }
            }
            .ignoresSafeArea(edges: .top)
        }
        .onAppear {
            if normRole == "MANAGER" {
                helpDeskRoleFilter = "MANAGER"
            }
        }
        .sheet(isPresented: $showFeedbackForm) {
            feedbackSheet
        }
        .sheet(item: $safariItem) { item in
            SafariView(url: item.url)
        }
    }

    // MARK: - Feedback Form
    private var feedbackSheet: some View {
        NavigationView {
            Form {
                Section(header: Text("Nội dung phản hồi")) {
                    TextField("Tiêu đề", text: $feedbackTitle)
                    TextEditor(text: $feedbackContent)
                        .frame(height: 154)
                }

                if let msg = feedbackMessage {
                    Text(msg)
                        .foregroundColor(feedbackError ? .red : .green)
                        .font(.system(size: 13))
                }
            }
            .navigationTitle("Gửi Phản Hồi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Hủy") {
                        showFeedbackForm = false
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(isSendingFeedback ? "Đang gửi..." : "Gửi") {
                        sendFeedback()
                    }
                    .disabled(feedbackTitle.isEmpty || feedbackContent.isEmpty || isSendingFeedback)
                }
            }
        }
    }

    // MARK: - API Gửi Feedback
    private func sendFeedback() {
        guard !feedbackTitle.isEmpty, !feedbackContent.isEmpty else { return }

        isSendingFeedback = true
        let companyId = authViewModel.currentCompanyId
        let urlString = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/feedback"

        guard let url = URL(string: urlString) else {
            self.feedbackMessage = "Lỗi URL"
            self.feedbackError = true
            self.isSendingFeedback = false
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !authViewModel.currentIdToken.isEmpty {
            request.setValue("Bearer \(authViewModel.currentIdToken)", forHTTPHeaderField: "Authorization")
        }

        let body: [String: Any] = [
            "fields": [
                "title": ["stringValue": feedbackTitle],
                "content": ["stringValue": feedbackContent],
                "timestamp": ["timestampValue": ISO8601DateFormatter().string(from: Date())],
                "userEmail": ["stringValue": authViewModel.currentUser?.email ?? "unknown"]
            ]
        ]

        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                self.isSendingFeedback = false
                if let error = error {
                    self.feedbackError = true
                    self.feedbackMessage = "Lỗi: \(error.localizedDescription)"
                    return
                }
                if let httpRes = response as? HTTPURLResponse, (200...299).contains(httpRes.statusCode) {
                    self.feedbackError = false
                    self.feedbackMessage = "Gửi phản hồi thành công!"
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        self.showFeedbackForm = false
                        self.feedbackTitle = ""
                        self.feedbackContent = ""
                        self.feedbackMessage = nil
                    }
                } else {
                    self.feedbackError = true
                    self.feedbackMessage = "Gửi thất bại. Vui lòng thử lại sau."
                }
            }
        }.resume()
    }
}

// MARK: - Safari View
fileprivate struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: UIViewControllerRepresentableContext<SafariView>) -> SFSafariViewController {
        return SFSafariViewController(url: url)
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: UIViewControllerRepresentableContext<SafariView>) {
    }
}

// MARK: - Enhanced WebView with Dark Mode Support
fileprivate struct HelpArticleWebView: UIViewRepresentable {
    let htmlContent: String
    let isDark: Bool

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        let bgColorHex = isDark ? "#0F172A" : "#FFFFFF"
        let textColorHex = isDark ? "#F8FAFC" : "#0F172A"
        let subTextHex = isDark ? "#CBD5E1" : "#334155"
        let h3ColorHex = isDark ? "#60A5FA" : "#002A8F"
        let h4ColorHex = isDark ? "#93C5FD" : "#0369A1"
        let cardBorderHex = isDark ? "#334155" : "#E2E8F0"
        let cardBgHex = isDark ? "#1E293B" : "#F8FAFC"
        let heroBgHex = isDark ? "#172554" : "#EFF6FF"
        let heroBorderHex = isDark ? "#1D4ED8" : "#BFDBFE"
        let tableHeaderBg = isDark ? "#1E293B" : "#F1F5F9"

        let htmlHeader = """
        <!DOCTYPE html>
        <html>
        <head>
            <meta http-equiv="Content-Type" content="text/html; charset=UTF-8">
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=3.0, user-scalable=yes">
            <style>
                html, body {
                    margin: 0;
                    padding: 0;
                    width: 100%;
                    min-height: 100%;
                    background-color: \(bgColorHex);
                    -webkit-text-size-adjust: 100%;
                }
                body {
                    font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif;
                    padding: 16px 16px 80px 16px;
                    color: \(textColorHex);
                    font-size: 14px;
                    line-height: 1.6;
                    box-sizing: border-box;
                    word-break: normal;
                    overflow-wrap: break-word;
                }
                .doc-hero {
                    background-color: \(heroBgHex);
                    border: 1px solid \(heroBorderHex);
                    border-left: 4px solid \(h3ColorHex);
                    border-radius: 10px;
                    padding: 12px 14px;
                    margin-bottom: 14px;
                }
                .doc-hero h3 {
                    color: \(h3ColorHex);
                    font-size: 15.5px;
                    font-weight: 800;
                    border-bottom: none;
                    padding-bottom: 0;
                    margin: 0 0 4px 0;
                }
                .doc-sub {
                    margin: 0;
                    font-size: 12.5px;
                    color: \(subTextHex);
                }
                .p-tag {
                    display: inline-block;
                    padding: 2px 8px;
                    margin-right: 5px;
                    margin-top: 3px;
                    border-radius: 999px;
                    font-size: 10.5px;
                    font-weight: bold;
                }
                h3 {
                    color: \(h3ColorHex);
                    font-size: 16px;
                    border-bottom: 2px solid \(h3ColorHex);
                    padding-bottom: 6px;
                    margin-top: 0;
                    margin-bottom: 12px;
                }
                h4 {
                    color: \(h4ColorHex);
                    font-size: 14.5px;
                    margin-top: 14px;
                    margin-bottom: 6px;
                }
                p, li {
                    font-size: 13.5px;
                    color: \(subTextHex);
                }
                ol, ul {
                    padding-left: 20px;
                    margin-bottom: 10px;
                }
                li {
                    margin-bottom: 6px;
                }
                b, strong {
                    color: \(textColorHex);
                }
                i, em {
                    color: \(subTextHex);
                }
                table.step-table {
                    border-collapse: separate;
                    border-spacing: 0 8px;
                    width: 100%;
                    margin: 6px 0 12px 0;
                }
                table.step-table td {
                    border: none;
                    padding: 0;
                    vertical-align: top;
                }
                .step-num-cell {
                    width: 32px;
                    padding-top: 2px;
                }
                .step-num {
                    width: 24px;
                    height: 24px;
                    border-radius: 999px;
                    background-color: #002a8f;
                    color: #ffffff;
                    font-size: 12px;
                    font-weight: bold;
                    text-align: center;
                    line-height: 24px;
                }
                .step-body-cell {
                    background-color: \(cardBgHex);
                    border: 1px solid \(cardBorderHex);
                    border-radius: 8px;
                    padding: 10px 12px;
                }
                .step-desc {
                    font-size: 13px;
                    color: \(subTextHex);
                    line-height: 1.5;
                    margin-top: 4px;
                }
                table.data-table {
                    border-collapse: collapse;
                    width: 100%;
                    margin: 12px 0;
                    font-size: 12.5px;
                }
                table.data-table th {
                    background-color: \(tableHeaderBg);
                    color: \(textColorHex);
                    font-weight: bold;
                    text-align: left;
                    border: 1px solid \(cardBorderHex);
                    padding: 7px 9px;
                }
                table.data-table td {
                    border: 1px solid \(cardBorderHex);
                    padding: 7px 9px;
                    color: \(subTextHex);
                }
                .badge {
                    display: inline-block;
                    padding: 2px 7px;
                    font-size: 11px;
                    font-weight: bold;
                    border-radius: 4px;
                }
                .badge-primary { background-color: #e0f2fe; color: #0369a1; border: 1px solid #bae6fd; }
                .badge-success { background-color: #dcfce7; color: #15803d; border: 1px solid #bbf7d0; }
                .badge-danger { background-color: #fee2e2; color: #b91c1c; border: 1px solid #fecaca; }
                .badge-warning { background-color: #fef3c7; color: #b45309; border: 1px solid #fde68a; }
                .badge-purple { background-color: #f3e8ff; color: #7e22ce; border: 1px solid #e9d5ff; }
                .badge-dark { background-color: #0f172a; color: #ffffff; }
                .badge-blue { background-color: #002a8f; color: #ffffff; }
                .callout {
                    background-color: \(isDark ? "#1E3A5F" : "#F0F9FF");
                    border-left: 4px solid #0284c7;
                    padding: 10px 14px;
                    margin: 12px 0;
                    border-radius: 0 6px 6px 0;
                    color: \(isDark ? "#E0F2FE" : "#0C4A6E");
                }
                .callout-warning {
                    background-color: \(isDark ? "#3B2D14" : "#FFFBEB");
                    border-left: 4px solid #f59e0b;
                    padding: 10px 14px;
                    margin: 12px 0;
                    border-radius: 0 6px 6px 0;
                    color: \(isDark ? "#FEF3C7" : "#78350F");
                }
                .callout-danger {
                    background-color: \(isDark ? "#450A0A" : "#FEF2F2");
                    border-left: 4px solid #dc2626;
                    padding: 10px 14px;
                    margin: 12px 0;
                    border-radius: 0 6px 6px 0;
                    color: \(isDark ? "#FECACA" : "#7F1D1D");
                }
                code {
                    background-color: \(isDark ? "#334155" : "#F1F5F9");
                    color: \(isDark ? "#FDA4AF" : "#e11d48");
                    padding: 2px 5px;
                    font-family: Menlo, Monaco, monospace;
                    font-size: 12px;
                    font-weight: bold;
                    border-radius: 4px;
                }
                div[style*="background: #ffffff"], div[style*="background:#ffffff"] {
                    background-color: \(cardBgHex) !important;
                    border-color: \(cardBorderHex) !important;
                }
                div[style*="background: #f8faff"], div[style*="background:#f8faff"] {
                    background-color: \(isDark ? "#1E293B" : "#F8FAFF") !important;
                }
                div[style*="background: #f0fdfa"], div[style*="background:#f0fdfa"] {
                    background-color: \(isDark ? "#042F2E" : "#F0FDFA") !important;
                }
                div[style*="background: #fffbeb"], div[style*="background:#fffbeb"] {
                    background-color: \(isDark ? "#451A03" : "#FFFBEB") !important;
                }
                div[style*="background: #fff1f2"], div[style*="background:#fff1f2"] {
                    background-color: \(isDark ? "#4C0519" : "#FFF1F2") !important;
                }
            </style>
        </head>
        <body>
        """
        let htmlFooter = "</body></html>"
        uiView.loadHTMLString(htmlHeader + htmlContent + htmlFooter, baseURL: nil)
    }
}


// MARK: - HELP REPOSITORY & MODELS
public struct HelpArticle: Identifiable {
    public let id: String
    public let title: String
    public let htmlContent: String

    public init(id: String, title: String, htmlContent: String) {
        self.id = id
        self.title = title
        self.htmlContent = htmlContent
    }
}

public struct HelpCategory: Identifiable {
    public var id: String { title }
    public let title: String
    public let iconName: String
    public let defaultExpanded: Bool
    public let targetRoles: [String]
    public let articles: [HelpArticle]

    public init(title: String, iconName: String, defaultExpanded: Bool = false, targetRoles: [String] = [], articles: [HelpArticle]) {
        self.title = title
        self.iconName = iconName
        self.defaultExpanded = defaultExpanded
        self.targetRoles = targetRoles
        self.articles = articles
    }
}

public struct HelpRepository {
    public static func getHelpCategories() -> [HelpCategory] {
        return [
            HelpCategory(
                title: "Đăng Nhập, Tài Khoản & Bảo Mật",
                iconName: "person.badge.key.fill",
                defaultExpanded: true,
                targetRoles: ["PUBLIC"],
                articles: [
                    HelpArticle(
                        id: "auth_login",
                        title: "1.1. Đăng nhập, Đổi mật khẩu & Quên mật khẩu",
                        htmlContent: "<div class=\"doc-hero\"><h3>ĐĂNG NHẬP, ĐỔI MẬT KHẨU & CẤP LẠI MẬT KHẨU</h3><p class=\"doc-sub\">Hướng dẫn thao tác chính xác từng bước truy cập tài khoản và tự đổi mật khẩu trên cả 4 nền tảng.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><table class=\"step-table\" border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tr><td class=\"step-num-cell\"><div class=\"step-num\">1</div></td><td class=\"step-body-cell\"><b>Đăng nhập vào hệ thống</b><div class=\"step-desc\">Mở cổng Web nội bộ (hoặc phần mềm <b>IT Service & Assets</b> trên Windows / Android / iOS). Nhập <b>Email công ty</b> (hệ thống cũng hỗ trợ nhập <b>Mã nhân viên</b> hoặc <b>Số điện thoại</b> đã khai báo) và <b>Mật khẩu</b> → bấm nút <b>Đăng nhập</b>.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">2</div></td><td class=\"step-body-cell\"><b>Đổi mật khẩu trên Web / Desktop (khuyến nghị ngay lần đầu)</b><div class=\"step-desc\">Vào <b>Menu bên trái (góc dưới) → Hồ sơ & Tài khoản</b> (tài khoản Admin là <b>Cài đặt hệ thống</b>) → chọn tab <b>Hồ sơ cá nhân</b> → cuộn xuống mục <b>Đổi mật khẩu</b> → nhập đủ 3 ô: <i>Mật khẩu hiện tại</i>, <i>Mật khẩu mới</i> (tối thiểu 6 ký tự), <i>Xác nhận mật khẩu mới</i> → bấm <b>Lưu thay đổi</b>.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">3</div></td><td class=\"step-body-cell\"><b>Đổi mật khẩu & cập nhật SĐT trên Android / iOS</b><div class=\"step-desc\">Tại tab đáy <b>Trang chủ</b> → bấm biểu tượng <b>Menu (⋮ / bánh răng)</b> ở góc trên bên phải → chọn <b>Đổi mật khẩu tài khoản</b> → điền 3 ô mật khẩu → bấm <b>Xác nhận đổi</b>. Để sửa họ tên hoặc SĐT, bấm biểu tượng <b>bút chì ✏️</b> ngay trên thẻ hồ sơ ở màn hình Trang chủ.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">4</div></td><td class=\"step-body-cell\"><b>Xử lý khi quên mật khẩu</b><div class=\"step-desc\">Tại màn hình <b>Đăng nhập</b> → bấm <b>Quên mật khẩu</b> để gửi yêu cầu đến Quản trị viên. Khi Admin thực hiện lệnh <b>Đặt lại mật khẩu</b>, mật khẩu mới sẽ được hệ thống tự động gửi thẳng vào hộp thư <b>Email M365</b> của bạn.</div></td></tr></table><div class=\"callout\"><b>💡 Lưu ý khi Web có bản nâng cấp mới:</b> Nhấn tổ hợp phím <code>Ctrl + F5</code> trên trình duyệt để xóa bộ nhớ đệm cũ và tải ngay giao diện mới nhất.</div>"
                    ),
                    HelpArticle(
                        id: "auth_security",
                        title: "1.2. Bố cục Trang chủ, Bật âm thanh TTS/Micro & Thiết bị chính chủ",
                        htmlContent: "<div class=\"doc-hero\"><h3>LÀM QUEN BÀN LÀM VIỆC & CẤP QUYỀN BẢO MẬT</h3><p class=\"doc-sub\">Cách đọc màn hình Trang chủ, bật quyền âm thanh cảnh báo/gọi thoại và quy định thiết bị chính chủ.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><table class=\"step-table\" border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tr><td class=\"step-num-cell\"><div class=\"step-num\">1</div></td><td class=\"step-body-cell\"><b>Bố cục Trang chủ trên Web / Desktop</b><div class=\"step-desc\">Vào <b>Menu trái → Trang chủ</b>: ngay dưới thanh chào mừng gồm <b>2 biểu đồ chính</b> (<i>Xu hướng hỗ trợ 7 ngày</i> bên trái và <i>Biểu đồ tròn Trạng thái / SLA</i> bên phải) cùng <b>3 thẻ phân tích điều hành</b> phía dưới (<i>Kênh tiếp nhận</i>, <i>Top đơn vị phát sinh</i>, <i>Hiệu suất xử lý IT</i>). Mọi số liệu đều tự lọc theo đúng phạm vi vai trò của bạn.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">2</div></td><td class=\"step-body-cell\"><b>Cấp quyền Thông báo & Microphone (để nghe TTS và gọi In-App)</b><div class=\"step-desc\"><b>Trên Web (Chrome/Edge):</b> Bấm biểu tượng <b>ổ khóa / cài đặt trang</b> bên trái thanh địa chỉ URL → chuyển <b>Thông báo (Notifications)</b>, <b>Âm thanh (Sound)</b> và <b>Micrô (Microphone)</b> sang <b>Cho phép (Allow)</b> → tải lại trang.<br/><b>Trên Android / iOS:</b> Vào <i>Cài đặt điện thoại → Ứng dụng → IT Service & Assets → Quyền</i> → bật <b>Thông báo</b>, <b>Micro</b>, <b>Camera</b> (quét QR) và <b>Vị trí (GPS)</b> nếu có chấm công/di chuyển.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">3</div></td><td class=\"step-body-cell\"><b>Quy tắc Thiết bị chính chủ (Device Binding) trên điện thoại</b><div class=\"step-desc\">Các tài khoản có chức năng <b>Chấm công GPS</b> sẽ tự động gắn định danh vào chiếc điện thoại đầu tiên bạn đăng nhập chấm công. Khi thay điện thoại mới, app sẽ báo <i>Thiết bị không khớp</i> — hãy báo Quản trị viên vào <b>Quản lý nhân sự</b> để thực hiện <b>Mở khóa thiết bị</b> cho tài khoản của bạn.</div></td></tr></table><div class=\"callout-warning\"><b>🔒 Cô lập dữ liệu theo vai trò:</b> Menu bên trái, danh sách phiếu hỗ trợ, danh sách thiết bị, báo cáo và mục lục tài liệu HDSD chỉ hiển thị đúng phần việc được phân công cho tài khoản của bạn.</div>"
                    ),
                ]
            ),
            HelpCategory(
                title: "Nghiệp Vụ Nhân Viên Đơn Vị / Siêu Thị",
                iconName: "building.2.fill",
                defaultExpanded: true,
                targetRoles: ["STAFF"],
                articles: [
                    HelpArticle(
                        id: "staff_create_ticket",
                        title: "2.1. Gửi yêu cầu hỗ trợ sự cố IT (Web / App / Email)",
                        htmlContent: "<div class=\"doc-hero\"><h3>QUY TRÌNH TẠO PHIẾU YÊU CẦU HỖ TRỢ IT</h3><p class=\"doc-sub\">Hướng dẫn chính xác từng nút bấm để báo lỗi phần cứng, phần mềm POS/MMS hoặc đường truyền mạng về bộ phận IT.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Menu trái → <b>Hỗ trợ trực tuyến</b> → bấm nút đỏ <b>+ Gửi Yêu Cầu Hỗ Trợ</b> (góc trên phải)</div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Tab đáy <b>Trang chủ</b> → bấm nút nhanh <b>Gửi hỗ trợ</b> (hoặc tab đáy <b>Hỗ trợ</b> → bấm nút <b>+</b>)</div></div><table class=\"step-table\" border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tr><td class=\"step-num-cell\"><div class=\"step-num\">1</div></td><td class=\"step-body-cell\"><b>Nhập Tiêu đề sự cố ngắn gọn, rõ vị trí & phần mềm</b><div class=\"step-desc\">Ghi rõ đối tượng bị lỗi trong ô <b>Tiêu đề</b>. Ví dụ chuẩn: <code>Máy POS quầy 03 không in được bill</code> hoặc <code>Lỗi khóa user MMS ngành hàng TPTS</code>. Tránh viết chung chung như <i>\"Hỗ trợ giúp\"</i> gây chậm phân tuyến.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">2</div></td><td class=\"step-body-cell\"><b>Chọn Phân loại sự cố & Mức độ ưu tiên</b><div class=\"step-desc\">Chọn đúng nhóm lỗi (<i>Phần cứng / Phần mềm / Mạng & Internet / Khác</i>) và mức ưu tiên: <b>Bình thường</b> (lỗi lẻ không gián đoạn bán hàng), <b>Cao</b> (ảnh hưởng 1 quầy/nghiệp vụ), <b>Khẩn cấp</b> (ngừng toàn bộ thanh toán/mất mạng toàn siêu thị).</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">3</div></td><td class=\"step-body-cell\"><b>Chọn Thiết bị gặp lỗi & Đính kèm ảnh chụp hiện trường</b><div class=\"step-desc\">Nếu lỗi liên quan đến thiết bị cụ thể, chọn đúng máy trong ô <b>Thiết bị liên quan</b>. Bấm biểu tượng <b>📎 / Chụp ảnh</b> để đính kèm ảnh màn hình báo lỗi hoặc ảnh tem QR trên thân máy → bấm <b>Gửi yêu cầu</b>.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">4</div></td><td class=\"step-body-cell\"><b>Trường hợp gửi qua Email nội bộ (M365)</b><div class=\"step-desc\">Nếu không mở được ứng dụng, soạn email mô tả lỗi kèm ảnh đính kèm gửi về hộp thư hỗ trợ IT của công ty. Hệ thống tự tạo mã phiếu dạng <code>#EML-...</code>; mọi câu trả lời của IT sẽ tự động gửi lại đúng chuỗi email đó (bạn chỉ cần <b>Reply</b> để trao đổi tiếp).</div></td></tr></table><div class=\"callout\"><b>💡 Mẹo rút ngắn thời gian xử lý:</b> Với lỗi phần mềm, luôn ghi rõ <b>tên ứng dụng</b> (TOPOS, MMS, SAP, Email...) và chụp toàn màn hình hộp thoại báo lỗi kèm mã số quầy/user.</div>"
                    ),
                    HelpArticle(
                        id: "staff_track_call",
                        title: "2.2. Theo dõi tiến độ, Chat, Gọi In-App & Xem lộ trình KTV",
                        htmlContent: "<div class=\"doc-hero\"><h3>THEO DÕI TIẾN ĐỘ, TRAO ĐỔI & GỌI ĐÀM THOẠI IN-APP</h3><p class=\"doc-sub\">Cách kiểm tra phiếu đang ở bước nào, gọi thoại miễn phí cho IT và theo dõi KTV di chuyển tới siêu thị.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Menu trái → <b>Hỗ trợ trực tuyến</b> → chọn bộ lọc <b>Đang mở</b> → nhấp vào phiếu cần theo dõi</div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Tab đáy <b>Hỗ trợ</b> → chọn tab <b>Đang mở</b> → chạm vào phiếu sự cố</div></div><table class=\"step-table\" border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tr><td class=\"step-num-cell\"><div class=\"step-num\">1</div></td><td class=\"step-body-cell\"><b>Đọc trạng thái xử lý theo thời gian thực</b><div class=\"step-desc\">Trên đầu mỗi phiếu hiển thị đúng bước hiện tại: <span class=\"badge badge-warning\">Chờ tiếp nhận</span> (HelpDesk đang tiếp nhận) → <span class=\"badge badge-primary\">Đã điều phối</span> (đã gán KTV/Chuyên viên) → <span class=\"badge badge-blue\">Đang xử lý</span> (hiện rõ <b>💻 Xử lý từ xa</b> hoặc <b>🛵 Di chuyển đến đơn vị</b>) → <span class=\"badge badge-purple\">Chờ nghiệm thu</span> → <span class=\"badge badge-success\">Đã đóng</span>.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">2</div></td><td class=\"step-body-cell\"><b>Nhắn tin & bổ sung hình ảnh trong khung hội thoại</b><div class=\"step-desc\">Ở khung nhập phía dưới màn hình chi tiết phiếu, gõ thêm thông tin phản hồi hoặc bấm biểu tượng <b>🖼️ Đính kèm ảnh</b> để gửi hình chụp mới nhất (hỗ trợ tối đa theo dung lượng hệ thống quy định) → bấm <b>Gửi</b>.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">3</div></td><td class=\"step-body-cell\"><b>Gọi đàm thoại nội bộ In-App miễn phí</b><div class=\"step-desc\">Ngay trên thanh tiêu đề của phiếu, bấm nút <b>📞 Gọi HelpDesk / Gọi Admin</b> hoặc <b>📞 Gọi KTV / Chuyên viên (...)</b>. Khi bên kia bắt máy, trao đổi trực tiếp 2 chiều qua micrô máy tính/điện thoại (hoạt động ổn định qua Wi-Fi, 4G/5G và mạng nội bộ).</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">4</div></td><td class=\"step-body-cell\"><b>Xem bản đồ vị trí KTV đang di chuyển (Onsite)</b><div class=\"step-desc\">Khi KTV xác nhận phương án <b>🛵 Di chuyển đến đơn vị</b>, trên thanh công cụ phiếu xuất hiện nút <b>Xem lộ trình / Theo dõi GPS</b>. Bấm vào để mở bản đồ xem vị trí thực tế và thời gian dự kiến KTV có mặt tại siêu thị.</div></td></tr></table>"
                    ),
                    HelpArticle(
                        id: "staff_rate_confirm",
                        title: "2.3. Nghiệm thu, Đánh giá 4 tiêu chí (CSAT) & Mở lại sự cố",
                        htmlContent: "<div class=\"doc-hero\"><h3>NGHIỆM THU KẾT QUẢ, ĐÁNH GIÁ 4 TIÊU CHÍ & MỞ LẠI PHIẾU</h3><p class=\"doc-sub\">Quy trình chốt nghiệm thu sau khi IT báo hoàn tất hoặc mở lại phiếu nếu sự cố chưa xử lý triệt để.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Menu trái → <b>Hỗ trợ trực tuyến</b> → chọn phiếu ở trạng thái <b>Chờ nghiệm thu</b> → bấm <b>Nghiệm thu & Đánh giá</b></div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Tab đáy <b>Hỗ trợ</b> → mở phiếu có nhãn <b>Chờ nghiệm thu</b> → bấm <b>Nghiệm thu & Đánh giá</b></div></div><table class=\"step-table\" border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tr><td class=\"step-num-cell\"><div class=\"step-num\">1</div></td><td class=\"step-body-cell\"><b>Kiểm tra lại máy/phần mềm tại đơn vị trước khi chốt</b><div class=\"step-desc\">Khi KTV/Chuyên viên bấm báo hoàn thành, bạn nhận được thông báo trên ứng dụng và email mời nghiệm thu. Hãy vận hành thử thiết bị/phần mềm tại quầy để chắc chắn lỗi đã hết hoàn toàn.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">2</div></td><td class=\"step-body-cell\"><b>Chấm điểm 4 tiêu chí chất lượng trên Web / App</b><div class=\"step-desc\">Bấm nút <b>Nghiệm thu & Đánh giá</b> → chấm từ <b>1★ đến 5★</b> cho đầy đủ 4 tiêu chí: <i>(1) Thời gian phản hồi</i>, <i>(2) Thời gian xử lý</i>, <i>(3) Thái độ & chuyên môn</i>, <i>(4) Chất lượng khắc phục ổn định</i> → nhập nhận xét góp ý (bắt buộc nêu lý do nếu chấm điểm thấp) → bấm <b>Gửi đánh giá</b> để đóng phiếu.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">3</div></td><td class=\"step-body-cell\"><b>Đánh giá nhanh 1-Click ngay trong Email (phiếu nguồn Email)</b><div class=\"step-desc\">Mở email thông báo hoàn tất sự cố → bấm trực tiếp vào nút số sao <b>1★ – 5★</b> trong nội dung email → trình duyệt mở trang xác nhận hoàn tất mà không cần đăng nhập tài khoản.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">4</div></td><td class=\"step-body-cell\"><b>Mở lại sự cố nếu lỗi tái phát</b><div class=\"step-desc\">Nếu máy/phần mềm vẫn lỗi, mở lại phiếu đó → bấm nút <b>Mở lại sự cố</b> → nhập rõ tình trạng lỗi đang tái diễn → bấm <b>Xác nhận mở lại</b>. Phiếu sẽ lập tức quay lại trạng thái đang mở để IT tiếp tục xử lý (số lần mở lại tối đa theo cấu hình hệ thống, mặc định 2 lần).</div></td></tr></table><div class=\"callout-warning\"><b>⏱️ Quy định tự động nghiệm thu:</b> Nếu quá thời hạn quy định (mặc định <b>24 giờ</b> kể từ lúc IT báo hoàn tất) mà đơn vị không bấm <i>Mở lại sự cố</i>, hệ thống sẽ tự động xác nhận nghiệm thu hoàn tất.</div>"
                    ),
                    HelpArticle(
                        id: "staff_devices",
                        title: "2.4. Tra cứu Thiết bị đơn vị, Khai báo Tự mua, Cho mượn & Quét QR",
                        htmlContent: "<div class=\"doc-hero\"><h3>QUẢN LÝ THIẾT BỊ TẠI ĐƠN VỊ / SIÊU THỊ</h3><p class=\"doc-sub\">Hướng dẫn tra cứu tài sản được cấp phát, nhập máy Tự mua, cho mượn tạm và quét tem QR trên thân máy.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Menu trái → nhóm <b>THIẾT BỊ ĐƠN VỊ</b> → chọn <b>Thiết bị đơn vị tôi</b></div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Tab đáy <b>Thiết bị ĐV</b> hoặc <b>Trang chủ → Quét QR</b></div></div><table class=\"step-table\" border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tr><td class=\"step-num-cell\"><div class=\"step-num\">1</div></td><td class=\"step-body-cell\"><b>Tra cứu & phân biệt nguồn gốc thiết bị đơn vị</b><div class=\"step-desc\">Trong màn hình <b>Thiết bị đơn vị tôi</b>, dùng ô tìm kiếm (theo Mã TB, Tên máy, Serial) hoặc bộ lọc Trạng thái. Hệ thống phân rõ nguồn gốc bằng nhãn: <span class=\"badge badge-primary\">🏛️ PB cấp</span> (tài sản phòng ban/kho cấp về siêu thị — chỉ được xem & cho mượn, không được sửa/xóa) và <span class=\"badge badge-success\">🏬 Tự mua</span> (tài sản đơn vị tự mua sắm).</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">2</div></td><td class=\"step-body-cell\"><b>Khai báo thiết bị Tự mua của đơn vị</b><div class=\"step-desc\">Bấm nút <b>+ Thêm thiết bị mới</b> → nhập <i>Tên thiết bị, Loại thiết bị, Model/Serial, Vị trí đặt máy</i> → bấm <b>Lưu</b>. Thiết bị tự động gắn nhãn <b>🏬 Tự mua</b> và chỉ tài khoản tạo mới được quyền Sửa/Xóa máy Tự mua này.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">3</div></td><td class=\"step-body-cell\"><b>Ghi nhận Cho mượn thiết bị tạm thời</b><div class=\"step-desc\">Trên dòng thiết bị đang đặt tại đơn vị, bấm nút <b>Cho mượn</b> → nhập <i>Đơn vị / Người mượn</i>, <i>Ngày hẹn trả</i> và ghi chú → bấm <b>Xác nhận</b>. Khi nhận lại máy, bấm <b>Thu hồi / Hoàn trả</b> để đưa về trạng thái ban đầu.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">4</div></td><td class=\"step-body-cell\"><b>Quét mã QR kiểm tra nhanh tài sản bằng điện thoại</b><div class=\"step-desc\">Trên Android/iOS, vào <b>Trang chủ → Quét QR</b> → đưa camera vào tem QR dán trên thân máy POS/PC/Máy in → màn hình lập tức hiển thị thông tin cấu hình, người quản lý, lịch sử bảo trì và nút gửi báo hỏng nhanh cho đúng thiết bị đó.</div></td></tr></table>"
                    ),
                ]
            ),
            HelpCategory(
                title: "Nghiệp Vụ Nhân Viên Phòng Ban",
                iconName: "desktopcomputer",
                defaultExpanded: true,
                targetRoles: ["DEPT_STAFF"],
                articles: [
                    HelpArticle(
                        id: "dept_devices",
                        title: "2.1. Quản lý tài sản phòng ban: Thêm mới, Nhập Excel & Cập nhật nhanh",
                        htmlContent: "<div class=\"doc-hero\"><h3>QUẢN LÝ DANH SÁCH & BIẾN ĐỘNG THIẾT BỊ PHÒNG BAN</h3><p class=\"doc-sub\">Thao tác đầy đủ trên 5 mục thuộc nhóm QUẢN LÝ THIẾT BỊ dành cho nhân viên phòng ban.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Menu trái → <b>QUẢN LÝ THIẾT BỊ</b> → <b>Danh sách TB</b> / <b>Loại thiết bị</b> / <b>Cập nhật trạng thái TB</b></div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Tab đáy <b>Danh sách TB</b> hoặc <b>Trang chủ → Thêm TB / Quét QR</b></div></div><table class=\"step-table\" border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tr><td class=\"step-num-cell\"><div class=\"step-num\">1</div></td><td class=\"step-body-cell\"><b>Chuẩn hóa danh mục Loại thiết bị</b><div class=\"step-desc\">Vào <b>QUẢN LÝ THIẾT BỊ → Loại thiết bị</b> → kiểm tra các nhóm thiết bị hiện có (PC, Laptop, Máy in, Màn hình...). Bấm <b>+ Thêm loại thiết bị</b> nếu phòng ban phát sinh chủng loại máy mới.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">2</div></td><td class=\"step-body-cell\"><b>Thêm thiết bị mới hoặc Nhập hàng loạt từ Excel</b><div class=\"step-desc\">Vào <b>QUẢN LÝ THIẾT BỊ → Danh sách TB</b>:<br/>• <b>Thêm từng máy:</b> Bấm <b>+ Thêm thiết bị mới</b> → điền <i>Mã TB, Tên, Loại TB, Serial, Đơn vị/Phòng ban, Trạng thái</i> → <b>Lưu</b>.<br/>• <b>Nhập nhiều máy:</b> Bấm <b>Nhập Excel</b> → tải <b>File mẫu</b> → điền đầy đủ các cột bắt buộc → chọn file tải lên để nạp hàng loạt.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">3</div></td><td class=\"step-body-cell\"><b>Cập nhật trạng thái nhanh bằng mã QR / Barcode</b><div class=\"step-desc\">Vào <b>QUẢN LÝ THIẾT BỊ → Cập nhật trạng thái TB</b> → quét tem bằng đầu đọc hoặc gõ mã thiết bị → chọn đúng nghiệp vụ (<i>Đang sử dụng, Cấp phát, Điều chuyển, Tiếp nhận, Đang cho mượn, Gửi sửa chữa/bảo hành, Hỏng/Chờ xử lý, Chờ thanh lý, Thu hồi/Đã trả</i>) → nhập đơn vị/người nhận & ghi chú → bấm <b>Xác nhận</b>.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">4</div></td><td class=\"step-body-cell\"><b>Theo dõi lịch sử & Thống kê thiết bị phòng ban</b><div class=\"step-desc\">Nhấp vào một thiết bị bất kỳ trong <b>Danh sách TB</b> để mở ngăn kéo chi tiết xem toàn bộ lịch sử bàn giao/sửa chữa. Vào <b>QUẢN LÝ THIẾT BỊ → Thống kê TB</b> để xem tổng hợp biểu đồ theo trạng thái và chủng loại.</div></td></tr></table>"
                    ),
                    HelpArticle(
                        id: "dept_labels_docs",
                        title: "2.2. In tem mã QR / Barcode & Xuất Biên bản Bàn giao / Kiểm kê",
                        htmlContent: "<div class=\"doc-hero\"><h3>IN TEM NHÃN MÃ QR / BARCODE & BIÊN BẢN THIẾT BỊ</h3><p class=\"doc-sub\">Các bước in tem dán tài sản theo chuẩn khổ giấy A4/máy in nhiệt và xuất biên bản bàn giao phòng ban.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Menu trái → <b>QUẢN LÝ THIẾT BỊ → In tem mã QR / Barcode</b> và <b>BÁO CÁO & IN ẤN → Biên bản Thiết bị</b></div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Mở chi tiết thiết bị trong tab <b>Danh sách TB</b> → bấm nút <b>In tem QR</b></div></div><table class=\"step-table\" border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tr><td class=\"step-num-cell\"><div class=\"step-num\">1</div></td><td class=\"step-body-cell\"><b>In tem nhãn mã QR hàng loạt</b><div class=\"step-desc\">Vào <b>QUẢN LÝ THIẾT BỊ → In tem mã QR / Barcode</b> → dùng bộ lọc theo phòng ban/loại thiết bị → tích chọn các máy cần in (hoặc bấm <b>Chọn tất cả</b>) → chọn đúng khổ giấy in (<b>A4 Tomy 145 – 65 tem/tờ</b>, <b>A4 30 tem</b>, hoặc <b>Tem nhiệt cuộn</b>) → bấm <b>In tem QR</b>.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">2</div></td><td class=\"step-body-cell\"><b>Xuất & In Biên bản Bàn giao / Thu hồi / Kiểm kê</b><div class=\"step-desc\">Vào <b>BÁO CÁO & IN ẤN → Biên bản Thiết bị</b> → chọn mẫu biên bản phù hợp ở cột trái (<i>Biên bản Bàn giao</i>, <i>Biên bản Thu hồi</i>, <i>Biên bản Kiểm kê Tài sản</i>, <i>Báo cáo Tổng hợp theo Đơn vị</i>, <i>Danh sách Hỏng/Chờ thanh lý</i>) → lọc đúng phạm vi thiết bị → bấm <b>Xem & In A4 / PDF</b> hoặc <b>Xuất Excel</b>.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">3</div></td><td class=\"step-body-cell\"><b>Tùy chỉnh Quốc hiệu & Chữ ký trước khi in</b><div class=\"step-desc\">Vào <b>Menu trái (góc dưới) → Hồ sơ & Tài khoản → tab Mẫu in & Quốc hiệu</b> để nhập sẵn tên đơn vị chủ quản, người lập biểu, người giao/nhận và chọn bố cục chữ ký (2/3/4 cột) rồi bấm <b>Lưu</b>.</div></td></tr></table>"
                    ),
                    HelpArticle(
                        id: "dept_support",
                        title: "2.3. Gửi yêu cầu hỗ trợ IT, Gọi In-App & Đánh giá 4 tiêu chí",
                        htmlContent: "<div class=\"doc-hero\"><h3>GỬI YÊU CẦU HỖ TRỢ IT & NGHIỆM THU SỰ CỐ</h3><p class=\"doc-sub\">Quy trình báo lỗi máy tính, phần mềm văn phòng/nghiệp vụ và phối hợp xử lý với đội ngũ IT.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Menu trái → <b>Hỗ trợ trực tuyến</b> → bấm <b>+ Gửi Yêu Cầu Hỗ Trợ</b></div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Tab đáy <b>Hỗ trợ</b> → bấm nút <b>+</b></div></div><table class=\"step-table\" border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tr><td class=\"step-num-cell\"><div class=\"step-num\">1</div></td><td class=\"step-body-cell\"><b>Tạo phiếu báo sự cố chính xác</b><div class=\"step-desc\">Bấm <b>+ Gửi Yêu Cầu Hỗ Trợ</b> → nhập <i>Tiêu đề</i> nêu rõ phần mềm/máy gặp sự cố → chọn <i>Phân loại</i> & <i>Mức độ ưu tiên</i> → chọn đúng mã máy trong danh sách thiết bị phòng ban (nếu lỗi phần cứng) → đính kèm ảnh chụp lỗi → bấm <b>Gửi yêu cầu</b>.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">2</div></td><td class=\"step-body-cell\"><b>Trao đổi & Gọi thoại In-App với IT phụ trách</b><div class=\"step-desc\">Mở phiếu trong tab <b>Đang mở</b> để xem tiến độ xử lý, chat gửi thêm thông tin hoặc bấm <b>📞 Gọi HelpDesk / Gọi Admin / Gọi KTV / Chuyên viên</b> ngay trên thanh tiêu đề phiếu để đàm thoại trực tiếp miễn phí.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">3</div></td><td class=\"step-body-cell\"><b>Nghiệm thu, Chấm sao 4 tiêu chí hoặc Mở lại sự cố</b><div class=\"step-desc\">Khi phiếu chuyển sang <b>Chờ nghiệm thu</b>, kiểm tra lại kết quả rồi bấm <b>Nghiệm thu & Đánh giá</b> (chấm 1–5★ cho 4 tiêu chí chất lượng). Nếu lỗi chưa dứt điểm, bấm <b>Mở lại sự cố</b> và ghi rõ lý do để IT xử lý tiếp.</div></td></tr></table>"
                    ),
                ]
            ),
            HelpCategory(
                title: "Nghiệp Vụ Quản Lý Kho Tài Sản (Thủ Kho)",
                iconName: "shippingbox.fill",
                defaultExpanded: true,
                targetRoles: ["WAREHOUSE"],
                articles: [
                    HelpArticle(
                        id: "wh_import",
                        title: "2.1. Nhập kho mới, Chuẩn hóa Loại TB & Nhập lô hàng loạt Excel",
                        htmlContent: "<div class=\"doc-hero\"><h3>NHẬP KHO THIẾT BỊ MỚI & KIỂM SOÁT TỒN KHO</h3><p class=\"doc-sub\">Quy trình chuẩn từ lúc hàng mới về kho đến khi lên danh sách tồn kho sẵn sàng cấp phát.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Menu trái → <b>QUẢN LÝ THIẾT BỊ</b> → <b>Loại thiết bị</b> → <b>Danh sách TB</b></div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Tab đáy <b>Danh sách TB</b> → bấm nút <b>+</b> (hoặc <b>Trang chủ → Thêm TB</b>)</div></div><table class=\"step-table\" border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tr><td class=\"step-num-cell\"><div class=\"step-num\">1</div></td><td class=\"step-body-cell\"><b>Bước 1 — Kiểm tra danh mục Loại thiết bị trước khi nhập kho</b><div class=\"step-desc\">Vào <b>QUẢN LÝ THIẾT BỊ → Loại thiết bị</b>. Bảo đảm chủng loại hàng mới nhập (ví dụ: <i>Máy POS, Đầu đọc mã vạch, Máy in hóa đơn, Switch mạng...</i>) đã có trong danh mục; nếu chưa, bấm <b>+ Thêm loại thiết bị</b> để khai báo.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">2</div></td><td class=\"step-body-cell\"><b>Bước 2 — Nhập kho đơn lẻ (từng thiết bị)</b><div class=\"step-desc\">Vào <b>QUẢN LÝ THIẾT BỊ → Danh sách TB</b> → bấm <b>+ Thêm thiết bị mới</b> → nhập đầy đủ: <i>Mã TB, Tên thiết bị, Loại TB, Serial/Model, Xuất xứ, Giá trị, Ngày nhập</i> → chọn Trạng thái <b>Trong kho (Sẵn sàng)</b> (hoặc <b>Mới nhập</b> nếu chưa kiểm tra kỹ thuật) → bấm <b>Lưu</b>.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">3</div></td><td class=\"step-body-cell\"><b>Bước 3 — Nhập kho theo lô lớn bằng Excel</b><div class=\"step-desc\">Trong <b>Danh sách TB</b> → bấm nút <b>Nhập Excel</b> → bấm tải <b>File Excel mẫu</b> → dán danh sách thiết bị theo đúng định dạng cột (Serial, Model, Loại TB, Trạng thái = <code>Trong kho (Sẵn sàng)</code>) → tải file lên để hệ thống kiểm tra trùng lặp và nhập hàng loạt.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">4</div></td><td class=\"step-body-cell\"><b>Bước 4 — Đối chiếu tồn kho & Thống kê</b><div class=\"step-desc\">Dùng bộ lọc trạng thái <code>Trong kho (Sẵn sàng)</code> trong <b>Danh sách TB</b> hoặc vào <b>QUẢN LÝ THIẾT BỊ → Thống kê TB</b> để kiểm tra nhanh số lượng máy sẵn sàng cấp phát theo từng chủng loại.</div></td></tr></table>"
                    ),
                    HelpArticle(
                        id: "wh_lifecycle",
                        title: "2.2. Nghiệp vụ Cấp phát, Cho mượn, Thu hồi, Bảo hành & Thanh lý",
                        htmlContent: "<div class=\"doc-hero\"><h3>VẬN HÀNH XUẤT / NHẬP KHO BẰNG MÃ QR & BARCODE</h3><p class=\"doc-sub\">Hướng dẫn chọn đúng mã thao tác nghiệp vụ trong màn hình Cập nhật trạng thái TB để lưu vết lịch sử chính xác.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Menu trái → <b>QUẢN LÝ THIẾT BỊ → Cập nhật trạng thái TB</b> (hoặc nút thao tác ngay trên dòng trong <b>Danh sách TB</b>)</div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Tab đáy <b>Trang chủ → Quét QR</b> → quét tem trên thiết bị → chọn thao tác chuyển trạng thái</div></div><table class=\"data-table\"><thead><tr><th>Nghiệp vụ kho</th><th>Chọn mục trong \"Cập nhật trạng thái TB\"</th><th>Thông tin bắt buộc & Kết quả</th></tr></thead><tbody><tr><td><b>Cấp phát về đơn vị</b></td><td><code>Cấp phát thiết bị</code> / <code>Đang sử dụng</code></td><td>Chọn <b>Đơn vị / Siêu thị nhận</b>, người nhận, ghi chú bàn giao → trạng thái chuyển <i>Đang sử dụng</i>.</td></tr><tr><td><b>Điều chuyển đơn vị</b></td><td><code>Điều chuyển thiết bị</code> → <code>Tiếp nhận điều chuyển</code></td><td>Chọn đơn vị đích; khi đơn vị xác nhận nhận máy sẽ chuyển sang <i>Đang sử dụng</i> tại đơn vị mới.</td></tr><tr><td><b>Cho mượn tạm</b></td><td><code>Đang cho mượn</code> (hoặc nút <b>Cho mượn</b> trên Danh sách TB)</td><td>Nhập <b>Đơn vị/Người mượn</b> & <b>Ngày hẹn trả</b>; hệ thống tự cảnh báo đỏ khi quá hạn trả.</td></tr><tr><td><b>Thu hồi về kho</b></td><td><code>Thu hồi / Đã trả</code> (hoặc nút <b>Thu hồi</b> trên Danh sách TB)</td><td>Chuyển thiết bị về <i>Trong kho (Sẵn sàng)</i> và ghi nhận lịch sử thu hồi.</td></tr><tr><td><b>Gửi / Nhận bảo hành</b></td><td><code>Gửi sửa chữa / bảo hành</code> → <code>Đã bảo hành xong</code></td><td>Ghi tên nhà cung cấp/phiếu bảo hành; khi sửa xong chuyển về <i>Trong kho (Sẵn sàng)</i>.</td></tr><tr><td><b>Thanh lý tài sản</b></td><td><code>Chờ thanh lý</code> → <code>Đã thanh lý</code></td><td>Đưa máy hư hỏng nặng vào diện chờ thanh lý; sau khi có quyết định duyệt thì chốt <i>Đã thanh lý</i>.</td></tr></tbody></table><div class=\"callout-danger\"><b>⚠️ Quy tắc khóa nghiệp vụ bắt buộc:</b> Thiết bị đang ở trạng thái <b>Đang cho mượn</b> KHÔNG thể lập phiếu thanh lý hoặc xóa — bắt buộc thực hiện lệnh <b>Thu hồi / Đã trả</b> trước.</div>"
                    ),
                    HelpArticle(
                        id: "wh_labels_print",
                        title: "2.3. In tem mã QR hàng loạt & Xuất 5 mẫu Biên bản Kho chuẩn NĐ 30",
                        htmlContent: "<div class=\"doc-hero\"><h3>IN TEM NHÃN QR DÁN KHO & XUẤT BIÊN BẢN BÀN GIAO</h3><p class=\"doc-sub\">Thao tác in tem định danh cho lô hàng mới nhập và xuất bộ biên bản pháp lý phục vụ bàn giao/kiểm kê.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Menu trái → <b>QUẢN LÝ THIẾT BỊ → In tem mã QR / Barcode</b> và <b>BÁO CÁO & IN ẤN → Biên bản Thiết bị</b></div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Mở chi tiết thiết bị trong tab <b>Danh sách TB</b> → chọn <b>In tem QR</b></div></div><table class=\"step-table\" border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tr><td class=\"step-num-cell\"><div class=\"step-num\">1</div></td><td class=\"step-body-cell\"><b>In tem QR ngay sau khi nhập kho</b><div class=\"step-desc\">Vào <b>QUẢN LÝ THIẾT BỊ → In tem mã QR / Barcode</b> → lọc trạng thái <i>Mới nhập / Trong kho</i> → tích chọn lô máy vừa nhập → chọn đúng loại giấy máy in của kho: <b>A4 Tomy 145 (5 cột × 13 hàng = 65 tem/tờ)</b>, <b>A4 30 tem</b>, hoặc <b>Giấy decal cuộn máy in nhiệt</b> → bấm <b>In tem QR</b>.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">2</div></td><td class=\"step-body-cell\"><b>Xuất 5 mẫu Biên bản & Báo cáo Kho chuẩn NĐ 30</b><div class=\"step-desc\">Vào <b>BÁO CÁO & IN ẤN → Biên bản Thiết bị</b> → chọn đúng mẫu bên cột trái: (1) <b>Biên bản Bàn giao Thiết bị</b>, (2) <b>Biên bản Thu hồi Thiết bị</b>, (3) <b>Biên bản Kiểm kê Tài sản & Thiết bị</b>, (4) <b>Báo cáo Tổng hợp Thiết bị theo Đơn vị</b>, (5) <b>Danh sách Thiết bị Hỏng / Chờ thanh lý</b>.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">3</div></td><td class=\"step-body-cell\"><b>Cấu hình chữ ký & In A4 / Xuất Excel</b><div class=\"step-desc\">Lọc đúng Đơn vị / Trạng thái / Khoảng thời gian cần in → kiểm tra phần Quốc hiệu, Tiêu ngữ và các cột ký tên (<i>Người giao, Người nhận, Trưởng bộ phận</i> — có thể chỉnh cố định tại <b>Hồ sơ & Tài khoản → Mẫu in & Quốc hiệu</b>) → bấm <b>Xem & In A4 / PDF</b> hoặc <b>Xuất Excel</b>.</div></td></tr></table>"
                    ),
                ]
            ),
            HelpCategory(
                title: "Nghiệp Vụ Quản Lý Phòng Ban / Đơn Vị",
                iconName: "chart.bar.doc.horizontal.fill",
                defaultExpanded: true,
                targetRoles: ["MANAGER"],
                articles: [
                    HelpArticle(
                        id: "mgr_dashboard_tickets",
                        title: "2.1. Giám sát Trang chủ điều hành & Kiểm soát phiếu hỗ trợ",
                        htmlContent: "<div class=\"doc-hero\"><h3>GIÁM SÁT ĐIỀU HÀNH & THEO DÕI PHIẾU HỖ TRỢ</h3><p class=\"doc-sub\">Cách đọc nhanh chỉ số vận hành tại Trang chủ và can thiệp kịp thời các sự cố thuộc phòng ban/đơn vị phụ trách.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Menu trái → <b>Trang chủ</b> và <b>Hỗ trợ trực tuyến</b></div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Tab đáy <b>Trang chủ</b> và <b>Hỗ trợ</b></div></div><table class=\"step-table\" border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tr><td class=\"step-num-cell\"><div class=\"step-num\">1</div></td><td class=\"step-body-cell\"><b>Theo dõi 2 biểu đồ & 3 thẻ điều hành tại Trang chủ</b><div class=\"step-desc\">Vào <b>Menu trái → Trang chủ</b>: kiểm tra biểu đồ <b>Xu hướng hỗ trợ 7 ngày</b> (so sánh phiếu phát sinh vs hoàn tất), biểu đồ tròn <b>Phân bổ trạng thái / SLA</b> và 3 thẻ phân tích bên dưới (<i>Kênh tiếp nhận</i>, <i>Top đơn vị phát sinh sự cố</i>, <i>Hiệu suất xử lý IT</i>).</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">2</div></td><td class=\"step-body-cell\"><b>Kiểm tra phiếu quá hạn & phối hợp xử lý</b><div class=\"step-desc\">Vào <b>Menu trái → Hỗ trợ trực tuyến</b> → lọc tab <b>Đang mở</b> để kiểm tra các phiếu đang giao về phòng ban hoặc do nhân sự đơn vị gửi lên. Nhấp vào phiếu để xem nhật ký trao đổi, bấm <b>📞 Gọi KTV / HelpDesk</b> nếu cần đôn đốc khẩn cấp.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">3</div></td><td class=\"step-body-cell\"><b>Nghiệm thu & Đánh giá chất lượng dịch vụ IT</b><div class=\"step-desc\">Với các phiếu thuộc đơn vị đã chuyển sang <b>Chờ nghiệm thu</b>, bấm <b>Nghiệm thu & Đánh giá</b> để chấm điểm 4 tiêu chí (1–5★) hoặc bấm <b>Mở lại sự cố</b> nếu kết quả xử lý chưa đạt yêu cầu.</div></td></tr></table>"
                    ),
                    HelpArticle(
                        id: "mgr_personnel_online",
                        title: "2.2. Quản lý nhân sự, Xem Lịch trực & Phê duyệt vi phạm Online KTV",
                        htmlContent: "<div class=\"doc-hero\"><h3>QUẢN LÝ NHÂN SỰ, LỊCH TRỰC & PHÊ DUYỆT VI PHẠM</h3><p class=\"doc-sub\">Hướng dẫn thao tác trong nhóm QUẢN LÝ NHÂN SỰ dành cho cấp Quản lý / Trưởng bộ phận.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Menu trái → nhóm <b>QUẢN LÝ NHÂN SỰ</b> → <b>Quản lý nhân sự</b> / <b>Phân Ca</b> / <b>Online KTV</b></div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Tab đáy <b>Trang chủ</b> → nút nhanh <b>Phân ca</b> / menu quản trị nhân sự</div></div><table class=\"step-table\" border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tr><td class=\"step-num-cell\"><div class=\"step-num\">1</div></td><td class=\"step-body-cell\"><b>Quản trị tài khoản nhân sự thuộc phạm vi</b><div class=\"step-desc\">Vào <b>QUẢN LÝ NHÂN SỰ → Quản lý nhân sự</b>: tra cứu nhân sự theo tên/email/đơn vị; tạo tài khoản mới hoặc cập nhật thông tin phòng ban/đơn vị, khóa tài khoản khi nhân sự nghỉ việc và hỗ trợ đặt lại mật khẩu.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">2</div></td><td class=\"step-body-cell\"><b>Theo dõi Lịch trực Phân Ca hàng tuần</b><div class=\"step-desc\">Vào <b>QUẢN LÝ NHÂN SỰ → Phân Ca</b> → chọn tuần cần xem (`Tuần trước / Hiện tại / Sau`) để nắm danh sách nhân sự trực các ca T2–CN; bấm <b>Xuất Excel</b> khi cần lưu báo cáo lịch trực.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">3</div></td><td class=\"step-body-cell\"><b>Giám sát Online KTV & Duyệt/Miễn trừ vi phạm KPI</b><div class=\"step-desc\">Vào <b>QUẢN LÝ NHÂN SỰ → Online KTV</b> → theo dõi trạng thái trực tuyến và cảnh báo vi phạm giờ trực. Với các bản ghi vi phạm phát sinh, chỉ cấp Lãnh đạo/Quản lý mới có quyền bấm <b>Duyệt phạt trừ KPI</b> hoặc <b>Miễn trừ vi phạm</b> (kèm lý do xác nhận).</div></td></tr></table>"
                    ),
                    HelpArticle(
                        id: "mgr_assets_liquidation",
                        title: "2.3. Quản lý tài sản, Duyệt Tờ trình Thanh lý & In Biên bản",
                        htmlContent: "<div class=\"doc-hero\"><h3>KIỂM SOÁT TÀI SẢN & PHÊ DUYỆT THANH LÝ THIẾT BỊ</h3><p class=\"doc-sub\">Cách kiểm kê thiết bị thuộc phạm vi quản lý và xử lý hồ sơ Tờ trình đề nghị thanh lý.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Menu trái → <b>QUẢN LÝ THIẾT BỊ</b> (5 mục) & <b>BÁO CÁO & IN ẤN → Biên bản Thiết bị</b></div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Tab đáy <b>Danh sách TB</b> & <b>Trang chủ → Thống kê TB</b></div></div><table class=\"step-table\" border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tr><td class=\"step-num-cell\"><div class=\"step-num\">1</div></td><td class=\"step-body-cell\"><b>Theo dõi danh mục & Thống kê thiết bị</b><div class=\"step-desc\">Vào <b>QUẢN LÝ THIẾT BỊ → Danh sách TB</b> để kiểm tra tài sản theo đơn vị/trạng thái; vào <b>Thống kê TB</b> để nắm tỷ lệ máy đang hoạt động, đang cho mượn, đang bảo hành hoặc hư hỏng.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">2</div></td><td class=\"step-body-cell\"><b>Phê duyệt / Từ chối Tờ trình Đề nghị Thanh lý</b><div class=\"step-desc\">Mở màn hình <b>Đề nghị Thanh lý thiết bị</b> → chọn tab <b>⏳ Chờ duyệt</b> → kiểm tra chi tiết từng thiết bị hư/cũ và tổng nguyên giá → bấm <b>✅ Duyệt</b> (chuyển sang tab <i>Đã duyệt</i> và mở nút <b>In Tờ trình thanh lý</b> trình Ban TGĐ) hoặc bấm <b>↩️ Từ chối</b> kèm lý do yêu cầu đơn vị bổ sung.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">3</div></td><td class=\"step-body-cell\"><b>Xuất Biên bản Thiết bị & In tem QR</b><div class=\"step-desc\">Vào <b>BÁO CÁO & IN ẤN → Biên bản Thiết bị</b> để in 5 mẫu biên bản chuẩn NĐ 30 (Bàn giao, Thu hồi, Kiểm kê, Tổng hợp theo Đơn vị, Danh sách Hỏng/Chờ thanh lý) ra A4/PDF hoặc Excel.</div></td></tr></table>"
                    ),
                    HelpArticle(
                        id: "mgr_reports_hub",
                        title: "2.4. Khai thác 4 Tab trong Trung tâm Báo cáo (Ticket, CSAT, KPI, Chấm công)",
                        htmlContent: "<div class=\"doc-hero\"><h3>TRUNG TÂM BÁO CÁO VẬN HÀNH (4 TAB TỔNG HỢP)</h3><p class=\"doc-sub\">Hướng dẫn chọn kỳ báo cáo, lọc theo khu vực/đơn vị và xuất Excel / In A4 chuẩn hành chính.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Menu trái → <b>BÁO CÁO & IN ẤN → Trung tâm Báo cáo</b></div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Tab đáy <b>Trang chủ → Thống kê</b> (xem nhanh chỉ số trên di động; khuyến nghị xuất Excel/In A4 trên Web/Desktop)</div></div><table class=\"data-table\"><thead><tr><th>Tab trong Trung tâm Báo cáo</th><th>Nội dung chuyên môn & Thao tác</th></tr></thead><tbody><tr><td><b>1. Tổng quan Ticket</b></td><td>Chọn <b>Tháng</b> hoặc <b>Toàn thời gian</b>, lọc theo <i>Khu vực</i> và <i>Đơn vị/Siêu thị</i> → xem 4 thẻ tổng hợp (Tổng Ticket, Đã xong, Đang mở, Tỷ lệ SLA) → bấm <b>Xuất Excel</b> hoặc <b>Xem & In A4 / PDF</b>.</td></tr><tr><td><b>2. Đánh giá CSAT & SLA</b></td><td>Xem điểm hài lòng trung bình (4 tiêu chí 1–5★), tỷ lệ đúng hạn SLA và lọc riêng các phiếu đánh giá thấp để chấn chỉnh quy trình.</td></tr><tr><td><b>3. Báo cáo KPI Nhân sự</b></td><td>Bảng tổng hợp hiệu suất từng KTV/Chuyên viên: số phiếu hoàn thành, tỷ lệ đúng hạn SLA, điểm sao CSAT, vi phạm trực tuyến và xếp loại KPI tháng.</td></tr><tr><td><b>4. Chấm công & Công tác phí</b></td><td>Đối soát bảng công vào/ra ca GPS theo tháng, tình trạng đi muộn/về sớm và bảng tính chi phí di chuyển (Km GPS) phục vụ quyết toán.</td></tr></tbody></table>"
                    ),
                ]
            ),
            HelpCategory(
                title: "Nghiệp Vụ Kỹ Thuật Viên Địa Bàn (KTV)",
                iconName: "wrench.and.screwdriver.fill",
                defaultExpanded: true,
                targetRoles: ["TECH"],
                articles: [
                    HelpArticle(
                        id: "tech_receive_dispatch",
                        title: "2.1. Nhận lệnh điều phối (TTS), Xác nhận Từ xa (💻) / Di chuyển (🛵)",
                        htmlContent: "<div class=\"doc-hero\"><h3>TIẾP NHẬN PHIẾU ĐIỀU PHỐI & CHỌN PHƯƠNG ÁN XỬ LÝ</h3><p class=\"doc-sub\">Thao tác bắt buộc ngay khi nhận lệnh điều phối để ghi nhận mốc phản hồi SLA và bắt đầu xử lý sự cố.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Menu trái → <b>Hỗ trợ trực tuyến</b> → chọn tab <b>Đang mở</b> → mở phiếu được gán cho bạn (hoặc gán về Cụm của bạn)</div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Tab đáy <b>Hỗ trợ</b> → mở phiếu mới nhận thông báo (có chuông + giọng đọc tiếng Việt TTS)</div></div><table class=\"step-table\" border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tr><td class=\"step-num-cell\"><div class=\"step-num\">1</div></td><td class=\"step-body-cell\"><b>Kiểm tra thông tin sự cố ngay khi nghe cảnh báo TTS</b><div class=\"step-desc\">Mở phiếu vừa được điều phối: đọc kỹ <b>Đơn vị/Siêu thị</b>, <b>Mức độ ưu tiên SLA</b>, <b>Mô tả lỗi</b>, <b>Ảnh hiện trường</b> và <b>Ghi chú điều phối</b> của HelpDesk.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">2</div></td><td class=\"step-body-cell\"><b>Bấm chọn đúng 1 trong 2 nút tiếp nhận trên thanh đầu phiếu</b><div class=\"step-desc\">• <b>💻 Tiếp nhận: Từ xa</b> — khi bạn xử lý qua UltraViewer/TeamViewer hoặc gọi hướng dẫn nhân viên đơn vị.<br/>• <b>🛵 Tiếp nhận: Di chuyển</b> — khi sự cố phần cứng/mạng bắt buộc phải di chuyển trực tiếp đến siêu thị (hệ thống kích hoạt lộ trình GPS và ghi nhận công tác hiện trường).</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">3</div></td><td class=\"step-body-cell\"><b>Chuyển đổi phương án giữa Từ xa & Di chuyển khi cần</b><div class=\"step-desc\">Nếu ban đầu nhận <b>Từ xa</b> nhưng không khắc phục được và phải chạy xuống siêu thị, bấm nút <b>Đổi sang di chuyển 🛵</b> ngay trên thanh tiêu đề phiếu (hoặc ngược lại <b>Đổi sang từ xa 💻</b>).</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">4</div></td><td class=\"step-body-cell\"><b>Nhận phiếu làm KTV phối hợp (Co-tech)</b><div class=\"step-desc\">Khi HelpDesk điều động bạn hỗ trợ chung với một KTV chính, phiếu sẽ xuất hiện trong danh sách <b>Đang mở</b> kèm nhãn <i>Phối hợp</i> — bạn có thể vào xem toàn bộ ảnh, nhắn tin trao đổi và hỗ trợ hiện trường cùng KTV chính.</div></td></tr></table><div class=\"callout-warning\"><b>⏱️ Quan trọng về SLA phản hồi:</b> Đồng hồ thời gian phản hồi chỉ dừng khi bạn bấm nút <b>Tiếp nhận (Từ xa / Di chuyển)</b> — không chỉ mở xem phiếu mà quên bấm tiếp nhận.</div>"
                    ),
                    HelpArticle(
                        id: "tech_gps_call",
                        title: "2.2. Định vị GPS lộ trình di chuyển (Onsite) & Gọi thoại In-App",
                        htmlContent: "<div class=\"doc-hero\"><h3>ĐỊNH VỊ LỘ TRÌNH DI CHUYỂN & LIÊN HỆ HIỆN TRƯỜNG</h3><p class=\"doc-sub\">Quy trình bật GPS chính xác khi di chuyển đến siêu thị để tính Km công tác phí và trao đổi trực tiếp với người báo lỗi.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Trong chi tiết phiếu → thanh công cụ đầu phiếu: <b>📞 Gọi Người gửi</b> / <b>📞 Gọi HelpDesk / Gọi Admin</b> / <b>Xem lộ trình</b></div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Mở phiếu trên Android/iOS → đảm bảo đã bật <b>Vị trí (GPS)</b> → bấm <b>🛵 Tiếp nhận: Di chuyển</b></div></div><table class=\"step-table\" border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tr><td class=\"step-num-cell\"><div class=\"step-num\">1</div></td><td class=\"step-body-cell\"><b>Bật GPS trước khi xuất phát</b><div class=\"step-desc\">Trên điện thoại, bật dịch vụ <b>Vị trí (GPS)</b> ở chế độ chính xác cao. Khi bạn bấm <b>🛵 Tiếp nhận: Di chuyển</b>, ứng dụng tự động gửi tọa độ di chuyển theo thời gian thực để HelpDesk và siêu thị biết thời gian dự kiến bạn tới nơi (ETA).</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">2</div></td><td class=\"step-body-cell\"><b>Xác nhận khi tới siêu thị</b><div class=\"step-desc\">Khi đã đến đúng địa điểm đơn vị, bấm nút xác nhận <b>Đã đến nơi / Bắt đầu xử lý tại chỗ</b> trên phiếu để hệ thống chốt chính xác quãng đường (Km GPS) và thời điểm có mặt hiện trường.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">3</div></td><td class=\"step-body-cell\"><b>Gọi đàm thoại In-App & gửi ảnh hiện trường</b><div class=\"step-desc\">Cần hỏi rõ vị trí quầy hoặc xác nhận tình trạng máy trước khi đến: bấm nút <b>📞 Gọi Người gửi</b> ngay trên đầu phiếu (miễn phí, không cần lưu số điện thoại cá nhân). Dùng khung chat để gửi ảnh xác nhận lỗi/linh kiện thay thế.</div></td></tr></table>"
                    ),
                    HelpArticle(
                        id: "tech_handover",
                        title: "2.3. Bàn giao ca cho KTV khác & Chuyển trả phiếu về HelpDesk",
                        htmlContent: "<div class=\"doc-hero\"><h3>BÀN GIAO CA CHO ĐỒNG NGHIỆP HOẶC CHUYỂN TRẢ HELPDESK</h3><p class=\"doc-sub\">Quy trình chuyển giao ticket đúng chuẩn khi hết ca trực, quá tải hoặc sự cố vượt phạm vi kỹ thuật hiện trường.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Mở phiếu đang xử lý trong <b>Hỗ trợ trực tuyến</b> → bấm nút <b>Chuyển giao / Bàn giao ca</b> trên thanh đầu phiếu</div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Tab đáy <b>Hỗ trợ</b> → mở phiếu → bấm nút <b>Chuyển giao</b> trên thanh hành động</div></div><table class=\"step-table\" border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tr><td class=\"step-num-cell\"><div class=\"step-num\">1</div></td><td class=\"step-body-cell\"><b>Trường hợp 1 — Bàn giao cho KTV khác</b><div class=\"step-desc\">Trong hộp thoại <b>Bàn giao ca / Chuyển ticket</b> → chọn mục <b>Chuyển cho KTV khác</b>. Danh sách nhân sự được hệ thống tự động xếp theo thứ tự ưu tiên: <b>Đang Online / Đang trong ca trực → Ít phiếu đang xử lý nhất</b>. Gõ tên/cụm vào ô tìm kiếm → chọn KTV tiếp nhận.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">2</div></td><td class=\"step-body-cell\"><b>Trường hợp 2 — Chuyển trả lại Tổng đài HelpDesk</b><div class=\"step-desc\">Nếu sự cố là lỗi phần mềm chuyên sâu (TOPOS/MMS/SAP cần Tổ Chuyên viên) hoặc giao nhầm cụm địa bàn → chọn mục <b>Trả lại HelpDesk điều phối</b> để phiếu quay về hàng chờ HelpDesk định tuyến lại ngay.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">3</div></td><td class=\"step-body-cell\"><b>Chọn nhanh Lý do bàn giao & Xác nhận</b><div class=\"step-desc\">Bấm chọn nhanh 1 chip gợi ý (<i>Hết ca trực bàn giao ca sau</i>, <i>Đang kẹt sự cố khẩn tại đơn vị khác</i>, <i>Vượt phạm vi phần cứng cần chuyển Tổ phần mềm</i>...) hoặc tự gõ ghi chú tình trạng đã kiểm tra → bấm <b>Xác nhận bàn giao</b>.</div></td></tr></table><div class=\"callout\"><b>💡 Lưu ý nghiệp vụ:</b> Luôn ghi ngắn gọn những bước bạn đã kiểm tra vào ô lý do/khung chat trước khi bàn giao để KTV ca sau hoặc Chuyên viên tiếp nhận xử lý nối tiếp ngay, không phải hỏi lại đơn vị.</div>"
                    ),
                    HelpArticle(
                        id: "tech_resolve_qr",
                        title: "2.4. Báo hoàn thành, Miễn trừ SLA khách quan & Quét QR cập nhật thiết bị",
                        htmlContent: "<div class=\"doc-hero\"><h3>CHỐT HOÀN THÀNH SỰ CỐ & CẬP NHẬT HỒ SƠ THIẾT BỊ</h3><p class=\"doc-sub\">Hướng dẫn ghi nhận biên bản khắc phục trên phiếu, xử lý trường hợp trễ SLA khách quan và cập nhật trạng thái máy bằng QR.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Trong chi tiết phiếu: bấm <b>Báo hoàn thành</b> (hoặc <b>Miễn trừ khách quan</b>) · Thiết bị: <b>QUẢN LÝ THIẾT BỊ → Cập nhật trạng thái TB</b></div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Trong chi tiết phiếu: bấm <b>Hoàn thành</b> · Thiết bị: <b>Trang chủ → Quét QR</b></div></div><table class=\"step-table\" border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tr><td class=\"step-num-cell\"><div class=\"step-num\">1</div></td><td class=\"step-body-cell\"><b>Báo hoàn thành sự cố</b><div class=\"step-desc\">Sau khi khắc phục xong và kiểm tra hoạt động ổn định cùng nhân viên siêu thị: bấm nút <b>Báo hoàn thành</b> → điền đầy đủ <b>Nguyên nhân lỗi & Giải pháp đã xử lý</b> (ví dụ: <i>Thay đầu in nhiệt máy POS quầy 2, test in bill OK</i>) → đính kèm ảnh chụp sau sửa chữa (nếu có) → bấm <b>Xác nhận hoàn thành</b>. Phiếu chuyển sang <b>Chờ nghiệm thu</b>.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">2</div></td><td class=\"step-body-cell\"><b>Ghi nhận Miễn trừ nguyên nhân khách quan (khi bị chậm không do lỗi IT)</b><div class=\"step-desc\">Nếu không thể xử lý đúng hạn do mất điện siêu thị, chờ hãng bảo hành gửi linh kiện, hoặc siêu thị yêu cầu hẹn giờ khác: bấm nút <b>Miễn trừ khách quan</b> trên thanh phiếu → chọn lý do & ghi rõ minh chứng để tránh ảnh hưởng chỉ số SLA/KPI.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">3</div></td><td class=\"step-body-cell\"><b>Quét mã QR cập nhật tình trạng thiết bị tại hiện trường</b><div class=\"step-desc\">Nếu phải tháo máy mang đi sửa/bảo hành hoặc thay thế thiết bị dự phòng: mở <b>Trang chủ → Quét QR</b> trên Mobile (hoặc <b>QUẢN LÝ THIẾT BỊ → Cập nhật trạng thái TB</b> trên Web/Desktop) → quét tem trên máy → chọn trạng thái <i>Gửi sửa chữa / bảo hành</i> hoặc <i>Hỏng / Chờ xử lý</i> → nhập ghi chú → <b>Lưu</b>.</div></td></tr></table>"
                    ),
                    HelpArticle(
                        id: "tech_attendance_kpi",
                        title: "2.5. Chấm công GPS theo Lịch trực, Công tác phí & Báo cáo KPI cá nhân",
                        htmlContent: "<div class=\"doc-hero\"><h3>CHẤM CÔNG CA TRỰC GPS & ĐỐI SOÁT KPI HÀNG THÁNG</h3><p class=\"doc-sub\">Hướng dẫn xem lịch phân ca hàng tuần, thao tác Check-in/Check-out đúng chuẩn và tự đối chiếu bảng công/KPI.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Lịch trực: <b>CA TRỰC & LỊCH TRỰC → Phân Ca</b> · Báo cáo: <b>BÁO CÁO & IN ẤN → Báo cáo của tôi</b></div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Lịch trực: <b>Trang chủ → Phân ca</b> · Chấm công: <b>Tab đáy Chấm công</b></div></div><table class=\"step-table\" border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tr><td class=\"step-num-cell\"><div class=\"step-num\">1</div></td><td class=\"step-body-cell\"><b>Kiểm tra Lịch trực tuần trước mỗi ca làm việc</b><div class=\"step-desc\">Vào <b>CA TRỰC & LỊCH TRỰC → Phân Ca</b> (Web/Desktop) hoặc <b>Trang chủ → Phân ca</b> (Mobile) để xem chính xác mã ca trực từng ngày từ Thứ 2 đến Chủ nhật.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">2</div></td><td class=\"step-body-cell\"><b>Thao tác Chấm công Check-in / Check-out trên điện thoại</b><div class=\"step-desc\">Mở tab đáy <b>Chấm công</b> → chọn đúng <b>Ca làm việc</b> hôm nay → chờ biểu tượng GPS xác nhận <i>Trong vùng chấm công hợp lệ</i> → bấm <b>Check-in</b> đầu ca và <b>Check-out</b> cuối ca (có thể nhập ghi chú công tác nếu đang ở siêu thị). Nếu GPS chưa cập nhật, bấm nút <b>Cập nhật lại GPS</b>.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">3</div></td><td class=\"step-body-cell\"><b>Tự đối soát KPI, CSAT & Bảng công tác phí hàng tháng</b><div class=\"step-desc\">Trên Web/Desktop, vào <b>BÁO CÁO & IN ẤN → Báo cáo của tôi</b> → chọn kỳ <b>Tháng</b> rồi kiểm tra đủ 4 tab: <b>Tổng quan Ticket</b>, <b>Đánh giá CSAT & SLA</b> (xem chi tiết sao từng phiếu), <b>KPI cá nhân</b> và <b>Chấm công & Công tác phí</b> (số công + Km di chuyển GPS).</div></td></tr></table><div class=\"callout-warning\"><b>📱 Thiết bị chính chủ:</b> Chấm công bắt buộc thực hiện trên đúng điện thoại đã gắn định danh tài khoản. Nếu đổi máy mới, liên hệ Admin mở khóa liên kết thiết bị trước khi đến ca trực.</div>"
                    ),
                ]
            ),
            HelpCategory(
                title: "Nghiệp Vụ Chuyên Viên (Khối Ứng Dụng / Tổ Chuyên Môn)",
                iconName: "laptopcomputer.and.iphone",
                defaultExpanded: true,
                targetRoles: ["SPECIALIST"],
                articles: [
                    HelpArticle(
                        id: "spec_receive",
                        title: "2.1. Tiếp nhận phiếu Tổ nghiệp vụ (TO_*) & Cảnh báo giọng nói TTS",
                        htmlContent: "<div class=\"doc-hero\"><h3>TIẾP NHẬN SỰ CỐ CHUYÊN SÂU THEO TỔ NGHIỆP VỤ</h3><p class=\"doc-sub\">Cách nhận phiếu được điều phối đích danh hoặc phiếu nằm trong Hàng chờ Tổ chuyên môn (TOPOS, MMS, SAP, Dữ liệu, Mạng...).</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Menu trái → <b>Hỗ trợ trực tuyến</b> → tab <b>Đang mở</b></div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Tab đáy <b>Hỗ trợ</b> → tab <b>Đang mở</b></div></div><table class=\"step-table\" border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tr><td class=\"step-num-cell\"><div class=\"step-num\">1</div></td><td class=\"step-body-cell\"><b>Phân biệt phiếu gán đích danh & phiếu Hàng chờ Tổ (Team Pool)</b><div class=\"step-desc\">Trong <b>Hỗ trợ trực tuyến</b>, bạn thấy cả: (1) Phiếu HelpDesk gán đích danh email bạn, và (2) Phiếu gán chung cho <b>Tổ nghiệp vụ</b> của bạn (ví dụ: <i>Tổ Kỹ thuật Ứng dụng</i>, <i>Tổ Dữ liệu & Báo cáo</i>, <i>Tổ Hạ tầng Mạng</i>, <i>Tổ An toàn Thông tin</i>) đang chờ chuyên viên nhận xử lý.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">2</div></td><td class=\"step-body-cell\"><b>Kiểm tra nhãn Ứng dụng & Nhận xử lý ngay để dừng đồng hồ SLA</b><div class=\"step-desc\">Mở phiếu → kiểm tra nhãn <b>Ứng dụng / Hệ thống lỗi</b>, nội dung mô tả, ảnh lỗi và ghi chú từ HelpDesk → bấm ngay nút <b>💻 Tiếp nhận: Từ xa</b> (hoặc <b>🛵 Tiếp nhận: Di chuyển</b> nếu cần hỗ trợ trực tiếp tại đơn vị). Khi bạn bấm tiếp nhận phiếu từ Hàng chờ Tổ, hệ thống tự gán bạn là người xử lý chính.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">3</div></td><td class=\"step-body-cell\"><b>Nghe cảnh báo giọng nói tiếng Việt (TTS)</b><div class=\"step-desc\">Giữ tab Web/Desktop đang mở và đã cấp quyền âm thanh: mỗi khi có phiếu mới điều phối vào Tổ của bạn hoặc người gửi nhắn tin mới, hệ thống tự động đọc thông báo tiếng Việt để tránh trễ SLA.</div></td></tr></table>"
                    ),
                    HelpArticle(
                        id: "spec_process_call",
                        title: "2.2. Xử lý sự cố, Đồng bộ phản hồi Email & Gọi In-App 2 chiều",
                        htmlContent: "<div class=\"doc-hero\"><h3>PHỐI HỢP XỬ LÝ SỰ CỐ PHẦN MỀM & ĐÀM THOẠI IN-APP</h3><p class=\"doc-sub\">Thao tác trao đổi đa kênh và gọi thoại trực tiếp với đơn vị báo sự cố ngay trong màn hình chi tiết phiếu.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Mở phiếu trong <b>Hỗ trợ trực tuyến</b> → sử dụng <b>Khung chat</b> & nút <b>📞 Gọi Người gửi / Gọi HelpDesk / Gọi Admin</b> trên đầu phiếu</div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Mở phiếu trong tab <b>Hỗ trợ</b> → nhập phản hồi hoặc bấm biểu tượng <b>📞 Gọi thoại</b></div></div><table class=\"step-table\" border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tr><td class=\"step-num-cell\"><div class=\"step-num\">1</div></td><td class=\"step-body-cell\"><b>Trao đổi & gửi hướng dẫn khắc phục trong khung chat</b><div class=\"step-desc\">Nhập hướng dẫn thao tác, mã cấu hình hoặc đính kèm ảnh chụp minh họa vào khung hội thoại. Với các phiếu có nguồn từ <b>Email M365</b>, mọi phản hồi của bạn sẽ tự động gửi thành email trả lời đúng vào hộp thư của người yêu cầu.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">2</div></td><td class=\"step-body-cell\"><b>Gọi thoại In-App trực tiếp với người dùng siêu thị/phòng ban</b><div class=\"step-desc\">Khi cần xác minh dữ liệu kiểm kê, mở khóa user MMS hoặc hướng dẫn trực tiếp qua thao tác màn hình: bấm <b>📞 Gọi Người gửi</b> ngay trên thanh tiêu đề phiếu để đàm thoại 2 chiều miễn phí. Cần hỏi thêm bối cảnh điều phối thì bấm <b>📞 Gọi HelpDesk / Gọi Admin</b>.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">3</div></td><td class=\"step-body-cell\"><b>Xử lý phiếu có yêu cầu phối hợp nhiều bộ phận</b><div class=\"step-desc\">Nếu sự cố vừa liên quan phần mềm vừa cần kiểm tra thiết bị tại quầy, bạn có thể nhắn trực tiếp với HelpDesk ngay trong luồng chat hoặc dùng nút <b>Chuyển giao</b> để phối hợp KTV địa bàn.</div></td></tr></table>"
                    ),
                    HelpArticle(
                        id: "spec_handover_resolve",
                        title: "2.3. Bàn giao đồng nghiệp cùng Tổ, Trả HelpDesk & Báo hoàn thành",
                        htmlContent: "<div class=\"doc-hero\"><h3>BÀN GIAO CHUYÊN VIÊN CÙNG TỔ, TRẢ HELPDESK & CHỐT HOÀN THÀNH</h3><p class=\"doc-sub\">Thao tác chuẩn khi cần chuyển phiếu trong nội bộ Tổ nghiệp vụ, trả về HelpDesk hoặc đóng vòng xử lý.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Thanh công cụ đầu phiếu: <b>Chuyển giao / Bàn giao ca</b> · <b>Miễn trừ khách quan</b> · <b>Báo hoàn thành</b></div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Trong chi tiết phiếu trên Android/iOS: nút <b>Chuyển giao</b> & nút <b>Hoàn thành</b></div></div><table class=\"step-table\" border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tr><td class=\"step-num-cell\"><div class=\"step-num\">1</div></td><td class=\"step-body-cell\"><b>Bàn giao cho Chuyên viên khác cùng Tổ</b><div class=\"step-desc\">Bấm <b>Chuyển giao / Bàn giao ca</b> → chọn <b>Chuyển cho Chuyên viên / KTV khác</b>. Hệ thống tự động ưu tiên xếp <b>đồng nghiệp cùng Tổ nghiệp vụ → Đang Online → Ít phiếu nhất</b> lên đầu danh sách → chọn người nhận → bấm chip lý do bàn giao (hoặc tự nhập) → bấm <b>Xác nhận</b>.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">2</div></td><td class=\"step-body-cell\"><b>Chuyển trả phiếu về HelpDesk</b><div class=\"step-desc\">Nếu kiểm tra thấy đây là lỗi phần cứng/máy in tại siêu thị hoặc chuyển nhầm Tổ nghiệp vụ → trong hộp thoại <b>Chuyển giao</b> chọn <b>Trả lại HelpDesk điều phối</b> → chọn lý do → <b>Xác nhận</b>.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">3</div></td><td class=\"step-body-cell\"><b>Báo hoàn thành & Xin miễn trừ SLA khách quan (nếu có)</b><div class=\"step-desc\">Khi đã khắc phục xong lỗi phần mềm/dữ liệu → bấm <b>Báo hoàn thành</b> → ghi rõ <b>Nguyên nhân & Biện pháp xử lý</b> (kèm ảnh kết quả nếu cần) → bấm <b>Xác nhận hoàn thành</b>. Phiếu chuyển sang <b>Chờ nghiệm thu</b> và tự gửi email mời đơn vị đánh giá 1-Click. Nếu chậm do chờ hãng/đối tác hoặc đơn vị chưa cung cấp đủ dữ liệu, bấm <b>Miễn trừ khách quan</b> để ghi nhận.</div></td></tr></table>"
                    ),
                    HelpArticle(
                        id: "spec_attendance_kpi",
                        title: "2.4. Lịch trực Phân Ca, Chấm công GPS & Xem KPI cá nhân",
                        htmlContent: "<div class=\"doc-hero\"><h3>QUẢN LÝ CA TRỰC, CHẤM CÔNG & ĐỐI SOÁT KPI CHUYÊN VIÊN</h3><p class=\"doc-sub\">Đường dẫn kiểm tra lịch trực tuần, chấm công trên điện thoại và theo dõi điểm KPI cá nhân.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Lịch trực: <b>CA TRỰC & LỊCH TRỰC → Phân Ca</b> · Báo cáo: <b>BÁO CÁO & IN ẤN → Báo cáo của tôi</b></div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Tab đáy <b>Chấm công</b> và <b>Trang chủ → Phân ca</b></div></div><table class=\"step-table\" border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tr><td class=\"step-num-cell\"><div class=\"step-num\">1</div></td><td class=\"step-body-cell\"><b>Tra cứu Lịch trực tuần</b><div class=\"step-desc\">Vào <b>CA TRỰC & LỊCH TRỰC → Phân Ca</b> (Web/Desktop) hoặc <b>Trang chủ → Phân ca</b> (Mobile) để theo dõi ca trực các ngày trong tuần và ngày trực cuối tuần/lễ.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">2</div></td><td class=\"step-body-cell\"><b>Chấm công Check-in / Check-out trên Mobile</b><div class=\"step-desc\">Vào tab đáy <b>Chấm công</b> trên đúng điện thoại chính chủ → chọn đúng <b>Ca làm việc</b> → kiểm tra tín hiệu GPS hợp lệ → bấm <b>Check-in</b> đầu ca và <b>Check-out</b> cuối ca.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">3</div></td><td class=\"step-body-cell\"><b>Theo dõi KPI & Đánh giá CSAT hàng tháng</b><div class=\"step-desc\">Trên Web/Desktop, vào <b>BÁO CÁO & IN ẤN → Báo cáo của tôi</b> → chọn tháng để xem đầy đủ 4 tab: số lượng ticket hoàn thành, tỷ lệ đúng hạn SLA, điểm sao CSAT 4 tiêu chí và bảng công tháng.</div></td></tr></table>"
                    ),
                ]
            ),
            HelpCategory(
                title: "Nghiệp Vụ Tổng Đài Điều Phối (HelpDesk)",
                iconName: "headphones.circle.fill",
                defaultExpanded: true,
                targetRoles: ["HELPDESK"],
                articles: [
                    HelpArticle(
                        id: "hd_intake",
                        title: "2.1. Tiếp nhận sự cố đa kênh (App / Email M365) & Tạo hộ phiếu hotline",
                        htmlContent: "<div class=\"doc-hero\"><h3>TIẾP NHẬN ĐA KÊNH & KIỂM SOÁT HÀNG CHỜ SỰ CỐ</h3><p class=\"doc-sub\">Thao tác lọc hàng chờ, nhận cảnh báo giọng nói TTS và tạo hộ phiếu khi siêu thị gọi điện trực tiếp.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Menu trái → <b>Hỗ trợ trực tuyến</b> (con số màu đỏ hiển thị tổng phiếu đang mở toàn hệ thống)</div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Tab đáy <b>Hỗ trợ</b></div></div><table class=\"step-table\" border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tr><td class=\"step-num-cell\"><div class=\"step-num\">1</div></td><td class=\"step-body-cell\"><b>Lọc nhanh hàng chờ cần xử lý ngay</b><div class=\"step-desc\">Tại thanh lọc trên cùng của <b>Hỗ trợ trực tuyến</b>: chọn lọc Trạng thái <b>Chờ tiếp nhận</b> (ưu tiên điều phối trước tiên) và lọc Kênh nguồn (<b>App</b>, <b>Email</b> — đồng bộ tự động từ hộp thư M365, <b>Zalo OA</b>). Dải màu mép trái mỗi thẻ phiếu báo mức khẩn cấp SLA (Đỏ: khẩn cấp / quá hạn, Cam: ưu tiên cao, Vàng: chờ nghiệm thu).</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">2</div></td><td class=\"step-body-cell\"><b>Tận dụng cảnh báo giọng nói tiếng Việt (TTS)</b><div class=\"step-desc\">Bật âm thanh trình duyệt/Desktop: mỗi khi có phiếu mới từ App/Email đổ về, có phiếu bị KTV trả lại hoặc sắp vi phạm SLA, hệ thống sẽ tự đọc cảnh báo tiếng Việt giúp trực tổng đài không bỏ sót.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">3</div></td><td class=\"step-body-cell\"><b>Tạo hộ phiếu khi nhận cuộc gọi hotline ngoài hệ thống</b><div class=\"step-desc\">Bấm nút <b>+ Gửi Yêu Cầu Hỗ Trợ</b> → chọn đúng <b>Đơn vị / Siêu thị</b> gọi đến → nhập <i>Tiêu đề sự cố</i>, <i>Người liên hệ/SĐT</i>, <i>Loại lỗi</i> & <i>Mức ưu tiên</i> → bấm <b>Gửi yêu cầu</b> rồi tiến hành điều phối ngay.</div></td></tr></table>"
                    ),
                    HelpArticle(
                        id: "hd_dispatch",
                        title: "2.2. Điều phối thông minh: KTV Cụm, Tổ Chuyên viên, Phối hợp & Email ngoài",
                        htmlContent: "<div class=\"doc-hero\"><h3>QUY TRÌNH ĐIỀU PHỐI THÔNG MINH ĐẾN ĐÚNG NGƯỜI — ĐÚNG TỔ</h3><p class=\"doc-sub\">Hướng dẫn sử dụng đầy đủ các chế độ trong hộp thoại Điều phối để tối ưu thời gian xử lý SLA.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Mở phiếu trong <b>Hỗ trợ trực tuyến</b> → bấm nút <b>Điều phối</b> trên thanh tiêu đề phiếu</div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Mở phiếu trong tab <b>Hỗ trợ</b> → bấm nút <b>Điều phối</b></div></div><table class=\"step-table\" border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tr><td class=\"step-num-cell\"><div class=\"step-num\">1</div></td><td class=\"step-body-cell\"><b>Chọn đúng luồng: Kỹ thuật viên địa bàn (KTV) hay Chuyên viên Ứng dụng</b><div class=\"step-desc\">• <b>Tab Kỹ thuật viên địa bàn (KTV):</b> Dùng cho lỗi phần cứng, POS, máy in, camera, mạng nội bộ siêu thị. Chọn <b>Phòng ban xử lý</b> (mặc định <i>IT TẬP TRUNG</i>) → chọn <b>Cụm khu vực</b> (nạp động theo danh mục Khu vực) → chọn KTV đích danh (hoặc để trống để gửi chung cho cả Cụm).<br/>• <b>Tab Chuyên viên Khối Ứng dụng:</b> Dùng cho lỗi phần mềm (TOPOS, MMS, SAP, Báo cáo, Dữ liệu...). Chọn <b>Tổ nghiệp vụ (TO_*)</b> → chọn đúng <b>Ứng dụng gặp lỗi</b> → chọn Chuyên viên đích danh hoặc gửi vào Hàng chờ Tổ.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">2</div></td><td class=\"step-body-cell\"><b>Dựa vào thứ tự gợi ý thông minh (Online / Trong ca / Tải việc)</b><div class=\"step-desc\">Danh sách KTV/Chuyên viên tự động hiển thị trạng thái <b>🟢 Online / Đang trong ca trực</b> và <b>số phiếu đang mở</b> của từng người, tự xếp người rảnh nhất lên trên để phân bổ tải công bằng.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">3</div></td><td class=\"step-body-cell\"><b>Điều động thêm KTV phối hợp (Co-tech) hoặc Chuyển Email ngoài</b><div class=\"step-desc\">• <b>Phối hợp xử lý:</b> Với sự cố lớn cần nhiều người hỗ trợ, chuyển chế độ sang <b>Điều động thêm KTV phối hợp</b> → chọn KTV thứ 2/3 → lưu (có thể gỡ KTV phối hợp ngay trong form).<br/>• <b>Nhà cung cấp / Đơn vị ngoài:</b> Bật tùy chọn <b>Gửi email người xử lý tùy chỉnh</b>, nhập họ tên & email để hệ thống gửi thông báo kèm đường link xác nhận xử lý 1-Click.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">4</div></td><td class=\"step-body-cell\"><b>Chọn nhanh ghi chú chỉ đạo & Gửi lệnh</b><div class=\"step-desc\">Bấm chọn nhanh chip ghi chú điều phối (hoặc tự nhập yêu cầu ưu tiên) → bấm <b>Xác nhận điều phối</b>. Hệ thống tự gửi thông báo đẩy, đọc TTS và gửi email M365 đến người được gán.</div></td></tr></table>"
                    ),
                    HelpArticle(
                        id: "hd_shifts_monitor",
                        title: "2.3. Lập Lịch Phân Ca tuần, Giám sát Online KTV, Bản đồ GPS & Gọi In-App",
                        htmlContent: "<div class=\"doc-hero\"><h3>ĐIỀU HÀNH LỊCH TRỰC TUẦN & GIÁM SÁT HIỆN TRƯỜNG REALTIME</h3><p class=\"doc-sub\">Cách xếp ca tuần đồng bộ với Điều phối tự động, xử lý đổi ca nóng trong ngày và theo dõi GPS KTV.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Menu trái → <b>QUẢN LÝ NHÂN SỰ</b> → <b>Phân Ca</b> · <b>Online KTV</b> · <b>Danh bạ nhân sự</b></div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Tab đáy <b>Trang chủ → Phân ca</b> · Trong phiếu: nút <b>Xem lộ trình</b> & <b>📞 Gọi thoại</b></div></div><table class=\"step-table\" border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tr><td class=\"step-num-cell\"><div class=\"step-num\">1</div></td><td class=\"step-body-cell\"><b>Xếp lịch trực tuần trong mục Phân Ca (bắt buộc bấm Lưu Phân Ca)</b><div class=\"step-desc\">Vào <b>QUẢN LÝ NHÂN SỰ → Phân Ca</b> → chọn tuần cần lập lịch → dùng nút <b>📋 Sao chép tuần trước</b> (để lấy nhanh mẫu lịch cũ), <b>+ Thêm KTV</b> (thêm nhân sự mới vào bảng), hoặc <b>Gán ca nhanh</b> (gán 1 mã ca cho nhiều người/ngày). Bấm trực tiếp vào từng ô <code>T2–CN</code> để đổi mã ca → <b>bấm nút <code>Lưu Phân Ca</code></b> để đồng bộ ngay với <i>Điều phối tự động</i> và <i>Online KTV</i>. Bấm <b>Xuất Excel</b> nếu cần gửi lịch.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">2</div></td><td class=\"step-body-cell\"><b>Giám sát Online KTV & Gán / Đổi ca nóng trong ngày</b><div class=\"step-desc\">Vào <b>QUẢN LÝ NHÂN SỰ → Online KTV</b> → kiểm tra tức thời ai đang <b>Online / Đang trực / Ngoại tuyến</b>. Nếu có KTV nghỉ đột xuất trong ngày, bấm nút <b>Gán ca / Đổi ca</b> ngay trên thẻ KTV đó để cập nhật nóng lịch trực hôm nay.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">3</div></td><td class=\"step-body-cell\"><b>Theo dõi GPS di chuyển & Gọi đàm thoại In-App</b><div class=\"step-desc\">Trong màn hình chi tiết phiếu: bấm <b>Xem lộ trình</b> để xem vị trí GPS & ETA của KTV đang đi siêu thị; bấm <b>📞 Gọi Người gửi</b> hoặc <b>📞 Gọi KTV / Chuyên viên</b> để liên hệ 2 chiều miễn phí ngay trên hệ thống.</div></td></tr></table>"
                    ),
                    HelpArticle(
                        id: "hd_close_reports",
                        title: "2.4. Nghiệm thu, Đóng/Hủy phiếu, Miễn trừ SLA & Trung tâm Báo cáo",
                        htmlContent: "<div class=\"doc-hero\"><h3>CHỐT NGHIỆM THU, XỬ LÝ NGOẠI LỆ & BÁO CÁO CHẤT LƯỢNG</h3><p class=\"doc-sub\">Thao tác chốt vòng đời phiếu hỗ trợ và khai thác 4 tab báo cáo tổng hợp tại Trung tâm Báo cáo.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Trong chi tiết phiếu: <b>Nghiệm thu & Đóng phiếu</b> / <b>Từ chối / Đóng phiếu</b> · Báo cáo: <b>BÁO CÁO & IN ẤN → Trung tâm Báo cáo</b></div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Tab đáy <b>Hỗ trợ</b> (xử lý đóng phiếu) · Khuyến nghị xuất báo cáo Excel/PDF trên Web/Desktop</div></div><table class=\"step-table\" border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tr><td class=\"step-num-cell\"><div class=\"step-num\">1</div></td><td class=\"step-body-cell\"><b>Nghiệm thu & Đóng phiếu hoặc Gửi nhắc đánh giá Email</b><div class=\"step-desc\">Với phiếu ở trạng thái <b>Chờ nghiệm thu</b>: sau khi xác nhận kết quả xử lý ổn định, bấm <b>Nghiệm thu & Đóng phiếu</b>. Với phiếu nguồn Email mà đơn vị chưa chấm sao, bấm nút <b>Gửi email nghiệm thu & đánh giá chất lượng</b> để gửi lại link chấm sao 1-Click.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">2</div></td><td class=\"step-body-cell\"><b>Từ chối / Hủy phiếu trùng lặp & Thiết lập Miễn trừ SLA khách quan</b><div class=\"step-desc\">• Phiếu gửi trùng, test hoặc không hợp lệ: bấm <b>Từ chối / Đóng phiếu</b> (hoặc <b>Hủy / Đóng phiếu</b>) kèm lý do → hệ thống tự loại khỏi mẫu số tính SLA/KPI.<br/>• Phiếu chậm do yếu tố khách quan (mất điện, chờ nhà cung cấp...): bấm <b>Thiết lập Miễn trừ nguyên nhân khách quan</b> để ghi nhận minh chứng bảo vệ SLA.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">3</div></td><td class=\"step-body-cell\"><b>Xuất báo cáo vận hành tại Trung tâm Báo cáo</b><div class=\"step-desc\">Vào <b>BÁO CÁO & IN ẤN → Trung tâm Báo cáo</b> → chọn kỳ <b>Tháng</b> chung → chuyển qua 4 tab (<b>Tổng quan Ticket</b>, <b>Đánh giá CSAT & SLA</b>, <b>Báo cáo KPI</b>, <b>Chấm công</b>) → bấm <b>Xuất Excel</b> hoặc <b>Xem & In A4 / PDF</b>.</div></td></tr></table>"
                    ),
                ]
            ),
            HelpCategory(
                title: "Quản Trị Hệ Thống Toàn Diện (Admin)",
                iconName: "gearshape.2.fill",
                defaultExpanded: true,
                targetRoles: ["ADMIN"],
                articles: [
                    HelpArticle(
                        id: "adm_org_structure",
                        title: "3.1. Thiết lập Cơ cấu tổ chức (5 Tab Danh mục: Phòng ban, Đơn vị, Cụm, Tổ)",
                        htmlContent: "<div class=\"doc-hero\"><h3>XÂY DỰNG CƠ CẤU TỔ CHỨC & DANH MỤC GỐC (5 TAB)</h3><p class=\"doc-sub\">Thiết lập chuẩn dữ liệu nền để Điều phối thông minh, Lịch trực, GPS và Phân quyền hoạt động chính xác.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Menu trái → <b>QUẢN LÝ NHÂN SỰ → Cơ cấu tổ chức</b></div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Khuyến nghị thao tác quản trị danh mục trên <b>Web Portal</b> hoặc <b>Desktop</b></div></div><table class=\"data-table\"><thead><tr><th>Tab trong \"Cơ cấu tổ chức\"</th><th>Thao tác chuyên môn & Ý nghĩa kỹ thuật</th></tr></thead><tbody><tr><td><b>1. 🏢 Phòng ban</b></td><td>Bấm <b>+ Thêm phòng ban</b> và chọn đúng <b>Loại hình nghiệp vụ</b>: <code>GENERAL</code> (Phòng ban thường), <code>WAREHOUSE</code> (Kho & Cấp phát), <code>INCIDENT_HANDLER</code> (Kỹ thuật xử lý sự cố — ví dụ <i>IT TẬP TRUNG</i>), <code>HELPDESK</code> (Tổng đài điều phối), <code>APPLICATION_SUPPORT</code> (Khối Ứng dụng).</td></tr><tr><td><b>2. 🏬 Đơn vị / Chi nhánh</b></td><td>Khai báo danh sách siêu thị/cửa hàng kèm <b>Cụm khu vực</b> và tọa độ <b>GPS (Vĩ độ/Kinh độ)</b> để hệ thống tự tính bán kính chấm công và Km công tác phí. Có thể mở <b>Danh bạ Siêu thị Gợi ý</b> → bấm <b>⚡ Nạp 123 siêu thị chuẩn</b> để khởi tạo nhanh.</td></tr><tr><td><b>3. 🗺️ Khu Vực / Vùng (Cụm)</b></td><td>Tạo các cụm địa bàn (VD: <i>Cụm HCM 1, Cụm Miền Tây...</i>). Danh sách Cụm này nạp tự động vào form <b>Điều phối KTV</b>, <b>Phân Ca</b> và bộ lọc <b>Trung tâm Báo cáo</b>.</td></tr><tr><td><b>4. 💻 Tổ nghiệp vụ</b></td><td>Khai báo các Tổ Chuyên viên (<code>TO_KY_THUAT_UNG_DUNG</code>, <code>TO_DU_LIEU_BAO_CAO</code>, <code>TO_HA_TANG_MANG</code>, <code>TO_AN_TOAN_THONG_TIN</code>...) kèm danh sách phần mềm phụ trách (<i>TOPOS, MMS, SAP...</i>) để HelpDesk định tuyến chính xác.</td></tr><tr><td><b>5. 🏷️ Loại phòng ban</b></td><td>Quản lý danh mục chuẩn hóa loại phòng ban trong doanh nghiệp.</td></tr></tbody></table>"
                    ),
                    HelpArticle(
                        id: "adm_users_roles",
                        title: "3.2. Quản lý Người dùng, 8 Vai trò, Ủy quyền, Device Binding & Reset mật khẩu",
                        htmlContent: "<div class=\"doc-hero\"><h3>QUẢN TRỊ NGƯỜI DÙNG & PHÂN QUYỀN 8 VAI TRÒ</h3><p class=\"doc-sub\">Hướng dẫn tạo tài khoản gửi mật khẩu tự động qua M365, mở khóa thiết bị chấm công và cấu hình quyền ủy quyền.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Menu trái → <b>QUẢN LÝ NHÂN SỰ → Quản lý nhân sự</b> (gồm 4 Tab chuyên biệt)</div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Tab đáy <b>Trang chủ → Quản lý nhân sự</b> (tác vụ nhanh trên di động)</div></div><table class=\"step-table\" border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tr><td class=\"step-num-cell\"><div class=\"step-num\">1</div></td><td class=\"step-body-cell\"><b>Tab 1 — Thêm người dùng mới (Tự gửi email M365)</b><div class=\"step-desc\">Điền <i>Email, Họ tên, Mã nhân viên, SĐT</i> → chọn đúng 1 trong <b>8 vai trò chuẩn</b> (<i>ADMIN, HELPDESK, TECH, SPECIALIST, MANAGER, WAREHOUSE, DEPT_STAFF, STAFF</i>) → gắn đúng <b>Đơn vị / Phòng ban</b>. Lưu ý quan trọng: tài khoản <b>TECH</b> bắt buộc gắn <b>Cụm khu vực</b>; tài khoản <b>SPECIALIST</b> bắt buộc gắn <b>Tổ nghiệp vụ (TO_*)</b>. Khi bấm lưu, hệ thống tự gửi email thông tin đăng nhập qua M365.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">2</div></td><td class=\"step-body-cell\"><b>Tab 2 — Danh sách nhân sự, Khóa tài khoản & Mở khóa Thiết bị chính chủ</b><div class=\"step-desc\">Tìm nhân sự theo tên/email/MNV → bấm <b>Khóa / Mở khóa</b> khi nhân sự nghỉ việc hoặc tạm ngưng. Khi KTV/Chuyên viên đổi điện thoại mới không chấm công được, mở dòng tài khoản đó → bấm <b>Mở khóa thiết bị (Reset Device Binding)</b>.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">3</div></td><td class=\"step-body-cell\"><b>Tab 3 — Phân quyền vai trò & Cấp quyền ủy quyền bổ sung</b><div class=\"step-desc\">Thay đổi vai trò hoặc tích chọn quyền mở rộng cho từng cá nhân: <code>ACCESS_DEVICES</code> (mở phân hệ Thiết bị), <code>ACCESS_PERSONNEL</code> (xem lịch trực/chấm công), <code>ACCESS_REPORTS</code> (mở báo cáo), <code>MANAGE_CATEGORY_ONLY</code>, cờ <b>Cụm trưởng (isClusterLeader)</b> để xem Online KTV, hoặc bật quyền quản lý nhân sự cho HelpDesk.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">4</div></td><td class=\"step-body-cell\"><b>Tab 4 — Đặt lại mật khẩu (tự gửi về hộp thư M365)</b><div class=\"step-desc\">Tìm tài khoản yêu cầu hỗ trợ mật khẩu → bấm <b>Đặt lại mật khẩu</b> → hệ thống cập nhật mật khẩu mới an toàn và gửi thẳng về email M365 của người dùng.</div></td></tr></table>"
                    ),
                    HelpArticle(
                        id: "adm_settings_12tabs",
                        title: "3.3. Cấu hình Hệ thống: Tích hợp Email M365, Ca kíp/GPS/SLA & Nút gạt tính năng",
                        htmlContent: "<div class=\"doc-hero\"><h3>CẤU HÌNH HỆ THỐNG CHUYÊN SÂU (12 TAB CÀI ĐẶT)</h3><p class=\"doc-sub\">Đường dẫn chính xác từng tab trong màn hình Cài đặt hệ thống để vận hành ổn định toàn doanh nghiệp.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Menu trái (góc dưới) → <b>Cài đặt hệ thống</b> (gõ từ khóa vào ô tìm kiếm bên trái để nhảy nhanh tới tab cần cấu hình)</div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Khuyến nghị cấu hình trên <b>Web Portal</b> hoặc <b>Desktop</b></div></div><table class=\"data-table\"><thead><tr><th>Tab trong \"Cài đặt hệ thống\"</th><th>Thiết lập nghiệp vụ trọng yếu</th></tr></thead><tbody><tr><td><b>Doanh nghiệp & Logo</b></td><td>Cập nhật Tên công ty, MST, Địa chỉ, Email quản trị và tải lên Logo thương hiệu.</td></tr><tr><td><b>Tích hợp Email</b></td><td>Cấu hình <b>Microsoft 365 Graph API</b> (<i>Tenant ID, Client ID, Client Secret, Hộp thư hỗ trợ</i>), bật tự động quét email tạo phiếu, gửi mail phản hồi 2 chiều và cấu hình đường dẫn <b>Đánh giá 1-Click 5★ / Xử lý 1-Click</b>.</td></tr><tr><td><b>Ca kíp, GPS & SLA</b></td><td>Đặt khung giờ 4 ca trực, giờ hành chính HelpDesk, ngày lễ, <b>Bán kính GPS (Geofence)</b>, công thức <b>Công tác phí (Km GPS)</b>, định mức <b>Điều phối tự động</b> (số phiếu tối đa/KTV, cho phép điều phối chéo cụm) và <b>Ma trận cam kết SLA</b> → bấm <b>Lưu Cấu Hình Ca Kíp & SLA</b>.</td></tr><tr><td><b>Cấu hình tính năng</b></td><td>Bật/tắt GPS chấm công, giới hạn dung lượng ảnh (2–20MB), tự động nghiệm thu, và cấu hình <b>Backend Worker tự động xóa ticket đã đóng</b> sau 1 / 3 / 6 / 12 tháng.</td></tr><tr><td><b>Hệ thống chung</b></td><td>Khóa/mở quyền xem báo cáo đánh giá & chấm công của người dùng thường, cấu hình API Bản đồ.</td></tr><tr><td><b>Thông báo & Banner</b></td><td>Phát sóng thông báo hoặc dải chữ chạy (TopBar Banner) tức thời đến toàn bộ nhân sự đang trực tuyến.</td></tr><tr><td><b>Vận hành & Bảo trì</b></td><td>Bật chế độ bảo trì có lời nhắn khi nâng cấp hệ thống (chỉ tài khoản Admin vẫn truy cập được).</td></tr><tr><td><b>Phát hành App (OTA)</b></td><td>Tải lên gói cài đặt <code>.apk</code> / <code>.exe</code> mới và cập nhật thông tin phiên bản cho cổng tải về.</td></tr></tbody></table>"
                    ),
                    HelpArticle(
                        id: "adm_backup_audit_print",
                        title: "3.4. Sao lưu & Phục hồi CSDL, Nhật ký hoạt động & Mẫu in chuẩn NĐ 30",
                        htmlContent: "<div class=\"doc-hero\"><h3>AN TOÀN DỮ LIỆU, TRUY VẾT NHẬT KÝ & CHUẨN HÓA MẪU IN</h3><p class=\"doc-sub\">Quy trình sao lưu/phục hồi dữ liệu an toàn, kiểm tra lịch sử thao tác và chuẩn hóa biểu mẫu in toàn hệ thống.</p><div style=\"margin-top:6px\"><span class=\"p-tag\" style=\"background:#0284c7;color:#ffffff\">Web</span><span class=\"p-tag\" style=\"background:#7c3aed;color:#ffffff\">Desktop</span><span class=\"p-tag\" style=\"background:#16a34a;color:#ffffff\">Android</span><span class=\"p-tag\" style=\"background:#334155;color:#ffffff\">iOS</span></div></div><div class=\"callout\" style=\"margin-top:0\"><div><b>🖥️ Web / Desktop:</b> Menu trái (góc dưới) → <b>Cài đặt hệ thống</b> → chọn tab <b>Dữ liệu & Sao lưu</b> · <b>Nhật ký hoạt động</b> · <b>Mẫu in & Quốc hiệu</b></div><div style=\"margin-top:3px\"><b>📱 Android / iOS:</b> Thực hiện trên <b>Web Portal</b> hoặc <b>Desktop</b></div></div><table class=\"step-table\" border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tr><td class=\"step-num-cell\"><div class=\"step-num\">1</div></td><td class=\"step-body-cell\"><b>Sao lưu dữ liệu định kỳ (Backup)</b><div class=\"step-desc\">Vào <b>Cài đặt hệ thống → Dữ liệu & Sao lưu</b> → chọn thư mục lưu (trên Desktop hỗ trợ ổ đĩa cục bộ, ổ cứng ngoài hoặc thư mục mạng Data Center) → bấm <b>Sao lưu ngay</b> để kết xuất tệp backup đầy đủ dữ liệu doanh nghiệp.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">2</div></td><td class=\"step-body-cell\"><b>Phục hồi dữ liệu khẩn cấp (Restore)</b><div class=\"step-desc\">Trong tab <b>Dữ liệu & Sao lưu</b> → chọn tệp backup hợp lệ → bấm <b>Phục hồi</b> → hệ thống yêu cầu <b>nhập chính xác mật khẩu Admin</b> để xác thực chống thao tác nhầm trước khi ghi đè đồng bộ lại CSDL.</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">3</div></td><td class=\"step-body-cell\"><b>Kiểm tra Nhật ký hoạt động (Audit Log)</b><div class=\"step-desc\">Vào <b>Cài đặt hệ thống → Nhật ký hoạt động</b> để truy vết thời gian thực các sự kiện quan trọng (thay đổi cấu hình, xóa phiếu, phân quyền, khóa tài khoản, sao lưu/phục hồi).</div></td></tr><tr><td class=\"step-num-cell\"><div class=\"step-num\">4</div></td><td class=\"step-body-cell\"><b>Chuẩn hóa Mẫu in & Quốc hiệu (NĐ 30)</b><div class=\"step-desc\">Vào <b>Cài đặt hệ thống → Mẫu in & Quốc hiệu</b> → thiết lập Quốc hiệu, Tiêu ngữ, tên đơn vị chủ quản, khổ giấy A4 và bố cục chữ ký (2/3/4 cột). Cấu hình này tự động áp dụng đồng nhất cho toàn bộ <b>Trung tâm Báo cáo</b> và <b>Biên bản Thiết bị</b>.</div></td></tr></table><div class=\"callout-danger\"><b>🛑 Cảnh báo khi Phục hồi (Restore):</b> Thao tác phục hồi sẽ ghi đè dữ liệu hiện tại của toàn doanh nghiệp và không thể hoàn tác. Luôn tạo 1 bản <b>Sao lưu ngay</b> mới nhất trước khi thực hiện Restore.</div>"
                    ),
                ]
            ),
        ]
    }
}
