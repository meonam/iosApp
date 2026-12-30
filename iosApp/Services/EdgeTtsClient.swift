import Foundation
import CryptoKit
import AVFoundation

// MARK: - WEBSOCKET TASK DELEGATE CHO EDGE TTS
private class EdgeTtsWebSocketDelegate: NSObject, URLSessionWebSocketDelegate {
    var onOpen: (() -> Void)?
    var onError: ((Error) -> Void)?

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) {
        onOpen?()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error = error {
            onError?(error)
        }
    }
}

public class EdgeTtsClient: NSObject, AVAudioPlayerDelegate {
    public static let shared = EdgeTtsClient()

    private let winEpoch: Int64 = 11644473600
    private let trustedClientToken = "6A5AA1D4EAFF4E9FB37E23D68491D6F4"
    private let secMsGecVersion = "1-143.0.3650.75"

    private var audioPlayer: AVAudioPlayer?
    // SỬ DỤNG NSRecursiveLock ĐỂ CHỐNG DEADLOCK TUYỆT ĐỐI KHI GỌI LỒNG NHAU GIỮA CÁC LUỒNG
    private let playerLock = NSRecursiveLock()
    private var playbackContinuation: CheckedContinuation<Void, Never>?
    private var currentPlaybackToken: UInt64 = 0
    private var fallbackSynthesizer: AVSpeechSynthesizer?
    // Serial gate chống 2 luồng phát đè nhau gây ngắt câu / lắp tiếng trên iOS
    private var isPlaybackActive: Bool = false
    private var playbackWaiters: [CheckedContinuation<Bool, Never>] = []
    private var isTtsSessionActive: Bool = false
    private var restoreWorkItem: DispatchWorkItem?

    // Hàng đợi tuần tự cho speak() để 2 câu thông báo không cắt ngang nhau giữa chừng
    private var speechQueue: [(text: String, fallback: String?, voice: String)] = []
    private var isProcessingQueue: Bool = false
    // Hàng đợi audio chuyên dụng ngoài Main Thread để tuyệt đối không chặn UI khi gọi XPC mediaserverd trên iOS 18/26
    private let audioQueue = DispatchQueue(label: "com.saigoncoop.qltb.edgeTtsAudio", qos: .userInitiated)

    public var isCurrentlyPlaying: Bool {
        playerLock.lock()
        defer { playerLock.unlock() }
        return audioPlayer?.isPlaying == true || playbackContinuation != nil || isPlaybackActive || isTtsSessionActive
    }

    private override init() {
        super.init()
        audioQueue.async { [weak self] in
            self?.clearTtsCache()
        }
    }

    public func clearTtsCache() {
        guard let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return }
        let ttsDir = cacheDir.appendingPathComponent("tts_cache")
        try? FileManager.default.removeItem(at: ttsDir)
    }

    // MARK: - AUDIO PLAYER DELEGATE
    public func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        // Chờ 220ms cho bộ đệm loa ngoài / Bluetooth xả hết âm tiết cuối trước khi giải phóng player (chống ngắt chữ cuối ở lần đọc 2)
        audioQueue.asyncAfter(deadline: .now() + 0.22) { [weak self] in
            guard let self = self else { return }
            self.playerLock.lock()
            guard player === self.audioPlayer else {
                self.playerLock.unlock()
                return
            }
            let cont = self.playbackContinuation
            self.playbackContinuation = nil
            self.audioPlayer = nil
            self.playerLock.unlock()
            cont?.resume()
            self.restoreNormalAudioSession()
        }
    }

    public func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        playerLock.lock()
        guard player === audioPlayer else {
            playerLock.unlock()
            return
        }
        let cont = playbackContinuation
        playbackContinuation = nil
        audioPlayer = nil
        playerLock.unlock()
        cont?.resume()
        restoreNormalAudioSession()
    }

    private func isVoiceCallActive() -> Bool {
        return WebRtcCallManager.shared.isCallPresented ||
            (WebRtcCallManager.shared.callState != .idle && WebRtcCallManager.shared.callState != .ended) ||
            IncomingCallManager.shared.isCallPresented
    }

    // Khôi phục AudioSession cho các app nền khác (YouTube, Spotify...) sau khi dứt chuỗi đọc 1.8s (debounce để KHÔNG lật AudioSession giữa câu 1 và câu 2)
    public func restoreNormalAudioSession() {
        audioQueue.async { [weak self] in
            guard let self = self else { return }
            if self.isVoiceCallActive() { return }
            self.restoreWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in
                guard let self = self else { return }
                if self.isVoiceCallActive() { return }
                self.playerLock.lock()
                let stillBusy = (self.audioPlayer?.isPlaying == true) || (self.playbackContinuation != nil) || self.isPlaybackActive
                if !stillBusy {
                    self.isTtsSessionActive = false
                }
                self.playerLock.unlock()
                if stillBusy { return }
                let session = AVAudioSession.sharedInstance()
                try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
                BackgroundKeepAliveService.shared.resumeKeepAliveIfRunning()
            }
            self.restoreWorkItem = item
            self.audioQueue.asyncAfter(deadline: .now() + 1.8, execute: item)
        }
    }

    // MARK: - GENERATE SEC-MS-GEC SIGNATURE (CHÍNH XÁC 1:1 THEO ANDROID & PYTHON edge-tts)
    private func generateSecMsGec() -> String {
        var ticks = Date().timeIntervalSince1970
        ticks += Double(winEpoch)
        ticks -= ticks.truncatingRemainder(dividingBy: 300)
        let ticks100ns = ticks * 1e7
        let strToHash = "\(Int64(ticks100ns))\(trustedClientToken)"
        let digest = SHA256.hash(data: Data(strToHash.utf8))
        return digest.map { String(format: "%02X", $0) }.joined()
    }

    // MARK: - TÌM TỆP ÂM THANH GỐC TRONG BUNDLE
    public func getBundledAudioUrl(named name: String) -> URL? {
        let cleanName = name.replacingOccurrences(of: ".mp3", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return nil }

        if let url = Bundle.main.url(forResource: cleanName, withExtension: "mp3", subdirectory: "Audio") {
            return url
        }
        if let url = Bundle.main.url(forResource: cleanName, withExtension: "mp3", subdirectory: "Resources/Audio") {
            return url
        }
        if let url = Bundle.main.url(forResource: cleanName, withExtension: "mp3") {
            return url
        }
        let candidates = [
            Bundle.main.bundleURL.appendingPathComponent("Audio/\(cleanName).mp3"),
            Bundle.main.bundleURL.appendingPathComponent("Resources/Audio/\(cleanName).mp3"),
            Bundle.main.bundleURL.appendingPathComponent("\(cleanName).mp3")
        ]
        for c in candidates {
            if FileManager.default.fileExists(atPath: c.path) {
                return c
            }
        }
        if let allMp3s = Bundle.main.urls(forResourcesWithExtension: "mp3", subdirectory: nil) {
            if let matched = allMp3s.first(where: { $0.deletingPathExtension().lastPathComponent == cleanName }) {
                return matched
            }
        }
        return nil
    }

    // MARK: - 1. PHÁT TỆP ÂM THANH GỐC VTV ĐÓNG GÓI SẴN TRONG BUNDLE (CHẠY NGOÀI MAIN THREAD)
    @discardableResult
    public func playBundledAudio(named name: String) -> Bool {
        guard let finalUrl = getBundledAudioUrl(named: name) else {
            print("[EdgeTtsClient] ⚠️ Không tìm thấy tệp âm thanh gốc '\(name).mp3' trong bundle!")
            return false
        }

        if isVoiceCallActive() {
            print("[EdgeTtsClient] 📞 Đang có cuộc gọi WebRTC -> bỏ qua phát giọng thông báo để bảo vệ micro.")
            return false
        }

        audioQueue.async { [weak self] in
            guard let self = self else { return }
            if self.isVoiceCallActive() { return }
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playback, mode: .default, options: [.duckOthers])
            try? session.setActive(true)

            do {
                let player = try AVAudioPlayer(contentsOf: finalUrl)
                player.delegate = self
                player.volume = 1.0
                player.numberOfLoops = 0
                player.prepareToPlay()

                self.playerLock.lock()
                self.audioPlayer?.stop()
                self.audioPlayer = player
                self.playerLock.unlock()

                let started = player.play()
                print("[EdgeTtsClient] 🎙️ ĐANG PHÁT GIỌNG GỐC VTV CHUẨN: '\(name).mp3' - Bắt đầu: \(started)")
            } catch {
                print("[EdgeTtsClient] ❌ Lỗi phát tệp âm thanh gốc: \(error)")
            }
        }
        return true
    }

    // MARK: - 2. TỔNG HỢP QUA SERVER BACKEND HOẶC MICROSOFT EDGE TTS (GIỌNG NỮ BTV VTV vi-VN-HoaiMyNeural)
    public struct ServerTtsResult {
        public let success: Bool
        public let fileUrl: URL?
        public let isTemporaryFallback: Bool
    }

    private func fetchTtsFromServerDetailed(
        text: String,
        permanentMp3File: URL,
        voice: String = "vi-VN-HoaiMyNeural"
    ) async -> ServerTtsResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ServerTtsResult(success: false, fileUrl: nil, isTemporaryFallback: false) }

        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#")
        guard let encodedText = trimmed.addingPercentEncoding(withAllowedCharacters: allowed),
              let encodedVoice = voice.addingPercentEncoding(withAllowedCharacters: allowed) else {
            return ServerTtsResult(success: false, fileUrl: nil, isTemporaryFallback: false)
        }

        // Gọi Backend server QLTB (/api/tts: ưu tiên Hoài My VTV + fallback nữ Việt offline khi Microsoft 1006)
        let serverUrlStr = "\(ServerConfig.serverBaseUrl)/api/tts?text=\(encodedText)&voice=\(encodedVoice)"
        guard let url = URL(string: serverUrlStr) else {
            return ServerTtsResult(success: false, fileUrl: nil, isTemporaryFallback: false)
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 15.0

        for attempt in 1...2 {
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                if let httpResp = response as? HTTPURLResponse, httpResp.statusCode == 200, data.count > 500 {
                    let contentType = (httpResp.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
                    if !contentType.isEmpty && !contentType.hasPrefix("audio/") {
                        return ServerTtsResult(success: false, fileUrl: nil, isTemporaryFallback: false)
                    }
                    let engine = (httpResp.value(forHTTPHeaderField: "X-TTS-Engine") ?? "").lowercased()
                    let isWav = contentType.contains("wav") || (data.count >= 4 && data[0] == 0x52 && data[1] == 0x49 && data[2] == 0x46 && data[3] == 0x46)
                    let isFallback = isWav || (!engine.isEmpty && !engine.hasPrefix("vtv-neural"))

                    let parent = permanentMp3File.deletingLastPathComponent()
                    try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)

                    // Lưu đúng đuôi .wav cho fallback để AVAudioPlayer nhận diện chuẩn codec RIFF/WAVE và không ghi đè cache vtv_*.mp3
                    let targetUrl: URL
                    if isFallback {
                        let ext = isWav ? "wav" : "mp3"
                        targetUrl = parent.appendingPathComponent("fallback_\(UUID().uuidString.prefix(8)).\(ext)")
                    } else {
                        targetUrl = permanentMp3File
                    }
                    let tmpFile = parent.appendingPathComponent("\(targetUrl.lastPathComponent).tmp")
                    try data.write(to: tmpFile)
                    if FileManager.default.fileExists(atPath: targetUrl.path) {
                        try FileManager.default.removeItem(at: targetUrl)
                    }
                    try FileManager.default.moveItem(at: tmpFile, to: targetUrl)
                    print("[EdgeTtsClient] 🎙️ Tải giọng đọc thành công qua Server (\(data.count) bytes, engine=\(engine.isEmpty ? "vtv" : engine), wav=\(isWav))")
                    return ServerTtsResult(success: true, fileUrl: targetUrl, isTemporaryFallback: isFallback)
                }
                if attempt == 1 {
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    continue
                }
            } catch {
                print("[EdgeTtsClient] ⚠️ Server TTS error (attempt \(attempt)): \(error.localizedDescription)")
                if attempt == 1 {
                    try? await Task.sleep(nanoseconds: 350_000_000)
                }
            }
        }
        return ServerTtsResult(success: false, fileUrl: nil, isTemporaryFallback: false)
    }

    public func fetchTtsFromServer(text: String, outputFile: URL, voice: String = "vi-VN-HoaiMyNeural") async -> Bool {
        let res = await fetchTtsFromServerDetailed(text: text, permanentMp3File: outputFile, voice: voice)
        if res.success, let actual = res.fileUrl {
            if actual.path != outputFile.path {
                try? FileManager.default.removeItem(at: outputFile)
                try? FileManager.default.moveItem(at: actual, to: outputFile)
            }
            return true
        }
        return false
    }

    public func synthesizeToFile(text: String, outputFile: URL, voice: String = "vi-VN-HoaiMyNeural") async -> Bool {
        // Chỉ gọi Server Backend /api/tts (Hoài My Neural chuẩn VTV + cache MD5 trên VPS).
        // Không gọi WebSocket Bing trực tiếp (luôn 403 / timeout 9s gây trễ).
        return await fetchTtsFromServer(text: text, outputFile: outputFile, voice: voice)
    }

    public func synthesizeViaWebSocket(text: String, outputFile: URL, voice: String = "vi-VN-HoaiMyNeural") async -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        let secMsGec = generateSecMsGec()
        let connId = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let urlStr = "wss://speech.platform.bing.com/consumer/speech/synthesize/readaloud/edge/v1" +
            "?TrustedClientToken=\(trustedClientToken)" +
            "&ConnectionId=\(connId)" +
            "&Sec-MS-GEC=\(secMsGec)" +
            "&Sec-MS-GEC-Version=\(secMsGecVersion)"

        guard let url = URL(string: urlStr) else { return false }

        var request = URLRequest(url: url)
        request.timeoutInterval = 12.0
        request.setValue("no-cache", forHTTPHeaderField: "Pragma")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        request.setValue("chrome-extension://jdiccldimpdaibmpdkjnbmckianbfold", forHTTPHeaderField: "Origin")
        request.setValue(
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36 Edg/143.0.0.0",
            forHTTPHeaderField: "User-Agent"
        )
        let muid = UUID().uuidString.replacingOccurrences(of: "-", with: "").uppercased()
        request.setValue("muid=\(muid);", forHTTPHeaderField: "Cookie")

        let wsDelegate = EdgeTtsWebSocketDelegate()
        let config = URLSessionConfiguration.default
        let session = URLSession(configuration: config, delegate: wsDelegate, delegateQueue: nil)
        let task = session.webSocketTask(with: request)

        return await withCheckedContinuation { continuation in
            var audioBuffer = Data()
            var isFinished = false

            func finish(success: Bool) {
                guard !isFinished else { return }
                isFinished = true
                task.cancel(with: .normalClosure, reason: nil)
                session.invalidateAndCancel()

                if success && audioBuffer.count > 500 {
                    do {
                        let parent = outputFile.deletingLastPathComponent()
                        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
                        let tmpFile = parent.appendingPathComponent("\(outputFile.lastPathComponent).tmp")
                        try audioBuffer.write(to: tmpFile)
                        if FileManager.default.fileExists(atPath: outputFile.path) {
                            try FileManager.default.removeItem(at: outputFile)
                        }
                        try FileManager.default.moveItem(at: tmpFile, to: outputFile)
                        continuation.resume(returning: true)
                        return
                    } catch {
                        print("[EdgeTtsClient] Save audio error: \(error)")
                    }
                }
                continuation.resume(returning: false)
            }

            wsDelegate.onError = { err in
                print("[EdgeTtsClient] WebSocket connection error: \(err)")
                finish(success: false)
            }

            wsDelegate.onOpen = {
                let configMsg = "Content-Type:application/json; charset=utf-8\r\nPath:speech.config\r\n\r\n" +
                    "{\"context\":{\"synthesis\":{\"audio\":{\"metadataoptions\":{\"sentenceBoundaryEnabled\":\"false\",\"wordBoundaryEnabled\":\"false\"},\"outputFormat\":\"audio-24khz-48kbitrate-mono-mp3\"}}}}"
                task.send(.string(configMsg)) { err in
                    if err != nil {
                        finish(success: false)
                        return
                    }

                    let reqId = UUID().uuidString.replacingOccurrences(of: "-", with: "")
                    let escaped = trimmed
                        .replacingOccurrences(of: "&", with: "&amp;")
                        .replacingOccurrences(of: "<", with: "&lt;")
                        .replacingOccurrences(of: ">", with: "&gt;")
                        .replacingOccurrences(of: "\"", with: "&quot;")
                        .replacingOccurrences(of: "'", with: "&apos;")
                    let ssml = "<speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='vi-VN'><voice name='\(voice)'><prosody pitch='+0Hz' rate='+0%'>\(escaped)</prosody></voice></speak>"
                    let ssmlMsg = "X-RequestId:\(reqId)\r\nContent-Type:application/ssml+xml\r\nPath:ssml\r\n\r\n\(ssml)"

                    task.send(.string(ssmlMsg)) { sErr in
                        if sErr != nil {
                            finish(success: false)
                        }
                    }
                }
            }

            func receiveNext() {
                task.receive { result in
                    guard !isFinished else { return }
                    switch result {
                    case .success(let msg):
                        switch msg {
                        case .data(let data):
                            if data.count >= 2 {
                                let headerLen = Int(data[0]) << 8 | Int(data[1])
                                let audioStart = 2 + headerLen
                                if audioStart < data.count {
                                    audioBuffer.append(data.subdata(in: audioStart..<data.count))
                                }
                            }
                            receiveNext()
                        case .string(let str):
                            if str.contains("Path:turn.end") {
                                finish(success: true)
                                return
                            }
                            receiveNext()
                        @unknown default:
                            receiveNext()
                        }
                    case .failure(let err):
                        print("[EdgeTtsClient] receive failure: \(err)")
                        finish(success: false)
                    }
                }
            }

            task.resume()
            receiveNext()

            DispatchQueue.global().asyncAfter(deadline: .now() + 10.0) {
                if !isFinished {
                    print("[EdgeTtsClient] WebSocket timeout reached")
                    finish(success: false)
                }
            }
        }
    }

    private func acquirePlaybackSlot() async -> Bool {
        await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            playerLock.lock()
            if !isPlaybackActive {
                isPlaybackActive = true
                playerLock.unlock()
                cont.resume(returning: true)
            } else {
                playbackWaiters.append(cont)
                playerLock.unlock()
            }
        }
    }

    private func releasePlaybackSlot() {
        playerLock.lock()
        if !playbackWaiters.isEmpty {
            let next = playbackWaiters.removeFirst()
            playerLock.unlock()
            next.resume(returning: true)
        } else {
            isPlaybackActive = false
            playerLock.unlock()
        }
    }

    // MARK: - 3. PLAY AUDIO FILE SUSPEND (CHỜ PHÁT XONG HOÀN TOÀN — TUẦN TỰ, CHỐNG NGẮT CÂU ĐẦU & LẮP TIẾNG)
    public func playAudioFileSuspend(url: URL) async {
        guard await acquirePlaybackSlot() else { return }
        defer { releasePlaybackSlot() }

        await withCheckedContinuation { continuation in
            self.audioQueue.async {
                self.restoreWorkItem?.cancel()
                self.restoreWorkItem = nil

                self.playerLock.lock()
                self.currentPlaybackToken &+= 1
                let myToken = self.currentPlaybackToken
                let oldCont = self.playbackContinuation
                self.playbackContinuation = continuation
                let needSessionWarmup = !self.isTtsSessionActive
                self.isTtsSessionActive = true
                self.playerLock.unlock()
                oldCont?.resume()

                if self.isVoiceCallActive() {
                    self.playerLock.lock()
                    if self.currentPlaybackToken == myToken {
                        let cont = self.playbackContinuation
                        self.playbackContinuation = nil
                        self.isTtsSessionActive = false
                        self.playerLock.unlock()
                        cont?.resume()
                    } else {
                        self.playerLock.unlock()
                    }
                    return
                }

                do {
                    if needSessionWarmup {
                        let session = AVAudioSession.sharedInstance()
                        // Dùng mode .default + [.duckOthers] và chờ 180ms cho loa ngoài iPhone thức dậy hoàn toàn trước âm tiết đầu tiên (chống ngắt câu đầu)
                        try? session.setCategory(.playback, mode: .default, options: [.duckOthers])
                        try? session.setActive(true)
                        Thread.sleep(forTimeInterval: 0.18)
                    }

                    let player: AVAudioPlayer
                    if let p = try? AVAudioPlayer(contentsOf: url) {
                        player = p
                    } else {
                        let rawData = try Data(contentsOf: url)
                        player = try AVAudioPlayer(data: rawData)
                    }
                    player.delegate = self
                    player.volume = 1.0
                    player.numberOfLoops = 0
                    player.prepareToPlay()
                    let duration = player.duration

                    self.playerLock.lock()
                    self.audioPlayer?.stop()
                    self.audioPlayer = player
                    self.playerLock.unlock()

                    if player.play() {
                        // Safety timeout gắn theo myToken và chỉ kích hoạt nếu player đã thực sự dừng (không bao giờ cắt ngang VBR MP3 đang đọc!)
                        let safetyDelay = max(duration + 4.0, 12.0)
                        self.audioQueue.asyncAfter(deadline: .now() + safetyDelay) {
                            self.playerLock.lock()
                            guard self.currentPlaybackToken == myToken, self.playbackContinuation != nil else {
                                self.playerLock.unlock()
                                return
                            }
                            if self.audioPlayer?.isPlaying == true {
                                // Nếu player vẫn đang phát thực sự -> gia hạn thêm, tuyệt đối không ngắt
                                self.playerLock.unlock()
                                self.audioQueue.asyncAfter(deadline: .now() + 5.0) {
                                    self.playerLock.lock()
                                    if self.currentPlaybackToken == myToken, self.playbackContinuation != nil, self.audioPlayer?.isPlaying != true {
                                        let cont = self.playbackContinuation
                                        self.playbackContinuation = nil
                                        self.audioPlayer = nil
                                        self.playerLock.unlock()
                                        cont?.resume()
                                        self.restoreNormalAudioSession()
                                    } else {
                                        self.playerLock.unlock()
                                    }
                                }
                                return
                            }
                            let cont = self.playbackContinuation
                            self.playbackContinuation = nil
                            self.audioPlayer = nil
                            self.playerLock.unlock()
                            cont?.resume()
                            self.restoreNormalAudioSession()
                        }
                    } else {
                        self.playerLock.lock()
                        if self.currentPlaybackToken == myToken {
                            let cont = self.playbackContinuation
                            self.playbackContinuation = nil
                            self.audioPlayer = nil
                            self.playerLock.unlock()
                            cont?.resume()
                        } else {
                            self.playerLock.unlock()
                        }
                    }
                } catch {
                    print("[EdgeTtsClient] Play audio error: \(error)")
                    self.playerLock.lock()
                    if self.currentPlaybackToken == myToken {
                        let cont = self.playbackContinuation
                        self.playbackContinuation = nil
                        self.audioPlayer = nil
                        self.playerLock.unlock()
                        cont?.resume()
                    } else {
                        self.playerLock.unlock()
                    }
                }
            }
        }
    }

    public func playBundledAudioSuspend(named name: String) async {
        guard let finalUrl = getBundledAudioUrl(named: name) else {
            print("[EdgeTtsClient] ⚠️ Không tìm thấy tệp bundle '\(name).mp3'")
            return
        }
        await playAudioFileSuspend(url: finalUrl)
    }

    // MARK: - 4. PHÁT ÂM THANH ASYNC ĐỒNG BỘ 1:1 THEO ANDROID (ƯU TIÊN ONLINE TTS -> DỰ PHÒNG BUNDLE)
    public func speakSuspend(text: String, fallbackBundledName: String? = nil, voice: String = "vi-VN-HoaiMyNeural") async {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }

        let md5 = Insecure.MD5.hash(data: Data(clean.utf8)).map { String(format: "%02x", $0) }.joined()
        guard let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return }
        let ttsDir = cacheDir.appendingPathComponent("tts_cache")
        try? FileManager.default.createDirectory(at: ttsDir, withIntermediateDirectories: true)
        let audioFile = ttsDir.appendingPathComponent("vtv_\(md5).mp3")

        var hasAudio = false
        if FileManager.default.fileExists(atPath: audioFile.path) {
            if let attrs = try? FileManager.default.attributesOfItem(atPath: audioFile.path),
               let size = attrs[.size] as? Int64, size > 500 {
                hasAudio = true
            } else {
                try? FileManager.default.removeItem(at: audioFile)
            }
        }

        // 1. ƯU TIÊN SỐ 1: Tổng hợp giọng Nữ BTV Hoài My Neural (hoặc giọng nữ Việt offline khi Microsoft 1006)
        if hasAudio && FileManager.default.fileExists(atPath: audioFile.path) {
            await playAudioFileSuspend(url: audioFile)
            return
        }

        let serverRes = await fetchTtsFromServerDetailed(text: clean, permanentMp3File: audioFile, voice: voice)
        if serverRes.success, let playUrl = serverRes.fileUrl, FileManager.default.fileExists(atPath: playUrl.path) {
            await playAudioFileSuspend(url: playUrl)
            if serverRes.isTemporaryFallback {
                try? FileManager.default.removeItem(at: playUrl)
            }
            return
        }

        // 2. DỰ PHÒNG KHI OFFLINE / MẤT MẠNG: 100% tệp âm thanh VTV gốc đóng gói sẵn trong Bundle (KHÔNG dùng giọng robot AVSpeechSynthesizer)
        if let bundled = fallbackBundledName {
            await playBundledAudioSuspend(named: bundled)
            return
        }
        let lower = clean.lowercased()
        let smartFallback: String
        if lower.contains("đánh giá") {
            smartFallback = "voice_rating_received"
        } else if lower.contains("xử lý xong") || lower.contains("nghiệm thu") || lower.contains("hoàn tất") {
            smartFallback = "voice_ticket_resolved"
        } else if lower.contains("điều phối") || lower.contains("khẩn cấp") {
            smartFallback = "voice_dispatch_urgent"
        } else {
            smartFallback = "voice_new_ticket"
        }
        await playBundledAudioSuspend(named: smartFallback)
    }

    public func speak(text: String, fallbackBundledName: String? = nil, voice: String = "vi-VN-HoaiMyNeural") {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        playerLock.lock()
        // Giữ tối đa 3 câu trong hàng đợi, tránh xếp chồng quá dài nhưng không cắt ngang câu đang đọc
        if speechQueue.count >= 3 {
            speechQueue.removeFirst()
        }
        speechQueue.append((text: clean, fallback: fallbackBundledName, voice: voice))
        let shouldStart = !isProcessingQueue
        if shouldStart { isProcessingQueue = true }
        playerLock.unlock()

        if shouldStart {
            Task {
                await self.drainSpeechQueue()
            }
        }
    }

    private func drainSpeechQueue() async {
        while true {
            playerLock.lock()
            if speechQueue.isEmpty {
                isProcessingQueue = false
                playerLock.unlock()
                return
            }
            let nextItem = speechQueue.removeFirst()
            playerLock.unlock()
            await self.speakSuspend(text: nextItem.text, fallbackBundledName: nextItem.fallback, voice: nextItem.voice)
        }
    }

    // MARK: - DỰ PHÒNG GIỌNG ĐỌC HỆ THỐNG
    private func speakFallback(text: String) {
        if !Thread.isMainThread {
            DispatchQueue.main.async {
                self.speakFallback(text: text)
            }
            return
        }

        if text.hasPrefix("vtv_") || text.hasSuffix(".mp3") ||
           (text.count >= 24 && text.range(of: "^[a-f0-9_.-]+$", options: .regularExpression) != nil) {
            return
        }

        if fallbackSynthesizer == nil {
            fallbackSynthesizer = AVSpeechSynthesizer()
        }
        if fallbackSynthesizer?.isSpeaking == true {
            fallbackSynthesizer?.stopSpeaking(at: .immediate)
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "vi-VN")
        utterance.rate = 0.50
        utterance.volume = 1.0
        fallbackSynthesizer?.speak(utterance)
    }

    private var playedBroadcastIds: Set<String> = []

    /// Đọc giọng Hoài My VTV (/api/tts) khi người dùng nhận Thông báo phát sóng có bật enableVoiceRead.
    /// Hỗ trợ nguyên văn `prewarmedSpeech` từ Server APNs push để trúng cache ngay lập tức (~65ms)
    /// và tự gỡ khỏi `playedBroadcastIds` nếu lần đầu lỗi mạng để kênh còn lại (Push/Polling) đọc bù.
    public func speakBroadcastNotification(
        notifId: String,
        title: String,
        message: String,
        type: String = "INFO",
        prewarmedSpeech: String? = nil
    ) {
        let mode = (UserDefaults.standard.string(forKey: "key_voice_notification_mode") ?? "REPEAT").uppercased()
        if mode == "OFF" { return }
        if isVoiceCallActive() { return }

        let cleanId = notifId.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanId.isEmpty {
            playerLock.lock()
            let inserted = playedBroadcastIds.insert(cleanId).inserted
            playerLock.unlock()
            if !inserted { return }
        }

        let trimmedPrewarmed = (prewarmedSpeech ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let speech: String
        if !trimmedPrewarmed.isEmpty {
            speech = trimmedPrewarmed
        } else {
            func cleanSpeech(_ raw: String) -> String {
                var s = raw.replacingOccurrences(of: "https?://\\S+", with: "", options: [.regularExpression, .caseInsensitive])
                s = s.unicodeScalars.filter { !($0.value >= 0x1F300 && $0.value <= 0x1FAFF) && !($0.value >= 0x2600 && $0.value <= 0x27BF) }.map { String($0) }.joined()
                return s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
            }

            let upper = type.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let prefix: String
            switch upper {
            case "WARNING": prefix = "Cảnh báo từ hệ thống"
            case "MAINTENANCE": prefix = "Thông báo bảo trì hệ thống"
            default: prefix = "Thông báo từ hệ thống"
            }

            let parts = [prefix, cleanSpeech(title), cleanSpeech(message)].filter { !$0.isEmpty }
            let combined = parts.joined(separator: ". ").replacingOccurrences(of: "\\.\\s*\\.", with: ".", options: .regularExpression)
            speech = combined.count > 280 ? String(combined.prefix(277)) + "..." : combined
        }

        guard !speech.isEmpty else {
            if !cleanId.isEmpty {
                playerLock.lock()
                playedBroadcastIds.remove(cleanId)
                playerLock.unlock()
            }
            return
        }

        Task {
            let md5 = Insecure.MD5.hash(data: Data(speech.utf8)).map { String(format: "%02x", $0) }.joined()
            guard let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return }
            let ttsDir = cacheDir.appendingPathComponent("tts_cache")
            try? FileManager.default.createDirectory(at: ttsDir, withIntermediateDirectories: true)
            let permanentFile = ttsDir.appendingPathComponent("vtv_\(md5).mp3")

            if FileManager.default.fileExists(atPath: permanentFile.path),
               let attrs = try? FileManager.default.attributesOfItem(atPath: permanentFile.path),
               let size = attrs[.size] as? Int64, size > 500 {
                await self.playAudioFileSuspend(url: permanentFile)
                return
            }

            let res = await self.fetchTtsFromServerDetailed(text: speech, permanentMp3File: permanentFile, voice: "vi-VN-HoaiMyNeural")
            if res.success, let playUrl = res.fileUrl, FileManager.default.fileExists(atPath: playUrl.path) {
                await self.playAudioFileSuspend(url: playUrl)
                if res.isTemporaryFallback {
                    try? FileManager.default.removeItem(at: playUrl)
                }
            } else if !cleanId.isEmpty {
                // Cho phép thử lại ở lần poll/push kế tiếp nếu mạng lỗi tạm thời
                self.playerLock.lock()
                self.playedBroadcastIds.remove(cleanId)
                self.playerLock.unlock()
            }
        }
    }

    public func stop() {
        audioQueue.async { [weak self] in
            guard let self = self else { return }
            self.playerLock.lock()
            self.audioPlayer?.stop()
            self.audioPlayer = nil
            let cont = self.playbackContinuation
            self.playbackContinuation = nil
            let waiters = self.playbackWaiters
            self.playbackWaiters.removeAll()
            self.speechQueue.removeAll()
            self.isPlaybackActive = false
            self.playerLock.unlock()

            cont?.resume()
            for w in waiters { w.resume(returning: false) }

            if self.fallbackSynthesizer?.isSpeaking == true {
                self.fallbackSynthesizer?.stopSpeaking(at: .immediate)
            }
            self.restoreNormalAudioSession()
        }
    }
}
