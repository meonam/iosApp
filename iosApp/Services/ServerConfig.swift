import Foundation

// MARK: - TRUNG TÂM CẤU HÌNH MÁY CHỦ QLTB (POSTGRESQL + NODE.JS + WEBRTC)
// QUY TẮC BẮT BUỘC: 100% kết nối qua URLSession REST API của máy chủ Backend PostgreSQL.
// TUYỆT ĐỐI KHÔNG dùng Firebase SDK hay Google Cloud Firestore SDK.
// Hỗ trợ tự động chuyển đổi tên miền từ xa an toàn qua /api/system/endpoint-config (Verify-Before-Switch + Auto-Fallback).
public struct ServerConfig {
    public static let defaultServerHost = "supportcenter-dev.saigonco-op.vn"
    private static let migratedHostDefaultsKey = "qltb_migrated_server_host"
    private static let lock = NSLock()
    private static var _cachedHost: String?
    private static var _lastSyncAttempt: TimeInterval = 0

    public static var serverHost: String {
        lock.lock()
        defer { lock.unlock() }
        if let cached = _cachedHost, !cached.isEmpty {
            return cached
        }
        let saved = sanitizeHost(UserDefaults.standard.string(forKey: migratedHostDefaultsKey))
        let resolved = saved.isEmpty ? defaultServerHost : saved
        _cachedHost = resolved
        return resolved
    }

    public static func sanitizeHost(_ raw: String?) -> String {
        guard var s = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !s.isEmpty else {
            return ""
        }
        if s.hasPrefix("https://") { s.removeFirst(8) }
        else if s.hasPrefix("http://") { s.removeFirst(7) }
        if let idx = s.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" || $0 == ":" }) {
            s = String(s[..<idx])
        }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.count >= 4, s.count <= 253,
              s.contains("."), !s.hasPrefix("."), !s.hasSuffix("."), !s.contains(".."),
              s != "localhost", !s.hasPrefix("127."), !s.hasPrefix("0."), !s.hasPrefix("169.254.") else {
            return ""
        }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.-")
        guard s.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return "" }
        return s
    }

    private static func saveHostOverride(_ host: String) {
        let clean = sanitizeHost(host)
        lock.lock()
        _cachedHost = clean.isEmpty ? defaultServerHost : clean
        lock.unlock()
        if clean.isEmpty || clean == defaultServerHost {
            UserDefaults.standard.removeObject(forKey: migratedHostDefaultsKey)
        } else {
            UserDefaults.standard.set(clean, forKey: migratedHostDefaultsKey)
        }
    }

    private static func probeHostHealth(_ host: String, completion: @escaping (Bool) -> Void) {
        let clean = sanitizeHost(host)
        guard !clean.isEmpty, let url = URL(string: "https://\(clean)/api/health") else {
            completion(false)
            return
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5)
        req.httpMethod = "GET"
        URLSession.shared.dataTask(with: req) { _, resp, _ in
            if let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                completion(true)
                return
            }
            guard let fallbackUrl = URL(string: "https://\(clean)/health") else {
                completion(false)
                return
            }
            var fbReq = URLRequest(url: fallbackUrl, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5)
            fbReq.httpMethod = "GET"
            URLSession.shared.dataTask(with: fbReq) { _, resp2, _ in
                let ok = (resp2 as? HTTPURLResponse).map { (200...299).contains($0.statusCode) } ?? false
                completion(ok)
            }.resume()
        }.resume()
    }

    private static func fetchEndpointConfig(from host: String, completion: @escaping ((enabled: Bool, activeHost: String)?) -> Void) {
        guard let url = URL(string: "https://\(host)/api/system/endpoint-config") else {
            completion(nil)
            return
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5)
        req.httpMethod = "GET"
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let data = data,
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                completion(nil)
                return
            }
            let enabled = (obj["migrationEnabled"] as? Bool) ?? false
            let active = sanitizeHost(obj["activeHost"] as? String)
            completion((enabled, active))
        }.resume()
    }

    /// Đồng bộ tên miền mới từ máy chủ (chạy nền, chỉ đổi sau khi xác thực HTTPS /api/health thành công).
    public static func syncRemoteEndpointIfNeeded(force: Bool = false) {
        let now = Date().timeIntervalSince1970
        lock.lock()
        if !force && (now - _lastSyncAttempt) < 300 {
            lock.unlock()
            return
        }
        _lastSyncAttempt = now
        lock.unlock()

        let current = serverHost
        fetchEndpointConfig(from: current) { cfg in
            if let cfg = cfg {
                if cfg.enabled, !cfg.activeHost.isEmpty, cfg.activeHost != current {
                    probeHostHealth(cfg.activeHost) { ok in
                        if ok { saveHostOverride(cfg.activeHost) }
                    }
                } else if !cfg.enabled, current != defaultServerHost {
                    probeHostHealth(defaultServerHost) { ok in
                        if ok { saveHostOverride("") }
                    }
                }
            } else if current != defaultServerHost {
                // Auto-Fallback: host đã lưu không phản hồi -> hỏi lại defaultServerHost
                fetchEndpointConfig(from: defaultServerHost) { defCfg in
                    guard let defCfg = defCfg else { return }
                    if defCfg.enabled, !defCfg.activeHost.isEmpty, defCfg.activeHost != current {
                        probeHostHealth(defCfg.activeHost) { ok in
                            if ok { saveHostOverride(defCfg.activeHost) }
                        }
                    } else if !defCfg.enabled {
                        saveHostOverride("")
                    }
                }
            }
        }
    }

    public static let projectId = "qltb-81f4c"
    public static let apiKey = "AIzaSyAehFfYkaZZnaOw3zXQNxokB21D2XcUG6A"

    // BẢN ENTERPRISE STANDALONE (SAIGON CO.OP): Toàn bộ định tuyến trỏ về chính `serverHost` của doanh nghiệp
    public static var masterLicenseHost: String { serverHost }
    public static var masterLicenseBaseUrl: String { documentsBaseUrl }

    // ĐÃ CHUYỂN HOÀN TOÀN SANG MÁY CHỦ QLTB ENTERPRISE (POSTGRESQL + EXPRESS)
    public static var serverBaseUrl: String { "https://\(serverHost)" }
    public static var documentsBaseUrl: String { "\(serverBaseUrl)/v1/projects/\(projectId)/databases/(default)/documents" }
    public static var authSignInUrl: String { "\(serverBaseUrl)/v1/accounts:signInWithPassword?key=\(apiKey)" }
    public static var authSignUpUrl: String { "\(serverBaseUrl)/v1/accounts:signUp?key=\(apiKey)" }
    public static var authSendOobUrl: String { "\(serverBaseUrl)/v1/accounts:sendOobCode?key=\(apiKey)" }
    public static var authUpdateUrl: String { "\(serverBaseUrl)/v1/accounts:update?key=\(apiKey)" }
    public static let storageBucket = "\(projectId).firebasestorage.app"
    
    // WebRTC Signaling & CoTurn STUN/TURN (ưu tiên trực tiếp IP public multi-WAN Saigon Co.op)
    public static let turnHost = "113.161.80.131"
    public static let stunServer = "stun:\(turnHost):3478"
    public static let turnServer = "turn:\(turnHost):3478"
    public static let turnUsername = "qltbuser"
    public static let turnPassword = "QltbTurn2026!"
    public static var wsSignalingUrl: String { "wss://\(serverHost)/ws" }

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
