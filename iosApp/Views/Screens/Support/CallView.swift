import SwiftUI
import WebRTC

private struct RtcVideoView: UIViewRepresentable {
    let track: RTCVideoTrack?
    var mirror: Bool = false
    var contentMode: UIView.ContentMode = .scaleAspectFit

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> RTCMTLVideoView {
        let view = RTCMTLVideoView(frame: .zero)
        view.videoContentMode = contentMode
        view.clipsToBounds = true
        return view
    }

    func updateUIView(_ uiView: RTCMTLVideoView, context: Context) {
        uiView.videoContentMode = contentMode
        uiView.transform = mirror ? CGAffineTransform(scaleX: -1, y: 1) : .identity
        if context.coordinator.attachedTrack !== track {
            context.coordinator.attachedTrack?.remove(uiView)
            track?.add(uiView)
            context.coordinator.attachedTrack = track
        }
    }

    static func dismantleUIView(_ uiView: RTCMTLVideoView, coordinator: Coordinator) {
        coordinator.attachedTrack?.remove(uiView)
        coordinator.attachedTrack = nil
    }

    final class Coordinator {
        var attachedTrack: RTCVideoTrack?
    }
}

public struct CallView: View {
    @ObservedObject var callManager = WebRtcCallManager.shared
    @Environment(\.presentationMode) var presentationMode
    
    @State private var callDurationSeconds: Int = 0
    @State private var timerSubscription: Timer? = nil
    @State private var isPulsing: Bool = false
    @State private var swapVideoFeeds: Bool = false
    @State private var hideControlsOverlay: Bool = false
    @State private var fillMainVideo: Bool = true
    
    public init() {}
    
    public var body: some View {
        let hasRemoteVideo = callManager.isRemoteVideoOn && callManager.remoteVideoTrack != nil
        let hasLocalVideo = callManager.isVideoEnabled && callManager.localVideoTrack != nil
        let hasAnyVideo = hasRemoteVideo || hasLocalVideo
        let showLocalAsMain = hasLocalVideo && (!hasRemoteVideo || swapVideoFeeds)
        let showControls = !hasAnyVideo || !hideControlsOverlay
        let mainTrack: RTCVideoTrack? = showLocalAsMain ? callManager.localVideoTrack : (hasRemoteVideo ? callManager.remoteVideoTrack : nil)
        let mainMirror: Bool = showLocalAsMain ? callManager.isFrontCamera : false
        let pipTrack: RTCVideoTrack? = (hasRemoteVideo && hasLocalVideo) ? (showLocalAsMain ? callManager.remoteVideoTrack : callManager.localVideoTrack) : nil
        let pipMirror: Bool = (hasRemoteVideo && hasLocalVideo) ? (showLocalAsMain ? false : callManager.isFrontCamera) : false
        let compactButtons = callManager.callState == .connected && callManager.isVideoEnabled
        let sideBtnSize: CGFloat = compactButtons ? 52 : 62
        let endBtnSize: CGFloat = compactButtons ? 64 : 74
        let btnSpacing: CGFloat = compactButtons ? 10 : 18

        return ZStack {
            // Nền gradient tối chuẩn đàm thoại
            LinearGradient(
                colors: [Color(hex: "#0F172A"), Color(hex: "#1E293B"), Color(hex: "#090D16")],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
            
            // Video chính toàn màn hình (ưu tiên video đối phương; nếu chỉ mình bật cam hoặc bấm hoán đổi PiP thì phóng to camera của mình)
            if hasAnyVideo, let activeMainTrack = mainTrack {
                RtcVideoView(
                    track: activeMainTrack,
                    mirror: mainMirror,
                    contentMode: fillMainVideo ? .scaleAspectFill : .scaleAspectFit
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        hideControlsOverlay.toggle()
                    }
                }
            }
            
            // Lớp phủ gradient nhẹ trên/dưới để chữ & nút luôn dễ đọc trên nền video
            if hasAnyVideo && showControls {
                VStack {
                    LinearGradient(colors: [Color.black.opacity(0.65), Color.clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 150)
                    Spacer()
                    LinearGradient(colors: [Color.clear, Color.black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 180)
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }
            
            // Khung PiP camera phụ ở góc trên phải (chỉ hiện khi cả 2 bên cùng bật cam; chạm để hoán đổi toàn màn hình)
            if let activePipTrack = pipTrack {
                VStack {
                    HStack {
                        Spacer()
                        ZStack(alignment: .bottomTrailing) {
                            RtcVideoView(track: activePipTrack, mirror: pipMirror, contentMode: .scaleAspectFill)
                                .frame(width: 102, height: 144)
                                .background(Color.black)
                                .cornerRadius(16)
                                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(hex: "#34D399"), lineWidth: 2))
                                .shadow(color: Color.black.opacity(0.45), radius: 8, x: 0, y: 4)
                            Image(systemName: "arrow.left.arrow.right")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.white)
                                .padding(5)
                                .background(Color.black.opacity(0.55))
                                .clipShape(Circle())
                                .padding(6)
                        }
                        .onTapGesture {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                swapVideoFeeds.toggle()
                            }
                        }
                        .padding(.top, showControls ? 116 : 56)
                        .padding(.trailing, 14)
                    }
                    Spacer()
                }
            }
            
            VStack(spacing: hasAnyVideo ? 16 : 32) {
                if showControls {
                    // Tiêu đề & thời lượng cuộc gọi
                    if hasAnyVideo {
                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(callManager.remoteUserName.isEmpty ? "HelpDesk IT" : callManager.remoteUserName)
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundColor(.white)
                                    .lineLimit(1)
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(statusIndicatorColor)
                                        .frame(width: 8, height: 8)
                                    Text(statusDisplayTitle)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(statusIndicatorColor)
                                }
                            }
                            Spacer()
                            Button(action: {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    fillMainVideo.toggle()
                                }
                            }) {
                                HStack(spacing: 4) {
                                    Image(systemName: fillMainVideo ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                                        .font(.system(size: 11, weight: .bold))
                                    Text(fillMainVideo ? "Vừa khung" : "Tràn viền")
                                        .font(.system(size: 11, weight: .semibold))
                                }
                                .foregroundColor(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.black.opacity(0.45))
                                .clipShape(Capsule())
                                .overlay(Capsule().stroke(Color.white.opacity(0.25), lineWidth: 1))
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 52)
                    } else {
                        Spacer()
                        VStack(spacing: 12) {
                            Text(callManager.remoteUserName.isEmpty ? "HelpDesk IT" : callManager.remoteUserName)
                                .font(.system(size: 28, weight: .bold))
                                .foregroundColor(.white)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 24)
                            
                            if !callManager.remoteUserEmail.isEmpty {
                                Text(callManager.remoteUserEmail)
                                    .font(.system(size: 14))
                                    .foregroundColor(.white.opacity(0.6))
                            }
                            
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(statusIndicatorColor)
                                    .frame(width: 10, height: 10)
                                
                                Text(statusDisplayTitle)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(statusIndicatorColor)
                            }
                            .padding(.top, 4)
                        }
                    }
                }
                
                Spacer()
                
                // Avatar đàm thoại với vòng sóng âm (chỉ hiện khi cả 2 bên đều tắt camera)
                if !hasAnyVideo {
                    ZStack {
                        if callManager.callState != .connected {
                            Circle()
                                .stroke(Color.blue.opacity(0.3), lineWidth: 3)
                                .frame(width: 160, height: 160)
                                .scaleEffect(isPulsing ? 1.25 : 0.95)
                                .opacity(isPulsing ? 0.0 : 0.8)
                                .animation(isPulsing ? .easeInOut(duration: 1.0).repeatForever(autoreverses: true) : nil, value: isPulsing)
                        }
                        
                        UserAvatarView(
                            avatarUrl: nil,
                            size: 120,
                            borderColor: callManager.callState == .connected ? Color(hex: "#34D399") : Color.white.opacity(0.85),
                            borderWidth: 3
                        )
                        .shadow(color: (callManager.callState == .connected ? Color.green : Color.blue).opacity(0.5), radius: 16)
                    }
                    .onAppear { isPulsing = true }
                    .onDisappear { isPulsing = false }
                    Spacer()
                }
                
                // Thông báo lỗi Camera (nếu đầu bên kia chỉ âm thanh / chưa bật quyền / lỗi phần cứng)
                if let camErr = callManager.cameraErrorMessage, !camErr.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "video.slash.fill")
                            .font(.system(size: 13))
                            .foregroundColor(Color(hex: "#FBBF24"))
                        Text(camErr)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(.white)
                            .multilineTextAlignment(.leading)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.black.opacity(0.75))
                    .cornerRadius(12)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(hex: "#FBBF24").opacity(0.5), lineWidth: 1))
                    .padding(.horizontal, 16)
                }

                // Bảng nút điều khiển: Mute, Camera, Cúp máy, Lật cam, Speaker (tự co gọn vừa khít 5 nút trên iPhone)
                if showControls {
                    HStack(spacing: btnSpacing) {
                        // Nút Mute Micro
                        VStack(spacing: 6) {
                            Button(action: {
                                callManager.toggleMute()
                            }) {
                                Circle()
                                    .fill(callManager.isMuted ? Color.white : Color.white.opacity(0.22))
                                    .frame(width: sideBtnSize, height: sideBtnSize)
                                    .overlay(
                                        Image(systemName: callManager.isMuted ? "mic.slash.fill" : "mic.fill")
                                            .font(compactButtons ? .body : .title2)
                                            .foregroundColor(callManager.isMuted ? .black : .white)
                                    )
                            }
                            Text(callManager.isMuted ? "Bật mic" : "Tắt mic")
                                .font(.system(size: compactButtons ? 11 : 12.5, weight: .medium))
                                .foregroundColor(.white.opacity(0.9))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                        
                        // Nút Bật / Tắt Camera
                        if callManager.callState == .connected {
                            VStack(spacing: 6) {
                                Button(action: {
                                    callManager.toggleVideo()
                                }) {
                                    Circle()
                                        .fill(callManager.isVideoEnabled ? Color(hex: "#10B981") : Color.white.opacity(0.22))
                                        .frame(width: sideBtnSize, height: sideBtnSize)
                                        .overlay(
                                            Image(systemName: callManager.isVideoEnabled ? "video.fill" : "video.slash.fill")
                                                .font(compactButtons ? .body : .title3)
                                                .foregroundColor(.white)
                                        )
                                }
                                Text(callManager.isVideoEnabled ? "Tắt cam" : "Camera")
                                    .font(.system(size: compactButtons ? 11 : 12, weight: .medium))
                                    .foregroundColor(.white.opacity(0.9))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                            .frame(maxWidth: .infinity)
                        }

                        // Nút Kết thúc cuộc gọi (Đỏ)
                        VStack(spacing: 6) {
                            Button(action: {
                                callManager.endCall()
                                callManager.isCallPresented = false
                                IncomingCallManager.shared.isCallPresented = false
                                presentationMode.wrappedValue.dismiss()
                            }) {
                                Circle()
                                    .fill(Color.red)
                                    .frame(width: endBtnSize, height: endBtnSize)
                                    .shadow(color: Color.red.opacity(0.5), radius: 10, x: 0, y: 4)
                                    .overlay(
                                        Image(systemName: "phone.down.fill")
                                            .font(compactButtons ? .title2 : .title)
                                            .foregroundColor(.white)
                                    )
                            }
                            Text("Kết thúc")
                                .font(.system(size: compactButtons ? 11 : 12.5, weight: .bold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                        
                        // Nút Lật Camera (khi đang bật cam)
                        if callManager.isVideoEnabled {
                            VStack(spacing: 6) {
                                Button(action: {
                                    callManager.switchCamera()
                                }) {
                                    Circle()
                                        .fill(Color.white.opacity(0.22))
                                        .frame(width: sideBtnSize, height: sideBtnSize)
                                        .overlay(
                                            Image(systemName: "arrow.triangle.2.circlepath.camera.fill")
                                                .font(compactButtons ? .body : .title3)
                                                .foregroundColor(.white)
                                        )
                                }
                                Text("Lật cam")
                                    .font(.system(size: compactButtons ? 11 : 12, weight: .medium))
                                    .foregroundColor(.white.opacity(0.9))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                            .frame(maxWidth: .infinity)
                        }

                        // Nút Bật / Tắt Loa ngoài
                        VStack(spacing: 6) {
                            Button(action: {
                                callManager.toggleSpeaker()
                            }) {
                                Circle()
                                    .fill(callManager.isSpeakerOn ? Color.white : Color.white.opacity(0.22))
                                    .frame(width: sideBtnSize, height: sideBtnSize)
                                    .overlay(
                                        Image(systemName: callManager.isSpeakerOn ? "speaker.wave.3.fill" : "speaker.wave.1.fill")
                                            .font(compactButtons ? .body : .title2)
                                            .foregroundColor(callManager.isSpeakerOn ? .black : .white)
                                    )
                            }
                            Text(callManager.isSpeakerOn ? "Loa ngoài" : "Loa trong")
                                .font(.system(size: compactButtons ? 11 : 12.5, weight: .medium))
                                .foregroundColor(.white.opacity(0.9))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 36)
                    .buttonStyle(.plain)
                }
            }
        }
        .onAppear {
            IncomingCallManager.shared.stopRinging()
            if callManager.callState == .connected {
                startTimer()
            }
        }
        .onDisappear {
            IncomingCallManager.shared.stopRinging()
            timerSubscription?.invalidate()
            timerSubscription = nil
        }
        .onReceive(callManager.$callState) { state in
            if state == .connected {
                IncomingCallManager.shared.stopRinging()
                startTimer()
            } else if state == .ended {
                IncomingCallManager.shared.stopRinging()
                timerSubscription?.invalidate()
                timerSubscription = nil
                callManager.isCallPresented = false
                IncomingCallManager.shared.isCallPresented = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    presentationMode.wrappedValue.dismiss()
                }
            }
        }
    }
    
    private func startTimer() {
        guard timerSubscription == nil else { return }
        callDurationSeconds = 0
        timerSubscription = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
            callDurationSeconds += 1
        }
    }
    
    private var formattedDuration: String {
        let mins = callDurationSeconds / 60
        let secs = callDurationSeconds % 60
        return String(format: "%02d:%02d", mins, secs)
    }
    
    private var statusDisplayTitle: String {
        switch callManager.callState {
        case .calling:
            return "Đang gọi..."
        case .incoming:
            return "Cuộc gọi đến..."
        case .connected:
            return "Đang đàm thoại (\(formattedDuration))"
        case .ended:
            return "Cuộc gọi đã kết thúc"
        case .idle:
            return ""
        }
    }
    
    private var statusIndicatorColor: Color {
        switch callManager.callState {
        case .connected:
            return Color.green
        case .calling, .incoming:
            return Color(hex: "#38BDF8")
        case .ended:
            return Color(hex: "#F87171")
        case .idle:
            return Color.gray
        }
    }
}
