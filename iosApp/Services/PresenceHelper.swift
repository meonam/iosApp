import Foundation
import UIKit
import CoreLocation

// MARK: - PRESENCE HELPER (ĐỒNG BỘ 1:1 THEO PRESENCEHELPER.KT CỦA ANDROID)
// Cập nhật trạng thái isOnline, lastActiveAt và tọa độ GPS cache nhẹ (lastLat/lastLng/lastLocationAt)
// Để hệ thống điều phối tự động theo Group + Ca làm việc + Online + Khoảng cách GPS
public class PresenceHelper {
    public static let shared = PresenceHelper()

    private var heartbeatTimer: Timer?
    private var currentCompanyId: String = ""
    private var currentEmail: String = ""
    private var currentIdToken: String = ""
    private var lastPresenceSentAt: Date = .distantPast
    private let workQueue = DispatchQueue(label: "com.saigoncoop.qltb.presence", qos: .utility)
    private var passiveLocationManager: CLLocationManager?

    private init() {}

    private func ensureLocationManagerOnMain() {
        if Thread.isMainThread {
            if passiveLocationManager == nil {
                passiveLocationManager = CLLocationManager()
            }
        } else {
            DispatchQueue.main.async { [weak self] in
                if self?.passiveLocationManager == nil {
                    self?.passiveLocationManager = CLLocationManager()
                }
            }
        }
    }

    // Cập nhật JWT mới khi hệ thống tự làm mới token sau 1 giờ
    public func updateToken(_ idToken: String) {
        let clean = idToken.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.isEmpty {
            self.currentIdToken = clean
        }
    }

    // Bắt đầu nhịp tim hoạt động (mỗi 45s đồng bộ Android)
    public func startHeartbeat(companyId: String, email: String, idToken: String = "") {
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanCompId = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleanEmail.isEmpty, !cleanCompId.isEmpty else { return }

        self.currentCompanyId = cleanCompId
        self.currentEmail = cleanEmail
        if !idToken.isEmpty {
            self.currentIdToken = idToken
        }

        // Báo online ngay lập tức (giãn cách tối thiểu 10s để tránh gửi dồn khi mở lại app)
        if Date().timeIntervalSince(lastPresenceSentAt) >= 10.0 {
            setPresence(companyId: cleanCompId, email: cleanEmail, isOnline: true, idToken: idToken)
        }

        // Hủy timer cũ và tạo timer mới trên Main thread (chống rò rỉ Timer khi gọi liên tiếp)
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.ensureLocationManagerOnMain()
            self.heartbeatTimer?.invalidate()
            self.heartbeatTimer = Timer.scheduledTimer(withTimeInterval: 45.0, repeats: true) { [weak self] _ in
                guard let self = self else { return }
                self.setPresence(companyId: self.currentCompanyId, email: self.currentEmail, isOnline: true, idToken: self.currentIdToken)
            }
        }
    }

    public func stopHeartbeat() {
        if Thread.isMainThread {
            heartbeatTimer?.invalidate()
            heartbeatTimer = nil
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.heartbeatTimer?.invalidate()
                self?.heartbeatTimer = nil
            }
        }
    }

    // Cập nhật Firestore document: companies/{companyId}/users/{email}
    // Ghi 2 trường chuẩn: lastActiveAt (ms timestamp) & isOnline (Bool)
    public func setPresence(companyId: String, email: String, isOnline: Bool, idToken: String = "") {
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanCompId = companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleanEmail.isEmpty, !cleanCompId.isEmpty else { return }
        if isOnline { lastPresenceSentAt = Date() }

        let fallbackToken = !idToken.isEmpty
            ? idToken
            : (!self.currentIdToken.isEmpty ? self.currentIdToken : (UserDefaults.standard.string(forKey: "saved_auth_token") ?? ""))

        // Đẩy toàn bộ đọc GPS cache + encode JSON + HTTP PATCH ra background queue (không bao giờ chặn Main Thread lúc app vừa mở lại)
        workQueue.async { [weak self] in
            guard let self = self else { return }
            let encodedEmail = cleanEmail.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? cleanEmail
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

            var fields: [String: Any] = [
                "lastActiveAt": ["integerValue": "\(nowMs)"],
                "isOnline": ["booleanValue": isOnline]
            ]
            var maskParams = "updateMask.fieldPaths=lastActiveAt&updateMask.fieldPaths=isOnline"

            if isOnline, let lm = self.passiveLocationManager {
                let authStatus = lm.authorizationStatus
                if (authStatus == .authorizedWhenInUse || authStatus == .authorizedAlways),
                   let loc = lm.location,
                   loc.coordinate.latitude != 0, loc.coordinate.longitude != 0,
                   Date().timeIntervalSince(loc.timestamp) <= 3600 {
                    let locMs = Int64(loc.timestamp.timeIntervalSince1970 * 1000)
                    fields["lastLat"] = ["doubleValue": loc.coordinate.latitude]
                    fields["lastLng"] = ["doubleValue": loc.coordinate.longitude]
                    fields["lastLocationAt"] = ["integerValue": "\(locMs)"]
                    maskParams += "&updateMask.fieldPaths=lastLat&updateMask.fieldPaths=lastLng&updateMask.fieldPaths=lastLocationAt"
                }
            }

            let urlStr = "\(ServerConfig.documentsBaseUrl)/companies/\(cleanCompId)/users/\(encodedEmail)?\(maskParams)"
            guard let url = URL(string: urlStr) else { return }

            let bodyObj: [String: Any] = ["fields": fields]
            guard let bodyData = try? JSONSerialization.data(withJSONObject: bodyObj) else { return }

            var request = URLRequest(url: url)
            request.httpMethod = "PATCH"
            request.timeoutInterval = 10.0
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = bodyData
            if !fallbackToken.isEmpty {
                request.setValue("Bearer \(fallbackToken)", forHTTPHeaderField: "Authorization")
            }

            URLSession.shared.dataTask(with: request) { _, response, error in
                if let error = error {
                    print("[PresenceHelper] Error setting presence (\(isOnline)) for \(cleanEmail): \(error.localizedDescription)")
                } else if let http = response as? HTTPURLResponse, http.statusCode >= 200 && http.statusCode < 300 {
                    print("[PresenceHelper] Successfully updated presence for \(cleanEmail) in \(cleanCompId) -> isOnline=\(isOnline)")
                }
            }.resume()
        }
    }
}
