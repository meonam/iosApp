import SwiftUI

// MARK: - DRAWER ITEM DEFINITION (ĐỒNG BỘ 1:1 THEO MAINACTIVITY.KT TRÊN ANDROID)
public enum DrawerDestination: Identifiable {
    case home
    case deviceList
    case liquidationRequests
    case addDevice
    case printBarcode
    case deviceTypes
    case statistics
    case supportHub
    case supportRating
    case specialistTeams
    case ktvMonitor
    case attendance
    case attendanceReport
    case employeeKpiReport
    case attendanceHistory
    case shiftSchedule
    case userManagement
    case departmentManagement
    case unitManagement
    case regionManagement
    case systemSettings
    case paywallLicense
    case appInfo
    case peripherals
    case staffSupport
    case help
    case lichSu
    case superAdmin

    public var id: String {
        switch self {
        case .home: return "home"
        case .deviceList: return "deviceList"
        case .liquidationRequests: return "liquidationRequests"
        case .addDevice: return "addDevice"
        case .printBarcode: return "printBarcode"
        case .deviceTypes: return "deviceTypes"
        case .statistics: return "statistics"
        case .supportHub: return "supportHub"
        case .supportRating: return "supportRating"
        case .specialistTeams: return "specialistTeams"
        case .ktvMonitor: return "ktvMonitor"
        case .attendance: return "attendance"
        case .attendanceReport: return "attendanceReport"
        case .employeeKpiReport: return "employeeKpiReport"
        case .attendanceHistory: return "attendanceHistory"
        case .shiftSchedule: return "shiftSchedule"
        case .userManagement: return "userManagement"
        case .departmentManagement: return "departmentManagement"
        case .unitManagement: return "unitManagement"
        case .regionManagement: return "regionManagement"
        case .systemSettings: return "systemSettings"
        case .paywallLicense: return "paywallLicense"
        case .appInfo: return "appInfo"
        case .peripherals: return "peripherals"
        case .staffSupport: return "staffSupport"
        case .help: return "help"
        case .lichSu: return "lichSu"
        case .superAdmin: return "superAdmin"
        }
    }
}

// MARK: - APP SIDEBAR DRAWER (ĐỒNG BỘ 1:1 THEO APPSIDEBARDRAWER.KT TRÊN ANDROID)
public struct AppSidebarDrawer: View {
    var user: User
    var allowHelpdeskUserManagement: Bool = false
    var enableDeviceManagement: Bool = false
    var enableAttendance: Bool = true
    var pendingStaffCount: Int
    var openTicketsCount: Int = 0
    var currentDestination: DrawerDestination = .home
    var onSelect: (DrawerDestination) -> Void
    var onLogout: () -> Void
    var onCloseDrawer: () -> Void

    // Trạng thái thu gọn/mở rộng các nhóm accordion (mặc định thu gọn theo yêu cầu)
    @State private var isDeviceExpanded: Bool = false
    @State private var isPersonnelExpanded: Bool = false
    @State private var isAttendanceExpanded: Bool = false
    @State private var isReportExpanded: Bool = false
    @State private var isSystemExpanded: Bool = false
    @AppStorage("key_voice_tts_enabled") private var voiceTtsEnabled: Bool = true

    public init(
        user: User,
        allowHelpdeskUserManagement: Bool = false,
        enableDeviceManagement: Bool = false,
        enableAttendance: Bool = true,
        pendingStaffCount: Int = 0,
        openTicketsCount: Int = 0,
        currentDestination: DrawerDestination = .home,
        onSelect: @escaping (DrawerDestination) -> Void,
        onLogout: @escaping () -> Void,
        onCloseDrawer: @escaping () -> Void = {}
    ) {
        self.user = user
        self.allowHelpdeskUserManagement = allowHelpdeskUserManagement
        self.enableDeviceManagement = enableDeviceManagement
        self.enableAttendance = enableAttendance
        self.pendingStaffCount = pendingStaffCount
        self.openTicketsCount = openTicketsCount
        self.currentDestination = currentDestination
        self.onSelect = onSelect
        self.onLogout = onLogout
        self.onCloseDrawer = onCloseDrawer
    }

    // MARK: - XỬ LÝ PHÂN QUYỀN (ĐỒNG BỘ 1:1 VỚI APPSIDEBARDRAWER.KT)
    private var cleanRole: String {
        user.role.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var isSuperAdmin: Bool {
        user.isSuperAdmin
    }

    private var isAdmin: Bool {
        user.isAdmin || isSuperAdmin
    }

    private var isHelpDesk: Bool {
        user.isHelpDesk
    }

    private var isHelpdeskReadOnly: Bool {
        isHelpDesk && !allowHelpdeskUserManagement
    }

    private var isManager: Bool {
        user.isManager || cleanRole == "phongban" || cleanRole == "quanly"
    }

    private var isManagerOrAdmin: Bool {
        isAdmin || isHelpDesk || isManager
    }

    private var isSpecialist: Bool {
        !isManagerOrAdmin && (
            user.isSpecialist ||
            cleanRole.contains("chuyenvien") ||
            cleanRole.contains("specialist") ||
            user.departmentName.localizedCaseInsensitiveContains("NGHIỆP VỤ") ||
            user.departmentName.localizedCaseInsensitiveContains("ỨNG DỤNG")
        )
    }

    private var isIncidentHandler: Bool {
        !isManagerOrAdmin && !isSpecialist && (
            user.isTechnician ||
            user.departmentName.localizedCaseInsensitiveContains("XỬ LÝ") ||
            user.departmentName.localizedCaseInsensitiveContains("SỰ CỐ") ||
            user.departmentName.localizedCaseInsensitiveContains("KỸ THUẬT") ||
            cleanRole.contains("kythuat") ||
            cleanRole.contains("tech") ||
            cleanRole.contains("support")
        )
    }

    private var isDeptStaff: Bool {
        user.isDeptStaff || cleanRole == "dept_staff" || cleanRole == "nhanvien_phongban"
    }

    // Nhãn vai trò hiển thị (Badge tiếng Việt chuẩn với Emoji)
    private var roleDisplayBadge: String {
        if isSuperAdmin || isAdmin {
            return "👑 Quản trị viên"
        } else if isHelpDesk {
            return "🎧 HelpDesk"
        } else if isSpecialist {
            return "💻 Chuyên viên"
        } else if isIncidentHandler {
            return "🛠️ KTV"
        } else if isManager {
            return "🏛️ Quản lý phòng"
        } else if isDeptStaff {
            return "🏛️ Nhân viên phòng ban"
        } else {
            return "👤 Nhân viên"
        }
    }

    public var body: some View {
        GeometryReader { geometry in
            VStack(alignment: .leading, spacing: 0) {
                // === 1. DRAWER HEADER (2 HÀNG: CÔNG TY & HỒ SƠ NGƯỜI DÙNG) ===
                VStack(alignment: .leading, spacing: 12) {
                    // Khoảng đệm tránh Notch tai thỏ / Dynamic Island
                    Color.clear.frame(height: SafeAreaHelper.top(geometry))

                    // HÀNG 1: LOGO + TÊN ỨNG DỤNG / CÔNG TY + MÃ DN + NÚT ĐÓNG (X)
                    HStack(alignment: .center, spacing: 10) {
                        Image("logo_app")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 38, height: 38)
                            .cornerRadius(8)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(user.companyName.isEmpty ? "Dịch vụ IT & Quản lý thiết bị" : user.companyName)
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(.white)
                                .lineLimit(2)

                            let compCode = user.companyId.isEmpty ? "SGCOOP" : user.companyId
                            Text("Mã DN: \(compCode)")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(Color(hex: "#93C5FD"))
                        }

                        Spacer()

                        // Nút Đóng (X)
                        Button(action: onCloseDrawer) {
                            Image(systemName: "xmark")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.white.opacity(0.85))
                                .padding(7)
                                .background(Color.white.opacity(0.15))
                                .clipShape(Circle())
                        }
                    }

                    Divider().background(Color.white.opacity(0.18))

                    // HÀNG 2: THẺ HỒ SƠ NGƯỜI DÙNG (AVATAR + TÊN + EMAIL + VAI TRÒ)
                    HStack(alignment: .center, spacing: 10) {
                        ZStack {
                            Circle()
                                .fill(Color.white)
                                .frame(width: 42, height: 42)
                                .overlay(Circle().stroke(Color.white.opacity(0.35), lineWidth: 1))

                            if !user.avatarUrl.isEmpty, let avUrl = URL(string: user.avatarUrl) {
                                AsyncImage(url: avUrl) { phase in
                                    switch phase {
                                    case .success(let img):
                                        img.resizable()
                                            .scaledToFill()
                                            .frame(width: 42, height: 42)
                                            .clipShape(Circle())
                                    default:
                                        Image("default_user_logo")
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 42, height: 42)
                                            .background(Color.white)
                                            .clipShape(Circle())
                                    }
                                }
                            } else {
                                Image("default_user_logo")
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 42, height: 42)
                                    .background(Color.white)
                                    .clipShape(Circle())
                            }
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(!user.fullName.isEmpty ? user.fullName : user.email.components(separatedBy: "@").first ?? "Người dùng")
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundColor(.white)
                                .lineLimit(1)

                            Text(user.email)
                                .font(.system(size: 11))
                                .foregroundColor(Color(hex: "#CBD5E1"))
                                .lineLimit(1)

                            if !user.phone.isEmpty {
                                HStack(spacing: 4) {
                                    Image(systemName: "phone.fill")
                                        .font(.system(size: 9))
                                        .foregroundColor(Color.appPrimaryPink)
                                    Text(user.phone)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(.white.opacity(0.95))
                                }
                                .lineLimit(1)
                            }

                            // Nhãn vai trò màu vàng nổi bật
                            Text(roleDisplayBadge)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundColor(Color(hex: "#FDE68A"))
                        }

                        Spacer()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 14)
                .background(Color.appHeaderDarkNavy)

                // === 2. DANH SÁCH MENU ĐIỀU HƯỚNG CUỘN (ACCORDIONS) ===
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        // Mục chính 1: Trang chủ
                        drawerItemRow(
                            title: "Trang chủ",
                            icon: "house.fill",
                            color: Color(hex: "#0284C7"),
                            isSelected: currentDestination == .home
                        ) {
                            onSelect(.home)
                        }

                        // Mục chính 2: Hỗ trợ kỹ thuật
                        drawerItemRow(
                            title: "Hỗ trợ kỹ thuật",
                            icon: "headphones",
                            color: Color(hex: "#EC4899"),
                            badge: openTicketsCount > 0 ? "\(openTicketsCount)" : nil,
                            isSelected: currentDestination == .supportHub || currentDestination == .staffSupport
                        ) {
                            onSelect(.supportHub)
                        }

                        // Quyền truy cập chi tiết tránh chồng chéo (Ma trận 4 tầng đồng bộ Web & Android)
                        let isEndUser = user.isEndUser
                        let isUnitStaff = user.isStaff
                        let isDeptStaff = user.isDeptStaff
                        let hasCustomPersonnelPerm = user.hasPermission("ACCESS_PERSONNEL")
                        let hasCustomReportsPerm = user.hasPermission("ACCESS_REPORTS")
                        let hasCustomDevicePerm = user.hasPermission("ACCESS_DEVICES")

                        let canViewDeviceSection = enableDeviceManagement && (!isSpecialist || hasCustomDevicePerm)
                        let canAddDeviceMenu = isAdmin || user.isWarehouse || user.isManager || isDeptStaff || isUnitStaff
                        let canManageDeviceTypes = isAdmin || user.isWarehouse || user.isManager || isDeptStaff
                        let canViewPersonnelSection = isManagerOrAdmin
                        let canViewAttendanceSection = enableAttendance && (isManagerOrAdmin || isIncidentHandler || isSpecialist || hasCustomPersonnelPerm)
                        let canViewDeviceStats = enableDeviceManagement && (isManagerOrAdmin || isDeptStaff)
                        let canViewReportSection = (!isEndUser || isDeptStaff || hasCustomReportsPerm) && (canViewDeviceStats || isAdmin || isHelpDesk || isManagerOrAdmin || isIncidentHandler || isSpecialist || hasCustomReportsPerm)

                        // --- NHÓM 1: QUẢN LÝ THIẾT BỊ ---
                        if canViewDeviceSection {
                            DrawerSectionHeader(
                                title: isUnitStaff ? "THIẾT BỊ ĐƠN VỊ" : "QUẢN LÝ THIẾT BỊ",
                                headerColor: Color(hex: "#059669"),
                                isExpanded: $isDeviceExpanded
                            )
                            if isDeviceExpanded {
                                VStack(spacing: 2) {
                                    drawerItemRow(
                                        title: isUnitStaff ? "Thiết bị đơn vị tôi" : "Danh sách thiết bị",
                                        icon: "laptopcomputer.and.iphone",
                                        color: Color(hex: "#10B981"),
                                        isSelected: currentDestination == .deviceList
                                    ) {
                                        onSelect(.deviceList)
                                    }
                                    if canAddDeviceMenu {
                                        drawerItemRow(
                                            title: "Thêm thiết bị mới",
                                            icon: "plus.circle.fill",
                                            color: Color(hex: "#8B5CF6"),
                                            isSelected: currentDestination == .addDevice
                                        ) {
                                            onSelect(.addDevice)
                                        }
                                    }
                                    if canManageDeviceTypes {
                                        drawerItemRow(
                                            title: "Danh mục loại thiết bị",
                                            icon: "tag.fill",
                                            color: Color(hex: "#0EA5E9"),
                                            isSelected: currentDestination == .deviceTypes
                                        ) {
                                            onSelect(.deviceTypes)
                                        }
                                    }
                                }
                                .padding(.leading, 6)
                            }
                        }

                        // --- NHÓM 2: QUẢN LÝ NHÂN SỰ & TỔ CHỨC / DANH BẠ NHÂN SỰ ---
                        if canViewPersonnelSection {
                            DrawerSectionHeader(
                                title: isHelpdeskReadOnly ? "DANH BẠ NHÂN SỰ" : "QUẢN LÝ NHÂN SỰ & TỔ CHỨC",
                                headerColor: isHelpdeskReadOnly ? Color(hex: "#0284C7") : Color(hex: "#6366F1"),
                                isExpanded: $isPersonnelExpanded
                            )
                            if isPersonnelExpanded {
                                VStack(spacing: 2) {
                                    drawerItemRow(
                                        title: isHelpdeskReadOnly ? "Danh bạ nhân sự (Chỉ xem)" : "Quản lý người dùng",
                                        icon: isHelpdeskReadOnly ? "person.crop.rectangle.stack.fill" : "person.2.fill",
                                        color: isHelpdeskReadOnly ? Color(hex: "#0284C7") : Color(hex: "#3B82F6"),
                                        isSelected: currentDestination == .userManagement
                                    ) {
                                        onSelect(.userManagement)
                                    }
                                    if isAdmin || (isHelpDesk && allowHelpdeskUserManagement) {
                                        drawerItemRow(
                                            title: "Quản lý phòng ban",
                                            icon: "building.2.fill",
                                            color: Color(hex: "#818CF8"),
                                            isSelected: currentDestination == .departmentManagement
                                        ) {
                                            onSelect(.departmentManagement)
                                        }
                                        drawerItemRow(
                                            title: "Quản lý đơn vị",
                                            icon: "building.columns.fill",
                                            color: Color(hex: "#6366F1"),
                                            isSelected: currentDestination == .unitManagement
                                        ) {
                                            onSelect(.unitManagement)
                                        }
                                        drawerItemRow(
                                            title: "Quản lý khu vực",
                                            icon: "map.circle.fill",
                                            color: Color(hex: "#F59E0B"),
                                            isSelected: currentDestination == .regionManagement
                                        ) {
                                            onSelect(.regionManagement)
                                        }
                                        drawerItemRow(
                                            title: "Quản lý tổ nghiệp vụ",
                                            icon: "person.3.fill",
                                            color: Color(hex: "#8B5CF6"),
                                            isSelected: currentDestination == .specialistTeams
                                        ) {
                                            onSelect(.specialistTeams)
                                        }
                                    }
                                }
                                .padding(.leading, 6)
                            }
                        }

                        // --- NHÓM 3: CHẤM CÔNG & ĐIỀU PHỐI (KTV, SỰ CỐ, CHUYÊN VIÊN, QUẢN LÝ) ---
                        if canViewAttendanceSection {
                            DrawerSectionHeader(
                                title: "CHẤM CÔNG & ĐIỀU PHỐI",
                                headerColor: Color(hex: "#F97316"),
                                isExpanded: $isAttendanceExpanded
                            )
                            if isAttendanceExpanded {
                                VStack(spacing: 2) {
                                    drawerItemRow(
                                        title: "Điểm danh Chấm công GPS",
                                        icon: "clock.fill",
                                        color: Color(hex: "#06B6D4"),
                                        isSelected: currentDestination == .attendance
                                    ) {
                                        onSelect(.attendance)
                                    }
                                    drawerItemRow(
                                        title: "Nhật ký chấm công",
                                        icon: "clock.arrow.circlepath",
                                        color: Color(hex: "#10B981"),
                                        isSelected: currentDestination == .attendanceHistory
                                    ) {
                                        onSelect(.attendanceHistory)
                                    }
                                    if !isSpecialist || isManagerOrAdmin {
                                        drawerItemRow(
                                            title: "Lịch trực & Phân ca",
                                            icon: "calendar",
                                            color: Color(hex: "#8B5CF6"),
                                            isSelected: currentDestination == .shiftSchedule
                                        ) {
                                            onSelect(.shiftSchedule)
                                        }
                                    }
                                    if (!isSpecialist || isManagerOrAdmin) && (isManagerOrAdmin || user.isClusterLeader || user.hasPermission("ACCESS_PERSONNEL")) {
                                        drawerItemRow(
                                            title: "Theo dõi KTV Online (Bản đồ)",
                                            icon: "map.fill",
                                            color: Color(hex: "#10B981"),
                                            isSelected: currentDestination == .ktvMonitor
                                        ) {
                                            onSelect(.ktvMonitor)
                                        }
                                    }
                                }
                                .padding(.leading, 6)
                            }
                        }

                        // --- NHÓM 4: BÁO CÁO & THỐNG KÊ ---
                        if canViewReportSection {
                            DrawerSectionHeader(
                                title: "BÁO CÁO & THỐNG KÊ",
                                headerColor: Color(hex: "#FB7185"),
                                isExpanded: $isReportExpanded
                            )
                            if isReportExpanded {
                            VStack(spacing: 2) {
                                if isAdmin || isHelpDesk || hasCustomReportsPerm {
                                    drawerItemRow(
                                        title: "Báo cáo đánh giá SLA KTV",
                                        icon: "star.fill",
                                        color: Color(hex: "#F59E0B"),
                                        isSelected: currentDestination == .supportRating
                                    ) {
                                        onSelect(.supportRating)
                                    }
                                }
                                if ((isManagerOrAdmin || isIncidentHandler || isSpecialist) && !isEndUser) || hasCustomReportsPerm {
                                    let kpiTitle = ((isIncidentHandler || isSpecialist) && !isManagerOrAdmin && !hasCustomReportsPerm) ? "KPI cá nhân (21 chỉ số)" : "Báo cáo KPI tổng hợp"
                                    drawerItemRow(
                                        title: kpiTitle,
                                        icon: "trophy.fill",
                                        color: Color(hex: "#EC4899"),
                                        isSelected: currentDestination == .employeeKpiReport
                                    ) {
                                        onSelect(.employeeKpiReport)
                                    }
                                }
                                if enableAttendance && (isManagerOrAdmin || isIncidentHandler || isSpecialist) {
                                    let reportTitle = ((isIncidentHandler || isSpecialist) && !isManagerOrAdmin) ? "Báo cáo chấm công của tôi" : "Báo cáo công & OSRM"
                                    drawerItemRow(
                                        title: reportTitle,
                                        icon: "calendar.badge.clock",
                                        color: Color(hex: "#FB923C"),
                                        isSelected: currentDestination == .attendanceReport
                                    ) {
                                        onSelect(.attendanceReport)
                                    }
                                }
                                if canViewDeviceStats {
                                    drawerItemRow(
                                        title: "Thống kê thiết bị",
                                        icon: "chart.pie.fill",
                                        color: Color(hex: "#14B8A6"),
                                        isSelected: currentDestination == .statistics
                                    ) {
                                        onSelect(.statistics)
                                    }
                                }
                            }
                            .padding(.leading, 6)
                        }
                        }

                        // --- NHÓM 5: HỆ THỐNG & CÀI ĐẶT ---
                        DrawerSectionHeader(
                            title: "HỆ THỐNG & CÀI ĐẶT",
                            headerColor: Color(hex: "#64748B"),
                            isExpanded: $isSystemExpanded
                        )
                        if isSystemExpanded {
                            VStack(spacing: 2) {
                                if enableDeviceManagement && !isEndUser && !isSpecialist {
                                    drawerItemRow(
                                        title: "Cài đặt máy quét",
                                        icon: "qrcode.viewfinder",
                                        color: Color(hex: "#64748B"),
                                        isSelected: currentDestination == .peripherals
                                    ) {
                                        onSelect(.peripherals)
                                    }
                                }
                                if user.isSystemAdmin {
                                    drawerItemRow(
                                        title: "Cấu hình hệ thống",
                                        icon: "gearshape.fill",
                                        color: Color(hex: "#475569"),
                                        isSelected: currentDestination == .systemSettings
                                    ) {
                                        onSelect(.systemSettings)
                                    }
                                }
                                // Bản Enterprise Standalone (Saigon Co.op): đã bỏ Cổng Super Admin riêng biệt
                                drawerItemRow(
                                    title: "Cẩm nang trợ giúp",
                                    icon: "questionmark.circle.fill",
                                    color: Color(hex: "#FBBF24"),
                                    isSelected: currentDestination == .help
                                ) {
                                    onSelect(.help)
                                }
                                drawerItemRow(
                                    title: "Thông tin ứng dụng",
                                    icon: "info.circle.fill",
                                    color: Color(hex: "#64748B"),
                                    isSelected: currentDestination == .appInfo
                                ) {
                                    onSelect(.appInfo)
                                }
                            }
                            .padding(.leading, 6)
                        }

                        Spacer(minLength: 16)

                        // Khoảng đệm cho Home indicator
                        Color.clear.frame(height: max(geometry.safeAreaInsets.bottom, 20))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                }

                // === 3. FOOTER: GIỌNG ĐỌC TTS, ĐĂNG XUẤT & PHIÊN BẢN (ĐỒNG BỘ 1:1 ANDROID) ===
                Divider().background(Color.gray.opacity(0.2))
                HStack(spacing: 10) {
                    Image(systemName: voiceTtsEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(voiceTtsEnabled ? Color(hex: "#0284C7") : Color.gray)
                    Text("Giọng đọc thông báo")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(Color.appTextPrimary)
                    Spacer()
                    Toggle("", isOn: $voiceTtsEnabled)
                        .labelsHidden()
                        .scaleEffect(0.8)
                        .onChange(of: voiceTtsEnabled) { enabled in
                            if !enabled {
                                VoiceNotificationHelper.shared.stopAlert(ticketId: nil)
                            }
                        }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 2)
                .background(Color.appSurface)

                HStack {
                    Button(action: onLogout) {
                        HStack(spacing: 6) {
                            Image(systemName: "rectangle.portrait.and.arrow.right")
                                .font(.system(size: 14, weight: .bold))
                            Text("Đăng xuất")
                                .font(.system(size: 12.5, weight: .bold))
                        }
                        .foregroundColor(Color(hex: "#DC2626"))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Color.dynamic(light: "#FEF2F2", dark: "#450A0A"))
                        .cornerRadius(8)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.dynamic(light: "#FCA5A5", dark: "#991B1B"), lineWidth: 1))
                    }

                    Spacer()

                    Text("v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.4.8")")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Color.appTextSecondary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .padding(.bottom, max(geometry.safeAreaInsets.bottom - 4, 4))
                .background(Color.appSurface)
            }
            .frame(width: min(geometry.size.width * 0.82, 320))
            .background(Color.appBackground)
            .ignoresSafeArea(edges: .all)
        }
    }

    // MARK: - DRAWER SECTION HEADER (ACCORDION)
    private struct DrawerSectionHeader: View {
        let title: String
        let headerColor: Color
        @Binding var isExpanded: Bool

        var body: some View {
            Button(action: {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isExpanded.toggle()
                }
            }) {
                HStack {
                    Text(title)
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundColor(headerColor)

                    Spacer()

                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(headerColor)
                }
                .padding(.horizontal, 12)
                .padding(.top, 12)
                .padding(.bottom, 4)
            }
        }
    }

    // MARK: - DRAWER ITEM ROW (ĐỒNG BỘ 1:1 DRAWERITEM TRÊN ANDROID)
    private func drawerItemRow(
        title: String,
        icon: String,
        color: Color,
        badge: String? = nil,
        isLocked: Bool = false,
        isSelected: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: isSelected ? .bold : .medium))
                    .foregroundColor(color)
                    .frame(width: 22)

                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .bold : .medium))
                    .foregroundColor(isSelected ? Color.appTextPrimary : Color.appTextSecondary)
                    .lineLimit(1)

                Spacer()

                if isLocked {
                    Text("🔒 Khóa")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(Color(hex: "#DC2626"))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color(hex: "#FEF2F2"))
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color(hex: "#FCA5A5"), lineWidth: 0.5))
                        .cornerRadius(4)
                } else if let b = badge {
                    Text(b)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.appPrimaryPink)
                        .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 42)
            .background(isSelected ? color.opacity(0.10) : Color.clear)
            .cornerRadius(10)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(isSelected ? color.opacity(0.25) : Color.clear, lineWidth: 1)
            )
        }
    }
}
