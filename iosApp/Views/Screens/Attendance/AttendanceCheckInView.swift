import SwiftUI
import CoreLocation
import MapKit

// MARK: - ATTENDANCE CHECK-IN VIEW (ĐỒNG BỘ 1:1 VỚI ATTENDANCECHECKINSCREEN.KT TRÊN ANDROID)
public struct AttendanceCheckInView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var wasInBackground: Bool = false
    @StateObject private var viewModel: AttendanceViewModel
    public var onBack: () -> Void
    public var onNavigateToHistory: (() -> Void)? = nil
    public var onNavigateToReport: (() -> Void)? = nil

    @State private var showGpsDetailSheet = false
    @State private var showNoteSheet = false
    @State private var isPulsing = false
    @State private var shiftGuardNotice: String? = nil
    @State private var primaryShiftCompletedToday = false
    @State private var showEarlyCheckoutSheet = false
    @State private var earlyCheckoutMinutes = 0
    @State private var earlyCheckoutReason = ""
    @State private var showTempLeaveSheet = false
    @State private var tempLeaveDuration = 60
    @State private var tempLeaveReason = ""
    @State private var showConvertEarlySheet = false
    @State private var convertEarlyReason = ""
    @State private var showExtraDutyConfirmAlert = false
    @State private var showDeviceChangeSheet = false
    @State private var deviceChangeReason = ""
    @State private var isSubmittingDeviceChange = false
    @State private var deviceChangeFeedback: String? = nil

    public init(
        user: User,
        companyId: String,
        idToken: String,
        onBack: @escaping () -> Void,
        onNavigateToHistory: (() -> Void)? = nil,
        onNavigateToReport: (() -> Void)? = nil
    ) {
        _viewModel = StateObject(wrappedValue: AttendanceViewModel(user: user, companyId: companyId, idToken: idToken))
        self.onBack = onBack
        self.onNavigateToHistory = onNavigateToHistory
        self.onNavigateToReport = onNavigateToReport
    }

    public init(
        viewModel: AttendanceViewModel,
        onBack: @escaping () -> Void,
        onNavigateToHistory: (() -> Void)? = nil,
        onNavigateToReport: (() -> Void)? = nil
    ) {
        _viewModel = StateObject(wrappedValue: viewModel)
        self.onBack = onBack
        self.onNavigateToHistory = onNavigateToHistory
        self.onNavigateToReport = onNavigateToReport
    }

    // Role-based Access (Chuẩn theo vai trò, tuyệt đối không nâng quyền theo tên phòng ban)
    private var roleLower: String { viewModel.userRole.lowercased() }
    private var isAdmin: Bool { roleLower == "admin" || viewModel.user.isAdmin || viewModel.user.isSuperAdmin }
    private var isHelpDesk: Bool { roleLower.contains("helpdesk") || viewModel.user.isHelpDesk }
    private var isIncidentDept: Bool { viewModel.user.isTechnician || viewModel.user.isSpecialist }

    // Tạm thời khóa chấm công đối với role Nhân viên trên tất cả nền tảng theo yêu cầu
    private var canAccessAttendance: Bool { isAdmin || isHelpDesk || viewModel.user.isManager || viewModel.user.isSpecialist || viewModel.user.isTechnician }
    private var canAccessReport: Bool { isAdmin || isHelpDesk || viewModel.user.isManager || viewModel.user.isSpecialist || viewModel.user.isTechnician }

    public var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.appBackground
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                VStack(spacing: 0) {
                    // TOP BAR CHUẨN ANDROID (Xanh Đậm #002A8F)
                    topBarView(safeAreaTop: SafeAreaHelper.top(geometry))

                    if viewModel.isLoading {
                        Spacer()
                        ProgressView()
                            .tint(Color(hex: "#F40266"))
                            .scaleEffect(1.2)
                        Spacer()
                    } else if !canAccessAttendance {
                        restrictedAccessView
                    } else {
                        zeroScrollAttendanceBody
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .padding(.bottom, max(geometry.safeAreaInsets.bottom, 8))
                    }
                }

                // GEOFENCE BLOCKING ALERT DIALOG (ĐỒNG BỘ ANDROID lines 1956-2007)
                if viewModel.showGeofenceAlert {
                    geofenceAlertDialog
                }

                // DIALOG CẢNH BÁO CHẶN ĐIỂM DANH HỘ (DEVICE BINDING MISMATCH)
                if let mismatch = viewModel.deviceMismatchError {
                    deviceMismatchAlertDialog(boundDevice: mismatch.boundDevice, currentDevice: mismatch.currentDevice)
                }
            }
            .overlay(alignment: .top) {
                // BANNER HIỂN THỊ THÔNG BÁO LỖI / CẢNH BÁO ĐI MUỘN / THÀNH CÔNG (overlay gọn không chắn chạm bên dưới)
                if let bannerMsg = viewModel.errorMessage ?? viewModel.successMessage, !bannerMsg.isEmpty {
                    let isErrorBanner = viewModel.errorMessage != nil
                    HStack(spacing: 8) {
                        Image(systemName: isErrorBanner ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.white)
                        Text(bannerMsg)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(.white)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        Button(action: {
                            viewModel.errorMessage = nil
                            viewModel.successMessage = nil
                        }) {
                            Image(systemName: "xmark")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.white.opacity(0.9))
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(isErrorBanner ? Color(hex: "#DC2626") : Color(hex: "#059669"))
                    .cornerRadius(12)
                    .shadow(color: Color.black.opacity(0.22), radius: 8, x: 0, y: 4)
                    .padding(.horizontal, 14)
                    .padding(.top, SafeAreaHelper.top(geometry) + 56)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(90)
                }
            }
        }
        .ignoresSafeArea(edges: .top)
        // Gộp toàn bộ 4 .sheet vào 1 trình điều phối đơn lẻ (tránh xung đột UIPresentationController gây treo cảm ứng iOS 18/26)
        .sheet(item: Binding<ModalToken?>(
            get: {
                if showGpsDetailSheet { return ModalToken("gps") }
                if showNoteSheet { return ModalToken("note") }
                if showEarlyCheckoutSheet { return ModalToken("early") }
                if showTempLeaveSheet { return ModalToken("temp_leave") }
                if showConvertEarlySheet { return ModalToken("convert_early") }
                if showDeviceChangeSheet { return ModalToken("device") }
                return nil
            },
            set: { newVal in
                if newVal == nil {
                    showGpsDetailSheet = false
                    showNoteSheet = false
                    showEarlyCheckoutSheet = false
                    showTempLeaveSheet = false
                    showConvertEarlySheet = false
                    showDeviceChangeSheet = false
                }
            }
        )) { sheetToken in
            switch sheetToken.id {
            case "gps": gpsDetailSheetView
            case "note": noteEditorSheetView
            case "early": earlyCheckoutWarningSheetView
            case "temp_leave": tempLeaveRequestSheetView
            case "convert_early": convertEarlyCheckoutSheetView
            default: deviceChangeRequestSheetView
            }
        }
        .fullScreenCover(isPresented: $viewModel.showOnsiteNavMap) {
            OnsiteNavigationMapSheet(viewModel: viewModel)
        }
        .alert("⚡ Xác nhận Trực tăng cường", isPresented: $showExtraDutyConfirmAlert) {
            Button("Không", role: .cancel) { }
            Button("Đồng ý (Check-in)") {
                viewModel.setManualOnDuty(isOnDuty: true)
                shiftGuardNotice = "⚡ Đã bật trực tăng cường — vui lòng bấm nút TĂNG CƯỜNG / VÀO CA để Check-in!"
            }
        } message: {
            Text("Để được hệ thống ghi nhận trực tăng cường và tự động điều phối sự cố, bạn cần bật chế độ này và bấm CHECK-IN VÀO CA ngay sau đó. Nếu chưa Check-in sẽ không được tính là đang trực tăng cường. Bạn có muốn tiếp tục kích hoạt không?")
        }
        .onAppear {
            viewModel.loadInitialData()
            isPulsing = (scenePhase == .active)
        }
        .onDisappear {
            isPulsing = false
        }
        .onChange(of: scenePhase) { newPhase in
            if newPhase == .background || newPhase == .inactive {
                if newPhase == .background { wasInBackground = true }
                isPulsing = false
            } else if newPhase == .active {
                isPulsing = true
                if wasInBackground {
                    wasInBackground = false
                    // Giãn nhịp 0.4s sau khung chuyển cảnh rồi mới làm mới GPS để tránh khựng/đơ cảm ứng lúc mở lại app
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        viewModel.refreshLocation()
                    }
                }
            }
        }
    }

    // MARK: - TOP BAR
    private func topBarView(safeAreaTop: CGFloat) -> some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: safeAreaTop)
            HStack(spacing: 6) {
                Button(action: onBack) {
                    Image(systemName: "arrow.left")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.white)
                }
                .frame(width: 32, height: 32)

                Text("Điểm danh")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                Spacer(minLength: 4)

                // Nút Xin đổi thiết bị chấm công
                Button(action: {
                    deviceChangeFeedback = nil
                    showDeviceChangeSheet = true
                }) {
                    Image(systemName: "iphone.gen3.radiowaves.left.and.right")
                        .font(.system(size: 15))
                        .foregroundColor(Color(hex: "#BAE6FD"))
                }
                .frame(width: 34, height: 34)

                // Nút Lịch sử
                if let navHistory = onNavigateToHistory {
                    Button(action: navHistory) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 17))
                            .foregroundColor(.white)
                    }
                    .frame(width: 34, height: 34)
                }

                // Nút Báo cáo
                if canAccessReport, let navReport = onNavigateToReport {
                    Button(action: navReport) {
                        Image(systemName: "chart.bar.doc.horizontal.fill")
                            .font(.system(size: 17))
                            .foregroundColor(Color(hex: "#FDE68A"))
                    }
                    .frame(width: 34, height: 34)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 54)
        }
        .background(Color(hex: "#002A8F"))
    }

    // MARK: - ZERO-SCROLL SINGLE VIEWPORT BODY (ĐỒNG BỘ 1:1 ANDROID)
    private var activeShiftTimes: (String, String) {
        switch viewModel.selectedShiftType {
        case "SHIFT_1": return (viewModel.travelConfig.shift1CheckInTime, viewModel.travelConfig.shift1CheckOutTime)
        case "SHIFT_2": return (viewModel.travelConfig.shift2CheckInTime, viewModel.travelConfig.shift2CheckOutTime)
        case "NIGHT", "SHIFT_3": return (viewModel.travelConfig.nightCheckInTime, viewModel.travelConfig.nightCheckOutTime)
        case "T7": return (viewModel.satStartTime, viewModel.satEndTime)
        case "OT":
            let st = viewModel.approvedOtStartTimeToday.isEmpty ? "OT" : viewModel.approvedOtStartTimeToday
            return (st, "Xong OT")
        default: return (viewModel.travelConfig.standardCheckInTime, viewModel.travelConfig.standardCheckOutTime)
        }
    }

    private var activeShiftShortLabel: String {
        switch viewModel.selectedShiftType {
        case "SHIFT_1": return "Ca 1 (Sáng)"
        case "SHIFT_2": return "Ca 2 (Chiều)"
        case "NIGHT", "SHIFT_3": return "Ca 3 (Đêm)"
        case "T7": return "Sáng T7"
        case "OT": return "Tăng cường (OT)"
        default: return "Hành chính"
        }
    }

    private var scheduledPrimaryShift: String? {
        switch viewModel.scheduledShiftCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
        case "HC", "H", "HOP": return "HC"
        case "T7": return "T7"
        case "S": return "SHIFT_1"
        case "C": return "SHIFT_2"
        case "TR": return "NIGHT"
        // Ngày Công tác (CT) hoặc ca Lễ OT (SL/CL/HCL): trả nil (SL/CL/HCL khóa chấm công giống NC, chỉ mở khi duyệt OT)
        default: return nil
        }
    }

    private var isOtWindowOpenNow: Bool {
        guard viewModel.hasApprovedOtToday else { return false }
        let parts = viewModel.approvedOtStartTimeToday.split(separator: ":")
        if let sh = parts.first.flatMap({ Int($0) }) {
            let sm = parts.count > 1 ? (Int(parts[1]) ?? 0) : 0
            let cal = Calendar.current
            let nowDate = Date()
            let nowMin = cal.component(.hour, from: nowDate) * 60 + cal.component(.minute, from: nowDate)
            let unlockMin = max(0, sh * 60 + sm - max(1, viewModel.approvedOtUnlockLeadMinutes))
            return nowMin >= unlockMin
        }
        return viewModel.isOtCheckInWindowOpen
    }

    private var otUnlockTimeLabel: String {
        if !viewModel.approvedOtUnlockTimeToday.isEmpty { return viewModel.approvedOtUnlockTimeToday }
        let parts = viewModel.approvedOtStartTimeToday.split(separator: ":")
        if let sh = parts.first.flatMap({ Int($0) }) {
            let sm = parts.count > 1 ? (Int(parts[1]) ?? 0) : 0
            let unlockMin = max(0, sh * 60 + sm - max(1, viewModel.approvedOtUnlockLeadMinutes))
            return String(format: "%02d:%02d", unlockMin / 60, unlockMin % 60)
        }
        return viewModel.approvedOtStartTimeToday
    }

    private var effectiveExtraDutyOn: Bool {
        let isBusinessTrip = viewModel.scheduledShiftCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "CT"
        return !isBusinessTrip && viewModel.isOnDuty && viewModel.hasApprovedOtToday && isOtWindowOpenNow
    }

    private var isOffDayBlocked: Bool {
        let isCheckedIn = viewModel.todayRecord?.isCheckedIn == true
        return viewModel.isScheduledOffDay && !effectiveExtraDutyOn && !isCheckedIn
    }

    private var isReinforcementSelection: Bool {
        if viewModel.isScheduledOffDay && effectiveExtraDutyOn { return true }
        if let primary = scheduledPrimaryShift, effectiveExtraDutyOn {
            let cur = viewModel.selectedShiftType
            if cur != primary && !(primary == "HC" && cur == "DAY") { return true }
        }
        return false
    }

    private func isShiftAllowed(_ targetCode: String) -> Bool {
        let isCheckedIn = viewModel.todayRecord?.isCheckedIn == true
        let isCheckedOut = viewModel.todayRecord?.isCheckedOut == true
        let isOnDutyNow = isCheckedIn && !isCheckedOut
        if isOnDutyNow {
            return targetCode == viewModel.selectedShiftType || (targetCode == "HC" && viewModel.selectedShiftType == "DAY")
        }
        if viewModel.isScheduledOffDay { return effectiveExtraDutyOn }
        guard let primary = scheduledPrimaryShift else { return true }
        if targetCode == primary { return true }
        if !effectiveExtraDutyOn { return false }
        let isPrimaryDone = primaryShiftCompletedToday || (isCheckedOut && (viewModel.selectedShiftType == primary || (primary == "HC" && viewModel.selectedShiftType == "DAY")))
        switch primary {
        case "SHIFT_1": return targetCode == "NIGHT" || (targetCode == "SHIFT_2" && isPrimaryDone)
        case "SHIFT_2": return targetCode == "SHIFT_1" || targetCode == "NIGHT"
        case "NIGHT": return targetCode == "SHIFT_1" || targetCode == "SHIFT_2"
        case "HC", "T7": return targetCode == "NIGHT" || (targetCode == "SHIFT_2" && isPrimaryDone)
        default: return true
        }
    }

    private func shiftBlockedReason(_ targetCode: String) -> String {
        let isOnDutyNow = viewModel.todayRecord?.isCheckedIn == true && viewModel.todayRecord?.isCheckedOut != true
        if isOnDutyNow { return "Bạn đang trong ca \(viewModel.selectedShiftType), vui lòng Tan ca trước." }
        if viewModel.isScheduledOffDay && !effectiveExtraDutyOn {
            let isHol = ShiftCode.isHolidayWork(viewModel.scheduledShiftCode)
            let shortCode = ShiftCode.shortLabel(viewModel.scheduledShiftCode)
            if viewModel.hasApprovedOtToday {
                return isHol
                    ? "Hôm nay lịch Trực Lễ (\(shortCode)) và bạn đã có Phiếu OT Lễ được duyệt (+\(viewModel.approvedOtHoursToday)h). Hãy gạt bật 'Trực tăng cường' để Check-in!"
                    : "Hôm nay lịch NGHỈ (\(shortCode)) và bạn đã có lịch OT được duyệt (+\(viewModel.approvedOtHoursToday)h). Hãy gạt bật 'Trực tăng cường' để Check-in!"
            }
            return isHol
                ? "Hôm nay lịch Trực Lễ (\(shortCode)) nhưng chưa có Phiếu OT Lễ được Lãnh đạo duyệt. Liên hệ Trưởng cụm lập & duyệt phiếu OT Lễ!"
                : "Hôm nay lịch NGHỈ (\(shortCode)) và chưa có lịch OT được Lãnh đạo duyệt. Liên hệ Trưởng cụm lập đề xuất OT!"
        }
        let primaryName: String = {
            switch scheduledPrimaryShift {
            case "SHIFT_1": return "Ca 1 (Sáng)"
            case "SHIFT_2": return "Ca 2 (Chiều)"
            case "NIGHT": return "Ca 3 (Đêm)"
            case "T7": return "Sáng T7"
            case "HC": return "Hành chính"
            default: return ""
            }
        }()
        if !effectiveExtraDutyOn {
            if viewModel.hasApprovedOtToday {
                return "Lịch hôm nay của bạn là \(primaryName). Hãy gạt bật 'Trực tăng cường' (đã duyệt +\(viewModel.approvedOtHoursToday)h) để điểm danh ca tăng cường."
            }
            return "Lịch hôm nay của bạn là \(primaryName). Chưa có lịch OT được duyệt hôm nay — liên hệ Trưởng cụm lập đề xuất trước."
        }
        if scheduledPrimaryShift == "SHIFT_1" && targetCode == "SHIFT_2" {
            return "Lịch Ca 1 (Sáng) không thể chuyển ngang sang Ca 2 khi chưa hoàn tất Ca 1 (chỉ tăng cường Ca 3 Đêm hoặc sau khi tan Ca 1)."
        }
        if (scheduledPrimaryShift == "HC" || scheduledPrimaryShift == "T7") && targetCode == "SHIFT_2" {
            return "Lịch \(primaryName) chỉ được tăng cường Ca 3 (Đêm) hoặc Ca 2 sau khi đã tan ca \(primaryName)."
        }
        return "Ca này không khả dụng cho chế độ tăng cường của \(primaryName)."
    }

    private var zeroScrollAttendanceBody: some View {
        VStack(spacing: 8) {
            compactHeaderCard
            compactShiftBar
            Spacer(minLength: 4)
            heroPunchButtonSection
            Spacer(minLength: 4)
            if viewModel.isScheduledOnsiteToday && !viewModel.scheduledOnsiteUnit.isEmpty && viewModel.todayRecord?.isCheckedIn == true {
                compactOnsiteTripCard
            } else if !viewModel.todayOnsiteUnit.isEmpty && !viewModel.autoDispatchOnsiteKtv && !LiveSlaConfigHolder.current.autoDispatchOnsiteKtv {
                compactOnsiteReturnBar
            }
            if let activeTRet = viewModel.activeTicketReturnTrip, activeTRet.status == "RETURNING" {
                compactTicketReturnHubCard(activeTRet)
            }
            compactOnDutyBar
            compactFooterRow
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("QltbSlaConfigUpdated"))) { _ in
            viewModel.fetchMyApprovedOtToday()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: effectiveExtraDutyOn) { newVal in
            if !newVal, viewModel.todayRecord?.isCheckedIn != true, let primary = scheduledPrimaryShift {
                viewModel.selectedShiftType = primary
            }
        }
        .onChange(of: viewModel.todayRecord?.id) { _ in
            guard let rec = viewModel.todayRecord else { return }
            if rec.isCheckedIn && !rec.isCheckedOut && !rec.shiftType.isEmpty {
                let norm = rec.shiftType == "SHIFT_3" ? "NIGHT" : rec.shiftType
                if viewModel.selectedShiftType != norm {
                    viewModel.selectedShiftType = norm
                }
            }
            if rec.isCheckedOut {
                if scheduledPrimaryShift == nil || rec.shiftType == scheduledPrimaryShift || (scheduledPrimaryShift == "HC" && rec.shiftType == "DAY") {
                    primaryShiftCompletedToday = true
                }
            }
        }
        .onChange(of: viewModel.todayRecord?.isCheckedOut) { done in
            if done == true, let rec = viewModel.todayRecord {
                if scheduledPrimaryShift == nil || rec.shiftType == scheduledPrimaryShift || (scheduledPrimaryShift == "HC" && rec.shiftType == "DAY") {
                    primaryShiftCompletedToday = true
                }
            }
        }
        .alert("Thông báo phân ca", isPresented: Binding(
            get: { shiftGuardNotice != nil },
            set: { if !$0 { shiftGuardNotice = nil } }
        )) {
            Button("Đã hiểu", role: .cancel) { shiftGuardNotice = nil }
        } message: {
            Text(shiftGuardNotice ?? "")
        }
    }

    private var offDayWarningBanner: some View {
        let isHol = ShiftCode.isHolidayWork(viewModel.scheduledShiftCode)
        let shortCode = ShiftCode.shortLabel(viewModel.scheduledShiftCode)
        return HStack(spacing: 6) {
            Image(systemName: effectiveExtraDutyOn ? "bolt.fill" : "calendar.badge.exclamationmark")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(effectiveExtraDutyOn ? Color(hex: "#EA580C") : Color(hex: "#D97706"))
            Text(
                effectiveExtraDutyOn
                    ? (isHol ? "🎉 OT Lễ (\(shortCode) • ×3.0) — Bấm Vào ca để chấm công" : "⚡ Tăng cường ngày nghỉ (\(shortCode)) — Chọn ca & bấm Vào ca")
                    : (viewModel.hasApprovedOtToday
                        ? (isHol ? "🎉 Trực Lễ (\(shortCode)) • Có OT duyệt (+\(viewModel.approvedOtHoursToday)h) — Gạt 'Trực tăng cường'" : "⚡ Lịch NGHỈ (\(shortCode)) • Có OT duyệt (+\(viewModel.approvedOtHoursToday)h) — Gạt 'Trực tăng cường' để Check-in")
                        : (isHol ? "🔒 Lịch Trực Lễ (\(shortCode)) — Chưa có phiếu OT Lễ được duyệt" : "🔒 Hôm nay lịch NGHỈ (\(shortCode)) — Chưa có lịch OT được duyệt"))
            )
            .font(.system(size: 11, weight: .bold))
            .foregroundColor(Color(hex: "#92400E"))
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(effectiveExtraDutyOn ? Color(hex: "#FFEDD5") : Color(hex: "#FEF3C7"))
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(effectiveExtraDutyOn ? Color(hex: "#EA580C") : Color(hex: "#F59E0B"), lineWidth: 1)
        )
    }

    private var formattedRoleLabel: String {
        let r = viewModel.userRole.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if r == "ADMIN" || r == "SUPERADMIN" || r == "SUPER_ADMIN" { return "Quản trị viên" }
        if r == "ADMIN_OPS" { return "Quản trị vận hành" }
        if r.contains("HELPDESK") || r == "HD" { return "Điều phối HelpDesk" }
        if r.contains("CHUYENVIEN") || r.contains("SPECIALIST") { return "Chuyên viên" }
        if r.contains("KYTHUAT") || r == "KTV" || r.contains("TECH") {
            return viewModel.user.isClusterLeader ? "Trưởng cụm" : "Kỹ thuật viên"
        }
        if r.contains("QUANLY") || r.contains("MANAGER") || r.contains("PHONGBAN") || r.contains("LEADER") {
            return "Quản lý phòng ban"
        }
        return "Nhân viên"
    }

    private var compactHeaderCard: some View {
        let isCheckedIn = viewModel.todayRecord?.isCheckedIn == true
        let isCheckedOut = viewModel.todayRecord?.isCheckedOut == true
        let isOnDutyNow = isCheckedIn && !isCheckedOut
        let displayName = viewModel.userName.isEmpty ? viewModel.user.email : viewModel.userName
        let mnvRoleLine: String = {
            let mnvPart = viewModel.userMnv.isEmpty ? nil : "MNV: \(viewModel.userMnv)"
            return [mnvPart, formattedRoleLabel].compactMap { $0 }.joined(separator: " - ")
        }()
        let unitLine = !viewModel.userDonVi.isEmpty ? viewModel.userDonVi : viewModel.userDeptName

        return VStack(spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                UserAvatarView(
                    avatarUrl: viewModel.user.avatarUrl,
                    size: 36,
                    borderColor: Color.white.opacity(0.75),
                    borderWidth: 1.2
                )
                .padding(.top, 2)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .center, spacing: 6) {
                        Text(displayName)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.70)
                            .layoutPriority(1)

                        Spacer(minLength: 2)

                        Text(isCheckedOut ? "✅ Đã tan ca" : (isOnDutyNow ? "🟢 Đang trực" : "⚪ Chưa vào ca"))
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(
                                isCheckedOut ? Color(hex: "#2563EB").opacity(0.38) :
                                (isOnDutyNow ? Color(hex: "#16A34A").opacity(0.38) : Color.white.opacity(0.14))
                            )
                            .overlay(
                                Capsule().stroke(
                                    isCheckedOut ? Color(hex: "#93C5FD") :
                                    (isOnDutyNow ? Color(hex: "#4ADE80") : Color.white.opacity(0.25)),
                                    lineWidth: 1
                                )
                            )
                            .clipShape(Capsule())
                    }

                    Text(mnvRoleLine)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Color.white.opacity(0.88))
                        .lineLimit(1)
                        .minimumScaleFactor(0.80)

                    if !unitLine.isEmpty {
                        Text(unitLine)
                            .font(.system(size: 10.5))
                            .foregroundColor(Color.white.opacity(0.74))
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                    }
                }
            }

            LiveIosAttendanceClockView(
                fontSize: 31,
                dateFontSize: 11.5,
                scheduledShiftCode: viewModel.scheduledShiftCode,
                isScheduledOffDay: viewModel.isScheduledOffDay
            )

            HStack(spacing: 8) {
                Button(action: { showGpsDetailSheet = true }) {
                    HStack(spacing: 7) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(viewModel.isGeofenceExempt ? Color(hex: "#38BDF8") : ((viewModel.distanceToWorkMeters != nil && !viewModel.isWithinGeofence) ? Color(hex: "#F87171") : Color(hex: "#4ADE80")))

                        VStack(alignment: .leading, spacing: 1) {
                            if !viewModel.tempDeploymentBanner.isEmpty {
                                Text(viewModel.tempDeploymentBanner)
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundColor(Color(hex: "#FDE047"))
                                    .lineLimit(1)
                            }
                            if viewModel.isGeofenceExempt {
                                Text("🚗 Lưu động • Miễn khóa vùng GPS")
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundColor(Color(hex: "#7DD3FC"))
                                    .lineLimit(1)
                                Text(viewModel.currentAddress)
                                    .font(.system(size: 10))
                                    .foregroundColor(Color.white.opacity(0.72))
                                    .lineLimit(1)
                            } else if let dist = viewModel.distanceToWorkMeters {
                                let targetLabel = viewModel.nearestCheckInTargetName.isEmpty ? "Trụ sở" : viewModel.nearestCheckInTargetName
                                Text(viewModel.isWithinGeofence ? "✓ Trong vùng • \(targetLabel) (\(Int(dist))m)" : "⚠ Ngoài vùng • \(targetLabel) (\(Int(dist))m)")
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundColor(viewModel.isWithinGeofence ? Color(hex: "#86EFAC") : Color(hex: "#FCA5A5"))
                                    .lineLimit(1)
                                Text(viewModel.currentAddress)
                                    .font(.system(size: 10))
                                    .foregroundColor(Color.white.opacity(0.72))
                                    .lineLimit(1)
                            } else {
                                Text(viewModel.currentAddress)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundColor(Color.white.opacity(0.92))
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
                .buttonStyle(.plain)

                Button(action: {
                    viewModel.refreshLocation()
                    viewModel.fetchTravelExpenseConfig()
                    viewModel.fetchMyApprovedOtToday()
                    viewModel.fetchTodayAttendance()
                }) {
                    ZStack {
                        Circle().fill(Color(hex: "#F40266")).frame(width: 28, height: 28)
                        if viewModel.isLocating {
                            ProgressView().tint(.white).scaleEffect(0.65)
                        } else {
                            Image(systemName: "location.fill")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.white)
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.black.opacity(0.24))
            .cornerRadius(10)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color(hex: "#002A8F"))
        .cornerRadius(18)
        .shadow(color: Color.black.opacity(0.12), radius: 4, y: 2)
    }

    // Bật/tắt tab Ca 3 realtime theo cấu hình từ Web Admin (mặc định tắt vì ban đêm dùng lịch OT)
    private var showNightShiftTab: Bool { viewModel.travelConfig.enableNightShiftTab }

    private var shortScheduledOnsiteUnitName: String {
        let u = viewModel.scheduledOnsiteUnit.trimmingCharacters(in: .whitespacesAndNewlines)
        if u == "ONSITE_CHUNG" || u == "ONSITE" { return "Điểm bán theo lịch" }
        return u
            .replacingOccurrences(of: "^\\d+\\s*-\\s*", with: "", options: .regularExpression)
            .replacingOccurrences(of: "^Co\\.opmart\\s+", with: "CM ", options: [.regularExpression, .caseInsensitive])
    }

    @ViewBuilder
    private var compactShiftBar: some View {
        let showOnsiteOnly = viewModel.isScheduledOnsiteToday && !viewModel.scheduledOnsiteUnit.isEmpty && !isOffDayBlocked && !effectiveExtraDutyOn
        if showOnsiteOnly {
            let badge = viewModel.scheduledOnsiteShiftLabel.isEmpty
                ? (viewModel.scheduledShiftCode.uppercased() == "C" ? "C-Onsite" : "S-Onsite")
                : viewModel.scheduledOnsiteShiftLabel
            let accent = badge.uppercased().hasPrefix("C") ? Color(hex: "#0284C7") : Color(hex: "#0D9488")
            let checkedInHub = viewModel.todayRecord?.isCheckedIn == true
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("🛵 \(badge) • \(shortScheduledOnsiteUnitName)")
                        .font(.system(size: 12.5, weight: .heavy))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Text(checkedInHub ? "Đã Check-in Hub • Theo dõi km GPS di chuyển Onsite bên dưới" : "Bắt buộc Check-in tại Hub trước • Không được đi thẳng từ nhà")
                        .font(.system(size: 10))
                        .foregroundColor(Color.white.opacity(0.9))
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Text("THEO LỊCH")
                    .font(.system(size: 9.5, weight: .black))
                    .foregroundColor(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.22))
                    .cornerRadius(7)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(accent)
            .cornerRadius(12)
        } else if viewModel.isScheduledOffDay {
            let schedUp = viewModel.scheduledShiftCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let isHol = ShiftCode.isHolidayWork(schedUp) || schedUp == "NL" || schedUp == "LE"
            let shortCode = ShiftCode.shortLabel(schedUp).isEmpty ? schedUp : ShiftCode.shortLabel(schedUp)
            let otStart = viewModel.approvedOtStartTimeToday.isEmpty
                ? (["SL", "S-LE", "S-LỄ"].contains(schedUp) ? "07:30" : (["CL", "C-LE", "C-LỄ"].contains(schedUp) ? "13:30" : "08:00"))
                : viewModel.approvedOtStartTimeToday
            let checkedInOt = viewModel.todayRecord?.isCheckedIn == true
            let cardBg: Color = {
                if effectiveExtraDutyOn && isHol { return Color(hex: "#BE123C") }
                if effectiveExtraDutyOn { return Color(hex: "#EA580C") }
                if viewModel.hasApprovedOtToday && isHol { return Color(hex: "#9F1239") }
                if viewModel.hasApprovedOtToday { return Color(hex: "#D97706") }
                return Color(hex: "#475569")
            }()
            let cardTitle: String = {
                if effectiveExtraDutyOn && isHol { return "🎉 OT Lễ (\(shortCode) • ×3.0) • \(otStart) (+\(viewModel.approvedOtHoursToday)h)" }
                if effectiveExtraDutyOn { return "⚡ OT Tăng cường (\(shortCode) • ×2.0) • \(otStart) (+\(viewModel.approvedOtHoursToday)h)" }
                if viewModel.hasApprovedOtToday && isHol { return "🎉 Trực Lễ (\(shortCode) • ×3.0) • OT duyệt +\(viewModel.approvedOtHoursToday)h" }
                if viewModel.hasApprovedOtToday { return "⚡ Ngày nghỉ (\(shortCode)) • OT duyệt +\(viewModel.approvedOtHoursToday)h" }
                return isHol ? "🔒 Lịch Trực Lễ (\(shortCode)) — Chưa có Phiếu OT Lễ" : "🔒 Lịch NGHỈ (\(shortCode)) — Không có ca thường"
            }()
            let cardSub: String = {
                if checkedInOt { return "Đã chấm công OT • Hệ thống tự ghi nhận vào Bảng OT Mẫu 3" }
                if effectiveExtraDutyOn { return "Đã mở khóa chấm công OT • Bấm nút Vào ca bên dưới" }
                if viewModel.hasApprovedOtToday && isOtWindowOpenNow { return "Gạt bật 'Trực tăng cường' bên dưới để chấm công OT" }
                if viewModel.hasApprovedOtToday { return "Mở khóa lúc \(otUnlockTimeLabel) (trước \(viewModel.approvedOtUnlockLeadMinutes)p giờ OT \(otStart))" }
                return "Liên hệ Trưởng cụm lập & chờ Lãnh đạo duyệt phiếu OT để mở khóa"
            }()
            let cardBadge: String = {
                if effectiveExtraDutyOn && isHol { return "OT LỄ 300%" }
                if effectiveExtraDutyOn { return "ĐÃ BẬT OT" }
                if viewModel.hasApprovedOtToday { return "ĐÃ DUYỆT OT" }
                return "CHỜ OT"
            }()
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(cardTitle)
                        .font(.system(size: 12, weight: .heavy))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Text(cardSub)
                        .font(.system(size: 10))
                        .foregroundColor(Color.white.opacity(0.92))
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Text(cardBadge)
                    .font(.system(size: 9.5, weight: .black))
                    .foregroundColor(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.22))
                    .cornerRadius(7)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(cardBg)
            .cornerRadius(12)
        } else {
            let isSatHalfDay = viewModel.scheduledShiftCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "T7" || viewModel.selectedShiftType == "T7"
            let pills: [(code: String, label: String, color: Color)] = {
                var arr: [(code: String, label: String, color: Color)] = [
                    isSatHalfDay ? ("T7", "Sáng T7", Color(hex: "#EC4899")) : ("HC", "Hành chính", Color(hex: "#059669")),
                    ("SHIFT_1", "Ca 1", Color(hex: "#D97706")),
                    ("SHIFT_2", "Ca 2", Color(hex: "#2563EB"))
                ]
                let activeShiftUpper = (viewModel.todayRecord?.shiftType ?? "").uppercased()
                let isActiveNight = viewModel.todayRecord?.isCheckedIn == true &&
                    viewModel.todayRecord?.isCheckedOut != true &&
                    (activeShiftUpper == "NIGHT" || activeShiftUpper == "SHIFT_3")
                let schedUpper = viewModel.scheduledShiftCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                let isScheduledNight = ["D", "Đ", "NIGHT", "CA3", "SHIFT_3"].contains(schedUpper)
                if showNightShiftTab || isActiveNight || isScheduledNight {
                    arr.append(("NIGHT", "Ca 3", Color(hex: "#7C3AED")))
                }
                return arr
            }()
            HStack(spacing: 6) {
                ForEach(pills, id: \.code) { p in
                    let isSelected = !isOffDayBlocked && (viewModel.selectedShiftType == p.code || (p.code == "HC" && viewModel.selectedShiftType == "DAY"))
                    let allowed = isShiftAllowed(p.code)
                    let isExtraShift = allowed && scheduledPrimaryShift != nil && p.code != scheduledPrimaryShift
                    Button(action: {
                        if viewModel.isSubmitting { return }
                        if allowed {
                            viewModel.selectedShiftType = p.code
                        } else {
                            shiftGuardNotice = shiftBlockedReason(p.code)
                        }
                    }) {
                        HStack(spacing: 3) {
                            if !allowed {
                                Image(systemName: "lock.fill")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundColor(Color.appTextSecondary)
                            }
                            Text(p.label)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(isSelected ? .white : (allowed ? Color.appTextPrimary : Color.appTextSecondary))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background(isSelected ? (isExtraShift ? Color(hex: "#EA580C") : p.color) : Color.appSurface)
                        .cornerRadius(10)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(isSelected ? (isExtraShift ? Color(hex: "#EA580C") : p.color) : Color.appCardBorder, lineWidth: 1)
                        )
                        .opacity(allowed ? 1.0 : 0.45)
                    }
                }
            }
        }
    }

    private var heroPunchButtonSection: some View {
        let isCheckedIn = viewModel.todayRecord?.isCheckedIn == true
        let isCheckedOut = viewModel.todayRecord?.isCheckedOut == true
        let isOnDutyNow = isCheckedIn && !isCheckedOut

        let primaryColor: Color = isOffDayBlocked ? Color(hex: "#94A3B8") :
            (isCheckedOut ? Color(hex: "#16A34A") :
                (isOnDutyNow ? Color(hex: "#2563EB") :
                    (isReinforcementSelection ? Color(hex: "#EA580C") :
                        (viewModel.selectedShiftType == "T7" ? Color(hex: "#EC4899") :
                            (viewModel.selectedShiftType == "NIGHT" ? Color(hex: "#7C3AED") : Color(hex: "#10B981"))))))
        let secondaryColor: Color = isOffDayBlocked ? Color(hex: "#64748B") :
            (isCheckedOut ? Color(hex: "#15803D") :
                (isOnDutyNow ? Color(hex: "#1D4ED8") :
                    (isReinforcementSelection ? Color(hex: "#C2410C") :
                        (viewModel.selectedShiftType == "T7" ? Color(hex: "#DB2777") :
                            (viewModel.selectedShiftType == "NIGHT" ? Color(hex: "#5B21B6") : Color(hex: "#059669"))))))
        let (inTime, outTime) = activeShiftTimes

        return VStack(spacing: 8) {
            ZStack {
                if !isCheckedOut && !isOffDayBlocked {
                    Circle()
                        .fill(primaryColor.opacity(isPulsing ? 0.06 : 0.26))
                        .frame(width: 170, height: 170)
                        .scaleEffect(isPulsing ? 1.12 : 1.0)
                        .animation(
                            isPulsing ? .easeInOut(duration: 1.6).repeatForever(autoreverses: true) : nil,
                            value: isPulsing
                        )
                }

                Circle()
                    .fill(primaryColor.opacity(0.14))
                    .frame(width: 158, height: 158)

                Button(action: {
                    if isOffDayBlocked {
                        shiftGuardNotice = shiftBlockedReason(viewModel.selectedShiftType)
                    } else if isCheckedOut {
                        onNavigateToHistory?()
                    } else if isOnDutyNow {
                        let isOtActiveShift = viewModel.selectedShiftType.uppercased() == "OT" || (viewModel.todayRecord?.shiftType.uppercased() == "OT")
                        if isOtActiveShift {
                            viewModel.performCheckOut()
                            return
                        }
                        var vnCal = Calendar(identifier: .gregorian)
                        vnCal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
                        let nowDate = Date()
                        let inDate: Date = {
                            if let ci = viewModel.todayRecord?.checkInTime, ci > 0 {
                                return Date(timeIntervalSince1970: Double(ci) / 1000.0)
                            }
                            return nowDate
                        }()
                        let parts = outTime.split(separator: ":")
                        let cfgHour = parts.count > 0 ? (Int(parts[0]) ?? 17) : 17
                        let cfgMin = parts.count > 1 ? (Int(parts[1]) ?? 0) : 0
                        let isNight = viewModel.selectedShiftType == "NIGHT" || viewModel.selectedShiftType == "SHIFT_3"
                        var comps = vnCal.dateComponents([.year, .month, .day], from: inDate)
                        comps.hour = cfgHour
                        comps.minute = cfgMin
                        comps.second = 0
                        var shiftEndDate = vnCal.date(from: comps) ?? nowDate
                        if isNight && vnCal.component(.hour, from: inDate) >= 18 {
                            shiftEndDate = vnCal.date(byAdding: .day, value: 1, to: shiftEndDate) ?? shiftEndDate
                        }
                        let minsEarly = Int(shiftEndDate.timeIntervalSince(nowDate) / 60.0)
                        if minsEarly > 0 {
                            earlyCheckoutMinutes = minsEarly
                            earlyCheckoutReason = ""
                            showEarlyCheckoutSheet = true
                        } else {
                            viewModel.performCheckOut()
                        }
                    } else if !isShiftAllowed(viewModel.selectedShiftType) {
                        shiftGuardNotice = shiftBlockedReason(viewModel.selectedShiftType)
                    } else {
                        viewModel.performCheckIn()
                    }
                }) {
                    ZStack {
                        Circle()
                            .fill(LinearGradient(colors: [primaryColor, secondaryColor], startPoint: .top, endPoint: .bottom))
                            .frame(width: 140, height: 140)
                            .shadow(color: primaryColor.opacity(isOffDayBlocked ? 0.15 : 0.35), radius: 10, y: 5)

                        if viewModel.isSubmitting {
                            ProgressView().tint(.white).scaleEffect(1.2)
                        } else {
                            VStack(spacing: 4) {
                                Image(systemName: isOffDayBlocked ? "calendar.badge.exclamationmark" : (isCheckedOut ? "checkmark.circle.fill" : (isOnDutyNow ? "rectangle.portrait.and.arrow.right" : (isReinforcementSelection ? "bolt.fill" : (viewModel.selectedShiftType == "NIGHT" ? "moon.stars.fill" : "arrow.right.to.line")))))
                                    .font(.system(size: 26, weight: .bold))
                                    .foregroundColor(.white)

                                Text(isOffDayBlocked ? "NGÀY NGHỈ" : (isCheckedOut ? "HOÀN TẤT" : (isOnDutyNow ? "TAN CA" : (isReinforcementSelection ? "TĂNG CƯỜNG" : "VÀO CA"))))
                                    .font(.system(size: (isOffDayBlocked || isReinforcementSelection) ? 15.5 : 18, weight: .black))
                                    .foregroundColor(.white)
                                    .tracking(0.6)

                                Text(isOffDayBlocked ? "Bật tăng cường" : (isCheckedOut ? (viewModel.todayRecord?.workHoursFormatted ?? "") : "\(inTime) – \(outTime)"))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(Color.white.opacity(0.9))
                            }
                        }
                    }
                }
                .disabled(viewModel.isSubmitting)
            }
            .frame(height: 178)

            HStack(spacing: 8) {
                Text(
                    isOffDayBlocked ? "Đang nghỉ theo lịch • Gạt nút bên dưới nếu tăng cường" :
                    (isCheckedOut ? "Ca \(activeShiftShortLabel) đã hoàn thành" :
                    (isOnDutyNow ? "Đang làm \(activeShiftShortLabel) • Chạm để tan ca" :
                    (isReinforcementSelection ? "Tăng cường \(activeShiftShortLabel) • Chạm để vào ca" : "Chạm để vào ca \(activeShiftShortLabel)")))
                )
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(isOffDayBlocked ? Color(hex: "#B45309") : Color.appTextSecondary)
                .lineLimit(1)

                Button(action: { showNoteSheet = true }) {
                    HStack(spacing: 4) {
                        Image(systemName: "square.and.pencil")
                            .font(.system(size: 11, weight: .bold))
                        Text(viewModel.noteInput.isEmpty ? "Ghi chú" : "Có ghi chú")
                            .font(.system(size: 10.5, weight: .bold))
                    }
                    .foregroundColor(viewModel.noteInput.isEmpty ? Color.appTextSecondary : Color(hex: "#F40266"))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(viewModel.noteInput.isEmpty ? Color.appSurface : Color(hex: "#F40266").opacity(0.14))
                    .overlay(Capsule().stroke(viewModel.noteInput.isEmpty ? Color.appCardBorder : Color(hex: "#F40266"), lineWidth: 1))
                    .clipShape(Capsule())
                }
            }

            // ── XIN VẮNG TẠM TRONG CA (tách riêng với nút Tan ca) ──
            let isOnTempLeaveNow = viewModel.todayRecord?.isOnTempLeave == true
            let isTempLeavePending = viewModel.todayRecord?.tempLeaveStatus.uppercased() == "PENDING"

            if isOnDutyNow && !isCheckedOut && !isOnTempLeaveNow {
                Button(action: {
                    tempLeaveDuration = 60
                    tempLeaveReason = ""
                    showTempLeaveSheet = true
                }) {
                    Text(isTempLeavePending ? "⏳ Đang chờ duyệt xin vắng tạm..." : "⏸️ Xin vắng tạm (trong ca)")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(isTempLeavePending ? Color(hex: "#B45309") : Color(hex: "#6D28D9"))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(isTempLeavePending ? Color(hex: "#FEF3C7") : Color(hex: "#F5F3FF"))
                        .overlay(Capsule().stroke(isTempLeavePending ? Color(hex: "#F59E0B") : Color(hex: "#7C3AED"), lineWidth: 1))
                        .clipShape(Capsule())
                }
                .disabled(viewModel.isTempLeaveBusy || isTempLeavePending)
                .padding(.top, 4)
            }

            if isOnTempLeaveNow && !isCheckedOut {
                VStack(spacing: 6) {
                    Text("⏸️ Đang vắng tạm (\(viewModel.todayRecord?.tempLeaveApprovedMinutes ?? 60)p) — Tạm ngưng điều phối phiếu")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(Color(hex: "#5B21B6"))
                        .multilineTextAlignment(.center)
                    HStack(spacing: 8) {
                        Button(action: { viewModel.returnFromTempLeave() }) {
                            Text("▶️ Quay lại làm việc")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(Color(hex: "#059669"))
                                .cornerRadius(10)
                        }
                        .disabled(viewModel.isTempLeaveBusy)

                        Button(action: {
                            convertEarlyReason = ""
                            showConvertEarlySheet = true
                        }) {
                            Text("⏹️ Chốt tan ca sớm")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(Color(hex: "#BE123C"))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(Color(hex: "#FFF1F2"))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: "#E11D48"), lineWidth: 1))
                                .cornerRadius(10)
                        }
                        .disabled(viewModel.isTempLeaveBusy)
                    }
                }
                .padding(10)
                .background(Color(hex: "#F5F3FF"))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(hex: "#C4B5FD"), lineWidth: 1))
                .cornerRadius(12)
                .padding(.top, 4)
            }

            // Nút "Xin quay lại ca" — CHỈ hiển thị khi KTV đã xin vắng / tan ca sớm hôm nay
            let canRequestRestoreEarly = isCheckedOut && (
                (viewModel.todayRecord?.checkOutStatus.uppercased() == "EARLY") ||
                (viewModel.todayRecord?.note.localizedCaseInsensitiveContains("Về sớm") == true)
            )
            if canRequestRestoreEarly {
                Button(action: { viewModel.requestRestoreShift() }) {
                    Text(
                        viewModel.isRequestingRestore ? "Đang gửi thông báo quay lại..." :
                        (viewModel.restoreShiftRequested ? "⏳ Đã báo quay lại — Chờ Admin/Trưởng cụm khôi phục" : "🔄 Xin quay lại ca")
                    )
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(viewModel.restoreShiftRequested ? Color(hex: "#64748B") : Color(hex: "#2563EB"))
                    .cornerRadius(12)
                }
                .disabled(viewModel.isRequestingRestore || viewModel.restoreShiftRequested)
                .padding(.top, 4)
            }
        }
    }

    private var tempLeaveRequestSheetView: some View {
        NavigationView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Chọn thời gian dự kiến vắng mặt (Admin / Trưởng cụm xác nhận duyệt trước khi tạm ngưng phiếu):")
                    .font(.system(size: 12.5))
                    .foregroundColor(.secondary)
                HStack(spacing: 8) {
                    ForEach([30, 60, 90, 120], id: \.self) { mins in
                        Button(action: { tempLeaveDuration = mins }) {
                            Text("\(mins)p")
                                .font(.system(size: 13, weight: .bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(tempLeaveDuration == mins ? Color(hex: "#7C3AED") : Color(hex: "#F1F5F9"))
                                .foregroundColor(tempLeaveDuration == mins ? .white : Color(hex: "#334155"))
                                .cornerRadius(8)
                        }
                    }
                }
                TextField("Nhập lý do xin vắng tạm (*)", text: $tempLeaveReason)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                Spacer()
            }
            .padding()
            .navigationTitle("⏸️ Xin vắng tạm")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { showTempLeaveSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Gửi yêu cầu") {
                        let r = tempLeaveReason.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !r.isEmpty {
                            showTempLeaveSheet = false
                            viewModel.requestTempLeave(durationMinutes: tempLeaveDuration, reason: r)
                        }
                    }
                    .disabled(tempLeaveReason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private var convertEarlyCheckoutSheetView: some View {
        NavigationView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Hệ thống sẽ chốt giờ tan ca đúng từ mốc bắt đầu vắng tạm (không tính giờ vắng) và ghi rõ trong báo cáo chấm công.")
                    .font(.system(size: 12.5))
                    .foregroundColor(Color(hex: "#BE123C"))
                TextField("Nhập lý do đột xuất không thể quay lại (*)", text: $convertEarlyReason)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                Spacer()
            }
            .padding()
            .navigationTitle("⏹️ Chốt tan ca sớm")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { showConvertEarlySheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xác nhận chốt") {
                        let r = convertEarlyReason.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !r.isEmpty {
                            showConvertEarlySheet = false
                            viewModel.convertTempLeaveToEarlyCheckout(reason: r)
                        }
                    }
                    .disabled(convertEarlyReason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func compactTicketReturnHubCard(_ trip: AttendanceViewModel.ActiveTicketReturnTrip) -> some View {
        let codeDisp = trip.ticketCode.isEmpty ? String(trip.ticketId.suffix(6)) : trip.ticketCode
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(String(format: "🏠 Đang về Hub từ #%@ • %.1f km", codeDisp, trip.rawKm))
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundColor(Color(hex: "#2563EB"))
                    .lineLimit(1)
                Text(String(format: "Chuẩn ~%.1f km • Tự chốt 2 chiều khi vào vùng Hub (≤%dm)", trip.roadKm, Int(viewModel.effectiveGeofenceRadius)))
                    .font(.system(size: 9.5))
                    .foregroundColor(Color.appTextSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button(action: { viewModel.confirmActiveTicketReturnArrivedHub() }) {
                Text(viewModel.isTicketReturnBusy ? "..." : "✓ Đã về Hub")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color(hex: "#2563EB"))
                    .cornerRadius(8)
            }
            .disabled(viewModel.isTicketReturnBusy)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color(hex: "#2563EB").opacity(0.11))
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(hex: "#2563EB"), lineWidth: 1))
    }

    private var compactOnsiteTripCard: some View {
        let trip = viewModel.activeOnsiteTrip
        let status = trip?.tripStatus ?? "READY"
        let accent: Color = {
            switch status {
            case "RETURNED_TO_HUB": return Color(hex: "#10B981")
            case "ARRIVED_ONSITE": return Color(hex: "#0D9488")
            case "EN_ROUTE_TO_ONSITE", "RETURNING_TO_HUB": return Color(hex: "#2563EB")
            default: return Color(hex: "#0F766E")
            }
        }()
        let titleText: String = {
            switch status {
            case "EN_ROUTE_TO_ONSITE": return "🛵 Đang đi Onsite: \(shortScheduledOnsiteUnitName)"
            case "ARRIVED_ONSITE": return String(format: "✅ Đã chốt lượt đi: %.1f km (1 chiều)", trip?.outboundLockedKm ?? 0)
            case "RETURNING_TO_HUB": return String(format: "🏠 Đang quay về Hub (Đi %.1f km)", trip?.outboundLockedKm ?? 0)
            case "RETURNED_TO_HUB": return String(format: "✅ Hoàn tất 2 chiều: %.1f km", trip?.distanceKm ?? 0)
            default: return "🛵 Sẵn sàng đi Onsite: \(shortScheduledOnsiteUnitName)"
            }
        }()
        let subText: String = {
            switch status {
            case "EN_ROUTE_TO_ONSITE": return String(format: "Thực đo %.1f km • Chuẩn %.1f km • Tự chốt ≤%dm", trip?.outboundRawKm ?? 0, trip?.outboundRoadKm ?? 0, Int(viewModel.travelConfig.arrivalRadiusMeters))
            case "ARRIVED_ONSITE":
                if trip?.isManuallyAdjusted == true {
                    let r = (trip?.adjustReason ?? "").isEmpty ? "" : " (\(trip!.adjustReason))"
                    return String(format: "✏️ QL đã điều chỉnh: %.1f km%@", trip?.distanceKm ?? 0, r)
                }
                let capPrefix = (trip?.outboundExceededCap == true) ? "⚠️ Trần +20% • " : ""
                return "\(capPrefix)Bấm 'Về Hub' nếu quay lại Hub (tính 2 chiều)"
            case "RETURNING_TO_HUB": return String(format: "Chiều về %.1f km • Tự chốt 2 chiều khi vào Hub", trip?.returnRawKm ?? 0)
            case "RETURNED_TO_HUB":
                if trip?.isManuallyAdjusted == true {
                    let r = (trip?.adjustReason ?? "").isEmpty ? "" : " (\(trip!.adjustReason))"
                    return String(format: "✏️ QL đã điều chỉnh: %.1f km%@", trip?.distanceKm ?? 0, r)
                }
                return String(format: "Đi %.1f + Về %.1f km • Đã mở điều phối", trip?.outboundLockedKm ?? 0, trip?.returnLockedKm ?? 0)
            default: return "Đã Check-in Hub • Bấm bắt đầu để đo km GPS thực tế"
            }
        }()
        let btnText: String = {
            switch status {
            case "EN_ROUTE_TO_ONSITE": return "📍 Đã đến"
            case "ARRIVED_ONSITE": return "🏠 Về Hub"
            case "RETURNING_TO_HUB": return "✓ Về tới Hub"
            default: return "▶ Bắt đầu đi"
            }
        }()
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(titleText)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundColor(accent)
                    .lineLimit(1)
                Text(subText)
                    .font(.system(size: 9.5))
                    .foregroundColor(Color.appTextSecondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 4)
            if status != "RETURNED_TO_HUB" {
                HStack(spacing: 5) {
                    if trip != nil && (status == "EN_ROUTE_TO_ONSITE" || status == "RETURNING_TO_HUB") {
                        Button(action: { viewModel.showOnsiteNavMap = true }) {
                            Image(systemName: "location.north.line.fill")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(accent)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(accent, lineWidth: 1))
                        }
                    }
                    Button(action: {
                        switch status {
                        case "EN_ROUTE_TO_ONSITE": viewModel.arriveOnsiteTrip()
                        case "ARRIVED_ONSITE": viewModel.startReturnFromOnsiteToHub()
                        case "RETURNING_TO_HUB": viewModel.confirmArrivedHubFromOnsite()
                        default: viewModel.startOnsiteTrip()
                        }
                    }) {
                        Text(viewModel.isOnsiteTripBusy ? "..." : btnText)
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(accent)
                            .cornerRadius(8)
                    }
                    .disabled(viewModel.isOnsiteTripBusy)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if trip != nil { viewModel.showOnsiteNavMap = true }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(accent.opacity(0.12))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(accent, lineWidth: 1)
        )
    }

    private var compactOnsiteReturnBar: some View {
        let shortOnsite: String = {
            if viewModel.todayOnsiteUnit == "ONSITE" { return "Tại điểm bán" }
            return viewModel.todayOnsiteUnit
                .replacingOccurrences(of: "^\\d+\\s*-\\s*", with: "", options: .regularExpression)
                .replacingOccurrences(of: "^Co\\.opmart\\s+", with: "CM ", options: [.regularExpression, .caseInsensitive])
        }()
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(viewModel.onsiteReturnedToday ? "✅ Đã xong Onsite • Về Hub" : "📍 Đang Onsite: \(shortOnsite)")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundColor(viewModel.onsiteReturnedToday ? Color(hex: "#10B981") : Color(hex: "#14B8A6"))
                    .lineLimit(1)
                Text(viewModel.onsiteReturnedToday ? "Đã mở lại điều phối ticket tự động" : "Tạm ngưng nhận ticket tự động • Bấm khi về Hub")
                    .font(.system(size: 9.5))
                    .foregroundColor(Color.appTextSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if !viewModel.onsiteReturnedToday {
                Button(action: { viewModel.returnFromOnsiteToHub(undo: false) }) {
                    Text(viewModel.isReturningToHub ? "..." : "🏠 Về Hub")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color(hex: "#059669"))
                        .cornerRadius(8)
                }
                .disabled(viewModel.isReturningToHub)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background((viewModel.onsiteReturnedToday ? Color(hex: "#10B981") : Color(hex: "#14B8A6")).opacity(0.14))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(viewModel.onsiteReturnedToday ? Color(hex: "#10B981") : Color(hex: "#14B8A6"), lineWidth: 1)
        )
    }

    private var compactOnDutyBar: some View {
        let isOnDutyNow = viewModel.todayRecord?.isCheckedIn == true && viewModel.todayRecord?.isCheckedOut != true
        let hasOt = viewModel.hasApprovedOtToday
        let otUnlocked = isOtWindowOpenNow
        let switchChecked = isOnDutyNow ? true : effectiveExtraDutyOn
        let switchEnabled = !isOnDutyNow && !viewModel.isSubmitting && hasOt && otUnlocked

        let friendlyShift: String = {
            switch viewModel.selectedShiftType {
            case "HC": return "Hành chính"
            case "SHIFT_1": return "Ca 1"
            case "SHIFT_2": return "Ca 2"
            case "NIGHT": return "Ca 3"
            default: return viewModel.selectedShiftType
            }
        }()

        let titleText: String = {
            if isOnDutyNow { return "Trực ca / Nhận việc 🔒" }
            if hasOt && !otUnlocked { return "🔒 Lịch OT (+\(viewModel.approvedOtHoursToday)h • từ \(viewModel.approvedOtStartTimeToday))" }
            if hasOt { return "⚡ Trực tăng cường (+\(viewModel.approvedOtHoursToday)h đã duyệt)" }
            return "Trực tăng cường ngoài giờ 🔒"
        }()

        let subtitleText: String = {
            if isOnDutyNow { return "Tự động bật trong ca \(friendlyShift)" }
            if !hasOt { return "Chưa có lịch OT được duyệt hôm nay • Liên hệ Trưởng cụm" }
            if !otUnlocked { return "Chưa tới giờ OT • Mở khóa Check-in từ \(otUnlockTimeLabel) (trước \(viewModel.approvedOtUnlockLeadMinutes)p)" }
            let loc = viewModel.approvedOtLocationToday.isEmpty ? "theo lịch duyệt" : viewModel.approvedOtLocationToday
            if effectiveExtraDutyOn { return "⚡ Đã bật • Bấm TĂNG CƯỜNG để Check-in (\(loc))" }
            let prefix = viewModel.approvedOtStartTimeToday.isEmpty ? "" : "Từ \(viewModel.approvedOtStartTimeToday) • "
            return "\(prefix)\(loc)"
        }()

        return HStack(spacing: 8) {
            Image(systemName: switchChecked ? "headphones" : "headphones.circle")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(switchChecked ? (isOnDutyNow ? Color(hex: "#16A34A") : Color(hex: "#D97706")) : .gray)

            VStack(alignment: .leading, spacing: 1) {
                Text(titleText)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor((!isOnDutyNow && !hasOt) ? Color.gray : Color.appTextPrimary)
                    .lineLimit(1)
                Text(subtitleText)
                    .font(.system(size: 10))
                    .foregroundColor((!isOnDutyNow && hasOt) ? Color(hex: "#B45309") : Color.appTextSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Toggle("", isOn: Binding(
                get: { switchChecked },
                set: { newVal in
                    if switchEnabled {
                        if newVal {
                            showExtraDutyConfirmAlert = true
                        } else {
                            viewModel.setManualOnDuty(isOnDuty: false)
                        }
                    }
                }
            ))
            .labelsHidden()
            .scaleEffect(0.85)
            .tint(isOnDutyNow ? Color(hex: "#16A34A") : Color(hex: "#EAB308"))
            .disabled(!switchEnabled)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(
            switchChecked ? Color.dynamic(light: "#F0FDF4", dark: "#064E3B").opacity(0.45) : Color.appSurface
        )
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(switchChecked ? (isOnDutyNow ? Color(hex: "#16A34A") : Color(hex: "#EAB308")) : Color.appCardBorder, lineWidth: 1)
        )
        .opacity(switchEnabled ? 1.0 : 0.88)
    }

    private var compactFooterRow: some View {
        let isCheckedIn = viewModel.todayRecord?.isCheckedIn == true
        let isCheckedOut = viewModel.todayRecord?.isCheckedOut == true
        let isLateIn = isCheckedIn && (viewModel.todayRecord?.checkInStatus.uppercased() == "LATE")

        return HStack(spacing: 8) {
            Button(action: { onNavigateToHistory?() }) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 4) {
                        HStack(spacing: 5) {
                            ZStack {
                                Circle().fill(Color(hex: "#16A34A").opacity(0.14)).frame(width: 20, height: 20)
                                Image(systemName: "arrow.right.to.line")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundColor(Color(hex: "#16A34A"))
                            }
                            Text("Giờ vào")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(Color.appTextSecondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 2)
                        Text(isLateIn ? "Đi muộn" : (isCheckedIn ? "Đúng giờ" : "Hôm nay"))
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundColor(isLateIn ? Color(hex: "#B45309") : (isCheckedIn ? Color(hex: "#15803D") : Color.appTextSecondary))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(isLateIn ? Color(hex: "#FEF3C7") : (isCheckedIn ? Color(hex: "#DCFCE7") : Color(hex: "#F1F5F9")))
                            .cornerRadius(6)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    Text(isCheckedIn ? (viewModel.todayRecord?.checkInTimeFormatted ?? "--:--") : "--:--")
                        .font(.system(size: 16, weight: .heavy))
                        .foregroundColor(isCheckedIn ? Color(hex: "#15803D") : Color.appTextSecondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .background(Color.appSurface)
                .cornerRadius(14)
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(isCheckedIn ? Color(hex: "#16A34A").opacity(0.5) : Color.appCardBorder, lineWidth: 1)
                )
            }
            .frame(maxWidth: .infinity)
            .buttonStyle(.plain)

            Button(action: { onNavigateToHistory?() }) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 4) {
                        HStack(spacing: 5) {
                            ZStack {
                                Circle().fill(Color(hex: "#2563EB").opacity(0.14)).frame(width: 20, height: 20)
                                Image(systemName: "rectangle.portrait.and.arrow.right")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundColor(Color(hex: "#2563EB"))
                            }
                            Text("Giờ ra")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(Color.appTextSecondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 2)
                        Text("\(viewModel.totalMonthDays) công/tháng")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundColor(Color(hex: "#1D4ED8"))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color(hex: "#EFF6FF"))
                            .cornerRadius(6)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    HStack(alignment: .lastTextBaseline, spacing: 4) {
                        Text(isCheckedOut ? (viewModel.todayRecord?.checkOutTimeFormatted ?? "--:--") : "--:--")
                            .font(.system(size: 16, weight: .heavy))
                            .foregroundColor(isCheckedOut ? Color(hex: "#1D4ED8") : Color.appTextSecondary)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if isCheckedOut, let wh = viewModel.todayRecord?.workHoursFormatted, !wh.isEmpty {
                            Text(wh)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(Color(hex: "#2563EB"))
                                .lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .background(Color.appSurface)
                .cornerRadius(14)
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(isCheckedOut ? Color(hex: "#2563EB").opacity(0.5) : Color.appCardBorder, lineWidth: 1)
                )
            }
            .frame(maxWidth: .infinity)
            .buttonStyle(.plain)
        }
    }

    private var gpsDetailSheetView: some View {
        NavigationView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("📍 Địa chỉ GPS hiện tại")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.secondary)
                    Text(viewModel.currentAddress)
                        .font(.system(size: 14))
                }

                if viewModel.isGeofenceExempt {
                    Divider()
                    Text("🚗 Chế độ chấm công lưu động (Miễn khóa tọa độ GPS)\nBạn có thể điểm danh vào ca tại siêu thị/địa điểm phụ trách; vị trí GPS thực tế vẫn được ghi nhận vào báo cáo.")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundColor(Color(hex: "#0369A1"))
                } else if let dist = viewModel.distanceToWorkMeters {
                    Divider()
                    let maxR = viewModel.effectiveGeofenceRadius > 0 ? viewModel.effectiveGeofenceRadius : viewModel.travelConfig.geofenceRadiusMeters
                    let targetLabel = viewModel.nearestCheckInTargetName.isEmpty ? "Trụ sở công ty" : viewModel.nearestCheckInTargetName
                    Text(
                        viewModel.isWithinGeofence
                            ? "✅ Trong bán kính cho phép\nTrụ sở: \(targetLabel) (\(Int(dist))m / \(Int(maxR))m)"
                            : "⛔ Ngoài bán kính cho phép\nGần nhất: \(targetLabel) (\(Int(dist))m > \(Int(maxR))m)"
                    )
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(viewModel.isWithinGeofence ? Color(hex: "#15803D") : Color(hex: "#DC2626"))
                }

                Divider()
                Text("🏛️ Phòng ban: \(viewModel.userDeptName.isEmpty ? (viewModel.userDeptId.isEmpty ? "—" : viewModel.userDeptId) : viewModel.userDeptName)")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                Text("🏬 Đơn vị: \(viewModel.userDonVi.isEmpty ? "—" : viewModel.userDonVi)")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)

                Spacer()

                Button(action: {
                    viewModel.refreshLocation()
                    showGpsDetailSheet = false
                }) {
                    Text("Làm mới tọa độ GPS")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color(hex: "#F40266"))
                        .cornerRadius(12)
                }
            }
            .padding(20)
            .navigationTitle("Chi tiết định vị GPS")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Đóng") { showGpsDetailSheet = false }
                }
            }
        }
    }

    private var earlyCheckoutWarningSheetView: some View {
        let (_, outTime) = activeShiftTimes
        let hrs = earlyCheckoutMinutes / 60
        let mins = earlyCheckoutMinutes % 60
        let earlyStr = hrs > 0 ? "\(hrs) giờ \(mins) phút" : "\(mins) phút"

        return NavigationView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 26))
                        .foregroundColor(Color(hex: "#D97706"))
                    Text("Chưa đến giờ tan ca quy định (\(outTime) — sớm hơn \(earlyStr)). Nếu xác nhận, hệ thống sẽ ghi nhận Về sớm vào báo cáo chấm công.")
                        .font(.system(size: 13.5))
                        .foregroundColor(Color.appTextPrimary)
                }
                .padding(12)
                .background(Color(hex: "#FEF3C7"))
                .cornerRadius(12)

                Text("Lý do về sớm (tùy chọn)")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(.secondary)

                TextField("vd: Xin phép trưởng cụm, có việc đột xuất...", text: $earlyCheckoutReason)
                    .padding(12)
                    .background(Color.appSurface)
                    .cornerRadius(10)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.appCardBorder, lineWidth: 1))

                Spacer()

                HStack(spacing: 10) {
                    Button(action: { showEarlyCheckoutSheet = false }) {
                        Text("Hủy (Ở lại ca)")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(Color(hex: "#002A8F"))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.appSurface)
                            .cornerRadius(12)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.appCardBorder, lineWidth: 1))
                    }

                    Button(action: {
                        let reason = earlyCheckoutReason.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !reason.isEmpty {
                            let existing = viewModel.noteInput.trimmingCharacters(in: .whitespacesAndNewlines)
                            viewModel.noteInput = existing.isEmpty ? "[Về sớm: \(reason)]" : "\(existing) [Về sớm: \(reason)]"
                        }
                        showEarlyCheckoutSheet = false
                        viewModel.performCheckOut()
                    }) {
                        Text("Xác nhận Tan ca sớm")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color(hex: "#D97706"))
                            .cornerRadius(12)
                    }
                }
            }
            .padding(20)
            .navigationTitle("Cảnh báo Tan ca sớm")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var noteEditorSheetView: some View {
        NavigationView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Ghi chú cho ca làm việc (tùy chọn)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.secondary)

                TextField("vd: Đi công tác / Sửa máy tại chi nhánh...", text: $viewModel.noteInput)
                    .padding(12)
                    .background(Color.appSurface)
                    .cornerRadius(10)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.appCardBorder, lineWidth: 1))

                Spacer()
            }
            .padding(20)
            .navigationTitle("Ghi chú điểm danh")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    if !viewModel.noteInput.isEmpty {
                        Button("Xóa", role: .destructive) {
                            viewModel.noteInput = ""
                            showNoteSheet = false
                        }
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: { showNoteSheet = false }) {
                        Text("Xong").fontWeight(.bold)
                    }
                }
            }
        }
    }

    // MARK: - 1. CLOCK & EMPLOYEE CARD (XANH ĐẬM #002A8F)
    private var clockAndEmployeeCard: some View {
        VStack(spacing: 10) {
            // Đồng hồ số lớn & Ngày tháng + Nút GPS
            ZStack(alignment: .topTrailing) {
                LiveIosAttendanceClockView(
                    fontSize: 36,
                    dateFontSize: 12,
                    scheduledShiftCode: "",
                    isScheduledOffDay: false
                )
                .frame(maxWidth: .infinity)

                // Nút GPS Hồng Rực Rỡ (PrimaryPink #F40266)
                Button(action: {
                    viewModel.refreshLocation()
                    viewModel.fetchTravelExpenseConfig()
                    viewModel.fetchMyApprovedOtToday()
                    viewModel.fetchTodayAttendance()
                }) {
                    ZStack {
                        Circle()
                            .fill(Color(hex: "#F40266"))
                            .frame(width: 38, height: 38)
                            .shadow(color: Color.black.opacity(0.2), radius: 4, y: 2)

                        if viewModel.isLocating {
                            ProgressView()
                                .tint(.white)
                                .scaleEffect(0.8)
                        } else {
                            Image(systemName: "location.fill")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(.white)
                        }
                    }
                }
            }

            // Thông tin nhân viên (Nền kính mờ Color.white.opacity(0.18))
            HStack(spacing: 10) {
                // Avatar
                UserAvatarView(
                    avatarUrl: viewModel.user.avatarUrl,
                    size: 36,
                    borderColor: Color.white.opacity(0.8),
                    borderWidth: 1.5
                )

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(viewModel.userName.isEmpty ? viewModel.user.email : viewModel.userName)
                            .font(.system(size: 15.5, weight: .bold))
                            .foregroundColor(.white)
                            .lineLimit(1)

                        if !viewModel.userMnv.isEmpty {
                            Text("MNV: \(viewModel.userMnv)")
                                .font(.system(size: 10.5, weight: .black))
                                .foregroundColor(Color(hex: "#78350F"))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color(hex: "#FDE68A"))
                                .cornerRadius(4)
                        }
                    }

                    let roleDisplay: String = {
                        if viewModel.user.isSpecialist {
                            return "Chuyên viên"
                        } else if viewModel.user.isTechnician {
                            return "KTV"
                        }
                        switch viewModel.userRole.lowercased() {
                        case "admin": return "Quản trị viên (Admin)"
                        case "phongban", "quanly": return "Quản lý phòng ban"
                        case "helpdesk": return "HelpDesk"
                        case "kythuat", "technician", "ktv": return "KTV"
                        case "chuyenvien", "specialist": return "Chuyên viên"
                        default: return "Nhân viên"
                        }
                    }()

                    Text(roleDisplay)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Color(hex: "#FDE68A"))
                }

                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.18))
            .cornerRadius(10)

            // Hàng Phòng ban & Đơn vị
            HStack(spacing: 8) {
                // Phòng ban (Xanh dương nhạt)
                HStack {
                    let dText = viewModel.userDeptName.isEmpty ? (viewModel.userDeptId.isEmpty ? "Phòng ban" : viewModel.userDeptId) : viewModel.userDeptName
                    Text("🏛️ \(dText)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Color(hex: "#E0F2FE"))
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(hex: "#38BDF8").opacity(0.25))
                .cornerRadius(6)

                // Đơn vị (Hồng thương hiệu)
                HStack {
                    let uText = viewModel.userDonVi.isEmpty ? "Đơn vị" : viewModel.userDonVi
                    Text("🏬 \(uText)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.white)
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .background(Color(hex: "#F40266").opacity(0.85))
                .cornerRadius(6)
            }

            // Vị trí GPS hiện tại
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.system(size: 14))
                        .foregroundColor((!viewModel.isGeofenceExempt && viewModel.distanceToWorkMeters != nil && !viewModel.isWithinGeofence) ? Color(hex: "#EF4444") : Color(hex: "#38BDF8"))

                    Text(viewModel.currentAddress)
                        .font(.system(size: 11.5))
                        .foregroundColor(Color.white.opacity(0.95))
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer()
                }

                if viewModel.isGeofenceExempt {
                    Divider().background(Color.white.opacity(0.15))
                    Text("🚗 Chế độ chấm công lưu động • Miễn khóa tọa độ GPS")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(Color(hex: "#7DD3FC"))
                } else if let dist = viewModel.distanceToWorkMeters {
                    Divider().background(Color.white.opacity(0.15))
                    let maxR = viewModel.effectiveGeofenceRadius > 0 ? viewModel.effectiveGeofenceRadius : viewModel.travelConfig.geofenceRadiusMeters
                    let targetLabel = viewModel.nearestCheckInTargetName.isEmpty ? "Trụ sở công ty" : viewModel.nearestCheckInTargetName
                    if viewModel.isWithinGeofence {
                        Text("✅ Trong bán kính • \(targetLabel) (\(Int(dist))m / \(Int(maxR))m)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(Color(hex: "#4ADE80"))
                    } else {
                        Text("⛔ Ngoài bán kính • Gần nhất: \(targetLabel) (\(Int(dist))m > \(Int(maxR))m)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(Color(hex: "#F87171"))
                    }
                }
            }
            .frame(minHeight: 38, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.black.opacity(0.22))
            .cornerRadius(8)
        }
        .padding(16)
        .background(Color(hex: "#002A8F"))
        .cornerRadius(16)
        .shadow(color: Color.black.opacity(0.1), radius: 3, y: 2)
    }

    // MARK: - 2. SHIFT SELECTION CARD
    private var shiftSelectionCard: some View {
        VStack(spacing: 10) {
            let (activeInTime, activeOutTime): (String, String) = {
                switch viewModel.selectedShiftType {
                case "SHIFT_1": return (viewModel.travelConfig.shift1CheckInTime, viewModel.travelConfig.shift1CheckOutTime)
                case "SHIFT_2": return (viewModel.travelConfig.shift2CheckInTime, viewModel.travelConfig.shift2CheckOutTime)
                case "NIGHT", "SHIFT_3": return (viewModel.travelConfig.nightCheckInTime, viewModel.travelConfig.nightCheckOutTime)
                default: return (viewModel.travelConfig.standardCheckInTime, viewModel.travelConfig.standardCheckOutTime)
                }
            }()

            let activeShortName: String = {
                switch viewModel.selectedShiftType {
                case "SHIFT_1": return "Ca 1"
                case "SHIFT_2": return "Ca 2"
                case "NIGHT", "SHIFT_3": return "Ca 3"
                default: return "Hành chính"
                }
            }()

            // Banner Lịch Phân Ca Hôm Nay
            if !viewModel.scheduledShiftCode.isEmpty {
                if viewModel.isScheduledOffDay {
                    HStack(spacing: 8) {
                        Image(systemName: "calendar.badge.exclamationmark")
                            .font(.system(size: 20))
                            .foregroundColor(Color(hex: "#D97706"))

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Lịch phân ca hôm nay: \(viewModel.scheduledShiftLabel) (Mã: \(viewModel.scheduledShiftCode))")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(Color(hex: "#92400E"))

                            Text("Hôm nay là ngày nghỉ theo kế hoạch. Nếu bạn được điều động tăng ca / trực đột xuất, vui lòng chọn ca bên dưới để điểm danh.")
                                .font(.system(size: 11))
                                .foregroundColor(Color(hex: "#78350F"))
                        }
                    }
                    .padding(10)
                    .background(Color(hex: "#FEF3C7"))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#F59E0B"), lineWidth: 1))
                    .cornerRadius(8)
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: "calendar.badge.checkmark")
                            .font(.system(size: 18))
                            .foregroundColor(Color(hex: "#2563EB"))

                        Text("📅 Phân ca hôm nay: \(viewModel.scheduledShiftLabel) (Mã: \(viewModel.scheduledShiftCode)) — Đã tự chọn ca")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundColor(Color(hex: "#1D4ED8"))
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(hex: "#EFF6FF"))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#93C5FD"), lineWidth: 1))
                    .cornerRadius(8)
                }
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .font(.system(size: 18))
                        .foregroundColor(Color(hex: "#0284C7"))

                    VStack(alignment: .leading, spacing: 2) {
                        Text("💡 Chưa có lịch phân ca hôm nay")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(Color.appTextPrimary)

                        Text("Hệ thống đã tự động gợi ý ca theo giờ thực tế. Bạn có thể chọn lại ca bên dưới và bấm Điểm danh bình thường.")
                            .font(.system(size: 11))
                            .foregroundColor(Color.appTextSecondary)
                    }
                }
                .padding(10)
                .background(Color.appSurfaceVariant)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.appCardBorder, lineWidth: 1))
                .cornerRadius(8)
            }

            // Tiêu đề & Giờ ca đang chọn
            HStack {
                HStack(spacing: 5) {
                    Image(systemName: shiftIconName(viewModel.selectedShiftType))
                        .foregroundColor(shiftColor(viewModel.selectedShiftType))
                        .font(.system(size: 14))

                    Text("Chọn ca làm việc:")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Color.appTextPrimary)
                }

                Spacer()

                Text("\(activeShortName): \(activeInTime) - \(activeOutTime)")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(shiftColor(viewModel.selectedShiftType))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(shiftBadgeBg(viewModel.selectedShiftType))
                    .cornerRadius(6)
            }

            // Lưới 4 Ca (2 Hàng x 2 Cột)
            let shiftOptions: [(id: String, title: String, time: String, activeColor: Color)] = [
                ("HC", "☀️ Hành chính", "\(viewModel.travelConfig.standardCheckInTime) - \(viewModel.travelConfig.standardCheckOutTime)", Color(hex: "#059669")),
                ("SHIFT_1", "🌅 Ca 1 (Sáng)", "\(viewModel.travelConfig.shift1CheckInTime) - \(viewModel.travelConfig.shift1CheckOutTime)", Color(hex: "#D97706")),
                ("SHIFT_2", "🌇 Ca 2 (Chiều)", "\(viewModel.travelConfig.shift2CheckInTime) - \(viewModel.travelConfig.shift2CheckOutTime)", Color(hex: "#2563EB")),
                ("NIGHT", "🌙 Ca 3 (Đêm)", "\(viewModel.travelConfig.nightCheckInTime) - \(viewModel.travelConfig.nightCheckOutTime)", Color(hex: "#7C3AED"))
            ]

            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    shiftButtonView(item: shiftOptions[0])
                    shiftButtonView(item: shiftOptions[1])
                }
                HStack(spacing: 8) {
                    shiftButtonView(item: shiftOptions[2])
                    shiftButtonView(item: shiftOptions[3])
                }
            }
        }
        .padding(14)
        .background(Color.appSurface)
        .cornerRadius(14)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.appCardBorder, lineWidth: 1))
    }

    private func shiftButtonView(item: (id: String, title: String, time: String, activeColor: Color)) -> some View {
        let isSelected = viewModel.selectedShiftType == item.id || (item.id == "HC" && viewModel.selectedShiftType == "DAY")
        return Button(action: {
            viewModel.selectedShiftType = item.id
            viewModel.fetchTodayAttendance()
        }) {
            VStack(spacing: 2) {
                Text(item.title)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundColor(isSelected ? .white : Color.appTextPrimary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                Text(item.time)
                    .font(.system(size: 10))
                    .foregroundColor(isSelected ? Color.white.opacity(0.9) : Color.appTextSecondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background(isSelected ? item.activeColor : Color.appSurfaceVariant)
            .cornerRadius(10)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(isSelected ? item.activeColor : Color.appCardBorder, lineWidth: 1)
            )
        }
    }

    // MARK: - 3. ACTION CARDS (CHECK-IN / CHECK-OUT)
    private var actionCardsView: some View {
        let isCheckedIn = viewModel.todayRecord?.isCheckedIn == true
        let isCheckedOut = viewModel.todayRecord?.isCheckedOut == true
        let shiftLabel: String = {
            switch viewModel.selectedShiftType {
            case "SHIFT_1": return "CA 1"
            case "SHIFT_2": return "CA 2"
            case "NIGHT", "SHIFT_3": return "CA 3"
            default: return "HC"
            }
        }()

        return HStack(spacing: 10) {
            // Thẻ CHECK-IN
            VStack(spacing: 6) {
                ZStack {
                    Circle()
                        .fill(isCheckedIn ? Color(hex: "#16A34A") : (viewModel.selectedShiftType == "NIGHT" ? Color(hex: "#7C3AED").opacity(0.15) : Color(hex: "#F40266").opacity(0.12)))
                        .frame(width: 42, height: 42)

                    Image(systemName: viewModel.selectedShiftType == "NIGHT" ? "moon.stars.fill" : "arrow.right.to.line")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(isCheckedIn ? .white : (viewModel.selectedShiftType == "NIGHT" ? Color(hex: "#7C3AED") : Color(hex: "#F40266")))
                }

                Text("VÀO CA (\(shiftLabel))")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(Color.appTextPrimary)
                    .multilineTextAlignment(.center)

                Text(isCheckedIn ? (viewModel.todayRecord?.checkInTimeFormatted ?? "--:--") : "--:--")
                    .font(.system(size: 16, weight: .heavy))
                    .foregroundColor(isCheckedIn ? Color(hex: "#15803D") : .gray)

                if isCheckedIn {
                    let onTime = viewModel.todayRecord?.checkInStatus == "ON_TIME"
                    Text(onTime ? "✅ Đúng giờ" : "⚠️ Đi muộn")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(onTime ? Color(hex: "#15803D") : Color(hex: "#B45309"))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(onTime ? Color(hex: "#BBF7D0") : Color(hex: "#FDE68A"))
                        .cornerRadius(4)
                } else {
                    Button(action: {
                        viewModel.performCheckIn()
                    }) {
                        if viewModel.isSubmitting {
                            ProgressView().tint(.white).scaleEffect(0.8)
                        } else {
                            Text("Check-in")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.white)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(viewModel.selectedShiftType == "NIGHT" ? Color(hex: "#7C3AED") : Color(hex: "#10B981"))
                    .cornerRadius(8)
                    .disabled(viewModel.isSubmitting)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(isCheckedIn ? Color.dynamic(light: "#DCFCE7", dark: "#064E3B").opacity(0.35) : Color.appSurface)
            .cornerRadius(16)
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(isCheckedIn ? Color(hex: "#16A34A") : Color.appCardBorder, lineWidth: 1.5)
            )

            // Thẻ CHECK-OUT
            VStack(spacing: 6) {
                ZStack {
                    Circle()
                        .fill(isCheckedOut ? Color(hex: "#2563EB") : Color(hex: "#002A8F").opacity(0.1))
                        .frame(width: 42, height: 42)

                    Image(systemName: "arrow.right.from.line")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(isCheckedOut ? .white : Color.appPrimary)
                }

                Text("TAN CA (\(shiftLabel))")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(Color.appTextPrimary)
                    .multilineTextAlignment(.center)

                Text(isCheckedOut ? (viewModel.todayRecord?.checkOutTimeFormatted ?? "--:--") : "--:--")
                    .font(.system(size: 16, weight: .heavy))
                    .foregroundColor(isCheckedOut ? Color(hex: "#1D4ED8") : .gray)

                if isCheckedOut {
                    let early = viewModel.todayRecord?.checkOutStatus == "EARLY"
                    Text("⏱️ \(viewModel.todayRecord?.workHoursFormatted ?? "--")")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(early ? Color(hex: "#B45309") : Color(hex: "#1D4ED8"))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color(hex: "#DBEAFE"))
                        .cornerRadius(4)
                } else {
                    Button(action: {
                        viewModel.performCheckOut()
                    }) {
                        if viewModel.isSubmitting {
                            ProgressView().tint(.white).scaleEffect(0.8)
                        } else {
                            Text("Check-out")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.white)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(Color(hex: "#2563EB"))
                    .cornerRadius(8)
                    .disabled(viewModel.isSubmitting || !isCheckedIn)
                    .opacity(isCheckedIn ? 1.0 : 0.5)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(isCheckedOut ? Color.dynamic(light: "#EFF6FF", dark: "#1E3A8A").opacity(0.35) : Color.appSurface)
            .cornerRadius(16)
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(isCheckedOut ? Color(hex: "#2563EB") : Color.appCardBorder, lineWidth: 1.5)
            )
        }
    }

    // MARK: - 3b. ON-DUTY SWITCH CARD (ĐỒNG BỘ 1:1 ANDROID CÁCH 2)
    private var onDutySwitchCard: some View {
        let isCheckedIn = viewModel.todayRecord?.isCheckedIn == true && viewModel.todayRecord?.isCheckedOut != true
        let switchChecked = isCheckedIn ? true : viewModel.isOnDuty
        let switchEnabled = !isCheckedIn && !viewModel.isSubmitting

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                // Icon tròn
                ZStack {
                    Circle()
                        .fill(switchChecked ? (isCheckedIn ? Color(hex: "#16A34A").opacity(0.15) : Color(hex: "#EAB308").opacity(0.15)) : Color.gray.opacity(0.12))
                        .frame(width: 38, height: 38)

                    Image(systemName: switchChecked ? "headphones" : "headset.slash")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(switchChecked ? (isCheckedIn ? Color(hex: "#16A34A") : Color(hex: "#D97706")) : .gray)
                }

                VStack(alignment: .leading, spacing: 3) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Trực ca / Nhận việc")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(Color.appTextPrimary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)

                        if isCheckedIn {
                            Text("🔒 Đang khóa theo ca")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(Color(hex: "#15803D"))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Color(hex: "#DCFCE7"))
                                .cornerRadius(4)
                        }
                    }

                    Text(
                        isCheckedIn ? "🟢 Đang trong ca trực (\(viewModel.selectedShiftType))" :
                        (viewModel.isOnDuty ? "⚡ Sẵn sàng nhận việc ngoài giờ" : "⚪ Đang nghỉ / Ngoài ca")
                    )
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(
                        isCheckedIn ? Color(hex: "#15803D") :
                        (viewModel.isOnDuty ? Color(hex: "#D97706") : .gray)
                    )
                }

                Spacer()

                Toggle("", isOn: Binding(
                    get: { switchChecked },
                    set: { newVal in
                        if switchEnabled {
                            viewModel.setManualOnDuty(isOnDuty: newVal)
                        }
                    }
                ))
                .labelsHidden()
                .tint(isCheckedIn ? Color(hex: "#16A34A") : Color(hex: "#EAB308"))
                .disabled(!switchEnabled)
            }

            Divider()
                .background(switchChecked ? Color(hex: "#16A34A").opacity(0.2) : Color.appCardBorder)

            Text(
                isCheckedIn ? "🔒 Bạn đã check-in vào ca trực. Chế độ nhận việc được duy trì liên tục đến khi hết ca." :
                (viewModel.isOnDuty ? "⚡ Bạn đang bật chế độ trực tăng cường ngoài ca. HelpDesk và Hệ thống điều phối tự động vẫn nhận diện bạn đang trực để phân công sự cố." :
                "💡 Bật nút gạt này nếu bạn muốn đăng ký trực tăng cường hoặc nhận việc ngoài giờ khi chưa tới ca hoặc sau khi đã tan ca.")
            )
            .font(.system(size: 11))
            .foregroundColor(isCheckedIn ? Color(hex: "#166534") : Color.appTextSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .lineSpacing(2)
        }
        .padding(14)
        .background(
            switchChecked ?
            Color.dynamic(light: "#F0FDF4", dark: "#064E3B").opacity(0.35) :
            Color.appSurface
        )
        .cornerRadius(14)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(
                    switchChecked ? (isCheckedIn ? Color(hex: "#16A34A") : Color(hex: "#EAB308")) : Color.appCardBorder,
                    lineWidth: 1.5
                )
        )
        .opacity(switchEnabled ? 1.0 : 0.88)
    }

    // MARK: - 4. SHIFT SUMMARY CARD
    private func shiftSummaryCard(record: AttendanceRecord) -> some View {
        VStack(spacing: 8) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundColor(Color(hex: "#2563EB"))
                        .font(.system(size: 16))

                    Text(record.isNightShift ? "Hoàn tất ca đêm" : "Hoàn tất ca ngày")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundColor(Color(hex: "#002A8F"))
                        .lineLimit(1)

                    Text(record.isNightShift ? "🌙 Ca đêm" : "☀️ Ca ngày")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(record.isNightShift ? Color(hex: "#7C3AED") : Color(hex: "#2563EB"))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(record.isNightShift ? Color(hex: "#EDE9FE") : Color(hex: "#EFF6FF"))
                        .cornerRadius(4)
                }

                Spacer()

                let (tagText, tagColor, tagBg): (String, Color, Color) = {
                    switch record.checkOutStatus {
                    case "EARLY": return ("⚠️ Về sớm", Color(hex: "#B45309"), Color(hex: "#FEF3C7"))
                    case "OVERTIME": return ("🔥 Tăng ca (OT)", Color(hex: "#C2410C"), Color(hex: "#FFEDD5"))
                    default: return ("✅ Hoàn thành", Color(hex: "#15803D"), Color(hex: "#DCFCE7"))
                    }
                }()

                Text(tagText)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(tagColor)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(tagBg)
                    .cornerRadius(6)
            }

            Divider().background(Color(hex: "#DBEAFE"))

            HStack {
                Text("🟢 Vào: \(record.checkInTimeShort)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Color(hex: "#15803D"))
                Spacer()
                Text("🔴 Ra: \(record.checkOutTimeShort)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Color(hex: "#1D4ED8"))
                Spacer()
                Text("⏱️ Tổng: \(record.workHoursFormatted)")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(Color.appTextPrimary)
            }

            if !record.checkOutAddress.isEmpty {
                Text("📍 \(record.checkOutAddress)")
                    .font(.system(size: 11))
                    .foregroundColor(Color.appTextSecondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(14)
        .background(Color.appSurface)
        .cornerRadius(14)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.appCardBorder, lineWidth: 1.5))
    }

    // MARK: - 5. NOTE INPUT
    private var noteInputField: some View {
        HStack {
            Image(systemName: "square.and.pencil")
                .foregroundColor(Color.appTextSecondary)

            TextField("Ghi chú ca làm việc (vd: Đi công tác, sửa máy...)", text: $viewModel.noteInput)
                .font(.system(size: 13))
                .foregroundColor(Color.appTextPrimary)
        }
        .padding(12)
        .background(Color.appSurface)
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.appCardBorder, lineWidth: 1))
    }

    // MARK: - 6. HISTORY NAVIGATION CARD
    private var historyNavigationCard: some View {
        Button(action: {
            onNavigateToHistory?()
        }) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color(hex: "#EFF6FF"))
                        .frame(width: 42, height: 42)

                    Image(systemName: "calendar")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(Color(hex: "#2563EB"))
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Lịch Sử Điểm Danh Chấm Công")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundColor(Color.appTextPrimary)
                        .lineLimit(1)

                    Text("Đã ghi nhận \(viewModel.totalMonthDays) ngày công tháng này")
                        .font(.system(size: 11))
                        .foregroundColor(Color.appTextSecondary)
                        .lineLimit(1)
                }

                Spacer()

                HStack(spacing: 2) {
                    Text("Xem chi tiết")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Color(hex: "#F40266"))

                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Color(hex: "#F40266"))
                }
            }
            .padding(14)
            .background(Color.appSurface)
            .cornerRadius(14)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.appCardBorder, lineWidth: 1))
            .shadow(color: Color.black.opacity(0.04), radius: 2, y: 1)
        }
    }

    // MARK: - 7. REPORT NAVIGATION CARD
    private var reportNavigationCard: some View {
        Button(action: {
            onNavigateToReport?()
        }) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color(hex: "#FEF3C7"))
                        .frame(width: 42, height: 42)

                    Image(systemName: "chart.bar.doc.horizontal")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(Color(hex: "#D97706"))
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Báo Cáo Chấm Công & Chi Phí")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundColor(Color.appTextPrimary)
                        .lineLimit(1)

                    Text("Bảng tổng hợp KTV & quyết toán")
                        .font(.system(size: 11))
                        .foregroundColor(Color.appTextSecondary)
                        .lineLimit(1)
                }

                Spacer()

                HStack(spacing: 2) {
                    Text("Báo cáo")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Color(hex: "#D97706"))

                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Color(hex: "#D97706"))
                }
            }
            .padding(14)
            .background(Color.appSurface)
            .cornerRadius(14)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.appCardBorder, lineWidth: 1))
            .shadow(color: Color.black.opacity(0.04), radius: 2, y: 1)
        }
    }

    // MARK: - GEOFENCE ALERT DIALOG (ĐỒNG BỘ ANDROID lines 1956-2007)
    private var geofenceAlertDialog: some View {
        ZStack {
            Color.black.opacity(0.5).ignoresSafeArea()

            VStack(spacing: 16) {
                Image(systemName: "location.slash.fill")
                    .font(.system(size: 38))
                    .foregroundColor(Color(hex: "#DC2626"))

                Text(viewModel.geofenceAlertTitle)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Color.appTextPrimary)
                    .multilineTextAlignment(.center)

                Text(viewModel.geofenceAlertMessage)
                    .font(.system(size: 13.5))
                    .foregroundColor(Color.appTextSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)

                HStack(spacing: 12) {
                    Button(action: {
                        viewModel.showGeofenceAlert = false
                    }) {
                        Text("Đóng")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(Color.appTextSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 42)
                            .background(Color.appSurfaceVariant)
                            .cornerRadius(8)
                    }

                    Button(action: {
                        viewModel.showGeofenceAlert = false
                        viewModel.refreshLocation()
                    }) {
                        Text("Cập nhật lại GPS")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 42)
                            .background(Color(hex: "#F40266"))
                            .cornerRadius(8)
                    }
                }
            }
            .padding(20)
            .background(Color.appSurface)
            .cornerRadius(16)
            .padding(.horizontal, 28)
            .shadow(radius: 10)
        }
    }

    // MARK: - RESTRICTED ACCESS VIEW
    private var restrictedAccessView: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 64))
                .foregroundColor(Color(hex: "#94A3B8"))

            Text("Phân Hệ Chấm Công & Công Tác Phí")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(Color.appTextPrimary)
                .multilineTextAlignment(.center)

            Text("Chức năng điểm danh chấm công hiện đang tạm khóa đối với tài khoản Nhân viên (chỉ áp dụng cho Kỹ thuật viên, Chuyên viên, HelpDesk và Quản trị viên).")
                .font(.system(size: 13.5))
                .foregroundColor(Color.appTextSecondary)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .padding(.horizontal, 24)

            Button(action: onBack) {
                Text("Quay lại Trang chủ")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(Color.appPrimary)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 10)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.appPrimary, lineWidth: 1.5))
            }
            Spacer()
        }
        .padding(32)
    }

    // Helpers for shift colors
    private func shiftIconName(_ shift: String) -> String {
        switch shift {
        case "SHIFT_1": return "sun.horizon.fill"
        case "SHIFT_2": return "sun.max.fill"
        case "NIGHT", "SHIFT_3": return "moon.fill"
        default: return "briefcase.fill"
        }
    }

    private func shiftColor(_ shift: String) -> Color {
        switch shift {
        case "SHIFT_1": return Color(hex: "#D97706")
        case "SHIFT_2": return Color(hex: "#2563EB")
        case "NIGHT", "SHIFT_3": return Color(hex: "#7C3AED")
        default: return Color(hex: "#059669")
        }
    }

    private func shiftBadgeBg(_ shift: String) -> Color {
        switch shift {
        case "SHIFT_1": return Color(hex: "#FEF3C7")
        case "SHIFT_2": return Color(hex: "#DBEAFE")
        case "NIGHT", "SHIFT_3": return Color(hex: "#EDE9FE")
        default: return Color(hex: "#DCFCE7")
        }
    }

    // MARK: - DEVICE MISMATCH ALERT DIALOG (CHẶN ĐIỂM DANH HỘ)
    private func deviceMismatchAlertDialog(boundDevice: String, currentDevice: String) -> some View {
        ZStack {
            Color.black.opacity(0.5)
                .ignoresSafeArea()
                .onTapGesture {
                    viewModel.deviceMismatchError = nil
                }

            VStack(spacing: 16) {
                // Header Icon
                ZStack {
                    Circle()
                        .fill(Color(hex: "#FEF2F2"))
                        .frame(width: 60, height: 60)
                    Image(systemName: "exclamationmark.shield.fill")
                        .font(.system(size: 30))
                        .foregroundColor(Color(hex: "#DC2626"))
                }

                Text("THIẾT BỊ KHÔNG HỢP LỆ")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Color(hex: "#DC2626"))

                Text("Hệ thống phát hiện thiết bị không trùng khớp. Để đảm bảo tính minh bạch và CHỐNG ĐIỂM DANH HỘ, mỗi nhân viên chỉ được chấm công trên 1 thiết bị chính chủ.")
                    .font(.system(size: 13))
                    .foregroundColor(Color(hex: "#4B5563"))
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)

                VStack(spacing: 8) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 14))
                            .foregroundColor(Color(hex: "#16A34A"))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Thiết bị chính chủ đã đăng ký:")
                                .font(.system(size: 11))
                                .foregroundColor(Color(hex: "#6B7280"))
                            Text(boundDevice)
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(Color(hex: "#15803D"))
                        }
                        Spacer()
                    }
                    .padding(10)
                    .background(Color(hex: "#F0FDF4"))
                    .cornerRadius(8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color(hex: "#BBF7D0"), lineWidth: 1)
                    )

                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "xmark.seal.fill")
                            .font(.system(size: 14))
                            .foregroundColor(Color(hex: "#DC2626"))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Thiết bị bạn đang thao tác:")
                                .font(.system(size: 11))
                                .foregroundColor(Color(hex: "#6B7280"))
                            Text(currentDevice)
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(Color(hex: "#B91C1C"))
                        }
                        Spacer()
                    }
                    .padding(10)
                    .background(Color(hex: "#FEF2F2"))
                    .cornerRadius(8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color(hex: "#FECACA"), lineWidth: 1)
                    )
                }

                Text("💡 Nếu bạn vừa đổi điện thoại mới, vui lòng liên hệ Admin / Quản lý đơn vị để được hủy liên kết máy cũ.")
                    .font(.system(size: 12))
                    .foregroundColor(Color(hex: "#9CA3AF"))
                    .multilineTextAlignment(.center)

                Button(action: {
                    viewModel.deviceMismatchError = nil
                    deviceChangeFeedback = nil
                    showDeviceChangeSheet = true
                }) {
                    Text("📱 Gửi yêu cầu đổi máy cho Admin")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color(hex: "#0284C7"))
                        .cornerRadius(10)
                }

                Button(action: {
                    viewModel.deviceMismatchError = nil
                }) {
                    Text("ĐÃ HIỂU VÀ ĐÓNG")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color(hex: "#DC2626"))
                        .cornerRadius(10)
                }
            }
            .padding(20)
            .background(Color.appSurface)
            .cornerRadius(16)
            .shadow(color: .black.opacity(0.2), radius: 16, x: 0, y: 8)
            .padding(.horizontal, 28)
        }
    }

    private var deviceChangeRequestSheetView: some View {
        NavigationView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Thiết bị hiện tại: \(viewModel.currentDeviceName)")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Color(hex: "#0284C7"))

                Text("Khống chế chống gửi lặp: tối đa 2 lần/30 ngày, cách nhau ≥ 7 ngày, khóa chờ 24h nếu bị từ chối và khóa nguội 24h trên máy cũ.")
                    .font(.system(size: 12))
                    .foregroundColor(Color.appTextSecondary)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Lý do đổi thiết bị (tối thiểu 10 ký tự) *")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Color.appTextPrimary)
                    TextEditor(text: $deviceChangeReason)
                        .frame(minHeight: 90, maxHeight: 140)
                        .padding(8)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(Color(hex: "#CBD5E1"), lineWidth: 1)
                        )
                }

                if let msg = deviceChangeFeedback, !msg.isEmpty {
                    Text(msg)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(msg.hasPrefix("✅") ? Color(hex: "#15803D") : Color(hex: "#DC2626"))
                }

                Button(action: {
                    guard !isSubmittingDeviceChange else { return }
                    isSubmittingDeviceChange = true
                    deviceChangeFeedback = nil
                    Task {
                        let (ok, msg) = await viewModel.submitDeviceChangeRequest(reason: deviceChangeReason)
                        await MainActor.run {
                            isSubmittingDeviceChange = false
                            deviceChangeFeedback = msg
                            if ok {
                                deviceChangeReason = ""
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                                    showDeviceChangeSheet = false
                                }
                            }
                        }
                    }
                }) {
                    Text(isSubmittingDeviceChange ? "Đang gửi..." : "Gửi Admin phê duyệt")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(deviceChangeReason.trimmingCharacters(in: .whitespacesAndNewlines).count >= 10 && !isSubmittingDeviceChange ? Color(hex: "#0284C7") : Color(hex: "#94A3B8"))
                        .cornerRadius(10)
                }
                .disabled(deviceChangeReason.trimmingCharacters(in: .whitespacesAndNewlines).count < 10 || isSubmittingDeviceChange)

                Spacer()
            }
            .padding(18)
            .navigationTitle("Xin đổi máy chấm công")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Đóng") { showDeviceChangeSheet = false }
                }
            }
        }
    }
}

// MARK: - ISOLATED 1-SECOND CLOCK VIEW (Không re-render toàn màn hình AttendanceCheckInView mỗi 1s)
private struct LiveIosAttendanceClockView: View {
    let fontSize: CGFloat
    let dateFontSize: CGFloat
    let scheduledShiftCode: String
    let isScheduledOffDay: Bool

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "vi_VN")
        f.dateFormat = "EEEE, dd/MM/yyyy"
        return f
    }()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { context in
            let now = context.date
            let timeStr = Self.timeFormatter.string(from: now)
            let rawDate = Self.dateFormatter.string(from: now)
            let baseDate = rawDate.prefix(1).capitalized + rawDate.dropFirst()
            let dateLine: String = {
                if scheduledShiftCode.isEmpty { return baseDate }
                let sched = isScheduledOffDay ? "Lịch: Nghỉ (\(scheduledShiftCode))" : "Phân ca: \(scheduledShiftCode)"
                return "\(baseDate) • \(sched)"
            }()

            VStack(spacing: 2) {
                Text(timeStr)
                    .font(.system(size: fontSize, weight: .black, design: .monospaced))
                    .foregroundColor(.white)
                    .tracking(2)

                Text(dateLine)
                    .font(.system(size: dateFontSize, weight: .medium))
                    .foregroundColor(Color(hex: "#FDE68A"))
                    .lineLimit(1)
            }
        }
    }
}

// MARK: - MÀN HÌNH BẢN ĐỒ ĐIỀU HƯỚNG ONSITE KIỂU GRAB / XANH SM (iOS)
private struct OnsiteNavigationMapSheet: View {
    @ObservedObject var viewModel: AttendanceViewModel
    @State private var isFollowMe: Bool = true
    @State private var fitTrigger: Int = 0
    @State private var routeCoords: [CLLocationCoordinate2D] = []
    @State private var routeDistKm: Double = 0.0
    @State private var routeEtaMin: Int = 0
    @State private var liveTrail: [CLLocationCoordinate2D] = []
    @State private var lastRouteFetchCoord: CLLocationCoordinate2D? = nil
    @State private var showExternalNavChoices: Bool = false

    private var trip: AttendanceViewModel.ScheduledOnsiteTrip? { viewModel.activeOnsiteTrip }
    private var status: String { trip?.tripStatus ?? "EN_ROUTE_TO_ONSITE" }
    private var isReturning: Bool { status == "RETURNING_TO_HUB" }
    private var isArrivedOnsite: Bool { status == "ARRIVED_ONSITE" }
    private var isReturnedHub: Bool { status == "RETURNED_TO_HUB" }

    private var targetLat: Double {
        guard let t = trip else { return 0 }
        return (isReturning || isReturnedHub) ? t.hubLat : t.destLat
    }
    private var targetLng: Double {
        guard let t = trip else { return 0 }
        return (isReturning || isReturnedHub) ? t.hubLng : t.destLng
    }
    private var targetTitle: String {
        guard let t = trip else { return "Điểm Onsite" }
        if isReturning || isReturnedHub {
            return t.hubName.isEmpty ? "Hub Cụm (Điểm Check-in)" : t.hubName
        }
        return t.toDonVi.isEmpty ? "Đơn vị Onsite" : t.toDonVi
    }
    private var targetSubtitle: String {
        guard let t = trip else { return "" }
        if isReturning || isReturnedHub {
            return "Quay về Hub cụm • Chốt 2 chiều GPS thực tế"
        }
        return t.destAddress.isEmpty ? "Điểm Onsite theo lịch (\(t.scheduledShiftLabel))" : t.destAddress
    }

    private var modeColor: Color {
        if isReturnedHub || isReturning { return Color(hex: "#059669") }
        if isArrivedOnsite { return Color(hex: "#0D9488") }
        return Color(hex: "#2563EB")
    }

    private var remainMeters: Double {
        guard let loc = viewModel.currentLocation, loc.latitude != 0, loc.longitude != 0,
              targetLat != 0, targetLng != 0 else { return -1 }
        return CLLocation(latitude: loc.latitude, longitude: loc.longitude)
            .distance(from: CLLocation(latitude: targetLat, longitude: targetLng))
    }

    private var arrivalRadiusM: Double {
        max(50, min(2000, viewModel.travelConfig.arrivalRadiusMeters))
    }

    private var isWithinArrival: Bool {
        remainMeters >= 0 && remainMeters <= arrivalRadiusM
    }

    private var realMeasuredKm: Double {
        guard let t = trip else { return 0 }
        return isReturning ? t.returnRawKm : t.outboundRawKm
    }

    var body: some View {
        ZStack {
            OnsiteNavMKMapView(
                userCoord: viewModel.currentLocation,
                hubCoord: (trip?.hubLat ?? 0) != 0 ? CLLocationCoordinate2D(latitude: trip!.hubLat, longitude: trip!.hubLng) : nil,
                hubTitle: trip?.hubName.isEmpty == false ? trip!.hubName : "Hub Cụm",
                destCoord: (trip?.destLat ?? 0) != 0 ? CLLocationCoordinate2D(latitude: trip!.destLat, longitude: trip!.destLng) : nil,
                destTitle: trip?.toDonVi.isEmpty == false ? trip!.toDonVi : "Đơn vị Onsite",
                routeCoords: routeCoords,
                liveTrail: liveTrail,
                isReturning: isReturning || isReturnedHub,
                isFollowMe: isFollowMe,
                fitTrigger: fitTrigger
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                // TOP FLOATING HEADER
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Button(action: { viewModel.showOnsiteNavMap = false }) {
                            Image(systemName: "arrow.left")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(.white)
                                .frame(width: 34, height: 34)
                                .background(Color.white.opacity(0.15))
                                .clipShape(Circle())
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(
                                isReturnedHub ? "✅ HOÀN TẤT 2 CHIỀU HUB ↔ ONSITE" :
                                (isReturning ? "🏠 ĐANG DẪN ĐƯỜNG VỀ HUB CỤM" :
                                (isArrivedOnsite ? "📍 ĐÃ TỚI ĐƠN VỊ ONSITE" : "🛵 ĐANG DẪN ĐƯỜNG ĐẾN ĐƠN VỊ ONSITE"))
                            )
                            .font(.system(size: 10, weight: .heavy))
                            .foregroundColor(Color(hex: "#93C5FD"))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(modeColor.opacity(0.28))
                            .cornerRadius(6)

                            Text(targetTitle)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.white)
                                .lineLimit(1)

                            Text(targetSubtitle)
                                .font(.system(size: 11))
                                .foregroundColor(Color(hex: "#94A3B8"))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }

                    HStack(spacing: 8) {
                        telemetryBox(
                            label: "GPS THỰC ĐO",
                            value: String(format: "%.2f km", realMeasuredKm),
                            accent: Color(hex: "#38BDF8")
                        )
                        telemetryBox(
                            label: "CÒN LẠI",
                            value: {
                                if remainMeters >= 0 && remainMeters < 1000 { return "\(Int(remainMeters)) m" }
                                if routeDistKm > 0 { return String(format: "%.1f km · ~%dp", routeDistKm, max(1, routeEtaMin)) }
                                return "--"
                            }(),
                            accent: isWithinArrival ? Color(hex: "#34D399") : Color(hex: "#FBBF24")
                        )
                        telemetryBox(
                            label: "CHẾ ĐỘ",
                            value: isReturning ? "Chiều về" : (isArrivedOnsite ? "Tại ĐV" : "Chiều đi"),
                            accent: .white
                        )
                    }
                }
                .padding(12)
                .background(Color(hex: "#0F172A").opacity(0.94))
                .cornerRadius(18)
                .shadow(color: Color.black.opacity(0.3), radius: 10, x: 0, y: 4)
                .padding(.horizontal, 12)
                .padding(.top, 8)

                Spacer()

                // FLOATING CAMERA CONTROLS
                HStack {
                    Spacer()
                    VStack(spacing: 10) {
                        Button(action: { isFollowMe = true }) {
                            Image(systemName: "location.fill")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(isFollowMe ? .white : Color(hex: "#0F172A"))
                                .frame(width: 42, height: 42)
                                .background(isFollowMe ? Color(hex: "#2563EB") : Color.white)
                                .clipShape(Circle())
                                .shadow(color: Color.black.opacity(0.2), radius: 5, x: 0, y: 2)
                        }
                        Button(action: {
                            isFollowMe = false
                            fitTrigger += 1
                        }) {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(Color(hex: "#0F172A"))
                                .frame(width: 42, height: 42)
                                .background(Color.white)
                                .clipShape(Circle())
                                .shadow(color: Color.black.opacity(0.2), radius: 5, x: 0, y: 2)
                        }
                    }
                    .padding(.trailing, 12)
                    .padding(.bottom, 12)
                }

                // BOTTOM GRAB / XANH SM ACTION SHEET
                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: isWithinArrival ? "checkmark.circle.fill" : "antenna.radiowaves.left.and.right")
                            .foregroundColor(isWithinArrival ? Color(hex: "#059669") : Color(hex: "#2563EB"))
                        Text(
                            isReturnedHub ? String(format: "Đã chốt 2 chiều: Đi %.2f + Về %.2f = %.2f km.", trip?.outboundLockedKm ?? 0, trip?.returnLockedKm ?? 0, trip?.distanceKm ?? 0) :
                            (isWithinArrival ? "Bạn đã vào trong bán kính \(Int(arrivalRadiusM))m! Có thể xác nhận tới nơi ngay." :
                            (isArrivedOnsite ? String(format: "Đã chốt lượt đi (%.2f km). Khi chuẩn bị về Hub hãy bấm nút bên dưới TRƯỚC KHI LÊN XE!", trip?.outboundLockedKm ?? 0) :
                            "Hệ thống đang tự ghi vệt GPS thực tế liên tục cả khi chuyển sang Google/Apple Maps dẫn đường."))
                        )
                        .font(.system(size: 11.5))
                        .foregroundColor(Color(hex: "#1E293B"))
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(isWithinArrival ? Color(hex: "#ECFDF5") : Color(hex: "#EFF6FF"))
                    .cornerRadius(10)

                    if !isReturnedHub && targetLat != 0 && targetLng != 0 {
                        Button(action: { showExternalNavChoices = true }) {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                                    .font(.system(size: 14, weight: .bold))
                                Text("Mở dẫn đường giọng nói (Google / Apple Maps)")
                                    .font(.system(size: 13, weight: .bold))
                            }
                            .foregroundColor(Color(hex: "#1D4ED8"))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(hex: "#2563EB"), lineWidth: 1.5))
                        }
                    }

                    Button(action: {
                        if isReturnedHub {
                            viewModel.showOnsiteNavMap = false
                            return
                        }
                        switch status {
                        case "EN_ROUTE_TO_ONSITE": viewModel.arriveOnsiteTrip()
                        case "ARRIVED_ONSITE":
                            lastRouteFetchCoord = nil
                            liveTrail = []
                            viewModel.startReturnFromOnsiteToHub()
                        case "RETURNING_TO_HUB": viewModel.confirmArrivedHubFromOnsite()
                        default: viewModel.startOnsiteTrip()
                        }
                    }) {
                        let label: String = {
                            switch status {
                            case "EN_ROUTE_TO_ONSITE":
                                if isWithinArrival { return "📍 Xác nhận Đã đến đơn vị" }
                                if remainMeters > 0 {
                                    let dStr = remainMeters >= 1000 ? String(format: "%.1f km", remainMeters / 1000.0) : "\(Int(remainMeters))m"
                                    return "📍 Đã đến đơn vị (còn \(dStr))"
                                }
                                return "📍 Xác nhận Đã đến đơn vị"
                            case "ARRIVED_ONSITE": return "🏠 Bắt đầu quay về Hub (Đo GPS chiều về)"
                            case "RETURNING_TO_HUB":
                                if isWithinArrival { return "✓ Xác nhận Đã về tới Hub" }
                                if remainMeters > 0 {
                                    let dStr = remainMeters >= 1000 ? String(format: "%.1f km", remainMeters / 1000.0) : "\(Int(remainMeters))m"
                                    return "✓ Đã về tới Hub (còn \(dStr))"
                                }
                                return "✓ Xác nhận Đã về tới Hub"
                            default: return "✅ Hoàn tất • Đóng bản đồ"
                            }
                        }()
                        Text(viewModel.isOnsiteTripBusy ? "Đang xử lý..." : label)
                            .font(.system(size: 14, weight: .heavy))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background((isWithinArrival || isReturnedHub || isReturning) ? Color(hex: "#059669") : modeColor)
                            .cornerRadius(12)
                    }
                    .disabled(viewModel.isOnsiteTripBusy)
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 22)
                .background(Color.white)
                .cornerRadius(22)
                .shadow(color: Color.black.opacity(0.22), radius: 14, x: 0, y: -4)
            }
        }
        .confirmationDialog("Chọn ứng dụng dẫn đường giọng nói", isPresented: $showExternalNavChoices, titleVisibility: .visible) {
            Button("Google Maps") { openGoogleMapsNav() }
            Button("Apple Maps") { openAppleMapsNav() }
            Button("Hủy", role: .cancel) {}
        }
        .onAppear {
            viewModel.refreshLocation()
            fetchOsrmRouteIfNeeded(force: true)
        }
        .onChange(of: status) { _ in
            liveTrail = []
            fetchOsrmRouteIfNeeded(force: true)
        }
        .onChange(of: viewModel.currentLocation?.latitude) { _ in
            appendTrailPointIfMoved()
            fetchOsrmRouteIfNeeded(force: false)
        }
    }

    private func telemetryBox(label: String, value: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 9, weight: .bold)).foregroundColor(Color(hex: "#94A3B8"))
            Text(value).font(.system(size: 12.5, weight: .heavy)).foregroundColor(accent).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.08))
        .cornerRadius(10)
    }

    private func appendTrailPointIfMoved() {
        guard let loc = viewModel.currentLocation, loc.latitude != 0, loc.longitude != 0 else { return }
        if let last = liveTrail.last {
            let d = CLLocation(latitude: last.latitude, longitude: last.longitude)
                .distance(from: CLLocation(latitude: loc.latitude, longitude: loc.longitude))
            if d < 12 { return }
        }
        liveTrail.append(loc)
        if liveTrail.count > 300 { liveTrail.removeFirst(liveTrail.count - 300) }
    }

    private func fetchOsrmRouteIfNeeded(force: Bool) {
        guard let loc = viewModel.currentLocation, loc.latitude != 0, loc.longitude != 0,
              targetLat != 0, targetLng != 0 else { return }
        if !force, let prev = lastRouteFetchCoord {
            let d = CLLocation(latitude: prev.latitude, longitude: prev.longitude)
                .distance(from: CLLocation(latitude: loc.latitude, longitude: loc.longitude))
            if d < 150 && !routeCoords.isEmpty { return }
        }
        lastRouteFetchCoord = loc
        let urlStr = "\(ServerConfig.serverBaseUrl)/api/osrm/route/v1/driving/\(loc.longitude),\(loc.latitude);\(targetLng),\(targetLat)?overview=full&geometries=geojson"
        guard let url = URL(string: urlStr) else { return }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let routes = json["routes"] as? [[String: Any]],
                  let first = routes.first,
                  let geom = first["geometry"] as? [String: Any],
                  let coords = geom["coordinates"] as? [[Double]] else {
                DispatchQueue.main.async {
                    if self.routeCoords.isEmpty {
                        self.routeCoords = [loc, CLLocationCoordinate2D(latitude: self.targetLat, longitude: self.targetLng)]
                    }
                }
                return
            }
            let pts = coords.compactMap { pair -> CLLocationCoordinate2D? in
                guard pair.count >= 2 else { return nil }
                return CLLocationCoordinate2D(latitude: pair[1], longitude: pair[0])
            }
            let distKm = ((first["distance"] as? Double) ?? 0) / 1000.0
            let etaMin = max(1, Int(round(((first["duration"] as? Double) ?? 60) / 60.0)))
            DispatchQueue.main.async {
                self.routeCoords = pts
                self.routeDistKm = distKm
                self.routeEtaMin = etaMin
            }
        }.resume()
    }

    private func openGoogleMapsNav() {
        let gmUrl = URL(string: "comgooglemaps://?daddr=\(targetLat),\(targetLng)&directionsmode=driving")
        if let u = gmUrl, UIApplication.shared.canOpenURL(u) {
            UIApplication.shared.open(u)
        } else if let web = URL(string: "https://www.google.com/maps/dir/?api=1&destination=\(targetLat),\(targetLng)&travelmode=driving") {
            UIApplication.shared.open(web)
        }
    }

    private func openAppleMapsNav() {
        let dest = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: targetLat, longitude: targetLng)))
        dest.name = targetTitle
        dest.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }
}

private class OnsiteNavPolyline: MKPolyline {
    var isBreadcrumb: Bool = false
    var isReturnMode: Bool = false
}

private struct OnsiteNavMKMapView: UIViewRepresentable {
    let userCoord: CLLocationCoordinate2D?
    let hubCoord: CLLocationCoordinate2D?
    let hubTitle: String
    let destCoord: CLLocationCoordinate2D?
    let destTitle: String
    let routeCoords: [CLLocationCoordinate2D]
    let liveTrail: [CLLocationCoordinate2D]
    let isReturning: Bool
    let isFollowMe: Bool
    let fitTrigger: Int

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.showsUserLocation = true
        map.showsCompass = true
        map.showsTraffic = true
        map.userTrackingMode = .followWithHeading
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        // Chỉ xóa & vẽ lại overlays/pins khi dữ liệu tuyến thực sự thay đổi (tránh giật/treo MapKit Metal trên iOS 18/26)
        let dataKey = "\(routeCoords.count)|\(liveTrail.count)|\(isReturning)|\(hubCoord?.latitude ?? 0),\(hubCoord?.longitude ?? 0)|\(destCoord?.latitude ?? 0),\(destCoord?.longitude ?? 0)|\(hubTitle)|\(destTitle)"
        if context.coordinator.lastRenderKey != dataKey {
            context.coordinator.lastRenderKey = dataKey
            map.removeOverlays(map.overlays)
            map.removeAnnotations(map.annotations.filter { !($0 is MKUserLocation) })

            if routeCoords.count >= 2 {
                let poly = OnsiteNavPolyline(coordinates: routeCoords, count: routeCoords.count)
                poly.isBreadcrumb = false
                poly.isReturnMode = isReturning
                map.addOverlay(poly)
            }
            if liveTrail.count >= 2 {
                let trail = OnsiteNavPolyline(coordinates: liveTrail, count: liveTrail.count)
                trail.isBreadcrumb = true
                trail.isReturnMode = isReturning
                map.addOverlay(trail)
            }

            if let h = hubCoord {
                let ann = MKPointAnnotation()
                ann.coordinate = h
                ann.title = "Hub: \(hubTitle)"
                map.addAnnotation(ann)
            }
            if let d = destCoord {
                let ann = MKPointAnnotation()
                ann.coordinate = d
                ann.title = "Onsite: \(destTitle)"
                map.addAnnotation(ann)
            }
        }

        if isFollowMe {
            if context.coordinator.lastFollowMe != true {
                context.coordinator.lastFollowMe = true
                if map.userTrackingMode != .followWithHeading {
                    map.setUserTrackingMode(.followWithHeading, animated: true)
                }
            }
        } else {
            context.coordinator.lastFollowMe = false
            if context.coordinator.lastFitTrigger != fitTrigger {
                context.coordinator.lastFitTrigger = fitTrigger
                map.setUserTrackingMode(.none, animated: false)
                var pts: [CLLocationCoordinate2D] = routeCoords
                if let u = userCoord, u.latitude != 0 { pts.append(u) }
                if let h = hubCoord { pts.append(h) }
                if let d = destCoord { pts.append(d) }
                if !pts.isEmpty {
                    var rect = MKMapRect.null
                    for c in pts {
                        let mp = MKMapPoint(c)
                        rect = rect.union(MKMapRect(x: mp.x, y: mp.y, width: 1, height: 1))
                    }
                    map.setVisibleMapRect(rect, edgePadding: UIEdgeInsets(top: 150, left: 40, bottom: 230, right: 40), animated: true)
                }
            }
        }
    }

    class Coordinator: NSObject, MKMapViewDelegate {
        var lastFitTrigger: Int = 0
        var lastRenderKey: String = ""
        var lastFollowMe: Bool = false
        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let poly = overlay as? OnsiteNavPolyline {
                let r = MKPolylineRenderer(polyline: poly)
                if poly.isBreadcrumb {
                    r.strokeColor = UIColor(red: 14/255, green: 165/255, blue: 233/255, alpha: 0.95)
                    r.lineWidth = 4
                } else {
                    r.strokeColor = poly.isReturnMode
                        ? UIColor(red: 5/255, green: 150/255, blue: 105/255, alpha: 0.92)
                        : UIColor(red: 37/255, green: 99/255, blue: 235/255, alpha: 0.92)
                    r.lineWidth = 7
                }
                return r
            }
            return MKOverlayRenderer(overlay: overlay)
        }
    }
}
