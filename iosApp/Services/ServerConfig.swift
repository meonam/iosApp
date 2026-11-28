import Foundation

// MARK: - TRUNG TÂM CẤU HÌNH MÁY CHỦ QLTB (POSTGRESQL + NODE.JS + WEBRTC)
// QUY TẮC BẮT BUỘC: 100% kết nối qua URLSession REST API của máy chủ Backend PostgreSQL.
// TUYỆT ĐỐI KHÔNG dùng Firebase SDK hay Google Cloud Firestore SDK.
// Khi chuyển sang máy chủ mới, chỉ cần đổi duy nhất hằng số `serverHost` bên dưới (hoặc chạy switch_server.bat).
public struct ServerConfig {
    public static let serverHost = "supportcenter-dev.saigonco-op.vn"
    public static let projectId = "qltb-81f4c"
    public static let apiKey = "AIzaSyAehFfYkaZZnaOw3zXQNxokB21D2XcUG6A"

    // BẢN ENTERPRISE STANDALONE (SAIGON CO.OP): Toàn bộ định tuyến trỏ về chính `serverHost` của doanh nghiệp
    public static let masterLicenseHost = serverHost
    public static let masterLicenseBaseUrl = documentsBaseUrl

    // ĐÃ CHUYỂN HOÀN TOÀN SANG MÁY CHỦ QLTB ENTERPRISE (POSTGRESQL + EXPRESS)
    public static let serverBaseUrl = "https://\(serverHost)"
    public static let documentsBaseUrl = "\(serverBaseUrl)/v1/projects/\(projectId)/databases/(default)/documents"
    public static let authSignInUrl = "\(serverBaseUrl)/v1/accounts:signInWithPassword?key=\(apiKey)"
    public static let authSignUpUrl = "\(serverBaseUrl)/v1/accounts:signUp?key=\(apiKey)"
    public static let authSendOobUrl = "\(serverBaseUrl)/v1/accounts:sendOobCode?key=\(apiKey)"
    public static let authUpdateUrl = "\(serverBaseUrl)/v1/accounts:update?key=\(apiKey)"
    public static let storageBucket = "\(projectId).firebasestorage.app"
    
    // WebRTC Signaling & CoTurn STUN/TURN (ưu tiên trực tiếp IP public multi-WAN Saigon Co.op)
    public static let turnHost = "113.161.80.131"
    public static let stunServer = "stun:\(turnHost):3478"
    public static let turnServer = "turn:\(turnHost):3478"
    public static let turnUsername = "qltbuser"
    public static let turnPassword = "QltbTurn2026!"
    public static let wsSignalingUrl = "wss://\(serverHost)/ws"

    // Định tuyến toàn bộ về máy chủ Backend nội bộ của doanh nghiệp
    public static func resolveFirestoreUrl(for path: String) -> String {
        let clean = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return "\(documentsBaseUrl)/\(clean)"
    }
}

// MARK: - CENTRALIZED iOS ERROR & CRASH REPORTER (GỬI VỀ /api/logs/client-error)
private func qltbUncaughtNSExceptionHandler(_ exception: NSException) {
    let stack = exception.callStackSymbols.joined(separator: "\n")
    let msg = "\(exception.name.rawValue): \(exception.reason ?? "Uncaught NSException")"
    ClientErrorReporter.savePendingCrash(screen: "NSException", message: msg, stack: stack)
}

public enum ClientErrorReporter {
    private static var pendingCrashUrl: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("pending_ios_crash.json")
    }

    public static func install() {
        flushPendingCrash()
        NSSetUncaughtExceptionHandler(qltbUncaughtNSExceptionHandler)
    }

    public static func savePendingCrash(screen: String, message: String, stack: String) {
        guard let fileUrl = pendingCrashUrl,
              let data = buildPayloadData(level: "FATAL", screen: screen, message: message, stack: stack) else {
            return
        }
        try? data.write(to: fileUrl, options: .atomic)
    }

    public static func reportError(screen: String, message: String, stack: String = "", level: String = "ERROR") {
        let cleanMsg = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanMsg.isEmpty,
              let data = buildPayloadData(level: level, screen: screen, message: cleanMsg, stack: stack) else {
            return
        }
        postData(data)
    }

    private static func flushPendingCrash() {
        guard let fileUrl = pendingCrashUrl,
              FileManager.default.fileExists(atPath: fileUrl.path),
              let data = try? Data(contentsOf: fileUrl),
              data.count > 10 else {
            return
        }
        postData(data) { ok in
            if ok { try? FileManager.default.removeItem(at: fileUrl) }
        }
    }

    private static func buildPayloadData(level: String, screen: String, message: String, stack: String) -> Data? {
        let ver = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.5.7"
        let build = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "157"
        let email = UserDefaults.standard.string(forKey: "saved_user_email")
            ?? UserDefaults.standard.string(forKey: "qltb_user_email") ?? ""
        let osVer = ProcessInfo.processInfo.operatingSystemVersionString
        let payload: [String: Any] = [
            "platform": "IOS",
            "level": level,
            "appVersion": "\(ver)-\(build)",
            "userEmail": email,
            "screen": String(screen.prefix(160)),
            "deviceInfo": String("iOS \(osVer)".prefix(200)),
            "message": String(message.prefix(800)),
            "stack": String(stack.prefix(2200))
        ]
        return try? JSONSerialization.data(withJSONObject: payload)
    }

    private static func postData(_ data: Data, completion: ((Bool) -> Void)? = nil) {
        guard let url = URL(string: "\(ServerConfig.serverBaseUrl)/api/logs/client-error") else {
            completion?(false)
            return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 6
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = data
        URLSession.shared.dataTask(with: req) { _, resp, _ in
            let ok = (resp as? HTTPURLResponse).map { (200...299).contains($0.statusCode) } ?? false
            completion?(ok)
        }.resume()
    }
}
