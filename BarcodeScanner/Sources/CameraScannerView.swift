import SwiftUI
import AVFoundation
import AudioToolbox
import UIKit

public extension Notification.Name {
    static let barcodeSettingsDidChange = Notification.Name("BarcodeSettingsDidChange")
}

public struct CameraScannerView: UIViewControllerRepresentable {
    public var onBarcodeScanned: (String) -> Void
    public var isTorchOn: Bool
    public var allowAllTypes: Bool
    
    public init(isTorchOn: Bool = false, allowAllTypes: Bool = false, onBarcodeScanned: @escaping (String) -> Void) {
        self.isTorchOn = isTorchOn
        self.allowAllTypes = allowAllTypes
        self.onBarcodeScanned = onBarcodeScanned
    }
    
    public func makeUIViewController(context: Context) -> ScannerViewController {
        let controller = ScannerViewController()
        controller.allowAllTypes = allowAllTypes
        controller.delegate = context.coordinator
        return controller
    }
    
    public func updateUIViewController(_ uiViewController: ScannerViewController, context: Context) {
        uiViewController.allowAllTypes = allowAllTypes
        uiViewController.setTorch(on: isTorchOn)
        uiViewController.refreshMetadataObjectTypes()
    }
    
    public func makeCoordinator() -> Coordinator {
        Coordinator(onBarcodeScanned: onBarcodeScanned)
    }
    
    public class Coordinator: NSObject, ScannerViewControllerDelegate {
        let onBarcodeScanned: (String) -> Void
        private var lastScannedCode = ""
        private var lastScannedTime: Date = Date.distantPast
        
        init(onBarcodeScanned: @escaping (String) -> Void) {
            self.onBarcodeScanned = onBarcodeScanned
        }
        
        public func didScanBarcode(code: String) {
            // Chống quét trùng lặp trong vòng 1.2 giây
            let now = Date()
            if code == lastScannedCode && now.timeIntervalSince(lastScannedTime) < 1.2 {
                return
            }
            lastScannedCode = code
            lastScannedTime = now
            
            let defaults = UserDefaults.standard
            let enableVibrate = defaults.object(forKey: "pref_vibrate") as? Bool ?? true
            let enableBeep = defaults.object(forKey: "pref_beep") as? Bool ?? true
            
            if enableVibrate {
                let generator = UIImpactFeedbackGenerator(style: .medium)
                generator.impactOccurred()
            }
            if enableBeep {
                AudioServicesPlaySystemSound(1057) // Mã âm thanh Beep chuẩn iOS
            }
            
            DispatchQueue.main.async {
                self.onBarcodeScanned(code)
            }
        }
    }
}

public protocol ScannerViewControllerDelegate: AnyObject {
    func didScanBarcode(code: String)
}

public class ScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    public weak var delegate: ScannerViewControllerDelegate?
    public var allowAllTypes: Bool = false
    
    private var captureSession: AVCaptureSession?
    private var metadataOutput: AVCaptureMetadataOutput?
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var permissionNoticeView: UIView?
    
    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSettingsChanged),
            name: .barcodeSettingsDidChange,
            object: nil
        )
        checkCameraPermissionAndSetup()
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self)
    }
    
    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshMetadataObjectTypes()
        startSessionIfPossible()
    }
    
    public override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stopSessionIfRunning()
    }
    
    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
        permissionNoticeView?.frame = view.bounds
    }
    
    @objc private func handleSettingsChanged() {
        DispatchQueue.main.async { [weak self] in
            self?.refreshMetadataObjectTypes()
        }
    }
    
    private static func boolPref(_ key: String, defaultValue: Bool) -> Bool {
        if let val = UserDefaults.standard.object(forKey: key) as? Bool {
            return val
        }
        return defaultValue
    }
    
    private func buildDesiredMetadataTypes() -> [AVMetadataObject.ObjectType] {
        if allowAllTypes {
            return [.qr, .ean13, .ean8, .upce, .code128, .code39, .code93, .itf14, .interleaved2of5, .pdf417, .aztec, .dataMatrix]
        }
        
        let ean13 = Self.boolPref("pref_ean13", defaultValue: true)
        let ean8 = Self.boolPref("pref_ean8", defaultValue: true)
        let upca = Self.boolPref("pref_upca", defaultValue: true)
        let code128 = Self.boolPref("pref_code128", defaultValue: false)
        let code39 = Self.boolPref("pref_code39", defaultValue: true)
        let qrcode = Self.boolPref("pref_qrcode", defaultValue: false)
        
        var types: [AVMetadataObject.ObjectType] = []
        if ean13 || upca { types.append(.ean13) }
        if ean8 { types.append(.ean8) }
        if upca { types.append(.upce) }
        if code128 { types.append(.code128) }
        if code39 { types.append(.code39) }
        if qrcode { types.append(.qr) }
        
        // Nếu người dùng lỡ tắt hết thì mặc định giữ EAN-13 để không bị đứng
        if types.isEmpty {
            types.append(.ean13)
        }
        return types
    }
    
    public func refreshMetadataObjectTypes() {
        guard let output = metadataOutput else { return }
        let desired = buildDesiredMetadataTypes()
        let available = output.availableMetadataObjectTypes
        let filtered = desired.filter { available.contains($0) }
        if output.metadataObjectTypes != filtered {
            output.metadataObjectTypes = filtered
        }
    }
    
    // MARK: - Kiểm tra quyền Camera & Khởi tạo
    
    private func checkCameraPermissionAndSetup() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            setupCamera()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted {
                        self?.setupCamera()
                    } else {
                        self?.showPermissionNotice(isDenied: true)
                    }
                }
            }
        case .denied, .restricted:
            showPermissionNotice(isDenied: true)
        @unknown default:
            showPermissionNotice(isDenied: true)
        }
    }
    
    private func setupCamera() {
        permissionNoticeView?.removeFromSuperview()
        permissionNoticeView = nil
        
        guard let device = AVCaptureDevice.default(for: .video) else {
            showPermissionNotice(isDenied: false, customMessage: "Máy ảo / Simulator không có camera phần cứng.\nVui lòng nhập mã thủ công trên giao diện.")
            return
        }
        
        let session = AVCaptureSession()
        session.sessionPreset = .high
        
        guard let input = try? AVCaptureDeviceInput(device: device) else {
            showPermissionNotice(isDenied: true)
            return
        }
        
        if session.canAddInput(input) {
            session.addInput(input)
        }
        
        let output = AVCaptureMetadataOutput()
        if session.canAddOutput(output) {
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: DispatchQueue.main)
            self.metadataOutput = output
            refreshMetadataObjectTypes()
        }
        
        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        preview.frame = view.bounds
        view.layer.addSublayer(preview)
        
        self.previewLayer = preview
        self.captureSession = session
        
        DispatchQueue.global(qos: .userInitiated).async {
            session.startRunning()
        }
    }
    
    private func startSessionIfPossible() {
        guard let session = captureSession, !session.isRunning else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            session.startRunning()
        }
    }
    
    private func stopSessionIfRunning() {
        guard let session = captureSession, session.isRunning else { return }
        session.stopRunning()
    }
    
    public func setTorch(on: Bool) {
        guard let device = AVCaptureDevice.default(for: .video), device.hasTorch else { return }
        do {
            try device.lockForConfiguration()
            device.torchMode = on ? .on : .off
            device.unlockForConfiguration()
        } catch {
            print("Lỗi bật/tắt đèn Flash: \(error)")
        }
    }
    
    // MARK: - AVCaptureMetadataOutputObjectsDelegate
    
    public func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard let first = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              var code = first.stringValue, !code.isEmpty else { return }
        
        if !allowAllTypes {
            let ean13 = Self.boolPref("pref_ean13", defaultValue: true)
            let upca = Self.boolPref("pref_upca", defaultValue: true)
            let qrcode = Self.boolPref("pref_qrcode", defaultValue: false)
            
            if first.type == .qr && !qrcode {
                return
            }
            if first.type == .ean13 && !ean13 && upca {
                // Trên iOS, UPC-A được trả về dạng EAN-13 có số 0 ở đầu
                if code.count == 13 && code.hasPrefix("0") {
                    code = String(code.dropFirst())
                } else {
                    return
                }
            }
        }
        
        delegate?.didScanBarcode(code: code)
    }
    
    // MARK: - Giao diện thông báo khi chưa có quyền Camera hoặc Máy ảo
    
    private func showPermissionNotice(isDenied: Bool, customMessage: String? = nil) {
        permissionNoticeView?.removeFromSuperview()
        
        let container = UIView(frame: view.bounds)
        container.backgroundColor = UIColor(red: 0.1, green: 0.1, blue: 0.12, alpha: 1.0)
        
        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)
        
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -24)
        ])
        
        let iconView = UIImageView()
        iconView.image = UIImage(systemName: isDenied ? "camera.badge.ellipsis" : "camera.metering.unknown")
        iconView.tintColor = .systemOrange
        iconView.contentMode = .scaleAspectFit
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.heightAnchor.constraint(equalToConstant: 50).isActive = true
        iconView.widthAnchor.constraint(equalToConstant: 50).isActive = true
        stack.addArrangedSubview(iconView)
        
        let label = UILabel()
        label.text = customMessage ?? "Ứng dụng cần quyền Camera để quét mã vạch và QR UID máy tính.\nVui lòng cấp quyền trong Cài đặt của máy."
        label.textColor = .white
        label.font = UIFont.systemFont(ofSize: 14, weight: .medium)
        label.textAlignment = .center
        label.numberOfLines = 0
        stack.addArrangedSubview(label)
        
        if isDenied {
            let btn = UIButton(type: .system)
            btn.setTitle("Mở Cài đặt hệ thống", for: .normal)
            btn.titleLabel?.font = UIFont.systemFont(ofSize: 14, weight: .bold)
            btn.setTitleColor(.white, for: .normal)
            btn.backgroundColor = .systemBlue
            btn.layer.cornerRadius = 8
            btn.contentEdgeInsets = UIEdgeInsets(top: 8, left: 16, bottom: 8, right: 16)
            btn.addTarget(self, action: #selector(openSettings), for: .touchUpInside)
            stack.addArrangedSubview(btn)
        }
        
        view.addSubview(container)
        self.permissionNoticeView = container
    }
    
    @objc private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
