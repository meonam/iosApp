import Foundation
import AVFoundation
import AudioToolbox
import UIKit
import UserNotifications

// MARK: - VOICE NOTIFICATION HELPER (ĐỒNG BỘ 1:1 VỚI VOICENOTIFICATIONHELPER.KT TRÊN ANDROID)
public class VoiceNotificationHelper: NSObject, AVSpeechSynthesizerDelegate {
    public static let shared = VoiceNotificationHelper()

    private lazy var synthesizer: AVSpeechSynthesizer = {
        let s = AVSpeechSynthesizer()
        s.delegate = self
        return s
    }()
    private var vietnameseVoice: AVSpeechSynthesisVoice?

    // Thời điểm ứng dụng khởi chạy (ms) - Tránh đọc dồn thông báo cũ
    public let appStartTime: Int64 = Int64(Date().timeIntervalSince1970 * 1000)

    // Theo dõi các ticket đã phát giọng nói
    private var isFirstFetch: Bool = true
    private var seenTicketIds = Set<String>()
    private var seenDispatches: [String: Int64] = [:]
    private var seenRatings: [String: Int64] = [:]
    private var seenResolved: [String: Int64] = [:]
    private var seenHandoffs: [String: Int64] = [:]
    private var resolvedOrClosedTicketIds = Set<String>()

    // Vòng lặp cảnh báo lặp lại (Repeating Alert cho Lệnh Điều Phối)
    private var alertTask: Task<Void, Never>? = nil
    public private(set) var activeAlertTicketId: String? = nil
    public private(set) var activeAlertType: String? = nil
    private var backgroundTaskId: UIBackgroundTaskIdentifier = .invalid

    // Hàng đợi thông báo giọng nói tuần tự (Đồng bộ 1:1 helpdeskQueue trên Android)
    public struct NotificationQueueItem {
        let ticketId: String
        let speechText: String
        let fallbackBundledName: String?
        let type: String
        let enqueuedAt: TimeInterval
    }
    private var notificationQueue: [NotificationQueueItem] = []
    private var isQueueWorkerRunning = false
    private let queueLock = NSLock()
    private var processedNotificationKeys = Set<String>()

    // MARK: - CẤU HÌNH GIỌNG NÓI & ĐIỀU KHIỂN TỪ ADMIN
    // Luôn bật giọng đọc trên thiết bị (không cho người dùng tự ý tắt loa cục bộ; chỉ tuân theo cấu hình tập trung từ Admin)
    public var isVoiceEnabled: Bool {
        true
    }

    public var isSoundEnabled: Bool {
        true
    }

    public var voiceNotificationMode: String {
        get { UserDefaults.standard.string(forKey: "key_voice_notification_mode") ?? "REPEAT" }
        set { UserDefaults.standard.set(newValue, forKey: "key_voice_notification_mode") }
    }

    public var effectiveVoiceMode: String {
        let devEnabled = UserDefaults.standard.object(forKey: "key_dev_portal_voice_enabled") as? Bool ?? true
        if !devEnabled || !isSoundEnabled || !isVoiceEnabled { return "OFF" }
        let devMode = UserDefaults.standard.string(forKey: "key_dev_portal_voice_mode") ?? "REPEAT"
        if devMode == "OFF" { return "OFF" }
        let localMode = voiceNotificationMode
        if localMode == "OFF" { return "OFF" }
        if devMode == "ONCE" || localMode == "ONCE" { return "ONCE" }
        return "REPEAT"
    }

    private var lastSyncCompanyId: String = ""
    private var lastSyncIdToken: String = ""
    private var sseConfigObserver: NSObjectProtocol? = nil
    private let audioSessionQueue = DispatchQueue(label: "com.saigoncoop.qltb.voice.audiosession", qos: .utility)
    private let ticketProcessingQueue = DispatchQueue(label: "com.saigoncoop.qltb.voice.process", qos: .utility)

    private override init() {
        super.init()

        sseConfigObserver = NotificationCenter.default.addObserver(
            forName: SseRealtimeClient.didReceiveChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self = self,
                  let col = note.userInfo?["collectionPath"] as? String else { return }
            let lower = col.lowercased()
            if lower.contains("system_config") || lower.hasSuffix("/config") || lower == "config" {
                let comp = self.lastSyncCompanyId
                let tok = self.lastSyncIdToken
                if !comp.isEmpty {
                    self.syncAdminConfig(companyId: comp, idToken: tok)
                }
            }
        }
    }

    public func configureAudioSession() {
        audioSessionQueue.async {
            let inCall = WebRtcCallManager.shared.isCallPresented ||
                (WebRtcCallManager.shared.callState != .idle && WebRtcCallManager.shared.callState != .ended) ||
                IncomingCallManager.shared.isCallPresented
            if inCall || EdgeTtsClient.shared.isCurrentlyPlaying { return }
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playback, mode: .default, options: [.duckOthers])
                try session.setActive(true, options: [])
            } catch {
                print("[VoiceNotificationHelper] Configure audio session error: \(error)")
            }
        }
    }

    // MARK: - BACKGROUND TASK MANAGEMENT (GIỮ APP HOẠT ĐỘNG TRONG NỀN KHI CẢNH BÁO)
    private func beginBackgroundTask() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if self.backgroundTaskId == .invalid && UIApplication.shared.applicationState == .background {
                self.backgroundTaskId = UIApplication.shared.beginBackgroundTask(withName: "QLTB_Voice_Alert") { [weak self] in
                    self?.endBackgroundTask()
                }
            }
        }
    }

    private func endBackgroundTask() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if self.backgroundTaskId != .invalid {
                UIApplication.shared.endBackgroundTask(self.backgroundTaskId)
                self.backgroundTaskId = .invalid
            }
        }
    }

    // MARK: - RUNG THIẾT BỊ MẠNH MẼ (HAPTIC & PHYSICAL VIBRATION ĐỒNG BỘ ANDROID)
    public func triggerVibration() {
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
        DispatchQueue.main.async {
            let impact = UIImpactFeedbackGenerator(style: .heavy)
            impact.prepare()
            impact.impactOccurred()
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
            let impact = UIImpactFeedbackGenerator(style: .heavy)
            impact.prepare()
            impact.impactOccurred()
        }
    }

    // MARK: - ĐỒNG BỘ CẤU HÌNH ADMIN TỪ FIRESTORE (companies/{cid}/system_config/system_toggle_config)
    public func syncAdminConfig(companyId: String, idToken: String = "") {
        guard !companyId.isEmpty else { return }
        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        self.lastSyncCompanyId = cleanComp
        if !idToken.isEmpty {
            self.lastSyncIdToken = idToken
        }
        let effectiveToken = idToken.isEmpty ? self.lastSyncIdToken : idToken
        let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/system_config/system_toggle_config"
        guard let url = URL(string: urlStr) else { return }

        Task {
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            if !effectiveToken.isEmpty {
                request.setValue("Bearer \(effectiveToken)", forHTTPHeaderField: "Authorization")
            }
            request.timeoutInterval = 8.0

            do {
                var targetData: Data? = nil
                let (data, response) = try await URLSession.shared.data(for: request)
                if let httpResp = response as? HTTPURLResponse, httpResp.statusCode == 200 {
                    targetData = data
                } else if let fallbackUrl = URL(string: "\(ServerConfig.documentsBaseUrl)/system_config/system_toggle_config") {
                    var fbReq = URLRequest(url: fallbackUrl)
                    if !effectiveToken.isEmpty { fbReq.setValue("Bearer \(effectiveToken)", forHTTPHeaderField: "Authorization") }
                    fbReq.timeoutInterval = 8.0
                    let (fbData, fbResp) = try await URLSession.shared.data(for: fbReq)
                    if let fbHttp = fbResp as? HTTPURLResponse, fbHttp.statusCode == 200 {
                        targetData = fbData
                    }
                }

                if let validData = targetData,
                   let json = try? JSONSerialization.jsonObject(with: validData) as? [String: Any],
                   let fields = json["fields"] as? [String: Any] {
                    let mode = DatabaseHelper.getString(fields, "voiceNotificationMode")
                    let soundEnabled = DatabaseHelper.getBool(fields["enableNotificationSound"] as? [String: Any], defaultValue: true)
                    let notifyNewTicket = DatabaseHelper.getBool(fields["notifyNewSupportTicket"] as? [String: Any], defaultValue: true)
                    let confirmDelete = DatabaseHelper.getBool(fields["confirmBeforeDelete"] as? [String: Any], defaultValue: true)

                    let cleanMode = mode.isEmpty ? "REPEAT" : mode.uppercased()
                    UserDefaults.standard.set(cleanMode, forKey: "key_dev_portal_voice_mode")
                    UserDefaults.standard.set(soundEnabled, forKey: "key_dev_portal_voice_enabled")
                    UserDefaults.standard.set(notifyNewTicket, forKey: "key_notify_new_support_ticket")
                    UserDefaults.standard.set(confirmDelete, forKey: "key_confirm_before_delete")
                }
            } catch {
                print("[VoiceNotificationHelper] Sync admin config error: \(error)")
            }
        }
    }

    // MARK: - THẢ HEADS-UP BANNER TỪ ĐỈNH MÀN HÌNH XUỐNG KÈM ACTION
    public func showHeadsUpNotification(
        title: String,
        message: String,
        ticketId: String,
        actionTitle: String = "",
        actionType: String = ""
    ) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = message
        // Khi bật giọng đọc Hoài My VTV, tắt tiếng "ting" cục bộ để tránh iOS bắn AVAudioSession interruption làm ngắt câu đầu / lắp tiếng
        content.sound = (isVoiceEnabled && effectiveVoiceMode != "OFF") ? nil : UNNotificationSound.default
        content.userInfo = ["ticketId": ticketId, "actionType": actionType]
        if #available(iOS 15.0, *) {
            content.interruptionLevel = .timeSensitive
            content.relevanceScore = 1.0
        }
        if !actionType.isEmpty {
            content.categoryIdentifier = actionType == "ACK_DISPATCH" ? "DISPATCH_ALERT" : "NEW_TICKET_ALERT"
        }

        let notifId = "qltb_\(ticketId)_\(actionType)_\(Int(Date().timeIntervalSince1970))"
        let request = UNNotificationRequest(
            identifier: notifId,
            content: content,
            trigger: nil // Gửi ngay tức thì
        )

        UNUserNotificationCenter.current().add(request) { error in
            if let error = error {
                print("[VoiceNotificationHelper] Notification error: \(error)")
            }
        }
    }

    // MARK: - LÀM SẠCH VÀ CHUYỂN ĐỔI MÃ ĐƠN VỊ THÀNH TÊN SIÊU THỊ TỰ NHIÊN
    public func cleanDonViName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "điểm Onsite" }

        // 1. Phân giải nhanh qua CoopmartDirectory
        if let store = CoopmartDirectory.resolveLocation(trimmed) {
            var name = store.name
            name = name.replacingOccurrences(of: "(?i)^CO\\.?OPMART\\s*", with: "Coopmart ", options: .regularExpression)
            name = name.replacingOccurrences(of: "(?i)^CO\\.?OPFOOD\\s*", with: "Coopfood ", options: .regularExpression)
            name = name.replacingOccurrences(of: "(?i)^CO\\.?OPSMILE\\s*", with: "Coopsmile ", options: .regularExpression)
            name = name.replacingOccurrences(of: "(?i)^CO\\.?OPXTRA\\s*", with: "Coopxtra ", options: .regularExpression)
            return name
        }

        // 2. Dọn dẹp tiền tố mã đơn vị như "[047] - ", "047 - ", "CTY - ", "Đơn vị: " (CHỈ cắt mã số hoặc CTY, KHÔNG cắt nhầm "Co." trong "Co.opFood" / "Co.opmart")
        var cleaned = trimmed
        cleaned = cleaned.replacingOccurrences(of: "(?i)^\\[?(?:[0-9]{2,5}|CTY)\\]?\\s*[-_:–.]\\s*", with: "", options: .regularExpression)
        cleaned = cleaned.replacingOccurrences(of: "(?i)^(don vi|chi nhanh|st|kho|van phong)\\s*:\\s*", with: "", options: .regularExpression)
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)

        if let store2 = CoopmartDirectory.resolveLocation(cleaned) {
            var name = store2.name
            name = name.replacingOccurrences(of: "(?i)^CO\\.?OPMART\\s*", with: "Coopmart ", options: .regularExpression)
            return name
        }

        return cleaned.isEmpty ? trimmed : cleaned
    }

    // MARK: - CHUẨN HÓA NGỮ ÂM TIẾNG VIỆT (ĐỒNG BỘ 1:1 normalizeVietnameseSpeech TRÊN ANDROID)
    public func normalizeVietnameseSpeech(_ text: String) -> String {
        guard !text.isEmpty else { return "" }
        var t = text

        // 1. Dọn dẹp URL, domain, đuôi email
        t = t.replacingOccurrences(of: "(?i)@[a-zA-Z0-9.-]+\\.[a-zA-Z]{2,}", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bhttps?://\\S+", with: "", options: .regularExpression)

        // 2. Hệ thống siêu thị Saigon Co.op
        t = t.replacingOccurrences(of: "(?i)\\bCo\\.?op\\s*mart\\b", with: "Cô-ốp-mát", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bCoopmart\\b", with: "Cô-ốp-mát", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bCo\\.?op\\s*food\\b", with: "Cô-ốp-phút", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bCoopfood\\b", with: "Cô-ốp-phút", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bCo\\.?op\\s*smile\\b", with: "Cô-ốp-xờ-mai", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bCoopsmile\\b", with: "Cô-ốp-xờ-mai", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bCo\\.?op\\s*xtra\\b", with: "Cô-ốp-ét-tra", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bCoopxtra\\b", with: "Cô-ốp-ét-tra", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bFood\\s*cosa\\b", with: "Phút-cô-sa", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bFinelife\\b", with: "Phai-lai", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bSense\\s*city\\b", with: "Sen-xi-ti", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bGiga\\s*mall\\b", with: "Gi-ga-mon", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bGold\\s*silk\\b", with: "Gôn-siu", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bGolden\\s*silk\\b", with: "Gôn-đần Siu", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bVictoria\\b", with: "Víc-to-ri-a", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bSC\\s*Vivo\\s*City\\b", with: "Ét-xi Vi-vô Xi-ti", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bVivo\\s*City\\b", with: "Vi-vô Xi-ti", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bOn[- ]?site\\b", with: "On-sai", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\bSCA\\b", with: "Ét-xi-ê", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\bVPLH\\b", with: "Văn phòng Liên hiệp", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\bVPKV\\b", with: "Văn phòng khu vực", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\bTTPP\\b", with: "Trung tâm phân phối", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\bKDC\\b", with: "Khu dân cư", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\bKCN\\b", with: "Khu công nghiệp", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\bKĐT\\b", with: "Khu đô thị", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\bCC\\b", with: "Chung cư", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\bSG\\b", with: "Sài Gòn", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bHTV\\s*Co\\.?op\\b", with: "Hát Tê Vê Cô ốp", options: .regularExpression)

        // 3. Kênh và công nghệ
        t = t.replacingOccurrences(of: "(?i)\\bZalo\\b", with: "Da-lô", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bEmail\\b", with: "I-meo", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\bOA\\b", with: "Doanh nghiệp", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bApp\\b", with: "Ứng dụng", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bKTV\\b", with: "Kỹ thuật viên", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bCNTT\\b", with: "Công nghệ thông tin", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bCĐS\\b", with: "Chuyển đổi số", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\bIT\\b", with: "Ai-ti", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bSLA\\b", with: "Thời hạn cam kết", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\bOT\\b", with: "Tăng ca", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bCheck[- ]?in\\b", with: "Điểm danh vào ca", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bCheck[- ]?out\\b", with: "Điểm danh tan ca", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bTickets?\\b", with: "Phiếu yêu cầu", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bAdmin\\b", with: "Quản trị viên", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bHelpdesk\\b", with: "Bộ phận hỗ trợ", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bOffline\\b", with: "Mất kết nối", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bOnline\\b", with: "Trực tuyến", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\bPOS\\b", with: "Máy pốt", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bCall\\b", with: "Cuộc gọi", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bHotline\\b", with: "Đường dây nóng", options: .regularExpression)

        // 4. Đơn vị hành chính (khớp chữ viết hoa để tránh đụng từ thường)
        t = t.replacingOccurrences(of: "\\bHTX\\b", with: "Hợp tác xã", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\bTP\\.?\\s*HCM\\b", with: "Thành phố Hồ Chí Minh", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\bTP\\.\\s*", with: "Thành phố ", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\bTX\\.\\s*", with: "Thị xã ", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\bTT\\.\\s*", with: "Thị trấn ", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\bCN\\b", with: "Chi nhánh", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\bCH\\b", with: "Cửa hàng", options: .regularExpression)

        // 5. Chống đọc đánh vần chữ HOA >= 4 ký tự & dọn ký tự thừa
        if let allCapsRegex = try? NSRegularExpression(pattern: "\\b([A-Z]{4,})\\b", options: []) {
            let keepAcronyms: Set<String> = ["CNTT", "TPHCM", "VPLH", "VPKV", "TTPP", "HTVC"]
            let nsStr = t as NSString
            let matches = allCapsRegex.matches(in: t, options: [], range: NSRange(location: 0, length: nsStr.length))
            var mutable = t
            for match in matches.reversed() {
                if let r = Range(match.range, in: mutable) {
                    let word = String(mutable[r])
                    if !keepAcronyms.contains(word) {
                        let titled = word.prefix(1).uppercased() + word.dropFirst().lowercased()
                        mutable.replaceSubrange(r, with: titled)
                    }
                }
            }
            t = mutable
        }
        t = t.replacingOccurrences(of: "[#*_\\[\\]()~`><]", with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - PHÁT GIỌNG ĐỌC NEURAL BTV VTV HOÀI MY (ÂM LƯỢNG LỚN TỐI ĐA)
    public func speak(text: String, fallbackBundledName: String? = nil) {
        guard isVoiceEnabled else { return }
        let cleanText = normalizeVietnameseSpeech(text)
        guard !cleanText.isEmpty else { return }

        // Cấu hình Session đảm bảo phát qua Loa Ngoài cực đại
        configureAudioSession()

        // Ưu tiên chuẩn giọng Nữ BTV VTV (vi-VN-HoaiMyNeural) kết hợp tệp âm thanh gốc R.raw
        EdgeTtsClient.shared.speak(text: cleanText, fallbackBundledName: fallbackBundledName, voice: "vi-VN-HoaiMyNeural")
    }

    public func playProximityVoice(notifId: String, speechText: String) {
        let clean = speechText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        enqueueNotification(ticketId: notifId, speechText: clean, fallbackBundledName: nil, type: "PROXIMITY")
    }

    // MARK: - HÀNG ĐỢI THÔNG BÁO GIỌNG NÓI TUẦN TỰ (ĐỒNG BỘ 1:1 VỚI ANDROID)
    private func enqueueNotification(ticketId: String, speechText: String, fallbackBundledName: String?, type: String) {
        queueLock.lock()
        let dedupKey = "\(type)_\(ticketId)"
        if processedNotificationKeys.contains(dedupKey) {
            queueLock.unlock()
            return
        }
        processedNotificationKeys.insert(dedupKey)
        if notificationQueue.count >= 3 {
            notificationQueue.removeFirst(notificationQueue.count - 2)
        }
        notificationQueue.append(NotificationQueueItem(ticketId: ticketId, speechText: speechText, fallbackBundledName: fallbackBundledName, type: type, enqueuedAt: Date().timeIntervalSince1970))
        queueLock.unlock()

        processNextQueueItem()
    }

    private func processNextQueueItem() {
        queueLock.lock()
        guard !isQueueWorkerRunning, !notificationQueue.isEmpty else {
            queueLock.unlock()
            return
        }
        isQueueWorkerRunning = true
        let item = notificationQueue.removeFirst()
        queueLock.unlock()

        // Bỏ qua các thông báo đã nằm chờ quá 90 giây (chống đọc dồn các thông báo cũ)
        if Date().timeIntervalSince1970 - item.enqueuedAt > 90.0 {
            queueLock.lock()
            isQueueWorkerRunning = false
            let hasMoreStale = !notificationQueue.isEmpty
            queueLock.unlock()
            if hasMoreStale { processNextQueueItem() }
            return
        }

        beginBackgroundTask()

        Task { [weak self] in
            guard let self = self else { return }

            // Nếu đang có cảnh báo điều phối khẩn cấp (activeAlertTicketId != nil), nhường ưu tiên
            if self.activeAlertTicketId != nil && self.activeAlertType == "DISPATCH" {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                self.queueLock.lock()
                self.isQueueWorkerRunning = false
                self.queueLock.unlock()
                self.processNextQueueItem()
                return
            }

            // Nếu item là NEW_TICKET hoặc HANDOVER nhưng vé đã được xử lý xong/đóng/đánh giá: Bỏ qua tuyệt đối
            let cleanId = item.ticketId.trimmingCharacters(in: .whitespacesAndNewlines)
            if (item.type == "NEW_TICKET" || item.type == "HANDOVER") && !cleanId.isEmpty && self.resolvedOrClosedTicketIds.contains(cleanId) {
                print("[VoiceNotificationHelper] ⏭️ Bỏ qua giọng nói \(item.type) vì vé #\(cleanId) đã được xử lý / đóng / đánh giá")
                self.queueLock.lock()
                self.isQueueWorkerRunning = false
                self.queueLock.unlock()
                self.processNextQueueItem()
                return
            }

            let mode = self.effectiveVoiceMode
            if self.isVoiceEnabled && mode != "OFF" {
                self.triggerVibration()
                let cleanSpeech = self.normalizeVietnameseSpeech(item.speechText)

                if item.type == "NEW_TICKET" {
                    if item.fallbackBundledName == "voice_new_ticket_email" {
                        // Kênh Email: Chỉ phát âm thanh mở đầu
                        await EdgeTtsClient.shared.playBundledAudioSuspend(named: "voice_new_ticket_email")
                        if mode == "REPEAT" {
                            try? await Task.sleep(nanoseconds: 400_000_000)
                            await EdgeTtsClient.shared.playBundledAudioSuspend(named: "voice_new_ticket_email")
                        }
                    } else {
                        // CÂU 1 (LUÔN PHÁT TRƯỚC 1 LẦN): "Bạn có yêu cầu hỗ trợ mới cần tiếp nhận"
                        if let bundled = item.fallbackBundledName {
                            await EdgeTtsClient.shared.playBundledAudioSuspend(named: bundled)
                            try? await Task.sleep(nanoseconds: 400_000_000)
                        }

                        // CÂU 2 (TÊN ĐƠN VỊ CẦN HỖ TRỢ): "[Đơn vị] cần hỗ trợ" qua giọng Hoài My Neural (dự phòng fallback nếu offline)
                        await EdgeTtsClient.shared.speakSuspend(text: cleanSpeech, fallbackBundledName: item.fallbackBundledName)

                        // Nếu cấu hình REPEAT: Nghỉ 800ms rồi lặp lại CÂU 2 (tên đơn vị) - KHÔNG lặp lại Câu 1 intro để tránh vấp
                        if mode == "REPEAT" {
                            try? await Task.sleep(nanoseconds: 800_000_000)
                            await EdgeTtsClient.shared.speakSuspend(text: cleanSpeech, fallbackBundledName: item.fallbackBundledName)
                        }
                    }
                } else if item.type == "PROXIMITY" {
                    // Cảnh báo tiệm cận 300m / 80m: nhường 1.2s cho tiếng Push rồi đọc 2 lần tuần tự qua hàng đợi (không chồng tiếng)
                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                    await EdgeTtsClient.shared.speakSuspend(text: cleanSpeech, fallbackBundledName: nil)
                    try? await Task.sleep(nanoseconds: 900_000_000)
                    await EdgeTtsClient.shared.speakSuspend(text: cleanSpeech, fallbackBundledName: nil)
                } else if item.type == "TICKET_RATED" {
                    // Đánh giá: Đọc câu chi tiết trọn vẹn "Đơn vị ... vừa đánh giá X sao", đồng bộ 1:1 Android & Web
                    await EdgeTtsClient.shared.speakSuspend(text: cleanSpeech, fallbackBundledName: item.fallbackBundledName)
                    if mode == "REPEAT" {
                        try? await Task.sleep(nanoseconds: 600_000_000)
                        await EdgeTtsClient.shared.speakSuspend(text: cleanSpeech, fallbackBundledName: item.fallbackBundledName)
                    }
                } else if item.type == "TICKET_RESOLVED" {
                    // KTV Báo xử lý xong: Phát trực tiếp câu hoàn chỉnh, nếu offline fallback về file VTV gốc trong bundle
                    await EdgeTtsClient.shared.speakSuspend(text: cleanSpeech, fallbackBundledName: "voice_ticket_resolved")
                    if mode == "REPEAT" {
                        try? await Task.sleep(nanoseconds: 600_000_000)
                        await EdgeTtsClient.shared.speakSuspend(text: cleanSpeech, fallbackBundledName: "voice_ticket_resolved")
                    }
                } else {
                    // CÂU 1: Đọc và CHỜ HOÀN TẤT
                    await EdgeTtsClient.shared.speakSuspend(text: cleanSpeech, fallbackBundledName: item.fallbackBundledName)

                    // Nếu cấu hình REPEAT: Nghỉ 800ms rồi lặp lại CÂU 2 và CHỜ HOÀN TẤT
                    if mode == "REPEAT" {
                        try? await Task.sleep(nanoseconds: 800_000_000)
                        await EdgeTtsClient.shared.speakSuspend(text: cleanSpeech, fallbackBundledName: item.fallbackBundledName)
                    }
                }

                try? await Task.sleep(nanoseconds: 600_000_000)
            }

            self.queueLock.lock()
            self.isQueueWorkerRunning = false
            let hasMore = !self.notificationQueue.isEmpty
            self.queueLock.unlock()

            if hasMore {
                self.processNextQueueItem()
            } else {
                if self.activeAlertTicketId == nil {
                    self.endBackgroundTask()
                }
            }
        }
    }

    // MARK: - VÒNG LẶP CẢNH BÁO LẶP LẠI (CHO ĐẾN KHI TIẾP NHẬN HOẶC THEO CẤU HÌNH ADMIN)
    private func startRepeatingAlert(
        ticketId: String,
        speechText: String,
        type: String,
        fallbackBundledName: String? = "voice_dispatch_urgent",
        intervalSeconds: Double = 8.0
    ) {
        if activeAlertTicketId == ticketId && alertTask != nil {
            return
        }

        if activeAlertTicketId != nil {
            stopAlert(ticketId: activeAlertTicketId)
        }

        activeAlertTicketId = ticketId
        activeAlertType = type

        beginBackgroundTask()

        alertTask = Task { [weak self] in
            guard let self = self else { return }
            var repeatCount = 0
            let mode = self.effectiveVoiceMode
            // Cảnh báo khẩn cấp cho KTV: Lặp lại tối đa 6 lần hoặc đến khi bấm nhận, chu kỳ 8s SAU KHI nói xong
            let maxRepeats = (mode == "OFF" || !self.isVoiceEnabled) ? 0 : (mode == "ONCE" ? 1 : (type == "DISPATCH" ? 6 : 2))

            while !Task.isCancelled && self.activeAlertTicketId == ticketId && repeatCount < maxRepeats {
                repeatCount += 1

                // 1. Rung máy mạnh mẽ
                self.triggerVibration()

                // 2. Đọc giọng nói (chờ đọc xong hoàn toàn)
                if self.isVoiceEnabled && mode != "OFF" {
                    let clean = self.normalizeVietnameseSpeech(speechText)
                    await EdgeTtsClient.shared.speakSuspend(text: clean, fallbackBundledName: fallbackBundledName)
                    if mode == "REPEAT" && !Task.isCancelled && self.activeAlertTicketId == ticketId {
                        try? await Task.sleep(nanoseconds: 600_000_000)
                        await EdgeTtsClient.shared.speakSuspend(text: clean, fallbackBundledName: fallbackBundledName)
                    }
                }

                // 3. Nghỉ chu kỳ lặp lại (8 giây SAU KHI NÓI XONG)
                if repeatCount < maxRepeats && !Task.isCancelled && self.activeAlertTicketId == ticketId {
                    try? await Task.sleep(nanoseconds: UInt64(intervalSeconds * 1_000_000_000))
                }
            }

            if self.activeAlertTicketId == ticketId {
                self.stopAlert(ticketId: ticketId)
            }
        }
    }

    // MARK: - ĐÁNH DẤU VÉ ĐÃ XỬ LÝ XONG HOẶC ĐÃ ĐÓNG (ĐỒNG BỘ 1:1 VỚI ANDROID)
    public func markTicketResolvedOrClosed(ticketId: String) {
        let cleanId = ticketId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanId.isEmpty else { return }
        queueLock.lock()
        resolvedOrClosedTicketIds.insert(cleanId)
        // Xóa ngay lập tức mọi thông báo tiếp nhận/điều phối cũ của vé này ra khỏi hàng đợi
        notificationQueue.removeAll(where: {
            $0.ticketId == cleanId && ($0.type == "NEW_TICKET" || $0.type == "HANDOVER" || $0.type == "DISPATCH")
        })
        queueLock.unlock()
        stopAlert(ticketId: cleanId)
    }

    public func stopAlert(ticketId: String? = nil) {
        let shouldStopActive: Bool
        if let tid = ticketId {
            let cleanTid = tid.trimmingCharacters(in: .whitespacesAndNewlines)
            let cur = (activeAlertTicketId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            shouldStopActive = !cur.isEmpty && cur == cleanTid
        } else {
            shouldStopActive = true
        }

        if shouldStopActive {
            activeAlertTicketId = nil
            activeAlertType = nil
            alertTask?.cancel()
            alertTask = nil
            endBackgroundTask()
            EdgeTtsClient.shared.stop()
            if synthesizer.isSpeaking {
                synthesizer.stopSpeaking(at: .immediate)
            }
        }

        // Xóa khỏi hàng đợi thông báo
        queueLock.lock()
        if let tid = ticketId {
            notificationQueue.removeAll(where: { $0.ticketId == tid })
        } else {
            notificationQueue.removeAll()
        }
        queueLock.unlock()

        if let tid = ticketId {
            let prefix = "qltb_\(tid)_"
            let center = UNUserNotificationCenter.current()
            center.getDeliveredNotifications { delivered in
                let matchedIds = delivered
                    .filter { notif in
                        let ident = notif.request.identifier
                        let payloadTid = (notif.request.content.userInfo["ticketId"] as? String) ?? ""
                        return ident.hasPrefix(prefix)
                            || ident == "qltb_\(tid)_ACK_DISPATCH"
                            || ident == "qltb_\(tid)_ACK_NEW_TICKET"
                            || payloadTid == tid
                    }
                    .map { $0.request.identifier }
                if !matchedIds.isEmpty {
                    center.removeDeliveredNotifications(withIdentifiers: matchedIds)
                }
            }
            center.getPendingNotificationRequests { pending in
                let matchedPending = pending
                    .filter { req in
                        let ident = req.identifier
                        let payloadTid = (req.content.userInfo["ticketId"] as? String) ?? ""
                        return ident.hasPrefix(prefix)
                            || ident == "qltb_\(tid)_ACK_DISPATCH"
                            || ident == "qltb_\(tid)_ACK_NEW_TICKET"
                            || payloadTid == tid
                    }
                    .map { $0.identifier }
                if !matchedPending.isEmpty {
                    center.removePendingNotificationRequests(withIdentifiers: matchedPending)
                }
            }
        }
    }

    // MARK: - 1. SỰ CỐ MỚI (Cho Admin / HelpDesk - ĐỒNG BỘ 1:1 DESKTOP & WEB & ANDROID)
    public func notifyNewSupportRequest(ticketId: String, donViName: String, subject: String = "", source: String = "APP") {
        let notifyEnabled = UserDefaults.standard.object(forKey: "key_notify_new_support_ticket") as? Bool ?? true
        if !notifyEnabled { return }
        let dv = cleanDonViName(donViName)
        let cleanSource = source.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let isZalo = cleanSource == "ZALO"
        let isEmail = cleanSource == "EMAIL"

        let title = isZalo ? "💬 HỖ TRỢ ZALO MỚI!" : (isEmail ? "✉️ HỖ TRỢ EMAIL MỚI!" : "🚨 YÊU CẦU HỖ TRỢ MỚI!")
        let message = isZalo ? "📍 Zalo OA: \(dv) gửi yêu cầu" : (isEmail ? "📍 Email: \(dv) gửi yêu cầu" : "📍 \(dv) cần hỗ trợ kỹ thuật")

        // Thống nhất 100% như Desktop và Web: Không đọc mã ticket hay nội dung sự cố!
        let speechText = isZalo
            ? "Có yêu cầu hỗ trợ mới qua Da-lô từ \(dv)"
            : (isEmail ? "Có yêu cầu hỗ trợ mới qua Email từ \(dv)" : "\(dv) cần hỗ trợ")

        showHeadsUpNotification(
            title: title,
            message: message,
            ticketId: ticketId,
            actionTitle: "✅ ĐÃ TIẾP NHẬN",
            actionType: "ACK_NEW_TICKET"
        )

        let fallback = isZalo ? "voice_new_ticket_zalo" : (isEmail ? "voice_new_ticket_email" : "voice_new_ticket")
        enqueueNotification(ticketId: ticketId, speechText: speechText, fallbackBundledName: fallback, type: "NEW_TICKET")
    }

    private func sanitizePersonNameForSpeech(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        s = s.replacingOccurrences(of: "(?i)^(Trưởng cụm|Kỹ thuật viên|Chuyên viên|KTV|CV)\\s*(HCM\\s*\\d+|HO)?\\s*[:-]?\\s*", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "@[a-zA-Z0-9.-]+$", with: "", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func formatParentClusterForSpeech(_ rawCluster: String) -> String {
        let parent = rawCluster.trimmingCharacters(in: .whitespacesAndNewlines).uppercased().components(separatedBy: "-").first ?? ""
        if parent.isEmpty { return "" }
        if parent == "HO" || parent == "VPLH" { return "Văn phòng Liên hiệp" }
        if parent.hasPrefix("HCM"), parent.count > 3 {
            let suffix = parent.dropFirst(3).trimmingCharacters(in: .whitespaces)
            if !suffix.isEmpty { return "HCM \(suffix)" }
        }
        return parent
    }

    // MARK: - 1.1 PHIẾU CHUYỂN TRẢ VỀ HELPDESK (Cho TẤT CẢ User HelpDesk & Admin)
    public func notifyHandoverToHelpDesk(
        ticketId: String,
        donViName: String,
        subject: String = "",
        reason: String = "",
        fromName: String = "",
        fromCluster: String = "",
        fromIsLeader: Bool = false,
        fromIsSpecialist: Bool = false
    ) {
        let dv = cleanDonViName(donViName)
        let cleanReason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanFrom = sanitizePersonNameForSpeech(fromName)
        let parentSpeech = formatParentClusterForSpeech(fromCluster)

        let actorSpeech: String
        if fromIsSpecialist {
            actorSpeech = cleanFrom.isEmpty ? "Chuyên viên" : "Chuyên viên \(cleanFrom)"
        } else if fromIsLeader || !parentSpeech.isEmpty {
            let pPart = parentSpeech.isEmpty ? "" : " \(parentSpeech)"
            let nPart = cleanFrom.isEmpty ? "" : " \(cleanFrom)"
            actorSpeech = "Trưởng cụm\(pPart)\(nPart)"
        } else if !cleanFrom.isEmpty {
            actorSpeech = "Kỹ thuật viên \(cleanFrom)"
        } else {
            actorSpeech = "Trưởng cụm"
        }

        let title = "↩️ PHIẾU CHUYỂN TRẢ VỀ HELPDESK!"
        let message = "📍 \(dv) — \(actorSpeech) chuyển trả: \(cleanReason.isEmpty ? (subject.isEmpty ? "Cần tiếp nhận lại" : subject) : cleanReason)"
        let text = "\(actorSpeech) chuyển trả yêu cầu từ \(dv) về Bộ phận hỗ trợ điều phối lại."

        showHeadsUpNotification(
            title: title,
            message: message,
            ticketId: ticketId,
            actionTitle: "✅ ĐÃ TIẾP NHẬN",
            actionType: "ACK_NEW_TICKET"
        )

        enqueueNotification(ticketId: ticketId, speechText: text, fallbackBundledName: "voice_new_ticket", type: "HANDOVER")
    }

    // MARK: - 2. ĐIỀU PHỐI / BÀN GIAO KTV / CHUYÊN VIÊN (ĐỒNG BỘ 1:1 VỚI ANDROID & DESKTOP & WEB)
    public func notifyTechnicianDispatched(
        ticketId: String,
        donViName: String,
        subject: String = "",
        isSpecialist: Bool,
        handoverType: String = "",
        handoverFromName: String = "",
        handoverFromCluster: String = "",
        handoverFromIsLeader: Bool = false
    ) {
        let cleanDonVi = cleanDonViName(donViName)
        let hoUpper = handoverType.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let cleanFrom = sanitizePersonNameForSpeech(handoverFromName)
        let parentSpeech = formatParentClusterForSpeech(handoverFromCluster)

        let title: String
        let message: String
        let text: String

        if hoUpper == "TO_LEADER" {
            let sender = cleanFrom.isEmpty ? "Kỹ thuật viên cùng cụm" : "Kỹ thuật viên \(cleanFrom)"
            let pPart = parentSpeech.isEmpty ? "" : " \(parentSpeech)"
            title = "🔄 BÀN GIAO LÊN TRƯỞNG CỤM!"
            message = "📍 \(cleanDonVi) — KTV \(cleanFrom) bàn giao (Bấm nhận ca)"
            text = "\(sender) bàn giao sự cố tại \(cleanDonVi) lên Trưởng cụm\(pPart) xem xét xử lý!"
        } else if hoUpper == "PEER_TECH" {
            let rolePrefix = handoverFromIsLeader ? "Trưởng cụm" : (isSpecialist ? "Chuyên viên" : "Kỹ thuật viên")
            let sender = cleanFrom.isEmpty ? rolePrefix : "\(rolePrefix) \(cleanFrom)"
            title = "🔄 ĐỒNG NGHIỆP BÀN GIAO CA!"
            message = "📍 \(cleanDonVi) — \(sender) bàn giao (Bấm nhận ca)"
            text = "\(sender) bàn giao \(isSpecialist ? "yêu cầu" : "sự cố") tại \(cleanDonVi), vui lòng tiếp nhận ngay!"
        } else {
            title = isSpecialist ? "📢 LỆNH PHÂN CÔNG CHUYÊN VIÊN!" : "📢 YÊU CẦU HỖ TRỢ MỚI!"
            message = "📍 Đơn vị: \(cleanDonVi) (Bấm để nhận ca)"
            text = isSpecialist
                ? "Chuyên viên có lệnh điều phối xử lý tại \(cleanDonVi), hãy tiếp nhận ngay!"
                : "Bạn có lệnh điều phối sự cố tại \(cleanDonVi), hãy tiếp nhận ngay!"
        }

        showHeadsUpNotification(
            title: title,
            message: message,
            ticketId: ticketId,
            actionTitle: "✅ TIẾP NHẬN XỬ LÝ",
            actionType: "ACK_DISPATCH"
        )

        startRepeatingAlert(
            ticketId: ticketId,
            speechText: text,
            type: "DISPATCH",
            fallbackBundledName: "voice_dispatch_urgent",
            intervalSeconds: 8.0
        )
    }

    // MARK: - 3. KHÁCH HÀNG ĐÁNH GIÁ (ĐỒNG BỘ 1:1 DESKTOP & WEB & ANDROID)
    public func notifyTicketRated(ticketId: String, rating: Int, feedback: String, donViName: String) {
        markTicketResolvedOrClosed(ticketId: ticketId)
        let dv = cleanDonViName(donViName)
        let text = "Đơn vị \(dv) vừa đánh giá \(rating) sao"
        
        let fbSnippet = feedback.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "\nÝ kiến: \(feedback.prefix(50))"
        showHeadsUpNotification(
            title: "⭐ ĐÁNH GIÁ MỚI: \(rating)/5★",
            message: "📍 \(dv)\(fbSnippet)\n(Đã nghiệm thu đóng phiếu)",
            ticketId: ticketId,
            actionTitle: "🔍 XEM CHI TIẾT",
            actionType: "VIEW_TICKET"
        )

        enqueueNotification(ticketId: ticketId, speechText: text, fallbackBundledName: "voice_rating_received", type: "TICKET_RATED")
    }

    // MARK: - 4. KTV BÁO ĐÃ XỬ LÝ XONG SỰ CỐ / NGƯỜI YÊU CẦU TỰ XỬ LÝ (ĐỒNG BỘ 1:1 DESKTOP & WEB & ANDROID)
    public func notifyTicketResolved(ticketId: String, donViName: String, subject: String = "", techName: String, resolvedReason: String = "", isSpecialist: Bool = false) {
        markTicketResolvedOrClosed(ticketId: ticketId)
        let dv = cleanDonViName(donViName)
        let isBm710Returned = resolvedReason.uppercased() == "BM710_PENDING_FORM"
        let isSelfResolved = !isBm710Returned && resolvedReason.uppercased() == "SELF_RESOLVED"
        let rawTech = techName.trimmingCharacters(in: .whitespacesAndNewlines)
        let sanitizedTech = rawTech
            .replacingOccurrences(of: "(?i)^(KTV|Kỹ thuật viên|Chuyên viên|CV)\\s*[:-]?\\s*", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let rolePrefix = isSpecialist ? "Chuyên viên" : "Kỹ thuật viên"
        let displayName = (!sanitizedTech.isEmpty && !["ktv", "kỹ thuật viên", "chuyên viên"].contains(sanitizedTech.lowercased()))
            ? "\(rolePrefix) \(sanitizedTech)"
            : rolePrefix

        let title = isBm710Returned ? "📋 TỰ ĐỘNG TRẢ VỀ — THIẾU BIỂU MẪU BM-710" : (isSelfResolved ? "💡 NGƯỜI YÊU CẦU ĐÃ TỰ XỬ LÝ" : (isSpecialist ? "💻 CHUYÊN VIÊN ĐÃ XỬ LÝ XONG" : "🛠️ ĐÃ XỬ LÝ XONG SỰ CỐ"))
        let message = isBm710Returned ? "📍 \(dv) - Tự động trả về yêu cầu bổ sung biểu mẫu đã ký duyệt" : (isSelfResolved ? "📍 \(dv) - Người yêu cầu đã tự xử lý xong sự cố • Dừng KTV" : "📍 \(dv) - \(displayName) đã xử lý xong\n(Bấm để kiểm tra và nghiệm thu)")
        let text = isBm710Returned
            ? "Phiếu yêu cầu tại \(dv) đã được tự động trả về do thiếu biểu mẫu BM 710."
            : (isSelfResolved
                ? "Người yêu cầu tại \(dv) đã tự xử lý xong sự cố."
                : "\(displayName) đã xử lý xong sự cố tại \(dv), mời bạn đánh giá và nghiệm thu.")

        showHeadsUpNotification(
            title: title,
            message: message,
            ticketId: ticketId,
            actionTitle: "🔍 NGHIỆM THU NGAY",
            actionType: "VIEW_TICKET"
        )

        enqueueNotification(ticketId: ticketId, speechText: text, fallbackBundledName: "voice_ticket_resolved", type: "TICKET_RESOLVED")
    }

    // MARK: - LẤY THÔNG TIN NGƯỜI DÙNG HIỆN TẠI TỪ BỘ NHỚ LOCAL
    public func getCurrentUser() -> User? {
        if let data = UserDefaults.standard.data(forKey: "saved_auth_user_data"),
           let user = try? JSONDecoder().decode(User.self, from: data) {
            return user
        }
        if let email = UserDefaults.standard.string(forKey: "saved_auth_email"), !email.isEmpty {
            return User(email: email)
        }
        return nil
    }

    // MARK: - XỬ LÝ PUSH NOTIFICATION NHẬN TỪ SERVER (ĐỒNG BỘ 1:1 VỚI MyFirebaseMessagingService.kt TRÊN ANDROID)
    public func handlePushNotification(userInfo: [AnyHashable: Any]) {
        let dataDict = (userInfo["data"] as? [String: Any]) ?? (userInfo as? [String: Any]) ?? [:]

        func extractString(_ key: String) -> String {
            if let val = dataDict[key] as? String { return val }
            if let val = dataDict[key] as? CustomStringConvertible { return String(describing: val) }
            if let val = userInfo[key] as? String { return val }
            if let val = userInfo[key] as? CustomStringConvertible { return String(describing: val) }
            if let aps = userInfo["aps"] as? [String: Any] {
                if let val = aps[key] as? String { return val }
                if let val = aps[key] as? CustomStringConvertible { return String(describing: val) }
            }
            return ""
        }

        let type = extractString("type").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !type.isEmpty else { return }

        let ticketId = extractString("ticketId").trimmingCharacters(in: .whitespacesAndNewlines)
        let subject = extractString("subject").trimmingCharacters(in: .whitespacesAndNewlines)
        let donViName = extractString("donViName").trimmingCharacters(in: .whitespacesAndNewlines)
        let source = extractString("source").isEmpty ? "APP" : extractString("source")
        let techName = extractString("techName").trimmingCharacters(in: .whitespacesAndNewlines)
        let ratingStr = extractString("rating").trimmingCharacters(in: .whitespacesAndNewlines)
        let feedback = extractString("feedback").trimmingCharacters(in: .whitespacesAndNewlines)
        let creatorEmail = extractString("creatorEmail").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let assignedByEmail = extractString("assignedByEmail").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let assignedToEmail = extractString("assignedToEmail").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let resolvedReason = extractString("resolvedReason").trimmingCharacters(in: .whitespacesAndNewlines)
        let isSpecialistStr = extractString("isSpecialist").isEmpty ? extractString("isSpecialistAssigned") : extractString("isSpecialist")

        // 1. Kiểm tra tài khoản đang đăng nhập
        guard let user = getCurrentUser() else {
            print("[VoiceNotificationHelper] ⚠️ Bỏ qua push vì chưa có user profile lưu local")
            return
        }
        let myEmail = user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !myEmail.isEmpty else { return }

        let myPrefix = myEmail.components(separatedBy: "@").first ?? myEmail
        let isSelf = !creatorEmail.isEmpty && (
            creatorEmail == myEmail ||
            (creatorEmail.contains("@") && creatorEmail.components(separatedBy: "@").first == myPrefix)
        )
        let isAssigner = !assignedByEmail.isEmpty && (
            assignedByEmail == myEmail ||
            (assignedByEmail.contains("@") && assignedByEmail.components(separatedBy: "@").first == myPrefix)
        )
        let isAssignedToMe = !assignedToEmail.isEmpty && (
            assignedToEmail == myEmail ||
            (assignedToEmail.contains("@") && assignedToEmail.components(separatedBy: "@").first == myPrefix)
        )

        print("[VoiceNotificationHelper] 🔔 Nhận Push: type=\(type), ticketId=\(ticketId), donVi=\(donViName), myRole=\(user.role), isSelf=\(isSelf)")

        // 2. Kích hoạt giữ background task và cấu hình audio
        beginBackgroundTask()
        configureAudioSession()

        // 3. Phân luồng xử lý đồng bộ 1:1 theo MyFirebaseMessagingService.kt
        switch type {
        case "TICKET_CREATED":
            // CHỈ HelpDesk & Admin nhận thông báo vé mới
            if !isSelf && (user.isHelpDesk || user.isAdmin) {
                if !ticketId.isEmpty { seenTicketIds.insert(ticketId) }
                notifyNewSupportRequest(
                    ticketId: ticketId,
                    donViName: donViName,
                    subject: subject,
                    source: source
                )
            }

        case "HANDOVER_HELPDESK":
            if !isSelf && (user.isHelpDesk || user.isAdmin) {
                let reason = extractString("reason").trimmingCharacters(in: .whitespacesAndNewlines)
                let hoFromName = extractString("handoverFromName").trimmingCharacters(in: .whitespacesAndNewlines)
                let hoFromCluster = extractString("handoverFromCluster").trimmingCharacters(in: .whitespacesAndNewlines)
                let hoFromIsLeader = extractString("handoverFromIsLeader").lowercased() == "true"
                let hoFromIsSpec = extractString("handoverFromIsSpecialist").lowercased() == "true"
                notifyHandoverToHelpDesk(
                    ticketId: ticketId,
                    donViName: donViName,
                    subject: subject,
                    reason: reason,
                    fromName: hoFromName,
                    fromCluster: hoFromCluster,
                    fromIsLeader: hoFromIsLeader,
                    fromIsSpecialist: hoFromIsSpec
                )
            }

        case "DISPATCHED":
            let isFieldWorker = user.isTechnician || user.isSpecialist
            let isNotManagerOrAdmin = !user.isAdmin && !user.isHelpDesk && !user.isManager
            let canReceive = isAssignedToMe || (!isAssigner && isFieldWorker && isNotManagerOrAdmin)
            if canReceive && !isSelf && !isAssigner {
                // Nếu lệnh gán đích danh KTV khác thì bỏ qua
                if !assignedToEmail.isEmpty && !isAssignedToMe {
                    print("[VoiceNotificationHelper] Bỏ qua DISPATCH vì được gán cho \(assignedToEmail), không phải \(myEmail)")
                    return
                }
                if !ticketId.isEmpty { seenDispatches[ticketId] = Int64(Date().timeIntervalSince1970 * 1000) }
                let isSpecialist = user.isSpecialist ||
                                   isSpecialistStr.lowercased() == "true" ||
                                   extractString("assignedRole").uppercased() == "SPECIALIST" ||
                                   extractString("role").uppercased() == "SPECIALIST"
                let hoType = extractString("handoverType").trimmingCharacters(in: .whitespacesAndNewlines)
                let hoFromName = extractString("handoverFromName").trimmingCharacters(in: .whitespacesAndNewlines)
                let hoFromCluster = extractString("handoverFromCluster").trimmingCharacters(in: .whitespacesAndNewlines)
                let hoFromIsLeader = extractString("handoverFromIsLeader").lowercased() == "true"
                notifyTechnicianDispatched(
                    ticketId: ticketId,
                    donViName: donViName,
                    subject: subject,
                    isSpecialist: isSpecialist,
                    handoverType: hoType,
                    handoverFromName: hoFromName,
                    handoverFromCluster: hoFromCluster,
                    handoverFromIsLeader: hoFromIsLeader
                )
            }

        case "RESOLVED", "SELF_RESOLVED":
            let isSelfResolved = type == "SELF_RESOLVED" || resolvedReason.uppercased() == "SELF_RESOLVED"
            if isSelfResolved && isSelf {
                // Người tạo tự đóng ca: Không phát giọng đọc cho chính mình
                return
            }
            let isSpecialist = isSpecialistStr.lowercased() == "true" ||
                techName.lowercased().contains("chuyên viên") ||
                extractString("resolvedRole").lowercased().contains("specialist")

            // Thông báo cho HelpDesk, Admin, KTV phụ trách (hoặc chính người tạo nếu KTV giải quyết):
            let canNotify = isSelfResolved
                ? (!isSelf && (user.isAdmin || user.isHelpDesk || isAssignedToMe))
                : (user.isAdmin || user.isHelpDesk || isSelf || isAssignedToMe)

            if canNotify {
                if !ticketId.isEmpty { seenResolved[ticketId] = Int64(Date().timeIntervalSince1970 * 1000) }
                notifyTicketResolved(
                    ticketId: ticketId,
                    donViName: donViName,
                    subject: subject,
                    techName: techName,
                    resolvedReason: isSelfResolved ? "SELF_RESOLVED" : resolvedReason,
                    isSpecialist: isSpecialist
                )
            }

        case "RATED":
            let rating = Int(ratingStr) ?? 0
            if !ticketId.isEmpty {
                markTicketResolvedOrClosed(ticketId: ticketId)
            }
            // Chỉ HelpDesk, Admin, hoặc KTV phụ trách mới nghe (TUYỆT ĐỐI KHÔNG đọc cho chính người đánh giá):
            if (user.isAdmin || user.isHelpDesk || isAssignedToMe) && !isSelf {
                if !ticketId.isEmpty { seenRatings[ticketId] = Int64(Date().timeIntervalSince1970 * 1000) }
                notifyTicketRated(
                    ticketId: ticketId,
                    rating: rating,
                    feedback: feedback,
                    donViName: donViName
                )
            }

        case "TICKET_DELETED", "DISPATCH_CANCELLED", "TICKET_CLOSED", "TICKET_CANCELLED":
            if !ticketId.isEmpty {
                stopAlert(ticketId: ticketId)
            }

        case "SYSTEM_NOTIFICATION":
            let senderEmail = extractString("senderEmail").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let isFromMe = !senderEmail.isEmpty && senderEmail == myEmail
            let enableVoiceStr = extractString("enableVoiceRead").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let enableVoice = enableVoiceStr == "true" || enableVoiceStr == "1"
            let notifId = extractString("notifId").trimmingCharacters(in: .whitespacesAndNewlines)
            let notifType = extractString("notifType").isEmpty ? "INFO" : extractString("notifType")
            let voiceSpeech = extractString("voiceSpeech").trimmingCharacters(in: .whitespacesAndNewlines)
            var pushTitle = extractString("title")
            var pushBody = extractString("body")
            if (pushTitle.isEmpty || pushBody.isEmpty),
               let aps = userInfo["aps"] as? [String: Any],
               let alert = aps["alert"] as? [String: Any] {
                if pushTitle.isEmpty, let t = alert["title"] as? String { pushTitle = t }
                if pushBody.isEmpty, let b = alert["body"] as? String { pushBody = b }
            }
            print("[VoiceNotificationHelper] 📢 SYSTEM_NOTIFICATION notifId=\(notifId) enableVoice=\(enableVoice) isFromMe=\(isFromMe) hasSpeech=\(!voiceSpeech.isEmpty)")
            if !isFromMe && enableVoice && (!voiceSpeech.isEmpty || !pushTitle.isEmpty || !pushBody.isEmpty) {
                EdgeTtsClient.shared.speakBroadcastNotification(
                    notifId: notifId,
                    title: pushTitle,
                    message: pushBody,
                    type: notifType,
                    prewarmedSpeech: voiceSpeech.isEmpty ? nil : voiceSpeech
                )
            }

        default:
            break
        }
    }

    // MARK: - BỘ LỌC CHỐNG ĐỌC DỒN KHI MỞ NỀN TẢNG KHÁC (CROSS-PLATFORM DEDUPLICATION)
    public func processTicketUpdates(tickets: [SupportTicket], currentUser: User) {
        // Chạy tuần tự trên background serial queue: tuyệt đối không quét 1.500 ticket trên Main Thread gây đơ UI
        ticketProcessingQueue.async { [weak self] in
            self?.processTicketUpdatesLocked(tickets: tickets, currentUser: currentUser)
        }
    }

    private func processTicketUpdatesLocked(tickets: [SupportTicket], currentUser: User) {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let fiveMinutesAgo = now - 300_000

        let cleanEmail = currentUser.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        // 0. Nếu vé đang cảnh báo lặp lại đã được KTV khác tiếp nhận (rút khỏi danh sách hoặc đổi người phụ trách) / giải quyết / đóng -> DỪNG NGAY CẢNH BÁO & XÓA BANNER
        if let activeId = activeAlertTicketId {
            if let currentTicket = tickets.first(where: { $0.id == activeId }) {
                let assignedLow = currentTicket.assignedToEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let isCoTech = currentTicket.coTechnicians.contains(where: {
                    $0.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == cleanEmail
                })
                let claimedByOther = !assignedLow.isEmpty && assignedLow != cleanEmail && !isCoTech
                if currentTicket.isEffectivelyAcknowledged
                    || currentTicket.isUserAcknowledged(email: cleanEmail)
                    || currentTicket.isClosed
                    || currentTicket.isResolved
                    || claimedByOther {
                    stopAlert(ticketId: activeId)
                }
            } else if !tickets.isEmpty {
                // Phiếu đã rút khỏi hàng đợi của tôi (ví dụ KTV khác trong cụm đã nhận) -> tắt chuông & xóa banner ngay
                stopAlert(ticketId: activeId)
            }
        }

        // Lần đầu mở app: Ghi nhận tất cả các vé hiện có để tránh đọc dồn lịch sử xa xưa
        if isFirstFetch && !tickets.isEmpty {
            isFirstFetch = false
            let notifyNewTicketEnabled = UserDefaults.standard.object(forKey: "key_notify_new_support_ticket") as? Bool ?? true

        for t in tickets {
                seenTicketIds.insert(t.id)
                let effAssign = t.assignedAt > 0 ? (t.assignedAt < 10_000_000_000 ? t.assignedAt * 1000 : t.assignedAt) : t.createdAt
                if effAssign > 0 {
                    seenDispatches[t.id] = effAssign
                }
                if t.isClosed || t.isResolved || t.rating > 0 {
                    resolvedOrClosedTicketIds.insert(t.id)
                }
                let rateTime = t.feedbackAt > 0 ? t.feedbackAt : t.closedAt
                if rateTime > 0 { seenRatings[t.id] = rateTime }
                if t.resolvedAt > 0 { seenResolved[t.id] = t.resolvedAt }
                let handoffTime = t.lastMessageAt
                if handoffTime > 0 { seenHandoffs[t.id] = handoffTime }
            }
            return
        }

        let notifyNewTicketEnabled = UserDefaults.standard.object(forKey: "key_notify_new_support_ticket") as? Bool ?? true

        for t in tickets {
            // Không xử lý ticket bị hủy hoặc bị từ chối
            if t.isInvalid || !t.invalidReason.isEmpty || t.status.uppercased() == "REJECTED" || t.status.uppercased() == "TU_CHOI" {
                continue
            }

            // Ghi nhận ngay các vé đã giải quyết / đóng / có đánh giá để hủy bỏ mọi âm thanh tiếp nhận cũ
            if t.isClosed || t.isResolved || t.rating > 0 {
                resolvedOrClosedTicketIds.insert(t.id)
            }

            let effectiveDonVi = !t.donVi.isEmpty ? t.donVi : (!t.assignedDepartmentName.isEmpty ? t.assignedDepartmentName : (!t.creatorAddress.isEmpty ? t.creatorAddress : "điểm Onsite"))

            // 1. SỰ CỐ MỚI GỬI LÊN (Chỉ HelpDesk và Admin mới nhận)
            let isDispatched = !t.assignedTo.isEmpty || !t.assignedToEmail.isEmpty || t.assignedAt > 0 || !t.assignedDepartmentId.isEmpty
            let effectiveTime = max(t.createdAt, t.lastMessageAt)
            let isCreatedAfterStart = effectiveTime >= (appStartTime - 300_000) && effectiveTime >= fiveMinutesAgo
            let isNotSelf = t.creatorEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != cleanEmail

            if !seenTicketIds.contains(t.id) {
                seenTicketIds.insert(t.id)
                if !isDispatched && !t.isDispatchedOrHandled() && isCreatedAfterStart && isNotSelf && (currentUser.isHelpDesk || currentUser.isAdmin) && t.status.uppercased() == "OPEN" && !t.isClosed && !t.isResolved && notifyNewTicketEnabled {
                    notifyNewSupportRequest(ticketId: t.id, donViName: effectiveDonVi, subject: t.subject, source: t.source)
                }
            }

            // 1.1 VÉ ĐƯỢC KTV CHUYỂN TRẢ VỀ CHO HELPDESK TIẾP NHẬN LẠI (TẤT CẢ USER HELPDESK / ADMIN ĐỀU NHẬN)
            let isHandedOverToHelpDesk = t.lastMessage.contains("[Chuyển về HelpDesk]") || t.lastMessage.contains("chuyển trả ticket cho HelpDesk")
            if isHandedOverToHelpDesk && (currentUser.isHelpDesk || currentUser.isAdmin) && !t.isClosed && !t.isResolved {
                let lastSeenHandoff = seenHandoffs[t.id] ?? 0
                let effHandoffAt = t.lastMessageAt > 0 ? t.lastMessageAt : now
                let isFreshHandoff = (now - effHandoffAt) <= 300_000 // Trong vòng 5 phút
                if effHandoffAt > lastSeenHandoff && (isFreshHandoff || effHandoffAt >= appStartTime) {
                    seenHandoffs[t.id] = effHandoffAt
                    let lmHd = t.lastMessage
                    var clusterFromLm = ""
                    if let rng = lmHd.range(of: "(?i)Trưởng cụm\\s+([A-Za-z0-9-]+)", options: .regularExpression) {
                        let matched = String(lmHd[rng])
                        let parts = matched.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
                        if parts.count >= 3 { clusterFromLm = parts[2] }
                    }
                    notifyHandoverToHelpDesk(
                        ticketId: t.id,
                        donViName: effectiveDonVi,
                        subject: t.subject,
                        reason: t.dispatchNote,
                        fromName: t.handoverHistory.last?.fromName ?? "",
                        fromCluster: clusterFromLm,
                        fromIsLeader: lmHd.localizedCaseInsensitiveContains("Trưởng cụm"),
                        fromIsSpecialist: lmHd.localizedCaseInsensitiveContains("Chuyên viên")
                    )
                } else if lastSeenHandoff == 0 {
                    seenHandoffs[t.id] = effHandoffAt
                }
            }

            // 2. LỆNH ĐIỀU PHỐI CHO KTV / CHUYÊN VIÊN
            let isPrimary = t.isUserAssigned(email: cleanEmail)

            // Khớp Tổ Chuyên viên (hỗ trợ so sánh linh hoạt không phân biệt hoa thường, tiền tố TO_ / Tổ / Khối)
            let userTeam = currentUser.toNghiepVu.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let userDept = currentUser.departmentId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let userDeptName = currentUser.departmentName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()

            let tTeam = t.toNghiepVu.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let tDept = t.assignedDepartmentId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let tDeptName = t.assignedDepartmentName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()

            func matchesSpecialistTeam(_ a: String, _ b: String) -> Bool {
                let ca = a.replacingOccurrences(of: "TO_", with: "").replacingOccurrences(of: "TỔ ", with: "").replacingOccurrences(of: "KHỐI ", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
                let cb = b.replacingOccurrences(of: "TO_", with: "").replacingOccurrences(of: "TỔ ", with: "").replacingOccurrences(of: "KHỐI ", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !ca.isEmpty && !cb.isEmpty else { return false }
                return ca == cb || ca.contains(cb) || cb.contains(ca)
            }

            let isSpecialistMatch = (t.isSpecialistAssigned || t.assignedRole.uppercased() == "SPECIALIST") &&
                currentUser.isSpecialist &&
                t.assignedToEmail.isEmpty && (
                    matchesSpecialistTeam(userTeam, tTeam) ||
                    matchesSpecialistTeam(userTeam, tDept) ||
                    matchesSpecialistTeam(userDept, tDept) ||
                    matchesSpecialistTeam(userDept, tTeam) ||
                    (!userDeptName.isEmpty && !tDeptName.isEmpty && (userDeptName == tDeptName || userDeptName.contains(tDeptName) || tDeptName.contains(userDeptName)))
                )

            // Khớp Cụm KTV (so sánh chính xác ===, hỗ trợ danh sách cụm phân tách dấu phẩy, tránh khớp nhầm HCM1 với HCM1-1..4)
            func matchesClusterArea(_ a: String, _ b: String) -> Bool {
                let ca = a.replacingOccurrences(of: "CỤM ", with: "").replacingOccurrences(of: "CUM ", with: "").replacingOccurrences(of: "KHU VỰC ", with: "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                guard !ca.isEmpty else { return false }
                let targets = b.components(separatedBy: ",").map {
                    $0.replacingOccurrences(of: "CỤM ", with: "").replacingOccurrences(of: "CUM ", with: "").replacingOccurrences(of: "KHU VỰC ", with: "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                }.filter { !$0.isEmpty }
                return targets.contains(ca)
            }

            let isClusterMatch = currentUser.isTechnician &&
                t.assignedToEmail.isEmpty &&
                (!t.assignedCluster.isEmpty || !t.assignedRegion.isEmpty) && (
                    matchesClusterArea(currentUser.maKhuVuc, t.assignedCluster) ||
                    matchesClusterArea(currentUser.maKhuVuc, t.assignedRegion) ||
                    matchesClusterArea(currentUser.khuVuc, t.assignedCluster) ||
                    matchesClusterArea(currentUser.khuVuc, t.assignedRegion)
                )

            let isFieldTech = currentUser.isTechnician || currentUser.isSpecialist

            // ĐIỀU KIỆN NHẬN ĐIỀU PHỐI:
            // 1. Đích danh (isPrimary): Người được gán trực tiếp luôn nhận (kể cả admin/quản lý)
            // 2. Phân bổ Cụm/Tổ (broadcast): KTV hoặc Chuyên viên của cụm/tổ đó nhận
            let isUserAck = t.isUserAcknowledged(email: cleanEmail)
            let isActuallyDispatched = t.assignedAt > 0 && ["OPEN", "ASSIGNED", "IN_PROGRESS"].contains(t.status.uppercased()) && (
                !t.assignedTo.isEmpty || !t.assignedToEmail.isEmpty || !t.assignedCluster.isEmpty || !t.assignedDepartmentId.isEmpty || t.isSpecialistAssigned || t.assignedRole.uppercased() == "SPECIALIST" || !t.assignedGroupEmails.isEmpty
            )

            let isAssignedToMe = isActuallyDispatched && isNotSelf && !isUserAck && !t.isEffectivelyAcknowledged && !t.isClosed && !t.isResolved && (
                isPrimary ||
                (!currentUser.isAdmin && !currentUser.isHelpDesk && !currentUser.isManager && isFieldTech && (isSpecialistMatch || isClusterMatch))
            )

            let effectiveAssignedAt = t.assignedAt > 0 ? (t.assignedAt < 10_000_000_000 ? t.assignedAt * 1000 : t.assignedAt) : 0
            let isFreshDispatch = effectiveAssignedAt > 0 && (now - effectiveAssignedAt) <= 300_000 // Trong vòng 5 phút gần nhất
            let isAfterAppStart = effectiveAssignedAt > 0 && effectiveAssignedAt >= (appStartTime - 60_000)

            if isAssignedToMe && effectiveAssignedAt > 0 {
                let lastSeenAssign = seenDispatches[t.id] ?? 0
                let isNewDispatch = effectiveAssignedAt > lastSeenAssign && (isAfterAppStart || isFreshDispatch) && !isUserAck

                if isNewDispatch {
                    seenDispatches[t.id] = effectiveAssignedAt
                    let isSpecialist = t.isSpecialistAssigned || t.assignedRole.uppercased() == "SPECIALIST" || isSpecialistMatch
                    let lmDisp = t.lastMessage
                    let isHoDisp = lmDisp.contains("[Bàn giao ca]")
                    let hoTypeDisp = !isHoDisp ? "" : ((currentUser.isClusterLeader || lmDisp.contains("cho Trưởng cụm")) ? "TO_LEADER" : "PEER_TECH")
                    notifyTechnicianDispatched(
                        ticketId: t.id,
                        donViName: effectiveDonVi,
                        subject: t.subject,
                        isSpecialist: isSpecialist,
                        handoverType: hoTypeDisp,
                        handoverFromName: t.handoverHistory.last?.fromName ?? "",
                        handoverFromCluster: currentUser.maKhuVuc,
                        handoverFromIsLeader: lmDisp.contains("[Bàn giao ca] Trưởng cụm")
                    )
                } else if lastSeenAssign == 0 || !isFreshDispatch || isUserAck {
                    seenDispatches[t.id] = effectiveAssignedAt
                }
            } else if isUserAck || t.isEffectivelyAcknowledged || t.isClosed || t.isResolved {
                seenDispatches[t.id] = effectiveAssignedAt > 0 ? effectiveAssignedAt : now
                if activeAlertTicketId == t.id {
                    stopAlert(ticketId: t.id)
                }
            }

            // 3. ĐÁNH GIÁ MỚI TỪ KHÁCH HÀNG
            if t.rating > 0 {
                markTicketResolvedOrClosed(ticketId: t.id)
                let rateTime = t.feedbackAt > 0 ? t.feedbackAt : t.closedAt
                let lastSeenRate = seenRatings[t.id] ?? 0
                let isFreshRating = rateTime > lastSeenRate && (rateTime >= appStartTime || rateTime >= fiveMinutesAgo)
                if isFreshRating {
                    seenRatings[t.id] = rateTime
                    let isAssignedTech = isPrimary || t.isUserAssigned(email: cleanEmail)
                    let isHelpDeskOrAdmin = currentUser.isHelpDesk || currentUser.isAdmin
                    let isSelfCreated = t.creatorEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == cleanEmail

                    // CHỈ phát âm thanh cho HelpDesk, Admin, hoặc chính KTV/Chuyên viên phụ trách ca:
                    // Tuyệt đối KHÔNG phát cho người tạo phiếu (người dùng đánh giá) hoặc người dùng thông thường:
                    if (isHelpDeskOrAdmin || isAssignedTech) && !isSelfCreated {
                        notifyTicketRated(ticketId: t.id, rating: t.rating, feedback: t.feedback, donViName: effectiveDonVi)
                    }
                } else if lastSeenRate == 0 {
                    seenRatings[t.id] = rateTime
                }
            }

            // 4. KTV BÁO ĐÃ XỬ LÝ XONG SỰ CỐ / NGƯỜI YÊU CẦU TỰ XỬ LÝ / TỰ ĐỘNG TRẢ VỀ BM-710
            let isBm710 = t.resolvedReason.uppercased() == "BM710_PENDING_FORM" ||
                (t.lastMessage.contains("TỰ ĐỘNG TRẢ VỀ") && t.lastMessage.contains("YÊU CẦU BIỂU MẪU"))
            let isSelf = !isBm710 && (t.isSelfResolved || t.resolvedReason.uppercased() == "SELF_RESOLVED")
            let isResolvedCase = (t.resolvedAt > 0 && t.isResolved) || ((isSelf || isBm710) && (t.isClosed || t.isResolved))
            let resolvedByEmail = t.resolvedBy.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let isMeResolved = !cleanEmail.isEmpty && (
                resolvedByEmail == cleanEmail ||
                (resolvedByEmail.contains("@") && cleanEmail.contains("@") && resolvedByEmail.components(separatedBy: "@").first == cleanEmail.components(separatedBy: "@").first)
            )
            let isSelfCreated = t.creatorEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == cleanEmail
            let isAssignedTech = isPrimary || t.isUserAssigned(email: cleanEmail) || t.coTechnicians.contains(where: { $0.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == cleanEmail })
            let isStaffTarget = isBm710
                ? (currentUser.isAdmin || currentUser.isHelpDesk || isSelfCreated)
                : (isSelf
                    ? (!isSelfCreated && (currentUser.isAdmin || currentUser.isHelpDesk || isAssignedTech || isClusterMatch || isSpecialistMatch))
                    : (!isMeResolved && (currentUser.isAdmin || currentUser.isHelpDesk || isSelfCreated)))
            if isResolvedCase && isStaffTarget {
                let resolvedTimestamp = t.resolvedAt > 0 ? t.resolvedAt : t.closedAt
                let lastSeenRes = seenResolved[t.id] ?? 0
                let isFreshResolved = resolvedTimestamp > lastSeenRes && (resolvedTimestamp >= appStartTime || resolvedTimestamp >= fiveMinutesAgo)
                if isFreshResolved {
                    seenResolved[t.id] = resolvedTimestamp
                    let isSpecialist = t.isSpecialistAssigned || t.assignedRole.uppercased() == "SPECIALIST"
                    notifyTicketResolved(
                        ticketId: t.id,
                        donViName: effectiveDonVi,
                        subject: t.subject,
                        techName: t.resolvedByName,
                        resolvedReason: isBm710 ? "BM710_PENDING_FORM" : t.resolvedReason,
                        isSpecialist: isSpecialist
                    )
                } else if lastSeenRes == 0 {
                    seenResolved[t.id] = resolvedTimestamp
                }
            }
        }
    }
}
