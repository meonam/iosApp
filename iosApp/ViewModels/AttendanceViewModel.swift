import SwiftUI
import CoreLocation
import Contacts

// MARK: - ATTENDANCE VIEW MODEL (ĐỒNG BỘ 1:1 VỚI ATTENDANCECHECKINSCREEN.KT & ATTENDANCEREPOSITORY.KT TRÊN ANDROID)
@MainActor
public class AttendanceViewModel: NSObject, ObservableObject, CLLocationManagerDelegate {
    public var user: User
    public var companyId: String
    public var idToken: String

    // Realtime Clock & Vietnamese Date (Đồng bộ Android lines 200-207)
    @Published public var currentTimeString: String = ""
    @Published public var currentDateString: String = ""
    private var clockTimer: Timer? = nil

    // User Profile Cache (Đồng bộ Android lines 284-338)
    @Published public var userName: String = ""
    @Published public var userMnv: String = ""
    @Published public var userDeptId: String = ""
    @Published public var userDeptName: String = ""
    @Published public var userDonVi: String = ""
    @Published public var userRole: String = ""
    @Published public var profileImageUrl: String = ""

    // Records & Active Shift (Đồng bộ Android lines 120-135)
    @Published public var todayRecord: AttendanceRecord? = nil
    @Published public var isOnDuty: Bool = false
    @Published public var onDutyShift: String = ""
    @Published public var onDutySource: String = ""
    @Published public var hasApprovedOtToday: Bool = false
    @Published public var approvedOtHoursToday: Double = 0.0
    @Published public var approvedOtStartTimeToday: String = ""
    @Published public var approvedOtLocationToday: String = ""
    @Published public var isOtCheckInWindowOpen: Bool = true
    @Published public var approvedOtUnlockTimeToday: String = ""
    @Published public var approvedOtUnlockLeadMinutes: Int = 30
    public struct ScheduledOnsiteTrip: Equatable {
        public let id: String
        public let tripStatus: String // EN_ROUTE_TO_ONSITE | ARRIVED_ONSITE | RETURNING_TO_HUB | RETURNED_TO_HUB
        public let scheduledShiftCode: String
        public let scheduledShiftLabel: String
        public let toDonVi: String
        public let hubLat: Double
        public let hubLng: Double
        public let hubName: String
        public let destLat: Double
        public let destLng: Double
        public let destAddress: String
        public let outboundRoadKm: Double
        public let outboundRawKm: Double
        public let outboundLockedKm: Double
        public let outboundExceededCap: Bool
        public let returnRoadKm: Double
        public let returnRawKm: Double
        public let returnLockedKm: Double
        public let returnExceededCap: Bool
        public let isRoundTrip: Bool
        public let distanceKm: Double
        public let totalAmount: Double
        public let exceededCap: Bool
        public let isManuallyAdjusted: Bool
        public let adjustReason: String
        public let note: String
    }

    @Published public var todayOnsiteUnit: String = ""
    @Published public var scheduledOnsiteUnit: String = ""
    @Published public var isScheduledOnsiteToday: Bool = false
    @Published public var scheduledOnsiteShiftLabel: String = ""
    @Published public var activeOnsiteTrip: ScheduledOnsiteTrip? = nil
    @Published public var showOnsiteNavMap: Bool = false
    @Published public var isOnsiteTripBusy: Bool = false
    @Published public var onsiteReturnedToday: Bool = false
    @Published public var autoDispatchOnsiteKtv: Bool = false
    public struct ActiveTicketReturnTrip: Equatable {
        public let ticketId: String
        public let ticketCode: String
        public let fromDonVi: String
        public let status: String
        public let roadKm: Double
        public let rawKm: Double
        public let lockedKm: Double
    }

    @Published public var activeTicketReturnTrip: ActiveTicketReturnTrip? = nil
    @Published public var isTicketReturnBusy: Bool = false
    private var ticketReturnPingTask: Task<Void, Never>? = nil
    @Published public var isReturningToHub: Bool = false
    @Published public var isRequestingRestore: Bool = false
    @Published public var restoreShiftRequested: Bool = false
    @Published public var isTempLeaveBusy: Bool = false

    public func requestTempLeave(durationMinutes: Int, reason: String) {
        let cleanReason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isTempLeaveBusy, !cleanReason.isEmpty else { return }
        isTempLeaveBusy = true
        let lat = currentLocation?.latitude ?? 0.0
        let lng = currentLocation?.longitude ?? 0.0
        let addr = currentAddress
        Task {
            defer { Task { @MainActor in self.isTempLeaveBusy = false } }
            guard let url = URL(string: "\(ServerConfig.serverBaseUrl)/api/companies/\(self.companyId)/attendance/temp-leave/request") else { return }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            if !self.idToken.isEmpty { req.setValue("Bearer \(self.idToken)", forHTTPHeaderField: "Authorization") }
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let body: [String: Any] = ["durationMinutes": durationMinutes, "reason": cleanReason, "lat": lat, "lng": lng, "address": addr]
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
            if let (data, http) = await DatabaseHelper.executeSafeRequest(req),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if (200...299).contains(http.statusCode), (json["success"] as? Bool) == true {
                    let msg = (json["message"] as? String) ?? "Đã gửi yêu cầu xin vắng tạm."
                    await MainActor.run {
                        self.successMessage = "⏳ \(msg)"
                        self.fetchTodayAttendance()
                    }
                } else {
                    let err = (json["error"] as? String) ?? "Không thể gửi yêu cầu xin vắng tạm."
                    await MainActor.run { self.errorMessage = err }
                }
            }
        }
    }

    public func returnFromTempLeave() {
        guard !isTempLeaveBusy else { return }
        isTempLeaveBusy = true
        let lat = currentLocation?.latitude ?? 0.0
        let lng = currentLocation?.longitude ?? 0.0
        let addr = currentAddress
        Task {
            defer { Task { @MainActor in self.isTempLeaveBusy = false } }
            guard let url = URL(string: "\(ServerConfig.serverBaseUrl)/api/companies/\(self.companyId)/attendance/temp-leave/return") else { return }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            if !self.idToken.isEmpty { req.setValue("Bearer \(self.idToken)", forHTTPHeaderField: "Authorization") }
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let body: [String: Any] = ["lat": lat, "lng": lng, "address": addr]
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
            if let (data, http) = await DatabaseHelper.executeSafeRequest(req),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if (200...299).contains(http.statusCode), (json["success"] as? Bool) == true {
                    let msg = (json["message"] as? String) ?? "Đã quay lại làm việc."
                    await MainActor.run {
                        self.successMessage = "▶️ \(msg)"
                        self.fetchTodayAttendance()
                    }
                } else {
                    let err = (json["error"] as? String) ?? "Không thể xác nhận quay lại làm việc."
                    await MainActor.run { self.errorMessage = err }
                }
            }
        }
    }

    public func convertTempLeaveToEarlyCheckout(reason: String) {
        let cleanReason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isTempLeaveBusy, !cleanReason.isEmpty, let rec = todayRecord else { return }
        let attId = rec.id.isEmpty ? todayDocId : rec.id
        guard !attId.isEmpty else { return }
        isTempLeaveBusy = true
        Task {
            defer { Task { @MainActor in self.isTempLeaveBusy = false } }
            guard let url = URL(string: "\(ServerConfig.serverBaseUrl)/api/companies/\(self.companyId)/attendance/temp-leave/convert-early-checkout") else { return }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            if !self.idToken.isEmpty { req.setValue("Bearer \(self.idToken)", forHTTPHeaderField: "Authorization") }
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let body: [String: Any] = ["attendanceId": attId, "reason": cleanReason]
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
            if let (data, http) = await DatabaseHelper.executeSafeRequest(req),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if (200...299).contains(http.statusCode), (json["success"] as? Bool) == true {
                    let msg = (json["message"] as? String) ?? "Đã chốt tan ca sớm từ mốc rời đi."
                    await MainActor.run {
                        self.successMessage = "✅ \(msg)"
                        self.fetchTodayAttendance()
                    }
                } else {
                    let err = (json["error"] as? String) ?? "Không thể chốt tan ca sớm."
                    await MainActor.run { self.errorMessage = err }
                }
            }
        }
    }
    private var onsitePingTask: Task<Void, Never>? = nil

    public func requestRestoreShift() {
        guard !isRequestingRestore, !restoreShiftRequested,
              let rec = todayRecord else { return }
        let attId = rec.id.isEmpty ? todayDocId : rec.id
        guard !attId.isEmpty else { return }
        isRequestingRestore = true
        let lat = currentLocation?.latitude ?? 0.0
        let lng = currentLocation?.longitude ?? 0.0
        let addr = currentAddress
        let noteTxt = noteInput.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            defer { Task { @MainActor in self.isRequestingRestore = false } }
            guard let url = URL(string: "\(ServerConfig.serverBaseUrl)/api/companies/\(self.companyId)/attendance/request-restore-shift") else { return }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            if !self.idToken.isEmpty { req.setValue("Bearer \(self.idToken)", forHTTPHeaderField: "Authorization") }
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let body: [String: Any] = [
                "attendanceId": attId,
                "lat": lat,
                "lng": lng,
                "address": addr,
                "note": noteTxt
            ]
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
            if let (data, http) = await DatabaseHelper.executeSafeRequest(req),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if (200...299).contains(http.statusCode), (json["success"] as? Bool) == true {
                    let msg = (json["message"] as? String) ?? "Đã gửi thông báo quay lại ca. Vui lòng chờ Admin hoặc Trưởng cụm xác nhận."
                    await MainActor.run {
                        self.restoreShiftRequested = true
                        self.successMessage = "🔄 \(msg)"
                    }
                } else {
                    let err = (json["error"] as? String) ?? "Không thể gửi yêu cầu quay lại ca."
                    await MainActor.run { self.errorMessage = err }
                }
            } else {
                await MainActor.run { self.errorMessage = "Lỗi kết nối máy chủ. Vui lòng thử lại." }
            }
        }
    }
    @Published public var selectedShiftType: String = "HC" {
        didSet {
            if oldValue != selectedShiftType {
                fetchTodayAttendance(allowFallbackOtherShifts: false)
            }
        }
    }
    @Published public var scheduledShiftCode: String = "" // "S", "C", "HC", "TR", "NC", "P", "NL"
    @Published public var scheduledShiftLabel: String = ""
    @Published public var isScheduledOffDay: Bool = false
    @Published public var totalMonthDays: Int = 0
    @Published public var noteInput: String = ""

    // GPS & Geofence (Đồng bộ Android lines 209-270)
    @Published public var currentLocation: CLLocationCoordinate2D? = nil
    @Published public var currentAddress: String = "Đang xác định vị trí GPS..."
    @Published public var isLocating: Bool = false
    @Published public var travelConfig: TravelExpenseConfig = TravelExpenseConfig()
    @Published public var distanceToWorkMeters: Double? = nil
    @Published public var isWithinGeofence: Bool = true
    @Published public var isGeofenceExempt: Bool = false
    @Published public var tempDeploymentBanner: String = ""
    @Published public var nearestCheckInTargetName: String = ""
    @Published public var effectiveGeofenceRadius: Double = 250.0
    @Published public var isLoadingConfig: Bool = false
    @Published public var allowWeekendOvertimeCheckIn: Bool = true
    @Published public var alertLateCheckIn: Bool = true

    // Geofence Blocking Alert (Đồng bộ Android lines 247-270 & 1956-2007)
    @Published public var showGeofenceAlert: Bool = false
    @Published public var geofenceAlertTitle: String = ""
    @Published public var geofenceAlertMessage: String = ""

    // Actions & Feedback
    @Published public var isSubmitting: Bool = false
    @Published public var isLoading: Bool = false
    @Published public var successMessage: String? = nil
    @Published public var errorMessage: String? = nil

    // Device Binding (Anti-Buddy Punching - Đồng bộ Android)
    @Published public var deviceMismatchError: (boundDevice: String, currentDevice: String)? = nil
    
    // Mã thiết bị bền vững lưu trong iOS Keychain (không bị đổi khi gỡ/cài lại app)
    private static let keychainDeviceIdKey = "qltb_attendance_device_id"

    private var cachedDeviceIdValue: String? = nil

    public var currentDeviceId: String {
        if let cached = cachedDeviceIdValue, !cached.isEmpty {
            return cached
        }
        if let saved = KeychainHelper.load(key: Self.keychainDeviceIdKey),
           !saved.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let clean = saved.trimmingCharacters(in: .whitespacesAndNewlines)
            cachedDeviceIdValue = clean
            return clean
        }
        let generated = (UIDevice.current.identifierForVendor?.uuidString ?? UUID().uuidString)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        KeychainHelper.save(key: Self.keychainDeviceIdKey, data: generated)
        cachedDeviceIdValue = generated
        return generated
    }
    
    /// Tra cứu đúng đời máy iPhone/iPad từ mã phần cứng utsname (tránh iOS 16+ chỉ trả về "iPhone - iPhone")
    public static func exactAppleDeviceModelName() -> String {
        var systemInfo = utsname()
        uname(&systemInfo)
        let machine = withUnsafePointer(to: &systemInfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(validatingUTF8: $0) ?? "" }
        }
        let map: [String: String] = [
            // iPhone 8 / X / XR / XS
            "iPhone10,1": "iPhone 8", "iPhone10,4": "iPhone 8",
            "iPhone10,2": "iPhone 8 Plus", "iPhone10,5": "iPhone 8 Plus",
            "iPhone10,3": "iPhone X", "iPhone10,6": "iPhone X",
            "iPhone11,2": "iPhone XS", "iPhone11,4": "iPhone XS Max", "iPhone11,6": "iPhone XS Max",
            "iPhone11,8": "iPhone XR",
            // iPhone 11 / SE2
            "iPhone12,1": "iPhone 11", "iPhone12,3": "iPhone 11 Pro", "iPhone12,5": "iPhone 11 Pro Max",
            "iPhone12,8": "iPhone SE (2nd gen)",
            // iPhone 12
            "iPhone13,1": "iPhone 12 mini", "iPhone13,2": "iPhone 12",
            "iPhone13,3": "iPhone 12 Pro", "iPhone13,4": "iPhone 12 Pro Max",
            // iPhone 13 / SE3
            "iPhone14,4": "iPhone 13 mini", "iPhone14,5": "iPhone 13",
            "iPhone14,2": "iPhone 13 Pro", "iPhone14,3": "iPhone 13 Pro Max",
            "iPhone14,6": "iPhone SE (3rd gen)",
            // iPhone 14
            "iPhone14,7": "iPhone 14", "iPhone14,8": "iPhone 14 Plus",
            "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max",
            // iPhone 15
            "iPhone15,4": "iPhone 15", "iPhone15,5": "iPhone 15 Plus",
            "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max",
            // iPhone 16 / 16e
            "iPhone17,3": "iPhone 16", "iPhone17,4": "iPhone 16 Plus",
            "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max",
            "iPhone17,5": "iPhone 16e",
            // iPhone 17 / Air
            "iPhone18,1": "iPhone 17 Pro", "iPhone18,2": "iPhone 17 Pro Max",
            "iPhone18,3": "iPhone 17", "iPhone18,4": "iPhone Air",
            // Simulator
            "arm64": "iOS Simulator", "x86_64": "iOS Simulator"
        ]
        if let friendly = map[machine] { return friendly }
        if !machine.isEmpty { return machine }
        return UIDevice.current.model
    }

    public var currentDeviceName: String {
        let exactModel = Self.exactAppleDeviceModelName()
        let osVer = UIDevice.current.systemVersion
        let rawId = currentDeviceId.replacingOccurrences(of: "-", with: "")
        let shortTag = rawId.count >= 4 ? String(rawId.suffix(4)).uppercased() : ""
        let verPart = osVer.isEmpty ? "" : " (iOS \(osVer))"
        let tagPart = shortTag.isEmpty ? "" : " • #\(shortTag)"
        return "\(exactModel)\(verPart)\(tagPart)"
    }

    // History (Đồng bộ AttendanceHistoryScreen.kt)
    @Published public var attendanceHistory: [AttendanceRecord] = []
    @Published public var isLoadingHistory: Bool = false
    @Published public var selectedMonth: Date = Date()

    // MARK: - ATTENDANCE & EXPENSE REPORT STATES (ĐỒNG BỘ 1:1 VỚI ANDROID ATTENDANCEREPORTSCREEN.KT)
    @Published public var attendanceReport: AttendanceMonthlyReport = AttendanceMonthlyReport()
    @Published public var expenseReport: TravelExpenseReport = TravelExpenseReport()
    @Published public var selectedReportMonth: String = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        f.dateFormat = "yyyy-MM"
        return f.string(from: Date())
    }()
    @Published public var selectedReportTab: Int = 0 // 0: Chấm Công, 1: Chi Phí, 2: Cấu Hình
    @Published public var isLoadingReport: Bool = false

    // Config Tab Inputs
    @Published public var cfgStandardCheckIn: String = "08:00"
    @Published public var cfgStandardCheckOut: String = "17:00"
    @Published public var cfgDeductHcLunchBreak: Bool = true
    @Published public var cfgHcLunchStart: String = "12:00"
    @Published public var cfgHcLunchEnd: String = "13:00"
    @Published public var cfgShift1CheckIn: String = "07:00"
    @Published public var cfgShift1CheckOut: String = "15:00"
    @Published public var cfgShift2CheckIn: String = "14:00"
    @Published public var cfgShift2CheckOut: String = "22:00"
    @Published public var cfgNightCheckIn: String = "22:00"
    @Published public var cfgNightCheckOut: String = "06:00"
    @Published public var satStartTime: String = "08:00"
    @Published public var satEndTime: String = "12:00"
    @Published public var cfgMaxLateMinutes: String = "15"
    @Published public var cfgGeofenceRadius: String = "250"
    @Published public var cfgTargetAddress: String = ""
    @Published public var cfgTargetLatitude: String = ""
    @Published public var cfgTargetLongitude: String = ""
    @Published public var cfgArrivalRadius: String = "150"
    @Published public var cfgPricePerKm: String = "5000"
    @Published public var cfgTripBaseAllowance: String = "50000"
    @Published public var cfgOvertimeMultiplier: String = "0"
    @Published public var isSavingReportConfig: Bool = false
    @Published public var isGettingCurrentLocation: Bool = false
    @Published public var rejectTripTarget: TravelExpenseRecord? = nil
    @Published public var rejectReasonInput: String = ""

    // Role permissions (Đồng bộ Android lines 293-338 & SuperAdminConfig)
    public var canViewAllReports: Bool {
        let r = userRole.isEmpty ? user.role : userRole
        let em = user.email.lowercased()
        let upperR = r.uppercased()
        return SuperAdminConfig.isSuperAdmin(email: em, role: r) ||
               user.isAdmin || user.isSuperAdmin || user.isHelpDesk || user.isManager ||
               upperR.contains("ADMIN") || upperR.contains("HELPDESK") || upperR == "HD" ||
               upperR.contains("MANAGER") || upperR.contains("QUANLY") || upperR.contains("TRUONG") || upperR == "PHONGBAN"
    }

    public var canAccessExpenseReport: Bool {
        let r = userRole.isEmpty ? user.role : userRole
        let em = user.email.lowercased()
        let upperR = r.uppercased()
        let isAdm = SuperAdminConfig.isSuperAdmin(email: em, role: r) || user.isAdmin || user.isSuperAdmin || upperR.contains("ADMIN")
        let isHd = user.isHelpDesk || upperR.contains("HELPDESK") || upperR == "HD"
        let isMgr = user.isManager || upperR.contains("MANAGER") || upperR.contains("QUANLY") || upperR.contains("TRUONG") || upperR == "PHONGBAN"
        let isTech = user.isTechnician || upperR.contains("KYTHUAT") || upperR.contains("KTV")
        return (isAdm || isHd || isMgr || canViewAllReports) && (!isTech || isAdm || isHd || isMgr)
    }

    public var canAccessConfigTab: Bool {
        let r = userRole.isEmpty ? user.role : userRole
        let em = user.email
        return SuperAdminConfig.isSuperAdmin(email: em, role: r) || user.isAdmin || user.isSuperAdmin || r.uppercased().contains("ADMIN")
    }

    public var canApproveExpense: Bool {
        let r = userRole.isEmpty ? user.role : userRole
        let em = user.email
        let isAdm = SuperAdminConfig.isSuperAdmin(email: em, role: r) || user.isAdmin || user.isSuperAdmin || r.uppercased().contains("ADMIN")
        let isMgr = user.isManager || r.uppercased().contains("MANAGER") || r.uppercased().contains("QUANLY")
        return isAdm || isMgr
    }

    // Computed Stats
    public var totalDays: Int { attendanceHistory.count }
    public var lateDays: Int { attendanceHistory.filter { $0.checkInStatus == "LATE" }.count }
    public var earlyDays: Int { attendanceHistory.filter { $0.checkOutStatus == "EARLY" }.count }
    public var onTimeDays: Int { attendanceHistory.filter { $0.checkInStatus == "ON_TIME" }.count }

    private let locationManager = CLLocationManager()
    private var locationTimeoutWorkItem: DispatchWorkItem? = nil
    private var bestLocationReceived: CLLocation? = nil
    private var sseObserver: NSObjectProtocol? = nil

    public var cleanCompanyId: String {
        let clean = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if clean.isEmpty || clean == "SAIGONCOOP" || clean == "SAIGON CO-OP" || clean == "SAIGON_COOP" {
            return "SGCOOP"
        }
        return clean
    }

    public init(user: User, companyId: String, idToken: String) {
        self.user = user
        let rawComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        self.companyId = (rawComp.isEmpty || rawComp == "SAIGONCOOP" || rawComp == "SAIGON CO-OP" || rawComp == "SAIGON_COOP") ? "SGCOOP" : rawComp
        self.idToken = idToken
        self.userName = user.fullName.isEmpty ? user.email.components(separatedBy: "@").first ?? "" : user.fullName
        self.userMnv = user.maNhanVien
        self.userDeptId = user.departmentId
        self.userDeptName = user.departmentName
        self.userDonVi = user.donVi
        self.userRole = user.role
        super.init()

        self.locationManager.delegate = self
        self.locationManager.desiredAccuracy = kCLLocationAccuracyBest
        self.selectedShiftType = Self.autoDetectShiftType()

        startClockTimer()
        startRealtimeConfigSync()
    }

    deinit {
        clockTimer?.invalidate()
        onsitePingTask?.cancel()
        ticketReturnPingTask?.cancel()
        locationTimeoutWorkItem?.cancel()
        locationManager.stopUpdatingLocation()
        if let obs = sseObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    private var sseConfigDebounceTask: Task<Void, Never>? = nil
    private var sseAttendanceDebounceTask: Task<Void, Never>? = nil
    private var sseShiftDebounceTask: Task<Void, Never>? = nil
    private var lastGpsUiPublishAt: Date = .distantPast
    private var lastGpsUiLocation: CLLocation? = nil

    private func startRealtimeConfigSync() {
        if let obs = sseObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        sseObserver = NotificationCenter.default.addObserver(
            forName: SseRealtimeClient.didReceiveChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self = self,
                  let col = note.userInfo?["collectionPath"] as? String else { return }
            let docId = (note.userInfo?["docId"] as? String ?? "").lowercased()
            let lower = col.lowercased()
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                let myEmailLower = self.user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if lower.contains("system_config") || lower.hasSuffix("/config") || lower == "config" {
                    self.sseConfigDebounceTask?.cancel()
                    self.sseConfigDebounceTask = Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        guard !Task.isCancelled, let self = self else { return }
                        self.fetchTravelExpenseConfig()
                    }
                } else if lower.contains("shift_schedules") {
                    self.sseShiftDebounceTask?.cancel()
                    self.sseShiftDebounceTask = Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        guard !Task.isCancelled, let self = self else { return }
                        self.fetchWeeklyShiftSchedule()
                        self.fetchMyApprovedOtToday()
                    }
                } else if lower.contains("attendance") {
                    // Bỏ qua SSE chấm công của nhân viên khác để tránh bão 1.141 request vào 8h sáng
                    if !docId.isEmpty && !myEmailLower.isEmpty && docId.contains("@") && !docId.contains(myEmailLower) {
                        return
                    }
                    self.sseAttendanceDebounceTask?.cancel()
                    self.sseAttendanceDebounceTask = Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 2_500_000_000)
                        guard !Task.isCancelled, let self = self else { return }
                        self.fetchTodayAttendance()
                        self.fetchUserMonthAttendanceCount()
                    }
                } else if lower.contains("overtime_requests") {
                    self.sseShiftDebounceTask?.cancel()
                    self.sseShiftDebounceTask = Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        guard !Task.isCancelled, let self = self else { return }
                        self.fetchMyApprovedOtToday()
                    }
                }
            }
        }
    }

    private static let cachedTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    private static let cachedDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "vi_VN")
        f.dateFormat = "EEEE, dd/MM/yyyy"
        return f
    }()

    // MARK: - REALTIME CLOCK (Đồng hồ giây tách sang TimelineView ở AttendanceCheckInView để tránh re-render toàn ViewModel mỗi 1s)
    public func startClockTimer() {
        clockTimer?.invalidate()
        clockTimer = nil
        updateClockStrings()
    }

    private func updateClockStrings() {
        let now = Date()
        currentTimeString = Self.cachedTimeFormatter.string(from: now)
        let rawDateStr = Self.cachedDateFormatter.string(from: now)
        currentDateString = rawDateStr.prefix(1).capitalized + rawDateStr.dropFirst()
    }

    // Tạm ẩn tab Ca 3 (Ca đêm) vì ban đêm dùng lịch OT; bật lại bằng cách đổi thành true khi cần
    public static let showNightShiftTab: Bool = false

    // MARK: - AUTO DETECT CA (ĐỒNG BỘ ANDROID AttendanceCheckInScreen.kt)
    public static func autoDetectShiftType() -> String {
        let hour = Calendar.current.component(.hour, from: Date())
        if hour >= 6 && hour <= 12 { return "HC" }
        else if hour >= 13 && hour <= 20 { return "SHIFT_2" }
        else { return showNightShiftTab ? "NIGHT" : "SHIFT_2" }
    }

    // MARK: - GPS & LOCATION (ĐỒNG BỘ ĐỘ CHÍNH XÁC CAO & REVERSE GEOCODING ĐẦY ĐỦ 1:1 ANDROID)
    private var lastGeocodedCoord: CLLocationCoordinate2D? = nil

    public func startUpdatingLocation() {
        guard !isLocating else { return }
        isLocating = true
        bestLocationReceived = nil
        lastGeocodedCoord = nil
        locationTimeoutWorkItem?.cancel()

        // Luôn dừng phiên CoreLocation cũ trước khi bắt đầu lại để ép iOS xóa cache tọa độ cũ
        locationManager.stopUpdatingLocation()
        locationManager.requestWhenInUseAuthorization()

        let authStatus = locationManager.authorizationStatus
        if authStatus == .denied || authStatus == .restricted {
            isLocating = false
            currentAddress = "Chưa có quyền truy cập Vị trí. Vào Cài đặt → Quyền riêng tư → Vị trí để bật."
            return
        }

        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = kCLDistanceFilterNone // Nhận toạ độ liên tục khi bắt đầu để không bị giữ toạ độ cũ
        locationManager.startUpdatingLocation()
        locationManager.requestLocation()

        // Hạn chế timeout 10 giây: Đủ thời gian cho chip GPS/Wi-Fi bắt tọa độ thực tế kể cả trong siêu thị mái kín
        let timeoutItem = DispatchWorkItem { [weak self] in
            guard let self = self, self.isLocating else { return }
            self.locationManager.stopUpdatingLocation()
            self.isLocating = false
            if let best = self.bestLocationReceived {
                self.processFinalLocation(best)
            } else if let cur = self.currentLocation {
                if self.currentAddress.contains("Đang xác định") || self.currentAddress.isEmpty {
                    let fallbackLoc = CLLocation(latitude: cur.latitude, longitude: cur.longitude)
                    self.processFinalLocation(fallbackLoc)
                }
            } else {
                self.currentAddress = "Chưa có tín hiệu GPS. Vui lòng kiểm tra quyền Vị trí hoặc bấm Làm mới."
            }
        }
        locationTimeoutWorkItem = timeoutItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 10.0, execute: timeoutItem)
    }

    public func refreshLocation() {
        locationTimeoutWorkItem?.cancel()
        locationTimeoutWorkItem = nil
        locationManager.stopUpdatingLocation()
        lastGeocodedCoord = nil
        bestLocationReceived = nil
        isLocating = false
        currentAddress = "Đang xác định vị trí GPS..."
        startUpdatingLocation()
    }

    public nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }

        // 1. Bỏ qua tọa độ cache cũ quá 30 giây (tránh dính vị trí lúc ở nhà trước khi chạy tới siêu thị)
        let locationAge = abs(loc.timestamp.timeIntervalSinceNow)
        if locationAge > 30.0 {
            return
        }

        // 2. Bỏ qua tọa độ lỗi hoặc sai số quá lớn (>150m; mở rộng 150m thay vì 100m để bắt được Wi-Fi/5G trong siêu thị mái kín)
        if loc.horizontalAccuracy < 0 || loc.horizontalAccuracy > 150.0 {
            return
        }
        if #available(iOS 15.0, *) {
            if loc.sourceInformation?.isSimulatedBySoftware == true {
                Task { @MainActor in
                    self.currentLocation = nil
                    self.bestLocationReceived = nil
                    self.currentAddress = "⚠️ Phát hiện GPS giả lập! Vui lòng tắt ứng dụng giả định vị."
                }
                return
            }
        }

        Task { @MainActor in
            // Lưu lại vị trí tốt nhất (ưu tiên mẫu chính xác hơn HOẶC mới hơn >= 8s / dịch chuyển >= 50m)
            if let existing = self.bestLocationReceived {
                let isMoreAccurate = loc.horizontalAccuracy <= existing.horizontalAccuracy
                let isSignificantlyNewer = loc.timestamp.timeIntervalSince(existing.timestamp) >= 8.0
                let hasMoved = loc.distance(from: existing) >= 50.0
                if isMoreAccurate || isSignificantlyNewer || hasMoved {
                    self.bestLocationReceived = loc
                }
            } else {
                self.bestLocationReceived = loc
            }

            // Giãn nhịp cập nhật UI GPS (chỉ đẩy @Published khi chưa có toạ độ, dịch chuyển >= 5m hoặc >= 3s)
            // Tránh bão re-render 5 @Published mỗi giây làm đơ màn hình Chấm công trên iOS 18/26
            let nowGps = Date()
            let shouldPublishUi: Bool = {
                if self.currentLocation == nil { return true }
                if nowGps.timeIntervalSince(self.lastGpsUiPublishAt) >= 3.0 { return true }
                if let prev = self.lastGpsUiLocation, loc.distance(from: prev) >= 5.0 { return true }
                return false
            }()
            if shouldPublishUi {
                self.lastGpsUiPublishAt = nowGps
                self.lastGpsUiLocation = loc
                self.currentLocation = loc.coordinate
                self.calculateGeofenceDistance(loc: loc.coordinate)
            }

            // Giải mã địa chỉ ngay khi nhận mẫu tươi đầu tiên nếu đang kẹt chữ "Đang xác định..."
            if self.currentAddress.contains("Đang xác định") || self.currentAddress.contains("Chưa có") {
                self.processFinalLocation(loc)
            }

            // Nếu độ chính xác đã tốt (<= 65m) trên mẫu tươi VÀ không đang trong hành trình di chuyển Onsite / Về Hub → dừng sớm để tiết kiệm pin
            let isMovingTripActive =
                self.activeOnsiteTrip?.tripStatus == "EN_ROUTE_TO_ONSITE" ||
                self.activeOnsiteTrip?.tripStatus == "ARRIVED_ONSITE" ||
                self.activeOnsiteTrip?.tripStatus == "RETURNING_TO_HUB" ||
                self.activeTicketReturnTrip?.status == "RETURNING"
            if loc.horizontalAccuracy <= 65.0 && !isMovingTripActive {
                self.locationTimeoutWorkItem?.cancel()
                self.locationManager.stopUpdatingLocation()
                self.isLocating = false
                self.processFinalLocation(loc)
            }
        }
    }

    public nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            // requestLocation() đôi khi báo lỗi kCLErrorLocationUnknown tạm thời khi chip GPS đang khởi động — bỏ qua nếu vẫn đang lắng nghe startUpdatingLocation()
            if let clErr = error as? CLError, clErr.code == .locationUnknown, self.isLocating {
                return
            }
            if let best = self.bestLocationReceived {
                self.isLocating = false
                self.processFinalLocation(best)
            } else if self.currentLocation == nil {
                self.isLocating = false
                self.currentAddress = "Chưa có tín hiệu GPS. Vui lòng bật Định vị."
            } else {
                self.isLocating = false
            }
        }
    }

    // Tự động làm mới định vị khi user bật/đổi quyền GPS từ Settings và quay lại app
    public nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            switch status {
            case .authorizedWhenInUse, .authorizedAlways:
                // GPS vừa được cấp quyền hoặc bật lại → ép làm mới tọa độ mới nhất ngay
                if !self.isLocating {
                    self.refreshLocation()
                }
            case .denied, .restricted:
                self.isLocating = false
                self.currentAddress = "Chưa có quyền truy cập Vị trí. Vào Cài đặt → Quyền riêng tư → Vị trí để bật."
            default:
                break
            }
        }
    }

    private func processFinalLocation(_ loc: CLLocation) {
        self.currentLocation = loc.coordinate
        self.calculateGeofenceDistance(loc: loc.coordinate)

        // Kiểm tra xem toạ độ này đã được geocode gần đây chưa (< 15 mét)
        if let last = lastGeocodedCoord {
            let lastLoc = CLLocation(latitude: last.latitude, longitude: last.longitude)
            if loc.distance(from: lastLoc) < 15.0 && !self.currentAddress.contains("Đang xác định") && !self.currentAddress.contains("Tọa độ:") {
                return // Đã có địa chỉ ổn định cho vị trí này, không chạy lại geocoding để tránh nhấp nháy thẻ
            }
        }
        self.lastGeocodedCoord = loc.coordinate

        // Lớp 1: API server (/api/geocode/reverse) — nguồn chung với Android/Web nên cùng toạ độ ra cùng địa chỉ
        Self.fetchServerAddress(latitude: loc.coordinate.latitude, longitude: loc.coordinate.longitude) { [weak self] serverAddr in
            guard let self = self else { return }
            if let serverAddr = serverAddr, !serverAddr.isEmpty {
                Task { @MainActor in
                    self.currentAddress = serverAddr
                }
                return
            }
            // Server không trả được địa chỉ → dùng geocoder của thiết bị
            self.resolveAddressOnDevice(loc)
        }
    }

    // MARK: - SERVER REVERSE GEOCODE (NGUỒN ĐỊA CHỈ CHUNG CÁC NỀN TẢNG)
    public static func fetchServerAddress(latitude: Double, longitude: Double, completion: @escaping (String?) -> Void) {
        guard let url = URL(string: "\(ServerConfig.serverBaseUrl)/api/geocode/reverse?lat=\(latitude)&lng=\(longitude)") else {
            completion(nil)
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 6.0
        URLSession.shared.dataTask(with: request) { data, response, error in
            guard error == nil,
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let address = json["address"] as? String else {
                completion(nil)
                return
            }
            let clean = address.trimmingCharacters(in: .whitespacesAndNewlines)
            completion(clean.isEmpty ? nil : clean)
        }.resume()
    }

    private func resolveAddressOnDevice(_ loc: CLLocation) {
        // Lớp 2: Apple CLGeocoder chạy native trên iOS, lập tức cập nhật địa chỉ thực tế khi di chuyển
        CLGeocoder().reverseGeocodeLocation(loc) { [weak self] placemarks, _ in
            guard let self = self else { return }
            var appleAddr = ""
            if let p = placemarks?.first {
                appleAddr = Self.formatPlacemarkAddress(p)
            }
            if appleAddr.isEmpty {
                appleAddr = String(format: "Tọa độ: %.5f, %.5f", loc.coordinate.latitude, loc.coordinate.longitude)
            }
            let cleanApple = Self.sanitizeVietnameseAddress(appleAddr)

            Task { @MainActor in
                // Luôn cập nhật địa chỉ từ Apple Geocoder nếu chưa có phản hồi từ Google Maps
                self.currentAddress = cleanApple
            }
        }

        // Lớp 3: OpenStreetMap Nominatim làm fallback dự phòng
        Self.fetchNominatimAddress(latitude: loc.coordinate.latitude, longitude: loc.coordinate.longitude) { [weak self] osmAddress in
            guard let self = self else { return }
            if let osmAddress = osmAddress, !osmAddress.isEmpty {
                let cleanOsm = Self.sanitizeVietnameseAddress(osmAddress)
                Task { @MainActor in
                    if self.currentAddress.contains("Tọa độ:") || self.currentAddress.contains("Chưa có") || self.currentAddress.contains("Đang xác định") {
                        self.currentAddress = cleanOsm
                    }
                }
            }
        }
    }

    // MARK: - UNIVERSAL VIETNAMESE ADDRESS SANITIZER (CHUẨN HÓA TOÀN DIỆN 100% ĐỊA DANH VIỆT NAM)
    public static func sanitizeVietnameseAddress(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return text }

        // 1. Chuẩn hóa tất cả các biến thể viết tắt hành chính Việt Nam:
        // "X. Tân Long Hội" hoặc "X Tân Long Hội" -> "Xã Tân Long Hội"
        text = text.replacingOccurrences(of: #"(?i)\bX\.\s*"#, with: "Xã ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\bX\s+(?=[A-ZÀ-Ỹ])"#, with: "Xã ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"(?i)\bP\.\s*"#, with: "Phường ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\bP\s+(?=[A-ZÀ-Ỹ\d])"#, with: "Phường ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"(?i)\bTT\.\s*"#, with: "Thị Trấn ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\bTT\s+(?=[A-ZÀ-Ỹ])"#, with: "Thị Trấn ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"(?i)\bH\.\s*"#, with: "Huyện ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"(?i)\bQ\.\s*"#, with: "Quận ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"(?i)\bTP\.\s*"#, with: "TP. ", options: .regularExpression)

        // 2. Loại bỏ đường huyện/tỉnh lộ/quốc lộ đứng đầu nếu phía sau đã có địa danh (ấp/xã/huyện)
        // Ví dụ: "Đường Huyện 35, Xã Tân Long Hội, Vĩnh Long" -> "Xã Tân Long Hội, Vĩnh Long"
        text = text.replacingOccurrences(of: #"^(?:Đường Huyện|Đường Tỉnh|Quốc Lộ|Quốc lộ|Tỉnh Lộ|Tỉnh lộ|ĐH|ĐT|QL)\s*\d+,\s*"#, with: "", options: [.regularExpression, .caseInsensitive])

        // 3. Xóa postcode ở cuối (5-6 chữ số: ", 85000")
        text = text.replacingOccurrences(of: #",\s*\d{5,6}$"#, with: "", options: .regularExpression)

        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - GOOGLE MAPS GEOCODING API (CHỈ CHẠY KHI ĐƯỢC CẤU HÌNH API KEY HỢP LỆ)
    public static func fetchGoogleMapsAddress(latitude: Double, longitude: Double, completion: @escaping (String?) -> Void) {
        let apiKey = ""
        guard !apiKey.isEmpty else {
            completion(nil)
            return
        }
        let urlString = "https://maps.googleapis.com/maps/api/geocode/json?latlng=\(latitude),\(longitude)&key=\(apiKey)&language=vi"
        guard let url = URL(string: urlString) else {
            completion(nil)
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 4.0

        URLSession.shared.dataTask(with: request) { data, _, error in
            guard let data = data, error == nil else {
                completion(nil)
                return
            }
            do {
                if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let status = json["status"] as? String, status == "OK",
                   let results = json["results"] as? [[String: Any]],
                   let first = results.first,
                   let formattedAddress = first["formatted_address"] as? String {
                    completion(formattedAddress.trimmingCharacters(in: .whitespacesAndNewlines))
                } else {
                    completion(nil)
                }
            } catch {
                completion(nil)
            }
        }.resume()
    }


    // MARK: - VIETNAMESE ADDRESS FORMATTER (ĐỒNG BỘ 1:1 VỚI ANDROID GEOCODER)
    public static func formatPlacemarkAddress(_ p: CLPlacemark) -> String {
        var parts: [String] = []

        let subNumber = p.subThoroughfare?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let street = p.thoroughfare?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = p.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rawSubLoc = p.subLocality?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let subAdmin = p.subAdministrativeArea?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rawLoc = p.locality?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let admin = p.administrativeArea?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        func isHighway(_ str: String) -> Bool {
            let s = str.trimmingCharacters(in: .whitespacesAndNewlines)
            return s.hasPrefix("Đường Huyện") || s.hasPrefix("Đường Tỉnh") ||
                   s.hasPrefix("Quốc Lộ") || s.hasPrefix("QL ") ||
                   s.hasPrefix("ĐT ") || s.hasPrefix("ĐH ") ||
                   s.hasPrefix("National Road") || s.hasPrefix("Provincial Road") ||
                   s.hasPrefix("County Road") || s.hasPrefix("Highway") ||
                   s.hasPrefix("Tỉnh Lộ")
        }

        func cleanAdminPrefix(_ s: String) -> String {
            var res = s
            if res.hasPrefix("X. ") { res = "Xã " + res.dropFirst(3) }
            else if res.hasPrefix("X ") { res = "Xã " + res.dropFirst(2) }
            else if res.hasPrefix("P. ") { res = "Phường " + res.dropFirst(3) }
            else if res.hasPrefix("P ") { res = "Phường " + res.dropFirst(2) }
            else if res.hasPrefix("TT. ") { res = "Thị Trấn " + res.dropFirst(4) }
            return res.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let subLoc = cleanAdminPrefix(rawSubLoc)
        let loc = cleanAdminPrefix(rawLoc)

        // 1. Số nhà & Tên đường (bỏ qua tên đường huyện)
        var streetLine = ""
        if !street.isEmpty && !isHighway(street) {
            streetLine = !subNumber.isEmpty ? (street.hasPrefix(subNumber) ? street : "\(subNumber) \(street)") : street
        }

        // Tên điểm / Landmark / Ấp / Thôn nếu có trong name (và không phải đường huyện)
        if !name.isEmpty && !isHighway(name) && !name.localizedCaseInsensitiveContains(street) {
            if streetLine.isEmpty {
                streetLine = !subNumber.isEmpty && !name.hasPrefix(subNumber) ? "\(subNumber) \(name)" : name
            } else if !streetLine.localizedCaseInsensitiveContains(name) {
                streetLine = "\(name), \(streetLine)"
            }
        } else if streetLine.isEmpty && !subNumber.isEmpty {
            streetLine = "Số \(subNumber)"
        }

        // Kiểm tra areasOfInterest (ví dụ: Ấp Tân Thiềng)
        if let aoi = p.areasOfInterest?.first, !aoi.isEmpty && !isHighway(aoi) {
            if streetLine.isEmpty {
                streetLine = !subNumber.isEmpty ? "\(subNumber) \(aoi)" : aoi
            } else if !streetLine.localizedCaseInsensitiveContains(aoi) {
                streetLine = "\(streetLine), \(aoi)"
            }
        }

        if !streetLine.isEmpty {
            parts.append(streetLine)
        }

        // 2. Phường / Xã
        if !subLoc.isEmpty && !parts.contains(where: { $0.localizedCaseInsensitiveContains(subLoc) }) {
            parts.append(subLoc)
        }

        // 3. Quận / Huyện
        if !subAdmin.isEmpty && !parts.contains(where: { $0.localizedCaseInsensitiveContains(subAdmin) }) {
            parts.append(subAdmin)
        }

        // 4. Thành phố / Thị xã
        if !loc.isEmpty && !parts.contains(where: { $0.localizedCaseInsensitiveContains(loc) }) && !admin.localizedCaseInsensitiveContains(loc) {
            parts.append(loc)
        }

        // 5. Tỉnh
        if !admin.isEmpty && !parts.contains(where: { $0.localizedCaseInsensitiveContains(admin) || admin.localizedCaseInsensitiveContains($0) }) {
            parts.append(admin)
        }

        let manualJoined = parts.joined(separator: ", ")
        if !manualJoined.isEmpty {
            return sanitizeVietnameseAddress(manualJoined)
        }

        // Fallback CNPostalAddressFormatter nếu manualJoined trống
        if let postalAddress = p.postalAddress {
            let raw = CNPostalAddressFormatter.string(from: postalAddress, style: .mailingAddress)
            let cleaned = raw.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: ", ")
            if !cleaned.isEmpty {
                return sanitizeVietnameseAddress(cleaned)
            }
        }

        return ""
    }

    // MARK: - OPENSTREETMAP NOMINATIM REVERSE GEOCODING (ĐỊNH VỊ CHÍNH XÁC SỐ NHÀ, ẤP, THÔN, TÒA NHÀ)
    public static func fetchNominatimAddress(latitude: Double, longitude: Double, completion: @escaping (String?) -> Void) {
        let urlString = "https://nominatim.openstreetmap.org/reverse?format=json&lat=\(latitude)&lon=\(longitude)&zoom=18&addressdetails=1&accept-language=vi"
        guard let url = URL(string: urlString) else {
            completion(nil)
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("ITServiceAssets_iOS/1.3.4 (contact@sgcoop.vn)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 4.0

        URLSession.shared.dataTask(with: request) { data, _, error in
            guard let data = data, error == nil else {
                completion(nil)
                return
            }
            do {
                if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    if let addrDict = json["address"] as? [String: Any] {
                        var parts: [String] = []

                        // 1. Tên địa điểm / Tòa nhà / Điểm tiện ích / Cửa hàng
                        let placeName = (json["name"] as? String) ??
                                        (addrDict["amenity"] as? String) ??
                                        (addrDict["building"] as? String) ??
                                        (addrDict["office"] as? String) ??
                                        (addrDict["shop"] as? String) ?? ""
                        let trimmedPlaceName = placeName.trimmingCharacters(in: .whitespacesAndNewlines)

                        // 2. Số nhà & Tên đường
                        let houseNum = (addrDict["house_number"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        let road = ((addrDict["road"] as? String) ??
                                    (addrDict["pedestrian"] as? String) ??
                                    (addrDict["residential"] as? String) ??
                                    (addrDict["street"] as? String))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

                        // Phát hiện đường huyện/tỉnh/quốc lộ — không phải tên đường dân sinh
                        let isHighwayRoute = road.hasPrefix("Đường Huyện") || road.hasPrefix("Đường Tỉnh") ||
                                             road.hasPrefix("Quốc Lộ") || road.hasPrefix("QL ") ||
                                             road.hasPrefix("ĐT ") || road.hasPrefix("ĐH ") ||
                                             road.hasPrefix("National Road") || road.hasPrefix("Provincial Road") ||
                                             road.hasPrefix("County Road") || road.hasPrefix("Highway")

                        // Lấy hamlet trước để quyết định có dùng road không
                        let hamlet = ((addrDict["hamlet"] as? String) ??
                                      (addrDict["neighbourhood"] as? String) ??
                                      (addrDict["isolated_dwelling"] as? String) ??
                                      (addrDict["allotments"] as? String))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

                        // Nếu road là đường huyện/quốc lộ VÀ đã có hamlet → bỏ road (hamlet mô tả vị trí tốt hơn)
                        let useHamletInsteadOfRoad = isHighwayRoute && !hamlet.isEmpty
                        let effectiveRoad = useHamletInsteadOfRoad ? "" : road

                        var streetPart = ""
                        if !houseNum.isEmpty && !effectiveRoad.isEmpty {
                            // Có số nhà + đường dân sinh → "56 Tên Đường"
                            streetPart = "\(houseNum) \(effectiveRoad)"
                        } else if !effectiveRoad.isEmpty {
                            streetPart = effectiveRoad
                        }
                        // Nếu road bị bỏ (highway), houseNum sẽ ghép vào hamlet bên dưới

                        if !trimmedPlaceName.isEmpty && !streetPart.isEmpty {
                            if !streetPart.localizedCaseInsensitiveContains(trimmedPlaceName) && !trimmedPlaceName.localizedCaseInsensitiveContains(streetPart) {
                                parts.append(trimmedPlaceName)
                                parts.append(streetPart)
                            } else {
                                parts.append(streetPart)
                            }
                        } else if !trimmedPlaceName.isEmpty {
                            parts.append(trimmedPlaceName)
                        } else if !streetPart.isEmpty {
                            parts.append(streetPart)
                        }

                        // 3. Ấp / Thôn / Xóm / Khu phố / Tổ (CỰC KỲ QUAN TRỌNG TẠI VIỆT NAM)
                        // Khi road là đường huyện/quốc lộ bị bỏ, ghép số nhà vào hamlet: "56 Tân Thiền" (như Android)
                        if !hamlet.isEmpty && !parts.contains(where: { $0.localizedCaseInsensitiveContains(hamlet) }) {
                            if useHamletInsteadOfRoad && !houseNum.isEmpty {
                                parts.append("\(houseNum) \(hamlet)")
                            } else {
                                parts.append(hamlet)
                            }
                        }

                        // 4. Phường / Xã / Thị trấn (village, suburb, quarter, town)
                        let ward = ((addrDict["village"] as? String) ??
                                    (addrDict["suburb"] as? String) ??
                                    (addrDict["quarter"] as? String) ??
                                    (addrDict["town"] as? String) ??
                                    (addrDict["municipality"] as? String))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

                        // Chuẩn hóa viết tắt từ OSM: "X " → "Xã ", "P " → "Phường ", "TT " → "Thị Trấn "
                        var normalizedWard = ward.trimmingCharacters(in: .whitespacesAndNewlines)
                        if normalizedWard.hasPrefix("X ") {
                            normalizedWard = "Xã " + normalizedWard.dropFirst(2)
                        } else if normalizedWard.hasPrefix("P ") {
                            normalizedWard = "Phường " + normalizedWard.dropFirst(2)
                        } else if normalizedWard.hasPrefix("P. ") {
                            normalizedWard = "Phường " + normalizedWard.dropFirst(3)
                        } else if normalizedWard.hasPrefix("TT ") {
                            normalizedWard = "Thị Trấn " + normalizedWard.dropFirst(3)
                        }
                        let trimmedWard = normalizedWard
                        if !trimmedWard.isEmpty && !parts.contains(where: { $0.localizedCaseInsensitiveContains(trimmedWard) }) {
                            parts.append(trimmedWard)
                        }

                        // 5. Quận / Huyện / Thị xã (county, city_district, district, borough)
                        let district = ((addrDict["county"] as? String) ??
                                        (addrDict["city_district"] as? String) ??
                                        (addrDict["district"] as? String) ??
                                        (addrDict["borough"] as? String))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        let trimmedDistrict = district.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmedDistrict.isEmpty && !parts.contains(where: { $0.localizedCaseInsensitiveContains(trimmedDistrict) }) {
                            parts.append(trimmedDistrict)
                        }

                        // 6. Tỉnh / Thành phố trực thuộc TW (state, city, province)
                        let city = ((addrDict["state"] as? String) ??
                                    (addrDict["city"] as? String) ??
                                    (addrDict["province"] as? String))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        let trimmedCity = city.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmedCity.isEmpty && !parts.contains(where: { $0.localizedCaseInsensitiveContains(trimmedCity) || city.localizedCaseInsensitiveContains($0) }) {
                            parts.append(trimmedCity)
                        }

                        if !parts.isEmpty {
                            completion(sanitizeVietnameseAddress(parts.joined(separator: ", ")))
                            return
                        }
                    }

                    // Fallback: display_name làm sạch postcode & Việt Nam
                    if let rawDisplay = json["display_name"] as? String {
                        completion(sanitizeVietnameseAddress(rawDisplay))
                        return
                    }
                }
                completion(nil)
            } catch {
                completion(nil)
            }
        }.resume()
    }

    // MARK: - BIGDATACLOUD REVERSE GEOCODING (DỰ PHÒNG KHÔNG CẦN API KEY)
    public static func fetchBigDataCloudAddress(latitude: Double, longitude: Double, completion: @escaping (String?) -> Void) {
        let urlString = "https://api.bigdatacloud.net/data/reverse-geocode-client?latitude=\(latitude)&longitude=\(longitude)&localityLanguage=vi"
        guard let url = URL(string: urlString) else {
            completion(nil)
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 4.0

        URLSession.shared.dataTask(with: request) { data, _, error in
            guard let data = data, error == nil else {
                completion(nil)
                return
            }
            do {
                if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    var parts: [String] = []

                    // Xã / Phường
                    if let locality = (json["locality"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !locality.isEmpty {
                        parts.append(locality)
                    }

                    // Các cấp hành chính Huyện, Tỉnh
                    if let info = json["localityInfo"] as? [String: Any],
                       let adminList = info["administrative"] as? [[String: Any]] {
                        for item in adminList {
                            if let name = (item["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                               !name.isEmpty,
                               name != "Việt Nam",
                               !name.contains("Đồng bằng"),
                               !parts.contains(where: { $0.localizedCaseInsensitiveContains(name) }) {
                                parts.append(name)
                            }
                        }
                    }

                    if !parts.isEmpty {
                        completion(parts.joined(separator: ", "))
                        return
                    }
                }
                completion(nil)
            } catch {
                completion(nil)
            }
        }.resume()
    }

    private func calculateGeofenceDistance(loc: CLLocationCoordinate2D) {
        let isBusinessTrip = self.scheduledShiftCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "CT"
        let exempt = travelConfig.isGeofenceExempt(userEmail: self.user.email, userCluster: self.user.maKhuVuc) || isBusinessTrip
        if self.isGeofenceExempt != exempt { self.isGeofenceExempt = exempt }
        let targets = travelConfig.checkInLocationsForUser(self.user.email, userCluster: self.user.maKhuVuc)
        guard !targets.isEmpty else {
            if self.distanceToWorkMeters != nil { self.distanceToWorkMeters = nil }
            if !self.isWithinGeofence { self.isWithinGeofence = true }
            if !self.nearestCheckInTargetName.isEmpty { self.nearestCheckInTargetName = "" }
            if self.effectiveGeofenceRadius != travelConfig.geofenceRadiusMeters { self.effectiveGeofenceRadius = travelConfig.geofenceRadiusMeters }
            return
        }
        let current = CLLocation(latitude: loc.latitude, longitude: loc.longitude)
        var matchedTarget: CheckInLocation? = nil
        var matchedDist: Double = .greatestFiniteMagnitude
        var matchedRadius: Double = travelConfig.geofenceRadiusMeters

        var nearestTarget: CheckInLocation? = nil
        var minDist: Double = .greatestFiniteMagnitude
        var nearestRadius: Double = travelConfig.geofenceRadiusMeters

        for item in targets {
            let target = CLLocation(latitude: item.lat, longitude: item.lng)
            let dist = current.distance(from: target)
            let effR = (item.radiusMeters ?? 0) > 0 ? (item.radiusMeters ?? travelConfig.geofenceRadiusMeters) : travelConfig.geofenceRadiusMeters
            if dist < minDist {
                minDist = dist
                nearestTarget = item
                nearestRadius = effR
            }
            if dist <= effR && dist < matchedDist {
                matchedDist = dist
                matchedTarget = item
                matchedRadius = effR
            }
        }

        let newDist = matchedTarget != nil ? matchedDist : minDist
        let newWithin = matchedTarget != nil
        let newName = matchedTarget?.name ?? (nearestTarget?.name ?? (travelConfig.targetAddress.isEmpty ? "Trụ sở công ty" : travelConfig.targetAddress))
        let newRadius = matchedTarget != nil ? matchedRadius : nearestRadius

        if self.distanceToWorkMeters == nil || abs((self.distanceToWorkMeters ?? 0) - newDist) >= 1.0 {
            self.distanceToWorkMeters = newDist
        }
        if self.isWithinGeofence != newWithin { self.isWithinGeofence = newWithin }
        if self.nearestCheckInTargetName != newName { self.nearestCheckInTargetName = newName }
        if self.effectiveGeofenceRadius != newRadius { self.effectiveGeofenceRadius = newRadius }
    }

    // MARK: - VALIDATE LOCATION FOR ATTENDANCE (HỖ TRỢ ĐA ĐIỂM CHECK-IN & MIỄN KHÓA GPS — ĐỒNG BỘ ANDROID)
    public func validateLocationForAttendance() -> Bool {
        if !travelConfig.strictGeofenceBlocking {
            return true
        }

        guard let loc = currentLocation, loc.latitude != 0, loc.longitude != 0 else {
            geofenceAlertTitle = "Chưa Có Tín Hiệu GPS"
            geofenceAlertMessage = "Không xác định được vị trí GPS hiện tại của thiết bị.\n\nVui lòng bật Vị trí (GPS) trên iPhone và bấm 'Cập nhật GPS' để hệ thống xác thực trước khi điểm danh."
            showGeofenceAlert = true
            return false
        }

        if travelConfig.isGeofenceExempt(userEmail: self.user.email, userCluster: self.user.maKhuVuc) ||
           self.scheduledShiftCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "CT" {
            self.isGeofenceExempt = true
            return true
        }

        let targets = travelConfig.checkInLocationsForUser(self.user.email, userCluster: self.user.maKhuVuc)
        if !targets.isEmpty {
            let current = CLLocation(latitude: loc.latitude, longitude: loc.longitude)
            var withinAny = false
            var nearestLoc: CheckInLocation? = nil
            var minDist: Double = .greatestFiniteMagnitude
            var nearestRadius: Double = travelConfig.geofenceRadiusMeters

            for item in targets {
                let target = CLLocation(latitude: item.lat, longitude: item.lng)
                let dist = current.distance(from: target)
                let effR = (item.radiusMeters ?? 0) > 0 ? (item.radiusMeters ?? travelConfig.geofenceRadiusMeters) : travelConfig.geofenceRadiusMeters
                if dist <= effR {
                    withinAny = true
                    break
                }
                if dist < minDist {
                    minDist = dist
                    nearestLoc = item
                    nearestRadius = effR
                }
            }

            if !withinAny {
                let targetAddr = (nearestLoc?.name.isEmpty == false) ? (nearestLoc?.name ?? "Trụ sở công ty") : "Trụ sở công ty"
                let countInfo = targets.count > 1 ? "\n(Hệ thống đang cấu hình \(targets.count) điểm check-in hợp lệ)" : ""
                geofenceAlertTitle = "Ngoài Vùng Chấm Công Hợp Lệ"
                geofenceAlertMessage = "Bạn đang ở cách điểm check-in gần nhất \(Int(minDist))m (vượt quá bán kính cho phép \(Int(nearestRadius))m).\n\n📍 Điểm gần nhất: \(targetAddr)\(countInfo)\n\nVui lòng di chuyển đến đúng vị trí quy định để điểm danh ca làm việc!"
                showGeofenceAlert = true
                return false
            }
        }
        return true
    }

    // MARK: - LOAD INITIAL DATA
    public func loadInitialData() {
        Task {
            fetchUserProfileRealtime()
            fetchTravelExpenseConfig()
            fetchWeeklyShiftSchedule()
            fetchMyApprovedOtToday()
            fetchTodayAttendance()
            fetchUserMonthAttendanceCount()
        }
    }

    private func parseOnsiteTripJson(_ obj: [String: Any]?) -> ScheduledOnsiteTrip? {
        guard let obj = obj else { return nil }
        let st = (obj["tripStatus"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !st.isEmpty else { return nil }
        func dbl(_ k: String) -> Double {
            if let v = obj[k] as? Double { return v }
            if let v = obj[k] as? Int { return Double(v) }
            if let v = obj[k] as? String { return Double(v) ?? 0 }
            return 0
        }
        return ScheduledOnsiteTrip(
            id: (obj["id"] as? String) ?? "",
            tripStatus: st,
            scheduledShiftCode: (obj["scheduledShiftCode"] as? String) ?? "S",
            scheduledShiftLabel: (obj["scheduledShiftLabel"] as? String) ?? "S-Onsite",
            toDonVi: (obj["toDonVi"] as? String) ?? "",
            hubLat: dbl("hubLat"),
            hubLng: dbl("hubLng"),
            hubName: (obj["hubName"] as? String) ?? (obj["fromDonVi"] as? String) ?? "",
            destLat: dbl("destLat"),
            destLng: dbl("destLng"),
            destAddress: (obj["destAddress"] as? String) ?? "",
            outboundRoadKm: dbl("outboundRoadKm"),
            outboundRawKm: dbl("outboundRawKm"),
            outboundLockedKm: dbl("outboundLockedKm"),
            outboundExceededCap: (obj["outboundExceededCap"] as? Bool) ?? false,
            returnRoadKm: dbl("returnRoadKm"),
            returnRawKm: dbl("returnRawKm"),
            returnLockedKm: dbl("returnLockedKm"),
            returnExceededCap: (obj["returnExceededCap"] as? Bool) ?? false,
            isRoundTrip: (obj["isRoundTrip"] as? Bool) ?? false,
            distanceKm: dbl("distanceKm"),
            totalAmount: dbl("totalAmount"),
            exceededCap: (obj["exceededCap"] as? Bool) ?? false,
            isManuallyAdjusted: (obj["isManuallyAdjusted"] as? Bool) ?? false,
            adjustReason: (obj["adjustReason"] as? String) ?? "",
            note: (obj["note"] as? String) ?? ""
        )
    }

    private var hasAnyActiveTrackingLoop: Bool {
        let onsiteActive = activeOnsiteTrip?.tripStatus == "EN_ROUTE_TO_ONSITE" ||
            activeOnsiteTrip?.tripStatus == "ARRIVED_ONSITE" ||
            activeOnsiteTrip?.tripStatus == "RETURNING_TO_HUB"
        let ticketReturnActive = activeTicketReturnTrip?.status == "RETURNING" && !(activeTicketReturnTrip?.ticketId.isEmpty ?? true)
        return onsiteActive || ticketReturnActive
    }

    private func updateBackgroundLocationMode() {
        let active = hasAnyActiveTrackingLoop
        if active {
            if Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") is [String] {
                let modes = (Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String]) ?? []
                if modes.contains("location") {
                    self.locationManager.allowsBackgroundLocationUpdates = true
                    self.locationManager.pausesLocationUpdatesAutomatically = false
                }
            }
            self.locationTimeoutWorkItem?.cancel()
            self.locationManager.startUpdatingLocation()
        } else {
            self.locationManager.allowsBackgroundLocationUpdates = false
            if !self.isLocating {
                self.locationManager.stopUpdatingLocation()
            }
        }
    }

    private func syncOnsitePingLoop() {
        onsitePingTask?.cancel()
        onsitePingTask = nil
        // Đồng bộ Singleton chạy ngầm toàn App để vẫn ghi GPS thực tế khi chuyển tab, mở Google/Apple Maps hoặc khóa màn hình bỏ túi
        OnsiteBackgroundTracker.shared.onTripUpdated = { [weak self] updated in
            guard let self = self else { return }
            let prevSt = self.activeOnsiteTrip?.tripStatus
            self.activeOnsiteTrip = updated
            if updated.tripStatus == "RETURNED_TO_HUB" { self.onsiteReturnedToday = true }
            if prevSt == "EN_ROUTE_TO_ONSITE" && updated.tripStatus == "ARRIVED_ONSITE" {
                self.successMessage = String(format: "✅ Tự động chốt lượt đi Onsite: %.1f km (1 chiều)!", updated.outboundLockedKm)
            } else if prevSt == "ARRIVED_ONSITE" && updated.tripStatus == "RETURNING_TO_HUB" {
                self.successMessage = "🏠 Đã rời điểm Onsite — hệ thống tự động mở đo chiều về Hub!"
            } else if prevSt == "RETURNING_TO_HUB" && updated.tripStatus == "RETURNED_TO_HUB" {
                self.successMessage = String(format: "✅ Đã về tới Hub — Chốt 2 chiều: %.1f km!", updated.distanceKm)
            }
        }
        OnsiteBackgroundTracker.shared.startOrUpdate(companyId: companyId, idToken: idToken, trip: activeOnsiteTrip)
        guard let st = activeOnsiteTrip?.tripStatus, st == "EN_ROUTE_TO_ONSITE" || st == "ARRIVED_ONSITE" || st == "RETURNING_TO_HUB" else {
            updateBackgroundLocationMode()
            return
        }
        updateBackgroundLocationMode()
        let sleepNs: UInt64 = st == "ARRIVED_ONSITE" ? 30_000_000_000 : 15_000_000_000
        onsitePingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: sleepNs)
                guard !Task.isCancelled, let self = self else { break }
                await self.sendOnsiteTripPing()
            }
        }
    }

    private func sendOnsiteTripPing() async {
        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleanComp.isEmpty, let loc = currentLocation, loc.latitude != 0, loc.longitude != 0 else { return }
        guard let url = URL(string: "\(ServerConfig.serverBaseUrl)/api/companies/\(cleanComp)/attendance/onsite-trip/ping") else { return }
        let acc = (bestLocationReceived?.horizontalAccuracy ?? 25.0)
        let safeAcc = (acc > 0 && acc < 1000) ? acc : 25.0
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if !idToken.isEmpty { req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "lat": loc.latitude,
            "lng": loc.longitude,
            "accuracy": safeAcc,
            "platform": "IOS"
        ])
        if let (data, resp) = await DatabaseHelper.executeSafeRequest(req),
           (200...299).contains(resp.statusCode),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let updated = parseOnsiteTripJson(json["trip"] as? [String: Any]) {
            await MainActor.run {
                let prevSt = self.activeOnsiteTrip?.tripStatus
                self.activeOnsiteTrip = updated
                if updated.tripStatus == "RETURNED_TO_HUB" { self.onsiteReturnedToday = true }
                if prevSt == "EN_ROUTE_TO_ONSITE" && updated.tripStatus == "ARRIVED_ONSITE" {
                    self.successMessage = String(format: "✅ Tự động chốt lượt đi Onsite: %.1f km (1 chiều)!", updated.outboundLockedKm)
                } else if prevSt == "ARRIVED_ONSITE" && updated.tripStatus == "RETURNING_TO_HUB" {
                    self.successMessage = "🏠 Đã rời điểm Onsite — tự động mở đo chiều về Hub!"
                } else if prevSt == "RETURNING_TO_HUB" && updated.tripStatus == "RETURNED_TO_HUB" {
                    self.successMessage = String(format: "✅ Đã về tới Hub — Chốt 2 chiều: %.1f km!", updated.distanceKm)
                }
                self.syncOnsitePingLoop()
            }
        }
    }

    public func fetchActiveTicketReturnTrip() {
        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleanComp.isEmpty,
              let url = URL(string: "\(ServerConfig.serverBaseUrl)/api/companies/\(cleanComp)/tickets/active-return-trip") else { return }
        Task {
            var req = URLRequest(url: url)
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            if !idToken.isEmpty { req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
            if let (data, resp) = await DatabaseHelper.executeSafeRequest(req),
               (200...299).contains(resp.statusCode),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let obj = json["activeReturnTrip"] as? [String: Any],
               ((obj["status"] as? String ?? "").uppercased() == "RETURNING") {
                func dbl(_ k: String) -> Double {
                    if let v = obj[k] as? Double { return v }
                    if let v = obj[k] as? Int { return Double(v) }
                    return 0
                }
                let parsed = ActiveTicketReturnTrip(
                    ticketId: (obj["ticketId"] as? String) ?? "",
                    ticketCode: (obj["ticketCode"] as? String) ?? "",
                    fromDonVi: (obj["fromDonVi"] as? String) ?? "",
                    status: "RETURNING",
                    roadKm: dbl("roadKm"),
                    rawKm: dbl("rawKm"),
                    lockedKm: dbl("lockedKm")
                )
                await MainActor.run {
                    self.activeTicketReturnTrip = parsed
                    self.syncTicketReturnLoop()
                }
            } else {
                await MainActor.run {
                    self.activeTicketReturnTrip = nil
                    self.syncTicketReturnLoop()
                }
            }
        }
    }

    private func syncTicketReturnLoop() {
        ticketReturnPingTask?.cancel()
        ticketReturnPingTask = nil
        guard let cur = activeTicketReturnTrip, cur.status == "RETURNING", !cur.ticketId.isEmpty else {
            updateBackgroundLocationMode()
            return
        }
        updateBackgroundLocationMode()
        ticketReturnPingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                guard !Task.isCancelled, let self = self, let t = self.activeTicketReturnTrip,
                      let loc = self.currentLocation, loc.latitude != 0, loc.longitude != 0 else { continue }
                let comp = self.companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                guard let url = URL(string: "\(ServerConfig.serverBaseUrl)/api/companies/\(comp)/tickets/\(t.ticketId)/return-to-hub/ping") else { continue }
                let acc = (self.bestLocationReceived?.horizontalAccuracy ?? 25.0)
                let safeAcc = (acc > 0 && acc < 1000) ? acc : 25.0
                var req = URLRequest(url: url)
                req.httpMethod = "POST"
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.setValue("application/json", forHTTPHeaderField: "Accept")
                if !self.idToken.isEmpty { req.setValue("Bearer \(self.idToken)", forHTTPHeaderField: "Authorization") }
                req.httpBody = try? JSONSerialization.data(withJSONObject: ["lat": loc.latitude, "lng": loc.longitude, "accuracy": safeAcc, "platform": "IOS"])
                if let (data, resp) = await DatabaseHelper.executeSafeRequest(req),
                   (200...299).contains(resp.statusCode),
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let ret = json["returnTrip"] as? [String: Any] {
                    let st = (ret["status"] as? String ?? "").uppercased()
                    let rawK = (ret["rawKm"] as? Double) ?? t.rawKm
                    let lockK = (ret["lockedKm"] as? Double) ?? 0
                    await MainActor.run {
                        if st == "ARRIVED_HUB" {
                            self.activeTicketReturnTrip = nil
                            self.successMessage = String(format: "✅ Đã về tới Hub — Chốt chiều về Ticket #%@: %.1f km (2 chiều)!", t.ticketCode, lockK)
                            self.syncTicketReturnLoop()
                        } else if st == "RETURNING" {
                            self.activeTicketReturnTrip = ActiveTicketReturnTrip(
                                ticketId: t.ticketId, ticketCode: t.ticketCode, fromDonVi: t.fromDonVi,
                                status: "RETURNING", roadKm: t.roadKm, rawKm: rawK, lockedKm: lockK
                            )
                        } else {
                            self.activeTicketReturnTrip = nil
                            self.syncTicketReturnLoop()
                        }
                    }
                }
            }
        }
    }

    public func confirmActiveTicketReturnArrivedHub() {
        guard let t = activeTicketReturnTrip, !t.ticketId.isEmpty, !isTicketReturnBusy else { return }
        let comp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard let url = URL(string: "\(ServerConfig.serverBaseUrl)/api/companies/\(comp)/tickets/\(t.ticketId)/return-to-hub/arrive") else { return }
        isTicketReturnBusy = true
        errorMessage = nil
        Task {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            if !idToken.isEmpty { req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
            req.httpBody = try? JSONSerialization.data(withJSONObject: [
                "lat": currentLocation?.latitude ?? 0.0,
                "lng": currentLocation?.longitude ?? 0.0,
                "platform": "IOS"
            ])
            if let (data, resp) = await DatabaseHelper.executeSafeRequest(req),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if (200...299).contains(resp.statusCode), (json["success"] as? Bool) == true {
                    let msg = (json["message"] as? String) ?? "✅ Đã xác nhận về Hub (2 chiều)!"
                    await MainActor.run {
                        self.activeTicketReturnTrip = nil
                        self.successMessage = msg
                        self.isTicketReturnBusy = false
                        self.syncTicketReturnLoop()
                    }
                } else {
                    let err = (json["error"] as? String) ?? "Chưa về tới vùng Hub."
                    await MainActor.run {
                        self.errorMessage = err
                        self.isTicketReturnBusy = false
                    }
                }
            } else {
                await MainActor.run {
                    self.errorMessage = "Lỗi kết nối máy chủ."
                    self.isTicketReturnBusy = false
                }
            }
        }
    }

    public func startOnsiteTrip() {
        performOnsiteTripAction(endpoint: "onsite-trip/start", extraBody: [:])
    }

    public func arriveOnsiteTrip() {
        performOnsiteTripAction(endpoint: "onsite-trip/arrive", extraBody: [:])
    }

    public func startReturnFromOnsiteToHub() {
        performOnsiteTripAction(endpoint: "return-to-hub", extraBody: ["phase": "START_RETURN", "undo": false])
    }

    public func confirmArrivedHubFromOnsite() {
        performOnsiteTripAction(endpoint: "return-to-hub", extraBody: ["phase": "ARRIVED_HUB", "undo": false])
    }

    private func performOnsiteTripAction(endpoint: String, extraBody: [String: Any]) {
        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleanComp.isEmpty, !isOnsiteTripBusy else { return }
        isOnsiteTripBusy = true
        errorMessage = nil
        Task {
            guard let url = URL(string: "\(ServerConfig.serverBaseUrl)/api/companies/\(cleanComp)/attendance/\(endpoint)") else {
                await MainActor.run { self.isOnsiteTripBusy = false }
                return
            }
            var body = extraBody
            body["lat"] = currentLocation?.latitude ?? 0.0
            body["lng"] = currentLocation?.longitude ?? 0.0
            body["platform"] = "IOS"
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            if !idToken.isEmpty { req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
            if let (data, resp) = await DatabaseHelper.executeSafeRequest(req),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if (200...299).contains(resp.statusCode), (json["success"] as? Bool) == true {
                    let parsedTrip = parseOnsiteTripJson(json["trip"] as? [String: Any])
                    let msg = (json["message"] as? String) ?? "✅ Đã cập nhật hành trình Onsite!"
                    await MainActor.run {
                        if let t = parsedTrip {
                            self.activeOnsiteTrip = t
                            if t.tripStatus == "EN_ROUTE_TO_ONSITE" || t.tripStatus == "RETURNING_TO_HUB" {
                                self.showOnsiteNavMap = true
                            }
                        }
                        if endpoint == "return-to-hub" { self.onsiteReturnedToday = true }
                        self.successMessage = msg
                        self.isOnsiteTripBusy = false
                        self.syncOnsitePingLoop()
                    }
                } else {
                    let err = (json["error"] as? String) ?? "Không thể cập nhật hành trình Onsite."
                    await MainActor.run {
                        self.errorMessage = err
                        self.isOnsiteTripBusy = false
                    }
                }
            } else {
                await MainActor.run {
                    self.errorMessage = "Lỗi kết nối máy chủ khi cập nhật hành trình Onsite."
                    self.isOnsiteTripBusy = false
                }
            }
        }
    }

    // Kiểm tra lịch Trực tăng cường (OT) đã được Lãnh đạo phê duyệt trên Bảng phân ca hôm nay
    public func fetchMyApprovedOtToday() {
        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleanComp.isEmpty else { return }
        Task {
            guard let url = URL(string: "\(ServerConfig.serverBaseUrl)/api/companies/\(cleanComp)/overtime/my-today") else { return }
            var req = URLRequest(url: url)
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            if !idToken.isEmpty {
                req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            }
            if let (data, resp) = await DatabaseHelper.executeSafeRequest(req),
               (200...299).contains(resp.statusCode),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let approved = (json["hasApprovedOtToday"] as? Bool) ?? false
                let hrs = (json["otHours"] as? Double) ?? Double(json["otHours"] as? Int ?? 0)
                let startT = (json["startTime"] as? String) ?? ""
                let loc = (json["location"] as? String) ?? ""
                let winOpen = (json["isOtCheckInWindowOpen"] as? Bool) ?? true
                let unlockT = (json["unlockTime"] as? String) ?? ""
                let leadMins = (json["unlockLeadMinutes"] as? Int) ?? 30
                let onsiteU = (json["todayOnsiteUnit"] as? String) ?? ""
                let schedOnsiteU = (json["scheduledOnsiteUnit"] as? String) ?? ""
                let isSchedOnsite = (json["isScheduledOnsiteToday"] as? Bool) ?? false
                let schedOnsiteLbl = (json["scheduledOnsiteShiftLabel"] as? String) ?? ""
                let parsedTrip = self.parseOnsiteTripJson(json["activeOnsiteTrip"] as? [String: Any])
                let onsiteRet = (json["onsiteReturnedToday"] as? Bool) ?? false
                let autoOnsite = (json["autoDispatchOnsiteKtv"] as? Bool) ?? false
                await MainActor.run {
                    self.hasApprovedOtToday = approved
                    self.approvedOtHoursToday = hrs
                    self.approvedOtStartTimeToday = startT
                    self.approvedOtLocationToday = loc
                    self.isOtCheckInWindowOpen = winOpen
                    self.approvedOtUnlockTimeToday = unlockT
                    self.approvedOtUnlockLeadMinutes = leadMins
                    self.todayOnsiteUnit = onsiteU
                    self.scheduledOnsiteUnit = schedOnsiteU
                    self.isScheduledOnsiteToday = isSchedOnsite
                    self.scheduledOnsiteShiftLabel = schedOnsiteLbl
                    self.activeOnsiteTrip = parsedTrip
                    self.onsiteReturnedToday = onsiteRet
                    self.autoDispatchOnsiteKtv = autoOnsite
                    self.syncOnsitePingLoop()
                }
                self.fetchActiveTicketReturnTrip()
            } else {
                await MainActor.run {
                    self.hasApprovedOtToday = false
                    self.approvedOtHoursToday = 0
                    self.approvedOtStartTimeToday = ""
                    self.approvedOtLocationToday = ""
                    self.isOtCheckInWindowOpen = false
                    self.approvedOtUnlockTimeToday = ""
                    self.todayOnsiteUnit = ""
                    self.scheduledOnsiteUnit = ""
                    self.isScheduledOnsiteToday = false
                    self.scheduledOnsiteShiftLabel = ""
                    self.activeOnsiteTrip = nil
                    self.onsiteReturnedToday = false
                    self.autoDispatchOnsiteKtv = false
                    self.syncOnsitePingLoop()
                }
            }
        }
    }

    public func returnFromOnsiteToHub(undo: Bool = false) {
        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleanComp.isEmpty, !isReturningToHub else { return }
        isReturningToHub = true
        Task {
            guard let url = URL(string: "\(ServerConfig.serverBaseUrl)/api/companies/\(cleanComp)/attendance/return-to-hub") else {
                await MainActor.run { self.isReturningToHub = false }
                return
            }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            if !idToken.isEmpty {
                req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            }
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["undo": undo])
            if let (data, resp) = await DatabaseHelper.executeSafeRequest(req),
               (200...299).contains(resp.statusCode),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               (json["success"] as? Bool) == true {
                let msg = (json["message"] as? String) ?? "✅ Đã báo xong Onsite & về Hub!"
                await MainActor.run {
                    self.onsiteReturnedToday = !undo
                    self.successMessage = msg
                    self.isReturningToHub = false
                }
            } else {
                await MainActor.run {
                    self.errorMessage = "Không thể cập nhật trạng thái Về Hub. Vui lòng thử lại."
                    self.isReturningToHub = false
                }
            }
        }
    }

    // MARK: - FETCH USER PROFILE REALTIME (ĐỒNG BỘ ANDROID lines 531-586)
    public func fetchUserProfileRealtime() {
        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let cleanEmail = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleanComp.isEmpty, !cleanEmail.isEmpty else { return }

        Task {
            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/users/\(cleanEmail)"
            guard let url = URL(string: urlStr) else { return }

            var req = URLRequest(url: url)
            if !idToken.isEmpty {
                req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            }

            var resFields: [String: Any]? = nil

            if let (data, http) = await DatabaseHelper.executeSafeRequest(req),
               http.statusCode == 200,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let fields = json["fields"] as? [String: Any] {
                resFields = fields
            }

            if let fields = resFields {

                let name = DatabaseHelper.getString(fields["fullName"] as? [String: Any])
                    .isEmpty ? DatabaseHelper.getString(fields["name"] as? [String: Any]) : DatabaseHelper.getString(fields["fullName"] as? [String: Any])
                let mnv = DatabaseHelper.getString(fields["maNhanVien"] as? [String: Any])
                    .isEmpty ? DatabaseHelper.getString(fields["employeeId"] as? [String: Any]) : DatabaseHelper.getString(fields["maNhanVien"] as? [String: Any])
                let dept = DatabaseHelper.getString(fields["departmentId"] as? [String: Any])
                    .isEmpty ? DatabaseHelper.getString(fields["phongBan"] as? [String: Any]) : DatabaseHelper.getString(fields["departmentId"] as? [String: Any])
                let donVi = DatabaseHelper.getString(fields["donVi"] as? [String: Any])
                let role = DatabaseHelper.getString(fields["role"] as? [String: Any])
                let avatar = DatabaseHelper.getString(fields["profileImageUrl"] as? [String: Any])
                    .isEmpty ? DatabaseHelper.getString(fields["avatarUrl"] as? [String: Any]) : DatabaseHelper.getString(fields["profileImageUrl"] as? [String: Any])
                let onDuty = (fields["isOnDuty"] as? [String: Any])?["booleanValue"] as? Bool ?? false
                let onDutyShift = DatabaseHelper.getString(fields["onDutyShift"] as? [String: Any])
                let parsedOnDutySource = DatabaseHelper.getString(fields["onDutySource"] as? [String: Any])
                let phone = DatabaseHelper.resolvePhone(fields)
                let parsedCluster = DatabaseHelper.getString(fields["maKhuVuc"] as? [String: Any])
                    .ifEmpty(DatabaseHelper.getString(fields["khuVuc"] as? [String: Any]))
                    .ifEmpty(DatabaseHelper.getString(fields["cum"] as? [String: Any]))
                    .ifEmpty(DatabaseHelper.getString(fields["assignedCluster"] as? [String: Any]))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .uppercased()
                let tmpCluster = DatabaseHelper.getString(fields["tempCluster"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                let tmpFrom = DatabaseHelper.getString(fields["tempClusterFrom"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)
                let tmpTo = DatabaseHelper.getString(fields["tempClusterTo"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)
                let vnFmt = DateFormatter()
                vnFmt.dateFormat = "yyyy-MM-dd"
                vnFmt.timeZone = TimeZone(secondsFromGMT: 7 * 3600)
                let todayVnIso = vnFmt.string(from: Date())
                let isTmpActive = !tmpCluster.isEmpty && tmpFrom.count == 10 && tmpTo.count == 10 &&
                    todayVnIso >= tmpFrom && todayVnIso <= tmpTo
                let effectiveCluster = isTmpActive ? tmpCluster : parsedCluster
                let deployBanner = isTmpActive ? "📋 Lệnh điều động tăng cường: Cụm \(tmpCluster) (\(tmpFrom) → \(tmpTo))" : ""

                await MainActor.run {
                    if !name.isEmpty { self.userName = name }
                    if !mnv.isEmpty { self.userMnv = mnv }
                    if !dept.isEmpty { self.userDeptId = dept; self.userDeptName = dept }
                    if !donVi.isEmpty { self.userDonVi = donVi }
                    if !role.isEmpty { self.userRole = role }
                    if !avatar.isEmpty { self.profileImageUrl = avatar }
                    if !phone.isEmpty { self.user.phone = phone }
                    self.user.maKhuVuc = effectiveCluster
                    self.tempDeploymentBanner = deployBanner
                    self.isOnDuty = onDuty
                    self.onDutyShift = onDutyShift
                    self.onDutySource = parsedOnDutySource
                    if let loc = self.currentLocation {
                        self.calculateGeofenceDistance(loc: loc)
                    }
                }
            }
        }
    }

    // MARK: - FETCH TRAVEL EXPENSE CONFIG (ĐỒNG BỘ ANDROID lines 502-530)
    public func fetchTravelExpenseConfig() {
        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleanComp.isEmpty else { return }

        Task {
            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/system_config/travel_expense_config"
            guard let url = URL(string: urlStr) else { return }

            var request = URLRequest(url: url)
            if !idToken.isEmpty { request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }

            if let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(request),
               httpResponse.statusCode == 200,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let fields = json["fields"] as? [String: Any] {

                var cfg = TravelExpenseConfig()
                cfg.standardCheckInTime = DatabaseHelper.getString(fields["standardCheckInTime"] as? [String: Any])
                if cfg.standardCheckInTime.isEmpty { cfg.standardCheckInTime = "08:00" }
                cfg.standardCheckOutTime = DatabaseHelper.getString(fields["standardCheckOutTime"] as? [String: Any])
                if cfg.standardCheckOutTime.isEmpty { cfg.standardCheckOutTime = "17:00" }
                cfg.deductHcLunchBreak = (fields["deductHcLunchBreak"] as? [String: Any])?["booleanValue"] as? Bool ?? true
                let hcLS = DatabaseHelper.getString(fields["hcLunchStart"] as? [String: Any])
                cfg.hcLunchStart = hcLS.isEmpty ? "12:00" : hcLS
                let hcLE = DatabaseHelper.getString(fields["hcLunchEnd"] as? [String: Any])
                cfg.hcLunchEnd = hcLE.isEmpty ? "13:00" : hcLE

                cfg.shift1CheckInTime = DatabaseHelper.getString(fields["shift1CheckInTime"] as? [String: Any])
                if cfg.shift1CheckInTime.isEmpty { cfg.shift1CheckInTime = "07:00" }
                cfg.shift1CheckOutTime = DatabaseHelper.getString(fields["shift1CheckOutTime"] as? [String: Any])
                if cfg.shift1CheckOutTime.isEmpty { cfg.shift1CheckOutTime = "15:00" }

                cfg.shift2CheckInTime = DatabaseHelper.getString(fields["shift2CheckInTime"] as? [String: Any])
                if cfg.shift2CheckInTime.isEmpty { cfg.shift2CheckInTime = "14:00" }
                cfg.shift2CheckOutTime = DatabaseHelper.getString(fields["shift2CheckOutTime"] as? [String: Any])
                if cfg.shift2CheckOutTime.isEmpty { cfg.shift2CheckOutTime = "22:00" }

                cfg.nightCheckInTime = DatabaseHelper.getString(fields["nightCheckInTime"] as? [String: Any])
                if cfg.nightCheckInTime.isEmpty { cfg.nightCheckInTime = "22:00" }
                cfg.nightCheckOutTime = DatabaseHelper.getString(fields["nightCheckOutTime"] as? [String: Any])
                if cfg.nightCheckOutTime.isEmpty { cfg.nightCheckOutTime = "06:00" }
                cfg.enableNightShiftTab = (fields["enableNightShiftTab"] as? [String: Any])?["booleanValue"] as? Bool ?? false

                let lateM = DatabaseHelper.getInt(fields["maxCheckInLateMinutes"] as? [String: Any])
                cfg.maxCheckInLateMinutes = fields["maxCheckInLateMinutes"] != nil ? max(0, lateM) : 15

                let radius = DatabaseHelper.getDouble(fields["geofenceRadiusMeters"] as? [String: Any])
                cfg.geofenceRadiusMeters = radius > 0 ? radius : 250.0
                let arrR = DatabaseHelper.getDouble(fields["arrivalRadiusMeters"] as? [String: Any])
                cfg.arrivalRadiusMeters = arrR > 0 ? arrR : 150.0
                let pKm = DatabaseHelper.getDouble(fields["pricePerKm"] as? [String: Any])
                if pKm > 0 { cfg.pricePerKm = pKm }
                let tAllow = DatabaseHelper.getDouble(fields["tripBaseAllowance"] as? [String: Any])
                if tAllow > 0 { cfg.tripBaseAllowance = tAllow }
                let otM = DatabaseHelper.getDouble(fields["overtimeMultiplier"] as? [String: Any])
                if otM > 0 { cfg.overtimeMultiplier = otM }
                let cancelPct = DatabaseHelper.getInt(fields["cancellationThresholdPercent"] as? [String: Any])
                if cancelPct > 0 { cfg.cancellationThresholdPercent = cancelPct }
                let underPol = DatabaseHelper.getString(fields["underThresholdPolicy"] as? [String: Any])
                if !underPol.isEmpty { cfg.underThresholdPolicy = underPol }
                let flatF = DatabaseHelper.getDouble(fields["underThresholdFlatFee"] as? [String: Any])
                if flatF > 0 { cfg.underThresholdFlatFee = flatF }

                cfg.targetLatitude = DatabaseHelper.getDouble(fields["targetLatitude"] as? [String: Any])
                cfg.targetLongitude = DatabaseHelper.getDouble(fields["targetLongitude"] as? [String: Any])
                cfg.targetAddress = DatabaseHelper.getString(fields["targetAddress"] as? [String: Any])
                cfg.checkInLocationsJson = DatabaseHelper.getString(fields["checkInLocationsJson"] as? [String: Any])
                let exCl = DatabaseHelper.getString(fields["geofenceExemptClustersJson"] as? [String: Any])
                cfg.geofenceExemptClustersJson = exCl.isEmpty ? "[]" : exCl
                let exEm = DatabaseHelper.getString(fields["geofenceExemptEmailsJson"] as? [String: Any])
                cfg.geofenceExemptEmailsJson = exEm.isEmpty ? "[]" : exEm
                cfg.rateHistoryJson = DatabaseHelper.getString(fields["rateHistoryJson"] as? [String: Any])
                cfg.applyRateToWholeMonth = (fields["applyRateToWholeMonth"] as? [String: Any])?["booleanValue"] as? Bool ?? false
                cfg.retroactiveMonth = DatabaseHelper.getString(fields["retroactiveMonth"] as? [String: Any])
                cfg.preRetroactiveRateHistoryJson = DatabaseHelper.getString(fields["preRetroactiveRateHistoryJson"] as? [String: Any])
                cfg.preRetroactiveRatesJson = DatabaseHelper.getString(fields["preRetroactiveRatesJson"] as? [String: Any])
                cfg.strictGeofenceBlocking = (fields["strictGeofenceBlocking"] as? [String: Any])?["booleanValue"] as? Bool ?? self.travelConfig.strictGeofenceBlocking
                cfg.autoCaptureGpsOnOpen = (fields["autoCaptureGpsOnOpen"] as? [String: Any])?["booleanValue"] as? Bool ?? self.travelConfig.autoCaptureGpsOnOpen

                await MainActor.run {
                    self.travelConfig = cfg
                    self.cfgDeductHcLunchBreak = cfg.deductHcLunchBreak
                    self.cfgHcLunchStart = cfg.hcLunchStart
                    self.cfgHcLunchEnd = cfg.hcLunchEnd
                    let activeShiftUpper = (self.todayRecord?.shiftType ?? "").uppercased()
                    let isActiveNight = self.todayRecord?.isCheckedIn == true &&
                        self.todayRecord?.isCheckedOut != true &&
                        (activeShiftUpper == "NIGHT" || activeShiftUpper == "SHIFT_3")
                    let schedUpper = self.scheduledShiftCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                    let isScheduledNight = ["D", "Đ", "NIGHT", "CA3", "SHIFT_3"].contains(schedUpper)
                    if !cfg.enableNightShiftTab && !isActiveNight && !isScheduledNight &&
                        (self.selectedShiftType == "NIGHT" || self.selectedShiftType == "SHIFT_3") {
                        self.selectedShiftType = "SHIFT_2"
                    }
                    self.isGeofenceExempt = cfg.isGeofenceExempt(userEmail: self.user.email, userCluster: self.user.maKhuVuc) ||
                        schedUpper == "CT"
                    if let loc = self.currentLocation {
                        self.calculateGeofenceDistance(loc: loc)
                    }
                }
            }

            let toggleUrlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/system_config/system_toggle_config"
            if let slaUrl = URL(string: "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/system_config/sla_config") {
                var slaReq = URLRequest(url: slaUrl)
                if !idToken.isEmpty { slaReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
                if let (sData, sHttp) = await DatabaseHelper.executeSafeRequest(slaReq),
                   sHttp.statusCode == 200,
                   let sJson = try? JSONSerialization.jsonObject(with: sData) as? [String: Any],
                   let sFields = sJson["fields"] as? [String: Any] {
                    let satS = DatabaseHelper.getString(sFields["helpdeskSaturdayStart"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)
                    let satE = DatabaseHelper.getString(sFields["helpdeskSaturdayEnd"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)
                    await MainActor.run {
                        if !satS.isEmpty { self.satStartTime = satS }
                        if !satE.isEmpty { self.satEndTime = satE }
                    }
                }
            }
            if let toggleUrl = URL(string: toggleUrlStr) {
                var tReq = URLRequest(url: toggleUrl)
                if !idToken.isEmpty { tReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
                if let (tData, tHttp) = await DatabaseHelper.executeSafeRequest(tReq),
                   tHttp.statusCode == 200,
                   let tJson = try? JSONSerialization.jsonObject(with: tData) as? [String: Any],
                   let tFields = tJson["fields"] as? [String: Any] {
                    let strictGeo = (tFields["strictGeofenceBlocking"] as? [String: Any])?["booleanValue"] as? Bool
                    let autoGps = (tFields["autoCaptureGpsOnOpen"] as? [String: Any])?["booleanValue"] as? Bool
                    let allowWeekend = (tFields["allowWeekendOvertimeCheckIn"] as? [String: Any])?["booleanValue"] as? Bool ?? true
                    let alertLate = (tFields["alertLateCheckIn"] as? [String: Any])?["booleanValue"] as? Bool ?? true
                    await MainActor.run {
                        if let sg = strictGeo { self.travelConfig.strictGeofenceBlocking = sg }
                        if let ag = autoGps { self.travelConfig.autoCaptureGpsOnOpen = ag }
                        self.allowWeekendOvertimeCheckIn = allowWeekend
                        self.alertLateCheckIn = alertLate
                        if let loc = self.currentLocation {
                            self.calculateGeofenceDistance(loc: loc)
                        } else if self.travelConfig.autoCaptureGpsOnOpen {
                            self.refreshLocation()
                        }
                    }
                } else {
                    // Fallback nếu system_toggle_config chưa tải được: vẫn tự bật GPS nếu mặc định bật
                    await MainActor.run {
                        if self.currentLocation == nil && self.travelConfig.autoCaptureGpsOnOpen {
                            self.refreshLocation()
                        }
                    }
                }
            }
        }
    }

    private func shift1Check1InTimeEmpty(_ s: String) -> Bool {
        return s.isEmpty
    }

    // MARK: - FETCH WEEKLY SHIFT SCHEDULE (ĐỒNG BỘ ANDROID lines 339-460 & 588-696)
    public func fetchWeeklyShiftSchedule() {
        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let cleanEmail = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleanComp.isEmpty, !cleanEmail.isEmpty else { return }

        // Tính ID Tuần ISO: yyyy-Www (Ví dụ: 2026-W39)
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2 // Thứ 2
        cal.minimumDaysInFirstWeek = 4
        let now = Date()
        let week = cal.component(.weekOfYear, from: now)
        let year = cal.component(.yearForWeekOfYear, from: now)
        let weekId = String(format: "%04d-W%02d", year, week)

        // Các key ngày hôm nay
        let dateFmt = DateFormatter()
        dateFmt.dateFormat = "yyyy-MM-dd"
        let todayDateKey = dateFmt.string(from: now)
        dateFmt.dateFormat = "dd/MM/yyyy"
        let todayDdMmYyyy = dateFmt.string(from: now)

        let weekday = cal.component(.weekday, from: now)
        let todayKey: String = {
            switch weekday {
            case 2: return "mon"
            case 3: return "tue"
            case 4: return "wed"
            case 5: return "thu"
            case 6: return "fri"
            case 7: return "sat"
            default: return "sun"
            }
        }()
        let todayKeyVi: String = {
            switch weekday {
            case 2: return "T2"
            case 3: return "T3"
            case 4: return "T4"
            case 5: return "T5"
            case 6: return "T6"
            case 7: return "T7"
            default: return "CN"
            }
        }()

        Task {
            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/shift_schedules/\(weekId)"
            guard let url = URL(string: urlStr) else { return }

            var req = URLRequest(url: url)
            if !idToken.isEmpty { req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }

            if let (data, http) = await DatabaseHelper.executeSafeRequest(req),
               http.statusCode == 200,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let fields = json["fields"] as? [String: Any],
               let entriesArray = (fields["entries"] as? [String: Any])?["arrayValue"] as? [String: Any],
               let values = entriesArray["values"] as? [[String: Any]] {

                let emailPrefix = cleanEmail.components(separatedBy: "@").first ?? ""
                let cleanUserName = stripAccents(self.userName)
                let cleanMnv = self.userMnv.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()

                var foundCode = ""
                var bestPriority = Int.max
                var bestDayFields: [String: Any]? = nil

                for val in values {
                    guard let itemFields = (val["mapValue"] as? [String: Any])?["fields"] as? [String: Any] else { continue }
                    let empId = DatabaseHelper.getString(itemFields["employeeId"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)
                    let empName = DatabaseHelper.getString(itemFields["employeeName"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)
                    let empEmail = DatabaseHelper.getString(itemFields["employeeEmail"] as? [String: Any])
                        .isEmpty ? DatabaseHelper.getString(itemFields["email"] as? [String: Any]) : DatabaseHelper.getString(itemFields["employeeEmail"] as? [String: Any])
                    let cleanEmpEmail = empEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

                    let cleanEmpName = self.stripAccents(empName)
                    let cleanEmpId = empId.uppercased()

                    let emailConflict = !cleanEmail.isEmpty && !cleanEmpEmail.isEmpty && cleanEmpEmail != cleanEmail
                    let idConflict = !cleanMnv.isEmpty && !cleanEmpId.isEmpty && cleanEmpId != cleanMnv

                    let matchEmail = !cleanEmail.isEmpty && !cleanEmpEmail.isEmpty && cleanEmpEmail == cleanEmail
                    let matchId = !emailConflict && !cleanMnv.isEmpty && cleanEmpId == cleanMnv
                    let matchName = !emailConflict && !idConflict && !empName.isEmpty && (
                        empName.caseInsensitiveCompare(self.userName) == .orderedSame ||
                        cleanEmpName == cleanUserName
                    )
                    let matchPrefix = !emailConflict && !idConflict && !emailPrefix.isEmpty && (
                        cleanEmpName == emailPrefix ||
                        empId.lowercased() == emailPrefix
                    )

                    let priority: Int
                    if matchEmail { priority = 1 }
                    else if matchId { priority = 2 }
                    else if matchName { priority = 3 }
                    else if matchPrefix { priority = 4 }
                    else { priority = Int.max }

                    if priority < bestPriority,
                       let daysMap = (itemFields["days"] as? [String: Any])?["mapValue"] as? [String: Any],
                       let dayFields = daysMap["fields"] as? [String: Any] {
                        bestPriority = priority
                        bestDayFields = dayFields
                        if priority == 1 { break }
                    }
                }

                if let dayFields = bestDayFields {
                    let rawCode = DatabaseHelper.getString(dayFields[todayDateKey] as? [String: Any])
                        .isEmpty ? DatabaseHelper.getString(dayFields[todayKey] as? [String: Any])
                        : DatabaseHelper.getString(dayFields[todayDateKey] as? [String: Any])
                    let fallbackCode = rawCode.isEmpty ? DatabaseHelper.getString(dayFields[todayDdMmYyyy] as? [String: Any]) : rawCode
                    let finalCode = fallbackCode.isEmpty ? DatabaseHelper.getString(dayFields[todayKeyVi] as? [String: Any]) : fallbackCode
                    foundCode = finalCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                }

                await MainActor.run {
                    self.scheduledShiftCode = foundCode
                    if !foundCode.isEmpty {
                        self.scheduledShiftLabel = ShiftCode.label(foundCode)
                        switch foundCode {
                        case ShiftCode.SANG:
                            self.selectedShiftType = "SHIFT_1"
                            self.isScheduledOffDay = false
                        case ShiftCode.CHIEU:
                            self.selectedShiftType = "SHIFT_2"
                            self.isScheduledOffDay = false
                        case ShiftCode.HANH_CHANH, ShiftCode.CONG_TAC, ShiftCode.HOP:
                            self.selectedShiftType = "HC"
                            self.isScheduledOffDay = false
                            if foundCode == ShiftCode.CONG_TAC {
                                self.isGeofenceExempt = true
                            }
                        case ShiftCode.SANG_T7:
                            self.selectedShiftType = "T7"
                            self.isScheduledOffDay = false
                        case ShiftCode.TRUC:
                            self.selectedShiftType = "NIGHT"
                            self.isScheduledOffDay = false
                        case ShiftCode.SANG_LE, "S-LE", "S-LỄ":
                            self.selectedShiftType = "SHIFT_1"
                            self.isScheduledOffDay = true
                        case ShiftCode.CHIEU_LE, "C-LE", "C-LỄ":
                            self.selectedShiftType = "SHIFT_2"
                            self.isScheduledOffDay = true
                        case ShiftCode.HANH_CHANH_LE, "HC-LE", "HC-LỄ":
                            self.selectedShiftType = "HC"
                            self.isScheduledOffDay = true
                        case ShiftCode.NGHI_CA, ShiftCode.PHEP, ShiftCode.NGHI_LE, ShiftCode.NGHI_MAT, "OFF", "LE":
                            self.isScheduledOffDay = true
                        default:
                            self.isScheduledOffDay = false
                        }
                    } else {
                        self.scheduledShiftLabel = ""
                        self.isScheduledOffDay = false
                    }
                    self.fetchTodayAttendance()
                }
            }
        }
    }

    private func stripAccents(_ s: String) -> String {
        return s.folding(options: .diacriticInsensitive, locale: .current)
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "d")
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let cachedIsoDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    // MARK: - TODAY ATTENDANCE (ĐỒNG BỘ ANDROID lines 119-215)
    public var todayDateString: String {
        return Self.cachedIsoDateFormatter.string(from: Date())
    }

    public var todayDocId: String {
        let cleanEmail = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanDate = todayDateString.replacingOccurrences(of: "-", with: "")
        let shift = selectedShiftType.isEmpty ? "HC" : selectedShiftType
        return "att_\(cleanDate)_\(cleanEmail)_\(shift)"
    }

    public func fetchTodayAttendance(allowFallbackOtherShifts: Bool = true) {
        Task {
            let cleanEmail = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let cleanDate = todayDateString.replacingOccurrences(of: "-", with: "")
            let shift = selectedShiftType.isEmpty ? "HC" : selectedShiftType

            var docIdsToTry = [
                "att_\(cleanDate)_\(cleanEmail)_\(shift)"
            ]

            // Nếu đang là buổi sáng (<14:00) và cho phép fallback (hoặc đang chọn ca đêm), kiểm tra ca đêm hôm qua chưa tan ca
            let hour = Calendar.current.component(.hour, from: Date())
            if hour < 14 && (allowFallbackOtherShifts || shift == "NIGHT" || shift == "SHIFT_3") {
                if let yest = Calendar.current.date(byAdding: .day, value: -1, to: Date()) {
                    let yFmt = DateFormatter()
                    yFmt.dateFormat = "yyyyMMdd"
                    let yStr = yFmt.string(from: yest)
                    docIdsToTry.append("att_\(yStr)_\(cleanEmail)_NIGHT")
                    docIdsToTry.append("att_\(yStr)_\(cleanEmail)_SHIFT_3")
                }
            }

            // Ưu tiên kiểm tra ca OT (att_YYYYMMDD_email_OT) để KTV luôn thấy nút Tan ca OT ngay sau khi Check-in!
            let otDocId = "att_\(cleanDate)_\(cleanEmail)_OT"
            if !docIdsToTry.contains(otDocId) {
                docIdsToTry.insert(otDocId, at: 0)
            }
            // Fallback định dạng cũ
            if shift == "HC" || shift == "DAY" {
                docIdsToTry.append("att_\(cleanDate)_\(cleanEmail)_DAY")
                docIdsToTry.append("att_\(cleanDate)_\(cleanEmail)")
            }
            if allowFallbackOtherShifts {
                for altShift in ["OT", "HC", "T7", "SHIFT_1", "SHIFT_2", "NIGHT"] where altShift != shift {
                    let cand = "att_\(cleanDate)_\(cleanEmail)_\(altShift)"
                    if !docIdsToTry.contains(cand) { docIdsToTry.append(cand) }
                }
            }

            var firstCompletedRec: AttendanceRecord? = nil
            for docId in docIdsToTry {
                let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/attendances/\(docId)"
                guard let url = URL(string: urlStr) else { continue }

                var req = URLRequest(url: url)
                if !idToken.isEmpty { req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }

                if let (data, http) = await DatabaseHelper.executeSafeRequest(req),
                   http.statusCode == 200,
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let fields = json["fields"] as? [String: Any] {

                    let rec = AttendanceRecord(
                        id: docId,
                        userEmail: DatabaseHelper.getString(fields["userEmail"] as? [String: Any]).isEmpty ? cleanEmail : DatabaseHelper.getString(fields["userEmail"] as? [String: Any]),
                        userName: DatabaseHelper.getString(fields["userName"] as? [String: Any]),
                        userPhone: DatabaseHelper.getString(fields["userPhone"] as? [String: Any]),
                        maNhanVien: DatabaseHelper.getString(fields["maNhanVien"] as? [String: Any]),
                        employeeId: DatabaseHelper.getString(fields["employeeId"] as? [String: Any]),
                        departmentId: DatabaseHelper.getString(fields["departmentId"] as? [String: Any]),
                        departmentName: DatabaseHelper.getString(fields["departmentName"] as? [String: Any]),
                        donVi: DatabaseHelper.getString(fields["donVi"] as? [String: Any]),
                        date: DatabaseHelper.getString(fields["date"] as? [String: Any]),
                        checkInTime: DatabaseHelper.getInt64(fields["checkInTime"] as? [String: Any]),
                        checkInLat: DatabaseHelper.getDouble(fields["checkInLat"] as? [String: Any]),
                        checkInLng: DatabaseHelper.getDouble(fields["checkInLng"] as? [String: Any]),
                        checkInAddress: DatabaseHelper.getString(fields["checkInAddress"] as? [String: Any]),
                        checkInStatus: DatabaseHelper.getString(fields["checkInStatus"] as? [String: Any]),
                        checkOutTime: DatabaseHelper.getInt64(fields["checkOutTime"] as? [String: Any]),
                        checkOutLat: DatabaseHelper.getDouble(fields["checkOutLat"] as? [String: Any]),
                        checkOutLng: DatabaseHelper.getDouble(fields["checkOutLng"] as? [String: Any]),
                        checkOutAddress: DatabaseHelper.getString(fields["checkOutAddress"] as? [String: Any]),
                        checkOutStatus: DatabaseHelper.getString(fields["checkOutStatus"] as? [String: Any]),
                        totalWorkMinutes: DatabaseHelper.getInt(fields["totalWorkMinutes"] as? [String: Any]),
                        note: DatabaseHelper.getString(fields["note"] as? [String: Any]),
                        companyId: self.companyId,
                        shiftType: DatabaseHelper.getString(fields["shiftType"] as? [String: Any]),
                        scheduledShiftCode: DatabaseHelper.getString(fields["scheduledShiftCode"] as? [String: Any]),
                        isUnscheduled: (fields["isUnscheduled"] as? [String: Any])?["booleanValue"] as? Bool ?? false,
                        isOnTempLeave: (fields["isOnTempLeave"] as? [String: Any])?["booleanValue"] as? Bool ?? false,
                        tempLeaveStatus: DatabaseHelper.getString(fields["tempLeaveStatus"] as? [String: Any]),
                        tempLeaveExpectedReturnAt: DatabaseHelper.getInt64(fields["tempLeaveExpectedReturnAt"] as? [String: Any]),
                        tempLeaveApprovedMinutes: DatabaseHelper.getInt(fields["tempLeaveApprovedMinutes"] as? [String: Any])
                    )

                    // Ca đêm hôm qua chỉ lấy nếu CHƯA tan ca (checkInTime > 0 && checkOutTime == 0), tránh chặn chấm công ca sáng hôm nay
                    let isYesterdayDoc = !docId.contains("_\(cleanDate)_")
                    if isYesterdayDoc && !(rec.checkInTime > 0 && rec.checkOutTime == 0) {
                        continue
                    }

                    // Nếu tìm thấy ca ĐANG MỞ (chưa tan ca) -> trả về ngay lập tức; nếu ca đã xong thì giữ làm fallback và tiếp tục tìm ca mở (VD: ca OT sau ca chính)
                    if rec.checkInTime > 0 && rec.checkOutTime == 0 {
                        let normShift = rec.shiftType == "SHIFT_3" ? "NIGHT" : rec.shiftType
                        await MainActor.run {
                            self.todayRecord = rec
                            if !normShift.isEmpty && normShift != self.selectedShiftType {
                                self.selectedShiftType = normShift
                            }
                        }
                        return
                    }
                    // Nếu đang kiểm tra ca cụ thể (VD: KTV chọn SHIFT_2 sau khi đã xong ca OT), KHÔNG để bản ghi OT đã hoàn tất khóa ca SHIFT_2
                    let isOtherShiftCompletedOt = !allowFallbackOtherShifts && docId == otDocId && shift != "OT"
                    if firstCompletedRec == nil && !isOtherShiftCompletedOt {
                        firstCompletedRec = rec
                    }
                }
            }

            await MainActor.run {
                self.todayRecord = firstCompletedRec
            }
        }
    }

    // MARK: - MONTH COUNT (ƯU TIÊN SERVER API /reports/attendance + FALLBACK FIRESTORE)
    public func fetchUserMonthAttendanceCount() {
        let cleanEmail = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let ym = String(todayDateString.prefix(7)) // "yyyy-MM"
        guard !cleanEmail.isEmpty else { return }

        Task {
            let cleanComp = (companyId.isEmpty ? "SGCOOP" : companyId).uppercased()
            let base = ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if let encYm = ym.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
               let encEm = cleanEmail.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
               let apiUrl = URL(string: "\(base)/api/companies/\(cleanComp)/reports/attendance?month=\(encYm)&email=\(encEm)") {
                var apiReq = URLRequest(url: apiUrl)
                apiReq.setValue("application/json", forHTTPHeaderField: "Accept")
                if !idToken.isEmpty { apiReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
                if let (data, resp) = await DatabaseHelper.executeSafeRequest(apiReq),
                   (200...299).contains(resp.statusCode),
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   (json["success"] as? Bool) == true {
                    let count = (json["totalRecords"] as? NSNumber)?.intValue
                        ?? (json["totalWorkDays"] as? NSNumber)?.intValue
                        ?? ((json["records"] as? [[String: Any]])?.count ?? 0)
                    await MainActor.run {
                        self.totalMonthDays = count
                    }
                    return
                }
            }

            let listUrlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/attendances?pageSize=300"
            guard let url = URL(string: listUrlStr) else { return }

            var req = URLRequest(url: url)
            if !idToken.isEmpty { req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }

            if let (data, http) = await DatabaseHelper.executeSafeRequest(req),
               http.statusCode == 200,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let docs = json["documents"] as? [[String: Any]] {

                var count = 0
                for doc in docs {
                    if let f = doc["fields"] as? [String: Any] {
                        let e = DatabaseHelper.getString(f["userEmail"] as? [String: Any])
                        let d = DatabaseHelper.getString(f["date"] as? [String: Any])
                        if e.caseInsensitiveCompare(cleanEmail) == .orderedSame && d.hasPrefix(ym) {
                            count += 1
                        }
                    }
                }
                await MainActor.run {
                    self.totalMonthDays = count
                }
            }
        }
    }

    // MARK: - DEVICE BINDING (CHỐNG ĐIỂM DANH HỘ)
    public func verifyAndBindAttendanceDevice() async -> DeviceBindingResult {
        let cleanEmail = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleanComp.isEmpty, !cleanEmail.isEmpty else {
            return .error(message: "Thông tin công ty hoặc người dùng không hợp lệ")
        }

        let deviceId = currentDeviceId
        let devName = currentDeviceName
        let userUrlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/users/\(cleanEmail)"
        guard let url = URL(string: userUrlStr) else {
            return .error(message: "URL không hợp lệ")
        }

        var getReq = URLRequest(url: url)
        getReq.httpMethod = "GET"
        if !idToken.isEmpty { getReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }

        // 1. Fail-Closed: Không lấy được dữ liệu từ máy chủ -> CHẶN chấm công (chống tắt mạng lách khóa máy)
        guard let (data, http) = await DatabaseHelper.executeSafeRequest(getReq), http.statusCode == 200 else {
            return .error(message: "Không thể kết nối máy chủ để xác thực thiết bị chấm công. Vui lòng kiểm tra mạng và thử lại!")
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let fields = json["fields"] as? [String: Any] else {
            return .error(message: "Dữ liệu tài khoản không hợp lệ khi xác thực thiết bị chấm công.")
        }

        let boundDeviceId = ((fields["boundDeviceId"] as? [String: Any])?["stringValue"] as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let boundDeviceName = ((fields["boundDeviceName"] as? [String: Any])?["stringValue"] as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // 2. Kiểm tra chiều ngược 1-1: Thiết bị này có đang gắn cho tài khoản KHÁC không?
        let queryUrlStr = "\(ServerConfig.documentsBaseUrl):runQuery"
        if let qUrl = URL(string: queryUrlStr) {
            var qReq = URLRequest(url: qUrl)
            qReq.httpMethod = "POST"
            if !idToken.isEmpty { qReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
            qReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let qBody: [String: Any] = [
                "parent": "projects/\(ServerConfig.projectId)/databases/(default)/documents/companies/\(cleanComp)",
                "structuredQuery": [
                    "from": [["collectionId": "users"]],
                    "where": [
                        "fieldFilter": [
                            "field": ["fieldPath": "boundDeviceId"],
                            "op": "EQUAL",
                            "value": ["stringValue": deviceId]
                        ]
                    ],
                    "limit": 5
                ]
            ]
            qReq.httpBody = try? JSONSerialization.data(withJSONObject: qBody)
            if let (qData, qHttp) = await DatabaseHelper.executeSafeRequest(qReq),
               qHttp.statusCode == 200,
               let arr = try? JSONSerialization.jsonObject(with: qData) as? [[String: Any]] {
                for row in arr {
                    if let doc = row["document"] as? [String: Any],
                       let docFields = doc["fields"] as? [String: Any] {
                        let docName = (doc["name"] as? String ?? "").components(separatedBy: "/").last?.lowercased() ?? ""
                        let otherEmail = DatabaseHelper.getString(docFields["email"] as? [String: Any]).lowercased()
                        let effectiveOther = otherEmail.isEmpty ? docName : otherEmail
                        if !effectiveOther.isEmpty && effectiveOther != cleanEmail {
                            let otherName = DatabaseHelper.getString(docFields["fullName"] as? [String: Any])
                            let displayOwner = otherName.isEmpty ? effectiveOther : "\(otherName) (\(effectiveOther))"
                            return .deviceMismatch(
                                boundDeviceName: "Máy này đã gắn với tài khoản \(displayOwner)",
                                currentDeviceName: devName
                            )
                        }
                    }
                }
            }
        }

        if boundDeviceId.isEmpty {
            // Chưa có thiết bị gán -> Tự động gán thiết bị hiện tại làm thiết bị chính chủ (Server cũng xác thực 1-1)
            let now = Int64(Date().timeIntervalSince1970 * 1000)
            let updateUrlStr = "\(userUrlStr)?updateMask.fieldPaths=boundDeviceId&updateMask.fieldPaths=boundDeviceName&updateMask.fieldPaths=boundDevicePlatform&updateMask.fieldPaths=boundDeviceAt"
            if let updateUrl = URL(string: updateUrlStr) {
                var patchReq = URLRequest(url: updateUrl)
                patchReq.httpMethod = "PATCH"
                if !idToken.isEmpty { patchReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
                patchReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
                let patchBody: [String: Any] = [
                    "fields": [
                        "boundDeviceId": ["stringValue": deviceId],
                        "boundDeviceName": ["stringValue": devName],
                        "boundDevicePlatform": ["stringValue": "iOS"],
                        "boundDeviceAt": ["integerValue": String(now)]
                    ]
                ]
                patchReq.httpBody = try? JSONSerialization.data(withJSONObject: patchBody)
                guard let (pData, pHttp) = await DatabaseHelper.executeSafeRequest(patchReq) else {
                    return .error(message: "Không thể lưu liên kết thiết bị lên máy chủ. Vui lòng thử lại!")
                }
                if pHttp.statusCode == 409 || pHttp.statusCode == 403 {
                    var serverMsg = "Thiết bị này đã được liên kết với tài khoản khác!"
                    if let errJson = try? JSONSerialization.jsonObject(with: pData) as? [String: Any],
                       let errObj = errJson["error"] as? [String: Any],
                       let m = errObj["message"] as? String, !m.isEmpty {
                        serverMsg = m
                    }
                    return .deviceMismatch(boundDeviceName: serverMsg, currentDeviceName: devName)
                }
                if pHttp.statusCode != 200 {
                    return .error(message: "Lỗi máy chủ khi liên kết thiết bị (HTTP \(pHttp.statusCode)).")
                }
            }
            return .success(isNewlyBound: true, deviceName: devName)
        }

        if boundDeviceId.caseInsensitiveCompare(deviceId) == .orderedSame {
            return .success(isNewlyBound: false, deviceName: boundDeviceName.isEmpty ? devName : boundDeviceName)
        } else {
            return .deviceMismatch(
                boundDeviceName: boundDeviceName.isEmpty ? "Thiết bị chính chủ iOS" : boundDeviceName,
                currentDeviceName: devName
            )
        }
    }

    public func resetUserDeviceBinding(targetUserEmail: String) async -> Bool {
        let cleanEmail = targetUserEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleanComp.isEmpty, !cleanEmail.isEmpty else { return false }

        let userUrlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/users/\(cleanEmail)?updateMask.fieldPaths=boundDeviceId&updateMask.fieldPaths=boundDeviceName&updateMask.fieldPaths=boundDevicePlatform&updateMask.fieldPaths=boundDeviceAt"
        guard let url = URL(string: userUrlStr) else { return false }

        var patchReq = URLRequest(url: url)
        patchReq.httpMethod = "PATCH"
        if !idToken.isEmpty { patchReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
        patchReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let patchBody: [String: Any] = [
            "fields": [
                "boundDeviceId": ["stringValue": ""],
                "boundDeviceName": ["stringValue": ""],
                "boundDevicePlatform": ["stringValue": ""],
                "boundDeviceAt": ["integerValue": "0"]
            ]
        ]
        patchReq.httpBody = try? JSONSerialization.data(withJSONObject: patchBody)
        if let (_, http) = await DatabaseHelper.executeSafeRequest(patchReq), http.statusCode == 200 {
            return true
        }
        return false
    }

    public func submitDeviceChangeRequest(reason: String) async -> (Bool, String) {
        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let comp = cleanComp.isEmpty ? "SGCOOP" : cleanComp
        let trimmedReason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedReason.count >= 10 else {
            return (false, "Vui lòng nhập lý do đổi thiết bị tối thiểu 10 ký tự.")
        }
        let urlStr = "\(ServerConfig.serverBaseUrl)/api/companies/\(comp)/attendance/device-change-requests"
        guard let url = URL(string: urlStr) else {
            return (false, "URL máy chủ không hợp lệ.")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !idToken.isEmpty {
            req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        }
        let payload: [String: Any] = [
            "newDeviceId": currentDeviceId,
            "newDeviceName": currentDeviceName,
            "newDevicePlatform": "IOS",
            "reason": trimmedReason
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        guard let (data, http) = await DatabaseHelper.executeSafeRequest(req) else {
            return (false, "Không thể kết nối máy chủ. Vui lòng thử lại.")
        }
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if (200...299).contains(http.statusCode), (json?["success"] as? Bool) == true {
            return (true, "✅ Đã gửi yêu cầu đổi thiết bị chấm công cho Admin phê duyệt!")
        }
        let err = (json?["error"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (false, (err?.isEmpty == false ? err! : "Không thể gửi yêu cầu (HTTP \(http.statusCode))."))
    }

    // MARK: - CHECK-IN (ĐỒNG BỘ ANDROID lines 1393-1467 & 217-253)
    public func performCheckIn() {
        if isSubmitting { return }
        if !validateLocationForAttendance() { return }

        let cal = Calendar.current
        let weekday = cal.component(.weekday, from: Date())
        let isWeekend = (weekday == 1 || weekday == 7)
        let upperScheduled = scheduledShiftCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let isOff = ["OFF", "NC", "P", "NL", "NM", "LE", "SL", "S-LE", "S-LỄ", "CL", "C-LE", "C-LỄ", "HCL", "HC-LE", "HC-LỄ"].contains(upperScheduled)
        if isWeekend && !allowWeekendOvertimeCheckIn && (upperScheduled.isEmpty || isOff) {
            errorMessage = "⛔ Quản trị viên đã tắt tính năng vào ca Tăng ca/Ngoài giờ cuối tuần!"
            return
        }

        isSubmitting = true
        errorMessage = nil
        successMessage = nil

        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let dateStr = todayDateString

        // Tính muộn (isLate) bằng tổng phút chuẩn (đồng bộ 1:1 Android)
        let startCfg: String = {
            switch selectedShiftType {
            case "SHIFT_1": return travelConfig.shift1CheckInTime
            case "SHIFT_2": return travelConfig.shift2CheckInTime
            case "NIGHT", "SHIFT_3": return travelConfig.nightCheckInTime
            case "T7": return satStartTime
            default: return travelConfig.standardCheckInTime
            }
        }()

        let parts = startCfg.components(separatedBy: ":")
        let cfgHour = Int(parts.first ?? "8") ?? 8
        let cfgMin = Int(parts.dropFirst().first ?? "0") ?? 0

        let curHour = cal.component(.hour, from: Date())
        let curMin = cal.component(.minute, from: Date())
        let curTotalMin = curHour * 60 + curMin
        let cfgTotalMin = cfgHour * 60 + cfgMin

        let isNight = selectedShiftType == "NIGHT" || selectedShiftType == "SHIFT_3"
        let isLate: Bool = {
            if isNight {
                let adjCur = curHour < 12 ? (curTotalMin + 1440) : curTotalMin
                return (adjCur - cfgTotalMin) > travelConfig.maxCheckInLateMinutes
            } else {
                return (curTotalMin - cfgTotalMin) > travelConfig.maxCheckInLateMinutes
            }
        }()

        // Tự động nhận diện làm ngoài lịch / tăng ca
        let isDiff: Bool = {
            switch selectedShiftType {
            case "SHIFT_1": return !upperScheduled.isEmpty && !["S", "CA1"].contains(upperScheduled)
            case "SHIFT_2": return !upperScheduled.isEmpty && !["C", "CA2"].contains(upperScheduled)
            case "NIGHT", "SHIFT_3": return !upperScheduled.isEmpty && !["TR", "T", "CA3"].contains(upperScheduled)
            case "T7": return !upperScheduled.isEmpty && !["T7", "SANG_T7", "SAT"].contains(upperScheduled)
            case "HC", "DAY": return !upperScheduled.isEmpty && !["HC", "CT", "H", "HOP"].contains(upperScheduled)
            default: return false
            }
        }()
        let isUnscheduled = upperScheduled != "CT" && (upperScheduled.isEmpty || isOff || isDiff)

        let docId = todayDocId
        let lat = currentLocation?.latitude ?? 0.0
        let lng = currentLocation?.longitude ?? 0.0
        let cleanEmail = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        Task {
            // Kiểm tra Device Binding (Chống điểm danh hộ)
            let bindResult = await self.verifyAndBindAttendanceDevice()
            switch bindResult {
            case .deviceMismatch(let boundName, let currentName):
                await MainActor.run {
                    self.isSubmitting = false
                    self.deviceMismatchError = (boundName, currentName)
                }
                return
            case .error(let msg):
                await MainActor.run {
                    self.isSubmitting = false
                    self.errorMessage = "Kiểm tra thiết bị thất bại: \(msg)"
                }
                return
            case .success(let isNewlyBound, let devName):
                if isNewlyBound {
                    print("✅ Đã liên kết thiết bị chính chủ: \(devName)")
                }
            }

            // 0. Ưu tiên Server-Driven Check-In API (Single Source of Truth: giờ máy chủ, geofence, đi trễ, phân ca)
            let checkInAddrStr = (self.distanceToWorkMeters != nil && self.isWithinGeofence && !self.nearestCheckInTargetName.isEmpty) ? "[\(self.nearestCheckInTargetName)] \(self.currentAddress)" : self.currentAddress
            if let srvUrl = URL(string: "\(ServerConfig.serverBaseUrl)/api/companies/\(companyId)/attendance/check-in") {
                var srvReq = URLRequest(url: srvUrl)
                srvReq.httpMethod = "POST"
                if !idToken.isEmpty { srvReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
                srvReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
                let cleanDate = dateStr.replacingOccurrences(of: "-", with: "")
                let otWindowOpenNow: Bool = {
                    guard self.hasApprovedOtToday else { return false }
                    let parts = self.approvedOtStartTimeToday.split(separator: ":")
                    if let sh = parts.first.flatMap({ Int($0) }) {
                        let sm = parts.count > 1 ? (Int(parts[1]) ?? 0) : 0
                        let cal = Calendar.current
                        let nowD = Date()
                        let nowMin = cal.component(.hour, from: nowD) * 60 + cal.component(.minute, from: nowD)
                        let unlockMin = max(0, sh * 60 + sm - max(1, self.approvedOtUnlockLeadMinutes))
                        return nowMin >= unlockMin
                    }
                    return self.isOtCheckInWindowOpen
                }()
                let isExplicitOtCheckIn = upperScheduled != "CT" && self.isOnDuty && self.hasApprovedOtToday && otWindowOpenNow && (isOff || isDiff)
                let srvBody: [String: Any] = [
                    "id": isExplicitOtCheckIn ? "att_\(cleanDate)_\(cleanEmail)_OT" : docId,
                    "userName": self.userName,
                    "userPhone": self.user.phone,
                    "maNhanVien": self.userMnv,
                    "departmentId": self.userDeptId,
                    "departmentName": self.userDeptName,
                    "donVi": self.userDonVi,
                    "checkInLat": lat,
                    "checkInLng": lng,
                    "checkInAddress": checkInAddrStr,
                    "shiftType": isExplicitOtCheckIn ? "OT" : self.selectedShiftType,
                    "scheduledShiftCode": self.scheduledShiftCode,
                    "isOvertime": isExplicitOtCheckIn,
                    "isExtraShift": isExplicitOtCheckIn,
                    "isUnscheduled": isExplicitOtCheckIn ? false : isUnscheduled,
                    "checkInPlatform": "IOS",
                    "checkInDeviceId": self.currentDeviceId,
                    "checkInDeviceName": self.currentDeviceName,
                    "note": self.noteInput.trimmingCharacters(in: .whitespacesAndNewlines)
                ]
                srvReq.httpBody = try? JSONSerialization.data(withJSONObject: srvBody)
                if let (sData, sHttp) = await DatabaseHelper.executeSafeRequest(srvReq) {
                    if (200...299).contains(sHttp.statusCode),
                       let sJson = try? JSONSerialization.jsonObject(with: sData) as? [String: Any],
                       (sJson["success"] as? Bool) == true {
                        let srvRec = sJson["record"] as? [String: Any]
                        let srvLate = ((srvRec?["checkInStatus"] as? String) ?? "").uppercased() == "LATE"
                        let srvShift = (srvRec?["shiftType"] as? String) ?? self.selectedShiftType
                        await self.syncUserOnDuty(isOnDuty: true, shift: srvShift, source: "CHECK_IN")
                        await MainActor.run {
                            self.isSubmitting = false
                            self.totalMonthDays += 1
                            let shiftName: String = {
                                switch srvShift.uppercased() {
                                case "SHIFT_1", "S": return "Ca 1 (Sáng)"
                                case "SHIFT_2", "C": return "Ca 2 (Chiều)"
                                case "NIGHT", "SHIFT_3", "TR": return "Ca 3 (Đêm)"
                                case "T7": return "Sáng T7"
                                case "OT": return "Tăng cường (OT)"
                                case "HC", "DAY": return "Hành chính"
                                default: return ShiftCode.label(srvShift)
                                }
                            }()
                            if srvLate && self.alertLateCheckIn {
                                self.successMessage = "⚠️ CẢNH BÁO: Bạn đã vào ca (\(shiftName)) trễ so với quy định!"
                            } else {
                                self.successMessage = "✅ Điểm danh vào ca (\(shiftName)) thành công!"
                            }
                            if let autoTrip = self.parseOnsiteTripJson(sJson["onsiteTrip"] as? [String: Any]) {
                                self.activeOnsiteTrip = autoTrip
                                self.syncOnsitePingLoop()
                                if autoTrip.tripStatus == "EN_ROUTE_TO_ONSITE" {
                                    self.showOnsiteNavMap = true
                                }
                            }
                            self.fetchTodayAttendance()
                            self.fetchMyApprovedOtToday()
                        }
                        return
                    } else if sHttp.statusCode == 403,
                              let sJson = try? JSONSerialization.jsonObject(with: sData) as? [String: Any],
                              let errMsg = sJson["error"] as? String, !errMsg.isEmpty {
                        await MainActor.run {
                            self.isSubmitting = false
                            self.errorMessage = errMsg
                        }
                        return
                    } else if let sJson = try? JSONSerialization.jsonObject(with: sData) as? [String: Any],
                              let errMsg = sJson["error"] as? String, !errMsg.isEmpty {
                        await MainActor.run {
                            self.isSubmitting = false
                            self.errorMessage = errMsg
                        }
                        return
                    }
                }
            }
            // Cơ chế 2: Mất kết nối -> báo lỗi rõ ràng, không tự tính giờ máy client
            await MainActor.run {
                self.isSubmitting = false
                self.errorMessage = "Không thể kết nối máy chủ chấm công. Vui lòng kiểm tra Wi-Fi/4G và bấm Thử lại."
            }
            return

            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/attendances/\(docId)"
            guard let url = URL(string: urlStr) else {
                self.isSubmitting = false
                return
            }

            var req = URLRequest(url: url)
            req.httpMethod = "PATCH"
            req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")

            let body: [String: Any] = [
                "fields": [
                    "id": ["stringValue": docId],
                    "userEmail": ["stringValue": cleanEmail],
                    "userName": ["stringValue": self.userName],
                    "userPhone": ["stringValue": self.user.phone],
                    "maNhanVien": ["stringValue": self.userMnv],
                    "employeeId": ["stringValue": self.userMnv],
                    "departmentId": ["stringValue": self.userDeptId],
                    "departmentName": ["stringValue": self.userDeptName],
                    "donVi": ["stringValue": self.userDonVi],
                    "date": ["stringValue": dateStr],
                    "checkInTime": ["integerValue": String(now)],
                    "checkInLat": ["doubleValue": lat],
                    "checkInLng": ["doubleValue": lng],
                    "checkInAddress": ["stringValue": (self.distanceToWorkMeters != nil && self.isWithinGeofence && !self.nearestCheckInTargetName.isEmpty) ? "[\(self.nearestCheckInTargetName)] \(self.currentAddress)" : self.currentAddress],
                    "checkInStatus": ["stringValue": isLate ? "LATE" : "ON_TIME"],
                    "shiftType": ["stringValue": self.selectedShiftType],
                    "scheduledShiftCode": ["stringValue": self.scheduledShiftCode],
                    "isUnscheduled": ["booleanValue": isUnscheduled],
                    "note": ["stringValue": self.noteInput.trimmingCharacters(in: .whitespacesAndNewlines)],
                    "companyId": ["stringValue": self.companyId],
                    "checkInDeviceId": ["stringValue": self.currentDeviceId],
                    "checkInDeviceName": ["stringValue": self.currentDeviceName],
                    "checkInPlatform": ["stringValue": "IOS"],
                    "clientIp": ["stringValue": ""]
                ]
            ]
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)

            if let (respData, http) = await DatabaseHelper.executeSafeRequest(req) {
                if http.statusCode == 200 {
                    await self.syncUserOnDuty(isOnDuty: true, shift: self.selectedShiftType, source: "CHECK_IN")
                    await MainActor.run {
                        self.isSubmitting = false
                        self.totalMonthDays += 1
                        let shiftName = ShiftCode.label(self.selectedShiftType)
                        if isLate && self.alertLateCheckIn {
                            self.successMessage = "⚠️ CẢNH BÁO: Bạn đã vào ca (\(shiftName)) trễ so với quy định!"
                        } else {
                            self.successMessage = "✅ Điểm danh vào ca (\(shiftName)) thành công!"
                        }
                        self.fetchTodayAttendance()
                    }
                } else {
                    var parsedMsg: String? = nil
                    var parsedStatus: String? = nil
                    if let json = try? JSONSerialization.jsonObject(with: respData) as? [String: Any],
                       let errObj = json["error"] as? [String: Any] {
                        parsedMsg = errObj["message"] as? String
                        parsedStatus = errObj["status"] as? String
                    }
                    let msg = (parsedMsg?.isEmpty == false) ? parsedMsg! : "Điểm danh thất bại (HTTP \(http.statusCode)), vui lòng thử lại!"
                    let isDeviceErr = http.statusCode == 403 || http.statusCode == 409 ||
                        parsedStatus == "DEVICE_MISMATCH" || parsedStatus == "DEVICE_ALREADY_BOUND" || parsedStatus == "DEVICE_COOLDOWN_ACTIVE"
                    await MainActor.run {
                        self.isSubmitting = false
                        if isDeviceErr {
                            self.deviceMismatchError = (boundDevice: msg, currentDevice: self.currentDeviceName)
                        } else {
                            self.errorMessage = msg
                        }
                    }
                }
            } else {
                await MainActor.run {
                    self.isSubmitting = false
                    self.errorMessage = "Không thể kết nối máy chủ điểm danh, vui lòng thử lại!"
                }
            }
        }
    }

    // MARK: - CHECK-OUT (ĐỒNG BỘ ANDROID lines 1542-1668 & 255-279)
    public func performCheckOut() {
        if isSubmitting { return }
        guard let currentRec = todayRecord, currentRec.isCheckedIn else {
            errorMessage = "Vui lòng Check-in vào ca trước khi Check-out!"
            return
        }
        // Đầu ra (Check-out / Tan ca): KTV được phép check-out ở bất kỳ đâu (không chặn bán kính Hub; vẫn ghi tọa độ & địa chỉ GPS thực tế)

        isSubmitting = true
        errorMessage = nil
        successMessage = nil

        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let inTime = currentRec.checkInTime
        let totalMins = max(0, Int((now - inTime) / 60000))

        let endCfg: String = {
            switch selectedShiftType {
            case "SHIFT_1": return travelConfig.shift1CheckOutTime
            case "SHIFT_2": return travelConfig.shift2CheckOutTime
            case "NIGHT", "SHIFT_3": return travelConfig.nightCheckOutTime
            case "T7": return satEndTime
            default: return travelConfig.standardCheckOutTime
            }
        }()

        let parts = endCfg.components(separatedBy: ":")
        let cfgHour = Int(parts.first ?? "17") ?? 17
        let cfgMin = Int(parts.dropFirst().first ?? "0") ?? 0

        let cal = Calendar.current
        let isNight = selectedShiftType == "NIGHT" || selectedShiftType == "SHIFT_3"

        // Mốc thời gian kết thúc ca chuẩn
        let inDate = Date(timeIntervalSince1970: TimeInterval(inTime) / 1000.0)
        var endComponents = cal.dateComponents([.year, .month, .day], from: inDate)
        if isNight && cal.component(.hour, from: inDate) >= 18 {
            endComponents.day = (endComponents.day ?? 1) + 1
        }
        endComponents.hour = cfgHour
        endComponents.minute = cfgMin
        endComponents.second = 0
        let shiftEndDate = cal.date(from: endComponents) ?? Date()
        let shiftEndTimestamp = Int64(shiftEndDate.timeIntervalSince1970 * 1000)
        let isEarly = now < shiftEndTimestamp

        let lat = currentLocation?.latitude ?? 0.0
        let lng = currentLocation?.longitude ?? 0.0
        let docId = currentRec.id.isEmpty ? todayDocId : currentRec.id

        Task {
            // Kiểm tra Device Binding (Chống điểm danh hộ)
            let bindResult = await self.verifyAndBindAttendanceDevice()
            switch bindResult {
            case .deviceMismatch(let boundName, let currentName):
                await MainActor.run {
                    self.isSubmitting = false
                    self.deviceMismatchError = (boundName, currentName)
                }
                return
            case .error(let msg):
                await MainActor.run {
                    self.isSubmitting = false
                    self.errorMessage = "Kiểm tra thiết bị thất bại: \(msg)"
                }
                return
            case .success:
                break
            }

            // Kiểm tra ticket OT sau giờ tan ca (Android lines 1590-1612)
            var hasOvertimeTicket = false
            var overtimeTicketCount = 0
            if !isEarly && now > shiftEndTimestamp {
                let cleanEmail = self.user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let tUrlStr = "\(ServerConfig.documentsBaseUrl):runQuery"
                if let tUrl = URL(string: tUrlStr) {
                    var tReq = URLRequest(url: tUrl)
                    tReq.httpMethod = "POST"
                    if !idToken.isEmpty { tReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
                    tReq.setValue("application/json", forHTTPHeaderField: "Content-Type")

                    let tBody: [String: Any] = [
                        "structuredQuery": [
                            "from": [["collectionId": "support_tickets"]],
                            "where": [
                                "fieldFilter": [
                                    "field": ["fieldPath": "assignedToEmail"],
                                    "op": "EQUAL",
                                    "value": ["stringValue": cleanEmail]
                                ]
                            ]
                        ],
                        "parent": "projects/\(ServerConfig.projectId)/databases/(default)/documents/companies/\(companyId)"
                    ]
                    tReq.httpBody = try? JSONSerialization.data(withJSONObject: tBody)

                    if let (tData, tHttp) = await DatabaseHelper.executeSafeRequest(tReq),
                       tHttp.statusCode == 200,
                       let tArr = try? JSONSerialization.jsonObject(with: tData) as? [[String: Any]] {
                        for tResult in tArr {
                            if let doc = tResult["document"] as? [String: Any],
                               let f = doc["fields"] as? [String: Any] {
                                let status = DatabaseHelper.getString(f["status"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                                let isInv = DatabaseHelper.getBool(f["isInvalid"] as? [String: Any])
                                if isInv || status == "CANCELED" || status == "CANCELLED" || status == "REJECTED" || status == "TU_CHOI" { continue }
                                let closedAt = DatabaseHelper.getInt64(f["closedAt"] as? [String: Any])
                                let resolvedAt = DatabaseHelper.getInt64(f["resolvedAt"] as? [String: Any])
                                let assignedAt = DatabaseHelper.getInt64(f["assignedAt"] as? [String: Any])
                                let isClosed = status == "CLOSED" || closedAt > 0
                                if status == "RESOLVED" && resolvedAt > 0 && resolvedAt < shiftEndTimestamp { continue }
                                let isActiveInShift = !isClosed && assignedAt >= inTime
                                if isActiveInShift || closedAt >= shiftEndTimestamp || resolvedAt >= shiftEndTimestamp || assignedAt >= shiftEndTimestamp {
                                    hasOvertimeTicket = true
                                    overtimeTicketCount += 1
                                }
                            }
                        }
                    }
                }
            }

            let checkOutStatus: String = {
                if isEarly { return "EARLY" }
                if hasOvertimeTicket { return "OVERTIME" }
                return "NORMAL"
            }()

            // Nếu quên check-out (không có ticket), chốt trần thời gian tính công
            let effectiveWorkMins: Int = {
                if !isEarly && !hasOvertimeTicket && now > shiftEndTimestamp {
                    return max(0, Int((shiftEndTimestamp - inTime) / 60000))
                }
                return totalMins
            }()

            let noteSuffix: String = {
                if hasOvertimeTicket {
                    return " [Tăng ca OT: \(overtimeTicketCount) sự cố ngoài giờ]"
                }
                if !isEarly && now > (shiftEndTimestamp + 30 * 60 * 1000) {
                    return " [Chốt công theo ca chuẩn \(self.selectedShiftType) (\(endCfg))]"
                }
                return ""
            }()

            let combinedNote = (self.noteInput.trimmingCharacters(in: .whitespacesAndNewlines) + noteSuffix).trimmingCharacters(in: .whitespacesAndNewlines)

            // 0. Ưu tiên Server-Driven Check-Out API (Single Source of Truth: giờ máy chủ, phút công, về sớm/OT, ca đêm)
            if let srvOutUrl = URL(string: "\(ServerConfig.serverBaseUrl)/api/companies/\(companyId)/attendance/check-out") {
                var srvOutReq = URLRequest(url: srvOutUrl)
                srvOutReq.httpMethod = "POST"
                if !idToken.isEmpty { srvOutReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
                srvOutReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
                let srvOutBody: [String: Any] = [
                    "id": docId,
                    "checkOutLat": lat,
                    "checkOutLng": lng,
                    "checkOutAddress": self.currentAddress,
                    "checkOutDeviceId": self.currentDeviceId,
                    "checkOutDeviceName": self.currentDeviceName,
                    "note": combinedNote
                ]
                srvOutReq.httpBody = try? JSONSerialization.data(withJSONObject: srvOutBody)
                if let (sData, sHttp) = await DatabaseHelper.executeSafeRequest(srvOutReq) {
                    if (200...299).contains(sHttp.statusCode),
                       let sJson = try? JSONSerialization.jsonObject(with: sData) as? [String: Any],
                       (sJson["success"] as? Bool) == true {
                        let isPendingApproval = (sJson["requiresApproval"] as? Bool) == true || (sJson["pendingApproval"] as? Bool) == true
                        if isPendingApproval {
                            // Phương án 1: Giữ nguyên isOnDuty = true cho đến khi Admin / Trưởng cụm xác nhận duyệt
                            let pendingMsg = (sJson["message"] as? String) ?? "⏳ Đã gửi yêu cầu xin về sớm. Vui lòng chờ Admin hoặc Trưởng cụm xác nhận duyệt."
                            await MainActor.run {
                                self.isSubmitting = false
                                self.successMessage = pendingMsg
                                self.fetchTodayAttendance()
                            }
                            return
                        }
                        let srvRec = sJson["record"] as? [String: Any]
                        let srvOutStatus = ((srvRec?["checkOutStatus"] as? String) ?? checkOutStatus).uppercased()
                        await self.syncUserOnDuty(isOnDuty: false, shift: "", source: "")
                        await MainActor.run {
                            self.isSubmitting = false
                            if srvOutStatus == "OVERTIME" {
                                self.successMessage = "🔥 Check-out tăng ca (OT) thành công! Đã ghi nhận giờ làm việc thực tế & phụ cấp ngoài giờ."
                            } else {
                                self.successMessage = "✅ Check-out tan ca thành công!"
                            }
                            self.fetchTodayAttendance()
                            self.fetchMyApprovedOtToday()
                            self.fetchActiveTicketReturnTrip()
                        }
                        return
                    } else if let sJson = try? JSONSerialization.jsonObject(with: sData) as? [String: Any],
                              let errMsg = sJson["error"] as? String, !errMsg.isEmpty {
                        await MainActor.run {
                            self.isSubmitting = false
                            self.errorMessage = errMsg
                        }
                        return
                    }
                }
            }
            // Cơ chế 2: Mất kết nối -> báo lỗi rõ ràng, không tự tính giờ máy client
            await MainActor.run {
                self.isSubmitting = false
                self.errorMessage = "Không thể kết nối máy chủ chấm công. Vui lòng kiểm tra Wi-Fi/4G và bấm Thử lại."
            }
            return

            let patchUrlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/attendances/\(docId)?updateMask.fieldPaths=checkOutTime&updateMask.fieldPaths=checkOutLat&updateMask.fieldPaths=checkOutLng&updateMask.fieldPaths=checkOutAddress&updateMask.fieldPaths=checkOutStatus&updateMask.fieldPaths=totalWorkMinutes&updateMask.fieldPaths=shiftType&updateMask.fieldPaths=note&updateMask.fieldPaths=checkOutDeviceId&updateMask.fieldPaths=checkOutDeviceName"
            guard let patchUrl = URL(string: patchUrlStr) else {
                self.isSubmitting = false
                return
            }

            var patchReq = URLRequest(url: patchUrl)
            patchReq.httpMethod = "PATCH"
            if !idToken.isEmpty { patchReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
            patchReq.setValue("application/json", forHTTPHeaderField: "Content-Type")

            let patchBody: [String: Any] = [
                "fields": [
                    "checkOutTime": ["integerValue": String(now)],
                    "checkOutLat": ["doubleValue": lat],
                    "checkOutLng": ["doubleValue": lng],
                    "checkOutAddress": ["stringValue": self.currentAddress],
                    "checkOutStatus": ["stringValue": checkOutStatus],
                    "totalWorkMinutes": ["integerValue": String(effectiveWorkMins)],
                    "shiftType": ["stringValue": self.selectedShiftType],
                    "note": ["stringValue": combinedNote],
                    "checkOutDeviceId": ["stringValue": self.currentDeviceId],
                    "checkOutDeviceName": ["stringValue": self.currentDeviceName]
                ]
            ]
            patchReq.httpBody = try? JSONSerialization.data(withJSONObject: patchBody)

            if let (respData, http) = await DatabaseHelper.executeSafeRequest(patchReq) {
                if http.statusCode == 200 {
                    await self.syncUserOnDuty(isOnDuty: false, shift: "", source: "")
                    await MainActor.run {
                        self.isSubmitting = false
                        if checkOutStatus == "OVERTIME" {
                            self.successMessage = "🔥 Check-out tăng ca (OT) thành công! Đã ghi nhận giờ làm việc thực tế & phụ cấp ngoài giờ."
                        } else {
                            self.successMessage = "✅ Check-out tan ca thành công!"
                        }
                        self.fetchTodayAttendance()
                    }
                } else {
                    var parsedMsg: String? = nil
                    var parsedStatus: String? = nil
                    if let json = try? JSONSerialization.jsonObject(with: respData) as? [String: Any],
                       let errObj = json["error"] as? [String: Any] {
                        parsedMsg = errObj["message"] as? String
                        parsedStatus = errObj["status"] as? String
                    }
                    let msg = (parsedMsg?.isEmpty == false) ? parsedMsg! : "Check-out thất bại (HTTP \(http.statusCode)), vui lòng thử lại!"
                    let isDeviceErr = http.statusCode == 403 || http.statusCode == 409 ||
                        parsedStatus == "DEVICE_MISMATCH" || parsedStatus == "DEVICE_ALREADY_BOUND" || parsedStatus == "DEVICE_COOLDOWN_ACTIVE"
                    await MainActor.run {
                        self.isSubmitting = false
                        if isDeviceErr {
                            self.deviceMismatchError = (boundDevice: msg, currentDevice: self.currentDeviceName)
                        } else {
                            self.errorMessage = msg
                        }
                    }
                }
            } else {
                await MainActor.run {
                    self.isSubmitting = false
                    self.errorMessage = "Không thể kết nối máy chủ khi Check-out, vui lòng thử lại!"
                }
            }
        }
    }

    // MARK: - SYNC ON DUTY STATUS (ĐỒNG BỘ CÁCH 2 VỚI ANDROID AttendanceRepository.kt)
    public func syncUserOnDuty(isOnDuty: Bool, shift: String = "", source: String = "") async {
        let cleanEmail = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleanComp.isEmpty, !cleanEmail.isEmpty else { return }

        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let updateUrlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/users/\(cleanEmail)?updateMask.fieldPaths=isOnDuty&updateMask.fieldPaths=onDutyShift&updateMask.fieldPaths=onDutySource&updateMask.fieldPaths=onDutySince&updateMask.fieldPaths=isOnline&updateMask.fieldPaths=lastActiveAt"
        guard let url = URL(string: updateUrlStr) else { return }

        var patchReq = URLRequest(url: url)
        patchReq.httpMethod = "PATCH"
        if !idToken.isEmpty { patchReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
        patchReq.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let patchBody: [String: Any] = [
            "fields": [
                "isOnDuty": ["booleanValue": isOnDuty],
                "onDutyShift": ["stringValue": shift],
                "onDutySource": ["stringValue": source],
                "onDutySince": ["integerValue": String(isOnDuty ? now : 0)],
                "isOnline": ["booleanValue": isOnDuty ? true : self.user.isOnline],
                "lastActiveAt": ["integerValue": String(now)]
            ]
        ]
        patchReq.httpBody = try? JSONSerialization.data(withJSONObject: patchBody)
        let resp = await DatabaseHelper.executeSafeRequest(patchReq)
        let ok = resp != nil && resp!.1.statusCode >= 200 && resp!.1.statusCode < 300

        await MainActor.run {
            if ok {
                self.isOnDuty = isOnDuty
                self.onDutyShift = shift
                self.onDutySource = source
            } else {
                self.errorMessage = "Không thể cập nhật trạng thái trực ngoài giờ, vui lòng kiểm tra kết nối mạng."
            }
        }
    }

    public func setManualOnDuty(isOnDuty: Bool) {
        Task {
            await syncUserOnDuty(isOnDuty: isOnDuty, shift: isOnDuty ? "EXTRA" : "", source: isOnDuty ? "MANUAL" : "")
        }
    }

    // MARK: - FETCH ATTENDANCE HISTORY (ĐỒNG BỘ ANDROID AttendanceHistoryScreen.kt)
    public func fetchAttendanceHistory(month: Date) {
        Task {
            await MainActor.run { self.isLoadingHistory = true }
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM"
            let monthStr = formatter.string(from: month)

            let dayFormatter = DateFormatter()
            dayFormatter.dateFormat = "yyyy-MM-dd"

            let cleanEmail = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let cleanName = user.fullName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()

            var records: [AttendanceRecord] = []
            var fetchedFromApi = false

            // Ưu tiên 1: Server Report API lọc tuyệt đối theo email (tránh trùng họ tên & tránh giới hạn 500 dòng)
            if !cleanEmail.isEmpty,
               let encMonth = monthStr.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
               let encEmail = cleanEmail.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
               let apiUrl = URL(string: "\(ServerConfig.serverBaseUrl)/api/companies/\(cleanComp)/reports/attendance?month=\(encMonth)&email=\(encEmail)") {
                var apiReq = URLRequest(url: apiUrl)
                apiReq.setValue("application/json", forHTTPHeaderField: "Accept")
                if !idToken.isEmpty { apiReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
                if let (data, resp) = await DatabaseHelper.executeSafeRequest(apiReq),
                   (200...299).contains(resp.statusCode),
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   (json["success"] as? Bool) == true,
                   let recs = json["records"] as? [[String: Any]] {
                    fetchedFromApi = true
                    for o in recs {
                        let recEmail = ((o["userEmail"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        if !recEmail.isEmpty && recEmail != cleanEmail { continue }
                        records.append(AttendanceRecord(
                            id: (o["id"] as? String) ?? "",
                            userEmail: recEmail.isEmpty ? cleanEmail : recEmail,
                            userName: (o["userName"] as? String) ?? "",
                            userPhone: (o["userPhone"] as? String) ?? "",
                            maNhanVien: (o["maNhanVien"] as? String) ?? (o["employeeId"] as? String) ?? "",
                            employeeId: (o["employeeId"] as? String) ?? (o["maNhanVien"] as? String) ?? "",
                            departmentId: (o["departmentId"] as? String) ?? "",
                            departmentName: (o["departmentName"] as? String) ?? "",
                            donVi: (o["donVi"] as? String) ?? "",
                            date: (o["date"] as? String) ?? "",
                            checkInTime: (o["checkInTime"] as? NSNumber)?.int64Value ?? 0,
                            checkInLat: (o["checkInLat"] as? NSNumber)?.doubleValue ?? 0.0,
                            checkInLng: (o["checkInLng"] as? NSNumber)?.doubleValue ?? 0.0,
                            checkInAddress: (o["checkInAddress"] as? String) ?? "",
                            checkInStatus: (o["checkInStatus"] as? String) ?? "ON_TIME",
                            checkOutTime: (o["checkOutTime"] as? NSNumber)?.int64Value ?? 0,
                            checkOutLat: (o["checkOutLat"] as? NSNumber)?.doubleValue ?? 0.0,
                            checkOutLng: (o["checkOutLng"] as? NSNumber)?.doubleValue ?? 0.0,
                            checkOutAddress: (o["checkOutAddress"] as? String) ?? "",
                            checkOutStatus: (o["checkOutStatus"] as? String) ?? "NORMAL",
                            totalWorkMinutes: (o["totalWorkMinutes"] as? NSNumber)?.intValue ?? 0,
                            note: (o["note"] as? String) ?? "",
                            companyId: (o["companyId"] as? String) ?? cleanComp,
                            shiftType: (o["shiftType"] as? String) ?? "HC",
                            scheduledShiftCode: (o["scheduledShiftCode"] as? String) ?? "",
                            isUnscheduled: (o["isUnscheduled"] as? Bool) ?? false
                        ))
                    }
                }
            }

            if !fetchedFromApi {
                let listUrlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/attendances?pageSize=500"
                if let listUrl = URL(string: listUrlStr) {
                    var listReq = URLRequest(url: listUrl)
                    if !idToken.isEmpty { listReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
                    if let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(listReq),
                       httpResponse.statusCode == 200,
                       let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let docs = json["documents"] as? [[String: Any]] {
                        for doc in docs {
                            if let fields = doc["fields"] as? [String: Any],
                               let docName = doc["name"] as? String {
                                let docEmail = DatabaseHelper.getString(fields["userEmail"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                                let docUserName = DatabaseHelper.getString(fields["userName"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)
                                var dateVal = DatabaseHelper.getString(fields["date"] as? [String: Any])
                                let checkInTs = DatabaseHelper.getInt64(fields["checkInTime"] as? [String: Any])
                                if dateVal.isEmpty && checkInTs > 0 {
                                    dateVal = dayFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(checkInTs) / 1000.0))
                                }
                                let emailMatch = !cleanEmail.isEmpty && docEmail == cleanEmail
                                // CHỈ fallback theo tên khi bản ghi không có userEmail (chống trùng họ tên)
                                let nameMatch = docEmail.isEmpty && !cleanName.isEmpty && !docUserName.isEmpty && docUserName.lowercased() == cleanName
                                if (emailMatch || nameMatch) && dateVal.hasPrefix(monthStr) {
                                    let docId = docName.components(separatedBy: "/").last ?? ""
                                    let record = AttendanceRecord(
                                        id: docId,
                                        userEmail: docEmail.isEmpty ? cleanEmail : docEmail,
                                        userName: docUserName,
                                        userPhone: DatabaseHelper.getString(fields["userPhone"] as? [String: Any]),
                                        maNhanVien: DatabaseHelper.getString(fields["maNhanVien"] as? [String: Any]),
                                        employeeId: DatabaseHelper.getString(fields["employeeId"] as? [String: Any]),
                                        departmentId: DatabaseHelper.getString(fields["departmentId"] as? [String: Any]),
                                        departmentName: DatabaseHelper.getString(fields["departmentName"] as? [String: Any]),
                                        donVi: DatabaseHelper.getString(fields["donVi"] as? [String: Any]),
                                        date: dateVal,
                                        checkInTime: checkInTs,
                                        checkInLat: DatabaseHelper.getDouble(fields["checkInLat"] as? [String: Any]),
                                        checkInLng: DatabaseHelper.getDouble(fields["checkInLng"] as? [String: Any]),
                                        checkInAddress: DatabaseHelper.getString(fields["checkInAddress"] as? [String: Any]),
                                        checkInStatus: DatabaseHelper.getString(fields["checkInStatus"] as? [String: Any]),
                                        checkOutTime: DatabaseHelper.getInt64(fields["checkOutTime"] as? [String: Any]),
                                        checkOutLat: DatabaseHelper.getDouble(fields["checkOutLat"] as? [String: Any]),
                                        checkOutLng: DatabaseHelper.getDouble(fields["checkOutLng"] as? [String: Any]),
                                        checkOutAddress: DatabaseHelper.getString(fields["checkOutAddress"] as? [String: Any]),
                                        checkOutStatus: DatabaseHelper.getString(fields["checkOutStatus"] as? [String: Any]),
                                        totalWorkMinutes: DatabaseHelper.getInt(fields["totalWorkMinutes"] as? [String: Any]),
                                        note: DatabaseHelper.getString(fields["note"] as? [String: Any]),
                                        companyId: cleanComp,
                                        shiftType: DatabaseHelper.getString(fields["shiftType"] as? [String: Any]),
                                        scheduledShiftCode: DatabaseHelper.getString(fields["scheduledShiftCode"] as? [String: Any]),
                                        isUnscheduled: (fields["isUnscheduled"] as? [String: Any])?["booleanValue"] as? Bool ?? false
                                    )
                                    records.append(record)
                                }
                            }
                        }
                    }
                }
            }

            records.sort { max($0.checkInTime, $0.checkOutTime) > max($1.checkInTime, $1.checkOutTime) }

            await MainActor.run {
                self.attendanceHistory = records
                self.isLoadingHistory = false
            }
        }
    }

    // MARK: - FETCH ALL ATTENDANCE HISTORY (CHO BÁO CÁO QUẢN LÝ / ADMIN)
    public func fetchAllAttendanceHistory(month: Date) {
        Task {
            await MainActor.run { self.isLoadingHistory = true }
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM"
            let monthStr = formatter.string(from: month)

            let listUrlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/attendances?pageSize=500"
            guard let listUrl = URL(string: listUrlStr) else {
                await MainActor.run { self.isLoadingHistory = false }
                return
            }

            var listReq = URLRequest(url: listUrl)
            if !idToken.isEmpty { listReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }

            var records: [AttendanceRecord] = []
            if let (data, http) = await DatabaseHelper.executeSafeRequest(listReq),
               http.statusCode == 200,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let docs = json["documents"] as? [[String: Any]] {

                for doc in docs {
                    if let f = doc["fields"] as? [String: Any],
                       let docName = doc["name"] as? String {
                        let d = DatabaseHelper.getString(f["date"] as? [String: Any])
                        if d.hasPrefix(monthStr) {
                            let docId = docName.components(separatedBy: "/").last ?? ""
                            let rec = AttendanceRecord(
                                id: docId,
                                userEmail: DatabaseHelper.getString(f["userEmail"] as? [String: Any]),
                                userName: DatabaseHelper.getString(f["userName"] as? [String: Any]),
                                userPhone: DatabaseHelper.getString(f["userPhone"] as? [String: Any]),
                                maNhanVien: DatabaseHelper.getString(f["maNhanVien"] as? [String: Any]),
                                employeeId: DatabaseHelper.getString(f["employeeId"] as? [String: Any]),
                                departmentId: DatabaseHelper.getString(f["departmentId"] as? [String: Any]),
                                departmentName: DatabaseHelper.getString(f["departmentName"] as? [String: Any]),
                                donVi: DatabaseHelper.getString(f["donVi"] as? [String: Any]),
                                date: d,
                                checkInTime: DatabaseHelper.getInt64(f["checkInTime"] as? [String: Any]),
                                checkInLat: DatabaseHelper.getDouble(f["checkInLat"] as? [String: Any]),
                                checkInLng: DatabaseHelper.getDouble(f["checkInLng"] as? [String: Any]),
                                checkInAddress: DatabaseHelper.getString(f["checkInAddress"] as? [String: Any]),
                                checkInStatus: DatabaseHelper.getString(f["checkInStatus"] as? [String: Any]),
                                checkOutTime: DatabaseHelper.getInt64(f["checkOutTime"] as? [String: Any]),
                                checkOutLat: DatabaseHelper.getDouble(f["checkOutLat"] as? [String: Any]),
                                checkOutLng: DatabaseHelper.getDouble(f["checkOutLng"] as? [String: Any]),
                                checkOutAddress: DatabaseHelper.getString(f["checkOutAddress"] as? [String: Any]),
                                checkOutStatus: DatabaseHelper.getString(f["checkOutStatus"] as? [String: Any]),
                                totalWorkMinutes: DatabaseHelper.getInt(f["totalWorkMinutes"] as? [String: Any]),
                                note: DatabaseHelper.getString(f["note"] as? [String: Any]),
                                companyId: self.companyId,
                                shiftType: DatabaseHelper.getString(f["shiftType"] as? [String: Any]),
                                scheduledShiftCode: DatabaseHelper.getString(f["scheduledShiftCode"] as? [String: Any]),
                                isUnscheduled: (f["isUnscheduled"] as? [String: Any])?["booleanValue"] as? Bool ?? false
                            )
                            records.append(rec)
                        }
                    }
                }
            }

            records.sort { $0.date > $1.date }

            await MainActor.run {
                self.attendanceHistory = records
                self.isLoadingHistory = false
            }
        }
    }

    // MARK: - PARSE ATTENDANCE RECORD HELPER
    private func parseAttendanceRecord(docId: String, fields: [String: Any]) -> AttendanceRecord {
        return AttendanceRecord(
            id: docId,
            userEmail: DatabaseHelper.getString(fields["userEmail"] as? [String: Any]),
            userName: DatabaseHelper.getString(fields["userName"] as? [String: Any]),
            userPhone: DatabaseHelper.getString(fields["userPhone"] as? [String: Any]),
            maNhanVien: DatabaseHelper.getString(fields["maNhanVien"] as? [String: Any]),
            employeeId: DatabaseHelper.getString(fields["employeeId"] as? [String: Any]),
            departmentId: DatabaseHelper.getString(fields["departmentId"] as? [String: Any]),
            departmentName: DatabaseHelper.getString(fields["departmentName"] as? [String: Any]),
            donVi: DatabaseHelper.getString(fields["donVi"] as? [String: Any]),
            date: DatabaseHelper.getString(fields["date"] as? [String: Any]),
            checkInTime: DatabaseHelper.getInt64(fields["checkInTime"] as? [String: Any]),
            checkInLat: DatabaseHelper.getDouble(fields["checkInLat"] as? [String: Any]),
            checkInLng: DatabaseHelper.getDouble(fields["checkInLng"] as? [String: Any]),
            checkInAddress: DatabaseHelper.getString(fields["checkInAddress"] as? [String: Any]),
            checkInStatus: DatabaseHelper.getString(fields["checkInStatus"] as? [String: Any]),
            checkOutTime: DatabaseHelper.getInt64(fields["checkOutTime"] as? [String: Any]),
            checkOutLat: DatabaseHelper.getDouble(fields["checkOutLat"] as? [String: Any]),
            checkOutLng: DatabaseHelper.getDouble(fields["checkOutLng"] as? [String: Any]),
            checkOutAddress: DatabaseHelper.getString(fields["checkOutAddress"] as? [String: Any]),
            checkOutStatus: DatabaseHelper.getString(fields["checkOutStatus"] as? [String: Any]),
            totalWorkMinutes: DatabaseHelper.getInt(fields["totalWorkMinutes"] as? [String: Any]),
            note: DatabaseHelper.getString(fields["note"] as? [String: Any]),
            companyId: self.companyId,
            shiftType: DatabaseHelper.getString(fields["shiftType"] as? [String: Any]),
            scheduledShiftCode: DatabaseHelper.getString(fields["scheduledShiftCode"] as? [String: Any]),
            isUnscheduled: (fields["isUnscheduled"] as? [String: Any])?["booleanValue"] as? Bool ?? false,
            isOnTempLeave: (fields["isOnTempLeave"] as? [String: Any])?["booleanValue"] as? Bool ?? false,
            tempLeaveStatus: DatabaseHelper.getString(fields["tempLeaveStatus"] as? [String: Any]),
            tempLeaveExpectedReturnAt: DatabaseHelper.getInt64(fields["tempLeaveExpectedReturnAt"] as? [String: Any]),
            tempLeaveApprovedMinutes: DatabaseHelper.getInt(fields["tempLeaveApprovedMinutes"] as? [String: Any])
        )
    }

    // MARK: - PARSE TRAVEL EXPENSE HELPER
    private func parseExpenseRecord(docId: String, fields: [String: Any]) -> TravelExpenseRecord {
        return TravelExpenseRecord(
            id: docId,
            ticketId: DatabaseHelper.getString(fields["ticketId"] as? [String: Any]),
            ticketSubject: DatabaseHelper.getString(fields["ticketSubject"] as? [String: Any]),
            technicianEmail: DatabaseHelper.getString(fields["technicianEmail"] as? [String: Any]),
            technicianName: DatabaseHelper.getString(fields["technicianName"] as? [String: Any]),
            departmentId: DatabaseHelper.getString(fields["departmentId"] as? [String: Any]),
            fromDonVi: DatabaseHelper.getString(fields["fromDonVi"] as? [String: Any]),
            toDonVi: DatabaseHelper.getString(fields["toDonVi"] as? [String: Any]),
            date: DatabaseHelper.getString(fields["date"] as? [String: Any]),
            timestamp: DatabaseHelper.getInt64(fields["timestamp"] as? [String: Any]),
            distanceKm: DatabaseHelper.getDouble(fields["distanceKm"] as? [String: Any]),
            kmExpenseAmount: DatabaseHelper.getDouble(fields["kmExpenseAmount"] as? [String: Any]),
            tripAllowanceAmount: DatabaseHelper.getDouble(fields["tripAllowanceAmount"] as? [String: Any]),
            totalAmount: DatabaseHelper.getDouble(fields["totalAmount"] as? [String: Any]),
            status: DatabaseHelper.getString(fields["status"] as? [String: Any]).isEmpty ? "PENDING" : DatabaseHelper.getString(fields["status"] as? [String: Any]),
            approvedBy: DatabaseHelper.getString(fields["approvedBy"] as? [String: Any]),
            approvedAt: DatabaseHelper.getInt64(fields["approvedAt"] as? [String: Any]),
            note: DatabaseHelper.getString(fields["note"] as? [String: Any]),
            rejectReason: DatabaseHelper.getString(fields["rejectReason"] as? [String: Any])
        )
    }

    // MARK: - FETCH FULL MONTHLY REPORT (ĐỒNG BỘ 1:1 VỚI ANDROID lines 220-417 & AttendanceRepository.kt lines 281-408)
    public func fetchMonthlyReport(monthStr: String? = nil, silent: Bool = false) {
        let targetMonth = (monthStr?.isEmpty == false) ? monthStr! : selectedReportMonth
        selectedReportMonth = targetMonth

        Task {
            await self.performFetchMonthlyReport(targetMonth: targetMonth, silent: silent)
        }
    }

    private func performFetchMonthlyReport(targetMonth: String, silent: Bool = false) async {
        if !silent {
            await MainActor.run { self.isLoadingReport = true }
        }

        let cleanComp = cleanCompanyId
        guard !cleanComp.isEmpty else {
            await MainActor.run { self.isLoadingReport = false }
            return
        }

        // 1. Fetch Travel Expense Config
        let cfg = await fetchTravelExpenseConfigAsync()

        // 2. Fetch attendances + precomputed summary from Server API
        let (fetchedRecords, serverAttReport) = await fetchMonthlyAttendances(cleanComp: cleanComp, targetMonth: targetMonth)

        let builtReport: AttendanceMonthlyReport
        if let srv = serverAttReport {
            builtReport = srv
        } else {
            let totalRec: Int = fetchedRecords.count
            let onTime: Int = fetchedRecords.filter { $0.checkInStatus == "ON_TIME" }.count
            let late: Int = fetchedRecords.filter { $0.checkInStatus == "LATE" }.count
            let early: Int = fetchedRecords.filter { $0.checkOutStatus == "EARLY" }.count
            let totalMins: Int = fetchedRecords.reduce(0) { (acc: Int, r: AttendanceRecord) -> Int in acc + r.totalWorkMinutes }
            let totalHours: Double = (Double(round(Double(totalMins) / 6.0)) / 10.0)
            let onTimePct: Double = totalRec > 0 ? (Double(onTime) / Double(totalRec)) * 100.0 : 0.0
            let distinctDays: Int = Set(fetchedRecords.map { $0.date }).count

            let summaries: [TechnicianAttendanceSummary] = Dictionary(grouping: fetchedRecords, by: { $0.userEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }).map { (em: String, list: [AttendanceRecord]) -> TechnicianAttendanceSummary in
                let name = list.first(where: { !$0.userName.isEmpty })?.userName ?? em
                let dName = list.first(where: { !$0.departmentName.isEmpty })?.departmentName ?? list.first?.departmentId ?? ""
                let mnv = list.first(where: { !$0.mnvDisplay.isEmpty })?.mnvDisplay ?? ""
                let tDays = list.count
                let tOnTime = list.filter { $0.checkInStatus == "ON_TIME" }.count
                let tLate = list.filter { $0.checkInStatus == "LATE" }.count
                let tEarly = list.filter { $0.checkOutStatus == "EARLY" }.count
                let tMins = list.reduce(0) { (acc: Int, r: AttendanceRecord) -> Int in acc + r.totalWorkMinutes }
                let tHrs = (Double(round(Double(tMins) / 6.0)) / 10.0)

                return TechnicianAttendanceSummary(
                    technicianEmail: em,
                    technicianName: name,
                    maNhanVien: mnv,
                    employeeId: mnv,
                    departmentName: dName,
                    totalDays: tDays,
                    onTimeDays: tOnTime,
                    lateDays: tLate,
                    earlyDays: tEarly,
                    totalHours: tHrs
                )
            }.sorted { $0.totalDays > $1.totalDays }

            builtReport = AttendanceMonthlyReport(
                month: targetMonth,
                totalWorkDays: distinctDays,
                totalRecords: totalRec,
                onTimeCount: onTime,
                lateCount: late,
                earlyLeaveCount: early,
                totalWorkHours: totalHours,
                onTimePercentage: onTimePct,
                records: fetchedRecords,
                technicianSummaries: summaries
            )
        }

        // 3. Fetch Travel Expense Records + precomputed summary from Server API
        let (fetchedExpenses, serverExpReport) = await fetchMonthlyExpenses(cleanComp: cleanComp, targetMonth: targetMonth, config: cfg)

        let builtExpenseReport: TravelExpenseReport
        if let srvExp = serverExpReport {
            builtExpenseReport = srvExp
        } else {
            let validExpenses = fetchedExpenses.filter { $0.status != "REJECTED" }
            let expTotalTrips: Int = validExpenses.count
            let expTotalKm: Double = validExpenses.reduce(0.0) { (acc: Double, r: TravelExpenseRecord) -> Double in acc + r.distanceKm }
            let expTotalAmount: Double = validExpenses.reduce(0.0) { (acc: Double, r: TravelExpenseRecord) -> Double in acc + r.totalAmount }
            let expPending: Double = fetchedExpenses.filter { $0.status == "PENDING" }.reduce(0.0) { (acc: Double, r: TravelExpenseRecord) -> Double in acc + r.totalAmount }
            let expApproved: Double = fetchedExpenses.filter { $0.status == "APPROVED" }.reduce(0.0) { (acc: Double, r: TravelExpenseRecord) -> Double in acc + r.totalAmount }
            let expPaid: Double = fetchedExpenses.filter { $0.status == "PAID" }.reduce(0.0) { (acc: Double, r: TravelExpenseRecord) -> Double in acc + r.totalAmount }
            let expRejected: Double = fetchedExpenses.filter { $0.status == "REJECTED" }.reduce(0.0) { (acc: Double, r: TravelExpenseRecord) -> Double in acc + r.totalAmount }

            let expSummaries: [TechnicianExpenseSummary] = Dictionary(grouping: fetchedExpenses, by: { $0.technicianEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }).map { (em: String, list: [TravelExpenseRecord]) -> TechnicianExpenseSummary in
                let name = list.first(where: { !$0.technicianName.isEmpty })?.technicianName ?? em
                let dName = list.first(where: { !$0.departmentId.isEmpty })?.departmentId ?? ""
                let validList = list.filter { $0.status != "REJECTED" }
                let tTrips = validList.count
                let tKm = validList.reduce(0.0) { (acc: Double, r: TravelExpenseRecord) -> Double in acc + r.distanceKm }
                let tAmt = validList.reduce(0.0) { (acc: Double, r: TravelExpenseRecord) -> Double in acc + r.totalAmount }
                let pAmt = list.filter { $0.status == "PENDING" }.reduce(0.0) { (acc: Double, r: TravelExpenseRecord) -> Double in acc + r.totalAmount }
                let aAmt = list.filter { $0.status == "APPROVED" }.reduce(0.0) { (acc: Double, r: TravelExpenseRecord) -> Double in acc + r.totalAmount }
                let pdAmt = list.filter { $0.status == "PAID" }.reduce(0.0) { (acc: Double, r: TravelExpenseRecord) -> Double in acc + r.totalAmount }
                let rAmt = list.filter { $0.status == "REJECTED" }.reduce(0.0) { (acc: Double, r: TravelExpenseRecord) -> Double in acc + r.totalAmount }
                let pCnt = list.filter { $0.status == "PENDING" }.count
                let aCnt = list.filter { $0.status == "APPROVED" }.count
                let pdCnt = list.filter { $0.status == "PAID" }.count
                let rCnt = list.filter { $0.status == "REJECTED" }.count
                return TechnicianExpenseSummary(
                    technicianEmail: em,
                    technicianName: name,
                    maNhanVien: "",
                    employeeId: "",
                    departmentName: dName,
                    totalTrips: tTrips,
                    totalDistanceKm: tKm,
                    totalAmount: tAmt,
                    pendingAmount: pAmt,
                    approvedAmount: aAmt,
                    paidAmount: pdAmt,
                    rejectedAmount: rAmt,
                    pendingCount: pCnt,
                    approvedCount: aCnt,
                    paidCount: pdCnt,
                    rejectedCount: rCnt
                )
            }.sorted { $0.totalAmount > $1.totalAmount }

            builtExpenseReport = TravelExpenseReport(
                month: targetMonth,
                totalTrips: expTotalTrips,
                totalDistanceKm: expTotalKm,
                totalExpenseAmount: expTotalAmount,
                pendingAmount: expPending,
                approvedAmount: expApproved,
                paidAmount: expPaid,
                rejectedAmount: expRejected,
                records: fetchedExpenses,
                technicianSummaries: expSummaries
            )
        }

        await MainActor.run {
            self.attendanceReport = builtReport
            self.expenseReport = builtExpenseReport
            self.attendanceHistory = fetchedRecords
            self.isLoadingReport = false
        }
    }

    private func fetchMonthlyAttendances(cleanComp: String, targetMonth: String) async -> ([AttendanceRecord], AttendanceMonthlyReport?) {
        // 100% Server-Driven Report API + UserDefaults JSON Cache khi mất mạng (không tự tính cục bộ)
        let cacheKey = "qltb_report_cache_v1.att.\(cleanComp).\(targetMonth)"
        var jsonData: Data? = nil
        if let encodedMonth = targetMonth.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let apiUrl = URL(string: "\(ServerConfig.serverBaseUrl)/api/companies/\(cleanComp)/reports/attendance?month=\(encodedMonth)") {
            var apiReq = URLRequest(url: apiUrl)
            apiReq.setValue("application/json", forHTTPHeaderField: "Accept")
            if !idToken.isEmpty { apiReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
            if let (data, resp) = await DatabaseHelper.executeSafeRequest(apiReq),
               (200...299).contains(resp.statusCode) {
                jsonData = data
                UserDefaults.standard.set(data, forKey: cacheKey)
            }
        }
        if jsonData == nil {
            jsonData = UserDefaults.standard.data(forKey: cacheKey)
        }
        if let data = jsonData,
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           (json["success"] as? Bool) == true,
           let recs = json["records"] as? [[String: Any]] {
            let parsed: [AttendanceRecord] = recs.map { o in
                AttendanceRecord(
                    id: (o["id"] as? String) ?? "",
                    userEmail: (o["userEmail"] as? String) ?? "",
                    userName: (o["userName"] as? String) ?? "",
                    userPhone: (o["userPhone"] as? String) ?? "",
                    maNhanVien: (o["maNhanVien"] as? String) ?? (o["employeeId"] as? String) ?? "",
                    employeeId: (o["employeeId"] as? String) ?? (o["maNhanVien"] as? String) ?? "",
                    departmentId: (o["departmentId"] as? String) ?? "",
                    departmentName: (o["departmentName"] as? String) ?? "",
                    donVi: (o["donVi"] as? String) ?? "",
                    date: (o["date"] as? String) ?? "",
                    checkInTime: (o["checkInTime"] as? NSNumber)?.int64Value ?? 0,
                    checkInLat: (o["checkInLat"] as? NSNumber)?.doubleValue ?? 0.0,
                    checkInLng: (o["checkInLng"] as? NSNumber)?.doubleValue ?? 0.0,
                    checkInAddress: (o["checkInAddress"] as? String) ?? "",
                    checkInStatus: (o["checkInStatus"] as? String) ?? "ON_TIME",
                    checkOutTime: (o["checkOutTime"] as? NSNumber)?.int64Value ?? 0,
                    checkOutLat: (o["checkOutLat"] as? NSNumber)?.doubleValue ?? 0.0,
                    checkOutLng: (o["checkOutLng"] as? NSNumber)?.doubleValue ?? 0.0,
                    checkOutAddress: (o["checkOutAddress"] as? String) ?? "",
                    checkOutStatus: (o["checkOutStatus"] as? String) ?? "NORMAL",
                    totalWorkMinutes: (o["totalWorkMinutes"] as? NSNumber)?.intValue ?? 0,
                    note: (o["note"] as? String) ?? "",
                    companyId: (o["companyId"] as? String) ?? cleanComp,
                    shiftType: (o["shiftType"] as? String) ?? "HC",
                    scheduledShiftCode: (o["scheduledShiftCode"] as? String) ?? "",
                    isUnscheduled: (o["isUnscheduled"] as? Bool) ?? false,
                    checkInDeviceId: (o["checkInDeviceId"] as? String) ?? "",
                    checkInDeviceName: (o["checkInDeviceName"] as? String) ?? "",
                    checkOutDeviceId: (o["checkOutDeviceId"] as? String) ?? "",
                    checkOutDeviceName: (o["checkOutDeviceName"] as? String) ?? "",
                    checkInPlatform: (o["checkInPlatform"] as? String) ?? "IOS",
                    clientIp: (o["clientIp"] as? String) ?? ""
                )
            }.sorted { $0.date > $1.date }

            var srvReport: AttendanceMonthlyReport? = nil
            if let totalRec = (json["totalRecords"] as? NSNumber)?.intValue {
                let sumArr = (json["technicianSummaries"] as? [[String: Any]]) ?? []
                let srvSums: [TechnicianAttendanceSummary] = sumArr.map { s in
                    let em = ((s["userEmail"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    let mnv = (s["maNhanVien"] as? String) ?? ""
                    return TechnicianAttendanceSummary(
                        technicianEmail: em,
                        technicianName: (s["userName"] as? String) ?? em,
                        maNhanVien: mnv,
                        employeeId: mnv,
                        departmentName: (s["departmentName"] as? String) ?? "",
                        totalDays: (s["totalDays"] as? NSNumber)?.intValue ?? (s["totalRecords"] as? NSNumber)?.intValue ?? 0,
                        onTimeDays: (s["onTimeCount"] as? NSNumber)?.intValue ?? 0,
                        lateDays: (s["lateCount"] as? NSNumber)?.intValue ?? 0,
                        earlyDays: (s["earlyLeaveCount"] as? NSNumber)?.intValue ?? 0,
                        totalHours: (s["totalWorkHours"] as? NSNumber)?.doubleValue ?? 0.0
                    )
                }
                srvReport = AttendanceMonthlyReport(
                    month: (json["month"] as? String) ?? targetMonth,
                    totalWorkDays: (json["totalWorkDays"] as? NSNumber)?.intValue ?? 0,
                    totalRecords: totalRec,
                    onTimeCount: (json["onTimeCount"] as? NSNumber)?.intValue ?? 0,
                    lateCount: (json["lateCount"] as? NSNumber)?.intValue ?? 0,
                    earlyLeaveCount: (json["earlyLeaveCount"] as? NSNumber)?.intValue ?? 0,
                    totalWorkHours: (json["totalWorkHours"] as? NSNumber)?.doubleValue ?? 0.0,
                    onTimePercentage: (json["onTimePercentage"] as? NSNumber)?.doubleValue ?? 0.0,
                    records: parsed,
                    technicianSummaries: srvSums
                )
            }
            return (parsed, srvReport)
        }
        return ([], nil)
    }

    private func _unusedLegacyFetchMonthlyAttendances(cleanComp: String, targetMonth: String) async -> [AttendanceRecord] {

        var fetchedRecords: [AttendanceRecord] = []

        let queryUrlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp):runQuery"
        if let qUrl = URL(string: queryUrlStr) {
            var qReq = URLRequest(url: qUrl)
            qReq.httpMethod = "POST"
            qReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if !idToken.isEmpty { qReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }

            let body: [String: Any] = [
                "structuredQuery": [
                    "from": [["collectionId": "attendances"]],
                    "orderBy": [
                        [
                            "field": ["fieldPath": "date"],
                            "direction": "DESCENDING"
                        ]
                    ],
                    "limit": 500
                ]
            ]
            qReq.httpBody = try? JSONSerialization.data(withJSONObject: body)

            if let (data, resp) = await DatabaseHelper.executeSafeRequest(qReq),
               let http = resp as? HTTPURLResponse, http.statusCode == 200,
               let jsonArray = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                for docResult in jsonArray {
                    if let doc = docResult["document"] as? [String: Any],
                       let fields = doc["fields"] as? [String: Any],
                       let docName = doc["name"] as? String {
                        let dDate = DatabaseHelper.getString(fields["date"] as? [String: Any])
                        if dDate.hasPrefix(targetMonth) {
                            let docId = docName.components(separatedBy: "/").last ?? ""
                            fetchedRecords.append(parseAttendanceRecord(docId: docId, fields: fields))
                        }
                    }
                }
            }
        }

        // Fallback: list collection attendances if structuredQuery didn't return
        if fetchedRecords.isEmpty {
            let listUrlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/attendances?pageSize=300"
            if let listUrl = URL(string: listUrlStr) {
                var listReq = URLRequest(url: listUrl)
                if !idToken.isEmpty { listReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
                if let (data, resp) = await DatabaseHelper.executeSafeRequest(listReq),
                   let http = resp as? HTTPURLResponse, http.statusCode == 200,
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let docs = json["documents"] as? [[String: Any]] {
                    for doc in docs {
                        if let fields = doc["fields"] as? [String: Any],
                           let docName = doc["name"] as? String {
                            let dDate = DatabaseHelper.getString(fields["date"] as? [String: Any])
                            if dDate.hasPrefix(targetMonth) {
                                let docId = docName.components(separatedBy: "/").last ?? ""
                                fetchedRecords.append(parseAttendanceRecord(docId: docId, fields: fields))
                            }
                        }
                    }
                }
            }
        }

        fetchedRecords.sort { $0.date > $1.date }
        return fetchedRecords
    }

    private func fetchMonthlyExpenses(cleanComp: String, targetMonth: String, config: TravelExpenseConfig) async -> ([TravelExpenseRecord], TravelExpenseReport?) {
        // 100% Server-Driven Report API + UserDefaults JSON Cache khi mất mạng (không tự tính cục bộ)
        let cacheKey = "qltb_report_cache_v1.exp.\(cleanComp).\(targetMonth)"
        var jsonData: Data? = nil
        if let encodedMonth = targetMonth.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let apiUrl = URL(string: "\(ServerConfig.serverBaseUrl)/api/companies/\(cleanComp)/reports/travel-expenses?month=\(encodedMonth)") {
            var apiReq = URLRequest(url: apiUrl)
            apiReq.setValue("application/json", forHTTPHeaderField: "Accept")
            if !idToken.isEmpty { apiReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
            if let (data, resp) = await DatabaseHelper.executeSafeRequest(apiReq),
               (200...299).contains(resp.statusCode) {
                jsonData = data
                UserDefaults.standard.set(data, forKey: cacheKey)
            }
        }
        if jsonData == nil {
            jsonData = UserDefaults.standard.data(forKey: cacheKey)
        }
        if let data = jsonData,
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           (json["success"] as? Bool) == true,
           let recs = json["records"] as? [[String: Any]] {
            let parsed: [TravelExpenseRecord] = recs.map { o in
                TravelExpenseRecord(
                    id: (o["id"] as? String) ?? "",
                    ticketId: (o["ticketId"] as? String) ?? "",
                    ticketSubject: (o["ticketSubject"] as? String) ?? "",
                    technicianEmail: (o["technicianEmail"] as? String) ?? "",
                    technicianName: (o["technicianName"] as? String) ?? "",
                    departmentId: (o["departmentId"] as? String) ?? "",
                    fromDonVi: (o["fromDonVi"] as? String) ?? "",
                    toDonVi: (o["toDonVi"] as? String) ?? "",
                    date: (o["date"] as? String) ?? "",
                    timestamp: (o["timestamp"] as? NSNumber)?.int64Value ?? 0,
                    distanceKm: (o["distanceKm"] as? NSNumber)?.doubleValue ?? 0.0,
                    kmExpenseAmount: (o["kmExpenseAmount"] as? NSNumber)?.doubleValue ?? 0.0,
                    tripAllowanceAmount: (o["tripAllowanceAmount"] as? NSNumber)?.doubleValue ?? 0.0,
                    totalAmount: (o["totalAmount"] as? NSNumber)?.doubleValue ?? 0.0,
                    status: (o["status"] as? String) ?? "PENDING",
                    approvedBy: (o["approvedBy"] as? String) ?? "",
                    approvedAt: (o["approvedAt"] as? NSNumber)?.int64Value ?? 0,
                    note: (o["note"] as? String) ?? "",
                    rejectReason: (o["rejectReason"] as? String) ?? ""
                )
            }

            var srvReport: TravelExpenseReport? = nil
            if let totalTrips = (json["totalTrips"] as? NSNumber)?.intValue {
                let sumArr = (json["technicianSummaries"] as? [[String: Any]]) ?? []
                let srvSums: [TechnicianExpenseSummary] = sumArr.map { s in
                    let em = ((s["technicianEmail"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    return TechnicianExpenseSummary(
                        technicianEmail: em,
                        technicianName: (s["technicianName"] as? String) ?? em,
                        maNhanVien: "",
                        employeeId: "",
                        departmentName: (s["departmentName"] as? String) ?? "",
                        totalTrips: (s["totalTrips"] as? NSNumber)?.intValue ?? 0,
                        totalDistanceKm: (s["totalDistanceKm"] as? NSNumber)?.doubleValue ?? 0.0,
                        totalAmount: (s["totalAmount"] as? NSNumber)?.doubleValue ?? 0.0,
                        pendingAmount: (s["pendingAmount"] as? NSNumber)?.doubleValue ?? 0.0,
                        approvedAmount: (s["approvedAmount"] as? NSNumber)?.doubleValue ?? 0.0,
                        paidAmount: (s["paidAmount"] as? NSNumber)?.doubleValue ?? 0.0,
                        rejectedAmount: (s["rejectedAmount"] as? NSNumber)?.doubleValue ?? 0.0,
                        pendingCount: (s["pendingCount"] as? NSNumber)?.intValue ?? 0,
                        approvedCount: (s["approvedCount"] as? NSNumber)?.intValue ?? 0,
                        paidCount: (s["paidCount"] as? NSNumber)?.intValue ?? 0,
                        rejectedCount: (s["rejectedCount"] as? NSNumber)?.intValue ?? 0
                    )
                }
                srvReport = TravelExpenseReport(
                    month: (json["month"] as? String) ?? targetMonth,
                    totalTrips: totalTrips,
                    totalDistanceKm: (json["totalDistanceKm"] as? NSNumber)?.doubleValue ?? 0.0,
                    totalExpenseAmount: (json["totalExpenseAmount"] as? NSNumber)?.doubleValue ?? 0.0,
                    pendingAmount: (json["pendingAmount"] as? NSNumber)?.doubleValue ?? 0.0,
                    approvedAmount: (json["approvedAmount"] as? NSNumber)?.doubleValue ?? 0.0,
                    paidAmount: (json["paidAmount"] as? NSNumber)?.doubleValue ?? 0.0,
                    rejectedAmount: (json["rejectedAmount"] as? NSNumber)?.doubleValue ?? 0.0,
                    records: parsed,
                    technicianSummaries: srvSums
                )
            }
            return (parsed, srvReport)
        }
        return ([], nil)
    }

    private func _unusedLegacyFetchMonthlyExpenses(cleanComp: String, targetMonth: String, config: TravelExpenseConfig) async -> [TravelExpenseRecord] {

        var savedExpenseStatusMap: [String: String] = [:]
        var savedRejectReasonMap: [String: String] = [:]

        // Tính startMillis và endMillis cho targetMonth (yyyy-MM)
        var startMillis: Int64 = 0
        var endMillis: Int64 = Int64.max
        let parts = targetMonth.components(separatedBy: "-")
        if parts.count >= 2, let y = Int(parts[0]), let m = Int(parts[1]) {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
            var startComps = DateComponents()
            startComps.year = y
            startComps.month = m
            startComps.day = 1
            startComps.hour = 0
            startComps.minute = 0
            startComps.second = 0
            if let sDate = cal.date(from: startComps) {
                startMillis = Int64(sDate.timeIntervalSince1970 * 1000)
                if let nextM = cal.date(byAdding: .month, value: 1, to: sDate) {
                    endMillis = Int64(nextM.timeIntervalSince1970 * 1000) - 1
                }
            }
        }

        // 1. Lấy danh sách duyệt travel_expenses (đồng bộ 1:1 Android: lấy danh sách duyệt)
        let expGetUrlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/travel_expenses?pageSize=500"
        if let expGetUrl = URL(string: expGetUrlStr) {
            var expReq = URLRequest(url: expGetUrl)
            if !idToken.isEmpty { expReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
            if let (expData, expResp) = await DatabaseHelper.executeSafeRequest(expReq),
               let httpExp = expResp as? HTTPURLResponse, httpExp.statusCode == 200,
               let expJson = try? JSONSerialization.jsonObject(with: expData) as? [String: Any],
               let expDocs = expJson["documents"] as? [[String: Any]] {
                for doc in expDocs {
                    if let fields = doc["fields"] as? [String: Any],
                       let docName = doc["name"] as? String {
                        let docId = docName.components(separatedBy: "/").last ?? ""
                        let st = DatabaseHelper.getString(fields["status"] as? [String: Any])
                        let rj = DatabaseHelper.getString(fields["rejectReason"] as? [String: Any])
                        if !docId.isEmpty {
                            savedExpenseStatusMap[docId] = st.isEmpty ? "PENDING" : st
                            if !rj.isEmpty { savedRejectReasonMap[docId] = rj }
                        }
                    }
                }
            }
        }

        var fetchedExpenses: [TravelExpenseRecord] = []

        // 2. Lấy danh sách phiếu support_tickets qua runQuery (đồng bộ 1:1 Android)
        let tixUrlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp):runQuery"
        var tixDocsList: [[String: Any]] = []

        if let tixUrl = URL(string: tixUrlStr) {
            var tixReq = URLRequest(url: tixUrl)
            tixReq.httpMethod = "POST"
            tixReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if !idToken.isEmpty { tixReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
            let body: [String: Any] = [
                "structuredQuery": [
                    "from": [["collectionId": "support_tickets"]],
                    "where": [
                        "compositeFilter": [
                            "op": "AND",
                            "filters": [
                                [
                                    "fieldFilter": [
                                        "field": ["fieldPath": "createdAt"],
                                        "op": "GREATER_THAN_OR_EQUAL",
                                        "value": ["integerValue": String(startMillis)]
                                    ]
                                ],
                                [
                                    "fieldFilter": [
                                        "field": ["fieldPath": "createdAt"],
                                        "op": "LESS_THAN_OR_EQUAL",
                                        "value": ["integerValue": String(endMillis)]
                                    ]
                                ]
                            ]
                        ]
                    ],
                    "limit": 1000
                ]
            ]
            tixReq.httpBody = try? JSONSerialization.data(withJSONObject: body)

            if let (tixData, tixResp) = await DatabaseHelper.executeSafeRequest(tixReq),
               let httpTix = tixResp as? HTTPURLResponse, httpTix.statusCode == 200,
               let tixArray = try? JSONSerialization.jsonObject(with: tixData) as? [[String: Any]] {
                for item in tixArray {
                    if let doc = item["document"] as? [String: Any] {
                        tixDocsList.append(doc)
                    }
                }
            }
        }

        // Fallback: Nếu runQuery không trả về bản ghi nào, truy vấn trực tiếp support_tickets đúng công ty (KHÔNG fallback sang SGCOOP tránh rò rỉ dữ liệu cross-tenant)
        if tixDocsList.isEmpty {
            let listUrlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/support_tickets?pageSize=500"
            if let listUrl = URL(string: listUrlStr) {
                var listReq = URLRequest(url: listUrl)
                if !idToken.isEmpty { listReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
                if let (data, resp) = await DatabaseHelper.executeSafeRequest(listReq),
                   let http = resp as? HTTPURLResponse, http.statusCode == 200,
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let docs = json["documents"] as? [[String: Any]] {
                    for doc in docs {
                        tixDocsList.append(doc)
                    }
                }
            }
        }

        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.calendar = Calendar(identifier: .gregorian)
        df.dateFormat = "yyyy-MM-dd"
        df.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current

        let cfg = config
        let pKm = cfg.pricePerKm > 0 ? cfg.pricePerKm : 5000.0
        let tAllow = cfg.tripBaseAllowance > 0 ? cfg.tripBaseAllowance : 50000.0

        let checkOutParts = cfg.standardCheckOutTime.components(separatedBy: ":")
        let checkOutHour = Int(checkOutParts.first ?? "") ?? 17
        let checkOutMinute = checkOutParts.count > 1 ? (Int(checkOutParts[1]) ?? 0) : 0

        let checkInParts = cfg.standardCheckInTime.components(separatedBy: ":")
        let checkInHour = Int(checkInParts.first ?? "") ?? 8
        let checkInMinute = checkInParts.count > 1 ? (Int(checkInParts[1]) ?? 0) : 0

        for doc in tixDocsList {
            guard let fields = doc["fields"] as? [String: Any],
                  let docName = doc["name"] as? String else { continue }
            let ticketId = docName.components(separatedBy: "/").last ?? ""
            let createdAt = DatabaseHelper.getInt64(fields["createdAt"] as? [String: Any])
            if createdAt <= 0 || createdAt < startMillis || createdAt > endMillis {
                continue
            }

            // Loại trừ phiếu không hợp lệ, hỗ trợ từ xa, chuyên viên phòng ban, hoặc hủy mà chưa có di chuyển thực tế (đồng bộ Web & Android)
            let isInvalidTicket = DatabaseHelper.getBool(fields["isInvalid"] as? [String: Any], defaultValue: false)
            let invalidReason = DatabaseHelper.getString(fields["invalidReason"] as? [String: Any])
            if isInvalidTicket || !invalidReason.isEmpty { continue }

            let handlingMethod = DatabaseHelper.getString(fields["handlingMethod"] as? [String: Any]).uppercased()
            let assignedRole = DatabaseHelper.getString(fields["assignedRole"] as? [String: Any]).uppercased()
            let scopeVal = DatabaseHelper.getString(fields["scope"] as? [String: Any]).uppercased()
            let ticketStatus = DatabaseHelper.getString(fields["status"] as? [String: Any]).uppercased()
            if assignedRole == "SPECIALIST" || scopeVal == "DEPARTMENT" { continue }

            let ticketDate = df.string(from: Date(timeIntervalSince1970: Double(createdAt) / 1000.0))

            let trMap = DatabaseHelper.getMap(fields["tracking"] as? [String: Any])

            let rawDistKm = DatabaseHelper.getDouble(trMap["distanceKm"] as? [String: Any])
            let traveledKm = DatabaseHelper.getDouble(trMap["traveledDistanceKm"] as? [String: Any])
            let trackingStatus = DatabaseHelper.getString(trMap["status"] as? [String: Any])
            let trackingUpdatedAt = DatabaseHelper.getInt64(trMap["lastUpdatedAt"] as? [String: Any])
            let destName = DatabaseHelper.getString(trMap["destName"] as? [String: Any])
            let destAddress = DatabaseHelper.getString(trMap["destAddress"] as? [String: Any])
            let trackingTechEmail = DatabaseHelper.getString(trMap["technicianEmail"] as? [String: Any])
            let trackingTechName = DatabaseHelper.getString(trMap["technicianName"] as? [String: Any])

            let flatTrackingStatus = DatabaseHelper.getString(fields["tracking.status"] as? [String: Any])
            let effectiveTrackingStatus = !trackingStatus.isEmpty ? trackingStatus : flatTrackingStatus

            let hasRealTrip = rawDistKm > 0.0 || traveledKm > 0.0 ||
                (!effectiveTrackingStatus.isEmpty && !effectiveTrackingStatus.uppercased().contains("IDLE") && !effectiveTrackingStatus.uppercased().contains("NONE"))
            let isSwitchedToRemote = handlingMethod == "REMOTE"
            if isSwitchedToRemote && !hasRealTrip { continue }
            if (ticketStatus == "CANCELED" || ticketStatus == "CANCELLED" || ticketStatus == "REJECTED" || ticketStatus == "TU_CHOI") && !hasRealTrip {
                continue
            }
            if !hasRealTrip && handlingMethod != "ONSITE" {
                continue
            }

            let flatTechEmail = DatabaseHelper.getString(fields["tracking.technicianEmail"] as? [String: Any])
            let flatTechName = DatabaseHelper.getString(fields["tracking.technicianName"] as? [String: Any])
            let effectiveTrTechEmail = !trackingTechEmail.isEmpty ? trackingTechEmail : flatTechEmail
            let effectiveTrTechName = !trackingTechName.isEmpty ? trackingTechName : flatTechName

            let assignedToEmail = DatabaseHelper.getString(fields["assignedToEmail"] as? [String: Any])
            let assignedTo = DatabaseHelper.getString(fields["assignedTo"] as? [String: Any])
            let assignedToName = DatabaseHelper.getString(fields["assignedToName"] as? [String: Any])
            let assignedAt = DatabaseHelper.getInt64(fields["assignedAt"] as? [String: Any])
            let assignedDept = DatabaseHelper.getString(fields["assignedDepartmentId"] as? [String: Any])
            let assignedDeptName = DatabaseHelper.getString(fields["assignedDepartmentName"] as? [String: Any])
            let donVi = DatabaseHelper.getString(fields["donVi"] as? [String: Any])
            let subject = DatabaseHelper.getString(fields["subject"] as? [String: Any])
            let resolvedReason = DatabaseHelper.getString(fields["resolvedReason"] as? [String: Any])
            let resolutionNote = DatabaseHelper.getString(fields["resolutionNote"] as? [String: Any])

            let techEmail = !effectiveTrTechEmail.isEmpty ? effectiveTrTechEmail : (!assignedToEmail.isEmpty ? assignedToEmail : assignedTo)
            let techName = !effectiveTrTechName.isEmpty ? effectiveTrTechName : (!assignedToName.isEmpty ? assignedToName : techEmail)
            guard !techEmail.isEmpty else { continue }

            let isCancelled = isSwitchedToRemote ||
                              effectiveTrackingStatus.localizedCaseInsensitiveContains("CANCEL") ||
                              resolvedReason.localizedCaseInsensitiveContains("SELF_RESOLVED") ||
                              resolvedReason.localizedCaseInsensitiveContains("CANCEL")

            var effectiveDistKm = traveledKm > 0.0 ? traveledKm : rawDistKm
            var noteStr = ""
            var autoStatus = "PENDING"
            var autoReason = ""
            var customTripAllowance: Double? = nil

            let tripTs = trackingUpdatedAt > 0 ? trackingUpdatedAt : (assignedAt > 0 ? assignedAt : createdAt)
            let effRate = cfg.resolveRateForTimestamp(tripTs)
            let effPKm = effRate.pricePerKm
            let effTAllow = effRate.tripBaseAllowance

            if isCancelled {
                let cancelPrefix = isSwitchedToRemote ? "Đổi xử lý từ xa" : "Hủy"
                let thresholdPct = min(max(effRate.cancellationThresholdPercent, 10), 90)
                let thresholdRatio = Double(thresholdPct) / 100.0
                if rawDistKm > 0.0 {
                    let progressRatio = traveledKm / rawDistKm
                    if progressRatio < thresholdRatio {
                        switch effRate.underThresholdPolicy.uppercased() {
                        case "FULL_TRIP":
                            effectiveDistKm = rawDistKm
                            customTripAllowance = 0.0
                            noteStr = "⚠️ \(cancelPrefix) dưới \(thresholdPct)% đoạn đường (\(String(format: "%.1f", traveledKm))/\(String(format: "%.1f", rawDistKm))km - \(Int(progressRatio * 100))%) ➔ Tính 100% tiền xăng (không phụ cấp ca)"
                        case "ACTUAL_KM":
                            effectiveDistKm = traveledKm * 2.0
                            customTripAllowance = 0.0
                            noteStr = "⚠️ \(cancelPrefix) dưới \(thresholdPct)% đoạn đường (\(String(format: "%.1f", traveledKm))/\(String(format: "%.1f", rawDistKm))km) ➔ Tính xăng Km thực tế × 2 (\(String(format: "%.1f", effectiveDistKm))km, không phụ cấp ca)"
                        case "FLAT_FEE":
                            effectiveDistKm = 0.0
                            customTripAllowance = effRate.underThresholdFlatFee
                            noteStr = "⚠️ \(cancelPrefix) dưới \(thresholdPct)% đoạn đường ➔ Phụ cấp hủy cố định \(Int(effRate.underThresholdFlatFee))đ"
                        default:
                            effectiveDistKm = rawDistKm * 0.5
                            customTripAllowance = 0.0
                            noteStr = "⚠️ \(cancelPrefix) dưới \(thresholdPct)% đoạn đường (\(String(format: "%.1f", traveledKm))/\(String(format: "%.1f", rawDistKm))km - \(Int(progressRatio * 100))%) ➔ Tính 1/2 tiền xăng (không phụ cấp ca)"
                        }
                        autoStatus = "PENDING"
                    } else {
                        effectiveDistKm = rawDistKm
                        customTripAllowance = isSwitchedToRemote ? 0.0 : effTAllow
                        if isSwitchedToRemote {
                            noteStr = "⚠️ Đổi xử lý từ xa khi đã đi >= \(thresholdPct)% đoạn đường (\(String(format: "%.1f", traveledKm))/\(String(format: "%.1f", rawDistKm))km - \(Int(progressRatio * 100))%) ➔ Tính 100% tiền xăng (không phụ cấp ca)"
                        } else {
                            noteStr = "⚠️ Hủy khi đã đi >= \(thresholdPct)% đoạn đường (\(String(format: "%.1f", traveledKm))/\(String(format: "%.1f", rawDistKm))km - \(Int(progressRatio * 100))%) ➔ Quyết toán trọn gói 100%"
                        }
                        autoStatus = "PENDING"
                    }
                } else {
                    if traveledKm >= 0.5 {
                        let cancelReasonStr = !resolutionNote.isEmpty ? " (\(resolutionNote))" : ""
                        effectiveDistKm = traveledKm
                        customTripAllowance = 0.0
                        noteStr = "⚠️ \(cancelPrefix) giữa đường - Đã đi \(String(format: "%.1f", traveledKm)) km\(cancelReasonStr) (chỉ tính tiền xăng, không phụ cấp ca)"
                        autoStatus = "PENDING"
                    } else {
                        effectiveDistKm = 0.0
                        customTripAllowance = 0.0
                        noteStr = isSwitchedToRemote ? "⛔ Đổi xử lý từ xa (< 500m)" : "⛔ Hủy tại chỗ (< 500m)"
                        autoStatus = "REJECTED"
                        autoReason = isSwitchedToRemote ? "Đổi sang xử lý từ xa / chưa di chuyển" : "Hủy ca tại chỗ / chưa di chuyển"
                    }
                }
            }

            let kmAmount = (effectiveDistKm * effPKm).rounded()
            var isOvertime = false
            if tripTs > 0 {
                let dateObj = Date(timeIntervalSince1970: Double(tripTs) / 1000.0)
                var cal = Calendar(identifier: .gregorian)
                cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
                let h = cal.component(.hour, from: dateObj)
                let m = cal.component(.minute, from: dateObj)
                let dow = cal.component(.weekday, from: dateObj) // 1=Sun, 7=Sat
                let isWknd = (dow == 1 || dow == 7)
                let isAfterHrs = (h > checkOutHour || (h == checkOutHour && m >= checkOutMinute)) ||
                                 (h < checkInHour || (h == checkInHour && m < checkInMinute))
                isOvertime = isWknd || isAfterHrs
            }

            let trkUpper = effectiveTrackingStatus.uppercased()
            let isArrivedOnsite = (trkUpper == "ARRIVED" || trkUpper == "COMPLETED")
            let rawBaseAllowance = customTripAllowance ?? ((handlingMethod == "ONSITE" && !isCancelled && (effectiveDistKm > 0.5 || isArrivedOnsite)) ? effTAllow : 0.0)
            let mult = (isOvertime && effRate.overtimeMultiplier > 1.0) ? effRate.overtimeMultiplier : 1.0
            let tripAllowance = (rawBaseAllowance * mult).rounded()
            let total = kmAmount + tripAllowance

            let expId = "exp_\(ticketId)"
            let status = savedExpenseStatusMap[expId] ?? savedExpenseStatusMap[ticketId] ?? autoStatus
            let reason = (savedRejectReasonMap[expId] ?? savedRejectReasonMap[ticketId] ?? "").isEmpty ? autoReason : (savedRejectReasonMap[expId] ?? savedRejectReasonMap[ticketId] ?? "")

            let targetToDonVi = !donVi.isEmpty ? donVi : (!destName.isEmpty ? destName : (!destAddress.isEmpty ? destAddress : "Hiện trường"))

            let rec = TravelExpenseRecord(
                id: expId,
                ticketId: ticketId,
                ticketSubject: subject.isEmpty ? "Xử lý sự cố" : subject,
                technicianEmail: techEmail,
                technicianName: techName,
                departmentId: !assignedDeptName.isEmpty ? assignedDeptName : assignedDept,
                fromDonVi: "Trụ sở / Phòng Kỹ thuật",
                toDonVi: targetToDonVi,
                date: ticketDate,
                timestamp: createdAt,
                distanceKm: effectiveDistKm,
                kmExpenseAmount: kmAmount,
                tripAllowanceAmount: tripAllowance,
                totalAmount: total,
                status: status,
                approvedBy: "",
                approvedAt: 0,
                note: noteStr,
                rejectReason: reason
            )
            fetchedExpenses.append(rec)
        }

        fetchedExpenses.sort { $0.timestamp > $1.timestamp }
        return fetchedExpenses
    }

    // MARK: - FETCH TRAVEL EXPENSE CONFIG ASYNC HELPER
    @discardableResult
    public func fetchTravelExpenseConfigAsync() async -> TravelExpenseConfig {
        let cleanComp = cleanCompanyId
        guard !cleanComp.isEmpty else { return TravelExpenseConfig() }

        let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/system_config/travel_expense_config"
        guard let url = URL(string: urlStr) else { return TravelExpenseConfig() }

        var request = URLRequest(url: url)
        if !idToken.isEmpty { request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
        var responseData: Data? = nil
        if let (data, response) = await DatabaseHelper.executeSafeRequest(request),
           let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 {
            responseData = data
        }

        if let data = responseData,
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let fields = json["fields"] as? [String: Any] {

            var cfg = TravelExpenseConfig()
            cfg.standardCheckInTime = DatabaseHelper.getString(fields["standardCheckInTime"] as? [String: Any])
            if cfg.standardCheckInTime.isEmpty { cfg.standardCheckInTime = "08:00" }
            cfg.standardCheckOutTime = DatabaseHelper.getString(fields["standardCheckOutTime"] as? [String: Any])
            if cfg.standardCheckOutTime.isEmpty { cfg.standardCheckOutTime = "17:00" }
            cfg.deductHcLunchBreak = (fields["deductHcLunchBreak"] as? [String: Any])?["booleanValue"] as? Bool ?? true
            let hcLS = DatabaseHelper.getString(fields["hcLunchStart"] as? [String: Any])
            cfg.hcLunchStart = hcLS.isEmpty ? "12:00" : hcLS
            let hcLE = DatabaseHelper.getString(fields["hcLunchEnd"] as? [String: Any])
            cfg.hcLunchEnd = hcLE.isEmpty ? "13:00" : hcLE
            cfg.shift1CheckInTime = DatabaseHelper.getString(fields["shift1CheckInTime"] as? [String: Any])
            if cfg.shift1CheckInTime.isEmpty { cfg.shift1CheckInTime = "07:00" }
            cfg.shift1CheckOutTime = DatabaseHelper.getString(fields["shift1CheckOutTime"] as? [String: Any])
            if cfg.shift1CheckOutTime.isEmpty { cfg.shift1CheckOutTime = "15:00" }
            cfg.shift2CheckInTime = DatabaseHelper.getString(fields["shift2CheckInTime"] as? [String: Any])
            if cfg.shift2CheckInTime.isEmpty { cfg.shift2CheckInTime = "14:00" }
            cfg.shift2CheckOutTime = DatabaseHelper.getString(fields["shift2CheckOutTime"] as? [String: Any])
            if cfg.shift2CheckOutTime.isEmpty { cfg.shift2CheckOutTime = "22:00" }
            cfg.nightCheckInTime = DatabaseHelper.getString(fields["nightCheckInTime"] as? [String: Any])
            if cfg.nightCheckInTime.isEmpty { cfg.nightCheckInTime = "22:00" }
            cfg.nightCheckOutTime = DatabaseHelper.getString(fields["nightCheckOutTime"] as? [String: Any])
            if cfg.nightCheckOutTime.isEmpty { cfg.nightCheckOutTime = "06:00" }
            cfg.enableNightShiftTab = (fields["enableNightShiftTab"] as? [String: Any])?["booleanValue"] as? Bool ?? false

            let lateM = DatabaseHelper.getInt(fields["maxCheckInLateMinutes"] as? [String: Any])
            cfg.maxCheckInLateMinutes = fields["maxCheckInLateMinutes"] != nil ? max(0, lateM) : 15
            let radius = DatabaseHelper.getDouble(fields["geofenceRadiusMeters"] as? [String: Any])
            cfg.geofenceRadiusMeters = radius > 0 ? radius : 250.0
            cfg.strictGeofenceBlocking = self.travelConfig.strictGeofenceBlocking
            cfg.autoCaptureGpsOnOpen = self.travelConfig.autoCaptureGpsOnOpen

            cfg.targetLatitude = DatabaseHelper.getDouble(fields["targetLatitude"] as? [String: Any])
            cfg.targetLongitude = DatabaseHelper.getDouble(fields["targetLongitude"] as? [String: Any])
            cfg.targetAddress = DatabaseHelper.getString(fields["targetAddress"] as? [String: Any])
            cfg.checkInLocationsJson = DatabaseHelper.getString(fields["checkInLocationsJson"] as? [String: Any])
            let exCl = DatabaseHelper.getString(fields["geofenceExemptClustersJson"] as? [String: Any])
            cfg.geofenceExemptClustersJson = exCl.isEmpty ? "[]" : exCl
            let exEm = DatabaseHelper.getString(fields["geofenceExemptEmailsJson"] as? [String: Any])
            cfg.geofenceExemptEmailsJson = exEm.isEmpty ? "[]" : exEm

            let pKm = DatabaseHelper.getDouble(fields["pricePerKm"] as? [String: Any])
            cfg.pricePerKm = pKm > 0 ? pKm : 5000.0
            let tAllow = DatabaseHelper.getDouble(fields["tripBaseAllowance"] as? [String: Any])
            cfg.tripBaseAllowance = tAllow > 0 ? tAllow : 50000.0
            cfg.overtimeMultiplier = DatabaseHelper.getDouble(fields["overtimeMultiplier"] as? [String: Any])

            let arrR = DatabaseHelper.getDouble(fields["arrivalRadiusMeters"] as? [String: Any])
            cfg.arrivalRadiusMeters = arrR > 0 ? arrR : 150.0

            let canTh = DatabaseHelper.getInt(fields["cancellationThresholdPercent"] as? [String: Any])
            cfg.cancellationThresholdPercent = canTh > 0 ? canTh : 50
            let underPol = DatabaseHelper.getString(fields["underThresholdPolicy"] as? [String: Any])
            cfg.underThresholdPolicy = !underPol.isEmpty ? underPol : "HALF_TRIP"
            let flatFee = DatabaseHelper.getDouble(fields["underThresholdFlatFee"] as? [String: Any])
            cfg.underThresholdFlatFee = flatFee > 0 ? flatFee : 30000.0
            let abovePol = DatabaseHelper.getString(fields["aboveThresholdPolicy"] as? [String: Any])
            cfg.aboveThresholdPolicy = !abovePol.isEmpty ? abovePol : "FULL_TRIP"
            cfg.rateHistoryJson = DatabaseHelper.getString(fields["rateHistoryJson"] as? [String: Any])
            cfg.applyRateToWholeMonth = (fields["applyRateToWholeMonth"] as? [String: Any])?["booleanValue"] as? Bool ?? false
            cfg.retroactiveMonth = DatabaseHelper.getString(fields["retroactiveMonth"] as? [String: Any])
            cfg.preRetroactiveRateHistoryJson = DatabaseHelper.getString(fields["preRetroactiveRateHistoryJson"] as? [String: Any])
            cfg.preRetroactiveRatesJson = DatabaseHelper.getString(fields["preRetroactiveRatesJson"] as? [String: Any])

            await MainActor.run {
                self.travelConfig = cfg
                self.cfgStandardCheckIn = cfg.standardCheckInTime
                self.cfgStandardCheckOut = cfg.standardCheckOutTime
                self.cfgDeductHcLunchBreak = cfg.deductHcLunchBreak
                self.cfgHcLunchStart = cfg.hcLunchStart
                self.cfgHcLunchEnd = cfg.hcLunchEnd
                self.cfgShift1CheckIn = cfg.shift1CheckInTime
                self.cfgShift1CheckOut = cfg.shift1CheckOutTime
                self.cfgShift2CheckIn = cfg.shift2CheckInTime
                self.cfgShift2CheckOut = cfg.shift2CheckOutTime
                self.cfgNightCheckIn = cfg.nightCheckInTime
                self.cfgNightCheckOut = cfg.nightCheckOutTime
                self.cfgMaxLateMinutes = "\(cfg.maxCheckInLateMinutes)"
                self.cfgGeofenceRadius = "\(Int(cfg.geofenceRadiusMeters))"
                self.cfgTargetAddress = cfg.targetAddress
                self.cfgTargetLatitude = cfg.targetLatitude != 0 ? String(format: "%.6f", cfg.targetLatitude) : ""
                self.cfgTargetLongitude = cfg.targetLongitude != 0 ? String(format: "%.6f", cfg.targetLongitude) : ""
                self.cfgArrivalRadius = "\(Int(cfg.arrivalRadiusMeters))"
                self.cfgPricePerKm = "\(Int(cfg.pricePerKm))"
                self.cfgTripBaseAllowance = "\(Int(cfg.tripBaseAllowance))"
                self.cfgOvertimeMultiplier = cfg.overtimeMultiplier > 0 ? "\(cfg.overtimeMultiplier)" : "0"
            }
            return cfg
        }
        return self.travelConfig
    }

    // MARK: - SAVE TRAVEL EXPENSE CONFIG (ĐỒNG BỘ ANDROID AttendanceReportScreen.kt lines 1438-1600)
    public func saveTravelExpenseConfig() {
        let cleanComp = cleanCompanyId
        guard !cleanComp.isEmpty else { return }

        Task {
            await MainActor.run { self.isSavingReportConfig = true }

            let maskFields = [
                "standardCheckInTime", "standardCheckOutTime",
                "deductHcLunchBreak", "hcLunchStart", "hcLunchEnd",
                "shift1CheckInTime", "shift1CheckOutTime",
                "shift2CheckInTime", "shift2CheckOutTime",
                "nightCheckInTime", "nightCheckOutTime",
                "enableNightShiftTab",
                "maxCheckInLateMinutes", "geofenceRadiusMeters",
                "targetAddress", "checkInLocationsJson",
                "geofenceExemptClustersJson", "geofenceExemptEmailsJson",
                "targetLatitude", "targetLongitude",
                "arrivalRadiusMeters", "pricePerKm",
                "tripBaseAllowance", "overtimeMultiplier"
            ].map { "updateMask.fieldPaths=\($0)" }.joined(separator: "&")
            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/system_config/travel_expense_config?\(maskFields)"
            guard let url = URL(string: urlStr) else {
                await MainActor.run { self.isSavingReportConfig = false }
                return
            }

            var request = URLRequest(url: url)
            request.httpMethod = "PATCH"
            if !idToken.isEmpty {
                request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            }
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")

            let pKm = Double(cfgPricePerKm) ?? 5000.0
            let tAllow = Double(cfgTripBaseAllowance) ?? 50000.0
            let oMulti = Double(cfgOvertimeMultiplier) ?? 0.0
            let maxLate = Int(cfgMaxLateMinutes) ?? 15
            let geofenceR = Double(cfgGeofenceRadius) ?? 250.0
            let lat = Double(cfgTargetLatitude) ?? 0.0
            let lng = Double(cfgTargetLongitude) ?? 0.0
            let arrRadius = Double(cfgArrivalRadius) ?? 150.0

            let fields: [String: Any] = [
                "standardCheckInTime": ["stringValue": cfgStandardCheckIn],
                "standardCheckOutTime": ["stringValue": cfgStandardCheckOut],
                "deductHcLunchBreak": ["booleanValue": cfgDeductHcLunchBreak],
                "hcLunchStart": ["stringValue": cfgHcLunchStart.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "12:00" : cfgHcLunchStart.trimmingCharacters(in: .whitespacesAndNewlines)],
                "hcLunchEnd": ["stringValue": cfgHcLunchEnd.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "13:00" : cfgHcLunchEnd.trimmingCharacters(in: .whitespacesAndNewlines)],
                "shift1CheckInTime": ["stringValue": cfgShift1CheckIn],
                "shift1CheckOutTime": ["stringValue": cfgShift1CheckOut],
                "shift2CheckInTime": ["stringValue": cfgShift2CheckIn],
                "shift2CheckOutTime": ["stringValue": cfgShift2CheckOut],
                "nightCheckInTime": ["stringValue": cfgNightCheckIn],
                "nightCheckOutTime": ["stringValue": cfgNightCheckOut],
                "enableNightShiftTab": ["booleanValue": self.travelConfig.enableNightShiftTab],
                "maxCheckInLateMinutes": ["integerValue": String(maxLate)],
                "geofenceRadiusMeters": ["doubleValue": geofenceR],
                "targetAddress": ["stringValue": cfgTargetAddress],
                "checkInLocationsJson": ["stringValue": self.travelConfig.checkInLocationsJson],
                "geofenceExemptClustersJson": ["stringValue": self.travelConfig.geofenceExemptClustersJson.isEmpty ? "[]" : self.travelConfig.geofenceExemptClustersJson],
                "geofenceExemptEmailsJson": ["stringValue": self.travelConfig.geofenceExemptEmailsJson.isEmpty ? "[]" : self.travelConfig.geofenceExemptEmailsJson],
                "targetLatitude": ["doubleValue": lat],
                "targetLongitude": ["doubleValue": lng],
                "arrivalRadiusMeters": ["doubleValue": arrRadius],
                "pricePerKm": ["doubleValue": pKm],
                "tripBaseAllowance": ["doubleValue": tAllow],
                "overtimeMultiplier": ["doubleValue": oMulti]
            ]
            let body = ["fields": fields]
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)

            if let (_, resp) = await DatabaseHelper.executeSafeRequest(request),
               let http = resp as? HTTPURLResponse, (http.statusCode == 200 || http.statusCode == 204) {
                await MainActor.run {
                    self.travelConfig.pricePerKm = pKm
                    self.travelConfig.tripBaseAllowance = tAllow
                    self.travelConfig.overtimeMultiplier = oMulti
                    self.travelConfig.standardCheckInTime = cfgStandardCheckIn
                    self.travelConfig.standardCheckOutTime = cfgStandardCheckOut
                    self.travelConfig.deductHcLunchBreak = cfgDeductHcLunchBreak
                    self.travelConfig.hcLunchStart = cfgHcLunchStart.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "12:00" : cfgHcLunchStart.trimmingCharacters(in: .whitespacesAndNewlines)
                    self.travelConfig.hcLunchEnd = cfgHcLunchEnd.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "13:00" : cfgHcLunchEnd.trimmingCharacters(in: .whitespacesAndNewlines)
                    self.travelConfig.shift1CheckInTime = cfgShift1CheckIn
                    self.travelConfig.shift1CheckOutTime = cfgShift1CheckOut
                    self.travelConfig.shift2CheckInTime = cfgShift2CheckIn
                    self.travelConfig.shift2CheckOutTime = cfgShift2CheckOut
                    self.travelConfig.nightCheckInTime = cfgNightCheckIn
                    self.travelConfig.nightCheckOutTime = cfgNightCheckOut
                    self.travelConfig.maxCheckInLateMinutes = maxLate
                    self.travelConfig.geofenceRadiusMeters = geofenceR
                    self.travelConfig.targetAddress = cfgTargetAddress
                    self.travelConfig.targetLatitude = lat
                    self.travelConfig.targetLongitude = lng
                    self.travelConfig.arrivalRadiusMeters = arrRadius
                    self.isSavingReportConfig = false
                    self.successMessage = "Đã lưu cấu hình định mức & khung giờ thành công!"
                    self.fetchMonthlyReport(monthStr: self.selectedReportMonth)
                }
            } else {
                await MainActor.run {
                    self.isSavingReportConfig = false
                    self.errorMessage = "Lỗi lưu cấu hình định mức!"
                }
            }
        }
    }

    // MARK: - UPDATE TRIP EXPENSE STATUS (ĐỒNG BỘ ANDROID AttendanceReportScreen.kt lines 266-276)
    public func updateTripStatus(tripId: String, status: String, rejectReason: String = "") {
        let cleanComp = cleanCompanyId
        guard !cleanComp.isEmpty, !tripId.isEmpty else { return }

        Task {
            let isApproveOrPaid = status.uppercased() == "APPROVED" || status.uppercased() == "PAID"
            let finalReason = isApproveOrPaid ? "" : rejectReason
            let mask = "updateMask.fieldPaths=status&updateMask.fieldPaths=approvedBy&updateMask.fieldPaths=approvedAt&updateMask.fieldPaths=rejectReason"
            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/travel_expenses/\(tripId)?\(mask)"
            guard let url = URL(string: urlStr) else { return }

            var request = URLRequest(url: url)
            request.httpMethod = "PATCH"
            if !idToken.isEmpty { request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")

            let fields: [String: Any] = [
                "status": ["stringValue": status],
                "approvedBy": ["stringValue": user.email],
                "approvedAt": ["integerValue": String(Int64(Date().timeIntervalSince1970 * 1000))],
                "rejectReason": ["stringValue": finalReason]
            ]
            let body = ["fields": fields]
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)

            if let (_, resp) = await DatabaseHelper.executeSafeRequest(request),
               let http = resp as? HTTPURLResponse, (http.statusCode == 200 || http.statusCode == 204) {
                await MainActor.run {
                    self.fetchMonthlyReport(monthStr: self.selectedReportMonth)
                    self.successMessage = "Đã cập nhật chuyến đi thành công!"
                }
            }
        }
    }

    // MARK: - BATCH UPDATE TRIP EXPENSE STATUS (ĐỒNG BỘ ANDROID AttendanceReportScreen.kt lines 278-288)
    public func updateBatchTripStatus(tripIds: [String], status: String) {
        let cleanComp = cleanCompanyId
        guard !cleanComp.isEmpty, !tripIds.isEmpty else { return }

        Task {
            for tripId in tripIds {
                let mask = "updateMask.fieldPaths=status&updateMask.fieldPaths=approvedBy&updateMask.fieldPaths=approvedAt"
                let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/travel_expenses/\(tripId)?\(mask)"
                guard let url = URL(string: urlStr) else { continue }

                var request = URLRequest(url: url)
                request.httpMethod = "PATCH"
                if !idToken.isEmpty { request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")

                let fields: [String: Any] = [
                    "status": ["stringValue": status],
                    "approvedBy": ["stringValue": user.email],
                    "approvedAt": ["integerValue": String(Int64(Date().timeIntervalSince1970 * 1000))]
                ]
                let body = ["fields": fields]
                request.httpBody = try? JSONSerialization.data(withJSONObject: body)
                _ = await DatabaseHelper.executeSafeRequest(request)
            }
            await MainActor.run {
                self.fetchMonthlyReport(monthStr: self.selectedReportMonth)
                self.successMessage = "Đã xử lý đồng loạt \(tripIds.count) chuyến đi thành công!"
            }
        }
    }

    // MARK: - CAPTURE CURRENT LOCATION AS ANCHOR GPS
    public func captureCurrentLocationAsAnchor() {
        isGettingCurrentLocation = true
        locationManager.requestLocation()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self = self else { return }
            if let loc = self.locationManager.location {
                self.cfgTargetLatitude = String(format: "%.6f", loc.coordinate.latitude)
                self.cfgTargetLongitude = String(format: "%.6f", loc.coordinate.longitude)
                Self.fetchServerAddress(latitude: loc.coordinate.latitude, longitude: loc.coordinate.longitude) { [weak self] serverAddr in
                    if let serverAddr = serverAddr, !serverAddr.isEmpty {
                        Task { @MainActor in
                            self?.cfgTargetAddress = serverAddr
                            self?.isGettingCurrentLocation = false
                        }
                        return
                    }
                    let geocoder = CLGeocoder()
                    geocoder.reverseGeocodeLocation(loc) { [weak self] placemarks, _ in
                        guard let self = self else { return }
                        if let pm = placemarks?.first {
                            self.cfgTargetAddress = Self.formatPlacemarkAddress(pm)
                        }
                        Self.fetchNominatimAddress(latitude: loc.coordinate.latitude, longitude: loc.coordinate.longitude) { [weak self] osmAddress in
                            if let osmAddress = osmAddress, !osmAddress.isEmpty {
                                Task { @MainActor in
                                    self?.cfgTargetAddress = osmAddress
                                }
                            }
                        }
                        self.isGettingCurrentLocation = false
                    }
                }
            } else {
                self.isGettingCurrentLocation = false
            }
        }
    }
}

// MARK: - GLOBAL APP-LEVEL BACKGROUND ONSITE GPS TRACKER (CHẠY NGẦM TOÀN APP iOS)
// Giữ CLLocationManager sống xuyên suốt mọi tab, khi mở Google/Apple Maps dẫn đường hoặc khóa màn hình bỏ túi,
// để hệ thống luôn tự động nhận diện rời điểm Onsite (> 400m) và ghi đủ vệt GPS chiều đi + chiều về Hub.
public final class OnsiteBackgroundTracker: NSObject, ObservableObject, CLLocationManagerDelegate {
    public static let shared = OnsiteBackgroundTracker()

    @Published public var activeTrip: AttendanceViewModel.ScheduledOnsiteTrip? = nil
    public var onTripUpdated: ((AttendanceViewModel.ScheduledOnsiteTrip) -> Void)? = nil

    private let manager = CLLocationManager()
    private var companyId: String = "SGCOOP"
    private var idToken: String = ""
    private var isTracking: Bool = false
    private var lastPingAt: Date = .distantPast
    private var lastPingCoord: CLLocationCoordinate2D? = nil
    private var lastServerSyncAt: Date = .distantPast
    private var isSendingPing: Bool = false

    private override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 10
        manager.activityType = .automotiveNavigation
    }

    private func isActiveStatus(_ status: String?) -> Bool {
        return status == "EN_ROUTE_TO_ONSITE" || status == "ARRIVED_ONSITE" || status == "RETURNING_TO_HUB"
    }

    private var hasRequestedAlwaysAuth: Bool = false

    public func startOrUpdate(companyId: String, idToken: String, trip: AttendanceViewModel.ScheduledOnsiteTrip?) {
        DispatchQueue.main.async {
            if !companyId.isEmpty { self.companyId = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
            if !idToken.isEmpty { self.idToken = idToken }
            if self.activeTrip?.id != trip?.id || self.activeTrip?.tripStatus != trip?.tripStatus {
                self.activeTrip = trip
            }

            guard let t = trip, self.isActiveStatus(t.tripStatus) else {
                self.stopInternal()
                return
            }

            let isAtStore = (t.tripStatus == "ARRIVED_ONSITE")
            let desiredAcc = isAtStore ? kCLLocationAccuracyNearestTenMeters : kCLLocationAccuracyBest
            let desiredFilter: CLLocationDistance = isAtStore ? 25 : 10
            if self.manager.desiredAccuracy != desiredAcc { self.manager.desiredAccuracy = desiredAcc }
            if self.manager.distanceFilter != desiredFilter { self.manager.distanceFilter = desiredFilter }

            if !self.hasRequestedAlwaysAuth {
                let authStatus: CLAuthorizationStatus
                if #available(iOS 14.0, *) {
                    authStatus = self.manager.authorizationStatus
                } else {
                    authStatus = CLLocationManager.authorizationStatus()
                }
                if authStatus == .notDetermined || authStatus == .authorizedWhenInUse {
                    self.hasRequestedAlwaysAuth = true
                    self.manager.requestAlwaysAuthorization()
                }
            }

            if !self.isTracking {
                if let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String],
                   modes.contains("location") {
                    self.manager.allowsBackgroundLocationUpdates = true
                    self.manager.pausesLocationUpdatesAutomatically = false
                    if #available(iOS 11.0, *) {
                        self.manager.showsBackgroundLocationIndicator = true
                    }
                }
                self.isTracking = true
                self.manager.startUpdatingLocation()
                self.manager.startMonitoringSignificantLocationChanges()
            }
        }
    }

    public func syncWithServer(companyId: String, idToken: String, force: Bool = false) {
        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleanComp.isEmpty, !idToken.isEmpty else {
            stop()
            return
        }
        let now = Date()
        if !force && now.timeIntervalSince(lastServerSyncAt) < 45 { return }
        lastServerSyncAt = now
        self.companyId = cleanComp
        self.idToken = idToken

        guard let url = URL(string: "\(ServerConfig.serverBaseUrl)/api/companies/\(cleanComp)/overtime/my-today") else { return }
        var req = URLRequest(url: url)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")

        URLSession.shared.dataTask(with: req) { [weak self] data, resp, _ in
            guard let self = self,
                  let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            let parsed = Self.parseTripDict(json["activeOnsiteTrip"] as? [String: Any])
            self.startOrUpdate(companyId: cleanComp, idToken: idToken, trip: parsed)
        }.resume()
    }

    public func stop() {
        DispatchQueue.main.async {
            self.activeTrip = nil
            self.idToken = ""
            self.stopInternal()
        }
    }

    private func stopInternal() {
        isTracking = false
        manager.allowsBackgroundLocationUpdates = false
        if #available(iOS 11.0, *) {
            manager.showsBackgroundLocationIndicator = false
        }
        manager.stopUpdatingLocation()
        manager.stopMonitoringSignificantLocationChanges()
    }

    public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard isTracking, let trip = activeTrip, isActiveStatus(trip.tripStatus) else { return }
        guard let loc = locations.last else { return }
        if #available(iOS 15.0, *), let src = loc.sourceInformation,
           (src.isSimulatedBySoftware || src.isProducedByAccessory) { return }
        guard loc.horizontalAccuracy >= 0, loc.horizontalAccuracy <= 150,
              loc.coordinate.latitude != 0, loc.coordinate.longitude != 0 else { return }

        let now = Date()
        let elapsed = now.timeIntervalSince(lastPingAt)
        let movedM: Double = {
            guard let prev = lastPingCoord else { return 999 }
            return CLLocation(latitude: prev.latitude, longitude: prev.longitude).distance(from: loc)
        }()
        let minGap: TimeInterval = (trip.tripStatus == "ARRIVED_ONSITE") ? 20 : 10
        let urgentDepart = (trip.tripStatus == "ARRIVED_ONSITE" && movedM >= 120 && elapsed >= 6)
        guard (elapsed >= minGap || urgentDepart), !isSendingPing else { return }

        sendBackgroundPing(loc: loc)
    }

    private func sendBackgroundPing(loc: CLLocation) {
        guard !companyId.isEmpty, !idToken.isEmpty else {
            stop()
            return
        }
        guard let url = URL(string: "\(ServerConfig.serverBaseUrl)/api/companies/\(companyId)/attendance/onsite-trip/ping") else { return }
        isSendingPing = true
        lastPingAt = Date()
        lastPingCoord = loc.coordinate

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "lat": loc.coordinate.latitude,
            "lng": loc.coordinate.longitude,
            "accuracy": max(5.0, min(150.0, loc.horizontalAccuracy)),
            "platform": "IOS"
        ])

        URLSession.shared.dataTask(with: req) { [weak self] data, resp, _ in
            guard let self = self else { return }
            defer { DispatchQueue.main.async { self.isSendingPing = false } }
            guard let http = resp as? HTTPURLResponse else { return }
            if http.statusCode == 401 || http.statusCode == 403 {
                self.stop()
                return
            }
            guard (200...299).contains(http.statusCode),
                  let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let updated = Self.parseTripDict(json["trip"] as? [String: Any]) else { return }
            DispatchQueue.main.async {
                self.startOrUpdate(companyId: self.companyId, idToken: self.idToken, trip: updated)
                self.onTripUpdated?(updated)
            }
        }.resume()
    }

    private static func parseTripDict(_ obj: [String: Any]?) -> AttendanceViewModel.ScheduledOnsiteTrip? {
        guard let obj = obj else { return nil }
        let st = (obj["tripStatus"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !st.isEmpty else { return nil }
        func dbl(_ k: String) -> Double {
            if let v = obj[k] as? Double { return v }
            if let v = obj[k] as? Int { return Double(v) }
            if let v = obj[k] as? String { return Double(v) ?? 0 }
            return 0
        }
        return AttendanceViewModel.ScheduledOnsiteTrip(
            id: (obj["id"] as? String) ?? "",
            tripStatus: st,
            scheduledShiftCode: (obj["scheduledShiftCode"] as? String) ?? "S",
            scheduledShiftLabel: (obj["scheduledShiftLabel"] as? String) ?? "S-Onsite",
            toDonVi: (obj["toDonVi"] as? String) ?? "",
            hubLat: dbl("hubLat"),
            hubLng: dbl("hubLng"),
            hubName: (obj["hubName"] as? String) ?? (obj["fromDonVi"] as? String) ?? "",
            destLat: dbl("destLat"),
            destLng: dbl("destLng"),
            destAddress: (obj["destAddress"] as? String) ?? "",
            outboundRoadKm: dbl("outboundRoadKm"),
            outboundRawKm: dbl("outboundRawKm"),
            outboundLockedKm: dbl("outboundLockedKm"),
            outboundExceededCap: (obj["outboundExceededCap"] as? Bool) ?? false,
            returnRoadKm: dbl("returnRoadKm"),
            returnRawKm: dbl("returnRawKm"),
            returnLockedKm: dbl("returnLockedKm"),
            returnExceededCap: (obj["returnExceededCap"] as? Bool) ?? false,
            isRoundTrip: (obj["isRoundTrip"] as? Bool) ?? false,
            distanceKm: dbl("distanceKm"),
            totalAmount: dbl("totalAmount"),
            exceededCap: (obj["exceededCap"] as? Bool) ?? false,
            isManuallyAdjusted: (obj["isManuallyAdjusted"] as? Bool) ?? false,
            adjustReason: (obj["adjustReason"] as? String) ?? "",
            note: (obj["note"] as? String) ?? ""
        )
    }
}


