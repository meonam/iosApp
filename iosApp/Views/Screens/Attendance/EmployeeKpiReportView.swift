import SwiftUI
import UIKit

// MARK: - 21-INDICATOR EMPLOYEE KPI ROW (ĐỒNG BỘ 1:1 VỚI WEB kpiCalculator.ts & ANDROID EmployeeKpiReportScreen.kt)
public struct EmployeeKpiRow: Identifiable {
    public var id: String { email.isEmpty ? "\(stt)_\(employeeName)" : email }
    public var stt: Int = 1
    public var employeeId: String = ""
    public var employeeName: String = ""
    public var email: String = ""
    public var phone: String = ""
    public var donVi: String = ""
    public var maKhuVuc: String = ""
    public var departmentName: String = ""
    public var totalTickets: Int = 0
    public var p1OnTimeCount: Int = 0
    public var p1OnTimeRate: Double = 100.0
    public var p2OnTimeCount: Int = 0
    public var p2OnTimeRate: Double = 100.0
    public var p3Rate: Double = 100.0
    public var p4Rate: Double = 100.0
    public var p3FaultCount: Int = 0
    public var p4FaultCount: Int = 0
    public var teamP3FaultCount: Int = 0
    public var teamP4FaultCount: Int = 0
    public var isTeamLeader: Bool = false
    public var completedTickets: Int = 0
    public var csatRatedCount: Int = 0
    public var csatRatedRate: Double = 0.0
    public var csatAvgScore: Double = 5.0
    public var csatSatisfactionRate: Double = 100.0
    public var actualWorkDays: Int = 0
    public var lateCount: Int = 0
    public var earlyLeaveCount: Int = 0
    public var offlineViolationsCount: Int = 0
    public var effectiveViolationsCount: Int = 0
    public var isExempted: Bool = false
    public var onsiteTripsCount: Int = 0
    public var totalDistanceKm: Double = 0.0
    public var totalExpenseAmount: Double = 0.0
    public var totalKpiScore: Double = 0.0
    public var ratingRank: String = "Chưa phát sinh ca"
    public var roleGroup: String = "TECHNICIAN" // "TECHNICIAN" | "SPECIALIST"
    public var hardwareCount: Int = 0
    public var softwareCount: Int = 0
    public var networkCount: Int = 0
    public var otherCount: Int = 0
}

private struct KpiUserEntry {
    let email: String
    let fullName: String
    let role: String
    let phone: String
    let maNhanVien: String
    let donVi: String
    let maKhuVuc: String
    let departmentId: String
    let departmentName: String
    let toNghiepVu: String
    let isExemptedForMonth: Bool
}

public struct EmployeeKpiReportView: View {
    @ObservedObject var authViewModel: AuthViewModel
    var onBack: () -> Void

    @State private var periodType: String = "MONTH" // MONTH | QUARTER | YEAR
    @State private var selectedMonth: String = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        f.dateFormat = "yyyy-MM"
        return f.string(from: Date())
    }()
    @State private var selectedYear: Int = Calendar.current.component(.year, from: Date())
    @State private var selectedQuarter: Int = ((Calendar.current.component(.month, from: Date()) - 1) / 3) + 1

    private var kpiYearOptions: [Int] {
        let cy = Calendar.current.component(.year, from: Date())
        return (0..<4).map { cy - $0 }
    }

    private func formatVnMonth(_ ym: String) -> String {
        let parts = ym.split(separator: "-")
        if parts.count == 2 { return "\(parts[1])/\(parts[0])" }
        return ym
    }

    private var kpiPeriodDisplayLabel: String {
        switch periodType {
        case "QUARTER": return "Quý \(selectedQuarter)/\(selectedYear)"
        case "YEAR": return "Năm \(selectedYear)"
        default: return "Tháng \(formatVnMonth(selectedMonth))"
        }
    }

    private var kpiPeriodFileToken: String {
        switch periodType {
        case "QUARTER": return "\(selectedYear)-Q\(selectedQuarter)"
        case "YEAR": return "\(selectedYear)"
        default: return selectedMonth
        }
    }

    @State private var isLoading: Bool = true
    @State private var isLockedSnapshot: Bool = false
    @State private var lockedByName: String = ""
    @State private var enableSpecialistKpi: Bool = false
    @State private var items: [EmployeeKpiRow] = []

    @State private var searchQuery: String = ""
    @State private var roleFilter: String = "ALL" // ALL | TECHNICIAN | SPECIALIST
    @State private var expandedEmail: String? = nil

    private let monthOptions: [String] = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = cal
        f.timeZone = cal.timeZone
        f.dateFormat = "yyyy-MM"
        let now = Date()
        return (0..<12).compactMap { offset in
            cal.date(byAdding: .month, value: -offset, to: now).map { f.string(from: $0) }
        }
    }()

    private var currentUser: User {
        authViewModel.currentUser ?? User(email: authViewModel.email, companyId: authViewModel.currentCompanyId)
    }

    private var cleanCompanyId: String {
        let raw = (authViewModel.currentCompanyId.isEmpty ? currentUser.companyId : authViewModel.currentCompanyId)
            .trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return raw.isEmpty ? "SGCOOP" : raw
    }

    private var cleanEmail: String {
        currentUser.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var canViewAll: Bool {
        currentUser.isAdmin || currentUser.isSuperAdmin || currentUser.isHelpDesk || currentUser.isManager || currentUser.isClusterLeader
    }

    private var canAccess: Bool {
        canViewAll || currentUser.isTechnician || currentUser.isSpecialist
    }

    private var visibleItems: [EmployeeKpiRow] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return items.filter { row in
            let matchScope = canViewAll ? true : (row.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == cleanEmail)
            let matchRole = roleFilter == "ALL" || row.roleGroup == roleFilter
            let matchSearch = q.isEmpty ||
                row.employeeName.lowercased().contains(q) ||
                row.email.lowercased().contains(q) ||
                row.employeeId.lowercased().contains(q) ||
                row.departmentName.lowercased().contains(q)
            return matchScope && matchRole && matchSearch
        }
    }

    private var totalTicketsSum: Int { visibleItems.reduce(0) { $0 + $1.totalTickets } }
    private var weightedP1: Double {
        guard totalTicketsSum > 0 else { return 100.0 }
        let p1 = visibleItems.reduce(0) { $0 + $1.p1OnTimeCount }
        return Double(p1) * 100.0 / Double(totalTicketsSum)
    }
    private var weightedP2: Double {
        guard totalTicketsSum > 0 else { return 100.0 }
        let p2 = visibleItems.reduce(0) { $0 + $1.p2OnTimeCount }
        return Double(p2) * 100.0 / Double(totalTicketsSum)
    }
    private var weightedCsat: Double {
        let rated = visibleItems.reduce(0) { $0 + $1.csatRatedCount }
        guard rated > 0 else { return 5.0 }
        let sum = visibleItems.reduce(0.0) { $0 + ($1.csatAvgScore * Double($1.csatRatedCount)) }
        return sum / Double(rated)
    }
    private var totalKmSum: Double { visibleItems.reduce(0.0) { $0 + $1.totalDistanceKm } }
    private var totalExpenseSum: Double { visibleItems.reduce(0.0) { $0 + $1.totalExpenseAmount } }

    public init(authViewModel: AuthViewModel, onBack: @escaping () -> Void) {
        self.authViewModel = authViewModel
        self.onBack = onBack
    }

    public var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.appBackground.ignoresSafeArea()

                VStack(spacing: 0) {
                    // Top Bar
                    VStack(spacing: 0) {
                        Color.clear.frame(height: SafeAreaHelper.top(geometry))
                        HStack(spacing: 10) {
                            Button(action: onBack) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(width: 40, height: 40)
                            }
                            Menu {
                                Section("Chế độ kỳ báo cáo") {
                                    Button("Theo Tháng") {
                                        periodType = "MONTH"
                                        Task { await loadMonthlyKpi() }
                                    }
                                    Button("Theo Quý (3 Tháng)") {
                                        periodType = "QUARTER"
                                        Task { await loadMonthlyKpi() }
                                    }
                                    Button("Cả Năm (12 Tháng)") {
                                        periodType = "YEAR"
                                        Task { await loadMonthlyKpi() }
                                    }
                                }
                                Section("Chọn kỳ chi tiết") {
                                    if periodType == "MONTH" {
                                        ForEach(monthOptions, id: \.self) { m in
                                            Button("Tháng \(formatVnMonth(m))") {
                                                selectedMonth = m
                                                Task { await loadMonthlyKpi() }
                                            }
                                        }
                                    } else if periodType == "QUARTER" {
                                        ForEach(kpiYearOptions, id: \.self) { yr in
                                            ForEach([4, 3, 2, 1], id: \.self) { q in
                                                Button("Quý \(q)/\(yr)") {
                                                    selectedYear = yr
                                                    selectedQuarter = q
                                                    Task { await loadMonthlyKpi() }
                                                }
                                            }
                                        }
                                    } else {
                                        ForEach(kpiYearOptions, id: \.self) { yr in
                                            Button("Năm \(yr)") {
                                                selectedYear = yr
                                                Task { await loadMonthlyKpi() }
                                            }
                                        }
                                    }
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(canViewAll ? "Báo Cáo KPI 21 Chỉ Số" : "KPI Cá Nhân (21 Chỉ Số)")
                                        .font(.system(size: 15.5, weight: .bold))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    HStack(spacing: 4) {
                                        Text("Kỳ: \(kpiPeriodDisplayLabel)")
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundColor(Color(hex: "#FDE68A"))
                                        Image(systemName: "chevron.down")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundColor(.white.opacity(0.9))
                                    }
                                }
                            }
                            Spacer()
                            if canAccess {
                                Button(action: { Task { await loadMonthlyKpi() } }) {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundColor(.white)
                                        .frame(width: 36, height: 36)
                                }
                                Button(action: exportCsv) {
                                    Image(systemName: "square.and.arrow.up")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundColor(.white)
                                        .frame(width: 36, height: 36)
                                }
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                    }
                    .background(Color.appTopBarColor)

                    if !canAccess {
                        VStack(spacing: 14) {
                            Spacer()
                            Image(systemName: "lock.shield.fill")
                                .font(.system(size: 50))
                                .foregroundColor(Color(hex: "#E11D48"))
                            Text("Truy cập bị giới hạn")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundColor(Color.appSecondaryDarkBlue)
                            Text("Báo cáo KPI Tổng hợp 21 chỉ số chỉ dành cho Ban Quản trị, HelpDesk, Quản lý phòng, Kỹ thuật viên và Chuyên viên.")
                                .font(.system(size: 13))
                                .foregroundColor(Color.appTextSecondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 28)
                            Button(action: onBack) {
                                Text("Quay lại")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 24)
                                    .padding(.vertical, 10)
                                    .background(Color.appPrimaryPink)
                                    .cornerRadius(8)
                            }
                            Spacer()
                        }
                    } else if isLoading {
                        Spacer()
                        ProgressView("Đang tổng hợp 21 chỉ số KPI kỳ \(kpiPeriodDisplayLabel)...")
                            .progressViewStyle(CircularProgressViewStyle(tint: Color.appPrimaryPink))
                        Spacer()
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 10) {
                                // Snapshot / Live Banner
                                HStack(spacing: 8) {
                                    Image(systemName: isLockedSnapshot ? "lock.fill" : "chart.line.uptrend.xyaxis")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundColor(isLockedSnapshot ? Color(hex: "#047857") : Color(hex: "#1D4ED8"))
                                    Text(isLockedSnapshot
                                         ? "Bản ghi ĐÃ CHỐT SỔ kỳ \(kpiPeriodDisplayLabel) (\(lockedByName))"
                                         : "Dữ liệu Live kỳ \(kpiPeriodDisplayLabel) • P1 20% + P2 40% + CSAT 20% + P3 10% + P4 10%")
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundColor(isLockedSnapshot ? Color(hex: "#065F46") : Color(hex: "#1E40AF"))
                                    Spacer()
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(isLockedSnapshot ? Color(hex: "#ECFDF5") : Color(hex: "#EFF6FF"))
                                .cornerRadius(10)
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(isLockedSnapshot ? Color(hex: "#6EE7B7") : Color(hex: "#BFDBFE"), lineWidth: 1))

                                // 6 Summary KPI Cards
                                VStack(spacing: 8) {
                                    HStack(spacing: 8) {
                                        miniStatCard(label: "Nhân sự / Phiếu", value: "\(visibleItems.count) / \(totalTicketsSum)", accent: Color(hex: "#2563EB"))
                                        miniStatCard(label: "SLA P1 (30p)", value: String(format: "%.1f%%", weightedP1), accent: Color(hex: "#0891B2"))
                                        miniStatCard(label: "SLA P2 (Xử lý)", value: String(format: "%.1f%%", weightedP2), accent: Color(hex: "#059669"))
                                    }
                                    HStack(spacing: 8) {
                                        miniStatCard(label: "CSAT TB", value: String(format: "%.2f ★", weightedCsat), accent: Color(hex: "#D97706"))
                                        miniStatCard(label: "Quãng đường", value: String(format: "%.1f km", totalKmSum), accent: Color(hex: "#7C3AED"))
                                        miniStatCard(label: "Công tác phí", value: formatCurrency(totalExpenseSum), accent: Color.appPrimaryPink)
                                    }
                                    HStack {
                                        let hwSum = visibleItems.reduce(0) { $0 + $1.hardwareCount }
                                        let swSum = visibleItems.reduce(0) { $0 + $1.softwareCount }
                                        let netSum = visibleItems.reduce(0) { $0 + $1.networkCount }
                                        let othSum = visibleItems.reduce(0) { $0 + $1.otherCount }
                                        Text("🖥️ P.cứng: \(hwSum)").font(.system(size: 11, weight: .bold)).foregroundColor(Color(hex: "#0284C7"))
                                        Spacer()
                                        Text("💾 P.mềm: \(swSum)").font(.system(size: 11, weight: .bold)).foregroundColor(Color(hex: "#7C3AED"))
                                        Spacer()
                                        Text("🌐 Mạng: \(netSum)").font(.system(size: 11, weight: .bold)).foregroundColor(Color(hex: "#D97706"))
                                        Spacer()
                                        Text("➕ Khác: \(othSum)").font(.system(size: 11, weight: .bold)).foregroundColor(Color.appTextSecondary)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(Color.appSurface)
                                    .cornerRadius(10)
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.appCardBorder, lineWidth: 1))
                                }

                                // Search & Role Filter for Admin/HelpDesk/Manager
                                if canViewAll {
                                    HStack(spacing: 8) {
                                        Image(systemName: "magnifyingglass")
                                            .foregroundColor(.gray)
                                        TextField("Tìm theo tên, mã NV, email, phòng ban...", text: $searchQuery)
                                            .font(.system(size: 13))
                                        if !searchQuery.isEmpty {
                                            Button(action: { searchQuery = "" }) {
                                                Image(systemName: "xmark.circle.fill").foregroundColor(.gray)
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 9)
                                    .background(Color.appSurface)
                                    .cornerRadius(10)
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.appCardBorder, lineWidth: 1))

                                    if enableSpecialistKpi {
                                        HStack(spacing: 8) {
                                            roleChip(code: "ALL", label: "Tất cả")
                                            roleChip(code: "TECHNICIAN", label: "KTV Đơn vị")
                                            roleChip(code: "SPECIALIST", label: "Chuyên viên")
                                            Spacer()
                                        }
                                    }
                                }

                                if visibleItems.isEmpty {
                                    VStack(spacing: 8) {
                                        Image(systemName: "chart.bar.doc.horizontal")
                                            .font(.system(size: 36))
                                            .foregroundColor(.gray)
                                        Text("Chưa có dữ liệu KPI kỳ \(kpiPeriodDisplayLabel)")
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundColor(Color.appSecondaryDarkBlue)
                                        Text("Vui lòng chọn tháng khác hoặc kiểm tra dữ liệu nhân sự.")
                                            .font(.system(size: 12))
                                            .foregroundColor(Color.appTextSecondary)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(28)
                                    .background(Color.appSurface)
                                    .cornerRadius(12)
                                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.appCardBorder, lineWidth: 1))
                                } else {
                                    ForEach(visibleItems) { row in
                                        kpiRowCard(row)
                                    }
                                }
                            }
                            .padding(12)
                        }
                    }
                }
            }
            .ignoresSafeArea(edges: .top)
            .onAppear {
                if canAccess {
                    Task { await loadMonthlyKpi() }
                } else {
                    isLoading = false
                }
            }
        }
    }

    // MARK: - SUBVIEWS
    private func miniStatCard(label: String, value: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(Color.appTextSecondary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.appSurface)
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.appCardBorder, lineWidth: 1))
    }

    private func roleChip(code: String, label: String) -> some View {
        let selected = roleFilter == code
        return Button(action: { roleFilter = code }) {
            Text(label)
                .font(.system(size: 12, weight: selected ? .bold : .medium))
                .foregroundColor(selected ? .white : Color.appTextPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(selected ? Color.appPrimaryPink : Color.appSurface)
                .cornerRadius(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected ? Color.appPrimaryPink : Color.appCardBorder, lineWidth: 1))
        }
    }

    private func rankColors(_ rank: String) -> (Color, Color) {
        if rank.localizedCaseInsensitiveContains("Blacklist") { return (Color(hex: "#FEE2E2"), Color(hex: "#DC2626")) }
        if rank.contains("(A)") { return (Color(hex: "#DCFCE7"), Color(hex: "#15803D")) }
        if rank.contains("(B)") { return (Color(hex: "#DBEAFE"), Color(hex: "#1D4ED8")) }
        if rank.contains("(C)") { return (Color(hex: "#FEF3C7"), Color(hex: "#B45309")) }
        if rank.contains("(D)") { return (Color(hex: "#FFEDD5"), Color(hex: "#C2410C")) }
        return (Color(hex: "#F1F5F9"), Color(hex: "#475569"))
    }

    private func kpiRowCard(_ row: EmployeeKpiRow) -> some View {
        let (rankBg, rankFg) = rankColors(row.ratingRank)
        let isExpanded = expandedEmail == row.email || visibleItems.count == 1
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(Color.appTopBarColor).frame(width: 34, height: 34)
                    Text("#\(row.stt)")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.employeeName)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(Color.appSecondaryDarkBlue)
                        .lineLimit(1)
                    Text("\(row.employeeId.isEmpty ? "NV" : row.employeeId) • \(row.departmentName)")
                        .font(.system(size: 11.5))
                        .foregroundColor(Color.appTextSecondary)
                        .lineLimit(1)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text(String(format: "%.1f%%", row.totalKpiScore))
                        .font(.system(size: 16, weight: .heavy))
                        .foregroundColor(rankFg)
                    Text(row.ratingRank)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(rankFg)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(rankBg)
                        .cornerRadius(6)
                }
            }

            HStack {
                Text("Phiếu: \(row.completedTickets)/\(row.totalTickets)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(Color.appTextPrimary)
                Spacer()
                Text(String(format: "P1: %.1f%%", row.p1OnTimeRate))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Color(hex: "#0891B2"))
                Spacer()
                Text(String(format: "P2: %.1f%%", row.p2OnTimeRate))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Color(hex: "#059669"))
                Spacer()
                Text(String(format: "CSAT: %.2f★", row.csatAvgScore))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Color(hex: "#D97706"))
                Spacer()
                Text("Công: \(row.actualWorkDays)d")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(Color.appSecondaryDarkBlue)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color(hex: "#F8FAFC"))
            .cornerRadius(8)

            if isExpanded {
                VStack(alignment: .leading, spacing: 5) {
                    Divider()
                    detailTitle("1. Thông tin nhân sự")
                    detailRow("Mã NV / Nhóm", "\(row.employeeId) (\(row.roleGroup == "SPECIALIST" ? "Chuyên viên" : "KTV"))")
                    detailRow("Email / SĐT", row.phone.isEmpty ? row.email : "\(row.email) • \(row.phone)")
                    detailRow("Đơn vị / Khu vực", "\(row.donVi) • \(row.maKhuVuc)")

                    detailTitle("2. Ticket & SLA (P1 20% + P2 theo bậc 40%)")
                    detailRow("Tổng phiếu / Hoàn thành", "\(row.totalTickets) phiếu (Hoàn thành: \(row.completedTickets))")
                    detailRow("Phân loại sự cố", "P.cứng: \(row.hardwareCount) • P.mềm: \(row.softwareCount) • Mạng: \(row.networkCount) • Khác: \(row.otherCount)")
                    detailRow("SLA Tiếp nhận P1 (≤30p • 20%)", "\(row.p1OnTimeCount)/\(row.totalTickets) (\(String(format: "%.1f%%", row.p1OnTimeRate)))")
                    detailRow("SLA Xử lý P2 (1/0.5/0.25/0 • 40%)", "\(row.p2OnTimeCount)/\(row.totalTickets) (\(String(format: "%.1f%%", row.p2OnTimeRate)))")

                    detailTitle("3. Chất lượng CSAT (20%)")
                    detailRow("Lượt đánh giá", "\(row.csatRatedCount) phiếu (\(String(format: "%.1f%%", row.csatRatedRate)))")
                    detailRow("Điểm sao TB / Hài lòng", String(format: "%.2f ★ (%.1f%%)", row.csatAvgScore, row.csatSatisfactionRate))

                    detailTitle("4. Quản trị Mạng P3 (10%) & Thiết bị P4 (10%)")
                    detailRow("P3 Hệ thống Mạng (10%)", String(format: "%.1f%% (Lỗi cá nhân: %d%@)", row.p3Rate, row.p3FaultCount, row.isTeamLeader ? " • Nhóm: \(row.teamP3FaultCount)" : ""))
                    detailRow("P4 Thiết bị / Vi tính (10%)", String(format: "%.1f%% (Lỗi cá nhân: %d%@)", row.p4Rate, row.p4FaultCount, row.isTeamLeader ? " • Nhóm: \(row.teamP4FaultCount)" : ""))
                    if row.isTeamLeader {
                        detailRow("Tỷ trọng Trưởng cụm / Nhóm", "60% cá nhân + 40% cụm/nhóm")
                    }

                    detailTitle("5. Chấm công & Công tác phí (Tham chiếu)")
                    detailRow("Ngày công / Đi muộn / Về sớm", "\(row.actualWorkDays) ngày • Muộn: \(row.lateCount) • Sớm: \(row.earlyLeaveCount)")
                    detailRow("Vi phạm giám sát", row.isExempted ? "\(row.offlineViolationsCount) lần (Đã miễn trừ)" : "\(row.effectiveViolationsCount) lần")
                    detailRow("Chuyến Onsite / Quãng đường", "\(row.onsiteTripsCount) chuyến • \(String(format: "%.1f", row.totalDistanceKm)) km")
                    detailRow("Tổng công tác phí", formatCurrency(row.totalExpenseAmount))
                }
            }
        }
        .padding(12)
        .background(Color.appSurface)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.appCardBorder, lineWidth: 1))
        .onTapGesture {
            expandedEmail = (expandedEmail == row.email) ? nil : row.email
        }
    }

    private func detailTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11.5, weight: .bold))
            .foregroundColor(Color.appPrimaryPink)
            .padding(.top, 4)
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundColor(Color.appTextSecondary)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(Color.appTextPrimary)
                .multilineTextAlignment(.trailing)
        }
    }

    private static let kpiCurrencyFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = "."
        return f
    }()

    private static let vnMonthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        f.dateFormat = "yyyy-MM"
        return f
    }()

    private func formatCurrency(_ value: Double) -> String {
        return "\(Self.kpiCurrencyFormatter.string(from: NSNumber(value: Int64(value.rounded()))) ?? "\(Int64(value))") đ"
    }

    // MARK: - DATA LOADER (SNAPSHOT FIRST -> LIVE 21-INDICATOR CALCULATION)
    private func fetchJson(urlStr: String) async -> [String: Any]? {
        guard let url = URL(string: urlStr) else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        if !authViewModel.currentIdToken.isEmpty {
            req.setValue("Bearer \(authViewModel.currentIdToken)", forHTTPHeaderField: "Authorization")
        }
        guard let (data, resp) = await DatabaseHelper.executeSafeRequest(req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return json
    }

    private func formatVnMonth(_ ms: Int64) -> String {
        return Self.vnMonthFormatter.string(from: Date(timeIntervalSince1970: Double(ms) / 1000.0))
    }

    private func isStaffRole(_ role: String) -> Bool {
        let r = role.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return ["NHÂN VIÊN", "NHAN VIEN", "NHANVIEN", "STAFF", "USER", "EMPLOYEE", "NHAN_VIEN"].contains(r) ||
            r.contains("NHANVIEN") || r.contains("NHÂN VIÊN") || r.contains("STAFF")
    }

    private func isSpecialistEntry(_ u: KpiUserEntry) -> Bool {
        let r = u.role.uppercased()
        if r == "ADMIN" || r == "SUPER_ADMIN" || r == "HELPDESK" || isStaffRole(r) { return false }
        let d = u.departmentId.uppercased()
        let dn = u.departmentName.uppercased()
        return r.contains("CHUYENVIEN") || r.contains("SPECIALIST") || r.contains("CHUYÊN VIÊN") ||
            d.hasPrefix("TO_") || dn.contains("ỨNG DỤNG") || dn.contains("NGHIỆP VỤ") || !u.toNghiepVu.isEmpty
    }

    private func isTechnicianEntry(_ u: KpiUserEntry) -> Bool {
        let r = u.role.uppercased()
        if r == "ADMIN" || r == "SUPER_ADMIN" || r == "HELPDESK" || isStaffRole(r) || isSpecialistEntry(u) { return false }
        let d = u.departmentId.uppercased()
        let dn = u.departmentName.uppercased()
        return r.contains("KYTHUAT") || r.contains("KTV") || r.contains("TECH") ||
            d.contains("KY_THUAT") || dn.contains("KỸ THUẬT") || dn.contains("SỰ CỐ") ||
            u.email.hasPrefix("ktv.") || u.email.contains("ktv@")
    }

    private func loadMonthlyKpi() async {
        await MainActor.run { isLoading = true }
        let comp = cleanCompanyId
        let month = selectedMonth
        let pType = periodType
        let yr = selectedYear
        let qtr = selectedQuarter

        // 0. 100% Server-Driven KPI Report API + UserDefaults JSON Cache khi mất mạng (không tự tính cục bộ)
        let cacheKey = "qltb_report_cache_v1.kpi.\(comp).\(pType).\(month).\(yr).\(qtr)"
        var resolvedJson: [String: Any]? = nil
        var qs = "periodType=\(pType)&year=\(yr)"
        if pType == "MONTH", let encodedMonth = month.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            qs += "&month=\(encodedMonth)"
        } else if pType == "QUARTER" {
            qs += "&quarter=\(qtr)"
        }
        if let serverJson = await fetchJson(urlStr: "\(ServerConfig.serverBaseUrl)/api/companies/\(comp)/reports/kpi?\(qs)"),
           (serverJson["success"] as? Bool) == true {
            resolvedJson = serverJson
            if let data = try? JSONSerialization.data(withJSONObject: serverJson) {
                UserDefaults.standard.set(data, forKey: cacheKey)
            }
        }
        if resolvedJson == nil,
           let cachedData = UserDefaults.standard.data(forKey: cacheKey),
           let cachedJson = try? JSONSerialization.jsonObject(with: cachedData) as? [String: Any] {
            resolvedJson = cachedJson
        }
        if let serverJson = resolvedJson,
           let rawItems = serverJson["items"] as? [[String: Any]] {
            let parsed: [EmployeeKpiRow] = rawItems.enumerated().map { (idx, o) in
                let isSpec = (o["isSpecialist"] as? Bool) ?? false
                let roleGrp = (o["roleGroup"] as? String) ?? (isSpec ? "SPECIALIST" : "TECHNICIAN")
                let vioCount = (o["offlineViolationsCount"] as? NSNumber)?.intValue ?? 0
                return EmployeeKpiRow(
                    stt: (o["stt"] as? NSNumber)?.intValue ?? (idx + 1),
                    employeeId: (o["employeeId"] as? String) ?? "",
                    employeeName: (o["employeeName"] as? String) ?? "",
                    email: (o["email"] as? String) ?? "",
                    phone: (o["phone"] as? String) ?? "",
                    donVi: (o["donVi"] as? String) ?? "",
                    maKhuVuc: (o["maKhuVuc"] as? String) ?? "",
                    departmentName: (o["departmentName"] as? String) ?? "",
                    totalTickets: (o["totalTickets"] as? NSNumber)?.intValue ?? 0,
                    p1OnTimeCount: (o["p1OnTimeCount"] as? NSNumber)?.intValue ?? 0,
                    p1OnTimeRate: (o["p1OnTimeRate"] as? NSNumber)?.doubleValue ?? 100.0,
                    p2OnTimeCount: (o["p2OnTimeCount"] as? NSNumber)?.intValue ?? 0,
                    p2OnTimeRate: (o["p2OnTimeRate"] as? NSNumber)?.doubleValue ?? 100.0,
                    p3Rate: (o["p3Rate"] as? NSNumber)?.doubleValue ?? 100.0,
                    p4Rate: (o["p4Rate"] as? NSNumber)?.doubleValue ?? 100.0,
                    p3FaultCount: (o["p3FaultCount"] as? NSNumber)?.intValue ?? 0,
                    p4FaultCount: (o["p4FaultCount"] as? NSNumber)?.intValue ?? 0,
                    teamP3FaultCount: (o["teamP3FaultCount"] as? NSNumber)?.intValue ?? 0,
                    teamP4FaultCount: (o["teamP4FaultCount"] as? NSNumber)?.intValue ?? 0,
                    isTeamLeader: (o["isTeamLeader"] as? Bool) ?? false,
                    completedTickets: (o["completedTickets"] as? NSNumber)?.intValue ?? 0,
                    csatRatedCount: (o["csatRatedCount"] as? NSNumber)?.intValue ?? 0,
                    csatRatedRate: (o["csatRatedRate"] as? NSNumber)?.doubleValue ?? 0.0,
                    csatAvgScore: (o["csatAvgScore"] as? NSNumber)?.doubleValue ?? 5.0,
                    csatSatisfactionRate: (o["csatSatisfactionRate"] as? NSNumber)?.doubleValue ?? 100.0,
                    actualWorkDays: (o["actualWorkDays"] as? NSNumber)?.intValue ?? 0,
                    lateCount: (o["lateCount"] as? NSNumber)?.intValue ?? 0,
                    earlyLeaveCount: (o["earlyLeaveCount"] as? NSNumber)?.intValue ?? 0,
                    offlineViolationsCount: vioCount,
                    effectiveViolationsCount: vioCount,
                    isExempted: (o["isExempted"] as? Bool) ?? false,
                    onsiteTripsCount: (o["onsiteTripsCount"] as? NSNumber)?.intValue ?? 0,
                    totalDistanceKm: (o["totalDistanceKm"] as? NSNumber)?.doubleValue ?? 0.0,
                    totalExpenseAmount: (o["totalExpenseAmount"] as? NSNumber)?.doubleValue ?? 0.0,
                    totalKpiScore: (o["totalKpiScore"] as? NSNumber)?.doubleValue ?? 0.0,
                    ratingRank: (o["ratingRank"] as? String) ?? "Chưa phát sinh ca",
                    roleGroup: roleGrp,
                    hardwareCount: (o["hardwareCount"] as? NSNumber)?.intValue ?? 0,
                    softwareCount: (o["softwareCount"] as? NSNumber)?.intValue ?? 0,
                    networkCount: (o["networkCount"] as? NSNumber)?.intValue ?? 0,
                    otherCount: (o["otherCount"] as? NSNumber)?.intValue ?? 0
                )
            }
            let locked = (serverJson["isLockedSnapshot"] as? Bool) ?? false
            let lockedBy = (serverJson["lockedByName"] as? String) ?? (serverJson["lockedBy"] as? String) ?? ""
            let specEnabled = (serverJson["enableSpecialistKpi"] as? Bool) ?? parsed.contains { $0.roleGroup == "SPECIALIST" }
            await MainActor.run {
                self.items = parsed
                self.isLockedSnapshot = locked
                self.lockedByName = lockedBy
                self.enableSpecialistKpi = specEnabled
                self.isLoading = false
            }
            return
        }
        await MainActor.run {
            self.items = []
            self.isLoading = false
        }
        return
    }

    // MARK: - EXPORT UTF-8 BOM CSV
    private func exportCsv() {
        guard !visibleItems.isEmpty else { return }
        func esc(_ s: String) -> String { "\"\(s.replacingOccurrences(of: "\"", with: "\"\""))\"" }
        var csv = "\u{FEFF}STT,Mã NV,Họ và tên,Email,Đơn vị,Khu vực,Phòng ban,Nhóm vai trò,Tổng phiếu,Phần cứng,Phần mềm,Mạng,Khác,Hoàn thành,P1 đúng hạn,Tỷ lệ P1 (%),P2 đúng hạn,Tỷ lệ P2 (%),P3 Mạng (%),P4 Thiết bị (%),Phiếu đánh giá,Tỷ lệ đánh giá (%),CSAT TB (sao),Hài lòng (%),Ngày công,Đi muộn,Về sớm,Vi phạm,Số chuyến Onsite,Quãng đường (km),Công tác phí (VNĐ),Điểm KPI (%),Xếp loại\n"
        for (idx, it) in visibleItems.enumerated() {
            csv += [
                "\(idx + 1)",
                esc(it.employeeId),
                esc(it.employeeName),
                esc(it.email),
                esc(it.donVi),
                esc(it.maKhuVuc),
                esc(it.departmentName),
                esc(it.roleGroup == "SPECIALIST" ? "Chuyên viên" : (it.isTeamLeader ? "Trưởng cụm/nhóm" : "KTV")),
                "\(it.totalTickets)",
                "\(it.hardwareCount)",
                "\(it.softwareCount)",
                "\(it.networkCount)",
                "\(it.otherCount)",
                "\(it.completedTickets)",
                "\(it.p1OnTimeCount)",
                String(format: "%.1f", it.p1OnTimeRate),
                "\(it.p2OnTimeCount)",
                String(format: "%.1f", it.p2OnTimeRate),
                String(format: "%.1f", it.p3Rate),
                String(format: "%.1f", it.p4Rate),
                "\(it.csatRatedCount)",
                String(format: "%.1f", it.csatRatedRate),
                String(format: "%.2f", it.csatAvgScore),
                String(format: "%.1f", it.csatSatisfactionRate),
                "\(it.actualWorkDays)",
                "\(it.lateCount)",
                "\(it.earlyLeaveCount)",
                "\(it.effectiveViolationsCount)",
                "\(it.onsiteTripsCount)",
                String(format: "%.1f", it.totalDistanceKm),
                "\(Int64(it.totalExpenseAmount.rounded()))",
                String(format: "%.1f", it.totalKpiScore),
                esc(it.ratingRank)
            ].joined(separator: ",") + "\n"
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("BaoCao_KPI_21ChiSo_\(kpiPeriodFileToken).csv")
        do {
            try csv.write(to: url, atomically: true, encoding: .utf8)
            let av = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            if let ws = UIApplication.shared.connectedScenes.first as? UIWindowScene,
               let rootVC = ws.windows.first?.rootViewController {
                if let pop = av.popoverPresentationController {
                    pop.sourceView = rootVC.view
                    pop.sourceRect = CGRect(x: rootVC.view.bounds.midX, y: rootVC.view.bounds.midY, width: 0, height: 0)
                    pop.permittedArrowDirections = []
                }
                rootVC.present(av, animated: true, completion: nil)
            }
        } catch {}
    }
}
