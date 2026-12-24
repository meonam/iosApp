import SwiftUI

// MARK: - MÀN HÌNH THÊM THIẾT BỊ MỚI (ĐỒNG BỘ 1:1 VỚI ADDDEVICESCREEN.KT)
public struct AddDeviceView: View {
    @ObservedObject var viewModel: DeviceViewModel
    var initialDeviceId: String = ""
    var onBack: () -> Void
    var onNavigateToTypeManager: (() -> Void)? = nil
    var onSuccess: ((String) -> Void)? = nil

    @State private var id: String = ""
    @State private var serialNumber: String = ""
    @State private var scanTarget: String = "id"
    @State private var ten: String = ""
    @State private var selectedLoaiThietBi: String = ""
    @State private var selectedStatus: String = DeviceStatusConstants.statusInStock
    @State private var selectedNguonGoc: String = DeviceOriginConstants.originDept
    @State private var selectedIssuingDept: String = ""

    // Loan details (Đang cho mượn)
    @State private var donViMuon: String = ""
    @State private var phongBanMuon: String = ""
    @State private var nguoiMuon: String = ""
    @State private var ngayHenTra: String = ""

    // 8 trường Kế toán tài sản (Tùy chọn — dùng cho Kiểm kê & Tờ trình Thanh lý)
    @State private var showAccountingSection: Bool = false
    @State private var modelInput: String = ""
    @State private var nhanHieuInput: String = ""
    @State private var xuatXuInput: String = ""
    @State private var donViTinhInput: String = "Cái"
    @State private var namMuaInput: String = String(Calendar.current.component(.year, from: Date()))
    @State private var giaTriInput: String = ""
    @State private var giaTriConLaiInput: String = ""
    @State private var khauHaoInput: String = ""
    @State private var donViMuaInput: String = ""

    // Debounced ID validation
    @State private var isIdExisting: Bool = false
    @State private var isIdChecked: Bool = false
    @State private var checkTask: Task<Void, Never>? = nil

    // Scanner
    @State private var showScanner: Bool = false

    // State
    @State private var isSubmitting: Bool = false
    @State private var localMessage: String? = nil
    @State private var isSuccessMessage: Bool = false

    // Navigation to Type Manager
    @State private var showTypeManager: Bool = false
    @State private var showTypePickerSheet: Bool = false
    @State private var typeSearchText: String = ""

    public init(
        viewModel: DeviceViewModel,
        initialDeviceId: String = "",
        onBack: @escaping () -> Void,
        onNavigateToTypeManager: (() -> Void)? = nil,
        onSuccess: ((String) -> Void)? = nil
    ) {
        self.viewModel = viewModel
        self.initialDeviceId = initialDeviceId
        self.onBack = onBack
        self.onNavigateToTypeManager = onNavigateToTypeManager
        self.onSuccess = onSuccess
    }

    public init(
        viewModel: DeviceViewModel,
        onDismiss: @escaping () -> Void,
        onSuccess: ((String) -> Void)? = nil
    ) {
        self.viewModel = viewModel
        self.initialDeviceId = ""
        self.onBack = onDismiss
        self.onNavigateToTypeManager = nil
        self.onSuccess = onSuccess
    }

    private var userDonVi: String {
        let u = viewModel.user.unitId.trimmingCharacters(in: .whitespacesAndNewlines)
        if !u.isEmpty && u.uppercased() != "ALL" { return u }
        return viewModel.units.first ?? "Co.opMart Thắng Nhất"
    }

    private var assetOwnerDepts: [String] {
        let itSubKeys = ["helpdesk", "it tập trung", "it tap trung", "ittt", "phòng nghiệp vụ", "phong nghiep vu", "pnv"]
        let filtered = viewModel.departments.filter { raw in
            let low = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return !low.isEmpty && low != "general" && !itSubKeys.contains(where: { low == $0 || low.contains($0) })
        }
        let base = filtered.isEmpty ? ["Phòng CNTT & CĐS"] : Array(Set(filtered))
        return base.sorted { a, b in
            let aIt = a.lowercased().contains("cntt") || a.lowercased() == "pcntt"
            let bIt = b.lowercased().contains("cntt") || b.lowercased() == "pcntt"
            if aIt != bIt { return aIt }
            return a.localizedCaseInsensitiveCompare(b) == .orderedAscending
        }
    }

    private var userPhongBan: String {
        let p = viewModel.user.departmentId.trimmingCharacters(in: .whitespacesAndNewlines)
        let low = p.lowercased()
        let itSubKeys = ["helpdesk", "it tập trung", "it tap trung", "ittt", "phòng nghiệp vụ", "phong nghiep vu", "pnv"]
        if !p.isEmpty && p.uppercased() != "ALL" && p.uppercased() != "GENERAL" && !itSubKeys.contains(where: { low == $0 || low.contains($0) }) {
            return p
        }
        if isUnitStaffMode { return "" }
        return assetOwnerDepts.first ?? "Phòng CNTT & CĐS"
    }

    private var isUnitStaffMode: Bool {
        viewModel.user.isStaff && !viewModel.isDeptDeviceManager
    }

    private var canManageType: Bool {
        viewModel.user.isAdmin || viewModel.user.isSuperAdmin || viewModel.user.isWarehouse || viewModel.user.isManager || viewModel.user.isDeptStaff || viewModel.isDeptDeviceManager
    }

    public var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.appBackground.ignoresSafeArea()

                VStack(spacing: 0) {
                    // TOP BAR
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

                            Text("Thêm thiết bị mới")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundColor(.white)

                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                    .background(Color.appTopBarColor)

                    ScrollView {
                        VStack(spacing: 16) {
                            entryFormCard()

                            if let msg = localMessage {
                                Text(msg)
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(isSuccessMessage ? Color(hex: "#16A34A") : Color.appPrimaryPink)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 16)
                            }
                        }
                        .padding(16)
                    }
                }
            }
        }
        .ignoresSafeArea(edges: .top)
        .onAppear {
            if id.isEmpty && !initialDeviceId.isEmpty {
                id = initialDeviceId
            }
            if isUnitStaffMode {
                selectedStatus = DeviceStatusConstants.statusInUse
                selectedNguonGoc = DeviceOriginConstants.originDept
            }
            viewModel.loadDeviceTypes()
            viewModel.loadDepartmentsAndUnits()
        }
        // Gộp 3 .sheet vào 1 trình điều phối đơn lẻ tránh xung đột UIPresentationController trên iOS 18/26
        .sheet(item: Binding<ModalToken?>(
            get: {
                if showScanner { return ModalToken("scanner") }
                if showTypeManager { return ModalToken("typeManager") }
                if showTypePickerSheet { return ModalToken("typePicker") }
                return nil
            },
            set: { newVal in
                if newVal == nil {
                    showScanner = false
                    showTypeManager = false
                    showTypePickerSheet = false
                }
            }
        )) { sheetToken in
            switch sheetToken.id {
            case "scanner":
                QRScannerView(
                    onScanResult: { scannedCode in
                        if self.scanTarget == "serial" {
                            self.serialNumber = scannedCode
                        } else {
                            self.id = scannedCode
                            self.triggerIdCheck(scannedCode)
                        }
                        self.showScanner = false
                    },
                    onDismiss: {
                        self.showScanner = false
                    }
                )
            case "typeManager":
                DeviceTypeManagerView(
                    viewModel: viewModel,
                    onBack: {
                        showTypeManager = false
                        viewModel.loadDeviceTypes()
                    }
                )
            default:
                typePickerSheetView
            }
        }
    }

    // MARK: - TYPE PICKER BOTTOM SHEET
    private var typePickerSheetView: some View {
        NavigationView {
            VStack(spacing: 12) {
                // Search field
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(Color.appTextSecondary)
                    TextField("Tìm kiếm loại thiết bị...", text: $typeSearchText)
                        .font(.system(size: 14))
                        .foregroundColor(Color.appTextPrimary)
                    if !typeSearchText.isEmpty {
                        Button(action: { typeSearchText = "" }) {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(Color.appTextSecondary)
                        }
                    }
                }
                .padding(10)
                .background(Color.appSurface)
                .cornerRadius(10)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.appCardBorder, lineWidth: 1))
                .padding(.horizontal, 16)
                .padding(.top, 8)

                List {
                    Button(action: {
                        selectedLoaiThietBi = ""
                        showTypePickerSheet = false
                    }) {
                        HStack {
                            Text("Chưa chọn / Để trống")
                                .font(.system(size: 14, weight: selectedLoaiThietBi.isEmpty ? .bold : .regular))
                                .foregroundColor(selectedLoaiThietBi.isEmpty ? Color.appPrimaryPink : Color.appTextSecondary)
                            Spacer()
                            if selectedLoaiThietBi.isEmpty {
                                Image(systemName: "checkmark")
                                    .foregroundColor(Color.appPrimaryPink)
                            }
                        }
                    }
                    .listRowBackground(Color.appSurface)

                    let filteredTypes = viewModel.deviceTypes.filter { t in
                        typeSearchText.isEmpty || t.displayName.localizedCaseInsensitiveContains(typeSearchText)
                    }

                    ForEach(filteredTypes) { t in
                        Button(action: {
                            selectedLoaiThietBi = t.id
                            showTypePickerSheet = false
                        }) {
                            HStack {
                                Text(t.displayName)
                                    .font(.system(size: 14, weight: (selectedLoaiThietBi == t.id || selectedLoaiThietBi == t.name) ? .bold : .regular))
                                    .foregroundColor((selectedLoaiThietBi == t.id || selectedLoaiThietBi == t.name) ? Color.appPrimaryPink : Color.appTextPrimary)
                                Spacer()
                                if selectedLoaiThietBi == t.id || selectedLoaiThietBi == t.name {
                                    Image(systemName: "checkmark")
                                        .foregroundColor(Color.appPrimaryPink)
                                }
                            }
                        }
                        .listRowBackground(Color.appSurface)
                    }
                }
                .listStyle(PlainListStyle())
                .background(Color.appBackground)
            }
            .background(Color.appBackground)
            .navigationTitle("Chọn loại thiết bị")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    if canManageType {
                        Button(action: {
                            showTypePickerSheet = false
                            if let onNav = onNavigateToTypeManager {
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                                    onNav()
                                }
                            } else {
                                // Chờ sheet chọn loại đóng xong mới mở Quản lý loại (chặn deadlock modal trên iOS 18/26)
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                                    showTypeManager = true
                                }
                            }
                        }) {
                            Text("+ Thêm loại")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(Color.appPrimaryPink)
                        }
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Đóng") {
                        showTypePickerSheet = false
                    }
                    .font(.system(size: 14, weight: .bold))
                }
            }
        }
    }

    // MARK: - FORM CARD
    @ViewBuilder
    private func entryFormCard() -> some View {
        VStack(alignment: .leading, spacing: 14) {
            // 1. DEVICE ID / ASSET TAG (QR CODE)
            VStack(alignment: .leading, spacing: 4) {
                Text("Mã thiết bị / Mã tài sản (QR Code) *")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Color.appSecondaryDarkBlue)

                HStack {
                    Image(systemName: "qrcode")
                        .foregroundColor(Color.appSecondaryDarkBlue)
                        .frame(width: 20)

                    TextField("VD: PC-001, PRN-002...", text: $id)
                        .font(.system(size: 14))
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .onChange(of: id) { newVal in
                            triggerIdCheck(newVal)
                        }

                    Button(action: {
                        scanTarget = "id"
                        showScanner = true
                    }) {
                        Image(systemName: "qrcode.viewfinder")
                            .font(.system(size: 18))
                            .foregroundColor(Color.appPrimaryPink)
                    }
                }
                .padding(12)
                .background(Color.appSurface)
                .cornerRadius(10)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.appCardBorder, lineWidth: 1))

                // Validation Status Indicator
                if !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && isIdChecked {
                    if isIdExisting {
                        HStack(spacing: 4) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12))
                            Text("Mã thiết bị đã tồn tại trong hệ thống!")
                                .font(.system(size: 12, weight: .bold))
                        }
                        .foregroundColor(Color.appDanger)
                        .padding(.leading, 4)
                        .padding(.top, 2)
                    } else {
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 12))
                            Text("Mã thiết bị hợp lệ (chưa tồn tại)")
                                .font(.system(size: 12, weight: .bold))
                        }
                        .foregroundColor(Color(hex: "#16A34A"))
                        .padding(.leading, 4)
                        .padding(.top, 2)
                    }
                }
            }

            // 2. MANUFACTURER SERIAL NUMBER (S/N)
            VStack(alignment: .leading, spacing: 4) {
                Text("Số Serial nhà sản xuất (S/N)")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Color.appSecondaryDarkBlue)

                HStack {
                    Image(systemName: "number")
                        .foregroundColor(Color.appSecondaryDarkBlue)
                        .frame(width: 20)

                    TextField("Số Serial in trên tem máy (tùy chọn)...", text: $serialNumber)
                        .font(.system(size: 14))
                        .autocapitalization(.none)
                        .disableAutocorrection(true)

                    Button(action: {
                        scanTarget = "serial"
                        showScanner = true
                    }) {
                        Image(systemName: "barcode.viewfinder")
                            .font(.system(size: 18))
                            .foregroundColor(Color.appPrimaryPink)
                    }
                }
                .padding(12)
                .background(Color.appSurface)
                .cornerRadius(10)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.appCardBorder, lineWidth: 1))
            }

            // 2. DEVICE NAME
            VStack(alignment: .leading, spacing: 4) {
                Text("Tên thiết bị *")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Color.appSecondaryDarkBlue)

                HStack {
                    Image(systemName: "info.circle")
                        .foregroundColor(Color.appSecondaryDarkBlue)
                        .frame(width: 20)

                    TextField("Ví dụ: Dell Latitude 5420, Màn hình Dell...", text: $ten)
                        .font(.system(size: 14))
                }
                .padding(12)
                .background(Color.appSurface)
                .cornerRadius(10)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.appCardBorder, lineWidth: 1))
            }

            // 3. DEVICE TYPE
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Loại thiết bị")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Color.appSecondaryDarkBlue)

                    Spacer()

                    if canManageType {
                        Button(action: {
                            if let onNav = onNavigateToTypeManager {
                                onNav()
                            } else {
                                showTypeManager = true
                            }
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: "gearshape")
                                    .font(.system(size: 11))
                                Text("Quản lý loại")
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            .foregroundColor(Color.appPrimaryPink)
                        }
                    }
                }

                Button(action: { showTypePickerSheet = true }) {
                    HStack {
                        let currentDisplay = viewModel.deviceTypes.first(where: { $0.id == selectedLoaiThietBi || $0.name == selectedLoaiThietBi })?.displayName ?? (selectedLoaiThietBi.isEmpty ? "Chọn loại thiết bị..." : selectedLoaiThietBi)
                        Text(currentDisplay)
                            .font(.system(size: 14))
                            .foregroundColor(selectedLoaiThietBi.isEmpty ? Color.appTextSecondary : Color.appTextPrimary)

                        Spacer()

                        Image(systemName: "chevron.down")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(Color.appTextSecondary)
                    }
                    .padding(12)
                    .background(Color.appSurface)
                    .cornerRadius(10)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.appCardBorder, lineWidth: 1))
                }
            }

            // 4. DEVICE STATUS DROPDOWN
            VStack(alignment: .leading, spacing: 4) {
                Text("Trạng thái thiết bị")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Color.appSecondaryDarkBlue)

                Menu {
                    ForEach(DeviceStatusConstants.allStatuses, id: \.self) { st in
                        Button(action: { selectedStatus = st }) {
                            Text(st)
                        }
                    }
                } label: {
                    HStack {
                        Text(selectedStatus)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(DeviceStatusConstants.color(for: selectedStatus))

                        Spacer()

                        Image(systemName: "chevron.down")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(Color.appTextSecondary)
                    }
                    .padding(12)
                    .background(Color.appSurface)
                    .cornerRadius(10)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.appCardBorder, lineWidth: 1))
                }
            }

            // 4.1 NGUỒN GỐC TÀI SẢN (Kiểu 2B: Nhân viên đơn vị được chọn Phòng ban cấp phát hoặc Đơn vị tự mua sắm)
            VStack(alignment: .leading, spacing: 4) {
                Text("Nguồn gốc tài sản")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Color.appSecondaryDarkBlue)

                let allowedOrigins = isUnitStaffMode
                    ? [DeviceOriginConstants.originDept, DeviceOriginConstants.originUnit]
                    : DeviceOriginConstants.allOrigins

                Menu {
                    ForEach(allowedOrigins, id: \.self) { og in
                        Button(action: { selectedNguonGoc = og }) {
                            Text("\(DeviceOriginConstants.getIcon(for: og)) \(og)")
                        }
                    }
                } label: {
                    HStack {
                        Text("\(DeviceOriginConstants.getIcon(for: selectedNguonGoc)) \(selectedNguonGoc)")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Color.appTextPrimary)

                        Spacer()

                        Image(systemName: "chevron.down")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(Color.appTextSecondary)
                    }
                    .padding(12)
                    .background(Color.appSurface)
                    .cornerRadius(10)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.appCardBorder, lineWidth: 1))
                }

                // Khi chọn Phòng ban cấp phát: cho phép chọn chính xác Phòng ban cấp (VD: Phòng CNTT, Hành chính, Kế toán...)
                if selectedNguonGoc == DeviceOriginConstants.originDept {
                    let deptList = assetOwnerDepts
                    let activeDept = selectedIssuingDept.isEmpty ? userPhongBan : selectedIssuingDept

                    Text("Phòng ban cấp phát *")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Color.appSecondaryDarkBlue)
                        .padding(.top, 6)

                    Menu {
                        ForEach(deptList, id: \.self) { d in
                            Button(d) { selectedIssuingDept = d }
                        }
                    } label: {
                        HStack {
                            Text(activeDept.isEmpty ? "Chọn phòng ban cấp phát..." : activeDept)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(Color.appTextPrimary)
                            Spacer()
                            Image(systemName: "chevron.down")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(Color.appTextSecondary)
                        }
                        .padding(12)
                        .background(Color.appSurface)
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.appCardBorder, lineWidth: 1))
                    }
                }
            }

            // 5. LOAN SECTION IF STATUS IS ON_LOAN
            if selectedStatus == DeviceStatusConstants.statusOnLoan {
                VStack(alignment: .leading, spacing: 10) {
                    Text("📋 Thông tin bên tiếp nhận mượn")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Color.dynamic(light: "#7E22CE", dark: "#D8B4FE"))

                    // Đơn vị mượn
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Đơn vị mượn *")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Color.dynamic(light: "#7E22CE", dark: "#D8B4FE"))

                        Menu {
                            ForEach(Array(viewModel.units.prefix(50)), id: \.self) { u in
                                Button(u) {
                                    donViMuon = u
                                    if let autoDept = viewModel.unitToDeptMap[u.lowercased()], !autoDept.isEmpty {
                                        phongBanMuon = autoDept
                                    }
                                }
                            }
                        } label: {
                            HStack {
                                Text(donViMuon.isEmpty ? "Chọn đơn vị mượn..." : donViMuon)
                                    .font(.system(size: 14))
                                    .foregroundColor(donViMuon.isEmpty ? Color.appTextSecondary : Color.appTextPrimary)

                                Spacer()

                                Image(systemName: "chevron.down")
                                    .font(.system(size: 12))
                                    .foregroundColor(Color.appTextSecondary)
                            }
                            .padding(10)
                            .background(Color.appSurface)
                            .cornerRadius(8)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#C084FC"), lineWidth: 1))
                        }
                    }

                    // Phòng ban mượn
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Phòng ban mượn")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Color.dynamic(light: "#7E22CE", dark: "#D8B4FE"))

                        TextField("Nhập hoặc tự động gán phòng ban mượn...", text: $phongBanMuon)
                            .font(.system(size: 14))
                            .foregroundColor(Color.appTextPrimary)
                            .padding(10)
                            .background(Color.appSurface)
                            .cornerRadius(8)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#C084FC"), lineWidth: 1))

                        if !donViMuon.isEmpty && !phongBanMuon.isEmpty {
                            Text("✓ Tự động gán theo phòng ban quản lý đơn vị")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(Color.dynamic(light: "#16A34A", dark: "#4ADE80"))
                        }
                    }

                    // Người mượn
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Người mượn (Tên/SĐT)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Color.dynamic(light: "#7E22CE", dark: "#D8B4FE"))

                        TextField("Nhập tên hoặc số điện thoại người mượn...", text: $nguoiMuon)
                            .font(.system(size: 14))
                            .foregroundColor(Color.appTextPrimary)
                            .padding(10)
                            .background(Color.appSurface)
                            .cornerRadius(8)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#C084FC"), lineWidth: 1))
                    }

                    // Ngày hẹn trả
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Ngày hẹn trả (dd/MM/yyyy)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Color.dynamic(light: "#7E22CE", dark: "#D8B4FE"))

                        TextField("Ví dụ: 30/12/2026", text: $ngayHenTra)
                            .font(.system(size: 14))
                            .foregroundColor(Color.appTextPrimary)
                            .padding(10)
                            .background(Color.appSurface)
                            .cornerRadius(8)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#C084FC"), lineWidth: 1))
                    }
                }
                .padding(12)
                .background(Color.dynamic(light: "#F3E8FF", dark: "#3B1B54").opacity(0.6))
                .cornerRadius(12)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(hex: "#C084FC"), lineWidth: 1))
            }

            // 5.5. THÔNG TIN TÀI SẢN & KẾ TOÁN (XUẤT XỨ, MODEL, NĂM MUA, NGUYÊN GIÁ)
            VStack(alignment: .leading, spacing: 8) {
                Button(action: { showAccountingSection.toggle() }) {
                    HStack {
                        Text("📋 Tài sản & Kế toán (Xuất xứ, Model, Giá...)")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundColor(Color(hex: "#92400E"))
                        Spacer()
                        Image(systemName: showAccountingSection ? "chevron.up" : "chevron.down")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(Color(hex: "#92400E"))
                    }
                }
                if showAccountingSection {
                    HStack(spacing: 8) {
                        TextField("Model", text: $modelInput)
                            .font(.system(size: 13))
                            .foregroundColor(Color.appTextPrimary)
                            .padding(8).background(Color.appSurface).cornerRadius(8)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.appCardBorder))
                        TextField("Nhãn hiệu", text: $nhanHieuInput)
                            .font(.system(size: 13))
                            .foregroundColor(Color.appTextPrimary)
                            .padding(8).background(Color.appSurface).cornerRadius(8)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.appCardBorder))
                    }
                    HStack(spacing: 8) {
                        TextField("Xuất xứ (China, VN...)", text: $xuatXuInput)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(Color.appTextPrimary)
                            .padding(8).background(Color.appSurface).cornerRadius(8)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#F59E0B")))
                        TextField("ĐVT", text: $donViTinhInput)
                            .font(.system(size: 13))
                            .foregroundColor(Color.appTextPrimary)
                            .frame(width: 72)
                            .padding(8).background(Color.appSurface).cornerRadius(8)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.appCardBorder))
                    }
                    HStack(spacing: 8) {
                        TextField("Năm mua", text: $namMuaInput)
                            .font(.system(size: 13))
                            .foregroundColor(Color.appTextPrimary)
                            .frame(width: 86)
                            .padding(8).background(Color.appSurface).cornerRadius(8)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.appCardBorder))
                        TextField("Thời gian khấu hao (VD: 5 năm)", text: $khauHaoInput)
                            .font(.system(size: 13))
                            .foregroundColor(Color.appTextPrimary)
                            .padding(8).background(Color.appSurface).cornerRadius(8)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.appCardBorder))
                    }
                    HStack(spacing: 8) {
                        TextField("Nguyên giá (VNĐ)", text: $giaTriInput)
                            .keyboardType(.numberPad)
                            .font(.system(size: 13))
                            .foregroundColor(Color.appTextPrimary)
                            .padding(8).background(Color.appSurface).cornerRadius(8)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.appCardBorder))
                        TextField("Giá trị còn lại (VNĐ)", text: $giaTriConLaiInput)
                            .keyboardType(.numberPad)
                            .font(.system(size: 13))
                            .foregroundColor(Color.appTextPrimary)
                            .padding(8).background(Color.appSurface).cornerRadius(8)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.appCardBorder))
                    }
                    TextField("Tên đơn vị mua", text: $donViMuaInput)
                        .font(.system(size: 13))
                        .foregroundColor(Color.appTextPrimary)
                        .padding(8).background(Color.appSurface).cornerRadius(8)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.appCardBorder))
                    Button(action: autoSuggestOriginFields) {
                        Text("✨ Tự gợi ý Xuất xứ / Model theo Tên & Serial")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundColor(Color(hex: "#D97706"))
                    }
                }
            }
            .padding(12)
            .background(Color(hex: "#F59E0B").opacity(0.10))
            .cornerRadius(12)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(hex: "#F59E0B").opacity(0.45), lineWidth: 1))

            Divider().padding(.vertical, 4)

            // 6. READ-ONLY UNIT & DEPARTMENT
            HStack {
                Image(systemName: "mappin.circle.fill")
                    .foregroundColor(Color.appPrimaryPink)
                    .font(.system(size: 16))
                Text("Đơn vị: ")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color.appTextSecondary)
                Text(userDonVi)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Color.appTextPrimary)
            }

            if selectedNguonGoc != DeviceOriginConstants.originDept && !userPhongBan.isEmpty {
                HStack {
                    Image(systemName: "building.2.crop.circle.fill")
                        .foregroundColor(Color.appPrimaryPink)
                        .font(.system(size: 16))
                    Text("Phòng quản lý: ")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Color.appTextSecondary)
                    Text(userPhongBan)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Color.appTextPrimary)
                }
            }

            // 7. SAVE BUTTON
            Button(action: saveDevice) {
                HStack(spacing: 8) {
                    if isSubmitting {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    } else {
                        Image(systemName: "square.and.arrow.down.fill")
                        Text("Lưu thiết bị")
                    }
                }
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(isIdExisting ? Color.gray : Color.appPrimaryPink)
                .cornerRadius(12)
            }
            .disabled(isSubmitting || isIdExisting)
            .padding(.top, 6)
        }
        .padding(16)
        .background(Color.appSurface)
        .cornerRadius(16)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.appCardBorder, lineWidth: 1))
    }

    // MARK: - LOGIC
    private func triggerIdCheck(_ val: String) {
        checkTask?.cancel()
        let trimmed = val.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            isIdExisting = false
            isIdChecked = false
            return
        }

        isIdExisting = false
        isIdChecked = false

        checkTask = Task {
            try? await Task.sleep(nanoseconds: 500_000_000) // 0.5s debounce
            if Task.isCancelled { return }
            let exists = await viewModel.checkDeviceExists(trimmed)
            if !Task.isCancelled {
                self.isIdExisting = exists
                self.isIdChecked = true
            }
        }
    }

    private func saveDevice() {
        let cleanId = id.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTen = ten.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleanId.isEmpty else {
            localMessage = "Vui lòng nhập Số serial / Mã tài sản!"
            isSuccessMessage = false
            return
        }
        guard !cleanTen.isEmpty else {
            localMessage = "Vui lòng nhập Tên thiết bị!"
            isSuccessMessage = false
            return
        }

        if isIdExisting {
            localMessage = "⚠️ Mã thiết bị '\(cleanId)' đã tồn tại trong hệ thống! Không thể tạo trùng."
            isSuccessMessage = false
            return
        }

        isSubmitting = true
        localMessage = nil

        let cleanSerial = serialNumber.trimmingCharacters(in: .whitespacesAndNewlines)

        let finalOrigin = selectedNguonGoc
        let finalPhongBan = (finalOrigin == DeviceOriginConstants.originDept && !selectedIssuingDept.isEmpty) ? selectedIssuingDept : userPhongBan

        viewModel.addDevice(
            id: cleanId,
            ten: cleanTen,
            donVi: userDonVi,
            phongBan: finalPhongBan,
            loai: selectedLoaiThietBi,
            customStatus: selectedStatus,
            nguonGoc: finalOrigin,
            serialNumber: cleanSerial.isEmpty ? nil : cleanSerial,
            donViMuon: donViMuon.isEmpty ? nil : donViMuon,
            phongBanMuon: phongBanMuon.isEmpty ? nil : phongBanMuon,
            nguoiMuon: nguoiMuon.isEmpty ? nil : nguoiMuon,
            ngayHenTra: ngayHenTra.isEmpty ? nil : ngayHenTra
        ) { result in
            self.isSubmitting = false
            switch result {
            case .success(let savedId):
                self.autoSuggestOriginFields()
                let savedModel = self.modelInput.trimmingCharacters(in: .whitespacesAndNewlines)
                let savedBrand = self.nhanHieuInput.trimmingCharacters(in: .whitespacesAndNewlines)
                let savedOrigin = self.xuatXuInput.trimmingCharacters(in: .whitespacesAndNewlines)
                let savedDvt = self.donViTinhInput.trimmingCharacters(in: .whitespacesAndNewlines)
                let savedYear = self.namMuaInput.trimmingCharacters(in: .whitespacesAndNewlines)
                let savedPrice = Double(self.giaTriInput.filter { $0.isNumber }) ?? 0
                let savedResidual = Double(self.giaTriConLaiInput.filter { $0.isNumber })
                let savedDep = self.khauHaoInput.trimmingCharacters(in: .whitespacesAndNewlines)
                let savedBuyer = self.donViMuaInput.trimmingCharacters(in: .whitespacesAndNewlines)
                Task {
                    await self.patchAccountingFields(
                        deviceId: savedId,
                        model: savedModel,
                        brand: savedBrand,
                        origin: savedOrigin,
                        dvt: savedDvt,
                        year: savedYear,
                        price: savedPrice,
                        residual: savedResidual,
                        depreciation: savedDep,
                        buyer: savedBuyer
                    )
                }
                self.localMessage = "Đã thêm thiết bị thành công"
                self.isSuccessMessage = true
                self.id = ""
                self.serialNumber = ""
                self.ten = ""
                self.modelInput = ""
                self.nhanHieuInput = ""
                self.xuatXuInput = ""
                self.donViTinhInput = "Cái"
                self.giaTriInput = ""
                self.giaTriConLaiInput = ""
                self.khauHaoInput = ""
                self.donViMuaInput = ""
                self.donViMuon = ""
                self.phongBanMuon = ""
                self.nguoiMuon = ""
                self.ngayHenTra = ""
                self.selectedStatus = self.isUnitStaffMode ? DeviceStatusConstants.statusInUse : DeviceStatusConstants.statusInStock
                self.selectedLoaiThietBi = ""
                self.isIdChecked = false
                self.isIdExisting = false
                self.onSuccess?(savedId)
            case .failure(let err):
                self.localMessage = "Lỗi thêm thiết bị: \(err.localizedDescription)"
                self.isSuccessMessage = false
            }
        }
    }

    private func autoSuggestOriginFields() {
        let sn = serialNumber.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let low = ten.lowercased()
        var o = ""
        var b = ""
        if sn.hasPrefix("BE9Y") || low.contains("lq2180") || low.contains("lq-2180") || low.contains("lq2190") { o = "Indonesia"; b = "Epson" }
        else if sn.hasPrefix("UEFF") || sn.hasPrefix("UEHF") || low.contains("t82") || low.contains("t88") { o = "China"; b = "Epson" }
        else if sn.hasPrefix("UNH") || low.contains("virdi") || low.contains("ac1000") { o = "Malaysia"; b = "Virdi" }
        else if sn.hasPrefix("BCAF") || low.contains("wincor") { o = "China"; b = "Wincor" }
        else if low.contains("hp") && sn.count >= 4 {
            let hpMap: [String: String] = ["CN": "China", "VN": "Vietnam", "TH": "Thailand", "MY": "Malaysia", "JP": "Japan", "MX": "Mexico"]
            o = hpMap[String(sn.prefix(2))] ?? "China"; b = "HP"
        }
        else if low.contains("bizerba") { o = "China"; b = "Bizerba" }
        else if low.contains("fargo") { o = "China"; b = "Fargo" }
        else if low.contains("dell") || low.contains("optiplex") { o = "China"; b = "Dell" }
        else if low.contains("ibm") { o = "China"; b = "IBM" }
        else if low.contains("apc") || low.contains("ups") { o = "China"; b = "APC" }
        else if low.contains("canon") { o = "Vietnam"; b = "Canon" }
        else if low.contains("brother") { o = "Vietnam"; b = "Brother" }
        else if low.contains("epson") { o = "China"; b = "Epson" }
        if xuatXuInput.isEmpty && !o.isEmpty { xuatXuInput = o }
        if nhanHieuInput.isEmpty && !b.isEmpty { nhanHieuInput = b }
        if modelInput.isEmpty && !b.isEmpty { modelInput = b }
    }

    private func patchAccountingFields(
        deviceId: String, model: String, brand: String, origin: String,
        dvt: String, year: String, price: Double, residual: Double?, depreciation: String, buyer: String
    ) async {
        var fields: [String: Any] = [:]
        var masks: [String] = []
        if !model.isEmpty { fields["model"] = ["stringValue": model]; masks.append("model") }
        if !brand.isEmpty { fields["nhanHieu"] = ["stringValue": brand]; masks.append("nhanHieu") }
        if !origin.isEmpty { fields["xuatXu"] = ["stringValue": origin]; masks.append("xuatXu") }
        if !dvt.isEmpty { fields["donViTinh"] = ["stringValue": dvt]; masks.append("donViTinh") }
        if !year.isEmpty { fields["namMua"] = ["stringValue": year]; masks.append("namMua") }
        if price > 0 { fields["giaTri"] = ["doubleValue": price]; masks.append("giaTri") }
        if let res = residual { fields["giaTriConLai"] = ["doubleValue": res]; masks.append("giaTriConLai") }
        if !depreciation.isEmpty { fields["thoiGianKhauHao"] = ["stringValue": depreciation]; masks.append("thoiGianKhauHao") }
        if !buyer.isEmpty { fields["tenDonViMua"] = ["stringValue": buyer]; masks.append("tenDonViMua") }
        guard !masks.isEmpty else { return }
        let comp = viewModel.companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let cleanComp = comp.isEmpty ? "SGCOOP" : comp
        let maskQuery = masks.map { "updateMask.fieldPaths=\($0)" }.joined(separator: "&")
        let urlStr = "\(ServerConfig.resolveFirestoreUrl(for: "companies/\(cleanComp)/devices/\(deviceId)"))?\(maskQuery)"
        guard let url = URL(string: urlStr),
              let body = try? JSONSerialization.data(withJSONObject: ["fields": fields]) else { return }
        _ = await DatabaseHelper.safePatch(url: url, body: body, idToken: viewModel.idToken)
    }
}
