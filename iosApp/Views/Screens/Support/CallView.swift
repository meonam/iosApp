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
    
    public init() {}
    
    public var body: some View {
        ZStack {
            // Nền gradient tối chuẩn đàm thoại
            LinearGradient(
                colors: [Color(hex: "#0F172A"), Color(hex: "#1E293B"), Color(hex: "#090D16")],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
            
            // Nền video toàn màn hình từ đối phương
            if callManager.isRemoteVideoOn, let rTrack = callManager.remoteVideoTrack {
                RtcVideoView(track: rTrack, mirror: false, contentMode: .scaleAspectFit)
                    .background(Color.black)
                    .ignoresSafeArea()
            }
            
            // Khung PiP camera của bản thân ở góc trên phải
            if callManager.isVideoEnabled, let lTrack = callManager.localVideoTrack {
                VStack {
                    HStack {
                        Spacer()
                        RtcVideoView(track: lTrack, mirror: callManager.isFrontCamera, contentMode: .scaleAspectFill)
                            .frame(width: 108, height: 152)
                            .background(Color.black)
                            .cornerRadius(16)
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(hex: "#34D399"), lineWidth: 2))
                            .padding(.top, 56)
                            .padding(.trailing, 16)
                    }
                    Spacer()
                }
            }
            
            VStack(spacing: 36) {
                Spacer()
                
                // Tiêu đề & thời lượng cuộc gọi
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
                
                Spacer()
                
                // Avatar đàm thoại với vòng sóng âm (ẩn khi đang xem video từ đối phương)
                if !callManager.isRemoteVideoOn {
                ZStack {
                    if callManager.callState != .connected {
                        Circle()
                            .stroke(Color.blue.opacity(0.3), lineWidth: 3)
                            .frame(width: 160, height: 160)
                            .scaleEffect(isPulsing ? 1.25 : 0.95)
                            .opacity(isPulsing ? 0.0 : 0.8)
                    }
                    
                    UserAvatarView(
                        avatarUrl: nil,
                        size: 120,
                        borderColor: callManager.callState == .connected ? Color(hex: "#34D399") : Color.white.opacity(0.85),
                        borderWidth: 3
                    )
                    .shadow(color: (callManager.callState == .connected ? Color.green : Color.blue).opacity(0.5), radius: 16)
                }
                .onAppear {
                    withAnimation(Animation.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                        isPulsing = true
                    }
                }
                }
                
                Spacer()
                
                // Bảng nút điều khiển: Mute, Camera, Cúp máy, Lật cam, Speaker
                HStack(spacing: 18) {
                    // Nút Mute Micro
                    VStack(spacing: 8) {
                        Button(action: {
                            callManager.toggleMute()
                        }) {
                            Circle()
                                .fill(callManager.isMuted ? Color.white : Color.white.opacity(0.2))
                                .frame(width: 68, height: 68)
                                .overlay(
                                    Image(systemName: callManager.isMuted ? "mic.slash.fill" : "mic.fill")
                                        .font(.title2)
                                        .foregroundColor(callManager.isMuted ? .black : .white)
                                )
                        }
                        Text(callManager.isMuted ? "Đã tắt mic" : "Tắt mic")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.white.opacity(0.8))
                    }
                    
                    // Nút Bật / Tắt Camera
                    if callManager.callState == .connected {
                        VStack(spacing: 8) {
                            Button(action: {
                                callManager.toggleVideo()
                            }) {
                                Circle()
                                    .fill(callManager.isVideoEnabled ? Color(hex: "#10B981") : Color.white.opacity(0.2))
                                    .frame(width: 60, height: 60)
                                    .overlay(
                                        Image(systemName: callManager.isVideoEnabled ? "video.fill" : "video.slash.fill")
                                            .font(.title3)
                                            .foregroundColor(.white)
                                    )
                            }
                            Text(callManager.isVideoEnabled ? "Tắt cam" : "Camera")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.white.opacity(0.85))
                        }
                    }

                    // Nút Kết thúc cuộc gọi (Đỏ)
                    VStack(spacing: 8) {
                        Button(action: {
                            callManager.endCall()
                            callManager.isCallPresented = false
                            IncomingCallManager.shared.isCallPresented = false
                            presentationMode.wrappedValue.dismiss()
                        }) {
                            Circle()
                                .fill(Color.red)
                                .frame(width: 76, height: 76)
                                .shadow(color: Color.red.opacity(0.5), radius: 10, x: 0, y: 4)
                                .overlay(
                                    Image(systemName: "phone.down.fill")
                                        .font(.title)
                                        .foregroundColor(.white)
                                        )
                        }
                        Text("Kết thúc")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                    }
                    
                    // Nút Lật Camera (khi đang bật cam)
                    if callManager.isVideoEnabled {
                        VStack(spacing: 8) {
                            Button(action: {
                                callManager.switchCamera()
                            }) {
                                Circle()
                                    .fill(Color.white.opacity(0.2))
                                    .frame(width: 60, height: 60)
                                    .overlay(
                                        Image(systemName: "arrow.triangle.2.circlepath.camera.fill")
                                            .font(.title3)
                                            .foregroundColor(.white)
                                    )
                            }
                            Text("Lật cam")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.white.opacity(0.85))
                        }
                    }

                    // Nút Bật / Tắt Loa ngoài
                    VStack(spacing: 8) {
                        Button(action: {
                            callManager.toggleSpeaker()
                        }) {
                            Circle()
                                .fill(callManager.isSpeakerOn ? Color.white : Color.white.opacity(0.2))
                                .frame(width: 68, height: 68)
                                .overlay(
                                    Image(systemName: callManager.isSpeakerOn ? "speaker.wave.3.fill" : "speaker.wave.1.fill")
                                        .font(.title2)
                                        .foregroundColor(callManager.isSpeakerOn ? .black : .white)
                                )
                        }
                        Text(callManager.isSpeakerOn ? "Loa ngoài" : "Loa trong")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.white.opacity(0.8))
                    }
                }
                .padding(.bottom, 50)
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
