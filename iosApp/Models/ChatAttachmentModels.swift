import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

// MARK: - CHAT PENDING ATTACHMENT (ĐỒNG BỘ AndroidPendingAttachment.kt TRÊN ANDROID)
/// Đại diện một tệp đang chờ upload trước khi gửi tin nhắn
public struct ChatPendingAttachment: Identifiable, Equatable {
    public var id = UUID()
    public var data: Data
    public var fileName: String
    public var fileSize: Int64
    /// "image" hoặc "file"
    public var type: String

    public init(data: Data, fileName: String, fileSize: Int64, type: String) {
        self.data = data
        self.fileName = fileName
        self.fileSize = fileSize
        self.type = type
    }

    public static func == (lhs: ChatPendingAttachment, rhs: ChatPendingAttachment) -> Bool {
        lhs.id == rhs.id
    }
}

// MARK: - CHAT IMAGE PICKER (PHPickerViewController wrapped for SwiftUI - iOS 14+)
/// Hỗ trợ chọn ảnh từ thư viện, tương thích đầy đủ với iOS 15+
public struct ChatImagePicker: UIViewControllerRepresentable {
    public var maxSelection: Int = 5
    public var onPick: ([UIImage]) -> Void

    public init(maxSelection: Int = 5, onPick: @escaping ([UIImage]) -> Void) {
        self.maxSelection = maxSelection
        self.onPick = onPick
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    public func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.selectionLimit = max(1, maxSelection)
        config.filter = .images
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    public func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    public class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let onPick: ([UIImage]) -> Void

        init(onPick: @escaping ([UIImage]) -> Void) {
            self.onPick = onPick
        }

        public func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            guard !results.isEmpty else { return }

            var loadedImages: [UIImage] = []
            let group = DispatchGroup()

            for result in results {
                if result.itemProvider.canLoadObject(ofClass: UIImage.self) {
                    group.enter()
                    result.itemProvider.loadObject(ofClass: UIImage.self) { object, _ in
                        defer { group.leave() }
                        if let img = object as? UIImage {
                            loadedImages.append(img)
                        }
                    }
                }
            }

            group.notify(queue: .main) {
                self.onPick(loadedImages)
            }
        }
    }
}

// MARK: - CHAT CAMERA PICKER (UIImagePickerController .camera wrapped for SwiftUI)
public struct ChatCameraPicker: UIViewControllerRepresentable {
    public var onCapture: (UIImage) -> Void

    public init(onCapture: @escaping (UIImage) -> Void) {
        self.onCapture = onCapture
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(onCapture: onCapture)
    }

    public func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.allowsEditing = false
        picker.delegate = context.coordinator
        return picker
    }

    public func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    public class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let onCapture: (UIImage) -> Void

        init(onCapture: @escaping (UIImage) -> Void) {
            self.onCapture = onCapture
        }

        public func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            picker.dismiss(animated: true)
            if let img = info[.originalImage] as? UIImage {
                onCapture(img)
            }
        }

        public func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            picker.dismiss(animated: true)
        }
    }
}

// MARK: - CHAT DOCUMENT PICKER (UIDocumentPickerViewController wrapped for SwiftUI)
/// Cho phép chọn bất kỳ loại tệp nào (PDF, Word, Excel, ZIP, APK, v.v.)
public struct ChatDocumentPicker: UIViewControllerRepresentable {
    public let onPick: ([URL]) -> Void

    public init(onPick: @escaping ([URL]) -> Void) {
        self.onPick = onPick
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    public func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.data, .item], asCopy: true)
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = true
        return picker
    }

    public func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    public class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: ([URL]) -> Void

        init(onPick: @escaping ([URL]) -> Void) {
            self.onPick = onPick
        }

        public func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls)
        }

        public func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {}
    }
}

// MARK: - ZOOMABLE FULLSCREEN IMAGE VIEW (PINCH-TO-ZOOM + PAN + DOUBLE-TAP + SWIPE-DOWN DISMISS)
public struct ZoomableFullscreenImageView: View {
    public let imageUrl: String?
    public let uiImage: UIImage?
    public let onDismiss: () -> Void

    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    public init(imageUrl: String? = nil, uiImage: UIImage? = nil, onDismiss: @escaping () -> Void) {
        self.imageUrl = imageUrl
        self.uiImage = uiImage
        self.onDismiss = onDismiss
    }

    private func clampedOffset(_ proposed: CGSize, in size: CGSize, scale: CGFloat) -> CGSize {
        guard scale > 1.0 else { return .zero }
        let maxX = (size.width * (scale - 1.0)) / 2.0
        let maxY = (size.height * (scale - 1.0)) / 2.0
        return CGSize(
            width: min(max(proposed.width, -maxX), maxX),
            height: min(max(proposed.height, -maxY), maxY)
        )
    }

    public var body: some View {
        let topSafe: CGFloat = {
            if let ws = UIApplication.shared.connectedScenes.first as? UIWindowScene,
               let win = ws.windows.first(where: { $0.isKeyWindow }) ?? ws.windows.first {
                return win.safeAreaInsets.top
            }
            return 52
        }()

        ZStack {
            Color.black.opacity(0.95)
                .ignoresSafeArea()
                .onTapGesture {
                    if scale <= 1.05 { onDismiss() }
                }

            GeometryReader { geo in
                ZStack {
                    if let localImg = uiImage {
                        zoomableContent(
                            Image(uiImage: localImg).resizable().scaledToFit(),
                            geoSize: geo.size
                        )
                    } else if let rawUrl = imageUrl, let url = URL(string: rawUrl) {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .empty:
                                ProgressView().tint(.white)
                            case .success(let image):
                                zoomableContent(
                                    image.resizable().scaledToFit(),
                                    geoSize: geo.size
                                )
                            case .failure:
                                VStack(spacing: 8) {
                                    Image(systemName: "exclamationmark.triangle")
                                        .font(.system(size: 40))
                                        .foregroundColor(.white)
                                    Text("Không thể tải hình ảnh")
                                        .foregroundColor(.white)
                                        .font(.system(size: 13))
                                }
                            @unknown default:
                                EmptyView()
                            }
                        }
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }

            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    if scale > 1.05 {
                        Text("\(Int(scale * 100))%")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.22))
                            .clipShape(Capsule())
                            .onTapGesture {
                                withAnimation(.spring()) {
                                    scale = 1.0
                                    lastScale = 1.0
                                    offset = .zero
                                    lastOffset = .zero
                                }
                            }
                    }
                    Spacer()
                    Button(action: onDismiss) {
                        HStack(spacing: 6) {
                            Image(systemName: "xmark")
                                .font(.system(size: 14, weight: .bold))
                            Text("Đóng")
                                .font(.system(size: 14, weight: .bold))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Color.white.opacity(0.22))
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(0.45), lineWidth: 1))
                    }
                    .contentShape(Rectangle())
                }
                .padding(.horizontal, 16)
                .padding(.top, max(topSafe, 48) + 8)

                Spacer()

                Text(scale > 1.05 ? "Chụm 2 ngón hoặc chạm đúp để thu nhỏ" : "Chụm 2 ngón / chạm đúp để phóng to • Vuốt xuống để đóng")
                    .font(.system(size: 12))
                    .foregroundColor(Color.white.opacity(0.7))
                    .padding(.bottom, 28)
            }
        }
    }

    @ViewBuilder
    private func zoomableContent<Content: View>(_ content: Content, geoSize: CGSize) -> some View {
        content
            .padding(.horizontal, 8)
            .scaleEffect(scale)
            .offset(offset)
            .onTapGesture(count: 2) {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                    if scale > 1.2 {
                        scale = 1.0
                        lastScale = 1.0
                        offset = .zero
                        lastOffset = .zero
                    } else {
                        scale = 2.5
                        lastScale = 2.5
                    }
                }
            }
            .gesture(
                MagnificationGesture()
                    .onChanged { value in
                        let nextScale = min(max(lastScale * value, 1.0), 5.0)
                        scale = nextScale
                        offset = clampedOffset(offset, in: geoSize, scale: nextScale)
                    }
                    .onEnded { _ in
                        if scale <= 1.05 {
                            withAnimation(.spring()) {
                                scale = 1.0
                                lastScale = 1.0
                                offset = .zero
                                lastOffset = .zero
                            }
                        } else {
                            lastScale = scale
                            lastOffset = offset
                        }
                    }
                    .simultaneously(
                        with: DragGesture(minimumDistance: 8)
                            .onChanged { value in
                                if scale > 1.05 {
                                    let proposed = CGSize(
                                        width: lastOffset.width + value.translation.width,
                                        height: lastOffset.height + value.translation.height
                                    )
                                    offset = clampedOffset(proposed, in: geoSize, scale: scale)
                                }
                            }
                            .onEnded { value in
                                if scale > 1.05 {
                                    lastOffset = offset
                                } else if value.translation.height > 70 {
                                    onDismiss()
                                }
                            }
                    )
            )
    }
}

// MARK: - CHAT CAMERA PICKER (UIImagePickerController wrapped for SwiftUI)
/// Mở Camera chụp ảnh sự cố trực tiếp (tự động fallback thư viện ảnh trên máy không có camera)
public struct ChatCameraPicker: UIViewControllerRepresentable {
    public var onCapture: (UIImage) -> Void

    public init(onCapture: @escaping (UIImage) -> Void) {
        self.onCapture = onCapture
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(onCapture: onCapture)
    }

    public func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    public func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    public class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let onCapture: (UIImage) -> Void

        init(onCapture: @escaping (UIImage) -> Void) {
            self.onCapture = onCapture
        }

        public func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            picker.dismiss(animated: true)
            if let img = info[.originalImage] as? UIImage {
                onCapture(img)
            }
        }

        public func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            picker.dismiss(animated: true)
        }
    }
}
