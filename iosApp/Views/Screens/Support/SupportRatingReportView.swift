import SwiftUI

public struct SupportRatingReportView: View {
    @ObservedObject var viewModel: SupportViewModel
    var onBack: () -> Void

    @State private var tickets: [SupportTicket] = []
    @State private var isLoading: Bool = true
    
    // Filters (Toàn bộ | Tháng | Quý | Năm — đồng bộ 100% Web)
    @State private var periodType: String = "MONTH" // ALL | MONTH | QUARTER | YEAR
    @State private var selectedMonth: Date = Date()
    @State private var selectedYear: Int = Calendar.current.component(.year, from: Date())
    @State private var selectedQuarter: Int = ((Calendar.current.component(.month, from: Date()) - 1) / 3) + 1
    @State private var selectedKtv: String = "ALL" // "ALL" | "__HELPDESK__" | email (lowercase)
    @State private var selectedCategory: String = "ALL" // ALL | HARDWARE | SOFTWARE | NETWORK | OTHER
    @State private var ktvOptions: [(key: String, label: String)] = [("ALL", "Tất cả")]

    private var yearOptions: [Int] {
        let cy = Calendar.current.component(.year, from: Date())
        return (0..<4).map { cy - $0 }
    }

    private var periodDisplayLabel: String {
        switch periodType {
        case "ALL": return "Toàn bộ"
        case "QUARTER": return "Quý \(selectedQuarter)/\(selectedYear)"
        case "YEAR": return "Năm \(selectedYear)"
        default: return formatMonth(selectedMonth)
        }
    }

    struct CategoryStat: Identifiable {
        let id: String
        let label: String
        let icon: String
        let count: Int
        let percent: Double
        let slaRate: Double
        let avgRating: Double
    }
    @State private var categoryStats: [CategoryStat] = []

    private var canViewAllReports: Bool {
        viewModel.user.isAdmin || viewModel.user.isSuperAdmin || viewModel.user.isHelpDesk || viewModel.user.isClusterLeader
    }

    private var monthOptions: [Date] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        let now = Date()
        return (0..<12).compactMap { offset in
            cal.date(byAdding: .month, value: -offset, to: now)
        }
    }
    
    // Stats models
    struct KtvStat: Identifiable {
        let id: String
        let name: String
        let totalTickets: Int
        let closedTickets: Int
        let avgRating: Double
        let slaRate: Double
    }
    
    @State private var stats: [KtvStat] = []
    @State private var systemTotalTickets: Int = 0
    @State private var systemTotalRatings: Int = 0
    @State private var systemSatisfactionRate: Double = 0.0
    @State private var systemSlaCompliance: Double = 0.0
    @State private var systemAvgRating: Double = 0.0
    @State private var enableHelpdeskSla: Bool = true
    @State private var slaPenaltyPercent: Int = 0
    
    public init(viewModel: SupportViewModel, onBack: @escaping () -> Void) {
        self.viewModel = viewModel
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
                        HStack(spacing: 12) {
                            Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                            Text("Báo cáo SLA & Đánh giá")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundColor(.white)
                            Spacer()
                            if !viewModel.user.isStaff && !isLoading {
                                Button(action: exportMonthlyCsv) {
                                    Image(systemName: "square.and.arrow.up")
                                        .font(.system(size: 17, weight: .semibold))
                                        .foregroundColor(.white)
                                        .frame(width: 40, height: 40)
                                }
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 8)
                    }
                    .background(Color.appTopBarColor)

                    if viewModel.user.isStaff {
                        VStack(spacing: 16) {
                            Spacer()
                            Image(systemName: "lock.shield.fill")
                                .font(.system(size: 54))
                                .foregroundColor(Color(hex: "#F59E0B"))
                            Text("Giới hạn quyền truy cập")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundColor(Color(hex: "#1E293B"))
                            Text("Báo cáo SLA & Đánh giá KTV toàn diện chỉ dành cho Ban Quản trị, Helpdesk và Kỹ thuật viên phụ trách.")
                                .font(.system(size: 13.5))
                                .foregroundColor(Color(hex: "#64748B"))
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 32)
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
                    } else {
                        // Filters (Toàn bộ | Tháng | Quý | Năm — đồng bộ 100% Web)
                        VStack(spacing: 10) {
                            Picker("Kỳ báo cáo", selection: $periodType) {
                                Text("Toàn bộ").tag("ALL")
                                Text("Tháng").tag("MONTH")
                                Text("Quý").tag("QUARTER")
                                Text("Năm").tag("YEAR")
                            }
                            .pickerStyle(SegmentedPickerStyle())
                            .onChange(of: periodType) { _ in calculateStats() }

                            HStack(spacing: 12) {
                                if periodType != "ALL" {
                                    Menu {
                                        if periodType == "MONTH" {
                                            ForEach(monthOptions, id: \.self) { mDate in
                                                Button(formatMonth(mDate)) {
                                                    selectedMonth = mDate
                                                    calculateStats()
                                                }
                                            }
                                        } else if periodType == "QUARTER" {
                                            ForEach(yearOptions, id: \.self) { yr in
                                                ForEach([4, 3, 2, 1], id: \.self) { q in
                                                    Button("Quý \(q)/\(yr)") {
                                                        selectedYear = yr
                                                        selectedQuarter = q
                                                        calculateStats()
                                                    }
                                                }
                                            }
                                        } else {
                                            ForEach(yearOptions, id: \.self) { yr in
                                                Button("Năm \(yr)") {
                                                    selectedYear = yr
                                                    calculateStats()
                                                }
                                            }
                                        }
                                    } label: {
                                        HStack {
                                            Image(systemName: "calendar")
                                                .foregroundColor(.appPrimary)
                                            Text(periodDisplayLabel)
                                                .font(.system(size: 14, weight: .semibold))
                                                .foregroundColor(Color.appTextPrimary)
                                            Image(systemName: "chevron.down")
                                                .font(.system(size: 11))
                                                .foregroundColor(.gray)
                                        }
                                        .padding(10)
                                        .background(Color.appSurface)
                                        .cornerRadius(8)
                                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.appCardBorder, lineWidth: 1))
                                    }
                                }
                                Spacer()
                                if canViewAllReports {
                                    Menu {
                                        ForEach(Array(ktvOptions.prefix(50)), id: \.key) { opt in
                                            Button(opt.label) {
                                                selectedKtv = opt.key
                                                calculateStats()
                                            }
                                        }
                                    } label: {
                                        HStack {
                                            Image(systemName: "person.fill")
                                                .foregroundColor(.appPrimary)
                                            Text(ktvOptions.first(where: { $0.key == selectedKtv })?.label ?? "Tất cả")
                                                .font(.system(size: 14, weight: .semibold))
                                                .foregroundColor(Color.appTextPrimary)
                                                .lineLimit(1)
                                            Image(systemName: "chevron.down")
                                                .font(.system(size: 12))
                                                .foregroundColor(.gray)
                                        }
                                        .padding(10)
                                        .background(Color.appSurface)
                                        .cornerRadius(8)
                                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.appCardBorder, lineWidth: 1))
                                    }
                                } else {
                                    HStack(spacing: 6) {
                                        Image(systemName: "person.badge.shield.checkmark.fill")
                                            .foregroundColor(.appPrimary)
                                        Text("Dữ liệu cá nhân")
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .foregroundColor(Color.appTextPrimary)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 8)
                                    .background(Color.appSurface)
                                    .cornerRadius(8)
                                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.appCardBorder, lineWidth: 1))
                                }
                            }
                        }
                        .padding(14)
                        .background(Color.appSurface)
                        
                        if isLoading {
                            Spacer()
                            ProgressView("Đang tải dữ liệu...")
                            Spacer()
                        } else {
                        ScrollView {
                            VStack(spacing: 14) {
                                // Tổng quan
                                HStack(spacing: 12) {
                                    statCard(title: "Điểm sao TB", value: String(format: "%.1f", systemAvgRating), icon: "star.fill", color: .orange)
                                    statCard(title: "Lượt đánh giá", value: "\(systemTotalRatings)/\(systemTotalTickets)", icon: "person.2.fill", color: .blue)
                                    statCard(title: "Tỷ lệ hài lòng", value: String(format: "%.0f%%", systemSatisfactionRate), icon: "heart.fill", color: .green)
                                }
                                
                                // SLA Overview
                                VStack(spacing: 12) {
                                    HStack {
                                        Text("TUÂN THỦ CAM KẾT SLA")
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundColor(slaColor(systemSlaCompliance))
                                        Spacer()
                                        Text(String(format: "%.1f%%", systemSlaCompliance))
                                            .font(.system(size: 20, weight: .black))
                                            .foregroundColor(slaColor(systemSlaCompliance))
                                    }
                                    
                                    GeometryReader { geo in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(Color.appCardBorder).frame(height: 8)
                                            Capsule().fill(slaColor(systemSlaCompliance))
                                                .frame(width: max(0, geo.size.width * CGFloat(systemSlaCompliance) / 100.0), height: 8)
                                        }
                                    }
                                    .frame(height: 8)

                                    // Huy hiệu Chính sách phạt chuẩn từ Cấu hình Hệ thống
                                    HStack(spacing: 6) {
                                        Text("⏱️")
                                            .font(.system(size: 11))
                                        Text(slaPenaltyPercent > 0 ? "Chính sách phạt trễ SLA: -\(slaPenaltyPercent)%" : "Chính sách phạt SLA: Tắt (0%)")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundColor(slaPenaltyPercent > 0 ? Color(hex: "#DC2626") : Color(hex: "#64748B"))
                                        
                                        Spacer()
                                        
                                        Text("⚙️ Theo Cấu hình Hệ thống")
                                            .font(.system(size: 9.5, weight: .semibold))
                                            .foregroundColor(Color(hex: "#166534"))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color(hex: "#DCFCE7"))
                                            .cornerRadius(4)
                                    }
                                    .padding(.top, 4)
                                }
                                .padding(16)
                                .background(slaColor(systemSlaCompliance).opacity(0.1))
                                .cornerRadius(12)
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(slaColor(systemSlaCompliance).opacity(0.3), lineWidth: 1))
                                
                                // Cơ cấu theo Phân loại sự cố (Phần cứng / Phần mềm / Mạng / Khác)
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack {
                                        Text("PHÂN LOẠI SỰ CỐ (\(systemTotalTickets) PHIẾU)")
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundColor(.appTextSecondary)
                                        Spacer()
                                        if selectedCategory != "ALL" {
                                            Button("Tất cả") {
                                                selectedCategory = "ALL"
                                                calculateStats()
                                            }
                                            .font(.system(size: 11.5, weight: .bold))
                                            .foregroundColor(.appPrimaryPink)
                                        }
                                    }
                                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                                        ForEach(categoryStats) { cat in
                                            let isSel = selectedCategory == cat.id
                                            Button(action: {
                                                selectedCategory = (isSel ? "ALL" : cat.id)
                                                calculateStats()
                                            }) {
                                                VStack(alignment: .leading, spacing: 4) {
                                                    HStack {
                                                        Text("\(cat.icon) \(cat.label)")
                                                            .font(.system(size: 11.5, weight: .bold))
                                                            .foregroundColor(Color.appTextPrimary)
                                                        Spacer()
                                                        Text(String(format: "%.0f%%", cat.percent))
                                                            .font(.system(size: 11, weight: .heavy))
                                                            .foregroundColor(.appPrimary)
                                                    }
                                                    HStack {
                                                        Text("\(cat.count) phiếu")
                                                            .font(.system(size: 13, weight: .black))
                                                            .foregroundColor(Color.appSecondaryDarkBlue)
                                                        Spacer()
                                                        Text(String(format: "SLA %.0f%%", cat.slaRate))
                                                            .font(.system(size: 10.5, weight: .semibold))
                                                            .foregroundColor(slaColor(cat.slaRate))
                                                    }
                                                }
                                                .padding(9)
                                                .background(isSel ? Color.appPrimary.opacity(0.1) : Color.appBackground)
                                                .cornerRadius(8)
                                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(isSel ? Color.appPrimary : Color.appCardBorder, lineWidth: isSel ? 1.5 : 1))
                                            }
                                        }
                                    }
                                }
                                .padding(14)
                                .background(Color.appSurface)
                                .cornerRadius(12)
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.appCardBorder, lineWidth: 1))

                                // Thống kê Phản hồi KH (Tự ĐG vs Auto 5★ 24h — Nội bộ)
                                if canViewAllReports {
                                    let ratedOnly = tickets.filter { $0.rating > 0 }
                                    let autoCnt = ratedOnly.filter { $0.isAutoRated }.count
                                    let manualCnt = max(0, ratedOnly.count - autoCnt)
                                    let manualPct = ratedOnly.isEmpty ? 0.0 : (Double(manualCnt) * 100.0 / Double(ratedOnly.count))
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("⭐ PHẢN HỒI KHÁCH HÀNG (NỘI BỘ)")
                                            .font(.system(size: 11.5, weight: .bold))
                                            .foregroundColor(Color(hex: "92400E"))
                                        HStack {
                                            Text("✅ Tự ĐG: \(String(format: "%.0f%%", manualPct)) (\(manualCnt))")
                                                .font(.system(size: 12, weight: .bold))
                                                .foregroundColor(Color(hex: "047857"))
                                            Spacer()
                                            Text("🤖 Auto 5★ (24h): \(autoCnt)")
                                                .font(.system(size: 12, weight: .bold))
                                                .foregroundColor(Color(hex: "0369A1"))
                                        }
                                    }
                                    .padding(12)
                                    .background(Color(hex: "FFFBEB"))
                                    .cornerRadius(12)
                                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(hex: "FDE68A"), lineWidth: 1))
                                }

                                // KTV Leaderboard (chỉ hiển thị toàn công ty khi có quyền Admin/HelpDesk; KTV/Chuyên viên chỉ xem kết quả cá nhân)
                                VStack(alignment: .leading, spacing: 12) {
                                    Text(canViewAllReports ? "BẢNG XẾP HẠNG KỸ THUẬT VIÊN" : "HIỆU SUẤT CÁ NHÂN")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundColor(.appTextSecondary)
                                    
                                    if stats.isEmpty {
                                        Text("Không có dữ liệu trong thời gian này.")
                                            .font(.system(size: 14))
                                            .foregroundColor(.gray)
                                            .padding(.vertical, 20)
                                    } else {
                                        ForEach(stats) { stat in
                                            ktvRow(stat)
                                            if stat.id != stats.last?.id {
                                                Divider()
                                            }
                                        }
                                    }
                                }
                                .padding(16)
                                .background(Color.appSurface)
                                .cornerRadius(12)
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.appCardBorder, lineWidth: 1))
                            }
                            .padding(14)
                        }
                    }
                    }
                }
            }
            .ignoresSafeArea(edges: .top)
            .onAppear {
                if !viewModel.user.isStaff {
                    Task {
                        await fetchTickets(silent: false)
                    }
                } else {
                    isLoading = false
                }
            }
        }
    }
    
    private func statCard(title: String, value: String, icon: String, color: Color) -> some View {
        VStack(alignment: .center, spacing: 8) {
            Text(title)
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(.gray)
                .multilineTextAlignment(.center)
            HStack(spacing: 4) {
                Text(value)
                    .font(.system(size: 18, weight: .black))
                    .foregroundColor(color)
                if icon == "star.fill" {
                    Image(systemName: icon)
                        .font(.system(size: 12))
                        .foregroundColor(color)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color.appSurface)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.appCardBorder, lineWidth: 1))
    }
    
    private func ktvRow(_ stat: KtvStat) -> some View {
        HStack(spacing: 12) {
            UserAvatarView(
                avatarUrl: nil,
                size: 40,
                borderColor: Color.appPrimary.opacity(0.25),
                borderWidth: 1
            )
            
            VStack(alignment: .leading, spacing: 4) {
                Text(stat.name)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(Color.appTextPrimary)
                
                HStack {
                    Text("Ticket: \(stat.closedTickets)/\(stat.totalTickets)")
                        .font(.system(size: 11))
                        .foregroundColor(.gray)
                    Text("•")
                        .foregroundColor(.gray)
                    Text(String(format: "SLA: %.1f%%", stat.slaRate))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(slaColor(stat.slaRate))
                }
            }
            Spacer()
            HStack(spacing: 2) {
                Image(systemName: "star.fill")
                    .font(.system(size: 11))
                    .foregroundColor(.orange)
                Text(String(format: "%.1f", stat.avgRating))
                    .font(.system(size: 14, weight: .bold))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.orange.opacity(0.15))
            .cornerRadius(8)
        }
    }
    
    private func slaColor(_ rate: Double) -> Color {
        if rate >= 90.0 { return .green }
        else if rate >= 70.0 { return .orange }
        else { return .red }
    }
    
    private func formatMonth(_ date: Date) -> String {
        let df = DateFormatter()
        df.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        df.dateFormat = "MM/yyyy"
        return "Tháng " + df.string(from: date)
    }

    private func fetchSlaConfig() async {
        let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(viewModel.companyId)/system_config/sla_config"
        guard let url = URL(string: urlStr) else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(viewModel.idToken)", forHTTPHeaderField: "Authorization")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200,
               let doc = try JSONSerialization.jsonObject(with: data) as? [String: Any],
               let fields = doc["fields"] as? [String: Any] {
                let enabled = DatabaseHelper.getBool(fields["enableHelpdeskSla"] as? [String: Any], defaultValue: true)
                let penalty = DatabaseHelper.getInt(fields["slaPenaltyPercentDefault"] as? [String: Any])
                await MainActor.run {
                    self.enableHelpdeskSla = enabled
                    self.slaPenaltyPercent = penalty
                }
            }
        } catch {}
    }

    private func fetchTickets(silent: Bool = false) async {
        if !silent {
            await MainActor.run { isLoading = true }
        }
        await fetchSlaConfig()
        let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(viewModel.companyId):runQuery"
        guard let url = URL(string: urlStr) else { return }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(viewModel.idToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let queryPayload: [String: Any] = [
            "structuredQuery": [
                "from": [["collectionId": "support_tickets"]],
                "orderBy": [
                    ["field": ["fieldPath": "createdAt"], "direction": "DESCENDING"]
                ],
                "limit": 300
            ]
        ]

        guard let bodyData = try? JSONSerialization.data(withJSONObject: queryPayload) else {
            await MainActor.run { isLoading = false }
            return
        }
        request.httpBody = bodyData
        
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 {
                if let results = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                    var loaded: [SupportTicket] = []
                    var ktvs: [String: String] = [:]
                    
                    for item in results {
                        guard let doc = item["document"] as? [String: Any],
                              let fields = doc["fields"] as? [String: Any] else { continue }
                        
                        let assignedEmail = DatabaseHelper.getString(fields["assignedToEmail"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        let assignedTo = DatabaseHelper.getString(fields["assignedTo"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)
                        let assignedName = DatabaseHelper.getString(fields["assignedToName"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)
                        var parsedCoTechs: [CoTechnician] = []
                        if let coArr = (fields["coTechnicians"] as? [String: Any])?["arrayValue"] as? [String: Any],
                           let coVals = coArr["values"] as? [[String: Any]] {
                            for v in coVals {
                                if let mf = (v["mapValue"] as? [String: Any])?["fields"] as? [String: Any] {
                                    let ce = DatabaseHelper.getString(mf["email"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                                    if !ce.isEmpty {
                                        parsedCoTechs.append(CoTechnician(
                                            email: ce,
                                            name: DatabaseHelper.getString(mf["name"] as? [String: Any]),
                                            phone: DatabaseHelper.getString(mf["phone"] as? [String: Any]),
                                            role: DatabaseHelper.getString(mf["role"] as? [String: Any]),
                                            assignedAt: DatabaseHelper.getInt64(mf["assignedAt"] as? [String: Any]),
                                            assignedBy: DatabaseHelper.getString(mf["assignedBy"] as? [String: Any])
                                        ))
                                    }
                                }
                            }
                        }
                        let rawKey = !assignedEmail.isEmpty ? assignedEmail : (assignedTo.contains("@") ? assignedTo.lowercased() : "")
                        let ktvKey = rawKey.isEmpty ? "__HELPDESK__" : rawKey
                        let ktvDisp = !assignedName.isEmpty ? assignedName : (rawKey.isEmpty ? "Tổng đài HelpDesk" : rawKey)
                        ktvs[ktvKey] = ktvDisp
                        
                        let docName = doc["name"] as? String ?? ""
                        let id = docName.components(separatedBy: "/").last ?? ""
                        
                        let t = SupportTicket(
                            id: id,
                            status: DatabaseHelper.getString(fields["status"] as? [String: Any]),
                            category: DatabaseHelper.getString(fields["category"] as? [String: Any]),
                            priority: DatabaseHelper.getString(fields["priority"] as? [String: Any]),
                            createdAt: DatabaseHelper.getInt64(fields["createdAt"] as? [String: Any]),
                            lastMessageAt: DatabaseHelper.getInt64(fields["lastMessageAt"] as? [String: Any]),
                            rating: DatabaseHelper.getInt(fields["rating"] as? [String: Any]),
                            feedbackAt: DatabaseHelper.getInt64(fields["feedbackAt"] as? [String: Any]),
                            assignedTo: assignedTo,
                            assignedToEmail: assignedEmail,
                            assignedToName: assignedName,
                            assignedAt: DatabaseHelper.getInt64(fields["assignedAt"] as? [String: Any]),
                            coTechnicians: parsedCoTechs,
                            isAcknowledged: DatabaseHelper.getBool(fields["isAcknowledged"] as? [String: Any]),
                            acknowledgedAt: DatabaseHelper.getInt64(fields["acknowledgedAt"] as? [String: Any]),
                            helpdeskAcknowledgedAt: DatabaseHelper.getInt64(fields["helpdeskAcknowledgedAt"] as? [String: Any]),
                            resolvedAt: DatabaseHelper.getInt64(fields["resolvedAt"] as? [String: Any]),
                            resolvedReason: DatabaseHelper.getString(fields["resolvedReason"] as? [String: Any]),
                            closedAt: DatabaseHelper.getInt64(fields["closedAt"] as? [String: Any]),
                            ratingRequested: DatabaseHelper.getBool(fields["ratingRequested"] as? [String: Any]),
                            ratingRequestedAt: DatabaseHelper.getInt64(fields["ratingRequestedAt"] as? [String: Any]),
                            ratingEmailSent: DatabaseHelper.getBool(fields["ratingEmailSent"] as? [String: Any]),
                            ratingEmailSentAt: DatabaseHelper.getInt64(fields["ratingEmailSentAt"] as? [String: Any]),
                            isAutoRated: DatabaseHelper.getBool(fields["isAutoRated"] as? [String: Any]),
                            reopenCount: DatabaseHelper.getInt(fields["reopenCount"] as? [String: Any]),
                            isQualityPassed: DatabaseHelper.getBool(fields["isQualityPassed"] as? [String: Any], defaultValue: true),
                            isInvalid: DatabaseHelper.getBool(fields["isInvalid"] as? [String: Any]),
                            invalidReason: DatabaseHelper.getString(fields["invalidReason"] as? [String: Any])
                        )
                        loaded.append(t)
                    }
                    
                    // Nếu có 2 KTV trùng họ tên (VD: Võ Hoàng Phúc), hiển thị thêm email trong ngoặc để phân biệt
                    var nameCounts: [String: Int] = [:]
                    for (_, nm) in ktvs { nameCounts[nm.lowercased(), default: 0] += 1 }
                    var opts: [(key: String, label: String)] = [("ALL", "Tất cả")]
                    let sortedEntries = ktvs.sorted { $0.value.localizedCaseInsensitiveCompare($1.value) == .orderedAscending }
                    for (k, nm) in sortedEntries {
                        let dup = (nameCounts[nm.lowercased()] ?? 0) > 1 && k != "__HELPDESK__"
                        let lbl = dup ? "\(nm) (\(k.components(separatedBy: "@").first ?? k))" : nm
                        opts.append((k, lbl))
                    }
                    await MainActor.run {
                        self.tickets = loaded
                        self.ktvOptions = opts
                        self.calculateStats()
                        self.isLoading = false
                    }
                }
            } else {
                await MainActor.run { isLoading = false }
            }
        } catch {
            await MainActor.run { isLoading = false }
        }
    }
    
    private func normalizeCategoryKey(_ raw: String) -> String {
        let c = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if c == "HARDWARE" || c == "PRINTER" || c.contains("PHẦN CỨNG") || c.contains("PHAN CUNG") || c.contains("MÁY IN") || c.contains("MAY IN") { return "HARDWARE" }
        if c == "SOFTWARE" || c == "ACCOUNT" || c.contains("PHẦN MỀM") || c.contains("PHAN MEM") || c.contains("ỨNG DỤNG") || c.contains("TÀI KHOẢN") { return "SOFTWARE" }
        if c == "NETWORK" || c.contains("MẠNG") || c.contains("MANG") { return "NETWORK" }
        return "OTHER"
    }

    private func calculateStats() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        let myEmail = viewModel.user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        // 1. Lọc theo tháng & loại bỏ phiếu hủy / từ chối / không hợp lệ
        let monthTickets = tickets.filter { t in
            let st = t.status.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if t.isInvalid || !t.invalidReason.isEmpty || st == "CANCELED" || st == "CANCELLED" || st == "REJECTED" || st == "TU_CHOI" {
                return false
            }
            if periodType != "ALL" {
                let periodTs = t.feedbackAt > 0 ? t.feedbackAt : (t.closedAt > 0 ? t.closedAt : (t.resolvedAt > 0 ? t.resolvedAt : t.createdAt))
                let date = Date(timeIntervalSince1970: TimeInterval(periodTs) / 1000.0)
                if periodType == "MONTH" {
                    guard calendar.isDate(date, equalTo: selectedMonth, toGranularity: .month) else { return false }
                } else if periodType == "QUARTER" {
                    let dc = calendar.dateComponents([.year, .month], from: date)
                    let q = ((dc.month ?? 1) - 1) / 3 + 1
                    guard dc.year == selectedYear && q == selectedQuarter else { return false }
                } else if periodType == "YEAR" {
                    let dc = calendar.dateComponents([.year], from: date)
                    guard dc.year == selectedYear else { return false }
                }
            }

            // RBAC: non-Admin/non-HelpDesk chỉ xem phiếu của chính mình
            if !canViewAllReports {
                let assignedEm = t.assignedToEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let assignedTo = t.assignedTo.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let isCoTech = t.coTechnicians.contains { $0.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == myEmail }
                return (!myEmail.isEmpty && (assignedEm == myEmail || assignedTo == myEmail || isCoTech))
            }
            return true
        }
        
        // 2. Lọc theo KTV (Admin / HelpDesk — lọc chuẩn theo email để tránh gộp người trùng họ tên)
        let ktvFiltered = monthTickets.filter { t in
            if !canViewAllReports || selectedKtv == "ALL" { return true }
            let em = t.assignedToEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let to = t.assignedTo.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let key = !em.isEmpty ? em : (to.contains("@") ? to : "__HELPDESK__")
            if key == selectedKtv { return true }
            return t.coTechnicians.contains { $0.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == selectedKtv }
        }

        // Tính cơ cấu 4 loại sự cố trên tập ktvFiltered (để người dùng bấm lọc qua lại được)
        let catDefs: [(String, String, String)] = [
            ("HARDWARE", "Phần cứng", "🖥️"),
            ("SOFTWARE", "Phần mềm", "💾"),
            ("NETWORK", "Mạng", "🌐"),
            ("OTHER", "Khác", "➕")
        ]
        let baseTotal = ktvFiltered.count
        categoryStats = catDefs.map { (key, label, icon) in
            let list = ktvFiltered.filter { normalizeCategoryKey($0.category) == key }
            let cnt = list.count
            let pct = baseTotal > 0 ? (Double(cnt) * 100.0 / Double(baseTotal)) : 0.0
            let slaPool = list.filter { $0.status.uppercased() == "CLOSED" || $0.effectiveRating > 0 }
            let slaTarget = slaPool.isEmpty ? list : slaPool
            let slaOn = slaTarget.filter { !$0.isSlaBreached() }.count
            let slaR = slaTarget.isEmpty ? 100.0 : (Double(slaOn) * 100.0 / Double(slaTarget.count))
            let rated = list.filter { $0.effectiveRating > 0 }
            let avgR = rated.isEmpty ? 0.0 : Double(rated.reduce(0) { $0 + $1.effectiveRating }) / Double(rated.count)
            return CategoryStat(id: key, label: label, icon: icon, count: cnt, percent: pct, slaRate: slaR, avgRating: avgR)
        }

        // 3. Lọc theo Loại sự cố đang chọn
        let filtered = ktvFiltered.filter { t in
            selectedCategory == "ALL" || normalizeCategoryKey(t.category) == selectedCategory
        }
        
        systemTotalTickets = filtered.count
        
        var ratedCount = 0
        var totalRating = 0.0
        var satisfiedCount = 0
        
        var slaOnTime = 0
        var slaTotal = 0
        
        var ktvMap: [String: (displayName: String, tickets: [SupportTicket])] = [:]
        
        for t in filtered {
            let rating = t.effectiveRating
            if rating > 0 {
                ratedCount += 1
                var adjRating = Double(rating)
                if slaPenaltyPercent > 0 && t.isSlaBreached() {
                    adjRating = max(0.0, adjRating * (1.0 - Double(slaPenaltyPercent) / 100.0))
                }
                totalRating += adjRating
                if rating >= 3 { satisfiedCount += 1 }
            }
            
            let isClosedOrRated = t.status.uppercased() == "CLOSED" || t.effectiveRating > 0
            if isClosedOrRated {
                slaTotal += 1
                if !t.isSlaBreached() {
                    slaOnTime += 1
                }
            }
            
            let em = t.assignedToEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let to = t.assignedTo.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let key = !em.isEmpty ? em : (to.contains("@") ? to : "__HELPDESK__")
            let rawName = !t.assignedToName.isEmpty ? t.assignedToName : (!em.isEmpty ? em : (!t.assignedTo.isEmpty ? t.assignedTo : "Tổng đài HelpDesk"))
            var entry = ktvMap[key] ?? (displayName: rawName, tickets: [])
            entry.tickets.append(t)
            ktvMap[key] = entry
        }
        
        systemTotalRatings = ratedCount
        systemAvgRating = ratedCount > 0 ? totalRating / Double(ratedCount) : 0.0
        systemSatisfactionRate = ratedCount > 0 ? (Double(satisfiedCount) / Double(ratedCount)) * 100.0 : 0.0
        systemSlaCompliance = slaTotal > 0 ? (Double(slaOnTime) / Double(slaTotal)) * 100.0 : 100.0
        
        var nameDupCheck: [String: Int] = [:]
        for (_, v) in ktvMap { nameDupCheck[v.displayName.lowercased(), default: 0] += 1 }
        var newStats: [KtvStat] = []
        for (key, entry) in ktvMap {
            let isHelpdesk = key == "__HELPDESK__"
            if isHelpdesk && !enableHelpdeskSla {
                continue
            }
            let kList = entry.tickets
            let isDup = (nameDupCheck[entry.displayName.lowercased()] ?? 0) > 1 && !isHelpdesk
            let displayName = isHelpdesk ? "Tổng đài HelpDesk" : (isDup ? "\(entry.displayName) (\(key.components(separatedBy: "@").first ?? key))" : entry.displayName)
            var kTotalRating = 0.0
            var kRatedCount = 0
            var kSlaOnTime = 0
            var kSlaTotal = 0
            var closed = 0
            
            for t in kList {
                if t.closedAt > 0 || t.status.uppercased() == "CLOSED" { closed += 1 }
                let rating = t.effectiveRating
                if rating > 0 {
                    var adj = Double(rating)
                    if slaPenaltyPercent > 0 && (isHelpdesk ? t.isResponseSlaBreached() : t.isSlaBreached()) {
                        adj = max(0.0, adj * (1.0 - Double(slaPenaltyPercent) / 100.0))
                    }
                    kTotalRating += adj
                    kRatedCount += 1
                }
                let isClosedOrRated = t.status.uppercased() == "CLOSED" || t.effectiveRating > 0
                if isClosedOrRated {
                    kSlaTotal += 1
                    if isHelpdesk {
                        if !t.isResponseSlaBreached() {
                            kSlaOnTime += 1
                        }
                    } else {
                        if !t.isSlaBreached() {
                            kSlaOnTime += 1
                        }
                    }
                }
            }
            
            let avgR = kRatedCount > 0 ? kTotalRating / Double(kRatedCount) : 0.0
            let slaR = kSlaTotal > 0 ? (Double(kSlaOnTime) / Double(kSlaTotal)) * 100.0 : 100.0
            
            newStats.append(KtvStat(
                id: key, name: displayName, totalTickets: kList.count, closedTickets: closed, avgRating: avgR, slaRate: slaR
            ))
        }
        
        stats = newStats.sorted { $0.avgRating > $1.avgRating }

        // Đồng bộ số liệu tổng hợp chuẩn 100% từ Server API /api/companies/:comp/reports/ratings-sla
        Task {
            await overlayServerRatingsSlaReport()
        }
    }

    private func overlayServerRatingsSlaReport() async {
        let comp = viewModel.companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !comp.isEmpty else { return }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        let comps = cal.dateComponents([.year, .month], from: selectedMonth)
        let ym = String(format: "%04d-%02d", comps.year ?? 2026, comps.month ?? 1)
        let pVal: String = {
            switch periodType {
            case "MONTH": return ym
            case "QUARTER": return "\(selectedYear)-Q\(selectedQuarter)"
            case "YEAR": return "\(selectedYear)"
            default: return ""
            }
        }()
        var qs = "periodType=\(periodType)&penaltyPercent=\(slaPenaltyPercent)"
        if !pVal.isEmpty { qs += "&periodValue=\(pVal)" }
        if selectedCategory != "ALL", let enc = selectedCategory.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            qs += "&category=\(enc)"
        }
        if !canViewAllReports {
            let em = viewModel.user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !em.isEmpty, let enc = em.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
                qs += "&tech=\(enc)"
            }
        } else if selectedKtv != "ALL" && selectedKtv != "__HELPDESK__" {
            if let enc = selectedKtv.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
                qs += "&tech=\(enc)"
            }
        }
        guard let url = URL(string: "\(ServerConfig.serverBaseUrl)/api/companies/\(comp)/reports/ratings-sla?\(qs)") else { return }
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        if !viewModel.idToken.isEmpty {
            req.setValue("Bearer \(viewModel.idToken)", forHTTPHeaderField: "Authorization")
        }
        guard let (data, resp) = await DatabaseHelper.executeSafeRequest(req),
              resp.statusCode == 200,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (root["success"] as? Bool) == true else { return }
        await MainActor.run {
            self.systemTotalTickets = (root["totalTicketsInPeriod"] as? NSNumber)?.intValue ?? self.systemTotalTickets
            self.systemTotalRatings = (root["totalRatings"] as? NSNumber)?.intValue ?? self.systemTotalRatings
            self.systemAvgRating = (root["adjustedAverageRating"] as? NSNumber)?.doubleValue ?? self.systemAvgRating
            self.systemSatisfactionRate = (root["satisfactionRate"] as? NSNumber)?.doubleValue ?? self.systemSatisfactionRate
            if let sla = root["slaMetrics"] as? [String: Any],
               let compRate = (sla["complianceRate"] as? NSNumber)?.doubleValue {
                self.systemSlaCompliance = compRate
            }
            if let cb = root["categoryBreakdown"] as? [String: Any] {
                let defs: [(String, String, String, String)] = [
                    ("HARDWARE", "hardware", "Phần cứng", "🖥️"),
                    ("SOFTWARE", "software", "Phần mềm", "💾"),
                    ("NETWORK", "network", "Mạng", "🌐"),
                    ("OTHER", "other", "Khác", "➕")
                ]
                self.categoryStats = defs.map { (id, jsonKey, label, icon) in
                    let obj = cb[jsonKey] as? [String: Any]
                    let cnt = (obj?["total"] as? NSNumber)?.intValue ?? 0
                    let pct = (obj?["pct"] as? NSNumber)?.doubleValue ?? 0.0
                    let slaR = (obj?["slaRate"] as? NSNumber)?.doubleValue ?? 100.0
                    let oldAvg = self.categoryStats.first(where: { $0.id == id })?.avgRating ?? 0.0
                    return CategoryStat(id: id, label: label, icon: icon, count: cnt, percent: pct, slaRate: slaR, avgRating: oldAvg)
                }
            }
            if selectedKtv == "ALL",
               let rankings = root["techRankings"] as? [[String: Any]], !rankings.isEmpty {
                var srvNameCounts: [String: Int] = [:]
                for row in rankings {
                    let nm = ((row["name"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    if !nm.isEmpty { srvNameCounts[nm, default: 0] += 1 }
                }
                self.stats = rankings.compactMap { row in
                    let rawEmail = ((row["email"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    let rawName = ((row["name"] as? String) ?? rawEmail).trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !rawName.isEmpty else { return nil }
                    let isHd = rawName.lowercased() == "helpdesk" || rawEmail == "helpdesk"
                    let isDup = !isHd && !rawEmail.isEmpty && (srvNameCounts[rawName.lowercased()] ?? 0) > 1
                    let displayName = isHd ? "Tổng đài HelpDesk" : (isDup ? "\(rawName) (\(rawEmail.components(separatedBy: "@").first ?? rawEmail))" : rawName)
                    let statId = rawEmail.isEmpty ? displayName : rawEmail
                    let totalT = (row["totalTickets"] as? NSNumber)?.intValue ?? 0
                    let closedT = (row["resolvedTickets"] as? NSNumber)?.intValue ?? 0
                    let avgR = (row["adjustedAverageRating"] as? NSNumber)?.doubleValue
                        ?? (row["averageRating"] as? NSNumber)?.doubleValue ?? 0.0
                    let slaR = (row["slaComplianceRate"] as? NSNumber)?.doubleValue ?? 100.0
                    return KtvStat(id: statId, name: displayName, totalTickets: totalT, closedTickets: closedT, avgRating: avgR, slaRate: slaR)
                }
            }
        }
    }

    private func exportMonthlyCsv() {
        let monthTitle = formatMonth(selectedMonth)
        var lines: [String] = []
        lines.append("BAO CAO TONG HOP TICKET THEO PHAN LOAI SU CO - \(monthTitle)")
        lines.append("Tong so Ticket,\(systemTotalTickets),Luot danh gia,\(systemTotalRatings),Tuan thu SLA (%),\(String(format: "%.1f", systemSlaCompliance))%")
        lines.append("")
        lines.append("I. CO CAU THEO PHAN LOAI SU CO")
        lines.append("STT,Phan loai su co,So Ticket,Ty trong (%),Tuan thu SLA (%),Diem sao TB")
        for (idx, cat) in categoryStats.enumerated() {
            let avgStr = cat.avgRating > 0 ? String(format: "%.2f", cat.avgRating) : "-"
            lines.append("\(idx + 1),\"\(cat.label)\",\(cat.count),\(String(format: "%.1f", cat.percent))%,\(String(format: "%.1f", cat.slaRate))%,\(avgStr)")
        }
        lines.append("-,TONG CONG,\(systemTotalTickets),100.0%,\(String(format: "%.1f", systemSlaCompliance))%,\(String(format: "%.2f", systemAvgRating))")
        lines.append("")
        lines.append("II. BANG XEP HANG KY THUAT VIEN")
        lines.append("STT,Ky thuat vien,So Ticket,Da dong,Tuan thu SLA (%),Diem sao TB")
        for (idx, s) in stats.enumerated() {
            lines.append("\(idx + 1),\"\(s.name)\",\(s.totalTickets),\(s.closedTickets),\(String(format: "%.1f", s.slaRate))%,\(String(format: "%.2f", s.avgRating))")
        }

        let csvText = "\u{FEFF}" + lines.joined(separator: "\n")
        let safeMonth = monthTitle.replacingOccurrences(of: " ", with: "_").replacingOccurrences(of: "/", with: "-")
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("BaoCao_Ticket_\(safeMonth).csv")
        do {
            try csvText.write(to: fileURL, atomically: true, encoding: .utf8)
            DispatchQueue.main.async {
                guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
                      let rootVC = scene.windows.first?.rootViewController else { return }
                let vc = UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)
                if let popover = vc.popoverPresentationController {
                    popover.sourceView = rootVC.view
                    popover.sourceRect = CGRect(x: rootVC.view.bounds.midX, y: rootVC.view.bounds.midY, width: 0, height: 0)
                }
                rootVC.present(vc, animated: true)
            }
        } catch {
            print("Export monthly CSV error: \(error)")
        }
    }
}
