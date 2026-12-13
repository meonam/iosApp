import Foundation

// MARK: - DEPARTMENT MODEL (PHÒNG BAN - ĐỒNG BỘ 1:1 VỚI DEPARTMENT.KT)
public struct Department: Identifiable, Codable, Hashable {
    public var id: String { departmentId }
    public var departmentId: String
    public var companyId: String
    public var departmentName: String
    public var departmentType: String // IT, EQUIPMENT, UNIT, GENERAL, HELPDESK, INCIDENT_HANDLER, WAREHOUSE
    public var isHelpDesk: Bool
    public var isIncidentHandler: Bool
    public var isWarehouse: Bool
    public var isDeviceManager: Bool
    public var isApplicationSupport: Bool
    public var deviceManagerEmails: [String]
    public var managerEmail: String
    public var managerName: String
    public var hotline: String
    public var location: String
    public var assignedRegionId: String
    public var slaResponseMinutes: Int
    public var slaResolveMinutes: Int
    public var isActive: Bool
    public var parentDepartmentId: String
    public var colorHex: String
    public var khuVucPhuTrach: [String]

    public init(
        departmentId: String = "",
        companyId: String = "",
        departmentName: String = "",
        departmentType: String = "GENERAL",
        isHelpDesk: Bool = false,
        isIncidentHandler: Bool = false,
        isWarehouse: Bool = false,
        isDeviceManager: Bool = false,
        isApplicationSupport: Bool = false,
        deviceManagerEmails: [String] = [],
        managerEmail: String = "",
        managerName: String = "",
        hotline: String = "",
        location: String = "",
        assignedRegionId: String = "",
        slaResponseMinutes: Int = 30,
        slaResolveMinutes: Int = 240,
        isActive: Bool = true,
        parentDepartmentId: String = "",
        colorHex: String = "#3B82F6",
        khuVucPhuTrach: [String] = []
    ) {
        self.departmentId = departmentId
        self.companyId = companyId
        self.departmentName = departmentName
        self.departmentType = departmentType
        self.isHelpDesk = isHelpDesk
        self.isIncidentHandler = isIncidentHandler
        self.isWarehouse = isWarehouse
        self.isDeviceManager = isDeviceManager
        self.isApplicationSupport = isApplicationSupport
        self.deviceManagerEmails = deviceManagerEmails
        self.managerEmail = managerEmail
        self.managerName = managerName
        self.hotline = hotline
        self.location = location
        self.assignedRegionId = assignedRegionId
        self.slaResponseMinutes = slaResponseMinutes
        self.slaResolveMinutes = slaResolveMinutes
        self.isActive = isActive
        self.parentDepartmentId = parentDepartmentId
        self.colorHex = colorHex
        self.khuVucPhuTrach = khuVucPhuTrach
    }
}

// MARK: - DON VI MODEL (ĐƠN VỊ / CHI NHÁNH - ĐỒNG BỘ 1:1 VỚI DONVI.KT)
public struct DonVi: Identifiable, Codable, Hashable {
    public var id: String
    public var tenDonVi: String
    public var maKhuVuc: String
    public var companyId: String

    public init(id: String, tenDonVi: String, maKhuVuc: String = "", companyId: String = "") {
        self.id = id
        self.tenDonVi = tenDonVi
        self.maKhuVuc = maKhuVuc
        self.companyId = companyId
    }
}

// MARK: - KHU VUC MODEL (CỤM / KHU VỰC - ĐỒNG BỘ 1:1 VỚI KHUVUC.KT)
public struct KhuVuc: Identifiable, Codable, Hashable {
    public var id: String { maKhuVuc.isEmpty ? UUID().uuidString : maKhuVuc }
    public var maKhuVuc: String
    public var tenKhuVuc: String
    public var moTa: String
    public var nguoiPhuTrach: String
    public var nguoiPhuTrachEmail: String
    public var sdtLienHe: String
    public var companyId: String
    public var createdAt: Int64

    public init(
        id: String = "",
        maKhuVuc: String,
        tenKhuVuc: String,
        moTa: String = "",
        nguoiPhuTrach: String = "",
        nguoiPhuTrachEmail: String = "",
        sdtLienHe: String = "",
        companyId: String = "",
        createdAt: Int64 = 0
    ) {
        self.maKhuVuc = maKhuVuc
        self.tenKhuVuc = tenKhuVuc
        self.moTa = moTa
        self.nguoiPhuTrach = nguoiPhuTrach
        self.nguoiPhuTrachEmail = nguoiPhuTrachEmail
        self.sdtLienHe = sdtLienHe
        self.companyId = companyId
        self.createdAt = createdAt
    }
}
// MARK: - SPECIALIST TEAM
public struct SpecialistTeam: Identifiable, Codable, Hashable {
    public var id: String
    public var teamId: String
    public var teamName: String
    public var applications: [String]
    public var description: String
    public var moTa: String
    public var truongTo: String
    public var sdtLienHe: String
    public var companyId: String
    public var updatedAt: Int64

    public init(id: String, teamId: String, teamName: String, applications: [String] = [], description: String = "", moTa: String = "", truongTo: String = "", sdtLienHe: String = "", companyId: String = "", updatedAt: Int64 = 0) {
        self.id = id
        self.teamId = teamId
        self.teamName = teamName
        self.applications = applications
        self.description = description
        self.moTa = moTa
        self.truongTo = truongTo
        self.sdtLienHe = sdtLienHe
        self.companyId = companyId
        self.updatedAt = updatedAt
    }
}

public struct SpecialistAppGroupInfo: Hashable, Codable {
    public var appName: String
    public var memberEmails: [String]
    public var leaderEmail: String

    public init(appName: String, memberEmails: [String] = [], leaderEmail: String = "") {
        self.appName = appName
        self.memberEmails = memberEmails
        self.leaderEmail = leaderEmail
    }
}

// MARK: - SPECIALIST TEAM INFO & DEFAULTS (ĐỒNG BỘ 1:1 VỚI ANDROID SPECIALISTTEAMDEFAULTS)
public struct SpecialistTeamInfo: Identifiable, Hashable, Codable {
    public var teamId: String
    public var teamName: String
    public var applications: [String]
    public var appGroups: [SpecialistAppGroupInfo]
    public var description: String

    public var id: String { teamId }
    public var name: String { teamName }

    public init(teamId: String, teamName: String, applications: [String] = [], appGroups: [SpecialistAppGroupInfo] = [], description: String = "") {
        self.teamId = teamId
        self.teamName = teamName
        self.applications = applications
        self.appGroups = appGroups
        self.description = description
    }
}

public struct SpecialistTeamDefaults {
    // Dữ liệu Tổ nghiệp vụ được đồng bộ hoàn toàn từ Server; không hardcode mảng tĩnh cục bộ
    public static let TEAMS: [SpecialistTeamInfo] = []

    public static let ALL_APPLICATIONS: [String] = []

    public static func getApplicationsForTeam(teamName: String) -> [String] {
        let team = TEAMS.first {
            $0.teamName.caseInsensitiveCompare(teamName) == .orderedSame ||
            $0.teamId.caseInsensitiveCompare(teamName) == .orderedSame
        }
        return team?.applications ?? []
    }

    public static func findTeamForApplication(app: String) -> SpecialistTeamInfo? {
        return TEAMS.first { team in
            team.applications.contains { $0.caseInsensitiveCompare(app) == .orderedSame }
        }
    }

    public static func resolveTeamDisplayName(_ raw: String) -> String {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("(") { t.removeFirst() }
        if t.hasSuffix(")") { t.removeLast() }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)

        let prefixes = ["thuộc Tổ ", "thuộc tổ ", "Thuộc Tổ ", "Tổ ", "tổ ", "thuộc ", "Thuộc "]
        for p in prefixes {
            if t.lowercased().hasPrefix(p.lowercased()) {
                t = String(t.dropFirst(p.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }

        if t.isEmpty || t.caseInsensitiveCompare("thuộc") == .orderedSame || t.caseInsensitiveCompare("Tổ thuộc") == .orderedSame {
            return ""
        }

        if let found = TEAMS.first(where: {
            $0.teamId.caseInsensitiveCompare(t) == .orderedSame ||
            $0.teamName.caseInsensitiveCompare(t) == .orderedSame
        }) {
            return found.teamName
        }

        if t.uppercased().hasPrefix("TO_") {
            return String(t.dropFirst(3)).replacingOccurrences(of: "_", with: " ")
        }

        return t
    }
}

