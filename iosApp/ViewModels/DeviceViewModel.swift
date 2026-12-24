import SwiftUI

// MARK: - DEVICE GROUP MODE (ĐỒNG BỘ 1:1 VỚI DEVICEGROUPMODE TRÊN ANDROID)
public enum DeviceGroupMode: String, CaseIterable, Identifiable {
    case deptThenUnit = "Phòng ban ➔ Đơn vị"
    case unitThenDept = "Đơn vị ➔ Phòng ban"
    case flat = "Danh sách phẳng"

    public var id: String { rawValue }
}

public enum DeviceSortOption: String, CaseIterable, Identifiable {
    case newest = "Mới nhất"
    case oldest = "Cũ nhất"
    case aToZ = "A-Z"

    public var id: String { rawValue }
}

// MARK: - DEVICE VIEW MODEL (ĐỒNG BỘ 1:1 VỚI DEVICEVIEWMODEL.KT)
@MainActor
public class DeviceViewModel: ObservableObject {
    public var user: User
    public var companyId: String
    public var idToken: String

    @Published public var rawDevices: [ThietBi] = []
    @Published public var deviceTypes: [DeviceType] = []
    @Published public var departments: [String] = []
    @Published public var units: [String] = []
    @Published public var unitToDeptMap: [String: String] = [:]
    @Published public var managedDeviceDeptTokens: Set<String> = []
    @Published public var selfDeptAliases: Set<String> = []

    public var isDeptDeviceManager: Bool {
        !user.isAdmin && !user.isSuperAdmin && !managedDeviceDeptTokens.isEmpty
    }

    // Filters & Search
    @Published public var searchQuery: String = ""
    @Published public var selectedStatusFilter: String = "ALL"
    @Published public var selectedUnitFilter: String = ""
    @Published public var selectedDeptFilter: String = ""
    @Published public var filterType: String = "ALL"
    @Published public var sortOption: DeviceSortOption = .newest

    @Published public var groupMode: DeviceGroupMode = .deptThenUnit
    @Published public var isLoading: Bool = false
    @Published public var errorMessage: String? = nil
    @Published public var successMessage: String? = nil

    // Batch mode
    @Published public var isBatchModeEnabled: Bool = false
    @Published public var selectedBatchDeviceIds: Set<String> = []

    // Accordion expanded states
    @Published public var expandedLevel1: Set<String> = []
    @Published public var expandedLevel2: Set<String> = []

    // Pagination
    @Published public var pageSize: Int = 20
    @Published public var currentPage: Int = 1
    @Published public var isFetchingMore: Bool = false
    public var nextPageToken: String? = nil
    public var hasMore: Bool = true

    public init(user: User, companyId: String, idToken: String) {
        self.user = user
        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines)
        let userComp = user.companyId.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanComp.isEmpty && cleanComp.uppercased() != "DEFAULT" {
            self.companyId = cleanComp
        } else if !userComp.isEmpty && userComp.uppercased() != "DEFAULT" {
            self.companyId = userComp
        } else {
            self.companyId = "SGCOOP"
        }
        self.idToken = idToken
        self.setDefaultDeviceTypes()
    }

    public func clearSuccessMessage() {
        self.successMessage = nil
    }

    public func clearErrorMessage() {
        self.errorMessage = nil
    }

    // Cache filteredDevices tránh lọc & sắp xếp 4 lần mỗi frame SwiftUI
    private var filteredCacheKey: String = ""
    private var filteredCacheValue: [ThietBi] = []

    // Filtered devices with client-side sort & filter (Đồng bộ chuẩn 100% tất cả nền tảng)
    public var filteredDevices: [ThietBi] {
        let key = "\(rawDevices.count)|\(rawDevices.first?.id ?? "")|\(rawDevices.last?.id ?? "")|\(searchQuery)|\(selectedStatusFilter)|\(selectedUnitFilter)|\(selectedDeptFilter)|\(filterType)|\(sortOption.rawValue)|\(managedDeviceDeptTokens.count)|\(selfDeptAliases.count)|\(user.email)|\(user.role)"
        if key == filteredCacheKey {
            return filteredCacheValue
        }
        let r = user.role.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let d = user.departmentId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()

        // 1. Phân quyền truy cập chính xác (strict role-based, không đoán theo tên phòng ban):
        // - Toàn quyền (isFullAccess): Warehouse, Admin, Super Admin, Helpdesk -> Thấy toàn bộ thiết bị
        let isFullAccess = user.isAdmin || user.isSuperAdmin || user.isHelpDesk || user.isWarehouse ||
                           r == "ADMIN" || r.contains("ADMIN") || r == "SUPER_ADMIN" || r == "SUPERADMIN" || r == "QUANTRI" ||
                           ["HELPDESK", "HELP_DESK", "HD"].contains(r) || r.contains("HELPDESK") ||
                           ["WAREHOUSE", "KHO", "THUKHO", "QUANLYKHO"].contains(r) || r.contains("WAREHOUSE") || r.contains("KHO")

        // - Quản lý phòng ban / NV phòng ban / Người phụ trách Thiết bị phòng ban
        let isDeptManager = !isFullAccess && (
            isDeptDeviceManager ||
            user.isManager || user.isDeptStaff ||
            ["PHONGBAN", "QUANLY", "MANAGER", "LEADER", "TRUONGPHONG", "PHOPHONG", "DEPT_STAFF", "NHANVIEN_PHONGBAN"].contains(r) ||
            r.contains("QUANLY") || r.contains("TRUONG") || r.contains("MANAGER")
        )

        // - Kỹ thuật viên / Chuyên viên (isTechnician) — strict role-based (không nâng quyền từ departmentId chứa "IT")
        let isTechnician = !isFullAccess && !isDeptManager && (
            user.isTechnician || user.isSpecialist ||
            ["KYTHUAT", "KTV", "TECHNICIAN", "TECH", "CHUYENVIEN", "SPECIALIST"].contains(r) ||
            r.contains("KYTHUAT") || r.contains("KTV") || r.contains("TECH") || r.contains("SPECIALIST") || r.contains("CHUYENVIEN")
        )

        let myEmail = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let rawMyDept = user.departmentId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let myDept = (rawMyDept == "general") ? "" : rawMyDept
        let myUnit = user.donVi.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let myName = user.fullName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let myUser = myEmail.components(separatedBy: "@").first ?? myEmail

        // 2. Lọc danh sách theo vai trò (RBAC đa nền tảng đồng bộ 100%)
        let baseList: [ThietBi]
        if isFullAccess {
            // Admin, Warehouse, Helpdesk: Thấy tất cả thiết bị toàn hệ thống
            baseList = rawDevices
        } else if isDeptManager {
            // Quản lý / Người phụ trách TB phòng ban: Thấy thiết bị thuộc phòng ban mình phụ trách hoặc do mình tạo
            var allowedTokens = managedDeviceDeptTokens.union(selfDeptAliases)
            if !myDept.isEmpty { allowedTokens.insert(myDept) }
            baseList = rawDevices.filter { dev in
                let devCreatedBy = (dev.createdBy ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let matchMine = !myEmail.isEmpty && (devCreatedBy == myEmail || devCreatedBy == myUser)
                if matchMine { return true }
                let devDept = (dev.phongBan ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if devDept.isEmpty { return false }
                return allowedTokens.contains(where: { t in !t.isEmpty && (devDept == t || devDept.contains(t) || t.contains(devDept)) })
            }
        } else if isTechnician {
            // KTV / Chuyên viên: Thấy thiết bị IT toàn công ty (nếu là IT trung tâm) hoặc thiết bị đơn vị/phòng ban mình phụ trách, thiết bị do mình tạo/tiếp nhận/mượn
            let isCentralIt = myUnit.isEmpty || myUnit.contains("it") || myUnit.contains("tập trung") || myDept.contains("it") || myDept.contains("kỹ thuật")
            if isCentralIt && myUnit.isEmpty {
                baseList = rawDevices
            } else {
                baseList = rawDevices.filter { dev in
                    let devCreatedBy = (dev.createdBy ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    let devNguoiMuon = (dev.nguoiMuon ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    let devDept = (dev.phongBan ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    let devUnit = dev.tenDonVi.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

                    let matchMine = (!myEmail.isEmpty && (devCreatedBy == myEmail || devCreatedBy == myUser || devCreatedBy.contains(myEmail) || devNguoiMuon == myEmail || devNguoiMuon == myUser || devNguoiMuon.contains(myEmail))) ||
                        (!myName.isEmpty && (devCreatedBy.contains(myName) || devNguoiMuon.contains(myName)))
                    let matchDept = !myDept.isEmpty && (devDept == myDept || devDept.contains(myDept) || myDept.contains(devDept))
                    let matchUnit = !myUnit.isEmpty && (devUnit == myUnit || devUnit.contains(myUnit) || myUnit.contains(devUnit))
                    return matchMine || matchUnit || matchDept
                }
            }
        } else {
            // Nhân viên đơn vị (Siêu thị): lọc giao nhau Đơn vị × Phòng ban (nếu có gán Phòng ban) hoặc toàn bộ Đơn vị mình (nếu để trống Phòng ban)
            var unitDeptTokens = selfDeptAliases
            if !myDept.isEmpty { unitDeptTokens.insert(myDept) }
            baseList = rawDevices.filter { dev in
                let devCreatedBy = (dev.createdBy ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let devNguoiMuon = (dev.nguoiMuon ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let devDept = (dev.phongBan ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let devUnit = dev.tenDonVi.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

                let matchMine = (!myEmail.isEmpty && (devCreatedBy == myEmail || devCreatedBy == myUser || devCreatedBy.contains(myEmail) || devNguoiMuon == myEmail || devNguoiMuon == myUser || devNguoiMuon.contains(myEmail))) ||
                    (!myName.isEmpty && (devCreatedBy.contains(myName) || devNguoiMuon.contains(myName)))
                if matchMine { return true }
                let matchUnit = !myUnit.isEmpty && !devUnit.isEmpty && (devUnit == myUnit || devUnit.contains(myUnit) || myUnit.contains(devUnit))
                if !matchUnit { return false }
                if !unitDeptTokens.isEmpty {
                    return !devDept.isEmpty && unitDeptTokens.contains(where: { t in !t.isEmpty && (devDept == t || devDept.contains(t) || t.contains(devDept)) })
                }
                return true
            }
        }

        // 2. Search & Filters
        var filtered = baseList.filter { dev in
            let matchSearch = searchQuery.isEmpty ||
                dev.ten.localizedCaseInsensitiveContains(searchQuery) ||
                dev.id.localizedCaseInsensitiveContains(searchQuery) ||
                dev.tenDonVi.localizedCaseInsensitiveContains(searchQuery) ||
                (dev.phongBan?.localizedCaseInsensitiveContains(searchQuery) ?? false) ||
                (dev.moTa?.localizedCaseInsensitiveContains(searchQuery) ?? false)

            let matchStatus = selectedStatusFilter == "ALL" ||
                dev.statusNormalized.caseInsensitiveCompare(selectedStatusFilter) == .orderedSame

            let matchType = filterType == "ALL" ||
                (dev.loai ?? "").caseInsensitiveCompare(filterType) == .orderedSame

            let matchUnit = selectedUnitFilter.isEmpty ||
                dev.tenDonVi.caseInsensitiveCompare(selectedUnitFilter) == .orderedSame

            let matchDept = selectedDeptFilter.isEmpty ||
                (dev.phongBan ?? "").caseInsensitiveCompare(selectedDeptFilter) == .orderedSame

            return matchSearch && matchStatus && matchUnit && matchType && matchDept
        }

        // 3. Sort
        filtered.sort { a, b in
            switch sortOption {
            case .newest:
                return a.createdAt > b.createdAt
            case .oldest:
                return a.createdAt < b.createdAt
            case .aToZ:
                return a.ten.localizedCaseInsensitiveCompare(b.ten) == .orderedAscending
            }
        }

        filteredCacheKey = key
        filteredCacheValue = filtered
        return filtered
    }

    public var groupedDeptThenUnit: [String: [String: [ThietBi]]] {
        var result: [String: [String: [ThietBi]]] = [:]
        let groupedByDept = Dictionary(grouping: filteredDevices) { (dev: ThietBi) -> String in
            (dev.phongBan ?? "").isEmpty ? "Chưa phân phòng ban" : dev.phongBan!
        }
        for (dept, devs) in groupedByDept {
            result[dept] = Dictionary(grouping: devs) { (dev: ThietBi) -> String in
                dev.tenDonVi.isEmpty ? "Chưa phân đơn vị" : dev.tenDonVi
            }
        }
        return result
    }

    public var groupedUnitThenDept: [String: [String: [ThietBi]]] {
        var result: [String: [String: [ThietBi]]] = [:]
        let groupedByUnit = Dictionary(grouping: filteredDevices) { (dev: ThietBi) -> String in
            dev.tenDonVi.isEmpty ? "Chưa phân đơn vị" : dev.tenDonVi
        }
        for (unit, devs) in groupedByUnit {
            result[unit] = Dictionary(grouping: devs) { (dev: ThietBi) -> String in
                (dev.phongBan ?? "").isEmpty ? "Chưa phân phòng ban" : dev.phongBan!
            }
        }
        return result
    }

    public var isAllExpanded: Bool {
        let currentL1Keys: [String] = {
            switch groupMode {
            case .deptThenUnit:
                return Array(groupedDeptThenUnit.keys)
            case .unitThenDept:
                return Array(groupedUnitThenDept.keys)
            case .flat:
                return []
            }
        }()
        guard !currentL1Keys.isEmpty else { return false }
        return currentL1Keys.allSatisfy { expandedLevel1.contains($0) }
    }

    public func autoExpandAllGroups() {
        expandedLevel1.removeAll()
        expandedLevel2.removeAll()
        switch groupMode {
        case .deptThenUnit:
            for (dept, unitMap) in groupedDeptThenUnit {
                expandedLevel1.insert(dept)
                for (unit, _) in unitMap {
                    expandedLevel2.insert("\(dept)__\(unit)")
                }
            }
        case .unitThenDept:
            for (unit, deptMap) in groupedUnitThenDept {
                expandedLevel1.insert(unit)
                for (dept, _) in deptMap {
                    expandedLevel2.insert("\(unit)__\(dept)")
                }
            }
        case .flat:
            break
        }
    }

    public func collapseAllGroups() {
        expandedLevel1.removeAll()
        expandedLevel2.removeAll()
    }

    public func toggleLevel1(_ key: String) {
        if expandedLevel1.contains(key) {
            expandedLevel1.remove(key)
        } else {
            expandedLevel1.insert(key)
        }
    }

    public func toggleLevel2(_ key: String) {
        if expandedLevel2.contains(key) {
            expandedLevel2.remove(key)
        } else {
            expandedLevel2.insert(key)
        }
    }

    public func toggleExpandAll() {
        if isAllExpanded {
            collapseAllGroups()
        } else {
            autoExpandAllGroups()
        }
    }

    // MARK: - FETCH DEVICES (ƯU TIÊN SERVER REST API + FALLBACK FIRESTORE)
    public func fetchDevices(isRefresh: Bool = true) {
        if isRefresh {
            isLoading = true
            currentPage = 1
            nextPageToken = nil
        } else {
            if !hasMore { return }
            isFetchingMore = true
        }
        errorMessage = nil

        Task {
            let effectiveCompId = self.companyId.isEmpty ? "SGCOOP" : self.companyId
            let cleanComp = effectiveCompId.uppercased()
            let base = ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))

            if isRefresh {
                var allItems: [[String: Any]] = []
                var page = 1
                var totalPages = 1
                var apiOk = false

                repeat {
                    guard let apiUrl = URL(string: "\(base)/api/companies/\(cleanComp)/devices?page=\(page)&limit=200") else { break }
                    var apiReq = URLRequest(url: apiUrl)
                    apiReq.setValue("application/json", forHTTPHeaderField: "Accept")
                    if !idToken.isEmpty {
                        apiReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
                    }
                    if let (data, resp) = await DatabaseHelper.executeSafeRequest(apiReq),
                       resp.statusCode == 200,
                       let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       (json["success"] as? Bool) == true,
                       let items = json["items"] as? [[String: Any]] {
                        apiOk = true
                        allItems.append(contentsOf: items)
                        totalPages = max(1, (json["totalPages"] as? NSNumber)?.intValue ?? 1)
                        if items.isEmpty { break }
                        page += 1
                    } else {
                        break
                    }
                } while page <= totalPages && page <= 20

                if apiOk {
                    let parsed: [ThietBi] = allItems.compactMap { d in
                        let id = (d["id"] as? String) ?? ""
                        guard !id.isEmpty else { return nil }
                        let str = { (k1: String, k2: String?) -> String in
                            if let v = d[k1] as? String, !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return v }
                            if let k2 = k2, let v = d[k2] as? String, !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return v }
                            return ""
                        }
                        let ten = str("ten", "name").ifEmpty(id)
                        let donVi = str("tenDonVi", "donVi").ifEmpty(str("unitId", nil))
                        let trangThai = str("trangThai", "status").ifEmpty(DeviceStatusConstants.statusInStock)
                        let loai = str("loai", "type").ifEmpty(str("deviceType", nil))
                        let phongBan = str("phongBan", "departmentId").ifEmpty(str("role", nil))
                        let moTa = str("moTa", "description")
                        let createdAtVal: Int64 = (d["createdAt"] as? NSNumber)?.int64Value ?? (d["updatedAt"] as? NSNumber)?.int64Value ?? 0
                        let giaTriVal: Double = (d["giaTri"] as? NSNumber)?.doubleValue ?? (d["price"] as? NSNumber)?.doubleValue ?? 0.0
                        return ThietBi(
                            id: id,
                            ten: ten,
                            tenDonVi: donVi,
                            trangThai: trangThai,
                            createdAt: createdAtVal,
                            role: str("role", nil),
                            loai: loai,
                            phongBan: phongBan,
                            moTa: moTa,
                            createdBy: str("createdBy", "created_by"),
                            companyId: str("companyId", nil).ifEmpty(cleanComp),
                            synced: true,
                            donViMuon: str("donViMuon", "don_vi_muon"),
                            phongBanMuon: str("phongBanMuon", "phong_ban_muon"),
                            nguoiMuon: str("nguoiMuon", "nguoi_muon"),
                            ngayMuon: str("ngayMuon", "ngay_muon"),
                            ngayHenTra: str("ngayHenTra", "ngay_hen_tra"),
                            serialNumber: str("serialNumber", "serial"),
                            giaTri: giaTriVal,
                            viTri: str("viTri", "location"),
                            ghiChu: str("ghiChu", nil).ifEmpty(moTa),
                            cauHinh: str("cauHinh", "description"),
                            qrCodeUrl: str("qrCodeUrl", nil),
                            hinhAnh: str("hinhAnh", nil)
                        )
                    }
                    self.rawDevices = parsed
                    self.hasMore = false
                    self.isLoading = false
                    self.isFetchingMore = false
                    return
                }
            }

            var urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(effectiveCompId)/devices?pageSize=300"
            if let token = nextPageToken, !isRefresh {
                urlStr += "&pageToken=\(token)"
            }

            guard let url = URL(string: urlStr) else {
                self.isLoading = false
                self.isFetchingMore = false
                return
            }

            var request = URLRequest(url: url)
            if !idToken.isEmpty {
                request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            }

            if let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(request),
               httpResponse.statusCode == 200,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {

                let documents = json["documents"] as? [[String: Any]] ?? []
                self.nextPageToken = json["nextPageToken"] as? String
                self.hasMore = self.nextPageToken != nil

                let list: [ThietBi] = documents.compactMap { (doc: [String: Any]) -> ThietBi? in
                    guard let name = doc["name"] as? String,
                          let fields = doc["fields"] as? [String: Any] else { return nil }
                    let id = name.components(separatedBy: "/").last ?? ""
                    let ten = DatabaseHelper.getString(fields, "ten")
                        .ifEmpty(DatabaseHelper.getString(fields, "name"))
                        .ifEmpty(id)
                    let donVi = DatabaseHelper.getString(fields, "tenDonVi")
                        .ifEmpty(DatabaseHelper.getString(fields, "donVi"))
                        .ifEmpty(DatabaseHelper.getString(fields, "unitId"))
                    let trangThai = DatabaseHelper.getString(fields, "trangThai")
                        .ifEmpty(DatabaseHelper.getString(fields, "status"))
                        .ifEmpty(DeviceStatusConstants.statusInStock)
                    let loai = DatabaseHelper.getString(fields, "loai")
                        .ifEmpty(DatabaseHelper.getString(fields, "deviceType"))
                    let phongBan = DatabaseHelper.getString(fields, "phongBan")
                        .ifEmpty(DatabaseHelper.getString(fields, "departmentId"))
                        .ifEmpty(DatabaseHelper.getString(fields, "role"))
                    let moTa = DatabaseHelper.getString(fields, "moTa")
                        .ifEmpty(DatabaseHelper.getString(fields, "description"))
                    let createdBy = DatabaseHelper.getString(fields, "createdBy")
                        .ifEmpty(DatabaseHelper.getString(fields, "created_by"))
                    let companyId = DatabaseHelper.getString(fields, "companyId")
                        .ifEmpty("SGCOOP")

                    return ThietBi(
                        id: id,
                        ten: ten,
                        tenDonVi: donVi,
                        trangThai: trangThai,
                        createdAt: DatabaseHelper.getInt64(fields, "createdAt"),
                        role: DatabaseHelper.getString(fields, "role"),
                        loai: loai,
                        phongBan: phongBan,
                        moTa: moTa,
                        createdBy: createdBy,
                        companyId: companyId,
                        synced: true,
                        donViMuon: DatabaseHelper.getString(fields, "donViMuon").ifEmpty(DatabaseHelper.getString(fields, "don_vi_muon")),
                        phongBanMuon: DatabaseHelper.getString(fields, "phongBanMuon").ifEmpty(DatabaseHelper.getString(fields, "phong_ban_muon")),
                        nguoiMuon: DatabaseHelper.getString(fields, "nguoiMuon").ifEmpty(DatabaseHelper.getString(fields, "nguoi_muon")),
                        ngayMuon: DatabaseHelper.getString(fields, "ngayMuon").ifEmpty(DatabaseHelper.getString(fields, "ngay_muon")),
                        ngayHenTra: DatabaseHelper.getString(fields, "ngayHenTra").ifEmpty(DatabaseHelper.getString(fields, "ngay_hen_tra")),
                        serialNumber: DatabaseHelper.getString(fields, "serialNumber"),
                        giaTri: DatabaseHelper.getDouble(fields, "giaTri"),
                        viTri: DatabaseHelper.getString(fields, "viTri"),
                        ghiChu: DatabaseHelper.getString(fields, "ghiChu").ifEmpty(moTa),
                        cauHinh: DatabaseHelper.getString(fields, "cauHinh").ifEmpty(DatabaseHelper.getString(fields, "description")),
                        qrCodeUrl: DatabaseHelper.getString(fields, "qrCodeUrl"),
                        hinhAnh: DatabaseHelper.getString(fields, "hinhAnh")
                    )
                }

                if isRefresh {
                    self.rawDevices = list
                } else {
                    self.rawDevices.append(contentsOf: list)
                }

                self.isLoading = false
                self.isFetchingMore = false
                // Mặc định các nhóm thiết bị ở trạng thái thu gọn ban đầu theo yêu cầu gọn gàng

            } else {
                self.isLoading = false
                self.isFetchingMore = false
                self.errorMessage = "Không thể tải danh sách thiết bị"
            }
        }
    }


    // MARK: - EXTRACT DEVICE ID FROM URL / SCAN CODE
    public func extractDeviceId(from raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        if let url = URL(string: trimmed), let host = url.host, !host.isEmpty {
            if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
               let items = components.queryItems {
                if let idParam = items.first(where: {
                    let name = $0.name.lowercased()
                    return name == "id" || name == "initialid" || name == "deviceid" || name == "code"
                })?.value, !idParam.isEmpty {
                    return idParam
                }
            }
            let paths = url.pathComponents.filter { $0 != "/" }
            if let idx = paths.firstIndex(where: {
                let p = $0.lowercased()
                return p == "device" || p == "devices"
            }), idx + 1 < paths.count {
                return paths[idx + 1]
            }
            if let last = paths.last, !last.isEmpty {
                return last
            }
        }
        return trimmed
    }

    // MARK: - CHECK 5-TIER PERMISSION ON DEVICE (STRICT ROLE-BASED + isDeviceManager + Đơn vị × Phòng ban)
    public func hasAccessToDevice(_ device: ThietBi) -> Bool {
        let r = user.role.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()

        let isFullAccess = user.isAdmin || user.isSuperAdmin || user.isHelpDesk || user.isWarehouse ||
                           r == "ADMIN" || r.contains("ADMIN") || r == "SUPER_ADMIN" || r == "SUPERADMIN" || r == "QUANTRI" ||
                           ["HELPDESK", "HELP_DESK", "HD"].contains(r) || r.contains("HELPDESK") ||
                           ["WAREHOUSE", "KHO", "THUKHO", "QUANLYKHO"].contains(r) || r.contains("WAREHOUSE") || r.contains("KHO")

        if isFullAccess { return true }

        let isDeptManager = isDeptDeviceManager || user.isManager || user.isDeptStaff ||
            ["PHONGBAN", "QUANLY", "MANAGER", "LEADER", "TRUONGPHONG", "PHOPHONG", "DEPT_STAFF", "NHANVIEN_PHONGBAN"].contains(r) ||
            r.contains("QUANLY") || r.contains("TRUONG") || r.contains("MANAGER")

        let rawMyDept = user.departmentId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let myDept = (rawMyDept == "general") ? "" : rawMyDept
        let devDept = (device.phongBan ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let devDeptLoan = (device.phongBanMuon ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        if isDeptManager {
            var allowedTokens = managedDeviceDeptTokens.union(selfDeptAliases)
            if !myDept.isEmpty { allowedTokens.insert(myDept) }
            if allowedTokens.contains(where: { t in !t.isEmpty && ((devDept == t || devDept.contains(t) || t.contains(devDept)) || (!devDeptLoan.isEmpty && (devDeptLoan == t || devDeptLoan.contains(t) || t.contains(devDeptLoan)))) }) {
                return true
            }
        }

        // Regular employee (NHANVIEN): own created/borrowed OR (Unit x Department intersection)
        let myEmail = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let myUser = myEmail.components(separatedBy: "@").first ?? myEmail
        let createdBy = (device.createdBy ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let nguoiMuon = (device.nguoiMuon ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let matchMine = !myEmail.isEmpty && (
            createdBy == myEmail || createdBy == myUser || createdBy.contains(myEmail) ||
            nguoiMuon == myEmail || nguoiMuon == myUser || nguoiMuon.contains(myEmail)
        )
        if matchMine { return true }

        let myUnit = user.donVi.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let devUnit = device.tenDonVi.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let matchUnit = !myUnit.isEmpty && !devUnit.isEmpty && (devUnit == myUnit || devUnit.contains(myUnit) || myUnit.contains(devUnit))
        if !matchUnit { return false }

        var unitDeptTokens = selfDeptAliases
        if !myDept.isEmpty { unitDeptTokens.insert(myDept) }
        if !unitDeptTokens.isEmpty {
            return !devDept.isEmpty && unitDeptTokens.contains(where: { t in !t.isEmpty && (devDept == t || devDept.contains(t) || t.contains(devDept)) })
        }
        return true
    }

    // MARK: - GET DEVICE BY ID (WITH FULL RUNQUERY FALLBACK)
    public func getDeviceById(_ id: String) async -> ThietBi? {
        let cleanId = extractDeviceId(from: id)
        if cleanId.isEmpty { return nil }

        // 1. Check in-memory devices first
        if let existing = rawDevices.first(where: {
            $0.id.caseInsensitiveCompare(cleanId) == .orderedSame ||
            ($0.serialNumber?.caseInsensitiveCompare(cleanId) == .orderedSame)
        }) {
            return existing
        }

        let effectiveComp = companyId.isEmpty ? "SGCOOP" : companyId

        // 2. Direct document GET
        let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(effectiveComp)/devices/\(cleanId)"
        if let url = URL(string: urlStr) {
            var request = URLRequest(url: url)
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            if let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(request),
               httpResponse.statusCode == 200,
               let doc = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let fields = doc["fields"] as? [String: Any] {
                return parseDeviceFromFields(cleanId, fields: fields, companyId: effectiveComp)
            }
        }

        // 3. Fallback: runQuery by field `id` or `serialNumber`
        let queryUrlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(effectiveComp):runQuery"
        if let queryUrl = URL(string: queryUrlStr) {
            var qReq = URLRequest(url: queryUrl)
            qReq.httpMethod = "POST"
            qReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            qReq.setValue("application/json", forHTTPHeaderField: "Content-Type")

            // Query by id == cleanId
            let queryPayload: [String: Any] = [
                "structuredQuery": [
                    "from": [["collectionId": "devices"]],
                    "where": [
                        "fieldFilter": [
                            "field": ["fieldPath": "id"],
                            "op": "EQUAL",
                            "value": ["stringValue": cleanId]
                        ]
                    ],
                    "limit": 1
                ]
            ]
            if let bodyData = try? JSONSerialization.data(withJSONObject: queryPayload) {
                qReq.httpBody = bodyData
                if let (data, http) = await DatabaseHelper.executeSafeRequest(qReq),
                   http.statusCode == 200,
                   let results = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                    for item in results {
                        if let doc = item["document"] as? [String: Any],
                           let namePath = doc["name"] as? String,
                           let fields = doc["fields"] as? [String: Any] {
                            let docId = namePath.components(separatedBy: "/").last ?? cleanId
                            return parseDeviceFromFields(docId, fields: fields, companyId: effectiveComp)
                        }
                    }
                }
            }

            // Query by serialNumber == cleanId
            let snPayload: [String: Any] = [
                "structuredQuery": [
                    "from": [["collectionId": "devices"]],
                    "where": [
                        "fieldFilter": [
                            "field": ["fieldPath": "serialNumber"],
                            "op": "EQUAL",
                            "value": ["stringValue": cleanId]
                        ]
                    ],
                    "limit": 1
                ]
            ]
            if let bodyData = try? JSONSerialization.data(withJSONObject: snPayload) {
                qReq.httpBody = bodyData
                if let (data, http) = await DatabaseHelper.executeSafeRequest(qReq),
                   http.statusCode == 200,
                   let results = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                    for item in results {
                        if let doc = item["document"] as? [String: Any],
                           let namePath = doc["name"] as? String,
                           let fields = doc["fields"] as? [String: Any] {
                            let docId = namePath.components(separatedBy: "/").last ?? cleanId
                            return parseDeviceFromFields(docId, fields: fields, companyId: effectiveComp)
                        }
                    }
                }
            }
        }

        return nil
    }

    private func parseDeviceFromFields(_ id: String, fields: [String: Any], companyId: String) -> ThietBi {
        let moTa = DatabaseHelper.getString(fields, "moTa")
            .ifEmpty(DatabaseHelper.getString(fields, "description"))
        let rawNguonGoc = DatabaseHelper.getString(fields, "nguonGoc")
            .ifEmpty(DatabaseHelper.getString(fields, "origin"))
        let nguonGoc = rawNguonGoc.isEmpty ? DeviceOriginConstants.originDept : rawNguonGoc

        return ThietBi(
            id: id,
            ten: DatabaseHelper.getString(fields, "ten"),
            tenDonVi: DatabaseHelper.getString(fields, "tenDonVi"),
            trangThai: DatabaseHelper.getString(fields, "trangThai"),
            createdAt: DatabaseHelper.getInt64(fields, "createdAt"),
            role: DatabaseHelper.getString(fields, "role"),
            loai: DatabaseHelper.getString(fields, "loai"),
            phongBan: DatabaseHelper.getString(fields, "phongBan"),
            moTa: moTa,
            createdBy: DatabaseHelper.getString(fields, "createdBy"),
            companyId: companyId,
            synced: true,
            donViMuon: DatabaseHelper.getString(fields, "donViMuon"),
            phongBanMuon: DatabaseHelper.getString(fields, "phongBanMuon"),
            nguoiMuon: DatabaseHelper.getString(fields, "nguoiMuon"),
            ngayMuon: DatabaseHelper.getString(fields, "ngayMuon"),
            ngayHenTra: DatabaseHelper.getString(fields, "ngayHenTra"),
            serialNumber: DatabaseHelper.getString(fields, "serialNumber"),
            giaTri: DatabaseHelper.getDouble(fields, "giaTri"),
            viTri: DatabaseHelper.getString(fields, "viTri"),
            ghiChu: DatabaseHelper.getString(fields, "ghiChu").ifEmpty(moTa),
            cauHinh: DatabaseHelper.getString(fields, "cauHinh").ifEmpty(DatabaseHelper.getString(fields, "description")),
            qrCodeUrl: DatabaseHelper.getString(fields, "qrCodeUrl"),
            hinhAnh: DatabaseHelper.getString(fields, "hinhAnh"),
            nguonGoc: nguonGoc
        )
    }

    public func checkDeviceExists(_ id: String) async -> Bool {
        return (await getDeviceById(id)) != nil
    }

    // MARK: - LOAD DEPARTMENTS AND UNITS
    public func loadDepartmentsAndUnits() {
        Task {
            // 1. Departments
            if let deptUrl = URL(string: "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/departments") {
                var req = URLRequest(url: deptUrl)
                req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
                if let (data, http) = await DatabaseHelper.executeSafeRequest(req),
                   http.statusCode == 200,
                   let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                   let docs = json["documents"] as? [[String: Any]] {
                    var dList: [String] = []
                    var mgrTokens: Set<String> = []
                    var selfAliases: Set<String> = []
                    let callerEmail = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    let rawUserDept = user.departmentId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    let cleanUserDept = (rawUserDept == "general") ? "" : rawUserDept
                    for doc in docs {
                        if let f = doc["fields"] as? [String: Any] {
                            let docId = (doc["name"] as? String)?.components(separatedBy: "/").last ?? ""
                            let name = DatabaseHelper.getString(f, "departmentName")
                            let altName = DatabaseHelper.getString(f, "name")
                            let displayName = !name.isEmpty ? name : altName
                            let dId = DatabaseHelper.getString(f, "departmentId")
                            let effective = !displayName.isEmpty ? displayName : (!dId.isEmpty ? dId : docId)
                            if !effective.isEmpty && !dList.contains(effective) {
                                dList.append(effective)
                            }
                            let isDevMgr = DatabaseHelper.getBool(f, "isDeviceManager") || DatabaseHelper.getBool(f, "isWarehouse")
                            if isDevMgr && !callerEmail.isEmpty {
                                let mgrEmails = DatabaseHelper.getStringArray(f, "deviceManagerEmails").map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                                let headEmail = DatabaseHelper.getString(f, "managerEmail").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                                if mgrEmails.contains(callerEmail) || (!headEmail.isEmpty && headEmail == callerEmail) {
                                    if !docId.isEmpty { mgrTokens.insert(docId.lowercased()) }
                                    if !dId.isEmpty { mgrTokens.insert(dId.lowercased()) }
                                    if !displayName.isEmpty { mgrTokens.insert(displayName.lowercased()) }
                                }
                            }
                            if !cleanUserDept.isEmpty && (docId.lowercased() == cleanUserDept || dId.lowercased() == cleanUserDept || displayName.lowercased() == cleanUserDept) {
                                if !docId.isEmpty { selfAliases.insert(docId.lowercased()) }
                                if !dId.isEmpty { selfAliases.insert(dId.lowercased()) }
                                if !displayName.isEmpty { selfAliases.insert(displayName.lowercased()) }
                            }
                        }
                    }
                    self.departments = dList.sorted()
                    self.managedDeviceDeptTokens = mgrTokens
                    self.selfDeptAliases = selfAliases
                }
            }

            // 2. Units
            if let unitUrl = URL(string: "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/units") {
                var req = URLRequest(url: unitUrl)
                req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
                if let (data, http) = await DatabaseHelper.executeSafeRequest(req),
                   http.statusCode == 200,
                   let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                   let docs = json["documents"] as? [[String: Any]] {
                    var uList: [String] = []
                    var map: [String: String] = [:]
                    for doc in docs {
                        if let f = doc["fields"] as? [String: Any] {
                            let uName = DatabaseHelper.getString(f, "unitName").ifEmpty(DatabaseHelper.getString(f, "tenDonVi"))
                            let dept = DatabaseHelper.getString(f, "phongBan").ifEmpty(DatabaseHelper.getString(f, "departmentName"))
                            if !uName.isEmpty {
                                if !uList.contains(uName) { uList.append(uName) }
                                if !dept.isEmpty { map[uName.lowercased()] = dept }
                            }
                        }
                    }
                    self.units = uList.sorted()
                    self.unitToDeptMap = map
                }
            }
        }
    }

    // MARK: - LOAD DEVICE TYPES
    public func loadDeviceTypes() {
        if self.deviceTypes.isEmpty {
            self.setDefaultDeviceTypes()
        }
        Task {
            let effectiveCompId = self.companyId.isEmpty ? "SGCOOP" : self.companyId
            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(effectiveCompId)/device_types?pageSize=300"
            guard let url = URL(string: urlStr) else { return }

            var request = URLRequest(url: url)
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")

            if let (data, httpResponse) = await DatabaseHelper.executeSafeRequest(request),
               httpResponse.statusCode == 200,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {

                let documents = json["documents"] as? [[String: Any]] ?? []
                let typesList: [DeviceType] = documents.compactMap { doc in
                    guard let namePath = doc["name"] as? String,
                          let fields = doc["fields"] as? [String: Any] else { return nil }
                    let id = namePath.components(separatedBy: "/").last ?? ""
                    let name = DatabaseHelper.getString(fields, "name")
                        .ifEmpty(DatabaseHelper.getString(fields, "displayName"))
                        .ifEmpty(DatabaseHelper.getString(fields, "tenLoai"))
                        .ifEmpty(DatabaseHelper.getString(fields, "typeId"))
                    let phongBan = DatabaseHelper.getString(fields, "phongBan")
                    let compId = DatabaseHelper.getString(fields, "companyId")
                    return DeviceType(id: id, name: name.isEmpty ? id : name, phongBan: phongBan, companyId: compId)
                }

                if !typesList.isEmpty {
                    self.deviceTypes = typesList.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                } else if self.deviceTypes.isEmpty {
                    self.setDefaultDeviceTypes()
                }
            } else {
                if self.deviceTypes.isEmpty {
                    self.setDefaultDeviceTypes()
                }
            }
        }
    }

    public func setDefaultDeviceTypes() {
        let defaultTypes: [(id: String, name: String)] = [
            ("PC", "Máy tính để bàn (PC)"),
            ("LAPTOP", "Máy tính xách tay (Laptop)"),
            ("MONITOR", "Màn hình máy tính"),
            ("PRN_LASER", "Máy in văn phòng (Laser A4)"),
            ("PRN_POS", "Máy in bill / nhiệt (POS)"),
            ("SCANNER", "Máy quét mã vạch"),
            ("PDA", "Máy kiểm kho (PDA / Scan Memo)"),
            ("POS_TERM", "Thiết bị POS / Máy tính tiền"),
            ("NETWORK", "Thiết bị mạng (Switch / Router / AP)"),
            ("SERVER", "Máy chủ (Server / Storage)"),
            ("UPS", "Bộ lưu điện (UPS)"),
            ("TIME_ATT", "Máy chấm công (Vân tay / FaceID)"),
            ("CCTV", "Camera quan sát & an ninh (CCTV)")
        ]
        self.deviceTypes = defaultTypes.map { DeviceType(id: $0.id, name: $0.name) }
    }

    public func addDeviceType(name: String, phongBan: String? = nil, completion: @escaping (Result<DeviceType, Error>) -> Void) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return }
        let docId = cleanName.folding(options: .diacriticInsensitive, locale: .current)
            .uppercased()
            .replacingOccurrences(of: " ", with: "_")
            .replacingOccurrences(of: "-", with: "_")
            .filter { $0.isLetter || $0.isNumber || $0 == "_" }
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))

        let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/device_types/\(docId)"
        guard let url = URL(string: urlStr) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        var fields: [String: Any] = [
            "id": ["stringValue": docId],
            "name": ["stringValue": cleanName],
            "companyId": ["stringValue": companyId]
        ]
        if let pb = phongBan, !pb.isEmpty {
            fields["phongBan"] = ["stringValue": pb]
        }

        request.httpBody = try? JSONSerialization.data(withJSONObject: ["fields": fields])

        Task {
            if let (_, http) = await DatabaseHelper.executeSafeRequest(request),
               (200...299).contains(http.statusCode) {
                let newType = DeviceType(id: docId, name: cleanName, phongBan: phongBan, companyId: self.companyId)
                self.deviceTypes.append(newType)
                self.deviceTypes.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                self.successMessage = "Đã thêm loại thiết bị: \(cleanName)"
                completion(.success(newType))
            } else {
                completion(.failure(NSError(domain: "", code: 0, userInfo: [NSLocalizedDescriptionKey: "Lỗi thêm loại thiết bị"])))
            }
        }
    }

    public func updateDeviceType(typeId: String, newName: String, completion: @escaping (Result<Void, Error>) -> Void) {
        let cleanName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return }

        let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/device_types/\(typeId)?updateMask.fieldPaths=name"
        guard let url = URL(string: urlStr) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: Any] = ["fields": ["name": ["stringValue": cleanName]]]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        Task {
            if let (_, http) = await DatabaseHelper.executeSafeRequest(request),
               (200...299).contains(http.statusCode) {
                if let idx = self.deviceTypes.firstIndex(where: { $0.id == typeId }) {
                    self.deviceTypes[idx].name = cleanName
                }
                self.successMessage = "Đã cập nhật loại thiết bị: \(cleanName)"
                completion(.success(()))
            } else {
                completion(.failure(NSError(domain: "", code: 0, userInfo: [NSLocalizedDescriptionKey: "Lỗi cập nhật"])))
            }
        }
    }

    public func deleteDeviceType(typeId: String, completion: @escaping (Result<Void, Error>) -> Void) {
        let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/device_types/\(typeId)"
        guard let url = URL(string: urlStr) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")

        Task {
            if let (_, http) = await DatabaseHelper.executeSafeRequest(request),
               (200...299).contains(http.statusCode) {
                self.deviceTypes.removeAll { $0.id == typeId }
                self.successMessage = "Đã xóa loại thiết bị"
                completion(.success(()))
            } else {
                completion(.failure(NSError(domain: "", code: 0, userInfo: [NSLocalizedDescriptionKey: "Lỗi xóa"])))
            }
        }
    }

    public func deleteAllDeviceTypes(completion: @escaping (Result<Void, Error>) -> Void) {
        Task {
            for t in deviceTypes {
                let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/device_types/\(t.id)"
                if let url = URL(string: urlStr) {
                    var req = URLRequest(url: url)
                    req.httpMethod = "DELETE"
                    req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
                    _ = await DatabaseHelper.executeSafeRequest(req)
                }
            }
            self.deviceTypes.removeAll()
            self.successMessage = "Đã xóa toàn bộ danh mục loại thiết bị"
            completion(.success(()))
        }
    }

    // MARK: - ADD DEVICE (ĐỒNG BỘ 1:1 VỚI ANDROID ADDDEVICE)
    public func addDevice(
        id: String,
        ten: String,
        donVi: String,
        phongBan: String,
        loai: String,
        customStatus: String,
        nguonGoc: String? = DeviceOriginConstants.originDept,
        serialNumber: String? = nil,
        donViMuon: String? = nil,
        phongBanMuon: String? = nil,
        nguoiMuon: String? = nil,
        ngayHenTra: String? = nil,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        let cleanId = id.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTen = ten.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanId.isEmpty && !cleanTen.isEmpty else {
            completion(.failure(NSError(domain: "", code: 0, userInfo: [NSLocalizedDescriptionKey: "Thông tin không đầy đủ"])))
            return
        }

        let effectiveCompId = self.companyId.isEmpty ? "SGCOOP" : self.companyId
        let effectiveStatus = DeviceStatusConstants.normalize(customStatus, phongBan: phongBan, roleOrUser: user.role)
        let effectiveOrigin = (nguonGoc?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            ? DeviceOriginConstants.originDept
            : (nguonGoc ?? DeviceOriginConstants.originDept)
        let isLoan = effectiveStatus == DeviceStatusConstants.statusOnLoan
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "dd/MM/yyyy"
        let dateStr = dateFormatter.string(from: Date())

        let cleanLoai = loai.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let loaiObj = self.deviceTypes.first { $0.id.caseInsensitiveCompare(cleanLoai) == .orderedSame || $0.name.caseInsensitiveCompare(cleanLoai) == .orderedSame }
        let loaiDisplayName = loaiObj?.displayName ?? loai

        var fields: [String: Any] = [
            "id": ["stringValue": cleanId],
            "ten": ["stringValue": cleanTen],
            "tenDonVi": ["stringValue": donVi],
            "phongBan": ["stringValue": phongBan],
            "loai": ["stringValue": cleanLoai],
            "deviceType": ["stringValue": cleanLoai],
            "loaiName": ["stringValue": loaiDisplayName],
            "trangThai": ["stringValue": effectiveStatus],
            "nguonGoc": ["stringValue": effectiveOrigin],
            "companyId": ["stringValue": effectiveCompId],
            "createdAt": ["integerValue": "\(now)"],
            "updatedAt": ["integerValue": "\(now)"],
            "ngayCapNhat": ["integerValue": "\(now)"],
            "createdBy": ["stringValue": user.email]
        ]

        if let sn = serialNumber?.trimmingCharacters(in: .whitespacesAndNewlines), !sn.isEmpty {
            fields["serialNumber"] = ["stringValue": sn]
        }

        if isLoan {
            if let dv = donViMuon, !dv.isEmpty { fields["donViMuon"] = ["stringValue": dv] }
            if let pb = phongBanMuon, !pb.isEmpty { fields["phongBanMuon"] = ["stringValue": pb] }
            if let nm = nguoiMuon, !nm.isEmpty { fields["nguoiMuon"] = ["stringValue": nm] }
            if let ht = ngayHenTra, !ht.isEmpty { fields["ngayHenTra"] = ["stringValue": ht] }
            fields["ngayMuon"] = ["stringValue": dateStr]
        }

        let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(effectiveCompId)/devices/\(cleanId)"
        guard let url = URL(string: urlStr) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: Any] = ["fields": fields]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        isLoading = true
        Task {
            if await self.checkDeviceExists(cleanId) {
                self.isLoading = false
                completion(.failure(NSError(domain: "", code: 409, userInfo: [NSLocalizedDescriptionKey: "Mã thiết bị '\(cleanId)' đã tồn tại trên toàn hệ thống! Không thể tạo trùng."])))
                return
            }

            let res = await DatabaseHelper.executeSafeRequest(request)
            self.isLoading = false
            if let (data, http) = res, (200...299).contains(http.statusCode) {
                let newDevice = ThietBi(
                    id: cleanId,
                    ten: cleanTen,
                    tenDonVi: donVi,
                    trangThai: effectiveStatus,
                    createdAt: now,
                    role: self.user.role,
                    loai: loai,
                    phongBan: phongBan,
                    moTa: nil,
                    createdBy: self.user.email,
                    companyId: effectiveCompId,
                    synced: true,
                    donViMuon: donViMuon,
                    phongBanMuon: phongBanMuon,
                    nguoiMuon: nguoiMuon,
                    ngayMuon: isLoan ? dateStr : nil,
                    ngayHenTra: ngayHenTra
                )
                // Chèn trực tiếp vào đầu danh sách để cập nhật tức thì trong bộ nhớ
                if let idx = self.rawDevices.firstIndex(where: { $0.id.caseInsensitiveCompare(cleanId) == .orderedSame }) {
                    self.rawDevices[idx] = newDevice
                } else {
                    self.rawDevices.insert(newDevice, at: 0)
                }
                self.successMessage = "Đã thêm thiết bị thành công"
                self.fetchDevices(isRefresh: true)
                completion(.success(cleanId))
            } else {
                let errMsg = res != nil ? (String(data: res!.0, encoding: .utf8) ?? "Lỗi thêm thiết bị") : "Lỗi kết nối máy chủ"
                completion(.failure(NSError(domain: "", code: 0, userInfo: [NSLocalizedDescriptionKey: errMsg])))
            }
        }
    }

    // MARK: - STATUS TRANSITION & HISTORY LOGGING (HANDLESCANANDUPDATESTATUS 1:1)
    public func handleScanAndUpdateStatus(
        deviceId: String,
        moTaInput: String,
        donViMuon: String? = nil,
        phongBanMuon: String? = nil,
        nguoiMuon: String? = nil,
        ngayHenTra: String? = nil
    ) {
        isLoading = true
        Task {
            let now = Int64(Date().timeIntervalSince1970 * 1000)
            let dateFmt = DateFormatter()
            dateFmt.dateFormat = "dd/MM/yyyy"
            let ngay = dateFmt.string(from: Date())

            let timeFmt = DateFormatter()
            timeFmt.dateFormat = "dd/MM/yyyy HH:mm"
            let timeStamp = timeFmt.string(from: Date())

            let parts = moTaInput.components(separatedBy: " - ")
            let rawStatus = parts.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? moTaInput
            let rawNote = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespacesAndNewlines) : ""

            let upper = rawStatus.uppercased()
            let isLoanAction = upper.contains("CHO MƯỢN") || upper.contains("MƯỢN") || rawStatus == DeviceStatusConstants.statusOnLoan
            let isReturnAction = upper.contains("ĐÃ TRẢ") || upper.contains("TRẢ THIẾT BỊ") || upper.contains("THU HỒI")

            let hanhDong: String
            if isReturnAction {
                hanhDong = "ĐÃ TRẢ"
            } else if isLoanAction {
                hanhDong = "CHO MƯỢN"
            } else if upper.contains("TRẢ BẢO HÀNH") {
                hanhDong = "TRẢ BẢO HÀNH"
            } else if upper.contains("BẢO HÀNH") || upper.contains("SỬA") {
                hanhDong = "BẢO HÀNH"
            } else if upper.contains("THANH LÝ") {
                hanhDong = "THANH LÝ"
            } else if upper.contains("HỎNG") || upper.contains("XỬ LÝ") {
                hanhDong = "BÁO HỎNG"
            } else if upper.contains("SỬ DỤNG") {
                hanhDong = "SỬ DỤNG"
            } else if upper.contains("KHO") || upper.contains("SẴN SÀNG") {
                hanhDong = "TRONG KHO"
            } else if upper.contains("MỚI") {
                hanhDong = "MỚI NHẬP"
            } else {
                hanhDong = rawStatus
            }

            let statusLabel: String
            switch hanhDong {
            case "BẢO HÀNH": statusLabel = "BẢO HÀNH"
            case "TRẢ BẢO HÀNH": statusLabel = "TRẢ BẢO HÀNH"
            case "THANH LÝ": statusLabel = "THANH LÝ"
            case "CHO MƯỢN": statusLabel = "CHO MƯỢN"
            case "ĐÃ TRẢ": statusLabel = "ĐÃ TRẢ"
            case "BÁO HỎNG": statusLabel = "BÁO HỎNG"
            case "SỬ DỤNG": statusLabel = "SỬ DỤNG"
            case "TRONG KHO": statusLabel = "TRONG KHO"
            case "MỚI NHẬP": statusLabel = "MỚI NHẬP"
            default: statusLabel = rawStatus
            }

            let finalMoTa: String
            if !rawNote.isEmpty && rawNote.caseInsensitiveCompare("Không có ghi chú") != .orderedSame {
                finalMoTa = rawNote.hasPrefix("[") ? rawNote : "[\(timeStamp)] \(rawNote)"
            } else if moTaInput.hasPrefix("[") {
                finalMoTa = moTaInput
            } else {
                finalMoTa = "[\(timeStamp)] \(statusLabel)"
            }

            // 1. Log History
            let historyUrlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/history"
            if let histUrl = URL(string: historyUrlStr) {
                var histReq = URLRequest(url: histUrl)
                histReq.httpMethod = "POST"
                histReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
                histReq.setValue("application/json", forHTTPHeaderField: "Content-Type")

                let histFields: [String: Any] = [
                    "thietBiId": ["stringValue": deviceId],
                    "ngayBaoHanh": ["stringValue": ngay],
                    "moTa": ["stringValue": finalMoTa],
                    "hanhDong": ["stringValue": isReturnAction ? "TRẢ THIẾT BỊ" : hanhDong],
                    "donVi": ["stringValue": user.unitId],
                    "role": ["stringValue": user.role],
                    "createdAt": ["integerValue": "\(now)"]
                ]
                histReq.httpBody = try? JSONSerialization.data(withJSONObject: ["fields": histFields])
                _ = await DatabaseHelper.executeSafeRequest(histReq)
            }

            // 2. Compute New Status
            let newStatus: String
            if isLoanAction {
                newStatus = DeviceStatusConstants.statusOnLoan
            } else if isReturnAction {
                newStatus = DeviceStatusConstants.statusInStock
            } else if hanhDong == "TRẢ BẢO HÀNH" || upper.contains("ĐÃ BẢO HÀNH") {
                newStatus = DeviceStatusConstants.statusInStock
            } else if hanhDong == "BẢO HÀNH" {
                newStatus = DeviceStatusConstants.statusRepair
            } else if hanhDong == "THANH LÝ" {
                newStatus = DeviceStatusConstants.statusLiquidated
            } else if hanhDong == "BÁO HỎNG" {
                newStatus = DeviceStatusConstants.statusBroken
            } else if hanhDong == "SỬ DỤNG" {
                newStatus = DeviceStatusConstants.statusInUse
            } else if hanhDong == "TRONG KHO" {
                newStatus = DeviceStatusConstants.statusInStock
            } else if hanhDong == "MỚI NHẬP" {
                newStatus = DeviceStatusConstants.statusNew
            } else {
                newStatus = DeviceStatusConstants.normalize(rawStatus, phongBan: user.departmentId, roleOrUser: user.role)
            }

            // 3. Update Device Document
            var updateMasks: [String] = ["trangThai", "moTa", "createdAt", "updatedAt", "ngayCapNhat"]
            var devFields: [String: Any] = [
                "trangThai": ["stringValue": newStatus],
                "moTa": ["stringValue": finalMoTa],
                "createdAt": ["integerValue": "\(now)"],
                "updatedAt": ["integerValue": "\(now)"],
                "ngayCapNhat": ["integerValue": "\(now)"]
            ]

            if isLoanAction {
                if let dv = donViMuon, !dv.isEmpty { devFields["donViMuon"] = ["stringValue": dv]; updateMasks.append("donViMuon") }
                if let pb = phongBanMuon, !pb.isEmpty { devFields["phongBanMuon"] = ["stringValue": pb]; updateMasks.append("phongBanMuon") }
                if let nm = nguoiMuon, !nm.isEmpty { devFields["nguoiMuon"] = ["stringValue": nm]; updateMasks.append("nguoiMuon") }
                devFields["ngayMuon"] = ["stringValue": timeStamp]
                updateMasks.append("ngayMuon")
                if let ht = ngayHenTra, !ht.isEmpty { devFields["ngayHenTra"] = ["stringValue": ht]; updateMasks.append("ngayHenTra") }
            } else if isReturnAction {
                // Clear loan fields
                devFields["donViMuon"] = ["stringValue": ""]
                devFields["phongBanMuon"] = ["stringValue": ""]
                devFields["nguoiMuon"] = ["stringValue": ""]
                devFields["ngayMuon"] = ["stringValue": ""]
                devFields["ngayHenTra"] = ["stringValue": ""]
                updateMasks.append(contentsOf: ["donViMuon", "phongBanMuon", "nguoiMuon", "ngayMuon", "ngayHenTra"])
            }

            let isAllocAction = upper.contains("CẤP PHÁT")
            if isAllocAction {
                devFields["nguonGoc"] = ["stringValue": DeviceOriginConstants.originDept]
                updateMasks.append("nguonGoc")
            }

            let maskQuery = updateMasks.map { "updateMask.fieldPaths=\($0)" }.joined(separator: "&")
            let devUrlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/devices/\(deviceId)?\(maskQuery)"
            if let devUrl = URL(string: devUrlStr) {
                var devReq = URLRequest(url: devUrl)
                devReq.httpMethod = "PATCH"
                devReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
                devReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
                devReq.httpBody = try? JSONSerialization.data(withJSONObject: ["fields": devFields])
                _ = await DatabaseHelper.executeSafeRequest(devReq)
            }

            self.successMessage = "Đã cập nhật trạng thái: \(newStatus) (\(finalMoTa))"
            self.isLoading = false
            self.fetchDevices()
        }
    }

    public func returnBorrowedDevice(deviceId: String) {
        handleScanAndUpdateStatus(
            deviceId: deviceId,
            moTaInput: "ĐÃ TRẢ - Thu hồi thiết bị về kho"
        )
    }

    public func updateDeviceInfo(oldId: String, newTen: String, newId: String, newNguonGoc: String? = nil, newSerialNumber: String? = nil) {
        let cleanOldId = oldId.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanNewId = newId.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTen = newTen.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleanOldId.isEmpty && !cleanNewId.isEmpty && !cleanTen.isEmpty else { return }

        isLoading = true
        Task {
            let now = Int64(Date().timeIntervalSince1970 * 1000)
            if cleanOldId == cleanNewId {
                var updateMasks = ["ten", "tenThietBi", "name", "updatedAt", "ngayCapNhat"]
                var bodyFields: [String: Any] = [
                    "ten": ["stringValue": cleanTen],
                    "tenThietBi": ["stringValue": cleanTen],
                    "name": ["stringValue": cleanTen],
                    "updatedAt": ["integerValue": "\(now)"],
                    "ngayCapNhat": ["integerValue": "\(now)"]
                ]
                if let sn = newSerialNumber {
                    updateMasks.append("serialNumber")
                    bodyFields["serialNumber"] = ["stringValue": sn.trimmingCharacters(in: .whitespacesAndNewlines)]
                }
                if let org = newNguonGoc, !org.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    updateMasks.append("nguonGoc")
                    bodyFields["nguonGoc"] = ["stringValue": org.trimmingCharacters(in: .whitespacesAndNewlines)]
                }
                let maskQuery = updateMasks.map { "updateMask.fieldPaths=\($0)" }.joined(separator: "&")
                let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/devices/\(cleanOldId)?\(maskQuery)"
                if let url = URL(string: urlStr) {
                    var req = URLRequest(url: url)
                    req.httpMethod = "PATCH"
                    req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
                    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    req.httpBody = try? JSONSerialization.data(withJSONObject: ["fields": bodyFields])
                    _ = await DatabaseHelper.executeSafeRequest(req)
                }
            } else {
                // Fetch old doc
                if let oldDev = await getDeviceById(cleanOldId) {
                    let newUrlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/devices/\(cleanNewId)"
                    if let newUrl = URL(string: newUrlStr) {
                        var req = URLRequest(url: newUrl)
                        req.httpMethod = "PATCH"
                        req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
                        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

                        var fields: [String: Any] = [
                            "id": ["stringValue": cleanNewId],
                            "ten": ["stringValue": cleanTen],
                            "tenThietBi": ["stringValue": cleanTen],
                            "name": ["stringValue": cleanTen],
                            "serialNumber": ["stringValue": newSerialNumber?.trimmingCharacters(in: .whitespacesAndNewlines) ?? oldDev.serialNumber ?? ""],
                            "tenDonVi": ["stringValue": oldDev.tenDonVi],
                            "trangThai": ["stringValue": oldDev.trangThai],
                            "createdAt": ["integerValue": "\(oldDev.createdAt)"],
                            "updatedAt": ["integerValue": "\(now)"],
                            "ngayCapNhat": ["integerValue": "\(now)"],
                            "companyId": ["stringValue": companyId],
                            "nguonGoc": ["stringValue": newNguonGoc ?? oldDev.nguonGoc ?? DeviceOriginConstants.originDept]
                        ]
                        if let pb = oldDev.phongBan { fields["phongBan"] = ["stringValue": pb] }
                        if let l = oldDev.loai { fields["loai"] = ["stringValue": l] }
                        if let r = oldDev.role { fields["role"] = ["stringValue": r] }
                        if let m = oldDev.moTa { fields["moTa"] = ["stringValue": m] }

                        req.httpBody = try? JSONSerialization.data(withJSONObject: ["fields": fields])
                        _ = await DatabaseHelper.executeSafeRequest(req)

                        // Delete old doc
                        let delUrlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(companyId)/devices/\(cleanOldId)"
                        if let delUrl = URL(string: delUrlStr) {
                            var delReq = URLRequest(url: delUrl)
                            delReq.httpMethod = "DELETE"
                            delReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
                            _ = await DatabaseHelper.executeSafeRequest(delReq)
                        }
                    }
                }
            }
            self.successMessage = "Cập nhật thiết bị thành công"
            self.isLoading = false
            self.fetchDevices()
        }
    }

    public func updateDeviceStatus(deviceId: String, newStatus: String) {
        handleScanAndUpdateStatus(deviceId: deviceId, moTaInput: "\(newStatus) - Cập nhật trạng thái")
    }

    public func deleteDevice(deviceId: String) {
        guard user.isAdmin || user.isSuperAdmin else { return }
        isLoading = true
        Task {
            let comp = companyId.isEmpty ? "SGCOOP" : companyId.uppercased()
            let base = ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let encodedId = deviceId.trimmingCharacters(in: .whitespacesAndNewlines)
                .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? deviceId
            var deletedViaApi = false
            if let apiUrl = URL(string: "\(base)/api/companies/\(comp)/devices/\(encodedId)") {
                var apiReq = URLRequest(url: apiUrl)
                apiReq.httpMethod = "DELETE"
                apiReq.setValue("application/json", forHTTPHeaderField: "Accept")
                if !idToken.isEmpty { apiReq.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
                if let (_, resp) = await DatabaseHelper.executeSafeRequest(apiReq), (200...299).contains(resp.statusCode) {
                    deletedViaApi = true
                }
            }
            if !deletedViaApi {
                let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/devices/\(encodedId)"
                if let url = URL(string: urlStr) {
                    var request = URLRequest(url: url)
                    request.httpMethod = "DELETE"
                    if !idToken.isEmpty { request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
                    _ = await DatabaseHelper.executeSafeRequest(request)
                }
            }
            self.successMessage = "Đã xóa thiết bị \(deviceId)"
            self.fetchDevices()
        }
    }
}

extension String {
    public func ifEmpty(_ fallback: String) -> String {
        return self.isEmpty ? fallback : self
    }
}
