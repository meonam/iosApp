import SwiftUI

// MARK: - SPECIALIST TEAM DEFINITIONS (ĐỒNG BỘ 1:1 VỚI ANDROID SPECIALISTTEAMDEFAULTS)
public let DEFAULT_SPECIALIST_TEAMS: [SpecialistTeamInfo] = SpecialistTeamDefaults.TEAMS

// MARK: - DISPATCH TICKET SHEET (ĐỒNG BỘ 1:1 VỚI ANDROID)
public struct DispatchTicketSheet: View {

    public var ticket: SupportTicket
    @ObservedObject public var viewModel: SupportViewModel
    public var onDismiss: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    @State private var targetRole: String = "TECH" // "TECH" or "SPECIALIST"
    @State private var selectedDeptId: String = "IT_TAP_TRUNG"
    @State private var selectedDeptName: String = "IT TẬP TRUNG"
    @State private var selectedCluster: String = ""
    @State private var selectedTechEmail: String = ""
    @State private var selectedTechName: String = ""
    
    // Specialist state
    @State private var selectedSpecialistTeamId: String = "TO_KY_THUAT_UNG_DUNG"
    @State private var selectedApp: String = ""
    @State private var selectedSpecialistEmail: String = ""
    @State private var selectedSpecialistName: String = ""

    // Priority state (chuẩn chữ HOA: URGENT / HIGH / NORMAL / LOW)
    @State private var selectedPriority: String = "NORMAL"

    @State private var note: String = ""
    @State private var isSubmitting: Bool = false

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
        }
    }

    private var allKnownClusterCodes: [String] {
        var set = Set<String>()
        for ktv in viewModel.ktvTechnicians {
            let k = ktv.maKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if !k.isEmpty { set.insert(k) }
        }
        for unit in viewModel.companyUnits {
            let k = unit.maKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if !k.isEmpty { set.insert(k) }
        }
        if !ticketCluster.isEmpty {
            set.insert(ticketCluster.uppercased())
        }
        if set.isEmpty {
            return defaultParentClusters
        }
        return Array(set).sorted()
    }

    private var homeParentCluster: String {
        let tc = ticketCluster.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return tc.components(separatedBy: "-").first ?? ""
    }

    private var parentClusters: [String] {
        var parents = Set<String>()
        for code in allKnownClusterCodes {
            if let p = code.components(separatedBy: "-").first, !p.isEmpty {
                parents.insert(p)
            }
        }
        if parents.isEmpty {
            return defaultParentClusters
        }
        let homeP = homeParentCluster
        return Array(parents).sorted { a, b in
            let aHome = !homeP.isEmpty && a == homeP
            let bHome = !homeP.isEmpty && b == homeP
            if aHome != bHome { return aHome }
            return a.localizedStandardCompare(b) == .orderedAscending
        }
    }

    private var activeParentCluster: String {
        let sel = selectedCluster.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if sel.isEmpty || sel == "TẤT CẢ" { return "" }
        return sel.components(separatedBy: "-").first ?? ""
    }

    private var subClustersForActiveParent: [String] {
        let p = activeParentCluster
        if p.isEmpty { return [] }
        return allKnownClusterCodes.filter { code in
            code.contains("-") && (code.components(separatedBy: "-").first == p)
        }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private var ticketCluster: String {
        if !ticket.assignedCluster.isEmpty {
            return WorkingHoursHelper.normalizeClusterCode(ticket.assignedCluster)
        }
        return WorkingHoursHelper.resolveUnitCluster(units: viewModel.companyUnits, donViName: ticket.donVi)
    }

    private var clusterSuggestion: ClusterTechSuggestion? {
        let cl = ticketCluster
        if cl.isEmpty { return nil }
        var workloadMap: [String: Int] = [:]
        for ktv in viewModel.ktvTechnicians {
            workloadMap[ktv.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] = viewModel.getActiveTicketCount(email: ktv.email)
        }
        return WorkingHoursHelper.suggestClusterTechnician(ktvList: viewModel.ktvTechnicians, targetCluster: cl, workloadMap: workloadMap)
    }

    private var currentSpecialistTeam: SpecialistTeamInfo {
        let teams = viewModel.specialistTeams.isEmpty ? SpecialistTeamDefaults.TEAMS : viewModel.specialistTeams
        return teams.first { $0.id.caseInsensitiveCompare(selectedSpecialistTeamId) == .orderedSame } ?? teams[0]
    }

    private var specialistsInTeam: [User] {
        let teamName = currentSpecialistTeam.name
        let allStaff = viewModel.allStaffList
        let matched = allStaff.filter { u in
            let uEmail = u.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let isValidEmail = uEmail.contains("@") && !uEmail.hasPrefix("device_")
            if !isValidEmail { return false }
            let uDept = u.departmentId.trimmingCharacters(in: .whitespacesAndNewlines)
            let uDonVi = u.donVi.trimmingCharacters(in: .whitespacesAndNewlines)
            let uKv = u.maKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines)
            let uTeam = u.toNghiepVu.trimmingCharacters(in: .whitespacesAndNewlines)
            let r = u.role.lowercased()
            let isSpec = r == "chuyenvien" || r == "specialist"

            return uTeam.caseInsensitiveCompare(selectedSpecialistTeamId) == .orderedSame ||
                   uKv.caseInsensitiveCompare(selectedSpecialistTeamId) == .orderedSame ||
                   uDept.caseInsensitiveCompare(selectedSpecialistTeamId) == .orderedSame ||
                   (!teamName.isEmpty && (
                       uDept.localizedCaseInsensitiveContains(teamName) ||
                       teamName.localizedCaseInsensitiveContains(uDept) ||
                       uDonVi.localizedCaseInsensitiveContains(teamName) ||
                       uKv.localizedCaseInsensitiveContains(teamName)
                   )) ||
                   (isSpec && selectedSpecialistTeamId.isEmpty)
        }

        let list = !matched.isEmpty ? matched : allStaff.filter { u in
            let uEmail = u.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let isValidEmail = uEmail.contains("@") && !uEmail.hasPrefix("device_")
            if !isValidEmail { return false }
            let uDept = u.departmentId.trimmingCharacters(in: .whitespacesAndNewlines)
            let uDonVi = u.donVi.trimmingCharacters(in: .whitespacesAndNewlines)
            let r = u.role.uppercased()

            return uDept.localizedCaseInsensitiveContains("CNTT") ||
                   uDept.localizedCaseInsensitiveContains("PCNTT") ||
                   uDonVi.localizedCaseInsensitiveContains("CNTT") ||
                   uDonVi.localizedCaseInsensitiveContains("PCNTT") ||
                   r.contains("ADMIN") ||
                   r.contains("CHUYENVIEN") ||
                   r.contains("SPECIALIST") ||
                   r.contains("STAFF")
        }

        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        return list.sorted { a, b in
            let aOnline = a.isOnDuty || (a.isOnline && a.lastActiveAt > 0 && (nowMs - a.lastActiveAt <= 15 * 60 * 1000))
            let bOnline = b.isOnDuty || (b.isOnline && b.lastActiveAt > 0 && (nowMs - b.lastActiveAt <= 15 * 60 * 1000))
            if aOnline != bOnline { return aOnline && !bOnline }
            let aWork = viewModel.getActiveTicketCount(email: a.email)
            let bWork = viewModel.getActiveTicketCount(email: b.email)
            if aWork != bWork { return aWork < bWork }
            return a.fullName < b.fullName
        }
    }

    private var filteredTechs: [KtvOnlineLocation] {
        let fieldOnly = viewModel.ktvTechnicians.filter { !$0.isSpecialist }
        let sel = selectedCluster.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let matched: [KtvOnlineLocation]
        if sel.isEmpty || sel == "TẤT CẢ" {
            matched = fieldOnly
        } else {
            matched = fieldOnly.filter { tech in
                let u = tech.maKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                if sel.contains("-") {
                    return u == sel
                } else {
                    return u == sel || u.hasPrefix("\(sel)-")
                }
            }
        }
        return matched.sorted { a, b in
            let aOnline = a.isOnline || a.isOnDuty
            let bOnline = b.isOnline || b.isOnDuty
            if aOnline != bOnline { return aOnline && !bOnline }
            let aWork = viewModel.getActiveTicketCount(email: a.email)
            let bWork = viewModel.getActiveTicketCount(email: b.email)
            if aWork != bWork { return aWork < bWork }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    public var body: some View {
        NavigationView {
            ZStack {
                Color.appBackground.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        // 0. MỨC ĐỘ ƯU TIÊN (SLA)
                        prioritySelectionSection

                        // 1. TABS SWITCHER: KTV Địa bàn vs Chuyên viên
                        switcherTabs

                        if targetRole == "TECH" {
                            ktvSectionView
                        } else {
                            specialistSectionView
                        }

                        // Ghi chú điều phối + Quick Chips chọn nhanh
                        VStack(alignment: .leading, spacing: 6) {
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
                                                .padding(.vertical, 4)
                                                .background(targetRole == "SPECIALIST" ? Color(hex: "#F0FDFA") : Color(hex: "#EFF6FF"))
                                                .cornerRadius(12)
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 12)
                                                        .stroke(targetRole == "SPECIALIST" ? Color(hex: "#99F6E4") : Color(hex: "#BFDBFE"), lineWidth: 1)
                                                )
                                        }
                                        .buttonStyle(PlainButtonStyle())
                                    }
                                }
                            }

                            TextEditor(text: $note)
                                .font(.system(size: 13.5))
                                .foregroundColor(Color.appTextPrimary)
                                .frame(height: 70)
                                .padding(6)
                                .background(colorScheme == .dark ? Color(hex: "#161F2E") : Color(hex: "#F8FAFC"))
                                .cornerRadius(8)
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.appCardBorder, lineWidth: 1))
                        }

                        Spacer(minLength: 20)

                        // Bottom Action Buttons
                        bottomActionButtons
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Điều phối Ticket")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Đóng") { onDismiss() }
                        .foregroundColor(Color.appPrimaryPink)
                }
            }
            .onAppear {
                viewModel.fetchKtvTechnicians()
                viewModel.fetchStaffAndSpecialistTeams()
                viewModel.fetchCompanyUnits()

                let detected = ticketCluster
                if !detected.isEmpty {
                    if selectedCluster.isEmpty {
                        selectedCluster = detected
                    }
                    if selectedTechEmail.isEmpty, let top = clusterSuggestion {
                        selectedTechEmail = top.email
                        selectedTechName = top.name
                    }
                }
            }
            .onChange(of: viewModel.companyUnits) { _ in
                let detected = ticketCluster
                if !detected.isEmpty && selectedCluster.isEmpty {
                    selectedCluster = detected
                }
            }
            .onChange(of: viewModel.ktvTechnicians.map { $0.email }) { _ in
                if selectedTechEmail.isEmpty, let top = clusterSuggestion {
                    selectedTechEmail = top.email
                    selectedTechName = top.name
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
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
                    Button(action: {
                        selectedPriority = item.0
                    }) {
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
                    .buttonStyle(PlainButtonStyle())
                }
            }
        }
    }

    // MARK: - 1. SWITCHER TABS (KTV ĐỊA BÀN vs CHUYÊN VIÊN)
    private var switcherTabs: some View {
        HStack(spacing: 6) {
            Button(action: {
                withAnimation { targetRole = "TECH" }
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
                .shadow(color: targetRole == "TECH" ? Color.black.opacity(colorScheme == .dark ? 0.2 : 0.05) : Color.clear, radius: 2)
            }

            Button(action: {
                withAnimation { targetRole = "SPECIALIST" }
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
                .shadow(color: targetRole == "SPECIALIST" ? Color.black.opacity(colorScheme == .dark ? 0.2 : 0.05) : Color.clear, radius: 2)
            }
        }
        .padding(3)
        .background(Color.appSurfaceVariant)
        .cornerRadius(8)
    }

    // MARK: - 2. KTV SECTION
    private var ktvSectionView: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Phòng ban xử lý
            VStack(alignment: .leading, spacing: 8) {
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
                    Text("IT TẬP TRUNG")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(Color.appTextPrimary)
                }
                .padding(.vertical, 4)
            }

            // GỢI Ý ĐIỀU PHỐI THEO CỤM (1-CHẠM)
            if let suggestion = clusterSuggestion {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "sparkles")
                            .foregroundColor(Color(hex: "#2563EB"))
                            .font(.system(size: 13, weight: .bold))
                        Text("GỢI Ý KTV THEO CỤM SỞ TẠI (Đơn vị: \(ticket.donVi.isEmpty ? "Chưa rõ" : ticket.donVi) • Cụm: \(suggestion.cluster))")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundColor(Color(hex: "#1E40AF"))
                        Spacer()
                    }

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(suggestion.name)
                                    .font(.system(size: 13.5, weight: .bold))
                                    .foregroundColor(Color.appTextPrimary)
                                Text(suggestion.isOnline ? "🟢 Online" : "⚪ Gần đây")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundColor(suggestion.isOnline ? Color(hex: "#15803D") : Color(hex: "#64748B"))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(suggestion.isOnline ? Color(hex: "#DCFCE7") : Color(hex: "#F1F5F9"))
                                    .cornerRadius(4)
                            }
                            Text(suggestion.reason)
                                .font(.system(size: 11))
                                .foregroundColor(Color.appTextSecondary)
                        }

                        Spacer()

                        Button(action: {
                            selectedTechEmail = suggestion.email
                            selectedTechName = suggestion.name
                            selectedCluster = suggestion.cluster
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 12))
                                Text("Chọn nhanh")
                                    .font(.system(size: 12, weight: .bold))
                            }
                            .foregroundColor(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color(hex: "#2563EB"))
                            .cornerRadius(6)
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }
                .padding(10)
                .background(Color(hex: "#EFF6FF"))
                .cornerRadius(10)
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color(hex: "#BFDBFE"), lineWidth: 1)
                )
            }

            // Lọc kỹ thuật viên theo Cụm 2 tầng (Tầng 1: Cụm cha -> Tầng 2: Nhóm con)
            VStack(alignment: .leading, spacing: 6) {
                Text("Lọc KTV theo Cụm / Nhóm:")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color.appTextPrimary)

                // Tầng 1: Tất cả + Cụm cha (HCM1, HCM2, HCM3, HO...)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        let isAllSel = selectedCluster.isEmpty || selectedCluster == "Tất cả"
                        Button(action: { selectedCluster = "" }) {
                            Text("🌐 Tất cả")
                                .font(.system(size: 12, weight: isAllSel ? .bold : .medium))
                                .foregroundColor(isAllSel ? .white : Color.appTextSecondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(isAllSel ? Color.appSecondaryDarkBlue : Color.appSurface)
                                .cornerRadius(8)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(isAllSel ? Color.appSecondaryDarkBlue : Color.appCardBorder, lineWidth: 1)
                                )
                        }

                        ForEach(parentClusters, id: \.self) { parent in
                            let isParentActive = !isAllSel && activeParentCluster.caseInsensitiveCompare(parent) == .orderedSame
                            let isHomeP = !homeParentCluster.isEmpty && homeParentCluster.caseInsensitiveCompare(parent) == .orderedSame
                            Button(action: { selectedCluster = parent }) {
                                Text((isHomeP ? "🎯 " : "") + parent)
                                    .font(.system(size: 12, weight: isParentActive ? .bold : .medium))
                                    .foregroundColor(isParentActive ? .white : (isHomeP ? Color(hex: "#1D4ED8") : Color.appTextSecondary))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(isParentActive ? (isHomeP ? Color(hex: "#2563EB") : Color(hex: "#D97706")) : (isHomeP ? Color(hex: "#EFF6FF") : Color.appSurface))
                                    .cornerRadius(8)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8)
                                            .stroke(isParentActive ? Color.clear : (isHomeP ? Color(hex: "#93C5FD") : Color.appCardBorder), lineWidth: 1)
                                    )
                            }
                        }
                    }
                }

                // Tầng 2: Nhóm con (chỉ hiện khi Cụm cha đang chọn có nhóm con)
                if !subClustersForActiveParent.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            let isWholeParent = selectedCluster.caseInsensitiveCompare(activeParentCluster) == .orderedSame
                            Button(action: { selectedCluster = activeParentCluster }) {
                                Text("Cả \(activeParentCluster)")
                                    .font(.system(size: 11.5, weight: isWholeParent ? .bold : .medium))
                                    .foregroundColor(isWholeParent ? .white : Color.appTextSecondary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(isWholeParent ? Color(hex: "#334155") : Color.appSurface)
                                    .cornerRadius(6)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(isWholeParent ? Color.clear : Color.appCardBorder, lineWidth: 1)
                                    )
                            }

                            ForEach(subClustersForActiveParent, id: \.self) { sub in
                                let isSubSel = selectedCluster.caseInsensitiveCompare(sub) == .orderedSame
                                let isHomeSub = !ticketCluster.isEmpty && ticketCluster.caseInsensitiveCompare(sub) == .orderedSame
                                Button(action: { selectedCluster = sub }) {
                                    Text((isHomeSub ? "🎯 " : "") + sub)
                                        .font(.system(size: 11.5, weight: isSubSel ? .bold : .medium))
                                        .foregroundColor(isSubSel ? .white : (isHomeSub ? Color(hex: "#1D4ED8") : Color.appTextSecondary))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(isSubSel ? (isHomeSub ? Color(hex: "#2563EB") : Color(hex: "#D97706")) : (isHomeSub ? Color(hex: "#EFF6FF") : Color.appSurface))
                                        .cornerRadius(6)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6)
                                                .stroke(isSubSel ? Color.clear : (isHomeSub ? Color(hex: "#93C5FD") : Color.appCardBorder), lineWidth: 1)
                                        )
                                }
                            }
                        }
                    }
                }
            }

            // Danh sách Kỹ thuật viên
            VStack(alignment: .leading, spacing: 8) {
                Text("Kỹ thuật viên:")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(Color.appTextPrimary)

                if viewModel.isLoadingKtvs {
                    HStack {
                        Spacer()
                        ProgressView("Đang tải danh sách KTV...")
                        Spacer()
                    }
                    .padding(.vertical, 16)
                } else if filteredTechs.isEmpty {
                    Text("Không có KTV phù hợp với cụm đã chọn")
                        .font(.system(size: 13))
                        .foregroundColor(Color.appTextSecondary)
                        .italic()
                        .padding(.vertical, 8)
                } else {
                    VStack(spacing: 8) {
                        ForEach(Array(filteredTechs.prefix(50)), id: \.email) { (tech: KtvOnlineLocation) in
                            techRow(tech)
                        }
                    }
                }
            }
        }
    }

    private func dutyStatusText(_ tech: KtvOnlineLocation) -> String {
        if tech.isOnDuty {
            let shift: String = tech.onDutyShift.isEmpty ? "Ca trực" : tech.onDutyShift
            return "🟢 Đang trực (" + shift + ")"
        }
        return tech.isOnline ? "Online" : "Offline"
    }

    @ViewBuilder
    private func techRow(_ tech: KtvOnlineLocation) -> some View {
                            let isSelected = selectedTechEmail == tech.email
                            let workload = viewModel.getActiveTicketCount(email: tech.email)
                            let isMatchingCluster = !ticketCluster.isEmpty &&
                                (WorkingHoursHelper.normalizeClusterCode(tech.maKhuVuc) == WorkingHoursHelper.normalizeClusterCode(ticketCluster) ||
                                 tech.maKhuVuc.localizedCaseInsensitiveContains(ticketCluster))

                            Button(action: {
                                selectedTechEmail = tech.email
                                selectedTechName = tech.name
                            }) {
                                HStack(spacing: 12) {
                                    // Custom Radio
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
                                            }
                                        }
                                    }

                                    Spacer()
                                }
                                .padding(.vertical, 8)
                                .padding(.horizontal, 4)
                            }
                            .buttonStyle(PlainButtonStyle())
    }

    // MARK: - 3. SPECIALIST SECTION
    private var specialistSectionView: some View {
        let tealColor = colorScheme == .dark ? Color(hex: "#2DD4BF") : Color(hex: "#0D9488")
        let activeChipBg = colorScheme == .dark ? Color(hex: "#134E4A") : Color(hex: "#CCFBF1")
        let teams = viewModel.specialistTeams.isEmpty ? SpecialistTeamDefaults.TEAMS : viewModel.specialistTeams

        return VStack(alignment: .leading, spacing: 14) {
            // Tổ Chuyên Môn Phụ Trách
            VStack(alignment: .leading, spacing: 8) {
                Text("Tổ Chuyên Môn Phụ Trách (*):")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(Color.appTextPrimary)

                VStack(spacing: 8) {
                    ForEach(teams) { team in
                        let isSelected = selectedSpecialistTeamId.caseInsensitiveCompare(team.id) == .orderedSame
                        Button(action: {
                            selectedSpecialistTeamId = team.id
                            selectedSpecialistEmail = ""
                            selectedSpecialistName = ""
                            if !selectedApp.isEmpty && !team.applications.contains(where: { $0.caseInsensitiveCompare(selectedApp) == .orderedSame }) {
                                selectedApp = ""
                            }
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
                                    Text(team.name)
                                        .font(.system(size: 13.5, weight: .bold))
                                        .foregroundColor(isSelected ? tealColor : Color.appTextPrimary)

                                    Text(team.applications.joined(separator: ", "))
                                        .font(.system(size: 11))
                                        .foregroundColor(Color.appTextSecondary)
                                }

                                Spacer()
                            }
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }
            }

            // Ứng Dụng Nghiệp Vụ / Hệ Thống
            VStack(alignment: .leading, spacing: 8) {
                Text("Ứng Dụng Nghiệp Vụ / Hệ Thống:")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(Color.appTextPrimary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Button(action: { selectedApp = "" }) {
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

                        ForEach(currentSpecialistTeam.applications, id: \.self) { app in
                            let isSel = selectedApp.caseInsensitiveCompare(app) == .orderedSame
                            Button(action: {
                                if isSel {
                                    selectedApp = ""
                                } else {
                                    selectedApp = app
                                    let matchedTeam = teams.first { team in
                                        team.applications.contains { $0.caseInsensitiveCompare(app) == .orderedSame }
                                    }
                                    if let matched = matchedTeam, matched.id.caseInsensitiveCompare(selectedSpecialistTeamId) != .orderedSame {
                                        selectedSpecialistTeamId = matched.id
                                        selectedSpecialistEmail = ""
                                        selectedSpecialistName = ""
                                    }
                                }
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
                        }
                    }
                }
            }

            // Chuyên Viên Phụ Trách
            VStack(alignment: .leading, spacing: 8) {
                Text("Chuyên Viên Phụ Trách:")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(Color.appTextPrimary)

                if viewModel.isLoadingStaff {
                    HStack {
                        Spacer()
                        ProgressView("Đang tải danh sách chuyên viên...")
                            .font(.system(size: 12))
                        Spacer()
                    }
                    .padding(.vertical, 12)
                } else {
                    // Tùy chọn Phương án 1: Phân công chung cho cả Tổ (thành viên tự nhận) — chỉ render 1 lần duy nhất
                    let isTeamSelected = selectedSpecialistEmail.isEmpty
                    Button(action: {
                        selectedSpecialistEmail = ""
                        selectedSpecialistName = "Tổ \(currentSpecialistTeam.name)"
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
                                    Text("Phân công chung cho cả \(currentSpecialistTeam.name)")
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

                            Spacer()
                        }
                        .padding(.vertical, 6)
                        .padding(.horizontal, 4)
                        .background(isTeamSelected ? Color(hex: "#F0FDFA") : Color.clear)
                        .cornerRadius(8)
                    }
                    .buttonStyle(PlainButtonStyle())

                    Divider().padding(.vertical, 2)

                    if specialistsInTeam.isEmpty {
                        Text("Chưa có chuyên viên cụ thể trong tổ này — hệ thống sẽ gửi thông báo chung cho cả Tổ.")
                            .font(.system(size: 12))
                            .foregroundColor(Color.appTextSecondary)
                            .italic()
                            .padding(.vertical, 4)
                    }

                    ForEach(Array(specialistsInTeam.prefix(50)), id: \.email) { spec in
                        let isSelected = selectedSpecialistEmail.caseInsensitiveCompare(spec.email) == .orderedSame
                        let isAppOnline = spec.isOnline && (spec.lastActiveAt > 0) && (Int64(Date().timeIntervalSince1970 * 1000) - spec.lastActiveAt <= 15 * 60 * 1000)
                        let isOnline = isAppOnline || spec.isOnDuty
                        let workload = viewModel.getActiveTicketCount(email: spec.email)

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

                                        Circle()
                                            .fill(spec.isOnDuty ? Color(hex: "#2563EB") : (isOnline ? Color(hex: "#10B981") : Color.gray))
                                            .frame(width: 7, height: 7)

                                        let onlineBadge = spec.isOnDuty ? "Đang trực (\(spec.onDutyShift.isEmpty ? "Ca" : spec.onDutyShift))" : (isOnline ? "Online" : "Offline")
                                        Text(onlineBadge)
                                            .font(.system(size: 11))
                                            .foregroundColor(spec.isOnDuty ? Color(hex: "#2563EB") : (isOnline ? Color(hex: "#10B981") : Color.gray))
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

                                Spacer()
                            }
                            .padding(.vertical, 6)
                            .padding(.horizontal, 4)
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }
            }
        }
    }

    // MARK: - 4. BOTTOM ACTION BUTTONS
    private var bottomActionButtons: some View {
        HStack(spacing: 16) {
            Spacer()

            // Nút Hủy
            Button(action: onDismiss) {
                Text("Hủy")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(Color.appPrimaryPink)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
            }
            .disabled(isSubmitting)

            // Nút Điều phối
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
        .padding(.top, 8)
    }

    // MARK: - DISPATCH LOGIC
    private func handleDispatch() {
        isSubmitting = true
        if targetRole == "SPECIALIST" {
            let specUser = viewModel.allStaffList.first { $0.email.caseInsensitiveCompare(selectedSpecialistEmail) == .orderedSame }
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

            let teams = viewModel.specialistTeams.isEmpty ? SpecialistTeamDefaults.TEAMS : viewModel.specialistTeams
            let effectiveTeamObj = teams.first { $0.id.caseInsensitiveCompare(effectiveTeamId) == .orderedSame } ?? currentSpecialistTeam
            let resolvedName = SpecialistTeamDefaults.resolveTeamDisplayName(effectiveTeamId)
            let effectiveTeamName = resolvedName.isEmpty ? effectiveTeamObj.name : resolvedName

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
            let matchedKtv = viewModel.ktvTechnicians.first(where: { $0.email.caseInsensitiveCompare(selectedTechEmail) == .orderedSame })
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
