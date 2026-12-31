import SwiftUI
import UIKit
import UserNotifications

// MARK: - HOME VIEW MODEL (ĐỒNG BỘ 1:1 VỚI HOMESCREEN.KT TRÊN ANDROID)
public struct UserRatingBucket: Decodable {
    public let avg: Double
    public let count: Int
    public let s5: Int
    public let s4: Int
    public let s3: Int
    public let s2: Int
    public let s1: Int
}

public struct UserRatingSummary: Decodable {
    public let eligible: Bool
    public let monthLabel: String
    public let month: UserRatingBucket
    public let today: UserRatingBucket
}

@MainActor
public class HomeViewModel: ObservableObject {
    @Published public var user: User
    @Published public var companyId: String
    @Published public var idToken: String

    @Published public var devices: [ThietBi] = []
    @Published public var totalDevicesCount: Int = 0
    @Published public var openTicketsCount: Int = 0
    @Published public var pendingStaffCount: Int = 0
    @Published public var unreadNotificationCount: Int = 0
    @Published public var ratingSummary: UserRatingSummary? = nil
    @Published public var isLoading: Bool = false
    @Published public var isUploadingAvatar: Bool = false

    // Cấu hình Banner chạy chữ doanh nghiệp (đồng bộ 1:1 theo Android NotificationHelper & MainActivity)
    @Published public var isCompanyBannerActive: Bool = false
    @Published public var companyBannerText: String = ""
    @Published public var companyBannerType: String = "INFO"

    // Cấu hình tính năng phân quyền Helpdesk
    @Published public var allowHelpdeskUserManagement: Bool = false

    // Cấu hình Bật/Tắt module Quản lý thiết bị, Chấm công & Chế độ Bảo trì (đồng bộ Web/Desktop/Android/iOS)
    @Published public var enableDeviceManagement: Bool = UserDefaults.standard.object(forKey: "enableDeviceManagement") as? Bool ?? false
    @Published public var enableAttendance: Bool = true
    @Published public var isMaintenanceMode: Bool = false
    @Published public var maintenanceMessage: String = "Hệ thống đang bảo trì định kỳ. Vui lòng quay lại sau."
    @Published public var lockUserRatingReport: Bool = true
    @Published public var lockUserAttendance: Bool = true
    @Published public var isAccountDisabled: Bool = false
    @Published public var disabledReasonMessage: String = ""
    private var isCompanyDeviceEnabled: Bool = UserDefaults.standard.object(forKey: "enableDeviceManagement") as? Bool ?? false
    private var isGlobalDeviceEnabled: Bool = true
    private var isCompanyMaint: Bool = false
    private var isGlobalMaint: Bool = false
    private var companyMaintMsg: String = ""
    private var globalMaintMsg: String = ""

    private func updateDeviceManagementState() {
        let newState = isCompanyDeviceEnabled && isGlobalDeviceEnabled
        if self.enableDeviceManagement != newState {
            self.enableDeviceManagement = newState
            UserDefaults.standard.set(newState, forKey: "enableDeviceManagement")
        }
    }

    private func updateMaintenanceState() {
        self.isMaintenanceMode = isCompanyMaint || isGlobalMaint
        if isGlobalMaint && !globalMaintMsg.isEmpty {
            self.maintenanceMessage = globalMaintMsg
        } else if isCompanyMaint && !companyMaintMsg.isEmpty {
            self.maintenanceMessage = companyMaintMsg
        } else {
            self.maintenanceMessage = "Hệ thống đang bảo trì định kỳ. Vui lòng quay lại sau."
        }
    }

    // Modal đổi mật khẩu
    @Published public var showChangePasswordModal: Bool = false
    @Published public var showOverflowMenu: Bool = false

    private var syncTimer: Timer? = nil
    private var sseObserver: NSObjectProtocol? = nil
    private var lastSseRefreshAt: Date = .distantPast
    private var isLoadingDashboardTask: Bool = false
    private var lastDashboardLoadedAt: Date = .distantPast

    public init(user: User, companyId: String, idToken: String) {
        self.user = user
        self.companyId = companyId.isEmpty ? "SGCOOP" : companyId
        self.idToken = idToken
    }

    deinit {
        syncTimer?.invalidate()
        if let obs = sseObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    public func startRealtimeSync(startSse: Bool = true) {
        stopRealtimeSync()
        if startSse {
            SseRealtimeClient.shared.start(idToken: idToken)
        }

        sseObserver = NotificationCenter.default.addObserver(
            forName: SseRealtimeClient.didReceiveChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self = self,
                  let col = note.userInfo?["collectionPath"] as? String else { return }
            let docId = (note.userInfo?["docId"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let lower = col.lowercased()
            let myEmailLower = self.user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let isMyUserDoc = (lower == "users" || lower.hasSuffix("/users")) && (docId.isEmpty || docId == myEmailLower)
            let isRelevant = isMyUserDoc ||
                lower.contains("system_config") ||
                lower.hasSuffix("/config") ||
                lower == "config" ||
                lower == "companies" ||
                lower.contains("notifications") ||
                lower.contains("support_tickets")
            guard isRelevant else { return }
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                let now = Date()
                if isMyUserDoc {
                    // Tránh vòng lặp tự kích hoạt từ nhịp tim PresenceHelper 45s của chính thiết bị này
                    if now.timeIntervalSince(self.lastSseRefreshAt) < 25.0 { return }
                    self.lastSseRefreshAt = now
                    await self.fetchUserProfileRealtime()
                    return
                }
                if lower == "companies" {
                    // Luôn cập nhật ngay cấu hình doanh nghiệp / Banner / Bảo trì (không bị nuốt bởi throttle từ ticket/user)
                    await self.fetchCompanyBanner()
                    return
                }
                if now.timeIntervalSince(self.lastSseRefreshAt) < 1.5 { return }
                self.lastSseRefreshAt = now
                if lower.contains("support_tickets") {
                    await self.fetchOpenTickets()
                    return
                }
                await self.fetchCompanyBanner()
                await self.fetchGlobalControls()
                await self.fetchSystemToggleConfig()
                if lower.contains("notifications") {
                    await self.fetchUnreadNotifications()
                }
            }
        }

        // Fallback định kỳ 60s (khi SSE ổn định) để bảo toàn đồng bộ tuyệt đối
        syncTimer = Timer.scheduledTimer(withTimeInterval: 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                await self.fetchUserProfileRealtime()
                await self.fetchUnreadNotifications()
                await self.fetchCompanyBanner()
                await self.fetchGlobalControls()
                await self.fetchSystemToggleConfig()
            }
        }
    }

    public func stopRealtimeSync() {
        syncTimer?.invalidate()
        syncTimer = nil
        if let obs = sseObserver {
            NotificationCenter.default.removeObserver(obs)
            sseObserver = nil
        }
    }

    // MARK: - TẢI TOÀN BỘ DỮ LIỆU DASHBOARD TRANG CHỦ
    public func loadDashboardData(force: Bool = true) {
        if isLoadingDashboardTask { return }
        if !force && Date().timeIntervalSince(lastDashboardLoadedAt) < 12.0 {
            return
        }
        isLoadingDashboardTask = true
        lastDashboardLoadedAt = Date()
        isLoading = true
        Task {
            defer {
                self.isLoading = false
                self.isLoadingDashboardTask = false
            }
            await fetchUserProfileRealtime()
            await fetchCompanyBanner()
            await fetchSystemToggleConfig()
            await fetchGlobalControls()
            if self.enableDeviceManagement {
                await fetchDevices(summaryOnly: true)
            }
            await fetchOpenTickets()
            await fetchUnreadNotifications()
            await fetchMyRatingSummary()
            if self.sseObserver == nil {
                self.startRealtimeSync()
            }
        }
    }

    // MARK: - TẢI TÓM TẮT SAO ĐÁNH GIÁ CÁ NHÂN (TRONG THÁNG & HÔM NAY)
    public func fetchMyRatingSummary() async {
        let isEligibleRole = user.isAdmin || user.isHelpDesk || user.isTechnician || user.isSpecialist
        guard isEligibleRole, !companyId.isEmpty else {
            self.ratingSummary = nil
            return
        }
        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let baseUrl = ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let urlStr = "\(baseUrl)/api/companies/\(cleanComp)/users/me/rating-summary"
        guard let url = URL(string: urlStr) else { return }

        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if !idToken.isEmpty {
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        }

        guard let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(request),
              (200...299).contains(httpResponse.statusCode),
              let decoded = try? JSONDecoder().decode(UserRatingSummary.self, from: data) else {
            return
        }
        self.ratingSummary = decoded
    }

    // MARK: - TẢI CẤU HÌNH BANNER DOANH NGHIỆP
    public func fetchCompanyBanner() async {
        guard !companyId.isEmpty else { return }
        let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)"
        guard let url = URL(string: urlStr) else { return }

        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if !idToken.isEmpty {
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        }

        guard let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(request),
              httpResponse.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let fields = json["fields"] as? [String: Any] else {
            return
        }

        let active = DatabaseHelper.getBool(fields["isBannerActive"] as? [String: Any])
        let text = DatabaseHelper.getString(fields["bannerText"] as? [String: Any])
        let type = DatabaseHelper.getString(fields["bannerType"] as? [String: Any])
        let devMgmt = DatabaseHelper.getBool(fields["enableDeviceManagement"] as? [String: Any], defaultValue: true)
        let attMgmt = DatabaseHelper.getBool(fields["enableAttendance"] as? [String: Any], defaultValue: true)
        let compMaint = DatabaseHelper.getBool(fields["isMaintenance"] as? [String: Any], defaultValue: false)
        let compMaintMsgStr = DatabaseHelper.getString(fields["maintenanceMsg"] as? [String: Any])

        let nextType = type.isEmpty ? "INFO" : type
        if self.isCompanyBannerActive != active { self.isCompanyBannerActive = active }
        if self.companyBannerText != text { self.companyBannerText = text }
        if self.companyBannerType != nextType { self.companyBannerType = nextType }
        if self.isCompanyDeviceEnabled != devMgmt { self.isCompanyDeviceEnabled = devMgmt }
        if self.enableAttendance != attMgmt { self.enableAttendance = attMgmt }
        if self.isCompanyMaint != compMaint { self.isCompanyMaint = compMaint }
        if self.companyMaintMsg != compMaintMsgStr { self.companyMaintMsg = compMaintMsgStr }
        self.updateDeviceManagementState()
        self.updateMaintenanceState()
    }

    // MARK: - TẢI CẤU HÌNH PHÂN QUYỀN HELPDESK (SYSTEM_TOGGLE_CONFIG)
    public func fetchSystemToggleConfig() async {
        guard !companyId.isEmpty else { return }
        let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/system_config/system_toggle_config"
        guard let url = URL(string: urlStr) else { return }

        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if !idToken.isEmpty {
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        }

        guard let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(request),
              httpResponse.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let fields = json["fields"] as? [String: Any] else {
            if self.allowHelpdeskUserManagement != false { self.allowHelpdeskUserManagement = false }
            return
        }

        let nextAllow = DatabaseHelper.getBool(fields["allowHelpdeskUserManagement"] as? [String: Any])
        if self.allowHelpdeskUserManagement != nextAllow {
            self.allowHelpdeskUserManagement = nextAllow
        }
    }

    // MARK: - TẢI CẤU HÌNH ĐIỀU KHIỂN TOÀN CẦU (GLOBAL_CONTROLS)
    public func fetchGlobalControls() async {
        let urlStr = "\(ServerConfig.documentsBaseUrl)/system_config/global_controls"
        guard let url = URL(string: urlStr) else { return }

        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if !idToken.isEmpty {
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        }

        guard let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(request),
              httpResponse.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let fields = json["fields"] as? [String: Any] else {
            return
        }

        let nextGlobalDev: Bool
        if let devToggle = fields["enableDeviceManagement"] as? [String: Any] {
            nextGlobalDev = DatabaseHelper.getBool(devToggle, defaultValue: true)
        } else {
            nextGlobalDev = true
        }
        let nextGlobalMaint = DatabaseHelper.getBool(fields["masterMaintenance"] as? [String: Any], defaultValue: false)
        let nextGlobalMaintMsg = DatabaseHelper.getString(fields["masterMaintenanceMsg"] as? [String: Any])
        let nextLockRating = DatabaseHelper.getBool(fields["lockUserRatingReport"] as? [String: Any], defaultValue: true)
        let nextLockAtt = DatabaseHelper.getBool(fields["lockUserAttendance"] as? [String: Any], defaultValue: true)
        if self.isGlobalDeviceEnabled != nextGlobalDev { self.isGlobalDeviceEnabled = nextGlobalDev }
        if self.isGlobalMaint != nextGlobalMaint { self.isGlobalMaint = nextGlobalMaint }
        if self.globalMaintMsg != nextGlobalMaintMsg { self.globalMaintMsg = nextGlobalMaintMsg }
        if self.lockUserRatingReport != nextLockRating { self.lockUserRatingReport = nextLockRating }
        if self.lockUserAttendance != nextLockAtt { self.lockUserAttendance = nextLockAtt }
        self.updateDeviceManagementState()
        self.updateMaintenanceState()
    }

    // MARK: - CẬP NHẬT BANNER DOANH NGHIỆP
    public func updateCompanyBanner(text: String, type: String = "INFO", isActive: Bool = true) async throws {
        let comp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !comp.isEmpty else { return }

        let cleanText = text.replacingOccurrences(of: "\r\n", with: "  •  ")
            .replacingOccurrences(of: "\n", with: "  •  ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)?updateMask.fieldPaths=bannerText&updateMask.fieldPaths=bannerType&updateMask.fieldPaths=isBannerActive&updateMask.fieldPaths=bannerUpdatedAt"
        guard let url = URL(string: urlStr) else { return }

        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let body: [String: Any] = [
            "fields": [
                "bannerText": ["stringValue": cleanText],
                "bannerType": ["stringValue": type],
                "isBannerActive": ["booleanValue": isActive],
                "bannerUpdatedAt": ["integerValue": String(now)]
            ]
        ]

        guard let jsonData = try? JSONSerialization.data(withJSONObject: body) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !idToken.isEmpty {
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = jsonData

        if let (_, response) = await DatabaseHelper.executeSafeRequest(request),
           (200...299).contains(response.statusCode) {
            await MainActor.run {
                self.companyBannerText = cleanText
                self.companyBannerType = type
                self.isCompanyBannerActive = isActive
            }
        }
    }

    // MARK: - 1. TẢI HỒ SƠ NGƯỜI DÙNG MỚI NHẤT TỪ FIRESTORE
    public func fetchUserProfileRealtime() async {
        let cleanEmail = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleanEmail.isEmpty else { return }

        let comp = companyId.isEmpty ? "SGCOOP" : companyId
        let urls = [
            "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/users/\(cleanEmail)",
            "\(ServerConfig.documentsBaseUrl)/users/\(cleanEmail)"
        ]

        for urlStr in urls {
            guard let url = URL(string: urlStr) else { continue }
            var request = URLRequest(url: url)
            if !idToken.isEmpty {
                request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            }

            guard let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(request),
                  httpResponse.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let fields = json["fields"] as? [String: Any] else {
                continue
            }

            // Gộp mọi thay đổi vào bản sao cục bộ rồi chỉ gán 1 lần duy nhất nếu thực sự thay đổi (tránh 12 lần re-render gốc!)
            var updated = self.user

            let newName = DatabaseHelper.getFirstNonEmptyString(fields, keys: ["fullName", "name", "hoTen"])
            if !newName.isEmpty { updated.fullName = newName }

            let resolvedPhone = DatabaseHelper.resolvePhone(fields)
            if !resolvedPhone.isEmpty { updated.phone = resolvedPhone }

            let newRole = DatabaseHelper.getString(fields["role"] as? [String: Any])
            if !newRole.isEmpty { updated.role = newRole }

            let newDept = DatabaseHelper.getString(fields["departmentId"] as? [String: Any])
            let altDept = DatabaseHelper.getString(fields["phongBan"] as? [String: Any])
            if !newDept.isEmpty { updated.departmentId = newDept }
            else if !altDept.isEmpty { updated.departmentId = altDept }

            let newDonVi = DatabaseHelper.getString(fields["donVi"] as? [String: Any])
            let altDonVi = DatabaseHelper.getString(fields["tenDonVi"] as? [String: Any])
            let unitId = DatabaseHelper.getString(fields["unitId"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)
            var donViVal = (!newDonVi.isEmpty ? newDonVi : altDonVi).trimmingCharacters(in: .whitespacesAndNewlines)
            for prefix in ["Tất cả đơn vị (SGCOOP) - ", "Tất cả đơn vị(SGCOOP) - ", "Tất cả đơn vị - ", "ALL - ", "SGCOOP - "] {
                if donViVal.lowercased().hasPrefix(prefix.lowercased()) {
                    donViVal = String(donViVal.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            let unitIdLower = unitId.lowercased()
            let isGenericUnitId = unitId.isEmpty || unitIdLower == "all" || unitIdLower == "sgcoop" || unitIdLower.contains("tất cả đơn vị")
            if !isGenericUnitId && donViVal.isEmpty {
                donViVal = unitId
            }
            if !donViVal.isEmpty { updated.donVi = donViVal }
            let newMaKhuVuc = DatabaseHelper.getString(fields["maKhuVuc"] as? [String: Any])
            if !newMaKhuVuc.isEmpty { updated.maKhuVuc = newMaKhuVuc }

            let newAvatar = DatabaseHelper.getFirstNonEmptyString(fields, keys: ["profileImageUrl", "avatarUrl", "photoUrl"])
            if !newAvatar.isEmpty { updated.avatarUrl = newAvatar }

            let newToNghiepVu = DatabaseHelper.getString(fields["toNghiepVu"] as? [String: Any])
            if !newToNghiepVu.isEmpty { updated.toNghiepVu = newToNghiepVu }

            if let isLeaderDict = fields["isClusterLeader"] as? [String: Any] {
                updated.isClusterLeader = DatabaseHelper.getBool(isLeaderDict, defaultValue: false)
            }

            if let permsArr = (fields["permissions"] as? [String: Any])?["arrayValue"] as? [String: Any],
               let values = permsArr["values"] as? [[String: Any]] {
                updated.permissions = values.compactMap { $0["stringValue"] as? String }
            }

            let newStatus = DatabaseHelper.getString(fields["status"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !newStatus.isEmpty {
                updated.status = newStatus.uppercased()
            }
            let dReason = DatabaseHelper.getString(fields["disabledReason"] as? [String: Any])
            updated.disabledReason = dReason

            if updated != self.user {
                self.user = updated
            }

            let statusUpper = updated.status.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if !updated.isSuperAdmin && (statusUpper == "DISABLED" || statusUpper == "LOCKED") {
                if self.disabledReasonMessage != dReason { self.disabledReasonMessage = dReason }
                if !self.isAccountDisabled { self.isAccountDisabled = true }
            }

            break
        }
    }

    // MARK: - 2. TẢI DANH SÁCH THIẾT BỊ (ƯU TIÊN SERVER REST API + GIẢI MÃ JSON NGOÀI MAIN THREAD)
    public func fetchDevices(summaryOnly: Bool = false) async {
        let isFullAccess = user.isAdmin || user.isSuperAdmin || user.isHelpDesk || user.isWarehouse
        let cleanComp = (companyId.isEmpty ? "SGCOOP" : companyId).uppercased()
        let base = ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        // 1. Lấy tổng số lượng chuẩn RBAC từ /devices/summary (~200 byte, không cần tải 20 trang thiết bị khi chỉ ở Trang chủ!)
        var summaryTotal: Int? = nil
        if let sUrl = URL(string: "\(base)/api/companies/\(cleanComp)/devices/summary") {
            var sReq = URLRequest(url: sUrl)
            sReq.setValue("application/json", forHTTPHeaderField: "Accept")
            if !idToken.isEmpty { sReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
            if let (sData, sResp) = await DatabaseHelper.executeSafeRequest(sReq),
               sResp.statusCode == 200 {
                let parsedTotal: Int? = await Task.detached(priority: .userInitiated) {
                    guard let sJson = try? JSONSerialization.jsonObject(with: sData) as? [String: Any],
                          (sJson["success"] as? Bool) == true,
                          let tot = (sJson["total"] as? NSNumber)?.intValue else { return nil }
                    return tot
                }.value
                summaryTotal = parsedTotal
            }
        }

        if summaryOnly, let summaryTotal = summaryTotal {
            if self.totalDevicesCount != summaryTotal {
                self.totalDevicesCount = summaryTotal
            }
            return
        }

        // 2. Lấy danh sách thiết bị từ Server API /devices?page=..&limit=200 (giải mã & ánh xạ hoàn toàn ngoài Main Thread)
        var rawPages: [Data] = []
        var page = 1
        var totalPages = 1
        var restOk = false
        repeat {
            guard let url = URL(string: "\(base)/api/companies/\(cleanComp)/devices?page=\(page)&limit=200") else { break }
            var req = URLRequest(url: url)
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            if !idToken.isEmpty { req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
            if let (data, resp) = await DatabaseHelper.executeSafeRequest(req),
               resp.statusCode == 200 {
                let pageMeta: (Bool, Int, Int) = await Task.detached(priority: .userInitiated) {
                    guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          (json["success"] as? Bool) == true,
                          let items = json["items"] as? [[String: Any]] else { return (false, 1, 0) }
                    let tp = max(1, (json["totalPages"] as? NSNumber)?.intValue ?? 1)
                    return (true, tp, items.count)
                }.value
                if pageMeta.0 {
                    restOk = true
                    rawPages.append(data)
                    totalPages = pageMeta.1
                    if pageMeta.2 == 0 { break }
                    page += 1
                } else {
                    break
                }
            } else {
                break
            }
        } while page <= totalPages && page <= 20

        if restOk {
            let capturedComp = cleanComp
            let parsedDevices: [ThietBi] = await Task.detached(priority: .userInitiated) {
                var result: [ThietBi] = []
                for data in rawPages {
                    guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let items = json["items"] as? [[String: Any]] else { continue }
                    for d in items {
                        let id = (d["id"] as? String) ?? ""
                        guard !id.isEmpty else { continue }
                        let ca: Int64 = {
                            if let n = d["createdAt"] as? NSNumber { return n.int64Value }
                            if let n = d["updatedAt"] as? NSNumber { return n.int64Value }
                            return 0
                        }()
                        result.append(ThietBi(
                            id: id,
                            ten: (d["ten"] as? String) ?? (d["name"] as? String) ?? id,
                            tenDonVi: (d["tenDonVi"] as? String) ?? (d["donVi"] as? String) ?? "",
                            trangThai: (d["trangThai"] as? String) ?? (d["status"] as? String) ?? "",
                            createdAt: ca,
                            role: (d["role"] as? String) ?? "",
                            loai: (d["loai"] as? String) ?? (d["type"] as? String) ?? "",
                            phongBan: (d["phongBan"] as? String) ?? (d["departmentId"] as? String) ?? "",
                            moTa: (d["moTa"] as? String) ?? (d["description"] as? String) ?? "",
                            createdBy: (d["createdBy"] as? String) ?? "",
                            companyId: (d["companyId"] as? String) ?? capturedComp,
                            synced: true,
                            donViMuon: (d["donViMuon"] as? String) ?? "",
                            phongBanMuon: (d["phongBanMuon"] as? String) ?? "",
                            nguoiMuon: (d["nguoiMuon"] as? String) ?? "",
                            ngayMuon: (d["ngayMuon"] as? String) ?? "",
                            ngayHenTra: (d["ngayHenTra"] as? String) ?? ""
                        ))
                    }
                }
                return result
            }.value
            self.devices = parsedDevices
            let nextCount = summaryTotal ?? parsedDevices.count
            if self.totalDevicesCount != nextCount {
                self.totalDevicesCount = nextCount
            }
            return
        }

        // Fallback Firestore
        let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/devices?pageSize=2000"
        guard let url = URL(string: urlStr) else {
            if let summaryTotal = summaryTotal { self.totalDevicesCount = summaryTotal }
            return
        }

        var request = URLRequest(url: url)
        request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")

        guard let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(request),
              httpResponse.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let documents = json["documents"] as? [[String: Any]] else {
            if let summaryTotal = summaryTotal { self.totalDevicesCount = summaryTotal }
            return
        }

        let parsedDevices: [ThietBi] = documents.compactMap { doc in
            guard let name = doc["name"] as? String,
                  let fields = doc["fields"] as? [String: Any] else { return nil }
            let id = name.components(separatedBy: "/").last ?? ""
            return ThietBi(
                id: id,
                ten: DatabaseHelper.getString(fields["ten"] as? [String: Any]),
                tenDonVi: DatabaseHelper.getString(fields["tenDonVi"] as? [String: Any]),
                trangThai: DatabaseHelper.getString(fields["trangThai"] as? [String: Any]),
                createdAt: DatabaseHelper.getInt64(fields["createdAt"] as? [String: Any]),
                role: DatabaseHelper.getString(fields["role"] as? [String: Any]),
                loai: DatabaseHelper.getString(fields["loai"] as? [String: Any]),
                phongBan: DatabaseHelper.getString(fields["phongBan"] as? [String: Any]),
                moTa: DatabaseHelper.getString(fields["moTa"] as? [String: Any]),
                createdBy: DatabaseHelper.getString(fields["createdBy"] as? [String: Any]),
                companyId: DatabaseHelper.getString(fields["companyId"] as? [String: Any]),
                synced: true,
                donViMuon: DatabaseHelper.getString(fields["donViMuon"] as? [String: Any]),
                phongBanMuon: DatabaseHelper.getString(fields["phongBanMuon"] as? [String: Any]),
                nguoiMuon: DatabaseHelper.getString(fields["nguoiMuon"] as? [String: Any]),
                ngayMuon: DatabaseHelper.getString(fields["ngayMuon"] as? [String: Any]),
                ngayHenTra: DatabaseHelper.getString(fields["ngayHenTra"] as? [String: Any])
            )
        }

        self.devices = parsedDevices

        if let summaryTotal = summaryTotal {
            self.totalDevicesCount = summaryTotal
        } else if isFullAccess {
            self.totalDevicesCount = parsedDevices.count
        } else {
            let myEmail = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let myUser = myEmail.components(separatedBy: "@").first ?? myEmail
            self.totalDevicesCount = parsedDevices.filter { dev in
                let devCreator = (dev.createdBy ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let devBorrower = (dev.nguoiMuon ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return !myEmail.isEmpty && (
                    devCreator == myEmail || devCreator == myUser || devCreator.contains(myEmail) ||
                    devBorrower == myEmail || devBorrower == myUser || devBorrower.contains(myEmail)
                )
            }.count
        }
    }

    // MARK: - 3. TẢI SỐ LƯỢNG TICKET ĐANG MỞ (ƯU TIÊN SERVER API + FALLBACK FIRESTORE)
    private func fetchOpenTickets() async {
        let cleanComp = (companyId.isEmpty ? "SGCOOP" : companyId).uppercased()
        let base = ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if let url = URL(string: "\(base)/api/companies/\(cleanComp)/tickets/dashboard-summary") {
            var req = URLRequest(url: url)
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            if !idToken.isEmpty { req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
            if let (data, resp) = await DatabaseHelper.executeSafeRequest(req),
               resp.statusCode == 200,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               (json["success"] as? Bool) == true,
               let open = (json["openCount"] as? NSNumber)?.intValue {
                self.openTicketsCount = open
                return
            }
        }

        var docsList: [[String: Any]] = []

        // Thử lấy qua :runQuery trước
        let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId):runQuery"
        if let url = URL(string: urlStr) {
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
                    "limit": 300
                ]
            ]

            if let bodyData = try? JSONSerialization.data(withJSONObject: queryPayload) {
                request.httpBody = bodyData
                if let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(request),
                   httpResponse.statusCode == 200,
                   let results = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                    for item in results {
                        if let doc = item["document"] as? [String: Any] {
                            docsList.append(doc)
                        }
                    }
                }
            }
        }

        // Fallback sang document listing nếu runQuery không có kết quả
        if docsList.isEmpty {
            let listUrlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/support_tickets?pageSize=300"
            if let listUrl = URL(string: listUrlStr) {
                var listReq = URLRequest(url: listUrl)
                if !idToken.isEmpty {
                    listReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
                }
                if let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(listReq),
                   httpResponse.statusCode == 200,
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let documents = json["documents"] as? [[String: Any]] {
                    docsList = documents
                }
            }
        }

        let isFullAdminOrHelpDesk = user.isAdmin || user.isSuperAdmin || user.isHelpDesk
        let cleanEmail = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let emailPrefix = cleanEmail.contains("@") ? String(cleanEmail.split(separator: "@").first ?? "") : cleanEmail

        func isSameUser(_ target: String) -> Bool {
            let t = target.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if t.isEmpty || cleanEmail.isEmpty { return false }
            if t == cleanEmail { return true }
            let p = t.contains("@") ? String(t.split(separator: "@").first ?? "") : t
            return !p.isEmpty && !emailPrefix.isEmpty && p == emailPrefix
        }

        let openCount = docsList.filter { doc in
            guard let fields = doc["fields"] as? [String: Any] else { return false }

            let status = DatabaseHelper.getString(fields["status"] as? [String: Any]).uppercased()
            let closedAt = DatabaseHelper.getInt64(fields["closedAt"] as? [String: Any])
            let isInvalid = DatabaseHelper.getBool(fields["isInvalid"] as? [String: Any])

            let isClosed = status == "CLOSED" || status == "RESOLVED" || closedAt > 0
            let isRejected = status == "REJECTED" || status == "TU_CHOI"
            let isInvalidOrCanceled = isInvalid || status == "CANCELED" || isRejected

            if isClosed || isInvalidOrCanceled { return false }

            if isFullAdminOrHelpDesk {
                return true
            } else {
                let assignedToEmail = DatabaseHelper.getString(fields["assignedToEmail"] as? [String: Any])
                let assignedTo = DatabaseHelper.getString(fields["assignedTo"] as? [String: Any])
                let creatorEmail = DatabaseHelper.getString(fields["creatorEmail"] as? [String: Any])
                let creatorUserId = DatabaseHelper.getString(fields["creatorUserId"] as? [String: Any])

                let isAssigned = isSameUser(assignedToEmail) || isSameUser(assignedTo)
                let isCreator = isSameUser(creatorEmail) || isSameUser(creatorUserId)
                return isAssigned || isCreator
            }
        }.count

        self.openTicketsCount = openCount
    }

    // MARK: - 4. TẢI NHÂN VIÊN CHỜ DUYỆT (PENDING STAFF)
    // MARK: - 5. TẢI THÔNG BÁO CHƯA ĐỌC
    @MainActor
    public func clearUnreadNotifications() {
        self.unreadNotificationCount = 0
        if #available(iOS 16.0, *) {
            UNUserNotificationCenter.current().setBadgeCount(0) { _ in }
        }
        UIApplication.shared.applicationIconBadgeNumber = 0
    }

    @MainActor
    public func fetchUnreadNotifications() async {
        let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/notifications?pageSize=100"
        guard let url = URL(string: urlStr) else { return }

        var request = URLRequest(url: url)
        request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")

        guard let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(request),
              httpResponse.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }

        let documents = json["documents"] as? [[String: Any]] ?? []
        let readIds = Set(UserDefaults.standard.stringArray(forKey: "notification_read_ids") ?? [])
        let deletedIds = Set(UserDefaults.standard.stringArray(forKey: "notification_deleted_ids") ?? [])
        let myEmail = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let unreadDocs = documents.filter { doc in
            guard let name = doc["name"] as? String,
                  let fields = doc["fields"] as? [String: Any] else { return false }
            let id = name.components(separatedBy: "/").last ?? ""
            if deletedIds.contains(id) || readIds.contains(id) { return false }

            let readByList = DatabaseHelper.getStringArray(fields["readBy"] as? [String: Any]).map { $0.lowercased() }
            if readByList.contains(myEmail) { return false }

            // Lọc quyền xem thông báo đồng bộ 1:1 với SystemNotificationsView.isNotificationVisible
            let rawTg = DatabaseHelper.getString(fields["targetGroup"] as? [String: Any])
            let tg = (rawTg.isEmpty ? DatabaseHelper.getString(fields["targetRole"] as? [String: Any]) : rawTg)
                .trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let tp = DatabaseHelper.getString(fields["type"] as? [String: Any])
                .trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let title = DatabaseHelper.getString(fields["title"] as? [String: Any]).lowercased()
            let msg = DatabaseHelper.getString(fields["message"] as? [String: Any]).isEmpty
                ? DatabaseHelper.getString(fields["body"] as? [String: Any]).lowercased()
                : DatabaseHelper.getString(fields["message"] as? [String: Any]).lowercased()

            // TUYỆT ĐỐI KHÔNG tính lệnh điều phối hoặc thông báo ticket vào Thông báo hệ thống
            if tp == "DISPATCHED" || tp == "TICKET" || fields["ticketId"] != nil ||
               title.contains("điều phối") || title.contains("lệnh điều phối") || title.contains("phiếu hỗ trợ") {
                return false
            }

            let isJoinRequest = tg == "ADMIN" || tp == "JOIN_REQUEST" ||
                title.contains("yêu cầu gia nhập") || title.contains("xin gia nhập") ||
                title.contains("xin vào") || title.contains("chờ duyệt") ||
                msg.contains("yêu cầu gia nhập") || msg.contains("xin gia nhập")

            if isJoinRequest {
                return self.user.isAdmin
            }

            // Yêu cầu đặt lại mật khẩu CHỈ Admin & HelpDesk mới được thấy (không đếm vào badge của nhân viên)
            let isPasswordResetRequest = tp == "PASSWORD_RESET_REQUEST" || tg == "ADMIN_HELPDESK" ||
                title.contains("yêu cầu đặt lại mật khẩu") || title.contains("yêu cầu cấp lại mật khẩu") ||
                title.contains("yêu cầu khôi phục mật khẩu") || msg.contains("đã yêu cầu đặt lại mật khẩu") ||
                title.contains("password reset request") || msg.contains("password reset request")

            if isPasswordResetRequest {
                return self.user.isAdmin || self.user.isHelpDesk
            }

            if self.user.isAdmin || self.user.isHelpDesk {
                return true
            }

            if tg == "ADMIN_HELPDESK" { return false }

            let cleanDept = (self.user.departmentId.isEmpty ? self.user.donVi : self.user.departmentId).trimmingCharacters(in: .whitespacesAndNewlines).uppercased()

            if tg.isEmpty || tg == "ALL" { return true }
            if tg == "PRIVATE_USER" { return true } // Server đã lọc đích danh theo targetEmail/targetUsers
            if tg == "MANAGEMENT" && self.user.isManager { return true }
            if tg == "TECHNICIAN" && self.user.isTechnician { return true }
            if tg == "STAFF" && self.user.isStaff { return true }
            if tg.hasPrefix("TEAM:") {
                let teamPart = String(tg.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
                let cleanTeam = self.user.toNghiepVu.trimmingCharacters(in: .whitespacesAndNewlines)
                if cleanTeam.caseInsensitiveCompare(teamPart) == .orderedSame || cleanTeam.localizedCaseInsensitiveContains(teamPart) {
                    return true
                }
            }
            if tg.hasPrefix("DEPT:") {
                let deptPart = String(tg.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
                if deptPart.caseInsensitiveCompare(cleanDept) == .orderedSame { return true }
            }
            if tg.caseInsensitiveCompare(cleanDept) == .orderedSame { return true }

            let senderRaw = DatabaseHelper.getString(fields["senderEmail"] as? [String: Any])
            let senderEmail = (senderRaw.isEmpty ? DatabaseHelper.getString(fields["createdByEmail"] as? [String: Any]) : senderRaw).lowercased()
            if !myEmail.isEmpty && senderEmail == myEmail { return true }
            if !myEmail.isEmpty && msg.contains(myEmail) { return true }

            return false
        }

        let unread = unreadDocs.count
        self.unreadNotificationCount = unread
        if #available(iOS 16.0, *) {
            UNUserNotificationCenter.current().setBadgeCount(unread) { _ in }
        }
        UIApplication.shared.applicationIconBadgeNumber = unread

        // Đọc giọng Hoài My VTV cho thông báo phát sóng mới (<= 120s) có bật enableVoiceRead
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        for doc in unreadDocs {
            guard let name = doc["name"] as? String,
                  let fields = doc["fields"] as? [String: Any] else { continue }
            let id = name.components(separatedBy: "/").last ?? ""
            let enableVoice = DatabaseHelper.getBool(fields["enableVoiceRead"] as? [String: Any], defaultValue: false)
            guard enableVoice else { continue }
            let tp = DatabaseHelper.getString(fields["type"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if tp == "PASSWORD_RESET_REQUEST" || tp == "JOIN_REQUEST" || tp == "DELETE_REQUEST" || tp.hasPrefix("TRACKING_") { continue }
            var ts = DatabaseHelper.getInt64(fields["timestamp"] as? [String: Any])
            if ts <= 0 { ts = DatabaseHelper.getInt64(fields["createdAt"] as? [String: Any]) }
            guard ts > 0 && (nowMs - ts) <= 120_000 else { continue }
            let rawTitle = DatabaseHelper.getString(fields["title"] as? [String: Any])
            let rawMsg = DatabaseHelper.getString(fields["message"] as? [String: Any])
            let effectiveMsg = rawMsg.isEmpty ? DatabaseHelper.getString(fields["body"] as? [String: Any]) : rawMsg
            EdgeTtsClient.shared.speakBroadcastNotification(notifId: id, title: rawTitle, message: effectiveMsg, type: tp)
        }
    }

    // MARK: - 6. KIỂM TRA SỐ ĐIỆN THOẠI TRÙNG LẶP QUA SERVER SQL API
    public func isPhoneAlreadyUsed(cleanPhone: String, excludeEmail: String) async -> (isUsed: Bool, usedEmail: String?) {
        let digitsOnly = cleanPhone.filter { $0.isNumber }
        guard !digitsOnly.isEmpty else { return (false, nil) }

        let cleanExclude = excludeEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanComp = (companyId.isEmpty ? "SGCOOP" : companyId).uppercased()
        let base = ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        if let resolveUrl = URL(string: "\(base)/api/auth/resolve-identifier") {
            var resolveReq = URLRequest(url: resolveUrl)
            resolveReq.httpMethod = "POST"
            resolveReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
            resolveReq.setValue("application/json", forHTTPHeaderField: "Accept")
            if !idToken.isEmpty { resolveReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
            resolveReq.httpBody = try? JSONSerialization.data(withJSONObject: [
                "identifier": digitsOnly,
                "companyId": cleanComp
            ])
            if let (rData, rResp) = await DatabaseHelper.executeSafeRequest(resolveReq),
               rResp.statusCode == 200,
               let rJson = try? JSONSerialization.jsonObject(with: rData) as? [String: Any],
               (rJson["success"] as? Bool) == true {
                let found = (rJson["found"] as? Bool) ?? false
                let foundEmail = ((rJson["email"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if found && !foundEmail.isEmpty && (cleanExclude.isEmpty || foundEmail != cleanExclude) {
                    return (true, foundEmail)
                }
                return (false, nil)
            }
        }

        let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/users?pageSize=150"
        guard let url = URL(string: urlStr) else { return (false, nil) }

        var request = URLRequest(url: url)
        request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")

        guard let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(request),
              httpResponse.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let documents = json["documents"] as? [[String: Any]] else {
            return (false, nil)
        }

        for doc in documents {
            guard let fields = doc["fields"] as? [String: Any] else { continue }
            let email = DatabaseHelper.getString(fields["email"] as? [String: Any]).lowercased()
            if !cleanExclude.isEmpty && email == cleanExclude { continue }

            let p1 = DatabaseHelper.getString(fields["phone"] as? [String: Any]).filter { $0.isNumber }
            let p2 = DatabaseHelper.getString(fields["phoneNumber"] as? [String: Any]).filter { $0.isNumber }
            let p3 = DatabaseHelper.getString(fields["sdt"] as? [String: Any]).filter { $0.isNumber }

            if p1 == digitsOnly || p2 == digitsOnly || p3 == digitsOnly {
                return (true, email)
            }
        }

        return (false, nil)
    }

    // MARK: - 7. CẬP NHẬT HỌ VÀ TÊN HIỂN THỊ
    public func updateUserName(newName: String) async throws {
        let cleanName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else {
            throw NSError(domain: "HomeViewModel", code: 400, userInfo: [NSLocalizedDescriptionKey: "Họ và tên không được để trống!"])
        }
        let cleanEmail = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/users/\(cleanEmail)?updateMask.fieldPaths=fullName&updateMask.fieldPaths=name"
        guard let url = URL(string: urlStr) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let payload: [String: Any] = [
            "fields": [
                "fullName": ["stringValue": cleanName],
                "name": ["stringValue": cleanName]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        if let (_, httpResponse) = await DatabaseHelper.executeSafeRequest(request),
           (200...299).contains(httpResponse.statusCode) {
            self.user.fullName = cleanName
        }
    }

    // MARK: - 8. CẬP NHẬT SỐ ĐIỆN THOẠI (KIỂM TRA DUY NHẤT & ĐỒNG BỘ ĐẾN TICKETS)
    public func updateUserPhone(newPhone: String) async throws {
        let cleanPhone = newPhone.trimmingCharacters(in: .whitespacesAndNewlines)
        let digitsOnly = cleanPhone.filter { $0.isNumber }

        if !cleanPhone.isEmpty && (digitsOnly.count < 8 || digitsOnly.count > 12) {
            throw NSError(domain: "HomeViewModel", code: 400, userInfo: [NSLocalizedDescriptionKey: "Số điện thoại không hợp lệ (từ 8 đến 12 chữ số)!"])
        }

        let cleanEmail = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        // Kiểm tra xem số điện thoại đã được dùng bởi tài khoản khác chưa
        if !cleanPhone.isEmpty {
            let (isUsed, usedEmail) = await isPhoneAlreadyUsed(cleanPhone: cleanPhone, excludeEmail: cleanEmail)
            if isUsed {
                let targetEmail = usedEmail ?? "tài khoản khác"
                throw NSError(domain: "HomeViewModel", code: 409, userInfo: [NSLocalizedDescriptionKey: "❌ Số điện thoại này đã được sử dụng bởi tài khoản khác (\(targetEmail))!"])
            }
        }

        let mask = "updateMask.fieldPaths=phone&updateMask.fieldPaths=phoneNumber&updateMask.fieldPaths=sdt&updateMask.fieldPaths=soDienThoai"
        let urls = [
            "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/users/\(cleanEmail)?\(mask)",
            "\(ServerConfig.documentsBaseUrl)/users/\(cleanEmail)?\(mask)"
        ]

        let payload: [String: Any] = [
            "fields": [
                "phone": ["stringValue": cleanPhone],
                "phoneNumber": ["stringValue": cleanPhone],
                "sdt": ["stringValue": cleanPhone],
                "soDienThoai": ["stringValue": cleanPhone]
            ]
        ]
        let bodyData = try JSONSerialization.data(withJSONObject: payload)

        var patchSuccess = false
        for urlStr in urls {
            guard let url = URL(string: urlStr) else { continue }
            var request = URLRequest(url: url)
            request.httpMethod = "PATCH"
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = bodyData

            if let (_, httpResponse) = await DatabaseHelper.executeSafeRequest(request),
               (200...299).contains(httpResponse.statusCode) {
                patchSuccess = true
            }
        }

        if patchSuccess {
            self.user.phone = cleanPhone

            // Cập nhật bộ nhớ đệm offline
            var offlineList = (UserDefaults.standard.array(forKey: "qltb_offline_users_cache") as? [[String: String]]) ?? []
            if let idx = offlineList.firstIndex(where: { ($0["email"] ?? "").caseInsensitiveCompare(cleanEmail) == .orderedSame }) {
                offlineList[idx]["phone"] = cleanPhone
            } else {
                offlineList.insert([
                    "email": cleanEmail,
                    "companyId": self.companyId,
                    "maNhanVien": self.user.maNhanVien,
                    "phone": cleanPhone
                ], at: 0)
            }
            UserDefaults.standard.set(offlineList, forKey: "qltb_offline_users_cache")

            // Đồng bộ sang technician_locations
            Task {
                let locUrlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/technician_locations/\(cleanEmail)?updateMask.fieldPaths=phone&updateMask.fieldPaths=lastUpdatedAt"
                guard let locUrl = URL(string: locUrlStr) else { return }
                var locReq = URLRequest(url: locUrl)
                locReq.httpMethod = "PATCH"
                locReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
                locReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
                let locPayload: [String: Any] = [
                    "fields": [
                        "phone": ["stringValue": cleanPhone],
                        "lastUpdatedAt": ["integerValue": "\(Int64(Date().timeIntervalSince1970 * 1000))"]
                    ]
                ]
                locReq.httpBody = try? JSONSerialization.data(withJSONObject: locPayload)
                _ = await DatabaseHelper.executeSafeRequest(locReq)
            }
        }
    }

    // MARK: - 9. TẢI LÊN ẢNH ĐẠI DIỆN (AVATAR) LÊN MÁY CHỦ NỘI BỘ & CẬP NHẬT HỒ SƠ
    public func uploadAvatarImage(_ image: UIImage) async throws {
        isUploadingAvatar = true
        defer { isUploadingAvatar = false }

        guard let uploadedUrl = await ServerUploadService.uploadImage(image, folder: "profile_images") else {
            throw NSError(domain: "HomeViewModel", code: 500, userInfo: [NSLocalizedDescriptionKey: "Tải ảnh lên máy chủ thất bại! Vui lòng thử lại."])
        }

        let cleanEmail = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/users/\(cleanEmail)?updateMask.fieldPaths=profileImageUrl&updateMask.fieldPaths=avatarUrl"
        guard let url = URL(string: urlStr) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let payload: [String: Any] = [
            "fields": [
                "profileImageUrl": ["stringValue": uploadedUrl],
                "avatarUrl": ["stringValue": uploadedUrl]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        if let (_, httpResponse) = await DatabaseHelper.executeSafeRequest(request),
           (200...299).contains(httpResponse.statusCode) {
            self.user.avatarUrl = uploadedUrl
        }
    }

    // MARK: - 10. ĐỔI MẬT KHẨU TÀI KHOẢN (TÁI XÁC THỰC MẬT KHẨU CŨ & CẬP NHẬT FIRESTORE)
    public func executeChangePassword(oldPass: String, newPass: String, confirmPass: String) async throws {
        let cleanOld = oldPass.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanNew = newPass.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanConfirm = confirmPass.trimmingCharacters(in: .whitespacesAndNewlines)

        if cleanOld.isEmpty {
            throw NSError(domain: "HomeViewModel", code: 400, userInfo: [NSLocalizedDescriptionKey: "Vui lòng nhập mật khẩu hiện tại!"])
        }
        if cleanNew.count < 6 {
            throw NSError(domain: "HomeViewModel", code: 400, userInfo: [NSLocalizedDescriptionKey: "Mật khẩu mới phải có ít nhất 6 ký tự!"])
        }
        if cleanNew != cleanConfirm {
            throw NSError(domain: "HomeViewModel", code: 400, userInfo: [NSLocalizedDescriptionKey: "Mật khẩu xác nhận không khớp với mật khẩu mới!"])
        }

        let cleanEmail = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        // 1. Tái xác thực mật khẩu cũ bằng signIn
        let reauthSession = try await AuthService.shared.signIn(email: cleanEmail, password: cleanOld)

        // 2. Cập nhật mật khẩu mới trên Firebase Auth
        try await AuthService.shared.updatePassword(idToken: reauthSession.idToken, newPassword: cleanNew)
        self.idToken = reauthSession.idToken

        // 3. Cập nhật thông tin mật khẩu trong Firestore
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/users/\(cleanEmail)?updateMask.fieldPaths=password&updateMask.fieldPaths=newPassword&updateMask.fieldPaths=mustChangePassword&updateMask.fieldPaths=updatedAt"
        guard let url = URL(string: urlStr) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let payload: [String: Any] = [
            "fields": [
                "password": ["stringValue": cleanNew],
                "newPassword": ["stringValue": cleanNew],
                "mustChangePassword": ["booleanValue": false],
                "updatedAt": ["integerValue": "\(nowMs)"]
            ]
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        _ = await DatabaseHelper.executeSafeRequest(request)
    }
}
