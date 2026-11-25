import SwiftUI

public struct LiquidationItemModel: Identifiable {
    public var id: String { deviceId }
    public let deviceId: String
    public let ten: String
    public let serialNumber: String
    public let loai: String
    public let nguonGoc: String
    public let tenDonVi: String
    public let phongBan: String
    public let previousStatus: String
    public let conditionNote: String
}

public struct LiquidationRequestModel: Identifiable {
    public let id: String
    public let code: String
    public let status: String
    public let donVi: String
    public let phongBan: String
    public let title: String
    public let reason: String
    public let isoFormCode: String
    public let items: [LiquidationItemModel]
    public let creatorEmail: String
    public let creatorName: String
    public let createdAt: Int64
    public let reviewedByName: String
    public let reviewedAt: Int64
    public let reviewComment: String
}

public struct LiquidationRequestView: View {
    @ObservedObject var deviceViewModel: DeviceViewModel
    var onBack: () -> Void

    @State private var requests: [LiquidationRequestModel] = []
    @State private var isLoading: Bool = true
    @State private var statusFilter: String = "PENDING"
    @State private var showCreateSheet: Bool = false
    @State private var reviewTarget: LiquidationRequestModel? = nil
    @State private var reviewDecision: String = "APPROVED"
    @State private var reviewComment: String = ""
    @State private var isSubmittingReview: Bool = false
    @State private var toastMsg: String? = nil

    // Create Form State
    @State private var formTitle: String = ""
    @State private var formReason: String = ""
    @State private var formIsoCode: String = "BM-ISO-TL"
    @State private var selectedDevIds: Set<String> = []
    @State private var isSubmittingCreate: Bool = false

    private var user: User { deviceViewModel.user }
    private var compId: String {
        let c = deviceViewModel.companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return c.isEmpty ? "SGCOOP" : c
    }
    private var canApproveAll: Bool {
        user.isAdmin || user.isSuperAdmin || user.isWarehouse || user.hasPermission("APPROVE_LIQUIDATION")
    }
    private var canApproveDept: Bool {
        user.isManager || user.isDeptStaff
    }
    private var canCreate: Bool {
        user.isStaff || user.isManager || user.isDeptStaff || user.isAdmin || user.isSuperAdmin || user.isWarehouse
    }

    private var visibleRequests: [LiquidationRequestModel] {
        let myEmail = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let myDept = user.departmentId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let myDonVi = user.donVi.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return requests.filter { req in
            if user.isAdmin || user.isSuperAdmin || user.isHelpDesk || canApproveAll { return true }
            if user.isManager || user.isDeptStaff {
                return myDept.isEmpty ||
                    req.phongBan.lowercased().contains(myDept) ||
                    req.items.contains(where: { $0.phongBan.lowercased().contains(myDept) }) ||
                    req.creatorEmail.lowercased() == myEmail
            }
            return req.creatorEmail.lowercased() == myEmail ||
                (!myDonVi.isEmpty && req.donVi.lowercased() == myDonVi)
        }
    }

    private var filteredRequests: [LiquidationRequestModel] {
        visibleRequests.filter { statusFilter == "ALL" || $0.status == statusFilter }
    }

    private func canApprove(_ req: LiquidationRequestModel) -> Bool {
        guard req.status == "PENDING" else { return false }
        if canApproveAll { return true }
        let myDept = user.departmentId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if canApproveDept && !myDept.isEmpty {
            return req.phongBan.lowercased().contains(myDept) ||
                req.items.contains(where: { $0.phongBan.lowercased().contains(myDept) })
        }
        return false
    }

    public var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottom) {
                Color.appBackground.ignoresSafeArea()

                VStack(spacing: 0) {
                    // TopBar
                    VStack(spacing: 0) {
                        Color.clear.frame(height: SafeAreaHelper.top(geometry))
                        HStack(spacing: 10) {
                            Button(action: onBack) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(width: 40, height: 40)
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Đề nghị thanh lý (ISO)")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundColor(.white)
                                Text("Lập & phê duyệt thanh lý tài sản")
                                    .font(.system(size: 11))
                                    .foregroundColor(.white.opacity(0.8))
                            }
                            Spacer()
                            Button(action: { Task { await fetchRequests() } }) {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(width: 36, height: 36)
                            }
                            if canCreate {
                                Button(action: {
                                    formTitle = ""
                                    formReason = ""
                                    formIsoCode = "BM-ISO-TL"
                                    selectedDevIds = []
                                    showCreateSheet = true
                                }) {
                                    Image(systemName: "plus")
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundColor(.white)
                                        .frame(width: 36, height: 36)
                                }
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                    }
                    .background(Color.appTopBarColor)

                    // Filter Tabs
                    HStack(spacing: 6) {
                        filterPill(key: "PENDING", label: "Chờ duyệt (\(visibleRequests.filter { $0.status == "PENDING" }.count))")
                        filterPill(key: "APPROVED", label: "Đã duyệt (\(visibleRequests.filter { $0.status == "APPROVED" }.count))")
                        filterPill(key: "REJECTED", label: "Từ chối (\(visibleRequests.filter { $0.status == "REJECTED" }.count))")
                        filterPill(key: "ALL", label: "Tất cả (\(visibleRequests.count))")
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)

                    if isLoading {
                        Spacer()
                        ProgressView("Đang tải phiếu thanh lý...")
                        Spacer()
                    } else if filteredRequests.isEmpty {
                        Spacer()
                        VStack(spacing: 12) {
                            Image(systemName: "doc.text.magnifyingglass")
                                .font(.system(size: 46))
                                .foregroundColor(.gray.opacity(0.4))
                            Text("Chưa có phiếu đề nghị thanh lý nào")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(Color.appTextSecondary)
                            if canCreate {
                                Button(action: {
                                    selectedDevIds = []
                                    showCreateSheet = true
                                }) {
                                    Text("+ Lập đề nghị thanh lý (ISO)")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 10)
                                        .background(Color.appPrimaryPink)
                                        .cornerRadius(10)
                                }
                            }
                        }
                        .padding(24)
                        Spacer()
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 10) {
                                ForEach(filteredRequests) { req in
                                    requestCard(req)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.bottom, 24)
                        }
                    }
                }

                if let msg = toastMsg {
                    Text(msg)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Color.black.opacity(0.85))
                        .cornerRadius(18)
                        .padding(.bottom, 22)
                }
            }
        }
        .ignoresSafeArea(edges: .top)
        .onAppear {
            deviceViewModel.fetchDevices(isRefresh: false)
            Task { await fetchRequests() }
        }
        .sheet(isPresented: $showCreateSheet) {
            createRequestSheet
        }
        .sheet(item: $reviewTarget) { target in
            reviewSheet(target)
        }
    }

    private func filterPill(key: String, label: String) -> some View {
        let active = statusFilter == key
        return Button(action: { statusFilter = key }) {
            Text(label)
                .font(.system(size: 10.5, weight: .bold))
                .foregroundColor(active ? .white : Color.appSecondaryDarkBlue)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .padding(.horizontal, 4)
                .background(active ? Color.appSecondaryDarkBlue : Color.appSurface)
                .cornerRadius(9)
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(active ? Color.clear : Color.appCardBorder, lineWidth: 1))
        }
    }

    private func requestCard(_ req: LiquidationRequestModel) -> some View {
        let badge: (String, Color, Color) = {
            switch req.status {
            case "APPROVED": return ("✅ Đã duyệt", Color(hex: "#DCFCE7"), Color(hex: "#15803D"))
            case "REJECTED": return ("↩️ Từ chối", Color(hex: "#FEE2E2"), Color(hex: "#B91C1C"))
            default: return ("⏳ Chờ duyệt", Color(hex: "#FEF3C7"), Color(hex: "#B45309"))
            }
        }()

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("#\(req.code)")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.appSecondaryDarkBlue)
                    .cornerRadius(6)

                Text(req.isoFormCode)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(Color.appTextSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.gray.opacity(0.12))
                    .cornerRadius(5)

                Spacer()

                Text(badge.0)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(badge.2)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(badge.1)
                    .cornerRadius(12)
            }

            Text(req.title)
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(Color.appSecondaryDarkBlue)

            Text("📍 \(req.donVi) → Phòng duyệt: \(req.phongBan)")
                .font(.system(size: 12))
                .foregroundColor(Color.appTextSecondary)

            Text("👤 \(req.creatorName)")
                .font(.system(size: 11))
                .foregroundColor(Color.appTextSecondary)

            Text("Lý do: \(req.reason)")
                .font(.system(size: 12))
                .foregroundColor(Color.appTextPrimary)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.gray.opacity(0.06))
                .cornerRadius(8)

            VStack(alignment: .leading, spacing: 3) {
                Text("Danh sách thiết bị (\(req.items.count)):")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundColor(Color.appSecondaryDarkBlue)
                ForEach(Array(req.items.enumerated()), id: \.offset) { idx, it in
                    let og = it.nguonGoc == DeviceOriginConstants.originUnit ? "🏬 Tự mua" : "🏛️ PB cấp"
                    Text("\(idx + 1). [\(it.deviceId)] \(it.ten) (\(og))")
                        .font(.system(size: 11.5))
                        .foregroundColor(Color.appTextPrimary)
                }
            }

            if !req.reviewedByName.isEmpty {
                Text("\(req.status == "APPROVED" ? "✅ Duyệt bởi" : "↩️ Từ chối bởi"): \(req.reviewedByName)\(req.reviewComment.isEmpty ? "" : " — \(req.reviewComment)")")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(req.status == "APPROVED" ? Color(hex: "#15803D") : Color(hex: "#B91C1C"))
            }

            if canApprove(req) {
                HStack(spacing: 8) {
                    Button(action: {
                        reviewDecision = "APPROVED"
                        reviewComment = ""
                        reviewTarget = req
                    }) {
                        Text("✅ Phê duyệt")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(Color(hex: "#16A34A"))
                            .cornerRadius(9)
                    }

                    Button(action: {
                        reviewDecision = "REJECTED"
                        reviewComment = ""
                        reviewTarget = req
                    }) {
                        Text("↩️ Từ chối")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(Color(hex: "#DC2626"))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(Color(hex: "#FEE2E2"))
                            .cornerRadius(9)
                    }
                }
            }
        }
        .padding(14)
        .background(Color.appSurface)
        .cornerRadius(14)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.appCardBorder, lineWidth: 1))
    }

    private var createRequestSheet: some View {
        let pendingIds = Set(requests.filter { $0.status == "PENDING" }.flatMap { $0.items.map { $0.deviceId } })
        let eligible = deviceViewModel.filteredDevices.filter { dev in
            dev.trangThai != DeviceStatusConstants.statusLiquidated &&
            dev.trangThai != DeviceStatusConstants.statusOnLoan &&
            dev.donViMuon.isNilOrEmpty &&
            !pendingIds.contains(dev.id)
        }

        return NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("Tiêu đề phiếu đề nghị...", text: $formTitle)
                        .padding(10)
                        .background(Color.appSurface)
                        .cornerRadius(8)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.appCardBorder))

                    TextField("Mã biểu mẫu ISO (VD: BM-ISO-TL)", text: $formIsoCode)
                        .padding(10)
                        .background(Color.appSurface)
                        .cornerRadius(8)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.appCardBorder))

                    TextField("Lý do thanh lý * (hư hỏng / hết khấu hao...)", text: $formReason)
                        .padding(10)
                        .background(Color.appSurface)
                        .cornerRadius(8)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.appCardBorder))

                    Text("Chọn thiết bị (\(selectedDevIds.count) đã chọn):")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Color.appSecondaryDarkBlue)

                    if eligible.isEmpty {
                        Text("Không có thiết bị khả dụng nào.")
                            .font(.system(size: 12))
                            .foregroundColor(.gray)
                    } else {
                        ForEach(eligible) { dev in
                            let isSel = selectedDevIds.contains(dev.id)
                            Button(action: {
                                if isSel { selectedDevIds.remove(dev.id) } else { selectedDevIds.insert(dev.id) }
                            }) {
                                HStack(spacing: 10) {
                                    Image(systemName: isSel ? "checkmark.square.fill" : "square")
                                        .foregroundColor(isSel ? Color.appPrimaryPink : .gray)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("[\(dev.id)] \(dev.ten)")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundColor(Color.appTextPrimary)
                                        Text("\(dev.tenDonVi) • \(dev.phongBan ?? "")")
                                            .font(.system(size: 11))
                                            .foregroundColor(Color.appTextSecondary)
                                    }
                                    Spacer()
                                }
                                .padding(8)
                                .background(isSel ? Color.appPrimaryPink.opacity(0.08) : Color.appSurface)
                                .cornerRadius(8)
                            }
                        }
                    }

                    Button(action: {
                        Task { await submitCreate(eligible: eligible) }
                    }) {
                        Text(isSubmittingCreate ? "Đang gửi duyệt..." : "Gửi Phòng ban duyệt (\(selectedDevIds.count) TB)")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background((selectedDevIds.isEmpty || formReason.trimmingCharacters(in: .whitespaces).isEmpty || isSubmittingCreate) ? Color.gray : Color.appPrimaryPink)
                            .cornerRadius(10)
                    }
                    .disabled(selectedDevIds.isEmpty || formReason.trimmingCharacters(in: .whitespaces).isEmpty || isSubmittingCreate)
                }
                .padding(16)
            }
            .navigationTitle("Lập đề nghị thanh lý (ISO)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { showCreateSheet = false }
                }
            }
        }
    }

    private func reviewSheet(_ target: LiquidationRequestModel) -> some View {
        let isApprove = reviewDecision == "APPROVED"
        return NavigationView {
            VStack(alignment: .leading, spacing: 14) {
                Text(isApprove
                     ? "Xác nhận phê duyệt thanh lý \(target.items.count) thiết bị? Hệ thống sẽ tự động chuyển trạng thái các thiết bị sang Đã thanh lý và báo về cho \(target.creatorName)."
                     : "Nhập lý do từ chối / yêu cầu bổ sung gửi về cho \(target.creatorName).")
                    .font(.system(size: 13))
                    .foregroundColor(Color.appTextSecondary)

                TextField(isApprove ? "Ghi chú duyệt (tuỳ chọn)..." : "Lý do từ chối *", text: $reviewComment)
                    .padding(12)
                    .background(Color.appSurface)
                    .cornerRadius(10)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.appCardBorder))

                Spacer()

                Button(action: {
                    Task { await submitReview(target) }
                }) {
                    Text(isSubmittingReview ? "Đang xử lý..." : (isApprove ? "Xác nhận Phê duyệt" : "Xác nhận Từ chối"))
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(isApprove ? Color(hex: "#16A34A") : Color(hex: "#DC2626"))
                        .cornerRadius(12)
                }
                .disabled(isSubmittingReview || (!isApprove && reviewComment.trimmingCharacters(in: .whitespaces).isEmpty))
            }
            .padding(16)
            .navigationTitle(isApprove ? "Duyệt #\(target.code)" : "Từ chối #\(target.code)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { reviewTarget = nil }
                }
            }
        }
    }

    private func showToast(_ msg: String) {
        toastMsg = msg
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            if toastMsg == msg { toastMsg = nil }
        }
    }

    private func fetchRequests() async {
        isLoading = true
        let urlStr = ServerConfig.resolveFirestoreUrl(for: "companies/\(compId)/liquidation_requests")
        guard let url = URL(string: urlStr),
              let (data, status) = await DatabaseHelper.safeGet(url: url, idToken: deviceViewModel.idToken),
              status == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let docs = json["documents"] as? [[String: Any]] else {
            isLoading = false
            return
        }

        var parsed: [LiquidationRequestModel] = []
        for doc in docs {
            let namePath = doc["name"] as? String ?? ""
            let docId = namePath.components(separatedBy: "/").last ?? UUID().uuidString
            let f = doc["fields"] as? [String: Any]
            let rawItems = DatabaseHelper.getArray(f, "items")
            let items: [LiquidationItemModel] = rawItems.map { itemWrap in
                let m = DatabaseHelper.getMap(itemWrap)
                return LiquidationItemModel(
                    deviceId: DatabaseHelper.getString(m, "deviceId"),
                    ten: DatabaseHelper.getString(m, "ten"),
                    serialNumber: DatabaseHelper.getString(m, "serialNumber"),
                    loai: DatabaseHelper.getString(m, "loai"),
                    nguonGoc: DatabaseHelper.getString(m, "nguonGoc").isEmpty ? DeviceOriginConstants.originDept : DatabaseHelper.getString(m, "nguonGoc"),
                    tenDonVi: DatabaseHelper.getString(m, "tenDonVi"),
                    phongBan: DatabaseHelper.getString(m, "phongBan"),
                    previousStatus: DatabaseHelper.getString(m, "previousStatus"),
                    conditionNote: DatabaseHelper.getString(m, "conditionNote")
                )
            }
            let code = DatabaseHelper.getString(f, "code")
            parsed.append(LiquidationRequestModel(
                id: docId,
                code: code.isEmpty ? docId : code,
                status: DatabaseHelper.getString(f, "status").uppercased().isEmpty ? "PENDING" : DatabaseHelper.getString(f, "status").uppercased(),
                donVi: DatabaseHelper.getString(f, "donVi"),
                phongBan: DatabaseHelper.getString(f, "phongBan"),
                title: DatabaseHelper.getString(f, "title").isEmpty ? "Đề nghị thanh lý thiết bị" : DatabaseHelper.getString(f, "title"),
                reason: DatabaseHelper.getString(f, "reason"),
                isoFormCode: DatabaseHelper.getString(f, "isoFormCode").isEmpty ? "BM-ISO-TL" : DatabaseHelper.getString(f, "isoFormCode"),
                items: items,
                creatorEmail: DatabaseHelper.getString(f, "creatorEmail"),
                creatorName: DatabaseHelper.getString(f, "creatorName"),
                createdAt: DatabaseHelper.getInt64(f, "createdAt"),
                reviewedByName: DatabaseHelper.getString(f, "reviewedByName"),
                reviewedAt: DatabaseHelper.getInt64(f, "reviewedAt"),
                reviewComment: DatabaseHelper.getString(f, "reviewComment")
            ))
        }
        requests = parsed.sorted { $0.createdAt > $1.createdAt }
        isLoading = false
    }

    private func submitCreate(eligible: [ThietBi]) async {
        isSubmittingCreate = true
        let chosen = eligible.filter { selectedDevIds.contains($0.id) }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd"
        let code = "TL-\(df.string(from: Date()))-\(Int.random(in: 100...999))"
        let targetDonVi = user.donVi.isEmpty ? (chosen.first?.tenDonVi ?? "Đơn vị") : user.donVi
        let depts = Array(Set(chosen.compactMap { $0.phongBan?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })).joined(separator: ", ")
        let targetPb = depts.isEmpty ? (user.departmentId.isEmpty ? "Phòng quản lý thiết bị" : user.departmentId) : depts
        let cleanTitle = formTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Đề nghị thanh lý \(chosen.count) thiết bị — \(targetDonVi)"
            : formTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanReason = formReason.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanIso = formIsoCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "BM-ISO-TL" : formIsoCode.trimmingCharacters(in: .whitespacesAndNewlines)

        let itemsArr: [[String: Any]] = chosen.map { d in
            [
                "mapValue": [
                    "fields": [
                        "deviceId": ["stringValue": d.id],
                        "ten": ["stringValue": d.ten],
                        "serialNumber": ["stringValue": d.serialNumber ?? ""],
                        "loai": ["stringValue": d.loai ?? ""],
                        "nguonGoc": ["stringValue": d.nguonGoc ?? DeviceOriginConstants.originDept],
                        "tenDonVi": ["stringValue": d.tenDonVi],
                        "phongBan": ["stringValue": d.phongBan ?? ""],
                        "previousStatus": ["stringValue": d.trangThai],
                        "conditionNote": ["stringValue": cleanReason]
                    ]
                ]
            ]
        }

        let payload: [String: Any] = [
            "fields": [
                "id": ["stringValue": code],
                "code": ["stringValue": code],
                "companyId": ["stringValue": compId],
                "status": ["stringValue": "PENDING"],
                "donVi": ["stringValue": targetDonVi],
                "phongBan": ["stringValue": targetPb],
                "title": ["stringValue": cleanTitle],
                "reason": ["stringValue": cleanReason],
                "isoFormCode": ["stringValue": cleanIso],
                "items": ["arrayValue": ["values": itemsArr]],
                "creatorEmail": ["stringValue": user.email],
                "creatorName": ["stringValue": user.fullName.isEmpty ? user.email : user.fullName],
                "createdAt": ["integerValue": String(nowMs)],
                "updatedAt": ["integerValue": String(nowMs)]
            ]
        ]

        let urlStr = ServerConfig.resolveFirestoreUrl(for: "companies/\(compId)/liquidation_requests/\(code)")
        if let url = URL(string: urlStr),
           let body = try? JSONSerialization.data(withJSONObject: payload),
           let (_, status) = await DatabaseHelper.safePatch(url: url, body: body, idToken: deviceViewModel.idToken),
           (200...299).contains(status) {
            showCreateSheet = false
            showToast("✅ Đã gửi đề nghị thanh lý #\(code)")
            await fetchRequests()
        } else {
            showToast("❌ Lỗi gửi đề nghị thanh lý")
        }
        isSubmittingCreate = false
    }

    private func submitReview(_ target: LiquidationRequestModel) async {
        isSubmittingReview = true
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let payload: [String: Any] = [
            "fields": [
                "status": ["stringValue": reviewDecision],
                "reviewedByEmail": ["stringValue": user.email],
                "reviewedByName": ["stringValue": user.fullName.isEmpty ? user.email : user.fullName],
                "reviewedAt": ["integerValue": String(nowMs)],
                "reviewComment": ["stringValue": reviewComment.trimmingCharacters(in: .whitespacesAndNewlines)],
                "updatedAt": ["integerValue": String(nowMs)]
            ]
        ]
        let maskParams = "updateMask.fieldPaths=status&updateMask.fieldPaths=reviewedByEmail&updateMask.fieldPaths=reviewedByName&updateMask.fieldPaths=reviewedAt&updateMask.fieldPaths=reviewComment&updateMask.fieldPaths=updatedAt"
        let urlStr = "\(ServerConfig.resolveFirestoreUrl(for: "companies/\(compId)/liquidation_requests/\(target.id)"))?\(maskParams)"
        if let url = URL(string: urlStr),
           let body = try? JSONSerialization.data(withJSONObject: payload),
           let (_, status) = await DatabaseHelper.safePatch(url: url, body: body, idToken: deviceViewModel.idToken),
           (200...299).contains(status) {
            reviewTarget = nil
            showToast(reviewDecision == "APPROVED" ? "✅ Đã phê duyệt thanh lý!" : "↩️ Đã từ chối phiếu đề nghị")
            await fetchRequests()
            deviceViewModel.fetchDevices(isRefresh: true)
        } else {
            showToast("❌ Lỗi xử lý phê duyệt")
        }
        isSubmittingReview = false
    }
}
