import Foundation
import CallKit
import AVFoundation
import WebRTC

// MARK: - CALLKIT MANAGER (HIỂN THỊ CUỘC GỌI ĐẾN TOÀN MÀN HÌNH CHUẨN IOS KỂ CẢ KHI VUỐT TẮT APP / KHÓA MÀN HÌNH)
public final class CallKitManager: NSObject, CXProviderDelegate {
    public static let shared = CallKitManager()

    private let provider: CXProvider
    private let callController = CXCallController()

    private var callIdToUuid: [String: UUID] = [:]
    private var uuidToCallInfo: [UUID: IncomingCallInfo] = [:]
    private var answeredUuids: Set<UUID> = []
    private var watchdogTimers: [UUID: DispatchWorkItem] = [:]
    private var statusPollTimers: [UUID: Timer] = [:]

    private override init() {
        let config = CXProviderConfiguration()
        config.supportsVideo = true
        config.maximumCallGroups = 1
        config.maximumCallsPerCallGroup = 1
        config.includesCallsInRecents = true
        config.supportedHandleTypes = [.generic, .emailAddress]
        config.ringtoneSound = Bundle.main.url(forResource: "phone_ring", withExtension: "caf") != nil ? "phone_ring.caf" : "phone_ring.wav"

        self.provider = CXProvider(configuration: config)
        super.init()
        self.provider.setDelegate(self, queue: DispatchQueue.main)
    }

    public var hasActiveCallKitCall: Bool {
        !callIdToUuid.isEmpty
    }

    public func isManagingCall(_ callId: String) -> Bool {
        callIdToUuid[callId] != nil
    }

    public var activeRingingCallIds: [String] {
        callIdToUuid.compactMap { (cid, uuid) in
            answeredUuids.contains(uuid) ? nil : cid
        }
    }

    public func endAllCalls() {
        let run = { [weak self] in
            guard let self = self else { return }
            let entries = self.callIdToUuid
            for (cid, uuid) in entries {
                self.provider.reportCall(with: uuid, endedAt: Date(), reason: .remoteEnded)
                self.cleanupCall(uuid: uuid, callId: cid)
            }
        }
        if Thread.isMainThread { run() } else { DispatchQueue.main.async(execute: run) }
    }

    // MARK: - BẮT BUỘC GỌI ĐỒNG BỘ TỪ PUSHKIT (iOS 13+ QUY ĐỊNH NGHIÊM NGẶT)
    public func reportIncomingCall(info: IncomingCallInfo, completion: ((Error?) -> Void)? = nil) {
        let execute = { [weak self] in
            guard let self = self else {
                completion?(nil)
                return
            }

            let uuid = self.callIdToUuid[info.id] ?? UUID()
            let savedToken = (UserDefaults.standard.string(forKey: "saved_auth_token") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let savedEmail = (UserDefaults.standard.string(forKey: "saved_auth_email") ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let isLoggedOut = savedToken.isEmpty
            let cleanTarget = info.targetEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let isWrongAccount = !cleanTarget.isEmpty && !["helpdesk", "admin", "hotline", "support"].contains(cleanTarget) && !savedEmail.isEmpty && cleanTarget != savedEmail
            let alreadyHandled = IncomingCallManager.shared.handledCallIds.contains(info.id)
            let alreadyInCall = WebRtcCallManager.shared.callState == .connected || WebRtcCallManager.shared.callState == .calling

            let update = CXCallUpdate()
            let displayCaller = info.callerName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "Cuộc gọi nội bộ QLTB"
                : info.callerName
            let handleValue = info.callerEmail.isEmpty ? displayCaller : info.callerEmail
            update.remoteHandle = CXHandle(type: info.callerEmail.contains("@") ? .emailAddress : .generic, value: handleValue)
            update.localizedCallerName = info.callerRole.isEmpty ? displayCaller : "\(displayCaller) (\(info.callerRole))"
            update.hasVideo = false
            update.supportsGrouping = false
            update.supportsUngrouping = false
            update.supportsHolding = false
            update.supportsDTMF = false

            if !isLoggedOut && !isWrongAccount {
                self.callIdToUuid[info.id] = uuid
                self.uuidToCallInfo[uuid] = info
                // Tắt banner/chuông nội bộ nếu có để không đổ chuông kép với CallKit
                IncomingCallManager.shared.stopRinging()
                IncomingCallManager.shared.activeIncomingCall = nil
            }

            self.provider.reportNewIncomingCall(with: uuid, update: update) { [weak self] error in
                guard let self = self else {
                    completion?(error)
                    return
                }
                if let error = error {
                    print("[CallKitManager] reportNewIncomingCall error: \(error)")
                    self.cleanupCall(uuid: uuid, callId: info.id)
                } else if isLoggedOut || isWrongAccount {
                    // Tài khoản đã đăng xuất hoặc khác tài khoản đang đăng nhập -> buộc báo CallKit theo luật iOS 13+ rồi kết thúc ngay lập tức (không đổ chuông / không cho nghe)
                    print("[CallKitManager] Suppressing VoIP call \(info.id) (isLoggedOut=\(isLoggedOut), isWrongAccount=\(isWrongAccount))")
                    self.provider.reportCall(with: uuid, endedAt: Date(), reason: .remoteEnded)
                    self.cleanupCall(uuid: uuid, callId: info.id)
                } else if alreadyHandled || alreadyInCall {
                    // Nếu cuộc gọi đã được xử lý trước đó, vẫn phải báo CallKit theo luật iOS 13+ rồi kết thúc ngay
                    self.provider.reportCall(with: uuid, endedAt: Date(), reason: .answeredElsewhere)
                    self.cleanupCall(uuid: uuid, callId: info.id)
                } else {
                    self.startRingingWatchdog(uuid: uuid, info: info)
                }
                completion?(error)
            }
        }

        if Thread.isMainThread {
            execute()
        } else {
            DispatchQueue.main.async(execute: execute)
        }
    }

    // MARK: - WATCHDOG TỰ TẮT CALLKIT NẾU NGƯỜI GỌI CÚP MÁY TRƯỚC KHI NGHE (KỂ CẢ KHI APP ĐANG NỀN)
    private func startRingingWatchdog(uuid: UUID, info: IncomingCallInfo) {
        cancelWatchdog(uuid: uuid)

        let timeoutWork = DispatchWorkItem { [weak self] in
            guard let self = self, !self.answeredUuids.contains(uuid), self.uuidToCallInfo[uuid] != nil else { return }
            print("[CallKitManager] Call \(info.id) ringing timeout -> ending CallKit UI")
            self.provider.reportCall(with: uuid, endedAt: Date(), reason: .unanswered)
            self.cleanupCall(uuid: uuid, callId: info.id)
        }
        watchdogTimers[uuid] = timeoutWork
        DispatchQueue.main.asyncAfter(deadline: .now() + 35.0, execute: timeoutWork)

        let pollTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { [weak self] timer in
            guard let self = self else { timer.invalidate(); return }
            guard !self.answeredUuids.contains(uuid), let curInfo = self.uuidToCallInfo[uuid] else {
                timer.invalidate()
                return
            }
            self.checkRemoteCallStillRinging(uuid: uuid, info: curInfo)
        }
        statusPollTimers[uuid] = pollTimer
    }

    private func checkRemoteCallStillRinging(uuid: UUID, info: IncomingCallInfo) {
        let comp = info.companyId.isEmpty
            ? (UserDefaults.standard.string(forKey: "saved_auth_company_id") ?? "SGCOOP")
            : info.companyId
        let cleanComp = comp.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/calls/\(info.id)"
        guard let url = URL(string: urlStr) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 4.0
        if let tok = UserDefaults.standard.string(forKey: "saved_auth_token"), !tok.isEmpty {
            request.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        }

        URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
            guard let self = self, let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let fields = json["fields"] as? [String: Any],
                  let statusObj = fields["status"] as? [String: Any],
                  let statusStr = statusObj["stringValue"] as? String else { return }

            let st = statusStr.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if st != "RINGING" {
                DispatchQueue.main.async {
                    guard !self.answeredUuids.contains(uuid), self.uuidToCallInfo[uuid] != nil else { return }
                    let reason: CXCallEndedReason = (st == "ACCEPTED" || st == "CONNECTED") ? .answeredElsewhere : .remoteEnded
                    self.provider.reportCall(with: uuid, endedAt: Date(), reason: reason)
                    self.cleanupCall(uuid: uuid, callId: info.id)
                }
            }
        }.resume()
    }

    // MARK: - KẾT THÚC CUỘC GỌI TỪ PHÍA SERVER / NGƯỜI GỌI / TRONG APP
    public func reportCallEnded(callId: String, reason: CXCallEndedReason = .remoteEnded) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let uuid = self.callIdToUuid[callId] else { return }
            self.provider.reportCall(with: uuid, endedAt: Date(), reason: reason)
            self.cleanupCall(uuid: uuid, callId: callId)
        }
    }

    public func endCallFromApp(callId: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let uuid = self.callIdToUuid[callId] else { return }
            let endAction = CXEndCallAction(call: uuid)
            let transaction = CXTransaction(action: endAction)
            self.callController.request(transaction) { [weak self] err in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    if let err = err {
                        print("[CallKitManager] CXEndCallAction request error: \(err)")
                        self.provider.reportCall(with: uuid, endedAt: Date(), reason: .remoteEnded)
                    }
                    self.cleanupCall(uuid: uuid, callId: callId)
                }
            }
        }
    }

    private func cancelWatchdog(uuid: UUID) {
        watchdogTimers[uuid]?.cancel()
        watchdogTimers.removeValue(forKey: uuid)
        statusPollTimers[uuid]?.invalidate()
        statusPollTimers.removeValue(forKey: uuid)
    }

    private func cleanupCall(uuid: UUID, callId: String) {
        cancelWatchdog(uuid: uuid)
        uuidToCallInfo.removeValue(forKey: uuid)
        answeredUuids.remove(uuid)
        if callIdToUuid[callId] == uuid {
            callIdToUuid.removeValue(forKey: callId)
        }
    }

    // MARK: - CXProviderDelegate
    public func providerDidReset(_ provider: CXProvider) {
        print("[CallKitManager] providerDidReset")
        for uuid in Array(uuidToCallInfo.keys) {
            cancelWatchdog(uuid: uuid)
        }
        callIdToUuid.removeAll()
        uuidToCallInfo.removeAll()
        answeredUuids.removeAll()
        RTCAudioSession.sharedInstance().useManualAudio = false
        WebRtcCallManager.shared.endCall(fromCallKit: true)
    }

    public func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
        let uuid = action.callUUID
        guard let info = uuidToCallInfo[uuid] else {
            action.fail()
            return
        }

        answeredUuids.insert(uuid)
        cancelWatchdog(uuid: uuid)

        // Chuẩn tích hợp WebRTC + CallKit chính thức của Google/Apple:
        // Chuyển RTCAudioSession sang manual audio trước khi khởi tạo PeerConnection để CallKit kích hoạt AudioSession mượt mà
        let rtcAudio = RTCAudioSession.sharedInstance()
        rtcAudio.useManualAudio = true
        rtcAudio.isAudioEnabled = false

        // Đảm bảo nạp đủ token & companyId kể cả khi iOS vừa khởi chạy lạnh từ trạng thái đã vuốt tắt app
        let savedToken = UserDefaults.standard.string(forKey: "saved_auth_token") ?? ""
        let savedComp = UserDefaults.standard.string(forKey: "saved_auth_company_id") ?? info.companyId
        let effectiveComp = info.companyId.isEmpty ? savedComp : info.companyId

        WebRtcCallManager.shared.companyId = effectiveComp.isEmpty ? "SGCOOP" : effectiveComp.uppercased()
        if !savedToken.isEmpty {
            WebRtcCallManager.shared.idToken = savedToken
        }

        IncomingCallManager.shared.acceptCallFromCallKit(info: info, idToken: savedToken)
        action.fulfill()
    }

    public func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        let uuid = action.callUUID
        let wasAnswered = answeredUuids.contains(uuid)
        let info = uuidToCallInfo[uuid]
        if let info = info {
            cleanupCall(uuid: uuid, callId: info.id)
            if wasAnswered {
                WebRtcCallManager.shared.endCall(fromCallKit: true)
            } else {
                IncomingCallManager.shared.rejectCallById(callId: info.id, companyId: info.companyId)
            }
        } else {
            cancelWatchdog(uuid: uuid)
            answeredUuids.remove(uuid)
        }
        action.fulfill()
    }

    public func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
        WebRtcCallManager.shared.setMuted(action.isMuted)
        action.fulfill()
    }

    public func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
        let rtcAudio = RTCAudioSession.sharedInstance()
        rtcAudio.audioSessionDidActivate(audioSession)
        rtcAudio.isAudioEnabled = true
        print("[CallKitManager] AVAudioSession activated for WebRTC")
    }

    public func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
        let rtcAudio = RTCAudioSession.sharedInstance()
        rtcAudio.audioSessionDidDeactivate(audioSession)
        rtcAudio.isAudioEnabled = false
        print("[CallKitManager] AVAudioSession deactivated")
    }
}
