import Foundation

// MARK: - SHIFT CODE (MÃ CA LÀM VIỆC CHUẨN)
public struct ShiftCode {
    public static let sang = "S"          // Sáng
    public static let chieu = "C"         // Chiều
    public static let nghiCa = "NC"       // Nghỉ ca
    public static let congTac = "CT"      // Công tác / Kiểm kê
    public static let phep = "P"          // Nghỉ phép
    public static let hanhChanh = "HC"    // Hành chánh
    public static let sangT7 = "T7"       // Sáng Thứ 7 (tới 12h trưa)
    public static let truc = "TR"         // Trực hỗ trợ
    public static let hop = "H"           // Hội họp / Đào tạo
    public static let nghiMat = "NM"      // Nghỉ mát
    public static let nghiLe = "NL"       // Nghỉ lễ

    // Uppercase aliases
    public static let SANG = sang
    public static let CHIEU = chieu
    public static let NGHI_CA = nghiCa
    public static let CONG_TAC = congTac
    public static let PHEP = phep
    public static let HANH_CHANH = hanhChanh
    public static let SANG_T7 = sangT7
    public static let TRUC = truc
    public static let HOP = hop
    public static let NGHI_MAT = nghiMat
    public static let NGHI_LE = nghiLe

    public static let allCodes: [String] = [
        sang, chieu, nghiCa, congTac, phep, hanhChanh, sangT7, truc, hop, nghiMat, nghiLe
    ]

    public static func label(_ code: String) -> String {
        label(for: code)
    }

    public static func label(for code: String) -> String {
        switch code.uppercased() {
        case sang: return "Ca 1 (Sáng)"
        case chieu: return "Ca 2 (Chiều)"
        case nghiCa: return "Nghỉ ca"
        case congTac: return "Công tác"
        case phep: return "Nghỉ phép"
        case hanhChanh: return "Hành chính"
        case sangT7: return "Sáng T7"
        case truc: return "Ca 3 (Trực đêm)"
        case hop: return "Hội họp"
        case nghiMat: return "Nghỉ mát"
        case nghiLe: return "Nghỉ lễ"
        default: return code
        }
    }
}

// MARK: - SHIFT ENTRY (DÒNG LỊCH CA CỦA NHÂN VIÊN)
public struct ShiftEntry: Identifiable, Codable, Hashable {
    public var id: String { employeeId }
    public var employeeId: String
    public var employeeName: String
    public var days: [String: String] // "mon" -> "S", "tue" -> "C", etc.
    public var onsiteUnits: [String: String] // "2026-12-19" -> "161 - Co.opmart Xa Lộ Hà Nội"
    public var maKhuVuc: String
    public var donVi: String
    public var employeeEmail: String

    public init(
        employeeId: String = "",
        employeeName: String = "",
        days: [String: String] = [:],
        onsiteUnits: [String: String] = [:],
        maKhuVuc: String = "",
        donVi: String = "",
        employeeEmail: String = ""
    ) {
        self.employeeId = employeeId
        self.employeeName = employeeName
        self.days = days
        self.onsiteUnits = onsiteUnits
        self.maKhuVuc = maKhuVuc
        self.donVi = donVi
        self.employeeEmail = employeeEmail
    }
}

// MARK: - SHIFT SCHEDULE (BẢNG LỊCH CA TUẦN)
public struct ShiftSchedule: Identifiable, Codable, Hashable {
    public var id: String            // weekId: "2026-W37"
    public var companyId: String
    public var weekStart: Int64       // Timestamp Thứ 2 đầu tuần
    public var updatedBy: String
    public var updatedAt: Int64
    public var entries: [ShiftEntry]

    public init(
        id: String = "",
        companyId: String = "",
        weekStart: Int64 = 0,
        updatedBy: String = "",
        updatedAt: Int64 = 0,
        entries: [ShiftEntry] = []
    ) {
        self.id = id
        self.companyId = companyId
        self.weekStart = weekStart
        self.updatedBy = updatedBy
        self.updatedAt = updatedAt
        self.entries = entries
    }
}
