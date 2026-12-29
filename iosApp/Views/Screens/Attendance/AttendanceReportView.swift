import SwiftUI
import Foundation
import MapKit

// MARK: - ATTENDANCE & EXPENSE REPORT VIEW (ĐỒNG BỘ 1:1 VỚI ANDROID ATTENDANCEREPORTSCREEN.KT & SCREENSHOTS)
public struct AttendanceReportView: View {
    @ObservedObject var authViewModel: AuthViewModel
    var onBack: () -> Void
    var onNavigateToSettings: (() -> Void)? = nil
    @StateObject private var viewModel: AttendanceViewModel

    @State private var showExportDialog: Bool = false
    @State private var rejectTripTarget: TravelExpenseRecord? = nil
    @State private var rejectReasonInput: String = ""
    @State private var showRejectDialog: Bool = false
    @State private var routeTripTarget: TravelExpenseRecord? = nil

    // Bộ lọc xem Chấm công giống Web (chỉ xem): Theo ngày (mặc định Hôm nay cho Quản lý) / Cả tháng + Tìm KTV + Trạng thái
    @State private var attViewByDay: Bool = true
    @State private var attSelectedDate: String = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }()
    @State private var attSearchQuery: String = ""
    @State private var attStatusFilter: String = "ALL"

    private var todayVnIso: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    private func shiftAttDay(_ delta: Int) {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        f.dateFormat = "yyyy-MM-dd"
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        let base = f.date(from: attSelectedDate) ?? Date()
        if let next = cal.date(byAdding: .day, value: delta, to: base) {
            let nextIso = f.string(from: next)
            attSelectedDate = nextIso
            let nextMonth = String(nextIso.prefix(7))
            if nextMonth != viewModel.selectedReportMonth && monthsList.contains(nextMonth) {
                viewModel.selectedReportMonth = nextMonth
                viewModel.fetchMonthlyReport(monthStr: nextMonth)
            }
        }
    }

    private let monthsList: [String] = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        var list: [String] = []
        let sdf = DateFormatter()
        sdf.locale = Locale(identifier: "en_US_POSIX")
        sdf.calendar = Calendar(identifier: .gregorian)
        sdf.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        sdf.dateFormat = "yyyy-MM"
        var cur = Date()
        for _ in 0..<12 {
            list.append(sdf.string(from: cur))
            if let prev = cal.date(byAdding: .month, value: -1, to: cur) {
                cur = prev
            }
        }
        return list
    }()

    public init(authViewModel: AuthViewModel, onBack: @escaping () -> Void, onNavigateToSettings: (() -> Void)? = nil) {
        self.authViewModel = authViewModel
        self.onBack = onBack
        self.onNavigateToSettings = onNavigateToSettings
        let user = authViewModel.currentUser ?? User(email: authViewModel.email, companyId: authViewModel.currentCompanyId.isEmpty ? "SGCOOP" : authViewModel.currentCompanyId)
        let compId = authViewModel.currentCompanyId.isEmpty ? (user.companyId.isEmpty ? "SGCOOP" : user.companyId) : authViewModel.currentCompanyId
        _viewModel = StateObject(wrappedValue: AttendanceViewModel(
            user: user,
            companyId: compId,
            idToken: authViewModel.currentIdToken
        ))
    }

    // Role permissions
    private var canViewAllReports: Bool {
        viewModel.canViewAllReports
    }

    private var canAccessExpenseReport: Bool {
        viewModel.canAccessExpenseReport
    }

    private var canAccessConfigTab: Bool {
        viewModel.canAccessConfigTab
    }

    // Filtered report for regular staff if cannot view all
    private var effectiveAttendanceReport: AttendanceMonthlyReport {
        if canViewAllReports {
            return viewModel.attendanceReport
        }
        let cleanEmail = viewModel.user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanName = viewModel.userName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let filteredRecs = viewModel.attendanceReport.records.filter { rec in
            let rEmail = rec.userEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let rName = rec.userName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return (!cleanEmail.isEmpty && rEmail == cleanEmail) || (rEmail.isEmpty && !cleanName.isEmpty && rName == cleanName)
        }

        let filteredSummaries = viewModel.attendanceReport.technicianSummaries.filter { tech in
            let tEmail = tech.technicianEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let tName = tech.technicianName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return (!cleanEmail.isEmpty && tEmail == cleanEmail) || (tEmail.isEmpty && !cleanName.isEmpty && tName == cleanName)
        }

        let regularRecs = filteredRecs.filter { !ShiftCode.isHolidayWork($0.scheduledShiftCode) }
        let totalDays = filteredRecs.count
        let onTimeDays = filteredRecs.filter { $0.checkInStatus == "ON_TIME" }.count
        let lateDays = filteredRecs.filter { $0.checkInStatus == "LATE" }.count
        let earlyDays = filteredRecs.filter { $0.checkOutStatus == "EARLY" }.count
        let onTimePct = totalDays > 0 ? (Double(onTimeDays) / Double(totalDays)) * 100.0 : 0.0
        let totalMins = filteredRecs.reduce(0) { $0 + $1.totalWorkMinutes }
        let totalHours = (Double(round(Double(totalMins) / 6.0)) / 10.0)

        return AttendanceMonthlyReport(
            month: viewModel.selectedReportMonth,
            totalWorkDays: Set(regularRecs.map { $0.date }.filter { !$0.isEmpty }).count,
            totalRecords: totalDays,
            onTimeCount: onTimeDays,
            lateCount: lateDays,
            earlyLeaveCount: earlyDays,
            totalWorkHours: totalHours,
            onTimePercentage: onTimePct,
            records: filteredRecs,
            technicianSummaries: filteredSummaries
        )
    }

    private var effectiveExpenseReport: TravelExpenseReport {
        if canViewAllReports || canAccessExpenseReport {
            return viewModel.expenseReport
        }
        let cleanEmail = viewModel.user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanName = viewModel.userName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let filteredRecs = viewModel.expenseReport.records.filter { rec in
            let expEmail = rec.technicianEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let expName = rec.technicianName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return (!cleanEmail.isEmpty && expEmail == cleanEmail) || (expEmail.isEmpty && !cleanName.isEmpty && expName == cleanName)
        }

        let filteredSummaries = viewModel.expenseReport.technicianSummaries.filter { tech in
            let tEmail = tech.technicianEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let tName = tech.technicianName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return (!cleanEmail.isEmpty && tEmail == cleanEmail) || (tEmail.isEmpty && !cleanName.isEmpty && tName == cleanName)
        }

        let validRecs = filteredRecs.filter { $0.status != "REJECTED" }
        let totalAmount = validRecs.reduce(0.0) { $0 + $1.totalAmount }
        let pendingAmount = filteredRecs.filter { $0.status == "PENDING" }.reduce(0.0) { $0 + $1.totalAmount }
        let approvedAmount = filteredRecs.filter { $0.status == "APPROVED" }.reduce(0.0) { $0 + $1.totalAmount }
        let paidAmount = filteredRecs.filter { $0.status == "PAID" }.reduce(0.0) { $0 + $1.totalAmount }
        let rejectedAmount = filteredRecs.filter { $0.status == "REJECTED" }.reduce(0.0) { $0 + $1.totalAmount }
        let totalKm = validRecs.reduce(0.0) { $0 + $1.distanceKm }

        return TravelExpenseReport(
            month: viewModel.selectedReportMonth,
            totalTrips: validRecs.count,
            totalDistanceKm: totalKm,
            totalExpenseAmount: totalAmount,
            pendingAmount: pendingAmount,
            approvedAmount: approvedAmount,
            paidAmount: paidAmount,
            rejectedAmount: rejectedAmount,
            records: filteredRecs,
            technicianSummaries: filteredSummaries
        )
    }

    private static let currencyFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = "."
        return f
    }()

    private static let distanceFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.minimumFractionDigits = 1
        f.maximumFractionDigits = 1
        f.decimalSeparator = ","
        f.groupingSeparator = "."
        return f
    }()

    private func formatCurrency(_ value: Double) -> String {
        let numStr = Self.currencyFormatter.string(from: NSNumber(value: value)) ?? "\(Int(value))"
        return "\(numStr) VNĐ"
    }

    private func formatDistanceKm(_ km: Double) -> String {
        let s = Self.distanceFormatter.string(from: NSNumber(value: km)) ?? String(format: "%.1f", km)
        return "\(s) km"
    }

    public var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.appBackground.ignoresSafeArea()

                VStack(spacing: 0) {
                    // 1. TOP BAR CHUẨN ANDROID (XANH ĐẬM #002A8F)
                    topBarView(safeAreaTop: SafeAreaHelper.top(geometry))

                    // 2. TAB SELECTOR (Chấm Công, Công Tác Phí, Cấu Hình)
                    if canAccessExpenseReport {
                        tabSelectorView
                    }

                    // 3. MAIN CONTENT
                    if viewModel.isLoadingReport {
                        Spacer()
                        ProgressView("Đang tải dữ liệu báo cáo...")
                            .progressViewStyle(CircularProgressViewStyle(tint: Color.appPrimary))
                        Spacer()
                    } else {
                        Group {
                            switch viewModel.selectedReportTab {
                            case 0:
                                attendanceTabView
                            case 1:
                                expenseTabView
                            case 2:
                                if canAccessConfigTab {
                                    configTabView
                                } else {
                                    restrictedConfigView
                                }
                            default:
                                attendanceTabView
                            }
                        }
                    }
                }
            }
        }
        .onAppear {
            viewModel.fetchUserProfileRealtime()
            viewModel.fetchMonthlyReport()
        }
        .sheet(isPresented: $showRejectDialog) {
            if let exp = rejectTripTarget {
                rejectDialogView(exp: exp)
            }
        }
        .sheet(item: $routeTripTarget) { exp in
            let isOwn = !viewModel.user.isAdmin && !viewModel.user.isSuperAdmin && exp.technicianEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == viewModel.user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            TravelRouteReplaySheet(
                companyId: viewModel.companyId,
                idToken: authViewModel.currentIdToken,
                expense: exp,
                canApprove: viewModel.canApproveExpense && !isOwn,
                onApprove: { viewModel.updateTripStatus(tripId: exp.id, status: "APPROVED") },
                onReject: {
                    rejectTripTarget = exp
                    rejectReasonInput = ""
                    showRejectDialog = true
                },
                onAdjusted: {
                    viewModel.fetchMonthlyReport()
                }
            )
        }
    }

    // MARK: - REJECT DIALOG VIEW
    private func rejectDialogView(exp: TravelExpenseRecord) -> some View {
        NavigationView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("KTV: \(exp.technicianName) • \(exp.ticketSubject)")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Color(hex: "#002A8F"))

                    Text("Số tiền: \(formatCurrency(exp.totalAmount))")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Color(hex: "#E11D48"))
                }
                .padding(.top, 8)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Lý do từ chối (bắt buộc)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Color.gray)

                    TextEditor(text: $rejectReasonInput)
                        .frame(height: 90)
                        .padding(4)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.3), lineWidth: 1))
                }

                HStack(spacing: 12) {
                    Button(action: {
                        showRejectDialog = false
                        rejectTripTarget = nil
                        rejectReasonInput = ""
                    }) {
                        Text("Hủy")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(Color.gray)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color(hex: "#F1F5F9"))
                            .cornerRadius(8)
                    }

                    Button(action: {
                        let reason = rejectReasonInput.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !reason.isEmpty {
                            viewModel.updateTripStatus(tripId: exp.id, status: "REJECTED", rejectReason: reason)
                            showRejectDialog = false
                            rejectTripTarget = nil
                            rejectReasonInput = ""
                        }
                    }) {
                        Text("Từ chối")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(rejectReasonInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Color.gray : Color(hex: "#DC2626"))
                            .cornerRadius(8)
                    }
                    .disabled(rejectReasonInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                Spacer()
            }
            .padding(16)
            .navigationTitle("Từ chối duyệt công tác phí")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    // MARK: - 1. TOP BAR (ĐỒNG BỘ 1:1 VỚI ANDROID LINES 560-634 & SCREENSHOT)
    private func topBarView(safeAreaTop: CGFloat) -> some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: safeAreaTop)

            HStack(spacing: 8) {
                // Back Button
                Button(action: onBack) {
                    Image(systemName: "arrow.left")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                }

                // Title & Month Dropdown
                VStack(alignment: .leading, spacing: 1) {
                    Text("Chấm Công & Chi Phí")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                        .lineLimit(1)

                    Menu {
                        ForEach(monthsList, id: \.self) { m in
                            Button(action: {
                                viewModel.selectedReportMonth = m
                                viewModel.fetchMonthlyReport(monthStr: m)
                            }) {
                                HStack {
                                    Text(m)
                                    if m == viewModel.selectedReportMonth {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text("Kỳ: \(viewModel.selectedReportMonth)")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.white.opacity(0.95))
                            Image(systemName: "arrowtriangle.down.fill")
                                .font(.system(size: 8))
                                .foregroundColor(.white.opacity(0.9))
                        }
                    }
                }

                Spacer()

                // Actions: Print, Refresh
                Button(action: {
                    exportReportCsv()
                }) {
                    Image(systemName: "printer.fill")
                        .font(.system(size: 16))
                        .foregroundColor(.white)
                }
                .frame(width: 34, height: 34)

                Button(action: {
                    viewModel.fetchMonthlyReport()
                }) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                }
                .frame(width: 34, height: 34)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .background(Color.appTopBarColor)
    }

    // MARK: - 2. TAB SELECTOR (ĐỒNG BỘ ANDROID LINES 644-670)
    private var tabSelectorView: some View {
        HStack(spacing: 0) {
            tabButton(title: "🕒 Bảng Chấm Công", tabIndex: 0)
            tabButton(title: "🚗 Quyết Toán Chi Phí", tabIndex: 1)
            if canAccessConfigTab {
                tabButton(title: "⚙️ Cấu Hình Định Mức", tabIndex: 2)
            }
        }
        .background(Color.appSurface)
        .overlay(
            Rectangle()
                .frame(height: 1)
                .foregroundColor(Color.appCardBorder),
            alignment: .bottom
        )
    }

    private func tabButton(title: String, tabIndex: Int) -> some View {
        let isSelected = viewModel.selectedReportTab == tabIndex
        return Button(action: {
            withAnimation(.easeInOut(duration: 0.2)) {
                viewModel.selectedReportTab = tabIndex
            }
        }) {
            VStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 12, weight: isSelected ? .bold : .medium))
                    .foregroundColor(isSelected ? Color.appPrimaryPink : Color(hex: "#64748B"))
                    .lineLimit(1)
                    .padding(.top, 10)

                Rectangle()
                    .frame(height: 2.5)
                    .foregroundColor(isSelected ? Color.appPrimaryPink : Color.clear)
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - 3. TAB 1: BÁO CÁO CHẤM CÔNG (ĐỒNG BỘ 1:1 SCREENSHOT media_1790506882715.png)
    private var attendanceTabView: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                // Personal Mode Banner if not manager
                if !canViewAllReports {
                    HStack(spacing: 8) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 13))
                            .foregroundColor(Color(hex: "#2563EB"))
                        Text("Chế độ cá nhân: Đang hiển thị chấm công của \(viewModel.userName.isEmpty ? viewModel.user.email : viewModel.userName)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Color(hex: "#1D4ED8"))
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(hex: "#EFF6FF"))
                    .cornerRadius(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#BFDBFE"), lineWidth: 1))
                }

                let useDayFilter = canViewAllReports && attViewByDay
                let qNorm = attSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let filteredAttRecords = effectiveAttendanceReport.records.filter { rec in
                    let matchDay = !useDayFilter || rec.date == attSelectedDate
                    let matchQuery = qNorm.isEmpty ||
                        rec.userName.lowercased().contains(qNorm) ||
                        rec.userEmail.lowercased().contains(qNorm) ||
                        rec.mnvDisplay.lowercased().contains(qNorm) ||
                        rec.checkInAddress.lowercased().contains(qNorm)
                    let isWorking = rec.checkInTime > 0 && rec.checkOutTime <= 0
                    let isLateRec = rec.checkInStatus != "ON_TIME"
                    let isEarlyRec = rec.checkOutStatus.uppercased() == "EARLY" || rec.note.localizedCaseInsensitiveContains("Về sớm")
                    let isDoneRec = rec.checkOutTime > 0
                    let matchStatus: Bool = {
                        switch attStatusFilter {
                        case "WORKING": return isWorking
                        case "LATE": return isLateRec
                        case "EARLY": return isEarlyRec
                        case "DONE": return isDoneRec
                        default: return true
                        }
                    }()
                    return matchDay && matchQuery && matchStatus
                }
                let filteredCount = filteredAttRecords.count
                let filteredOnTime = filteredAttRecords.filter { $0.checkInStatus == "ON_TIME" }.count
                let filteredLate = filteredAttRecords.filter { $0.checkInStatus != "ON_TIME" }.count
                let filteredOnTimePct = filteredCount > 0 ? (Double(filteredOnTime) * 100.0 / Double(filteredCount)) : 0.0
                let filteredHours = filteredAttRecords.reduce(0.0) { acc, rec in
                    if rec.checkInTime > 0 && rec.checkOutTime > rec.checkInTime {
                        return acc + Double(rec.checkOutTime - rec.checkInTime) / 3_600_000.0
                    }
                    return acc
                }

                // Bộ lọc xem Chấm công giống Web (chỉ xem)
                VStack(spacing: 8) {
                    if canViewAllReports {
                        HStack(spacing: 8) {
                            Button(action: { attViewByDay = true }) {
                                Text("📅 Theo ngày")
                                    .font(.system(size: 11.5, weight: .bold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7)
                                    .background(attViewByDay ? Color(hex: "#002A8F") : Color.appSurfaceVariant)
                                    .foregroundColor(attViewByDay ? .white : Color.appTextPrimary)
                                    .cornerRadius(8)
                            }
                            Button(action: { attViewByDay = false }) {
                                Text("🗓️ Cả tháng")
                                    .font(.system(size: 11.5, weight: .bold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7)
                                    .background(!attViewByDay ? Color(hex: "#002A8F") : Color.appSurfaceVariant)
                                    .foregroundColor(!attViewByDay ? .white : Color.appTextPrimary)
                                    .cornerRadius(8)
                            }
                        }

                        if attViewByDay {
                            HStack {
                                Button(action: { shiftAttDay(-1) }) {
                                    Text("◀")
                                        .font(.system(size: 12, weight: .bold))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(Color.appSurfaceVariant)
                                        .cornerRadius(8)
                                }
                                Spacer()
                                Text(formatDate(attSelectedDate) + (attSelectedDate == todayVnIso ? " (Hôm nay)" : ""))
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(Color.appSecondaryDarkBlue)
                                if attSelectedDate != todayVnIso {
                                    Button("Hôm nay") {
                                        attSelectedDate = todayVnIso
                                        let tm = String(todayVnIso.prefix(7))
                                        if tm != viewModel.selectedReportMonth && monthsList.contains(tm) {
                                            viewModel.selectedReportMonth = tm
                                            viewModel.fetchMonthlyReport(monthStr: tm)
                                        }
                                    }
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(Color.appPrimaryPink)
                                }
                                Spacer()
                                Button(action: { shiftAttDay(1) }) {
                                    Text("▶")
                                        .font(.system(size: 12, weight: .bold))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(Color.appSurfaceVariant)
                                        .cornerRadius(8)
                                }
                            }
                        }

                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 12))
                                .foregroundColor(.gray)
                            TextField("Tìm tên KTV, MNV, email...", text: $attSearchQuery)
                                .font(.system(size: 12))
                            if !attSearchQuery.isEmpty {
                                Button(action: { attSearchQuery = "" }) {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 13))
                                        .foregroundColor(.gray)
                                }
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Color.appSurfaceVariant)
                        .cornerRadius(8)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach([("ALL", "Tất cả"), ("WORKING", "Đang làm"), ("LATE", "Đi muộn"), ("EARLY", "Về sớm"), ("DONE", "Hoàn tất")], id: \.0) { code, label in
                                Button(action: { attStatusFilter = code }) {
                                    Text(label)
                                        .font(.system(size: 11, weight: .semibold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(attStatusFilter == code ? Color(hex: "#2563EB") : Color.appSurfaceVariant)
                                        .foregroundColor(attStatusFilter == code ? .white : Color.appTextPrimary)
                                        .cornerRadius(14)
                                }
                            }
                        }
                    }
                }
                .padding(12)
                .background(Color.appSurface)
                .cornerRadius(12)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.appCardBorder, lineWidth: 1))

                // 4 KPI Cards (2x2 Grid — tính động theo bộ lọc)
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        kpiCard(
                            title: useDayFilter ? "LƯỢT TRONG NGÀY" : "TỔNG NGÀY CÔNG",
                            value: useDayFilter ? "\(filteredCount) lượt" : "\(filteredCount) ngày",
                            color: Color(hex: "#2563EB")
                        )
                        kpiCard(
                            title: "TỶ LỆ ĐÚNG GIỜ",
                            value: String(format: "%.1f%%", filteredOnTimePct),
                            color: Color(hex: "#16A34A")
                        )
                    }
                    HStack(spacing: 8) {
                        kpiCard(
                            title: "SỐ LẦN ĐI MUỘN",
                            value: "\(filteredLate) lần",
                            color: Color(hex: "#D97706")
                        )
                        kpiCard(
                            title: "TỔNG THỜI GIAN LÀM",
                            value: String(format: "%.1f giờ", filteredHours),
                            color: Color(hex: "#7C3AED")
                        )
                    }
                }

                // Summary By Technician Card (chỉ hiện ở chế độ Cả tháng để xem Theo ngày gọn gàng)
                if !useDayFilter {
                VStack(alignment: .leading, spacing: 8) {
                    Text(canViewAllReports ? "👥 Tổng Hợp Theo Kỹ Thuật Viên" : "👤 Chấm Công Cá Nhân")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Color.appSecondaryDarkBlue)
                        .padding(.horizontal, 14)
                        .padding(.top, 12)

                    Divider()
                        .padding(.horizontal, 14)

                    if effectiveAttendanceReport.technicianSummaries.isEmpty {
                        Text("Chưa có dữ liệu chấm công tháng này")
                            .font(.system(size: 12))
                            .foregroundColor(.gray)
                            .padding(14)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(effectiveAttendanceReport.technicianSummaries) { tech in
                                technicianRowView(tech: tech)
                                Divider()
                                    .padding(.horizontal, 14)
                            }
                        }
                    }
                }
                .background(Color.appSurface)
                .cornerRadius(12)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.appCardBorder, lineWidth: 1))
                }

                // Detailed Logs Section Header
                HStack {
                    Text(useDayFilter ? "📋 Nhật Ký Ngày \(formatDate(attSelectedDate)) (\(filteredAttRecords.count) lượt)" : "📋 Nhật Ký Chi Tiết (\(filteredAttRecords.count) lượt)")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Color.appSecondaryDarkBlue)
                    Spacer()
                }
                .padding(.top, 4)

                if filteredAttRecords.isEmpty {
                    Text("Không có lượt chấm công nào khớp bộ lọc đang chọn.")
                        .font(.system(size: 12))
                        .foregroundColor(.gray)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(Color.appSurface)
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.appCardBorder, lineWidth: 1))
                } else {
                    ForEach(filteredAttRecords) { record in
                        recordCardView(record: record)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
    }

    // KPI Card Helper
    private func kpiCard(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(Color.appTextSecondary)
                .lineLimit(1)

            Text(value)
                .font(.system(size: 17, weight: .black))
                .foregroundColor(color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.appSurface)
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.appCardBorder, lineWidth: 1))
    }

    // Technician Row in Summary Card
    private func technicianRowView(tech: TechnicianAttendanceSummary) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(tech.technicianName)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Color.appSecondaryDarkBlue)
                        .lineLimit(1)

                    if !tech.mnvDisplay.isEmpty {
                        Text("MNV: \(tech.mnvDisplay)")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(Color(hex: "#1E40AF"))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color(hex: "#EEF2FF"))
                            .cornerRadius(4)
                    }
                }

                let dName = tech.departmentName.isEmpty ? "Chưa gán" : tech.departmentName
                Text("\(dName) • \(tech.totalDays) ngày công (\(String(format: "%.1fh", tech.totalHours)))")
                    .font(.system(size: 11))
                    .foregroundColor(.gray)
                    .lineLimit(1)
            }

            Spacer()

            // On-time percentage pill
            let isOnTimeGood = tech.onTimeRate >= 80.0
            Text("Đúng giờ: \(Int(round(tech.onTimeRate)))%")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(isOnTimeGood ? Color(hex: "#15803D") : Color(hex: "#B45309"))
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(isOnTimeGood ? Color(hex: "#DCFCE7") : Color(hex: "#FEF3C7"))
                .cornerRadius(4)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    // Attendance Record Card
    private func recordCardView(record: AttendanceRecord) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            // Line 1: Date, Shift, On-Time Status
            HStack(spacing: 6) {
                Text(formatDate(record.date))
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(Color.appSecondaryDarkBlue)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                shiftBadge(shiftType: record.shiftType, displayName: record.shiftDisplayName)

                Spacer()

                let isOnTime = record.checkInStatus == "ON_TIME"
                Text(isOnTime ? "Đúng giờ" : "Đi muộn")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(isOnTime ? Color(hex: "#15803D") : Color(hex: "#B45309"))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(isOnTime ? Color(hex: "#DCFCE7") : Color(hex: "#FEF3C7"))
                    .cornerRadius(4)
            }

            // Line 2: Name, MNV, Shift schedule
            HStack(spacing: 6) {
                Text(record.userName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color.appTextPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                if !record.mnvDisplay.isEmpty {
                    Text("MNV: \(record.mnvDisplay)")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(Color(hex: "#1E40AF"))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color(hex: "#EEF2FF"))
                        .cornerRadius(4)
                }

                if !record.scheduledShiftCode.isEmpty {
                    let schedShort = ShiftCode.shortLabel(record.scheduledShiftCode)
                    Text(record.isUnscheduled ? "Ngoài lịch (\(schedShort))" : "Lịch: \(schedShort)")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(record.isUnscheduled ? Color(hex: "#DC2626") : Color.appTextSecondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(record.isUnscheduled ? Color(hex: "#FEE2E2") : Color.appSurfaceVariant)
                        .cornerRadius(4)
                } else if record.isUnscheduled {
                    Text("Ngoài lịch (Chưa xếp ca)")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(Color(hex: "#B45309"))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color(hex: "#FEF3C7"))
                        .cornerRadius(4)
                }
            }

            // Line 3: Times
            Text("Vào ca: \(record.checkInTimeShort) • Tan ca: \(record.checkOutTimeShort)")
                .font(.system(size: 11.5))
                .foregroundColor(Color.appTextSecondary)

            // Line 4: GPS Address
            if !record.checkInAddress.isEmpty {
                Text("📍 \(record.checkInAddress)")
                    .font(.system(size: 10.5))
                    .foregroundColor(.gray)
                    .lineLimit(1)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.appSurface)
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.appCardBorder, lineWidth: 1))
    }

    private func shiftBadge(shiftType: String, displayName: String) -> some View {
        let (bg, fg): (Color, Color) = {
            switch shiftType.uppercased() {
            case "SHIFT_1": return (Color(hex: "#FEF3C7"), Color(hex: "#B45309"))
            case "SHIFT_2": return (Color(hex: "#DBEAFE"), Color(hex: "#1D4ED8"))
            case "NIGHT", "SHIFT_3": return (Color(hex: "#EDE9FE"), Color(hex: "#6D28D9"))
            default: return (Color(hex: "#DCFCE7"), Color(hex: "#15803D"))
            }
        }()

        return Text(displayName)
            .font(.system(size: 9.5, weight: .bold))
            .foregroundColor(fg)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(bg)
            .cornerRadius(4)
    }

    private static let isoInFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let vnOutFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "dd/MM/yyyy"
        return f
    }()

    private func formatDate(_ dateStr: String) -> String {
        if let d = Self.isoInFormatter.date(from: dateStr) {
            return Self.vnOutFormatter.string(from: d)
        }
        return dateStr
    }

    // MARK: - 4. TAB 2: QUYẾT TOÁN CÔNG TÁC PHÍ (ĐỒNG BỘ 1:1 ANDROID LINES 932-1375)
    private var expenseTabView: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                // Personal Mode Banner if regular staff
                if !canViewAllReports {
                    HStack(spacing: 8) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 13))
                            .foregroundColor(Color(hex: "#2563EB"))
                        Text("Chế độ cá nhân: Đang hiển thị công tác phí của \(viewModel.userName.isEmpty ? viewModel.user.email : viewModel.userName)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Color(hex: "#1D4ED8"))
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(hex: "#EFF6FF"))
                    .cornerRadius(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#BFDBFE"), lineWidth: 1))
                }

                // HelpDesk Read-Only Banner
                if viewModel.user.isHelpDesk && !viewModel.user.isAdmin {
                    HStack(spacing: 8) {
                        Image(systemName: "eye.fill")
                            .font(.system(size: 14))
                            .foregroundColor(Color(hex: "#2563EB"))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("👁️ Chế độ HelpDesk (Chỉ xem đối soát)")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundColor(Color(hex: "#1E40AF"))
                            Text("Xem bảng quyết toán công tác phí để đối chiếu điều phối kỹ thuật viên. Quyền duyệt/chi trả do Quản lý và Admin phụ trách.")
                                .font(.system(size: 10.5))
                                .foregroundColor(Color(hex: "#1D4ED8"))
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(hex: "#EFF6FF"))
                    .cornerRadius(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#BFDBFE"), lineWidth: 1))
                }

                // Card Tùy Chỉnh Định Mức Chi Phí (VNĐ/KM & VNĐ/CA)
                // Card Tùy Chỉnh Định Mức Chi Phí (VNĐ/KM & VNĐ/CA - ĐỒNG BỘ 1:1 ANDROID & SCREENSHOT media_1790512385670.png)
                // 1. STATUS BANNER: ĐỊNH MỨC CÔNG TÁC PHÍ HIỆN TẠI (Gọn gàng, chuẩn Admin)
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color(hex: "#DCFCE7"))
                            .frame(width: 32, height: 32)
                        Image(systemName: "fuelpump.fill")
                            .font(.system(size: 15))
                            .foregroundColor(Color(hex: "#16A34A"))
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Định mức đang áp dụng:")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundColor(Color.appTextPrimary)
                        let pKmVal = viewModel.travelConfig.pricePerKm > 0 ? viewModel.travelConfig.pricePerKm : (Double(viewModel.cfgPricePerKm) ?? 5000.0)
                        let tAllowVal = viewModel.travelConfig.tripBaseAllowance > 0 ? viewModel.travelConfig.tripBaseAllowance : (Double(viewModel.cfgTripBaseAllowance) ?? 50000.0)
                        HStack(spacing: 4) {
                            Text("\(formatCurrency(pKmVal))/km")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(Color(hex: "#15803D"))
                            Text("•")
                                .font(.system(size: 11))
                                .foregroundColor(Color(hex: "#CBD5E1"))
                            Text("\(formatCurrency(tAllowVal))/ca")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(Color(hex: "#6D28D9"))
                            if viewModel.travelConfig.overtimeMultiplier > 0.0 {
                                Text("•")
                                    .font(.system(size: 11))
                                    .foregroundColor(Color(hex: "#CBD5E1"))
                                let otText = viewModel.travelConfig.overtimeMultiplier.truncatingRemainder(dividingBy: 1.0) == 0 ? "\(Int(viewModel.travelConfig.overtimeMultiplier))x" : "\(viewModel.travelConfig.overtimeMultiplier)x"
                                Text("Ngoài giờ: \(otText)")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundColor(Color(hex: "#1D4ED8"))
                            }
                        }
                    }

                    Spacer()

                    if canAccessConfigTab {
                        Button(action: {
                            if let nav = onNavigateToSettings {
                                nav()
                            } else {
                                viewModel.selectedReportTab = 2
                            }
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: "slider.horizontal.3")
                                    .font(.system(size: 11))
                                Text("Cài đặt ⚙️")
                                    .font(.system(size: 11, weight: .bold))
                            }
                            .foregroundColor(Color.appTextPrimary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color.appSurfaceVariant)
                            .cornerRadius(6)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.appCardBorder, lineWidth: 1))
                        }
                    }
                }
                .padding(12)
                .background(Color.appSurface)
                .cornerRadius(12)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.appCardBorder, lineWidth: 1))

                // 3 KPI Cards
                HStack(spacing: 8) {
                    kpiCard(
                        title: "TỔNG CHUYẾN ĐI",
                        value: "\(effectiveExpenseReport.totalTrips)",
                        color: Color(hex: "#2563EB")
                    )
                    kpiCard(
                        title: "TỔNG KM",
                        value: formatDistanceKm(effectiveExpenseReport.totalDistanceKm),
                        color: Color(hex: "#16A34A")
                    )
                    kpiCard(
                        title: "TỔNG CHI PHÍ",
                        value: formatCurrency(effectiveExpenseReport.totalExpenseAmount),
                        color: Color.appPrimaryPink
                    )
                }

                // Summary By Technician Card
                VStack(alignment: .leading, spacing: 8) {
                    Text("🚗 Chi Phí Theo Kỹ Thuật Viên")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Color.appSecondaryDarkBlue)
                        .padding(.horizontal, 14)
                        .padding(.top, 12)

                    Divider().padding(.horizontal, 14)

                    if effectiveExpenseReport.technicianSummaries.isEmpty {
                        Text("Chưa có dữ liệu công tác phí tháng này")
                            .font(.system(size: 12))
                            .foregroundColor(.gray)
                            .padding(14)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(effectiveExpenseReport.technicianSummaries) { tech in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(tech.technicianName)
                                                .font(.system(size: 13, weight: .bold))
                                                .foregroundColor(Color.appSecondaryDarkBlue)
                                            Text("\(tech.totalTrips) • \(formatDistanceKm(tech.totalDistanceKm))")
                                                .font(.system(size: 11))
                                                .foregroundColor(.gray)
                                        }
                                        Spacer()
                                        Text(formatCurrency(tech.totalAmount))
                                            .font(.system(size: 12.5, weight: .bold))
                                            .foregroundColor(Color.appPrimaryPink)
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                Divider().padding(.horizontal, 14)
                            }
                        }
                    }
                }
                .background(Color.appSurface)
                .cornerRadius(12)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.appCardBorder, lineWidth: 1))

                // Detailed Expense Records List
                HStack {
                    Text("🧾 Danh Sách Chuyến Đi (\(effectiveExpenseReport.records.count))")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Color.appSecondaryDarkBlue)
                    Spacer()
                }
                .padding(.top, 4)

                ForEach(effectiveExpenseReport.records) { exp in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(formatDate(exp.date))
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(Color.appSecondaryDarkBlue)
                            Spacer()
                            statusBadge(status: exp.status)
                        }

                        if !exp.ticketSubject.isEmpty {
                            Text("Sự cố: \(exp.ticketSubject)")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundColor(Color.appTextPrimary)
                        }

                        Text("KTV: \(exp.technicianName) ➔ \(exp.toDonVi.isEmpty ? "Chi nhánh" : exp.toDonVi)")
                            .font(.system(size: 11.5))
                            .foregroundColor(Color.appTextSecondary)

                        if exp.status == "REJECTED" && !exp.rejectReason.isEmpty {
                            Text("⚠️ Lý do từ chối: \(exp.rejectReason)")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(Color(hex: "#DC2626"))
                        }

                        HStack {
                            Text("Quãng đường: \(formatDistanceKm(exp.distanceKm))")
                                .font(.system(size: 11))
                                .foregroundColor(.gray)
                            Spacer()
                            Text(formatCurrency(exp.totalAmount))
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundColor(Color.appPrimaryPink)
                        }

                        // Action Buttons for Approval + GPS Route Replay
                        let isOwnExpense = !viewModel.user.isAdmin && !viewModel.user.isSuperAdmin && exp.technicianEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == viewModel.user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        Divider().padding(.top, 2)
                        HStack(spacing: 6) {
                            Button(action: { routeTripTarget = exp }) {
                                HStack(spacing: 4) {
                                    Image(systemName: "map.fill")
                                        .font(.system(size: 10))
                                    Text("Lộ trình")
                                        .font(.system(size: 11, weight: .bold))
                                }
                                .foregroundColor(Color(hex: "#0284C7"))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color(hex: "#0284C7"), lineWidth: 1))
                            }
                            Spacer()
                            if viewModel.canApproveExpense && !isOwnExpense {
                                if exp.status == "PENDING" {
                                    Button(action: { viewModel.updateTripStatus(tripId: exp.id, status: "APPROVED") }) {
                                        Text("Duyệt")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundColor(Color(hex: "#2563EB"))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 4)
                                            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color(hex: "#2563EB"), lineWidth: 1))
                                    }
                                    Button(action: {
                                        rejectTripTarget = exp
                                        rejectReasonInput = ""
                                        showRejectDialog = true
                                    }) {
                                        Text("Từ chối")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundColor(Color(hex: "#DC2626"))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color(hex: "#DC2626"), lineWidth: 1))
                                    }
                                } else if exp.status == "APPROVED" {
                                    Button(action: {
                                        rejectTripTarget = exp
                                        rejectReasonInput = ""
                                        showRejectDialog = true
                                    }) {
                                        Text("Từ chối")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundColor(Color(hex: "#DC2626"))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color(hex: "#DC2626"), lineWidth: 1))
                                    }
                                } else if exp.status == "REJECTED" {
                                    Button(action: { viewModel.updateTripStatus(tripId: exp.id, status: "APPROVED") }) {
                                        Text("Duyệt lại")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundColor(Color(hex: "#2563EB"))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 4)
                                            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color(hex: "#2563EB"), lineWidth: 1))
                                    }
                                }
                            }
                        }
                    }
                    .padding(12)
                    .background(Color.appSurface)
                    .cornerRadius(10)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.appCardBorder, lineWidth: 1))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
    }

    private func statusBadge(status: String) -> some View {
        let (bg, fg, label): (Color, Color, String) = {
            switch status.uppercased() {
            case "APPROVED": return (Color(hex: "#DBEAFE"), Color(hex: "#1E40AF"), "Đã duyệt")
            case "PAID": return (Color(hex: "#DCFCE7"), Color(hex: "#15803D"), "Đã thanh toán")
            case "REJECTED": return (Color(hex: "#FEE2E2"), Color(hex: "#DC2626"), "Từ chối")
            default: return (Color(hex: "#FEF3C7"), Color(hex: "#B45309"), "Chờ duyệt")
            }
        }()

        return Text(label)
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(fg)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(bg)
            .cornerRadius(4)
    }

    // MARK: - 5. TAB 3: THÔNG TIN CẤU HÌNH & CHUYỂN HƯỚNG CÀI ĐẶT
    private var configTabView: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 16) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14)
                            .fill(Color.appPrimaryPink.opacity(0.12))
                            .frame(width: 52, height: 52)
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundColor(Color.appPrimaryPink)
                    }

                    VStack(spacing: 6) {
                        Text("Cấu Hình Ca Kíp & Định Mức Đã Được Gom Về Cài Đặt")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(Color.appSecondaryDarkBlue)
                            .multilineTextAlignment(.center)
                        Text("Để tối ưu hóa quản trị và tránh sai lệch dữ liệu, toàn bộ cấu hình về 4 Ca làm việc, Mốc định vị GPS trụ sở, Định mức phụ cấp xăng xe KTV, Chính sách hủy ticket và Ma trận cam kết SLA đã được chuyển về trang Cài Đặt Hệ Thống.")
                            .font(.system(size: 12))
                            .foregroundColor(Color(hex: "#64748B"))
                            .multilineTextAlignment(.center)
                            .lineSpacing(4)
                    }

                    Divider().background(Color(hex: "#F1F5F9"))

                    // Quick Status Cards
                    VStack(spacing: 10) {
                        // Card 1: Khung Giờ 4 Ca
                        HStack(spacing: 12) {
                            Image(systemName: "clock.fill")
                                .font(.system(size: 18))
                                .foregroundColor(Color(hex: "#2563EB"))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Khung Giờ 4 Ca")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundColor(Color(hex: "#64748B"))
                                let stdIn = viewModel.travelConfig.standardCheckInTime.isEmpty ? "08:00" : viewModel.travelConfig.standardCheckInTime
                                let stdOut = viewModel.travelConfig.standardCheckOutTime.isEmpty ? "17:00" : viewModel.travelConfig.standardCheckOutTime
                                Text("HC: \(stdIn) - \(stdOut) • 4 ca chuẩn")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundColor(Color.appTextPrimary)
                            }
                            Spacer()
                        }
                        .padding(12)
                        .background(Color.appSurface)
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.appCardBorder, lineWidth: 1))

                        // Card 2: Mốc Trụ Sở GPS
                        HStack(spacing: 12) {
                            Image(systemName: "location.fill")
                                .font(.system(size: 18))
                                .foregroundColor(Color(hex: "#16A34A"))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Mốc Trụ Sở GPS")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundColor(Color.appTextSecondary)
                                let addrText = !viewModel.travelConfig.targetAddress.isEmpty ? viewModel.travelConfig.targetAddress : "Bán kính: \(Int(viewModel.travelConfig.geofenceRadiusMeters))m (Check-in) • \(Int(viewModel.travelConfig.arrivalRadiusMeters))m (KTV Đến nơi)"
                                Text(addrText)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundColor(Color.appTextPrimary)
                                    .lineLimit(1)
                            }
                            Spacer()
                        }
                        .padding(12)
                        .background(Color.appSurface)
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.appCardBorder, lineWidth: 1))

                        // Card 3: Định Mức KTV
                        HStack(spacing: 12) {
                            Image(systemName: "fuelpump.fill")
                                .font(.system(size: 18))
                                .foregroundColor(Color(hex: "#7C3AED"))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Định Mức KTV")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundColor(Color.appTextSecondary)
                                let pKmVal = viewModel.travelConfig.pricePerKm > 0 ? viewModel.travelConfig.pricePerKm : 5000.0
                                let tAllowVal = viewModel.travelConfig.tripBaseAllowance > 0 ? viewModel.travelConfig.tripBaseAllowance : 50000.0
                                Text("\(formatCurrency(pKmVal))/km • \(formatCurrency(tAllowVal))/ca")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundColor(Color.appTextPrimary)
                            }
                            Spacer()
                        }
                        .padding(12)
                        .background(Color.appSurface)
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.appCardBorder, lineWidth: 1))
                    }

                    Text("ℹ️ Cấu hình được đồng bộ tự động theo thời gian thực từ Quản trị viên trên Web và Desktop.")
                        .font(.system(size: 11.5))
                        .foregroundColor(Color(hex: "#64748B"))
                        .multilineTextAlignment(.center)
                        .padding(.top, 4)

                    if let nav = onNavigateToSettings, canAccessConfigTab {
                        Button(action: nav) {
                            HStack(spacing: 8) {
                                Image(systemName: "slider.horizontal.3")
                                    .font(.system(size: 13, weight: .bold))
                                Text("ĐI ĐẾN CÀI ĐẶT HỆ THỐNG")
                                    .font(.system(size: 12.5, weight: .bold))
                            }
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(Color.appPrimaryPink)
                            .cornerRadius(10)
                        }
                        .padding(.top, 8)
                    }
                }
                .padding(20)
                .background(Color.appSurface)
                .cornerRadius(16)
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.appCardBorder, lineWidth: 1))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
        }
    }

    private var restrictedConfigView: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "lock.shield")
                .font(.system(size: 40))
                .foregroundColor(.gray)
            Text("Chỉ Quản trị viên mới có quyền cấu hình định mức & giờ ca.")
                .font(.system(size: 13))
                .foregroundColor(.gray)
            Spacer()
        }
    }

    // Export CSV (hỗ trợ cả Tab Chấm công & Tab Công tác phí, UTF-8 BOM + file URL + hỗ trợ iPad)
    private func exportReportCsv() {
        func esc(_ v: String) -> String { "\"\(v.replacingOccurrences(of: "\"", with: "\"\""))\"" }
        var csv = "\u{FEFF}"
        let fileName: String
        if viewModel.selectedReportTab == 1 {
            csv += "Ngày,Mã phiếu,Nội dung sự cố,Kỹ thuật viên,Email,Đơn vị đích,Quãng đường (km),Tiền km,Phụ cấp ca,Tổng tiền (VNĐ),Trạng thái,Ghi chú\n"
            for exp in effectiveExpenseReport.records {
                let stLabel: String
                switch exp.status {
                case "PAID": stLabel = "Đã thanh toán"
                case "APPROVED": stLabel = "Đã duyệt"
                case "REJECTED": stLabel = "Từ chối"
                default: stLabel = "Chờ duyệt"
                }
                csv += [
                    esc(exp.date),
                    esc(exp.ticketId),
                    esc(exp.ticketSubject),
                    esc(exp.technicianName),
                    esc(exp.technicianEmail),
                    esc(exp.toDonVi),
                    esc(String(format: "%.2f", exp.distanceKm)),
                    esc("\(Int64(exp.kmExpenseAmount))"),
                    esc("\(Int64(exp.tripAllowanceAmount))"),
                    esc("\(Int64(exp.totalAmount))"),
                    esc(stLabel),
                    esc(exp.status == "REJECTED" && !exp.rejectReason.isEmpty ? exp.rejectReason : exp.note)
                ].joined(separator: ",") + "\n"
            }
            fileName = "BaoCao_CongTacPhi_\(viewModel.selectedReportMonth).csv"
        } else {
            csv += "Ngày,Nhân viên,MNV,Ca,Trạng thái,Vào ca,Tan ca,Tổng giờ,Địa chỉ\n"
            for r in effectiveAttendanceReport.records {
                let st = r.checkInStatus == "ON_TIME" ? "Đúng giờ" : "Đi muộn"
                csv += [
                    esc(r.date),
                    esc(r.userName),
                    esc(r.mnvDisplay),
                    esc(r.shiftDisplayName),
                    esc(st),
                    esc(r.checkInTimeShort),
                    esc(r.checkOutTimeShort),
                    esc(r.workHoursFormatted),
                    esc(r.checkInAddress)
                ].joined(separator: ",") + "\n"
            }
            fileName = "BaoCao_ChamCong_\(viewModel.selectedReportMonth).csv"
        }

        let tempUrl = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        do {
            try csv.write(to: tempUrl, atomically: true, encoding: .utf8)
            let av = UIActivityViewController(activityItems: [tempUrl], applicationActivities: nil)
            if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
               let rootVC = windowScene.windows.first?.rootViewController {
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

// MARK: - TRAVEL ROUTE REPLAY SHEET (XEM LẠI LỘ TRÌNH GPS THỰC TẾ KHI DUYỆT)
private struct IOSRoutePoint {
    let lat: Double
    let lng: Double
    let ts: Int64
    let name: String
    let address: String
}

private struct IOSExpenseRouteData {
    let isRoundTrip: Bool
    let startPoint: IOSRoutePoint?
    let destPoint: IOSRoutePoint?
    let lastPoint: IOSRoutePoint?
    let outboundTrail: [IOSRoutePoint]
    let returnTrail: [IOSRoutePoint]
    let hasRealTrail: Bool
    let outboundRawKm: Double
    let returnRawKm: Double
    let distanceKm: Double
    let pricePerKm: Double
    let tripAllowanceAmount: Double
    let totalAmount: Double
    let suggestedRoadKm: Double
    let suggestedDirectKm: Double
    let isPossibleFerryOrDetour: Bool
    let adjustReason: String
    let outboundStartedAt: Int64
    let outboundArrivedAt: Int64
    let note: String
}

private struct TravelRouteReplaySheet: View {
    let companyId: String
    let idToken: String?
    let expense: TravelExpenseRecord
    let canApprove: Bool
    let onApprove: () -> Void
    let onReject: () -> Void
    let onAdjusted: () -> Void

    @Environment(\.presentationMode) private var presentationMode
    @State private var isLoading: Bool = true
    @State private var errorMsg: String? = nil
    @State private var route: IOSExpenseRouteData? = nil
    @State private var showAdjustPanel: Bool = false
    @State private var adjustKmInput: String = ""
    @State private var adjustReason: String = ""
    @State private var adjustBusy: Bool = false
    @State private var adjustError: String? = nil

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                if let r = route {
                    let totalRaw = r.outboundRawKm + r.returnRawKm
                    let totalPts = r.outboundTrail.count + r.returnTrail.count
                    HStack(spacing: 8) {
                        routeMetricTile(
                            title: "GPS THỰC TẾ",
                            value: String(format: "%.2f km", totalRaw),
                            sub: totalPts > 0 ? "\(totalPts) điểm GPS" : "Chưa có vệt",
                            color: totalRaw > 0 ? Color(hex: "#1D4ED8") : Color(hex: "#B45309")
                        )
                        routeMetricTile(
                            title: "CHỐT QUYẾT TOÁN",
                            value: String(format: "%.2f km", r.distanceKm),
                            sub: r.hasRealTrail ? "✓ Có vệt GPS" : "⚠️ Thiếu vệt",
                            color: Color(hex: "#047857")
                        )
                        routeMetricTile(
                            title: "THỜI GIAN",
                            value: "\(fmtHm(r.outboundStartedAt))→\(fmtHm(r.outboundArrivedAt))",
                            sub: r.isRoundTrip ? "2 chiều" : "1 chiều",
                            color: Color(hex: "#0F172A")
                        )
                    }
                    .padding(10)
                    .background(Color(hex: "#F8FAFC"))

                    if !r.hasRealTrail {
                        Text("⚠️ Chuyến này chưa có vệt GPS thực tế (chuyến cũ hoặc KTV tắt GPS khi đi). Đường nét đứt chỉ nối điểm đầu và điểm đến.")
                            .font(.system(size: 11))
                            .foregroundColor(Color(hex: "#92400E"))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(hex: "#FFFBEB"))
                    }
                }

                ZStack {
                    if isLoading {
                        VStack(spacing: 8) {
                            ProgressView()
                            Text("Đang tải bản đồ lộ trình GPS thực tế...")
                                .font(.system(size: 12))
                                .foregroundColor(.gray)
                        }
                    } else if let err = errorMsg {
                        VStack(spacing: 10) {
                            Text(err)
                                .font(.system(size: 13))
                                .foregroundColor(Color(hex: "#DC2626"))
                                .multilineTextAlignment(.center)
                            Button("Thử lại") { loadRoute() }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 6)
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.4)))
                        }
                        .padding()
                    } else if let r = route {
                        TravelRouteMKMapView(route: r, fallbackDestName: expense.toDonVi)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if showAdjustPanel && canApprove && expense.status != "PAID", let r = route {
                    let parsedKm = max(0, min(500, Double(adjustKmInput.replacingOccurrences(of: ",", with: ".")) ?? 0))
                    let previewTotal = Int(round(parsedKm * r.pricePerKm)) + Int(round(r.tripAllowanceAmount))
                    VStack(alignment: .leading, spacing: 8) {
                        Text("✏️ Điều chỉnh Km (Gợi ý theo bản đồ 2 điểm)")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundColor(Color(hex: "#1E1B4B"))

                        if r.suggestedDirectKm > 0 || r.suggestedRoadKm > 0 {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    if r.suggestedDirectKm > 0 {
                                        Button(action: {
                                            adjustKmInput = String(format: "%.1f", r.suggestedDirectKm)
                                            if adjustReason.isEmpty && r.isPossibleFerryOrDetour { adjustReason = "Đi phà biển / đường tắt giữa 2 điểm" }
                                        }) {
                                            Text(String(format: "⛴️ Thẳng/Phà 1C: %.1f km", r.suggestedDirectKm))
                                                .font(.system(size: 10.5, weight: .bold))
                                                .padding(.horizontal, 8).padding(.vertical, 4)
                                                .background(Color(hex: "#0D9488").opacity(0.15))
                                                .foregroundColor(Color(hex: "#0F766E"))
                                                .cornerRadius(14)
                                        }
                                        Button(action: {
                                            adjustKmInput = String(format: "%.1f", r.suggestedDirectKm * 2)
                                            if adjustReason.isEmpty && r.isPossibleFerryOrDetour { adjustReason = "Đi phà biển / đường tắt giữa 2 điểm (2 chiều)" }
                                        }) {
                                            Text(String(format: "⛴️ 2C: %.1f km", r.suggestedDirectKm * 2))
                                                .font(.system(size: 10.5, weight: .bold))
                                                .padding(.horizontal, 8).padding(.vertical, 4)
                                                .background(Color(hex: "#0D9488").opacity(0.10))
                                                .foregroundColor(Color(hex: "#0F766E"))
                                                .cornerRadius(14)
                                        }
                                    }
                                    if r.suggestedRoadKm > 0 {
                                        Button(action: {
                                            adjustKmInput = String(format: "%.1f", r.suggestedRoadKm)
                                            if adjustReason.isEmpty { adjustReason = "KTV mất sóng GPS, áp theo đường bộ bản đồ" }
                                        }) {
                                            Text(String(format: "🛣️ Đường bộ 1C: %.1f km", r.suggestedRoadKm))
                                                .font(.system(size: 10.5, weight: .bold))
                                                .padding(.horizontal, 8).padding(.vertical, 4)
                                                .background(Color(hex: "#2563EB").opacity(0.14))
                                                .foregroundColor(Color(hex: "#1D4ED8"))
                                                .cornerRadius(14)
                                        }
                                    }
                                }
                            }
                        }

                        HStack(spacing: 6) {
                            TextField("Km mới", text: $adjustKmInput)
                                .keyboardType(.decimalPad)
                                .font(.system(size: 13, weight: .bold))
                                .padding(7)
                                .background(Color.white)
                                .cornerRadius(8)
                                .frame(width: 82)
                            Button("×2") { adjustKmInput = String(format: "%.1f", parsedKm * 2) }
                                .font(.system(size: 11.5, weight: .bold))
                                .padding(.horizontal, 8).padding(.vertical, 7)
                                .background(Color(hex: "#E0E7FF"))
                                .foregroundColor(Color(hex: "#3730A3"))
                                .cornerRadius(8)
                            TextField("Lý do điều chỉnh (bắt buộc)", text: $adjustReason)
                                .font(.system(size: 12))
                                .padding(7)
                                .background(Color.white)
                                .cornerRadius(8)
                        }

                        HStack {
                            Text("Tổng mới: \(previewTotal.formatted()) đ")
                                .font(.system(size: 12, weight: .heavy))
                                .foregroundColor(Color(hex: "#047857"))
                            Spacer()
                            Button(action: { submitAdjust(autoApprove: false, parsedKm: parsedKm, r: r) }) {
                                Text(adjustBusy ? "..." : "Lưu")
                                    .font(.system(size: 11.5, weight: .bold))
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(hex: "#4F46E5"), lineWidth: 1))
                                    .foregroundColor(Color(hex: "#4F46E5"))
                            }.disabled(adjustBusy)
                            Button(action: { submitAdjust(autoApprove: true, parsedKm: parsedKm, r: r) }) {
                                Text(adjustBusy ? "..." : "✓ Lưu & Duyệt")
                                    .font(.system(size: 11.5, weight: .bold))
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(Color(hex: "#059669"))
                                    .foregroundColor(.white)
                                    .cornerRadius(7)
                            }.disabled(adjustBusy)
                        }
                        if let ae = adjustError {
                            Text("⚠️ \(ae)").font(.system(size: 11)).foregroundColor(Color(hex: "#DC2626"))
                        }
                    }
                    .padding(10)
                    .background(Color(hex: "#EEF2FF"))
                }

                if canApprove && expense.status != "PAID" {
                    HStack(spacing: 8) {
                        Button(action: { showAdjustPanel.toggle() }) {
                            Text("✏️ Sửa Km")
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundColor(Color(hex: "#4F46E5"))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 10)
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#4F46E5"), lineWidth: 1))
                        }
                        if expense.status == "PENDING" {
                            Button(action: {
                                onApprove()
                                presentationMode.wrappedValue.dismiss()
                            }) {
                                Text("✓ Duyệt phiếu")
                                    .font(.system(size: 12.5, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(Color(hex: "#2563EB"))
                                    .cornerRadius(8)
                            }
                            Button(action: {
                                presentationMode.wrappedValue.dismiss()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                    onReject()
                                }
                            }) {
                                Text("Từ chối")
                                    .font(.system(size: 12.5, weight: .bold))
                                    .foregroundColor(Color(hex: "#DC2626"))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#DC2626"), lineWidth: 1))
                            }
                        }
                    }
                    .padding(12)
                    .background(Color.white)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 1) {
                        Text("Lộ Trình GPS Thực Tế")
                            .font(.system(size: 14, weight: .bold))
                        Text("\(expense.technicianName) → \(expense.toDonVi)")
                            .font(.system(size: 11))
                            .foregroundColor(.gray)
                            .lineLimit(1)
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Đóng") { presentationMode.wrappedValue.dismiss() }
                }
            }
        }
        .onAppear { loadRoute() }
    }

    private func routeMetricTile(title: String, value: String, sub: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 9, weight: .bold)).foregroundColor(.gray)
            Text(value).font(.system(size: 12.5, weight: .heavy)).foregroundColor(color).lineLimit(1)
            Text(sub).font(.system(size: 9.5)).foregroundColor(.gray).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color.white)
        .cornerRadius(8)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.2), lineWidth: 1))
    }

    private static let vnHmFormatter: DateFormatter = {
        let df = DateFormatter()
        df.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")
        df.dateFormat = "HH:mm"
        return df
    }()

    private func fmtHm(_ ts: Int64) -> String {
        guard ts > 0 else { return "--:--" }
        return Self.vnHmFormatter.string(from: Date(timeIntervalSince1970: Double(ts) / 1000.0))
    }

    private func parsePoint(_ raw: Any?) -> IOSRoutePoint? {
        guard let d = raw as? [String: Any],
              let lat = d["lat"] as? Double,
              let lng = d["lng"] as? Double,
              !(lat == 0 && lng == 0) else { return nil }
        let ts = (d["ts"] as? NSNumber)?.int64Value ?? 0
        return IOSRoutePoint(
            lat: lat,
            lng: lng,
            ts: ts,
            name: d["name"] as? String ?? "",
            address: d["address"] as? String ?? ""
        )
    }

    private func parsePointArray(_ raw: Any?) -> [IOSRoutePoint] {
        guard let arr = raw as? [[String: Any]] else { return [] }
        return arr.compactMap { parsePoint($0) }
    }

    private func loadRoute() {
        isLoading = true
        errorMsg = nil
        var comps = URLComponents(string: "\(ServerConfig.serverBaseUrl)/api/companies/\(companyId)/reports/travel-expense-route")
        var items: [URLQueryItem] = [URLQueryItem(name: "expenseId", value: expense.id)]
        if !expense.ticketId.isEmpty { items.append(URLQueryItem(name: "ticketId", value: expense.ticketId)) }
        if !expense.technicianEmail.isEmpty { items.append(URLQueryItem(name: "email", value: expense.technicianEmail)) }
        comps?.queryItems = items
        guard let url = comps?.url else {
            isLoading = false
            errorMsg = "URL không hợp lệ"
            return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        if let tok = idToken, !tok.isEmpty {
            req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        }
        URLSession.shared.dataTask(with: req) { data, resp, err in
            DispatchQueue.main.async {
                self.isLoading = false
                if let err = err {
                    self.errorMsg = err.localizedDescription
                    return
                }
                guard let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    self.errorMsg = "Không đọc được dữ liệu lộ trình"
                    return
                }
                if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    self.errorMsg = (json["error"] as? String) ?? "HTTP \(http.statusCode)"
                    return
                }
                guard let r = json["route"] as? [String: Any] else {
                    self.errorMsg = "Không có dữ liệu lộ trình"
                    return
                }
                let parsedRoute = IOSExpenseRouteData(
                    isRoundTrip: (r["isRoundTrip"] as? Bool) ?? false,
                    startPoint: parsePoint(r["startPoint"]),
                    destPoint: parsePoint(r["destPoint"]),
                    lastPoint: parsePoint(r["lastPoint"]),
                    outboundTrail: parsePointArray(r["outboundTrail"]),
                    returnTrail: parsePointArray(r["returnTrail"]),
                    hasRealTrail: (r["hasRealTrail"] as? Bool) ?? false,
                    outboundRawKm: (r["outboundRawKm"] as? NSNumber)?.doubleValue ?? 0.0,
                    returnRawKm: (r["returnRawKm"] as? NSNumber)?.doubleValue ?? 0.0,
                    distanceKm: (r["distanceKm"] as? NSNumber)?.doubleValue ?? expense.distanceKm,
                    pricePerKm: (r["pricePerKm"] as? NSNumber)?.doubleValue ?? 1500.0,
                    tripAllowanceAmount: (r["tripAllowanceAmount"] as? NSNumber)?.doubleValue ?? expense.tripAllowanceAmount,
                    totalAmount: (r["totalAmount"] as? NSNumber)?.doubleValue ?? expense.totalAmount,
                    suggestedRoadKm: (r["suggestedRoadKm"] as? NSNumber)?.doubleValue ?? 0.0,
                    suggestedDirectKm: (r["suggestedDirectKm"] as? NSNumber)?.doubleValue ?? 0.0,
                    isPossibleFerryOrDetour: (r["isPossibleFerryOrDetour"] as? Bool) ?? false,
                    adjustReason: (r["adjustReason"] as? String) ?? "",
                    outboundStartedAt: (r["outboundStartedAt"] as? NSNumber)?.int64Value ?? 0,
                    outboundArrivedAt: (r["outboundArrivedAt"] as? NSNumber)?.int64Value ?? 0,
                    note: (r["note"] as? String) ?? ""
                )
                self.route = parsedRoute
                self.adjustKmInput = String(format: "%.1f", parsedRoute.distanceKm)
                if !parsedRoute.adjustReason.isEmpty { self.adjustReason = parsedRoute.adjustReason }
            }
        }.resume()
    }

    private func submitAdjust(autoApprove: Bool, parsedKm: Double, r: IOSExpenseRouteData) {
        let clean = adjustReason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count >= 3 else {
            adjustError = "Vui lòng nhập lý do điều chỉnh (tối thiểu 3 ký tự)."
            return
        }
        guard let url = URL(string: "\(ServerConfig.serverBaseUrl)/api/companies/\(companyId)/reports/travel-expenses/adjust-km") else { return }
        adjustBusy = true
        adjustError = nil
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let tok = idToken, !tok.isEmpty { req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization") }
        let payload: [String: Any] = [
            "id": expense.id,
            "ticketId": expense.ticketId,
            "ticketTitle": expense.ticketSubject,
            "technicianName": expense.technicianName,
            "email": expense.technicianEmail,
            "toDonVi": expense.toDonVi,
            "date": expense.date,
            "currentDistanceKm": r.distanceKm,
            "tripAllowanceAmount": r.tripAllowanceAmount,
            "note": r.note,
            "newDistanceKm": parsedKm,
            "reason": clean,
            "autoApprove": autoApprove
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        URLSession.shared.dataTask(with: req) { data, resp, err in
            DispatchQueue.main.async {
                self.adjustBusy = false
                if let err = err {
                    self.adjustError = err.localizedDescription
                    return
                }
                let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
                let ok = (json?["success"] as? Bool) == true
                if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) || !ok {
                    self.adjustError = (json?["error"] as? String) ?? "Lỗi cập nhật"
                    return
                }
                self.onAdjusted()
                if autoApprove {
                    self.presentationMode.wrappedValue.dismiss()
                } else {
                    self.showAdjustPanel = false
                    self.loadRoute()
                }
            }
        }.resume()
    }
}

private class RouteTypedPolyline: MKPolyline {
    var lineKind: String = "outbound" // outbound | return | fallback
}

private struct TravelRouteMKMapView: UIViewRepresentable {
    let route: IOSExpenseRouteData
    let fallbackDestName: String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.showsCompass = true
        map.showsScale = true
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let key = "\(route.outboundTrail.count)|\(route.returnTrail.count)|\(route.startPoint?.lat ?? 0),\(route.startPoint?.lng ?? 0)|\(route.destPoint?.lat ?? 0),\(route.destPoint?.lng ?? 0)|\(fallbackDestName)"
        guard context.coordinator.lastRouteKey != key else { return }
        context.coordinator.lastRouteKey = key

        map.removeOverlays(map.overlays)
        map.removeAnnotations(map.annotations)

        var allCoords: [CLLocationCoordinate2D] = []

        if route.outboundTrail.count >= 2 {
            let coords = route.outboundTrail.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng) }
            allCoords.append(contentsOf: coords)
            let poly = RouteTypedPolyline(coordinates: coords, count: coords.count)
            poly.lineKind = "outbound"
            map.addOverlay(poly)
        } else if let sp = route.startPoint, let dp = route.destPoint {
            let coords = [
                CLLocationCoordinate2D(latitude: sp.lat, longitude: sp.lng),
                CLLocationCoordinate2D(latitude: dp.lat, longitude: dp.lng)
            ]
            allCoords.append(contentsOf: coords)
            let poly = RouteTypedPolyline(coordinates: coords, count: coords.count)
            poly.lineKind = "fallback"
            map.addOverlay(poly)
        }

        if route.returnTrail.count >= 2 {
            let coords = route.returnTrail.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng) }
            allCoords.append(contentsOf: coords)
            let poly = RouteTypedPolyline(coordinates: coords, count: coords.count)
            poly.lineKind = "return"
            map.addOverlay(poly)
        }

        if let sp = route.startPoint {
            let c = CLLocationCoordinate2D(latitude: sp.lat, longitude: sp.lng)
            allCoords.append(c)
            let ann = MKPointAnnotation()
            ann.coordinate = c
            ann.title = "Xuất phát: \(sp.name.isEmpty ? "Hub / Đầu ca" : sp.name)"
            ann.subtitle = sp.address
            map.addAnnotation(ann)
        }
        if let dp = route.destPoint {
            let c = CLLocationCoordinate2D(latitude: dp.lat, longitude: dp.lng)
            allCoords.append(c)
            let ann = MKPointAnnotation()
            ann.coordinate = c
            ann.title = "Điểm đến: \(dp.name.isEmpty ? fallbackDestName : dp.name)"
            ann.subtitle = dp.address
            map.addAnnotation(ann)
        }
        if route.outboundTrail.isEmpty, let lp = route.lastPoint {
            let c = CLLocationCoordinate2D(latitude: lp.lat, longitude: lp.lng)
            allCoords.append(c)
            let ann = MKPointAnnotation()
            ann.coordinate = c
            ann.title = "Vị trí GPS KTV gần nhất"
            map.addAnnotation(ann)
        }

        if !allCoords.isEmpty {
            var rect = MKMapRect.null
            for c in allCoords {
                let pt = MKMapPoint(c)
                rect = rect.union(MKMapRect(x: pt.x, y: pt.y, width: 1, height: 1))
            }
            if rect.size.width < 1500 && rect.size.height < 1500 {
                let region = MKCoordinateRegion(center: allCoords[0], latitudinalMeters: 1500, longitudinalMeters: 1500)
                map.setRegion(region, animated: false)
            } else {
                map.setVisibleMapRect(rect, edgePadding: UIEdgeInsets(top: 50, left: 40, bottom: 50, right: 40), animated: false)
            }
        }
    }

    class Coordinator: NSObject, MKMapViewDelegate {
        var lastRouteKey: String = ""
        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let poly = overlay as? RouteTypedPolyline {
                let r = MKPolylineRenderer(polyline: poly)
                switch poly.lineKind {
                case "return":
                    r.strokeColor = UIColor(red: 5/255, green: 150/255, blue: 105/255, alpha: 0.9)
                    r.lineWidth = 4
                    r.lineDashPattern = [8, 5]
                case "fallback":
                    r.strokeColor = UIColor(red: 217/255, green: 119/255, blue: 6/255, alpha: 0.85)
                    r.lineWidth = 3
                    r.lineDashPattern = [7, 6]
                default:
                    r.strokeColor = UIColor(red: 37/255, green: 99/255, blue: 235/255, alpha: 0.95)
                    r.lineWidth = 5
                }
                return r
            }
            return MKOverlayRenderer(overlay: overlay)
        }
    }
}
