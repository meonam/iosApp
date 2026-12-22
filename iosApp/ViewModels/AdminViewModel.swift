import SwiftUI

// MARK: - ADMIN VIEW MODEL (ĐỒNG BỘ 1:1 THEO ADMINVIEWMODEL.KT & SUPERADMINPORTALSCREEN TRÊN ANDROID)
@MainActor
public class AdminViewModel: ObservableObject {
    public var currentUser: User
    public var companyId: String
    public var idToken: String

    @Published public var allUsers: [User] = []
    @Published public var departments: [Department] = []
    @Published public var units: [DonVi] = []
    @Published public var regions: [KhuVuc] = []
    @Published public var suggestedStores: [SgcoopStore] = SgcoopStores.list
    @Published public var userCountByDept: [String: Int] = [:]
    @Published public var deviceCountByDept: [String: Int] = [:]
    @Published public var deviceTypes: [String] = [
        "Máy tính để bàn (PC)", "Máy tính xách tay (Laptop)", "Màn hình máy tính",
        "Máy in văn phòng (Laser A4)", "Máy in bill / nhiệt (POS)", "Máy quét mã vạch",
        "Máy kiểm kho (PDA / Scan Memo)", "Thiết bị POS / Máy tính tiền",
        "Thiết bị mạng (Switch / Router / AP)", "Máy chủ (Server / Storage)",
        "Bộ lưu điện (UPS)", "Máy chấm công (Vân tay / FaceID)",
        "Camera quan sát & an ninh (CCTV)", "Tủ đông / Tủ mát siêu thị",
        "Máy lạnh / Điều hòa không khí", "Máy phát điện / Trạm biến áp"
    ]

    @Published public var isLoading: Bool = false
    @Published public var errorMessage: String? = nil
    @Published public var successMessage: String? = nil

    @Published public var systemConfig: SystemConfig? = nil
    @Published public var isLoadingConfig = false
    @Published public var allowHelpdeskUserManagement: Bool = false
    @Published public var notifications: [AppNotification] = []
    @Published public var isLoadingNotifications = false

    public init(user: User, companyId: String, idToken: String) {
        self.currentUser = user
        self.companyId = companyId.isEmpty ? "SGCOOP" : companyId
        self.idToken = idToken
    }

    public var pendingUsers: [User] {
        allUsers.filter { $0.status.uppercased() == "PENDING" }
    }

    public func fetchAllDataIfNeeded() {
        if allUsers.isEmpty {
            fetchUsers()
        }
        if departments.isEmpty {
            fetchDepartments()
        }
        if units.isEmpty || regions.isEmpty {
            fetchUnitsAndRegions()
        }
        if specialistTeams.isEmpty {
            Task {
                await fetchSpecialistTeams()
            }
        }
        Task {
            await fetchSystemToggleConfig()
        }
    }

    public func refreshAllData() {
        fetchUsers()
        fetchDepartments()
        fetchUnitsAndRegions()
        Task {
            await fetchSpecialistTeams()
            await fetchSystemToggleConfig()
        }
    }

    // MARK: - FETCH USERS (TẢI DANH SÁCH TÀI KHOẢN TỪ SERVER REST API + FALLBACK FIRESTORE)
    public func fetchUsers() {
        isLoading = true
        errorMessage = nil

        Task {
            let comp = (self.companyId.isEmpty ? "SGCOOP" : self.companyId).uppercased()
            let base = ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let tok = self.idToken

            // Đẩy toàn bộ vòng lặp tải 20 trang + JSONSerialization ra luồng nền (không bao giờ chặn Main Thread)
            let (apiSucceeded, loadedItems): (Bool, [[String: Any]]) = await Task.detached(priority: .userInitiated) {
                var items: [[String: Any]] = []
                var page = 1
                var totalPages = 1
                var ok = false
                repeat {
                    let apiUrlStr = "\(base)/api/companies/\(comp)/org/users?page=\(page)&limit=200"
                    guard let apiUrl = URL(string: apiUrlStr) else { break }
                    var apiReq = URLRequest(url: apiUrl)
                    apiReq.httpMethod = "GET"
                    apiReq.addValue("application/json", forHTTPHeaderField: "Accept")
                    if !tok.isEmpty {
                        apiReq.addValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
                    }
                    if let (data, resp) = await DatabaseHelper.executeSafeRequest(apiReq),
                       resp.statusCode == 200,
                       let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       (json["success"] as? Bool) == true,
                       let usersArr = json["users"] as? [[String: Any]] {
                        ok = true
                        items.append(contentsOf: usersArr)
                        totalPages = max(1, (json["totalPages"] as? NSNumber)?.intValue ?? 1)
                        if usersArr.isEmpty { break }
                        page += 1
                    } else {
                        break
                    }
                } while page <= totalPages && page <= 20
                return (ok, items)
            }.value

            if apiSucceeded {
                let parsed = parseOrgUsers(from: loadedItems)
                if (!parsed.isEmpty || self.allUsers.isEmpty) && self.allUsers != parsed {
                    self.allUsers = parsed
                }
                self.isLoading = false
                return
            }

            let urlString = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/users?pageSize=200"
            guard let url = URL(string: urlString) else {
                self.isLoading = false
                return
            }

            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            if !idToken.isEmpty {
                request.addValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            }

            // Fallback: subcollection theo companyId, nếu không có thì fallback ra root `users`
            if let (data, response) = await DatabaseHelper.executeSafeRequest(request),
               response.statusCode == 200,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let documents = json["documents"] as? [[String: Any]], !documents.isEmpty {
                let parsed = parseUsers(from: documents)
                if !parsed.isEmpty || self.allUsers.isEmpty {
                    self.allUsers = parsed
                }
                self.isLoading = false
                return
            }

            guard let rootUrl = URL(string: "\(ServerConfig.documentsBaseUrl)/users?pageSize=200") else {
                self.isLoading = false
                return
            }
            var rootRequest = URLRequest(url: rootUrl)
            if !idToken.isEmpty {
                rootRequest.addValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            }

            if let (data, response) = await DatabaseHelper.executeSafeRequest(rootRequest),
               response.statusCode == 200,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let documents = json["documents"] as? [[String: Any]] {
                let parsed = parseUsers(from: documents)
                if !parsed.isEmpty || self.allUsers.isEmpty {
                    self.allUsers = parsed
                }
            } else {
                if self.allUsers.isEmpty {
                    self.allUsers = []
                    self.errorMessage = "Không thể tải danh sách tài khoản từ máy chủ."
                }
            }
            self.isLoading = false
        }
    }

    private func parseOrgUsers(from items: [[String: Any]]) -> [User] {
        func str(_ dict: [String: Any], _ keys: [String]) -> String {
            for k in keys {
                if let v = dict[k] as? String {
                    let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !t.isEmpty { return t }
                }
            }
            return ""
        }
        func int64Val(_ dict: [String: Any], _ key: String) -> Int64 {
            if let n = dict[key] as? NSNumber { return n.int64Value }
            if let s = dict[key] as? String, let v = Int64(s) { return v }
            return 0
        }
        let users: [User] = items.compactMap { d -> User? in
            let email = str(d, ["email", "id"]).lowercased()
            guard !email.isEmpty else { return nil }
            let rawDonVi = str(d, ["donVi", "tenDonVi"])
            let rawUnitId = str(d, ["unitId"])
            var finalDonVi = rawDonVi
            if !rawUnitId.isEmpty && !finalDonVi.isEmpty && finalDonVi != rawUnitId {
                if !finalDonVi.contains(" - ") && !finalDonVi.hasPrefix(rawUnitId) {
                    finalDonVi = "\(rawUnitId) - \(finalDonVi)"
                }
            } else if !rawUnitId.isEmpty && finalDonVi.isEmpty {
                finalDonVi = rawUnitId
            }
            return User(
                maNhanVien: str(d, ["maNhanVien", "employeeId", "mnv"]),
                email: email,
                role: str(d, ["role"]).ifEmpty("STAFF"),
                fullName: str(d, ["fullName", "hoTen", "name", "displayName"]),
                phone: str(d, ["phone", "soDienThoai", "phoneNumber", "sdt"]),
                donVi: finalDonVi,
                companyId: str(d, ["companyId"]).ifEmpty(self.companyId),
                departmentId: str(d, ["departmentId", "phongBan"]),
                status: str(d, ["status"]).ifEmpty("ACTIVE"),
                avatarUrl: str(d, ["profileImageUrl", "avatarUrl", "photoUrl", "avatar"]),
                createdAt: int64Val(d, "createdAt"),
                mustChangePassword: (d["mustChangePassword"] as? Bool) ?? false,
                maKhuVuc: str(d, ["maKhuVuc", "khuVuc"]),
                isClusterLeader: (d["isClusterLeader"] as? Bool) ?? false,
                toNghiepVu: str(d, ["toNghiepVu"]),
                lastActiveAt: int64Val(d, "lastActiveAt"),
                isOnline: (d["isOnline"] as? Bool) ?? false,
                permissions: (d["permissions"] as? [String]) ?? [],
                disabledReason: str(d, ["disabledReason"]),
                boundDeviceId: str(d, ["boundDeviceId"]),
                boundDeviceName: str(d, ["boundDeviceName"]),
                boundDevicePlatform: str(d, ["boundDevicePlatform"]),
                boundDeviceAt: int64Val(d, "boundDeviceAt"),
                deviceResetCount: (d["deviceResetCount"] as? NSNumber)?.intValue ?? 0,
                lastDeviceResetAt: int64Val(d, "lastDeviceResetAt"),
                lastReleasedDeviceId: str(d, ["lastReleasedDeviceId"]),
                lastReleasedDeviceName: str(d, ["lastReleasedDeviceName"]),
                lastReleasedAt: int64Val(d, "lastReleasedAt")
            )
        }
        if self.userCountByDept.isEmpty {
            var uMap: [String: Int] = [:]
            for u in users {
                let key = u.departmentId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if !key.isEmpty {
                    uMap[key, default: 0] += 1
                }
            }
            if !uMap.isEmpty {
                self.userCountByDept = uMap
            }
        }
        return users
    }

    private func parseUsers(from documents: [[String: Any]]) -> [User] {
        let users: [User] = documents.compactMap { doc -> User? in
            guard let name = doc["name"] as? String,
                  let fields = doc["fields"] as? [String: Any] else { return nil }
            let email = name.components(separatedBy: "/").last ?? ""
            let rawDept = DatabaseHelper.getString(fields["departmentId"] as? [String: Any])
            let rawPb = DatabaseHelper.getString(fields["phongBan"] as? [String: Any])
            let finalDept = rawDept.isEmpty ? rawPb : rawDept

            let resolvedName = DatabaseHelper.getFirstNonEmptyString(fields, keys: ["fullName", "name", "hoTen"])
            let resolvedPhone = DatabaseHelper.resolvePhone(fields)
            let resolvedMnv = DatabaseHelper.getFirstNonEmptyString(fields, keys: ["maNhanVien", "employeeId", "mnv"])
            let resolvedAvatar = DatabaseHelper.getFirstNonEmptyString(fields, keys: ["profileImageUrl", "avatarUrl", "photoUrl"])
            let rawDonVi = DatabaseHelper.getFirstNonEmptyString(fields, keys: ["donVi", "tenDonVi"])
            let rawUnitId = DatabaseHelper.getString(fields["unitId"] as? [String: Any])
            var finalDonVi = rawDonVi
            if !rawUnitId.isEmpty && !finalDonVi.isEmpty && finalDonVi != rawUnitId {
                if !finalDonVi.contains(" - ") && !finalDonVi.hasPrefix(rawUnitId) {
                    finalDonVi = "\(rawUnitId) - \(finalDonVi)"
                }
            } else if !rawUnitId.isEmpty && finalDonVi.isEmpty {
                finalDonVi = rawUnitId
            }

            return User(
                maNhanVien: resolvedMnv,
                email: email,
                role: DatabaseHelper.getString(fields["role"] as? [String: Any]),
                fullName: resolvedName,
                phone: resolvedPhone,
                donVi: finalDonVi,
                companyId: DatabaseHelper.getString(fields["companyId"] as? [String: Any]),
                departmentId: finalDept,
                status: DatabaseHelper.getString(fields["status"] as? [String: Any]).ifEmpty("ACTIVE"),
                avatarUrl: resolvedAvatar,
                createdAt: DatabaseHelper.getInt64(fields["createdAt"] as? [String: Any]),
                mustChangePassword: DatabaseHelper.getBool(fields["mustChangePassword"] as? [String: Any]),
                maKhuVuc: DatabaseHelper.getFirstNonEmptyString(fields, keys: ["maKhuVuc", "khuVuc"]),
                isClusterLeader: DatabaseHelper.getBool(fields["isClusterLeader"] as? [String: Any]),
                toNghiepVu: DatabaseHelper.getString(fields["toNghiepVu"] as? [String: Any]),
                lastActiveAt: DatabaseHelper.getInt64(fields["lastActiveAt"] as? [String: Any]),
                isOnline: DatabaseHelper.getBool(fields["isOnline"] as? [String: Any]),
                permissions: DatabaseHelper.getStringArray(fields["permissions"] as? [String: Any]),
                disabledReason: DatabaseHelper.getString(fields["disabledReason"] as? [String: Any]),
                boundDeviceId: DatabaseHelper.getString(fields["boundDeviceId"] as? [String: Any]),
                boundDeviceName: DatabaseHelper.getString(fields["boundDeviceName"] as? [String: Any]),
                boundDevicePlatform: DatabaseHelper.getString(fields["boundDevicePlatform"] as? [String: Any]),
                boundDeviceAt: DatabaseHelper.getInt64(fields["boundDeviceAt"] as? [String: Any]),
                deviceResetCount: Int(DatabaseHelper.getInt64(fields["deviceResetCount"] as? [String: Any])),
                lastDeviceResetAt: DatabaseHelper.getInt64(fields["lastDeviceResetAt"] as? [String: Any]),
                lastReleasedDeviceId: DatabaseHelper.getString(fields["lastReleasedDeviceId"] as? [String: Any]),
                lastReleasedDeviceName: DatabaseHelper.getString(fields["lastReleasedDeviceName"] as? [String: Any]),
                lastReleasedAt: DatabaseHelper.getInt64(fields["lastReleasedAt"] as? [String: Any])
            )
        }

        var uMap: [String: Int] = [:]
        for u in users {
            let key = u.departmentId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !key.isEmpty {
                uMap[key, default: 0] += 1
            }
        }
        if !uMap.isEmpty {
            self.userCountByDept = uMap
        }

        return users
    }

    @discardableResult
    private func patchUserDocument(email: String, fields: [String: Any], updateMasks: [String]) async -> (Bool, String?) {
        let comp = self.companyId.isEmpty ? "SGCOOP" : self.companyId
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let encodedEmail = cleanEmail.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? cleanEmail
        let maskQuery = updateMasks.map { "updateMask.fieldPaths=\($0)" }.joined(separator: "&")

        let primaryUrlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/users/\(encodedEmail)?\(maskQuery)"
        var primaryOk = false
        var serverErr: String? = nil

        if let url = URL(string: primaryUrlStr) {
            var request = URLRequest(url: url)
            request.httpMethod = "PATCH"
            request.addValue("application/json", forHTTPHeaderField: "Content-Type")
            if !idToken.isEmpty { request.addValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
            request.httpBody = try? JSONSerialization.data(withJSONObject: ["fields": fields])
            if let (data, http) = await DatabaseHelper.executeSafeRequest(request) {
                if (200...299).contains(http.statusCode) {
                    primaryOk = true
                } else {
                    if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let errObj = json["error"] as? [String: Any],
                       let msg = errObj["message"] as? String, !msg.isEmpty {
                        serverErr = msg
                    } else {
                        serverErr = "Máy chủ từ chối cập nhật (HTTP \(http.statusCode))."
                    }
                }
            } else {
                serverErr = "Không thể kết nối máy chủ để cập nhật."
            }
        }

        if primaryOk {
            let mirrorUrlStr = "\(ServerConfig.documentsBaseUrl)/users/\(encodedEmail)?\(maskQuery)"
            if let mirrorUrl = URL(string: mirrorUrlStr) {
                var mReq = URLRequest(url: mirrorUrl)
                mReq.httpMethod = "PATCH"
                mReq.addValue("application/json", forHTTPHeaderField: "Content-Type")
                if !idToken.isEmpty { mReq.addValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
                mReq.httpBody = try? JSONSerialization.data(withJSONObject: ["fields": fields])
                _ = await DatabaseHelper.executeSafeRequest(mReq)
            }
        }
        return (primaryOk, serverErr)
    }

    // MARK: - TRANSFER USER (ĐIỀU CHUYỂN PHÒNG BAN / ĐƠN VỊ)
    public func transferUser(email: String, newUnit: String, newDept: String) {
        isLoading = true
        Task {
            let patchFields: [String: Any] = [
                "donVi": DatabaseHelper.valueToFirestore(newUnit),
                "departmentId": DatabaseHelper.valueToFirestore(newDept)
            ]
            await patchUserDocument(email: email, fields: patchFields, updateMasks: ["donVi", "departmentId"])

            if let idx = allUsers.firstIndex(where: { $0.email.caseInsensitiveCompare(email) == .orderedSame }) {
                allUsers[idx].donVi = newUnit
                allUsers[idx].departmentId = newDept
            }
            self.isLoading = false
            self.successMessage = "✅ Đã điều chuyển nhân viên sang \(newUnit) - \(newDept)"
        }
    }

    // MARK: - UPDATE ROLE (PHÂN QUYỀN VAI TRÒ)
    public func updateUserRole(email: String, newRole: String) {
        isLoading = true
        Task {
            let patchFields: [String: Any] = [
                "role": DatabaseHelper.valueToFirestore(newRole)
            ]
            await patchUserDocument(email: email, fields: patchFields, updateMasks: ["role"])

            if let idx = allUsers.firstIndex(where: { $0.email.caseInsensitiveCompare(email) == .orderedSame }) {
                allUsers[idx].role = newRole
            }
            self.isLoading = false
            self.successMessage = "✅ Đã cập nhật vai trò thành \(newRole)"
        }
    }

    // MARK: - DISABLE / ENABLE USER
    public func disableUser(email: String, disable: Bool, reason: String = "") {
        isLoading = true
        Task {
            let newStatus = disable ? "DISABLED" : "ACTIVE"
            var patchFields: [String: Any] = [
                "status": DatabaseHelper.valueToFirestore(newStatus)
            ]
            var updateMasks = ["status"]
            if disable {
                patchFields["disabledReason"] = DatabaseHelper.valueToFirestore(reason)
                updateMasks.append("disabledReason")
            } else {
                patchFields["disabledReason"] = DatabaseHelper.valueToFirestore("")
                updateMasks.append("disabledReason")
            }
            await patchUserDocument(email: email, fields: patchFields, updateMasks: updateMasks)

            if let idx = allUsers.firstIndex(where: { $0.email.caseInsensitiveCompare(email) == .orderedSame }) {
                allUsers[idx].status = newStatus
                allUsers[idx].disabledReason = disable ? reason : ""
            }
            self.isLoading = false
            self.successMessage = disable ? "Đã khóa tài khoản: \(email)" : "Đã mở khóa tài khoản: \(email)"
        }
    }

    // MARK: - RESET PASSWORD
    public func resetUserPassword(email: String) {
        isLoading = true
        Task {
            let patchFields: [String: Any] = [
                "mustChangePassword": DatabaseHelper.valueToFirestore(true)
            ]
            await patchUserDocument(email: email, fields: patchFields, updateMasks: ["mustChangePassword"])

            self.isLoading = false
            self.successMessage = "Đã yêu cầu đổi mật khẩu cho: \(email)"
        }
    }

    // MARK: - RESET PASSWORD DIRECT WITH VALUE (1:1 VỚI ANDROID RESET USER PASSWORD)
    @discardableResult
    public func resetUserPassword(email: String, newPassword: String) async -> Bool {
        isLoading = true
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let patchFields: [String: Any] = [
            "password": DatabaseHelper.valueToFirestore(newPassword),
            "newPassword": DatabaseHelper.valueToFirestore(newPassword),
            "mustChangePassword": DatabaseHelper.valueToFirestore(true),
            "updatedAt": DatabaseHelper.valueToFirestore(nowMs)
        ]
        await patchUserDocument(email: email, fields: patchFields, updateMasks: ["password", "newPassword", "mustChangePassword", "updatedAt"])
        self.isLoading = false
        self.successMessage = "Mật khẩu mới của \(email) là: \(newPassword)"
        return true
    }

    // MARK: - RESET USER DEVICE BINDING (HỦY LIÊN KẾT MÁY CHẤM CÔNG - CHỐNG CHẤM CÔNG HỘ)
    @discardableResult
    public func resetUserDeviceBinding(email: String, reason: String = "") async -> Bool {
        isLoading = true
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        var patchFields: [String: Any] = [
            "boundDeviceId": DatabaseHelper.valueToFirestore(""),
            "boundDeviceName": DatabaseHelper.valueToFirestore(""),
            "boundDevicePlatform": DatabaseHelper.valueToFirestore(""),
            "boundDeviceAt": DatabaseHelper.valueToFirestore(Int64(0)),
            "updatedAt": DatabaseHelper.valueToFirestore(nowMs)
        ]
        var updateMasks = ["boundDeviceId", "boundDeviceName", "boundDevicePlatform", "boundDeviceAt", "updatedAt"]
        let cleanReason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanReason.isEmpty {
            patchFields["deviceResetReason"] = DatabaseHelper.valueToFirestore(cleanReason)
            updateMasks.append("deviceResetReason")
        }
        let (ok, errMsg) = await patchUserDocument(email: email, fields: patchFields, updateMasks: updateMasks)
        if !ok {
            self.isLoading = false
            self.errorMessage = errMsg ?? "Hủy liên kết thiết bị thất bại."
            return false
        }

        if let idx = allUsers.firstIndex(where: { $0.email.caseInsensitiveCompare(email) == .orderedSame }) {
            let prevId = allUsers[idx].boundDeviceId
            let prevName = allUsers[idx].boundDeviceName.isEmpty ? prevId : allUsers[idx].boundDeviceName
            allUsers[idx].boundDeviceId = ""
            allUsers[idx].boundDeviceName = ""
            allUsers[idx].boundDevicePlatform = ""
            allUsers[idx].boundDeviceAt = 0
            allUsers[idx].deviceResetCount += 1
            allUsers[idx].lastDeviceResetAt = nowMs
            allUsers[idx].lastReleasedDeviceId = prevId
            allUsers[idx].lastReleasedDeviceName = prevName
            allUsers[idx].lastReleasedAt = nowMs
        }
        self.isLoading = false
        self.successMessage = "✅ Đã hủy liên kết thiết bị chấm công của \(email) và lưu Nhật ký hoạt động."
        return true
    }

    // MARK: - OVERRIDE 24H DEVICE COOLDOWN (CHỈ ADMIN)
    @discardableResult
    public func overrideDeviceCooldown(email: String, reason: String = "") async -> Bool {
        isLoading = true
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let cleanReason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        let patchFields: [String: Any] = [
            "lastReleasedDeviceId": DatabaseHelper.valueToFirestore(""),
            "lastReleasedAt": DatabaseHelper.valueToFirestore(Int64(0)),
            "cooldownOverrideReason": DatabaseHelper.valueToFirestore(cleanReason.isEmpty ? "Admin gỡ sớm khóa nguội 24h" : cleanReason),
            "updatedAt": DatabaseHelper.valueToFirestore(nowMs)
        ]
        let updateMasks = ["lastReleasedDeviceId", "lastReleasedAt", "cooldownOverrideReason", "updatedAt"]
        let (ok, errMsg) = await patchUserDocument(email: email, fields: patchFields, updateMasks: updateMasks)
        if !ok {
            self.isLoading = false
            self.errorMessage = errMsg ?? "Gỡ khóa nguội 24h thất bại (chỉ Admin mới có quyền)."
            return false
        }

        if let idx = allUsers.firstIndex(where: { $0.email.caseInsensitiveCompare(email) == .orderedSame }) {
            allUsers[idx].lastReleasedDeviceId = ""
            allUsers[idx].lastReleasedAt = 0
        }
        self.isLoading = false
        self.successMessage = "✅ Đã gỡ sớm khóa nguội 24h cho máy cũ của \(email) và lưu Nhật ký hoạt động."
        return true
    }

    private func callOrgRestApi(method: String, path: String, payload: [String: Any]? = nil) async -> Bool {
        let base = ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(base)\(path)") else { return false }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.addValue("application/json", forHTTPHeaderField: "Accept")
        if payload != nil {
            request.addValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: payload!)
        }
        if !idToken.isEmpty {
            request.addValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        }
        if let (data, resp) = await DatabaseHelper.executeSafeRequest(request),
           (200...299).contains(resp.statusCode) {
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let ok = obj["success"] as? Bool {
                return ok
            }
            return true
        }
        return false
    }

    // MARK: - SAVE USER PERMISSIONS (1:1 VỚI ANDROID PHÂN QUYỀN)
    @discardableResult
    public func saveUserPermissions(
        email: String,
        role: String,
        departmentId: String,
        unitId: String,
        donVi: String,
        fullName: String,
        phone: String,
        maKhuVuc: String,
        maNhanVien: String,
        permissions: [String],
        toNghiepVu: String
    ) async -> Bool {
        isLoading = true
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let cleanRole = role.uppercased()
        let cleanPhone = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanMnv = maNhanVien.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanDept = departmentId.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanUnit = donVi.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanName = fullName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanKv = maKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTo = toNghiepVu.trimmingCharacters(in: .whitespacesAndNewlines)

        let patchFields: [String: Any] = [
            "role": DatabaseHelper.valueToFirestore(cleanRole),
            "permissions": DatabaseHelper.valueToFirestore(permissions),
            "departmentId": DatabaseHelper.valueToFirestore(cleanDept),
            "phongBan": DatabaseHelper.valueToFirestore(cleanDept),
            "unitId": DatabaseHelper.valueToFirestore(unitId),
            "donVi": DatabaseHelper.valueToFirestore(cleanUnit),
            "phone": DatabaseHelper.valueToFirestore(cleanPhone),
            "phoneNumber": DatabaseHelper.valueToFirestore(cleanPhone),
            "sdt": DatabaseHelper.valueToFirestore(cleanPhone),
            "soDienThoai": DatabaseHelper.valueToFirestore(cleanPhone),
            "maNhanVien": DatabaseHelper.valueToFirestore(cleanMnv),
            "employeeId": DatabaseHelper.valueToFirestore(cleanMnv),
            "maKhuVuc": DatabaseHelper.valueToFirestore(cleanKv),
            "khuVuc": DatabaseHelper.valueToFirestore(cleanKv),
            "toNghiepVu": DatabaseHelper.valueToFirestore(cleanTo),
            "fullName": DatabaseHelper.valueToFirestore(cleanName),
            "name": DatabaseHelper.valueToFirestore(cleanName),
            "updatedAt": DatabaseHelper.valueToFirestore(nowMs)
        ]
        let updateMasks = [
            "role", "permissions", "departmentId", "phongBan", "unitId", "donVi",
            "phone", "phoneNumber", "sdt", "soDienThoai", "maNhanVien", "employeeId",
            "maKhuVuc", "khuVuc", "toNghiepVu", "fullName", "name", "updatedAt"
        ]
        let comp = self.companyId.isEmpty ? "SGCOOP" : self.companyId.uppercased()
        let encodedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? email
        let restPayload: [String: Any] = [
            "role": cleanRole,
            "permissions": permissions,
            "departmentId": cleanDept,
            "phongBan": cleanDept,
            "unitId": unitId,
            "donVi": cleanUnit,
            "phone": cleanPhone,
            "soDienThoai": cleanPhone,
            "maNhanVien": cleanMnv,
            "mnvDisplay": cleanMnv,
            "maKhuVuc": cleanKv,
            "toNghiepVu": cleanTo,
            "fullName": cleanName,
            "hoTen": cleanName
        ]
        var ok = await callOrgRestApi(method: "PATCH", path: "/api/companies/\(comp)/org/users/\(encodedEmail)", payload: restPayload)
        var errMsg: String? = nil
        if !ok {
            let (fallbackOk, fallbackErr) = await patchUserDocument(email: email, fields: patchFields, updateMasks: updateMasks)
            ok = fallbackOk
            errMsg = fallbackErr
        }
        if !ok {
            self.isLoading = false
            self.errorMessage = errMsg ?? "Lưu phân quyền thất bại."
            return false
        }

        // Cập nhật local state
        if let idx = allUsers.firstIndex(where: { $0.email.caseInsensitiveCompare(email) == .orderedSame }) {
            allUsers[idx].role = cleanRole
            allUsers[idx].permissions = permissions
            allUsers[idx].departmentId = cleanDept
            allUsers[idx].donVi = cleanUnit
            allUsers[idx].phone = cleanPhone
            allUsers[idx].maNhanVien = cleanMnv
            allUsers[idx].maKhuVuc = cleanKv
            allUsers[idx].toNghiepVu = cleanTo
            allUsers[idx].fullName = cleanName
        }
        self.isLoading = false
        self.successMessage = "✅ Đã lưu phân quyền cho: \(email)"
        return true
    }

    // MARK: - DELETE USER
    @discardableResult
    public func deleteUser(email: String) async -> Bool {
        isLoading = true
        let comp = self.companyId.isEmpty ? "SGCOOP" : self.companyId.uppercased()
        let encodedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? email
        let apiDeleted = await callOrgRestApi(method: "DELETE", path: "/api/companies/\(comp)/org/users/\(encodedEmail)")
        if !apiDeleted {
            let urls = [
                "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/users/\(encodedEmail)",
                "\(ServerConfig.documentsBaseUrl)/users/\(encodedEmail)"
            ]
            for urlStr in urls {
                guard let url = URL(string: urlStr) else { continue }
                var request = URLRequest(url: url)
                request.httpMethod = "DELETE"
                if !idToken.isEmpty { request.addValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
                _ = await DatabaseHelper.executeSafeRequest(request)
            }
        }
        allUsers.removeAll { $0.email.caseInsensitiveCompare(email) == .orderedSame }
        self.isLoading = false
        self.successMessage = "🗑️ Đã xóa tài khoản: \(email)"
        return true
    }

    // MARK: - CREATE USER
    @discardableResult
    public func createUser(
        email: String,
        fullName: String,
        mnv: String,
        phone: String,
        role: String,
        unitId: String,
        unitName: String,
        deptId: String,
        khuVuc: String,
        toNghiepVu: String,
        password: String
    ) async -> Bool {
        isLoading = true
        let comp = self.companyId.isEmpty ? "SGCOOP" : self.companyId
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let dupEmailUser = self.allUsers.first(where: {
            $0.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == cleanEmail
        }) {
            let existName = dupEmailUser.fullName.isEmpty ? dupEmailUser.email : dupEmailUser.fullName
            let existUnit = dupEmailUser.donVi.isEmpty ? "" : " • \(dupEmailUser.donVi)"
            self.errorMessage = "⚠️ Email \"\(cleanEmail)\" đã tồn tại trong danh sách nhân sự (\(existName) — \(dupEmailUser.role)\(existUnit)). Vui lòng mở tài khoản có sẵn để chỉnh sửa thay vì tạo mới!"
            self.isLoading = false
            return false
        }
        let cleanRole = role.uppercased()
        let cleanPhone = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanMnv = mnv.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanDept = deptId.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanUnit = unitName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanName = fullName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanKv = khuVuc.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTo = toNghiepVu.trimmingCharacters(in: .whitespacesAndNewlines)
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

        let fields: [String: Any] = [
            "email": DatabaseHelper.valueToFirestore(cleanEmail),
            "fullName": DatabaseHelper.valueToFirestore(cleanName),
            "name": DatabaseHelper.valueToFirestore(cleanName),
            "maNhanVien": DatabaseHelper.valueToFirestore(cleanMnv),
            "employeeId": DatabaseHelper.valueToFirestore(cleanMnv),
            "phone": DatabaseHelper.valueToFirestore(cleanPhone),
            "phoneNumber": DatabaseHelper.valueToFirestore(cleanPhone),
            "sdt": DatabaseHelper.valueToFirestore(cleanPhone),
            "soDienThoai": DatabaseHelper.valueToFirestore(cleanPhone),
            "role": DatabaseHelper.valueToFirestore(cleanRole),
            "unitId": DatabaseHelper.valueToFirestore(unitId),
            "donVi": DatabaseHelper.valueToFirestore(cleanUnit),
            "departmentId": DatabaseHelper.valueToFirestore(cleanDept),
            "phongBan": DatabaseHelper.valueToFirestore(cleanDept),
            "maKhuVuc": DatabaseHelper.valueToFirestore(cleanKv),
            "khuVuc": DatabaseHelper.valueToFirestore(cleanKv),
            "toNghiepVu": DatabaseHelper.valueToFirestore(cleanTo),
            "status": DatabaseHelper.valueToFirestore("ACTIVE"),
            "companyId": DatabaseHelper.valueToFirestore(comp),
            "password": DatabaseHelper.valueToFirestore(password),
            "newPassword": DatabaseHelper.valueToFirestore(password),
            "mustChangePassword": DatabaseHelper.valueToFirestore(false),
            "createdAt": DatabaseHelper.valueToFirestore(nowMs),
            "updatedAt": DatabaseHelper.valueToFirestore(nowMs)
        ]

        let encodedEmail = cleanEmail.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? cleanEmail
        let urls = [
            "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/users?documentId=\(encodedEmail)",
            "\(ServerConfig.documentsBaseUrl)/users?documentId=\(encodedEmail)"
        ]
        for urlStr in urls {
            guard let url = URL(string: urlStr) else { continue }
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.addValue("application/json", forHTTPHeaderField: "Content-Type")
            if !idToken.isEmpty { request.addValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
            request.httpBody = try? JSONSerialization.data(withJSONObject: ["fields": fields])
            _ = await DatabaseHelper.executeSafeRequest(request)
        }

        let newUser = User(
            maNhanVien: cleanMnv,
            email: cleanEmail,
            role: cleanRole,
            fullName: cleanName,
            phone: cleanPhone,
            donVi: cleanUnit,
            companyId: comp,
            departmentId: cleanDept,
            status: "ACTIVE",
            createdAt: nowMs,
            mustChangePassword: false,
            maKhuVuc: cleanKv,
            toNghiepVu: cleanTo
        )
        allUsers.removeAll { $0.email.caseInsensitiveCompare(cleanEmail) == .orderedSame }
        allUsers.insert(newUser, at: 0)
        self.isLoading = false
        self.successMessage = "✅ Đã tạo tài khoản cho: \(cleanEmail)"
        return true
    }

    // MARK: - FETCH DEPARTMENTS
    public func fetchDepartments() {
        Task {
            let comp = self.companyId.isEmpty ? "SGCOOP" : self.companyId
            let urlString = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/departments?pageSize=100"
            guard let url = URL(string: urlString) else { return }

            var request = URLRequest(url: url)
            if !idToken.isEmpty { request.addValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }

            if let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(request), httpResponse.statusCode == 200,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let documents = json["documents"] as? [[String: Any]] {
                let parsed: [Department] = documents.compactMap { doc -> Department? in
                    guard let name = doc["name"] as? String,
                          let fields = doc["fields"] as? [String: Any] else { return nil }
                    let id = name.components(separatedBy: "/").last ?? ""
                    let rawName = DatabaseHelper.getString(fields["departmentName"] as? [String: Any])
                    let deptName = rawName.isEmpty ? (DatabaseHelper.getString(fields["deptName"] as? [String: Any]).isEmpty ? id : DatabaseHelper.getString(fields["deptName"] as? [String: Any])) : rawName
                    return Department(
                        departmentId: id,
                        companyId: comp,
                        departmentName: deptName,
                        departmentType: DatabaseHelper.getString(fields["departmentType"] as? [String: Any]),
                        isHelpDesk: DatabaseHelper.getBool(fields["isHelpDesk"] as? [String: Any]),
                        isIncidentHandler: DatabaseHelper.getBool(fields["isIncidentHandler"] as? [String: Any]),
                        isWarehouse: DatabaseHelper.getBool(fields["isWarehouse"] as? [String: Any]),
                        isApplicationSupport: DatabaseHelper.getBool(fields["isApplicationSupport"] as? [String: Any]),
                        managerEmail: DatabaseHelper.getString(fields["managerEmail"] as? [String: Any]),
                        managerName: DatabaseHelper.getString(fields["managerName"] as? [String: Any]),
                        hotline: DatabaseHelper.getString(fields["hotline"] as? [String: Any]),
                        location: DatabaseHelper.getString(fields["location"] as? [String: Any]),
                        assignedRegionId: DatabaseHelper.getString(fields["assignedRegionId"] as? [String: Any]),
                        slaResponseMinutes: DatabaseHelper.getInt(fields["slaResponseMinutes"] as? [String: Any]),
                        slaResolveMinutes: DatabaseHelper.getInt(fields["slaResolveMinutes"] as? [String: Any]),
                        isActive: DatabaseHelper.getBool(fields["isActive"] as? [String: Any], defaultValue: true),
                        parentDepartmentId: DatabaseHelper.getString(fields["parentDepartmentId"] as? [String: Any]),
                        colorHex: DatabaseHelper.getString(fields["colorHex"] as? [String: Any]),
                        khuVucPhuTrach: DatabaseHelper.getStringArray(fields["khuVucPhuTrach"] as? [String: Any])
                    )
                }
                if !parsed.isEmpty || self.departments.isEmpty {
                    self.departments = parsed
                }
            }

            // Nạp thống kê số NV và thiết bị theo phòng ban chuẩn 100% từ Server API /org/summary
            let base = ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if let sumUrl = URL(string: "\(base)/api/companies/\(comp.uppercased())/org/summary") {
                var sumReq = URLRequest(url: sumUrl)
                sumReq.addValue("application/json", forHTTPHeaderField: "Accept")
                if !self.idToken.isEmpty { sumReq.addValue("Bearer \(self.idToken)", forHTTPHeaderField: "Authorization") }
                if let (sData, sResp) = await DatabaseHelper.executeSafeRequest(sumReq),
                   sResp.statusCode == 200,
                   let sJson = try? JSONSerialization.jsonObject(with: sData) as? [String: Any],
                   (sJson["success"] as? Bool) == true,
                   let depts = sJson["departments"] as? [[String: Any]] {
                    var uMap: [String: Int] = [:]
                    var dMap: [String: Int] = [:]
                    for d in depts {
                        let dId = ((d["departmentId"] as? String) ?? (d["id"] as? String) ?? "")
                            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        let dName = ((d["departmentName"] as? String) ?? "")
                            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        let uc = (d["userCount"] as? NSNumber)?.intValue ?? 0
                        let dc = (d["deviceCount"] as? NSNumber)?.intValue ?? 0
                        if !dId.isEmpty {
                            uMap[dId] = uc
                            dMap[dId] = dc
                        }
                        if !dName.isEmpty && dName != dId {
                            uMap[dName] = uc
                            dMap[dName] = dc
                        }
                    }
                    self.userCountByDept = uMap
                    self.deviceCountByDept = dMap
                    return
                }
            }

            // Fallback offline/legacy nếu API summary chưa sẵn sàng
            let usersUrlString = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/users?pageSize=300"
            if let uUrl = URL(string: usersUrlString) {
                var uReq = URLRequest(url: uUrl)
                if !self.idToken.isEmpty { uReq.addValue("Bearer \(self.idToken)", forHTTPHeaderField: "Authorization") }
                if let (uData, uResp) = await DatabaseHelper.executeSafeRequest(uReq), uResp.statusCode == 200,
                   let uJson = try? JSONSerialization.jsonObject(with: uData) as? [String: Any],
                   let uDocs = uJson["documents"] as? [[String: Any]] {
                    var uMap: [String: Int] = [:]
                    for doc in uDocs {
                        if let fields = doc["fields"] as? [String: Any] {
                            let deptId = DatabaseHelper.getString(fields["departmentId"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                            let pb = DatabaseHelper.getString(fields["phongBan"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                            if !deptId.isEmpty { uMap[deptId, default: 0] += 1 }
                            if !pb.isEmpty && pb != deptId { uMap[pb, default: 0] += 1 }
                        }
                    }
                    self.userCountByDept = uMap
                }
            }

            let devUrlString = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/devices?pageSize=300"
            if let dUrl = URL(string: devUrlString) {
                var dReq = URLRequest(url: dUrl)
                if !self.idToken.isEmpty { dReq.addValue("Bearer \(self.idToken)", forHTTPHeaderField: "Authorization") }
                if let (dData, dResp) = await DatabaseHelper.executeSafeRequest(dReq), dResp.statusCode == 200,
                   let dJson = try? JSONSerialization.jsonObject(with: dData) as? [String: Any],
                   let dDocs = dJson["documents"] as? [[String: Any]] {
                    var dMap: [String: Int] = [:]
                    for doc in dDocs {
                        if let fields = doc["fields"] as? [String: Any] {
                            let pb = DatabaseHelper.getString(fields["phongBan"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                            let dId = DatabaseHelper.getString(fields["departmentId"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                            if !pb.isEmpty { dMap[pb, default: 0] += 1 }
                            if !dId.isEmpty && dId != pb { dMap[dId, default: 0] += 1 }
                        }
                    }
                    self.deviceCountByDept = dMap
                }
            }
        }
    }

    // MARK: - FETCH UNITS & REGIONS
    public func fetchUnitsAndRegions() {
        isLoading = true
        Task {
            let comp = self.companyId.isEmpty ? "SGCOOP" : self.companyId
            let unitUrlString = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/units?pageSize=200"
            if let unitUrl = URL(string: unitUrlString) {
                var request = URLRequest(url: unitUrl)
                if !idToken.isEmpty { request.addValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }

                if let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(request), httpResponse.statusCode == 200,
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let documents = json["documents"] as? [[String: Any]] {
                    let parsed: [DonVi] = documents.compactMap { doc -> DonVi? in
                        guard let name = doc["name"] as? String,
                              let fields = doc["fields"] as? [String: Any] else { return nil }
                        let id = doc["id"] as? String ?? name.components(separatedBy: "/").last ?? ""
                        let unitName = DatabaseHelper.getString(fields["unitName"] as? [String: Any]).isEmpty ?
                            (DatabaseHelper.getString(fields["name"] as? [String: Any]).isEmpty ? id : DatabaseHelper.getString(fields["name"] as? [String: Any])) :
                            DatabaseHelper.getString(fields["unitName"] as? [String: Any])
                        let maKhuVuc = DatabaseHelper.getString(fields["maKhuVuc"] as? [String: Any])
                        return DonVi(
                            id: id,
                            tenDonVi: unitName,
                            maKhuVuc: maKhuVuc,
                            companyId: comp
                        )
                    }.sorted { $0.tenDonVi.localizedCaseInsensitiveCompare($1.tenDonVi) == .orderedAscending }
                    if !parsed.isEmpty || self.units.isEmpty {
                        self.units = parsed
                    }
                }
            }
            
            // Regions
            let regUrlString = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/khu_vuc?pageSize=200"
            if let regUrl = URL(string: regUrlString) {
                var regRequest = URLRequest(url: regUrl)
                if !idToken.isEmpty { regRequest.addValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }

                if let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(regRequest), httpResponse.statusCode == 200,
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let documents = json["documents"] as? [[String: Any]] {
                    let parsed: [KhuVuc] = documents.compactMap { doc -> KhuVuc? in
                        guard let name = doc["name"] as? String,
                              let fields = doc["fields"] as? [String: Any] else { return nil }
                        let docId = name.components(separatedBy: "/").last ?? ""
                        let ma = DatabaseHelper.getString(fields["maKhuVuc"] as? [String: Any]).isEmpty ? docId : DatabaseHelper.getString(fields["maKhuVuc"] as? [String: Any])
                        let ten = DatabaseHelper.getString(fields["tenKhuVuc"] as? [String: Any]).isEmpty ?
                            (DatabaseHelper.getString(fields["name"] as? [String: Any]).isEmpty ? ma : DatabaseHelper.getString(fields["name"] as? [String: Any])) :
                            DatabaseHelper.getString(fields["tenKhuVuc"] as? [String: Any])
                        return KhuVuc(
                            id: docId,
                            maKhuVuc: ma,
                            tenKhuVuc: ten,
                            moTa: DatabaseHelper.getString(fields["moTa"] as? [String: Any]),
                            nguoiPhuTrach: DatabaseHelper.getString(fields["nguoiPhuTrach"] as? [String: Any]),
                            sdtLienHe: DatabaseHelper.getString(fields["sdtLienHe"] as? [String: Any]),
                            companyId: comp,
                            createdAt: DatabaseHelper.getInt64(fields["createdAt"] as? [String: Any])
                        )
                    }.sorted { $0.tenKhuVuc.localizedCaseInsensitiveCompare($1.tenKhuVuc) == .orderedAscending }
                    if !parsed.isEmpty || self.regions.isEmpty {
                        self.regions = parsed
                    }
                }
            }

            // Suggested Stores
            let storeUrlString = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/suggested_stores?pageSize=300"
            if let storeUrl = URL(string: storeUrlString) {
                var storeRequest = URLRequest(url: storeUrl)
                if !idToken.isEmpty { storeRequest.addValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }

                if let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(storeRequest), httpResponse.statusCode == 200,
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let documents = json["documents"] as? [[String: Any]] {
                    let parsed: [SgcoopStore] = documents.compactMap { doc -> SgcoopStore? in
                        guard let name = doc["name"] as? String,
                              let fields = doc["fields"] as? [String: Any] else { return nil }
                        let docId = doc["id"] as? String ?? name.components(separatedBy: "/").last ?? ""
                        let code = DatabaseHelper.getString(fields["code"] as? [String: Any]).isEmpty ? docId : DatabaseHelper.getString(fields["code"] as? [String: Any])
                        let shortName = DatabaseHelper.getString(fields["shortName"] as? [String: Any])
                        let fullName = DatabaseHelper.getString(fields["fullName"] as? [String: Any]).isEmpty ?
                            DatabaseHelper.getString(fields["name"] as? [String: Any]) :
                            DatabaseHelper.getString(fields["fullName"] as? [String: Any])
                        if code.isEmpty { return nil }
                        return SgcoopStore(code: code, shortName: shortName, fullName: fullName.isEmpty ? code : fullName)
                    }
                    if !parsed.isEmpty {
                        self.suggestedStores = parsed
                    }
                }
            }

            self.isLoading = false
        }
    }

    // MARK: - CRUD SPECIALIST TEAMS (5 TỔ MẶC ĐỊNH ĐỒNG BỘ 1:1 VỚI ANDROID)
    @Published public var specialistTeams: [SpecialistTeam] = []

    public static let defaultSpecialistTeams: [(id: String, name: String, apps: [String], desc: String)] = [
        ("TO_HA_TANG_BAO_MAT", "HẠ TẦNG MẠNG & BẢO MẬT", ["Mạng LAN/WAN", "VPN", "Firewall", "Máy chủ"], "Hỗ trợ hạ tầng kết nối mạng, bảo mật, thiết bị phần cứng"),
        ("TO_KY_THUAT_UNG_DUNG", "KỸ THUẬT ỨNG DỤNG", ["ERP", "POS", "Phần mềm bán hàng", "Quản lý tài sản"], "Xử lý lỗi phần mềm bán hàng, POS, máy quét, máy in hoá đơn"),
        ("TO_PHAN_TICH_NGHIEP_VU", "PHÂN TÍCH NGHIỆP VỤ", ["Quy trình bán hàng", "Kho vận", "Giá bán", "Khuyến mãi"], "Tư vấn và phân tích nghiệp vụ, quy trình vận hành siêu thị"),
        ("TO_NEN_TANG_DU_LIEU", "NỀN TẢNG DỮ LIỆU", ["Database", "Báo cáo BI", "Đồng bộ giá"], "Quản trị cơ sở dữ liệu, đồng bộ danh mục hàng hóa, doanh thu"),
        ("TO_RND_CONG_NGHE", "NGHIÊN CỨU VÀ PHÁT TRIỂN CÔNG NGHỆ", ["App di động", "AI Scanner", "IoT"], "Nghiên cứu các giải pháp công nghệ mới và tự động hóa")
    ]

    public func fetchSpecialistTeams() async {
        let comp = self.companyId.isEmpty ? "SGCOOP" : self.companyId
        let urlString = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/specialist_teams?pageSize=100"
        guard let url = URL(string: urlString) else { return }

        var request = URLRequest(url: url)
        if !idToken.isEmpty { request.addValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }

        if let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(request), httpResponse.statusCode == 200,
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let documents = json["documents"] as? [[String: Any]] {
            let teams = documents.compactMap { doc -> SpecialistTeam? in
                guard let name = doc["name"] as? String,
                      let fields = doc["fields"] as? [String: Any] else { return nil }
                let id = name.components(separatedBy: "/").last ?? ""
                return SpecialistTeam(
                    id: id,
                    teamId: DatabaseHelper.getString(fields["teamId"] as? [String: Any]).isEmpty ? id : DatabaseHelper.getString(fields["teamId"] as? [String: Any]),
                    teamName: DatabaseHelper.getString(fields["teamName"] as? [String: Any]).isEmpty ? id : DatabaseHelper.getString(fields["teamName"] as? [String: Any]),
                    applications: DatabaseHelper.getStringArray(fields["applications"] as? [String: Any]),
                    description: DatabaseHelper.getString(fields["description"] as? [String: Any]),
                    moTa: DatabaseHelper.getString(fields["moTa"] as? [String: Any]),
                    truongTo: DatabaseHelper.getString(fields["truongTo"] as? [String: Any]),
                    sdtLienHe: DatabaseHelper.getString(fields["sdtLienHe"] as? [String: Any]),
                    companyId: comp,
                    updatedAt: DatabaseHelper.getInt64(fields["updatedAt"] as? [String: Any])
                )
            }

            // Không tự động sinh 5 Tổ nghiệp vụ mặc định — để Admin toàn quyền thêm/xóa tùy ý
            self.specialistTeams = teams.sorted { $0.teamName.localizedCaseInsensitiveCompare($1.teamName) == .orderedAscending }
        } else {
            self.specialistTeams = []
        }
    }

    public func saveSpecialistTeam(team: SpecialistTeam) async {
        let comp = self.companyId.isEmpty ? "SGCOOP" : self.companyId
        let resolvedId = team.teamId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !resolvedId.isEmpty else { return }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let urlString = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/specialist_teams?documentId=\(resolvedId)"
        guard let url = URL(string: urlString) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        if !idToken.isEmpty { request.addValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }

        let body: [String: Any] = [
            "fields": [
                "id": ["stringValue": resolvedId],
                "teamId": ["stringValue": resolvedId],
                "teamName": ["stringValue": team.teamName],
                "description": ["stringValue": team.description],
                "moTa": ["stringValue": team.description],
                "truongTo": ["stringValue": team.truongTo],
                "sdtLienHe": ["stringValue": team.sdtLienHe],
                "applications": ["arrayValue": ["values": team.applications.map { ["stringValue": $0] }]],
                "companyId": ["stringValue": comp],
                "updatedAt": ["integerValue": String(nowMs)]
            ]
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        _ = await DatabaseHelper.executeSafeRequest(request)
        await fetchSpecialistTeams()
    }

    public func deleteSpecialistTeam(teamId: String) async {
        let comp = self.companyId.isEmpty ? "SGCOOP" : self.companyId
        let urlString = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/specialist_teams/\(teamId)"
        guard let url = URL(string: urlString) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        if !idToken.isEmpty { request.addValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }

        _ = await DatabaseHelper.executeSafeRequest(request)
        await fetchSpecialistTeams()
    }

    // MARK: - DEPARTMENTS CRUD
    public func addDepartment(name: String) async {
        let comp = self.companyId.isEmpty ? "SGCOOP" : self.companyId
        let deptId = "DEPT_" + name.uppercased().replacingOccurrences(of: " ", with: "_").prefix(10)
        let urlString = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/departments?documentId=\(deptId)"
        guard let url = URL(string: urlString) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        if !idToken.isEmpty { request.addValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }

        let body: [String: Any] = [
            "fields": [
                "departmentName": ["stringValue": name],
                "departmentType": ["stringValue": "GENERAL"],
                "isActive": ["booleanValue": true],
                "companyId": ["stringValue": comp]
            ]
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        if let (_, httpResponse) = await DatabaseHelper.executeSafeRequest(request), httpResponse.statusCode == 200 {
            fetchDepartments()
        }
    }

    public func saveDepartment(_ dept: Department, isEdit: Bool) async -> Bool {
        let comp = self.companyId.isEmpty ? "SGCOOP" : self.companyId.uppercased()
        let cleanId = dept.departmentId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleanId.isEmpty else { return false }

        let apiPayload: [String: Any] = [
            "id": cleanId,
            "departmentId": cleanId,
            "departmentName": dept.departmentName,
            "name": dept.departmentName,
            "departmentType": dept.departmentType,
            "isHelpDesk": dept.isHelpDesk,
            "isIncidentHandler": dept.isIncidentHandler,
            "isWarehouse": dept.isWarehouse,
            "isApplicationSupport": dept.isApplicationSupport,
            "managerEmail": dept.managerEmail,
            "managerName": dept.managerName,
            "hotline": dept.hotline,
            "location": dept.location,
            "slaResponseMinutes": dept.slaResponseMinutes,
            "slaResolveMinutes": dept.slaResolveMinutes,
            "isActive": dept.isActive,
            "colorHex": dept.colorHex
        ]
        if await callOrgRestApi(method: "POST", path: "/api/companies/\(comp)/org/departments", payload: apiPayload) {
            fetchDepartments()
            return true
        }

        let urlString: String
        let method: String
        if isEdit {
            urlString = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/departments/\(cleanId)"
            method = "PATCH"
        } else {
            urlString = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/departments?documentId=\(cleanId)"
            method = "POST"
        }
        guard let url = URL(string: urlString) else { return false }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        if !idToken.isEmpty { request.addValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }

        let fields: [String: Any] = [
            "departmentId": ["stringValue": cleanId],
            "deptId": ["stringValue": cleanId],
            "departmentName": ["stringValue": dept.departmentName],
            "deptName": ["stringValue": dept.departmentName],
            "departmentType": ["stringValue": dept.departmentType],
            "isHelpDesk": ["booleanValue": dept.isHelpDesk],
            "isIncidentHandler": ["booleanValue": dept.isIncidentHandler],
            "isWarehouse": ["booleanValue": dept.isWarehouse],
            "isApplicationSupport": ["booleanValue": dept.isApplicationSupport],
            "managerEmail": ["stringValue": dept.managerEmail],
            "managerName": ["stringValue": dept.managerName],
            "hotline": ["stringValue": dept.hotline],
            "location": ["stringValue": dept.location],
            "slaResponseMinutes": ["integerValue": String(dept.slaResponseMinutes)],
            "slaResolveMinutes": ["integerValue": String(dept.slaResolveMinutes)],
            "isActive": ["booleanValue": dept.isActive],
            "colorHex": ["stringValue": dept.colorHex],
            "companyId": ["stringValue": comp]
        ]
        let body: [String: Any] = ["fields": fields]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        if let (_, httpResponse) = await DatabaseHelper.executeSafeRequest(request), (httpResponse.statusCode == 200 || httpResponse.statusCode == 204) {
            fetchDepartments()
            return true
        }
        return false
    }

    public func toggleDepartmentActive(_ dept: Department) async {
        let comp = self.companyId.isEmpty ? "SGCOOP" : self.companyId
        let newStatus = !dept.isActive
        let urlString = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/departments/\(dept.departmentId)?updateMask.fieldPaths=isActive"
        guard let url = URL(string: urlString) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        if !idToken.isEmpty { request.addValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }

        let body: [String: Any] = [
            "fields": [
                "isActive": ["booleanValue": newStatus]
            ]
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        if let (_, httpResponse) = await DatabaseHelper.executeSafeRequest(request), (httpResponse.statusCode == 200 || httpResponse.statusCode == 204) {
            if let idx = departments.firstIndex(where: { $0.departmentId == dept.departmentId }) {
                departments[idx].isActive = newStatus
            }
        }
    }

    public func deleteDepartment(deptId: String) async {
        let comp = self.companyId.isEmpty ? "SGCOOP" : self.companyId.uppercased()
        let encodedId = deptId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? deptId
        if await callOrgRestApi(method: "DELETE", path: "/api/companies/\(comp)/org/departments/\(encodedId)") {
            fetchDepartments()
            return
        }
        let urlString = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/departments/\(deptId)"
        guard let url = URL(string: urlString) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        if !idToken.isEmpty { request.addValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }

        if let (_, httpResponse) = await DatabaseHelper.executeSafeRequest(request), httpResponse.statusCode == 200 {
            fetchDepartments()
        }
    }

    // MARK: - UNITS CRUD (1:1 VỚI ANDROID UNIT MANAGERSCREEN)
    public func addUnit(name: String, unitId: String = "", region: String = "") async {
        let comp = self.companyId.isEmpty ? "SGCOOP" : self.companyId.uppercased()
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedId = unitId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?
            "UNIT_" + cleanName.uppercased().replacingOccurrences(of: " ", with: "_").prefix(15) :
            unitId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()

        let apiPayload: [String: Any] = [
            "id": resolvedId,
            "name": cleanName,
            "tenDonVi": cleanName,
            "maKhuVuc": region.trimmingCharacters(in: .whitespacesAndNewlines)
        ]
        if await callOrgRestApi(method: "POST", path: "/api/companies/\(comp)/org/units", payload: apiPayload) {
            fetchUnitsAndRegions()
            return
        }

        let urlString = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/units?documentId=\(resolvedId)"
        guard let url = URL(string: urlString) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        if !idToken.isEmpty { request.addValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }

        let body: [String: Any] = [
            "fields": [
                "unitId": ["stringValue": resolvedId],
                "id": ["stringValue": resolvedId],
                "unitName": ["stringValue": cleanName],
                "name": ["stringValue": cleanName],
                "maKhuVuc": ["stringValue": region.trimmingCharacters(in: .whitespacesAndNewlines)],
                "companyId": ["stringValue": comp],
                "createdAt": ["integerValue": String(Int64(Date().timeIntervalSince1970 * 1000))]
            ]
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        _ = await DatabaseHelper.executeSafeRequest(request)
        fetchUnitsAndRegions()
    }

    public func updateUnit(unitId: String, newUnitId: String? = nil, name: String, region: String) async {
        let comp = self.companyId.isEmpty ? "SGCOOP" : self.companyId.uppercased()
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetId = (newUnitId ?? unitId).trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let cleanRegion = region.trimmingCharacters(in: .whitespacesAndNewlines)

        var apiPayload: [String: Any] = [
            "id": targetId.isEmpty ? unitId.uppercased() : targetId,
            "name": cleanName,
            "tenDonVi": cleanName,
            "maKhuVuc": cleanRegion
        ]
        if !targetId.isEmpty && targetId != unitId.uppercased() {
            apiPayload["oldId"] = unitId
        }
        if await callOrgRestApi(method: "POST", path: "/api/companies/\(comp)/org/units", payload: apiPayload) {
            fetchUnitsAndRegions()
            return
        }

        if !targetId.isEmpty && targetId != unitId.uppercased() {
            // Tao document moi voi ma moi va xoa document cu
            await addUnit(name: cleanName, unitId: targetId, region: cleanRegion)
            await deleteUnit(unitId: unitId)
        } else {
            let urlString = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/units/\(unitId)?updateMask.fieldPaths=unitName&updateMask.fieldPaths=name&updateMask.fieldPaths=maKhuVuc&updateMask.fieldPaths=updatedAt"
            guard let url = URL(string: urlString) else { return }

            var request = URLRequest(url: url)
            request.httpMethod = "PATCH"
            request.addValue("application/json", forHTTPHeaderField: "Content-Type")
            if !idToken.isEmpty { request.addValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }

            let body: [String: Any] = [
                "fields": [
                    "unitName": ["stringValue": cleanName],
                    "name": ["stringValue": cleanName],
                    "maKhuVuc": ["stringValue": cleanRegion],
                    "updatedAt": ["integerValue": String(Int64(Date().timeIntervalSince1970 * 1000))]
                ]
            ]
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            _ = await DatabaseHelper.executeSafeRequest(request)
        }
        fetchUnitsAndRegions()
    }

    public func deleteUnit(unitId: String) async {
        let comp = self.companyId.isEmpty ? "SGCOOP" : self.companyId.uppercased()
        let encodedId = unitId.trimmingCharacters(in: .whitespacesAndNewlines)
            .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? unitId
        if await callOrgRestApi(method: "DELETE", path: "/api/companies/\(comp)/org/units/\(encodedId)") {
            fetchUnitsAndRegions()
            return
        }
        let urlString = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/units/\(unitId)"
        guard let url = URL(string: urlString) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        if !idToken.isEmpty { request.addValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }

        _ = await DatabaseHelper.executeSafeRequest(request)
        fetchUnitsAndRegions()
    }

    // MARK: - REGIONS CRUD (1:1 VỚI ANDROID REGION MANAGERSCREEN)
    public func addRegion(region: KhuVuc) async {
        let comp = self.companyId.isEmpty ? "SGCOOP" : self.companyId.uppercased()
        let maKv = region.maKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let apiPayload: [String: Any] = [
            "id": maKv,
            "maKhuVuc": maKv,
            "tenKhuVuc": region.tenKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines),
            "moTa": region.moTa.trimmingCharacters(in: .whitespacesAndNewlines),
            "nguoiPhuTrach": region.nguoiPhuTrach.trimmingCharacters(in: .whitespacesAndNewlines),
            "nguoiPhuTrachEmail": region.nguoiPhuTrachEmail.trimmingCharacters(in: .whitespacesAndNewlines),
            "sdtLienHe": region.sdtLienHe.trimmingCharacters(in: .whitespacesAndNewlines)
        ]
        if await callOrgRestApi(method: "POST", path: "/api/companies/\(comp)/org/khu-vuc", payload: apiPayload) {
            fetchUnitsAndRegions()
            return
        }
        let urlString = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/khu_vuc?documentId=\(maKv)"
        guard let url = URL(string: urlString) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        if !idToken.isEmpty { request.addValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }

        let body: [String: Any] = [
            "fields": [
                "id": ["stringValue": maKv],
                "maKhuVuc": ["stringValue": maKv],
                "code": ["stringValue": maKv],
                "tenKhuVuc": ["stringValue": region.tenKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines)],
                "name": ["stringValue": region.tenKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines)],
                "moTa": ["stringValue": region.moTa.trimmingCharacters(in: .whitespacesAndNewlines)],
                "nguoiPhuTrach": ["stringValue": region.nguoiPhuTrach.trimmingCharacters(in: .whitespacesAndNewlines)],
                "sdtLienHe": ["stringValue": region.sdtLienHe.trimmingCharacters(in: .whitespacesAndNewlines)],
                "companyId": ["stringValue": comp],
                "createdAt": ["integerValue": String(Int64(Date().timeIntervalSince1970 * 1000))]
            ]
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        _ = await DatabaseHelper.executeSafeRequest(request)
        fetchUnitsAndRegions()
    }

    public func updateRegion(region: KhuVuc) async {
        let comp = self.companyId.isEmpty ? "SGCOOP" : self.companyId.uppercased()
        let maKv = region.maKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let apiPayload: [String: Any] = [
            "id": maKv,
            "maKhuVuc": maKv,
            "tenKhuVuc": region.tenKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines),
            "moTa": region.moTa.trimmingCharacters(in: .whitespacesAndNewlines),
            "nguoiPhuTrach": region.nguoiPhuTrach.trimmingCharacters(in: .whitespacesAndNewlines),
            "nguoiPhuTrachEmail": region.nguoiPhuTrachEmail.trimmingCharacters(in: .whitespacesAndNewlines),
            "sdtLienHe": region.sdtLienHe.trimmingCharacters(in: .whitespacesAndNewlines)
        ]
        if await callOrgRestApi(method: "POST", path: "/api/companies/\(comp)/org/khu-vuc", payload: apiPayload) {
            fetchUnitsAndRegions()
            return
        }
        let urlString = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/khu_vuc/\(maKv)?updateMask.fieldPaths=tenKhuVuc&updateMask.fieldPaths=name&updateMask.fieldPaths=moTa&updateMask.fieldPaths=nguoiPhuTrach&updateMask.fieldPaths=sdtLienHe&updateMask.fieldPaths=updatedAt"
        guard let url = URL(string: urlString) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        if !idToken.isEmpty { request.addValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }

        let body: [String: Any] = [
            "fields": [
                "tenKhuVuc": ["stringValue": region.tenKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines)],
                "name": ["stringValue": region.tenKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines)],
                "moTa": ["stringValue": region.moTa.trimmingCharacters(in: .whitespacesAndNewlines)],
                "nguoiPhuTrach": ["stringValue": region.nguoiPhuTrach.trimmingCharacters(in: .whitespacesAndNewlines)],
                "sdtLienHe": ["stringValue": region.sdtLienHe.trimmingCharacters(in: .whitespacesAndNewlines)],
                "updatedAt": ["integerValue": String(Int64(Date().timeIntervalSince1970 * 1000))]
            ]
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        _ = await DatabaseHelper.executeSafeRequest(request)
        fetchUnitsAndRegions()
    }

    public func deleteRegion(maKhuVuc: String) async {
        let comp = self.companyId.isEmpty ? "SGCOOP" : self.companyId.uppercased()
        let encodedId = maKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? maKhuVuc
        if await callOrgRestApi(method: "DELETE", path: "/api/companies/\(comp)/org/khu-vuc/\(encodedId)") {
            return
        }
        let urlString = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/khu_vuc/\(maKhuVuc)"
        guard let url = URL(string: urlString) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        if !idToken.isEmpty { request.addValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }

        _ = await DatabaseHelper.executeSafeRequest(request)
    }

    // MARK: - SYSTEM SETTINGS
    public func fetchSystemConfig() async {
        isLoadingConfig = true
        let comp = self.companyId.isEmpty ? "SGCOOP" : self.companyId
        let urlString = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/system_config/general"
        guard let url = URL(string: urlString) else {
            self.isLoadingConfig = false
            return
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        if !idToken.isEmpty { request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
        
        if let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(request), httpResponse.statusCode == 200,
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let fields = json["fields"] as? [String: Any] {
            self.systemConfig = SystemConfig(
                companyName: DatabaseHelper.getString(fields["companyName"] as? [String: Any]),
                gpsRadiusMeters: DatabaseHelper.getInt(fields["gpsRadiusMeters"] as? [String: Any]),
                slaUrgentHours: DatabaseHelper.getInt(fields["slaUrgentHours"] as? [String: Any]),
                slaHighHours: DatabaseHelper.getInt(fields["slaHighHours"] as? [String: Any]),
                slaNormalHours: DatabaseHelper.getInt(fields["slaNormalHours"] as? [String: Any]),
                allowRemoteCheckin: DatabaseHelper.getBool(fields["allowRemoteCheckin"] as? [String: Any])
            )
        } else {
            // Default if not found
            self.systemConfig = SystemConfig(companyName: "Công ty mặc định", gpsRadiusMeters: 150, slaUrgentHours: 2, slaHighHours: 4, slaNormalHours: 8, allowRemoteCheckin: false)
        }
        self.isLoadingConfig = false
    }

    public func fetchSystemToggleConfig() async {
        let comp = self.companyId.isEmpty ? "SGCOOP" : self.companyId
        let urlString = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/system_config/system_toggle_config"
        guard let url = URL(string: urlString) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        if !idToken.isEmpty { request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }

        if let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(request), httpResponse.statusCode == 200,
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let fields = json["fields"] as? [String: Any] {
            self.allowHelpdeskUserManagement = DatabaseHelper.getBool(fields["allowHelpdeskUserManagement"] as? [String: Any])
        } else {
            self.allowHelpdeskUserManagement = false
        }
    }

    public func saveSystemConfig(companyName: String, gpsRadius: Int, slaUrgentHours: Int, slaNormalHours: Int) async {
        isLoadingConfig = true
        let comp = self.companyId.isEmpty ? "SGCOOP" : self.companyId
        let urlString = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/system_config/general?updateMask.fieldPaths=companyName&updateMask.fieldPaths=gpsRadiusMeters&updateMask.fieldPaths=slaUrgentHours&updateMask.fieldPaths=slaNormalHours"
        guard let url = URL(string: urlString) else { return }
        
        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !idToken.isEmpty { request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
        
        let body: [String: Any] = [
            "fields": [
                "companyName": ["stringValue": companyName],
                "gpsRadiusMeters": ["integerValue": String(gpsRadius)],
                "slaUrgentHours": ["integerValue": String(slaUrgentHours)],
                "slaNormalHours": ["integerValue": String(slaNormalHours)]
            ]
        ]
        
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        _ = await DatabaseHelper.executeSafeRequest(request)
        if self.systemConfig != nil {
            self.systemConfig?.companyName = companyName
            self.systemConfig?.gpsRadiusMeters = gpsRadius
            self.systemConfig?.slaUrgentHours = slaUrgentHours
            self.systemConfig?.slaNormalHours = slaNormalHours
        }
        self.successMessage = "Lưu cấu hình thành công"
        self.isLoadingConfig = false
    }

    // MARK: - SYSTEM NOTIFICATIONS
    public func fetchNotifications() async {
        isLoadingNotifications = true
        let comp = self.companyId.isEmpty ? "SGCOOP" : self.companyId
        let urlString = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/notifications?pageSize=10" // simplify, should ideally orderBy
        guard let url = URL(string: urlString) else {
            self.isLoadingNotifications = false
            return
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        if !idToken.isEmpty { request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
        
        if let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(request), httpResponse.statusCode == 200,
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let documents = json["documents"] as? [[String: Any]] {
            self.notifications = documents.compactMap { doc in
                guard let name = doc["name"] as? String,
                      let fields = doc["fields"] as? [String: Any] else { return nil }
                let id = name.components(separatedBy: "/").last ?? ""
                let title = DatabaseHelper.getString(fields["title"] as? [String: Any])
                let msg = DatabaseHelper.getString(fields["message"] as? [String: Any])
                let body = msg.isEmpty ? DatabaseHelper.getString(fields["body"] as? [String: Any]) : msg
                let targetRole = DatabaseHelper.getString(fields["targetGroup"] as? [String: Any]).isEmpty
                    ? DatabaseHelper.getString(fields["targetRole"] as? [String: Any])
                    : DatabaseHelper.getString(fields["targetGroup"] as? [String: Any])
                let rawTs = DatabaseHelper.getInt64(fields["timestamp"] as? [String: Any])
                let createdAt = rawTs > 0 ? rawTs : DatabaseHelper.getInt64(fields["createdAt"] as? [String: Any])
                let sender = DatabaseHelper.getString(fields["senderEmail"] as? [String: Any]).isEmpty
                    ? DatabaseHelper.getString(fields["createdByEmail"] as? [String: Any])
                    : DatabaseHelper.getString(fields["senderEmail"] as? [String: Any])
                return AppNotification(id: id, title: title, body: body, targetRole: targetRole.isEmpty ? "ALL" : targetRole, createdAt: Date(timeIntervalSince1970: TimeInterval(createdAt) / 1000.0), createdByEmail: sender)
            }
            // Sort by date descending
            self.notifications.sort { $0.createdAt > $1.createdAt }
        }
        self.isLoadingNotifications = false
    }

    public func sendNotification(title: String, body: String, targetRole: String?, type: String = "INFO") async {
        isLoadingNotifications = true
        let comp = self.companyId.isEmpty ? "SGCOOP" : self.companyId
        let urlString = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/notifications"
        guard let url = URL(string: urlString) else { return }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !idToken.isEmpty { request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
        
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let effectiveTarget = targetRole ?? "ALL"
        let docBody: [String: Any] = [
            "fields": [
                "title": ["stringValue": title],
                "message": ["stringValue": body],
                "body": ["stringValue": body],
                "senderEmail": ["stringValue": self.currentUser.email],
                "createdByEmail": ["stringValue": self.currentUser.email],
                "senderName": ["stringValue": self.currentUser.fullName.isEmpty ? self.currentUser.email : self.currentUser.fullName],
                "senderRole": ["stringValue": self.currentUser.role],
                "companyId": ["stringValue": comp],
                "targetGroup": ["stringValue": effectiveTarget],
                "targetRole": ["stringValue": effectiveTarget],
                "timestamp": ["integerValue": String(now)],
                "createdAt": ["integerValue": String(now)],
                "type": ["stringValue": type],
                "readBy": ["arrayValue": ["values": []]]
            ]
        ]
        
        request.httpBody = try? JSONSerialization.data(withJSONObject: docBody)
        
        if let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(request), httpResponse.statusCode == 200,
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let name = json["name"] as? String {
            let id = name.components(separatedBy: "/").last ?? ""
            let newNotif = AppNotification(id: id, title: title, body: body, targetRole: effectiveTarget, createdAt: Date(), createdByEmail: self.currentUser.email)
            self.notifications.insert(newNotif, at: 0)
            self.successMessage = "Đã gửi thông báo"
        }
        self.isLoadingNotifications = false
    }

    public func deleteNotification(notifId: String) async {
        let comp = self.companyId.isEmpty ? "SGCOOP" : self.companyId
        let urlString = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/notifications/\(notifId)"
        guard let url = URL(string: urlString) else { return }
        
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        if !idToken.isEmpty { request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
        
        _ = await DatabaseHelper.executeSafeRequest(request)
        self.notifications.removeAll { $0.id == notifId }
        self.successMessage = "Đã xóa thông báo"
    }
}

public struct SystemConfig {
    public var companyName: String
    public var gpsRadiusMeters: Int
    public var slaUrgentHours: Int
    public var slaHighHours: Int
    public var slaNormalHours: Int
    public var allowRemoteCheckin: Bool

    public init(companyName: String, gpsRadiusMeters: Int, slaUrgentHours: Int, slaHighHours: Int, slaNormalHours: Int, allowRemoteCheckin: Bool) {
        self.companyName = companyName
        self.gpsRadiusMeters = gpsRadiusMeters
        self.slaUrgentHours = slaUrgentHours
        self.slaHighHours = slaHighHours
        self.slaNormalHours = slaNormalHours
        self.allowRemoteCheckin = allowRemoteCheckin
    }
}

public struct AppNotification: Identifiable {
    public var id: String
    public var title: String
    public var body: String
    public var targetRole: String
    public var createdAt: Date
    public var createdByEmail: String

    public init(id: String, title: String, body: String, targetRole: String, createdAt: Date, createdByEmail: String) {
        self.id = id
        self.title = title
        self.body = body
        self.targetRole = targetRole
        self.createdAt = createdAt
        self.createdByEmail = createdByEmail
    }
}

