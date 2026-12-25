import SwiftUI
import AudioToolbox
import UIKit

// MARK: - Trình hiển thị chia sẻ chuẩn iOS (UIActivityViewController)
public struct ShareSheetPresenter {
    public static func share(items: [Any]) {
        DispatchQueue.main.async {
            guard let windowScene = UIApplication.shared.connectedScenes
                .filter({ $0.activationState == .foregroundActive })
                .compactMap({ $0 as? UIWindowScene })
                .first,
                  let rootVC = windowScene.windows.first(where: { $0.isKeyWindow })?.rootViewController else {
                return
            }
            
            var topController = rootVC
            while let presented = topController.presentedViewController {
                topController = presented
            }
            
            let activityVC = UIActivityViewController(activityItems: items, applicationActivities: nil)
            
            if let popover = activityVC.popoverPresentationController {
                popover.sourceView = topController.view
                popover.sourceRect = CGRect(x: topController.view.bounds.midX, y: topController.view.bounds.midY, width: 0, height: 0)
                popover.permittedArrowDirections = []
            }
            
            topController.present(activityVC, animated: true, completion: nil)
        }
    }
}

public struct KiemKeListView: View {
    private enum FieldFocus: Hashable {
        case barcode
        case quantity
    }
    
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var focusedField: FieldFocus?
    
    @State private var items: [InventoryItem] = []
    @State private var totalCount: Int = 0
    @State private var barcodeText: String = ""
    @State private var quantityText: String = ""
    
    // Camera Scanning State
    @State private var isCameraActive: Bool = false
    @State private var isTorchOn: Bool = false
    @State private var bannerMessage: String = ""
    @State private var bannerColor: Color = .green
    @State private var showBanner: Bool = false
    @State private var lastScannedCode: String = ""
    @State private var lastScannedTime: Date = Date.distantPast
    
    // Checkboxes (Mặc định khớp 100% Android KiemKeFragment)
    @State private var isNoProductsChecked: Bool = true
    @State private var isPLUChecked: Bool = true
    @State private var isQty1Checked: Bool = false
    
    // Edit Item Sheet
    @State private var editingItem: InventoryItem? = nil
    @State private var editBarcode: String = ""
    @State private var editQuantity: String = ""
    @State private var showEditDialog: Bool = false
    
    // Add Product Name Sheet (khi bỏ check "Không SP" và mã chưa có trong danh mục)
    @State private var showAddProductSheet: Bool = false
    @State private var pendingProductBarcode: String = ""
    @State private var pendingProductQuantity: Double? = nil
    @State private var newProductName: String = ""
    
    // Alerts
    @State private var showDeleteAllAlert: Bool = false
    @State private var showNoDataAlert: Bool = false
    
    private let db = DatabaseHelper.shared
    private let pinkColor = Color(red: 237/255, green: 6/255, blue: 119/255)
    private let usbSyncTimer = Timer.publish(every: 1.0, on: .main, in: .common).autoconnect()
    
    public init() {}
    
    public var body: some View {
        VStack(spacing: 0) {
            // TopBar giống Android: nền hồng, tiêu đề "Quét mã", không có "Tổng"
            headerSection
            
            // Camera Preview Section (Chỉ hiện khi bấm nút "Quét mã")
            if isCameraActive {
                cameraPreviewSection
            }
            
            // Floating Banner
            if showBanner {
                Text(bannerMessage)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background(bannerColor)
                    .cornerRadius(8)
                    .padding(.top, 4)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            
            // Input Card
            inputCardSection
            
            // Checkboxes & Share Row
            optionsRowSection
            
            // Table Header
            tableHeaderView
            
            // Inventory Table List
            if items.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "tray")
                        .font(.system(size: 48))
                        .foregroundColor(.gray.opacity(0.5))
                    Text("Chưa có dữ liệu kiểm kê")
                        .font(.subheadline)
                        .foregroundColor(.gray)
                    Spacer()
                }
            } else {
                List {
                    ForEach(Array(items.reversed()), id: \.stt) { item in
                        HStack(spacing: 8) {
                            Text("\(item.stt)")
                                .font(.system(size: 13, weight: .bold))
                                .frame(width: 40, alignment: .center)
                                .foregroundColor(.primary)
                            
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.barcode)
                                    .font(.system(size: 14, weight: .medium, design: .monospaced))
                                    .lineLimit(1)
                                if !isNoProductsChecked {
                                    Text(item.productName ?? "Chưa có tên")
                                        .font(.system(size: 11))
                                        .foregroundColor(pinkColor)
                                        .lineLimit(1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            
                            Text(item.formattedQuantity)
                                .font(.system(size: 14, weight: .semibold))
                                .frame(width: 60, alignment: .trailing)
                                .foregroundColor(.blue)
                            
                            Button(action: {
                                startEditing(item: item)
                            }) {
                                Image(systemName: "pencil.circle.fill")
                                    .font(.system(size: 20))
                                    .foregroundColor(.orange)
                            }
                            .buttonStyle(BorderlessButtonStyle())
                            .frame(width: 36, alignment: .center)
                            
                            Button(action: {
                                deleteItem(item: item)
                            }) {
                                Image(systemName: "trash.circle.fill")
                                    .font(.system(size: 20))
                                    .foregroundColor(.red)
                            }
                            .buttonStyle(BorderlessButtonStyle())
                            .frame(width: 36, alignment: .center)
                        }
                        .padding(.vertical, 4)
                        .listRowInsets(EdgeInsets(top: 2, leading: 10, bottom: 2, trailing: 10))
                    }
                }
                .listStyle(PlainListStyle())
            }
            
            // Nút Quét mã / Dừng nằm ở cuối giống Android KiemKeScreen
            scanControlButton
        }
        .background(Color(UIColor.systemGroupedBackground))
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Button("Đóng") {
                    focusedField = nil
                }
                Spacer()
                Button(action: {
                    confirmManualEntry()
                }) {
                    Text("Lưu")
                        .fontWeight(.bold)
                        .foregroundColor(.blue)
                }
            }
        }
        .onAppear {
            db.checkExternalChangeAndNotify()
            loadData()
        }
        .onReceive(usbSyncTimer) { _ in
            // Tự động phát hiện khi PC xóa HH.db qua cáp USB để clear lưới & mở lại kết nối ngay
            db.checkExternalChangeAndNotify()
        }
        .onChange(of: scenePhase) { newPhase in
            if newPhase == .active {
                db.checkExternalChangeAndNotify()
                loadData()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .inventoryDidClearRemotely)) { _ in
            lastScannedCode = ""
            lastScannedTime = Date.distantPast
            barcodeText = ""
            quantityText = isQty1Checked ? "1" : ""
            focusedField = nil
            loadData()
            showToast("Máy tính đã xóa sạch dữ liệu kiểm kê!", color: .green)
        }
        .sheet(isPresented: $showEditDialog) {
            editItemSheet
        }
        .sheet(isPresented: $showAddProductSheet) {
            addProductSheet
        }
        .alert(isPresented: $showDeleteAllAlert) {
            Alert(
                title: Text("Xác nhận xóa tất cả"),
                message: Text("Bạn có chắc chắn muốn xóa toàn bộ dữ liệu kiểm kê trong máy không? Thao tác này không thể hoàn tác."),
                primaryButton: .destructive(Text("Xóa sạch")) {
                    deleteAllData()
                },
                secondaryButton: .cancel(Text("Hủy"))
            )
        }
        .alert(isPresented: $showNoDataAlert) {
            Alert(
                title: Text("Chưa có dữ liệu"),
                message: Text("Không có bản ghi kiểm kê nào trong máy để xuất file. Vui lòng quét mã kiểm kê trước."),
                dismissButton: .default(Text("Đóng"))
            )
        }
    }
    
    // MARK: - Subviews
    
    private var headerSection: some View {
        ZStack {
            pinkColor
                .frame(height: 50)
            Text("Quét mã")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(.white)
        }
        .frame(maxWidth: .infinity)
    }
    
    private var cameraPreviewSection: some View {
        ZStack {
            CameraScannerView(isTorchOn: isTorchOn, allowAllTypes: false) { code in
                handleCameraScanned(code: code)
            }
            .frame(height: 120)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.green, lineWidth: 2)
            )
            .overlay(
                Rectangle()
                    .fill(Color.red.opacity(0.85))
                    .frame(height: 2)
            )
            
            VStack {
                HStack {
                    Spacer()
                    Button(action: { isTorchOn.toggle() }) {
                        Image(systemName: isTorchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                            .font(.system(size: 14))
                            .foregroundColor(isTorchOn ? .yellow : .white)
                            .padding(8)
                            .background(Color.black.opacity(0.6))
                            .clipShape(Circle())
                    }
                    .padding(8)
                }
                Spacer()
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .transition(.opacity.combined(with: .move(edge: .top)))
    }
    
    private var inputCardSection: some View {
        VStack(spacing: 8) {
            // Barcode Row
            HStack(spacing: 8) {
                Text("Barcode:")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(pinkColor)
                    .frame(width: 75, alignment: .leading)
                
                TextField("Nhập mã vạch", text: $barcodeText)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                    .font(.system(size: 14))
                    .focused($focusedField, equals: .barcode)
                    .submitLabel(isQty1Checked ? .done : .next)
                    .onSubmit {
                        if isQty1Checked {
                            confirmManualEntry()
                        } else {
                            quantityText = ""
                            focusedField = .quantity
                        }
                    }
            }
            
            // Quantity Row
            HStack(spacing: 8) {
                Text("Số lượng:")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(pinkColor)
                    .frame(width: 75, alignment: .leading)
                
                TextField(isQty1Checked ? "1" : "Nhập số lượng", text: $quantityText)
                    .keyboardType(.decimalPad)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                    .font(.system(size: 14))
                    .disabled(isQty1Checked)
                    .focused($focusedField, equals: .quantity)
                    .onChange(of: quantityText) { newVal in
                        guard !isQty1Checked else { return }
                        let digitsOnly = newVal.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: ".", with: "")
                        let numericVal = Double(newVal.replacingOccurrences(of: ",", with: ".")) ?? 0
                        if digitsOnly.count >= 6 || numericVal > 99999 {
                            quantityText = ""
                            showToast("Không được scan mã vạch vào ô số lượng!", color: .red)
                        }
                    }
                    .onSubmit {
                        confirmManualEntry()
                    }
                
                if !isQty1Checked && !barcodeText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button(action: {
                        confirmManualEntry()
                    }) {
                        Text("Lưu")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Color.blue)
                            .cornerRadius(6)
                    }
                }
            }
            
            // Ghi chú phía trên nút Delete giống Android
            Text("Nhớ xóa dữ liệu sau khi đổ xong")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Color.red)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 2)
            
            // Nút Delete nhỏ gọn giống Android
            Button(action: {
                showDeleteAllAlert = true
            }) {
                Text("Delete")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 7)
                    .background(Color.blue)
                    .cornerRadius(6)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            
            // Tổng bản ghi
            Text("Tổng bản ghi: \(totalCount)")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.blue)
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .padding(10)
        .background(Color(UIColor.secondarySystemGroupedBackground))
        .cornerRadius(12)
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .shadow(color: Color.black.opacity(0.04), radius: 3, x: 0, y: 1)
    }
    
    private var optionsRowSection: some View {
        HStack(spacing: 10) {
            Button(action: handleShareData) {
                HStack(spacing: 4) {
                    Image(systemName: "square.and.arrow.up.fill")
                        .font(.system(size: 12, weight: .bold))
                    Text("Xuất file")
                        .font(.system(size: 11, weight: .bold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(Color.blue)
                .cornerRadius(8)
            }
            
            Spacer()
            
            ToggleCheck(title: "Không SP", isChecked: $isNoProductsChecked)
                .onChange(of: isNoProductsChecked) { _ in
                    loadData()
                }
            ToggleCheck(title: "PLU", isChecked: $isPLUChecked)
            ToggleCheck(title: "SL 1", isChecked: $isQty1Checked)
                .onChange(of: isQty1Checked) { newValue in
                    if newValue {
                        quantityText = "1"
                        focusedField = nil
                    } else {
                        quantityText = ""
                    }
                }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }
    
    private var scanControlButton: some View {
        Button(action: {
            focusedField = nil
            withAnimation(.easeInOut(duration: 0.25)) {
                isCameraActive.toggle()
            }
        }) {
            HStack(spacing: 8) {
                Image(systemName: isCameraActive ? "xmark.circle.fill" : "camera.fill")
                    .font(.system(size: 16))
                Text(isCameraActive ? "Dừng" : "Quét mã")
                    .font(.system(size: 15, weight: .bold))
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .background(isCameraActive ? Color.orange : Color(red: 0.12, green: 0.58, blue: 0.28))
            .cornerRadius(8)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }
    
    private var tableHeaderView: some View {
        HStack(spacing: 8) {
            Text("STT")
                .frame(width: 40, alignment: .center)
            Text("Barcode")
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("Qty")
                .frame(width: 60, alignment: .trailing)
            Text("Edit")
                .frame(width: 36, alignment: .center)
            Text("Del")
                .frame(width: 36, alignment: .center)
        }
        .font(.system(size: 12, weight: .bold))
        .foregroundColor(.white)
        .padding(.vertical, 7)
        .padding(.horizontal, 12)
        .background(Color.blue)
    }
    
    private var editItemSheet: some View {
        NavigationView {
            Form {
                Section(header: Text("Thông tin mặt hàng")) {
                    HStack {
                        Text("STT:")
                            .foregroundColor(.gray)
                        Spacer()
                        Text("\(editingItem?.stt ?? 0)")
                            .fontWeight(.bold)
                    }
                    
                    HStack {
                        Text("Mã vạch:")
                        TextField("Mã vạch", text: $editBarcode)
                            .multilineTextAlignment(.trailing)
                    }
                    
                    HStack {
                        Text("Số lượng:")
                        TextField("Số lượng", text: $editQuantity)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                }
            }
            .navigationBarTitle("Chỉnh sửa bản ghi", displayMode: .inline)
            .navigationBarItems(
                leading: Button("Hủy") {
                    showEditDialog = false
                },
                trailing: Button("Lưu") {
                    saveEditedItem()
                }
                .font(.headline)
            )
        }
    }
    
    private var addProductSheet: some View {
        NavigationView {
            Form {
                Section(header: Text("Sản phẩm chưa có trong danh mục")) {
                    HStack {
                        Text("Mã vạch:")
                            .foregroundColor(.gray)
                        Spacer()
                        Text(pendingProductBarcode)
                            .font(.system(.body, design: .monospaced))
                            .fontWeight(.bold)
                    }
                    TextField("Nhập tên sản phẩm", text: $newProductName)
                }
            }
            .navigationBarTitle("Thêm tên sản phẩm", displayMode: .inline)
            .navigationBarItems(
                leading: Button("Hủy") {
                    showAddProductSheet = false
                    newProductName = ""
                    pendingProductBarcode = ""
                    pendingProductQuantity = nil
                },
                trailing: Button("Lưu") {
                    let trimmedName = newProductName.trimmingCharacters(in: .whitespacesAndNewlines)
                    let code = pendingProductBarcode
                    let autoQty = pendingProductQuantity
                    if !trimmedName.isEmpty && !code.isEmpty {
                        db.saveProductName(barcode: code, name: trimmedName)
                    }
                    showAddProductSheet = false
                    newProductName = ""
                    pendingProductBarcode = ""
                    pendingProductQuantity = nil
                    
                    if !code.isEmpty {
                        finishScannedBarcode(barcode: code, autoSaveQty: autoQty)
                    }
                }
                .font(.headline)
            )
        }
    }
    
    // MARK: - Actions
    
    private func showToast(_ message: String, color: Color = .green) {
        bannerMessage = message
        bannerColor = color
        withAnimation { showBanner = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            withAnimation { showBanner = false }
        }
    }
    
    private func loadData() {
        var loaded = db.getAllItems()
        if !isNoProductsChecked {
            for idx in loaded.indices {
                loaded[idx].productName = db.getProductName(barcode: loaded[idx].barcode)
            }
        }
        items = loaded
        totalCount = loaded.count
    }
    
    private func confirmManualEntry() {
        let trimmed = barcodeText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            showToast("Vui lòng nhập mã vạch!", color: .red)
            return
        }
        
        let qty: Double
        if isQty1Checked {
            qty = 1.0
        } else {
            let parsed = Double(quantityText.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")) ?? -1.0
            if parsed <= 0 {
                showToast("Số lượng phải là số lớn hơn 0!", color: .red)
                focusedField = .quantity
                return
            }
            if parsed > 99999 {
                showToast("Số lượng tối đa là 99999!", color: .red)
                return
            }
            qty = parsed
        }
        
        if db.insertItem(barcode: trimmed, quantity: qty) {
            barcodeText = ""
            quantityText = isQty1Checked ? "1" : ""
            focusedField = nil
            loadData()
            showToast("Đã lưu: \(trimmed) (SL: \(formatQty(qty)))", color: .green)
        } else {
            showToast("Lỗi lưu CSDL, vui lòng thử lại!", color: .red)
        }
    }
    
    private func handleCameraScanned(code: String) {
        let rawCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawCode.isEmpty else { return }
        
        let now = Date()
        if rawCode == lastScannedCode && now.timeIntervalSince(lastScannedTime) < 1.2 {
            return
        }
        lastScannedCode = rawCode
        lastScannedTime = now
        
        // 1. Xử lý PLU giống Android: mã 13 số bắt đầu bằng "29" -> 7 ký tự đầu là mã hàng, 5 ký tự tiếp theo / 1000 là trọng lượng (kg)
        var finalBarcode = rawCode
        var autoSaveQty: Double? = nil
        
        if isPLUChecked && rawCode.hasPrefix("29") && rawCode.count == 13 {
            let prefix7 = String(rawCode.prefix(7))
            let weightDigits = String(rawCode.dropFirst(7).prefix(5))
            let weightQty = (Double(weightDigits) ?? 1000.0) / 1000.0
            finalBarcode = prefix7
            autoSaveQty = weightQty
        } else if isQty1Checked {
            autoSaveQty = 1.0
        }
        
        // 2. Xử lý "Không SP": nếu bỏ chọn Không SP thì kiểm tra danh mục Products
        if !isNoProductsChecked {
            let existingName = db.getProductName(barcode: finalBarcode)
            if existingName == nil {
                pendingProductBarcode = finalBarcode
                pendingProductQuantity = autoSaveQty
                newProductName = ""
                showAddProductSheet = true
                return
            }
        }
        
        finishScannedBarcode(barcode: finalBarcode, autoSaveQty: autoSaveQty)
    }
    
    private func finishScannedBarcode(barcode: String, autoSaveQty: Double?) {
        if let qty = autoSaveQty {
            // Trường hợp check SL 1 hoặc tem PLU -> tự động lưu ngay như Android
            if db.insertItem(barcode: barcode, quantity: qty) {
                barcodeText = ""
                quantityText = isQty1Checked ? "1" : ""
                focusedField = nil
                loadData()
                showToast("Đã lưu: \(barcode) (SL: \(formatQty(qty)))", color: .green)
            } else {
                showToast("Lỗi lưu dữ liệu, vui lòng thử lại!", color: .red)
            }
        } else {
            // Không check SL 1 -> điền mã vào ô Barcode và nhảy con trỏ sang ô Số lượng để người dùng nhập SL
            barcodeText = barcode
            quantityText = ""
            focusedField = .quantity
            showToast("Đã quét: \(barcode) — Vui lòng nhập số lượng", color: .blue)
        }
    }
    
    private func formatQty(_ qty: Double) -> String {
        if qty.truncatingRemainder(dividingBy: 1) == 0 {
            return String(format: "%.0f", qty)
        }
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = 3
        return f.string(from: NSNumber(value: qty)) ?? String(format: "%.3f", qty)
    }
    
    private func startEditing(item: InventoryItem) {
        editingItem = item
        editBarcode = item.barcode
        editQuantity = item.formattedQuantity
        showEditDialog = true
    }
    
    private func saveEditedItem() {
        guard let item = editingItem else { return }
        let trimmed = editBarcode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        
        let qty = Double(editQuantity.replacingOccurrences(of: ",", with: ".")) ?? item.quantity
        _ = db.updateItem(stt: item.stt, barcode: trimmed, quantity: qty)
        showEditDialog = false
        loadData()
    }
    
    private func deleteItem(item: InventoryItem) {
        _ = db.deleteItem(stt: item.stt)
        loadData()
    }
    
    private func deleteAllData() {
        _ = db.clearAll()
        lastScannedCode = ""
        barcodeText = ""
        quantityText = isQty1Checked ? "1" : ""
        loadData()
    }
    
    private func handleShareData() {
        guard !items.isEmpty else {
            showNoDataAlert = true
            return
        }
        
        let content = db.exportToTextContent()
        guard !content.isEmpty else {
            showNoDataAlert = true
            return
        }
        
        let timestamp = Int(Date().timeIntervalSince1970)
        let fileName = "KiemKe_\(timestamp).txt"
        
        if let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            let docFileDated = documents.appendingPathComponent(fileName)
            try? content.write(to: docFileDated, atomically: true, encoding: .utf8)
        }
        
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        do {
            try content.write(to: tempURL, atomically: true, encoding: .utf8)
            ShareSheetPresenter.share(items: [tempURL])
        } catch {
            print("Lỗi tạo file chia sẻ: \(error)")
        }
    }
}

// Checkbox helper view
struct ToggleCheck: View {
    let title: String
    @Binding var isChecked: Bool
    
    var body: some View {
        Button(action: {
            isChecked.toggle()
        }) {
            HStack(spacing: 4) {
                Image(systemName: isChecked ? "checkmark.square.fill" : "square")
                    .foregroundColor(isChecked ? .blue : .gray)
                    .font(.system(size: 16))
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.primary)
            }
        }
        .buttonStyle(PlainButtonStyle())
    }
}
