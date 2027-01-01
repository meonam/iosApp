import SwiftUI
import UIKit

// MARK: - MÀN HÌNH PHÂN CA TRỰC KTV (ĐỒNG BỘ 1:1 THEO SHIFTSCHEDULESCREEN.KT TRÊN ANDROID)
public struct ShiftScheduleView: View {
    @ObservedObject var viewModel: ShiftViewModel
    var onBack: () -> Void

    // Dialog & Sheet States
    @State private var selectedCell: (employeeId: String, employeeName: String, dayKey: String, dayTitle: String, currentCode: String)? = nil
    @State private var showingEditSheet: Bool = false
    @State private var showingAddKtvSheet: Bool = false
    @State private var showingQuickAssignSheet: Bool = false
    @State private var showingConfirmCopyAlert: Bool = false
    @State private var ktvToDelete: ShiftEntry? = nil
    @State private var showingShareSheet: Bool = false
    @State private var shareText: String = ""
    @State private var showingOtApprovalSheet: Bool = false
    @State private var weeklyPreviewKtv: ShiftEntry? = nil

    // Quick Assign States
    @State private var quickAssignTargetId: String = "ALL" // "ALL" or employeeId
    @State private var quickAssignShiftCode: String = "S"
    @State private var quickAssignSelectedDays: Set<String> = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]

    // Add KTV States
    @State private var selectedCandidateForAdd: ShiftEntry? = nil
    @State private var addKtvSearchQuery: String = ""
    @State private var selectedParentCluster: String = "TẤT CẢ"
    @State private var selectedSubCluster: String = "TẤT CẢ"
    @State private var didInitLeaderCluster: Bool = false
    @State private var pendingOnsiteBaseCode: String? = nil
    @State private var onsiteUnitSearchQuery: String = ""
    @State private var scheduleViewMode: String = "CARD" // "CARD" (Thẻ 7 ngày) | "TABLE" (Bảng cố định cột trái)

    struct DaySelectionItem: Identifiable, Hashable {
        let key: String
        let name: String
        var id: String { key }
    }

    private let dayKeys = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
    private let dayNames = ["T2", "T3", "T4", "T5", "T6", "T7", "CN"]
    private let dayItems: [DaySelectionItem] = [
        DaySelectionItem(key: "mon", name: "T2"),
        DaySelectionItem(key: "tue", name: "T3"),
        DaySelectionItem(key: "wed", name: "T4"),
        DaySelectionItem(key: "thu", name: "T5"),
        DaySelectionItem(key: "fri", name: "T6"),
        DaySelectionItem(key: "sat", name: "T7"),
        DaySelectionItem(key: "sun", name: "CN")
    ]

    public init(viewModel: ShiftViewModel, onBack: @escaping () -> Void) {
        self.viewModel = viewModel
        self.onBack = onBack
    }

    // Màu mã ca làm việc chuẩn 1:1 theo Android
    private func shiftColor(for code: String) -> Color {
        switch code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
        case "S": return Color(hex: "#1565C0")        // Sáng - Blue
        case "C": return Color(hex: "#E65100")        // Chiều - Orange
        case "HC": return Color(hex: "#00695C")       // Hành chính - Teal
        case "SL", "S-LE", "S-LỄ", "S_LE": return Color(hex: "#BE123C")  // S-Lễ - Crimson
        case "CL", "C-LE", "C-LỄ", "C_LE": return Color(hex: "#6D28D9")  // C-Lễ - Violet
        case "HCL", "HC-LE", "HC-LỄ", "HC_LE": return Color(hex: "#0F766E") // HC-Lễ - Dark Teal
        case "T7": return Color(hex: "#EC4899")       // Sáng T7 - Hồng cánh sen
        case "TR": return Color(hex: "#C62828")       // Trực - Red
        case "NC": return Color(hex: "#757575")       // Nghỉ ca - Gray
        case "P": return Color(hex: "#2E7D32")        // Phép - Green
        case "NL", "LE": return Color(hex: "#AD1457") // Nghỉ lễ - Deep Pink
        case "NM": return Color(hex: "#00838F")       // Nghỉ mát - Cyan
        case "CT": return Color(hex: "#6A1B9A")       // Công tác - Purple
        case "H": return Color(hex: "#F9A825")        // Họp - Amber
        default: return Color(hex: "#90A4AE")
        }
    }

    public var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.appBackground.ignoresSafeArea()

                VStack(spacing: 0) {
                    // 1. TOP BAR CHUẨN ANDROID (XANH ĐẬM #002A8F)
                    topBarView(safeAreaTop: SafeAreaHelper.top(geometry))

                    if !viewModel.canAccessSchedule {
                        restrictedAccessView
                    } else {
                        // 2. THANH ĐIỀU HƯỚNG TUẦN (WEEK NAVIGATION BAR)
                        weekNavigationBar

                        // 3. DẢI MÃ CA CHÚ THÍCH (SHIFT LEGEND ROW)
                        shiftLegendRow
                        Divider().background(Color(hex: "#E2E8F0"))

                        // 4. THANH CÔNG CỤ QUẢN LÝ CA (ACTION TOOLBAR)
                        if viewModel.canEditShift {
                            editorToolbar
                        } else {
                            readOnlyBanner
                        }

                        // 5. THANH LỌC GOM THEO CỤM CHA + BẢNG PHÂN CA MA TRẬN
                        if viewModel.isLoading && (viewModel.currentWeekSchedule?.entries.isEmpty ?? true) {
                            Spacer()
                            ProgressView("Đang tải dữ liệu phân ca...")
                                .tint(Color.appPrimaryPink)
                            Spacer()
                        } else {
                            parentClusterFilterBar
                            scheduleMatrixGrid
                        }
                    }
                }

                // Toast thông báo thành công hoặc lỗi
                if let success = viewModel.successMessage {
                    toastBanner(text: success, isError: false)
                } else if let error = viewModel.errorMessage {
                    toastBanner(text: error, isError: true)
                }
            }
            .ignoresSafeArea(edges: .top)
        }
        .onAppear {
            if viewModel.isClusterViewScoped, let firstCluster = viewModel.allowedViewClusters.first {
                didInitLeaderCluster = true
                selectedParentCluster = firstCluster
                selectedSubCluster = "TẤT CẢ"
            }
            viewModel.fetchLeaderShiftPermissions()
            viewModel.fetchShiftSchedule()
            viewModel.loadApprovedOtBadges()
        }
        .onChange(of: viewModel.currentWeekOffset) { _ in
            viewModel.loadApprovedOtBadges()
        }
        .onChange(of: viewModel.managedClusterCodes) { _ in
            if viewModel.isClusterViewScoped {
                let allowed = viewModel.allowedViewClusters
                if let firstCluster = allowed.first, !allowed.contains(selectedParentCluster) {
                    didInitLeaderCluster = true
                    selectedParentCluster = firstCluster
                    selectedSubCluster = "TẤT CẢ"
                }
            }
        }
        .onChange(of: viewModel.allTechUsers.count) { _ in
            if viewModel.isClusterViewScoped {
                let allowed = viewModel.allowedViewClusters
                if let firstCluster = allowed.first, !allowed.contains(selectedParentCluster) {
                    didInitLeaderCluster = true
                    selectedParentCluster = firstCluster
                    selectedSubCluster = "TẤT CẢ"
                }
            }
        }
        // Gộp toàn bộ 5 .sheet vào 1 trình điều phối đơn lẻ tránh treo cảm ứng UIPresentationController trên iOS 18/26
        .sheet(item: Binding<ModalToken?>(
            get: {
                if showingOtApprovalSheet { return ModalToken("ot") }
                if showingEditSheet { return ModalToken("edit") }
                if weeklyPreviewKtv != nil { return ModalToken("weeklyKtv") }
                if showingAddKtvSheet { return ModalToken("addKtv") }
                if showingQuickAssignSheet { return ModalToken("quickAssign") }
                if showingShareSheet { return ModalToken("share") }
                return nil
            },
            set: { newVal in
                if newVal == nil {
                    showingOtApprovalSheet = false
                    showingEditSheet = false
                    weeklyPreviewKtv = nil
                    showingAddKtvSheet = false
                    showingQuickAssignSheet = false
                    showingShareSheet = false
                }
            }
        )) { token in
            switch token.id {
            case "weeklyKtv":
                if let ktv = weeklyPreviewKtv {
                    weeklyKtvPreviewSheet(entry: ktv)
                }
            case "ot":
                let df = DateFormatter()
                df.dateFormat = "yyyy-MM-dd"
                let todayIso = df.string(from: Date())
                let activeMonth: String = {
                    if viewModel.fullDateKeys.contains(todayIso) {
                        return String(todayIso.prefix(7))
                    }
                    if viewModel.fullDateKeys.count > 3 {
                        return String(viewModel.fullDateKeys[3].prefix(7))
                    }
                    return viewModel.fullDateKeys.first.map { String($0.prefix(7)) } ?? String(todayIso.prefix(7))
                }()
                OvertimeQuickApprovalSheet(
                    companyId: viewModel.companyId,
                    idToken: viewModel.freshIdToken,
                    initialMonth: activeMonth,
                    weekDateKeys: viewModel.fullDateKeys,
                    currentUserEmail: viewModel.user.email,
                    onDecisionSuccess: {
                        viewModel.loadApprovedOtBadges()
                    }
                )
            case "edit":
                if let cell = selectedCell {
                    editShiftCellSheet(cell: cell)
                }
            case "addKtv":
                addKtvSheetView
            case "quickAssign":
                quickAssignSheetView
            default:
                ActivityViewController(activityItems: [shareText])
            }
        }
        // Alert xác nhận sao chép tuần trước
        .alert("Sao chép phân ca tuần trước?", isPresented: $showingConfirmCopyAlert) {
            Button("Hủy", role: .cancel) { }
            Button("Sao chép", role: .destructive) {
                Task {
                    await viewModel.copyPreviousWeekSchedule()
                }
            }
        } message: {
            Text("Toàn bộ phân ca của tuần trước sẽ được áp dụng cho tuần này. Bạn có chắc chắn muốn tiếp tục?")
        }
        // Alert xác nhận xóa KTV khỏi tuần
        .alert(item: $ktvToDelete) { entry in
            Alert(
                title: Text("Xóa nhân sự khỏi lịch tuần?"),
                message: Text("Bạn có chắc chắn muốn xóa \(entry.employeeName) (\(entry.employeeId)) khỏi bảng phân ca tuần này?"),
                primaryButton: .destructive(Text("Xóa")) {
                    viewModel.deleteEmployee(employeeId: entry.employeeId)
                },
                secondaryButton: .cancel(Text("Hủy"))
            )
        }
    }

    // MARK: - TOP BAR
    private func topBarView(safeAreaTop: CGFloat) -> some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: safeAreaTop)

            HStack(spacing: 12) {
                Button(action: onBack) {
                    Image(systemName: "arrow.left")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.white)
                }

                Text("Phân Ca Trực KTV")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)

                Spacer()

                // Nút Lưu phân ca (chỉ hiển thị khi có quyền sửa)
                if viewModel.canEditShift {
                    Button(action: {
                        Task {
                            await viewModel.saveSchedule()
                        }
                    }) {
                        if viewModel.isSaving {
                            ProgressView()
                                .tint(.white)
                                .scaleEffect(0.9)
                        } else {
                            Image(systemName: "square.and.arrow.down.fill")
                                .font(.system(size: 19))
                                .foregroundColor(.white)
                        }
                    }
                    .frame(width: 36, height: 36)
                    .disabled(viewModel.isSaving || viewModel.isLoading)
                } else {
                    // Badge "Chỉ xem"
                    Text("Chỉ xem")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(Color(hex: "#B45309"))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color(hex: "#FEF3C7"))
                        .cornerRadius(6)
                }

                // Nút Duyệt OT nhanh (Admin / HelpDesk / Quản lý / Trưởng cụm / Người duyệt OT)
                if viewModel.hasGlobalShiftEdit || viewModel.canAccessOtApproval {
                    Button(action: {
                        self.showingOtApprovalSheet = true
                    }) {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 18))
                            .foregroundColor(Color(hex: "#FDE047"))
                    }
                    .frame(width: 34, height: 36)
                }

                // Nút Xuất CSV / Chia sẻ
                Button(action: {
                    self.shareText = viewModel.exportCsvString()
                    self.showingShareSheet = true
                }) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 18))
                        .foregroundColor(.white)
                }
                .frame(width: 36, height: 36)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(Color.appTopBarColor)
    }

    // MARK: - 2. WEEK NAVIGATION BAR
    private var weekNavigationBar: some View {
        HStack(spacing: 8) {
            // Nút Tuần trước
            Button(action: {
                viewModel.currentWeekOffset -= 1
                viewModel.fetchShiftSchedule()
            }) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .bold))
                    Text("Tuần trước")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundColor(Color.appSecondaryDarkBlue)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.appSurface)
                .cornerRadius(6)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.appSecondaryDarkBlue.opacity(0.6), lineWidth: 1))
            }

            Spacer()

            // Thông tin tuần hiện tại
            VStack(spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: "calendar")
                        .font(.system(size: 13))
                        .foregroundColor(Color.appSecondaryDarkBlue)
                    Text("Tuần \(String(format: "%02d", viewModel.currentWeekNumber))")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundColor(Color.appTextPrimary)
                }

                if !viewModel.weekDateRangeLabel.isEmpty {
                    Text(viewModel.weekDateRangeLabel)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(Color.appSecondaryDarkBlue)
                }
            }

            Spacer()

            // Nút Tuần sau
            Button(action: {
                viewModel.currentWeekOffset += 1
                viewModel.fetchShiftSchedule()
            }) {
                HStack(spacing: 4) {
                    Text("Tuần sau")
                        .font(.system(size: 12, weight: .semibold))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundColor(Color.appSecondaryDarkBlue)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.appSurface)
                .cornerRadius(6)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.appSecondaryDarkBlue.opacity(0.6), lineWidth: 1))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color.appSurfaceVariant)
        .border(Color.appCardBorder, width: 0.5)
    }

    // MARK: - 3. SHIFT LEGEND ROW
    private var shiftLegendRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ShiftCode.allCodes, id: \.self) { code in
                    HStack(spacing: 4) {
                        Text(code)
                            .font(.system(size: 10, weight: .black))
                            .foregroundColor(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(shiftColor(for: code))
                            .cornerRadius(4)

                        Text(ShiftCode.label(code))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(Color.appTextSecondary)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(Color.appSurface)
                    .cornerRadius(6)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.appCardBorder, lineWidth: 1))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .background(Color.appSurface)
    }

    // MARK: - 4. EDITOR TOOLBAR
    private var editorToolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // Nút Đồng bộ KTV
                Button(action: {
                    Task {
                        await viewModel.syncKtvUsers()
                    }
                }) {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 12, weight: .bold))
                        Text("Đồng Bộ KTV")
                            .font(.system(size: 11.5, weight: .bold))
                    }
                    .foregroundColor(Color.appSecondaryDarkBlue)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.appSurface)
                    .cornerRadius(6)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.appSecondaryDarkBlue, lineWidth: 1))
                }

                // Nút Thêm KTV
                Button(action: { showingAddKtvSheet = true }) {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .bold))
                        Text("Thêm KTV")
                            .font(.system(size: 11.5, weight: .bold))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.appDarkButtonBackground)
                    .cornerRadius(6)
                }

                // Nút Gán ca nhanh
                Button(action: { showingQuickAssignSheet = true }) {
                    HStack(spacing: 4) {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 12))
                        Text("Gán ca nhanh")
                            .font(.system(size: 11.5, weight: .bold))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color(hex: "#D97706"))
                    .cornerRadius(6)
                }

                // Nút Sao chép tuần trước
                Button(action: { showingConfirmCopyAlert = true }) {
                    HStack(spacing: 4) {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 11.5))
                        Text("Sao chép tuần trước")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundColor(Color.appSecondaryDarkBlue)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.appSurface)
                    .cornerRadius(6)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.appSecondaryDarkBlue, lineWidth: 1))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .background(Color.appSurfaceVariant)
    }

    private var readOnlyBanner: some View {
        HStack(spacing: 6) {
            Image(systemName: "lock.fill")
                .font(.system(size: 13))
                .foregroundColor(Color(hex: "#D97706"))

            Text("Chế độ chỉ xem. Chỉ Quản trị viên (Admin), HelpDesk, Quản lý hoặc Trưởng Cụm mới có quyền phân ca trực.")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(Color(hex: "#92400E"))

            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color.dynamic(light: "#FFFBEB", dark: "#2D2206"))
        .cornerRadius(6)
        .padding(8)
    }

    private func parentClusterOf(_ raw: String) -> String {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if clean.isEmpty { return "Khác" }
        return clean.contains("-") ? String(clean.split(separator: "-").first ?? "") : clean
    }

    private var parentClusterStats: [(code: String, count: Int, subs: [(code: String, count: Int, isLeader: Bool)])] {
        let allEntries = (viewModel.currentWeekSchedule?.entries ?? []).filter { viewModel.canViewEntry($0) }
        var grouped: [String: [ShiftEntry]] = [:]
        for e in allEntries {
            let p = parentClusterOf(e.maKhuVuc)
            grouped[p, default: []].append(e)
        }
        var sortedKeys = grouped.keys.filter { $0 != "Khác" }.sorted()
        if grouped["Khác"] != nil { sortedKeys.append("Khác") }
        return sortedKeys.map { parent in
            let list = grouped[parent] ?? []
            var subCounts: [String: Int] = [:]
            for e in list {
                let raw = e.maKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                let key = raw.isEmpty ? "Khác" : raw
                subCounts[key, default: 0] += 1
            }
            let subs = subCounts.keys.sorted { a, b in
                let aLead = a == parent ? 0 : 1
                let bLead = b == parent ? 0 : 1
                if aLead != bLead { return aLead < bLead }
                return a < b
            }.map { (code: $0, count: subCounts[$0] ?? 0, isLeader: $0 == parent) }
            return (code: parent, count: list.count, subs: subs)
        }
    }

    private var activeSubClusters: [(code: String, count: Int, isLeader: Bool)] {
        if selectedParentCluster == "TẤT CẢ" || selectedParentCluster == "Khác" { return [] }
        return parentClusterStats.first(where: { $0.code == selectedParentCluster })?.subs ?? []
    }

    private var parentClusterFilterBar: some View {
        let stats = parentClusterStats
        let allCount = (viewModel.currentWeekSchedule?.entries ?? []).filter { viewModel.canViewEntry($0) }.count
        let subs = activeSubClusters
        return Group {
            if !stats.isEmpty {
                VStack(spacing: 0) {
                    // Tầng 1: Cụm cha (KTV / Trưởng cụm chỉ thấy cụm của mình, ẩn nút TẤT CẢ)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            if !viewModel.isClusterViewScoped {
                                let isAllSel = selectedParentCluster == "TẤT CẢ"
                                Button(action: {
                                    selectedParentCluster = "TẤT CẢ"
                                    selectedSubCluster = "TẤT CẢ"
                                }) {
                                    Text("TẤT CẢ (\(allCount))")
                                        .font(.system(size: 11.5, weight: isAllSel ? .bold : .medium))
                                        .foregroundColor(isAllSel ? .white : Color.appTextPrimary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(isAllSel ? Color.appSecondaryDarkBlue : Color.appSurfaceVariant)
                                        .cornerRadius(14)
                                }
                            }
                            ForEach(stats, id: \.code) { item in
                                let isSel = selectedParentCluster == item.code
                                Button(action: {
                                    selectedParentCluster = item.code
                                    selectedSubCluster = "TẤT CẢ"
                                }) {
                                    Text(item.code == "Khác" ? "Khác (\(item.count))" : "Cụm \(item.code) (\(item.count))")
                                        .font(.system(size: 11.5, weight: isSel ? .bold : .medium))
                                        .foregroundColor(isSel ? .white : Color.appTextPrimary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(isSel ? Color.appSecondaryDarkBlue : Color.appSurfaceVariant)
                                        .cornerRadius(14)
                                }
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                    }
                    .background(Color.appSurface)

                    // Tầng 2: Nhóm con (hiển thị ngay bên dưới khi nhấp vào Cụm cha)
                    if !subs.isEmpty {
                        Divider().background(Color(hex: "#E2E8F0"))
                        let parentTotal = stats.first(where: { $0.code == selectedParentCluster })?.count ?? 0
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                Text("↳ Nhóm con:")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(Color(hex: "#0E7490"))

                                let isSubAll = selectedSubCluster == "TẤT CẢ"
                                Button(action: { selectedSubCluster = "TẤT CẢ" }) {
                                    Text("Tất cả \(selectedParentCluster) (\(parentTotal))")
                                        .font(.system(size: 11, weight: isSubAll ? .bold : .medium))
                                        .foregroundColor(isSubAll ? .white : Color(hex: "#155E75"))
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(isSubAll ? Color(hex: "#0891B2") : Color(hex: "#ECFEFF"))
                                        .cornerRadius(12)
                                }

                                ForEach(subs, id: \.code) { sub in
                                    let isSubSel = selectedSubCluster == sub.code
                                    let lbl = sub.isLeader ? "👑 Trưởng cụm (\(sub.code)) (\(sub.count))" : "\(sub.code) (\(sub.count))"
                                    Button(action: { selectedSubCluster = sub.code }) {
                                        Text(lbl)
                                            .font(.system(size: 11, weight: isSubSel ? .bold : .medium))
                                            .foregroundColor(isSubSel ? .white : (sub.isLeader ? Color(hex: "#92400E") : Color(hex: "#155E75")))
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 4)
                                            .background(isSubSel ? Color(hex: "#0891B2") : (sub.isLeader ? Color(hex: "#FFFBEB") : Color(hex: "#ECFEFF")))
                                            .cornerRadius(12)
                                    }
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                        }
                        .background(Color.dynamic(light: "#F0F9FF", dark: "#0F172A"))
                    }
                }
            }
        }
    }

    // MARK: - 5. SCHEDULE MATRIX GRID
    private var scheduleMatrixGrid: some View {
        let rawEntries = (viewModel.currentWeekSchedule?.entries ?? []).filter { viewModel.canViewEntry($0) }
        let selUp = selectedParentCluster.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let subUp = selectedSubCluster.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let entries = rawEntries.filter { e in
            let rawUp = e.maKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let matchParent: Bool
            if selectedParentCluster == "TẤT CẢ" { matchParent = true }
            else if selectedParentCluster == "Khác" { matchParent = rawUp.isEmpty }
            else { matchParent = rawUp == selUp || rawUp.hasPrefix("\(selUp)-") }
            let matchSub = selectedSubCluster == "TẤT CẢ" || rawUp == subUp
            return matchParent && matchSub
        }.sorted { a, b in
            let pA = parentClusterOf(a.maKhuVuc)
            let pB = parentClusterOf(b.maKhuVuc)
            if pA != pB {
                if pA == "Khác" { return false }
                if pB == "Khác" { return true }
                return pA < pB
            }
            let rA = a.maKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let rB = b.maKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let lA = (!rA.isEmpty && !rA.contains("-")) ? 0 : 1
            let lB = (!rB.isEmpty && !rB.contains("-")) ? 0 : 1
            if lA != lB { return lA < lB }
            if rA != rB { return rA < rB }
            return a.employeeName.localizedCaseInsensitiveCompare(b.employeeName) == .orderedAscending
        }
        let labels = viewModel.shortDateLabels
        let todayKeyStr: String = {
            let df = DateFormatter()
            df.dateFormat = "yyyy-MM-dd"
            return df.string(from: Date())
        }()

        return VStack(spacing: 0) {
            // Thanh chuyển nhanh 2 chế độ xem: Thẻ 7 ngày (không cần vuốt ngang) ↔ Bảng cố định cột trái
            HStack(spacing: 6) {
                Text("Hiển thị:")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Color.appTextSecondary)

                Button(action: { withAnimation(.easeInOut(duration: 0.15)) { scheduleViewMode = "CARD" } }) {
                    HStack(spacing: 4) {
                        Image(systemName: "rectangle.grid.1x2.fill")
                            .font(.system(size: 10.5))
                        Text("Thẻ 7 ngày")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundColor(scheduleViewMode == "CARD" ? .white : Color.appSecondaryDarkBlue)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(scheduleViewMode == "CARD" ? Color.appHeaderDarkNavy : Color.appSurface)
                    .cornerRadius(7)
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.appHeaderDarkNavy.opacity(0.35), lineWidth: 0.8))
                }
                .buttonStyle(PlainButtonStyle())

                Button(action: { withAnimation(.easeInOut(duration: 0.15)) { scheduleViewMode = "TABLE" } }) {
                    HStack(spacing: 4) {
                        Image(systemName: "tablecells.fill")
                            .font(.system(size: 10.5))
                        Text("Bảng cố định")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundColor(scheduleViewMode == "TABLE" ? .white : Color.appSecondaryDarkBlue)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(scheduleViewMode == "TABLE" ? Color.appHeaderDarkNavy : Color.appSurface)
                    .cornerRadius(7)
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.appHeaderDarkNavy.opacity(0.35), lineWidth: 0.8))
                }
                .buttonStyle(PlainButtonStyle())

                Spacer()

                Text("\(entries.count) KTV")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(Color.appTextSecondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.appSurfaceVariant)
            .overlay(Divider(), alignment: .bottom)

            if entries.isEmpty {
                Spacer()
                Text("Chưa có nhân viên nào trong danh sách. Nhấn 'Thêm KTV' hoặc 'Đồng Bộ KTV' để bắt đầu.")
                    .font(.system(size: 13))
                    .foregroundColor(.gray)
                    .multilineTextAlignment(.center)
                    .padding(24)
                Spacer()
            } else if scheduleViewMode == "CARD" {
                // CHẾ ĐỘ 1: THẺ KTV 7 NGÀY (KHÔNG CẦN VUỐT NGANG, CHẠM TRỰC TIẾP TỪNG NGÀY)
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(spacing: 8) {
                        ForEach(Array(entries.enumerated()), id: \.element.employeeId) { _, entry in
                            let myEmailLow = viewModel.user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                            let entryEmailLow = entry.employeeEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                            let isSelf = (!myEmailLow.isEmpty && !entryEmailLow.isEmpty && entryEmailLow == myEmailLow) ||
                                         (entryEmailLow.isEmpty && !myEmailLow.isEmpty && entry.employeeId.lowercased() == myEmailLow) ||
                                         (entryEmailLow.isEmpty && !viewModel.user.fullName.isEmpty && entry.employeeName.lowercased() == viewModel.user.fullName.lowercased())
                            let rawKvUp = entry.maKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                            let parentKv = parentClusterOf(rawKvUp)
                            let isLeaderRow = !rawKvUp.isEmpty && !entryEmailLow.isEmpty && viewModel.parentLeaderByCluster[parentKv] == entryEmailLow
                            let monthOtHrs = viewModel.monthlyOtHoursByEmail[entryEmailLow] ?? 0
                            let rowEditable = viewModel.canEditShift && viewModel.canEditEntry(entry)

                            VStack(alignment: .leading, spacing: 7) {
                                // Hàng đầu thẻ: Tên KTV + MNV + Cụm + OT + nút Xóa
                                HStack(alignment: .center, spacing: 6) {
                                    Button(action: { weeklyPreviewKtv = entry }) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 4) {
                                                Text(isLeaderRow ? "👑 \(entry.employeeName)" : entry.employeeName)
                                                    .font(.system(size: 13.5, weight: .bold))
                                                    .foregroundColor(Color(hex: "#002A8F"))
                                                    .lineLimit(1)
                                                Image(systemName: "chevron.right")
                                                    .font(.system(size: 9.5, weight: .bold))
                                                    .foregroundColor(.gray)
                                            }
                                            HStack(spacing: 5) {
                                                Text("MNV: \(entry.employeeId)")
                                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                                    .foregroundColor(Color.appTextSecondary)
                                                Text(entry.maKhuVuc.isEmpty ? "Chưa gán" : "Cụm \(entry.maKhuVuc)")
                                                    .font(.system(size: 10, weight: .bold))
                                                    .foregroundColor(entry.maKhuVuc.isEmpty ? .gray : Color.appSecondaryDarkBlue)
                                                    .padding(.horizontal, 5)
                                                    .padding(.vertical, 1.5)
                                                    .background(entry.maKhuVuc.isEmpty ? Color.appSurfaceVariant : Color.dynamic(light: "#E0F2FE", dark: "#1E3A8A"))
                                                    .cornerRadius(4)
                                                if monthOtHrs > 0 {
                                                    let otLbl = monthOtHrs.truncatingRemainder(dividingBy: 1) == 0
                                                        ? "\(Int(monthOtHrs))h"
                                                        : String(format: "%.1fh", monthOtHrs)
                                                    Text("⏱️ OT \(otLbl)")
                                                        .font(.system(size: 9.5, weight: .bold))
                                                        .foregroundColor(monthOtHrs >= 32 ? Color(hex: "#BE123C") : Color(hex: "#7C3AED"))
                                                        .padding(.horizontal, 5)
                                                        .padding(.vertical, 1.5)
                                                        .background(monthOtHrs >= 32 ? Color(hex: "#FFE4E6") : Color(hex: "#F3E8FF"))
                                                        .cornerRadius(4)
                                                }
                                            }
                                        }
                                    }
                                    .buttonStyle(PlainButtonStyle())

                                    Spacer(minLength: 4)

                                    if viewModel.canEditShift && rowEditable {
                                        Button(action: { self.ktvToDelete = entry }) {
                                            Image(systemName: "trash")
                                                .font(.system(size: 12.5))
                                                .foregroundColor(Color(hex: "#EF4444"))
                                                .frame(width: 28, height: 28)
                                                .background(Color(hex: "#FEE2E2").opacity(0.6))
                                                .cornerRadius(6)
                                        }
                                        .buttonStyle(PlainButtonStyle())
                                    }
                                }

                                // 7 ô ngày T2 -> CN chia đều 100% chiều ngang
                                HStack(spacing: 4) {
                                    ForEach(0..<dayKeys.count, id: \.self) { dIdx in
                                        let shortKey = dayKeys[dIdx]
                                        let fullKey = viewModel.fullDateKeys.indices.contains(dIdx) ? viewModel.fullDateKeys[dIdx] : ""
                                        let labelDate = labels.indices.contains(dIdx) ? labels[dIdx] : ""
                                        let fullLabelDate = viewModel.dateLabels.indices.contains(dIdx) ? viewModel.dateLabels[dIdx] : ""
                                        let shortDateKey = labelDate.replacingOccurrences(of: "/", with: "-")
                                        let isToday = !fullKey.isEmpty && fullKey == todayKeyStr

                                        let code = (!fullKey.isEmpty ? entry.days[fullKey] : nil)
                                            ?? entry.days[shortKey]
                                            ?? (!labelDate.isEmpty ? entry.days[labelDate] : nil)
                                            ?? (!fullLabelDate.isEmpty ? entry.days[fullLabelDate] : nil)
                                            ?? (!shortDateKey.isEmpty ? entry.days[shortDateKey] : nil)
                                            ?? ""
                                        let otHours: Double = (!entryEmailLow.isEmpty && !fullKey.isEmpty)
                                            ? (viewModel.approvedOtMap["\(entryEmailLow)|\(fullKey)"] ?? 0)
                                            : 0
                                        let onsiteUnit: String = {
                                            if !fullKey.isEmpty, let v = entry.onsiteUnits[fullKey], !v.isEmpty { return v }
                                            if let v = entry.onsiteUnits[shortKey], !v.isEmpty { return v }
                                            if !labelDate.isEmpty, let v = entry.onsiteUnits[labelDate], !v.isEmpty { return v }
                                            return ""
                                        }()
                                        let shortDayNum = labelDate.components(separatedBy: "/").first ?? labelDate

                                        Button(action: {
                                            if rowEditable {
                                                let title = "\(dayNames[dIdx]) (\(labelDate))"
                                                self.selectedCell = (entry.employeeId, entry.employeeName, shortKey, title, code)
                                                self.showingEditSheet = true
                                            }
                                        }) {
                                            VStack(spacing: 2) {
                                                Text(dayNames[dIdx])
                                                    .font(.system(size: 10, weight: .bold))
                                                    .foregroundColor(isToday ? Color.appPrimaryPink : (dIdx >= 5 ? Color(hex: "#B45309") : Color.appTextSecondary))
                                                Text(shortDayNum)
                                                    .font(.system(size: 9, weight: .medium))
                                                    .foregroundColor(isToday ? Color.appPrimaryPink : Color.gray)
                                                if code.isEmpty {
                                                    Text("-")
                                                        .font(.system(size: 11, weight: .semibold))
                                                        .foregroundColor(Color(hex: "#94A3B8"))
                                                        .frame(height: 20)
                                                } else {
                                                    Text(ShiftCode.shortLabel(code))
                                                        .font(.system(size: 10.5, weight: .black))
                                                        .foregroundColor(.white)
                                                        .lineLimit(1)
                                                        .minimumScaleFactor(0.75)
                                                        .frame(maxWidth: .infinity)
                                                        .frame(height: 20)
                                                        .padding(.horizontal, 2)
                                                        .background(shiftColor(for: code))
                                                        .cornerRadius(5)
                                                }
                                                if otHours > 0 {
                                                    let otStr = otHours.truncatingRemainder(dividingBy: 1) == 0 ? "+\(Int(otHours))h" : String(format: "+%.1fh", otHours)
                                                    Text(otStr)
                                                        .font(.system(size: 8.5, weight: .bold))
                                                        .foregroundColor(Color(hex: "#7C3AED"))
                                                        .lineLimit(1)
                                                } else if !onsiteUnit.isEmpty {
                                                    Circle()
                                                        .fill(Color(hex: "#D97706"))
                                                        .frame(width: 5, height: 5)
                                                }
                                            }
                                            .padding(.vertical, 5)
                                            .padding(.horizontal, 2)
                                            .frame(maxWidth: .infinity)
                                            .background(isToday ? Color.appPrimaryPink.opacity(0.08) : Color.appSurfaceVariant.opacity(0.55))
                                            .cornerRadius(7)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 7)
                                                    .stroke(isToday ? Color.appPrimaryPink : Color.appCardBorder.opacity(0.7), lineWidth: isToday ? 1.2 : 0.6)
                                            )
                                        }
                                        .buttonStyle(PlainButtonStyle())
                                    }
                                }
                            }
                            .padding(10)
                            .background(isSelf ? Color.dynamic(light: "#FFFBEB", dark: "#3E381E") : Color.appSurface)
                            .cornerRadius(11)
                            .overlay(
                                RoundedRectangle(cornerRadius: 11)
                                    .stroke(isSelf ? Color(hex: "#F59E0B") : Color.appCardBorder, lineWidth: isSelf ? 1.2 : 0.8)
                            )
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 8)
                }
            } else {
                // CHẾ ĐỘ 2: BẢNG CỐ ĐỊNH CỘT TRÁI (FREEZE PANES — TÊN KTV + MNV + CỤM LUÔN ĐỨNG YÊN KHI VUỐT T2..CN)
                let leftColWidth: CGFloat = 142
                let dayColWidth: CGFloat = 58
                let rowHeight: CGFloat = 50

                ScrollView(.vertical, showsIndicators: true) {
                    HStack(alignment: .top, spacing: 0) {
                        // CỘT TRÁI CỐ ĐỊNH (KHÔNG CUỘN NGANG)
                        LazyVStack(alignment: .leading, spacing: 0) {
                            headerCell("KTV / MNV", width: leftColWidth)
                                .background(Color.appHeaderDarkNavy)

                            ForEach(Array(entries.enumerated()), id: \.element.employeeId) { idx, entry in
                                let myEmailLow = viewModel.user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                                let entryEmailLow = entry.employeeEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                                let isSelf = (!myEmailLow.isEmpty && !entryEmailLow.isEmpty && entryEmailLow == myEmailLow) ||
                                             (entryEmailLow.isEmpty && !myEmailLow.isEmpty && entry.employeeId.lowercased() == myEmailLow) ||
                                             (entryEmailLow.isEmpty && !viewModel.user.fullName.isEmpty && entry.employeeName.lowercased() == viewModel.user.fullName.lowercased())
                                let rowBg = isSelf ? Color.dynamic(light: "#FFF9C4", dark: "#3E381E") : (idx % 2 == 0 ? Color.appSurface : Color.appSurfaceVariant)
                                let rawKvUp = entry.maKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                                let parentKv = parentClusterOf(rawKvUp)
                                let isLeaderRow = !rawKvUp.isEmpty && !entryEmailLow.isEmpty && viewModel.parentLeaderByCluster[parentKv] == entryEmailLow
                                let monthOtHrs = viewModel.monthlyOtHoursByEmail[entryEmailLow] ?? 0

                                Button(action: { weeklyPreviewKtv = entry }) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(isLeaderRow ? "👑 \(entry.employeeName)" : entry.employeeName)
                                            .font(.system(size: 11.5, weight: .bold))
                                            .foregroundColor(Color(hex: "#002A8F"))
                                            .lineLimit(1)
                                        HStack(spacing: 4) {
                                            Text("\(entry.employeeId) • \(entry.maKhuVuc.isEmpty ? "—" : entry.maKhuVuc)")
                                                .font(.system(size: 9.5, weight: .medium))
                                                .foregroundColor(Color.appTextSecondary)
                                                .lineLimit(1)
                                            if monthOtHrs > 0 {
                                                let otLbl = monthOtHrs.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(monthOtHrs))h" : String(format: "%.1fh", monthOtHrs)
                                                Text("OT \(otLbl)")
                                                    .font(.system(size: 8.5, weight: .bold))
                                                    .foregroundColor(Color(hex: "#7C3AED"))
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 7)
                                    .frame(width: leftColWidth, height: rowHeight, alignment: .leading)
                                    .background(rowBg)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(PlainButtonStyle())
                                .border(Color.appCardBorder, width: 0.5)
                            }
                        }
                        .frame(width: leftColWidth, alignment: .leading)
                        .overlay(
                            Rectangle()
                                .fill(Color.appHeaderDarkNavy.opacity(0.25))
                                .frame(width: 1.5),
                            alignment: .trailing
                        )

                        // PHẦN PHẢI VUỐT NGANG (7 NGÀY T2..CN + XÓA)
                        ScrollView(.horizontal, showsIndicators: true) {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                HStack(spacing: 0) {
                                    ForEach(0..<dayKeys.count, id: \.self) { idx in
                                        let dateStr = labels.indices.contains(idx) ? labels[idx] : ""
                                        let fullKey = viewModel.fullDateKeys.indices.contains(idx) ? viewModel.fullDateKeys[idx] : ""
                                        let isToday = !fullKey.isEmpty && fullKey == todayKeyStr
                                        headerCell("\(dayNames[idx])\n\(dateStr)", width: dayColWidth)
                                            .background(isToday ? Color.appPrimaryPink : Color.appHeaderDarkNavy)
                                    }
                                    if viewModel.canEditShift {
                                        headerCell("Xóa", width: 42)
                                            .background(Color.appHeaderDarkNavy)
                                    }
                                }

                                ForEach(Array(entries.enumerated()), id: \.element.employeeId) { idx, entry in
                                    let myEmailLow = viewModel.user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                                    let entryEmailLow = entry.employeeEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                                    let isSelf = (!myEmailLow.isEmpty && !entryEmailLow.isEmpty && entryEmailLow == myEmailLow) ||
                                                 (entryEmailLow.isEmpty && !myEmailLow.isEmpty && entry.employeeId.lowercased() == myEmailLow) ||
                                                 (entryEmailLow.isEmpty && !viewModel.user.fullName.isEmpty && entry.employeeName.lowercased() == viewModel.user.fullName.lowercased())
                                    let rowBg = isSelf ? Color.dynamic(light: "#FFF9C4", dark: "#3E381E") : (idx % 2 == 0 ? Color.appSurface : Color.appSurfaceVariant)

                                    HStack(spacing: 0) {
                                        ForEach(0..<dayKeys.count, id: \.self) { dIdx in
                                            let shortKey = dayKeys[dIdx]
                                            let fullKey = viewModel.fullDateKeys.indices.contains(dIdx) ? viewModel.fullDateKeys[dIdx] : ""
                                            let labelDate = labels.indices.contains(dIdx) ? labels[dIdx] : ""
                                            let fullLabelDate = viewModel.dateLabels.indices.contains(dIdx) ? viewModel.dateLabels[dIdx] : ""
                                            let shortDateKey = labelDate.replacingOccurrences(of: "/", with: "-")

                                            let code = (!fullKey.isEmpty ? entry.days[fullKey] : nil)
                                                ?? entry.days[shortKey]
                                                ?? (!labelDate.isEmpty ? entry.days[labelDate] : nil)
                                                ?? (!fullLabelDate.isEmpty ? entry.days[fullLabelDate] : nil)
                                                ?? (!shortDateKey.isEmpty ? entry.days[shortDateKey] : nil)
                                                ?? ""

                                            let rowEditable = viewModel.canEditShift && viewModel.canEditEntry(entry)
                                            let otHours: Double = (!entryEmailLow.isEmpty && !fullKey.isEmpty)
                                                ? (viewModel.approvedOtMap["\(entryEmailLow)|\(fullKey)"] ?? 0)
                                                : 0
                                            let onsiteUnit: String = {
                                                if !fullKey.isEmpty, let v = entry.onsiteUnits[fullKey], !v.isEmpty { return v }
                                                if let v = entry.onsiteUnits[shortKey], !v.isEmpty { return v }
                                                if !labelDate.isEmpty, let v = entry.onsiteUnits[labelDate], !v.isEmpty { return v }
                                                return ""
                                            }()
                                            shiftCell(
                                                code: code,
                                                otHours: otHours,
                                                onsiteUnit: onsiteUnit,
                                                width: dayColWidth,
                                                height: rowHeight,
                                                isEditable: rowEditable
                                            ) {
                                                if rowEditable {
                                                    let title = "\(dayNames[dIdx]) (\(labelDate))"
                                                    self.selectedCell = (entry.employeeId, entry.employeeName, shortKey, title, code)
                                                    self.showingEditSheet = true
                                                }
                                            }
                                            .border(Color.appCardBorder, width: 0.5)
                                        }

                                        if viewModel.canEditShift {
                                            let rowCanDel = viewModel.canEditEntry(entry)
                                            BoxView(width: 42, height: rowHeight) {
                                                if rowCanDel {
                                                    Button(action: { self.ktvToDelete = entry }) {
                                                        Image(systemName: "trash")
                                                            .font(.system(size: 13))
                                                            .foregroundColor(Color(hex: "#EF4444"))
                                                    }
                                                } else {
                                                    Image(systemName: "lock.fill")
                                                        .font(.system(size: 11))
                                                        .foregroundColor(Color.gray.opacity(0.4))
                                                }
                                            }
                                            .border(Color.appCardBorder, width: 0.5)
                                        }
                                    }
                                    .background(rowBg)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    private func headerCell(_ title: String, width: CGFloat) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .bold))
            .foregroundColor(.white)
            .multilineTextAlignment(.center)
            .frame(width: width, height: 44, alignment: .center)
            .border(Color.white.opacity(0.2), width: 0.5)
    }

    private func shiftCell(code: String, otHours: Double = 0, onsiteUnit: String = "", width: CGFloat, height: CGFloat, isEditable: Bool, onClick: @escaping () -> Void) -> some View {
        Button(action: onClick) {
            VStack(spacing: 1) {
                if code.isEmpty {
                    if otHours <= 0 {
                        Text("-")
                            .font(.system(size: 12))
                            .foregroundColor(Color(hex: "#94A3B8"))
                    }
                } else {
                    Text(ShiftCode.shortLabel(code))
                        .font(.system(size: (otHours > 0 || ShiftCode.isHolidayWork(code)) ? 9.5 : 12, weight: .black))
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .padding(.horizontal, 5)
                        .padding(.vertical, otHours > 0 ? 1.5 : 3)
                        .background(shiftColor(for: code))
                        .cornerRadius(6)
                }
                if !onsiteUnit.isEmpty {
                    let upOnsite = onsiteUnit.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                    let isMissingSpecificUnit = upOnsite == "ONSITE" || upOnsite == "ONSITE_CHUNG" || upOnsite == "TẠI ĐIỂM BÁN" || upOnsite == "TAI DIEM BAN"
                    let shortOnsite = isMissingSpecificUnit
                        ? "Chưa chọn ĐV"
                        : onsiteUnit
                            .replacingOccurrences(of: "^\\d+\\s*-\\s*", with: "", options: .regularExpression)
                            .replacingOccurrences(of: "^Co\\.opmart\\s+", with: "CM ", options: [.regularExpression, .caseInsensitive])
                    Text(isMissingSpecificUnit ? "⚠️ Chưa chọn ĐV" : "📍\(shortOnsite)")
                        .font(.system(size: 7.5, weight: .bold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .padding(.horizontal, 3)
                        .padding(.vertical, 0.5)
                        .background(isMissingSpecificUnit ? Color(hex: "#D97706") : Color(hex: "#0F766E"))
                        .cornerRadius(3)
                }
                if otHours > 0 {
                    let hStr = otHours.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(otHours))h" : String(format: "%.1fh", otHours)
                    Text("⚡+\(hStr)")
                        .font(.system(size: 8.5, weight: .heavy))
                        .foregroundColor(.white)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color(hex: "#7C3AED"))
                        .cornerRadius(4)
                }
            }
            .frame(width: width, height: height)
            .overlay(
                RoundedRectangle(cornerRadius: 2)
                    .stroke(otHours > 0 ? Color(hex: "#7C3AED") : Color.clear, lineWidth: otHours > 0 ? 1.2 : 0)
            )
            .contentShape(Rectangle())
        }
        .disabled(!isEditable)
    }

    // MARK: - SHEET: SỬA CA LÀM VIỆC CỦA 1 Ô (HỖ TRỢ S-ONSITE / C-ONSITE BẮT BUỘC CHỌN SIÊU THỊ CỤ THỂ)
    // MARK: - SHEET XEM LỊCH PHÂN CA 1 TUẦN CỦA 1 KTV (CHẠM TÊN KTV)
    private func weeklyKtvPreviewSheet(entry: ShiftEntry) -> some View {
        let latest = (viewModel.currentWeekSchedule?.entries ?? []).first(where: { $0.employeeId == entry.employeeId }) ?? entry
        let rowEditable = viewModel.canEditShift && viewModel.canEditEntry(latest)
        let fullDayNames = ["Thứ 2", "Thứ 3", "Thứ 4", "Thứ 5", "Thứ 6", "Thứ 7", "Chủ Nhật"]
        let labels = viewModel.dateLabels

        return NavigationView {
            ScrollView {
                VStack(spacing: 8) {
                    HStack {
                        Text((latest.maKhuVuc.isEmpty ? "" : "Cụm \(latest.maKhuVuc) • ") + viewModel.weekDisplayLabel)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.secondary)
                        Spacer()
                        if rowEditable {
                            Text("Chạm ngày để đổi ca")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(Color(hex: "#2563EB"))
                        }
                    }
                    .padding(.bottom, 4)

                    ForEach(0..<dayKeys.count, id: \.self) { dIdx in
                        weeklyKtvDayRow(latest: latest, dIdx: dIdx, fullDayName: fullDayNames[dIdx], labels: labels, rowEditable: rowEditable)
                    }
                }
                .padding(16)
            }
            .navigationTitle("📅 \(latest.employeeName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { weeklyPreviewKtv = nil }
                }
            }
        }
    }

    private func weeklyKtvDayRow(latest: ShiftEntry, dIdx: Int, fullDayName: String, labels: [String], rowEditable: Bool) -> some View {
        let shortKey = dayKeys[dIdx]
        let fullKey = viewModel.fullDateKeys.indices.contains(dIdx) ? viewModel.fullDateKeys[dIdx] : ""
        let labelDate = labels.indices.contains(dIdx) ? labels[dIdx] : ""
        let shortDateKey = labelDate.replacingOccurrences(of: "/", with: "-")
        let code = (!fullKey.isEmpty ? latest.days[fullKey] : nil)
            ?? latest.days[shortKey]
            ?? (!labelDate.isEmpty ? latest.days[labelDate] : nil)
            ?? (!shortDateKey.isEmpty ? latest.days[shortDateKey] : nil)
            ?? ""
        let onsiteUnit: String = {
            if !fullKey.isEmpty, let v = latest.onsiteUnits[fullKey], !v.isEmpty { return v }
            if let v = latest.onsiteUnits[shortKey], !v.isEmpty { return v }
            if !labelDate.isEmpty, let v = latest.onsiteUnits[labelDate], !v.isEmpty { return v }
            return ""
        }()
        let em = latest.employeeEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let otHours: Double = (!em.isEmpty && !fullKey.isEmpty) ? (viewModel.approvedOtMap["\(em)|\(fullKey)"] ?? 0) : 0
        let badgeColor = code.isEmpty ? Color.gray : shiftColor(for: code)
        let descBase = code.isEmpty ? "Chưa xếp ca" : ShiftCode.label(code)
        let onsiteSuffix = onsiteUnit.isEmpty ? "" : " • 📍 \(onsiteUnit)"
        let otSuffix = otHours > 0 ? " • ⏱️ OT \(otHours.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(otHours))h" : String(format: "%.1fh", otHours))" : ""
        let fullDesc = descBase + onsiteSuffix + otSuffix

        return Button(action: {
            if rowEditable {
                let title = "\(dayNames[dIdx]) (\(labelDate))"
                self.selectedCell = (latest.employeeId, latest.employeeName, shortKey, title, code)
                self.weeklyPreviewKtv = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    self.showingEditSheet = true
                }
            }
        }) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(fullDayName) (\(labelDate))")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Color.appTextPrimary)
                    Text(fullDesc)
                        .font(.system(size: 11.5))
                        .foregroundColor(Color.appTextSecondary)
                        .lineLimit(2)
                }
                Spacer()
                Text(code.isEmpty ? "—" : ShiftCode.shortLabel(code))
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(badgeColor)
                    .cornerRadius(6)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(code.isEmpty ? Color.appSurfaceVariant : badgeColor.opacity(0.10))
            .cornerRadius(10)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(code.isEmpty ? Color.appCardBorder : badgeColor.opacity(0.35), lineWidth: 1))
        }
        .buttonStyle(PlainButtonStyle())
        .disabled(!rowEditable)
    }

    private func editShiftCellSheet(cell: (employeeId: String, employeeName: String, dayKey: String, dayTitle: String, currentCode: String)) -> some View {
        let currentEntry = viewModel.currentWeekSchedule?.entries.first(where: { $0.employeeId == cell.employeeId })
        let currentOnsiteUnit: String = {
            guard let e = currentEntry else { return "" }
            let cleanDk = cell.dayKey.lowercased()
            if let v = e.onsiteUnits[cleanDk], !v.isEmpty { return v }
            if let idx = dayKeys.firstIndex(of: cleanDk), viewModel.fullDateKeys.indices.contains(idx),
               let fv = e.onsiteUnits[viewModel.fullDateKeys[idx]], !fv.isEmpty { return fv }
            return ""
        }()

        return VStack(spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(pendingOnsiteBaseCode != nil ? "Chọn Siêu thị (\(pendingOnsiteBaseCode!)-Onsite)" : "Chọn Ca Trực")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(.white)
                    Text("\(cell.employeeName) • \(cell.dayTitle)")
                        .font(.system(size: 12.5))
                        .foregroundColor(.white.opacity(0.85))
                }
                Spacer()
                Button(action: {
                    pendingOnsiteBaseCode = nil
                    onsiteUnitSearchQuery = ""
                    showingEditSheet = false
                }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 24))
                        .foregroundColor(.white.opacity(0.85))
                }
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 20)
            .background(
                LinearGradient(colors: [Color(hex: "#003087"), Color(hex: "#1565C0")], startPoint: .leading, endPoint: .trailing)
            )
            .onAppear {
                if viewModel.onsiteUnitOptions.isEmpty {
                    Task { await viewModel.fetchOnsiteUnitOptions() }
                }
            }

            if let baseCode = pendingOnsiteBaseCode {
                let q = onsiteUnitSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let filteredUnits = Array((q.isEmpty ? viewModel.onsiteUnitOptions : viewModel.onsiteUnitOptions.filter { $0.lowercased().contains(q) }).prefix(50))

                HStack {
                    Image(systemName: "magnifyingglass").foregroundColor(.gray)
                    TextField("Tìm mã / tên siêu thị (VD: 503, Bình Dương...)", text: $onsiteUnitSearchQuery)
                        .font(.system(size: 13.5))
                }
                .padding(10)
                .background(Color(hex: "#F8FAFC"))
                .cornerRadius(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#CBD5E1"), lineWidth: 1))
                .padding(.horizontal, 20)

                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(filteredUnits, id: \.self) { unitLabel in
                            let isCurUnit = (unitLabel == currentOnsiteUnit && cell.currentCode == baseCode)
                            Button(action: {
                                viewModel.updateShiftCode(employeeId: cell.employeeId, dayKey: cell.dayKey, newCode: baseCode, onsiteUnit: unitLabel)
                                pendingOnsiteBaseCode = nil
                                onsiteUnitSearchQuery = ""
                                showingEditSheet = false
                            }) {
                                HStack {
                                    Text("📍 \(unitLabel)")
                                        .font(.system(size: 13.5, weight: isCurUnit ? .bold : .medium))
                                        .foregroundColor(Color(hex: "#065F46"))
                                    Spacer()
                                    if isCurUnit {
                                        Image(systemName: "checkmark.circle.fill").foregroundColor(Color(hex: "#0D9488"))
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .background(isCurUnit ? Color(hex: "#ECFDF5") : Color.white)
                                .cornerRadius(8)
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#A7F3D0"), lineWidth: 1))
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                }

                Button(action: {
                    pendingOnsiteBaseCode = nil
                    onsiteUnitSearchQuery = ""
                }) {
                    Text("← Quay lại chọn ca")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundColor(Color(hex: "#1565C0"))
                }
                .padding(.bottom, 10)
            } else {
                // Nút Xóa ca ngày này
                Button(action: {
                    viewModel.updateShiftCode(employeeId: cell.employeeId, dayKey: cell.dayKey, newCode: "", onsiteUnit: nil)
                    showingEditSheet = false
                }) {
                    HStack {
                        Image(systemName: "trash")
                        Text("— Xóa phân ca ngày này —")
                            .font(.system(size: 14, weight: .bold))
                    }
                    .foregroundColor(.red)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Color.red.opacity(0.08))
                    .cornerRadius(8)
                }
                .padding(.horizontal, 20)

                // Danh sách ca Onsite (bắt buộc chọn siêu thị cụ thể) + các mã ca chuẩn
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach([
                            ("S", "S-Onsite (Sáng tại Siêu thị)"),
                            ("C", "C-Onsite (Chiều tại Siêu thị)")
                        ], id: \.0) { item in
                            let baseCode = item.0
                            let titleTxt = item.1
                            let isSelOnsite = (cell.currentCode == baseCode && !currentOnsiteUnit.isEmpty)
                            Button(action: {
                                onsiteUnitSearchQuery = ""
                                pendingOnsiteBaseCode = baseCode
                            }) {
                                HStack(spacing: 12) {
                                    Text("\(baseCode)-OS")
                                        .font(.system(size: 11.5, weight: .black))
                                        .foregroundColor(.white)
                                        .frame(width: 44, height: 32)
                                        .background(Color(hex: "#0D9488"))
                                        .cornerRadius(6)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("📍 \(titleTxt)")
                                            .font(.system(size: 13.5, weight: .bold))
                                            .foregroundColor(Color(hex: "#0F766E"))
                                        if isSelOnsite {
                                            Text(currentOnsiteUnit)
                                                .font(.system(size: 11.5))
                                                .foregroundColor(Color(hex: "#065F46"))
                                        }
                                    }

                                    Spacer()

                                    if isSelOnsite {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundColor(Color(hex: "#0D9488"))
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(isSelOnsite ? Color(hex: "#F0FDFA") : Color.white)
                                .cornerRadius(8)
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(isSelOnsite ? Color(hex: "#0D9488") : Color(hex: "#CCFBF1"), lineWidth: 1))
                            }
                        }

                        ForEach(ShiftCode.allCodes, id: \.self) { code in
                            let isSelected = (code == cell.currentCode && currentOnsiteUnit.isEmpty)
                            Button(action: {
                                viewModel.updateShiftCode(employeeId: cell.employeeId, dayKey: cell.dayKey, newCode: code, onsiteUnit: nil)
                                showingEditSheet = false
                            }) {
                                HStack(spacing: 12) {
                                    Text(ShiftCode.shortLabel(code))
                                        .font(.system(size: 11.5, weight: .black))
                                        .foregroundColor(.white)
                                        .frame(minWidth: 46, minHeight: 32)
                                        .padding(.horizontal, 4)
                                        .background(shiftColor(for: code))
                                        .cornerRadius(6)

                                    Text(ShiftCode.label(code))
                                        .font(.system(size: 14, weight: isSelected ? .bold : .medium))
                                        .foregroundColor(isSelected ? Color.appSecondaryDarkBlue : Color(hex: "#1E293B"))

                                    Spacer()

                                    if isSelected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundColor(Color.appSecondaryDarkBlue)
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(isSelected ? Color(hex: "#EFF6FF") : Color.white)
                                .cornerRadius(8)
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(isSelected ? Color.appSecondaryDarkBlue : Color(hex: "#E2E8F0"), lineWidth: 1))
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
        }
    }

    // MARK: - SHEET: THÊM KTV VÀO BẢNG (CHỌN TỪ HỒ SƠ KTV THEO PHẠM VI CỤM)
    private var addKtvSheetView: some View {
        let existingIds = Set((viewModel.currentWeekSchedule?.entries ?? []).map { $0.employeeId.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) })
        let scopedPool = viewModel.isScopedLeaderEditor
            ? viewModel.allTechUsers.filter { viewModel.canEditEntry($0) }
            : viewModel.allTechUsers
        let candidates = scopedPool.filter { !existingIds.contains($0.employeeId.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)) }
        let q = addKtvSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filteredPool = q.isEmpty ? scopedPool : scopedPool.filter { u in
            u.employeeName.lowercased().contains(q) ||
            u.employeeId.lowercased().contains(q) ||
            u.maKhuVuc.lowercased().contains(q) ||
            u.employeeEmail.lowercased().contains(q)
        }

        return VStack(spacing: 12) {
            HStack {
                Text("Thêm KTV Vào Bảng")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(.white)
                Spacer()
                Button(action: { showingAddKtvSheet = false }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 24))
                        .foregroundColor(.white.opacity(0.85))
                }
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 20)
            .background(
                LinearGradient(colors: [Color(hex: "#003087"), Color(hex: "#1565C0")], startPoint: .leading, endPoint: .trailing)
            )

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Chọn Kỹ thuật viên thuộc phạm vi:")
                        .font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    Text("Còn \(candidates.count)/\(scopedPool.count) KTV")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundColor(candidates.isEmpty ? Color(hex: "#16A34A") : Color.appSecondaryDarkBlue)
                }

                TextField("Tìm theo tên, MNV, cụm...", text: $addKtvSearchQuery)
                    .textFieldStyle(RoundedBorderTextFieldStyle())

                ScrollView {
                    LazyVStack(spacing: 6) {
                        if filteredPool.isEmpty {
                            Text("Không tìm thấy KTV phù hợp trong phạm vi quản lý.")
                                .font(.system(size: 12.5))
                                .foregroundColor(.gray)
                                .padding(.vertical, 20)
                        } else {
                            ForEach(Array(filteredPool.prefix(50)), id: \.employeeId) { u in
                                let isAlreadyInShift = existingIds.contains(u.employeeId.lowercased().trimmingCharacters(in: .whitespacesAndNewlines))
                                let isSelected = selectedCandidateForAdd?.employeeId == u.employeeId
                                Button(action: {
                                    if !isAlreadyInShift {
                                        selectedCandidateForAdd = u
                                    }
                                }) {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("\(u.employeeName) (MNV: \(u.employeeId))")
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundColor(isAlreadyInShift ? .gray : Color.appTextPrimary)
                                            Text("\(u.maKhuVuc.isEmpty ? "Chưa gán cụm" : "Cụm \(u.maKhuVuc)") • \(u.donVi)")
                                                .font(.system(size: 11))
                                                .foregroundColor(.gray)
                                        }
                                        Spacer()
                                        if isAlreadyInShift {
                                            Text("✓ Đã có")
                                                .font(.system(size: 11, weight: .medium))
                                                .foregroundColor(.gray)
                                        } else if isSelected {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundColor(Color.appSecondaryDarkBlue)
                                        } else {
                                            Text("+ Chọn")
                                                .font(.system(size: 11.5, weight: .bold))
                                                .foregroundColor(Color.appSecondaryDarkBlue)
                                        }
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(isSelected ? Color(hex: "#EFF6FF") : Color.appSurface)
                                    .cornerRadius(8)
                                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(isSelected ? Color.appSecondaryDarkBlue : Color.appCardBorder, lineWidth: 1))
                                }
                                .disabled(isAlreadyInShift)
                            }
                        }
                    }
                }
                .frame(maxHeight: 240)

                if let picked = selectedCandidateForAdd {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("🔒 Hồ sơ đã chọn: \(picked.employeeName) • MNV \(picked.employeeId) • \(picked.maKhuVuc.isEmpty ? picked.donVi : "Cụm \(picked.maKhuVuc)")")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(Color(hex: "#1E3A8A"))
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(hex: "#EFF6FF"))
                    .cornerRadius(8)
                }

                Button(action: {
                    if let picked = selectedCandidateForAdd {
                        viewModel.addEmployee(
                            employeeId: picked.employeeId,
                            employeeName: picked.employeeName,
                            maKhuVuc: picked.maKhuVuc,
                            donVi: picked.donVi,
                            employeeEmail: picked.employeeEmail
                        )
                        selectedCandidateForAdd = nil
                        addKtvSearchQuery = ""
                        showingAddKtvSheet = false
                    }
                }) {
                    Text("+ Thêm KTV Vào Bảng")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(selectedCandidateForAdd == nil ? Color.gray : Color.appDarkButtonBackground)
                        .cornerRadius(10)
                }
                .disabled(selectedCandidateForAdd == nil)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
    }

    // MARK: - SHEET: GÁN CA NHANH (QUICK ASSIGN)
    private var quickAssignSheetView: some View {
        let editableEntries = (viewModel.currentWeekSchedule?.entries ?? []).filter { viewModel.canEditEntry($0) }
        return VStack(spacing: 16) {
            HStack {
                Text("⚡ Gán Ca Nhanh Hàng Loạt")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(.white)
                Spacer()
                Button(action: { showingQuickAssignSheet = false }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 24))
                        .foregroundColor(.white.opacity(0.85))
                }
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 20)
            .background(
                LinearGradient(colors: [Color(hex: "#003087"), Color(hex: "#1565C0")], startPoint: .leading, endPoint: .trailing)
            )

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Chọn nhân viên (khóa theo phạm vi cụm của Trưởng Cụm)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Áp dụng cho nhân viên:")
                            .font(.system(size: 13, weight: .semibold))

                        Picker("Nhân viên", selection: $quickAssignTargetId) {
                            Text("Tất cả KTV trong phạm vi (\(editableEntries.count))").tag("ALL")
                            ForEach(Array(editableEntries.prefix(50)), id: \.employeeId) { e in
                                Text("\(e.employeeName) (\(e.employeeId))").tag(e.employeeId)
                            }
                        }
                        .pickerStyle(MenuPickerStyle())
                        .frame(maxWidth: .infinity)
                        .padding(8)
                        .background(Color.appSurface)
                        .cornerRadius(8)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.appCardBorder, lineWidth: 1))
                    }

                    // Chọn mã ca
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Mã ca làm việc:")
                            .font(.system(size: 13, weight: .semibold))

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(ShiftCode.allCodes, id: \.self) { code in
                                    let isSel = quickAssignShiftCode == code
                                    Button(action: { quickAssignShiftCode = code }) {
                                        VStack(spacing: 2) {
                                            Text(code)
                                                .font(.system(size: 13, weight: .black))
                                                .foregroundColor(.white)
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 4)
                                                .background(shiftColor(for: code))
                                                .cornerRadius(4)
                                            Text(ShiftCode.label(code))
                                                .font(.system(size: 10))
                                                .foregroundColor(isSel ? Color.appSecondaryDarkBlue : .gray)
                                        }
                                        .padding(6)
                                        .background(isSel ? Color.dynamic(light: "#EFF6FF", dark: "#1E3A8A") : Color.appSurface)
                                        .cornerRadius(8)
                                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(isSel ? Color.appSecondaryDarkBlue : Color.appCardBorder, lineWidth: 1.5))
                                    }
                                }
                            }
                        }
                    }

                    // Chọn ngày áp dụng
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Các ngày trong tuần:")
                            .font(.system(size: 13, weight: .semibold))

                        HStack(spacing: 8) {
                            ForEach(dayItems) { day in
                                dayToggleButton(day: day)
                            }
                        }
                    }

                    Button(action: {
                        let target = quickAssignTargetId == "ALL" ? nil : quickAssignTargetId
                        viewModel.quickAssign(
                            targetEmployeeId: target,
                            shiftCode: quickAssignShiftCode,
                            days: Array(quickAssignSelectedDays)
                        )
                        showingQuickAssignSheet = false
                    }) {
                        Text("Áp Dụng Phân Ca")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color(hex: "#D97706"))
                            .cornerRadius(10)
                    }
                    .padding(.top, 8)
                }
                .padding(20)
            }
        }
    }

    @ViewBuilder
    private func dayToggleButton(day: DaySelectionItem) -> some View {
        let isSel = quickAssignSelectedDays.contains(day.key)
        Button(action: {
            if isSel {
                quickAssignSelectedDays.remove(day.key)
            } else {
                quickAssignSelectedDays.insert(day.key)
            }
        }) {
            Text(day.name)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(isSel ? .white : Color.appTextSecondary)
                .frame(maxWidth: .infinity)
                .frame(height: 38)
                .background(isSel ? Color.appDarkButtonBackground : Color.appSurfaceVariant)
                .cornerRadius(8)
        }
    }

    // MARK: - RESTRICTED ACCESS VIEW
    private var restrictedAccessView: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 54))
                .foregroundColor(Color(hex: "#EF4444"))

            Text("Truy Cập Bị Giới Hạn")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(Color.appTextPrimary)

            Text("Chức năng Lịch trực & Phân ca kỹ thuật chỉ dành cho Kỹ thuật viên, Chuyên viên và Ban quản lý. Người dùng thông thường không có quyền truy cập.")
                .font(.system(size: 13))
                .foregroundColor(.gray)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            Button(action: onBack) {
                Text("Quay lại")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 10)
                    .background(Color.appDarkButtonBackground)
                    .cornerRadius(8)
            }
            Spacer()
        }
    }

    // MARK: - TOAST BANNER
    private func toastBanner(text: String, isError: Bool) -> some View {
        VStack {
            HStack(spacing: 8) {
                Image(systemName: isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    .foregroundColor(.white)
                Text(text)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(isError ? Color.red : Color(hex: "#10B981"))
            .cornerRadius(8)
            .shadow(radius: 4)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            Spacer()
        }
        .transition(.move(edge: .top).combined(with: .opacity))
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                viewModel.successMessage = nil
                viewModel.errorMessage = nil
            }
        }
    }
}

// Helper container
private struct BoxView<Content: View>: View {
    let width: CGFloat
    let height: CGFloat
    let content: () -> Content

    init(width: CGFloat, height: CGFloat, @ViewBuilder content: @escaping () -> Content) {
        self.width = width
        self.height = height
        self.content = content
    }

    var body: some View {
        ZStack {
            content()
        }
        .frame(width: width, height: height)
    }
}

// Share Sheet Helper
private struct ActivityViewController: UIViewControllerRepresentable {
    var activityItems: [Any]
    var applicationActivities: [UIActivity]? = nil

    func makeUIViewController(context: UIViewControllerRepresentableContext<ActivityViewController>) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: applicationActivities)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: UIViewControllerRepresentableContext<ActivityViewController>) {}
}

// MARK: - SHEET QUẢN LÝ & DUYỆT OT TRÊN iOS
private struct IosOtEntryItem: Identifiable {
    let id = UUID()
    let fullName: String
    let date: String
    let otHours: Double
    let startTime: String
}

private struct IosOtRequestItem: Identifiable {
    let id: String
    let reason: String
    let location: String
    let proposerName: String
    let proposerEmail: String
    let status: String
    let rejectReason: String
    let entries: [IosOtEntryItem]
}

private struct IosOtCandidateItem: Identifiable {
    var id: String { email }
    let email: String
    let fullName: String
    let employeeCode: String
    let cluster: String
    let shiftCode: String
    let isHolidayWork: Bool
    let totalHours: Double
    let remainingHours: Double
    let tier: String
    let badge: String
    let blockReason: String
}

private struct IosOtDraftEntryItem: Identifiable {
    let id = UUID()
    let email: String
    let employeeCode: String
    let fullName: String
    let date: String
    let otHours: Double
    let startTime: String
}

private struct IosOtTimesheetRowItem: Identifiable {
    var id: String { email }
    let email: String
    let employeeCode: String
    let fullName: String
    let title: String
    let c1NormalDay: Double
    let c2OffDay: Double
    let c3HolidayDay: Double
    let c4NormalNightNoDayOt: Double
    let c5NormalNightWithDayOt: Double
    let c6OffNight: Double
    let c7HolidayNight: Double
    let totalHours: Double
    let over40Limit: Bool
    let convertedWorkDays: Double
    let missingGpsCount: Int
}

private struct OvertimeQuickApprovalSheet: View {
    let companyId: String
    let idToken: String
    let initialMonth: String
    var weekDateKeys: [String] = []
    var currentUserEmail: String = ""
    let onDecisionSuccess: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var month: String = ""
    @State private var activeTab: Int = 0 // 0: Phiếu OT, 1: Bảng OT Tháng
    @State private var loading: Bool = true
    @State private var errorMsg: String? = nil
    @State private var requests: [IosOtRequestItem] = []
    @State private var canApprove: Bool = false
    @State private var canPropose: Bool = false
    @State private var isAdmin: Bool = false
    @State private var isClusterLeader: Bool = false
    @State private var rejectTarget: IosOtRequestItem? = nil
    @State private var rejectReason: String = ""
    @State private var deleteTarget: IosOtRequestItem? = nil
    @State private var statusBanner: String? = nil
    @State private var isDeciding: Bool = false
    @State private var loadGeneration: Int = 0

    // Monthly OT Timesheet (Tab 1)
    @State private var timesheetMode: String = "RECONCILED"
    @State private var timesheetLoading: Bool = false
    @State private var timesheetError: String? = nil
    @State private var timesheetRows: [IosOtTimesheetRowItem] = []

    // Inline Create OT Form (tránh nested .sheet trên iOS 18/26)
    @State private var isCreatingOt: Bool = false
    @State private var createReason: String = ""
    @State private var createLocation: String = ""
    @State private var createDate: String = ""
    @State private var createStartTime: String = "17:30"
    @State private var createOtHours: String = "4"
    @State private var candidateSearch: String = ""
    @State private var candidatesLoading: Bool = false
    @State private var candidatesError: String? = nil
    @State private var candidates: [IosOtCandidateItem] = []
    @State private var draftEntries: [IosOtDraftEntryItem] = []
    @State private var isSubmittingCreate: Bool = false

    private var activeToken: String {
        let saved = (UserDefaults.standard.string(forKey: "saved_auth_token") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return saved.isEmpty ? idToken : saved
    }

    private func vnDate(_ iso: String) -> String {
        let p = iso.prefix(10).split(separator: "-")
        return p.count == 3 ? "\(p[2])/\(p[1])/\(p[0])" : iso
    }

    private func vnShortDate(_ iso: String) -> String {
        let p = iso.prefix(10).split(separator: "-")
        return p.count == 3 ? "\(p[2])/\(p[1])" : iso
    }

    private func vnMonth(_ ym: String) -> String {
        let p = ym.split(separator: "-")
        return p.count == 2 ? "\(p[1])/\(p[0])" : ym
    }

    private func fmtHours(_ h: Double) -> String {
        h.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(h))h" : String(format: "%.1fh", h)
    }

    private func shiftMonth(_ ym: String, delta: Int) -> String {
        let p = ym.split(separator: "-")
        guard p.count == 2, var y = Int(p[0]), var m = Int(p[1]) else { return ym }
        m += delta
        while m < 1 { m += 12; y -= 1 }
        while m > 12 { m -= 12; y += 1 }
        return String(format: "%04d-%02d", y, m)
    }

    private func loadRequests() {
        let targetMonth = month.isEmpty ? initialMonth : month
        let comp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let base = ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let mEnc = targetMonth.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "\(base)/api/companies/\(comp)/overtime/requests?month=\(mEnc)") else { return }
        loadGeneration += 1
        let gen = loadGeneration
        loading = true
        errorMsg = nil
        var req = URLRequest(url: url)
        req.setValue("Bearer \(activeToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        Task {
            guard let (data, resp) = await DatabaseHelper.executeSafeRequest(req),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                await MainActor.run {
                    guard self.loadGeneration == gen else { return }
                    self.loading = false
                    self.errorMsg = "Không thể kết nối máy chủ."
                }
                return
            }
            if !(200...299).contains(resp.statusCode) || (json["success"] as? Bool) != true {
                let err = (json["error"] as? String) ?? "Lỗi tải phiếu OT (HTTP \(resp.statusCode))"
                await MainActor.run {
                    guard self.loadGeneration == gen else { return }
                    self.loading = false
                    self.errorMsg = err
                }
                return
            }
            let roleObj = json["role"] as? [String: Any] ?? [:]
            let approveFlag = (roleObj["canApprove"] as? Bool) ?? false
            let proposeFlag = (roleObj["canPropose"] as? Bool) ?? false
            let adminFlag = (roleObj["isAdmin"] as? Bool) ?? false
            let leaderFlag = (roleObj["isClusterLeader"] as? Bool) ?? false
            let arr = json["requests"] as? [[String: Any]] ?? []
            let parsed: [IosOtRequestItem] = arr.map { o in
                let eArr = o["entries"] as? [[String: Any]] ?? []
                let entries = eArr.map { eo in
                    IosOtEntryItem(
                        fullName: (eo["fullName"] as? String) ?? "",
                        date: (eo["date"] as? String) ?? "",
                        otHours: (eo["otHours"] as? Double) ?? Double(eo["otHours"] as? Int ?? 0),
                        startTime: (eo["startTime"] as? String) ?? "17:30"
                    )
                }
                return IosOtRequestItem(
                    id: (o["id"] as? String) ?? UUID().uuidString,
                    reason: (o["reason"] as? String) ?? "",
                    location: (o["location"] as? String) ?? "",
                    proposerName: (o["proposerName"] as? String) ?? "",
                    proposerEmail: (o["proposerEmail"] as? String) ?? "",
                    status: ((o["status"] as? String) ?? "PENDING").uppercased(),
                    rejectReason: (o["rejectReason"] as? String) ?? "",
                    entries: entries
                )
            }
            await MainActor.run {
                guard self.loadGeneration == gen else { return }
                self.loading = false
                self.canApprove = approveFlag
                self.canPropose = proposeFlag
                self.isAdmin = adminFlag
                self.isClusterLeader = leaderFlag
                self.requests = parsed
            }
        }
    }

    private func loadTimesheet() {
        let targetMonth = month.isEmpty ? initialMonth : month
        let comp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let base = ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let mEnc = targetMonth.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let modeEnc = timesheetMode.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "\(base)/api/companies/\(comp)/overtime/monthly-timesheet?month=\(mEnc)&mode=\(modeEnc)") else { return }
        timesheetLoading = true
        timesheetError = nil
        var req = URLRequest(url: url)
        req.setValue("Bearer \(activeToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        Task {
            guard let (data, resp) = await DatabaseHelper.executeSafeRequest(req),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                await MainActor.run {
                    self.timesheetLoading = false
                    self.timesheetError = "Không thể kết nối máy chủ."
                }
                return
            }
            if !(200...299).contains(resp.statusCode) || (json["success"] as? Bool) != true {
                await MainActor.run {
                    self.timesheetLoading = false
                    self.timesheetError = (json["error"] as? String) ?? "Lỗi tải bảng công OT (HTTP \(resp.statusCode))"
                }
                return
            }
            let arr = json["rows"] as? [[String: Any]] ?? []
            let parsed: [IosOtTimesheetRowItem] = arr.map { o in
                let missingArr = o["missingGpsDays"] as? [[String: Any]] ?? []
                return IosOtTimesheetRowItem(
                    email: (o["email"] as? String) ?? "",
                    employeeCode: (o["employeeCode"] as? String) ?? "",
                    fullName: (o["fullName"] as? String) ?? "",
                    title: (o["title"] as? String) ?? "KTV",
                    c1NormalDay: (o["c1_normalDay"] as? Double) ?? Double(o["c1_normalDay"] as? Int ?? 0),
                    c2OffDay: (o["c2_offDay"] as? Double) ?? Double(o["c2_offDay"] as? Int ?? 0),
                    c3HolidayDay: (o["c3_holidayDay"] as? Double) ?? Double(o["c3_holidayDay"] as? Int ?? 0),
                    c4NormalNightNoDayOt: (o["c4_normalNightNoDayOt"] as? Double) ?? Double(o["c4_normalNightNoDayOt"] as? Int ?? 0),
                    c5NormalNightWithDayOt: (o["c5_normalNightWithDayOt"] as? Double) ?? Double(o["c5_normalNightWithDayOt"] as? Int ?? 0),
                    c6OffNight: (o["c6_offNight"] as? Double) ?? Double(o["c6_offNight"] as? Int ?? 0),
                    c7HolidayNight: (o["c7_holidayNight"] as? Double) ?? Double(o["c7_holidayNight"] as? Int ?? 0),
                    totalHours: (o["totalHours"] as? Double) ?? Double(o["totalHours"] as? Int ?? 0),
                    over40Limit: (o["over40Limit"] as? Bool) ?? false,
                    convertedWorkDays: (o["convertedWorkDays"] as? Double) ?? Double(o["convertedWorkDays"] as? Int ?? 0),
                    missingGpsCount: missingArr.count
                )
            }
            await MainActor.run {
                self.timesheetLoading = false
                self.timesheetRows = parsed
            }
        }
    }

    private func loadCandidates(for dateStr: String) {
        let clean = dateStr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count == 10 else { return }
        let comp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let base = ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let dEnc = clean.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "\(base)/api/companies/\(comp)/overtime/candidates?date=\(dEnc)") else { return }
        candidatesLoading = true
        candidatesError = nil
        var req = URLRequest(url: url)
        req.setValue("Bearer \(activeToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        Task {
            guard let (data, resp) = await DatabaseHelper.executeSafeRequest(req),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                await MainActor.run {
                    self.candidatesLoading = false
                    self.candidatesError = "Không thể kết nối máy chủ."
                }
                return
            }
            if !(200...299).contains(resp.statusCode) || (json["success"] as? Bool) != true {
                await MainActor.run {
                    self.candidatesLoading = false
                    self.candidatesError = (json["error"] as? String) ?? "Lỗi tải danh sách KTV (HTTP \(resp.statusCode))"
                }
                return
            }
            let arr = json["candidates"] as? [[String: Any]] ?? []
            let parsed: [IosOtCandidateItem] = arr.map { o in
                IosOtCandidateItem(
                    email: (o["email"] as? String) ?? "",
                    fullName: (o["fullName"] as? String) ?? "",
                    employeeCode: (o["employeeCode"] as? String) ?? "",
                    cluster: (o["cluster"] as? String) ?? "",
                    shiftCode: (o["shiftCode"] as? String) ?? "",
                    isHolidayWork: (o["isHolidayWork"] as? Bool) ?? false,
                    totalHours: (o["totalHours"] as? Double) ?? Double(o["totalHours"] as? Int ?? 0),
                    remainingHours: (o["remainingHours"] as? Double) ?? Double(o["remainingHours"] as? Int ?? 40),
                    tier: ((o["tier"] as? String) ?? "RECOMMENDED").uppercased(),
                    badge: (o["badge"] as? String) ?? "",
                    blockReason: (o["blockReason"] as? String) ?? ""
                )
            }
            await MainActor.run {
                self.candidatesLoading = false
                self.candidates = parsed
            }
        }
    }

    private func submitCreateRequest() {
        let r = createReason.trimmingCharacters(in: .whitespacesAndNewlines)
        let loc = createLocation.trimmingCharacters(in: .whitespacesAndNewlines)
        if r.isEmpty {
            candidatesError = "Vui lòng nhập Lý do làm thêm giờ."
            return
        }
        if loc.isEmpty {
            candidatesError = "Vui lòng nhập Địa điểm làm thêm giờ."
            return
        }
        if draftEntries.isEmpty {
            candidatesError = "Vui lòng chọn ít nhất 1 KTV."
            return
        }
        let targetMonth = String(draftEntries[0].date.prefix(7))
        let comp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let base = ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(base)/api/companies/\(comp)/overtime/requests") else { return }
        isSubmittingCreate = true
        candidatesError = nil
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(activeToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let entriesPayload: [[String: Any]] = draftEntries.map { e in
            [
                "email": e.email,
                "employeeCode": e.employeeCode,
                "fullName": e.fullName,
                "title": "KTV",
                "date": e.date,
                "otHours": e.otHours,
                "startTime": e.startTime
            ]
        }
        let body: [String: Any] = [
            "month": targetMonth,
            "reason": r,
            "location": loc,
            "entries": entriesPayload
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        Task {
            let result = await DatabaseHelper.executeSafeRequest(req)
            await MainActor.run {
                self.isSubmittingCreate = false
                guard let (data, resp) = result,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    self.candidatesError = "Không thể kết nối máy chủ."
                    return
                }
                if !(200...299).contains(resp.statusCode) || (json["success"] as? Bool) != true {
                    self.candidatesError = (json["error"] as? String) ?? "Lỗi tạo phiếu OT (HTTP \(resp.statusCode))."
                    return
                }
                self.statusBanner = "✅ Đã gửi phiếu đề xuất OT!"
                self.isCreatingOt = false
                self.draftEntries = []
                self.createReason = ""
                self.createLocation = ""
                self.month = targetMonth
                self.loadRequests()
                self.onDecisionSuccess()
            }
        }
    }

    private func deleteOtRequest(requestId: String) {
        guard !isDeciding else { return }
        let comp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let base = ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let rEnc = requestId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "\(base)/api/companies/\(comp)/overtime/requests/\(rEnc)") else { return }
        isDeciding = true
        errorMsg = nil
        statusBanner = nil
        var req = URLRequest(url: url)
        req.httpMethod = "DELETE"
        req.setValue("Bearer \(activeToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        Task {
            let result = await DatabaseHelper.executeSafeRequest(req)
            await MainActor.run {
                self.isDeciding = false
                self.deleteTarget = nil
                guard let (data, resp) = result,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    self.errorMsg = "Không thể kết nối máy chủ."
                    return
                }
                if !(200...299).contains(resp.statusCode) || (json["success"] as? Bool) != true {
                    self.errorMsg = (json["error"] as? String) ?? "Không thể xóa phiếu OT (HTTP \(resp.statusCode))."
                    return
                }
                self.statusBanner = "Đã xóa phiếu OT."
                self.loadRequests()
                self.onDecisionSuccess()
            }
        }
    }

    private func sendDecision(requestId: String, decision: String, reason: String = "") {
        guard !isDeciding else { return }
        let comp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let base = ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let rEnc = requestId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "\(base)/api/companies/\(comp)/overtime/requests/\(rEnc)/decision") else { return }
        isDeciding = true
        errorMsg = nil
        statusBanner = nil
        var req = URLRequest(url: url)
        req.httpMethod = "PATCH"
        req.setValue("Bearer \(activeToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = ["decision": decision]
        if !reason.isEmpty { body["rejectReason"] = reason }
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        Task {
            let result = await DatabaseHelper.executeSafeRequest(req)
            await MainActor.run {
                self.isDeciding = false
                guard let (data, resp) = result,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    self.errorMsg = "Không thể kết nối máy chủ."
                    return
                }
                if !(200...299).contains(resp.statusCode) || (json["success"] as? Bool) != true {
                    self.errorMsg = (json["error"] as? String) ?? "Không thể xử lý phiếu OT (HTTP \(resp.statusCode))."
                    return
                }
                self.statusBanner = decision == "APPROVE" ? "✅ Đã duyệt phiếu OT & đưa lên Bảng Phân ca!" : "Đã từ chối phiếu OT."
                self.rejectTarget = nil
                self.rejectReason = ""
                self.loadRequests()
                self.onDecisionSuccess()
            }
        }
    }

    private func openCreateForm() {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        let todayIso = df.string(from: Date())
        let m = month.isEmpty ? initialMonth : month
        let defDate = weekDateKeys.contains(todayIso) ? todayIso : (weekDateKeys.first(where: { $0.hasPrefix(m) }) ?? "\(m)-01")
        createDate = defDate
        candidateSearch = ""
        candidatesError = nil
        isCreatingOt = true
        loadCandidates(for: defDate)
    }

    var body: some View {
        VStack(spacing: 0) {
            if isCreatingOt {
                createOtFormView
            } else {
                mainOtContentView
            }
        }
        .onAppear {
            if month.isEmpty { month = initialMonth }
            loadRequests()
        }
        .alert("Từ chối phiếu OT", isPresented: Binding(get: { rejectTarget != nil }, set: { if !$0 { rejectTarget = nil } })) {
            TextField("Nhập lý do từ chối...", text: $rejectReason)
            Button("Hủy", role: .cancel) { rejectTarget = nil }
            Button("Xác nhận", role: .destructive) {
                let cleanReason = rejectReason.trimmingCharacters(in: .whitespacesAndNewlines)
                if cleanReason.isEmpty {
                    errorMsg = "Vui lòng nhập lý do từ chối phiếu OT."
                    return
                }
                if let target = rejectTarget {
                    sendDecision(requestId: target.id, decision: "REJECT", reason: cleanReason)
                }
            }
        }
        .alert("Xóa phiếu OT?", isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } })) {
            Button("Hủy", role: .cancel) { deleteTarget = nil }
            Button("Xóa", role: .destructive) {
                if let target = deleteTarget {
                    deleteOtRequest(requestId: target.id)
                }
            }
        } message: {
            Text("Bạn có chắc muốn xóa phiếu OT \"\(deleteTarget?.reason ?? "")\" không?")
        }
    }

    @ViewBuilder
    private var mainOtContentView: some View {
        // Branded Header
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("⚡ Quản lý & Duyệt OT")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(.white)
                Text("Tháng \(vnMonth(month.isEmpty ? initialMonth : month)) • Lập phiếu, duyệt & bảng công OT")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.85))
            }
            Spacer()
            Button(action: { dismiss() }) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 24))
                    .foregroundColor(.white.opacity(0.85))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(LinearGradient(colors: [Color(hex: "#003087"), Color(hex: "#1565C0")], startPoint: .leading, endPoint: .trailing))

        // Month switcher + Create button
        HStack {
            Button(action: {
                month = shiftMonth(month.isEmpty ? initialMonth : month, delta: -1)
                loadRequests()
                if activeTab == 1 { loadTimesheet() }
            }) {
                Image(systemName: "chevron.left").font(.system(size: 16, weight: .bold))
            }
            Text("Tháng \(vnMonth(month.isEmpty ? initialMonth : month))")
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(Color(hex: "#003087"))
                .padding(.horizontal, 6)
            Button(action: {
                month = shiftMonth(month.isEmpty ? initialMonth : month, delta: 1)
                loadRequests()
                if activeTab == 1 { loadTimesheet() }
            }) {
                Image(systemName: "chevron.right").font(.system(size: 16, weight: .bold))
            }
            Spacer()
            if canPropose || canApprove {
                Button(action: { openCreateForm() }) {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                        Text("Lập phiếu OT")
                    }
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color(hex: "#003087"))
                    .cornerRadius(8)
                }
            }
            Button(action: {
                if activeTab == 0 { loadRequests() } else { loadTimesheet() }
            }) {
                Image(systemName: "arrow.clockwise").foregroundColor(Color(hex: "#003087"))
            }
            .padding(.leading, 4)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color(.secondarySystemBackground))

        // Segmented tabs
        HStack(spacing: 8) {
            Button(action: { activeTab = 0 }) {
                Text("📝 Phiếu OT (\(requests.count))")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundColor(activeTab == 0 ? .white : Color(hex: "#334155"))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(activeTab == 0 ? Color(hex: "#003087") : Color(.tertiarySystemBackground))
                    .cornerRadius(8)
            }
            Button(action: {
                activeTab = 1
                loadTimesheet()
            }) {
                Text("📊 Bảng OT Tháng")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundColor(activeTab == 1 ? .white : Color(hex: "#334155"))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(activeTab == 1 ? Color(hex: "#003087") : Color(.tertiarySystemBackground))
                    .cornerRadius(8)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)

        if activeTab == 0 {
            requestsTabView
        } else {
            timesheetTabView
        }
    }

    @ViewBuilder
    private var requestsTabView: some View {
        if let banner = statusBanner {
            Text(banner)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Color(hex: "#15803D"))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color(hex: "#DCFCE7"))
        }
        if let err = errorMsg {
            Text("⚠️ \(err)")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Color(hex: "#BE123C"))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color(hex: "#FFF1F2"))
        }

        if loading {
            Spacer()
            ProgressView("Đang tải danh sách phiếu OT...")
            Spacer()
        } else if requests.isEmpty {
            Spacer()
            Text("Không có phiếu đề xuất OT nào trong tháng \(vnMonth(month.isEmpty ? initialMonth : month)).")
                .font(.system(size: 13))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding()
            Spacer()
        } else {
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(requests) { req in
                        otRequestCard(req: req)
                    }
                }
                .padding(12)
            }
        }
    }

    @ViewBuilder
    private func otRequestCard(req: IosOtRequestItem) -> some View {
        let canDelete = isAdmin || (
            (req.status == "PENDING" || req.status == "REJECTED") &&
            (req.proposerEmail.lowercased() == currentUserEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() || isClusterLeader)
        )
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(req.status == "APPROVED" ? "✅ ĐÃ DUYỆT" : (req.status == "REJECTED" ? "❌ TỪ CHỐI" : "⏳ CHỜ DUYỆT"))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(req.status == "APPROVED" ? Color(hex: "#15803D") : (req.status == "REJECTED" ? Color(hex: "#B91C1C") : Color(hex: "#B45309")))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(req.status == "APPROVED" ? Color(hex: "#DCFCE7") : (req.status == "REJECTED" ? Color(hex: "#FEE2E2") : Color(hex: "#FEF3C7")))
                    .cornerRadius(6)
                Spacer()
                let tot = req.entries.reduce(0) { $0 + $1.otHours }
                Text("Tổng: \(fmtHours(tot))")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(Color(hex: "#BE123C"))
                if canDelete {
                    Button(action: { deleteTarget = req }) {
                        Image(systemName: "trash")
                            .font(.system(size: 13))
                            .foregroundColor(Color(hex: "#DC2626"))
                            .padding(.leading, 6)
                    }
                }
            }
            Text(req.reason)
                .font(.system(size: 14, weight: .bold))
            Text("📍 \(req.location) • 👤 \(req.proposerName)")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
            ForEach(req.entries) { e in
                Text("• \(e.fullName): \(vnDate(e.date)) (+\(fmtHours(e.otHours)) từ \(e.startTime))")
                    .font(.system(size: 12))
            }
            if !req.rejectReason.isEmpty {
                Text("Lý do từ chối: \(req.rejectReason)")
                    .font(.system(size: 11.5))
                    .foregroundColor(.red)
            }
            if req.status == "PENDING" && canApprove {
                HStack(spacing: 10) {
                    Button(action: { sendDecision(requestId: req.id, decision: "APPROVE") }) {
                        Text(isDeciding ? "Đang xử lý..." : "✓ Phê duyệt")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(Color(hex: "#059669").opacity(isDeciding ? 0.5 : 1.0))
                            .cornerRadius(8)
                    }
                    .disabled(isDeciding)
                    Button(action: { rejectTarget = req; rejectReason = "" }) {
                        Text("✕ Từ chối")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundColor(Color(hex: "#DC2626"))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(Color(hex: "#FEF2F2"))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#FCA5A5"), lineWidth: 1))
                            .cornerRadius(8)
                    }
                    .disabled(isDeciding)
                }
                .padding(.top, 4)
            }
        }
        .padding(12)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }

    @ViewBuilder
    private var timesheetTabView: some View {
        HStack(spacing: 8) {
            Button(action: { timesheetMode = "RECONCILED"; loadTimesheet() }) {
                Text("Đối chiếu GPS")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundColor(timesheetMode == "RECONCILED" ? .white : Color(hex: "#003087"))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(timesheetMode == "RECONCILED" ? Color(hex: "#003087") : Color(hex: "#EFF6FF"))
                    .cornerRadius(8)
            }
            Button(action: { timesheetMode = "APPROVED_ONLY"; loadTimesheet() }) {
                Text("Chỉ phiếu duyệt")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundColor(timesheetMode == "APPROVED_ONLY" ? .white : Color(hex: "#003087"))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(timesheetMode == "APPROVED_ONLY" ? Color(hex: "#003087") : Color(hex: "#EFF6FF"))
                    .cornerRadius(8)
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)

        if let err = timesheetError {
            Text("⚠️ \(err)")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Color(hex: "#BE123C"))
                .padding(.horizontal, 14)
        }

        if timesheetLoading {
            Spacer()
            ProgressView("Đang tổng hợp bảng OT...")
            Spacer()
        } else if timesheetRows.isEmpty {
            Spacer()
            Text("Chưa có dữ liệu bảng công OT trong tháng \(vnMonth(month.isEmpty ? initialMonth : month)).")
                .font(.system(size: 13))
                .foregroundColor(.secondary)
            Spacer()
        } else {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(timesheetRows) { row in
                        timesheetRowCard(row: row)
                    }
                }
                .padding(12)
            }
        }
    }

    @ViewBuilder
    private func timesheetRowCard(row: IosOtTimesheetRowItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.fullName)
                        .font(.system(size: 13.5, weight: .bold))
                    if !row.employeeCode.isEmpty {
                        Text("MNV: \(row.employeeCode) • \(row.title)")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(fmtHours(row.totalHours)) / 40h")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(row.over40Limit ? Color(hex: "#DC2626") : Color(hex: "#003087"))
                    Text(String(format: "Quy đổi: %.2f công", row.convertedWorkDays))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Color(hex: "#059669"))
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if row.c1NormalDay > 0 { tierChip("Thường ×1.5: \(fmtHours(row.c1NormalDay))", bg: "#EFF6FF", fg: "#1D4ED8") }
                    if row.c2OffDay > 0 { tierChip("Nghỉ tuần ×2.0: \(fmtHours(row.c2OffDay))", bg: "#FEF3C7", fg: "#B45309") }
                    if row.c3HolidayDay > 0 { tierChip("Lễ ×3.0: \(fmtHours(row.c3HolidayDay))", bg: "#FEE2E2", fg: "#BE123C") }
                    if row.c4NormalNightNoDayOt > 0 { tierChip("Đêm ×2.0: \(fmtHours(row.c4NormalNightNoDayOt))", bg: "#F3E8FF", fg: "#7E22CE") }
                    if row.c5NormalNightWithDayOt > 0 { tierChip("Đêm ×2.1: \(fmtHours(row.c5NormalNightWithDayOt))", bg: "#F3E8FF", fg: "#7E22CE") }
                    if row.c6OffNight > 0 { tierChip("Đêm nghỉ ×2.7: \(fmtHours(row.c6OffNight))", bg: "#FCE7F3", fg: "#BE185D") }
                    if row.c7HolidayNight > 0 { tierChip("Đêm Lễ ×3.9: \(fmtHours(row.c7HolidayNight))", bg: "#FEE2E2", fg: "#991B1B") }
                }
            }
            if row.missingGpsCount > 0 {
                Text("⚠️ Thiếu dấu GPS OT: \(row.missingGpsCount) ngày")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Color(hex: "#D97706"))
            }
        }
        .padding(12)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }

    private func tierChip(_ text: String, bg: String, fg: String) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundColor(Color(hex: fg))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Color(hex: bg))
            .cornerRadius(6)
    }

    @ViewBuilder
    private var createOtFormView: some View {
        // Header
        HStack {
            Button(action: { isCreatingOt = false }) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                    Text("Quay lại")
                }
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(.white)
            }
            Spacer()
            Text("Lập Phiếu Đề Xuất OT")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(.white)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(LinearGradient(colors: [Color(hex: "#003087"), Color(hex: "#1565C0")], startPoint: .leading, endPoint: .trailing))

        let holidayCandidates = candidates.filter { $0.isHolidayWork && $0.tier == "HOLIDAY_SCHEDULED" }
        let q = candidateSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filteredCandidates = Array((q.isEmpty ? candidates : candidates.filter {
            $0.fullName.lowercased().contains(q) ||
            $0.employeeCode.lowercased().contains(q) ||
            $0.cluster.lowercased().contains(q) ||
            $0.email.lowercased().contains(q)
        }).prefix(50))

        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                TextField("Lý do làm thêm giờ *", text: $createReason)
                    .textFieldStyle(.roundedBorder)
                TextField("Địa điểm làm thêm giờ *", text: $createLocation)
                    .textFieldStyle(.roundedBorder)

                Text("Ngày OT (YYYY-MM-DD)")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(Color(hex: "#003087"))
                if !weekDateKeys.isEmpty {
                    let dayNames = ["T2", "T3", "T4", "T5", "T6", "T7", "CN"]
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Array(weekDateKeys.enumerated()), id: \.offset) { idx, dk in
                                let sel = createDate == dk
                                Button(action: {
                                    createDate = dk
                                    loadCandidates(for: dk)
                                }) {
                                    Text("\(idx < dayNames.count ? dayNames[idx] : "") \(vnShortDate(dk))")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundColor(sel ? .white : Color(hex: "#003087"))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 5)
                                        .background(sel ? Color(hex: "#003087") : Color(hex: "#EFF6FF"))
                                        .cornerRadius(8)
                                }
                            }
                        }
                    }
                }
                TextField("YYYY-MM-DD", text: $createDate)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: createDate) { newVal in
                        if newVal.trimmingCharacters(in: .whitespacesAndNewlines).count == 10 {
                            loadCandidates(for: newVal)
                        }
                    }

                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Giờ bắt đầu").font(.system(size: 11, weight: .bold))
                        TextField("17:30", text: $createStartTime).textFieldStyle(.roundedBorder)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 4) {
                                ForEach(["07:30", "08:00", "13:30", "17:30"], id: \.self) { t in
                                    Button(action: { createStartTime = t }) {
                                        Text(t)
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .foregroundColor(createStartTime == t ? .white : Color(hex: "#003087"))
                                            .padding(.horizontal, 6).padding(.vertical, 3)
                                            .background(createStartTime == t ? Color(hex: "#003087") : Color(hex: "#EFF6FF"))
                                            .cornerRadius(6)
                                    }
                                }
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Số giờ OT").font(.system(size: 11, weight: .bold))
                        TextField("4", text: $createOtHours).textFieldStyle(.roundedBorder)
                        HStack(spacing: 4) {
                            ForEach(["2", "4", "8"], id: \.self) { h in
                                Button(action: { createOtHours = h }) {
                                    Text("\(h)h")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundColor(createOtHours == h ? .white : Color(hex: "#003087"))
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(createOtHours == h ? Color(hex: "#003087") : Color(hex: "#EFF6FF"))
                                        .cornerRadius(6)
                                }
                            }
                        }
                    }
                }

                if !holidayCandidates.isEmpty {
                    Button(action: {
                        let existing = Set(draftEntries.map { "\($0.email.lowercased())|\($0.date)" })
                        let added: [IosOtDraftEntryItem] = holidayCandidates.compactMap { c in
                            let k = "\(c.email.lowercased())|\(createDate)"
                            if existing.contains(k) { return nil }
                            let sc = c.shiftCode.uppercased()
                            let st: String = (sc == "SL" || sc == "S-LE" || sc == "S-LỄ" || sc == "S_LE") ? "07:30"
                                : ((sc == "CL" || sc == "C-LE" || sc == "C-LỄ" || sc == "C_LE") ? "13:30" : "08:00")
                            return IosOtDraftEntryItem(
                                email: c.email,
                                employeeCode: c.employeeCode,
                                fullName: c.fullName,
                                date: createDate,
                                otHours: 8.0,
                                startTime: st
                            )
                        }
                        if !added.isEmpty { draftEntries.append(contentsOf: added) }
                        if createReason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            createReason = "Trực Lễ \(vnDate(createDate))"
                        }
                        if createLocation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            createLocation = "Các đơn vị trực thuộc Cụm"
                        }
                    }) {
                        Text("⚡ Nạp nhanh \(holidayCandidates.count) KTV Trực Lễ (SL/CL/HCL)")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(Color(hex: "#BE123C"))
                            .cornerRadius(10)
                    }
                }

                if !draftEntries.isEmpty {
                    Text("Danh sách đã chọn (\(draftEntries.count))")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundColor(Color(hex: "#059669"))
                    ForEach(draftEntries) { d in
                        HStack {
                            Text("\(d.fullName) • \(vnDate(d.date)) (+\(fmtHours(d.otHours)) từ \(d.startTime))")
                                .font(.system(size: 11.5))
                                .foregroundColor(Color(hex: "#065F46"))
                            Spacer()
                            Button(action: { draftEntries.removeAll(where: { $0.id == d.id }) }) {
                                Image(systemName: "xmark.circle.fill").foregroundColor(Color(hex: "#DC2626"))
                            }
                        }
                        .padding(8)
                        .background(Color(hex: "#ECFDF5"))
                        .cornerRadius(8)
                    }
                }

                Text("Chọn KTV (hiển thị tối đa 50 người)")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundColor(Color(hex: "#003087"))
                TextField("Tìm tên, MNV, cụm...", text: $candidateSearch)
                    .textFieldStyle(.roundedBorder)

                if let cErr = candidatesError {
                    Text("⚠️ \(cErr)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Color(hex: "#BE123C"))
                }

                if candidatesLoading {
                    HStack { Spacer(); ProgressView(); Spacer() }.padding()
                } else {
                    ForEach(filteredCandidates) { c in
                        candidateRowView(c: c)
                    }
                }
            }
            .padding(12)
        }

        // Bottom submit bar
        HStack(spacing: 10) {
            Button(action: { isCreatingOt = false }) {
                Text("Hủy")
                    .font(.system(size: 13.5, weight: .bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(10)
            }
            .disabled(isSubmittingCreate)
            Button(action: { submitCreateRequest() }) {
                Text(isSubmittingCreate ? "Đang gửi..." : "Gửi phiếu OT (\(draftEntries.count))")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Color(hex: "#003087").opacity(isSubmittingCreate ? 0.5 : 1.0))
                    .cornerRadius(10)
            }
            .disabled(isSubmittingCreate)
        }
        .padding(12)
        .background(Color(.secondarySystemBackground))
    }

    @ViewBuilder
    private func candidateRowView(c: IosOtCandidateItem) -> some View {
        let isBlocked = c.tier == "BLOCKED"
        let isPicked = draftEntries.contains(where: { $0.email.lowercased() == c.email.lowercased() && $0.date == createDate })
        Button(action: {
            guard !isBlocked else { return }
            if isPicked {
                draftEntries.removeAll(where: { $0.email.lowercased() == c.email.lowercased() && $0.date == createDate })
            } else {
                let hrs = min(12.0, max(0.5, Double(createOtHours.replacingOccurrences(of: ",", with: ".")) ?? 4.0))
                let sc = c.shiftCode.uppercased()
                let st: String = (sc == "SL" || sc == "S-LE" || sc == "S-LỄ" || sc == "S_LE") ? "07:30"
                    : ((sc == "CL" || sc == "C-LE" || sc == "C-LỄ" || sc == "C_LE") ? "13:30"
                    : ((sc == "HCL" || sc == "HC-LE" || sc == "HC-LỄ" || sc == "HC_LE") ? "08:00" : createStartTime.trimmingCharacters(in: .whitespacesAndNewlines)))
                draftEntries.append(IosOtDraftEntryItem(
                    email: c.email,
                    employeeCode: c.employeeCode,
                    fullName: c.fullName,
                    date: createDate,
                    otHours: hrs,
                    startTime: st.isEmpty ? "17:30" : st
                ))
            }
        }) {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("\(isPicked ? "✓ " : "")\(c.fullName)\(c.employeeCode.isEmpty ? "" : " (\(c.employeeCode))")")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundColor(isBlocked ? .secondary : .primary)
                        .lineLimit(1)
                    Spacer()
                    if !c.cluster.isEmpty {
                        Text(c.cluster)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(Color(hex: "#003087"))
                    }
                }
                Text(c.badge.isEmpty ? "Ca: \(c.shiftCode.isEmpty ? "—" : c.shiftCode) • Còn \(fmtHours(c.remainingHours))" : c.badge)
                    .font(.system(size: 11))
                    .foregroundColor(isBlocked ? Color(hex: "#DC2626") : .secondary)
                if isBlocked && !c.blockReason.isEmpty {
                    Text(c.blockReason)
                        .font(.system(size: 10.5))
                        .foregroundColor(Color(hex: "#DC2626"))
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isPicked ? Color(hex: "#DBEAFE") : Color(.secondarySystemBackground))
            .cornerRadius(10)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(isPicked ? Color(hex: "#2563EB") : Color.clear, lineWidth: 1))
        }
        .disabled(isBlocked)
    }
}
