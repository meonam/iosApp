import SwiftUI

// MARK: - SPECIALIST TEAM DEFINITIONS (ĐỒNG BỘ ĐỘNG TỪ SERVER)
public let DEFAULT_SPECIALIST_TEAMS: [SpecialistTeamInfo] = []

// MARK: - DISPATCH TICKET SHEET (120Hz NATIVE LIST, KHÔNG GIẬT LAG, CHUYỂN TAB TỨC THÌ)
public struct DispatchTicketSheet: View {

    public var ticket: SupportTicket
    // Không dùng @ObservedObject để tránh SSE / timer nền của SupportViewModel ngắt đà cuộn & vẽ lại toàn sheet
    public let viewModel: SupportViewModel
    public var onDismiss: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    @State private var targetRole: String = "TECH" // "TECH" or "SPECIALIST"
    @State private var selectedDeptId: String = ""
    @State private var selectedDeptName: String = ""
    @State private var selectedCluster: String = ""
    @State private var selectedTechEmail: String = ""
    @State private var selectedTechName: String = ""

    // Specialist state
    @State private var selectedSpecialistTeamId: String = ""
    @State private var selectedApp: String = ""
    @State private var selectedSpecialistEmail: String = ""
    @State private var selectedSpecialistName: String = ""

    // Priority state (chuẩn chữ HOA: URGENT / HIGH / NORMAL / LOW)
    @State private var selectedPriority: String = "NORMAL"

    @State private var note: String = ""
    @State private var isSubmitting: Bool = false

    // Snapshot cục bộ đã tính sẵn — chỉ cập nhật khi người dùng đổi bộ lọc hoặc dữ liệu nhân sự vừa tải xong
    @State private var ktvs: [KtvOnlineLocation] = []
    @State private var staff: [User] = []
    @State private var teams: [SpecialistTeamInfo] = []
    @State private var units: [DonVi] = []
    @State private var workloadMap: [String: Int] = [:]
    @State private var isLoadingList: Bool = false

    @State private var displayedTechs: [KtvOnlineLocation] = []
    @State private var displayedSpecs: [User] = []
    @State private var cachedParentClusters: [String] = ["HCM1", "HCM2", "HCM3", "HO"]
    @State private var cachedSubClusters: [String] = []
    @State private var cachedNormalizedTicketCluster: String = ""
    @State private var cachedHomeParentCluster: String = ""

    private let defaultParentClusters: [String] = ["HCM1", "HCM2", "HCM3", "HO"]

    public init(ticket: SupportTicket, viewModel: SupportViewModel, onDismiss: @escaping () -> Void) {
        self.ticket = ticket
        self.viewModel = viewModel
        self.onDismiss = onDismiss

        let p = ticket.priority.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let normalizedP: String
        switch p {
        case "CRITICAL", "URGENT", "KHAN_CAP": normalizedP = "URGENT"
        case "HIGH", "CAO": normalizedP = "HIGH"
        case "LOW", "THAP": normalizedP = "LOW"
        default: normalizedP = "NORMAL"
        }
        _selectedPriority = State(initialValue: normalizedP)

        let initialRole = ticket.isSpecialistAssigned ? "SPECIALIST" : "TECH"
        _targetRole = State(initialValue: initialRole)
        _selectedTechEmail = State(initialValue: ticket.assignedToEmail)
        let initialCluster: String
        if !ticket.assignedCluster.isEmpty {
            initialCluster = WorkingHoursHelper.normalizeClusterCode(ticket.assignedCluster)
        } else {
            initialCluster = WorkingHoursHelper.resolveUnitCluster(units: viewModel.companyUnits, donViName: ticket.donVi)
        }
        _selectedCluster = State(initialValue: initialCluster)
        _selectedApp = State(initialValue: ticket.assignedApplication)
        _selectedSpecialistEmail = State(initialValue: ticket.isSpecialistAssigned ? ticket.assignedToEmail : "")
        _selectedSpecialistName = State(initialValue: ticket.isSpecialistAssigned ? ticket.assignedToName : "")
        if ticket.isSpecialistAssigned && !ticket.assignedDepartmentId.isEmpty {
            _selectedSpecialistTeamId = State(initialValue: ticket.assignedDepartmentId)
        } else {
            _selectedSpecialistTeamId = State(initialValue: viewModel.specialistTeams.first?.id ?? "")
        }

        // Snapshot sẵn dữ liệu đã có trong ViewModel để mở lên có danh sách ngay trong 0ms
        _ktvs = State(initialValue: viewModel.ktvTechnicians)
        _staff = State(initialValue: viewModel.allStaffList)
        _teams = State(initialValue: viewModel.specialistTeams)
        _units = State(initialValue: viewModel.companyUnits)
        _workloadMap = State(initialValue: viewModel.getActiveWorkloadMap())
        _isLoadingList = State(initialValue: viewModel.ktvTechnicians.isEmpty && viewModel.allStaffList.isEmpty)
    }

    private var isLeaderScoped: Bool {
        !viewModel.user.isAdmin && !viewModel.user.isHelpDesk && viewModel.user.isClusterLeader
    }

    private var leaderParentCluster: String {
        viewModel.user.maKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines).uppercased().components(separatedBy: "-").first ?? ""
    }

    private var activeParentCluster: String {
        let sel = selectedCluster.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if sel.isEmpty || sel == "TẤT CẢ" { return "" }
        return sel.components(separatedBy: "-").first ?? ""
    }

    private var currentSpecialistTeam: SpecialistTeamInfo? {
        return teams.first { $0.id.caseInsensitiveCompare(selectedSpecialistTeamId) == .orderedSame } ?? teams.first
    }

    // MARK: - RECOMPUTE CACHED LISTS (CHỈ CHẠY KHI ĐỔI FILTER / DỮ LIỆU, KHÔNG CHẠY KHI CUỘN)
    private func recomputeAllDerived() {
        let rawTicketCluster: String = {
            if !ticket.assignedCluster.isEmpty {
                return WorkingHoursHelper.normalizeClusterCode(ticket.assignedCluster)
            }
            return WorkingHoursHelper.resolveUnitCluster(units: units, donViName: ticket.donVi)
        }()
        cachedNormalizedTicketCluster = WorkingHoursHelper.normalizeClusterCode(rawTicketCluster)
        let homeP = rawTicketCluster.trimmingCharacters(in: .whitespacesAndNewlines).uppercased().components(separatedBy: "-").first ?? ""
        cachedHomeParentCluster = homeP

        // 1. Cụm cha & nhóm con
        var knownSet = Set<String>()
        for ktv in ktvs where !ktv.isSpecialist {
            let k = ktv.maKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if !k.isEmpty && !k.hasPrefix("TO_") { knownSet.insert(k) }
        }
        for unit in units {
            let k = unit.maKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if !k.isEmpty && !k.hasPrefix("TO_") { knownSet.insert(k) }
        }
        if !rawTicketCluster.isEmpty {
            let tc = rawTicketCluster.uppercased()
            if !tc.hasPrefix("TO_") { knownSet.insert(tc) }
        }
        let scopedCodes: [String]
        if isLeaderScoped && !leaderParentCluster.isEmpty {
            let filtered = knownSet.filter { $0.components(separatedBy: "-").first == leaderParentCluster }
            scopedCodes = filtered.isEmpty ? [leaderParentCluster] : Array(filtered).sorted()
            cachedParentClusters = [leaderParentCluster]
        } else {
            scopedCodes = knownSet.isEmpty ? defaultParentClusters : Array(knownSet).sorted()
            var parents = Set<String>()
            for code in scopedCodes {
                if let p = code.components(separatedBy: "-").first, !p.isEmpty {
                    parents.insert(p)
                }
            }
            let pList = parents.isEmpty ? defaultParentClusters : Array(parents)
            cachedParentClusters = pList.sorted { a, b in
                let aHome = !homeP.isEmpty && a == homeP
                let bHome = !homeP.isEmpty && b == homeP
                if aHome != bHome { return aHome }
                return a.localizedStandardCompare(b) == .orderedAscending
            }
        }

        let actP = activeParentCluster
        if actP.isEmpty {
            cachedSubClusters = []
        } else {
            cachedSubClusters = scopedCodes.filter { code in
                code.contains("-") && (code.components(separatedBy: "-").first == actP)
            }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        }

        // 2. Danh sách KTV Địa bàn (pre-sorted, tối đa 50 dòng)
        let fieldOnly = ktvs.filter { tech in
            if tech.isSpecialist { return false }
            if isLeaderScoped && !leaderParentCluster.isEmpty {
                let tp = tech.maKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines).uppercased().components(separatedBy: "-").first ?? ""
                return tp == leaderParentCluster
            }
            return true
        }
        let sel = selectedCluster.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let matchedTechs: [KtvOnlineLocation]
        if sel.isEmpty || sel == "TẤT CẢ" {
            matchedTechs = fieldOnly
        } else {
            matchedTechs = fieldOnly.filter { tech in
                let u = tech.maKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                if sel.contains("-") {
                    return u == sel
                } else {
                    return u == sel || u.hasPrefix("\(sel)-")
                }
            }
        }
        let wm = workloadMap
        displayedTechs = Array(matchedTechs.sorted { a, b in
            let aOnline = a.isOnline || a.isOnDuty
            let bOnline = b.isOnline || b.isOnDuty
            if aOnline != bOnline { return aOnline && !bOnline }
            let aWork = wm[a.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] ?? 0
            let bWork = wm[b.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] ?? 0
            if aWork != bWork { return aWork < bWork }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }.prefix(50))

        // 3. Danh sách Chuyên viên trong Tổ (pre-sorted, tối đa 50 dòng)
        recomputeSpecialists()
    }

    private func recomputeSpecialists() {
        let team = currentSpecialistTeam
        let teamName = (team?.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSelectedApp = selectedApp.trimmingCharacters(in: .whitespacesAndNewlines)
        let matchedAppGroup = !cleanSelectedApp.isEmpty
            ? team?.appGroups.first { $0.appName.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(cleanSelectedApp) == .orderedSame }
            : nil
        let appGroupEmails = Set(
            (matchedAppGroup?.memberEmails ?? [])
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { $0.contains("@") }
        )
        let teamAllGroupEmails = Set(
            (team?.appGroups ?? [])
                .flatMap { $0.memberEmails }
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { $0.contains("@") }
        )

        let matched = staff.filter { u in
            let uEmail = u.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !uEmail.contains("@") || uEmail.hasPrefix("device_") { return false }
            let rUpper = u.role.uppercased()
            if rUpper.contains("HELPDESK") || rUpper.contains("ADMIN") { return false }
            if !appGroupEmails.isEmpty {
                return appGroupEmails.contains(uEmail)
            }
            let uDept = u.departmentId.trimmingCharacters(in: .whitespacesAndNewlines)
            let uDonVi = u.donVi.trimmingCharacters(in: .whitespacesAndNewlines)
            let uKv = u.maKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines)
            let uTeam = u.toNghiepVu.trimmingCharacters(in: .whitespacesAndNewlines)
            let isSpec = rUpper.contains("CHUYENVIEN") || rUpper.contains("SPECIALIST")

            if !selectedSpecialistTeamId.isEmpty {
                if teamAllGroupEmails.contains(uEmail) { return true }
                return uTeam.caseInsensitiveCompare(selectedSpecialistTeamId) == .orderedSame ||
                       uKv.caseInsensitiveCompare(selectedSpecialistTeamId) == .orderedSame ||
                       uDept.caseInsensitiveCompare(selectedSpecialistTeamId) == .orderedSame ||
                       (!teamName.isEmpty && !uDept.isEmpty && (uDept.localizedCaseInsensitiveContains(teamName) || teamName.localizedCaseInsensitiveContains(uDept))) ||
                       (!teamName.isEmpty && !uDonVi.isEmpty && uDonVi.localizedCaseInsensitiveContains(teamName)) ||
                       (!teamName.isEmpty && !uKv.isEmpty && uKv.localizedCaseInsensitiveContains(teamName))
            }
            return isSpec || uTeam.uppercased().hasPrefix("TO_")
        }

        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let wm = workloadMap
        displayedSpecs = Array(matched.sorted { a, b in
            let aOnline = a.isOnline || a.isOnDuty
            let bOnline = b.isOnline || b.isOnDuty
            if aOnline != bOnline { return aOnline && !bOnline }
            let aWork = wm[a.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] ?? 0
            let bWork = wm[b.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] ?? 0
            if aWork != bWork { return aWork < bWork }
            return a.fullName < b.fullName
        }.prefix(50))
    }

    public var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                // PHẦN ĐẦU CỐ ĐỊNH NGOÀI LIST: SLA + Tab Switcher + Bộ lọc Cụm / Tổ (KHÔNG lồng Menu / LazyVGrid vào trong List!)
                VStack(alignment: .leading, spacing: 10) {
                    prioritySelectionSection
                    switcherTabs
                    if targetRole == "TECH" {
                        ktvHeaderControls
                    } else {
                        specialistHeaderControls
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 8)
                .background(Color.appBackground)

                Divider()

                // PHẦN GIỮA: PURE NATIVE UIKIT LIST CHỈ CHỨA CÁC DÒNG ĐỒNG NHẤT (120Hz SIÊU MƯỢT, KHÔNG BAO GIỜ KẸT CUỘN)
                if targetRole == "TECH" {
                    if isLoadingList && displayedTechs.isEmpty {
                        VStack {
                            Spacer()
                            ProgressView("Đang tải danh sách KTV...")
                            Spacer()
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if displayedTechs.isEmpty {
                        VStack {
                            Text("Không có KTV phù hợp với cụm đã chọn")
                                .font(.system(size: 13))
                                .foregroundColor(Color.appTextSecondary)
                                .italic()
                                .padding(.top, 24)
                            Spacer()
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        List(displayedTechs, id: \.email) { tech in
                            let w = workloadMap[tech.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] ?? 0
                            techRow(tech, workload: w)
                                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                        }
                        .listStyle(.plain)
                    }
                } else {
                    List {
                        specialistTeamPoolRow
                            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)

                        if isLoadingList && displayedSpecs.isEmpty {
                            HStack {
                                Spacer()
                                ProgressView("Đang tải danh sách chuyên viên...")
                                    .font(.system(size: 12))
                                Spacer()
                            }
                            .padding(.vertical, 12)
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                        } else if displayedSpecs.isEmpty {
                            Text("Chưa có chuyên viên cụ thể trong tổ này — hệ thống sẽ gửi thông báo chung cho cả Tổ.")
                                .font(.system(size: 12))
                                .foregroundColor(Color.appTextSecondary)
                                .italic()
                                .padding(.vertical, 4)
                                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                        } else {
                            let specNowMs = Int64(Date().timeIntervalSince1970 * 1000)
                            ForEach(displayedSpecs, id: \.email) { spec in
                                let w = workloadMap[spec.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] ?? 0
                                specialistRow(spec, workload: w, nowMs: specNowMs)
                                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                                    .listRowSeparator(.hidden)
                                    .listRowBackground(Color.clear)
                            }
                        }
                    }
                    .listStyle(.plain)
                }

                // PHẦN ĐÁY CỐ ĐỊNH: Ô Ghi chú gọn + Nút Hủy / Điều phối
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    TextField(
                        targetRole == "SPECIALIST" ? "Ghi chú cho Chuyên viên (tùy chọn)..." : "Ghi chú điều phối (tùy chọn)...",
                        text: $note
                    )
                    .font(.system(size: 13.5))
                    .foregroundColor(Color.appTextPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(colorScheme == .dark ? Color(hex: "#161F2E") : Color(hex: "#F8FAFC"))
                    .cornerRadius(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.appCardBorder, lineWidth: 1))

                    bottomActionButtons
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color.appSurface)
            }
            .background(Color.appBackground.ignoresSafeArea())
            .navigationTitle("Điều phối Ticket")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(action: onDismiss) {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 14, weight: .semibold))
                            Text("Quay lại")
                                .font(.system(size: 15, weight: .medium))
                        }
                        .foregroundColor(Color.appPrimaryPink)
                    }
                }
            }
            .onAppear(perform: handleSheetAppear)
            // Chỉ lắng nghe đúng 3 luồng nhân sự/đơn vị (bỏ qua hoàn toàn SSE tickets / timers / locations gây giật)
            .onReceive(viewModel.$ktvTechnicians) { newKtvs in
                if newKtvs.count != ktvs.count || (ktvs.isEmpty && !newKtvs.isEmpty) {
                    ktvs = newKtvs
                    isLoadingList = false
                    recomputeAllDerived()
                }
            }
            .onReceive(viewModel.$allStaffList) { newStaff in
                if newStaff.count != staff.count || (staff.isEmpty && !newStaff.isEmpty) {
                    staff = newStaff
                    isLoadingList = false
                    recomputeSpecialists()
                }
            }
            .onReceive(viewModel.$specialistTeams) { newTeams in
                if !newTeams.isEmpty && newTeams.count != teams.count {
                    teams = newTeams
                    recomputeSpecialists()
                }
            }
            .onReceive(viewModel.$companyUnits) { newUnits in
                if newUnits.count != units.count {
                    units = newUnits
                    let detected = WorkingHoursHelper.resolveUnitCluster(units: newUnits, donViName: ticket.donVi)
                    if !detected.isEmpty && selectedCluster.isEmpty {
                        selectedCluster = detected
                    }
                    recomputeAllDerived()
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private func handleSheetAppear() {
        ktvs = viewModel.ktvTechnicians
        staff = viewModel.allStaffList
        if !viewModel.specialistTeams.isEmpty {
            teams = viewModel.specialistTeams
        }
        units = viewModel.companyUnits
        workloadMap = viewModel.getActiveWorkloadMap()
        recomputeAllDerived()

        if ktvs.isEmpty || staff.isEmpty {
            isLoadingList = true
        }
        viewModel.fetchStaffAndSpecialistTeams()
        if units.isEmpty {
            viewModel.fetchCompanyUnits()
        }
        // Lấy động phòng ban xử lý sự cố từ Server (isIncidentHandler == true)
        let comp = viewModel.companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if !comp.isEmpty, let url = URL(string: "\(ServerConfig.documentsBaseUrl)/companies/\(comp)/departments") {
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            if !viewModel.idToken.isEmpty {
                req.setValue("Bearer \(viewModel.idToken)", forHTTPHeaderField: "Authorization")
            }
            URLSession.shared.dataTask(with: req) { data, _, _ in
                guard let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let docs = json["documents"] as? [[String: Any]] else { return }
                var matched: (String, String)? = nil
                for d in docs {
                    guard let f = d["fields"] as? [String: Any],
                          let nameStr = d["name"] as? String else { continue }
                    let docId = nameStr.components(separatedBy: "/").last ?? ""
                    let deptId = DatabaseHelper.getString(f["departmentId"] as? [String: Any])
                    let deptName = DatabaseHelper.getFirstNonEmptyString(f, keys: ["departmentName", "name"])
                    let isInc = DatabaseHelper.getBool(f["isIncidentHandler"] as? [String: Any], defaultValue: false)
                    let dType = DatabaseHelper.getString(f["departmentType"] as? [String: Any]).uppercased()
                    if isInc || dType == "INCIDENT_HANDLER" {
                        matched = (deptId.isEmpty ? docId : deptId, deptName.isEmpty ? docId : deptName)
                        break
                    }
                    if matched == nil && !docId.isEmpty {
                        matched = (deptId.isEmpty ? docId : deptId, deptName.isEmpty ? docId : deptName)
                    }
                }
                if let m = matched {
                    DispatchQueue.main.async {
                        if self.selectedDeptId.isEmpty { self.selectedDeptId = m.0 }
                        if self.selectedDeptName.isEmpty { self.selectedDeptName = m.1 }
                    }
                }
            }.resume()
        }
    }

    // MARK: - 0. MỨC ĐỘ ƯU TIÊN (SLA)
    private func fmtSlaMinutes(_ m: Int) -> String {
        if m >= 60 && m % 60 == 0 { return "\(m / 60)h" }
        if m >= 60 { return "\(m / 60)h\(m % 60)p" }
        return "\(m)p"
    }

    private var prioritySelectionSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Mức độ ưu tiên (SLA):")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Color.appTextPrimary)

            HStack(spacing: 6) {
                let sla = LiveSlaConfigHolder.current
                let priorityList: [(String, String, Color)] = [
                    ("URGENT", "Khẩn (\(fmtSlaMinutes(sla.resolveMinutesUrgent)))", Color(hex: "#DC2626")),
                    ("HIGH", "Gấp (\(fmtSlaMinutes(sla.resolveMinutesHigh)))", Color(hex: "#EA580C")),
                    ("NORMAL", "Thường (\(fmtSlaMinutes(sla.resolveMinutesNormal)))", Color(hex: "#16A34A")),
                    ("LOW", "Thấp (\(fmtSlaMinutes(sla.resolveMinutesLow)))", Color(hex: "#6B7280"))
                ]

                ForEach(priorityList, id: \.0) { item in
                    let isSel = selectedPriority.caseInsensitiveCompare(item.0) == .orderedSame
                    Button(action: { selectedPriority = item.0 }) {
                        Text(item.1)
                            .font(.system(size: 11, weight: isSel ? .bold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .foregroundColor(isSel ? .white : item.2)
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 6)
                            .background(isSel ? item.2 : Color.appSurface)
                            .cornerRadius(6)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(isSel ? item.2 : Color.appCardBorder, lineWidth: 1)
                            )
                    }
                    .buttonStyle(BorderlessButtonStyle())
                }
            }
        }
    }

    // MARK: - 1. SWITCHER TABS (CHUYỂN TAB TỨC THÌ — KHÔNG withAnimation GÂY KHỰNG)
    private var switcherTabs: some View {
        HStack(spacing: 6) {
            Button(action: {
                if targetRole != "TECH" { targetRole = "TECH" }
            }) {
                HStack(spacing: 6) {
                    Text("🛵")
                    Text("KTV Địa bàn")
                        .font(.system(size: 13, weight: targetRole == "TECH" ? .bold : .medium))
                        .foregroundColor(targetRole == "TECH" ? Color.appSecondaryDarkBlue : Color.appTextSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(targetRole == "TECH" ? Color.appSurface : Color.clear)
                .cornerRadius(6)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(targetRole == "TECH" ? Color.appSecondaryDarkBlue : Color.clear, lineWidth: 1)
                )
            }
            .buttonStyle(BorderlessButtonStyle())

            Button(action: {
                if targetRole != "SPECIALIST" { targetRole = "SPECIALIST" }
            }) {
                HStack(spacing: 6) {
                    Text("💻")
                    Text("Chuyên viên")
                        .font(.system(size: 13, weight: targetRole == "SPECIALIST" ? .bold : .medium))
                        .foregroundColor(targetRole == "SPECIALIST" ? (colorScheme == .dark ? Color(hex: "#2DD4BF") : Color(hex: "#0D9488")) : Color.appTextSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(targetRole == "SPECIALIST" ? Color.appSurface : Color.clear)
                .cornerRadius(6)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(targetRole == "SPECIALIST" ? (colorScheme == .dark ? Color(hex: "#14B8A6") : Color(hex: "#99F6E4")) : Color.clear, lineWidth: 1)
                )
            }
            .buttonStyle(BorderlessButtonStyle())
        }
        .padding(3)
        .background(Color.appSurfaceVariant)
        .cornerRadius(8)
    }

    // MARK: - 2. KTV HEADER CONTROLS
    private var ktvHeaderControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Phòng ban xử lý
            VStack(alignment: .leading, spacing: 6) {
                Text("Phòng ban xử lý:")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(Color.appTextPrimary)

                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .stroke(Color.appPrimaryPink, lineWidth: 2)
                            .frame(width: 20, height: 20)
                        Circle()
                            .fill(Color.appPrimaryPink)
                            .frame(width: 10, height: 10)
                    }
                    Text(selectedDeptName.isEmpty ? (selectedDeptId.isEmpty ? "Phòng ban xử lý" : selectedDeptId) : selectedDeptName)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(Color.appTextPrimary)
                }
                .padding(.vertical, 2)
            }

            // Chọn Cụm cha dạng Dropdown
            VStack(alignment: .leading, spacing: 8) {
                Text("Chọn Cụm khu vực:")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color.appTextPrimary)

                Menu {
                    Button(action: {
                        selectedCluster = ""
                        selectedTechEmail = ""
                        selectedTechName = ""
                        recomputeAllDerived()
                    }) {
                        Label("Tất cả Cụm", systemImage: (selectedCluster.isEmpty || selectedCluster == "Tất cả") ? "checkmark" : "globe")
                    }

                    ForEach(cachedParentClusters, id: \.self) { parent in
                        let isHomeP = !cachedHomeParentCluster.isEmpty && cachedHomeParentCluster.caseInsensitiveCompare(parent) == .orderedSame
                        let isSelP = activeParentCluster.caseInsensitiveCompare(parent) == .orderedSame
                        Button(action: {
                            selectedCluster = parent
                            selectedTechEmail = ""
                            selectedTechName = ""
                            recomputeAllDerived()
                        }) {
                            Label((isHomeP ? "🎯 " : "") + parent, systemImage: isSelP ? "checkmark" : "mappin.and.ellipse")
                        }
                    }
                } label: {
                    HStack {
                        let isAllSel = selectedCluster.isEmpty || selectedCluster == "Tất cả"
                        let isHomeAct = !cachedHomeParentCluster.isEmpty && cachedHomeParentCluster.caseInsensitiveCompare(activeParentCluster) == .orderedSame
                        Text(isAllSel ? "🌐 Tất cả Cụm" : ((isHomeAct ? "🎯 " : "") + activeParentCluster))
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(Color.appTextPrimary)
                        Spacer()
                        Image(systemName: "chevron.down")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Color.appTextSecondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(Color.appSurface)
                    .cornerRadius(10)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color.appCardBorder, lineWidth: 1)
                    )
                }

                // Thẻ Nhóm con dạng hàng ngang cuộn nhẹ (không dùng LazyVGrid để không bao giờ gây khựng layout)
                if !cachedSubClusters.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            let isWholeParent = selectedCluster.caseInsensitiveCompare(activeParentCluster) == .orderedSame
                            Button(action: {
                                selectedCluster = activeParentCluster
                                selectedTechEmail = ""
                                selectedTechName = ""
                                recomputeAllDerived()
                            }) {
                                Text("Cả \(activeParentCluster)")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(isWholeParent ? .white : Color.appTextPrimary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(isWholeParent ? Color(hex: "#1E293B") : Color.appSurface)
                                    .cornerRadius(8)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8)
                                            .stroke(isWholeParent ? Color.clear : Color.appCardBorder, lineWidth: 1)
                                    )
                            }
                            .buttonStyle(PlainButtonStyle())

                            ForEach(cachedSubClusters, id: \.self) { sub in
                                let isSubSel = selectedCluster.caseInsensitiveCompare(sub) == .orderedSame
                                let isHomeSub = !cachedNormalizedTicketCluster.isEmpty && cachedNormalizedTicketCluster.caseInsensitiveCompare(sub) == .orderedSame
                                Button(action: {
                                    selectedCluster = sub
                                    selectedTechEmail = ""
                                    selectedTechName = ""
                                    recomputeAllDerived()
                                }) {
                                    Text((isHomeSub ? "🎯 " : "") + sub)
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(isSubSel ? .white : (isHomeSub ? Color(hex: "#1D4ED8") : Color.appTextPrimary))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 7)
                                        .background(isSubSel ? Color(hex: "#2563EB") : (isHomeSub ? Color(hex: "#EFF6FF") : Color.appSurface))
                                        .cornerRadius(8)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8)
                                                .stroke(isSubSel ? Color.clear : (isHomeSub ? Color(hex: "#93C5FD") : Color.appCardBorder), lineWidth: 1)
                                        )
                                }
                                .buttonStyle(PlainButtonStyle())
                            }
                        }
                    }
                }
            }

            Text("Kỹ thuật viên:")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundColor(Color.appTextPrimary)
                .padding(.top, 2)
        }
    }

    private func dutyStatusText(_ tech: KtvOnlineLocation) -> String {
        if tech.isOnline {
            if tech.isOnDuty {
                let shift: String = tech.onDutyShift.isEmpty ? "Ca trực" : tech.onDutyShift
                return "Online • Đang trực (" + shift + ")"
            }
            return "Online"
        }
        return "Offline"
    }

    @ViewBuilder
    private func techRow(_ tech: KtvOnlineLocation, workload: Int) -> some View {
        let isSelected = selectedTechEmail == tech.email
        let isMatchingCluster = !cachedNormalizedTicketCluster.isEmpty &&
            WorkingHoursHelper.normalizeClusterCode(tech.maKhuVuc) == cachedNormalizedTicketCluster

        Button(action: {
            selectedTechEmail = tech.email
            selectedTechName = tech.name
        }) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .stroke(isSelected ? Color.appPrimaryPink : Color.gray.opacity(0.5), lineWidth: 2)
                        .frame(width: 20, height: 20)
                    if isSelected {
                        Circle()
                            .fill(Color.appPrimaryPink)
                            .frame(width: 10, height: 10)
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(tech.name)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Color.appTextPrimary)
                            .lineLimit(1)

                        if isMatchingCluster {
                            Text("💡 Cụm sở tại")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(Color(hex: "#1D4ED8"))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Color(hex: "#DBEAFE"))
                                .cornerRadius(4)
                        }

                        Circle()
                            .fill(tech.isOnline ? Color(hex: "#10B981") : Color.gray)
                            .frame(width: 7, height: 7)

                        Text(dutyStatusText(tech))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(tech.isOnline ? Color(hex: "#10B981") : Color.gray)
                            .lineLimit(1)
                    }

                    HStack(spacing: 8) {
                        let statusText = tech.isOnline
                            ? (workload == 0 ? "🟢 Đang rảnh (0 việc)" : "🔴 Bận (\(workload) việc)")
                            : (workload == 0 ? "⚪ Ngoại tuyến" : "⚪ Ngoại tuyến (\(workload) việc)")
                        let statusColor = tech.isOnline
                            ? (workload == 0 ? Color(hex: "#10B981") : Color(hex: "#EF4444"))
                            : Color.gray

                        Text(statusText)
                            .font(.system(size: 11.5))
                            .foregroundColor(statusColor)

                        if !tech.maKhuVuc.isEmpty {
                            Text("• \(TicketChatDetailView.formatClusterOrTeamName(tech.maKhuVuc))")
                                .font(.system(size: 11))
                                .foregroundColor(Color.appTextSecondary)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
    }

    // MARK: - 3. SPECIALIST HEADER CONTROLS & ROWS
    private var specialistHeaderControls: some View {
        let tealColor = colorScheme == .dark ? Color(hex: "#2DD4BF") : Color(hex: "#0D9488")
        let activeChipBg = colorScheme == .dark ? Color(hex: "#134E4A") : Color(hex: "#CCFBF1")
        let teamList = teams

        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Tổ Chuyên Môn Phụ Trách (*):")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(Color.appTextPrimary)

                VStack(spacing: 6) {
                    let returnedIdsSet: Set<String> = Set(
                        (ticket.returnedFromTeamIds + [ticket.lastHandoverFromTeamId])
                            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
                            .filter { !$0.isEmpty }
                    )
                    ForEach(teamList) { team in
                        let isSelected = selectedSpecialistTeamId.caseInsensitiveCompare(team.id) == .orderedSame
                        let wasReturnedByTeam = returnedIdsSet.contains(team.id.trimmingCharacters(in: .whitespacesAndNewlines).uppercased())
                        Button(action: {
                            selectedSpecialistTeamId = team.id
                            selectedSpecialistEmail = ""
                            selectedSpecialistName = ""
                            if !selectedApp.isEmpty && !team.applications.contains(where: { $0.caseInsensitiveCompare(selectedApp) == .orderedSame }) {
                                selectedApp = ""
                            }
                            recomputeSpecialists()
                        }) {
                            HStack(alignment: .top, spacing: 12) {
                                ZStack {
                                    Circle()
                                        .stroke(isSelected ? tealColor : Color.gray.opacity(0.5), lineWidth: 2)
                                        .frame(width: 20, height: 20)
                                    if isSelected {
                                        Circle()
                                            .fill(tealColor)
                                            .frame(width: 10, height: 10)
                                    }
                                }
                                .padding(.top, 2)

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(team.name)
                                            .font(.system(size: 13.5, weight: .bold))
                                            .foregroundColor(isSelected ? tealColor : Color.appTextPrimary)
                                        if wasReturnedByTeam {
                                            Text("↩️ Đã trả về")
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundColor(Color(hex: "#6D28D9"))
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1.5)
                                                .background(Color(hex: "#EDE9FE"))
                                                .cornerRadius(4)
                                        }
                                    }

                                    Text(team.applications.joined(separator: ", "))
                                        .font(.system(size: 11))
                                        .foregroundColor(Color.appTextSecondary)
                                        .lineLimit(2)
                                }

                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(BorderlessButtonStyle())
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Ứng Dụng Nghiệp Vụ / Hệ Thống:")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(Color.appTextPrimary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Button(action: {
                            selectedApp = ""
                            recomputeSpecialists()
                        }) {
                            Text("Tất cả ứng dụng")
                                .font(.system(size: 12, weight: selectedApp.isEmpty ? .bold : .medium))
                                .foregroundColor(selectedApp.isEmpty ? tealColor : Color.appTextSecondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(selectedApp.isEmpty ? activeChipBg : Color.appSurface)
                                .cornerRadius(8)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(selectedApp.isEmpty ? tealColor : Color.appCardBorder, lineWidth: 1)
                                )
                        }
                        .buttonStyle(BorderlessButtonStyle())

                        ForEach(currentSpecialistTeam?.applications ?? [], id: \.self) { app in
                            let isSel = selectedApp.caseInsensitiveCompare(app) == .orderedSame
                            Button(action: {
                                if isSel {
                                    selectedApp = ""
                                } else {
                                    selectedApp = app
                                    let matchedTeam = teamList.first { t in
                                        t.applications.contains { $0.caseInsensitiveCompare(app) == .orderedSame }
                                    }
                                    if let matched = matchedTeam, matched.id.caseInsensitiveCompare(selectedSpecialistTeamId) != .orderedSame {
                                        selectedSpecialistTeamId = matched.id
                                        selectedSpecialistEmail = ""
                                        selectedSpecialistName = ""
                                    }
                                }
                                recomputeSpecialists()
                            }) {
                                Text(app)
                                    .font(.system(size: 12, weight: isSel ? .bold : .medium))
                                    .foregroundColor(isSel ? tealColor : Color.appTextSecondary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(isSel ? activeChipBg : Color.appSurface)
                                    .cornerRadius(8)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8)
                                            .stroke(isSel ? tealColor : Color.appCardBorder, lineWidth: 1)
                                    )
                            }
                            .buttonStyle(BorderlessButtonStyle())
                        }
                    }
                }
            }

            Text("Chuyên Viên Phụ Trách:")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundColor(Color.appTextPrimary)
                .padding(.top, 2)
        }
    }

    private var specialistTeamPoolRow: some View {
        let tealColor = colorScheme == .dark ? Color(hex: "#2DD4BF") : Color(hex: "#0D9488")
        let isTeamSelected = selectedSpecialistEmail.isEmpty
        return Button(action: {
            selectedSpecialistEmail = ""
            selectedSpecialistName = "Tổ \(currentSpecialistTeam?.name ?? selectedSpecialistTeamId)"
        }) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .stroke(isTeamSelected ? tealColor : Color.gray.opacity(0.5), lineWidth: 2)
                        .frame(width: 20, height: 20)
                    if isTeamSelected {
                        Circle()
                            .fill(tealColor)
                            .frame(width: 10, height: 10)
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("Phân công chung cho cả \(currentSpecialistTeam?.name ?? "Tổ chuyên môn")")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundColor(isTeamSelected ? tealColor : Color.appTextPrimary)

                        Text("🎯 Team Pool")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundColor(Color(hex: "#0D9488"))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color(hex: "#CCFBF1"))
                            .cornerRadius(4)
                    }

                    Text("Toàn bộ chuyên viên trong tổ đều nhận thông báo, ai online trước sẽ nhận xử lý")
                        .font(.system(size: 11.5))
                        .foregroundColor(Color.appTextSecondary)
                }

                Spacer(minLength: 0)
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 4)
            .background(isTeamSelected ? Color(hex: "#F0FDFA") : Color.clear)
            .cornerRadius(8)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
    }

    @ViewBuilder
    private func specialistRow(_ spec: User, workload: Int, nowMs: Int64) -> some View {
        let tealColor = colorScheme == .dark ? Color(hex: "#2DD4BF") : Color(hex: "#0D9488")
        let isSelected = selectedSpecialistEmail.caseInsensitiveCompare(spec.email) == .orderedSame
        let isOnline = spec.isOnline || spec.isOnDuty

        Button(action: {
            selectedSpecialistEmail = spec.email
            selectedSpecialistName = spec.fullName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? spec.email : spec.fullName
        }) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .stroke(isSelected ? tealColor : Color.gray.opacity(0.5), lineWidth: 2)
                        .frame(width: 20, height: 20)
                    if isSelected {
                        Circle()
                            .fill(tealColor)
                            .frame(width: 10, height: 10)
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(spec.fullName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? spec.email : spec.fullName)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundColor(Color.appTextPrimary)
                            .lineLimit(1)

                        Circle()
                            .fill(isOnline ? (spec.isOnDuty ? Color(hex: "#2563EB") : Color(hex: "#10B981")) : Color.gray)
                            .frame(width: 7, height: 7)

                        let onlineBadge = isOnline ? (spec.isOnDuty ? "Online • Đang trực (\(spec.onDutyShift.isEmpty ? "Ca" : spec.onDutyShift))" : "Online") : "Offline"
                        Text(onlineBadge)
                            .font(.system(size: 11))
                            .foregroundColor(isOnline ? (spec.isOnDuty ? Color(hex: "#2563EB") : Color(hex: "#10B981")) : Color.gray)
                            .lineLimit(1)
                    }

                    let statusText = isOnline
                        ? (workload == 0 ? "🟢 Đang rảnh (0 việc)" : "🔴 Bận (\(workload) việc)")
                        : (workload == 0 ? "⚪ Ngoại tuyến" : "⚪ Ngoại tuyến (dở dang \(workload) việc)")
                    let statusColor = isOnline
                        ? (workload == 0 ? Color(hex: "#10B981") : Color(hex: "#EF4444"))
                        : Color.gray

                    Text(statusText)
                        .font(.system(size: 11.5))
                        .foregroundColor(statusColor)
                }

                Spacer(minLength: 0)
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
    }

    // MARK: - 4. NOTE SECTION (KHÔNG LỒNG UIScrollView/TextEditor)
    private var noteSectionView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(targetRole == "SPECIALIST" ? "Ghi chú cho Chuyên viên (tùy chọn):" : "Ghi chú điều phối (tùy chọn):")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Color.appTextPrimary)

            let quickNotes: [String] = targetRole == "SPECIALIST"
                ? ["Ưu tiên xử lý gấp", "Kiểm tra log / dữ liệu", "Kiểm tra phân quyền / tài khoản", "Phối hợp đơn vị xác minh"]
                : ["Ưu tiên xử lý gấp", "Hỗ trợ từ xa (Remote) trước", "Liên hệ siêu thị trước khi qua", "Kiểm tra phần cứng tại chỗ"]

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(quickNotes, id: \.self) { chip in
                        Button(action: {
                            let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
                            if trimmed.isEmpty {
                                note = chip
                            } else if !trimmed.contains(chip) {
                                note = "\(trimmed). \(chip)"
                            }
                        }) {
                            Text("+ \(chip)")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(targetRole == "SPECIALIST" ? Color(hex: "#0F766E") : Color(hex: "#1D4ED8"))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(targetRole == "SPECIALIST" ? Color(hex: "#F0FDFA") : Color(hex: "#EFF6FF"))
                                .cornerRadius(12)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12)
                                        .stroke(targetRole == "SPECIALIST" ? Color(hex: "#99F6E4") : Color(hex: "#BFDBFE"), lineWidth: 1)
                                )
                        }
                        .buttonStyle(BorderlessButtonStyle())
                    }
                }
            }

            TextField("Nhập ghi chú điều phối...", text: $note)
                .font(.system(size: 13.5))
                .foregroundColor(Color.appTextPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 10)
                .background(colorScheme == .dark ? Color(hex: "#161F2E") : Color(hex: "#F8FAFC"))
                .cornerRadius(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.appCardBorder, lineWidth: 1))
        }
    }

    // MARK: - 5. BOTTOM ACTION BUTTONS
    private var bottomActionButtons: some View {
        HStack(spacing: 16) {
            Spacer()

            Button(action: onDismiss) {
                Text("Hủy")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(Color.appPrimaryPink)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
            }
            .disabled(isSubmitting)

            Button(action: handleDispatch) {
                HStack(spacing: 6) {
                    if isSubmitting {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                            .scaleEffect(0.8)
                    }
                    Text(targetRole == "SPECIALIST" ? "⚡ Điều phối Chuyên viên" : "Điều phối")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 10)
                .background(targetRole == "SPECIALIST" ? Color(hex: "#0D9488") : Color.appPrimaryPink)
                .clipShape(Capsule())
            }
            .disabled(isSubmitting)
        }
    }

    // MARK: - DISPATCH LOGIC
    private func handleDispatch() {
        isSubmitting = true
        if targetRole == "SPECIALIST" {
            let specUser = staff.first { $0.email.caseInsensitiveCompare(selectedSpecialistEmail) == .orderedSame }
                ?? viewModel.allStaffList.first { $0.email.caseInsensitiveCompare(selectedSpecialistEmail) == .orderedSame }
            let specName: String
            if let user = specUser, !user.fullName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               user.fullName.lowercased() != "admin", user.fullName.lowercased() != "user" {
                specName = user.fullName.trimmingCharacters(in: .whitespacesAndNewlines)
            } else if !selectedSpecialistEmail.isEmpty {
                specName = selectedSpecialistEmail.components(separatedBy: "@").first ?? selectedSpecialistEmail
            } else {
                specName = ""
            }

            let effectiveTeamId: String
            if let userTeam = specUser?.toNghiepVu.trimmingCharacters(in: .whitespacesAndNewlines), !userTeam.isEmpty {
                effectiveTeamId = userTeam
            } else {
                effectiveTeamId = selectedSpecialistTeamId
            }

            let teamList = teams
            let effectiveTeamObj = teamList.first { $0.id.caseInsensitiveCompare(effectiveTeamId) == .orderedSame } ?? currentSpecialistTeam
            let resolvedName = SpecialistTeamDefaults.resolveTeamDisplayName(effectiveTeamId)
            let effectiveTeamName = resolvedName.isEmpty ? (effectiveTeamObj?.name ?? effectiveTeamId) : resolvedName

            viewModel.assignTicket(
                ticketId: ticket.id,
                deptId: effectiveTeamId,
                deptName: effectiveTeamName,
                techEmail: selectedSpecialistEmail,
                techName: specName,
                note: note.trimmingCharacters(in: .whitespacesAndNewlines),
                assignedCluster: "",
                assignedRegion: "",
                assignedApplication: selectedApp,
                assignedRole: "SPECIALIST",
                newPriority: selectedPriority
            ) { success in
                isSubmitting = false
                if success {
                    onDismiss()
                }
            }
        } else {
            let matchedKtv = ktvs.first(where: { $0.email.caseInsensitiveCompare(selectedTechEmail) == .orderedSame })
                ?? viewModel.ktvTechnicians.first(where: { $0.email.caseInsensitiveCompare(selectedTechEmail) == .orderedSame })
            let techName = !selectedTechName.isEmpty ? selectedTechName : (matchedKtv?.name ?? selectedTechEmail)
            let clusterFromFilter = (selectedCluster == "Tất cả") ? "" : selectedCluster
            let effectiveCluster = !(matchedKtv?.maKhuVuc.isEmpty ?? true) ? (matchedKtv?.maKhuVuc ?? clusterFromFilter) : clusterFromFilter
            viewModel.assignTicket(
                ticketId: ticket.id,
                deptId: selectedDeptId,
                deptName: selectedDeptName,
                techEmail: selectedTechEmail,
                techName: techName,
                note: note.trimmingCharacters(in: .whitespacesAndNewlines),
                assignedCluster: effectiveCluster,
                assignedRegion: effectiveCluster,
                assignedApplication: "",
                assignedRole: "TECH",
                newPriority: selectedPriority
            ) { success in
                isSubmitting = false
                if success {
                    onDismiss()
                }
            }
        }
    }
}
