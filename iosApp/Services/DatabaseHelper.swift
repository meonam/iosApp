import Foundation

// MARK: - DATABASE REST VALUE HELPER (QLTB Enterprise Self-Hosted Backend)
public typealias DbHelper = DatabaseHelper

public struct DatabaseHelper {
    public static func getString(_ field: [String: Any]?) -> String {
        return field?["stringValue"] as? String ?? ""
    }

    public static func getInt64(_ field: [String: Any]?) -> Int64 {
        if let str = field?["integerValue"] as? String, let val = Int64(str) {
            return val
        }
        if let num = field?["integerValue"] as? Int64 {
            return num
        }
        if let num = field?["integerValue"] as? Int {
            return Int64(num)
        }
        return 0
    }

    public static func getInt(_ field: [String: Any]?) -> Int {
        return Int(getInt64(field))
    }

    public static func getDouble(_ field: [String: Any]?) -> Double {
        if let d = field?["doubleValue"] as? Double {
            return d
        }
        if let str = field?["doubleValue"] as? String, let val = Double(str) {
            return val
        }
        return Double(getInt64(field))
    }

    public static func getBool(_ field: [String: Any]?, defaultValue: Bool = false) -> Bool {
        if let b = field?["booleanValue"] as? Bool { return b }
        if let s = field?["stringValue"] as? String { return s.lowercased() == "true" || s == "1" }
        if let i = field?["integerValue"] as? String { return i == "1" }
        return defaultValue
    }

    public static func getArray(_ field: [String: Any]?) -> [[String: Any]] {
        if let arrObj = field?["arrayValue"] as? [String: Any],
           let values = arrObj["values"] as? [[String: Any]] {
            return values
        }
        return []
    }

    public static func getStringArray(_ field: [String: Any]?) -> [String] {
        return getArray(field).compactMap { $0["stringValue"] as? String }
    }

    public static func getMap(_ field: [String: Any]?) -> [String: Any] {
        if let mapObj = field?["mapValue"] as? [String: Any],
           let fields = mapObj["fields"] as? [String: Any] {
            return fields
        }
        return [:]
    }

    // MARK: - 2-Parameter Convenience Overloads (dictionary + key)
    public static func getString(_ fields: [String: Any]?, _ key: String) -> String {
        return getString(fields?[key] as? [String: Any])
    }

    public static func getInt64(_ fields: [String: Any]?, _ key: String) -> Int64 {
        return getInt64(fields?[key] as? [String: Any])
    }

    public static func getInt(_ fields: [String: Any]?, _ key: String) -> Int {
        return getInt(fields?[key] as? [String: Any])
    }

    public static func getDouble(_ fields: [String: Any]?, _ key: String) -> Double {
        return getDouble(fields?[key] as? [String: Any])
    }

    public static func getBool(_ fields: [String: Any]?, _ key: String, defaultValue: Bool = false) -> Bool {
        return getBool(fields?[key] as? [String: Any], defaultValue: defaultValue)
    }

    public static func getArray(_ fields: [String: Any]?, _ key: String) -> [[String: Any]] {
        return getArray(fields?[key] as? [String: Any])
    }

    public static func getStringArray(_ fields: [String: Any]?, _ key: String) -> [String] {
        return getStringArray(fields?[key] as? [String: Any])
    }

    public static func getMap(_ fields: [String: Any]?, _ key: String) -> [String: Any] {
        return getMap(fields?[key] as? [String: Any])
    }

    // Tiện ích đóng gói Swift Value sang Database REST format
    public static func valueToFirestore(_ value: Any) -> [String: Any] {
        if let str = value as? String {
            return ["stringValue": str]
        } else if let b = value as? Bool {
            return ["booleanValue": b]
        } else if let num = value as? Int64 {
            return ["integerValue": String(num)]
        } else if let num = value as? Int {
            return ["integerValue": String(num)]
        } else if let num = value as? Double {
            return ["doubleValue": num]
        } else if let arr = value as? [String] {
            return ["arrayValue": ["values": arr.map { ["stringValue": $0] }]]
        } else if let dict = value as? [String: String] {
            var fields: [String: Any] = [:]
            for (k, v) in dict { fields[k] = ["stringValue": v] }
            return ["mapValue": ["fields": fields]]
        }
        return ["stringValue": "\(value)"]
    }

    public static func valueToDb(_ value: Any) -> [String: Any] {
        return valueToFirestore(value)
    }

    public static let didRefreshAuthTokenNotification = Notification.Name("qltb.didRefreshAuthToken")
    public static let didExpireSessionNotification = Notification.Name("qltb.didExpireSession")

    // MARK: - BULLETPROOF DATABASE REST EXECUTOR
    @discardableResult
    public static func executeSafeRequest(_ originalRequest: URLRequest, timeoutInterval: TimeInterval = 15.0) async -> (Data, HTTPURLResponse)? {
        var req = originalRequest
        req.timeoutInterval = timeoutInterval

        let authHeader = req.value(forHTTPHeaderField: "Authorization") ?? ""
        var hadBearer = false
        if !authHeader.isEmpty {
            if authHeader.hasPrefix("Bearer ") {
                let tokenPart = String(authHeader.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
                if tokenPart.hasPrefix("ey") && tokenPart.count > 40 {
                    hadBearer = true
                } else {
                    req.setValue(nil, forHTTPHeaderField: "Authorization")
                }
            } else {
                hadBearer = true
            }
        }

        // 2. Thực thi request
        if let (data, response) = try? await URLSession.shared.data(for: req),
           let httpResponse = response as? HTTPURLResponse {

            // Thành công (200...299)
            if (200...299).contains(httpResponse.statusCode) {
                return (data, httpResponse)
            }

            // 3. Fallback on 401 Unauthorized or 403 Forbidden: Ưu tiên làm mới JWT của chính người dùng trước khi fallback Guest
            if (httpResponse.statusCode == 401 || httpResponse.statusCode == 403) {
                let savedRefresh = UserDefaults.standard.string(forKey: "saved_auth_refresh_token") ?? ""
                if !savedRefresh.isEmpty && !savedRefresh.hasPrefix("refresh_"),
                   let refreshed = await AuthService.shared.refreshToken(refreshToken: savedRefresh) {
                    UserDefaults.standard.set(refreshed.idToken, forKey: "saved_auth_token")
                    if !refreshed.newRefreshToken.isEmpty {
                        UserDefaults.standard.set(refreshed.newRefreshToken, forKey: "saved_auth_refresh_token")
                    }
                    SseRealtimeClient.shared.start(idToken: refreshed.idToken)
                    DispatchQueue.main.async {
                        NotificationCenter.default.post(
                            name: DatabaseHelper.didRefreshAuthTokenNotification,
                            object: nil,
                            userInfo: [
                                "idToken": refreshed.idToken,
                                "refreshToken": refreshed.newRefreshToken
                            ]
                        )
                    }
                    var retryReq = originalRequest
                    retryReq.timeoutInterval = timeoutInterval
                    retryReq.setValue("Bearer \(refreshed.idToken)", forHTTPHeaderField: "Authorization")
                    if let (retryData, retryResponse) = try? await URLSession.shared.data(for: retryReq),
                       let retryHttp = retryResponse as? HTTPURLResponse,
                       (200...299).contains(retryHttp.statusCode) {
                        return (retryData, retryHttp)
                    }
                }

                // Nếu endpoint thuộc dữ liệu phân quyền người dùng và phiên thật đã hết hạn (401) -> thông báo đăng nhập lại thay vì âm thầm rơi về Guest (0 phiếu)
                let reqUrlLower = (originalRequest.url?.absoluteString ?? "").lowercased()
                let isUserScopedUrl = reqUrlLower.contains("/support_tickets") || reqUrlLower.contains("/notifications") || reqUrlLower.contains("/api/companies/")
                let hasSavedEmail = !(UserDefaults.standard.string(forKey: "saved_auth_email") ?? "").isEmpty
                if httpResponse.statusCode == 401 && isUserScopedUrl && hasSavedEmail {
                    DispatchQueue.main.async {
                        NotificationCenter.default.post(name: DatabaseHelper.didExpireSessionNotification, object: nil)
                    }
                    return (data, httpResponse)
                }

                let isReadRequest = (originalRequest.httpMethod ?? "GET").uppercased() == "GET"
                if isReadRequest && !isUserScopedUrl, let freshToken = await AuthService.shared.ensureGuestToken() {
                    var retryReq = originalRequest
                    retryReq.timeoutInterval = timeoutInterval
                    retryReq.setValue("Bearer \(freshToken)", forHTTPHeaderField: "Authorization")
                    if let (retryData, retryResponse) = try? await URLSession.shared.data(for: retryReq),
                       let retryHttp = retryResponse as? HTTPURLResponse,
                       (200...299).contains(retryHttp.statusCode) {
                        return (retryData, retryHttp)
                    }
                }

                if hadBearer && isReadRequest && !isUserScopedUrl {
                    var retryReq = originalRequest
                    retryReq.timeoutInterval = timeoutInterval
                    retryReq.setValue(nil, forHTTPHeaderField: "Authorization")
                    if let (retryData, retryResponse) = try? await URLSession.shared.data(for: retryReq),
                       let retryHttp = retryResponse as? HTTPURLResponse,
                       (200...299).contains(retryHttp.statusCode) {
                        return (retryData, retryHttp)
                    }
                }
            }

            return (data, httpResponse)
        }

        // 4. In case of network failure/timeout, attempt one fallback retry without Authorization
        var fallbackReq = originalRequest
        fallbackReq.timeoutInterval = timeoutInterval
        fallbackReq.setValue(nil, forHTTPHeaderField: "Authorization")
        if let (data, response) = try? await URLSession.shared.data(for: fallbackReq),
           let httpResponse = response as? HTTPURLResponse {
            return (data, httpResponse)
        }

        return nil
    }

    public static func safeGet(url: URL, idToken: String = "") async -> (data: Data, statusCode: Int)? {
        var req = URLRequest(url: url)
        if !idToken.isEmpty {
            req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        }
        guard let (data, resp) = await executeSafeRequest(req) else { return nil }
        return (data, resp.statusCode)
    }

    public static func safePost(url: URL, body: Data, idToken: String = "") async -> (data: Data, statusCode: Int)? {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        if !idToken.isEmpty {
            req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        }
        guard let (data, resp) = await executeSafeRequest(req) else { return nil }
        return (data, resp.statusCode)
    }

    public static func safePatch(url: URL, body: Data, idToken: String = "") async -> (data: Data, statusCode: Int)? {
        var req = URLRequest(url: url)
        req.httpMethod = "PATCH"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        if !idToken.isEmpty {
            req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        }
        guard let (data, resp) = await executeSafeRequest(req) else { return nil }
        return (data, resp.statusCode)
    }

    public static func safeDelete(url: URL, idToken: String = "") async -> (data: Data, statusCode: Int)? {
        var req = URLRequest(url: url)
        req.httpMethod = "DELETE"
        if !idToken.isEmpty {
            req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        }
        guard let (data, resp) = await executeSafeRequest(req) else { return nil }
        return (data, resp.statusCode)
    }

    // MARK: - HÀM ĐỒNG BỘ ĐA BIẾN THỂ TRƯỜNG DỮ LIỆU
    public static func getFirstNonEmptyString(_ fields: [String: Any]?, keys: [String]) -> String {
        guard let fields = fields else { return "" }
        for key in keys {
            let val = getString(fields[key] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !val.isEmpty {
                return val
            }
        }
        return ""
    }

    public static func resolvePhone(_ fields: [String: Any]?) -> String {
        return getFirstNonEmptyString(fields, keys: ["phone", "phoneNumber", "soDienThoai", "sdt", "soDT"])
    }
}

// MARK: - SHARED SSE REALTIME CLIENT (1 KẾT NỐI DUY NHẤT + FALLBACK 60s)
public final class SseRealtimeClient {
    public static let shared = SseRealtimeClient()
    public static let didReceiveChangeNotification = Notification.Name("QLTB_SseRealtimeChange")

    public private(set) var isConnected: Bool = false
    private var streamTask: Task<Void, Never>? = nil
    private var currentToken: String = ""

    private lazy var sseSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 300
        cfg.timeoutIntervalForResource = 0
        cfg.waitsForConnectivity = true
        return URLSession(configuration: cfg)
    }()

    private init() {}

    public func start(idToken: String = "") {
        if !idToken.isEmpty {
            let changed = !currentToken.isEmpty && currentToken != idToken
            currentToken = idToken
            if changed {
                stop()
            }
        }
        guard streamTask == nil else { return }
        streamTask = Task.detached(priority: .utility) { [weak self] in
            var backoffSec: UInt64 = 2
            while !Task.isCancelled {
                guard let self = self else { break }
                let saved = UserDefaults.standard.string(forKey: "saved_auth_token") ?? ""
                let tok = !saved.isEmpty ? saved : self.currentToken
                if tok.isEmpty {
                    self.isConnected = false
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    continue
                }
                let base = ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                guard let url = URL(string: "\(base)/api/realtime/stream") else {
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                    continue
                }
                var req = URLRequest(url: url)
                req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
                req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
                req.timeoutInterval = 300

                do {
                    let (bytes, response) = try await self.sseSession.bytes(for: req)
                    if let http = response as? HTTPURLResponse, (http.statusCode == 401 || http.statusCode == 403) {
                        let savedRefresh = UserDefaults.standard.string(forKey: "saved_auth_refresh_token") ?? ""
                        if !savedRefresh.isEmpty && !savedRefresh.hasPrefix("refresh_"),
                           let refreshed = await AuthService.shared.refreshToken(refreshToken: savedRefresh) {
                            UserDefaults.standard.set(refreshed.idToken, forKey: "saved_auth_token")
                            if !refreshed.newRefreshToken.isEmpty {
                                UserDefaults.standard.set(refreshed.newRefreshToken, forKey: "saved_auth_refresh_token")
                            }
                            self.currentToken = refreshed.idToken
                            DispatchQueue.main.async {
                                NotificationCenter.default.post(
                                    name: DatabaseHelper.didRefreshAuthTokenNotification,
                                    object: nil,
                                    userInfo: [
                                        "idToken": refreshed.idToken,
                                        "refreshToken": refreshed.newRefreshToken
                                    ]
                                )
                            }
                        } else if http.statusCode == 401 && !(UserDefaults.standard.string(forKey: "saved_auth_email") ?? "").isEmpty {
                            DispatchQueue.main.async {
                                NotificationCenter.default.post(name: DatabaseHelper.didExpireSessionNotification, object: nil)
                            }
                        }
                    } else if let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                        self.isConnected = true
                        backoffSec = 2
                        for try await line in bytes.lines {
                            if Task.isCancelled { break }
                            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                            if trimmed.isEmpty || trimmed.hasPrefix(":") { continue }
                            if trimmed.hasPrefix("data:") {
                                let jsonStr = trimmed.dropFirst(5).trimmingCharacters(in: .whitespacesAndNewlines)
                                if let data = jsonStr.data(using: .utf8),
                                   let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                                   let col = obj["collectionPath"] as? String, !col.isEmpty {
                                    let docId = obj["docId"] as? String ?? ""
                                    let cleanCol = col.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                                    DispatchQueue.main.async {
                                        NotificationCenter.default.post(
                                            name: SseRealtimeClient.didReceiveChangeNotification,
                                            object: nil,
                                            userInfo: [
                                                "collectionPath": cleanCol,
                                                "docId": docId
                                            ]
                                        )
                                    }
                                }
                            }
                        }
                    }
                } catch {
                    // Tự động nối lại theo backoff; fallback timer vẫn giữ đồng bộ an toàn
                }
                self.isConnected = false
                if Task.isCancelled { break }
                try? await Task.sleep(nanoseconds: backoffSec * 1_000_000_000)
                backoffSec = min(backoffSec * 2, 15)
            }
            self?.isConnected = false
        }
    }

    public func stop() {
        streamTask?.cancel()
        streamTask = nil
        isConnected = false
    }
}
