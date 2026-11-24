import Foundation

// MARK: - TRUNG TÂM CẤU HÌNH MÁY CHỦ QLTB (POSTGRESQL + NODE.JS + WEBRTC)
// QUY TẮC BẮT BUỘC: 100% kết nối qua URLSession REST API của máy chủ Backend PostgreSQL.
// TUYỆT ĐỐI KHÔNG dùng Firebase SDK hay Google Cloud Firestore SDK.
// Khi chuyển sang máy chủ mới, chỉ cần đổi duy nhất hằng số `serverHost` bên dưới (hoặc chạy switch_server.bat).
public struct ServerConfig {
    public static let serverHost = "103.179.172.229"
    public static let projectId = "qltb-81f4c"
    public static let apiKey = "AIzaSyAehFfYkaZZnaOw3zXQNxokB21D2XcUG6A"

    // BẢN ENTERPRISE STANDALONE (SAIGON CO.OP): Toàn bộ định tuyến trỏ về chính `serverHost` của doanh nghiệp
    public static let masterLicenseHost = serverHost
    public static let masterLicenseBaseUrl = documentsBaseUrl

    // ĐÃ CHUYỂN HOÀN TOÀN SANG MÁY CHỦ QLTB ENTERPRISE (POSTGRESQL + EXPRESS)
    public static let serverBaseUrl = "https://\(serverHost).sslip.io"
    public static let documentsBaseUrl = "\(serverBaseUrl)/v1/projects/\(projectId)/databases/(default)/documents"
    public static let authSignInUrl = "\(serverBaseUrl)/v1/accounts:signInWithPassword?key=\(apiKey)"
    public static let authSignUpUrl = "\(serverBaseUrl)/v1/accounts:signUp?key=\(apiKey)"
    public static let authSendOobUrl = "\(serverBaseUrl)/v1/accounts:sendOobCode?key=\(apiKey)"
    public static let authUpdateUrl = "\(serverBaseUrl)/v1/accounts:update?key=\(apiKey)"
    public static let storageBucket = "\(projectId).firebasestorage.app"
    
    // WebRTC Signaling & CoTurn STUN/TURN
    public static let stunServer = "stun:\(serverHost):3478"
    public static let turnServer = "turn:\(serverHost):3478"
    public static let turnUsername = "qltbuser"
    public static let turnPassword = "QltbTurn2026!"
    public static let wsSignalingUrl = "wss://\(serverHost).sslip.io/ws"

    // Định tuyến toàn bộ về máy chủ Backend nội bộ của doanh nghiệp
    public static func resolveFirestoreUrl(for path: String) -> String {
        let clean = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return "\(documentsBaseUrl)/\(clean)"
    }
}
