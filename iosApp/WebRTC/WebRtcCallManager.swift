import Foundation
import WebRTC
import Combine
import SwiftUI
import AVFoundation
import CoreMedia
import CoreVideo

public enum CallState {
    case idle
    case calling
    case incoming
    case connected
    case ended
}

public class WebRtcCallManager: NSObject, ObservableObject {
    public static let shared = WebRtcCallManager()
    
    @Published public var callState: CallState = .idle
    @Published public var isMuted: Bool = false
    @Published public var isSpeakerOn: Bool = true
    @Published public var isVideoEnabled: Bool = false
    @Published public var isRemoteVideoOn: Bool = false
    @Published public var isFrontCamera: Bool = true
    @Published public var localVideoTrack: RTCVideoTrack? = nil
    @Published public var remoteVideoTrack: RTCVideoTrack? = nil
    @Published public var remoteUserName: String = ""
    @Published public var remoteUserEmail: String = ""
    @Published public var currentCallId: String? = nil
    @Published public var isCallPresented: Bool = false
    @Published public var cameraErrorMessage: String? = nil
    
    private var peerConnectionFactory: RTCPeerConnectionFactory!
    private var peerConnection: RTCPeerConnection?
    private var localAudioTrack: RTCAudioTrack?
    private var remoteAudioTrack: RTCAudioTrack?
    private var videoTransceiver: RTCRtpTransceiver?
    private var videoCapturer: RTCCameraVideoCapturer?
    private var localVideoSource: RTCVideoSource?
    
    // Mặc định nạp sẵn STUN/TURN nội bộ Saigon Co.op (và tự đồng bộ từ /api/webrtc/config)
    private var iceServers: [RTCIceServer] = [
        RTCIceServer(urlStrings: [
            ServerConfig.stunServer
        ]),
        RTCIceServer(
            urlStrings: [
                "turn:\(ServerConfig.turnHost):3478?transport=udp",
                "turn:\(ServerConfig.turnHost):3478?transport=tcp"
            ],
            username: ServerConfig.turnUsername,
            credential: ServerConfig.turnPassword
        )
    ]
    
    public var companyId: String = "SGCOOP"
    public var idToken: String = ""
    private let documentsBaseUrl = ServerConfig.documentsBaseUrl
    
    private var signalingTimer: AnyCancellable?
    private var isCaller: Bool = false
    private var isCallKitActive: Bool = false
    private var processedCandidateIds: Set<String> = []
    private var pendingRemoteCandidates: [RTCIceCandidate] = []
    private let rtcAudioQueue = DispatchQueue(label: "com.saigoncoop.qltb.rtcAudio", qos: .userInitiated)
    private let rtcInitLock = NSLock()
    private var isRtcInitialized = false
    
    private override init() {
        super.init()
        rtcAudioQueue.async { [weak self] in
            self?.initWebRTC()
        }
    }
    
    private func initWebRTC() {
        rtcInitLock.lock()
        if isRtcInitialized {
            rtcInitLock.unlock()
            return
        }
        isRtcInitialized = true
        // 1. Khởi tạo SSL cho WebRTC ngoài Main Thread
        RTCInitializeSSL()
        
        let videoEncoderFactory = RTCDefaultVideoEncoderFactory()
        let videoDecoderFactory = RTCDefaultVideoDecoderFactory()
        peerConnectionFactory = RTCPeerConnectionFactory(encoderFactory: videoEncoderFactory, decoderFactory: videoDecoderFactory)
        rtcInitLock.unlock()
        
        // 2. Tải TURN động từ Metered API
        fetchIceServers()
    }
    
    private func fetchIceServers() {
        guard let url = URL(string: "\(ServerConfig.serverBaseUrl)/api/webrtc/config") else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let self = self, let data = data else { return }
            do {
                if let dict = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
                   let json = dict["iceServers"] as? [[String: Any]] {
                    var servers: [RTCIceServer] = []
                    for item in json {
                        let username = item["username"] as? String ?? ""
                        let credential = item["credential"] as? String ?? ""
                        if let urls = item["urls"] as? String {
                            servers.append(RTCIceServer(urlStrings: [urls], username: username, credential: credential))
                        } else if let urlsArray = item["urls"] as? [String] {
                            servers.append(RTCIceServer(urlStrings: urlsArray, username: username, credential: credential))
                        }
                    }
                    if !servers.isEmpty {
                        DispatchQueue.main.async {
                            self.iceServers = servers
                            print("[WebRtcCallManager] Loaded \(servers.count) ICE servers from Google Cloud VM")
                        }
                    }
                }
            } catch {
                print("[WebRtcCallManager] Using fallback ICE servers: \(error)")
            }
        }.resume()
    }
    
    // MARK: - AUDIO SESSION CONFIGURATION (NGOÀI MAIN THREAD ĐỂ TRÁNH TREO XPC MEDIASERVERD)
    private func configureAudioForCall() {
        let callKitActive = self.isCallKitActive
        DispatchQueue.main.async { self.isSpeakerOn = true }
        rtcAudioQueue.async {
            let rtcAudioSession = RTCAudioSession.sharedInstance()
            rtcAudioSession.lockForConfiguration()
            do {
                try rtcAudioSession.setCategory(
                    .playAndRecord,
                    with: [.allowBluetooth, .defaultToSpeaker]
                )
                try rtcAudioSession.setMode(.voiceChat)
                if !callKitActive {
                    rtcAudioSession.useManualAudio = false
                    try rtcAudioSession.setActive(true)
                }
                print("[WebRtcCallManager] RTCAudioSession configured for voice chat (callKit=\(callKitActive))")
            } catch {
                print("[WebRtcCallManager] RTCAudioSession error: \(error)")
            }
            rtcAudioSession.unlockForConfiguration()
        }
    }

    private func resetAudioSession() {
        let callKitActive = self.isCallKitActive
        rtcAudioQueue.async {
            let rtcAudioSession = RTCAudioSession.sharedInstance()
            rtcAudioSession.lockForConfiguration()
            do {
                if !callKitActive {
                    try rtcAudioSession.setActive(false)
                }
                rtcAudioSession.useManualAudio = false
            } catch {
                print("[WebRtcCallManager] Reset RTCAudioSession error: \(error)")
            }
            rtcAudioSession.unlockForConfiguration()
        }
    }
    
    // MARK: - PEER CONNECTION CREATION
    private func createPeerConnection() -> RTCPeerConnection? {
        if peerConnectionFactory == nil {
            initWebRTC()
        }
        configureAudioForCall()
        
        let config = RTCConfiguration()
        config.iceServers = iceServers
        config.sdpSemantics = .unifiedPlan
        config.continualGatheringPolicy = .gatherContinually
        
        let constraints = RTCMediaConstraints(
            mandatoryConstraints: nil,
            optionalConstraints: ["DtlsSrtpKeyAgreement": kRTCMediaConstraintsValueTrue]
        )
        
        guard let pc = peerConnectionFactory.peerConnection(with: config, constraints: constraints, delegate: self) else {
            print("[WebRtcCallManager] Failed to create peerConnection")
            return nil
        }
        
        let audioConstraints = RTCMediaConstraints(
            mandatoryConstraints: [
                "googEchoCancellation": "true",
                "googAutoGainControl": "true",
                "googNoiseSuppression": "true",
                "googHighpassFilter": "true"
            ],
            optionalConstraints: nil
        )
        let audioSource = peerConnectionFactory.audioSource(with: audioConstraints)
        localAudioTrack = peerConnectionFactory.audioTrack(with: audioSource, trackId: "audio0")
        localAudioTrack?.isEnabled = true
        
        if let track = localAudioTrack {
            pc.add(track, streamIds: ["ARDAMS"])
        }
        
        return pc
    }
    
    // MARK: - OUTBOUND CALL
    public func startCall(
        targetEmail: String,
        targetName: String,
        callerName: String,
        callerEmail: String,
        callerRole: String = "KTV",
        ticketId: String = ""
    ) {
        let cleanCallerEmail = callerEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanTargetEmail = targetEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        
        AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
            DispatchQueue.main.async {
                guard let self = self else { return }
                guard granted else {
                    print("[WebRtcCallManager] Microphone permission denied")
                    self.callState = .ended
                    self.isCallPresented = false
                    IncomingCallManager.shared.isCallPresented = false
                    return
                }
                self.performStartCall(
                    targetEmail: cleanTargetEmail,
                    targetName: targetName,
                    callerName: callerName,
                    callerEmail: cleanCallerEmail,
                    callerRole: callerRole,
                    ticketId: ticketId
                )
            }
        }
    }
    
    private func performStartCall(
        targetEmail: String,
        targetName: String,
        callerName: String,
        callerEmail: String,
        callerRole: String,
        ticketId: String = ""
    ) {
        self.remoteUserEmail = targetEmail
        self.remoteUserName = targetName
        self.isCaller = true
        self.callState = .calling
        self.currentCallId = UUID().uuidString.lowercased()
        self.processedCandidateIds.removeAll()
        self.isCallPresented = true
        IncomingCallManager.shared.isCallPresented = true
        
        self.peerConnection = createPeerConnection()
        self.isVideoEnabled = false
        self.isRemoteVideoOn = false
        
        // Pre-allocate video transceiver (track = nil => camera OFF, 0 bytes until toggled)
        let vInit = RTCRtpTransceiverInit()
        vInit.direction = .sendRecv
        vInit.streamIds = ["ARDAMS"]
        self.videoTransceiver = self.peerConnection?.addTransceiver(of: .video, init: vInit)
        
        let constraints = RTCMediaConstraints(
            mandatoryConstraints: [
                "OfferToReceiveAudio": kRTCMediaConstraintsValueTrue,
                "OfferToReceiveVideo": kRTCMediaConstraintsValueTrue
            ],
            optionalConstraints: nil
        )
        
        peerConnection?.offer(for: constraints) { [weak self] sdp, error in
            guard let self = self, let sdp = sdp else {
                print("[WebRtcCallManager] Error creating offer: \(String(describing: error))")
                return
            }
            self.peerConnection?.setLocalDescription(sdp) { error in
                if let error = error {
                    print("[WebRtcCallManager] Error setting local description (offer): \(error)")
                    return
                }
                self.createCallDocument(
                    sdp: sdp,
                    targetEmail: targetEmail,
                    targetName: targetName,
                    callerName: callerName,
                    callerEmail: callerEmail,
                    callerRole: callerRole,
                    ticketId: ticketId
                )
                self.startSignalingPolling()
            }
        }
    }
    
    // MARK: - SMART QUEUE CALL (ĐỒNG BỘ 1:1 ANDROID startSmartQueueCall — Hỗ trợ cả HelpDesk & Admin)
    public func startSmartQueueCall(
        companyId: String,
        callerEmail: String,
        callerName: String,
        callerRole: String = "KTV",
        ticketId: String = "",
        targetGroup: String = "ALL"
    ) {
        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let safeComp = cleanComp.isEmpty ? "SGCOOP" : cleanComp
        let cleanCallerEmail = callerEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let groupUpper = targetGroup.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let fallbackEmail = groupUpper == "ADMIN" ? "admin" : (groupUpper == "HELPDESK" ? "helpdesk" : "hotline")
        let fallbackName = groupUpper == "ADMIN" ? "Quản trị viên (Admin)" : (groupUpper == "HELPDESK" ? "Trực ban HelpDesk" : "Tổng đài HelpDesk & Admin")
        
        self.companyId = safeComp
        
        let urlStr = "\(documentsBaseUrl)/companies/\(safeComp):runQuery"
        guard let url = URL(string: urlStr) else {
            self.startCall(targetEmail: fallbackEmail, targetName: fallbackName, callerName: callerName, callerEmail: cleanCallerEmail, callerRole: callerRole, ticketId: ticketId)
            return
        }
        
        let queryPayload: [String: Any] = [
            "structuredQuery": [
                "from": [["collectionId": "helpdesk_presence"]],
                "where": [
                    "fieldFilter": [
                        "field": ["fieldPath": "status"],
                        "op": "EQUAL",
                        "value": ["stringValue": "AVAILABLE"]
                    ]
                ],
                "limit": 10
            ]
        ]
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !idToken.isEmpty {
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try? JSONSerialization.data(withJSONObject: queryPayload)
        request.timeoutInterval = 3.5
        
        URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
            guard let self = self else { return }
            var targetAgentEmail = fallbackEmail
            var targetAgentName = fallbackName
            
            if let data = data,
               let jsonArray = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                let now = Int64(Date().timeIntervalSince1970 * 1000)
                var availableAgents: [(email: String, name: String, lastFinished: Int64)] = []
                
                for item in jsonArray {
                    guard let doc = item["document"] as? [String: Any],
                          let fields = doc["fields"] as? [String: Any] else { continue }
                    
                    var lastHb: Int64 = 0
                    if let hbObj = fields["lastHeartbeat"] as? [String: Any] {
                        if let s = hbObj["integerValue"] as? String, let v = Int64(s) { lastHb = v }
                        else if let d = hbObj["doubleValue"] as? Double { lastHb = Int64(d) }
                    }
                    
                    if now - lastHb < 65_000 {
                        let email = (fields["email"] as? [String: Any])?["stringValue"] as? String ?? ""
                        let name = (fields["name"] as? [String: Any])?["stringValue"] as? String ?? email
                        let role = ((fields["role"] as? [String: Any])?["stringValue"] as? String ?? "").uppercased()
                        var lastFinished: Int64 = 0
                        if let finObj = fields["lastCallFinishedAt"] as? [String: Any] {
                            if let s = finObj["integerValue"] as? String, let v = Int64(s) { lastFinished = v }
                        }
                        let emailLower = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        let isAdminAgent = role.contains("ADMIN") || role.contains("QUANTRI")
                        let isHelpdeskAgent = role.contains("HELPDESK") || role == "HD"
                        let matchesGroup: Bool = {
                            if !isAdminAgent && !isHelpdeskAgent { return false }
                            if groupUpper == "ADMIN" { return isAdminAgent }
                            if groupUpper == "HELPDESK" { return isHelpdeskAgent }
                            return true
                        }()
                        if !emailLower.isEmpty && emailLower != cleanCallerEmail && matchesGroup {
                            availableAgents.append((email: email, name: name, lastFinished: lastFinished))
                        }
                    }
                }
                
                if let bestAgent = availableAgents.sorted(by: { $0.lastFinished < $1.lastFinished }).first {
                    targetAgentEmail = bestAgent.email
                    targetAgentName = bestAgent.name
                }
            }
            
            DispatchQueue.main.async {
                self.startCall(
                    targetEmail: targetAgentEmail,
                    targetName: targetAgentName,
                    callerName: callerName,
                    callerEmail: cleanCallerEmail,
                    callerRole: callerRole,
                    ticketId: ticketId
                )
            }
        }.resume()
    }
    
    // MARK: - ANSWER INBOUND CALL
    public func answerCall(callId: String, callerName: String, callerEmail: String, offerSdp: String? = nil, viaCallKit: Bool = false) {
        self.isCallKitActive = viaCallKit
        AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
            DispatchQueue.main.async {
                guard let self = self else { return }
                guard granted else {
                    print("[WebRtcCallManager] Microphone permission denied")
                    if viaCallKit {
                        CallKitManager.shared.endCallFromApp(callId: callId)
                    }
                    self.isCallKitActive = false
                    self.callState = .ended
                    self.isCallPresented = false
                    IncomingCallManager.shared.isCallPresented = false
                    return
                }
                self.performAnswerCall(callId: callId, callerName: callerName, callerEmail: callerEmail, offerSdp: offerSdp)
            }
        }
    }
    
    private func performAnswerCall(callId: String, callerName: String, callerEmail: String, offerSdp: String? = nil) {
        IncomingCallManager.shared.stopRinging()
        self.currentCallId = callId
        self.remoteUserName = callerName
        self.remoteUserEmail = callerEmail
        self.isCaller = false
        self.isVideoEnabled = false
        self.isRemoteVideoOn = false
        self.callState = .connected
        self.processedCandidateIds.removeAll()
        self.isCallPresented = true
        IncomingCallManager.shared.isCallPresented = true
        
        self.peerConnection = createPeerConnection()
        
        if let directSdp = offerSdp, !directSdp.isEmpty {
            print("[WebRtcCallManager] Using direct Offer SDP from incoming call info")
            self.proceedAnswerWithOfferSdp(directSdp)
        } else {
            print("[WebRtcCallManager] Fetching Offer SDP from Firestore for call \(callId)")
            fetchCallDocument { [weak self] fetchedSdp in
                guard let self = self, let sdp = fetchedSdp, !sdp.isEmpty else {
                    print("[WebRtcCallManager] Could not find Offer SDP for call: \(callId)")
                    return
                }
                self.proceedAnswerWithOfferSdp(sdp)
            }
        }
    }
    
    private func drainPendingIceCandidates() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let pc = self.peerConnection, pc.remoteDescription != nil else { return }
            print("[WebRtcCallManager] Draining \(self.pendingRemoteCandidates.count) pending ICE candidates...")
            for candidate in self.pendingRemoteCandidates {
                pc.add(candidate)
            }
            self.pendingRemoteCandidates.removeAll()
        }
    }

    private func proceedAnswerWithOfferSdp(_ sdp: String) {
        let sessionDescription = RTCSessionDescription(type: .offer, sdp: sdp)
        self.peerConnection?.setRemoteDescription(sessionDescription) { [weak self] error in
            guard let self = self else { return }
            if let error = error {
                print("[WebRtcCallManager] Error setting remote description (offer): \(error)")
                return
            }
            self.drainPendingIceCandidates()
            
            if let vTrans = self.peerConnection?.transceivers.first(where: { $0.mediaType == .video }) {
                vTrans.setDirection(.sendRecv, error: nil)
                self.videoTransceiver = vTrans
            }
            
            let constraints = RTCMediaConstraints(
                mandatoryConstraints: [
                    "OfferToReceiveAudio": kRTCMediaConstraintsValueTrue,
                    "OfferToReceiveVideo": kRTCMediaConstraintsValueTrue
                ],
                optionalConstraints: nil
            )
            
            self.peerConnection?.answer(for: constraints) { [weak self] answerSdp, error in
                guard let self = self else { return }
                if let error = error {
                    print("[WebRtcCallManager] Error creating answer: \(error)")
                    return
                }
                guard let answerSdp = answerSdp else { return }
                
                self.peerConnection?.setLocalDescription(answerSdp) { [weak self] error in
                    guard let self = self else { return }
                    if let error = error {
                        print("[WebRtcCallManager] Error setting local description (answer): \(error)")
                        return
                    }
                    print("[WebRtcCallManager] Answer SDP created, uploading to Firestore...")
                    self.updateCallWithAnswer(sdp: answerSdp)
                    self.startSignalingPolling()
                }
            }
        }
    }
    
    // MARK: - END CALL
    public func endCall(fromCallKit: Bool = false) {
        let endingCallId = currentCallId
        IncomingCallManager.shared.stopRinging()
        self.stopLocalVideoCapture()
        self.videoTransceiver = nil
        let pcToClose = self.peerConnection
        self.peerConnection = nil
        self.localAudioTrack = nil
        self.remoteAudioTrack = nil
        self.signalingTimer?.cancel()
        self.signalingTimer = nil
        self.processedCandidateIds.removeAll()
        self.pendingRemoteCandidates.removeAll()

        if let pc = pcToClose {
            rtcAudioQueue.async {
                pc.close()
            }
        }

        if let callId = endingCallId {
            updateCallStateEnded(callId: callId)
            if !fromCallKit && CallKitManager.shared.isManagingCall(callId) {
                CallKitManager.shared.endCallFromApp(callId: callId)
            }
        }

        resetAudioSession()
        self.isCallKitActive = false

        DispatchQueue.main.async {
            self.callState = .ended
            self.currentCallId = nil
            self.isMuted = false
            self.isSpeakerOn = true
            self.isVideoEnabled = false
            self.isRemoteVideoOn = false
            self.cameraErrorMessage = nil
            self.localVideoTrack = nil
            self.remoteVideoTrack = nil
            self.isCallPresented = false
            IncomingCallManager.shared.isCallPresented = false
        }
    }

    public func setMuted(_ muted: Bool) {
        DispatchQueue.main.async {
            self.isMuted = muted
            self.localAudioTrack?.isEnabled = !muted
        }
    }

    public func toggleMute() {
        isMuted.toggle()
        localAudioTrack?.isEnabled = !isMuted
    }
    
    public func toggleSpeaker() {
        isSpeakerOn.toggle()
        let speaker = isSpeakerOn
        rtcAudioQueue.async {
            let rtcAudioSession = RTCAudioSession.sharedInstance()
            rtcAudioSession.lockForConfiguration()
            do {
                if speaker {
                    try rtcAudioSession.overrideOutputAudioPort(.speaker)
                } else {
                    try rtcAudioSession.overrideOutputAudioPort(.none)
                }
            } catch {
                print("[WebRtcCallManager] Toggle speaker error: \(error)")
            }
            rtcAudioSession.unlockForConfiguration()
        }
    }

    // MARK: - VIDEO CALL (480p @ 24fps, max 750 kbps, default OFF)
    private func showCameraError(_ message: String) {
        DispatchQueue.main.async {
            self.cameraErrorMessage = message
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.5) { [weak self] in
                if self?.cameraErrorMessage == message {
                    self?.cameraErrorMessage = nil
                }
            }
        }
    }

    public func toggleVideo() {
        DispatchQueue.main.async { self.cameraErrorMessage = nil }
        if isVideoEnabled {
            videoTransceiver?.sender.track = nil
            stopLocalVideoCapture()
            DispatchQueue.main.async { self.isVideoEnabled = false }
            updateCallVideoState(enabled: false)
            return
        }
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        if status == .authorized {
            startLocalVideoCapture()
        } else if status == .notDetermined {
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted {
                        self?.startLocalVideoCapture()
                    } else {
                        self?.showCameraError("Bạn chưa cấp quyền Camera. Hãy bật Camera trong Cài đặt iPhone.")
                    }
                }
            }
        } else {
            showCameraError("Quyền Camera đang bị tắt. Vào Cài đặt iPhone → IT Service & Assets → bật Camera.")
        }
    }

    public func switchCamera() {
        isFrontCamera.toggle()
        guard isVideoEnabled, let capturer = videoCapturer else { return }
        startCaptureWithDevice(capturer: capturer, position: isFrontCamera ? .front : .back)
    }

    private func startLocalVideoCapture() {
        guard let pc = peerConnection else {
            showCameraError("Cuộc gọi chưa sẵn sàng để bật camera.")
            return
        }
        let vTrans = videoTransceiver ?? pc.transceivers.first(where: { $0.mediaType == .video })
        guard let transceiver = vTrans else {
            showCameraError("Đầu bên kia đang gọi chỉ âm thanh (không hỗ trợ video).")
            return
        }
        self.videoTransceiver = transceiver

        // Chuyển AudioSession sang chế độ hỗ trợ videoChat (tương thích CallKit & iPhone 11 Pro Max / iOS mới)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let rtcAudio = RTCAudioSession.sharedInstance()
            rtcAudio.lockForConfiguration()
            do {
                try rtcAudio.setCategory(AVAudioSession.Category.playAndRecord, with: [.allowBluetooth, .defaultToSpeaker])
                try rtcAudio.setMode(AVAudioSession.Mode.videoChat)
                if self?.isSpeakerOn == true {
                    try rtcAudio.overrideOutputAudioPort(.speaker)
                }
            } catch {
                print("[WebRtcCallManager] AudioSession videoChat mode warning: \(error)")
            }
            rtcAudio.unlockForConfiguration()
        }

        let source = peerConnectionFactory.videoSource()
        let capturer = RTCCameraVideoCapturer(delegate: source)
        let track = peerConnectionFactory.videoTrack(with: source, trackId: "video0")
        track.isEnabled = true

        self.localVideoSource = source
        self.videoCapturer = capturer

        let started = startCaptureWithDevice(capturer: capturer, position: isFrontCamera ? .front : .back)
        if !started {
            stopLocalVideoCapture()
            showCameraError("Không tìm thấy hoặc không thể mở Camera trên thiết bị này.")
            return
        }
        transceiver.setDirection(.sendRecv, error: nil)
        transceiver.sender.track = track
        applyVideoBitrateCap(sender: transceiver.sender, maxBps: 750_000)

        DispatchQueue.main.async {
            self.localVideoTrack = track
            self.isVideoEnabled = true
        }
        updateCallVideoState(enabled: true)
    }

    @discardableResult
    private func startCaptureWithDevice(capturer: RTCCameraVideoCapturer, position: AVCaptureDevice.Position) -> Bool {
        // Ưu tiên ống kính chuẩn builtInWideAngleCamera (tránh chọn nhầm camera tele/depth trên iPhone 11 Pro Max & iOS mới)
        let preferredDevice = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position)
        let devices = RTCCameraVideoCapturer.captureDevices()
        guard let device = preferredDevice ?? devices.first(where: { $0.position == position }) ?? devices.first else {
            print("[WebRtcCallManager] No capture device found for position \(position.rawValue)")
            return false
        }

        let allFormats = RTCCameraVideoCapturer.supportedFormats(for: device)
        // Lọc ưu tiên định dạng 8-bit NV12 (420f / 420v) tương thích 100% WebRTC hardware encoder trên mọi đời iPhone/iOS
        let nv12Formats = allFormats.filter { fmt in
            let sub = CMFormatDescriptionGetMediaSubType(fmt.formatDescription)
            return sub == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange || sub == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        }
        let candidateFormats = nv12Formats.isEmpty ? allFormats : nv12Formats
        let targetWidth: Int32 = 640
        let targetHeight: Int32 = 480
        var selectedFormat: AVCaptureDevice.Format? = candidateFormats.first
        var bestDiff = Int.max
        for fmt in candidateFormats {
            let dim = CMVideoFormatDescriptionGetDimensions(fmt.formatDescription)
            let diff = abs(Int(dim.width) - Int(targetWidth)) + abs(Int(dim.height) - Int(targetHeight))
            let supports24 = fmt.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= 24.0 && $0.maxFrameRate >= 24.0 }
            let weightedDiff = diff + (supports24 ? 0 : 2000)
            if weightedDiff < bestDiff {
                bestDiff = weightedDiff
                selectedFormat = fmt
            }
        }
        guard let format = selectedFormat else { return false }
        let range = format.videoSupportedFrameRateRanges.first
        let minFps = Int(ceil(range?.minFrameRate ?? 15.0))
        let maxFps = Int(floor(range?.maxFrameRate ?? 30.0))
        let safeFps = min(max(24, minFps), max(minFps, maxFps))

        capturer.startCapture(with: device, format: format, fps: safeFps) { [weak self] error in
            if let error = error {
                print("[WebRtcCallManager] startCapture error: \(error.localizedDescription)")
                self?.showCameraError("Không thể khởi động Camera: \(error.localizedDescription)")
            }
        }
        return true
    }

    private func applyVideoBitrateCap(sender: RTCRtpSender, maxBps: Int) {
        let params = sender.parameters
        for enc in params.encodings {
            enc.maxBitrateBps = NSNumber(value: maxBps)
            enc.maxFramerate = NSNumber(value: 24)
        }
        sender.parameters = params
    }

    private func stopLocalVideoCapture() {
        videoCapturer?.stopCapture()
        videoCapturer = nil
        localVideoSource = nil
        DispatchQueue.main.async { self.localVideoTrack = nil }
    }

    private func updateCallVideoState(enabled: Bool) {
        guard let callId = currentCallId else { return }
        let fieldName = isCaller ? "callerVideoOn" : "calleeVideoOn"
        let urlStr = "\(documentsBaseUrl)/companies/\(companyId)/calls/\(callId)?updateMask.fieldPaths=\(fieldName)"
        guard let url = URL(string: urlStr) else { return }
        let body: [String: Any] = ["fields": [fieldName: ["booleanValue": enabled]]]
        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !idToken.isEmpty { request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization") }
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        URLSession.shared.dataTask(with: request).resume()
    }
    
    // MARK: - FIRESTORE REST API OPERATIONS
    private func createCallDocument(
        sdp: RTCSessionDescription,
        targetEmail: String,
        targetName: String,
        callerName: String,
        callerEmail: String,
        callerRole: String,
        ticketId: String = ""
    ) {
        guard let callId = currentCallId else { return }
        
        let urlStr = "\(documentsBaseUrl)/companies/\(companyId)/calls?documentId=\(callId)"
        guard let url = URL(string: urlStr) else { return }
        
        var fieldsDict: [String: Any] = [
            "id": ["stringValue": callId],
            "callerEmail": ["stringValue": callerEmail],
            "callerName": ["stringValue": callerName],
            "callerRole": ["stringValue": callerRole],
            "calleeEmail": ["stringValue": targetEmail],
            "targetEmail": ["stringValue": targetEmail],
            "targetName": ["stringValue": targetName],
            "companyId": ["stringValue": companyId],
            "offer": [
                "mapValue": [
                    "fields": [
                        "type": ["stringValue": "offer"],
                        "sdp": ["stringValue": sdp.sdp]
                    ]
                ]
            ],
            "status": ["stringValue": "RINGING"],
            "createdAt": ["integerValue": "\(Int64(Date().timeIntervalSince1970 * 1000))"]
        ]
        let cleanTid = ticketId.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanTid.isEmpty {
            fieldsDict["ticketId"] = ["stringValue": cleanTid]
        }
        let body: [String: Any] = ["fields": fieldsDict]
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !idToken.isEmpty {
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        
        URLSession.shared.dataTask(with: request) { _, resp, err in
            if let http = resp as? HTTPURLResponse {
                print("[WebRtcCallManager] createCallDocument status: \(http.statusCode)")
            }
            if let err = err {
                print("[WebRtcCallManager] createCallDocument error: \(err)")
            }
        }.resume()
    }
    
    private func fetchCallDocument(completion: @escaping (String?) -> Void) {
        guard let callId = currentCallId else {
            completion(nil)
            return
        }
        
        let urlStr = "\(documentsBaseUrl)/companies/\(companyId)/calls/\(callId)"
        guard let url = URL(string: urlStr) else {
            completion(nil)
            return
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        if !idToken.isEmpty {
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        }
        
        URLSession.shared.dataTask(with: request) { data, _, _ in
            guard let data = data else {
                completion(nil)
                return
            }
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let fields = json["fields"] as? [String: Any],
               let offer = fields["offer"] as? [String: Any],
               let mapValue = offer["mapValue"] as? [String: Any],
               let mapFields = mapValue["fields"] as? [String: Any],
               let sdpObj = mapFields["sdp"] as? [String: Any],
               let sdpString = sdpObj["stringValue"] as? String {
                completion(sdpString)
            } else {
                completion(nil)
            }
        }.resume()
    }
    
    private func updateCallWithAnswer(sdp: RTCSessionDescription) {
        guard let callId = currentCallId else { return }
        
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let urlStr = "\(documentsBaseUrl)/companies/\(companyId)/calls/\(callId)?updateMask.fieldPaths=answer&updateMask.fieldPaths=status&updateMask.fieldPaths=acceptedAt"
        guard let url = URL(string: urlStr) else { return }
        
        let body: [String: Any] = [
            "fields": [
                "status": ["stringValue": "CONNECTED"],
                "acceptedAt": ["integerValue": "\(now)"],
                "answer": [
                    "mapValue": [
                        "fields": [
                            "type": ["stringValue": "answer"],
                            "sdp": ["stringValue": sdp.sdp]
                        ]
                    ]
                ]
            ]
        ]
        
        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !idToken.isEmpty {
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        
        URLSession.shared.dataTask(with: request) { _, resp, err in
            if let http = resp as? HTTPURLResponse {
                print("[WebRtcCallManager] updateCallWithAnswer HTTP status: \(http.statusCode)")
            }
            if let err = err {
                print("[WebRtcCallManager] updateCallWithAnswer error: \(err)")
            }
        }.resume()
    }
    
    private func updateCallStateEnded(callId: String) {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let urlStr = "\(documentsBaseUrl)/companies/\(companyId)/calls/\(callId)?updateMask.fieldPaths=status&updateMask.fieldPaths=endedAt"
        guard let url = URL(string: urlStr) else { return }
        
        let body: [String: Any] = [
            "fields": [
                "status": ["stringValue": "ENDED"],
                "endedAt": ["integerValue": "\(now)"]
            ]
        ]
        
        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !idToken.isEmpty {
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        
        URLSession.shared.dataTask(with: request).resume()
    }
    
    private func sendIceCandidate(_ candidate: RTCIceCandidate) {
        guard let callId = currentCallId else { return }
        let collection = isCaller ? "callerCandidates" : "calleeCandidates"
        let urlStr = "\(documentsBaseUrl)/companies/\(companyId)/calls/\(callId)/\(collection)"
        guard let url = URL(string: urlStr) else { return }
        
        let body: [String: Any] = [
            "fields": [
                "sdpMid": ["stringValue": candidate.sdpMid ?? "0"],
                "sdpMLineIndex": ["integerValue": "\(candidate.sdpMLineIndex)"],
                "candidate": ["stringValue": candidate.sdp]
            ]
        ]
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !idToken.isEmpty {
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        
        URLSession.shared.dataTask(with: request).resume()
    }
    
    // MARK: - SIGNALING POLLING
    private func startSignalingPolling() {
        signalingTimer?.cancel()
        signalingTimer = Timer.publish(every: 1.2, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.pollSignaling()
            }
    }
    
    private func pollSignaling() {
        guard let callId = currentCallId else { return }
        
        // 1. Kiểm tra trạng thái cuộc gọi
        let callUrlStr = "\(documentsBaseUrl)/companies/\(companyId)/calls/\(callId)"
        if let url = URL(string: callUrlStr) {
            var request = URLRequest(url: url)
            if !idToken.isEmpty {
                request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            }
            URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
                guard let self = self, let data = data else { return }
                if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let fields = json["fields"] as? [String: Any] {
                    
                    if let statusObj = fields["status"] as? [String: Any],
                       let status = statusObj["stringValue"] as? String {
                        let statusUpper = status.uppercased()
                        if statusUpper == "ENDED" || statusUpper == "CANCELLED" || statusUpper == "REJECTED" || statusUpper == "TIMEOUT" {
                            print("[WebRtcCallManager] Call terminated from remote: \(statusUpper)")
                            DispatchQueue.main.async {
                                self.endCall()
                            }
                            return
                        } else if (statusUpper == "CONNECTED" || statusUpper == "ACCEPTED") && self.callState != .connected {
                            DispatchQueue.main.async {
                                self.callState = .connected
                                let rtcAudioSession = RTCAudioSession.sharedInstance()
                                rtcAudioSession.isAudioEnabled = true
                            }
                        }
                    }
                    
                    let remoteVidKey = self.isCaller ? "calleeVideoOn" : "callerVideoOn"
                    let remoteVidOn = (fields[remoteVidKey] as? [String: Any])?["booleanValue"] as? Bool ?? false
                    if remoteVidOn != self.isRemoteVideoOn {
                        DispatchQueue.main.async { self.isRemoteVideoOn = remoteVidOn }
                    }
                    
                    // Người gọi (Caller) nhận Answer SDP
                    if self.isCaller, self.peerConnection?.remoteDescription == nil,
                       let answer = fields["answer"] as? [String: Any],
                       let mapValue = answer["mapValue"] as? [String: Any],
                       let mapFields = mapValue["fields"] as? [String: Any],
                       let sdpObj = mapFields["sdp"] as? [String: Any],
                       let sdpString = sdpObj["stringValue"] as? String {
                        
                        let sessionDesc = RTCSessionDescription(type: .answer, sdp: sdpString)
                        self.peerConnection?.setRemoteDescription(sessionDesc) { [weak self] error in
                            if let error = error {
                                print("[WebRtcCallManager] Error setting remote description (answer): \(error)")
                            } else {
                                print("[WebRtcCallManager] Caller remote description set successfully")
                                self?.drainPendingIceCandidates()
                            }
                        }
                    }
                }
            }.resume()
        }
        
        // 2. Trao đổi ứng viên mạng (ICE Candidates)
        let targetCollection = isCaller ? "calleeCandidates" : "callerCandidates"
        let candidatesUrlStr = "\(documentsBaseUrl)/companies/\(companyId)/calls/\(callId)/\(targetCollection)"
        if let url = URL(string: candidatesUrlStr) {
            var request = URLRequest(url: url)
            if !idToken.isEmpty {
                request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            }
            URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
                guard let self = self, let data = data else { return }
                if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let documents = json["documents"] as? [[String: Any]] {
                    
                    for doc in documents {
                        guard let name = doc["name"] as? String else { continue }
                        let docId = name.components(separatedBy: "/").last ?? ""
                        if self.processedCandidateIds.contains(docId) { continue }
                        
                        if let fields = doc["fields"] as? [String: Any],
                           let sdpMidObj = fields["sdpMid"] as? [String: Any],
                           let sdpMid = sdpMidObj["stringValue"] as? String,
                           let candidateObj = fields["candidate"] as? [String: Any],
                           let candidateStr = candidateObj["stringValue"] as? String {
                            
                            var sdpMLineIndex: Int32 = 0
                            if let sdpMLineIndexObj = fields["sdpMLineIndex"] as? [String: Any] {
                                if let strVal = sdpMLineIndexObj["integerValue"] as? String, let val = Int32(strVal) {
                                    sdpMLineIndex = val
                                } else if let numVal = sdpMLineIndexObj["doubleValue"] as? Double {
                                    sdpMLineIndex = Int32(numVal)
                                }
                            }
                            
                            let candidate = RTCIceCandidate(sdp: candidateStr, sdpMLineIndex: sdpMLineIndex, sdpMid: sdpMid)
                            if self.peerConnection?.remoteDescription != nil {
                                self.peerConnection?.add(candidate)
                            } else {
                                self.pendingRemoteCandidates.append(candidate)
                            }
                            self.processedCandidateIds.insert(docId)
                        }
                    }
                }
            }.resume()
        }
    }
}

// MARK: - RTCPeerConnectionDelegate
extension WebRtcCallManager: RTCPeerConnectionDelegate {
    public func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {
        print("[WebRtcCallManager] SignalingState changed: \(stateChanged.rawValue)")
    }
    
    // Unified Plan Audio Track handling
    public func peerConnection(_ peerConnection: RTCPeerConnection, didAdd rtpReceiver: RTCRtpReceiver, streams: [RTCMediaStream]) {
        print("[WebRtcCallManager] didAdd rtpReceiver: trackKind=\(String(describing: rtpReceiver.track?.kind))")
        if let audioTrack = rtpReceiver.track as? RTCAudioTrack {
            DispatchQueue.main.async {
                self.remoteAudioTrack = audioTrack
                audioTrack.isEnabled = true
                let rtcAudioSession = RTCAudioSession.sharedInstance()
                rtcAudioSession.isAudioEnabled = true
                print("[WebRtcCallManager] Unified Plan remoteAudioTrack attached and enabled!")
            }
        } else if let videoTrack = rtpReceiver.track as? RTCVideoTrack {
            DispatchQueue.main.async {
                self.remoteVideoTrack = videoTrack
                videoTrack.isEnabled = true
            }
        }
    }
    
    public func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {
        print("[WebRtcCallManager] didAdd stream: audioTracks=\(stream.audioTracks.count)")
        if let audioTrack = stream.audioTracks.first {
            DispatchQueue.main.async {
                self.remoteAudioTrack = audioTrack
                audioTrack.isEnabled = true
                let rtcAudioSession = RTCAudioSession.sharedInstance()
                rtcAudioSession.isAudioEnabled = true
            }
        }
    }
    
    public func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {
        print("[WebRtcCallManager] didRemove stream")
    }
    
    public func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}
    
    public func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {
        print("[WebRtcCallManager] IceConnectionState changed: \(newState.rawValue)")
        if newState == .connected || newState == .completed {
            DispatchQueue.main.async {
                self.callState = .connected
                let rtcAudioSession = RTCAudioSession.sharedInstance()
                rtcAudioSession.isAudioEnabled = true
            }
        }
    }
    
    public func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {
        print("[WebRtcCallManager] IceGatheringState changed: \(newState.rawValue)")
    }
    
    public func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
        sendIceCandidate(candidate)
    }
    
    public func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
    
    public func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}
}
