import SwiftUI
import UIKit
import CoreLocation
import UserNotifications

// MARK: - BACKGROUND TRIP TRACKING SINGLETON (CHẠY NGẦM LIÊN TỤC KỂ CẢ KHI ĐÓNG BẢN ĐỒ / KHÓA MÀN HÌNH)
public final class IosTripTrackingManager: NSObject, CLLocationManagerDelegate {
    public static let shared = IosTripTrackingManager()

    private let manager = CLLocationManager()
    private var isRunning: Bool = false
    public private(set) var activeTicketId: String = ""
    private var companyId: String = ""
    private var idToken: String = ""
    private var userEmail: String = ""
    private var userName: String = ""
    private var userPhone: String = ""
    private var isCoTech: Bool = false
    private var destLat: Double = 0.0
    private var destLng: Double = 0.0
    private var initialDistanceKm: Double = 0.0

    private var prevLocation: CLLocation? = nil
    private var prevLocationTime: Date = .distantPast
    private var pendingJumpLocation: CLLocation? = nil
    private var totalTraveledMeters: Double = 0.0
    private var proximity80Alerted: Bool = false
    private var hasAutoArrived: Bool = false
    private var lastTrailLocation: CLLocation? = nil
    public private(set) var trailPoints: [[Double]] = []
    private var lastPushTime: Date = .distantPast

    public var currentTraveledKm: Double {
        return Double(round((totalTraveledMeters / 1000.0) * 10.0) / 10.0)
    }

    private override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 3
    }

    public func isActive(for ticketId: String) -> Bool {
        return isRunning && activeTicketId == ticketId
    }

    public func start(
        companyId: String,
        idToken: String,
        userEmail: String,
        userName: String,
        userPhone: String,
        ticketId: String,
        startLat: Double,
        startLng: Double,
        destLat: Double,
        destLng: Double,
        initialDistanceKm: Double,
        seedTraveledKm: Double = 0.0,
        seedTrail: [[Double]] = [],
        isCoTech: Bool = false
    ) {
        if isRunning && activeTicketId == ticketId {
            // Đang chạy đúng chuyến này rồi -> chỉ cập nhật token nếu mới
            if !idToken.isEmpty { self.idToken = idToken }
            return
        }
        self.companyId = companyId
        self.idToken = idToken
        self.userEmail = userEmail
        self.userName = userName
        self.userPhone = userPhone
        self.activeTicketId = ticketId
        self.destLat = destLat
        self.destLng = destLng
        self.initialDistanceKm = initialDistanceKm
        self.isCoTech = isCoTech
        self.totalTraveledMeters = max(0.0, seedTraveledKm * 1000.0)
        self.pendingJumpLocation = nil
        self.lastPushTime = .distantPast

        if !seedTrail.isEmpty {
            self.trailPoints = seedTrail
            if let lastPt = seedTrail.last, lastPt.count >= 2 {
                let loc = CLLocation(latitude: lastPt[0], longitude: lastPt[1])
                self.prevLocation = loc
                self.lastTrailLocation = loc
                self.prevLocationTime = Date()
            }
        } else if startLat != 0 && startLng != 0 {
            let loc = CLLocation(latitude: startLat, longitude: startLng)
            self.prevLocation = loc
            self.lastTrailLocation = loc
            self.prevLocationTime = Date()
            self.trailPoints = [[startLat, startLng]]
        } else {
            self.prevLocation = nil
            self.lastTrailLocation = nil
            self.prevLocationTime = Date()
            self.trailPoints = []
        }
        self.proximity80Alerted = false
        self.hasAutoArrived = false

        self.isRunning = true
        manager.requestAlwaysAuthorization()
        manager.allowsBackgroundLocationUpdates = true
        manager.pausesLocationUpdatesAutomatically = false
        if #available(iOS 11.0, *) {
            manager.showsBackgroundLocationIndicator = true
        }
        manager.startUpdatingLocation()
    }

    public func stop() {
        isRunning = false
        activeTicketId = ""
        manager.allowsBackgroundLocationUpdates = false
        manager.stopUpdatingLocation()
    }

    public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard isRunning, !activeTicketId.isEmpty, let loc = locations.last else { return }
        let maxAllowedAcc: Double = prevLocation == nil ? 200.0 : 120.0
        if loc.horizontalAccuracy < 0 || loc.horizontalAccuracy > maxAllowedAcc { return }
        if #available(iOS 15.0, *) {
            if loc.sourceInformation?.isSimulatedBySoftware == true { return }
        }
        let coord = loc.coordinate
        if coord.latitude == 0 && coord.longitude == 0 { return }
        let now = Date()

        // 1. Cộng dồn quãng đường theo vận tốc hợp lý ≤ 120 km/h + phục hồi mốc neo (KHÔNG đóng băng khi qua hầm / khóa máy)
        if let prev = prevLocation {
            let stepMeters = prev.distance(from: loc)
            let elapsedSec = max(1.0, now.timeIntervalSince(prevLocationTime))
            let impliedSpeedKmh = (stepMeters / 1000.0) / (elapsedSec / 3600.0)
            let maxReasonableMeters = max(500.0, elapsedSec * 33.4)

            if stepMeters >= 5.0 && stepMeters <= maxReasonableMeters && impliedSpeedKmh <= 120.0 {
                totalTraveledMeters += stepMeters
                prevLocation = loc
                prevLocationTime = now
                pendingJumpLocation = nil

                let trailGap = lastTrailLocation?.distance(from: loc) ?? 999.0
                if trailGap >= 25.0 {
                    lastTrailLocation = loc
                    trailPoints.append([coord.latitude, coord.longitude])
                    if trailPoints.count > 280 {
                        trailPoints = trailPoints.enumerated().compactMap { (idx, pt) in
                            (idx == 0 || idx == trailPoints.count - 1 || idx % 2 == 0) ? pt : nil
                        }
                    }
                }
            } else if stepMeters > maxReasonableMeters || impliedSpeedKmh > 120.0 {
                if let pJump = pendingJumpLocation {
                    if pJump.distance(from: loc) <= 250.0 {
                        prevLocation = loc
                        prevLocationTime = now
                        pendingJumpLocation = nil
                    } else {
                        pendingJumpLocation = loc
                    }
                } else {
                    pendingJumpLocation = loc
                }
            }
        } else {
            prevLocation = loc
            prevLocationTime = now
            lastTrailLocation = loc
            trailPoints = [[coord.latitude, coord.longitude]]
        }

        // 2. Kiểm tra AUTO-ARRIVE TRƯỚC throttle 30s (để vừa tới cửa siêu thị & dừng xe là chốt ngay, không trễ 30s!)
        var remDistKm: Double = 0.0
        var etaMin: Int = 0
        var dMetersToDest: Double = .greatestFiniteMagnitude
        if destLat != 0 && destLng != 0 {
            let dMeters = loc.distance(from: CLLocation(latitude: destLat, longitude: destLng))
            dMetersToDest = dMeters
            remDistKm = Double(round((dMeters / 1000.0) * 10.0) / 10.0)
            etaMin = max(1, Int((remDistKm / 25.0) * 60.0))
            // TỰ ĐỘNG CHỐT ĐÃ ĐẾN HIỆN TRƯỜNG khi GPS đi vào bán kính arrivalRadiusMeters (đồng bộ Android & Onsite phân ca)
            let arriveRadiusM = max(30.0, min(2000.0, LiveSlaConfigHolder.arrivalRadiusMeters))
            if !hasAutoArrived && loc.horizontalAccuracy <= 100.0 && dMeters <= arriveRadiusM {
                hasAutoArrived = true
                proximity80Alerted = true
                let content = UNMutableNotificationContent()
                content.title = "📍 Tự động xác nhận đã đến hiện trường"
                content.body = String(format: "Đã vào bán kính đơn vị (~%dm) • Chốt lượt đi %.1f km.", max(5, Int(dMeters)), currentTraveledKm)
                content.sound = nil
                let req = UNNotificationRequest(identifier: "auto_arrived_\(activeTicketId)", content: content, trigger: nil)
                UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
                VoiceNotificationHelper.shared.playProximityVoice(
                    notifId: "auto_arrived_\(activeTicketId)",
                    speechText: "Hệ thống đã tự động xác nhận bạn đến hiện trường."
                )
                let snapTraveled = currentTraveledKm
                let snapComp = companyId
                let snapTid = activeTicketId
                let snapEm = userEmail
                let snapCo = isCoTech
                let snapTok = (UserDefaults.standard.string(forKey: "saved_auth_token") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let effTok = snapTok.isEmpty ? idToken : snapTok
                self.stop()
                Task.detached {
                    let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
                    let sanitizedKey = snapEm.lowercased().replacingOccurrences(of: "[^a-zA-Z0-9_]", with: "_", options: .regularExpression)
                    let fieldPrefix = snapCo ? "collaboratorTrackings.\(sanitizedKey)" : "tracking"
                    let mask = "updateMask.fieldPaths=\(fieldPrefix).status&updateMask.fieldPaths=\(fieldPrefix).arrivedAt&updateMask.fieldPaths=\(fieldPrefix).isArrivedVerified&updateMask.fieldPaths=\(fieldPrefix).traveledDistanceKm&updateMask.fieldPaths=\(fieldPrefix).lastUpdatedAt"
                    guard let url = URL(string: "\(ServerConfig.documentsBaseUrl)/companies/\(snapComp)/support_tickets/\(snapTid)?\(mask)") else { return }
                    var patchReq = URLRequest(url: url)
                    patchReq.httpMethod = "PATCH"
                    patchReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    if !effTok.isEmpty { patchReq.setValue("Bearer \(effTok)", forHTTPHeaderField: "Authorization") }
                    let trFields: [String: Any] = [
                        "status": ["stringValue": "ARRIVED"],
                        "arrivedAt": ["integerValue": String(nowMs)],
                        "isArrivedVerified": ["booleanValue": true],
                        "traveledDistanceKm": ["doubleValue": snapTraveled],
                        "lastUpdatedAt": ["integerValue": String(nowMs)]
                    ]
                    let fieldsPayload: [String: Any] = snapCo
                        ? ["collaboratorTrackings": ["mapValue": ["fields": [sanitizedKey: ["mapValue": ["fields": trFields]]]]]]
                        : ["tracking": ["mapValue": ["fields": trFields]]]
                    patchReq.httpBody = try? JSONSerialization.data(withJSONObject: ["fields": fieldsPayload])
                    _ = await DatabaseHelper.executeSafeRequest(patchReq)
                }
                return
            }
        }

        // 3. Adaptive push lên máy chủ (5s khi đang chạy, 30s khi đứng yên)
        let speedKmh: Float = loc.speed >= 0 ? Float(loc.speed * 3.6) : 0
        let heading: Float = loc.course >= 0 ? Float(loc.course) : 0
        let interval: TimeInterval = speedKmh > 3.0 ? 5.0 : 30.0
        guard now.timeIntervalSince(lastPushTime) >= interval else { return }
        lastPushTime = now

        if destLat != 0 && destLng != 0 {
            let dMeters = dMetersToDest
            // Nhắc KTV 1 lần duy nhất khi vào vùng <= 80m gần hiện trường (dự phòng)
            if !proximity80Alerted && dMeters <= 80.0 {
                proximity80Alerted = true
                let content = UNMutableNotificationContent()
                content.title = "📍 Đã đến gần hiện trường"
                content.body = "Bạn chỉ còn cách điểm hỗ trợ ~\(max(5, Int(dMeters)))m — hãy bấm \"Đã đến hiện trường\"."
                content.sound = nil // Tắt tiếng ting local để không đè tiếng FCM Push & giọng BTV VTV
                let req = UNNotificationRequest(identifier: "prox80_\(activeTicketId)", content: content, trigger: nil)
                UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
                VoiceNotificationHelper.shared.playProximityVoice(
                    notifId: "prox80_\(activeTicketId)",
                    speechText: "Bạn đã đến gần hiện trường, vui lòng bấm xác nhận đã đến hiện trường."
                )
            }
        }
        let traveledSnap = currentTraveledKm
        let trailSnap = trailPoints
        let initKmSnap = initialDistanceKm
        let comp = companyId
        let tkId = activeTicketId
        let em = userEmail
        let nm = userName
        let ph = userPhone
        let coFlag = isCoTech
        let savedTok = (UserDefaults.standard.string(forKey: "saved_auth_token") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let tok = savedTok.isEmpty ? idToken : savedTok

        Task.detached {
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            let sanitizedKey = em.lowercased().replacingOccurrences(of: "[^a-zA-Z0-9_]", with: "_", options: .regularExpression)
            let fieldPrefix = coFlag ? "collaboratorTrackings.\(sanitizedKey)" : "tracking"
            var mask = "updateMask.fieldPaths=\(fieldPrefix).currentLat&updateMask.fieldPaths=\(fieldPrefix).currentLng&updateMask.fieldPaths=\(fieldPrefix).speedKmh&updateMask.fieldPaths=\(fieldPrefix).heading&updateMask.fieldPaths=\(fieldPrefix).lastUpdatedAt&updateMask.fieldPaths=\(fieldPrefix).traveledDistanceKm"
            if remDistKm > 0 { mask += "&updateMask.fieldPaths=\(fieldPrefix).distanceKm&updateMask.fieldPaths=\(fieldPrefix).etaMinutes" }
            if initKmSnap > 0 { mask += "&updateMask.fieldPaths=\(fieldPrefix).initialDistanceKm" }
            if !trailSnap.isEmpty { mask += "&updateMask.fieldPaths=\(fieldPrefix).trailPoints" }

            var trackingFields: [String: Any] = [
                "currentLat": ["doubleValue": coord.latitude],
                "currentLng": ["doubleValue": coord.longitude],
                "speedKmh": ["doubleValue": Double(speedKmh)],
                "heading": ["doubleValue": Double(heading)],
                "traveledDistanceKm": ["doubleValue": traveledSnap],
                "lastUpdatedAt": ["integerValue": String(nowMs)]
            ]
            if remDistKm > 0 {
                trackingFields["distanceKm"] = ["doubleValue": remDistKm]
                trackingFields["etaMinutes"] = ["integerValue": String(etaMin)]
            }
            if initKmSnap > 0 {
                trackingFields["initialDistanceKm"] = ["doubleValue": initKmSnap]
            }
            if !trailSnap.isEmpty {
                let arr: [[String: Any]] = trailSnap.compactMap { pt in
                    guard pt.count >= 2 else { return nil }
                    return ["mapValue": ["fields": ["lat": ["doubleValue": pt[0]], "lng": ["doubleValue": pt[1]]]]]
                }
                trackingFields["trailPoints"] = ["arrayValue": ["values": arr]]
            }

            if let url = URL(string: "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/support_tickets/\(tkId)?\(mask)") {
                var req = URLRequest(url: url)
                req.httpMethod = "PATCH"
                if !tok.isEmpty { req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization") }
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                let fieldsPayload: [String: Any] = coFlag
                    ? ["collaboratorTrackings": ["mapValue": ["fields": [sanitizedKey: ["mapValue": ["fields": trackingFields]]]]]]
                    : ["tracking": ["mapValue": ["fields": trackingFields]]]
                req.httpBody = try? JSONSerialization.data(withJSONObject: ["fields": fieldsPayload])
                _ = await DatabaseHelper.executeSafeRequest(req)
            }

            // Đồng bộ lên technician_locations
            let cleanEm = em.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacingOccurrences(of: "/", with: "_")
            if !cleanEm.isEmpty, let enc = cleanEm.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
               let locUrl = URL(string: "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/technician_locations/\(enc)?updateMask.fieldPaths=email&updateMask.fieldPaths=name&updateMask.fieldPaths=phone&updateMask.fieldPaths=lat&updateMask.fieldPaths=lng&updateMask.fieldPaths=lastUpdatedAt") {
                var lReq = URLRequest(url: locUrl)
                lReq.httpMethod = "PATCH"
                if !tok.isEmpty { lReq.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization") }
                lReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
                let lFields: [String: Any] = [
                    "email": ["stringValue": em],
                    "name": ["stringValue": nm],
                    "phone": ["stringValue": ph],
                    "lat": ["doubleValue": coord.latitude],
                    "lng": ["doubleValue": coord.longitude],
                    "lastUpdatedAt": ["integerValue": String(nowMs)]
                ]
                lReq.httpBody = try? JSONSerialization.data(withJSONObject: ["fields": lFields])
                _ = await DatabaseHelper.executeSafeRequest(lReq)
            }
        }
    }
}

// MARK: - SUPPORT VIEW MODEL (ĐỒNG BỘ 1:1 VỚI ADMINSUPPORTVIEWMODEL.KT TRÊN ANDROID)
@MainActor
public class SupportViewModel: ObservableObject {
    public var user: User {
        didSet { invalidateTicketDerivedCache() }
    }
    public var companyId: String
    public var idToken: String

    @Published public var rawTickets: [SupportTicket] = [] {
        didSet { invalidateTicketDerivedCache() }
    }
    public var tickets: [SupportTicket] {
        get { rawTickets }
        set { rawTickets = newValue }
    }
    @Published public var filterStatus: String = "ALL" { // "ALL", "OPEN", "CLOSED"
        didSet { invalidateTicketDerivedCache() }
    }
    public var filterTab: String {
        get { filterStatus }
        set { filterStatus = newValue }
    }
    @Published public var filterSource: String = "ALL" { // "ALL", "APP", "ZALO", "EMAIL", "DEPARTMENT"
        didSet { invalidateTicketDerivedCache() }
    }
    @Published public var selectedMonthKey: String = SupportViewModel.currentVnMonthString() {
        didSet {
            invalidateTicketDerivedCache()
            if oldValue != selectedMonthKey {
                fetchTicketsSilent()
            }
        }
    }
    @Published public var searchQuery: String = "" {
        didSet { invalidateTicketDerivedCache() }
    }

    private struct DerivedTicketCache {
        let monthScoped: [SupportTicket]
        let statusScoped: [SupportTicket]
        let filtered: [SupportTicket]
        let allCount: Int
        let openCount: Int
        let closedCount: Int
        let appCount: Int
        let emailCount: Int
        let zaloCount: Int
        let deptCount: Int
        let returnedCount: Int
    }

    private var derivedCache: DerivedTicketCache? = nil
    private func invalidateTicketDerivedCache() { derivedCache = nil }

    private static let vnCalendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? TimeZone(secondsFromGMT: 7 * 3600)!
        return cal
    }()

    public static func currentVnMonthString() -> String {
        let comps = vnCalendar.dateComponents([.year, .month], from: Date())
        return String(format: "%04d-%02d", comps.year ?? 2026, comps.month ?? 1)
    }

    public var currentVnMonthKey: String { Self.currentVnMonthString() }

    public var selectedMonthLabel: String {
        if selectedMonthKey == "ALL" { return "Tất cả các tháng" }
        let parts = selectedMonthKey.split(separator: "-")
        if parts.count == 2 { return "Tháng \(parts[1])/\(parts[0])" }
        return selectedMonthKey
    }

    public func shiftSelectedMonth(by delta: Int) {
        let base = selectedMonthKey == "ALL" ? currentVnMonthKey : selectedMonthKey
        let parts = base.split(separator: "-")
        let yr = Int(parts.first ?? "") ?? 2026
        let mo = Int(parts.last ?? "") ?? 1
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? TimeZone(secondsFromGMT: 7 * 3600)!
        var dc = DateComponents()
        dc.year = yr; dc.month = mo; dc.day = 1
        if let start = cal.date(from: dc), let next = cal.date(byAdding: .month, value: delta, to: start) {
            let nc = cal.dateComponents([.year, .month], from: next)
            let nextKey = String(format: "%04d-%02d", nc.year ?? yr, nc.month ?? mo)
            if nextKey <= currentVnMonthKey {
                selectedMonthKey = nextKey
            }
        }
    }
    @Published public var isLoading: Bool = false
    @Published public var errorMessage: String? = nil

    @Published public var isTicketReopenEnabled: Bool = false
    @Published public var allowKtvDirectHandoverToL2: Bool = false
    @Published public var enableKtvViolationTracking: Bool = true
    @Published public var ktvOfflineViolationMinutes: Int = 15
    @Published public var ktvKpiWarningThreshold: Int = 3
    @Published public var ktvBlacklistThreshold: Int = 5
    @Published public var ktvKpiDeductionPercent: Int = 10
    @Published public var slaConfig: SlaConfig = SlaConfig()
    @Published public var companyUnits: [DonVi] = []

    // Chat realtime
    @Published public var currentTicket: SupportTicket? = nil
    @Published public var messages: [SupportMessage] = []
    @Published public var isSendingMessage: Bool = false

    // KTV Online Monitor (đồng bộ OnlineKtvMonitorScreen.kt)
    @Published public var ktvTechnicians: [KtvOnlineLocation] = []
    @Published public var isLoadingKtvs: Bool = false
    @Published public var shiftHours: [String: (inTime: String, outTime: String)] = [
        "shift1": ("08:00", "15:00"),
        "shift2": ("14:00", "22:00"),
        "hc": ("08:00", "17:00"),
        "night": ("22:00", "06:00")
    ]

    // Staff & Specialist Teams (đồng bộ Android AndroidDispatchDialog)
    @Published public var allStaffList: [User] = [] {
        didSet { rebuildStaffLookupIndex() }
    }
    @Published public var ticketsRevision: Int = 0
    private var staffByEmailMap: [String: User] = [:]
    private var staffByPrefixMap: [String: User] = [:]
    private var sseTicketsDebounceTask: Task<Void, Never>? = nil
    private var sseConfigDebounceTask: Task<Void, Never>? = nil
    private var sseObservers: [NSObjectProtocol] = []

    private static let vnDayFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "dd/MM/yyyy"
        df.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? TimeZone(secondsFromGMT: 7 * 3600)!
        return df
    }()

    private func rebuildStaffLookupIndex() {
        var byEmail: [String: User] = [:]
        var byPrefix: [String: User] = [:]
        byEmail.reserveCapacity(allStaffList.count)
        byPrefix.reserveCapacity(allStaffList.count)
        for u in allStaffList {
            let e = u.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !e.isEmpty else { continue }
            byEmail[e] = u
            if let atIdx = e.firstIndex(of: "@") {
                let p = String(e[..<atIdx])
                if byPrefix[p] == nil { byPrefix[p] = u }
            }
        }
        self.staffByEmailMap = byEmail
        self.staffByPrefixMap = byPrefix
    }

    public func lookupStaff(email: String) -> User? {
        let clean = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !clean.isEmpty else { return nil }
        if let exact = staffByEmailMap[clean] { return exact }
        if let atIdx = clean.firstIndex(of: "@") {
            return staffByPrefixMap[String(clean[..<atIdx])]
        }
        return staffByPrefixMap[clean]
    }

    deinit {
        sseTicketsDebounceTask?.cancel()
        sseConfigDebounceTask?.cancel()
        for obs in sseObservers {
            NotificationCenter.default.removeObserver(obs)
        }
    }
    @Published public var specialistTeams: [SpecialistTeamInfo] = SpecialistTeamDefaults.TEAMS
    @Published public var isLoadingStaff: Bool = false
    @Published public var notifyDispatchEmailTech: Bool = false
    @Published public var notifyDispatchEmailSpecialist: Bool = false

    // MARK: - Rating Report KPIs
    @Published public var ktvStats: [KtvStat] = []
    @Published public var recentFeedbacks: [SupportTicket] = []
    @Published public var starCounts: [Int: Int] = [1: 0, 2: 0, 3: 0, 4: 0, 5: 0]
    @Published public var averageRating: Double = 0.0
    @Published public var satisfactionRate: Double = 0.0
    @Published public var dissatisfactionRate: Double = 0.0
    @Published public var totalRatedTickets: Int = 0
    @Published public var isLoadingStats: Bool = false

    public func getActiveWorkloadMap() -> [String: Int] {
        var map: [String: Int] = [:]
        for t in rawTickets {
            if t.isClosed || t.isResolved || t.rating != 0 { continue }
            let e1 = t.assignedToEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !e1.isEmpty {
                map[e1, default: 0] += 1
            } else {
                let e2 = t.assignedTo.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if !e2.isEmpty { map[e2, default: 0] += 1 }
            }
        }
        return map
    }

    public func getActiveTicketCount(email: String) -> Int {
        guard !email.isEmpty else { return 0 }
        let clean = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return rawTickets.filter { t in
            !t.isClosed && !t.isResolved && t.rating == 0 &&
            (t.assignedToEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == clean ||
             t.assignedTo.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == clean)
        }.count
    }

    public struct KtvStat: Identifiable {
        public var id: String { email }
        public var email: String
        public var name: String
        public var departmentName: String
        public var totalTickets: Int
        public var closedTickets: Int
        public var totalRatings: Int
        public var avgRating: Double
        public var avgResolutionHours: Double
        public var slaComplianceRate: Double

        public init(
            email: String,
            name: String,
            departmentName: String = "",
            totalTickets: Int,
            closedTickets: Int,
            totalRatings: Int = 0,
            avgRating: Double,
            avgResolutionHours: Double,
            slaComplianceRate: Double
        ) {
            self.email = email
            self.name = name
            self.departmentName = departmentName
            self.totalTickets = totalTickets
            self.closedTickets = closedTickets
            self.totalRatings = totalRatings
            self.avgRating = avgRating
            self.avgResolutionHours = avgResolutionHours
            self.slaComplianceRate = slaComplianceRate
        }
    }

    public init(user: User, companyId: String = "", idToken: String = "") {
        self.user = user
        let resolvedComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? user.companyId : companyId
        self.companyId = resolvedComp.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        self.idToken = idToken

        // Lắng nghe tín hiệu background fetch / silent push từ AppDelegate → fetch ngay lập tức
        let bgObs = NotificationCenter.default.addObserver(
            forName: Notification.Name("QLTB_BackgroundFetch"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.fetchTicketsSilent()
        }
        sseObservers.append(bgObs)

        // Lắng nghe sự kiện SSE Realtime từ Server (có debounce chống bão khi nhiều KTV đẩy GPS 5s/lần)
        let sseObs = NotificationCenter.default.addObserver(
            forName: SseRealtimeClient.didReceiveChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let col = note.userInfo?["collectionPath"] as? String else { return }
            let lower = col.lowercased()
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                if lower.contains("system_config") || lower.hasSuffix("/config") || lower == "config" {
                    self.sseConfigDebounceTask?.cancel()
                    self.sseConfigDebounceTask = Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        guard !Task.isCancelled, let self = self else { return }
                        self.refreshAllConfigs()
                        VoiceNotificationHelper.shared.syncAdminConfig(companyId: self.companyId, idToken: self.idToken)
                    }
                } else if lower.contains("support_tickets") {
                    if lower.contains("/messages") {
                        let parts = col.components(separatedBy: "/")
                        if let idx = parts.firstIndex(where: { $0.lowercased() == "support_tickets" }), idx + 1 < parts.count {
                            let tid = parts[idx + 1]
                            // CHỈ tải tin nhắn khi đúng ticket đang mở xem (tránh nạp & ghi đè messages của phiếu khác)
                            if !tid.isEmpty && self.currentTicket?.id == tid {
                                self.fetchMessages(for: tid)
                            }
                        }
                    }
                    self.sseTicketsDebounceTask?.cancel()
                    self.sseTicketsDebounceTask = Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        guard !Task.isCancelled, let self = self else { return }
                        self.fetchTicketsSilent()
                    }
                }
            }
        }
        sseObservers.append(sseObs)

        if !idToken.isEmpty {
            fetchSystemToggleConfig()
            fetchTravelExpenseConfig()
            fetchSlaConfig()
            fetchCompanyUnits()
            fetchKtvTechnicians()
        }
    }

    // MARK: - SYSTEM TOGGLE CONFIG (ĐỒNG BỘ CẤU HÌNH ADMIN / REOPEN TICKET)
    public func fetchSystemToggleConfig() {
        guard !companyId.isEmpty else { return }
        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let tok = idToken
        Task.detached(priority: .utility) { [weak self] in
            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/system_config/system_toggle_config"
            guard let url = URL(string: urlStr) else { return }
            var req = URLRequest(url: url)
            if !tok.isEmpty {
                req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
            }
            var fetchedFields: [String: Any]? = nil
            if let (data, httpResp) = await DatabaseHelper.executeSafeRequest(req), httpResp.statusCode == 200,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let fields = json["fields"] as? [String: Any] {
                fetchedFields = fields
            } else if let fallbackUrl = URL(string: "\(ServerConfig.documentsBaseUrl)/system_config/system_toggle_config") {
                var fallbackReq = URLRequest(url: fallbackUrl)
                if !tok.isEmpty { fallbackReq.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization") }
                if let (data, httpResp) = await DatabaseHelper.executeSafeRequest(fallbackReq), httpResp.statusCode == 200,
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let fields = json["fields"] as? [String: Any] {
                    fetchedFields = fields
                }
            }

            if let fields = fetchedFields {
                let allowReopen = (fields["allowTicketReopen"] as? [String: Any])?["booleanValue"] as? Bool ?? false
                let allowKtvL2 = (fields["allowKtvDirectHandoverToL2"] as? [String: Any])?["booleanValue"] as? Bool ?? false
                let enableViolations = (fields["enableKtvViolationTracking"] as? [String: Any])?["booleanValue"] as? Bool ?? true
                let offlineMinutes = Int((fields["ktvOfflineViolationMinutes"] as? [String: Any])?["integerValue"] as? String ?? "") ?? 15
                let kpiWarnThresh = Int((fields["ktvKpiWarningThreshold"] as? [String: Any])?["integerValue"] as? String ?? "") ?? 3
                let blThresh = Int((fields["ktvBlacklistThreshold"] as? [String: Any])?["integerValue"] as? String ?? "") ?? 5
                let kpiDeduct = Int((fields["ktvKpiDeductionPercent"] as? [String: Any])?["integerValue"] as? String ?? "") ?? 10
                let notifyTech = (fields["notifyDispatchEmailTech"] as? [String: Any])?["booleanValue"] as? Bool ?? false
                let notifySpec = (fields["notifyDispatchEmailSpecialist"] as? [String: Any])?["booleanValue"] as? Bool ?? false
                await MainActor.run {
                    guard let self = self else { return }
                    if self.isTicketReopenEnabled != allowReopen { self.isTicketReopenEnabled = allowReopen }
                    if self.allowKtvDirectHandoverToL2 != allowKtvL2 { self.allowKtvDirectHandoverToL2 = allowKtvL2 }
                    if self.enableKtvViolationTracking != enableViolations { self.enableKtvViolationTracking = enableViolations }
                    if self.ktvOfflineViolationMinutes != offlineMinutes { self.ktvOfflineViolationMinutes = offlineMinutes }
                    if self.ktvKpiWarningThreshold != kpiWarnThresh { self.ktvKpiWarningThreshold = kpiWarnThresh }
                    if self.ktvBlacklistThreshold != blThresh { self.ktvBlacklistThreshold = blThresh }
                    if self.ktvKpiDeductionPercent != kpiDeduct { self.ktvKpiDeductionPercent = kpiDeduct }
                    if self.notifyDispatchEmailTech != notifyTech { self.notifyDispatchEmailTech = notifyTech }
                    if self.notifyDispatchEmailSpecialist != notifySpec { self.notifyDispatchEmailSpecialist = notifySpec }
                }
            } else {
                await MainActor.run {
                    guard let self = self else { return }
                    if self.isTicketReopenEnabled != false { self.isTicketReopenEnabled = false }
                    if self.allowKtvDirectHandoverToL2 != false { self.allowKtvDirectHandoverToL2 = false }
                    if self.enableKtvViolationTracking != true { self.enableKtvViolationTracking = true }
                    if self.ktvOfflineViolationMinutes != 15 { self.ktvOfflineViolationMinutes = 15 }
                    if self.ktvKpiWarningThreshold != 3 { self.ktvKpiWarningThreshold = 3 }
                    if self.ktvBlacklistThreshold != 5 { self.ktvBlacklistThreshold = 5 }
                    if self.ktvKpiDeductionPercent != 10 { self.ktvKpiDeductionPercent = 10 }
                }
            }
        }
    }

    // MARK: - TRAVEL EXPENSE CONFIG / CẤU HÌNH CA KÍP (ĐỒNG BỘ 1:1 VỚI ANDROID/WEB/DESKTOP)
    public func fetchTravelExpenseConfig() {
        guard !companyId.isEmpty else { return }
        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let tok = idToken
        Task.detached(priority: .utility) { [weak self] in
            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/system_config/travel_expense_config"
            guard let url = URL(string: urlStr) else { return }
            var req = URLRequest(url: url)
            if !tok.isEmpty {
                req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
            }
            if let (data, httpResp) = await DatabaseHelper.executeSafeRequest(req), httpResp.statusCode == 200,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let fields = json["fields"] as? [String: Any] {
                let s1In = DatabaseHelper.getString(fields["shift1CheckInTime"] as? [String: Any]).isEmpty ? "08:00" : DatabaseHelper.getString(fields["shift1CheckInTime"] as? [String: Any])
                let s1Out = DatabaseHelper.getString(fields["shift1CheckOutTime"] as? [String: Any]).isEmpty ? "15:00" : DatabaseHelper.getString(fields["shift1CheckOutTime"] as? [String: Any])
                let s2In = DatabaseHelper.getString(fields["shift2CheckInTime"] as? [String: Any]).isEmpty ? "14:00" : DatabaseHelper.getString(fields["shift2CheckInTime"] as? [String: Any])
                let s2Out = DatabaseHelper.getString(fields["shift2CheckOutTime"] as? [String: Any]).isEmpty ? "22:00" : DatabaseHelper.getString(fields["shift2CheckOutTime"] as? [String: Any])
                let hcIn = DatabaseHelper.getString(fields["standardCheckInTime"] as? [String: Any]).isEmpty ? "08:00" : DatabaseHelper.getString(fields["standardCheckInTime"] as? [String: Any])
                let hcOut = DatabaseHelper.getString(fields["standardCheckOutTime"] as? [String: Any]).isEmpty ? "17:00" : DatabaseHelper.getString(fields["standardCheckOutTime"] as? [String: Any])
                let nightIn = DatabaseHelper.getString(fields["nightCheckInTime"] as? [String: Any]).isEmpty ? "22:00" : DatabaseHelper.getString(fields["nightCheckInTime"] as? [String: Any])
                let nightOut = DatabaseHelper.getString(fields["nightCheckOutTime"] as? [String: Any]).isEmpty ? "06:00" : DatabaseHelper.getString(fields["nightCheckOutTime"] as? [String: Any])
                let arrRad = DatabaseHelper.getDouble(fields["arrivalRadiusMeters"] as? [String: Any])

                await MainActor.run {
                    guard let self = self else { return }
                    if arrRad > 0 {
                        LiveSlaConfigHolder.arrivalRadiusMeters = arrRad
                    }
                    self.shiftHours = [
                        "shift1": (s1In, s1Out),
                        "shift2": (s2In, s2Out),
                        "hc": (hcIn, hcOut),
                        "night": (nightIn, nightOut)
                    ]
                }
            }
        }
    }

    // MARK: - SLA CONFIG & AUTO DISPATCH
    public func fetchSlaConfig() {
        guard !companyId.isEmpty else { return }
        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let tok = idToken
        Task.detached(priority: .utility) { [weak self] in
            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/system_config/sla_config"
            guard let url = URL(string: urlStr) else { return }
            var req = URLRequest(url: url)
            if !tok.isEmpty {
                req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
            }
            if let (data, httpResp) = await DatabaseHelper.executeSafeRequest(req), httpResp.statusCode == 200,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let fields = json["fields"] as? [String: Any] {
                var cfg = SlaConfig()
                let rDef = DatabaseHelper.getInt(fields["responseMinutesDefault"] as? [String: Any])
                if rDef > 0 {
                    cfg.responseMinutesDefault = rDef
                }
                let rUrg = DatabaseHelper.getInt(fields["resolveMinutesUrgent"] as? [String: Any])
                if rUrg > 0 {
                    cfg.resolveMinutesUrgent = rUrg
                }
                let rHigh = DatabaseHelper.getInt(fields["resolveMinutesHigh"] as? [String: Any])
                if rHigh > 0 {
                    cfg.resolveMinutesHigh = rHigh
                }
                let rNorm = DatabaseHelper.getInt(fields["resolveMinutesNormal"] as? [String: Any])
                if rNorm > 0 {
                    cfg.resolveMinutesNormal = rNorm
                }
                let rLow = DatabaseHelper.getInt(fields["resolveMinutesLow"] as? [String: Any])
                if rLow > 0 {
                    cfg.resolveMinutesLow = rLow
                }
                let qUrg = DatabaseHelper.getInt(fields["qualityTrackingHoursUrgent"] as? [String: Any])
                if qUrg > 0 {
                    cfg.qualityTrackingHoursUrgent = qUrg
                }
                let qHigh = DatabaseHelper.getInt(fields["qualityTrackingHoursHigh"] as? [String: Any])
                if qHigh > 0 {
                    cfg.qualityTrackingHoursHigh = qHigh
                }
                let qNorm = DatabaseHelper.getInt(fields["qualityTrackingHoursNormal"] as? [String: Any])
                if qNorm > 0 {
                    cfg.qualityTrackingHoursNormal = qNorm
                }
                let qLow = DatabaseHelper.getInt(fields["qualityTrackingHoursLow"] as? [String: Any])
                if qLow > 0 {
                    cfg.qualityTrackingHoursLow = qLow
                }
                let wMin = DatabaseHelper.getInt(fields["warningBeforeBreachMinutes"] as? [String: Any])
                if wMin > 0 {
                    cfg.warningBeforeBreachMinutes = wMin
                }
                if fields["slaPenaltyPercentDefault"] != nil {
                    let pen = DatabaseHelper.getInt(fields["slaPenaltyPercentDefault"] as? [String: Any])
                    cfg.slaPenaltyPercentDefault = pen
                }
                if let eh = fields["enableHelpdeskSla"] as? [String: Any], let b = eh["booleanValue"] as? Bool {
                    cfg.enableHelpdeskSla = b
                }
                if let autoOff = fields["enableAutoDispatchOffHours"] as? [String: Any], let b = autoOff["booleanValue"] as? Bool {
                    cfg.enableAutoDispatchOffHours = b
                }
                if let autoBiz = fields["enableAutoDispatchBusinessHours"] as? [String: Any], let b = autoBiz["booleanValue"] as? Bool {
                    cfg.enableAutoDispatchBusinessHours = b
                }
                if let useGps = fields["autoDispatchUseGpsProximity"] as? [String: Any], let b = useGps["booleanValue"] as? Bool {
                    cfg.autoDispatchUseGpsProximity = b
                }
                let maxConc = DatabaseHelper.getInt(fields["autoDispatchMaxConcurrentTickets"] as? [String: Any])
                if let maxLim = fields["enableAutoDispatchMaxConcurrentLimit"] as? [String: Any], let b = maxLim["booleanValue"] as? Bool {
                    cfg.enableAutoDispatchMaxConcurrentLimit = b
                }
                if maxConc > 0 { cfg.autoDispatchMaxConcurrentTickets = maxConc }
                if let autoOnsite = fields["autoDispatchOnsiteKtv"] as? [String: Any], let b = autoOnsite["booleanValue"] as? Bool {
                    cfg.autoDispatchOnsiteKtv = b
                }
                let wdS = DatabaseHelper.getString(fields["helpdeskWeekdayStart"] as? [String: Any])
                if !wdS.isEmpty { cfg.helpdeskWeekdayStart = wdS }
                let wdE = DatabaseHelper.getString(fields["helpdeskWeekdayEnd"] as? [String: Any])
                if !wdE.isEmpty { cfg.helpdeskWeekdayEnd = wdE }
                let satS = DatabaseHelper.getString(fields["helpdeskSaturdayStart"] as? [String: Any])
                if !satS.isEmpty { cfg.helpdeskSaturdayStart = satS }
                let satE = DatabaseHelper.getString(fields["helpdeskSaturdayEnd"] as? [String: Any])
                if !satE.isEmpty { cfg.helpdeskSaturdayEnd = satE }
                let specS = DatabaseHelper.getString(fields["specialistAutoDispatchStart"] as? [String: Any])
                if !specS.isEmpty { cfg.specialistAutoDispatchStart = specS }
                let ktvS = DatabaseHelper.getString(fields["ktvSlaStart"] as? [String: Any])
                if !ktvS.isEmpty { cfg.ktvSlaStart = ktvS }
                let ktvE = DatabaseHelper.getString(fields["ktvSlaEnd"] as? [String: Any])
                if !ktvE.isEmpty { cfg.ktvSlaEnd = ktvE }
                if let pOff = fields["pauseSlaOffHours"] as? [String: Any], let b = pOff["booleanValue"] as? Bool {
                    cfg.pauseSlaOffHours = b
                }
                if let u24 = fields["urgentSla24x7"] as? [String: Any], let b = u24["booleanValue"] as? Bool {
                    cfg.urgentSla24x7 = b
                }
                if let autoCat = fields["enableAutoCategoryClassification"] as? [String: Any], let b = autoCat["booleanValue"] as? Bool {
                    cfg.enableAutoCategoryClassification = b
                }
                let escMin = DatabaseHelper.getInt(fields["escalationTimeoutMinutes"] as? [String: Any])
                if escMin > 0 { cfg.escalationTimeoutMinutes = escMin }
                if let hArr = fields["holidaysList"] as? [String: Any],
                   let vals = hArr["arrayValue"] as? [String: Any],
                   let list = vals["values"] as? [[String: Any]] {
                    let hList: [String] = list.compactMap { $0["stringValue"] as? String }
                    if !hList.isEmpty { cfg.holidaysList = hList }
                }
                await MainActor.run {
                    guard let self = self else { return }
                    self.slaConfig = cfg
                    LiveSlaConfigHolder.current = cfg
                    NotificationCenter.default.post(name: Notification.Name("QltbSlaConfigUpdated"), object: nil)
                }
            }
        }
    }

    private var lastConfigRefreshAt: Date = .distantPast

    /// Đồng bộ lại toàn bộ cấu hình từ Web sau khi đăng nhập hoặc theo chu kỳ polling (chống gọi dồn < 20s)
    public func refreshAllConfigs(force: Bool = false) {
        let now = Date()
        if !force && now.timeIntervalSince(lastConfigRefreshAt) < 20.0 { return }
        lastConfigRefreshAt = now
        fetchSystemToggleConfig()
        fetchTravelExpenseConfig()
        fetchSlaConfig()
    }

    public func fetchCompanyUnits() {
        guard !companyId.isEmpty else { return }
        Task {
            let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/units?pageSize=300"
            guard let url = URL(string: urlStr) else { return }
            var req = URLRequest(url: url)
            if !idToken.isEmpty { req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
            if let (data, resp) = await DatabaseHelper.executeSafeRequest(req), resp.statusCode == 200,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let docs = json["documents"] as? [[String: Any]] {
                let units: [DonVi] = docs.compactMap { doc in
                    guard let fields = doc["fields"] as? [String: Any],
                          let name = doc["name"] as? String else { return nil }
                    let id = name.components(separatedBy: "/").last ?? ""
                    let uName = DatabaseHelper.getString(fields["unitName"] as? [String: Any]).isEmpty
                        ? (DatabaseHelper.getString(fields["name"] as? [String: Any]).isEmpty ? id : DatabaseHelper.getString(fields["name"] as? [String: Any]))
                        : DatabaseHelper.getString(fields["unitName"] as? [String: Any])
                    let maKhuVuc = DatabaseHelper.getString(fields["maKhuVuc"] as? [String: Any])
                    return DonVi(id: id, tenDonVi: uName, maKhuVuc: maKhuVuc, companyId: cleanComp)
                }
                await MainActor.run {
                    self.companyUnits = units
                }
            }
        }
    }

    // MARK: - XÓA VĨNH VIỄN KHỎI DATABASE (ADMIN ONLY)
    public func deleteTicketPermanently(id: String) {
        guard !id.isEmpty, !companyId.isEmpty else { return }
        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/support_tickets/\(id)"
        guard let url = URL(string: urlStr) else { return }

        var req = URLRequest(url: url)
        req.httpMethod = "DELETE"
        if !idToken.isEmpty {
            req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        }

        Task { [weak self] in
            _ = await DatabaseHelper.executeSafeRequest(req)
            await MainActor.run {
                guard let self = self else { return }
                self.rawTickets.removeAll { $0.id == id }
                self.ticketsRevision &+= 1
            }
        }
    }

    /// Chuẩn hóa mã cụm tốc độ cao O(1) không dùng Regex (tránh biên dịch 3.000+ NSRegularExpression trên Main Thread)
    private static func fastNormCluster(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return "" }
        let lower = s.lowercased()
        let prefixes = ["khu vực", "khu vuc", "cluster", "cụm", "cum", "vùng", "vung", "kv"]
        for p in prefixes {
            if lower.hasPrefix(p) {
                s = String(s.dropFirst(p.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                while let first = s.first, first == ":" || first == "-" || first == "_" {
                    s.removeFirst()
                }
                s = s.trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }
        return s.uppercased()
    }

    // MARK: - SCOPED TICKETS FILTERING (ĐỒNG BỘ 1:1 VỚI isTicketVisible TRONG ADMINSUPPORTVIEWMODEL.KT)
    public var scopedTickets: [SupportTicket] {
        let cleanEmail = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanDeptId = user.departmentId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanDonVi = user.donVi.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        // 1. Admin, SuperAdmin, HelpDesk: toàn quyền thấy hết để điều phối
        if user.isAdmin || user.isSuperAdmin || user.isHelpDesk {
            return rawTickets
        }

        let myCluster = Self.fastNormCluster(user.maKhuVuc)
        let myParent = myCluster.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? myCluster

        return rawTickets.filter { ticket in
            let tCreator = ticket.creatorEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let tCreatorUserId = ticket.creatorUserId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let tExtSender = ticket.externalSenderId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let tDonVi = ticket.donVi.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

            // 2. Người tạo Ticket luôn thấy
            if tCreator == cleanEmail || tCreatorUserId == cleanEmail || tExtSender == cleanEmail {
                return true
            }

            // 2b. Quản lý Đơn vị / Chi nhánh (Manager): mới được theo dõi ticket đơn vị mình
            // (Bắt buộc cả cleanDonVi và tDonVi đều KHÔNG rỗng để tránh String.contains("") khớp chuỗi rỗng của ticket Email)
            if user.isManager {
                if !cleanDonVi.isEmpty && !tDonVi.isEmpty && (tDonVi == cleanDonVi || tDonVi.contains(cleanDonVi) || cleanDonVi.contains(tDonVi)) {
                    return true
                }
            }

            // 3. KTV hoặc Specialist được phân công
            if ticket.isUserAssigned(email: cleanEmail) {
                return true
            }

            // 3b. KTV địa bàn / Trưởng cụm:
            // - Trưởng cụm: thấy toàn bộ phiếu thuộc Cụm cha & các nhóm con của mình để điều phối thủ công
            // - KTV thường: thấy ticket điều phối về Cụm/Nhóm con của mình (khớp chính xác === theo từng token, khi chưa chỉ định cá nhân)
            let tClusterTokens: [String] = ticket.assignedCluster.isEmpty ? [] :
                ticket.assignedCluster.components(separatedBy: ",").map { Self.fastNormCluster($0) }.filter { !$0.isEmpty }
            if user.isTechnician || user.isClusterLeader {
                if user.isClusterLeader && !myParent.isEmpty && !tClusterTokens.isEmpty {
                    if tClusterTokens.contains(where: { tok in
                        let tp = tok.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? tok
                        return !tp.isEmpty && tp == myParent
                    }) {
                        return true
                    }
                }
                let noIndividualAssigned = ticket.assignedToEmail.isEmpty && ticket.assignedTo.isEmpty
                if !myCluster.isEmpty && !tClusterTokens.isEmpty && noIndividualAssigned {
                    if tClusterTokens.contains(myCluster) {
                        return true
                    }
                }
            }

            // 4. Ticket phòng ban điều phối (chỉ áp dụng cho Quản lý / KTV / Chuyên viên — tuyệt đối không để nhân viên thường thấy ticket của người khác)
            // QUAN TRỌNG: Khi phiếu đã khóa Cụm (assignedCluster) hoặc khóa Nhóm riêng (assignedGroupEmails / assignedGroupLeaderEmail),
            // KTV/Chuyên viên cụm khác KHÔNG ĐƯỢC rơi qua nhánh Phòng ban (VD: PCNTT) để nhìn thấy phiếu của cụm khác!
            let hasScopedClusterOrGroup = !tClusterTokens.isEmpty ||
                ticket.assignedGroupEmails.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) ||
                !ticket.assignedGroupLeaderEmail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if user.isManager || user.isTechnician || user.isSpecialist {
                let tAssignedDept = ticket.assignedDepartmentId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let tAssignedDeptName = ticket.assignedDepartmentName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if (!tAssignedDept.isEmpty || !tAssignedDeptName.isEmpty) && ticket.assignedAt > 0 {
                    let matchDept = (!cleanDeptId.isEmpty && (tAssignedDept == cleanDeptId || tAssignedDeptName == cleanDeptId)) ||
                                    (!cleanDonVi.isEmpty && (tAssignedDept == cleanDonVi || tAssignedDeptName == cleanDonVi))
                    if matchDept {
                        if user.isManager { return true }
                        if !hasScopedClusterOrGroup && ticket.assignedToEmail.isEmpty && ticket.assignedTo.isEmpty { return true }
                    }
                }
            }

            // 5. Chuyên viên tổ nghiệp vụ (Specialist): ưu tiên khớp Nhóm ứng dụng cụ thể (assignedGroupEmails), fallback Tổ nghiệp vụ
            let grpEmails = ticket.assignedGroupEmails.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty }
            let grpLeader = ticket.assignedGroupLeaderEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !grpEmails.isEmpty || !grpLeader.isEmpty {
                if !grpLeader.isEmpty && grpLeader == cleanEmail { return true }
                let noIndividualAssigned = ticket.assignedToEmail.isEmpty && ticket.assignedTo.isEmpty
                if noIndividualAssigned && grpEmails.contains(cleanEmail) { return true }
            } else {
                let myToNghiepVu = user.toNghiepVu.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if user.isSpecialist && !myToNghiepVu.isEmpty {
                    let tToNghiepVu = ticket.toNghiepVu.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    let noIndividualAssigned = ticket.assignedToEmail.isEmpty && ticket.assignedTo.isEmpty
                    if ticket.isSpecialistAssigned && noIndividualAssigned && !tToNghiepVu.isEmpty &&
                        (tToNghiepVu == myToNghiepVu || tToNghiepVu.contains(myToNghiepVu) || myToNghiepVu.contains(tToNghiepVu)) {
                        return true
                    }
                }
            }

            return false
        }
    }

    // MARK: - 1-PASS DERIVED TICKET CACHE (Giảm từ 24 lần lọc/frame xuống 1 lần duy nhất khi dữ liệu/bộ lọc đổi)
    private func resolveDerivedCache() -> DerivedTicketCache {
        if let c = derivedCache { return c }

        let scoped = scopedTickets
        let monthList: [SupportTicket]
        if selectedMonthKey == "ALL" {
            monthList = scoped
        } else {
            let parts = selectedMonthKey.split(separator: "-")
            let yr = Int(parts.first ?? "") ?? 2026
            let mo = Int(parts.last ?? "") ?? 1
            var dc = DateComponents()
            dc.year = yr; dc.month = mo; dc.day = 1; dc.hour = 0; dc.minute = 0; dc.second = 0
            if let start = Self.vnCalendar.date(from: dc), let end = Self.vnCalendar.date(byAdding: .month, value: 1, to: start) {
                let startMs = Int64(start.timeIntervalSince1970 * 1000)
                let endMs = Int64(end.timeIntervalSince1970 * 1000)
                let includeOpen = (selectedMonthKey == currentVnMonthKey)
                monthList = scoped.filter { t in
                    let ts = t.createdAt > 0 ? t.createdAt : t.lastMessageAt
                    return (ts >= startMs && ts < endMs) || (includeOpen && t.isOpen)
                }
            } else {
                monthList = scoped
            }
        }

        var openCnt = 0
        var closedCnt = 0
        var statusList: [SupportTicket] = []
        statusList.reserveCapacity(monthList.count)
        for t in monthList {
            if t.isOpen { openCnt += 1 }
            if t.isClosed { closedCnt += 1 }
            switch filterStatus {
            case "OPEN":
                if t.isOpen { statusList.append(t) }
            case "CLOSED":
                if t.isClosed { statusList.append(t) }
            default:
                statusList.append(t)
            }
        }

        var appCnt = 0
        var emailCnt = 0
        var zaloCnt = 0
        var deptCnt = 0
        var retCnt = 0
        var channelList: [SupportTicket] = []
        channelList.reserveCapacity(statusList.count)

        for t in statusList {
            let isEm = isEmailTicket(t)
            let isZa = isZaloTicket(t)
            let isDep = !isEm && !isZa && isDeptTicket(t)
            let isAp = !isEm && !isZa && !isDep

            if isAp { appCnt += 1 }
            if isEm { emailCnt += 1 }
            if isZa { zaloCnt += 1 }
            if isDep { deptCnt += 1 }
            if t.isReturnedToHelpdesk { retCnt += 1 }

            let keep: Bool
            switch filterSource {
            case "RETURNED": keep = t.isReturnedToHelpdesk
            case "APP": keep = isAp
            case "ZALO": keep = isZa
            case "EMAIL": keep = isEm
            case "DEPARTMENT": keep = isDep
            default: keep = true
            }
            if keep { channelList.append(t) }
        }

        let trimmedQ = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let searched: [SupportTicket]
        if trimmedQ.isEmpty {
            searched = channelList
        } else {
            let q = trimmedQ.lowercased()
            searched = channelList.filter { t in
                t.subject.lowercased().contains(q) ||
                t.id.lowercased().contains(q) ||
                t.creatorName.lowercased().contains(q) ||
                t.creatorEmail.lowercased().contains(q) ||
                t.donVi.lowercased().contains(q) ||
                t.assignedToName.lowercased().contains(q) ||
                t.assetName.lowercased().contains(q)
            }
        }
        let sortedFiltered = searched.sorted { $0.effectiveSortTime > $1.effectiveSortTime }

        let built = DerivedTicketCache(
            monthScoped: monthList,
            statusScoped: statusList,
            filtered: sortedFiltered,
            allCount: monthList.count,
            openCount: openCnt,
            closedCount: closedCnt,
            appCount: appCnt,
            emailCount: emailCnt,
            zaloCount: zaloCnt,
            deptCount: deptCnt,
            returnedCount: retCnt
        )
        derivedCache = built
        return built
    }

    // MARK: - MONTH-SCOPED TICKETS (Mặc định: Tháng hiện tại + luôn giữ toàn bộ phiếu Đang mở tồn từ tháng trước)
    public var monthScopedTickets: [SupportTicket] { resolveDerivedCache().monthScoped }

    private var statusScopedTickets: [SupportTicket] { resolveDerivedCache().statusScoped }

    // MARK: - TAB COUNTS (3 TABS: ALL, OPEN, CLOSED)
    public var allCount: Int { resolveDerivedCache().allCount }
    public var statusScopedCount: Int { resolveDerivedCache().statusScoped.count }
    public var openCount: Int { resolveDerivedCache().openCount }
    public var closedCount: Int { resolveDerivedCache().closedCount }

    public func isEmailTicket(_ t: SupportTicket) -> Bool {
        t.source.uppercased() == "EMAIL" || t.externalSenderId.contains("@")
    }

    public func isZaloTicket(_ t: SupportTicket) -> Bool {
        t.source.uppercased() == "ZALO" || t.externalChannelName.localizedCaseInsensitiveContains("zalo")
    }

    public func isDeptTicket(_ t: SupportTicket) -> Bool {
        if isEmailTicket(t) || isZaloTicket(t) { return false }
        return t.scope.uppercased() == "DEPARTMENT" ||
            t.source.uppercased() == "DEPARTMENT" ||
            t.isSpecialistAssigned ||
            t.assignedRole.uppercased() == "SPECIALIST" ||
            t.assignedDepartmentId.uppercased().hasPrefix("TO_") ||
            t.assignedDepartmentName.localizedCaseInsensitiveContains("ứng dụng") ||
            t.assignedDepartmentName.localizedCaseInsensitiveContains("nghiệp vụ") ||
            t.subject.localizedCaseInsensitiveContains("kênh phòng ban")
    }

    public var appCount: Int { resolveDerivedCache().appCount }
    public var emailCount: Int { resolveDerivedCache().emailCount }
    public var zaloCount: Int { resolveDerivedCache().zaloCount }
    public var deptCount: Int { resolveDerivedCache().deptCount }
    public var returnedCount: Int { resolveDerivedCache().returnedCount }

    // MARK: - FILTERED TICKETS BY STATUS, CHANNEL & SEARCH
    public var filteredTickets: [SupportTicket] { resolveDerivedCache().filtered }

    // MARK: - DATE GROUPING HELPER (ĐƯỢC CACHE THEO KEY ĐỂ KHÔNG TÍNH LẠI MỖI FRAME SWIFTUI)
    private var groupedTicketsCacheKey: String = ""
    private var groupedTicketsCacheValue: [(dateGroup: String, tickets: [SupportTicket])] = []

    public func groupedTicketsByDate() -> [(dateGroup: String, tickets: [SupportTicket])] {
        let items = filteredTickets
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let cacheKey = "\(ticketsRevision)|\(items.count)|\(items.first?.id ?? "")|\(items.last?.id ?? "")|\(Int(today.timeIntervalSince1970))"
        if cacheKey == groupedTicketsCacheKey {
            return groupedTicketsCacheValue
        }

        let yesterday = cal.date(byAdding: .day, value: -1, to: today)!

        let grouped = Dictionary(grouping: items) { ticket -> String in
            let tDate = Date(timeIntervalSince1970: Double(ticket.effectiveSortTime) / 1000.0)
            let startOfTDate = cal.startOfDay(for: tDate)

            if startOfTDate == today {
                return "Hôm nay"
            } else if startOfTDate == yesterday {
                return "Hôm qua"
            } else {
                return Self.vnDayFormatter.string(from: tDate)
            }
        }

        // Sort keys by newest ticket timestamp in each group (tránh gọi DateFormatter.date(from:) trong comparator)
        let sortedKeys = grouped.keys.sorted { k1, k2 in
            if k1 == "Hôm nay" { return true }
            if k2 == "Hôm nay" { return false }
            if k1 == "Hôm qua" { return true }
            if k2 == "Hôm qua" { return false }
            let t1 = grouped[k1]?.first?.effectiveSortTime ?? 0
            let t2 = grouped[k2]?.first?.effectiveSortTime ?? 0
            return t1 > t2
        }

        let result = sortedKeys.map { key in
            let sortedInGroup = (grouped[key] ?? []).sorted { $0.createdAt > $1.createdAt }
            return (dateGroup: key, tickets: sortedInGroup)
        }
        groupedTicketsCacheKey = cacheKey
        groupedTicketsCacheValue = result
        return result
    }

    // MARK: - REAL-TIME TICKET AUTO POLLING (TỐI ƯU HÓA TIẾT KIỆM BỘ ĐỌC & PIN)
    private var pollingDispatchSource: DispatchSourceTimer?
    private var isFetchingSilent: Bool = false
    private var silentFetchTask: Task<Void, Never>? = nil
    private var lastSilentFetchCompletedAt: Date = .distantPast

    public func startAutoPolling(interval: TimeInterval = 60.0) {
        stopAutoPolling()

        // Sử dụng DispatchSourceTimer trên background queue với tần suất vừa phải (60s) khi người dùng đang mở App
        let queue = DispatchQueue.global(qos: .utility)
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + interval, repeating: interval, leeway: .seconds(2))
        timer.setEventHandler { [weak self] in
            Task { @MainActor [weak self] in
                self?.fetchTicketsSilent()
                self?.refreshAllConfigs()
            }
        }
        timer.resume()
        self.pollingDispatchSource = timer
    }

    public func stopAutoPolling() {
        pollingDispatchSource?.cancel()
        pollingDispatchSource = nil
        bgPollingRenewalTask?.cancel()
        bgPollingRenewalTask = nil
        if bgPollingTaskId != .invalid {
            UIApplication.shared.endBackgroundTask(bgPollingTaskId)
            bgPollingTaskId = .invalid
        }
    }

    public func fetchTicketsSilent(force: Bool = false) {
        guard !companyId.isEmpty, !isFetchingSilent else { return }
        if !force && Date().timeIntervalSince(lastSilentFetchCompletedAt) < 3.0 { return }
        isFetchingSilent = true
        let needBgTask = UIApplication.shared.applicationState == .background
        var bgTask: UIBackgroundTaskIdentifier = .invalid
        if needBgTask {
            bgTask = UIApplication.shared.beginBackgroundTask(withName: "QLTB_SilentFetch") {
                if bgTask != .invalid {
                    UIApplication.shared.endBackgroundTask(bgTask)
                    bgTask = .invalid
                }
            }
        }
        silentFetchTask?.cancel()
        silentFetchTask = Task { [weak self] in
            defer {
                if let self = self {
                    self.isFetchingSilent = false
                    self.lastSilentFetchCompletedAt = Date()
                }
                if bgTask != .invalid {
                    UIApplication.shared.endBackgroundTask(bgTask)
                    bgTask = .invalid
                }
            }
            await self?.executeFetchTickets(showSpinner: false)
        }
    }

    // MARK: - GIỮ TRẠNG THÁI KHI APP CHẠY NỀN (TIẾT KIỆM TỐI ĐA BỘ ĐỌC VÀ PIN)
    private var bgPollingTaskId: UIBackgroundTaskIdentifier = .invalid
    private var bgPollingRenewalTask: Task<Void, Never>?

    public func keepPollingInBackground() {
        // Khi app xuống nền (Background), dừng triệt để polling, hủy tác vụ đang treo trên socket cũ và tắt audio keep-alive
        // Nhiệm vụ đánh thức khi có vé mới được bàn giao 100% cho Apple Push Notification (APNs/FCM)
        stopAutoPolling()
        silentFetchTask?.cancel()
        silentFetchTask = nil
        isFetchingSilent = false
        sseConfigDebounceTask?.cancel()
        sseConfigDebounceTask = nil
        sseTicketsDebounceTask?.cancel()
        sseTicketsDebounceTask = nil
        BackgroundKeepAliveService.shared.stop()
        if bgPollingTaskId != .invalid {
            UIApplication.shared.endBackgroundTask(bgPollingTaskId)
            bgPollingTaskId = .invalid
        }
        bgPollingRenewalTask?.cancel()
    }

    // MARK: - FETCH ALL TICKETS (FIRESTORE RUN QUERY & DIRECT FALLBACK)
    public func fetchTickets() {
        guard !companyId.isEmpty else { return }
        Task {
            await self.executeFetchTickets(showSpinner: true)
        }
    }

    /// Tải vé ngầm tự động (dùng chung khóa isFetchingSilent chống chồng chéo)
    public func fetchTicketsSilently() {
        fetchTicketsSilent()
    }


    private func executeFetchTickets(showSpinner: Bool) async {
        if showSpinner {
            await MainActor.run {
                self.isLoading = true
                self.errorMessage = nil
            }
        }

        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp):runQuery"
        guard let url = URL(string: urlStr) else {
            if showSpinner {
                await MainActor.run { self.isLoading = false }
            }
            return
        }

        let queryLimit = 500
        let queryPayload: [String: Any] = [
            "structuredQuery": [
                "from": [["collectionId": "support_tickets"]],
                "orderBy": [
                    ["field": ["fieldPath": "createdAt"], "direction": "DESCENDING"]
                ],
                "limit": queryLimit
            ]
        ]

        guard let bodyData = try? JSONSerialization.data(withJSONObject: queryPayload) else {
            if showSpinner {
                await MainActor.run { self.isLoading = false }
            }
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        if !idToken.isEmpty {
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = bodyData

        let activeMonth = self.selectedMonthKey
        let incParam = (activeMonth == Self.currentVnMonthString()) ? "1" : "0"
        let currentToken = self.idToken
        let existingTicketsSnap = showSpinner ? [] : self.rawTickets

        // Đẩy toàn bộ HTTP decode + JSON parsing + dựng SupportTicket + sort + kiểm tra thay đổi ra luồng nền (không bao giờ block Main Thread)
        let fetchOutcome: (ok: Bool, mergedTickets: [SupportTicket], hasChanged: Bool) = await Task.detached(priority: .userInitiated) {
            var docList: [[String: Any]]? = nil

            // Ưu tiên truy vấn SQL trực tiếp theo tháng (month=YYYY-MM&includeOpen=1|0) — parse trực tiếp 1 lần duy nhất
            if activeMonth != "ALL", activeMonth.range(of: #"^\d{4}-\d{2}$"#, options: .regularExpression) != nil {
                let monthUrlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/support_tickets?pageSize=1500&month=\(activeMonth)&includeOpen=\(incParam)"
                if let monthUrl = URL(string: monthUrlStr) {
                    var monthReq = URLRequest(url: monthUrl)
                    if !currentToken.isEmpty {
                        monthReq.setValue("Bearer \(currentToken)", forHTTPHeaderField: "Authorization")
                    }
                    if let (mData, mHttp) = await DatabaseHelper.executeSafeRequest(monthReq),
                       mHttp.statusCode == 200,
                       let json = try? JSONSerialization.jsonObject(with: mData) as? [String: Any],
                       let docs = json["documents"] as? [[String: Any]] {
                        docList = docs
                    }
                }
            }

            if docList == nil, let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(request),
               httpResponse.statusCode == 200,
               let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                docList = arr.compactMap { $0["document"] as? [String: Any] }
            }

            // Fallback: document listing
            if docList == nil {
                let listUrlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/support_tickets?pageSize=500"
                if let listUrl = URL(string: listUrlStr) {
                    var listReq = URLRequest(url: listUrl)
                    if !currentToken.isEmpty {
                        listReq.setValue("Bearer \(currentToken)", forHTTPHeaderField: "Authorization")
                    }
                    if let (lData, lHttp) = await DatabaseHelper.executeSafeRequest(listReq),
                       lHttp.statusCode == 200,
                       let json = try? JSONSerialization.jsonObject(with: lData) as? [String: Any],
                       let docs = json["documents"] as? [[String: Any]] {
                        docList = docs
                    }
                }
            }

            guard let documents = docList else {
                return (false, [], false)
            }

            let parsed: [SupportTicket] = documents.compactMap { doc in
                guard let name = doc["name"] as? String,
                      let fields = doc["fields"] as? [String: Any] else { return nil }
                let id = name.components(separatedBy: "/").last ?? ""

                let ackBool = DatabaseHelper.getBool(fields["isAcknowledged"] as? [String: Any]) || DatabaseHelper.getBool(fields["acknowledged"] as? [String: Any])
                let ackAt = DatabaseHelper.getInt64(fields["acknowledgedAt"] as? [String: Any])
                let ackBy = DatabaseHelper.getString(fields["acknowledgedBy"] as? [String: Any])
                let ackByName = DatabaseHelper.getString(fields["acknowledgedByName"] as? [String: Any])
                let hdAckAt = DatabaseHelper.getInt64(fields["helpdeskAcknowledgedAt"] as? [String: Any])
                let hdAckBy = DatabaseHelper.getString(fields["helpdeskAcknowledgedBy"] as? [String: Any])
                let rawMethod = DatabaseHelper.getString(fields["handlingMethod"] as? [String: Any])
                let rawStatus = DatabaseHelper.getString(fields["status"] as? [String: Any]).uppercased()
                let ack = ackBool || ackAt > 0 || !ackBy.isEmpty || !rawMethod.isEmpty || ["PROCESSING", "IN_PROGRESS", "RESOLVED", "CLOSED"].contains(rawStatus)

                // Parse attachments if any
                var attachmentsList: [AttachmentItem] = []
                if let attArray = (fields["attachments"] as? [String: Any])?["arrayValue"] as? [String: Any],
                   let values = attArray["values"] as? [[String: Any]] {
                    for (i, v) in values.enumerated() {
                        if let mMap = v["mapValue"] as? [String: Any], let mFields = mMap["fields"] as? [String: Any] {
                            let aId = DatabaseHelper.getString(mFields["id"] as? [String: Any])
                            let aName = DatabaseHelper.getString(mFields["name"] as? [String: Any])
                            let aUrl = DatabaseHelper.getString(mFields["url"] as? [String: Any])
                            let aSize = DatabaseHelper.getInt64(mFields["size"] as? [String: Any])
                            let aType = DatabaseHelper.getString(mFields["type"] as? [String: Any])
                            let aScanStatus = DatabaseHelper.getString(mFields["scanStatus"] as? [String: Any])
                            let aScanResult = DatabaseHelper.getString(mFields["scanResult"] as? [String: Any])
                            if !aUrl.isEmpty {
                                attachmentsList.append(
                                    AttachmentItem(
                                        id: aId.isEmpty ? "att_\(i)" : aId,
                                        name: aName.isEmpty ? "file" : aName,
                                        url: aUrl,
                                        size: aSize,
                                        type: aType.isEmpty ? "other" : aType,
                                        scanStatus: aScanStatus.isEmpty ? "CLEAN" : aScanStatus,
                                        scanResult: aScanResult
                                    )
                                )
                            }
                        } else {
                            let s = DatabaseHelper.getString(v["stringValue"] as? [String: Any] ?? v)
                            if !s.isEmpty {
                                attachmentsList.append(AttachmentItem(id: "att_\(i)", name: "Tệp đính kèm", url: s, type: "image"))
                            }
                        }
                    }
                }
                if attachmentsList.isEmpty {
                    let imgList = DatabaseHelper.getStringArray(fields["images"] as? [String: Any])
                    for (i, url) in imgList.enumerated() {
                        if !url.isEmpty {
                            attachmentsList.append(AttachmentItem(id: "img_\(i)", name: "Ảnh sự cố ban đầu", url: url, type: "image"))
                        }
                    }
                }

                // Parse tracking if any
                var parsedTracking: TicketTracking? = nil
                if let tMap = fields["tracking"] as? [String: Any], let tFields = (tMap["mapValue"] as? [String: Any])?["fields"] as? [String: Any] {
                    var routeCoords: [[Double]] = []
                    if let rArr = (tFields["routeCoordinates"] as? [String: Any])?["arrayValue"] as? [String: Any],
                       let rVals = rArr["values"] as? [[String: Any]] {
                        for v in rVals {
                            if let vm = (v["mapValue"] as? [String: Any])?["fields"] as? [String: Any] {
                                let lat = DatabaseHelper.getDouble(vm["lat"] as? [String: Any])
                                let lng = DatabaseHelper.getDouble(vm["lng"] as? [String: Any])
                                if lat != 0 && lng != 0 {
                                    routeCoords.append([lat, lng])
                                }
                            }
                        }
                    }
                    var trailPts: [[Double]] = []
                    if let tpArr = (tFields["trailPoints"] as? [String: Any])?["arrayValue"] as? [String: Any],
                       let tpVals = tpArr["values"] as? [[String: Any]] {
                        for v in tpVals {
                            if let vm = (v["mapValue"] as? [String: Any])?["fields"] as? [String: Any] {
                                let lat = DatabaseHelper.getDouble(vm["lat"] as? [String: Any])
                                let lng = DatabaseHelper.getDouble(vm["lng"] as? [String: Any])
                                if lat != 0 && lng != 0 { trailPts.append([lat, lng]) }
                            }
                        }
                    }
                    parsedTracking = TicketTracking(
                        ticketId: DatabaseHelper.getString(tFields["ticketId"] as? [String: Any]),
                        technicianEmail: DatabaseHelper.getString(tFields["technicianEmail"] as? [String: Any]),
                        technicianName: DatabaseHelper.getString(tFields["technicianName"] as? [String: Any]),
                        technicianPhone: DatabaseHelper.getString(tFields["technicianPhone"] as? [String: Any]),
                        currentLat: DatabaseHelper.getDouble(tFields["currentLat"] as? [String: Any]),
                        currentLng: DatabaseHelper.getDouble(tFields["currentLng"] as? [String: Any]),
                        speedKmh: Float(DatabaseHelper.getDouble(tFields["speedKmh"] as? [String: Any])),
                        heading: Float(DatabaseHelper.getDouble(tFields["heading"] as? [String: Any])),
                        startLat: DatabaseHelper.getDouble(tFields["startLat"] as? [String: Any]),
                        startLng: DatabaseHelper.getDouble(tFields["startLng"] as? [String: Any]),
                        startAddress: DatabaseHelper.getString(tFields["startAddress"] as? [String: Any]),
                        startName: DatabaseHelper.getString(tFields["startName"] as? [String: Any]),
                        destLat: DatabaseHelper.getDouble(tFields["destLat"] as? [String: Any]),
                        destLng: DatabaseHelper.getDouble(tFields["destLng"] as? [String: Any]),
                        destAddress: DatabaseHelper.getString(tFields["destAddress"] as? [String: Any]),
                        destName: DatabaseHelper.getString(tFields["destName"] as? [String: Any]),
                        distanceKm: DatabaseHelper.getDouble(tFields["distanceKm"] as? [String: Any]),
                        initialDistanceKm: DatabaseHelper.getDouble(tFields["initialDistanceKm"] as? [String: Any]),
                        traveledDistanceKm: DatabaseHelper.getDouble(tFields["traveledDistanceKm"] as? [String: Any]),
                        etaMinutes: DatabaseHelper.getInt(tFields["etaMinutes"] as? [String: Any]),
                        status: DatabaseHelper.getString(tFields["status"] as? [String: Any]),
                        lastUpdatedAt: DatabaseHelper.getInt64(tFields["lastUpdatedAt"] as? [String: Any]),
                        isGpsLost: DatabaseHelper.getBool(tFields["isGpsLost"] as? [String: Any]),
                        lastGpsLostAt: DatabaseHelper.getInt64(tFields["lastGpsLostAt"] as? [String: Any]),
                        isArrivedVerified: DatabaseHelper.getBool(tFields["isArrivedVerified"] as? [String: Any]),
                        cancelledBy: DatabaseHelper.getString(tFields["cancelledBy"] as? [String: Any]),
                        cancelReason: DatabaseHelper.getString(tFields["cancelReason"] as? [String: Any]),
                        cancelledAt: DatabaseHelper.getInt64(tFields["cancelledAt"] as? [String: Any]),
                        routeCoordinates: routeCoords,
                        trailPoints: trailPts
                    )
                }

                // Parse coTechnicians if any
                var parsedCoTechs: [CoTechnician] = []
                if let coArr = (fields["coTechnicians"] as? [String: Any])?["arrayValue"] as? [String: Any],
                   let coVals = coArr["values"] as? [[String: Any]] {
                    for cv in coVals {
                        if let cm = (cv["mapValue"] as? [String: Any])?["fields"] as? [String: Any] {
                            let email = DatabaseHelper.getString(cm["email"] as? [String: Any])
                            if !email.isEmpty {
                                parsedCoTechs.append(CoTechnician(
                                    email: email,
                                    name: DatabaseHelper.getString(cm["name"] as? [String: Any]),
                                    phone: DatabaseHelper.getString(cm["phone"] as? [String: Any]),
                                    role: DatabaseHelper.getString(cm["role"] as? [String: Any]),
                                    assignedAt: DatabaseHelper.getInt64(cm["assignedAt"] as? [String: Any]),
                                    assignedBy: DatabaseHelper.getString(cm["assignedBy"] as? [String: Any]),
                                    isAcknowledged: DatabaseHelper.getBool(cm["isAcknowledged"] as? [String: Any]),
                                    acknowledgedAt: DatabaseHelper.getInt64(cm["acknowledgedAt"] as? [String: Any])
                                ))
                            }
                        }
                    }
                }

                // Parse collaboratorTrackings if any
                var parsedCollabs: [String: TicketTracking] = [:]
                if let cMap = (fields["collaboratorTrackings"] as? [String: Any])?["mapValue"] as? [String: Any],
                   let cFields = cMap["fields"] as? [String: Any] {
                    for (k, v) in cFields {
                        if let vm = (v as? [String: Any])?["mapValue"] as? [String: Any],
                           let vFields = vm["fields"] as? [String: Any] {
                            var cRouteCoords: [[Double]] = []
                            if let rArr = (vFields["routeCoordinates"] as? [String: Any])?["arrayValue"] as? [String: Any],
                               let rVals = rArr["values"] as? [[String: Any]] {
                                for rv in rVals {
                                    if let rm = (rv["mapValue"] as? [String: Any])?["fields"] as? [String: Any] {
                                        let lat = DatabaseHelper.getDouble(rm["lat"] as? [String: Any])
                                        let lng = DatabaseHelper.getDouble(rm["lng"] as? [String: Any])
                                        if lat != 0 && lng != 0 {
                                            cRouteCoords.append([lat, lng])
                                        }
                                    }
                                }
                            }

                            var cTrailPts: [[Double]] = []
                            if let tpArr = (vFields["trailPoints"] as? [String: Any])?["arrayValue"] as? [String: Any],
                               let tpVals = tpArr["values"] as? [[String: Any]] {
                                for rv in tpVals {
                                    if let rm = (rv["mapValue"] as? [String: Any])?["fields"] as? [String: Any] {
                                        let lat = DatabaseHelper.getDouble(rm["lat"] as? [String: Any])
                                        let lng = DatabaseHelper.getDouble(rm["lng"] as? [String: Any])
                                        if lat != 0 && lng != 0 { cTrailPts.append([lat, lng]) }
                                    }
                                }
                            }

                            parsedCollabs[k] = TicketTracking(
                                ticketId: DatabaseHelper.getString(vFields["ticketId"] as? [String: Any]),
                                technicianEmail: DatabaseHelper.getString(vFields["technicianEmail"] as? [String: Any]),
                                technicianName: DatabaseHelper.getString(vFields["technicianName"] as? [String: Any]),
                                technicianPhone: DatabaseHelper.getString(vFields["technicianPhone"] as? [String: Any]),
                                currentLat: DatabaseHelper.getDouble(vFields["currentLat"] as? [String: Any]),
                                currentLng: DatabaseHelper.getDouble(vFields["currentLng"] as? [String: Any]),
                                speedKmh: Float(DatabaseHelper.getDouble(vFields["speedKmh"] as? [String: Any])),
                                heading: Float(DatabaseHelper.getDouble(vFields["heading"] as? [String: Any])),
                                startLat: DatabaseHelper.getDouble(vFields["startLat"] as? [String: Any]),
                                startLng: DatabaseHelper.getDouble(vFields["startLng"] as? [String: Any]),
                                startAddress: DatabaseHelper.getString(vFields["startAddress"] as? [String: Any]),
                                startName: DatabaseHelper.getString(vFields["startName"] as? [String: Any]),
                                destLat: DatabaseHelper.getDouble(vFields["destLat"] as? [String: Any]),
                                destLng: DatabaseHelper.getDouble(vFields["destLng"] as? [String: Any]),
                                destAddress: DatabaseHelper.getString(vFields["destAddress"] as? [String: Any]),
                                destName: DatabaseHelper.getString(vFields["destName"] as? [String: Any]),
                                distanceKm: DatabaseHelper.getDouble(vFields["distanceKm"] as? [String: Any]),
                                initialDistanceKm: DatabaseHelper.getDouble(vFields["initialDistanceKm"] as? [String: Any]),
                                traveledDistanceKm: DatabaseHelper.getDouble(vFields["traveledDistanceKm"] as? [String: Any]),
                                etaMinutes: DatabaseHelper.getInt(vFields["etaMinutes"] as? [String: Any]),
                                status: DatabaseHelper.getString(vFields["status"] as? [String: Any]),
                                lastUpdatedAt: DatabaseHelper.getInt64(vFields["lastUpdatedAt"] as? [String: Any]),
                                isGpsLost: DatabaseHelper.getBool(vFields["isGpsLost"] as? [String: Any]),
                                lastGpsLostAt: DatabaseHelper.getInt64(vFields["lastGpsLostAt"] as? [String: Any]),
                                isArrivedVerified: DatabaseHelper.getBool(vFields["isArrivedVerified"] as? [String: Any]),
                                cancelledBy: DatabaseHelper.getString(vFields["cancelledBy"] as? [String: Any]),
                                cancelReason: DatabaseHelper.getString(vFields["cancelReason"] as? [String: Any]),
                                cancelledAt: DatabaseHelper.getInt64(vFields["cancelledAt"] as? [String: Any]),
                                routeCoordinates: cRouteCoords,
                                trailPoints: cTrailPts
                            )
                        }
                    }
                }

                // Parse handoverHistory if any
                var parsedHandoverHistory: [HandoverRecord] = []
                if let hoArr = (fields["handoverHistory"] as? [String: Any])?["arrayValue"] as? [String: Any],
                   let hoVals = hoArr["values"] as? [[String: Any]] {
                    for hv in hoVals {
                        if let hm = (hv["mapValue"] as? [String: Any])?["fields"] as? [String: Any] {
                            let handoverId = DatabaseHelper.getString(hm["handoverId"] as? [String: Any])
                            let fromEmail = DatabaseHelper.getString(hm["fromEmail"] as? [String: Any])
                            let fromName = DatabaseHelper.getString(hm["fromName"] as? [String: Any])
                            let fromTitle = DatabaseHelper.getString(hm["fromTitle"] as? [String: Any])
                            let toType = DatabaseHelper.getString(hm["toType"] as? [String: Any])
                            let toEmail = DatabaseHelper.getString(hm["toEmail"] as? [String: Any])
                            let toName = DatabaseHelper.getString(hm["toName"] as? [String: Any])
                            let toTitle = DatabaseHelper.getString(hm["toTitle"] as? [String: Any])
                            let toCluster = DatabaseHelper.getString(hm["toCluster"] as? [String: Any])
                            let reason = DatabaseHelper.getString(hm["reason"] as? [String: Any])
                            let timestamp = DatabaseHelper.getInt64(hm["timestamp"] as? [String: Any])

                            parsedHandoverHistory.append(HandoverRecord(
                                handoverId: handoverId.isEmpty ? UUID().uuidString : handoverId,
                                fromEmail: fromEmail,
                                fromName: fromName,
                                fromTitle: fromTitle.isEmpty ? "KTV" : fromTitle,
                                toType: toType,
                                toEmail: toEmail,
                                toName: toName,
                                toTitle: toTitle.isEmpty ? "KTV" : toTitle,
                                toCluster: toCluster,
                                reason: reason,
                                timestamp: timestamp
                            ))
                        }
                    }
                }

                var parsedInitMsg = DatabaseHelper.getString(fields["initialMessage"] as? [String: Any])
                if parsedInitMsg.isEmpty {
                    parsedInitMsg = DatabaseHelper.getString(fields["description"] as? [String: Any])
                }
                if parsedInitMsg.isEmpty {
                    parsedInitMsg = DatabaseHelper.getString(fields["moTa"] as? [String: Any])
                }
                if parsedInitMsg.isEmpty {
                    parsedInitMsg = DatabaseHelper.getString(fields["content"] as? [String: Any])
                }

                return SupportTicket(
                    id: id,
                    ticketCode: DatabaseHelper.getString(fields["ticketCode"] as? [String: Any]),
                    creatorEmail: DatabaseHelper.getString(fields["creatorEmail"] as? [String: Any]),
                    creatorName: DatabaseHelper.getString(fields["creatorName"] as? [String: Any]),
                    creatorPhone: DatabaseHelper.getString(fields["creatorPhone"] as? [String: Any]),
                    creatorUserId: DatabaseHelper.getString(fields["creatorUserId"] as? [String: Any]),
                    creatorLat: DatabaseHelper.getDouble(fields["creatorLat"] as? [String: Any]),
                    creatorLng: DatabaseHelper.getDouble(fields["creatorLng"] as? [String: Any]),
                    creatorAddress: DatabaseHelper.getString(fields["creatorAddress"] as? [String: Any]),
                    subject: DatabaseHelper.getString(fields["subject"] as? [String: Any]),
                    status: DatabaseHelper.getString(fields["status"] as? [String: Any]),
                    category: DatabaseHelper.getString(fields["category"] as? [String: Any]),
                    priority: DatabaseHelper.getString(fields["priority"] as? [String: Any]),
                    assetId: DatabaseHelper.getString(fields["assetId"] as? [String: Any]),
                    assetName: DatabaseHelper.getString(fields["assetName"] as? [String: Any]),
                    images: DatabaseHelper.getStringArray(fields["images"] as? [String: Any]),
                    attachments: attachmentsList,
                    createdAt: DatabaseHelper.getInt64(fields["createdAt"] as? [String: Any]),
                    lastMessage: DatabaseHelper.getString(fields["lastMessage"] as? [String: Any]),
                    lastMessageAt: DatabaseHelper.getInt64(fields["lastMessageAt"] as? [String: Any]),
                    companyId: DatabaseHelper.getString(fields["companyId"] as? [String: Any]),
                    departmentId: DatabaseHelper.getString(fields["departmentId"] as? [String: Any]),
                    donVi: DatabaseHelper.getString(fields["donVi"] as? [String: Any]),
                    initialMessage: parsedInitMsg,
                    emailBodyHtml: DatabaseHelper.getString(fields["emailBodyHtml"] as? [String: Any]),
                    rating: DatabaseHelper.getInt(fields["rating"] as? [String: Any]),
                    feedback: DatabaseHelper.getString(fields["feedback"] as? [String: Any]),
                    feedbackAt: DatabaseHelper.getInt64(fields["feedbackAt"] as? [String: Any]),
                    parentTicketId: DatabaseHelper.getString(fields["parentTicketId"] as? [String: Any]),
                    assignedTo: DatabaseHelper.getString(fields["assignedTo"] as? [String: Any]),
                    assignedDepartmentId: DatabaseHelper.getString(fields["assignedDepartmentId"] as? [String: Any]),
                    assignedDepartmentName: DatabaseHelper.getString(fields["assignedDepartmentName"] as? [String: Any]),
                    assignedToEmail: DatabaseHelper.getString(fields["assignedToEmail"] as? [String: Any]),
                    assignedToName: DatabaseHelper.getString(fields["assignedToName"] as? [String: Any]),
                    assignedCluster: DatabaseHelper.getString(fields["assignedCluster"] as? [String: Any]),
                    assignedRegion: DatabaseHelper.getString(fields["assignedRegion"] as? [String: Any]),
                    assignedByEmail: DatabaseHelper.getString(fields["assignedByEmail"] as? [String: Any]),
                    assignedAt: DatabaseHelper.getInt64(fields["assignedAt"] as? [String: Any]),
                    dispatchNote: DatabaseHelper.getString(fields["dispatchNote"] as? [String: Any]),
                    handlingMethod: DatabaseHelper.getString(fields["handlingMethod"] as? [String: Any]),
                    handlingMethodUpdatedAt: DatabaseHelper.getInt64(fields["handlingMethodUpdatedAt"] as? [String: Any]),
                    coTechnicians: parsedCoTechs,
                    tracking: parsedTracking,
                    collaboratorTrackings: parsedCollabs,
                    isAcknowledged: ack,
                    acknowledgedAt: ackAt,
                    acknowledgedBy: ackBy,
                    acknowledgedByName: ackByName,
                    helpdeskAcknowledgedAt: hdAckAt,
                    helpdeskAcknowledgedBy: hdAckBy,
                    resolvedAt: DatabaseHelper.getInt64(fields["resolvedAt"] as? [String: Any]),
                    resolvedBy: DatabaseHelper.getString(fields["resolvedBy"] as? [String: Any]),
                    resolvedByName: DatabaseHelper.getString(fields["resolvedByName"] as? [String: Any]),
                    resolutionNote: DatabaseHelper.getString(fields["resolutionNote"] as? [String: Any]),
                    resolvedReason: DatabaseHelper.getString(fields["resolvedReason"] as? [String: Any]),
                    closedAt: DatabaseHelper.getInt64(fields["closedAt"] as? [String: Any]),
                    closedByEmail: DatabaseHelper.getString(fields["closedByEmail"] as? [String: Any]),
                    closedByName: DatabaseHelper.getString(fields["closedByName"] as? [String: Any]),
                    ratingResponse: DatabaseHelper.getInt(fields["ratingResponse"] as? [String: Any]),
                    ratingResolve: DatabaseHelper.getInt(fields["ratingResolve"] as? [String: Any]),
                    ratingAttitude: DatabaseHelper.getInt(fields["ratingAttitude"] as? [String: Any]),
                    ratingQuality: DatabaseHelper.getInt(fields["ratingQuality"] as? [String: Any]),
                    ratingRequested: DatabaseHelper.getBool(fields["ratingRequested"] as? [String: Any]),
                    ratingRequestedAt: DatabaseHelper.getInt64(fields["ratingRequestedAt"] as? [String: Any]),
                    ratingEmailSent: DatabaseHelper.getBool(fields["ratingEmailSent"] as? [String: Any]),
                    ratingEmailSentAt: DatabaseHelper.getInt64(fields["ratingEmailSentAt"] as? [String: Any]),
                    isAutoRated: DatabaseHelper.getBool(fields["isAutoRated"] as? [String: Any]),
                    reopenCount: DatabaseHelper.getInt(fields["reopenCount"] as? [String: Any]),
                    isQualityPassed: fields["isQualityPassed"] != nil ? DatabaseHelper.getBool(fields["isQualityPassed"] as? [String: Any]) : true,
                    source: DatabaseHelper.getString(fields["source"] as? [String: Any]),
                    externalSenderId: DatabaseHelper.getString(fields["externalSenderId"] as? [String: Any]),
                    externalThreadId: DatabaseHelper.getString(fields["externalThreadId"] as? [String: Any]),
                    externalChannelName: DatabaseHelper.getString(fields["externalChannelName"] as? [String: Any]),
                    isInvalid: DatabaseHelper.getBool(fields["isInvalid"] as? [String: Any]),
                    invalidReason: DatabaseHelper.getString(fields["invalidReason"] as? [String: Any]),
                    previousRating: DatabaseHelper.getInt(fields["previousRating"] as? [String: Any]),
                    previousFeedback: DatabaseHelper.getString(fields["previousFeedback"] as? [String: Any]),
                    isObjectiveExclusion: DatabaseHelper.getBool(fields["isObjectiveExclusion"] as? [String: Any]),
                    objectiveExclusionReason: DatabaseHelper.getString(fields["objectiveExclusionReason"] as? [String: Any]),
                    reopenedAt: DatabaseHelper.getInt64(fields["reopenedAt"] as? [String: Any]),
                    reopenedByEmail: DatabaseHelper.getString(fields["reopenedByEmail"] as? [String: Any]),
                    reopenedByName: DatabaseHelper.getString(fields["reopenedByName"] as? [String: Any]),
                    reopenReason: DatabaseHelper.getString(fields["reopenReason"] as? [String: Any]),
                    handoverHistory: parsedHandoverHistory,
                    lastHandoverType: DatabaseHelper.getString(fields["lastHandoverType"] as? [String: Any]),
                    lastHandoverFromName: DatabaseHelper.getString(fields["lastHandoverFromName"] as? [String: Any]),
                    lastHandoverFromCluster: DatabaseHelper.getString(fields["lastHandoverFromCluster"] as? [String: Any]),
                    lastHandoverFromTeamId: DatabaseHelper.getString(fields["lastHandoverFromTeamId"] as? [String: Any]),
                    lastHandoverFromTeamName: DatabaseHelper.getString(fields["lastHandoverFromTeamName"] as? [String: Any]),
                    lastHandoverFromIsLeader: DatabaseHelper.getBool(fields["lastHandoverFromIsLeader"] as? [String: Any]),
                    lastHandoverFromIsSpecialist: DatabaseHelper.getBool(fields["lastHandoverFromIsSpecialist"] as? [String: Any]),
                    lastHandoverToIsLeader: DatabaseHelper.getBool(fields["lastHandoverToIsLeader"] as? [String: Any]),
                    lastHandoverReason: DatabaseHelper.getString(fields["lastHandoverReason"] as? [String: Any]),
                    lastHandoverAt: DatabaseHelper.getInt64(fields["lastHandoverAt"] as? [String: Any]),
                    returnedFromTeamIds: DatabaseHelper.getStringArray(fields["returnedFromTeamIds"] as? [String: Any]),
                    escalationHandedBackToHelpdesk: DatabaseHelper.getBool(fields["escalationHandedBackToHelpdesk"] as? [String: Any]),
                    returnedToHelpdesk: DatabaseHelper.getBool(fields["returnedToHelpdesk"] as? [String: Any]),
                    assignedApplication: DatabaseHelper.getString(fields["assignedApplication"] as? [String: Any]),
            assignedGroupEmails: DatabaseHelper.getStringArray(fields["assignedGroupEmails"] as? [String: Any]),
            assignedGroupLeaderEmail: DatabaseHelper.getString(fields["assignedGroupLeaderEmail"] as? [String: Any]),
                    assignedRole: DatabaseHelper.getString(fields["assignedRole"] as? [String: Any]),
                    scope: DatabaseHelper.getString(fields["scope"] as? [String: Any]),
                    toNghiepVu: DatabaseHelper.getString(fields["toNghiepVu"] as? [String: Any]),
                    messageCount: {
                        let c = DatabaseHelper.getInt(fields["messageCount"] as? [String: Any])
                        return c > 0 ? c : 1
                    }(),
                    hasNewReply: DatabaseHelper.getBool(fields["hasNewReply"] as? [String: Any]),
                    isThreadActive: DatabaseHelper.getBool(fields["isThreadActive"] as? [String: Any]),
                    lastSenderName: DatabaseHelper.getString(fields["lastSenderName"] as? [String: Any]),
                    lastSenderEmail: DatabaseHelper.getString(fields["lastSenderEmail"] as? [String: Any]),
                    conversationId: DatabaseHelper.getString(fields["conversationId"] as? [String: Any]),
                    normalizedSubject: DatabaseHelper.getString(fields["normalizedSubject"] as? [String: Any])
                )
            }

            let finalSorted: [SupportTicket]
            if showSpinner || existingTicketsSnap.isEmpty {
                finalSorted = parsed.sorted { $0.lastMessageAt.coerceAtLeast($0.createdAt) > $1.lastMessageAt.coerceAtLeast($1.createdAt) }
            } else {
                var ticketMap = [String: SupportTicket](minimumCapacity: existingTicketsSnap.count + parsed.count)
                for t in existingTicketsSnap { ticketMap[t.id] = t }
                for t in parsed { ticketMap[t.id] = t }
                finalSorted = Array(ticketMap.values).sorted {
                    $0.lastMessageAt.coerceAtLeast($0.createdAt) > $1.lastMessageAt.coerceAtLeast($1.createdAt)
                }
            }
            // So sánh nhẹ ngay trên luồng nền (tránh deep Equatable 1.500 struct gây đứng Main Thread khi mở lại app)
            let changed: Bool = {
                if existingTicketsSnap.count != finalSorted.count { return true }
                for i in 0..<finalSorted.count {
                    let a = existingTicketsSnap[i]
                    let b = finalSorted[i]
                    if a.id != b.id ||
                        a.status != b.status ||
                        a.lastMessageAt != b.lastMessageAt ||
                        a.assignedToEmail != b.assignedToEmail ||
                        a.isAcknowledged != b.isAcknowledged ||
                        a.handlingMethod != b.handlingMethod ||
                        a.rating != b.rating ||
                        a.messageCount != b.messageCount ||
                        a.resolvedAt != b.resolvedAt ||
                        a.closedAt != b.closedAt ||
                        a.returnedToHelpdesk != b.returnedToHelpdesk ||
                        a.tracking?.status != b.tracking?.status ||
                        a.tracking?.lastUpdatedAt != b.tracking?.lastUpdatedAt {
                        return true
                    }
                }
                return false
            }()
            return (true, finalSorted, changed)
        }.value

        if Task.isCancelled { return }
        guard fetchOutcome.ok else {
            if showSpinner {
                self.isLoading = false
                self.errorMessage = "Không thể tải danh sách phiếu hỗ trợ"
            }
            return
        }

        let finalTickets = fetchOutcome.mergedTickets
        if fetchOutcome.hasChanged || showSpinner {
            self.rawTickets = finalTickets
            self.ticketsRevision &+= 1
        }
        if showSpinner {
            self.isLoading = false
        }
        VoiceNotificationHelper.shared.processTicketUpdates(tickets: finalTickets, currentUser: self.user)

        // Tự động dừng chạy ngầm GPS trên iOS nếu ticket đang đi bị hủy/đóng/hoàn thành/chuyển từ xa/chuyển KTV
        let activeId = IosTripTrackingManager.shared.activeTicketId
        if !activeId.isEmpty,
           let tkNow = self.rawTickets.first(where: { $0.id == activeId }) {
            let stUp = tkNow.status.uppercased()
            let methodUp = tkNow.handlingMethod.uppercased()
            let sanitizedKey = self.user.email.lowercased().replacingOccurrences(of: "[^a-zA-Z0-9_]", with: "_", options: .regularExpression)
            let isCo = tkNow.coTechnicians.contains { $0.email.lowercased() == self.user.email.lowercased() }
            let trSt = (isCo ? (tkNow.collaboratorTrackings[sanitizedKey]?.status ?? "IDLE") : (tkNow.tracking?.status ?? "IDLE")).uppercased()
            let isAssignedAway = !isCo && !tkNow.assignedToEmail.isEmpty && tkNow.assignedToEmail.lowercased() != self.user.email.lowercased()
            if ["CLOSED", "RESOLVED", "CANCELLED", "CANCELED"].contains(stUp) || (!isCo && methodUp == "REMOTE") || isAssignedAway || ["IDLE", "ARRIVED", "COMPLETED"].contains(trSt) || trSt.contains("CANCEL") {
                IosTripTrackingManager.shared.stop()
            }
        }
    }

    // MARK: - CREATE TICKET
    public func createTicket(
        subject: String,
        initialMessage: String,
        category: String = "HARDWARE",
        priority: String = "NORMAL",
        assetId: String = "",
        assetName: String = "",
        phone: String = "",
        images: [String] = [],
        attachments: [AttachmentItem] = [],
        donVi: String = "",
        gpsLat: Double = 0.0,
        gpsLng: Double = 0.0,
        scope: String = "UNIT",
        assignedApplication: String = "",
        requestedSpecialistTeamId: String = ""
    ) async -> String? {
        // Kiểm tra quyền tạo ticket: Kỹ thuật viên (KTV), Chuyên viên, Helpdesk, Admin không được tạo phiếu mới
        guard user.canCreateTicket else {
            print("⚠️ SupportVM: User \(user.email) (role: \(user.role)) is not allowed to create tickets.")
            await MainActor.run {
                self.errorMessage = "Kỹ thuật viên / Chuyên viên không được phép tạo phiếu hỗ trợ. Chỉ người dùng đơn vị mới được phép gửi yêu cầu."
            }
            return nil
        }

        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (user.companyId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "SGCOOP" : user.companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased())
            : companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()

        var token = self.idToken.trimmingCharacters(in: .whitespacesAndNewlines)
        if token.isEmpty || !token.hasPrefix("ey") {
            if let saved = UserDefaults.standard.string(forKey: "saved_auth_token"), saved.hasPrefix("ey") {
                token = saved
            }
        }
        if token.isEmpty {
            if let guest = await AuthService.shared.ensureGuestToken() {
                token = guest
            }
        }

        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let calendar = Calendar.current
        let year = calendar.component(.year, from: Date()) % 100
        let month = calendar.component(.month, from: Date())
        let yymm = String(format: "%02d%02d", year, month)
        let randNum = Int.random(in: 1000...9999)
        let generatedTicketCode = "APP-\(yymm)-\(randNum)"
        let customTicketId = "ticket_\(now)_\(randNum)"

        let effectiveDonVi = !donVi.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? donVi : user.donVi
        let effectivePhone = !phone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? phone : user.phone

        var fields: [String: Any] = [
            "id": ["stringValue": customTicketId],
            "ticketCode": ["stringValue": generatedTicketCode],
            "subject": ["stringValue": subject],
            "initialMessage": ["stringValue": initialMessage],
            "lastMessage": ["stringValue": initialMessage],
            "category": ["stringValue": category],
            "priority": ["stringValue": {
                let p = priority.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                return p.isEmpty ? "NORMAL" : p
            }()],
            "status": ["stringValue": "OPEN"],
            "creatorUserId": ["stringValue": !user.id.isEmpty ? user.id : user.maNhanVien],
            "creatorEmail": ["stringValue": user.email],
            "creatorName": ["stringValue": !user.fullName.isEmpty ? user.fullName : user.email],
            "creatorPhone": ["stringValue": effectivePhone],
            "phone": ["stringValue": effectivePhone],
            "donVi": ["stringValue": effectiveDonVi],
            "departmentId": ["stringValue": user.departmentId],
            "companyId": ["stringValue": cleanComp],
            "createdAt": ["integerValue": String(now)],
            "lastMessageAt": ["integerValue": String(now)],
            "source": ["stringValue": "APP"],
            "scope": ["stringValue": !scope.isEmpty ? scope : "UNIT"]
        ]

        if !assetId.isEmpty { fields["assetId"] = ["stringValue": assetId] }
        if !assetName.isEmpty { fields["assetName"] = ["stringValue": assetName] }
        if gpsLat != 0.0 { fields["creatorLat"] = ["doubleValue": gpsLat] }
        if gpsLng != 0.0 { fields["creatorLng"] = ["doubleValue": gpsLng] }
        if !images.isEmpty {
            fields["images"] = ["arrayValue": ["values": images.map { ["stringValue": $0] }]]
        }
        if !attachments.isEmpty {
            fields["attachments"] = ["arrayValue": ["values": attachments.map { att in
                var attMap: [String: Any] = [
                    "name": ["stringValue": att.name],
                    "url": ["stringValue": att.url],
                    "size": ["integerValue": String(att.size)],
                    "type": ["stringValue": att.type],
                    "uploadedAt": ["integerValue": String(att.uploadedAt)]
                ]
                if !att.id.isEmpty { attMap["id"] = ["stringValue": att.id] }
                return ["mapValue": ["fields": attMap]]
            }]]
        }

        // Tự động điều phối ngoài giờ / ngày nghỉ lễ do Server đảm nhiệm tập trung (handleOffHoursAutoDispatch)
        let trimmedApp = assignedApplication.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedApp.isEmpty {
            fields["assignedApplication"] = ["stringValue": trimmedApp]
        }
        let trimmedTeamId = requestedSpecialistTeamId.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTeamId.isEmpty && trimmedApp.uppercased() != "__UNSURE__" {
            fields["requestedSpecialistTeamId"] = ["stringValue": trimmedTeamId]
        }

        let body: [String: Any] = ["fields": fields]
        let jsonBody = try? JSONSerialization.data(withJSONObject: body)

        // 1. Cố gắng tạo document bằng PATCH với customTicketId (đồng bộ 1:1 theo Android SupportRestRepository.kt)
        let patchUrlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/support_tickets/\(customTicketId)"
        var finalTicketId = customTicketId
        var creationSuccess = false

        if let patchUrl = URL(string: patchUrlStr) {
            var patchRequest = URLRequest(url: patchUrl)
            patchRequest.httpMethod = "PATCH"
            patchRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            patchRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
            patchRequest.httpBody = jsonBody

            if let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(patchRequest),
               (200...299).contains(httpResponse.statusCode) {
                creationSuccess = true
                if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let name = json["name"] as? String {
                    let parsed = name.components(separatedBy: "/").last ?? ""
                    if !parsed.isEmpty { finalTicketId = parsed }
                }
            }
        }

        // 2. Fallback sang POST /companies/{cleanComp}/support_tickets nếu PATCH chưa thành công
        if !creationSuccess, let postUrl = URL(string: "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/support_tickets") {
            var postRequest = URLRequest(url: postUrl)
            postRequest.httpMethod = "POST"
            postRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            postRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
            postRequest.httpBody = jsonBody

            if let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(postRequest),
               (200...299).contains(httpResponse.statusCode) {
                creationSuccess = true
                if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let name = json["name"] as? String {
                    let parsed = name.components(separatedBy: "/").last ?? ""
                    if !parsed.isEmpty { finalTicketId = parsed }
                }
            }
        }

        guard creationSuccess else {
            print("[SupportVM] ❌ Tạo ticket thất bại trên cả PATCH và POST")
            return nil
        }

        // Nội dung ban đầu của sự cố được lưu tại ticket.initialMessage để hiển thị tại mục "📝 Nội dung yêu cầu:", không gửi trùng vào messages subcollection
        fetchTickets()
        return finalTicketId
    }

    public func createTicket(
        subject: String,
        message: String = "",
        initialMessage: String = "",
        category: String = "HARDWARE",
        priority: String = "NORMAL",
        assetId: String = "",
        assetName: String = "",
        phone: String = "",
        images: [String] = [],
        donVi: String = "",
        gpsLat: Double = 0.0,
        gpsLng: Double = 0.0,
        scope: String = "UNIT",
        attachments: [AttachmentItem] = [],
        assignedApplication: String = "",
        requestedSpecialistTeamId: String = "",
        completion: ((Bool) -> Void)? = nil
    ) {
        let msg = !message.isEmpty ? message : initialMessage
        Task {
            let res = await createTicket(
                subject: subject,
                initialMessage: msg,
                category: category,
                priority: priority,
                assetId: assetId,
                assetName: assetName,
                phone: phone,
                images: images,
                attachments: attachments,
                donVi: donVi,
                gpsLat: gpsLat,
                gpsLng: gpsLng,
                scope: scope,
                assignedApplication: assignedApplication,
                requestedSpecialistTeamId: requestedSpecialistTeamId
            )
            DispatchQueue.main.async {
                completion?(res != nil)
            }
        }
    }

    // MARK: - CHAT MESSAGES
    public func fetchMessages(for ticketId: String) {
        Task {
            let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let safeToken = idToken.isEmpty ? "default_token" : idToken
            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/support_tickets/\(ticketId)/messages?pageSize=100"
            guard let url = URL(string: urlStr) else { return }

            var request = URLRequest(url: url)
            request.setValue("Bearer \(safeToken)", forHTTPHeaderField: "Authorization")

            guard let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(request),
                  httpResponse.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return
            }

            let documents = (json["documents"] as? [[String: Any]]) ?? []
            if documents.isEmpty {
                await MainActor.run {
                    self.messages = []
                }
                return
            }

            let msgs: [SupportMessage] = documents.compactMap { doc in
                guard let name = doc["name"] as? String,
                      let fields = doc["fields"] as? [String: Any] else { return nil }
                let id = name.components(separatedBy: "/").last ?? ""

                // Parse attachments (hỗ trợ cả mapValue chuẩn và stringValue fallback)
                let attachmentItems: [AttachmentItem] = {
                    guard let arrVal = fields["attachments"] as? [String: Any],
                          let arr = arrVal["arrayValue"] as? [String: Any],
                          let vals = arr["values"] as? [[String: Any]] else { return [] }
                    return vals.compactMap { item -> AttachmentItem? in
                        if let mapVal = item["mapValue"] as? [String: Any],
                           let mv = mapVal["fields"] as? [String: Any] {
                            let urlStr = DatabaseHelper.getString(mv["url"] as? [String: Any])
                            guard !urlStr.isEmpty else { return nil }
                            let nameStr = DatabaseHelper.getString(mv["name"] as? [String: Any])
                            let typeStr = DatabaseHelper.getString(mv["type"] as? [String: Any])
                            let sizeVal = DatabaseHelper.getInt64(mv["size"] as? [String: Any])
                            let idStr = DatabaseHelper.getString(mv["id"] as? [String: Any])
                            let scanStatusStr = DatabaseHelper.getString(mv["scanStatus"] as? [String: Any])
                            let scanResultStr = DatabaseHelper.getString(mv["scanResult"] as? [String: Any])
                            let ext = (urlStr as NSString).pathExtension.lowercased()
                            let isImg = ["png", "jpg", "jpeg", "webp", "bmp"].contains(ext) || typeStr.lowercased() == "image"
                            return AttachmentItem(
                                id: idStr.isEmpty ? "att_\(urlStr.hashValue)" : idStr,
                                name: nameStr.isEmpty ? (urlStr.components(separatedBy: "/").last ?? "file") : nameStr,
                                url: urlStr,
                                size: sizeVal,
                                type: isImg ? "image" : (typeStr.isEmpty ? "file" : typeStr),
                                scanStatus: scanStatusStr.isEmpty ? "CLEAN" : scanStatusStr,
                                scanResult: scanResultStr
                            )
                        } else {
                            let urlStr = DatabaseHelper.getString(item["stringValue"] as? [String: Any] ?? item)
                            guard !urlStr.isEmpty, let _ = URL(string: urlStr) else { return nil }
                            let ext = (urlStr as NSString).pathExtension.lowercased()
                            let isImg = ["png", "jpg", "jpeg", "webp", "bmp"].contains(ext)
                            return AttachmentItem(name: urlStr.components(separatedBy: "/").last ?? "file", url: urlStr, type: isImg ? "image" : "file")
                        }
                    }
                }()

                return SupportMessage(
                    id: id,
                    senderEmail: DatabaseHelper.getString(fields["senderEmail"] as? [String: Any]),
                    senderName: DatabaseHelper.getString(fields["senderName"] as? [String: Any]),
                    message: DatabaseHelper.getString(fields["message"] as? [String: Any]),
                    timestamp: DatabaseHelper.getInt64(fields["timestamp"] as? [String: Any]),
                    isAdminReply: DatabaseHelper.getBool(fields["isAdminReply"] as? [String: Any]),
                    donVi: DatabaseHelper.getString(fields["donVi"] as? [String: Any]),
                    departmentId: DatabaseHelper.getString(fields["departmentId"] as? [String: Any]),
                    isSystemMessage: DatabaseHelper.getBool(fields["isSystemMessage"] as? [String: Any]),
                    isInternal: DatabaseHelper.getBool(fields["isInternal"] as? [String: Any]),
                    attachments: attachmentItems,
                    messageType: {
                        let t = DatabaseHelper.getString(fields["messageType"] as? [String: Any])
                        return t.isEmpty ? "TEXT" : t
                    }(),
                    callId: DatabaseHelper.getString(fields["callId"] as? [String: Any]),
                    callStatus: DatabaseHelper.getString(fields["callStatus"] as? [String: Any]),
                    durationSeconds: Int(DatabaseHelper.getInt64(fields["durationSeconds"] as? [String: Any])),
                    callerEmail: DatabaseHelper.getString(fields["callerEmail"] as? [String: Any]),
                    callerName: DatabaseHelper.getString(fields["callerName"] as? [String: Any]),
                    callerRole: DatabaseHelper.getString(fields["callerRole"] as? [String: Any]),
                    calleeEmail: DatabaseHelper.getString(fields["calleeEmail"] as? [String: Any]),
                    calleeName: DatabaseHelper.getString(fields["calleeName"] as? [String: Any]),
                    calleeRole: DatabaseHelper.getString(fields["calleeRole"] as? [String: Any]),
                    isSmartQueue: DatabaseHelper.getBool(fields["isSmartQueue"] as? [String: Any])
                )
            }

            // Lọc bỏ tin nhắn trùng lặp (theo ID hoặc cùng nội dung trong vòng 5 giây)
            var deduplicated: [SupportMessage] = []
            for msg in msgs {
                let isDup = deduplicated.contains { existing in
                    let sameContent = existing.message.trimmingCharacters(in: .whitespacesAndNewlines) == msg.message.trimmingCharacters(in: .whitespacesAndNewlines) &&
                        existing.senderEmail.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) == msg.senderEmail.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
                    let closeTime = abs(existing.timestamp - msg.timestamp) <= 5000
                    let isSys = msg.isSystemMessage || msg.message.contains("Điều phối") || msg.message.contains("xử lý xong")
                    return existing.id == msg.id || (sameContent && closeTime) || (sameContent && isSys)
                }
                if !isDup {
                    deduplicated.append(msg)
                }
            }

            let curTicket = self.tickets.first(where: { $0.id == ticketId })
            let cEmail = (curTicket?.creatorEmail ?? "").lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            let cInitMsg = curTicket?.initialMessage ?? ""

            let sortedMsgs = deduplicated.sorted { a, b in
                let aIsCreator = (!a.isSystemMessage && !a.isAdminReply) && (a.senderEmail.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) == cEmail || (!cInitMsg.isEmpty && a.message == cInitMsg))
                let bIsCreator = (!b.isSystemMessage && !b.isAdminReply) && (b.senderEmail.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) == cEmail || (!cInitMsg.isEmpty && b.message == cInitMsg))
                let aIsDispatch = (a.isSystemMessage || a.isAdminReply) && (a.message.contains("Điều phối") || a.message.contains("Chuyển giao tới"))
                let bIsDispatch = (b.isSystemMessage || b.isAdminReply) && (b.message.contains("Điều phối") || b.message.contains("Chuyển giao tới"))

                if aIsCreator && bIsDispatch && abs(a.timestamp - b.timestamp) <= 600_000 {
                    return true
                } else if bIsCreator && aIsDispatch && abs(a.timestamp - b.timestamp) <= 600_000 {
                    return false
                }
                return a.timestamp < b.timestamp
            }

            await MainActor.run {
                if self.messages != sortedMsgs {
                    self.messages = sortedMsgs
                }
            }
        }
    }

    public func updateTicketCategory(ticketId: String, newCategory: String, completion: ((Bool) -> Void)? = nil) {
        // Optimistic UI update
        if let idx = tickets.firstIndex(where: { $0.id == ticketId }) {
            var updated = tickets[idx]
            updated.category = newCategory
            tickets[idx] = updated
        }
        Task {
            let mask = "updateMask.fieldPaths=category"
            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/support_tickets/\(ticketId)?\(mask)"
            guard let url = URL(string: urlStr) else {
                DispatchQueue.main.async { completion?(false) }
                return
            }
            var request = URLRequest(url: url)
            request.httpMethod = "PATCH"
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let f: [String: Any] = ["category": ["stringValue": newCategory]]
            request.httpBody = try? JSONSerialization.data(withJSONObject: ["fields": f])
            let resp = await DatabaseHelper.executeSafeRequest(request)
            let isSuccess = resp != nil && (resp!.1.statusCode >= 200 && resp!.1.statusCode < 300)
            DispatchQueue.main.async { completion?(isSuccess) }
        }
    }

    public func updateTicketPriority(ticketId: String, newPriority: String, completion: ((Bool) -> Void)? = nil) {
        let existing = tickets.first(where: { $0.id == ticketId }) ?? rawTickets.first(where: { $0.id == ticketId })
        let stUp = (existing?.status ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if ["RESOLVED", "CLOSED", "COMPLETED", "CANCELED", "CANCELLED", "REJECTED"].contains(stUp) ||
           (existing != nil && (existing!.closedAt > 0 || (existing!.resolvedAt > 0 && existing!.resolvedAt > existing!.reopenedAt))) {
            completion?(false)
            return
        }
        func normPrio(_ raw: String) -> String {
            switch raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
            case "URGENT", "CRITICAL", "KHAN_CAP", "KHANCAP", "KHẨN CẤP": return "URGENT"
            case "HIGH", "CAO", "ƯU TIÊN": return "HIGH"
            case "LOW", "THAP", "THẤP": return "LOW"
            default: return "NORMAL"
            }
        }
        let oldKey = normPrio(existing?.priority ?? "NORMAL")
        let cleanPriority = normPrio(newPriority)
        if oldKey == cleanPriority {
            completion?(true)
            return
        }
        let slaCfg = LiveSlaConfigHolder.current
        func fmtSla(_ m: Int) -> String {
            if m >= 60 && m % 60 == 0 { return "\(m / 60)h" }
            if m >= 60 { return String(format: "%.1fh", Double(m) / 60.0) }
            return "\(m)p"
        }
        func labelOf(_ p: String) -> String {
            switch p {
            case "URGENT": return "🔴 Khẩn cấp (SLA \(fmtSla(slaCfg.resolveMinutesUrgent)))"
            case "HIGH": return "🟡 Cần gấp (SLA \(fmtSla(slaCfg.resolveMinutesHigh)))"
            case "LOW": return "⚪ Thấp (SLA \(fmtSla(slaCfg.resolveMinutesLow)))"
            default: return "🟢 Bình thường (SLA \(fmtSla(slaCfg.resolveMinutesNormal)))"
            }
        }
        // Optimistic UI update
        if let idx = tickets.firstIndex(where: { $0.id == ticketId }) {
            var updated = tickets[idx]
            updated.priority = cleanPriority
            tickets[idx] = updated
        }
        if let idx = rawTickets.firstIndex(where: { $0.id == ticketId }) {
            var updated = rawTickets[idx]
            updated.priority = cleanPriority
            rawTickets[idx] = updated
        }
        Task {
            let now = Int64(Date().timeIntervalSince1970 * 1000)
            let actorDisplay = (!user.fullName.isEmpty && user.fullName.lowercased() != "admin" && user.fullName.lowercased() != "user")
                ? user.fullName
                : (user.email.isEmpty ? "HelpDesk" : user.email)
            let sysMsg = "⚡ [Cập nhật SLA] \(actorDisplay) đã đổi mức ưu tiên: \(labelOf(oldKey)) → \(labelOf(cleanPriority))."
            let mask = "updateMask.fieldPaths=priority&updateMask.fieldPaths=slaUpdatedAt&updateMask.fieldPaths=slaUpdatedBy&updateMask.fieldPaths=lastMessage&updateMask.fieldPaths=lastMessageAt&updateMask.fieldPaths=updatedAt"
            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/support_tickets/\(ticketId)?\(mask)"
            guard let url = URL(string: urlStr) else {
                DispatchQueue.main.async { completion?(false) }
                return
            }
            var request = URLRequest(url: url)
            request.httpMethod = "PATCH"
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let f: [String: Any] = [
                "priority": ["stringValue": cleanPriority],
                "slaUpdatedAt": ["integerValue": "\(now)"],
                "slaUpdatedBy": ["stringValue": actorDisplay],
                "lastMessage": ["stringValue": sysMsg],
                "lastMessageAt": ["integerValue": "\(now)"],
                "updatedAt": ["integerValue": "\(now)"]
            ]
            request.httpBody = try? JSONSerialization.data(withJSONObject: ["fields": f])
            let resp = await DatabaseHelper.executeSafeRequest(request)
            let isSuccess = resp != nil && (resp!.1.statusCode >= 200 && resp!.1.statusCode < 300)
            if isSuccess {
                sendMessage(ticketId: ticketId, text: sysMsg, customSenderName: "\(actorDisplay) (HelpDesk)", isSystemMessage: true)
                self.fetchTickets()
            } else {
                self.fetchTickets()
            }
            DispatchQueue.main.async { completion?(isSuccess) }
        }
    }

    public func sendMessage(
        ticketId: String,
        text: String,
        isInternal: Bool = false,
        attachmentUrls: [String] = [],
        customSenderName: String? = nil,
        isSystemMessage: Bool = false,
        customTimestamp: Int64? = nil
    ) {
        let cleanText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanText.isEmpty || !attachmentUrls.isEmpty else { return }

        isSendingMessage = true
        Task {
            let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let safeToken = idToken.isEmpty ? "default_token" : idToken
            let now = customTimestamp ?? Int64(Date().timeIntervalSince1970 * 1000)
            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/support_tickets/\(ticketId)/messages"
            guard let url = URL(string: urlStr) else { return }

            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("Bearer \(safeToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")

            // Build attachments arrayValue nếu có file đính kèm dưới dạng mapValue đồng bộ với Web & Android
            let attachmentsField: [String: Any] = attachmentUrls.isEmpty ? [:] : [
                "attachments": [
                    "arrayValue": [
                        "values": attachmentUrls.map { url in
                            let ext = (url as NSString).pathExtension.lowercased()
                            let isImg = ["png", "jpg", "jpeg", "webp", "bmp"].contains(ext)
                            let fileName = url.components(separatedBy: "/").last ?? "file"
                            return [
                                "mapValue": [
                                    "fields": [
                                        "id": ["stringValue": "att_\(Int64(Date().timeIntervalSince1970 * 1000))_\(Int.random(in: 1000...9999))"],
                                        "name": ["stringValue": fileName],
                                        "url": ["stringValue": url],
                                        "type": ["stringValue": isImg ? "image" : "file"],
                                        "size": ["integerValue": "0"]
                                    ]
                                ]
                            ]
                        }
                    ]
                ]
            ]

            let effectiveSenderName = customSenderName ?? (!user.fullName.isEmpty ? user.fullName : user.email)
            let effectiveSenderEmail = isSystemMessage ? "system@sgcoop.com" : user.email
            var fields: [String: Any] = [
                "senderEmail": ["stringValue": effectiveSenderEmail],
                "senderName": ["stringValue": effectiveSenderName],
                "message": ["stringValue": cleanText.isEmpty ? "📎 Đã gửi \(attachmentUrls.count) tệp đính kèm" : cleanText],
                "timestamp": ["integerValue": String(now)],
                "isAdminReply": ["booleanValue": user.isAdmin || user.isHelpDesk || user.isTechnician || user.isSpecialist],
                "donVi": ["stringValue": user.donVi],
                "departmentId": ["stringValue": user.departmentId],
                "isInternal": ["booleanValue": isInternal],
                "isSystemMessage": ["booleanValue": isSystemMessage]
            ]
            for (k, v) in attachmentsField { fields[k] = v }

            let body: [String: Any] = ["fields": fields]
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            _ = await DatabaseHelper.executeSafeRequest(request)

            // Update ticket lastMessage & lastMessageAt (chỉ cập nhật lastMessage nếu không phải ghi chú nội bộ)
            let lastMsg = cleanText.isEmpty ? "📎 Đính kèm \(attachmentUrls.count) tệp" : cleanText
            let patchUrlStr = isInternal
                ? "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/support_tickets/\(ticketId)?updateMask.fieldPaths=lastMessageAt"
                : "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/support_tickets/\(ticketId)?updateMask.fieldPaths=lastMessage&updateMask.fieldPaths=lastMessageAt"
            if let patchUrl = URL(string: patchUrlStr) {
                var pReq = URLRequest(url: patchUrl)
                pReq.httpMethod = "PATCH"
                pReq.setValue("Bearer \(safeToken)", forHTTPHeaderField: "Authorization")
                pReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
                var patchFields: [String: Any] = [
                    "lastMessageAt": ["integerValue": String(now)]
                ]
                if !isInternal {
                    patchFields["lastMessage"] = ["stringValue": lastMsg]
                }
                let pBody: [String: Any] = [
                    "fields": patchFields
                ]
                pReq.httpBody = try? JSONSerialization.data(withJSONObject: pBody)
                _ = await DatabaseHelper.executeSafeRequest(pReq)
            }

            await MainActor.run {
                self.isSendingMessage = false
                self.fetchMessages(for: ticketId)
            }
        }
    }

    // MARK: - KTV / SPECIALIST TIẾP NHẬN / PHƯƠNG ÁN XỬ LÝ (ĐỒNG BỘ 1:1 ANDROID)
    public func acknowledgeTicket(ticketId: String) {
        VoiceNotificationHelper.shared.stopAlert(ticketId: ticketId)
        let ticket = rawTickets.first { $0.id == ticketId }
        let myEmailClean = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let primaryEmailClean = (ticket?.assignedToEmail ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let isCoTech = !primaryEmailClean.isEmpty && primaryEmailClean != myEmailClean &&
            (ticket?.coTechnicians.contains(where: { $0.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == myEmailClean }) == true)
        if let t = ticket {
            if t.status.uppercased() == "CLOSED" || t.closedAt > 0 || t.status.uppercased() == "RESOLVED" || t.resolvedAt > 0 {
                print("[SupportVM] Ticket \(ticketId) is already CLOSED or RESOLVED, cannot acknowledge.")
                return
            }
            if t.isUserAcknowledged(email: myEmailClean) {
                print("[SupportVM] Ticket \(ticketId) is already acknowledged by \(myEmailClean), skipping duplicate acknowledge.")
                return
            }
        }
        Task {
            let now = Int64(Date().timeIntervalSince1970 * 1000)
            let isClaiming = !isCoTech && primaryEmailClean.isEmpty

            var maskFields: [String] = []
            var f: [String: Any] = [:]

            if isCoTech, let existingCo = ticket?.coTechnicians {
                maskFields = ["coTechnicians"]
                let coValues: [[String: Any]] = existingCo.map { co in
                    let isMe = co.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == myEmailClean
                    return [
                        "mapValue": [
                            "fields": [
                                "email": ["stringValue": co.email],
                                "name": ["stringValue": co.name],
                                "phone": ["stringValue": co.phone],
                                "role": ["stringValue": co.role],
                                "assignedAt": ["integerValue": String(co.assignedAt)],
                                "assignedBy": ["stringValue": co.assignedBy],
                                "isAcknowledged": ["booleanValue": isMe ? true : co.isAcknowledged],
                                "acknowledgedAt": ["integerValue": String(isMe ? (co.acknowledgedAt > 0 ? co.acknowledgedAt : now) : co.acknowledgedAt)]
                            ]
                        ]
                    ]
                }
                f["coTechnicians"] = ["arrayValue": ["values": coValues]]
            } else {
                maskFields = [
                    "status", "isAcknowledged", "acknowledged", "acknowledgedAt", "acknowledgedBy", "acknowledgedByName"
                ]
                if isClaiming {
                    maskFields.append(contentsOf: ["assignedTo", "assignedToEmail", "assignedToName", "assignedRole", "assignedGroupEmails", "assignedGroupLeaderEmail", "assignedGroupLeaderName"])
                }
                let prevAckAt = ticket?.acknowledgedAt ?? 0
                f = [
                    "status": ["stringValue": "IN_PROGRESS"],
                    "isAcknowledged": ["booleanValue": true],
                    "acknowledged": ["booleanValue": true],
                    "acknowledgedAt": ["integerValue": String(prevAckAt > 0 ? prevAckAt : now)],
                    "acknowledgedBy": ["stringValue": (ticket?.acknowledgedBy.isEmpty == false ? ticket!.acknowledgedBy : user.email)],
                    "acknowledgedByName": ["stringValue": (ticket?.acknowledgedByName.isEmpty == false ? ticket!.acknowledgedByName : user.fullName)]
                ]
                if isClaiming {
                    f["assignedTo"] = ["stringValue": user.email]
                    f["assignedToEmail"] = ["stringValue": user.email]
                    f["assignedToName"] = ["stringValue": user.fullName]
                    f["assignedRole"] = ["stringValue": (ticket?.isSpecialistAssigned == true || user.isSpecialist) ? "SPECIALIST" : "TECH"]
                    f["assignedGroupEmails"] = ["arrayValue": ["values": []]]
                    f["assignedGroupLeaderEmail"] = ["stringValue": ""]
                    f["assignedGroupLeaderName"] = ["stringValue": ""]
                }
            }

            let maskStr = maskFields.map { "updateMask.fieldPaths=\($0)" }.joined(separator: "&")
            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/support_tickets/\(ticketId)?\(maskStr)"
            guard let url = URL(string: urlStr) else { return }

            var request = URLRequest(url: url)
            request.httpMethod = "PATCH"
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")

            let body: [String: Any] = ["fields": f]
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            guard let (_, httpResp) = await DatabaseHelper.executeSafeRequest(request),
                  (200...299).contains(httpResp.statusCode) else {
                self.fetchTickets()
                return
            }

            let isSpecialist = ticket?.isSpecialistAssigned == true || (ticket?.assignedRole.uppercased() == "SPECIALIST") || (user.isSpecialist && ticket?.assignedRole.uppercased() != "TECH")
            let rolePrefix = isSpecialist ? (isCoTech ? "Chuyên viên phối hợp" : "Chuyên viên") : (isCoTech ? "KTV phối hợp" : "KTV")
            let ackMsg = "🎯 [Tiếp nhận ca] \(rolePrefix) \(user.fullName) đã tiếp nhận xử lý sự cố."
            sendMessage(ticketId: ticketId, text: ackMsg, isSystemMessage: true)
            self.fetchTickets()
        }
    }

    public func selectHandlingMethod(ticketId: String, method: String, completion: ((Bool) -> Void)? = nil) {
        VoiceNotificationHelper.shared.stopAlert(ticketId: ticketId)
        let ticket = rawTickets.first { $0.id == ticketId }
        let myEmailClean = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let primaryEmailClean = (ticket?.assignedToEmail ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let isCoTech = !primaryEmailClean.isEmpty && primaryEmailClean != myEmailClean &&
            (ticket?.coTechnicians.contains(where: { $0.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == myEmailClean }) == true)
        if let t = ticket {
            if t.status.uppercased() == "CLOSED" || t.closedAt > 0 || t.status.uppercased() == "RESOLVED" || t.resolvedAt > 0 {
                print("[SupportVM] Ticket \(ticketId) is already CLOSED or RESOLVED, cannot select handling method.")
                DispatchQueue.main.async { completion?(false) }
                return
            }
            if !isCoTech && t.isAcknowledged && t.handlingMethod.uppercased() == method.uppercased() {
                print("[SupportVM] Ticket \(ticketId) already selected method \(method), skipping duplicate.")
                DispatchQueue.main.async { completion?(true) }
                return
            }
        }
        Task {
            let now = Int64(Date().timeIntervalSince1970 * 1000)
            let isClaiming = !isCoTech && primaryEmailClean.isEmpty
            let isSwitchingToRemote = method.uppercased() == "REMOTE"

            var maskFields: [String] = []
            var f: [String: Any] = [:]

            if isCoTech, let existingCo = ticket?.coTechnicians {
                maskFields = ["coTechnicians"]
                let coValues: [[String: Any]] = existingCo.map { co in
                    let isMe = co.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == myEmailClean
                    return [
                        "mapValue": [
                            "fields": [
                                "email": ["stringValue": co.email],
                                "name": ["stringValue": co.name],
                                "phone": ["stringValue": co.phone],
                                "role": ["stringValue": co.role],
                                "assignedAt": ["integerValue": String(co.assignedAt)],
                                "assignedBy": ["stringValue": co.assignedBy],
                                "isAcknowledged": ["booleanValue": isMe ? true : co.isAcknowledged],
                                "acknowledgedAt": ["integerValue": String(isMe ? (co.acknowledgedAt > 0 ? co.acknowledgedAt : now) : co.acknowledgedAt)]
                            ]
                        ]
                    ]
                }
                f["coTechnicians"] = ["arrayValue": ["values": coValues]]
            } else {
                maskFields = [
                    "status", "handlingMethod", "handlingMethodUpdatedAt",
                    "isAcknowledged", "acknowledged", "acknowledgedAt",
                    "acknowledgedBy", "acknowledgedByName"
                ]
                if isClaiming {
                    maskFields.append(contentsOf: ["assignedTo", "assignedToEmail", "assignedToName", "assignedRole", "assignedGroupEmails", "assignedGroupLeaderEmail", "assignedGroupLeaderName"])
                }
                let prevAckAt = ticket?.acknowledgedAt ?? 0
                f = [
                    "status": ["stringValue": "IN_PROGRESS"],
                    "handlingMethod": ["stringValue": method],
                    "handlingMethodUpdatedAt": ["integerValue": String(now)],
                    "isAcknowledged": ["booleanValue": true],
                    "acknowledged": ["booleanValue": true],
                    "acknowledgedAt": ["integerValue": String(prevAckAt > 0 ? prevAckAt : now)],
                    "acknowledgedBy": ["stringValue": (ticket?.acknowledgedBy.isEmpty == false ? ticket!.acknowledgedBy : user.email)],
                    "acknowledgedByName": ["stringValue": (ticket?.acknowledgedByName.isEmpty == false ? ticket!.acknowledgedByName : user.fullName)]
                ]
                if isSwitchingToRemote {
                    maskFields.append(contentsOf: ["tracking.status", "tracking.cancelledAt", "tracking.cancelReason"])
                    f["tracking"] = [
                        "mapValue": [
                            "fields": [
                                "status": ["stringValue": "CANCELLED"],
                                "cancelledAt": ["integerValue": String(now)],
                                "cancelReason": ["stringValue": "Chuyển sang xử lý từ xa"]
                            ]
                        ]
                    ]
                }
                if isClaiming {
                    f["assignedTo"] = ["stringValue": user.email]
                    f["assignedToEmail"] = ["stringValue": user.email]
                    f["assignedToName"] = ["stringValue": user.fullName]
                    f["assignedRole"] = ["stringValue": (ticket?.isSpecialistAssigned == true || user.isSpecialist) ? "SPECIALIST" : "TECH"]
                    f["assignedGroupEmails"] = ["arrayValue": ["values": []]]
                    f["assignedGroupLeaderEmail"] = ["stringValue": ""]
                    f["assignedGroupLeaderName"] = ["stringValue": ""]
                }
            }

            let maskStr = maskFields.map { "updateMask.fieldPaths=\($0)" }.joined(separator: "&")
            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/support_tickets/\(ticketId)?\(maskStr)"
            guard let url = URL(string: urlStr) else { DispatchQueue.main.async { completion?(false) }; return }

            var request = URLRequest(url: url)
            request.httpMethod = "PATCH"
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")

            let body: [String: Any] = ["fields": f]
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            guard let (_, httpResp) = await DatabaseHelper.executeSafeRequest(request),
                  (200...299).contains(httpResp.statusCode) else {
                self.fetchTickets()
                DispatchQueue.main.async { completion?(false) }
                return
            }

            if isSwitchingToRemote && IosTripTrackingManager.shared.isActive(for: ticketId) {
                IosTripTrackingManager.shared.stop()
            }

            let isSpecialist = ticket?.isSpecialistAssigned == true || (ticket?.assignedRole.uppercased() == "SPECIALIST") || (user.isSpecialist && ticket?.assignedRole.uppercased() != "TECH")
            let rolePrefix = isSpecialist ? (isCoTech ? "Chuyên viên phối hợp" : "Chuyên viên") : (isCoTech ? "KTV phối hợp" : "KTV")
            let donViText = !(ticket?.donVi ?? "").isEmpty ? " (\(ticket!.donVi))" : ""
            let modeText = method == "REMOTE" ? "XỬ LÝ TỪ XA (UltraViewer / ĐT)" : "DI CHUYỂN ĐẾN ĐƠN VỊ\(donViText)"
            let icon = method == "REMOTE" ? "💻" : "🛵"
            let msg = "\(icon) [Tiếp nhận ca] \(rolePrefix) \(user.fullName) đã chọn phương án: \(modeText)."
            sendMessage(ticketId: ticketId, text: msg, isSystemMessage: true)
            self.fetchTickets()
            DispatchQueue.main.async { completion?(true) }
        }
    }

    // MARK: - KTV BÁO CÁO HOÀN THÀNH XỬ LÝ (markTicketResolved)
    public func markTicketResolved(ticketId: String, note: String, resolutionAttachments: [[String: Any]] = [], completion: ((Bool) -> Void)? = nil) {
        if IosTripTrackingManager.shared.isActive(for: ticketId) { IosTripTrackingManager.shared.stop() }
        Task {
            let now = Int64(Date().timeIntervalSince1970 * 1000)
            var urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/support_tickets/\(ticketId)?updateMask.fieldPaths=status&updateMask.fieldPaths=resolvedAt&updateMask.fieldPaths=resolvedBy&updateMask.fieldPaths=resolvedByName&updateMask.fieldPaths=resolutionNote"
            if !resolutionAttachments.isEmpty {
                urlStr += "&updateMask.fieldPaths=resolutionAttachments"
            }
            guard let url = URL(string: urlStr) else { completion?(false); return }

            var request = URLRequest(url: url)
            request.httpMethod = "PATCH"
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")

            var fields: [String: Any] = [
                "status": ["stringValue": "RESOLVED"],
                "resolvedAt": ["integerValue": String(now)],
                "resolvedBy": ["stringValue": user.email],
                "resolvedByName": ["stringValue": user.fullName],
                "resolutionNote": ["stringValue": note]
            ]
            if !resolutionAttachments.isEmpty {
                let attValues: [[String: Any]] = resolutionAttachments.map { att in
                    let name = (att["name"] as? String) ?? "photo.jpg"
                    let urlVal = (att["url"] as? String) ?? ""
                    let typeVal = (att["type"] as? String) ?? "image"
                    let sizeVal = (att["size"] as? Int64) ?? Int64((att["size"] as? Int) ?? 0)
                    return [
                        "mapValue": [
                            "fields": [
                                "name": ["stringValue": name],
                                "url": ["stringValue": urlVal],
                                "type": ["stringValue": typeVal],
                                "size": ["integerValue": String(sizeVal)]
                            ]
                        ]
                    ]
                }
                fields["resolutionAttachments"] = [
                    "arrayValue": ["values": attValues]
                ]
            }
            let body: [String: Any] = ["fields": fields]
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            guard let (_, httpResp) = await DatabaseHelper.executeSafeRequest(request),
                  (200...299).contains(httpResp.statusCode) else {
                self.fetchTickets()
                DispatchQueue.main.async { completion?(false) }
                return
            }

            let ticket = rawTickets.first { $0.id == ticketId }
            let isSpecialist = ticket?.isSpecialistAssigned == true || (ticket?.assignedRole.uppercased() == "SPECIALIST") || (user.isSpecialist && ticket?.assignedRole.uppercased() != "TECH")
            let rolePrefix = isSpecialist ? "Chuyên viên" : "KTV"
            let photoSuffix = resolutionAttachments.isEmpty ? "" : " (kèm \(resolutionAttachments.count) ảnh hiện trường)"
            let msg = "🛠️ \(rolePrefix) \(user.fullName) báo cáo ĐÃ XỬ LÝ XONG: \(note)\(photoSuffix). Mời bạn nghiệm thu & đánh giá chất lượng."
            sendMessage(ticketId: ticketId, text: msg, customSenderName: "\(user.fullName) (\(rolePrefix))", isSystemMessage: true)

            if !resolutionAttachments.isEmpty {
                let urls = resolutionAttachments.compactMap { $0["url"] as? String }.filter { !$0.isEmpty }
                if !urls.isEmpty {
                    sendMessage(
                        ticketId: ticketId,
                        text: "📷 Ảnh hiện trường hoàn tất xử lý (\(urls.count) ảnh)",
                        isInternal: false,
                        attachmentUrls: urls
                    )
                }
            }

            // Tự động gửi Email nghiệm thu & 1-Click Rating nếu đủ điều kiện
            Task {
                await self.trySendResolutionEmail(ticketId: ticketId)
            }

            self.fetchTickets()
            DispatchQueue.main.async { completion?(true) }
        }
    }

    // MARK: - ĐÓNG TICKET
    public func closeTicket(ticketId: String, note: String = "", rating: Int? = nil, feedback: String = "", completion: ((Bool) -> Void)? = nil) {
        if IosTripTrackingManager.shared.isActive(for: ticketId) { IosTripTrackingManager.shared.stop() }
        Task {
            let now = Int64(Date().timeIntervalSince1970 * 1000)
            var mask = "updateMask.fieldPaths=status&updateMask.fieldPaths=closedAt&updateMask.fieldPaths=closedByEmail&updateMask.fieldPaths=closedByName"
            if !note.isEmpty { mask += "&updateMask.fieldPaths=resolutionNote" }
            if let _ = rating {
                mask += "&updateMask.fieldPaths=rating&updateMask.fieldPaths=feedback&updateMask.fieldPaths=feedbackAt"
            }
            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/support_tickets/\(ticketId)?\(mask)"
            guard let url = URL(string: urlStr) else { completion?(false); return }

            var request = URLRequest(url: url)
            request.httpMethod = "PATCH"
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")

            var f: [String: Any] = [
                "status": ["stringValue": "CLOSED"],
                "closedAt": ["integerValue": String(now)],
                "closedByEmail": ["stringValue": user.email],
                "closedByName": ["stringValue": user.fullName]
            ]
            if !note.isEmpty { f["resolutionNote"] = ["stringValue": note] }
            if let r = rating {
                f["rating"] = ["integerValue": String(r)]
                f["feedback"] = ["stringValue": feedback]
                f["feedbackAt"] = ["integerValue": String(now)]
            }

            let body: [String: Any] = ["fields": f]
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            guard let (_, httpResp) = await DatabaseHelper.executeSafeRequest(request),
                  (200...299).contains(httpResp.statusCode) else {
                self.fetchTickets()
                DispatchQueue.main.async { completion?(false) }
                return
            }

            let closeMsg = !note.isEmpty ? "🔒 Yêu cầu hỗ trợ đã được đóng bởi \(user.fullName): \(note)" : "🔒 Yêu cầu hỗ trợ đã được đóng bởi \(user.fullName)."
            sendMessage(ticketId: ticketId, text: closeMsg)

            // Tự động gửi Email nghiệm thu & 1-Click Rating nếu đủ điều kiện (Đồng bộ 100% Android & Desktop)
            Task {
                await self.trySendResolutionEmail(ticketId: ticketId)
            }

            self.fetchTickets()
            DispatchQueue.main.async { completion?(true) }
        }
    }

    // MARK: - EMAIL NGHIỆM THU & 1-CLICK RATING DO SERVER TỰ GỬI KHI BÁO HOÀN THÀNH
    public func trySendResolutionEmail(ticketId: String) async {
        // Server tự động gửi Email đánh giá 5★ (atomic claim ratingEmailSent) ngay khi phiếu chuyển RESOLVED.
        return
    }

    // MARK: - TỪ CHỐI TICKET (ĐỒNG BỘ 1:1 VỚI rejectTicket TRÊN ANDROID)
    public func rejectTicket(ticketId: String, reason: String, completion: ((Bool) -> Void)? = nil) {
        Task {
            let now = Int64(Date().timeIntervalSince1970 * 1000)
            let finalReason = reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Yêu cầu không phù hợp" : reason.trimmingCharacters(in: .whitespacesAndNewlines)
            let roleTitle = user.isAdmin ? "Admin" : (user.isHelpDesk ? "HelpDesk" : (user.isManager ? "Quản lý phòng ban" : "HelpDesk"))
            let name = !user.fullName.isEmpty ? user.fullName : user.email
            let finalRejectMsg = "🚫 [\(roleTitle): \(name)] Đã đóng yêu cầu (Không phù hợp): \(finalReason)"

            var mask = "updateMask.fieldPaths=status"
            mask += "&updateMask.fieldPaths=isInvalid"
            mask += "&updateMask.fieldPaths=invalidReason"
            mask += "&updateMask.fieldPaths=isAutoRated"
            mask += "&updateMask.fieldPaths=rating"
            mask += "&updateMask.fieldPaths=ratingRequested"
            mask += "&updateMask.fieldPaths=lastMessage"
            mask += "&updateMask.fieldPaths=lastMessageAt"
            mask += "&updateMask.fieldPaths=closedByEmail"
            mask += "&updateMask.fieldPaths=closedByName"
            mask += "&updateMask.fieldPaths=closedByRole"
            mask += "&updateMask.fieldPaths=closedAt"

            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/support_tickets/\(ticketId)?\(mask)"
            guard let url = URL(string: urlStr) else { completion?(false); return }

            var request = URLRequest(url: url)
            request.httpMethod = "PATCH"
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")

            let fields: [String: Any] = [
                "status": ["stringValue": "CLOSED"],
                "isInvalid": ["booleanValue": true],
                "invalidReason": ["stringValue": finalReason],
                "isAutoRated": ["booleanValue": false],
                "rating": ["integerValue": "0"],
                "ratingRequested": ["booleanValue": false],
                "lastMessage": ["stringValue": finalRejectMsg],
                "lastMessageAt": ["integerValue": String(now)],
                "closedByEmail": ["stringValue": user.email],
                "closedByName": ["stringValue": name],
                "closedByRole": ["stringValue": user.role],
                "closedAt": ["integerValue": String(now)]
            ]

            let body: [String: Any] = ["fields": fields]
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            guard let (_, httpResp) = await DatabaseHelper.executeSafeRequest(request),
                  (200...299).contains(httpResp.statusCode) else {
                self.fetchTickets()
                DispatchQueue.main.async { completion?(false) }
                return
            }

            sendMessage(ticketId: ticketId, text: finalRejectMsg)
            self.fetchTickets()
            DispatchQueue.main.async { completion?(true) }
        }
    }

    // MARK: - REOPEN TICKET (MỞ LẠI SỰ CỐ)
    public func reopenTicket(ticketId: String, reason: String, completion: ((Bool) -> Void)? = nil) {
        guard isTicketReopenEnabled else {
            DispatchQueue.main.async { completion?(false) }
            return
        }
        guard let ticket = rawTickets.first(where: { $0.id == ticketId }),
              ticket.reopenCount < 2,
              !ticket.isInvalid else {
            DispatchQueue.main.async { completion?(false) }
            return
        }
        Task {
            let now = Int64(Date().timeIntervalSince1970 * 1000)
            let msg = "🔄 \(user.fullName) đã MỞ LẠI yêu cầu hỗ trợ (Lần \(ticket.reopenCount + 1)): \(reason)"
            let resetCoValues: [[String: Any]] = ticket.coTechnicians.map { co in
                return [
                    "mapValue": [
                        "fields": [
                            "email": ["stringValue": co.email],
                            "name": ["stringValue": co.name],
                            "phone": ["stringValue": co.phone],
                            "role": ["stringValue": co.role],
                            "assignedAt": ["integerValue": String(co.assignedAt)],
                            "assignedBy": ["stringValue": co.assignedBy],
                            "isAcknowledged": ["booleanValue": false],
                            "acknowledgedAt": ["integerValue": "0"]
                        ]
                    ]
                ]
            }
            let maskFields = [
                "status", "reopenCount", "reopenedAt", "reopenedByEmail", "reopenedByName", "reopenReason",
                "closedAt", "closedByEmail", "closedByName", "closeMode", "closedHandlerNoResponse", "closedHandlerAcked",
                "resolvedAt", "resolvedBy", "resolvedByName", "resolutionNote", "resolvedReason", "techResolved",
                "isInvalid", "invalidReason",
                "isAcknowledged", "acknowledged", "acknowledgedAt", "acknowledgedBy", "acknowledgedByName",
                "handlingMethod", "handlingMethodUpdatedAt", "tracking", "collaboratorTrackings", "coTechnicians",
                "rating", "ratingResponse", "ratingResolve", "ratingAttitude", "ratingQuality",
                "isAutoRated", "ratingEmailSent", "ratingEmailSentAt", "ratingRequested", "ratingRequestedAt",
                "feedback", "feedbackAt", "isQualityPassed", "previousRating", "previousFeedback",
                "lastMessage", "lastMessageAt"
            ]
            let maskStr = maskFields.map { "updateMask.fieldPaths=\($0)" }.joined(separator: "&")
            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/support_tickets/\(ticketId)?\(maskStr)"
            guard let url = URL(string: urlStr) else { DispatchQueue.main.async { completion?(false) }; return }

            var request = URLRequest(url: url)
            request.httpMethod = "PATCH"
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")

            let body: [String: Any] = [
                "fields": [
                    "status": ["stringValue": "OPEN"],
                    "reopenCount": ["integerValue": String(ticket.reopenCount + 1)],
                    "reopenedAt": ["integerValue": String(now)],
                    "reopenedByEmail": ["stringValue": user.email],
                    "reopenedByName": ["stringValue": user.fullName],
                    "reopenReason": ["stringValue": reason],
                    "closedAt": ["integerValue": "0"],
                    "closedByEmail": ["stringValue": ""],
                    "closedByName": ["stringValue": ""],
                    "closeMode": ["stringValue": ""],
                    "closedHandlerNoResponse": ["booleanValue": false],
                    "closedHandlerAcked": ["booleanValue": false],
                    "resolvedAt": ["integerValue": "0"],
                    "resolvedBy": ["stringValue": ""],
                    "resolvedByName": ["stringValue": ""],
                    "resolutionNote": ["stringValue": ""],
                    "resolvedReason": ["stringValue": ""],
                    "techResolved": ["booleanValue": false],
                    "isInvalid": ["booleanValue": false],
                    "invalidReason": ["stringValue": ""],
                    "isAcknowledged": ["booleanValue": false],
                    "acknowledged": ["booleanValue": false],
                    "acknowledgedAt": ["integerValue": "0"],
                    "acknowledgedBy": ["stringValue": ""],
                    "acknowledgedByName": ["stringValue": ""],
                    "handlingMethod": ["stringValue": ""],
                    "handlingMethodUpdatedAt": ["integerValue": "0"],
                    "tracking": ["nullValue": NSNull()],
                    "collaboratorTrackings": ["mapValue": ["fields": [String: Any]()]],
                    "coTechnicians": ["arrayValue": ["values": resetCoValues]],
                    "rating": ["integerValue": "0"],
                    "ratingResponse": ["integerValue": "0"],
                    "ratingResolve": ["integerValue": "0"],
                    "ratingAttitude": ["integerValue": "0"],
                    "ratingQuality": ["integerValue": "0"],
                    "isAutoRated": ["booleanValue": false],
                    "ratingEmailSent": ["booleanValue": false],
                    "ratingEmailSentAt": ["integerValue": "0"],
                    "ratingRequested": ["booleanValue": false],
                    "ratingRequestedAt": ["integerValue": "0"],
                    "feedback": ["stringValue": ""],
                    "feedbackAt": ["integerValue": "0"],
                    "isQualityPassed": ["booleanValue": false],
                    "previousRating": ["integerValue": String(ticket.rating)],
                    "previousFeedback": ["stringValue": ticket.feedback],
                    "lastMessage": ["stringValue": msg],
                    "lastMessageAt": ["integerValue": String(now)]
                ]
            ]
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            guard let (_, httpResp) = await DatabaseHelper.executeSafeRequest(request),
                  (200...299).contains(httpResp.statusCode) else {
                self.fetchTickets()
                DispatchQueue.main.async { completion?(false) }
                return
            }

            sendMessage(ticketId: ticketId, text: msg)
            self.fetchTickets()
            DispatchQueue.main.async { completion?(true) }
        }
    }

    // MARK: - ĐÁNH GIÁ CHẤT LƯỢNG (RATE TICKET)
    public func rateTicket(ticketId: String, rating: Int, feedback: String = "", completion: ((Bool) -> Void)? = nil) {
        let cleanFb = feedback.trimmingCharacters(in: .whitespacesAndNewlines)
        guard rating >= 1 && rating <= 5 else {
            DispatchQueue.main.async { completion?(false) }
            return
        }
        if rating <= 2 && cleanFb.count < 5 {
            DispatchQueue.main.async { completion?(false) }
            return
        }
        if let localTicket = tickets.first(where: { $0.id == ticketId }), localTicket.effectiveRating > 0 {
            DispatchQueue.main.async { completion?(false) }
            return
        }
        Task {
            // Đọc lại phiếu mới nhất trên Server để chống ghi đè đánh giá đã thực hiện từ Email/Web
            var existingClosedAt: Int64 = 0
            if let getUrl = URL(string: "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/support_tickets/\(ticketId)") {
                var getReq = URLRequest(url: getUrl)
                getReq.httpMethod = "GET"
                getReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
                if let (data, _) = await DatabaseHelper.executeSafeRequest(getReq),
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let existingFields = json["fields"] as? [String: Any] {
                    let remoteRating = DatabaseHelper.getInt(existingFields["rating"] as? [String: Any])
                    if remoteRating >= 1 && remoteRating <= 5 {
                        self.fetchTickets()
                        DispatchQueue.main.async { completion?(false) }
                        return
                    }
                    existingClosedAt = DatabaseHelper.getInt64(existingFields["closedAt"] as? [String: Any])
                }
            }

            let now = Int64(Date().timeIntervalSince1970 * 1000)
            let finalClosedAt = existingClosedAt > 0 ? existingClosedAt : now
            let satisfactionDesc: String = {
                switch rating {
                case 1: return "Rất không hài lòng"
                case 2: return "Không hài lòng"
                case 3: return "Bình thường"
                case 4: return "Hài lòng"
                default: return "Rất hài lòng"
                }
            }()
            let fbDetail = cleanFb.isEmpty ? satisfactionDesc : cleanFb
            let finalCloseMsg = "⭐ [Khách hàng đánh giá \(rating)/5★]: \(fbDetail). Phiếu hỗ trợ đã được đóng tự động."

            let fields = "updateMask.fieldPaths=rating&updateMask.fieldPaths=ratingResponse&updateMask.fieldPaths=ratingResolve&updateMask.fieldPaths=ratingAttitude&updateMask.fieldPaths=ratingQuality&updateMask.fieldPaths=feedback&updateMask.fieldPaths=feedbackAt&updateMask.fieldPaths=status&updateMask.fieldPaths=closedAt&updateMask.fieldPaths=closedByEmail&updateMask.fieldPaths=closedByName&updateMask.fieldPaths=lastMessage&updateMask.fieldPaths=lastMessageAt"
            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/support_tickets/\(ticketId)?\(fields)"
            guard let url = URL(string: urlStr) else {
                DispatchQueue.main.async { completion?(false) }
                return
            }

            var request = URLRequest(url: url)
            request.httpMethod = "PATCH"
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")

            let body: [String: Any] = [
                "fields": [
                    "rating": ["integerValue": String(rating)],
                    "ratingResponse": ["integerValue": String(rating)],
                    "ratingResolve": ["integerValue": String(rating)],
                    "ratingAttitude": ["integerValue": String(rating)],
                    "ratingQuality": ["integerValue": String(rating)],
                    "feedback": ["stringValue": cleanFb],
                    "feedbackAt": ["integerValue": String(now)],
                    "status": ["stringValue": "CLOSED"],
                    "closedAt": ["integerValue": String(finalClosedAt)],
                    "closedByEmail": ["stringValue": user.email],
                    "closedByName": ["stringValue": user.fullName],
                    "lastMessage": ["stringValue": finalCloseMsg],
                    "lastMessageAt": ["integerValue": String(now)]
                ]
            ]
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            guard let (_, httpResp) = await DatabaseHelper.executeSafeRequest(request),
                  (200...299).contains(httpResp.statusCode) else {
                self.fetchTickets()
                DispatchQueue.main.async { completion?(false) }
                return
            }

            // Ghi nhận tin nhắn thông báo đánh giá vào cuộc hội thoại
            sendMessage(ticketId: ticketId, text: finalCloseMsg, customSenderName: "Hệ thống (Nghiệm thu)", isSystemMessage: true)

            self.fetchTickets()
            DispatchQueue.main.async { completion?(true) }
        }
    }

    // MARK: - ĐIỀU PHỐI / PHÂN CÔNG KTV
    public func assignKtv(ticketId: String, ktvEmail: String, ktvName: String, cluster: String = "", note: String = "", completion: ((Bool) -> Void)? = nil) {
        Task {
            let now = Int64(Date().timeIntervalSince1970 * 1000)
            var mask = "updateMask.fieldPaths=assignedToEmail&updateMask.fieldPaths=assignedToName&updateMask.fieldPaths=assignedAt&updateMask.fieldPaths=assignedByEmail"
            if !cluster.isEmpty { mask += "&updateMask.fieldPaths=assignedCluster" }
            if !note.isEmpty { mask += "&updateMask.fieldPaths=dispatchNote" }

            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/support_tickets/\(ticketId)?\(mask)"
            guard let url = URL(string: urlStr) else { completion?(false); return }

            var request = URLRequest(url: url)
            request.httpMethod = "PATCH"
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")

            var f: [String: Any] = [
                "assignedToEmail": ["stringValue": ktvEmail],
                "assignedToName": ["stringValue": ktvName],
                "assignedAt": ["integerValue": String(now)],
                "assignedByEmail": ["stringValue": user.email]
            ]
            if !cluster.isEmpty { f["assignedCluster"] = ["stringValue": cluster] }
            if !note.isEmpty { f["dispatchNote"] = ["stringValue": note] }

            let body: [String: Any] = ["fields": f]
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            guard let (_, httpResp) = await DatabaseHelper.executeSafeRequest(request),
                  (200...299).contains(httpResp.statusCode) else {
                self.fetchTickets()
                DispatchQueue.main.async { completion?(false) }
                return
            }

            let clusterMsg = cluster.isEmpty ? "" : " (Cụm: \(cluster))"
            let noteMsg = note.isEmpty ? "" : " - Ghi chú: \(note)"
            let msg = "📌 Ticket đã được điều phối cho KTV \(ktvName)\(clusterMsg)\(noteMsg)"
            sendMessage(ticketId: ticketId, text: msg)
            self.fetchTickets()
            DispatchQueue.main.async { completion?(true) }
        }
    }

    // MARK: - ĐIỀU PHỐI TICKET ĐỒNG BỘ 1:1 ANDROID (assignTicket)
    public func assignTicket(
        ticketId: String,
        deptId: String,
        deptName: String,
        techEmail: String,
        techName: String,
        note: String = "",
        assignedCluster: String = "",
        assignedRegion: String = "",
        assignedApplication: String = "",
        assignedRole: String = "TECH",
        newPriority: String? = nil,
        completion: ((Bool) -> Void)? = nil
    ) {
        if let t = rawTickets.first(where: { $0.id == ticketId }), t.status.uppercased() == "CLOSED" || t.closedAt > 0 {
            print("[SupportVM] Ticket \(ticketId) is already CLOSED, cannot assign.")
            completion?(false)
            return
        }
        if let t = rawTickets.first(where: { $0.id == ticketId }),
           t.assignedToEmail.caseInsensitiveCompare(techEmail) == .orderedSame,
           t.assignedDepartmentId.caseInsensitiveCompare(deptId) == .orderedSame,
           t.assignedCluster.caseInsensitiveCompare(assignedCluster) == .orderedSame,
           t.assignedApplication.caseInsensitiveCompare(assignedApplication) == .orderedSame,
           ((newPriority ?? "").isEmpty || t.priority.caseInsensitiveCompare(newPriority ?? "") == .orderedSame),
           t.dispatchNote == note {
            print("[SupportVM] Ticket \(ticketId) already assigned to \(techEmail) with identical details, skipping duplicate dispatch.")
            completion?(true)
            return
        }
        Task {
            let now = Int64(Date().timeIntervalSince1970 * 1000)
            let isSpecialist = assignedRole.uppercased() == "SPECIALIST" ||
                               deptId.hasPrefix("TO_") ||
                               SpecialistTeamDefaults.TEAMS.contains { $0.id.caseInsensitiveCompare(deptId) == .orderedSame }
            let rolePrefix = isSpecialist ? "Chuyên viên" : "KTV"
            let effectiveCluster = isSpecialist ? "" : assignedCluster
            let effectiveRegion = isSpecialist ? "" : assignedRegion

            let clusterRegionDetail: String
            if isSpecialist {
                clusterRegionDetail = ""
            } else if !effectiveCluster.isEmpty && !effectiveRegion.isEmpty && effectiveCluster.caseInsensitiveCompare(effectiveRegion) != .orderedSame {
                clusterRegionDetail = "thuộc Cụm \(effectiveCluster), Khu vực \(effectiveRegion)"
            } else if !effectiveCluster.isEmpty {
                clusterRegionDetail = "thuộc Cụm \(effectiveCluster)"
            } else if !effectiveRegion.isEmpty {
                clusterRegionDetail = "thuộc Khu vực \(effectiveRegion)"
            } else {
                clusterRegionDetail = ""
            }

            let rawTeamName: String
            if isSpecialist {
                let r1 = SpecialistTeamDefaults.resolveTeamDisplayName(deptId)
                let r2 = r1.isEmpty ? SpecialistTeamDefaults.resolveTeamDisplayName(deptName) : r1
                rawTeamName = r2.isEmpty ? deptName : r2
            } else {
                rawTeamName = deptName
            }

            let cleanTeam: String
            if isSpecialist && !rawTeamName.isEmpty {
                if rawTeamName.lowercased().hasPrefix("tổ ") || rawTeamName.lowercased().hasPrefix("khối ") {
                    cleanTeam = rawTeamName
                } else {
                    cleanTeam = "Tổ \(rawTeamName)"
                }
            } else {
                cleanTeam = ""
            }

            let teamDetail = !cleanTeam.isEmpty ? " (\(cleanTeam))" : ""
            let finalDeptName = (isSpecialist && !cleanTeam.isEmpty) ? cleanTeam : deptName

            let techInfo: String
            if !techName.isEmpty {
                if isSpecialist && !teamDetail.isEmpty {
                    techInfo = " (\(rolePrefix): \(techName)\(teamDetail))"
                } else if !clusterRegionDetail.isEmpty {
                    techInfo = " (\(rolePrefix): \(techName) \(clusterRegionDetail))"
                } else {
                    techInfo = " (\(rolePrefix): \(techName))"
                }
            } else if !clusterRegionDetail.isEmpty {
                techInfo = " (\(clusterRegionDetail))"
            } else {
                techInfo = ""
            }

            // Lấy ticket hiện tại để kiểm tra trạng thái và phát hiện điều phối lại
            let currentTicket = self.rawTickets.first { $0.id == ticketId }
            let curStatus = (currentTicket?.status ?? "").uppercased()
            if curStatus == "CLOSED" || curStatus == "RESOLVED" || (currentTicket?.closedAt ?? 0) > 0 || (currentTicket?.resolvedAt ?? 0) > 0 {
                completion?(false)
                return
            }

            let curAssigned = (currentTicket?.assignedToEmail ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let cleanTech = techEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let cleanNewPrioCheck = (newPriority ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let samePrio = cleanNewPrioCheck.isEmpty || (currentTicket?.priority.uppercased() ?? "") == cleanNewPrioCheck
            if !curAssigned.isEmpty && curAssigned == cleanTech && (currentTicket?.assignedDepartmentId ?? "") == deptId && (currentTicket?.assignedCluster ?? "").caseInsensitiveCompare(effectiveCluster) == .orderedSame && (currentTicket?.assignedApplication ?? "").caseInsensitiveCompare(assignedApplication) == .orderedSame && samePrio && (currentTicket?.dispatchNote ?? "") == note {
                completion?(true)
                return
            }

            let isReDispatch = !curAssigned.isEmpty && curAssigned != cleanTech
            let oldName = (currentTicket?.assignedToName ?? "").isEmpty ? curAssigned : (currentTicket?.assignedToName ?? "")
            let dispatchPrefix = isReDispatch
                ? "🔄 [Điều phối lại] Chuyển giao từ \(oldName) sang \(finalDeptName)\(techInfo)"
                : "🔄 [Điều phối] HelpDesk đã chuyển giao yêu cầu cho \(finalDeptName)\(techInfo)"

            let appInfo = !assignedApplication.isEmpty ? " • Ứng dụng: \(assignedApplication)" : ""
            let noteInfo = !note.isEmpty ? " • Ghi chú: \(note)" : ""
            let dispatchMsg = "\(dispatchPrefix)\(appInfo)\(noteInfo)"

            let existingCoTechs = (currentTicket?.coTechnicians ?? []).filter {
                $0.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != cleanTech
            }
            let existingCoTechEmails = existingCoTechs.map { $0.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

            var allAssignedEmails: [String] = []
            if !cleanTech.isEmpty {
                allAssignedEmails.append(cleanTech)
            }
            for e in existingCoTechEmails {
                if !e.isEmpty && !allAssignedEmails.contains(e) {
                    allAssignedEmails.append(e)
                }
            }

            var maskFields = [
                "status", "assignedDepartmentId", "assignedDepartmentName", "toNghiepVu",
                "assignedTo", "assignedToEmail", "assignedToName", "assignedCluster", "assignedRegion",
                "assignedApplication", "assignedRole", "scope", "isSpecialistAssigned",
                "assignedByEmail", "assignedAt", "isAutoDispatched", "escalationDeadline",
                "escalationHandedBackToHelpdesk", "lastHandoverType", "lastHandoverToIsLeader",
                "dispatchNote", "lastMessage", "lastMessageAt",
                "isAcknowledged", "acknowledged", "acknowledgedAt", "acknowledgedBy", "acknowledgedByName",
                "handlingMethod", "handlingMethodUpdatedAt",
                "tracking", "collaboratorTrackings", "coTechnicians", "assignedTechnicianEmails",
                "assignedGroupEmails", "assignedGroupLeaderEmail", "assignedGroupLeaderName"
            ]
            let cleanNewPriority = (newPriority ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if !cleanNewPriority.isEmpty {
                maskFields.append("priority")
            }
            let maskStr = maskFields.map { "updateMask.fieldPaths=\($0)" }.joined(separator: "&")
            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/support_tickets/\(ticketId)?\(maskStr)"
            guard let url = URL(string: urlStr) else { completion?(false); return }

            var request = URLRequest(url: url)
            request.httpMethod = "PATCH"
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")

            let coTechsValues: [[String: Any]] = existingCoTechs.map { co in
                return [
                    "mapValue": [
                        "fields": [
                            "email": ["stringValue": co.email],
                            "name": ["stringValue": co.name],
                            "phone": ["stringValue": co.phone],
                            "role": ["stringValue": co.role],
                            "assignedAt": ["integerValue": String(co.assignedAt)],
                            "assignedBy": ["stringValue": co.assignedBy],
                            "isAcknowledged": ["booleanValue": co.isAcknowledged],
                            "acknowledgedAt": ["integerValue": String(co.acknowledgedAt)]
                        ]
                    ]
                ]
            }

            let assignedEmailsValues: [[String: Any]] = allAssignedEmails.map { email in
                return ["stringValue": email]
            }

            var f: [String: Any] = [
                "status": ["stringValue": "ASSIGNED"],
                "assignedDepartmentId": ["stringValue": deptId],
                "assignedDepartmentName": ["stringValue": finalDeptName],
                "toNghiepVu": ["stringValue": isSpecialist ? deptId : ""],
                "assignedTo": ["stringValue": techEmail],
                "assignedToEmail": ["stringValue": techEmail],
                "assignedToName": ["stringValue": techName],
                "assignedCluster": ["stringValue": effectiveCluster],
                "assignedRegion": ["stringValue": effectiveRegion],
                "assignedApplication": ["stringValue": isSpecialist ? assignedApplication : ""],
                "assignedRole": ["stringValue": isSpecialist ? "SPECIALIST" : "TECH"],
                "scope": ["stringValue": isSpecialist ? "DEPARTMENT" : "UNIT"],
                "isSpecialistAssigned": ["booleanValue": isSpecialist],
                "assignedByEmail": ["stringValue": user.email],
                "assignedAt": ["integerValue": String(now)],
                "isAutoDispatched": ["booleanValue": false],
                "escalationDeadline": ["integerValue": "0"],
                "escalationHandedBackToHelpdesk": ["booleanValue": false],
                "lastHandoverType": ["stringValue": ""],
                "lastHandoverToIsLeader": ["booleanValue": false],
                "dispatchNote": ["stringValue": note],
                "isAcknowledged": ["booleanValue": false],
                "acknowledged": ["booleanValue": false],
                "acknowledgedAt": ["integerValue": "0"],
                "acknowledgedBy": ["stringValue": ""],
                "acknowledgedByName": ["stringValue": ""],
                "handlingMethod": ["stringValue": ""],
                "handlingMethodUpdatedAt": ["integerValue": "0"],
                "tracking": ["nullValue": NSNull()],
                "collaboratorTrackings": ["mapValue": ["fields": [String: Any]()]],
                "coTechnicians": ["arrayValue": ["values": coTechsValues]],
                "assignedTechnicianEmails": ["arrayValue": ["values": assignedEmailsValues]],
                "lastMessage": ["stringValue": dispatchMsg],
                "lastMessageAt": ["integerValue": String(now)]
            ]
            if !isSpecialist {
                f["assignedGroupEmails"] = ["arrayValue": ["values": []]]
                f["assignedGroupLeaderEmail"] = ["stringValue": ""]
                f["assignedGroupLeaderName"] = ["stringValue": ""]
            }
            if !cleanNewPriority.isEmpty {
                f["priority"] = ["stringValue": cleanNewPriority]
            }

            let body: [String: Any] = ["fields": f]
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            guard let (_, resp) = await DatabaseHelper.executeSafeRequest(request),
                  (200...299).contains(resp.statusCode) else {
                DispatchQueue.main.async { completion?(false) }
                return
            }

            let rawAssignerName = user.fullName.trimmingCharacters(in: .whitespacesAndNewlines)
            let assignerName = (!rawAssignerName.isEmpty && rawAssignerName.lowercased() != "admin" && rawAssignerName.lowercased() != "user") ? rawAssignerName : "Bộ phận HelpDesk"

            sendMessage(ticketId: ticketId, text: dispatchMsg, customSenderName: assignerName, isSystemMessage: true)
            self.fetchTickets()

            // Server tự động gửi Email thông báo điều phối khi ticket được cập nhật assignedToEmail (không gửi từ client để tránh lỗi 403 & gửi trùng).

            DispatchQueue.main.async { completion?(true) }
        }
    }

    // MARK: - BÀN GIAO CA / CHUYỂN TICKET (ĐỒNG BỘ 1:1 VỚI ANDROID handoverTicket)
    public func handoverTicket(
        ticketId: String,
        toType: String, // "TECHNICIAN" or "HELPDESK"
        targetTechEmail: String = "",
        targetTechName: String = "",
        targetCluster: String = "",
        targetRegion: String = "",
        targetDeptId: String = "",
        targetDeptName: String = "",
        targetIsSpecialist: Bool = false,
        targetIsLeader: Bool = false,
        reason: String,
        completion: ((Bool) -> Void)? = nil
    ) {
        Task {
            let cleanReason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanReason.isEmpty else {
                completion?(false)
                return
            }

            let now = Int64(Date().timeIntervalSince1970 * 1000)
            let fromName = !user.fullName.isEmpty ? user.fullName : (user.email.components(separatedBy: "@").first ?? user.email)
            let isFromSpecialist = user.isSpecialist ||
                user.role.uppercased().contains("CHUYENVIEN") ||
                user.role.uppercased().contains("SPECIALIST") ||
                !user.toNghiepVu.isEmpty ||
                user.departmentId.uppercased().contains("NGHIỆP VỤ") ||
                user.departmentId.uppercased().contains("NGHIEP VU") ||
                user.donVi.uppercased().contains("NGHIỆP VỤ") ||
                user.donVi.uppercased().contains("NGHIEP VU")
            let fromIsLeader = user.isClusterLeader || (self.ktvTechnicians.first(where: { $0.email.lowercased() == user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })?.isClusterLeader ?? false)
            let fromClusterClean = user.maKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let fromParentCluster = fromClusterClean.components(separatedBy: "-").first ?? ""
            let fromTitle = isFromSpecialist ? "Chuyên viên" : (fromIsLeader ? "Trưởng cụm" : "KTV")
            let targetTitle = targetIsSpecialist ? "Chuyên viên" : (targetIsLeader ? "Trưởng cụm" : "KTV")
            let isTechHandoverPre = toType.uppercased() == "TECHNICIAN" || toType.uppercased() == "TECH"
            let hoType = isTechHandoverPre ? (targetIsLeader ? "TO_LEADER" : "PEER_TECH") : "TO_HELPDESK"

            let handoverId = "ho_\(now)_\(Int.random(in: 1000...9999))"
            let currentTicket = self.rawTickets.first(where: { $0.id == ticketId })
            let prevTeamId = (currentTicket?.assignedDepartmentId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let prevTeamNameRaw = (currentTicket?.assignedDepartmentName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let prevTeamName = prevTeamNameRaw.isEmpty
                ? (currentTicket?.toNghiepVu ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                : prevTeamNameRaw
            let effectiveFromIsSpecialist = isFromSpecialist ||
                (currentTicket?.isSpecialistAssigned == true) ||
                prevTeamId.uppercased().hasPrefix("TO_")
            var nextReturnedTeamIds = (currentTicket?.returnedFromTeamIds ?? [])
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if !isTechHandoverPre && !prevTeamId.isEmpty && !nextReturnedTeamIds.contains(where: { $0.caseInsensitiveCompare(prevTeamId) == .orderedSame }) {
                nextReturnedTeamIds.append(prevTeamId)
            }

            var maskFields = [
                "assignedByEmail", "assignedByName", "assignedAt",
                "isAutoDispatched", "escalationDeadline",
                "dispatchNote", "lastMessage", "lastMessageAt",
                "lastHandoverType", "lastHandoverFromName", "lastHandoverFromCluster",
                "lastHandoverFromTeamId", "lastHandoverFromTeamName", "lastHandoverReason",
                "lastHandoverFromIsLeader", "lastHandoverFromIsSpecialist", "lastHandoverToIsLeader", "lastHandoverAt",
                "isAcknowledged", "acknowledged", "acknowledgedAt",
                "acknowledgedBy", "acknowledgedByName", "handlingMethod", "handlingMethodUpdatedAt",
                "assignedTechnicianEmails", "coTechnicians", "tracking", "collaboratorTrackings", "handoverHistory",
                "toNghiepVu", "assignedApplication", "scope", "isSpecialistAssigned"
            ]

            var f: [String: Any] = [
                "assignedByEmail": ["stringValue": user.email],
                "assignedByName": ["stringValue": fromName],
                "isAutoDispatched": ["booleanValue": false],
                "escalationDeadline": ["integerValue": "0"],
                "dispatchNote": ["stringValue": cleanReason],
                "lastHandoverType": ["stringValue": hoType],
                "lastHandoverFromName": ["stringValue": fromName],
                "lastHandoverFromCluster": ["stringValue": fromClusterClean],
                "lastHandoverFromTeamId": ["stringValue": prevTeamId],
                "lastHandoverFromTeamName": ["stringValue": prevTeamName],
                "lastHandoverReason": ["stringValue": cleanReason],
                "lastHandoverFromIsLeader": ["booleanValue": fromIsLeader],
                "lastHandoverFromIsSpecialist": ["booleanValue": effectiveFromIsSpecialist],
                "lastHandoverToIsLeader": ["booleanValue": isTechHandoverPre ? targetIsLeader : false],
                "lastHandoverAt": ["integerValue": String(now)],
                "isAcknowledged": ["booleanValue": false],
                "acknowledged": ["booleanValue": false],
                "acknowledgedAt": ["integerValue": "0"],
                "acknowledgedBy": ["stringValue": ""],
                "acknowledgedByName": ["stringValue": ""],
                "handlingMethod": ["stringValue": ""],
                "handlingMethodUpdatedAt": ["integerValue": "0"],
                "tracking": ["nullValue": NSNull()],
                "collaboratorTrackings": ["mapValue": ["fields": [String: Any]()]]
            ]

            let systemMsg: String
            let myEmailClean = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let isTechHandover = toType.uppercased() == "TECHNICIAN" || toType.uppercased() == "TECH"
            let normalizedToType = isTechHandover ? "TECHNICIAN" : "HELPDESK"

            if isTechHandover {
                let cleanTargetEmail = targetTechEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let targetName = !targetTechName.isEmpty ? targetTechName : (cleanTargetEmail.components(separatedBy: "@").first ?? cleanTargetEmail)
                systemMsg = "🔄 [Bàn giao ca] \(fromTitle) \(fromName) đã bàn giao yêu cầu cho \(targetTitle) \(targetName). Lý do: \(cleanReason)"

                f["assignedAt"] = ["integerValue": String(now)]
                maskFields.append(contentsOf: ["status", "assignedTo", "assignedToEmail", "assignedToName", "assignedRole", "assignedCluster", "assignedRegion"])
                f["status"] = ["stringValue": "ASSIGNED"]
                f["assignedTo"] = ["stringValue": cleanTargetEmail]
                f["assignedToEmail"] = ["stringValue": cleanTargetEmail]
                f["assignedToName"] = ["stringValue": targetName]
                f["assignedRole"] = ["stringValue": targetIsSpecialist ? "SPECIALIST" : "TECH"]
                f["scope"] = ["stringValue": targetIsSpecialist ? "DEPARTMENT" : "UNIT"]
                f["isSpecialistAssigned"] = ["booleanValue": targetIsSpecialist]

                if targetIsSpecialist {
                    f["assignedCluster"] = ["stringValue": ""]
                    f["assignedRegion"] = ["stringValue": ""]
                    let cleanTeam = !targetDeptId.isEmpty ? targetDeptId : targetDeptName
                    f["toNghiepVu"] = ["stringValue": cleanTeam]
                    f["assignedApplication"] = ["stringValue": ""]
                    if !targetDeptId.isEmpty {
                        maskFields.append("assignedDepartmentId")
                        f["assignedDepartmentId"] = ["stringValue": targetDeptId]
                    }
                    if !targetDeptName.isEmpty {
                        maskFields.append("assignedDepartmentName")
                        f["assignedDepartmentName"] = ["stringValue": targetDeptName]
                    }
                } else {
                    f["assignedCluster"] = ["stringValue": targetCluster]
                    f["assignedRegion"] = ["stringValue": targetRegion]
                    f["toNghiepVu"] = ["stringValue": ""]
                    f["assignedApplication"] = ["stringValue": ""]
                    if !targetDeptId.isEmpty {
                        maskFields.append("assignedDepartmentId")
                        f["assignedDepartmentId"] = ["stringValue": targetDeptId]
                    }
                    if !targetDeptName.isEmpty {
                        maskFields.append("assignedDepartmentName")
                        f["assignedDepartmentName"] = ["stringValue": targetDeptName]
                    }
                }

                // Loại bỏ cả KTV nhận mới VÀ KTV bàn giao ra khỏi danh sách KTV phụ (đồng bộ Android)
                let existingCoTechs = (currentTicket?.coTechnicians ?? []).filter {
                    let e = $0.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    return !e.isEmpty && e != cleanTargetEmail && e != myEmailClean
                }
                let coTechValues: [[String: Any]] = existingCoTechs.map { c in
                    return [
                        "mapValue": [
                            "fields": [
                                "email": ["stringValue": c.email],
                                "name": ["stringValue": c.name],
                                "phone": ["stringValue": c.phone],
                                "role": ["stringValue": c.role],
                                "assignedAt": ["integerValue": String(c.assignedAt)],
                                "assignedBy": ["stringValue": c.assignedBy],
                                "isAcknowledged": ["booleanValue": c.isAcknowledged],
                                "acknowledgedAt": ["integerValue": String(c.acknowledgedAt)]
                            ]
                        ]
                    ]
                }
                f["coTechnicians"] = ["arrayValue": ["values": coTechValues]]

                var allAssignedEmails: [String] = []
                if !cleanTargetEmail.isEmpty {
                    allAssignedEmails.append(cleanTargetEmail)
                }
                for c in existingCoTechs {
                    let ce = c.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    if !ce.isEmpty && ce != myEmailClean && !allAssignedEmails.contains(ce) {
                        allAssignedEmails.append(ce)
                    }
                }
                f["assignedTechnicianEmails"] = ["arrayValue": ["values": allAssignedEmails.map { ["stringValue": $0] }]]

                // Tạo handover record
                let handoverRecord = HandoverRecord(
                    handoverId: handoverId,
                    fromEmail: myEmailClean,
                    fromName: fromName,
                    fromTitle: fromTitle,
                    toType: normalizedToType,
                    toEmail: cleanTargetEmail,
                    toName: targetName,
                    toTitle: targetTitle,
                    toCluster: targetCluster.trimmingCharacters(in: .whitespacesAndNewlines),
                    reason: cleanReason,
                    timestamp: now
                )
                var historyList = currentTicket?.handoverHistory ?? []
                historyList.append(handoverRecord)

                let historyArrayValue: [[String: Any]] = historyList.map { h in
                    return [
                        "mapValue": [
                            "fields": [
                                "handoverId": ["stringValue": h.handoverId],
                                "fromEmail": ["stringValue": h.fromEmail],
                                "fromName": ["stringValue": h.fromName],
                                "fromTitle": ["stringValue": h.fromTitle],
                                "toType": ["stringValue": h.toType],
                                "toEmail": ["stringValue": h.toEmail],
                                "toName": ["stringValue": h.toName],
                                "toTitle": ["stringValue": h.toTitle],
                                "toCluster": ["stringValue": h.toCluster],
                                "reason": ["stringValue": h.reason],
                                "timestamp": ["integerValue": String(h.timestamp)]
                            ]
                        ]
                    ]
                }
                f["handoverHistory"] = ["arrayValue": ["values": historyArrayValue]]
            } else {
                let hdPrefix = effectiveFromIsSpecialist ? "Chuyên viên" : (fromIsLeader ? "Trưởng cụm\(!fromParentCluster.isEmpty ? " \(fromParentCluster)" : "")" : "KTV")
                systemMsg = "↩️ [Chuyển về HelpDesk] \(hdPrefix) \(fromName) đã chuyển trả ticket cho HelpDesk tiếp nhận lại. Lý do: \(cleanReason)"

                f["assignedAt"] = ["integerValue": "0"]
                f["assignedTechnicianEmails"] = ["arrayValue": ["values": []]]
                f["coTechnicians"] = ["arrayValue": ["values": []]]
                maskFields.append(contentsOf: [
                    "status", "assignedTo", "assignedToEmail", "assignedToName", "assignedRole", "assignedCluster",
                    "assignedDepartmentId", "assignedDepartmentName", "assignedRegion", "helpdeskAcknowledgedAt", "helpdeskAcknowledgedBy",
                    "assignedGroupEmails", "assignedGroupLeaderEmail", "assignedGroupLeaderName",
                    "returnedFromTeamIds", "pendingSpecialistAutoDispatch"
                ])
                f["pendingSpecialistAutoDispatch"] = ["booleanValue": false]
                f["returnedFromTeamIds"] = ["arrayValue": ["values": nextReturnedTeamIds.map { ["stringValue": $0] }]]
                f["status"] = ["stringValue": "OPEN"]
                f["assignedTo"] = ["stringValue": ""]
                f["assignedToEmail"] = ["stringValue": ""]
                f["assignedToName"] = ["stringValue": ""]
                f["assignedRole"] = ["stringValue": ""]
                f["scope"] = ["stringValue": "UNIT"]
                f["isSpecialistAssigned"] = ["booleanValue": false]
                f["assignedGroupEmails"] = ["arrayValue": ["values": []]]
                f["assignedGroupLeaderEmail"] = ["stringValue": ""]
                f["assignedGroupLeaderName"] = ["stringValue": ""]
                f["toNghiepVu"] = ["stringValue": ""]
                f["assignedApplication"] = ["stringValue": ""]
                f["assignedCluster"] = ["stringValue": ""]
                f["assignedRegion"] = ["stringValue": ""]
                f["assignedDepartmentId"] = ["stringValue": ""]
                f["assignedDepartmentName"] = ["stringValue": ""]
                f["helpdeskAcknowledgedAt"] = ["integerValue": "0"]
                f["helpdeskAcknowledgedBy"] = ["stringValue": ""]

                // Tạo handover record
                let handoverRecord = HandoverRecord(
                    handoverId: handoverId,
                    fromEmail: myEmailClean,
                    fromName: fromName,
                    fromTitle: fromTitle,
                    toType: normalizedToType,
                    toEmail: "",
                    toName: "Bộ phận HelpDesk",
                    toTitle: "HelpDesk",
                    toCluster: "",
                    reason: cleanReason,
                    timestamp: now
                )
                var historyList = currentTicket?.handoverHistory ?? []
                historyList.append(handoverRecord)

                let historyArrayValue: [[String: Any]] = historyList.map { h in
                    return [
                        "mapValue": [
                            "fields": [
                                "handoverId": ["stringValue": h.handoverId],
                                "fromEmail": ["stringValue": h.fromEmail],
                                "fromName": ["stringValue": h.fromName],
                                "fromTitle": ["stringValue": h.fromTitle],
                                "toType": ["stringValue": h.toType],
                                "toEmail": ["stringValue": h.toEmail],
                                "toName": ["stringValue": h.toName],
                                "toTitle": ["stringValue": h.toTitle],
                                "toCluster": ["stringValue": h.toCluster],
                                "reason": ["stringValue": h.reason],
                                "timestamp": ["integerValue": String(h.timestamp)]
                            ]
                        ]
                    ]
                }
                f["handoverHistory"] = ["arrayValue": ["values": historyArrayValue]]
            }

            f["lastMessage"] = ["stringValue": systemMsg]
            f["lastMessageAt"] = ["integerValue": String(now)]

            var uniqueFields: [String] = []
            for field in maskFields {
                if !uniqueFields.contains(field) {
                    uniqueFields.append(field)
                }
            }
            let maskStr = uniqueFields.map { "updateMask.fieldPaths=\($0)" }.joined(separator: "&")
            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/support_tickets/\(ticketId)?\(maskStr)"
            guard let url = URL(string: urlStr) else { completion?(false); return }

            var request = URLRequest(url: url)
            request.httpMethod = "PATCH"
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: ["fields": f])

            guard let (_, resp) = await DatabaseHelper.executeSafeRequest(request),
                  (200...299).contains(resp.statusCode) else {
                DispatchQueue.main.async { completion?(false) }
                return
            }

            sendMessage(
                ticketId: ticketId,
                text: systemMsg,
                customSenderName: "\(fromName) (\(fromTitle))",
                isSystemMessage: true
            )
            VoiceNotificationHelper.shared.stopAlert(ticketId: ticketId)
            self.fetchTickets()
            DispatchQueue.main.async { completion?(true) }
        }
    }

    // MARK: - NGƯỜI DÙNG TỰ XỬ LÝ XONG (ĐỒNG BỘ 1:1 VỚI ANDROID AdminSupportChatScreen.kt selfResolve)
    public func selfResolveTicket(
        ticketId: String,
        reason: String,
        completion: ((Bool) -> Void)? = nil
    ) {
        Task {
            guard !companyId.isEmpty, !ticketId.isEmpty else {
                DispatchQueue.main.async { completion?(false) }
                return
            }
            if let existing = tickets.first(where: { $0.id == ticketId }) ?? rawTickets.first(where: { $0.id == ticketId }),
               existing.isAcceptedByHandler {
                DispatchQueue.main.async { completion?(false) }
                return
            }

            let now = Int64(Date().timeIntervalSince1970 * 1000)
            let creatorNameStr = !user.fullName.isEmpty ? user.fullName : (user.email.components(separatedBy: "@").first ?? "Người yêu cầu")
            let cleanReason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
            let reasonSuffix = !cleanReason.isEmpty ? " (\(cleanReason))" : ""
            let selfResolveMsg = "💡 \(creatorNameStr) (Người yêu cầu) đã tự xử lý xong sự cố\(reasonSuffix) • Dừng KTV"

            let maskFields = [
                "status", "closedAt", "resolvedReason", "resolutionNote",
                "lastMessage", "lastMessageAt", "tracking.status", "tracking.cancelReason", "tracking.cancelledAt", "tracking.lastUpdatedAt"
            ]

            let trackingFields: [String: Any] = [
                "status": ["stringValue": "CANCELLED_SELF_RESOLVED"],
                "cancelReason": ["stringValue": cleanReason],
                "cancelledAt": ["integerValue": String(now)],
                "lastUpdatedAt": ["integerValue": String(now)]
            ]

            var f: [String: Any] = [
                "status": ["stringValue": "CLOSED"],
                "closedAt": ["integerValue": String(now)],
                "resolvedReason": ["stringValue": "SELF_RESOLVED"],
                "resolutionNote": ["stringValue": cleanReason],
                "lastMessage": ["stringValue": selfResolveMsg],
                "lastMessageAt": ["integerValue": String(now)],
                "tracking": ["mapValue": ["fields": trackingFields]]
            ]

            let maskStr = maskFields.map { "updateMask.fieldPaths=\($0)" }.joined(separator: "&")
            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/support_tickets/\(ticketId)?\(maskStr)"
            guard let url = URL(string: urlStr) else {
                DispatchQueue.main.async { completion?(false) }
                return
            }

            var request = URLRequest(url: url)
            request.httpMethod = "PATCH"
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: ["fields": f])

            guard let (_, httpResp) = await DatabaseHelper.executeSafeRequest(request),
                  (200...299).contains(httpResp.statusCode) else {
                self.fetchTickets()
                DispatchQueue.main.async { completion?(false) }
                return
            }

            sendMessage(
                ticketId: ticketId,
                text: selfResolveMsg,
                customSenderName: "\(creatorNameStr) (Người yêu cầu)",
                isSystemMessage: true
            )

            VoiceNotificationHelper.shared.stopAlert(ticketId: ticketId)
            self.fetchTickets()
            DispatchQueue.main.async { completion?(true) }
        }
    }

    // MARK: - TỰ ĐỘNG GHI NHẬN 5★ SAU 24H HOÀN TẤT (ĐỒNG BỘ 1:1 VỚI ANDROID checkAndApplyAutoRatings)
    public func checkAndApplyAutoRatings(candidates: [SupportTicket]) {
        guard !companyId.isEmpty, !candidates.isEmpty else { return }
        Task {
            let now = Int64(Date().timeIntervalSince1970 * 1000)
            let autoMsg = "🤖 [Hệ thống tự động ghi nhận 5★ sau 24h hoàn tất]: Phiếu hỗ trợ đã được đóng nghiệm thu."
            let autoFb = "[Hệ thống tự động ghi nhận Rất hài lòng (5★) sau 24h hoàn tất]"

            for ticket in candidates {
                guard ticket.rating <= 0 && ticket.hasAssignee && !ticket.isSelfResolved && ticket.isAutoRateEligible else { continue }
                let maskStr = "updateMask.fieldPaths=rating&updateMask.fieldPaths=ratingResponse&updateMask.fieldPaths=ratingResolve&updateMask.fieldPaths=ratingAttitude&updateMask.fieldPaths=ratingQuality&updateMask.fieldPaths=feedback&updateMask.fieldPaths=feedbackAt&updateMask.fieldPaths=isAutoRated&updateMask.fieldPaths=status&updateMask.fieldPaths=closedAt&updateMask.fieldPaths=lastMessage&updateMask.fieldPaths=lastMessageAt"
                let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/support_tickets/\(ticket.id)?\(maskStr)"
                guard let url = URL(string: urlStr) else { continue }

                var request = URLRequest(url: url)
                request.httpMethod = "PATCH"
                request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")

                let closedTime = ticket.closedAt > 0 ? ticket.closedAt : now
                let f: [String: Any] = [
                    "rating": ["integerValue": "5"],
                    "ratingResponse": ["integerValue": "5"],
                    "ratingResolve": ["integerValue": "5"],
                    "ratingAttitude": ["integerValue": "5"],
                    "ratingQuality": ["integerValue": "5"],
                    "feedback": ["stringValue": autoFb],
                    "feedbackAt": ["integerValue": String(now)],
                    "isAutoRated": ["booleanValue": true],
                    "status": ["stringValue": "CLOSED"],
                    "closedAt": ["integerValue": String(closedTime)],
                    "lastMessage": ["stringValue": autoMsg],
                    "lastMessageAt": ["integerValue": String(now)]
                ]
                request.httpBody = try? JSONSerialization.data(withJSONObject: ["fields": f])
                _ = await DatabaseHelper.executeSafeRequest(request)

                // Gửi tin nhắn nghiệm thu tự động vào messages subcollection
                sendMessage(
                    ticketId: ticket.id,
                    text: autoMsg,
                    customSenderName: "Hệ thống (Nghiệm thu)",
                    isSystemMessage: true
                )
            }
        }
    }

    // MARK: - LIVE TRACKING METHODS (ĐỒNG BỘ 1:1 VỚI LIVETRACKINGMAP.KT)
    public func startTrip(
        ticketId: String,
        startLat: Double,
        startLng: Double,
        startAddress: String,
        destLat: Double,
        destLng: Double,
        destAddress: String,
        distanceKm: Double = 0.0,
        etaMinutes: Int = 0,
        isSpecialist: Bool = false,
        isCoTech: Bool = false,
        routeCoordinates: [[Double]] = [],
        completion: ((Bool) -> Void)? = nil
    ) {
        Task {
            let now = Int64(Date().timeIntervalSince1970 * 1000)
            let sanitizedKey = user.email.lowercased().replacingOccurrences(of: "[^a-zA-Z0-9_]", with: "_", options: .regularExpression)
            let fieldPrefix = isCoTech ? "collaboratorTrackings.\(sanitizedKey)" : "tracking"

            var lockedInitKm = distanceKm
            if lockedInitKm <= 0 && startLat != 0 && startLng != 0 && destLat != 0 && destLng != 0 {
                let dMeters = CLLocation(latitude: startLat, longitude: startLng).distance(from: CLLocation(latitude: destLat, longitude: destLng))
                lockedInitKm = Double(round(((dMeters / 1000.0) * 1.25) * 10.0) / 10.0)
            }
            let effectiveDistKm = distanceKm > 0 ? distanceKm : lockedInitKm

            var mask = "updateMask.fieldPaths=\(fieldPrefix).status&updateMask.fieldPaths=\(fieldPrefix).ticketId&updateMask.fieldPaths=\(fieldPrefix).technicianEmail&updateMask.fieldPaths=\(fieldPrefix).technicianName&updateMask.fieldPaths=\(fieldPrefix).technicianPhone&updateMask.fieldPaths=\(fieldPrefix).currentLat&updateMask.fieldPaths=\(fieldPrefix).currentLng&updateMask.fieldPaths=\(fieldPrefix).startLat&updateMask.fieldPaths=\(fieldPrefix).startLng&updateMask.fieldPaths=\(fieldPrefix).startAddress&updateMask.fieldPaths=\(fieldPrefix).destLat&updateMask.fieldPaths=\(fieldPrefix).destLng&updateMask.fieldPaths=\(fieldPrefix).destAddress&updateMask.fieldPaths=\(fieldPrefix).destName&updateMask.fieldPaths=\(fieldPrefix).distanceKm&updateMask.fieldPaths=\(fieldPrefix).initialDistanceKm&updateMask.fieldPaths=\(fieldPrefix).traveledDistanceKm&updateMask.fieldPaths=\(fieldPrefix).etaMinutes&updateMask.fieldPaths=\(fieldPrefix).lastUpdatedAt&updateMask.fieldPaths=\(fieldPrefix).trailPoints&updateMask.fieldPaths=lastMessage&updateMask.fieldPaths=lastMessageAt"
            if !isCoTech {
                mask += "&updateMask.fieldPaths=handlingMethod"
            }

            var trackingMap: [String: Any] = [
                "ticketId": ["stringValue": ticketId],
                "technicianEmail": ["stringValue": user.email],
                "technicianName": ["stringValue": user.fullName],
                "technicianPhone": ["stringValue": user.phone],
                "status": ["stringValue": "EN_ROUTE"],
                "currentLat": ["doubleValue": startLat],
                "currentLng": ["doubleValue": startLng],
                "startLat": ["doubleValue": startLat],
                "startLng": ["doubleValue": startLng],
                "startAddress": ["stringValue": startAddress],
                "destLat": ["doubleValue": destLat],
                "destLng": ["doubleValue": destLng],
                "destAddress": ["stringValue": destAddress],
                "destName": ["stringValue": destAddress],
                "distanceKm": ["doubleValue": effectiveDistKm],
                "initialDistanceKm": ["doubleValue": lockedInitKm],
                "traveledDistanceKm": ["doubleValue": 0.0],
                "etaMinutes": ["integerValue": String(etaMinutes)],
                "lastUpdatedAt": ["integerValue": String(now)],
                "trailPoints": ["arrayValue": ["values": (startLat != 0 && startLng != 0) ? [["mapValue": ["fields": ["lat": ["doubleValue": startLat], "lng": ["doubleValue": startLng]]]]] : []]]
            ]

            let validRoute = routeCoordinates.filter { $0.count >= 2 }
            if !validRoute.isEmpty {
                mask += "&updateMask.fieldPaths=\(fieldPrefix).routeCoordinates"
                let coordsArray: [[String: Any]] = validRoute.map { pt in
                    ["mapValue": ["fields": [
                        "lat": ["doubleValue": pt[0]],
                        "lng": ["doubleValue": pt[1]]
                    ]]]
                }
                trackingMap["routeCoordinates"] = ["arrayValue": ["values": coordsArray]]
            }

            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/support_tickets/\(ticketId)?\(mask)"
            guard let url = URL(string: urlStr) else { completion?(false); return }

            var request = URLRequest(url: url)
            request.httpMethod = "PATCH"
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")

            let title = isSpecialist ? (isCoTech ? "Chuyên viên phối hợp" : "Chuyên viên") : (isCoTech ? "KTV phối hợp" : "KTV")
            let msg = "🛵 \(title) \(user.fullName) đã bắt đầu di chuyển tới điểm hỗ trợ"

            var f: [String: Any] = [
                "lastMessage": ["stringValue": msg],
                "lastMessageAt": ["integerValue": String(now)]
            ]
            if isCoTech {
                f["collaboratorTrackings"] = ["mapValue": ["fields": [
                    sanitizedKey: ["mapValue": ["fields": trackingMap]]
                ]]]
            } else {
                f["handlingMethod"] = ["stringValue": "ONSITE"]
                f["tracking"] = ["mapValue": ["fields": trackingMap]]
            }

            request.httpBody = try? JSONSerialization.data(withJSONObject: ["fields": f])
            _ = await DatabaseHelper.executeSafeRequest(request)
            await self.pushTechnicianLiveLocation(lat: startLat, lng: startLng, timestamp: now)

            // Khởi chạy Singleton Background GPS Tracking để đo Km & ghi vết liên tục ngay cả khi KTV đóng bản đồ / khóa máy
            IosTripTrackingManager.shared.start(
                companyId: self.companyId,
                idToken: self.idToken,
                userEmail: self.user.email,
                userName: self.user.fullName,
                userPhone: self.user.phone,
                ticketId: ticketId,
                startLat: startLat,
                startLng: startLng,
                destLat: destLat,
                destLng: destLng,
                initialDistanceKm: lockedInitKm,
                isCoTech: isCoTech
            )

            sendMessage(ticketId: ticketId, text: msg)
            self.fetchTickets()
            DispatchQueue.main.async { completion?(true) }
        }
    }

    public func updateTripLocation(
        ticketId: String,
        currentLat: Double,
        currentLng: Double,
        speedKmh: Float = 0,
        heading: Float = 0,
        distanceKm: Double = 0,
        etaMinutes: Int = 0,
        traveledKm: Double = 0,
        routeCoordinates: [[Double]] = [],
        isCoTech: Bool = false
    ) {
        guard !ticketId.isEmpty, currentLat != 0, currentLng != 0 else { return }
        Task {
            let now = Int64(Date().timeIntervalSince1970 * 1000)
            let sanitizedKey = user.email.lowercased().replacingOccurrences(of: "[^a-zA-Z0-9_]", with: "_", options: .regularExpression)
            let fieldPrefix = isCoTech ? "collaboratorTrackings.\(sanitizedKey)" : "tracking"

            var mask = "updateMask.fieldPaths=\(fieldPrefix).currentLat&updateMask.fieldPaths=\(fieldPrefix).currentLng&updateMask.fieldPaths=\(fieldPrefix).speedKmh&updateMask.fieldPaths=\(fieldPrefix).heading&updateMask.fieldPaths=\(fieldPrefix).lastUpdatedAt"
            if distanceKm > 0 { mask += "&updateMask.fieldPaths=\(fieldPrefix).distanceKm&updateMask.fieldPaths=\(fieldPrefix).etaMinutes" }
            if traveledKm > 0 { mask += "&updateMask.fieldPaths=\(fieldPrefix).traveledDistanceKm" }

            var trackingFields: [String: Any] = [
                "currentLat": ["doubleValue": currentLat],
                "currentLng": ["doubleValue": currentLng],
                "speedKmh": ["doubleValue": Double(speedKmh)],
                "heading": ["doubleValue": Double(heading)],
                "lastUpdatedAt": ["integerValue": String(now)]
            ]
            if distanceKm > 0 {
                trackingFields["distanceKm"] = ["doubleValue": distanceKm]
                trackingFields["etaMinutes"] = ["integerValue": String(etaMinutes)]
            }
            if traveledKm > 0 {
                trackingFields["traveledDistanceKm"] = ["doubleValue": traveledKm]
            }

            let validRoute = routeCoordinates.filter { $0.count >= 2 }
            if !validRoute.isEmpty {
                mask += "&updateMask.fieldPaths=\(fieldPrefix).routeCoordinates"
                let coordsArray: [[String: Any]] = validRoute.map { pt in
                    ["mapValue": ["fields": [
                        "lat": ["doubleValue": pt[0]],
                        "lng": ["doubleValue": pt[1]]
                    ]]]
                }
                trackingFields["routeCoordinates"] = ["arrayValue": ["values": coordsArray]]
            }

            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/support_tickets/\(ticketId)?\(mask)"
            guard let url = URL(string: urlStr) else { return }

            var request = URLRequest(url: url)
            request.httpMethod = "PATCH"
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")

            let fieldsPayload: [String: Any]
            if isCoTech {
                fieldsPayload = [
                    "collaboratorTrackings": ["mapValue": ["fields": [
                        sanitizedKey: ["mapValue": ["fields": trackingFields]]
                    ]]]
                ]
            } else {
                fieldsPayload = [
                    "tracking": ["mapValue": ["fields": trackingFields]]
                ]
            }

            let body: [String: Any] = ["fields": fieldsPayload]
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            _ = await DatabaseHelper.executeSafeRequest(request)
            await self.pushTechnicianLiveLocation(lat: currentLat, lng: currentLng, timestamp: now)
        }
    }

    private func pushTechnicianLiveLocation(lat: Double, lng: Double, timestamp: Int64) async {
        guard lat != 0, lng != 0, !companyId.isEmpty else { return }
        let cleanEmail = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacingOccurrences(of: "/", with: "_")
        guard !cleanEmail.isEmpty else { return }
        let encoded = cleanEmail.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? cleanEmail
        let mask = "updateMask.fieldPaths=email&updateMask.fieldPaths=name&updateMask.fieldPaths=phone&updateMask.fieldPaths=lat&updateMask.fieldPaths=lng&updateMask.fieldPaths=lastUpdatedAt"
        guard let url = URL(string: "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/technician_locations/\(encoded)?\(mask)") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "PATCH"
        if !idToken.isEmpty { req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let fields: [String: Any] = [
            "email": ["stringValue": user.email],
            "name": ["stringValue": user.fullName],
            "phone": ["stringValue": user.phone],
            "lat": ["doubleValue": lat],
            "lng": ["doubleValue": lng],
            "lastUpdatedAt": ["integerValue": String(timestamp)]
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["fields": fields])
        _ = await DatabaseHelper.executeSafeRequest(req)
    }

    public func markArrived(ticketId: String, isSpecialist: Bool = false, isCoTech: Bool = false, completion: ((Bool) -> Void)? = nil) {
        let wasActive = IosTripTrackingManager.shared.isActive(for: ticketId)
        let finalTraveledKm = wasActive ? IosTripTrackingManager.shared.currentTraveledKm : 0.0
        let finalTrail = wasActive ? IosTripTrackingManager.shared.trailPoints : []
        if wasActive { IosTripTrackingManager.shared.stop() }
        Task {
            let now = Int64(Date().timeIntervalSince1970 * 1000)
            let sanitizedKey = user.email.lowercased().replacingOccurrences(of: "[^a-zA-Z0-9_]", with: "_", options: .regularExpression)
            let fieldPrefix = isCoTech ? "collaboratorTrackings.\(sanitizedKey)" : "tracking"
            var mask = "updateMask.fieldPaths=\(fieldPrefix).status&updateMask.fieldPaths=\(fieldPrefix).isArrivedVerified&updateMask.fieldPaths=\(fieldPrefix).arrivedAt&updateMask.fieldPaths=\(fieldPrefix).lastUpdatedAt&updateMask.fieldPaths=lastMessage&updateMask.fieldPaths=lastMessageAt"
            if finalTraveledKm > 0 { mask += "&updateMask.fieldPaths=\(fieldPrefix).traveledDistanceKm" }
            if !finalTrail.isEmpty { mask += "&updateMask.fieldPaths=\(fieldPrefix).trailPoints" }
            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/support_tickets/\(ticketId)?\(mask)"
            guard let url = URL(string: urlStr) else { completion?(false); return }

            var request = URLRequest(url: url)
            request.httpMethod = "PATCH"
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")

            let title = isSpecialist ? (isCoTech ? "Chuyên viên phối hợp" : "Chuyên viên") : (isCoTech ? "KTV phối hợp" : "KTV")
            let msg = "✅ \(title) \(user.fullName) đã đến điểm hỗ trợ an toàn"
            var trackingFields: [String: Any] = [
                "status": ["stringValue": "ARRIVED"],
                "isArrivedVerified": ["booleanValue": true],
                "arrivedAt": ["integerValue": String(now)],
                "lastUpdatedAt": ["integerValue": String(now)]
            ]
            if finalTraveledKm > 0 {
                trackingFields["traveledDistanceKm"] = ["doubleValue": finalTraveledKm]
            }
            if !finalTrail.isEmpty {
                let arr: [[String: Any]] = finalTrail.compactMap { pt in
                    guard pt.count >= 2 else { return nil }
                    return ["mapValue": ["fields": ["lat": ["doubleValue": pt[0]], "lng": ["doubleValue": pt[1]]]]]
                }
                trackingFields["trailPoints"] = ["arrayValue": ["values": arr]]
            }
            var f: [String: Any] = [
                "lastMessage": ["stringValue": msg],
                "lastMessageAt": ["integerValue": String(now)]
            ]
            if isCoTech {
                f["collaboratorTrackings"] = ["mapValue": ["fields": [
                    sanitizedKey: ["mapValue": ["fields": trackingFields]]
                ]]]
            } else {
                f["tracking"] = ["mapValue": ["fields": trackingFields]]
            }

            request.httpBody = try? JSONSerialization.data(withJSONObject: ["fields": f])
            _ = await DatabaseHelper.executeSafeRequest(request)

            sendMessage(ticketId: ticketId, text: msg)
            self.fetchTickets()
            DispatchQueue.main.async { completion?(true) }
        }
    }

    public func switchToRemote(ticketId: String, isSpecialist: Bool = false, isCoTech: Bool = false, completion: ((Bool) -> Void)? = nil) {
        let wasActive = IosTripTrackingManager.shared.isActive(for: ticketId)
        let finalTraveledKm = wasActive ? IosTripTrackingManager.shared.currentTraveledKm : 0.0
        let finalTrail = wasActive ? IosTripTrackingManager.shared.trailPoints : []
        if wasActive { IosTripTrackingManager.shared.stop() }
        Task {
            let now = Int64(Date().timeIntervalSince1970 * 1000)
            let sanitizedKey = user.email.lowercased().replacingOccurrences(of: "[^a-zA-Z0-9_]", with: "_", options: .regularExpression)
            let fieldPrefix = isCoTech ? "collaboratorTrackings.\(sanitizedKey)" : "tracking"
            var mask = "updateMask.fieldPaths=\(fieldPrefix).status&updateMask.fieldPaths=\(fieldPrefix).cancelledAt&updateMask.fieldPaths=\(fieldPrefix).lastUpdatedAt&updateMask.fieldPaths=lastMessage&updateMask.fieldPaths=lastMessageAt"
            if finalTraveledKm > 0 { mask += "&updateMask.fieldPaths=\(fieldPrefix).traveledDistanceKm" }
            if !finalTrail.isEmpty { mask += "&updateMask.fieldPaths=\(fieldPrefix).trailPoints" }
            if !isCoTech {
                mask += "&updateMask.fieldPaths=handlingMethod"
            }
            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/support_tickets/\(ticketId)?\(mask)"
            guard let url = URL(string: urlStr) else { completion?(false); return }

            var request = URLRequest(url: url)
            request.httpMethod = "PATCH"
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")

            let title = isSpecialist ? (isCoTech ? "Chuyên viên phối hợp" : "Chuyên viên") : (isCoTech ? "KTV phối hợp" : "KTV")
            let msg = isCoTech
                ? "💻 [Phối hợp] \(title) \(user.fullName) đã dừng di chuyển và hỗ trợ từ xa."
                : "💻 [Tiếp nhận ca] \(title) \(user.fullName) đã chọn phương án: XỬ LÝ TỪ XA."
            var trackingFields: [String: Any] = [
                "status": ["stringValue": "CANCELLED"],
                "cancelledAt": ["integerValue": String(now)],
                "lastUpdatedAt": ["integerValue": String(now)]
            ]
            if finalTraveledKm > 0 { trackingFields["traveledDistanceKm"] = ["doubleValue": finalTraveledKm] }
            if !finalTrail.isEmpty {
                let arr: [[String: Any]] = finalTrail.compactMap { pt in
                    guard pt.count >= 2 else { return nil }
                    return ["mapValue": ["fields": ["lat": ["doubleValue": pt[0]], "lng": ["doubleValue": pt[1]]]]]
                }
                trackingFields["trailPoints"] = ["arrayValue": ["values": arr]]
            }
            var f: [String: Any] = [
                "lastMessage": ["stringValue": msg],
                "lastMessageAt": ["integerValue": String(now)]
            ]
            if isCoTech {
                f["collaboratorTrackings"] = ["mapValue": ["fields": [
                    sanitizedKey: ["mapValue": ["fields": trackingFields]]
                ]]]
            } else {
                f["handlingMethod"] = ["stringValue": "REMOTE"]
                f["tracking"] = ["mapValue": ["fields": trackingFields]]
            }

            request.httpBody = try? JSONSerialization.data(withJSONObject: ["fields": f])
            _ = await DatabaseHelper.executeSafeRequest(request)

            sendMessage(ticketId: ticketId, text: msg)
            self.fetchTickets()
            DispatchQueue.main.async { completion?(true) }
        }
    }

    public func cancelTrip(ticketId: String, reason: String = "HelpDesk hủy chuyến", completion: ((Bool) -> Void)? = nil) {
        let wasActive = IosTripTrackingManager.shared.isActive(for: ticketId)
        let finalTraveledKm = wasActive ? IosTripTrackingManager.shared.currentTraveledKm : 0.0
        let finalTrail = wasActive ? IosTripTrackingManager.shared.trailPoints : []
        if wasActive { IosTripTrackingManager.shared.stop() }
        Task {
            let now = Int64(Date().timeIntervalSince1970 * 1000)
            var mask = "updateMask.fieldPaths=tracking.status&updateMask.fieldPaths=tracking.cancelReason&updateMask.fieldPaths=tracking.cancelledAt&updateMask.fieldPaths=tracking.lastUpdatedAt&updateMask.fieldPaths=lastMessage&updateMask.fieldPaths=lastMessageAt"
            if finalTraveledKm > 0 { mask += "&updateMask.fieldPaths=tracking.traveledDistanceKm" }
            if !finalTrail.isEmpty { mask += "&updateMask.fieldPaths=tracking.trailPoints" }
            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/support_tickets/\(ticketId)?\(mask)"
            guard let url = URL(string: urlStr) else { completion?(false); return }

            var request = URLRequest(url: url)
            request.httpMethod = "PATCH"
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")

            let msg = "🛑 Chuyến đi đã bị hủy: \(reason)"
            var trackingFields: [String: Any] = [
                "status": ["stringValue": "CANCELLED"],
                "cancelReason": ["stringValue": reason],
                "cancelledAt": ["integerValue": String(now)],
                "lastUpdatedAt": ["integerValue": String(now)]
            ]
            if finalTraveledKm > 0 { trackingFields["traveledDistanceKm"] = ["doubleValue": finalTraveledKm] }
            if !finalTrail.isEmpty {
                let arr: [[String: Any]] = finalTrail.compactMap { pt in
                    guard pt.count >= 2 else { return nil }
                    return ["mapValue": ["fields": ["lat": ["doubleValue": pt[0]], "lng": ["doubleValue": pt[1]]]]]
                }
                trackingFields["trailPoints"] = ["arrayValue": ["values": arr]]
            }
            let f: [String: Any] = [
                "tracking": ["mapValue": ["fields": trackingFields]],
                "lastMessage": ["stringValue": msg],
                "lastMessageAt": ["integerValue": String(now)]
            ]

            request.httpBody = try? JSONSerialization.data(withJSONObject: ["fields": f])
            _ = await DatabaseHelper.executeSafeRequest(request)

            sendMessage(ticketId: ticketId, text: msg)
            self.fetchTickets()
            DispatchQueue.main.async { completion?(true) }
        }
    }

    // MARK: - STAFF & SPECIALIST TEAMS FETCH (Đồng bộ 1:1 Android AndroidDispatchDialog, có cache & không chặn UI)
    private var lastStaffFetchAtMs: Int64 = 0
    public func fetchStaffAndSpecialistTeams(force: Bool = false) {
        let nowCheck = Int64(Date().timeIntervalSince1970 * 1000)
        if !force && !allStaffList.isEmpty && !specialistTeams.isEmpty && (nowCheck - lastStaffFetchAtMs) < 120_000 {
            return
        }
        // Chỉ hiện spinner khi chưa có dữ liệu cache (chuyển tab Chuyên viên tức thì!)
        if allStaffList.isEmpty {
            isLoadingStaff = true
        }
        if ktvTechnicians.isEmpty {
            isLoadingKtvs = true
        }
        lastStaffFetchAtMs = nowCheck
        let comp = self.companyId.isEmpty ? "SGCOOP" : self.companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let tok = self.idToken
        let offlineMins = max(1, self.ktvOfflineViolationMinutes)
        Task.detached(priority: .userInitiated) { [weak self] in
            // Ưu tiên API siêu nhẹ /api/companies/{comp}/dispatch-staff (~15KB thay vì 4MB = nhanh gấp 100 lần!)
            let fastUrlStr = "\(ServerConfig.serverBaseUrl)/api/companies/\(comp)/dispatch-staff"
            if let fastUrl = URL(string: fastUrlStr) {
                var fastReq = URLRequest(url: fastUrl)
                fastReq.timeoutInterval = 12
                if !tok.isEmpty { fastReq.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization") }
                if let (fData, fResp) = await DatabaseHelper.executeSafeRequest(fastReq),
                   fResp.statusCode == 200,
                   let fJson = try? JSONSerialization.jsonObject(with: fData) as? [String: Any],
                   let staffArr = fJson["staff"] as? [[String: Any]] {
                    let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
                    let onlineWindowMs = Int64(offlineMins) * 60 * 1000
                    var fastUsers: [User] = []
                    var fastKtvs: [KtvOnlineLocation] = []
                    for item in staffArr {
                        let em = (item["email"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        guard em.contains("@") else { continue }
                        let fn = (item["fullName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        let mnv = (item["maNhanVien"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        let ph = (item["phone"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        let rl = (item["role"] as? String ?? "STAFF").trimmingCharacters(in: .whitespacesAndNewlines)
                        let dept = (item["departmentId"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        let deptName = (item["departmentName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        let dv = (item["donVi"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        let kv = (item["maKhuVuc"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        let tnv = (item["toNghiepVu"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        let la = (item["lastActiveAt"] as? NSNumber)?.int64Value ?? 0
                        let duty = item["isOnDuty"] as? Bool ?? false
                        // Tin tưởng 100% trạng thái isOnline do Server tính sẵn (Check-in = Online liên tục kể cả khi bỏ túi)
                        let onl = (item["isOnline"] as? Bool ?? false) || duty
                        let shift = (item["onDutyShift"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        let viol = (item["offlineViolationsCount"] as? NSNumber)?.intValue ?? 0
                        let isLeader = (item["isClusterLeader"] as? Bool) ?? false
                        let isBlacklisted = (item["isBlacklisted"] as? Bool) ?? false
                        let avatar = (item["avatarUrl"] as? String ?? item["profileImageUrl"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        let todayShift = (item["todayShiftCode"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                        let isOffShift = ["OFF", "NC", "P", "NM", "NL", "LE", "SL", "S-LE", "S-LỄ", "CL", "C-LE", "C-LỄ", "HCL", "HC-LE", "HC-LỄ"].contains(todayShift)
                        fastUsers.append(User(
                            maNhanVien: mnv,
                            email: em,
                            role: rl,
                            fullName: fn.isEmpty ? (em.components(separatedBy: "@").first ?? em) : fn,
                            phone: ph,
                            donVi: dv,
                            companyId: comp,
                            departmentId: dept,
                            avatarUrl: avatar,
                            maKhuVuc: kv,
                            isClusterLeader: isLeader,
                            toNghiepVu: tnv,
                            lastActiveAt: la,
                            isOnline: onl,
                            isOnDuty: duty,
                            onDutyShift: shift
                        ))
                        let rlLow = rl.lowercased()
                        let deptLow = dept.lowercased()
                        let isExcl = rlLow == "user" || rlLow.contains("admin") || rlLow.contains("helpdesk") || rlLow.contains("nhanvien") || rlLow.contains("nhân viên")
                        let isKtv = rlLow.contains("ktv") || rlLow.contains("tech") || rlLow.contains("kythuat") || rlLow.contains("kỹ thuật")
                        let isSpec = rlLow.contains("specialist") || rlLow.contains("chuyenvien") || rlLow.contains("chuyên viên") || !tnv.isEmpty || deptLow.contains("nghiep") || deptName.lowercased().contains("nghiệp")
                        if !isExcl && (isKtv || isSpec) {
                            let ls: String = {
                                if la <= 0 { return "Không rõ" }
                                let ds = (nowMs - la) / 1000
                                if ds < 60 { return "Vừa xong" }
                                if ds < 3600 { return "\(ds / 60) phút trước" }
                                return "\(ds / 3600) giờ trước"
                            }()
                            let uLat = (item["lastLat"] as? Double) ?? 0
                            let uLng = (item["lastLng"] as? Double) ?? 0
                            fastKtvs.append(KtvOnlineLocation(
                                name: fn.isEmpty ? em : fn,
                                email: em,
                                maNhanVien: mnv,
                                phone: ph,
                                maKhuVuc: kv,
                                unitName: dv.isEmpty ? dept : dv,
                                isOnline: onl,
                                lastSeen: ls,
                                lastActiveAt: la,
                                latitude: uLat,
                                longitude: uLng,
                                role: rl,
                                departmentId: dept,
                                departmentName: deptName,
                                isSpecialist: isSpec,
                                todayShiftCode: todayShift,
                                isScheduledOff: isOffShift,
                                violationsThisMonth: viol,
                                isBlacklisted: isBlacklisted,
                                isOnDuty: duty,
                                onDutyShift: shift,
                                isClusterLeader: isLeader
                            ))
                        }
                    }
                    var fastTeams: [SpecialistTeamInfo] = []
                    if let teamsArr = fJson["specialistTeams"] as? [[String: Any]] {
                        for t in teamsArr {
                            let tid = (t["teamId"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                            if tid.isEmpty { continue }
                            let tname = (t["teamName"] as? String ?? tid).trimmingCharacters(in: .whitespacesAndNewlines)
                            let apps = t["applications"] as? [String] ?? []
                            let desc = t["description"] as? String ?? ""
                            var groups: [SpecialistAppGroupInfo] = []
                            if let rawG = t["appGroups"] as? [[String: Any]] {
                                for g in rawG {
                                    let an = (g["appName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                                    if an.isEmpty { continue }
                                    let mems = (g["memberEmails"] as? [String] ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { $0.contains("@") }
                                    let ldr = (g["leaderEmail"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                                    groups.append(SpecialistAppGroupInfo(appName: an, memberEmails: mems, leaderEmail: ldr))
                                }
                            }
                            fastTeams.append(SpecialistTeamInfo(teamId: tid, teamName: tname, applications: apps, appGroups: groups, description: desc))
                        }
                    }
                    // Nạp thêm lịch phân ca tuần hiện tại (nhẹ ~15KB) để OnlineKtvMonitor lọc đúng Ca Sáng / Ca Chiều / Nghỉ OFF
                    var cal = Calendar(identifier: .gregorian)
                    cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
                    cal.firstWeekday = 2
                    let today = Date()
                    let wComps = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: today)
                    let curWeekId = String(format: "%04d-W%02d", wComps.yearForWeekOfYear ?? 2026, wComps.weekOfYear ?? 1)
                    let dfIso = DateFormatter()
                    dfIso.timeZone = cal.timeZone
                    dfIso.dateFormat = "yyyy-MM-dd"
                    let todayIso = dfIso.string(from: today)
                    let dfDdMm = DateFormatter()
                    dfDdMm.timeZone = cal.timeZone
                    dfDdMm.dateFormat = "dd/MM/yyyy"
                    let todayDdMm = dfDdMm.string(from: today)
                    let shortDays = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
                    let todayShort = shortDays[(cal.component(.weekday, from: today) - 2 + 7) % 7]
                    if let schedUrl = URL(string: "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/shift_schedules/\(curWeekId)") {
                        var sReq = URLRequest(url: schedUrl)
                        if !tok.isEmpty { sReq.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization") }
                        if let (sData, sResp) = await DatabaseHelper.executeSafeRequest(sReq),
                           sResp.statusCode == 200,
                           let sJson = try? JSONSerialization.jsonObject(with: sData) as? [String: Any],
                           let sFields = sJson["fields"] as? [String: Any],
                           let rawEntries = (sFields["entries"] as? [String: Any])?["arrayValue"] as? [String: Any],
                           let valList = rawEntries["values"] as? [[String: Any]] {
                            var shiftByEmail: [String: String] = [:]
                            var shiftById: [String: String] = [:]
                            var shiftByNameNoId: [String: String] = [:]
                            for v in valList {
                                guard let mf = (v["mapValue"] as? [String: Any])?["fields"] as? [String: Any],
                                      let dMap = (mf["days"] as? [String: Any])?["mapValue"] as? [String: Any],
                                      let df = dMap["fields"] as? [String: Any] else { continue }
                                let code = [todayIso, todayShort, todayDdMm].lazy
                                    .map { DatabaseHelper.getString(df[$0] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
                                    .first(where: { !$0.isEmpty }) ?? ""
                                guard !code.isEmpty else { continue }
                                let eRaw = DatabaseHelper.getString(mf["employeeEmail"] as? [String: Any])
                                let eEm = (eRaw.isEmpty ? DatabaseHelper.getString(mf["email"] as? [String: Any]) : eRaw).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                                let eId = DatabaseHelper.getString(mf["employeeId"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                                let eName = DatabaseHelper.getString(mf["employeeName"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                                if !eEm.isEmpty { shiftByEmail[eEm] = code }
                                if !eId.isEmpty { shiftById[eId] = code }
                                if eEm.isEmpty && eId.isEmpty && !eName.isEmpty { shiftByNameNoId[eName] = code }
                            }
                            let offCodes: Set<String> = ["OFF", "NC", "P", "NM", "NL", "LE", "SL", "S-LE", "S-LỄ", "CL", "C-LE", "C-LỄ", "HCL", "HC-LE", "HC-LỄ"]
                            for i in 0..<fastKtvs.count {
                                let kEm = fastKtvs[i].email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                                let kId = fastKtvs[i].maNhanVien.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                                let kName = fastKtvs[i].name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                                let code = shiftByEmail[kEm] ?? (kId.isEmpty ? nil : shiftById[kId]) ?? shiftByNameNoId[kName] ?? fastKtvs[i].todayShiftCode
                                if !code.isEmpty {
                                    fastKtvs[i].todayShiftCode = code
                                    fastKtvs[i].isScheduledOff = offCodes.contains(code.uppercased())
                                }
                            }
                        }
                    }

                    await MainActor.run { [weak self] in
                        guard let self = self else { return }
                        if !fastUsers.isEmpty { self.allStaffList = fastUsers }
                        if !fastKtvs.isEmpty { self.ktvTechnicians = fastKtvs }
                        if !fastTeams.isEmpty { self.specialistTeams = fastTeams }
                        self.isLoadingStaff = false
                        self.isLoadingKtvs = false
                    }
                    return
                }
            }

            await MainActor.run { [weak self] in
                self?.fetchStaffAndSpecialistTeamsLegacy()
            }
        }
    }

    private func fetchStaffAndSpecialistTeamsLegacy() {
        Task {
            let comp = self.companyId.isEmpty ? "SGCOOP" : self.companyId
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

            // 1. Fetch Users từ /companies/{comp}/users (và fallback nếu rỗng)
            var loadedStaff: [User] = []
            let usersUrlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/users?pageSize=200"
            if let uUrl = URL(string: usersUrlStr) {
                var uReq = URLRequest(url: uUrl)
                if !idToken.isEmpty { uReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
                if let (uData, uResp) = await DatabaseHelper.executeSafeRequest(uReq),
                   uResp.statusCode == 200,
                   let uJson = try? JSONSerialization.jsonObject(with: uData) as? [String: Any],
                   let uDocs = uJson["documents"] as? [[String: Any]], !uDocs.isEmpty {
                    loadedStaff = parseStaffUsers(from: uDocs, companyId: comp, nowMs: nowMs)
                }
            }

            if loadedStaff.isEmpty {
                let rootUsersUrl = "\(ServerConfig.documentsBaseUrl)/users?pageSize=200"
                if let rUrl = URL(string: rootUsersUrl) {
                    var rReq = URLRequest(url: rUrl)
                    if !idToken.isEmpty { rReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
                    if let (rData, rResp) = await DatabaseHelper.executeSafeRequest(rReq),
                       rResp.statusCode == 200,
                       let rJson = try? JSONSerialization.jsonObject(with: rData) as? [String: Any],
                       let rDocs = rJson["documents"] as? [[String: Any]] {
                        loadedStaff = parseStaffUsers(from: rDocs, companyId: comp, nowMs: nowMs)
                    }
                }
            }

            if !loadedStaff.isEmpty {
                self.allStaffList = loadedStaff
            }

            // 2. Fetch Specialist Teams từ Firestore /companies/{comp}/specialist_teams
            let specUrlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/specialist_teams?pageSize=50"
            if let sUrl = URL(string: specUrlStr) {
                var sReq = URLRequest(url: sUrl)
                if !idToken.isEmpty { sReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
                if let (sData, sResp) = await DatabaseHelper.executeSafeRequest(sReq),
                   sResp.statusCode == 200,
                   let sJson = try? JSONSerialization.jsonObject(with: sData) as? [String: Any],
                   let sDocs = sJson["documents"] as? [[String: Any]], !sDocs.isEmpty {
                    let dynamicTeams = sDocs.compactMap { doc -> SpecialistTeamInfo? in
                        guard let docName = doc["name"] as? String,
                              let fields = doc["fields"] as? [String: Any] else { return nil }
                        let id = docName.components(separatedBy: "/").last ?? ""
                        let teamId = DatabaseHelper.getString(fields["teamId"] as? [String: Any]).isEmpty ? id : DatabaseHelper.getString(fields["teamId"] as? [String: Any])
                        let teamName = DatabaseHelper.getString(fields["teamName"] as? [String: Any]).isEmpty ? (DatabaseHelper.getString(fields["name"] as? [String: Any]).isEmpty ? teamId : DatabaseHelper.getString(fields["name"] as? [String: Any])) : DatabaseHelper.getString(fields["teamName"] as? [String: Any])
                        let apps = DatabaseHelper.getStringArray(fields["applications"] as? [String: Any])
                        var parsedGroups: [SpecialistAppGroupInfo] = []
                        if let agField = fields["appGroups"] as? [String: Any],
                           let arrVal = agField["arrayValue"] as? [String: Any],
                           let values = arrVal["values"] as? [[String: Any]] {
                            for v in values {
                                if let mv = v["mapValue"] as? [String: Any],
                                   let mf = mv["fields"] as? [String: Any] {
                                    let aName = DatabaseHelper.getString(mf["appName"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)
                                    if aName.isEmpty { continue }
                                    let members = DatabaseHelper.getStringArray(mf["memberEmails"] as? [String: Any])
                                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                                        .filter { $0.contains("@") }
                                    let leaderEm = DatabaseHelper.getString(mf["leaderEmail"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                                    parsedGroups.append(SpecialistAppGroupInfo(appName: aName, memberEmails: members, leaderEmail: leaderEm))
                                }
                            }
                        }
                        var allApps = apps.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                        for g in parsedGroups where !allApps.contains(where: { $0.caseInsensitiveCompare(g.appName) == .orderedSame }) {
                            allApps.append(g.appName)
                        }
                        let desc = DatabaseHelper.getString(fields["description"] as? [String: Any])
                        return SpecialistTeamInfo(teamId: teamId, teamName: teamName, applications: allApps, appGroups: parsedGroups, description: desc)
                    }.sorted { $0.teamName.localizedCaseInsensitiveCompare($1.teamName) == .orderedAscending }

                    if !dynamicTeams.isEmpty {
                        self.specialistTeams = dynamicTeams
                    }
                }
            }

            self.isLoadingStaff = false
        }
    }

    private func parseStaffUsers(from docs: [[String: Any]], companyId: String, nowMs: Int64) -> [User] {
        return docs.compactMap { doc -> User? in
            guard let docName = doc["name"] as? String,
                  let fields = doc["fields"] as? [String: Any] else { return nil }
            let rawEmail = DatabaseHelper.getString(fields["email"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let email = !rawEmail.isEmpty && rawEmail.contains("@") ? rawEmail : (docName.components(separatedBy: "/").last?.lowercased() ?? "")
            guard email.contains("@") && !email.hasPrefix("device_") else { return nil }

            let rawDept = DatabaseHelper.getString(fields["departmentId"] as? [String: Any])
            let rawPb = DatabaseHelper.getString(fields["phongBan"] as? [String: Any])
            let finalDept = rawDept.isEmpty ? rawPb : rawDept
            let name = DatabaseHelper.getString(fields["fullName"] as? [String: Any]).isEmpty
                ? (DatabaseHelper.getString(fields["name"] as? [String: Any]).isEmpty
                    ? (DatabaseHelper.getString(fields["displayName"] as? [String: Any]).isEmpty
                        ? DatabaseHelper.getString(fields["hoTen"] as? [String: Any])
                        : DatabaseHelper.getString(fields["displayName"] as? [String: Any]))
                    : DatabaseHelper.getString(fields["name"] as? [String: Any]))
                : DatabaseHelper.getString(fields["fullName"] as? [String: Any])
            let maKhuVuc = DatabaseHelper.getString(fields["maKhuVuc"] as? [String: Any]).isEmpty
                ? DatabaseHelper.getString(fields["khuVuc"] as? [String: Any])
                : DatabaseHelper.getString(fields["maKhuVuc"] as? [String: Any])
            var toNghiepVu = DatabaseHelper.getString(fields["toNghiepVu"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)
            if toNghiepVu.isEmpty && maKhuVuc.hasPrefix("TO_") {
                toNghiepVu = maKhuVuc
            }

            let roleStr = DatabaseHelper.getString(fields["role"] as? [String: Any]).isEmpty ? "STAFF" : DatabaseHelper.getString(fields["role"] as? [String: Any])
            let rUp = roleStr.uppercased()
            let dUp = finalDept.uppercased()
            let isDispatchStaff = !toNghiepVu.isEmpty || !maKhuVuc.isEmpty ||
                rUp.contains("KTV") || rUp.contains("TECH") || rUp.contains("KYTHUAT") || rUp.contains("KỸ THUẬT") ||
                rUp.contains("SPECIALIST") || rUp.contains("CHUYENVIEN") || rUp.contains("CHUYÊN VIÊN") ||
                rUp.contains("HELPDESK") || rUp.contains("ADMIN") ||
                dUp.contains("IT") || dUp.hasPrefix("TO_") || dUp.contains("NGHIỆP VỤ") || dUp.contains("NGHIEP VU")
            guard isDispatchStaff else { return nil }

            let lastActiveAt = DatabaseHelper.getInt64(fields["lastActiveAt"] as? [String: Any]) > 0
                ? DatabaseHelper.getInt64(fields["lastActiveAt"] as? [String: Any])
                : DatabaseHelper.getInt64(fields["lastActive"] as? [String: Any])
            let rawOnline = DatabaseHelper.getBool(fields["isOnline"] as? [String: Any]) || DatabaseHelper.getBool(fields["online"] as? [String: Any])
            let isOnDuty = DatabaseHelper.getBool(fields["isOnDuty"] as? [String: Any])
            let onDutyShift = DatabaseHelper.getString(fields["onDutyShift"] as? [String: Any])
            let onDutySource = DatabaseHelper.getString(fields["onDutySource"] as? [String: Any])
            let onDutySince = DatabaseHelper.getInt64(fields["onDutySince"] as? [String: Any])
            let customerRatingTag = DatabaseHelper.getString(fields["customerRatingTag"] as? [String: Any])
            let customerTagNote = DatabaseHelper.getString(fields["customerTagNote"] as? [String: Any])
            let onlineWindowMs = Int64(max(1, self.ktvOfflineViolationMinutes)) * 60 * 1000
            let isOnline = rawOnline && (lastActiveAt > 0) && (nowMs - lastActiveAt <= onlineWindowMs)

            return User(
                maNhanVien: DatabaseHelper.getString(fields["maNhanVien"] as? [String: Any]),
                email: email,
                role: roleStr,
                fullName: name.isEmpty ? (email.components(separatedBy: "@").first ?? "") : name,
                phone: DatabaseHelper.getString(fields["phone"] as? [String: Any]),
                donVi: DatabaseHelper.getString(fields["donVi"] as? [String: Any]),
                companyId: companyId,
                departmentId: finalDept,
                status: DatabaseHelper.getString(fields["status"] as? [String: Any]).isEmpty ? "ACTIVE" : DatabaseHelper.getString(fields["status"] as? [String: Any]),
                avatarUrl: DatabaseHelper.getString(fields["avatarUrl"] as? [String: Any]),
                createdAt: DatabaseHelper.getInt64(fields["createdAt"] as? [String: Any]),
                mustChangePassword: DatabaseHelper.getBool(fields["mustChangePassword"] as? [String: Any]),
                maKhuVuc: maKhuVuc,
                toNghiepVu: toNghiepVu,
                lastActiveAt: lastActiveAt,
                isOnline: isOnline,
                permissions: DatabaseHelper.getStringArray(fields["permissions"] as? [String: Any]),
                disabledReason: DatabaseHelper.getString(fields["disabledReason"] as? [String: Any]),
                isOnDuty: isOnDuty,
                onDutyShift: onDutyShift,
                onDutySource: onDutySource,
                onDutySince: onDutySince,
                customerRatingTag: customerRatingTag.isEmpty ? nil : customerRatingTag,
                customerTagNote: customerTagNote.isEmpty ? nil : customerTagNote
            )
        }
    }

    // MARK: - KTV ONLINE MONITOR (OnlineKtvMonitorScreen.kt)
    public func fetchKtvTechnicians() {
        // Dùng API siêu nhẹ /api/companies/{comp}/dispatch-staff trên luồng nền (không bao giờ kéo 4MB users?pageSize=5000 trên MainActor gây treo app)
        fetchStaffAndSpecialistTeams(force: true)
        fetchLiveKtvTrackingOverlay()
    }

    public func fetchLiveKtvTrackingOverlay() {
        let comp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let safeComp = comp.isEmpty ? "SGCOOP" : comp
        let tok = self.idToken
        let base = ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(base)/api/tracking/live-ktvs?companyId=\(safeComp)") else { return }
        Task.detached(priority: .userInitiated) { [weak self] in
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.timeoutInterval = 12
            if !tok.isEmpty {
                req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
            }
            guard let (data, resp) = await DatabaseHelper.executeSafeRequest(req),
                  resp.statusCode == 200,
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  (root["ok"] as? Bool) == true,
                  let arr = root["items"] as? [[String: Any]] else { return }

            var byEmail: [String: [String: Any]] = [:]
            for item in arr {
                if let em = (item["email"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !em.isEmpty {
                    byEmail[em] = item
                }
            }
            await MainActor.run {
                guard let self = self, !self.ktvTechnicians.isEmpty else { return }
                self.ktvTechnicians = self.ktvTechnicians.map { k in
                    let em = k.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    guard let live = byEmail[em] else { return k }
                    var updated = k
                    let lat = (live["lat"] as? Double) ?? 0
                    let lng = (live["lng"] as? Double) ?? 0
                    if lat != 0 && lng != 0 {
                        updated.latitude = lat
                        updated.longitude = lng
                    }
                    updated.trackingStatus = (live["trackingStatus"] as? String) ?? "IDLE"
                    if let tk = live["activeTicket"] as? [String: Any] {
                        updated.activeTicketId = (tk["id"] as? String) ?? ""
                        updated.activeTicketCode = (tk["ticketCode"] as? String) ?? ""
                        updated.activeTicketTitle = (tk["title"] as? String) ?? ""
                        updated.destUnitName = (tk["unitName"] as? String) ?? ""
                        updated.destLat = (tk["destLat"] as? Double) ?? 0
                        updated.destLng = (tk["destLng"] as? Double) ?? 0
                        updated.distanceKm = tk["distanceKm"] as? Double
                        updated.etaMinutes = tk["etaMinutes"] as? Int
                    } else {
                        updated.activeTicketId = ""
                        updated.activeTicketCode = ""
                        updated.activeTicketTitle = ""
                        updated.destUnitName = ""
                        updated.destLat = 0
                        updated.destLng = 0
                        updated.distanceKm = nil
                        updated.etaMinutes = nil
                    }
                    return updated
                }
            }
        }
    }

    private func _unusedLegacyFetchKtvTechnicians() {
        isLoadingKtvs = true
        Task {
            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/users?pageSize=5000"
            guard let url = URL(string: urlStr) else {
                self.isLoadingKtvs = false
                return
            }

            var request = URLRequest(url: url)
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")

            guard let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(request),
                  httpResponse.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let docs = json["documents"] as? [[String: Any]] else {
                self.isLoadingKtvs = false
                return
            }

            // 1. Lấy tọa độ GPS thời gian thực từ technician_locations
            var techGpsMap: [String: (lat: Double, lng: Double)] = [:]
            if let tLocUrl = URL(string: "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/technician_locations?pageSize=200") {
                var tLocReq = URLRequest(url: tLocUrl)
                if !idToken.isEmpty { tLocReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
                if let (tData, tResp) = await DatabaseHelper.executeSafeRequest(tLocReq),
                   tResp.statusCode == 200,
                   let tJson = try? JSONSerialization.jsonObject(with: tData) as? [String: Any],
                   let tDocs = tJson["documents"] as? [[String: Any]] {
                    for td in tDocs {
                        guard let tFields = td["fields"] as? [String: Any] else { continue }
                        let docName = (td["name"] as? String)?.components(separatedBy: "/").last ?? ""
                        let tEmail = DatabaseHelper.getString(tFields["email"] as? [String: Any]).lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
                        let keyEmail = tEmail.isEmpty ? docName.lowercased() : tEmail
                        let tLat = DatabaseHelper.getDouble(tFields["lat"] as? [String: Any])
                        let tLng = DatabaseHelper.getDouble(tFields["lng"] as? [String: Any])
                        if tLat != 0.0 && tLng != 0.0 {
                            techGpsMap[keyEmail] = (tLat, tLng)
                            techGpsMap[keyEmail.replacingOccurrences(of: "/", with: "_")] = (tLat, tLng)
                        }
                    }
                }
            }

            // 2. Lấy tọa độ các đơn vị / chi nhánh từ bảng units
            var unitCoordsMap: [String: (lat: Double, lng: Double)] = [:]
            if let unitsUrl = URL(string: "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/units?pageSize=300") {
                var uReq = URLRequest(url: unitsUrl)
                if !idToken.isEmpty { uReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
                if let (uData, uResp) = await DatabaseHelper.executeSafeRequest(uReq),
                   uResp.statusCode == 200,
                   let uJson = try? JSONSerialization.jsonObject(with: uData) as? [String: Any],
                   let uDocs = uJson["documents"] as? [[String: Any]] {
                    for ud in uDocs {
                        guard let uFields = ud["fields"] as? [String: Any] else { continue }
                        let uName = DatabaseHelper.getString(uFields["unitName"] as? [String: Any]).lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
                        let uLat = DatabaseHelper.getDouble(uFields["lat"] as? [String: Any])
                        let uLng = DatabaseHelper.getDouble(uFields["lng"] as? [String: Any])
                        if !uName.isEmpty && uLat != 0.0 && uLng != 0.0 {
                            unitCoordsMap[uName] = (uLat, uLng)
                        }
                    }
                }
            }

            // 3. Lấy phân ca làm việc tuần hiện tại
            var cal = Calendar(identifier: .gregorian)
            cal.firstWeekday = 2 // Thứ 2
            let today = Date()
            let comps = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: today)
            let currentWeekId = String(format: "%04d-W%02d", comps.yearForWeekOfYear ?? 2026, comps.weekOfYear ?? 1)
            var shiftCodeMap: [String: String] = [:]

            let dfDate = DateFormatter()
            dfDate.dateFormat = "yyyy-MM-dd"
            let todayKeyDate = dfDate.string(from: today)
            let dfDdMm = DateFormatter()
            dfDdMm.dateFormat = "dd/MM/yyyy"
            let todayKeyDdMm = dfDdMm.string(from: today)
            let weekdayIdx = (cal.component(.weekday, from: today) - 2 + 7) % 7
            let shortDays = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
            let todayKeyShort = shortDays[weekdayIdx]

            if let schedUrl = URL(string: "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/shift_schedules/\(currentWeekId)") {
                var sReq = URLRequest(url: schedUrl)
                if !idToken.isEmpty { sReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
                if let (sData, sResp) = await DatabaseHelper.executeSafeRequest(sReq),
                   sResp.statusCode == 200,
                   let sJson = try? JSONSerialization.jsonObject(with: sData) as? [String: Any],
                   let sFields = sJson["fields"] as? [String: Any],
                   let rawEntries = (sFields["entries"] as? [String: Any])?["arrayValue"] as? [String: Any],
                   let valList = rawEntries["values"] as? [[String: Any]] {
                    for v in valList {
                        guard let mapFields = (v["mapValue"] as? [String: Any])?["fields"] as? [String: Any] else { continue }
                        let empEmailRaw = DatabaseHelper.getString(mapFields["employeeEmail"] as? [String: Any])
                        let empEmail = (empEmailRaw.isEmpty ? DatabaseHelper.getString(mapFields["email"] as? [String: Any]) : empEmailRaw)
                            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        let empId = DatabaseHelper.getString(mapFields["employeeId"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        let empName = DatabaseHelper.getString(mapFields["employeeName"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        if let daysMap = (mapFields["days"] as? [String: Any])?["mapValue"] as? [String: Any],
                           let dayFields = daysMap["fields"] as? [String: Any] {
                            let code = DatabaseHelper.getString(dayFields[todayKeyDate] as? [String: Any]).isEmpty
                                ? (DatabaseHelper.getString(dayFields[todayKeyShort] as? [String: Any]).isEmpty
                                    ? DatabaseHelper.getString(dayFields[todayKeyDdMm] as? [String: Any])
                                    : DatabaseHelper.getString(dayFields[todayKeyShort] as? [String: Any]))
                                : DatabaseHelper.getString(dayFields[todayKeyDate] as? [String: Any])
                            if !code.isEmpty {
                                if !empEmail.isEmpty { shiftCodeMap["email:\(empEmail)"] = code }
                                if !empId.isEmpty { shiftCodeMap["id:\(empId)"] = code }
                                if empEmail.isEmpty && empId.isEmpty && !empName.isEmpty { shiftCodeMap["name:\(empName)"] = code }
                            }
                        }
                    }
                }
            }

            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            let onlineWindowMs: Int64 = Int64(max(1, self.ktvOfflineViolationMinutes)) * 60 * 1000

            var result: [KtvOnlineLocation] = []
            for doc in docs {
                guard let fields = doc["fields"] as? [String: Any] else { continue }
                let email = DatabaseHelper.getString(fields["email"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if email.isEmpty { continue }

                let role = DatabaseHelper.getString(fields["role"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let deptId = (DatabaseHelper.getString(fields["departmentId"] as? [String: Any]).isEmpty
                    ? DatabaseHelper.getString(fields["phongBan"] as? [String: Any])
                    : DatabaseHelper.getString(fields["departmentId"] as? [String: Any])).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let deptName = (DatabaseHelper.getString(fields["departmentName"] as? [String: Any]).isEmpty
                    ? DatabaseHelper.getString(fields["deptName"] as? [String: Any])
                    : DatabaseHelper.getString(fields["departmentName"] as? [String: Any])).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let toNghiepVu = DatabaseHelper.getString(fields["toNghiepVu"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let donVi = DatabaseHelper.getString(fields["donVi"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

                // 1. Loại trừ các vai trò không thuộc đội kỹ thuật/chuyên viên
                let isExcluded = role == "user" || role == "admin" || role == "superadmin" || role == "super_admin" || role == "helpdesk" || role == "hd" ||
                    role.contains("admin") || role.contains("helpdesk") || role.contains("nhan vien") || role.contains("nhanvien") || role.contains("nhân viên")

                // 2. Nhận diện Kỹ thuật viên (KTV)
                let isKtv = role == "ktv" || role == "technician" || role == "kythuat" || role == "ky_thuat" || role == "incident_handler" ||
                    role.contains("ktv") || role.contains("technician") || role.contains("kythuat") || role.contains("kỹ thuật")

                // 3. Nhận diện Chuyên viên (Specialist)
                let isSpecialist = role == "specialist" || role == "chuyenvien" || role == "chuyen_vien" ||
                    role.contains("specialist") || role.contains("chuyenvien") || role.contains("chuyên viên") ||
                    deptId.contains("nghiep vu") || deptId.contains("ung dung") ||
                    deptName.contains("nghiệp vụ") || deptName.contains("ứng dụng") ||
                    donVi.contains("nghiệp vụ") || donVi.contains("nghiep vu") ||
                    !toNghiepVu.isEmpty

                if isExcluded || (!isKtv && !isSpecialist) {
                    continue
                }

                let rawOnline = (fields["isOnline"] as? [String: Any])?["booleanValue"] as? Bool ?? false
                let lastActiveAt = DatabaseHelper.getInt64(fields["lastActiveAt"] as? [String: Any]) > 0
                    ? DatabaseHelper.getInt64(fields["lastActiveAt"] as? [String: Any])
                    : DatabaseHelper.getInt64(fields["lastActive"] as? [String: Any])
                let isOnDuty = (fields["isOnDuty"] as? [String: Any])?["booleanValue"] as? Bool ?? false
                // Quy tắc 0 đồng bộ 100% Server / Web / Desktop / Android: chỉ tính Online khi có heartbeat thực tế trong ngưỡng
                let isOnline = rawOnline && (lastActiveAt > 0) && ((nowMs - lastActiveAt) < onlineWindowMs)

                let name = DatabaseHelper.getString(fields["fullName"] as? [String: Any]).isEmpty
                    ? DatabaseHelper.getString(fields["name"] as? [String: Any])
                    : DatabaseHelper.getString(fields["fullName"] as? [String: Any])
                let phone = DatabaseHelper.getString(fields["phone"] as? [String: Any])
                let maNhanVien = DatabaseHelper.getString(fields["maNhanVien"] as? [String: Any]).isEmpty
                    ? DatabaseHelper.getString(fields["employeeId"] as? [String: Any])
                    : DatabaseHelper.getString(fields["maNhanVien"] as? [String: Any])
                let maKhuVuc = DatabaseHelper.getString(fields["maKhuVuc"] as? [String: Any])
                let unitName = DatabaseHelper.getString(fields["donVi"] as? [String: Any]).isEmpty
                    ? DatabaseHelper.getString(fields["departmentId"] as? [String: Any])
                    : DatabaseHelper.getString(fields["donVi"] as? [String: Any])

                var lastSeen = "Không rõ"
                if lastActiveAt > 0 {
                    let diffSeconds = (nowMs - lastActiveAt) / 1000
                    if diffSeconds < 60 { lastSeen = "Vừa xong" }
                    else if diffSeconds < 3600 { lastSeen = "\(diffSeconds / 60) phút trước" }
                    else { lastSeen = "\(diffSeconds / 3600) giờ trước" }
                }

                let violCount = Int(DatabaseHelper.getInt64(fields["offlineViolationsCount"] as? [String: Any]))
                let isBlacklisted = (fields["isBlacklisted"] as? [String: Any])?["booleanValue"] as? Bool ?? (violCount >= 5)

                let shiftCode = shiftCodeMap["email:\(email)"]
                    ?? (!maNhanVien.isEmpty ? shiftCodeMap["id:\(maNhanVien.lowercased())"] : nil)
                    ?? shiftCodeMap["name:\(name.lowercased())"]
                    ?? ""
                let offCodes = Set(["OFF", "NC", "P", "NM", "NL"])
                let isScheduledOff = offCodes.contains(shiftCode.uppercased())

                // Giải quyết tọa độ KTV (Ưu tiên: 1. Live GPS -> 2. User doc -> 3. Units -> 4. CoopmartDirectory -> 5. MaKhuVuc)
                let jitterLat = (Double(abs(email.hashValue) % 70) - 35.0) / 10000.0
                let jitterLng = (Double(abs((email + "x").hashValue) % 70) - 35.0) / 10000.0

                let liveGps = techGpsMap[email] ?? techGpsMap[email.replacingOccurrences(of: "/", with: "_")]
                let docLat = DatabaseHelper.getDouble(fields["latitude"] as? [String: Any]) != 0 ? DatabaseHelper.getDouble(fields["latitude"] as? [String: Any]) : DatabaseHelper.getDouble(fields["lat"] as? [String: Any])
                let docLng = DatabaseHelper.getDouble(fields["longitude"] as? [String: Any]) != 0 ? DatabaseHelper.getDouble(fields["longitude"] as? [String: Any]) : DatabaseHelper.getDouble(fields["lng"] as? [String: Any])

                let unitCoord = unitCoordsMap[unitName.lowercased()] ?? unitCoordsMap[donVi.lowercased()]
                let coopStore = (liveGps == nil && docLat == 0.0 && unitCoord == nil) ? CoopmartDirectory.resolve(unitName.isEmpty ? donVi : unitName) : nil

                var finalLat: Double = 0.0
                var finalLng: Double = 0.0

                if let gps = liveGps, gps.lat != 0.0 && gps.lng != 0.0 {
                    finalLat = gps.lat
                    finalLng = gps.lng
                } else if docLat != 0.0 && docLng != 0.0 {
                    finalLat = docLat
                    finalLng = docLng
                } else if let uc = unitCoord, uc.lat != 0.0 && uc.lng != 0.0 {
                    finalLat = uc.lat + jitterLat
                    finalLng = uc.lng + jitterLng
                } else if let cs = coopStore, cs.lat != 0.0 && cs.lng != 0.0 {
                    finalLat = cs.lat + jitterLat
                    finalLng = cs.lng + jitterLng
                } else {
                    let parentKv = maKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines).uppercased().split(separator: "-").first.map(String.init) ?? ""
                    switch parentKv {
                    case "HCM1": finalLat = 10.7769 + jitterLat; finalLng = 106.7009 + jitterLng
                    case "HCM2": finalLat = 10.7550 + jitterLat; finalLng = 106.6600 + jitterLng
                    case "HCM3": finalLat = 10.8000 + jitterLat; finalLng = 106.7200 + jitterLng
                    case "HO": finalLat = 10.7829 + jitterLat; finalLng = 106.6959 + jitterLng
                    default: finalLat = 10.7769 + jitterLat; finalLng = 106.7009 + jitterLng
                    }
                }

                result.append(KtvOnlineLocation(
                    name: name.isEmpty ? email : name,
                    email: email,
                    maNhanVien: maNhanVien,
                    phone: phone,
                    maKhuVuc: maKhuVuc,
                    unitName: unitName.isEmpty ? role : unitName,
                    isOnline: isOnline,
                    lastSeen: lastSeen,
                    lastActiveAt: lastActiveAt,
                    latitude: finalLat,
                    longitude: finalLng,
                    role: role,
                    departmentId: deptId,
                    departmentName: deptName,
                    isSpecialist: isSpecialist,
                    todayShiftCode: shiftCode,
                    isScheduledOff: isScheduledOff,
                    violationsThisMonth: violCount,
                    isBlacklisted: isBlacklisted,
                    isOnDuty: isOnDuty,
                    onDutyShift: DatabaseHelper.getString(fields["onDutyShift"] as? [String: Any]),
                    isClusterLeader: (fields["isClusterLeader"] as? [String: Any])?["booleanValue"] as? Bool ?? false
                ))
            }

            result.sort { $0.isOnline && !$1.isOnline }
            self.ktvTechnicians = result
            self.isLoadingKtvs = false
        }
    }

    // MARK: - GÁN / ĐỔI / XÓA CA TRỰC HÔM NAY CHO KTV (ĐỒNG BỘ 1:1 ANDROID/WEB/DESKTOP)
    public func assignShiftForTech(tech: KtvOnlineLocation, newCode: String) async -> Bool {
        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleanComp.isEmpty else { return false }

        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2 // Thứ 2
        cal.minimumDaysInFirstWeek = 4
        let today = Date()
        let weekday = cal.component(.weekday, from: today)
        let daysFromMonday = (weekday + 5) % 7
        let thisMonday = cal.date(byAdding: .day, value: -daysFromMonday, to: cal.startOfDay(for: today)) ?? today
        let year = cal.component(.yearForWeekOfYear, from: thisMonday)
        let week = cal.component(.weekOfYear, from: thisMonday)
        let wId = String(format: "%04d-W%02d", year, week)

        let dfDate = DateFormatter()
        dfDate.dateFormat = "yyyy-MM-dd"
        let todayDateKey = dfDate.string(from: today)

        let dfDdMm = DateFormatter()
        dfDdMm.dateFormat = "dd/MM/yyyy"
        let todayDdMm = dfDdMm.string(from: today)

        let weekdayIdx = (cal.component(.weekday, from: today) - 2 + 7) % 7
        let shortDays = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
        let todayKeyShort = shortDays[weekdayIdx]

        let todayDdMmHyphen = todayDdMm.replacingOccurrences(of: "/", with: "-")
        let todayMonthDay = String(todayDateKey.suffix(5))
        let todayDdMmShort = String(todayDdMm.prefix(5))
        let todayDdMmShortHyphen = todayDdMmShort.replacingOccurrences(of: "/", with: "-")

        let allTodayKeys = [
            todayDateKey,
            todayKeyShort,
            todayDdMm,
            todayDdMmHyphen,
            todayMonthDay,
            todayDdMmShort,
            todayDdMmShortHyphen
        ].map { $0.lowercased() }

        let cleanCode = newCode.trimmingCharacters(in: .whitespacesAndNewlines)

        // 1. Fetch current week's schedule
        let schedUrlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/shift_schedules/\(wId)"
        guard let schedUrl = URL(string: schedUrlStr) else { return false }

        var getReq = URLRequest(url: schedUrl)
        if !idToken.isEmpty { getReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }

        var currentEntries: [[String: Any]] = []
        var existingWeekStart: Int64 = Int64(thisMonday.timeIntervalSince1970 * 1000)

        if let (sData, sResp) = await DatabaseHelper.executeSafeRequest(getReq),
           sResp.statusCode == 200,
           let sJson = try? JSONSerialization.jsonObject(with: sData) as? [String: Any],
           let sFields = sJson["fields"] as? [String: Any] {
            let ws = DatabaseHelper.getInt64(sFields["weekStart"] as? [String: Any])
            if ws > 0 {
                existingWeekStart = ws
            }
            if let rawEntries = (sFields["entries"] as? [String: Any])?["arrayValue"] as? [String: Any],
               let valList = rawEntries["values"] as? [[String: Any]] {
                for v in valList {
                    if let mapVal = v["mapValue"] as? [String: Any],
                       let f = mapVal["fields"] as? [String: Any] {
                        currentEntries.append(f)
                    }
                }
            }
        }

        // 2. Tìm KTV trong entries
        let targetId = tech.mnvDisplay.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let targetName = tech.name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let targetEmail = tech.email.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)

        var foundIndex = -1
        var bestPriority = Int.max
        for (i, entryFields) in currentEntries.enumerated() {
            let eId = DatabaseHelper.getString(entryFields["employeeId"] as? [String: Any]).lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            let eName = DatabaseHelper.getString(entryFields["employeeName"] as? [String: Any]).lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            let eEmailRaw = DatabaseHelper.getString(entryFields["employeeEmail"] as? [String: Any])
            let eEmail = (eEmailRaw.isEmpty ? DatabaseHelper.getString(entryFields["email"] as? [String: Any]) : eEmailRaw)
                .lowercased().trimmingCharacters(in: .whitespacesAndNewlines)

            let emailConflict = !targetEmail.isEmpty && !eEmail.isEmpty && eEmail != targetEmail
            let idConflict = !targetId.isEmpty && !eId.isEmpty && eId != targetId

            let prio: Int
            if !targetEmail.isEmpty && !eEmail.isEmpty && eEmail == targetEmail { prio = 1 }
            else if !emailConflict && !targetId.isEmpty && !eId.isEmpty && eId == targetId { prio = 2 }
            else if !emailConflict && !targetEmail.isEmpty && eId == targetEmail { prio = 2 }
            else if !emailConflict && !idConflict && !targetName.isEmpty && eName == targetName { prio = 3 }
            else { prio = Int.max }

            if prio < bestPriority {
                bestPriority = prio
                foundIndex = i
                if prio == 1 { break }
            }
        }

        if foundIndex >= 0 {
            var entryFields = currentEntries[foundIndex]
            var daysFields: [String: Any] = [:]
            if let daysObj = (entryFields["days"] as? [String: Any])?["mapValue"] as? [String: Any],
               let existingDays = daysObj["fields"] as? [String: Any] {
                daysFields = existingDays
            }

            // Xóa sạch toàn bộ key của ngày hôm nay
            for key in allTodayKeys {
                daysFields.removeValue(forKey: key)
                daysFields.removeValue(forKey: key.uppercased())
            }

            // Nếu có mã ca mới, thêm vào
            if !cleanCode.isEmpty {
                daysFields[todayDateKey] = ["stringValue": cleanCode]
                daysFields[todayKeyShort] = ["stringValue": cleanCode]
                daysFields[todayDdMm] = ["stringValue": cleanCode]
            }

            entryFields["days"] = ["mapValue": ["fields": daysFields]]
            currentEntries[foundIndex] = entryFields
        } else if !cleanCode.isEmpty {
            // Thêm mới entry nếu KTV chưa có trong bảng
            let newDays: [String: Any] = [
                todayDateKey: ["stringValue": cleanCode],
                todayKeyShort: ["stringValue": cleanCode],
                todayDdMm: ["stringValue": cleanCode]
            ]
            let newEntryFields: [String: Any] = [
                "employeeId": ["stringValue": tech.mnvDisplay.isEmpty ? tech.maNhanVien : tech.mnvDisplay],
                "employeeName": ["stringValue": tech.name],
                "employeeEmail": ["stringValue": tech.email],
                "maKhuVuc": ["stringValue": tech.maKhuVuc],
                "donVi": ["stringValue": tech.unitName],
                "days": ["mapValue": ["fields": newDays]]
            ]
            currentEntries.append(newEntryFields)
        }

        // 3. Chuẩn bị payload lưu lại lên Firestore
        let entryValues: [[String: Any]] = currentEntries.map { f in
            ["mapValue": ["fields": f]]
        }

        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let patchUrlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/shift_schedules/\(wId)?updateMask.fieldPaths=entries&updateMask.fieldPaths=updatedAt&updateMask.fieldPaths=updatedBy&updateMask.fieldPaths=weekStart"
        guard let patchUrl = URL(string: patchUrlStr) else { return false }

        var patchReq = URLRequest(url: patchUrl)
        patchReq.httpMethod = "PATCH"
        if !idToken.isEmpty { patchReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
        patchReq.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: Any] = [
            "fields": [
                "weekStart": ["integerValue": String(existingWeekStart)],
                "updatedBy": ["stringValue": user.email],
                "updatedAt": ["integerValue": String(now)],
                "entries": ["arrayValue": ["values": entryValues]]
            ]
        ]
        patchReq.httpBody = try? JSONSerialization.data(withJSONObject: body)

        let patchResult = await DatabaseHelper.executeSafeRequest(patchReq)
        let success = (patchResult?.1.statusCode == 200)

        if success {
            await MainActor.run {
                if let idx = self.ktvTechnicians.firstIndex(where: { $0.id == tech.id }) {
                    var updated = self.ktvTechnicians[idx]
                    updated.todayShiftCode = cleanCode
                    let offCodes = Set(["OFF", "NC", "P", "NM", "NL"])
                    updated.isScheduledOff = offCodes.contains(cleanCode.uppercased())
                    self.ktvTechnicians[idx] = updated
                }
            }
        }

        return success
    }

    // MARK: - RATING REPORT KPIs (SupportRatingReportScreen.kt)
    public func fetchKtvStats() async {
        isLoadingStats = true
        guard let all = await fetchAllTicketsFromFirestore() else {
            self.isLoadingStats = false
            return
        }

        var ticketsByKtv: [String: [SupportTicket]] = [:]
        var stars: [Int: Int] = [1: 0, 2: 0, 3: 0, 4: 0, 5: 0]
        var totalRatingSum = 0
        var totalRatedCount = 0
        var satisfiedCount = 0
        var dissatisfiedCount = 0

        var feedbacks: [SupportTicket] = []

        for t in all {
            let rating = t.effectiveRating
            if rating > 0 {
                stars[rating, default: 0] += 1
                totalRatingSum += rating
                totalRatedCount += 1
                if rating >= 4 { satisfiedCount += 1 }
                if rating <= 2 { dissatisfiedCount += 1 }

                if !t.feedback.isEmpty {
                    feedbacks.append(t)
                }
            }

            if !t.assignedToEmail.isEmpty {
                ticketsByKtv[t.assignedToEmail, default: []].append(t)
            }
        }

        var stats: [KtvStat] = []
        for (email, tickets) in ticketsByKtv {
            let total = tickets.count
            let closed = tickets.filter { $0.isClosed }.count
            var name = tickets.first?.assignedToName ?? ""
            if name.isEmpty { name = email }
            let deptName = tickets.first?.assignedDepartmentName ?? ""

            var totalRating = 0.0
            var ratedCount = 0
            var totalHours = 0.0
            var resolvedCount = 0
            var withinSlaCount = 0

            for t in tickets {
                let r = t.effectiveRating
                if r > 0 {
                    totalRating += Double(r)
                    ratedCount += 1
                }
                let finishTime = t.resolvedAt > 0 ? t.resolvedAt : t.closedAt
                if finishTime > t.createdAt && t.createdAt > 0 {
                    let hours = Double(finishTime - t.createdAt) / (1000.0 * 3600.0)
                    totalHours += hours
                    resolvedCount += 1
                    let limitHours = Double(t.getSlaTargetMinutes()) / 60.0
                    if hours <= limitHours { withinSlaCount += 1 }
                }
            }

            let avgRating = ratedCount > 0 ? totalRating / Double(ratedCount) : 0.0
            let avgRes = resolvedCount > 0 ? totalHours / Double(resolvedCount) : 0.0
            let slaRate = total > 0 ? (Double(withinSlaCount) / Double(total)) * 100.0 : 0.0

            stats.append(KtvStat(
                email: email,
                name: name,
                departmentName: deptName,
                totalTickets: total,
                closedTickets: closed,
                totalRatings: ratedCount,
                avgRating: avgRating,
                avgResolutionHours: avgRes,
                slaComplianceRate: slaRate
            ))
        }

        self.ktvStats = stats.sorted { $0.avgRating > $1.avgRating }
        self.starCounts = stars
        self.totalRatedTickets = totalRatedCount
        self.averageRating = totalRatedCount > 0 ? Double(totalRatingSum) / Double(totalRatedCount) : 0.0
        self.satisfactionRate = totalRatedCount > 0 ? (Double(satisfiedCount) / Double(totalRatedCount)) * 100.0 : 0.0
        self.dissatisfactionRate = totalRatedCount > 0 ? (Double(dissatisfiedCount) / Double(totalRatedCount)) * 100.0 : 0.0
        self.recentFeedbacks = feedbacks.sorted { $0.feedbackAt > $1.feedbackAt }
        self.isLoadingStats = false
    }

    private func fetchAllTicketsFromFirestore() async -> [SupportTicket]? {
        let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId):runQuery"
        guard let url = URL(string: urlStr) else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let queryPayload: [String: Any] = [
            "structuredQuery": [
                "from": [["collectionId": "support_tickets"]],
                "orderBy": [
                    ["field": ["fieldPath": "createdAt"], "direction": "DESCENDING"]
                ],
                "limit": 500
            ]
        ]

        guard let bodyData = try? JSONSerialization.data(withJSONObject: queryPayload) else { return nil }
        request.httpBody = bodyData

        guard let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(request),
              httpResponse.statusCode == 200,
              let results = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return nil
        }

        return results.compactMap { item in
            guard let doc = item["document"] as? [String: Any],
                  let name = doc["name"] as? String,
                  let fields = doc["fields"] as? [String: Any] else { return nil }
            let id = name.components(separatedBy: "/").last ?? ""

            return SupportTicket(
                id: id,
                creatorEmail: DatabaseHelper.getString(fields["creatorEmail"] as? [String: Any]),
                creatorName: DatabaseHelper.getString(fields["creatorName"] as? [String: Any]),
                subject: DatabaseHelper.getString(fields["subject"] as? [String: Any]),
                status: DatabaseHelper.getString(fields["status"] as? [String: Any]),
                priority: DatabaseHelper.getString(fields["priority"] as? [String: Any]),
                createdAt: DatabaseHelper.getInt64(fields["createdAt"] as? [String: Any]),
                donVi: DatabaseHelper.getString(fields["donVi"] as? [String: Any]),
                rating: DatabaseHelper.getInt(fields["rating"] as? [String: Any]),
                feedback: DatabaseHelper.getString(fields["feedback"] as? [String: Any]),
                feedbackAt: DatabaseHelper.getInt64(fields["feedbackAt"] as? [String: Any]),
                assignedDepartmentName: DatabaseHelper.getString(fields["assignedDepartmentName"] as? [String: Any]),
                assignedToEmail: DatabaseHelper.getString(fields["assignedToEmail"] as? [String: Any]),
                assignedToName: DatabaseHelper.getString(fields["assignedToName"] as? [String: Any]),
                closedAt: DatabaseHelper.getInt64(fields["closedAt"] as? [String: Any]),
                isAutoRated: DatabaseHelper.getBool(fields["isAutoRated"] as? [String: Any]),
                isInvalid: DatabaseHelper.getBool(fields["isInvalid"] as? [String: Any])
            )
        }
    }
    // MARK: - MIỄN TRỪ KPI KHÁCH QUAN (ĐỒNG BỘ 1:1 VỚI ANDROID & WEB)
    public func updateObjectiveExclusion(
        ticketId: String,
        isExcluded: Bool,
        reason: String,
        completion: ((Bool) -> Void)? = nil
    ) {
        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let cleanReason = isExcluded ? reason.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let actor = user.fullName.isEmpty ? user.email : user.fullName
        Task {
            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/support_tickets/\(ticketId)?updateMask.fieldPaths=isObjectiveExclusion&updateMask.fieldPaths=objectiveExclusionReason&updateMask.fieldPaths=objectiveExclusionBy&updateMask.fieldPaths=objectiveExclusionAt&updateMask.fieldPaths=updatedAt"
            guard let url = URL(string: urlStr) else {
                await MainActor.run { completion?(false) }
                return
            }
            var req = URLRequest(url: url)
            req.httpMethod = "PATCH"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if !idToken.isEmpty { req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
            let body: [String: Any] = [
                "fields": [
                    "isObjectiveExclusion": ["booleanValue": isExcluded],
                    "objectiveExclusionReason": ["stringValue": cleanReason],
                    "objectiveExclusionBy": ["stringValue": isExcluded ? actor : ""],
                    "objectiveExclusionAt": ["integerValue": "\(isExcluded ? nowMs : 0)"],
                    "updatedAt": ["integerValue": "\(nowMs)"]
                ]
            ]
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
            let ok: Bool
            if let (_, httpResp) = await DatabaseHelper.executeSafeRequest(req), (200...299).contains(httpResp.statusCode) {
                ok = true
                await MainActor.run { self.fetchTicketsSilent() }
            } else {
                ok = false
            }
            await MainActor.run { completion?(ok) }
        }
    }
}

// MARK: - EXTENSION HELPER
extension Int64 {
    func coerceAtLeast(_ other: Int64) -> Int64 {
        return self > other ? self : other
    }
}
