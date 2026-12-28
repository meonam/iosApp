import SwiftUI

// MARK: - SHIFT VIEW MODEL (ĐỒNG BỘ 1:1 VỚI SHIFTSCHEDULESCREEN.KT TRÊN ANDROID)
@MainActor
public class ShiftViewModel: ObservableObject {
    public var user: User
    public var companyId: String
    public var idToken: String

    @Published public var currentWeekSchedule: ShiftSchedule? = nil
    @Published public var currentWeekOffset: Int = 0 // 0: Tuần này, -1: Tuần trước, 1: Tuần sau
    @Published public var isLoading: Bool = false
    @Published public var isSaving: Bool = false
    @Published public var errorMessage: String? = nil
    @Published public var successMessage: String? = nil
    @Published public var managedClusterCodes: [String] = []
    @Published public var parentLeaderByCluster: [String: String] = [:]
    @Published public var allTechUsers: [ShiftEntry] = []
    @Published public var approvedOtMap: [String: Double] = [:]
    @Published public var monthlyOtHoursByEmail: [String: Double] = [:]
    @Published public var canAccessOtApproval: Bool = false
    private var weekDocExistsOnServer: Bool = false

    public var freshIdToken: String {
        let saved = (UserDefaults.standard.string(forKey: "saved_auth_token") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return saved.isEmpty ? idToken : saved
    }

    public init(user: User, companyId: String, idToken: String) {
        self.user = user
        self.companyId = companyId.isEmpty ? "SGCOOP" : companyId
        self.idToken = idToken

        // Khởi tạo ngay lập tức với DEFAULT_KTVS để màn hình KHÔNG BAO GIỜ bị rỗng khi vừa mở
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        cal.minimumDaysInFirstWeek = 4
        let now = Date()
        let weekday = cal.component(.weekday, from: now)
        let daysFromMonday = (weekday + 5) % 7
        let thisMonday = cal.date(byAdding: .day, value: -daysFromMonday, to: cal.startOfDay(for: now)) ?? now
        let year = cal.component(.yearForWeekOfYear, from: thisMonday)
        let week = cal.component(.weekOfYear, from: thisMonday)
        let wId = String(format: "%04d-W%02d", year, week)

        self.currentWeekSchedule = ShiftSchedule(
            id: wId,
            companyId: self.companyId,
            weekStart: Int64(thisMonday.timeIntervalSince1970 * 1000),
            entries: []
        )
    }

    // Phân quyền đồng nhất:
    // - Admin, HelpDesk, Quản lý: sửa toàn bảng.
    // - Trưởng Cụm (isClusterLeader hoặc nguoiPhuTrachEmail trên Cụm cha): CHỈ được sắp ca cho cụm mình quản lý (các cụm khác Chỉ xem).
    // - KTV bình thường: Chỉ xem.
    public var isClusterLeaderUser: Bool {
        user.isClusterLeader || !managedClusterCodes.isEmpty
    }

    public var hasGlobalShiftEdit: Bool {
        user.isAdmin || user.isSuperAdmin || user.isHelpDesk || user.isManager
    }

    public var isClusterViewScoped: Bool {
        !hasGlobalShiftEdit
    }

    public var allowedViewClusters: [String] {
        guard isClusterViewScoped else { return [] }
        var set = Set<String>(managedClusterCodes)
        let myEmailLower = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let liveSelfKv = !myEmailLower.isEmpty
            ? (allTechUsers.first(where: { $0.employeeEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == myEmailLower })?.maKhuVuc ?? "")
            : ""
        for raw in [user.maKhuVuc, liveSelfKv] {
            let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard !clean.isEmpty else { continue }
            let parent = clean.contains("-") ? String(clean.split(separator: "-").first ?? "") : clean
            if !parent.isEmpty && parent != "KHÁC" {
                set.insert(parent)
            }
        }
        return Array(set).sorted()
    }

    public func canViewEntry(_ entry: ShiftEntry) -> Bool {
        guard isClusterViewScoped else { return true }
        let myEmailLower = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let entryEmailLower = entry.employeeEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let isSelf = !myEmailLower.isEmpty && !entryEmailLower.isEmpty && myEmailLower == entryEmailLower
        let allowed = allowedViewClusters
        if allowed.isEmpty { return isSelf }
        let clean = entry.maKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let parent = clean.contains("-") ? String(clean.split(separator: "-").first ?? "") : clean
        return (!parent.isEmpty && allowed.contains(parent)) || isSelf
    }

    public var isScopedLeaderEditor: Bool {
        !hasGlobalShiftEdit && isClusterLeaderUser && !managedClusterCodes.isEmpty
    }

    public var isPastWeekLocked: Bool {
        !(user.isAdmin || user.isSuperAdmin) && currentWeekOffset < 0
    }

    public var canEditShift: Bool {
        (hasGlobalShiftEdit || isScopedLeaderEditor) && !isPastWeekLocked
    }

    public func canEditClusterCode(_ rawCluster: String) -> Bool {
        guard canEditShift else { return false }
        if hasGlobalShiftEdit { return true }
        let clean = rawCluster.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !clean.isEmpty else { return false }
        let parent = clean.contains("-") ? String(clean.split(separator: "-").first ?? "") : clean
        return managedClusterCodes.contains(parent)
    }

    public func canEditEntry(_ entry: ShiftEntry) -> Bool {
        guard canEditShift else { return false }
        if hasGlobalShiftEdit { return true }
        return canEditClusterCode(entry.maKhuVuc)
    }

    public var canAccessSchedule: Bool {
        user.isAdmin || user.isSuperAdmin || user.isHelpDesk || user.isManager || user.isClusterLeader || user.isTechnician || user.isSpecialist || !managedClusterCodes.isEmpty
    }

    public func loadApprovedOtBadges() {
        let comp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let months = Set(fullDateKeys.compactMap { $0.count >= 7 ? String($0.prefix(7)) : nil })
        let primaryMonth = fullDateKeys.count > 3 ? String(fullDateKeys[3].prefix(7)) : (months.first ?? "")
        let tok = freshIdToken
        guard !comp.isEmpty, !months.isEmpty, !tok.isEmpty else { return }
        let base = ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        Task {
            var map: [String: Double] = [:]
            var monthlyMap: [String: Double] = [:]
            var canOt = false
            for m in months {
                guard let mEnc = m.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                      let url = URL(string: "\(base)/api/companies/\(comp)/overtime/requests?month=\(mEnc)&calendarOnly=1") else { continue }
                var req = URLRequest(url: url)
                req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
                req.setValue("application/json", forHTTPHeaderField: "Accept")
                if let (data, resp) = await DatabaseHelper.executeSafeRequest(req),
                   resp.statusCode == 200,
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    if let roleObj = json["role"] as? [String: Any],
                       ((roleObj["canApprove"] as? Bool) == true || (roleObj["canPropose"] as? Bool) == true) {
                        canOt = true
                    }
                    if m == primaryMonth, let sumObj = json["monthlyOtSummary"] as? [String: [String: Any]] {
                        for (em, info) in sumObj {
                            let hrs = (info["totalHours"] as? Double) ?? Double(info["totalHours"] as? Int ?? 0)
                            if hrs > 0 { monthlyMap[em.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] = hrs }
                        }
                    }
                    let requests = json["requests"] as? [[String: Any]] ?? []
                    for r in requests {
                        let st = (r["status"] as? String ?? "").uppercased()
                        guard st == "APPROVED" else { continue }
                        let entries = r["entries"] as? [[String: Any]] ?? []
                        for e in entries {
                            let em = (e["email"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                            let dt = String((e["date"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(10))
                            let hrs = (e["otHours"] as? Double) ?? Double(e["otHours"] as? Int ?? 0)
                            if !em.isEmpty && dt.count == 10 && hrs > 0 {
                                let key = "\(em)|\(dt)"
                                map[key] = (map[key] ?? 0) + hrs
                            }
                        }
                    }
                }
            }
            self.approvedOtMap = map
            self.monthlyOtHoursByEmail = monthlyMap
            if canOt { self.canAccessOtApproval = true }
        }
    }

    public func fetchLeaderShiftPermissions() {
        let comp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let myEmail = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !comp.isEmpty else { return }

        Task {
            // 1. Đọc khu_vuc để xác định Cụm cha và Trưởng Cụm
            if let kvUrl = URL(string: "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/khu_vuc?pageSize=200") {
                var req = URLRequest(url: kvUrl)
                if !idToken.isEmpty { req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
                if let (data, resp) = await DatabaseHelper.executeSafeRequest(req),
                   resp.statusCode == 200,
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let docs = json["documents"] as? [[String: Any]] {
                    var codes = Set<String>()
                    var leaderMap: [String: String] = [:]
                    for d in docs {
                        guard let f = d["fields"] as? [String: Any] else { continue }
                        let mgr = DatabaseHelper.getString(f["nguoiPhuTrachEmail"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        let code = DatabaseHelper.getString(f["maKhuVuc"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                        let parentId = DatabaseHelper.getString(f["parentId"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)
                        let isParentCluster = !code.isEmpty && !code.contains("-") && parentId.isEmpty
                        if isParentCluster && !mgr.isEmpty {
                            leaderMap[code] = mgr
                            if !myEmail.isEmpty && mgr == myEmail {
                                codes.insert(code)
                            }
                        }
                    }
                    if codes.isEmpty && self.user.isClusterLeader {
                        let rawSelf = self.user.maKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                        let selfParent = rawSelf.contains("-") ? String(rawSelf.split(separator: "-").first ?? "") : rawSelf
                        if !selfParent.isEmpty { codes.insert(selfParent) }
                    }
                    self.parentLeaderByCluster = leaderMap
                    self.managedClusterCodes = Array(codes).sorted()
                }
            }

            // 2. Tải sẵn danh sách KTV chuẩn công ty để phục vụ nút + Thêm KTV, tự nạp tuần chưa lưu & đồng bộ maKhuVuc mới nhất
            let pool = await self.fetchCompanyKtvPool()
            if !pool.isEmpty {
                self.allTechUsers = pool
                if !self.weekDocExistsOnServer && (self.currentWeekSchedule?.entries.isEmpty ?? true) {
                    self.currentWeekSchedule?.entries = self.isClusterViewScoped ? pool.filter { self.canViewEntry($0) } : pool
                } else if var curEntries = self.currentWeekSchedule?.entries, !curEntries.isEmpty {
                    var liveByEmail: [String: String] = [:]
                    var liveById: [String: String] = [:]
                    for u in pool {
                        let kv = u.maKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines)
                        if kv.isEmpty { continue }
                        let em = u.employeeEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        let id = u.employeeId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        if !em.isEmpty { liveByEmail[em] = kv }
                        if !id.isEmpty { liveById[id] = kv }
                    }
                    var changed = false
                    for i in curEntries.indices {
                        let em = curEntries[i].employeeEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        let id = curEntries[i].employeeId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        if let liveKv = liveByEmail[em] ?? liveById[id], liveKv != curEntries[i].maKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines) {
                            curEntries[i].maKhuVuc = liveKv
                            changed = true
                        }
                    }
                    if changed {
                        self.currentWeekSchedule?.entries = curEntries
                    }
                }
            }
        }
    }

    // MARK: - TÍNH TOÁN NGÀY VÀ TUẦN THEO CHUẨN THỨ HAI ĐẦU TUẦN (ISO 8601 ĐỒNG BỘ ANDROID)
    public var currentMondayDate: Date {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2 // Monday
        cal.minimumDaysInFirstWeek = 4
        let now = Date()
        let weekday = cal.component(.weekday, from: now)
        // Calendar weekday: 1 = Sun, 2 = Mon, 3 = Tue, ... 7 = Sat
        let daysFromMonday = (weekday + 5) % 7
        let thisMonday = cal.date(byAdding: .day, value: -daysFromMonday, to: cal.startOfDay(for: now)) ?? now
        return cal.date(byAdding: .weekOfYear, value: currentWeekOffset, to: thisMonday) ?? thisMonday
    }

    public var currentWeekId: String {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        cal.minimumDaysInFirstWeek = 4
        let target = currentMondayDate
        let year = cal.component(.yearForWeekOfYear, from: target)
        let week = cal.component(.weekOfYear, from: target)
        return String(format: "%04d-W%02d", year, week)
    }

    public var currentWeekNumber: Int {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        cal.minimumDaysInFirstWeek = 4
        return cal.component(.weekOfYear, from: currentMondayDate)
    }

    private static let isoDateFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    private static let vnDateFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "dd/MM/yyyy"
        return f
    }()
    private static let shortDateFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "dd/MM"
        return f
    }()

    public var fullDateKeys: [String] {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        cal.minimumDaysInFirstWeek = 4
        var keys: [String] = []
        let monday = currentMondayDate
        for i in 0..<7 {
            if let d = cal.date(byAdding: .day, value: i, to: monday) {
                keys.append(Self.isoDateFmt.string(from: d))
            }
        }
        return keys
    }

    public var dateLabels: [String] {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        cal.minimumDaysInFirstWeek = 4
        var labels: [String] = []
        let monday = currentMondayDate
        for i in 0..<7 {
            if let d = cal.date(byAdding: .day, value: i, to: monday) {
                labels.append(Self.vnDateFmt.string(from: d))
            }
        }
        return labels
    }

    public var shortDateLabels: [String] {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        cal.minimumDaysInFirstWeek = 4
        var labels: [String] = []
        let monday = currentMondayDate
        for i in 0..<7 {
            if let d = cal.date(byAdding: .day, value: i, to: monday) {
                labels.append(Self.shortDateFmt.string(from: d))
            }
        }
        return labels
    }

    public var weekDateRangeLabel: String {
        let labels = shortDateLabels
        if labels.count >= 7 {
            return "\(labels.first!) - \(labels.last!)"
        }
        return ""
    }

    public var weekDisplayLabel: String {
        let monday = currentMondayDate
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        cal.minimumDaysInFirstWeek = 4
        let sunday = cal.date(byAdding: .day, value: 6, to: monday) ?? monday
        return String(format: "Tuần %02d (%@ - %@)", currentWeekNumber, Self.vnDateFmt.string(from: monday), Self.vnDateFmt.string(from: sunday))
    }

    // MARK: - TẢI PHÂN CA TUẦN TỪ FIRESTORE (ĐỒNG BỘ 1:1 ANDROID lines 280-335 & 814-822)
    public func fetchShiftSchedule() {
        isLoading = true
        errorMessage = nil
        Task {
            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/shift_schedules/\(currentWeekId)"
            guard let url = URL(string: urlStr) else { return }

            var request = URLRequest(url: url)
            if !idToken.isEmpty {
                request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            }

            guard let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(request),
                  httpResponse.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let fields = json["fields"] as? [String: Any] else {
                self.isLoading = false
                self.weekDocExistsOnServer = false
                self.currentWeekSchedule = ShiftSchedule(
                    id: currentWeekId,
                    companyId: companyId,
                    weekStart: Int64(currentMondayDate.timeIntervalSince1970 * 1000),
                    entries: self.allTechUsers
                )
                return
            }

            let shortKeys = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
            let fKeys = self.fullDateKeys
            let dLabels = self.dateLabels
            let sLabels = self.shortDateLabels

            var parsedEntries: [ShiftEntry] = []

            // 1. Parse 'entries' array chuẩn 1:1 theo Android
            if let entriesObj = fields["entries"] as? [String: Any],
               let arrayVal = entriesObj["arrayValue"] as? [String: Any],
               let values = arrayVal["values"] as? [[String: Any]] {
                for item in values {
                    if let mapVal = item["mapValue"] as? [String: Any],
                       let subFields = mapVal["fields"] as? [String: Any] {
                        var empId = DatabaseHelper.getString(subFields["employeeId"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)
                        let empName = DatabaseHelper.getString(subFields["employeeName"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)
                        let maKhuVuc = DatabaseHelper.getString(subFields["maKhuVuc"] as? [String: Any])
                        let donVi = DatabaseHelper.getString(subFields["donVi"] as? [String: Any])
                        let empEmail = (DatabaseHelper.getString(subFields["employeeEmail"] as? [String: Any]).isEmpty ? DatabaseHelper.getString(subFields["email"] as? [String: Any]) : DatabaseHelper.getString(subFields["employeeEmail"] as? [String: Any])).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

                        // Standardize MNV if phone or empty
                        let isOldPhone = (empId.hasPrefix("0") && empId.count >= 9) || empId.range(of: "^[0-9]{10}$", options: .regularExpression) != nil
                        if isOldPhone || empId.isEmpty || empId.contains("@") {
                            let std = lookupStandardKtvMnv(email: empEmail.isEmpty ? nil : empEmail, fullName: empName)
                            if !std.isEmpty { empId = std }
                        }

                        var rawDays: [String: String] = [:]
                        if let daysObj = subFields["days"] as? [String: Any],
                           let daysMapVal = daysObj["mapValue"] as? [String: Any],
                           let dayFields = daysMapVal["fields"] as? [String: Any] {
                            for (dayKey, dayCodeVal) in dayFields {
                                let code = DatabaseHelper.getString(dayCodeVal as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)
                                if !code.isEmpty {
                                    rawDays[dayKey.lowercased()] = code
                                }
                            }
                        }

                        // Bi-directional key synchronization: populate BOTH shortKeys ("mon") and fullDateKeys ("2026-09-14")
                        var daysMap: [String: String] = [:]
                        for (k, v) in rawDays {
                            daysMap[k] = v
                            for (dIdx, sk) in shortKeys.enumerated() {
                                let fk = fKeys.indices.contains(dIdx) ? fKeys[dIdx] : ""
                                let dl = dLabels.indices.contains(dIdx) ? dLabels[dIdx] : ""
                                let sl = sLabels.indices.contains(dIdx) ? sLabels[dIdx] : ""
                                let sdk = sl.replacingOccurrences(of: "/", with: "-")

                                if k == sk || k == fk || k == dl || k == sl || k == sdk || (fk.count >= 10 && k.hasSuffix(String(fk.suffix(5)))) {
                                    daysMap[sk] = v
                                    if !fk.isEmpty { daysMap[fk] = v }
                                    if !dl.isEmpty { daysMap[dl] = v }
                                    if !sl.isEmpty { daysMap[sl] = v }
                                }
                            }
                        }

                        var onsiteMap: [String: String] = [:]
                        if let onsiteFields = ((subFields["onsiteUnits"] as? [String: Any])?["mapValue"] as? [String: Any])?["fields"] as? [String: Any] {
                            for (k, vAny) in onsiteFields {
                                let v = DatabaseHelper.getString(vAny as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)
                                if !v.isEmpty { onsiteMap[k] = v }
                            }
                        }

                        if !empId.isEmpty || !empName.isEmpty {
                            parsedEntries.append(ShiftEntry(
                                employeeId: empId,
                                employeeName: empName,
                                days: daysMap,
                                maKhuVuc: maKhuVuc,
                                donVi: donVi,
                                employeeEmail: empEmail,
                                onsiteUnits: onsiteMap
                            ))
                        }
                    }
                }
            }

            // 2. Fallback: Parse các key lẻ emp_ / ktv_
            if parsedEntries.isEmpty {
                for (key, valObj) in fields {
                    if key.starts(with: "emp_") || key.starts(with: "ktv_") || key.allSatisfy({ $0.isNumber }) {
                        if let map = (valObj as? [String: Any])?["mapValue"] as? [String: Any],
                           let subFields = map["fields"] as? [String: Any] {
                            var rawDays: [String: String] = [:]
                            for dayKey in shortKeys {
                                let code = DatabaseHelper.getString(subFields[dayKey] as? [String: Any])
                                if !code.isEmpty {
                                    rawDays[dayKey] = code
                                }
                            }
                            var daysMap: [String: String] = [:]
                            for (k, v) in rawDays {
                                daysMap[k] = v
                                if let idx = shortKeys.firstIndex(of: k), fKeys.indices.contains(idx) {
                                    daysMap[fKeys[idx]] = v
                                }
                            }
                            let empName = DatabaseHelper.getString(subFields["name"] as? [String: Any])
                            let cleanId = key.replacingOccurrences(of: "emp_", with: "").replacingOccurrences(of: "ktv_", with: "")
                            parsedEntries.append(ShiftEntry(employeeId: cleanId, employeeName: empName.isEmpty ? cleanId : empName, days: daysMap))
                        }
                    }
                }
            }

            // Không gán DEFAULT_KTVS mẫu giả nếu parsedEntries rỗng; nếu tuần chưa có entries trên server thì nạp allTechUsers
            self.weekDocExistsOnServer = !parsedEntries.isEmpty
            let finalEntries = parsedEntries.isEmpty ? self.allTechUsers : parsedEntries

            self.currentWeekSchedule = ShiftSchedule(
                id: currentWeekId,
                companyId: companyId,
                weekStart: Int64(currentMondayDate.timeIntervalSince1970 * 1000),
                entries: finalEntries
            )
            self.isLoading = false
        }
    }

    // MARK: - CẬP NHẬT CA TRỰC CHO MỘT Ô (CELL) — HỖ TRỢ S-ONSITE / C-ONSITE BẮT BUỘC SIÊU THỊ CỤ THỂ
    @Published public var onsiteUnitOptions: [String] = []

    public func fetchOnsiteUnitOptions() async {
        guard !companyId.isEmpty else { return }
        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard let url = URL(string: "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/units?pageSize=400") else { return }
        var req = URLRequest(url: url)
        if !idToken.isEmpty { req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
        guard let (data, resp) = await DatabaseHelper.executeSafeRequest(req),
              (200...299).contains(resp.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let docs = json["documents"] as? [[String: Any]] else { return }
        var names = Set<String>()
        for doc in docs {
            guard let fields = doc["fields"] as? [String: Any] else { continue }
            let rawName = [
                DatabaseHelper.getString(fields["unitName"] as? [String: Any]),
                DatabaseHelper.getString(fields["tenDonVi"] as? [String: Any]),
                DatabaseHelper.getString(fields["name"] as? [String: Any])
            ].first(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !rawName.isEmpty else { continue }
            let docId = ((doc["name"] as? String) ?? "").components(separatedBy: "/").last ?? ""
            let code = DatabaseHelper.getString(fields["storeCode"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)
            let effCode = !code.isEmpty ? code : docId
            if !effCode.isEmpty && effCode.allSatisfy({ $0.isNumber }) && !rawName.hasPrefix(effCode) {
                names.insert("\(effCode) - \(rawName)")
            } else {
                names.insert(rawName)
            }
        }
        let sorted = Array(names).sorted()
        await MainActor.run {
            self.onsiteUnitOptions = sorted
        }
    }

    public func updateShiftCode(employeeId: String, dayKey: String, newCode: String, onsiteUnit: String? = nil) {
        let cleanDayKey = dayKey.lowercased()
        guard var currentEntries = self.currentWeekSchedule?.entries else { return }

        let shortKeys = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
        let fKeys = self.fullDateKeys
        let dLabels = self.dateLabels
        let sLabels = self.shortDateLabels

        var matchedIdx: Int? = nil
        for (idx, sk) in shortKeys.enumerated() {
            let fk = fKeys.indices.contains(idx) ? fKeys[idx].lowercased() : ""
            if cleanDayKey == sk || cleanDayKey == fk {
                matchedIdx = idx
                break
            }
        }

        let cleanOnsite = (onsiteUnit ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        if let idx = currentEntries.firstIndex(where: { $0.employeeId == employeeId }) {
            guard canEditEntry(currentEntries[idx]) else { return }
            if newCode.isEmpty {
                currentEntries[idx].days.removeValue(forKey: cleanDayKey)
                currentEntries[idx].onsiteUnits.removeValue(forKey: cleanDayKey)
                if let mIdx = matchedIdx {
                    currentEntries[idx].days.removeValue(forKey: shortKeys[mIdx])
                    currentEntries[idx].onsiteUnits.removeValue(forKey: shortKeys[mIdx])
                    if fKeys.indices.contains(mIdx) {
                        currentEntries[idx].days.removeValue(forKey: fKeys[mIdx])
                        currentEntries[idx].onsiteUnits.removeValue(forKey: fKeys[mIdx])
                    }
                    if dLabels.indices.contains(mIdx) {
                        currentEntries[idx].days.removeValue(forKey: dLabels[mIdx])
                        currentEntries[idx].onsiteUnits.removeValue(forKey: dLabels[mIdx])
                    }
                    if sLabels.indices.contains(mIdx) {
                        currentEntries[idx].days.removeValue(forKey: sLabels[mIdx])
                        currentEntries[idx].onsiteUnits.removeValue(forKey: sLabels[mIdx])
                    }
                }
            } else {
                currentEntries[idx].days[cleanDayKey] = newCode
                if let mIdx = matchedIdx {
                    currentEntries[idx].days[shortKeys[mIdx]] = newCode
                    if fKeys.indices.contains(mIdx) { currentEntries[idx].days[fKeys[mIdx]] = newCode }
                    if dLabels.indices.contains(mIdx) { currentEntries[idx].days[dLabels[mIdx]] = newCode }
                    if sLabels.indices.contains(mIdx) { currentEntries[idx].days[sLabels[mIdx]] = newCode }
                }
                if !cleanOnsite.isEmpty {
                    currentEntries[idx].onsiteUnits[cleanDayKey] = cleanOnsite
                    if let mIdx = matchedIdx {
                        currentEntries[idx].onsiteUnits[shortKeys[mIdx]] = cleanOnsite
                        if fKeys.indices.contains(mIdx) { currentEntries[idx].onsiteUnits[fKeys[mIdx]] = cleanOnsite }
                        if dLabels.indices.contains(mIdx) { currentEntries[idx].onsiteUnits.removeValue(forKey: dLabels[mIdx]) }
                        if sLabels.indices.contains(mIdx) { currentEntries[idx].onsiteUnits.removeValue(forKey: sLabels[mIdx]) }
                    }
                } else {
                    currentEntries[idx].onsiteUnits.removeValue(forKey: cleanDayKey)
                    if let mIdx = matchedIdx {
                        currentEntries[idx].onsiteUnits.removeValue(forKey: shortKeys[mIdx])
                        if fKeys.indices.contains(mIdx) { currentEntries[idx].onsiteUnits.removeValue(forKey: fKeys[mIdx]) }
                        if dLabels.indices.contains(mIdx) { currentEntries[idx].onsiteUnits.removeValue(forKey: dLabels[mIdx]) }
                        if sLabels.indices.contains(mIdx) { currentEntries[idx].onsiteUnits.removeValue(forKey: sLabels[mIdx]) }
                    }
                }
            }
            self.currentWeekSchedule?.entries = currentEntries
        }
    }

    // MARK: - THÊM KTV MỚI VÀO BẢNG PHÂN CA (KHÓA ĐÚNG PHẠM VI TRƯỞNG CỤM)
    public func addEmployee(employeeId: String, employeeName: String, maKhuVuc: String = "", donVi: String = "", employeeEmail: String = "") {
        guard var currentEntries = self.currentWeekSchedule?.entries else { return }
        let cleanId = employeeId.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanName = employeeName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanKv = maKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let cleanEmail = employeeEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleanId.isEmpty || !cleanName.isEmpty else { return }

        let candidate = ShiftEntry(
            employeeId: cleanId,
            employeeName: cleanName.isEmpty ? cleanId : cleanName,
            days: [:],
            maKhuVuc: cleanKv,
            donVi: donVi,
            employeeEmail: cleanEmail
        )
        guard canEditEntry(candidate) else {
            self.errorMessage = "Bạn chỉ có quyền thêm KTV thuộc cụm mình quản lý."
            return
        }
        guard !currentEntries.contains(where: { $0.employeeId.lowercased() == cleanId.lowercased() }) else { return }

        currentEntries.append(candidate)
        self.currentWeekSchedule?.entries = currentEntries
        self.successMessage = "Đã thêm KTV \(candidate.employeeName) vào bảng tuần này!"
    }

    // MARK: - XÓA KTV KHỎI PHÂN CA
    public func deleteEmployee(employeeId: String) {
        guard var currentEntries = self.currentWeekSchedule?.entries else { return }
        if let target = currentEntries.first(where: { $0.employeeId == employeeId }), !canEditEntry(target) {
            return
        }
        currentEntries.removeAll { $0.employeeId == employeeId }
        self.currentWeekSchedule?.entries = currentEntries
    }

    // MARK: - GÁN CA NHANH (QUICK ASSIGN - KHÓA PHẠM VI CỤM & GHI ĐỦ KEY NGÀY)
    public func quickAssign(targetEmployeeId: String?, shiftCode: String, days: [String]) {
        guard var currentEntries = self.currentWeekSchedule?.entries else { return }
        let shortKeys = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
        let fKeys = self.fullDateKeys
        var updatedCount = 0

        for idx in 0..<currentEntries.count {
            if !canEditEntry(currentEntries[idx]) { continue }
            if targetEmployeeId == nil || currentEntries[idx].employeeId == targetEmployeeId {
                for d in days {
                    let sk = d.lowercased()
                    currentEntries[idx].days[sk] = shiftCode
                    if let dIdx = shortKeys.firstIndex(of: sk), fKeys.indices.contains(dIdx) {
                        currentEntries[idx].days[fKeys[dIdx]] = shiftCode
                    }
                }
                updatedCount += 1
            }
        }

        self.currentWeekSchedule?.entries = currentEntries
        if updatedCount > 0 {
            self.successMessage = "Đã gán nhanh ca \(shiftCode) cho \(updatedCount) KTV!"
        }
    }

    // MARK: - TẢI DANH SÁCH KTV CHÍNH THỨC TỪ SERVER API /dispatch-staff (~15KB, FALLBACK USERS)
    public func fetchCompanyKtvPool() async -> [ShiftEntry] {
        guard !companyId.isEmpty else { return [] }
        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        // 1. Ưu tiên API siêu nhẹ /api/companies/{comp}/dispatch-staff (~15KB thay vì 4MB)
        if let fastUrl = URL(string: "\(ServerConfig.serverBaseUrl)/api/companies/\(cleanComp)/dispatch-staff") {
            var fastReq = URLRequest(url: fastUrl)
            fastReq.timeoutInterval = 12
            if !idToken.isEmpty { fastReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
            if let (fData, fResp) = await DatabaseHelper.executeSafeRequest(fastReq),
               fResp.statusCode == 200,
               let fJson = try? JSONSerialization.jsonObject(with: fData) as? [String: Any],
               let staffArr = fJson["staff"] as? [[String: Any]], !staffArr.isEmpty {
                var fastKtvs: [ShiftEntry] = []
                for item in staffArr {
                    let role = (item["role"] as? String ?? "").uppercased()
                    if role.contains("ADMIN") || role.contains("HELPDESK") || role == "STAFF" || role == "USER" || role == "NHANVIEN" { continue }
                    let toNv = (item["toNghiepVu"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !toNv.isEmpty || role.contains("CHUYENVIEN") || role.contains("SPECIALIST") { continue }
                    let email = (item["email"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    guard email.contains("@") else { continue }
                    let fn = (item["fullName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let mnv = (item["maNhanVien"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let kv = (item["maKhuVuc"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                    let dv = (item["donVi"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let empId = !mnv.isEmpty ? mnv : (email.components(separatedBy: "@").first ?? email).uppercased()
                    fastKtvs.append(ShiftEntry(
                        employeeId: empId,
                        employeeName: fn.isEmpty ? email : fn,
                        days: [:],
                        maKhuVuc: kv,
                        donVi: dv,
                        employeeEmail: email
                    ))
                }
                if !fastKtvs.isEmpty {
                    return fastKtvs.sorted { $0.employeeName.localizedCaseInsensitiveCompare($1.employeeName) == .orderedAscending }
                }
            }
        }

        // 2. Fallback cũ nếu Server API không phản hồi
        let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/users?pageSize=5000"
        guard let url = URL(string: urlStr) else { return [] }

        var request = URLRequest(url: url)
        if !idToken.isEmpty {
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        }

        guard let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(request),
              httpResponse.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let documents = json["documents"] as? [[String: Any]] else {
            return []
        }

        var fetchedKtvs: [ShiftEntry] = []
        for doc in documents {
            guard let fields = doc["fields"] as? [String: Any] else { continue }
            let status = DatabaseHelper.getString(fields["status"] as? [String: Any]).uppercased()
            if status == "DISABLED" || status == "LOCKED" { continue }

            let role = DatabaseHelper.getString(fields["role"] as? [String: Any]).uppercased()
            if role.contains("ADMIN") || role.contains("HELPDESK") || role == "STAFF" || role == "USER" || role == "NHANVIEN" { continue }

            let fullName = DatabaseHelper.getString(fields["fullName"] as? [String: Any]).isEmpty
                ? DatabaseHelper.getString(fields["hoTen"] as? [String: Any])
                : DatabaseHelper.getString(fields["fullName"] as? [String: Any])
            let email = DatabaseHelper.getString(fields["email"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let mnv = DatabaseHelper.getString(fields["maNhanVien"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)
            let maKhuVuc = DatabaseHelper.getString(fields["maKhuVuc"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let dv = DatabaseHelper.getString(fields["donVi"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)

            let isKtv = role == "KYTHUAT" || role == "KTV" || role == "TECHNICIAN" ||
                        role.contains("KYTHUAT") || role.contains("KTV") || role.contains("TECHNICIAN")

            if isKtv {
                let docId = (doc["name"] as? String)?.components(separatedBy: "/").last ?? ""
                let stdMnv = lookupStandardKtvMnv(email: email, fullName: fullName)
                let emailPrefix = (email.components(separatedBy: "@").first ?? "").filter { $0.isLetter || $0.isNumber }.prefix(8).uppercased()
                let fallbackId = emailPrefix.isEmpty ? String(docId.prefix(8)).uppercased() : "NV\(emailPrefix)"
                let id = !mnv.isEmpty ? mnv : (!stdMnv.isEmpty ? stdMnv : fallbackId)
                fetchedKtvs.append(ShiftEntry(
                    employeeId: id,
                    employeeName: fullName.isEmpty ? id : fullName.uppercased(),
                    days: [:],
                    maKhuVuc: maKhuVuc,
                    donVi: dv,
                    employeeEmail: email
                ))
            }
        }
        return fetchedKtvs.sorted { $0.employeeName.localizedCompare($1.employeeName) == .orderedAscending }
    }

    // MARK: - ĐỒNG BỘ DANH SÁCH KTV TỪ USER COLLECTION (GIỮ NGUYÊN CA ĐÃ GÁN)
    public func syncKtvUsers() async {
        guard !companyId.isEmpty else { return }
        isLoading = true
        let fetchedKtvs = await fetchCompanyKtvPool()
        self.allTechUsers = fetchedKtvs

        if !fetchedKtvs.isEmpty {
            let existingEntries = self.currentWeekSchedule?.entries ?? []
            var merged: [ShiftEntry] = []
            for ktv in fetchedKtvs {
                let kEmail = ktv.employeeEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let kId = ktv.employeeId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let kName = ktv.employeeName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let existing =
                    (!kEmail.isEmpty ? existingEntries.first { $0.employeeEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == kEmail } : nil) ??
                    (!kId.isEmpty ? existingEntries.first { e in
                        let eEm = e.employeeEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        if !kEmail.isEmpty && !eEm.isEmpty && eEm != kEmail { return false }
                        return e.employeeId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == kId
                    } : nil) ??
                    (!kName.isEmpty ? existingEntries.first { e in
                        let eEm = e.employeeEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        let eId = e.employeeId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        if !kEmail.isEmpty && !eEm.isEmpty && eEm != kEmail { return false }
                        if !kId.isEmpty && !eId.isEmpty && eId != kId { return false }
                        return e.employeeName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == kName
                    } : nil)
                merged.append(ShiftEntry(
                    employeeId: ktv.employeeId,
                    employeeName: ktv.employeeName,
                    days: existing?.days ?? [:],
                    maKhuVuc: ktv.maKhuVuc.isEmpty ? (existing?.maKhuVuc ?? "") : ktv.maKhuVuc,
                    donVi: ktv.donVi.isEmpty ? (existing?.donVi ?? "") : ktv.donVi,
                    employeeEmail: ktv.employeeEmail.isEmpty ? (existing?.employeeEmail ?? "") : ktv.employeeEmail,
                    onsiteUnits: existing?.onsiteUnits ?? [:]
                ))
            }
            self.currentWeekSchedule?.entries = merged
            self.successMessage = "Đã đồng bộ \(merged.count) KTV phòng ban (giữ nguyên ca đã sắp)!"
        }
        isLoading = false
    }

    // MARK: - SAO CHÉP PHÂN CA TỪ TUẦN TRƯỚC (GIỮ NGUYÊN CÁC CỤM KHÁC VỚI TRƯỞNG CỤM)
    public func copyPreviousWeekSchedule() async {
        guard !companyId.isEmpty else { return }
        isLoading = true

        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        cal.minimumDaysInFirstWeek = 4
        let prevTarget = cal.date(byAdding: .weekOfYear, value: -1, to: currentMondayDate) ?? currentMondayDate
        let prevYear = cal.component(.yearForWeekOfYear, from: prevTarget)
        let prevWeek = cal.component(.weekOfYear, from: prevTarget)
        let prevWeekId = String(format: "%04d-W%02d", prevYear, prevWeek)

        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        let prevFullDateKeys: [String] = (0..<7).compactMap { offset in
            cal.date(byAdding: .day, value: offset, to: prevTarget).map { fmt.string(from: $0) }
        }
        let shortKeys = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
        let curFullDateKeys = self.fullDateKeys

        let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/shift_schedules/\(prevWeekId)"
        guard let url = URL(string: urlStr) else { isLoading = false; return }

        var request = URLRequest(url: url)
        if !idToken.isEmpty {
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        }

        guard let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(request),
              httpResponse.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let fields = json["fields"] as? [String: Any] else {
            isLoading = false
            self.errorMessage = "Không tìm thấy dữ liệu ca trực tuần trước (\(prevWeekId))."
            return
        }

        var prevEntries: [ShiftEntry] = []
        if let entriesObj = fields["entries"] as? [String: Any],
           let arrayVal = entriesObj["arrayValue"] as? [String: Any],
           let values = arrayVal["values"] as? [[String: Any]] {
            for item in values {
                if let mapVal = item["mapValue"] as? [String: Any],
                   let subFields = mapVal["fields"] as? [String: Any] {
                    let empId = DatabaseHelper.getString(subFields["employeeId"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)
                    let empName = DatabaseHelper.getString(subFields["employeeName"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)
                    let empEmail = (DatabaseHelper.getString(subFields["employeeEmail"] as? [String: Any]).isEmpty
                        ? DatabaseHelper.getString(subFields["email"] as? [String: Any])
                        : DatabaseHelper.getString(subFields["employeeEmail"] as? [String: Any])).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    let maKhuVuc = DatabaseHelper.getString(subFields["maKhuVuc"] as? [String: Any])
                    let donVi = DatabaseHelper.getString(subFields["donVi"] as? [String: Any])

                    var rawDays: [String: String] = [:]
                    if let daysObj = subFields["days"] as? [String: Any],
                       let daysMapVal = daysObj["mapValue"] as? [String: Any],
                       let dayFields = daysMapVal["fields"] as? [String: Any] {
                        for (dayKey, dayCodeVal) in dayFields {
                            let code = DatabaseHelper.getString(dayCodeVal as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)
                            if !code.isEmpty {
                                rawDays[dayKey.lowercased()] = code
                            }
                        }
                    }

                    var mappedDays: [String: String] = [:]
                    for (dIdx, sk) in shortKeys.enumerated() {
                        let prevFk = prevFullDateKeys.indices.contains(dIdx) ? prevFullDateKeys[dIdx] : ""
                        let code = (!prevFk.isEmpty ? rawDays[prevFk] : nil) ?? rawDays[sk] ?? ""
                        if !code.isEmpty {
                            mappedDays[sk] = code
                            if curFullDateKeys.indices.contains(dIdx) {
                                mappedDays[curFullDateKeys[dIdx]] = code
                            }
                        }
                    }
                    prevEntries.append(ShiftEntry(employeeId: empId, employeeName: empName, days: mappedDays, maKhuVuc: maKhuVuc, donVi: donVi, employeeEmail: empEmail))
                }
            }
        }

        if !prevEntries.isEmpty {
            if isScopedLeaderEditor {
                var currentEntries = self.currentWeekSchedule?.entries ?? []
                for idx in 0..<currentEntries.count {
                    if !canEditEntry(currentEntries[idx]) { continue }
                    let cur = currentEntries[idx]
                    let curEm = cur.employeeEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    let curId = cur.employeeId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    let matchedPrev =
                        (!curEm.isEmpty ? prevEntries.first(where: { $0.employeeEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == curEm }) : nil) ??
                        (!curId.isEmpty ? prevEntries.first(where: {
                            let peEm = $0.employeeEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                            if !curEm.isEmpty && !peEm.isEmpty && peEm != curEm { return false }
                            return $0.employeeId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == curId
                        }) : nil)
                    if let pe = matchedPrev {
                        currentEntries[idx].days = pe.days
                        let cleanedOnsite = pe.onsiteUnits.filter { _, val in
                            let up = val.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                            return !up.isEmpty && up != "ONSITE" && up != "ONSITE_CHUNG" && up != "TẠI ĐIỂM BÁN" && up != "TAI DIEM BAN"
                        }
                        currentEntries[idx].onsiteUnits = cleanedOnsite
                    }
                }
                self.currentWeekSchedule?.entries = currentEntries
                self.successMessage = "Đã sao chép lịch từ tuần trước (\(prevWeekId)) cho phạm vi \(managedClusterCodes.joined(separator: ", "))!"
            } else {
                self.currentWeekSchedule?.entries = prevEntries
                self.successMessage = "Đã sao chép phân ca từ tuần trước (\(prevWeekId))!"
            }
        }
        isLoading = false
    }

    // MARK: - LƯU PHÂN CA TUẦN LÊN FIRESTORE
    public func saveSchedule() async {
        guard let entries = self.currentWeekSchedule?.entries else { return }
        var missingNames: [String] = []
        for entry in entries {
            if isScopedLeaderEditor && !canEditEntry(entry) { continue }
            for (_, v) in entry.onsiteUnits {
                let up = v.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                if up == "ONSITE" || up == "ONSITE_CHUNG" || up == "TẠI ĐIỂM BÁN" || up == "TAI DIEM BAN" {
                    if !missingNames.contains(entry.employeeName) {
                        missingNames.append(entry.employeeName)
                    }
                }
            }
        }
        if !missingNames.isEmpty {
            self.errorMessage = "⚠️ Còn ca Onsite chưa chọn đơn vị cụ thể (\(missingNames.prefix(3).joined(separator: ", "))). Vui lòng chọn siêu thị tại các ô cảnh báo cam trước khi lưu!"
            return
        }
        isSaving = true
        errorMessage = nil

        let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/shift_schedules/\(currentWeekId)?updateMask.fieldPaths=entries&updateMask.fieldPaths=updatedAt&updateMask.fieldPaths=updatedBy&updateMask.fieldPaths=weekStart"
        guard let url = URL(string: urlStr) else { isSaving = false; return }

        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        if !idToken.isEmpty {
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        var arrayValues: [[String: Any]] = []
        let shortKeys = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
        let fKeys = self.fullDateKeys

        for entry in entries {
            var dayFields: [String: Any] = [:]
            // Chỉ ghi các ngày có ca trong 7 ngày của tuần (loại bỏ triệt để key cũ bị xóa)
            for (dIdx, sk) in shortKeys.enumerated() {
                let fk = fKeys.indices.contains(dIdx) ? fKeys[dIdx] : ""
                let code = entry.days[sk] ?? (!fk.isEmpty ? entry.days[fk] : nil) ?? ""
                if !code.isEmpty {
                    dayFields[sk] = ["stringValue": code]
                    if !fk.isEmpty { dayFields[fk] = ["stringValue": code] }
                }
            }
            let entryMap: [String: Any] = [
                "mapValue": [
                    "fields": [
                        "employeeId": ["stringValue": entry.employeeId],
                        "employeeName": ["stringValue": entry.employeeName],
                        "employeeEmail": ["stringValue": entry.employeeEmail],
                        "email": ["stringValue": entry.employeeEmail],
                        "maKhuVuc": ["stringValue": entry.maKhuVuc],
                        "donVi": ["stringValue": entry.donVi],
                        "days": [
                            "mapValue": [
                                "fields": dayFields
                            ]
                        ],
                        "onsiteUnits": [
                            "mapValue": [
                                "fields": Dictionary(uniqueKeysWithValues: entry.onsiteUnits.filter { !$0.value.isEmpty }.map { ($0.key, ["stringValue": $0.value]) })
                            ]
                        ]
                    ]
                ]
            ]
            arrayValues.append(entryMap)
        }

        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let weekStartMillis = Int64(currentMondayDate.timeIntervalSince1970 * 1000)
        let body: [String: Any] = [
            "fields": [
                "weekStart": ["integerValue": String(weekStartMillis)],
                "entries": [
                    "arrayValue": [
                        "values": arrayValues
                    ]
                ],
                "updatedAt": ["integerValue": String(now)],
                "updatedBy": ["stringValue": user.email]
            ]
        ]

        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        if let (respData, httpResp) = await DatabaseHelper.executeSafeRequest(request) {
            if (200...299).contains(httpResp.statusCode) {
                self.successMessage = "✅ Đã lưu phân ca tuần thành công!"
                self.fetchShiftSchedule()
            } else {
                var serverMsg = ""
                if let errJson = try? JSONSerialization.jsonObject(with: respData) as? [String: Any] {
                    if let errObj = errJson["error"] as? [String: Any], let m = errObj["message"] as? String {
                        serverMsg = m
                    } else if let m = errJson["message"] as? String {
                        serverMsg = m
                    }
                }
                self.errorMessage = serverMsg.isEmpty ? "Lỗi lưu phân ca tuần (HTTP \(httpResp.statusCode))." : serverMsg
            }
        } else {
            self.errorMessage = "Lỗi kết nối máy chủ khi lưu phân ca tuần."
        }
        isSaving = false
    }

    // MARK: - XUẤT CSV LỊCH PHÂN CA
    public func exportCsvString() -> String {
        guard let entries = self.currentWeekSchedule?.entries else { return "" }
        var csv = "MNV,Ho Ten,Cum,\(dateLabels.joined(separator: ","))\n"
        let dayKeys = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
        for e in entries {
            let rowDays = dayKeys.map { e.days[$0] ?? "" }
            csv += "\"\(e.employeeId)\",\"\(e.employeeName)\",\"\(e.maKhuVuc)\",\(rowDays.joined(separator: ","))\n"
        }
        return csv
    }
}
