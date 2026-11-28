import SwiftUI
import SafariServices
import WebKit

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
    @State private var showSafari: Bool = false
    @State private var safariURL: URL? = nil
    @State private var selectedRoleFilter: String = "ADMIN"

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
        if user.isStaff { return "STAFF" }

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
        default: return ""
        }
    }

    // Chỉ Quản trị viên (Admin / Super Admin) mới có quyền lọc xem tài liệu của các vai trò khác
    private var isAdminOnly: Bool {
        return normRole == "ADMIN"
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
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 10)
                    }
                    .background(Color.appSecondaryDarkBlue)

                    // CONTENT
                    if let article = selectedArticle {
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

                                    // Lọc vai trò CHỈ hiển thị cho Quản trị viên (Admin / Super Admin)
                                    if isAdminOnly {
                                        ScrollView(.horizontal, showsIndicators: false) {
                                            HStack(spacing: 8) {
                                                let filterOptions: [(key: String, label: String)] = [
                                                    ("ADMIN", "Admin"),
                                                    ("HELPDESK", "HelpDesk"),
                                                    ("TECH", "KTV"),
                                                    ("SPECIALIST", "Chuyên viên"),
                                                    ("MANAGER", "Quản lý"),
                                                    ("WAREHOUSE", "Kho"),
                                                    ("DEPT_STAFF", "NV Phòng ban"),
                                                    ("STAFF", "NV Đơn vị"),
                                                    ("ALL", "Tất cả")
                                                ]
                                                ForEach(filterOptions, id: \.key) { opt in
                                                    let isSelected = selectedRoleFilter == opt.key
                                                    Button(action: {
                                                        selectedRoleFilter = opt.key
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

                                    Text("Phiên bản ứng dụng v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.5.6") (Build \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "156"))")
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
        .sheet(isPresented: $showFeedbackForm) {
            feedbackSheet
        }
        .sheet(isPresented: $showSafari) {
            if let url = safariURL {
                SafariView(url: url)
            }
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

public class HelpRepository {
    public static func getHelpCategories() -> [HelpCategory] {
        return categoriesCache
    }

    private static let categoriesCache: [HelpCategory] = [
        HelpCategory(
            title: "Đăng Nhập, Tài Khoản & Bảo Mật",
            iconName: "person.crop.circle.badge.checkmark",
            defaultExpanded: true,
            targetRoles: ["PUBLIC"],
            articles: [
                HelpArticle(
                    id: "auth_login",
                    title: "1.1. Đăng nhập, Quên mật khẩu & Đổi mật khẩu",
                    htmlContent: #"""
<div class="doc-hero"><h3>ĐĂNG NHẬP & QUẢN LÝ MẬT KHẨU</h3><p class="doc-sub">Hướng dẫn truy cập hệ thống IT Service & Assets trên trình duyệt Web, phần mềm Desktop và ứng dụng di động.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span><span class="p-tag" style="background:#16a34a;color:#ffffff">Android</span><span class="p-tag" style="background:#334155;color:#ffffff">iOS</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Truy cập hệ thống</b><div class="step-desc">Mở Web tại địa chỉ nội bộ doanh nghiệp, mở ứng dụng <b>IT Service & Assets</b> trên máy tính Windows hoặc điện thoại Android/iOS.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>Nhập thông tin tài khoản</b><div class="step-desc">Điền <b>Email công ty</b> (ví dụ: <code>ten@saigonco-op.com.vn</code>) và <b>Mật khẩu</b> đã được Quản trị viên cấp qua email tự động.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">3</div></td><td class="step-body-cell"><b>Đổi mật khẩu lần đầu</b><div class="step-desc">Sau khi đăng nhập, vào mục <b>Hồ sơ cá nhân / Cài đặt tài khoản</b> để đổi sang mật khẩu riêng có độ bảo mật cao (tối thiểu 6 ký tự).</div></td></tr><tr><td class="step-num-cell"><div class="step-num">4</div></td><td class="step-body-cell"><b>Quên mật khẩu</b><div class="step-desc">Tại màn hình Đăng nhập, bấm <b>Quên mật khẩu</b> để gửi yêu cầu hỗ trợ đến Quản trị viên/HelpDesk. Khi Admin thực hiện <b>Đặt lại mật khẩu</b>, hệ thống sẽ tự động gửi mật khẩu mới trực tiếp vào hộp thư M365 của bạn.</div></td></tr></table><div class="callout"><b>💡 Mẹo sử dụng:</b> Sau khi có bản cập nhật mới trên Web, nhấn tổ hợp <code>Ctrl + F5</code> để tải giao diện và tính năng mới nhất.</div>
"""#
                ),
                HelpArticle(
                    id: "auth_security",
                    title: "1.2. Bảo mật thiết bị & Làm quen Trang chủ",
                    htmlContent: #"""
<div class="doc-hero"><h3>BẢO MẬT THIẾT BỊ & GIAO DIỆN TRANG CHỦ</h3><p class="doc-sub">Quy tắc bảo vệ phiên đăng nhập chính chủ và bố cục bàn làm việc điều hành mới.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span><span class="p-tag" style="background:#16a34a;color:#ffffff">Android</span><span class="p-tag" style="background:#334155;color:#ffffff">iOS</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Liên kết thiết bị chính chủ (Device Binding)</b><div class="step-desc">Trên điện thoại, tài khoản KTV/Chuyên viên chấm công có thể được gắn định danh thiết bị chính chủ để đảm bảo trung thực. Khi đổi điện thoại mới, liên hệ Quản trị viên để mở khóa liên kết thiết bị.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>Trang chủ phân tích trực quan (Web & Desktop)</b><div class="step-desc">Ngay dưới thanh chào mừng là <b>2 biểu đồ chính</b> (Xu hướng hỗ trợ 7 ngày & Biểu đồ trạng thái/SLA) cùng <b>3 thẻ phân tích điều hành</b> (Kênh tiếp nhận, Top đơn vị phát sinh, Hiệu suất xử lý IT) thuộc đúng phạm vi quyền của bạn.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">3</div></td><td class="step-body-cell"><b>Bật âm thanh & quyền thông báo</b><div class="step-desc">Cho phép trình duyệt / điện thoại bật quyền <b>Thông báo</b> và <b>Microphone</b> để nghe cảnh báo giọng nói tiếng Việt (TTS) và gọi đàm thoại nội bộ In-App.</div></td></tr></table><div class="callout-warning"><b>🔒 Nguyên tắc phân quyền:</b> Mọi dữ liệu phiếu hỗ trợ, thiết bị, báo cáo và mục lục hướng dẫn bạn nhìn thấy đều được hệ thống tự động lọc theo đúng vai trò và đơn vị công tác của bạn.</div>
"""#
                ),
            ]
        ),
        HelpCategory(
            title: "Hướng Dẫn Nhân Viên Đơn Vị / Siêu Thị",
            iconName: "building.2.fill",
            defaultExpanded: true,
            targetRoles: ["STAFF"],
            articles: [
                HelpArticle(
                    id: "staff_create_ticket",
                    title: "2.1. Gửi yêu cầu hỗ trợ IT (App / Web / Email)",
                    htmlContent: #"""
<div class="doc-hero"><h3>GỬI YÊU CẦU HỖ TRỢ SỰ CỐ IT</h3><p class="doc-sub">Nhân viên siêu thị / đơn vị có thể gửi yêu cầu qua App, Web, Desktop hoặc gửi Email trực tiếp.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span><span class="p-tag" style="background:#16a34a;color:#ffffff">Android</span><span class="p-tag" style="background:#334155;color:#ffffff">iOS</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Cách 1 — Tạo phiếu trên App / Web / Desktop</b><div class="step-desc">Vào mục <b>Trung tâm Hỗ trợ</b> → bấm nút <b>+ Gửi yêu cầu hỗ trợ</b>.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>Điền thông tin rõ ràng</b><div class="step-desc">Nhập <b>Tiêu đề ngắn gọn</b> (ví dụ: <i>Máy POS quầy 3 không in bill</i>), chọn <b>Loại sự cố</b> (Phần cứng / Phần mềm / Mạng), chọn <b>Mức độ ưu tiên</b> và mô tả chi tiết tình trạng.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">3</div></td><td class="step-body-cell"><b>Đính kèm hình ảnh / thiết bị</b><div class="step-desc">Chụp hoặc tải lên ảnh màn hình lỗi, ảnh tem mã thiết bị (hoặc chọn thiết bị liên quan) để IT chẩn đoán nhanh ngay từ xa.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">4</div></td><td class="step-body-cell"><b>Cách 2 — Gửi qua Email nội bộ</b><div class="step-desc">Gửi email mô tả sự cố (kèm ảnh chụp lỗi) về địa chỉ hộp thư hỗ trợ IT. Hệ thống tự động tạo mã phiếu <code>#EML-...</code> và đồng bộ phản hồi hai chiều qua email.</div></td></tr></table><div class="callout"><b>💡 Mẹo xử lý nhanh:</b> Ghi rõ tên phần mềm (TOPOS, MMS, Oracle...) hoặc vị trí quầy/máy trong tiêu đề giúp HelpDesk định tuyến chính xác ngay lập tức.</div>
"""#
                ),
                HelpArticle(
                    id: "staff_track_call",
                    title: "2.2. Theo dõi tiến độ, Chat & Gọi In-App với IT",
                    htmlContent: #"""
<div class="doc-hero"><h3>THEO DÕI TIẾN ĐỘ, CHAT & GỌI ĐÀM THOẠI IN-APP</h3><p class="doc-sub">Trao đổi trực tiếp 2 chiều và theo dõi kỹ thuật viên đang di chuyển tới đơn vị.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span><span class="p-tag" style="background:#16a34a;color:#ffffff">Android</span><span class="p-tag" style="background:#334155;color:#ffffff">iOS</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Xem trạng thái phiếu Realtime</b><div class="step-desc">Mở phiếu trong <b>Trung tâm Hỗ trợ</b> để biết phiếu đang ở bước: <b>Chờ tiếp nhận</b> → <b>Đã điều phối</b> → <b>Đang xử lý</b> → <b>Chờ nghiệm thu</b> → <b>Đã đóng</b>.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>Trao đổi & gửi thêm ảnh trong khung chat</b><div class="step-desc">Nhắn tin trực tiếp với HelpDesk hoặc Kỹ thuật viên/Chuyên viên đang phụ trách ngay trong khung hội thoại của phiếu.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">3</div></td><td class="step-body-cell"><b>Gọi đàm thoại nội bộ In-App miễn phí</b><div class="step-desc">Bấm biểu tượng <b>📞 Gọi thoại</b> ngay trên thanh tiêu đề phiếu để trao đổi trực tiếp 2 chiều với HelpDesk hoặc KTV/Chuyên viên đang xử lý (hoạt động tốt cả qua Wi-Fi, 4G/5G và VPN).</div></td></tr><tr><td class="step-num-cell"><div class="step-num">4</div></td><td class="step-body-cell"><b>Xem lộ trình KTV di chuyển (Onsite)</b><div class="step-desc">Khi KTV chọn xử lý tại chỗ và bắt đầu di chuyển, bấm <b>Xem lộ trình</b> để theo dõi vị trí và thời gian dự kiến KTV tới siêu thị.</div></td></tr></table>
"""#
                ),
                HelpArticle(
                    id: "staff_rate_confirm",
                    title: "2.3. Nghiệm thu, Đánh giá 4 tiêu chí & Mở lại phiếu",
                    htmlContent: #"""
<div class="doc-hero"><h3>NGHIỆM THU & ĐÁNH GIÁ CHẤT LƯỢNG HỖ TRỢ</h3><p class="doc-sub">Xác nhận sự cố đã khắc phục và gửi đánh giá công tâm để nâng cao chất lượng dịch vụ IT.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span><span class="p-tag" style="background:#16a34a;color:#ffffff">Android</span><span class="p-tag" style="background:#334155;color:#ffffff">iOS</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Nhận thông báo hoàn tất</b><div class="step-desc">Khi IT hoàn thành xử lý, phiếu chuyển sang <b>Chờ nghiệm thu</b> và gửi thông báo trên App/Web đồng thời gửi Email nghiệm thu.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>Đánh giá trên App / Web (4 tiêu chí)</b><div class="step-desc">Mở phiếu → bấm <b>Nghiệm thu & Đánh giá</b> → chấm điểm 1–5 sao cho 4 tiêu chí (<i>Thời gian phản hồi, Thời gian xử lý, Thái độ & chuyên môn, Chất lượng ổn định</i>) và nhập nhận xét nếu cần.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">3</div></td><td class="step-body-cell"><b>Đánh giá 1-Click ngay trong Email</b><div class="step-desc">Với phiếu gửi qua Email, bạn có thể bấm trực tiếp vào số sao (1★–5★) ngay trong email nghiệm thu mà không cần đăng nhập ứng dụng.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">4</div></td><td class="step-body-cell"><b>Mở lại phiếu nếu lỗi tái phát</b><div class="step-desc">Nếu sự cố chưa triệt để (và hệ thống đang bật cho phép mở lại), bấm <b>Chưa đạt / Mở lại phiếu</b> và ghi rõ lý do để IT tiếp tục xử lý.</div></td></tr></table><div class="callout-warning"><b>⏱️ Lưu ý tự động nghiệm thu:</b> Nếu sau thời hạn quy định (mặc định 24 giờ kể từ lúc IT báo hoàn tất) đơn vị không có phản hồi chưa đạt, hệ thống sẽ tự động ghi nhận nghiệm thu hoàn tất.</div>
"""#
                ),
                HelpArticle(
                    id: "staff_devices",
                    title: "2.4. Tra cứu & Quét mã QR thiết bị đơn vị",
                    htmlContent: #"""
<div class="doc-hero"><h3>TRA CỨU THIẾT BỊ THUỘC ĐƠN VỊ / SIÊU THỊ</h3><p class="doc-sub">Kiểm tra danh sách tài sản IT đang bàn giao tại đơn vị của bạn.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span><span class="p-tag" style="background:#16a34a;color:#ffffff">Android</span><span class="p-tag" style="background:#334155;color:#ffffff">iOS</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Xem danh sách thiết bị đơn vị</b><div class="step-desc">Vào mục <b>Thiết bị đơn vị / Quản lý thiết bị</b> để xem toàn bộ máy tính, POS, máy in, thiết bị mạng thuộc đơn vị mình.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>Quét mã QR trên thân máy (Mobile)</b><div class="step-desc">Mở tính năng <b>Quét mã QR</b> trên Android/iOS, hướng camera vào tem nhãn trên thiết bị để xem nhanh cấu hình, người quản lý, lịch sử bảo hành và gửi báo hỏng ngay cho đúng thiết bị đó.</div></td></tr></table>
"""#
                ),
            ]
        ),
        HelpCategory(
            title: "Hướng Dẫn Nhân Viên Phòng Ban",
            iconName: "laptopcomputer",
            defaultExpanded: true,
            targetRoles: ["DEPT_STAFF"],
            articles: [
                HelpArticle(
                    id: "dept_support",
                    title: "2.1. Gửi yêu cầu hỗ trợ IT, Gọi In-App & Đánh giá",
                    htmlContent: #"""
<div class="doc-hero"><h3>HỖ TRỢ IT CHO NHÂN VIÊN PHÒNG BAN</h3><p class="doc-sub">Tạo phiếu báo sự cố, trao đổi trực tuyến, gọi thoại In-App và nghiệm thu chất lượng xử lý.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span><span class="p-tag" style="background:#16a34a;color:#ffffff">Android</span><span class="p-tag" style="background:#334155;color:#ffffff">iOS</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Tạo phiếu hỗ trợ mới</b><div class="step-desc">Vào <b>Trung tâm Hỗ trợ</b> → bấm <b>+ Gửi yêu cầu hỗ trợ</b>, mô tả lỗi, chọn mức ưu tiên và đính kèm ảnh chụp lỗi (hoặc gửi email trực tiếp về hộp thư hỗ trợ IT).</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>Trao đổi & Gọi thoại In-App</b><div class="step-desc">Chat trực tiếp trong phiếu hoặc bấm nút <b>📞 Gọi thoại</b> để kết nối âm thanh 2 chiều miễn phí với HelpDesk / Chuyên viên / KTV phụ trách.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">3</div></td><td class="step-body-cell"><b>Nghiệm thu & Đánh giá 4 tiêu chí</b><div class="step-desc">Sau khi IT hoàn tất, mở phiếu (hoặc bấm link 1-Click trong email) để chấm sao 4 tiêu chí và xác nhận đóng phiếu.</div></td></tr></table>
"""#
                ),
                HelpArticle(
                    id: "dept_devices",
                    title: "2.2. Quản lý & Cập nhật nhanh thiết bị phòng ban",
                    htmlContent: #"""
<div class="doc-hero"><h3>QUẢN LÝ & CẬP NHẬT NHANH THIẾT BỊ PHÒNG BAN</h3><p class="doc-sub">Theo dõi, tra cứu và cập nhật trạng thái thiết bị thuộc phòng ban phụ trách.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span><span class="p-tag" style="background:#16a34a;color:#ffffff">Android</span><span class="p-tag" style="background:#334155;color:#ffffff">iOS</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Tra cứu thiết bị phòng ban</b><div class="step-desc">Mở mục <b>Quản lý thiết bị</b> để lọc theo loại thiết bị, trạng thái (<i>Đang sử dụng, Bảo hành, Cho mượn, Hỏng</i>) hoặc tìm nhanh theo mã tài sản / số Serial.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>Cập nhật nhanh 1-chạm (Quick Action)</b><div class="step-desc">Vào <b>Cập nhật nhanh</b>, quét mã QR/Barcode hoặc nhập mã tài sản để chuyển đổi tức thì trạng thái thiết bị (cấp phát, cho mượn, gửi bảo hành, thu hồi) kèm ghi chú bàn giao.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">3</div></td><td class="step-body-cell"><b>In tem nhãn QR & Xuất danh sách</b><div class="step-desc">Vào <b>In tem / Xuất báo cáo</b> để in tem mã QR dán lên thiết bị (hỗ trợ cả Web, Desktop và máy in di động trên Android/iOS) hoặc xuất file Excel kiểm kê.</div></td></tr></table>
"""#
                ),
            ]
        ),
        HelpCategory(
            title: "Hướng Dẫn Quản Lý Phòng Ban / Đơn Vị",
            iconName: "chart.bar.doc.horizontal",
            defaultExpanded: true,
            targetRoles: ["MANAGER"],
            articles: [
                HelpArticle(
                    id: "mgr_dashboard_support",
                    title: "2.1. Giám sát Trang chủ điều hành & Phiếu hỗ trợ",
                    htmlContent: #"""
<div class="doc-hero"><h3>GIÁM SÁT ĐIỀU HÀNH & PHIẾU HỖ TRỢ</h3><p class="doc-sub">Nắm bắt nhanh xu hướng sự cố, tỷ lệ SLA và chất lượng hỗ trợ trong phạm vi đơn vị/phòng ban quản lý.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span><span class="p-tag" style="background:#16a34a;color:#ffffff">Android</span><span class="p-tag" style="background:#334155;color:#ffffff">iOS</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Đọc Trang chủ Executive (Web & Desktop)</b><div class="step-desc">Theo dõi trực quan <b>Xu hướng phiếu 7 ngày</b> (Phát sinh vs Hoàn tất), <b>Biểu đồ Donut Trạng thái & SLA</b>, <b>Kênh tiếp nhận</b>, <b>Top Đơn vị phát sinh</b> và <b>Hiệu suất đội ngũ IT</b>.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>Theo dõi & gửi yêu cầu hỗ trợ</b><div class="step-desc">Vào <b>Trung tâm Hỗ trợ</b> để giám sát toàn bộ phiếu thuộc đơn vị/phòng ban, nhắc tiến độ qua chat hoặc gọi thoại In-App, tạo phiếu mới khi cần và đánh giá nghiệm thu.</div></td></tr></table>
"""#
                ),
                HelpArticle(
                    id: "mgr_devices",
                    title: "2.2. Quản lý tài sản, Bàn giao & In tem nhãn QR",
                    htmlContent: #"""
<div class="doc-hero"><h3>QUẢN LÝ VÒNG ĐỜI TÀI SẢN & IN TEM QR</h3><p class="doc-sub">Quản lý đầy đủ tài sản phòng ban từ lúc nhập mới đến bàn giao, bảo hành và thanh lý.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span><span class="p-tag" style="background:#16a34a;color:#ffffff">Android</span><span class="p-tag" style="background:#334155;color:#ffffff">iOS</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Thêm mới & cập nhật thiết bị</b><div class="step-desc">Vào <b>Quản lý thiết bị</b> → thêm mới thủ công hoặc nhập hàng loạt từ Excel; cập nhật đầy đủ mã tài sản, Serial, cấu hình, vị trí và người sử dụng.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>Cập nhật nhanh trạng thái bằng QR</b><div class="step-desc">Dùng <b>Cập nhật nhanh</b> để quét mã QR chuyển trạng thái (<i>Đang sử dụng, Cho mượn, Sửa chữa/Bảo hành, Thu hồi, Thanh lý</i>); mọi biến động đều được ghi vào <b>Nhật ký lịch sử</b>.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">3</div></td><td class="step-body-cell"><b>In tem QR & Biên bản bàn giao</b><div class="step-desc">Vào <b>In & Xuất</b> để in tem mã QR hàng loạt (hỗ trợ trên cả Web, Desktop, Android và iOS) và xuất biên bản bàn giao / kiểm kê chuẩn Nghị định 30.</div></td></tr></table>
"""#
                ),
                HelpArticle(
                    id: "mgr_reports",
                    title: "2.3. Trung tâm Báo cáo: Thống kê, CSAT & Chấm công",
                    htmlContent: #"""
<div class="doc-hero"><h3>TRUNG TÂM BÁO CÁO QUẢN TRỊ</h3><p class="doc-sub">Khai thác số liệu phân tích phục vụ họp giao ban và đánh giá vận hành định kỳ.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span><span class="p-tag" style="background:#16a34a;color:#ffffff">Android</span><span class="p-tag" style="background:#334155;color:#ffffff">iOS</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Báo cáo Thống kê tài sản</b><div class="step-desc">Xem tỷ trọng thiết bị theo loại, trạng thái, đơn vị và xuất Excel tổng hợp.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>Báo cáo Đánh giá hài lòng (CSAT)</b><div class="step-desc">Theo dõi điểm trung bình 4 tiêu chí, tỷ lệ hài lòng/chưa hài lòng, chi tiết phản hồi từ các siêu thị/đơn vị.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">3</div></td><td class="step-body-cell"><b>Báo cáo KPI & Chấm công (nếu được cấp quyền)</b><div class="step-desc">Theo dõi hiệu suất xử lý phiếu theo nhân sự, dữ liệu chấm công theo ca trực và bảng tổng hợp công tác phí di chuyển.</div></td></tr></table>
"""#
                ),
            ]
        ),
        HelpCategory(
            title: "Hướng Dẫn Quản Lý Kho Tài Sản",
            iconName: "shippingbox.fill",
            defaultExpanded: true,
            targetRoles: ["WAREHOUSE"],
            articles: [
                HelpArticle(
                    id: "wh_inventory",
                    title: "2.1. Nhập kho mới, Nhập Excel & Kiểm kê tồn kho",
                    htmlContent: #"""
<div class="doc-hero"><h3>NHẬP KHO & KIỂM KÊ TỒN KHO TÀI SẢN</h3><p class="doc-sub">Quy trình quản lý nhập xuất kho tài sản IT tập trung chính xác và minh bạch.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span><span class="p-tag" style="background:#16a34a;color:#ffffff">Android</span><span class="p-tag" style="background:#334155;color:#ffffff">iOS</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Nhập thiết bị mới vào kho</b><div class="step-desc">Vào <b>Quản lý thiết bị</b> → bấm <b>+ Thêm thiết bị</b>, nhập mã tài sản, loại thiết bị, số Serial, nhà cung cấp, thời hạn bảo hành và đặt trạng thái <b>Trong kho / Sẵn sàng</b>.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>Nhập hàng loạt từ Excel</b><div class="step-desc">Sử dụng tính năng <b>Nhập Excel</b> theo file mẫu chuẩn để đưa nhanh hàng chục/hàng trăm thiết bị mới vào kho.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">3</div></td><td class="step-body-cell"><b>Kiểm kê nhanh bằng mã QR</b><div class="step-desc">Dùng bộ lọc trạng thái <b>Trong kho</b> hoặc quét tem QR trên điện thoại để đối chiếu số lượng tồn thực tế và xuất báo cáo kiểm kê Excel.</div></td></tr></table>
"""#
                ),
                HelpArticle(
                    id: "wh_lifecycle",
                    title: "2.2. Cấp phát, Cho mượn, Thu hồi, Bảo hành & Thanh lý",
                    htmlContent: #"""
<div class="doc-hero"><h3>ĐIỀU CHUYỂN & VÒNG ĐỜI THIẾT BỊ TRONG KHO</h3><p class="doc-sub">Kiểm soát chặt chẽ từng lần xuất cấp phát, cho mượn, bảo hành và thu hồi tài sản.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span><span class="p-tag" style="background:#16a34a;color:#ffffff">Android</span><span class="p-tag" style="background:#334155;color:#ffffff">iOS</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Cấp phát / Bàn giao cho Đơn vị</b><div class="step-desc">Chọn thiết bị (hoặc dùng <b>Cập nhật nhanh</b>) → chọn trạng thái <b>Đang sử dụng</b>, chọn đúng <b>Đơn vị / Siêu thị</b> và <b>Người nhận</b>, ghi chú số biên bản.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>Cho mượn tạm & Thu hồi về kho</b><div class="step-desc">Chọn trạng thái <b>Đang cho mượn</b> kèm đơn vị/người mượn; khi nhận lại thiết bị, quét mã QR chuyển về <b>Trong kho / Thu hồi</b>.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">3</div></td><td class="step-body-cell"><b>Gửi sửa chữa / Bảo hành & Thanh lý</b><div class="step-desc">Chuyển trạng thái <b>Sửa chữa / Bảo hành</b> khi gửi hãng hoặc chuyển <b>Đã thanh lý</b> khi có quyết định thanh lý. Mọi thao tác được lưu vết lịch sử không thể xóa.</div></td></tr></table>
"""#
                ),
                HelpArticle(
                    id: "wh_qr_print",
                    title: "2.3. In tem nhãn mã QR & Xuất biên bản bàn giao",
                    htmlContent: #"""
<div class="doc-hero"><h3>IN TEM NHÃN MÃ QR & BIÊN BẢN CHUẨN</h3><p class="doc-sub">Dán tem định danh cho 100% tài sản trước khi xuất kho bàn giao.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span><span class="p-tag" style="background:#16a34a;color:#ffffff">Android</span><span class="p-tag" style="background:#334155;color:#ffffff">iOS</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Chọn thiết bị cần in tem</b><div class="step-desc">Vào <b>In tem / Xuất dữ liệu</b> → lọc theo lô nhập kho mới nhất hoặc tick chọn từng thiết bị.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>In tem mã QR</b><div class="step-desc">Chọn khổ giấy tem nhãn (máy in tem nhiệt hoặc giấy A4) và bấm <b>In tem QR</b>. Tính năng hỗ trợ đầy đủ trên Web, Desktop, Android và iOS.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">3</div></td><td class="step-body-cell"><b>Xuất biên bản bàn giao / thu hồi</b><div class="step-desc">Xuất biểu mẫu biên bản chuẩn để hai bên ký xác nhận khi giao nhận tài sản.</div></td></tr></table>
"""#
                ),
            ]
        ),
        HelpCategory(
            title: "Hướng Dẫn Kỹ Thuật Viên Địa Bàn (KTV)",
            iconName: "wrench.and.screwdriver.fill",
            defaultExpanded: true,
            targetRoles: ["TECH"],
            articles: [
                HelpArticle(
                    id: "tech_receive_work",
                    title: "2.1. Nhận lệnh điều phối (TTS), Xác nhận ca & Remote/Onsite",
                    htmlContent: #"""
<div class="doc-hero"><h3>NHẬN LỆNH ĐIỀU PHỐI & BẮT ĐẦU XỬ LÝ CA</h3><p class="doc-sub">Quy trình chuẩn khi nhận yêu cầu hỗ trợ mới từ HelpDesk hoặc hệ thống điều phối tự động.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span><span class="p-tag" style="background:#16a34a;color:#ffffff">Android</span><span class="p-tag" style="background:#334155;color:#ffffff">iOS</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Nhận thông báo giọng nói tiếng Việt (TTS)</b><div class="step-desc">Khi có lệnh điều phối mới (hoặc đồng nghiệp bàn giao ca), thiết bị sẽ phát giọng đọc thông báo tên đơn vị/siêu thị cần hỗ trợ kèm thông báo đẩy.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>Bấm Xác nhận tiếp nhận ca ngay</b><div class="step-desc">Mở phiếu trong <b>Trung tâm Hỗ trợ</b> và bấm <b>Xác nhận tiếp nhận</b> để dừng chuông cảnh báo và ghi nhận mốc thời gian phản hồi SLA.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">3</div></td><td class="step-body-cell"><b>Chọn phương thức xử lý Remote hoặc Onsite</b><div class="step-desc">Chọn <b>Hỗ trợ từ xa (Remote)</b> nếu xử lý qua Ultraview/AnyDesk/điện thoại, hoặc chọn <b>Hỗ trợ tại chỗ (Onsite)</b> nếu cần di chuyển trực tiếp đến siêu thị/đơn vị.</div></td></tr></table><div class="callout-warning"><b>⚠️ Lưu ý SLA:</b> Tiếp nhận ca chậm quá thời hạn quy định có thể làm hệ thống tự động cảnh báo SLA hoặc chuyển ca cho KTV khác trong cụm.</div>
"""#
                ),
                HelpArticle(
                    id: "tech_gps_call",
                    title: "2.2. Định vị GPS lộ trình di chuyển & Gọi In-App",
                    htmlContent: #"""
<div class="doc-hero"><h3>ĐỊNH VỊ LỘ TRÌNH GPS & GỌI ĐÀM THOẠI IN-APP</h3><p class="doc-sub">Minh bạch lộ trình di chuyển Onsite và liên lạc nhanh 2 chiều không tốn cước gọi.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span><span class="p-tag" style="background:#16a34a;color:#ffffff">Android</span><span class="p-tag" style="background:#334155;color:#ffffff">iOS</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Bật chia sẻ lộ trình GPS (Mobile)</b><div class="step-desc">Khi chọn <b>Onsite</b> và bắt đầu di chuyển, bấm <b>Bắt đầu di chuyển</b> để hệ thống ghi nhận lộ trình thực tế, khoảng cách km và thời gian dự kiến đến nơi (ETA) gửi cho đơn vị & HelpDesk.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>Xác nhận Đã tới đơn vị</b><div class="step-desc">Khi đến siêu thị/chi nhánh, bấm <b>Đã đến nơi</b> để kết thúc chặng di chuyển và ghi nhận dữ liệu công tác phí tự động.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">3</div></td><td class="step-body-cell"><b>Gọi đàm thoại nội bộ In-App</b><div class="step-desc">Bấm biểu tượng <b>📞 Gọi thoại</b> ngay trong khung chat phiếu để gọi 2 chiều trực tiếp cho <b>Người báo sự cố</b> hoặc <b>HelpDesk</b> (hoạt động xuyên Wi-Fi, 4G/5G và VPN).</div></td></tr></table>
"""#
                ),
                HelpArticle(
                    id: "tech_handover",
                    title: "2.3. Bàn giao ca cho KTV khác & Chuyển trả HelpDesk",
                    htmlContent: #"""
<div class="doc-hero"><h3>BÀN GIAO CA & CHUYỂN TRẢ PHIẾU VỀ HELPDESK</h3><p class="doc-sub">Chuyển giao công việc liền mạch khi hết ca trực, quá tải hoặc sự cố ngoài phạm vi địa bàn.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span><span class="p-tag" style="background:#16a34a;color:#ffffff">Android</span><span class="p-tag" style="background:#334155;color:#ffffff">iOS</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Mở form Bàn giao ca / Chuyển ticket</b><div class="step-desc">Trong màn hình chi tiết phiếu đang phụ trách, bấm nút <b>Bàn giao / Chuyển ca</b>.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>Chọn đồng nghiệp KTV tiếp nhận (Tab 1)</b><div class="step-desc">Danh sách tự động ưu tiên hiển thị KTV đang <b>Đang trực / Online</b> và <b>Rảnh (0 việc)</b> lên đầu. Chọn đúng KTV nhận bàn giao.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">3</div></td><td class="step-body-cell"><b>Hoặc Chuyển trả về HelpDesk (Tab 2)</b><div class="step-desc">Nếu sự cố thuộc phần mềm/ứng dụng chuyên sâu hoặc cần phân công lại, chọn tab <b>Chuyển về HelpDesk</b> — hệ thống sẽ xóa phân công cũ, đưa phiếu về hàng đợi <code>OPEN</code> và phát cảnh báo TTS cho HelpDesk.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">4</div></td><td class="step-body-cell"><b>Chọn nhanh lý do mẫu & Xác nhận</b><div class="step-desc">Bấm 1 chạm vào các <b>chip lý do mẫu</b> (<i>Hết ca trực, Đang quá tải, Cần Onsite...</i>) hoặc nhập chi tiết tình trạng đang làm dở → bấm <b>Xác nhận</b>.</div></td></tr></table>
"""#
                ),
                HelpArticle(
                    id: "tech_resolve_devices",
                    title: "2.4. Báo hoàn tất xử lý & Quét QR cập nhật thiết bị",
                    htmlContent: #"""
<div class="doc-hero"><h3>HOÀN TẤT PHIẾU & THAO TÁC THIẾT BỊ BẰNG QR</h3><p class="doc-sub">Ghi nhận kết quả xử lý rõ ràng và cập nhật kịp thời hiện trạng thiết bị tại đơn vị.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span><span class="p-tag" style="background:#16a34a;color:#ffffff">Android</span><span class="p-tag" style="background:#334155;color:#ffffff">iOS</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Chụp ảnh nghiệm thu & Báo hoàn tất</b><div class="step-desc">Sau khi khắc phục xong, gửi ảnh kết quả vào khung chat → bấm <b>Hoàn tất xử lý</b>, nhập tóm tắt nguyên nhân & giải pháp để chuyển phiếu sang <b>Chờ nghiệm thu</b>.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>Tra cứu & Quét mã QR thiết bị</b><div class="step-desc">Dùng <b>Quản lý thiết bị</b> hoặc <b>Cập nhật nhanh (QR)</b> để tra cứu lịch sử hỏng hóc, cập nhật trạng thái sửa chữa/bảo hành hoặc in lại tem QR bị mờ.</div></td></tr></table>
"""#
                ),
                HelpArticle(
                    id: "tech_attendance_kpi",
                    title: "2.5. Chấm công theo Lịch trực, Công tác phí & KPI cá nhân",
                    htmlContent: #"""
<div class="doc-hero"><h3>CHẤM CÔNG CA TRỰC, CÔNG TÁC PHÍ & KPI CÁ NHÂN</h3><p class="doc-sub">Theo dõi lịch phân ca tuần, điểm danh vào/tan ca và kiểm tra điểm hiệu suất cá nhân.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span><span class="p-tag" style="background:#16a34a;color:#ffffff">Android</span><span class="p-tag" style="background:#334155;color:#ffffff">iOS</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Xem Lịch phân ca tuần</b><div class="step-desc">Vào mục <b>Lịch phân ca</b> để nắm rõ ca trực hàng ngày (<i>Ca Sáng, Ca Chiều, Hành chính, Trực...</i>).</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>Chấm công vào ca / tan ca bằng GPS (Mobile)</b><div class="step-desc">Mở mục <b>Chấm công</b> → bấm <b>Check-In vào ca</b> (trạng thái tự động chuyển sang <b>Đang trực / On-Duty</b> trên bản đồ điều phối) và bấm <b>Check-Out</b> khi kết thúc ca.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">3</div></td><td class="step-body-cell"><b>Xem KPI cá nhân & Công tác phí</b><div class="step-desc">Vào <b>Báo cáo KPI cá nhân / Chấm công</b> để theo dõi tổng số ca hoàn tất, tỷ lệ đạt SLA, điểm đánh giá sao trung bình từ siêu thị và tổng km di chuyển Onsite.</div></td></tr></table>
"""#
                ),
            ]
        ),
        HelpCategory(
            title: "Hướng Dẫn Chuyên Viên Nghiệp Vụ (Khối Ứng Dụng)",
            iconName: "cpu.fill",
            defaultExpanded: true,
            targetRoles: ["SPECIALIST"],
            articles: [
                HelpArticle(
                    id: "spec_receive_work",
                    title: "2.1. Tiếp nhận phiếu Tổ chuyên môn & Cảnh báo TTS",
                    htmlContent: #"""
<div class="doc-hero"><h3>TIẾP NHẬN PHIẾU KHỐI ỨNG DỤNG & NGHIỆP VỤ</h3><p class="doc-sub">Cách theo dõi hàng đợi của Tổ chuyên môn và tiếp nhận phiếu đích danh.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span><span class="p-tag" style="background:#16a34a;color:#ffffff">Android</span><span class="p-tag" style="background:#334155;color:#ffffff">iOS</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Phạm vi phiếu hiển thị</b><div class="step-desc">Tại <b>Trung tâm Hỗ trợ</b>, bạn nhìn thấy toàn bộ phiếu được HelpDesk giao đích danh cho bạn và các phiếu phân công chung cho <b>Tổ chuyên môn</b> của bạn (<i>Kỹ thuật Ứng dụng, Dữ liệu & Báo cáo, Hạ tầng Mạng, An toàn Thông tin...</i>).</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>Nhận cảnh báo giọng nói & Email</b><div class="step-desc">Khi có phiếu mới chuyển vào Tổ hoặc giao trực tiếp, hệ thống phát cảnh báo giọng nói tiếng Việt (TTS) và gửi thông báo kèm đường dẫn xử lý nhanh 1-Click qua Email (nếu Admin bật).</div></td></tr><tr><td class="step-num-cell"><div class="step-num">3</div></td><td class="step-body-cell"><b>Xác nhận tiếp nhận ca</b><div class="step-desc">Mở phiếu → kiểm tra tên <b>Ứng dụng nghiệp vụ</b> (TOPOS, MMS, Oracle, ERP...) và bấm <b>Xác nhận tiếp nhận</b> để đứng tên xử lý chính.</div></td></tr></table>
"""#
                ),
                HelpArticle(
                    id: "spec_handle_call",
                    title: "2.2. Xử lý sự cố, Trao đổi & Gọi đàm thoại In-App",
                    htmlContent: #"""
<div class="doc-hero"><h3>XỬ LÝ SỰ CỐ ỨNG DỤNG & TRAO ĐỔI TRỰC TUYẾN</h3><p class="doc-sub">Phối hợp nhanh với siêu thị, phòng ban và HelpDesk trong cùng một khung hội thoại.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span><span class="p-tag" style="background:#16a34a;color:#ffffff">Android</span><span class="p-tag" style="background:#334155;color:#ffffff">iOS</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Trao đổi & gửi tài liệu đính kèm</b><div class="step-desc">Xem mô tả lỗi, file log/ảnh chụp từ đơn vị gửi lên và phản hồi trực tiếp trong khung chat (nếu phiếu đến từ Email M365, phản hồi của bạn sẽ được đồng bộ qua email).</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>Gọi đàm thoại nội bộ In-App</b><div class="step-desc">Bấm nút <b>📞 Gọi thoại</b> trên thanh tiêu đề phiếu để gọi âm thanh 2 chiều trực tiếp cho Người yêu cầu hoặc HelpDesk giúp làm rõ nghiệp vụ nhanh chóng.</div></td></tr></table>
"""#
                ),
                HelpArticle(
                    id: "spec_handover_resolve",
                    title: "2.3. Bàn giao đồng nghiệp cùng Tổ, Trả HelpDesk & Hoàn tất",
                    htmlContent: #"""
<div class="doc-hero"><h3>BÀN GIAO CHUYÊN VIÊN & HOÀN TẤT XỬ LÝ</h3><p class="doc-sub">Chuyển giao phiếu linh hoạt giữa các thành viên cùng Tổ hoặc hoàn tất nghiệm thu.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span><span class="p-tag" style="background:#16a34a;color:#ffffff">Android</span><span class="p-tag" style="background:#334155;color:#ffffff">iOS</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Bàn giao cho Chuyên viên cùng Tổ</b><div class="step-desc">Bấm <b>Bàn giao / Chuyển ca</b> → danh sách tự động ưu tiên hiển thị <b>Chuyên viên cùng Tổ</b> đang <b>Online & rảnh việc nhất</b> lên đầu. Chọn người nhận và bấm chip lý do mẫu (hoặc nhập lý do).</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>Chuyển trả về HelpDesk</b><div class="step-desc">Nếu lỗi thực tế thuộc phần cứng/địa bàn ngoài phạm vi ứng dụng, chọn tab <b>Chuyển về HelpDesk</b> để trả phiếu về hàng đợi điều phối KTV địa bàn.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">3</div></td><td class="step-body-cell"><b>Xác nhận hoàn tất xử lý</b><div class="step-desc">Bấm <b>Hoàn tất xử lý</b> và ghi rõ kết quả khắc phục (hoặc bấm nút <b>1-Click Hoàn tất</b> trong email điều phối) để chuyển phiếu sang bước nghiệm thu & đánh giá.</div></td></tr></table>
"""#
                ),
                HelpArticle(
                    id: "spec_attendance_kpi",
                    title: "2.4. Chấm công, Lịch trực & Xem điểm KPI cá nhân",
                    htmlContent: #"""
<div class="doc-hero"><h3>CHẤM CÔNG & THEO DÕI ĐIỂM KPI CÁ NHÂN</h3><p class="doc-sub">Kiểm tra lịch trực ca và chỉ số hiệu suất xử lý phiếu nghiệp vụ của bản thân.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span><span class="p-tag" style="background:#16a34a;color:#ffffff">Android</span><span class="p-tag" style="background:#334155;color:#ffffff">iOS</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Lịch trực & Chấm công</b><div class="step-desc">Theo dõi lịch trực trong mục <b>Lịch phân ca</b> và thực hiện <b>Chấm công</b> đúng giờ để hiển thị trạng thái <b>Đang trực</b> khi HelpDesk điều phối.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>Theo dõi KPI cá nhân</b><div class="step-desc">Mở <b>Báo cáo KPI cá nhân</b> để xem tổng số phiếu đã hoàn tất, tỷ lệ đảm bảo SLA và điểm hài lòng sao trung bình từ các đơn vị.</div></td></tr></table>
"""#
                ),
            ]
        ),
        HelpCategory(
            title: "Hướng Dẫn Tổng Đài HelpDesk",
            iconName: "headphones",
            defaultExpanded: true,
            targetRoles: ["HELPDESK"],
            articles: [
                HelpArticle(
                    id: "hd_intake_tts",
                    title: "2.1. Tiếp nhận đa kênh (App/Email M365) & Cảnh báo TTS",
                    htmlContent: #"""
<div class="doc-hero"><h3>TIẾP NHẬN ĐA KÊNH & CẢNH BÁO GIỌNG NÓI TTS</h3><p class="doc-sub">Quản lý tập trung toàn bộ phiếu đến từ Ứng dụng, Web và Email M365 tự động.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span><span class="p-tag" style="background:#16a34a;color:#ffffff">Android</span><span class="p-tag" style="background:#334155;color:#ffffff">iOS</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Theo dõi hàng đợi phiếu Realtime</b><div class="step-desc">Vào <b>Trung tâm Hỗ trợ</b> để xem toàn bộ phiếu theo bộ lọc trạng thái: <b>Chờ tiếp nhận</b>, <b>Đã điều phối / Đang xử lý</b>, <b>Chờ nghiệm thu</b>, <b>Quá hạn SLA</b>.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>Tiếp nhận Email tự động (M365)</b><div class="step-desc">Email gửi về hộp thư hỗ trợ được tự động chuyển thành phiếu mang nhãn <b>Email</b> (<code>#EML-...</code>); mọi tin nhắn phản hồi trên phiếu có thể gửi trả email liền mạch cho đơn vị.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">3</div></td><td class="step-body-cell"><b>Nghe cảnh báo giọng nói tiếng Việt (TTS)</b><div class="step-desc">Hệ thống tự động đọc thông báo khi có: <b>Phiếu mới</b> (từ App hoặc Email), <b>KTV/CV chuyển trả về HelpDesk</b> (<code>[Chuyển về HelpDesk]</code>), <b>KTV hoàn tất</b> và <b>Đơn vị đánh giá</b>. Bạn có thể bật/tắt âm thanh trên thanh công cụ.</div></td></tr></table>
"""#
                ),
                HelpArticle(
                    id: "hd_dispatch",
                    title: "2.2. Điều phối thông minh (KTV Cụm, Tổ Chuyên viên & Phối hợp)",
                    htmlContent: #"""
<div class="doc-hero"><h3>ĐIỀU PHỐI KTV ĐỊA BÀN, CHUYÊN VIÊN & PHỐI HỢP</h3><p class="doc-sub">Sử dụng bộ công cụ gợi ý thông minh để chọn đúng người rảnh nhất chỉ trong vài giây.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span><span class="p-tag" style="background:#16a34a;color:#ffffff">Android</span><span class="p-tag" style="background:#334155;color:#ffffff">iOS</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Mở Form Điều phối / Chuyển giao</b><div class="step-desc">Trên phiếu đang mở, bấm nút <b>⚡ Điều phối KTV / Chuyên viên</b>.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>Chế độ 1 — Kỹ thuật viên (Địa bàn)</b><div class="step-desc">Hệ thống tự nhận diện <b>Cụm sở tại</b> của siêu thị/đơn vị, hiển thị đầy đủ danh sách <b>Cụm động</b> kèm số KTV đang rảnh, và đưa ra <b>💡 Gợi ý KTV Online & 0 việc</b>. Bạn có thể chọn Cụm khác để điều động <b>Chi viện</b>.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">3</div></td><td class="step-body-cell"><b>Chế độ 2 — Chuyên viên (Khối Ứng dụng)</b><div class="step-desc">Chọn <b>Tổ chuyên môn</b> (hệ thống tự gắn nhãn <code>💡 GỢI Ý</code> theo tên ứng dụng trong tiêu đề phiếu), chọn <b>Ứng dụng nghiệp vụ</b>, sau đó chọn đích danh Chuyên viên hoặc chọn <b>Phân công chung cho cả Tổ (Team Pool)</b>.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">4</div></td><td class="step-body-cell"><b>Điều động thêm KTV phối hợp & Chip ghi chú nhanh</b><div class="step-desc">Với sự cố phức tạp đã có KTV chính, mở tab <b>Điều động thêm KTV phối hợp</b> để gắn thêm nhân sự hỗ trợ. Dùng các <b>chip ghi chú nhanh</b> (<i>Ưu tiên xử lý gấp, Hỗ trợ Remote trước...</i>) để tiết kiệm thao tác gõ.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">5</div></td><td class="step-body-cell"><b>Điều phối đối tác ngoài qua Email</b><div class="step-desc">Với nhà cung cấp / đơn vị bảo hành ngoài công ty, dùng chế độ <b>Nhập Email ngoài hệ thống</b> để gửi kèm liên kết 1-Click hoàn tất (hệ thống tự chặn nhập email nội bộ Saigon Co.op để đảm bảo theo dõi KPI).</div></td></tr></table>
"""#
                ),
                HelpArticle(
                    id: "hd_monitor_call",
                    title: "2.3. Giám sát trực tuyến, Lịch trực GPS & Gọi In-App",
                    htmlContent: #"""
<div class="doc-hero"><h3>GIÁM SÁT ĐỘI NGŨ TRỰC TUYẾN & GỌI ĐÀM THOẠI</h3><p class="doc-sub">Kiểm soát quân số trực ca theo thời gian thực và kết nối tức thì khi có sự cố khẩn.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span><span class="p-tag" style="background:#16a34a;color:#ffffff">Android</span><span class="p-tag" style="background:#334155;color:#ffffff">iOS</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Giám sát trực tuyến (Online Monitor)</b><div class="step-desc">Vào <b>Giám sát trực tuyến</b> để xem danh sách KTV/Chuyên viên đang Online, Đang trực ca, số phiếu đang nắm giữ và vị trí GPS hiện tại.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>Theo dõi Lịch phân ca tuần</b><div class="step-desc">Vào <b>Lịch phân ca</b> để nắm chính xác nhân sự trực sáng/chiều/hành chính/ngoài giờ trước khi điều phối.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">3</div></td><td class="step-body-cell"><b>Gọi đàm thoại nội bộ In-App</b><div class="step-desc">Bấm biểu tượng <b>📞 Gọi thoại</b> ngay trong khung chat phiếu để gọi 2 chiều trực tiếp cho <b>Đơn vị báo sự cố</b> hoặc <b>KTV/Chuyên viên</b> đang xử lý.</div></td></tr></table>
"""#
                ),
                HelpArticle(
                    id: "hd_close_reports",
                    title: "2.4. Nghiệm thu, Đóng/Từ chối phiếu & Báo cáo SLA/CSAT",
                    htmlContent: #"""
<div class="doc-hero"><h3>NGHIỆM THU, ĐÓNG PHIẾU & THEO DÕI CHẤT LƯỢNG</h3><p class="doc-sub">Hoàn tất vòng đời phiếu chuẩn quy trình và kiểm soát chặt chỉ tiêu SLA.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span><span class="p-tag" style="background:#16a34a;color:#ffffff">Android</span><span class="p-tag" style="background:#334155;color:#ffffff">iOS</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Nghiệm thu & Đóng phiếu</b><div class="step-desc">Khi KTV/Chuyên viên báo hoàn tất, kiểm tra kết quả → bấm <b>Đóng phiếu / Nghiệm thu</b> (có tùy chọn gửi Email kèm nút đánh giá 1-Click tới người gửi).</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>Từ chối phiếu không hợp lệ</b><div class="step-desc">Với email spam, gửi nhầm hoặc ngoài phạm vi CNTT, chọn chế độ <b>Từ chối / Không hợp lệ</b> kèm lý do mẫu để không tính sai vào chỉ số SLA.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">3</div></td><td class="step-body-cell"><b>Theo dõi Trang chủ & Báo cáo</b><div class="step-desc">Kiểm tra <b>Trang chủ điều hành</b> (xu hướng 7 ngày, Donut SLA, Top đơn vị, Hiệu suất IT) và mở <b>Trung tâm Báo cáo</b> để xem chi tiết báo cáo CSAT / KPI / Chấm công.</div></td></tr></table>
"""#
                ),
            ]
        ),
        HelpCategory(
            title: "Hướng Dẫn Quản Trị Viên Hệ Thống (Admin)",
            iconName: "gearshape.2.fill",
            defaultExpanded: true,
            targetRoles: ["ADMIN"],
            articles: [
                HelpArticle(
                    id: "admin_matrix",
                    title: "3.1. Ma trận phân quyền 8 vai trò & Quyền ủy quyền",
                    htmlContent: #"""
<div class="doc-hero"><h3>MA TRẬN PHÂN QUYỀN 8 VAI TRÒ — IT SERVICE & ASSETS</h3><p class="doc-sub">Tổng quan phạm vi truy cập của từng nhóm tài khoản (chỉ hiển thị cho Quản trị viên).</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span><span class="p-tag" style="background:#16a34a;color:#ffffff">Android</span><span class="p-tag" style="background:#334155;color:#ffffff">iOS</span></div></div><table class="data-table" border="0" cellpadding="0" cellspacing="0">
            <tr><th>Vai trò</th><th>Tạo phiếu</th><th>Điều phối</th><th>Nhận &amp; Xử lý</th><th>Quản lý TB</th><th>Báo cáo / Cấu hình</th></tr>
            <tr><td><b>Quản trị viên (Admin)</b></td><td>Toàn quyền</td><td>Toàn quyền</td><td>Giám sát</td><td>Toàn hệ thống</td><td>Toàn quyền cấu hình</td></tr>
            <tr><td><b>HelpDesk</b></td><td>Tiếp nhận</td><td><b>Điều phối chính</b></td><td>Hỗ trợ</td><td>Chỉ xem</td><td>SLA / CSAT / Giám sát</td></tr>
            <tr><td><b>Kỹ thuật viên (KTV)</b></td><td>Không</td><td>Bàn giao ca</td><td><b>Xử lý địa bàn</b></td><td>Xem &amp; QR</td><td>KPI &amp; Chấm công cá nhân</td></tr>
            <tr><td><b>Chuyên viên (Specialist)</b></td><td>Không</td><td>Bàn giao cùng tổ</td><td><b>Xử lý ứng dụng</b></td><td>Mặc định ẩn</td><td>KPI &amp; Chấm công cá nhân</td></tr>
            <tr><td><b>Quản lý Kho</b></td><td>Có</td><td>Không</td><td>Không</td><td><b>Toàn kho</b></td><td>Thống kê kho &amp; In QR</td></tr>
            <tr><td><b>Quản lý PB/Đơn vị</b></td><td>Có</td><td>Không</td><td>Không</td><td>Phạm vi PB</td><td>Báo cáo phạm vi PB</td></tr>
            <tr><td><b>NV Phòng ban</b></td><td>Có</td><td>Không</td><td>Không</td><td>Cập nhật PB</td><td>Không</td></tr>
            <tr><td><b>NV Đơn vị / Siêu thị</b></td><td><b>Có</b></td><td>Không</td><td>Đánh giá</td><td>Xem TB đơn vị</td><td>Không</td></tr>
          </table><div class="callout"><b>🔑 7 Quyền ủy quyền bổ sung (Delegated Permissions):</b> Admin có thể cấp linh hoạt thêm từng quyền (<i>Cấp phát toàn đơn vị, Thu hồi thiết bị, Quản lý danh mục, Duyệt thanh lý, Truy cập nhân sự, Xem báo cáo, Truy cập thiết bị</i>) ngay trong hồ sơ từng người dùng mà không cần đổi vai trò gốc.</div>
"""#
                ),
                HelpArticle(
                    id: "admin_users_org",
                    title: "3.2. Quản trị Người dùng, Email tài khoản M365 & Danh mục",
                    htmlContent: #"""
<div class="doc-hero"><h3>QUẢN TRỊ NGƯỜI DÙNG & DANH MỤC TỔ CHỨC</h3><p class="doc-sub">Khởi tạo tài khoản hàng loạt, cấp/đặt lại mật khẩu tự động qua M365 và quản trị cấu trúc đơn vị.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Tạo người dùng & Gửi email chào mừng M365</b><div class="step-desc">Vào <b>Quản trị người dùng</b> → tạo từng tài khoản hoặc <b>Nhập Excel hàng loạt</b>. Gán đúng <b>Vai trò</b>, <b>Đơn vị</b>, <b>Phòng ban</b>, <b>Cụm khu vực</b> (với KTV) hoặc <b>Tổ nghiệp vụ</b> (với Chuyên viên). Bấm <b>Gửi email tài khoản</b> để hệ thống tự gửi thông tin đăng nhập qua hộp thư M365.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>Đặt lại mật khẩu & Mở khóa thiết bị</b><div class="step-desc">Khi nhân viên quên mật khẩu, bấm <b>Đặt lại mật khẩu</b> (có thể xem trước mẫu email trước khi gửi). Khi KTV đổi điện thoại, bấm <b>Gỡ liên kết thiết bị</b> ngay trên dòng tài khoản.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">3</div></td><td class="step-body-cell"><b>Quản trị Danh mục tổ chức</b><div class="step-desc">Vào <b>Quản lý Danh mục</b> để cập nhật danh sách <b>Đơn vị / Siêu thị</b> (gắn đúng Cụm khu vực), <b>Phòng ban</b>, <b>Cụm / Khu vực</b>, <b>Tổ chuyên môn & Ứng dụng</b> và <b>Loại thiết bị</b>.</div></td></tr></table>
"""#
                ),
                HelpArticle(
                    id: "admin_config",
                    title: "3.3. Cấu hình Email M365, SLA, Điều phối tự động & Lịch ca",
                    htmlContent: #"""
<div class="doc-hero"><h3>CẤU HÌNH VẬN HÀNH HỆ THỐNG</h3><p class="doc-sub">Thiết lập toàn bộ tham số tự động hóa cho vận hành 24/7.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Tích hợp Email Microsoft 365</b><div class="step-desc">Vào <b>Cài đặt → Email M365</b> để cấu hình Tenant ID, Client ID, Secret và hộp thư hỗ trợ (ví dụ <code>supportcenter@saigonco-op.com.vn</code>), bật chế độ tự động đồng bộ email đến thành ticket và gửi email điều phối/nghiệm thu.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>Cấu hình SLA & Điều phối tự động</b><div class="step-desc">Vào <b>Cài đặt → SLA & Ca trực</b> để thiết lập khung giờ hành chính, ngày lễ, thời gian cam kết SLA theo mức độ ưu tiên, bật/tắt <b>Điều phối tự động ngoài giờ / trong giờ</b> và thời gian tự động chuyển ca nếu KTV chưa tiếp nhận.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">3</div></td><td class="step-body-cell"><b>Công tắc tính năng (System Toggles)</b><div class="step-desc">Bật/tắt các công tắc quản trị: gửi email thông báo điều phối cho KTV / Chuyên viên, cho phép mở lại phiếu, theo dõi vi phạm offline KTV, cho phép HelpDesk quản lý user.</div></td></tr></table>
"""#
                ),
                HelpArticle(
                    id: "admin_reports_backup",
                    title: "3.4. Báo cáo quản trị, In biểu mẫu NĐ 30 & Sao lưu CSDL",
                    htmlContent: #"""
<div class="doc-hero"><h3>BÁO CÁO TỔNG HỢP & AN TOÀN DỮ LIỆU</h3><p class="doc-sub">Kiểm soát hiệu quả toàn hệ thống và đảm bảo an toàn sao lưu dữ liệu PostgreSQL nội bộ.</p><div style="margin-top:6px"><span class="p-tag" style="background:#0284c7;color:#ffffff">Web</span><span class="p-tag" style="background:#7c3aed;color:#ffffff">Desktop</span></div></div><table class="step-table" border="0" cellpadding="0" cellspacing="0"><tr><td class="step-num-cell"><div class="step-num">1</div></td><td class="step-body-cell"><b>Khai thác Trung tâm Báo cáo</b><div class="step-desc">Truy cập <b>Trung tâm Báo cáo</b> để xem và xuất Excel: <i>Báo cáo Đánh giá CSAT 4 tiêu chí, Báo cáo KPI nhân sự IT, Báo cáo Chấm công & Công tác phí, Thống kê thiết bị toàn hệ thống</i>.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">2</div></td><td class="step-body-cell"><b>In tem nhãn & Biên bản chuẩn NĐ 30</b><div class="step-desc">Vào <b>In & Xuất</b> để in tem mã QR hàng loạt và xuất biên bản bàn giao / thanh lý chuẩn thể thức Nghị định 30.</div></td></tr><tr><td class="step-num-cell"><div class="step-num">3</div></td><td class="step-body-cell"><b>Sao lưu & Khôi phục dữ liệu</b><div class="step-desc">Vào <b>Cài đặt → Sao lưu & Dữ liệu</b> để xuất bản sao lưu định kỳ cơ sở dữ liệu PostgreSQL nội bộ và kiểm tra sức khỏe dịch vụ máy chủ.</div></td></tr></table><div class="callout"><b>💡 Dùng cho đào tạo nội bộ:</b> Với quyền Quản trị viên, bạn có thể bấm các nút lọc vai trò phía trên mục lục để xem trước chính xác bộ tài liệu HDSD mà từng nhóm nhân sự nhìn thấy.</div>
"""#
                ),
            ]
        ),
    ]
}
