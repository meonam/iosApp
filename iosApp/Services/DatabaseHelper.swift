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

    // MARK: - SINGLE-FLIGHT TOKEN REFRESHER (CHỐNG BÃO REFRESH & VÒNG LẶP ĐƠ KHI APP TỈNH DẬY TỪ NỀN)
    fileprivate actor SharedTokenRefresher {
        static let shared = SharedTokenRefresher()
        private var inFlightTask: Task<(idToken: String, refreshToken: String)?, Never>? = nil
        private var lastSuccessAt: Date = .distantPast
        private var lastResult: (idToken: String, refreshToken: String)? = nil

        func refreshIfNeeded() async -> (idToken: String, refreshToken: String)? {
            let now = Date()
            // Nếu vừa refresh thành công trong vòng 15 giây gần nhất -> dùng lại token mới nhất, không gọi lại server
            if let cached = lastResult, now.timeIntervalSince(lastSuccessAt) < 15.0 {
                return cached
            }
            if let existing = inFlightTask {
                return await existing.value
            }
            let savedRefresh = UserDefaults.standard.string(forKey: "saved_auth_refresh_token") ?? ""
            guard !savedRefresh.isEmpty, !savedRefresh.hasPrefix("refresh_") else {
                return nil
            }
            let task = Task<(idToken: String, refreshToken: String)?, Never> {
                guard let refreshed = await AuthService.shared.refreshToken(refreshToken: savedRefresh) else {
                    return nil
                }
                UserDefaults.standard.set(refreshed.idToken, forKey: "saved_auth_token")
                if !refreshed.newRefreshToken.isEmpty {
                    UserDefaults.standard.set(refreshed.newRefreshToken, forKey: "saved_auth_refresh_token")
                }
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
                return (refreshed.idToken, refreshed.newRefreshToken)
            }
            inFlightTask = task
            let res = await task.value
            inFlightTask = nil
            if let r = res {
                lastResult = r
                lastSuccessAt = Date()
            }
            return res
        }
    }

    /// Xả sạch socket HTTP/2 cũ khi ứng dụng xuống nền để tránh treo kết nối khi mở lại từ trạng thái suspend của iOS
    public static func resetConnectionsOnBackground() {
        URLSession.shared.flush {}
    }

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

        // 2. Thực thi request (có thử lại 1 lần giữ nguyên Authorization nếu iOS vừa tỉnh dậy từ nền gặp socket cũ chết -1005)
        var firstResponse: (Data, HTTPURLResponse)? = nil
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            if let httpResponse = response as? HTTPURLResponse {
                firstResponse = (data, httpResponse)
            }
        } catch let err as URLError {
            let transientCodes: Set<URLError.Code> = [.networkConnectionLost, .cannotConnectToHost, .notConnectedToInternet, .timedOut]
            if transientCodes.contains(err.code) {
                try? await Task.sleep(nanoseconds: 350_000_000)
                if !Task.isCancelled {
                    var retryNetReq = req
                    retryNetReq.cachePolicy = .reloadIgnoringLocalCacheData
                    if let (rData, rResp) = try? await URLSession.shared.data(for: retryNetReq),
                       let rHttp = rResp as? HTTPURLResponse {
                        firstResponse = (rData, rHttp)
                    }
                }
            }
        } catch {
            // Bỏ qua các lỗi huỷ task (CancellationError) khi app xuống nền
        }

        if let (data, httpResponse) = firstResponse {
            // Thành công (200...299)
            if (200...299).contains(httpResponse.statusCode) {
                return (data, httpResponse)
            }

            // 3. CHỈ làm mới JWT khi 401 Unauthorized (TUYỆT ĐỐI KHÔNG refresh lặp vô hạn trên 403 Permission Denied!)
            if httpResponse.statusCode == 401 {
                if let refreshed = await SharedTokenRefresher.shared.refreshIfNeeded() {
                    var retryReq = originalRequest
                    retryReq.timeoutInterval = timeoutInterval
                    retryReq.setValue("Bearer \(refreshed.idToken)", forHTTPHeaderField: "Authorization")
                    if let (retryData, retryResponse) = try? await URLSession.shared.data(for: retryReq),
                       let retryHttp = retryResponse as? HTTPURLResponse,
                       (200...299).contains(retryHttp.statusCode) {
                        return (retryData, retryHttp)
                    }
                }

                // Nếu endpoint thuộc dữ liệu phân quyền người dùng và phiên thật đã hết hạn (401) -> thông báo đăng nhập lại
                let reqUrlLower = (originalRequest.url?.absoluteString ?? "").lowercased()
                let isUserScopedUrl = reqUrlLower.contains("/support_tickets") || reqUrlLower.contains("/notifications") || reqUrlLower.contains("/api/companies/")
                let hasSavedEmail = !(UserDefaults.standard.string(forKey: "saved_auth_email") ?? "").isEmpty
                if isUserScopedUrl && hasSavedEmail {
                    DispatchQueue.main.async {
                        NotificationCenter.default.post(name: DatabaseHelper.didExpireSessionNotification, object: nil)
                    }
                    return (data, httpResponse)
                }

                // Chỉ thử không có Authorization cho đúng endpoint công khai (ví dụ kiểm tra OTA version)
                let isPublicConfig = reqUrlLower.contains("/system_config/ios_version") || reqUrlLower.contains("/system_config/app_versions")
                let isReadRequest = (originalRequest.httpMethod ?? "GET").uppercased() == "GET"
                if hadBearer && isReadRequest && isPublicConfig {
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

// MARK: - SHARED SSE REALTIME CLIENT (1 KẾT NỐI DUY NHẤT + AN TOÀN ĐA LUỒNG + TỰ HỦY SOCKET CŨ KHI XUỐNG NỀN)
public final class SseRealtimeClient {
    public static let shared = SseRealtimeClient()
    public static let didReceiveChangeNotification = Notification.Name("QLTB_SseRealtimeChange")

    private let stateLock = NSLock()
    private var _isConnected: Bool = false
    private var streamTask: Task<Void, Never>? = nil
    private var activeSession: URLSession? = nil
    private var currentToken: String = ""
    private var sessionGeneration: Int = 0

    public var isConnected: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _isConnected
    }

    private func setConnected(_ val: Bool) {
        stateLock.lock()
        _isConnected = val
        stateLock.unlock()
    }

    private func makeFreshSession() -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 45
        cfg.timeoutIntervalForResource = 0
        cfg.waitsForConnectivity = false
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg)
    }

    private init() {}

    public func start(idToken: String = "") {
        var oldSessionToInvalidate: URLSession? = nil
        var oldTaskToCancel: Task<Void, Never>? = nil

        stateLock.lock()
        let cleanIncoming = idToken.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanIncoming.isEmpty {
            let changed = !currentToken.isEmpty && currentToken != cleanIncoming
            currentToken = cleanIncoming
            if changed, let oldTask = streamTask {
                sessionGeneration &+= 1
                oldTaskToCancel = oldTask
                streamTask = nil
                oldSessionToInvalidate = activeSession
                activeSession = nil
                _isConnected = false
            }
        }
        if streamTask != nil {
            stateLock.unlock()
            oldTaskToCancel?.cancel()
            oldSessionToInvalidate?.invalidateAndCancel()
            return
        }
        sessionGeneration &+= 1
        let myGen = sessionGeneration
        stateLock.unlock()

        // Giải phóng URLSession cũ & tạo session mới NGOÀI stateLock để tránh khóa chéo Main Thread khi quay lại từ nền
        oldTaskToCancel?.cancel()
        oldSessionToInvalidate?.invalidateAndCancel()
        let session = makeFreshSession()

        stateLock.lock()
        if sessionGeneration != myGen {
            stateLock.unlock()
            session.invalidateAndCancel()
            return
        }
        activeSession = session
        let capturedTask = Task.detached(priority: .utility) { [weak self] in
            var backoffSec: UInt64 = 2
            while !Task.isCancelled {
                guard let self = self else { break }
                if !self.isCurrentGeneration(myGen) { break }
                let saved = UserDefaults.standard.string(forKey: "saved_auth_token") ?? ""
                let tok = !saved.isEmpty ? saved : self.getCurrentToken()
                if tok.isEmpty {
                    self.setConnected(false)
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
                req.timeoutInterval = 45

                do {
                    let (bytes, response) = try await session.bytes(for: req)
                    if Task.isCancelled || !self.isCurrentGeneration(myGen) { break }
                    if let http = response as? HTTPURLResponse, http.statusCode == 401 {
                        if let refreshed = await DatabaseHelper.SharedTokenRefresher.shared.refreshIfNeeded() {
                            self.setCurrentToken(refreshed.idToken)
                        } else if !(UserDefaults.standard.string(forKey: "saved_auth_email") ?? "").isEmpty {
                            DispatchQueue.main.async {
                                NotificationCenter.default.post(name: DatabaseHelper.didExpireSessionNotification, object: nil)
                            }
                            break
                        }
                    } else if let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                        self.setConnected(true)
                        backoffSec = 2
                        for try await line in bytes.lines {
                            if Task.isCancelled || !self.isCurrentGeneration(myGen) { break }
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
                    // Socket bị đóng khi app xuống nền hoặc rớt mạng -> tự nối lại theo backoff
                }
                self.setConnected(false)
                if Task.isCancelled || !self.isCurrentGeneration(myGen) { break }
                try? await Task.sleep(nanoseconds: backoffSec * 1_000_000_000)
                backoffSec = min(backoffSec * 2, 15)
            }
            self?.finishGeneration(myGen, session: session)
        }
        streamTask = capturedTask
        stateLock.unlock()
    }

    private func isCurrentGeneration(_ gen: Int) -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return sessionGeneration == gen
    }

    private func getCurrentToken() -> String {
        stateLock.lock()
        defer { stateLock.unlock() }
        return currentToken
    }

    private func setCurrentToken(_ tok: String) {
        stateLock.lock()
        currentToken = tok
        stateLock.unlock()
    }

    private func finishGeneration(_ gen: Int, session: URLSession) {
        stateLock.lock()
        if sessionGeneration == gen {
            _isConnected = false
            streamTask = nil
            activeSession = nil
        }
        stateLock.unlock()
        session.invalidateAndCancel()
    }

    public func stop() {
        stateLock.lock()
        sessionGeneration &+= 1
        let taskToCancel = streamTask
        let sessionToClose = activeSession
        streamTask = nil
        activeSession = nil
        _isConnected = false
        stateLock.unlock()

        taskToCancel?.cancel()
        sessionToClose?.invalidateAndCancel()
    }
}
