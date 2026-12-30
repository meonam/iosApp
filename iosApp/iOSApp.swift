import SwiftUI
import UserNotifications
import AVFoundation
import PushKit

/// Token định danh dùng chung cho `.sheet(item:)` / `.fullScreenCover(item:)` đơn lẻ,
/// tránh chồng nhiều `.sheet` trên cùng 1 View gây kẹt UIPresentationController trên iOS 18/26.
public struct ModalToken: Identifiable, Hashable {
    public let id: String
    public init(_ id: String) { self.id = id }
}

@main
struct iOSApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup {
            MainContainerView()
        }
    }
}

class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate, PKPushRegistryDelegate {
    private var voipRegistry: PKPushRegistry?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey : Any]? = nil
    ) -> Bool {
        // 0. Kích hoạt đồng bộ tên miền từ xa (nếu Admin bật chuyển đổi) + bộ gom lỗi crash iOS
        ServerConfig.syncRemoteEndpointIfNeeded(force: true)
        ClientErrorReporter.install()

        // 0b. Chuẩn hóa thanh tiêu đề xanh thương hiệu Saigon Co.op (#003087) cho toàn bộ Form Sheet dùng NavigationView
        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithOpaqueBackground()
        navAppearance.backgroundColor = UIColor(red: 0x00 / 255.0, green: 0x30 / 255.0, blue: 0x87 / 255.0, alpha: 1.0)
        navAppearance.titleTextAttributes = [
            .foregroundColor: UIColor.white,
            .font: UIFont.boldSystemFont(ofSize: 16)
        ]
        navAppearance.largeTitleTextAttributes = [.foregroundColor: UIColor.white]
        let whiteBtnAppearance = UIBarButtonItemAppearance()
        whiteBtnAppearance.normal.titleTextAttributes = [.foregroundColor: UIColor.white]
        whiteBtnAppearance.highlighted.titleTextAttributes = [.foregroundColor: UIColor.white.withAlphaComponent(0.75)]
        navAppearance.buttonAppearance = whiteBtnAppearance
        navAppearance.doneButtonAppearance = whiteBtnAppearance
        navAppearance.backButtonAppearance = whiteBtnAppearance
        UINavigationBar.appearance().standardAppearance = navAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = navAppearance
        UINavigationBar.appearance().compactAppearance = navAppearance
        UINavigationBar.appearance().tintColor = .white

        // 1. Cấu hình AudioSession ngoài Main Thread để không chặn khởi động trên iOS 18/26
        DispatchQueue.global(qos: .utility).async {
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            } catch {
                print("[AppDelegate] AudioSession setup error: \(error)")
            }
        }


        // 2. Đăng ký UNUserNotificationCenterDelegate & xin quyền thông báo
        let center = UNUserNotificationCenter.current()
        center.delegate = self

        // Tạo Category với Action buttons đồng bộ Android: [✅ TIẾP NHẬN XỬ LÝ] và [✅ ĐÃ TIẾP NHẬN]
        let ackDispatchAction = UNNotificationAction(
            identifier: "ACK_DISPATCH",
            title: "✅ TIẾP NHẬN XỬ LÝ",
            options: [.foreground]
        )
        let dispatchCategory = UNNotificationCategory(
            identifier: "DISPATCH_ALERT",
            actions: [ackDispatchAction],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )

        let ackNewTicketAction = UNNotificationAction(
            identifier: "ACK_NEW_TICKET",
            title: "✅ ĐÃ TIẾP NHẬN",
            options: [.foreground]
        )
        let newTicketCategory = UNNotificationCategory(
            identifier: "NEW_TICKET_ALERT",
            actions: [ackNewTicketAction],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )

        center.setNotificationCategories([dispatchCategory, newTicketCategory])

        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
            print("[AppDelegate] Notification permission granted: \(granted), error: \(String(describing: error))")
            if granted {
                DispatchQueue.main.async {
                    UIApplication.shared.registerForRemoteNotifications()
                }
            }
        }

        // 3. Đăng ký APNs & PushKit (VoIP CallKit) để nhận thông báo + cuộc gọi toàn màn hình ngay cả khi vuốt tắt app
        application.setMinimumBackgroundFetchInterval(UIApplication.backgroundFetchIntervalMinimum)
        application.registerForRemoteNotifications()
        _ = CallKitManager.shared
        let registry = PKPushRegistry(queue: .main)
        registry.delegate = self
        registry.desiredPushTypes = [.voIP]
        self.voipRegistry = registry
        return true
    }

    // MARK: - TỰ ĐỘNG ĐỒNG BỘ MÃ APNs / VOIP MỖI KHI MỞ APP (XỬ LÝ MÁY MỚI CÀI LẠI / KHÔI PHỤC iCLOUD)
    private var lastAutoTokenSyncAt: TimeInterval = 0
    func applicationDidBecomeActive(_ application: UIApplication) {
        let now = Date().timeIntervalSince1970
        guard now - lastAutoTokenSyncAt >= 60 else { return }
        lastAutoTokenSyncAt = now
        application.registerForRemoteNotifications()
        AppDelegate.uploadCachedApnsTokenIfPossible()
        AppDelegate.uploadCachedVoipTokenIfPossible()
    }

    // MARK: - BACKGROUND FETCH (iOS tự gọi để fetch data định kỳ khi app ở nền)
    func application(
        _ application: UIApplication,
        performFetchWithCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        // Trigger fetch tickets ngay khi iOS cho phép background fetch
        NotificationCenter.default.post(name: Notification.Name("QLTB_BackgroundFetch"), object: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            completionHandler(.newData)
        }
    }

    // MARK: - APNs TOKEN UPLOAD LÊN FIRESTORE (để server push về thiết bị này qua FCM)
    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        let tokenStr = deviceToken.map { String(format: "%02.2hhx", $0) }.joined()
        print("[AppDelegate] APNs token: \(tokenStr)")

        // Lưu local để dùng khi upload
        UserDefaults.standard.set(tokenStr, forKey: "apns_device_token")

        // Upload token lên Firestore cho field apnsToken của user document
        uploadApnsToken(tokenStr)
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        print("[AppDelegate] APNs registration failed: \(error)")
    }

    // MARK: - SILENT PUSH NHẬN TỪ SERVER (content-available: 1) → TRIGGER FETCH NGAY LẬP TỨC
    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        // Server gửi silent push báo có ticket mới hoặc cuộc gọi đến / hủy cuộc gọi
        print("[AppDelegate] Remote push received: \(userInfo)")
        if let type = userInfo["type"] as? String {
            if type == "INCOMING_CALL" {
                IncomingCallManager.shared.handleIncomingCallFromPush(userInfo: userInfo)
            } else if type == "CALL_CANCELLED" {
                let cid = (userInfo["callId"] as? String) ?? ""
                if !cid.isEmpty {
                    CallKitManager.shared.reportCallEnded(callId: cid, reason: .remoteEnded)
                    IncomingCallManager.shared.cancelIncomingCall(callId: cid)
                }
            } else if type == "TICKET_CLAIMED" || type == "CANCEL_DISPATCH_ALERT" {
                let tid = (userInfo["ticketId"] as? String) ?? ""
                if !tid.isEmpty {
                    VoiceNotificationHelper.shared.stopAlert(ticketId: tid)
                }
                completionHandler(.noData)
                return
            } else {
                let voiceDelay: Double = application.applicationState == .active ? 0.0 : 0.85
                DispatchQueue.main.asyncAfter(deadline: .now() + voiceDelay) {
                    VoiceNotificationHelper.shared.handlePushNotification(userInfo: userInfo)
                }
                NotificationCenter.default.post(name: Notification.Name("QLTB_BackgroundFetch"), object: nil)
            }
        } else {
            let voiceDelay: Double = application.applicationState == .active ? 0.0 : 0.85
            DispatchQueue.main.asyncAfter(deadline: .now() + voiceDelay) {
                VoiceNotificationHelper.shared.handlePushNotification(userInfo: userInfo)
            }
            NotificationCenter.default.post(name: Notification.Name("QLTB_BackgroundFetch"), object: nil)
        }

        let isBroadcastVoice = (userInfo["type"] as? String)?.uppercased() == "SYSTEM_NOTIFICATION"
            && String(describing: userInfo["enableVoiceRead"] ?? "").lowercased() == "true"
        let bgWait: Double = isBroadcastVoice ? 15.0 : 5.0
        DispatchQueue.main.asyncAfter(deadline: .now() + bgWait) {
            completionHandler(.newData)
        }
    }

    // MARK: - PUSHKIT VOIP DELEGATE (ĐÁNH THỨC CALLKIT TOÀN MÀN HÌNH KỂ CẢ KHI VUỐT TẮT APP)
    func pushRegistry(
        _ registry: PKPushRegistry,
        didUpdate pushCredentials: PKPushCredentials,
        for type: PKPushType
    ) {
        guard type == .voIP else { return }
        let tokenStr = pushCredentials.token.map { String(format: "%02.2hhx", $0) }.joined()
        print("[AppDelegate] PushKit VoIP token: \(tokenStr)")
        UserDefaults.standard.set(tokenStr, forKey: "voip_device_token")
        AppDelegate.uploadVoipTokenStatic(tokenStr)
    }

    func pushRegistry(_ registry: PKPushRegistry, didInvalidatePushTokenFor type: PKPushType) {
        guard type == .voIP else { return }
        UserDefaults.standard.removeObject(forKey: "voip_device_token")
        print("[AppDelegate] PushKit VoIP token invalidated")
    }

    func pushRegistry(
        _ registry: PKPushRegistry,
        didReceiveIncomingPushWith payload: PKPushPayload,
        for type: PKPushType,
        completion: @escaping () -> Void
    ) {
        guard type == .voIP else {
            completion()
            return
        }
        let data = payload.dictionaryPayload
        let callId = (data["callId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? UUID().uuidString
        let callerName = (data["callerName"] as? String) ?? "Cuộc gọi nội bộ QLTB"
        let callerEmail = (data["callerEmail"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        let callerRole = (data["callerRole"] as? String) ?? "HelpDesk"
        let targetEmail = (data["targetEmail"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        let targetRole = (data["targetRole"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() ?? ""
        let savedComp = UserDefaults.standard.string(forKey: "saved_auth_company_id") ?? "SGCOOP"
        let compId = ((data["companyId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()).flatMap { $0.isEmpty ? nil : $0 } ?? savedComp

        let info = IncomingCallInfo(
            id: callId,
            callerName: callerName,
            callerEmail: callerEmail,
            callerRole: callerRole,
            targetEmail: targetEmail,
            targetRole: targetRole,
            companyId: compId,
            createdAt: Int64(Date().timeIntervalSince1970 * 1000),
            offerSdp: ""
        )

        // BẮT BUỘC theo quy định iOS 13+: gọi reportNewIncomingCall đồng bộ ngay trong callback PushKit
        CallKitManager.shared.reportIncomingCall(info: info) { _ in
            completion()
        }
    }

    // MARK: - UPLOAD APNs & VOIP TOKEN LÊN FIRESTORE
    public static func uploadCachedApnsTokenIfPossible() {
        guard let token = UserDefaults.standard.string(forKey: "apns_device_token"), !token.isEmpty else { return }
        AppDelegate.uploadApnsTokenStatic(token)
    }

    public static func uploadCachedVoipTokenIfPossible() {
        guard let token = UserDefaults.standard.string(forKey: "voip_device_token"), !token.isEmpty else { return }
        AppDelegate.uploadVoipTokenStatic(token)
    }

    // Gỡ sạch voipToken & apnsToken của thiết bị này khỏi tài khoản trên Server khi Đăng xuất
    public static func clearDeviceTokensOnServer(companyId: String, email: String, idToken: String) {
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleanEmail.isEmpty, !cleanComp.isEmpty, !idToken.isEmpty else { return }

        let voipTok = (UserDefaults.standard.string(forKey: "voip_device_token") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let apnsTok = (UserDefaults.standard.string(forKey: "apns_device_token") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        let urlStr = "\(ServerConfig.serverBaseUrl)/api/auth/logout-device"
        guard let url = URL(string: urlStr) else { return }

        let payload: [String: Any] = [
            "companyId": cleanComp,
            "email": cleanEmail,
            "voipToken": voipTok,
            "apnsToken": apnsTok,
            "clearAllIos": voipTok.isEmpty && apnsTok.isEmpty
        ]
        guard let bodyData = try? JSONSerialization.data(withJSONObject: payload) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = bodyData
        request.timeoutInterval = 8

        URLSession.shared.dataTask(with: request) { _, resp, err in
            if let httpResp = resp as? HTTPURLResponse {
                print("[AppDelegate] Logout device token clear: \(httpResp.statusCode)")
            } else if let err = err {
                print("[AppDelegate] Logout device token clear error: \(err)")
            }
        }.resume()
    }

    private static func uploadVoipTokenStatic(_ token: String) {
        guard let idToken = UserDefaults.standard.string(forKey: "saved_auth_token"),
              !idToken.isEmpty,
              let email = UserDefaults.standard.string(forKey: "saved_auth_email"),
              !email.isEmpty,
              let companyId = UserDefaults.standard.string(forKey: "saved_auth_company_id"),
              !companyId.isEmpty else { return }

        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let encodedEmail = cleanEmail.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? cleanEmail

        let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/users/\(encodedEmail)?updateMask.fieldPaths=voipToken&updateMask.fieldPaths=platform"
        guard let url = URL(string: urlStr) else { return }

        let body: [String: Any] = [
            "fields": [
                "voipToken": ["stringValue": token],
                "platform": ["stringValue": "iOS"]
            ]
        ]
        guard let bodyData = try? JSONSerialization.data(withJSONObject: body) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = bodyData
        request.timeoutInterval = 10

        if let idToken = UserDefaults.standard.string(forKey: "saved_auth_token"), !idToken.isEmpty {
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        }

        Task {
            if let (_, httpResp) = await DatabaseHelper.executeSafeRequest(request) {
                print("[AppDelegate] VoIP token upload: \(httpResp.statusCode)")
            } else {
                print("[AppDelegate] VoIP token upload error")
            }
        }
    }

    private func uploadApnsToken(_ token: String) {
        AppDelegate.uploadApnsTokenStatic(token)
    }

    private static func uploadApnsTokenStatic(_ token: String) {
        guard let idToken = UserDefaults.standard.string(forKey: "saved_auth_token"),
              !idToken.isEmpty,
              let email = UserDefaults.standard.string(forKey: "saved_auth_email"),
              !email.isEmpty,
              let companyId = UserDefaults.standard.string(forKey: "saved_auth_company_id"),
              !companyId.isEmpty else { return }

        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanComp = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let encodedEmail = cleanEmail.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? cleanEmail

        // PATCH apnsToken vào document user trong Firestore
        let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanComp)/users/\(encodedEmail)?updateMask.fieldPaths=apnsToken&updateMask.fieldPaths=platform"
        guard let url = URL(string: urlStr) else { return }

        let body: [String: Any] = [
            "fields": [
                "apnsToken": ["stringValue": token],
                "platform": ["stringValue": "iOS"]
            ]
        ]
        guard let bodyData = try? JSONSerialization.data(withJSONObject: body) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = bodyData
        request.timeoutInterval = 10

        if let idToken = UserDefaults.standard.string(forKey: "saved_auth_token"), !idToken.isEmpty {
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        }

        Task {
            if let (_, httpResp) = await DatabaseHelper.executeSafeRequest(request) {
                print("[AppDelegate] APNs token upload: \(httpResp.statusCode)")
            } else {
                print("[AppDelegate] APNs token upload error")
            }
        }
    }

    // MARK: - UNUserNotificationCenterDelegate: BẮT BUỘC ĐỂ THẢ BANNER TỪ TRÊN XUỐNG KHI ĐANG MỞ APP
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let userInfo = notification.request.content.userInfo
        print("[AppDelegate] willPresent notification received: \(userInfo)")

        let pushType = (userInfo["type"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if pushType == "TICKET_CLAIMED" || pushType == "CANCEL_DISPATCH_ALERT" {
            let tid = (userInfo["ticketId"] as? String) ?? ""
            if !tid.isEmpty {
                VoiceNotificationHelper.shared.stopAlert(ticketId: tid)
            }
            completionHandler([])
            return
        }

        // Phát giọng nói trực tiếp nếu nhận được remote push khi đang mở app (foreground)
        VoiceNotificationHelper.shared.handlePushNotification(userInfo: userInfo)

        // Tin nhắn chat (NEW_MESSAGE) không đọc TTS nên LUÔN giữ tiếng ping (.sound) kiểu Zalo ngay cả khi đang mở app
        let isChatMessage = (pushType == "NEW_MESSAGE")
        let muteSystemSound = !isChatMessage && VoiceNotificationHelper.shared.isVoiceEnabled
        if #available(iOS 14.0, *) {
            completionHandler(muteSystemSound ? [.banner, .badge, .list] : [.banner, .badge, .list, .sound])
        } else {
            completionHandler(muteSystemSound ? [.alert, .badge] : [.alert, .badge, .sound])
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        let actionId = response.actionIdentifier
        let ticketId = userInfo["ticketId"] as? String ?? ""

        // Dừng chuông alert nếu có ticketId
        if !ticketId.isEmpty {
            VoiceNotificationHelper.shared.stopAlert(ticketId: ticketId)
        }

        // Điều hướng đến màn hình chat ticket khi:
        // 1. Bấm nút "✅ TIẾP NHẬN XỬ LÝ" (ACK_DISPATCH)
        // 2. Bấm nút "✅ ĐÃ TIẾP NHẬN" (ACK_NEW_TICKET)
        // 3. Bấm vào bất kỳ thông báo nào có ticketId (UNNotificationDefaultActionIdentifier)
        let isNavigateAction = actionId == "ACK_DISPATCH"
            || actionId == "ACK_NEW_TICKET"
            || actionId == UNNotificationDefaultActionIdentifier

        if !ticketId.isEmpty && isNavigateAction {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                NotificationCenter.default.post(
                    name: Notification.Name("QLTB_NavigateToTicket"),
                    object: nil,
                    userInfo: [
                        "ticketId": ticketId,
                        "action": actionId
                    ]
                )
            }
        }

        completionHandler()
    }
} // end AppDelegate
