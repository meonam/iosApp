import SwiftUI
import UIKit

public struct ChatbotDraft: Equatable {
    public var subject: String
    public var message: String
    public var category: String
    public var priority: String

    public init(subject: String = "", message: String = "", category: String = "OTHER", priority: String = "NORMAL") {
        self.subject = subject
        self.message = message
        self.category = category
        self.priority = priority
    }
}

@MainActor
public final class ChatbotPendingDraftStore: ObservableObject {
    public static let shared = ChatbotPendingDraftStore()
    @Published public var draft: ChatbotDraft? = nil
    private init() {}
}

public struct ChatbotActionPayload: Decodable {
    public var subject: String?
    public var description: String?
    public var category: String?
    public var priority: String?
    public var ticketId: String?
    public var ticketCode: String?
    public var logId: String?
}

public struct ChatbotAction: Decodable, Identifiable {
    public var id: String { "\(type)_\(label)" }
    public var type: String
    public var label: String
    public var url: String?
    public var payload: ChatbotActionPayload?
}

public struct ChatbotCard: Decodable, Identifiable {
    public var id: String { title }
    public var title: String
    public var badge: String?
    public var tone: String?
    public var steps: [String]?
    public var note: String?
}

public struct ChatbotQuickReply: Decodable, Identifiable {
    public var id: String
    public var label: String
    public var message: String
}

public struct ChatbotWelcomeResponse: Decodable {
    public var enabled: Bool?
    public var guestEnabled: Bool?
    public var userDisplayName: String?
    public var welcomeMessage: String?
    public var quickReplies: [ChatbotQuickReply]?
}

public struct ChatbotApiResponse: Decodable {
    public var reply: String?
    public var intent: String?
    public var logId: String?
    public var cards: [ChatbotCard]?
    public var quickReplies: [ChatbotQuickReply]?
    public var actions: [ChatbotAction]?
}

struct ChatbotMessageItem: Identifiable {
    let id: String
    let isUser: Bool
    let text: String
    let cards: [ChatbotCard]
    let actions: [ChatbotAction]
    let quickReplies: [ChatbotQuickReply]
    let logId: String?
}

public enum ChatbotApiService {
    private static var baseUrl: String {
        ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    public static func fetchWelcome(isGuest: Bool) async throws -> ChatbotWelcomeResponse {
        let path = isGuest ? "/api/chatbot/public/welcome" : "/api/chatbot/welcome"
        guard let url = URL(string: "\(baseUrl)\(path)") else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 20.0
        if isGuest {
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw URLError(.badServerResponse)
            }
            return try JSONDecoder().decode(ChatbotWelcomeResponse.self, from: data)
        } else {
            let token = UserDefaults.standard.string(forKey: "saved_auth_token") ?? ""
            if !token.isEmpty { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
            guard let (data, http) = await DatabaseHelper.executeSafeRequest(req, timeoutInterval: 20.0) else {
                throw URLError(.cannotConnectToHost)
            }
            if !(200...299).contains(http.statusCode) {
                throw URLError(.badServerResponse)
            }
            return try JSONDecoder().decode(ChatbotWelcomeResponse.self, from: data)
        }
    }

    public static func ask(isGuest: Bool, message: String, actionId: String? = nil, mode: String = "chat") async throws -> ChatbotApiResponse {
        let path = isGuest ? "/api/chatbot/public/ask" : "/api/chatbot/ask"
        guard let url = URL(string: "\(baseUrl)\(path)") else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 20.0
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = ["message": message]
        if let aid = actionId, !aid.isEmpty { body["actionId"] = aid }
        if !isGuest { body["mode"] = mode }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        if isGuest {
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw URLError(.badServerResponse)
            }
            return try JSONDecoder().decode(ChatbotApiResponse.self, from: data)
        } else {
            let token = UserDefaults.standard.string(forKey: "saved_auth_token") ?? ""
            if !token.isEmpty { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
            guard let (data, http) = await DatabaseHelper.executeSafeRequest(req, timeoutInterval: 20.0) else {
                throw URLError(.cannotConnectToHost)
            }
            if !(200...299).contains(http.statusCode) {
                throw URLError(.badServerResponse)
            }
            return try JSONDecoder().decode(ChatbotApiResponse.self, from: data)
        }
    }

    public static func sendFeedback(logId: String, resolved: Bool, createdTicket: Bool) async {
        guard !logId.isEmpty, let url = URL(string: "\(baseUrl)/api/chatbot/feedback") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 15.0
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let token = UserDefaults.standard.string(forKey: "saved_auth_token") ?? ""
        if !token.isEmpty { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "logId": logId,
            "resolved": resolved,
            "createdTicket": createdTicket
        ])
        _ = await DatabaseHelper.executeSafeRequest(req, timeoutInterval: 15.0)
    }
}

public struct ChatbotSheetView: View {
    public let isGuest: Bool
    public var onDismiss: () -> Void
    public var onCreateTicket: ((ChatbotDraft) -> Void)? = nil
    public var onOpenTicket: ((String) -> Void)? = nil
    public var onOpenDevices: (() -> Void)? = nil
    public var onOpenForgotPassword: (() -> Void)? = nil
    public var onOpenHelp: (() -> Void)? = nil

    @State private var messages: [ChatbotMessageItem] = []
    @State private var inputText: String = ""
    @State private var isLoading: Bool = false
    @State private var resolvedLogIds: Set<String> = []

    public init(
        isGuest: Bool,
        onDismiss: @escaping () -> Void,
        onCreateTicket: ((ChatbotDraft) -> Void)? = nil,
        onOpenTicket: ((String) -> Void)? = nil,
        onOpenDevices: (() -> Void)? = nil,
        onOpenForgotPassword: (() -> Void)? = nil,
        onOpenHelp: (() -> Void)? = nil
    ) {
        self.isGuest = isGuest
        self.onDismiss = onDismiss
        self.onCreateTicket = onCreateTicket
        self.onOpenTicket = onOpenTicket
        self.onOpenDevices = onOpenDevices
        self.onOpenForgotPassword = onOpenForgotPassword
        self.onOpenHelp = onOpenHelp
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(Color(hex: "#FDE047"))
                VStack(alignment: .leading, spacing: 2) {
                    Text(isGuest ? "Trợ lý IT (Chế độ Khách)" : "Trợ lý IT Saigon Co.op")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.white)
                    Text("Phản hồi tức thì • 100% nội bộ")
                        .font(.system(size: 11))
                        .foregroundColor(Color.white.opacity(0.85))
                }
                Spacer()
                Button(action: { Task { await loadWelcome() } }) {
                    Image(systemName: "arrow.clockwise")
                        .foregroundColor(.white)
                        .frame(width: 34, height: 34)
                }
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .foregroundColor(.white)
                        .frame(width: 34, height: 34)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Color(hex: "#002A8F"))

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(messages) { m in
                            VStack(alignment: m.isUser ? .trailing : .leading, spacing: 6) {
                                HStack {
                                    if m.isUser { Spacer(minLength: 40) }
                                    Text(m.text)
                                        .font(.system(size: 13.5))
                                        .foregroundColor(m.isUser ? .white : Color(hex: "#1E293B"))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 9)
                                        .background(m.isUser ? Color(hex: "#002A8F") : Color.white)
                                        .cornerRadius(14)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 14)
                                                .stroke(m.isUser ? Color.clear : Color(hex: "#E2E8F0"), lineWidth: 1)
                                        )
                                    if !m.isUser { Spacer(minLength: 40) }
                                }

                                ForEach(Array(m.cards.enumerated()), id: \.offset) { _, card in
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(card.title)
                                            .font(.system(size: 13, weight: .bold))
                                            .foregroundColor(Color(hex: "#0F172A"))
                                        if let steps = card.steps {
                                            ForEach(Array(steps.enumerated()), id: \.offset) { idx, st in
                                                Text("\(idx + 1). \(st)")
                                                    .font(.system(size: 12.5))
                                                    .foregroundColor(Color(hex: "#334155"))
                                            }
                                        }
                                        if let note = card.note, !note.isEmpty {
                                            Text(note)
                                                .font(.system(size: 11.5))
                                                .foregroundColor(Color(hex: "#475569"))
                                        }
                                    }
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(cardBg(card.tone))
                                    .cornerRadius(12)
                                }

                                if !m.actions.isEmpty {
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 6) {
                                            ForEach(Array(m.actions.enumerated()), id: \.offset) { _, act in
                                                let done = act.type == "MARK_RESOLVED" && m.logId != nil && resolvedLogIds.contains(m.logId!)
                                                Button(action: { handleAction(act, logId: m.logId) }) {
                                                    Text(done ? "Đã ghi nhận ✓" : act.label)
                                                        .font(.system(size: 12, weight: .semibold))
                                                        .padding(.horizontal, 10)
                                                        .padding(.vertical, 6)
                                                        .background(act.type == "CREATE_TICKET" ? Color(hex: "#002A8F") : Color.white)
                                                        .foregroundColor(act.type == "CREATE_TICKET" ? .white : Color(hex: "#002A8F"))
                                                        .cornerRadius(8)
                                                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#BFDBFE"), lineWidth: 1))
                                                }
                                                .disabled(done)
                                            }
                                        }
                                    }
                                }

                                if !m.quickReplies.isEmpty {
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 6) {
                                            ForEach(m.quickReplies) { qr in
                                                Button(action: { send(qr.label, actionId: qr.id) }) {
                                                    Text(qr.label)
                                                        .font(.system(size: 11.5, weight: .medium))
                                                        .padding(.horizontal, 10)
                                                        .padding(.vertical, 5)
                                                        .background(Color.white)
                                                        .foregroundColor(Color(hex: "#002A8F"))
                                                        .cornerRadius(16)
                                                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(hex: "#BFDBFE"), lineWidth: 1))
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            .id(m.id)
                        }
                        if isLoading {
                            Text("Trợ lý IT đang kiểm tra...")
                                .font(.system(size: 12))
                                .foregroundColor(.gray)
                        }
                    }
                    .padding(12)
                }
                .background(Color(hex: "#F8FAFC"))
                .onChange(of: messages.count) { _ in
                    if let lastId = messages.last?.id {
                        withAnimation { proxy.scrollTo(lastId, anchor: .bottom) }
                    }
                }
            }

            // Input
            HStack(spacing: 8) {
                TextField(
                    isGuest ? "Hỏi về đăng nhập, mật khẩu..." : "Mô tả sự cố (máy in, zalo, VPN)...",
                    text: $inputText
                )
                .textFieldStyle(RoundedBorderTextFieldStyle())
                .font(.system(size: 13))
                Button(action: { send(inputText) }) {
                    Image(systemName: "paperplane.fill")
                        .foregroundColor(.white)
                        .frame(width: 38, height: 38)
                        .background(Color(hex: "#002A8F"))
                        .clipShape(Circle())
                }
                .disabled(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isLoading)
            }
            .padding(10)
            .background(Color.white)
        }
        .task { await loadWelcome() }
    }

    private func cardBg(_ tone: String?) -> Color {
        switch tone {
        case "danger": return Color(hex: "#FEF2F2")
        case "warning": return Color(hex: "#FFFBEB")
        case "success": return Color(hex: "#ECFDF5")
        default: return Color(hex: "#EFF6FF")
        }
    }

    @MainActor
    private func loadWelcome() async {
        do {
            let w = try await ChatbotApiService.fetchWelcome(isGuest: isGuest)
            let greet: String
            if !isGuest, let name = w.userDisplayName, !name.isEmpty {
                greet = "Chào \(name)! \(w.welcomeMessage ?? "")"
            } else {
                greet = w.welcomeMessage ?? "Xin chào! Tôi là Trợ lý IT Saigon Co.op."
            }
            messages = [
                ChatbotMessageItem(
                    id: "welcome_\(Date().timeIntervalSince1970)",
                    isUser: false,
                    text: greet,
                    cards: [],
                    actions: [],
                    quickReplies: w.quickReplies ?? [],
                    logId: nil
                )
            ]
        } catch {
            messages = [
                ChatbotMessageItem(
                    id: "welcome_fb",
                    isUser: false,
                    text: isGuest ? "Xin chào! Tôi là Trợ lý IT Saigon Co.op (Chế độ Khách)." : "Xin chào! Tôi là Trợ lý IT Saigon Co.op.",
                    cards: [],
                    actions: [],
                    quickReplies: [],
                    logId: nil
                )
            ]
        }
    }

    @MainActor
    private func send(_ raw: String, actionId: String? = nil) {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if (clean.isEmpty && (actionId ?? "").isEmpty) || isLoading { return }
        messages.append(
            ChatbotMessageItem(
                id: "u_\(Date().timeIntervalSince1970)",
                isUser: true,
                text: clean.isEmpty ? (actionId ?? "") : clean,
                cards: [],
                actions: [],
                quickReplies: [],
                logId: nil
            )
        )
        inputText = ""
        isLoading = true
        Task {
            do {
                let res = try await ChatbotApiService.ask(isGuest: isGuest, message: clean, actionId: actionId)
                messages.append(
                    ChatbotMessageItem(
                        id: "b_\(Date().timeIntervalSince1970)",
                        isUser: false,
                        text: res.reply ?? "",
                        cards: res.cards ?? [],
                        actions: res.actions ?? [],
                        quickReplies: res.quickReplies ?? [],
                        logId: res.logId
                    )
                )
            } catch {
                messages.append(
                    ChatbotMessageItem(
                        id: "err_\(Date().timeIntervalSince1970)",
                        isUser: false,
                        text: "Không kết nối được Trợ lý IT (\(error.localizedDescription)).",
                        cards: [],
                        actions: [],
                        quickReplies: [],
                        logId: nil
                    )
                )
            }
            isLoading = false
        }
    }

    private func handleAction(_ act: ChatbotAction, logId: String?) {
        switch act.type {
        case "OPEN_FORGOT_PASSWORD":
            onDismiss()
            onOpenForgotPassword?()
        case "OPEN_HELP":
            onDismiss()
            onOpenHelp?()
        case "DOWNLOAD_TEMPLATE":
            if let u = act.url, !u.isEmpty {
                let base = ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                let full = u.hasPrefix("http") ? u : "\(base)\(u)"
                if let url = URL(string: full) {
                    UIApplication.shared.open(url)
                }
            }
        case "CREATE_TICKET", "CALL_HELPDESK":
            if let lid = logId {
                Task { await ChatbotApiService.sendFeedback(logId: lid, resolved: false, createdTicket: true) }
            }
            onDismiss()
            onCreateTicket?(
                ChatbotDraft(
                    subject: act.payload?.subject ?? "",
                    message: act.payload?.description ?? "",
                    category: act.payload?.category ?? "OTHER",
                    priority: act.payload?.priority ?? "NORMAL"
                )
            )
        case "OPEN_TICKET":
            onDismiss()
            onOpenTicket?(act.payload?.ticketId ?? "")
        case "OPEN_DEVICES":
            onDismiss()
            onOpenDevices?()
        case "MARK_RESOLVED":
            let lid = (act.payload?.logId ?? "").isEmpty ? (logId ?? "") : (act.payload?.logId ?? "")
            if !lid.isEmpty {
                resolvedLogIds.insert(lid)
                Task { await ChatbotApiService.sendFeedback(logId: lid, resolved: true, createdTicket: false) }
            }
            messages.append(
                ChatbotMessageItem(
                    id: "thanks_\(Date().timeIntervalSince1970)",
                    isUser: false,
                    text: "Tuyệt vời! Rất vui vì anh/chị đã tự khắc phục được sự cố.",
                    cards: [],
                    actions: [],
                    quickReplies: [],
                    logId: nil
                )
            )
        default:
            break
        }
    }
}
