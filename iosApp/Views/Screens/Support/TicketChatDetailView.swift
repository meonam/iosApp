import Foundation
import SwiftUI
import CoreLocation
import PhotosUI
import UniformTypeIdentifiers
import WebKit

// MARK: - ENUM ĐIỀU PHỐI SHEET ĐƠN LẺ TRÁNH XUNG ĐỘT TRÊN SWIFTUI
public enum ActiveChatSheet: Identifiable {
    case techResolve
    case rating
    case reopen
    case assignKtv
    case handover
    case liveTracking
    case rejectReason
    case selfResolved
    case imagePicker
    case documentPicker
    case objectiveExclusion
    case emailHtml

    public var id: String {
        switch self {
        case .techResolve: return "techResolve"
        case .rating: return "rating"
        case .reopen: return "reopen"
        case .assignKtv: return "assignKtv"
        case .handover: return "handover"
        case .liveTracking: return "liveTracking"
        case .rejectReason: return "rejectReason"
        case .selfResolved: return "selfResolved"
        case .imagePicker: return "imagePicker"
        case .documentPicker: return "documentPicker"
        case .objectiveExclusion: return "objectiveExclusion"
        case .emailHtml: return "emailHtml"
        }
    }
}

enum ActiveChatFullScreen: Identifiable {
    case dispatch
    case previewDoc(PreviewDocTarget)
    case callView

    var id: String {
        switch self {
        case .dispatch: return "dispatch"
        case .previewDoc(let doc): return "doc_\(doc.id)"
        case .callView: return "callView"
        }
    }
}

// MARK: - MÀN HÌNH CHI TIẾT TICKET & CHAT TRỰC TIẾP (ĐỒNG BỘ 1:1 VỚI ADMINSUPPORTCHATSCREEN.KT)
public struct TicketChatDetailView: View {
    @ObservedObject var viewModel: SupportViewModel
    var ticket: SupportTicket
    var onBack: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    @State private var showCloseTicketAlert: Bool = false
    @State private var showSelfResolvedAlert: Bool = false
    @State private var activeSheet: ActiveChatSheet? = nil
    @State private var activeFullScreen: ActiveChatFullScreen? = nil
    @State private var selfResolvedReason: String = ""
    @State private var selectedPreviewImageUrl: String? = nil
    @State private var techResolutionNote: String = ""
    @State private var techResolutionPhotos: [ChatPendingAttachment] = []
    @State private var isUploadingResolvePhotos: Bool = false
    @State private var showResolvePhotoPicker: Bool = false
    @State private var showResolveCameraPicker: Bool = false
    @State private var reopenReason: String = ""
    @State private var selectedRating: Int = 0
    @State private var ratingComment: String = ""
    @State private var isSubmittingRating: Bool = false
    @State private var rejectReasonText: String = ""
    @State private var isInternalNote: Bool = false
    @State private var showChangePriorityDialog: Bool = false
    @State private var showPauseSlaDialog: Bool = false
    @State private var showBossOverridePauseAlert: Bool = false
    @State private var showRequestPauseSlaAlert: Bool = false
    @State private var requestPauseSlaText: String = ""
    @State private var isHeaderExpanded: Bool = false
    @State private var showNotifLogPanel: Bool = false
    @State private var overviewCollapsed: Bool = false
    @State private var ticketReturnStatus: String = "READY" // READY | RETURNING | ARRIVED_HUB | HANDOFF_TO_TICKET | CANCELLED_CHECKOUT
    @State private var ticketReturnRawKm: Double = 0
    @State private var ticketReturnRoadKm: Double = 0
    @State private var ticketReturnLockedKm: Double = 0
    @State private var ticketReturnHandoffCode: String = ""
    @State private var ticketReturnNote: String = ""
    @State private var isTicketReturnBusy: Bool = false
    @State private var ticketReturnFeedback: String? = nil
    @State private var ticketReturnPingTask: Task<Void, Never>? = nil
    @StateObject private var returnGpsProvider = DeviceLocationProvider()
    @State private var overviewManualToggled: Bool = false
    @State private var chatFilterOnlySystem: Bool = false
    @State private var objExclEnabled: Bool = false
    @State private var objExclReason: String = ""
    @State private var isSavingObjExcl: Bool = false

    // Chat fallback polling timer (SLA countdown tách riêng sang LiveSlaCountdownBarView để không re-render toàn View mỗi 1s)
    @State private var chatPollTimer: Timer? = nil
    @State private var chatPollTickCount: Int = 0
    @State private var prevMessageCount: Int = 0
    @State private var hasInitialScrolled: Bool = false

    // MARK: - File Attachment State (đồng bộ Android AndroidPendingAttachment)
    /// Tối đa 5 tệp, mỗi tệp tối đa 10MB
    @State private var pendingAttachments: [ChatPendingAttachment] = []
    @State private var isUploadingAttachments: Bool = false
    @State private var attachmentAlertMessage: String? = nil

    public init(viewModel: SupportViewModel, ticket: SupportTicket, onBack: @escaping () -> Void) {
        self.viewModel = viewModel
        self.ticket = ticket
        self.onBack = onBack
    }

    private var currentTicket: SupportTicket {
        viewModel.tickets.first(where: { $0.id == ticket.id }) ?? ticket
    }

    private var canViewInternalMessages: Bool {
        if isCreator && !isAdminOrHelpDesk { return false }
        let viewerRoleUp = viewModel.user.role.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return viewModel.user.isAdmin || isAdminOrHelpDesk || isAssignedOrAckTech ||
            viewerRoleUp.contains("ADMIN") || viewerRoleUp.contains("HELPDESK") ||
            viewerRoleUp.contains("KYTHUAT") || viewerRoleUp.contains("KTV") ||
            viewerRoleUp.contains("TECHNICIAN") || viewerRoleUp.contains("TECH") ||
            viewerRoleUp.contains("SPECIALIST") || viewerRoleUp.contains("CHUYENVIEN") ||
            viewerRoleUp.contains("MANAGER")
    }

    // Thẻ đính kèm đầu phiếu chỉ giữ tệp & ảnh của yêu cầu / Email gốc; ảnh hiện trường & tệp trao đổi hiển thị trực tiếp ngay dưới từng tin nhắn trong khung chat.
    private var allUnifiedAttachments: [AttachmentItem] {
        var list: [AttachmentItem] = []
        var seenUrls = Set<String>()

        for att in currentTicket.attachments {
            if !att.url.isEmpty && !currentTicket.isSignatureUrl(att.url, fileName: att.name) && seenUrls.insert(att.url).inserted {
                list.append(att)
            }
        }

        for imgUrl in currentTicket.getLegitimateImages() {
            if !imgUrl.isEmpty && seenUrls.insert(imgUrl).inserted {
                list.append(AttachmentItem(id: imgUrl, name: "Ảnh sự cố ban đầu", url: imgUrl, type: "image"))
            }
        }

        return list
    }

    private var myEmail: String {
        viewModel.user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var isCreator: Bool {
        let cEmail = currentTicket.creatorEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cUser = currentTicket.creatorUserId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let myId = viewModel.user.id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return (!myEmail.isEmpty && cEmail == myEmail) || (!myId.isEmpty && cUser == myId)
    }

    private var isEndUserOrStaffRole: Bool {
        !viewModel.user.isAdmin && !viewModel.user.isSuperAdmin && !viewModel.user.isHelpDesk &&
        !viewModel.user.isTechnician && !viewModel.user.isSpecialist
    }

    private var isAssignedTech: Bool {
        if isCreator || isEndUserOrStaffRole { return false }
        return currentTicket.isUserAssigned(email: myEmail)
    }

    private var isAssignedCluster: Bool {
        if isCreator || isEndUserOrStaffRole { return false }
        guard viewModel.user.isTechnician || viewModel.user.isClusterLeader else { return false }
        func normCl(_ raw: String) -> String {
            raw.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "^(cụm|cum|khu vực|khu vuc|kv|cluster|vùng|vung)\\s*[:\\-_]?\\s*", with: "", options: [.regularExpression, .caseInsensitive])
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .uppercased()
        }
        let tokens = currentTicket.assignedCluster.components(separatedBy: ",").map { normCl($0) }.filter { !$0.isEmpty }
        let myCl = normCl(viewModel.user.maKhuVuc)
        guard !tokens.isEmpty && !myCl.isEmpty else { return false }
        if tokens.contains(myCl) { return true }
        if viewModel.user.isClusterLeader {
            let myParent = myCl.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? myCl
            if !myParent.isEmpty && tokens.contains(where: { ($0.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? $0) == myParent }) {
                return true
            }
        }
        return false
    }

    private var isAssignedDept: Bool {
        if isCreator || isEndUserOrStaffRole { return false }
        // Nếu phiếu đã khóa Cụm hoặc Nhóm riêng -> tuyệt đối không rơi sang nhánh Phòng ban chung (VD: PCNTT)
        let hasScopedClusterOrGroup = !currentTicket.assignedCluster.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            currentTicket.assignedGroupEmails.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) ||
            !currentTicket.assignedGroupLeaderEmail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if hasScopedClusterOrGroup { return false }
        let deptId = currentTicket.assignedDepartmentId.trimmingCharacters(in: .whitespacesAndNewlines)
        let deptName = currentTicket.assignedDepartmentName.trimmingCharacters(in: .whitespacesAndNewlines)
        if deptId.isEmpty && deptName.isEmpty { return false }

        let uDeptId = viewModel.user.departmentId.trimmingCharacters(in: .whitespacesAndNewlines)
        let uDonVi = viewModel.user.donVi.trimmingCharacters(in: .whitespacesAndNewlines)
        let uTeam = viewModel.user.toNghiepVu.trimmingCharacters(in: .whitespacesAndNewlines)
        let uKv = viewModel.user.maKhuVuc.trimmingCharacters(in: .whitespacesAndNewlines)

        if !deptId.isEmpty {
            if deptId.caseInsensitiveCompare(uDeptId) == .orderedSame ||
               deptId.caseInsensitiveCompare(uTeam) == .orderedSame ||
               deptId.caseInsensitiveCompare(uKv) == .orderedSame {
                return true
            }
        }
        if !deptName.isEmpty {
            if deptName.caseInsensitiveCompare(uDeptId) == .orderedSame ||
               deptName.caseInsensitiveCompare(uDonVi) == .orderedSame ||
               (!uTeam.isEmpty && deptName.caseInsensitiveCompare(uTeam) == .orderedSame) {
                return true
            }
        }
        if (viewModel.user.isSpecialist || viewModel.user.role.localizedCaseInsensitiveContains("specialist") || viewModel.user.role.localizedCaseInsensitiveContains("chuyenvien")) && currentTicket.isSpecialistAssigned {
            if uTeam.isEmpty || deptId.isEmpty || uTeam.caseInsensitiveCompare(deptId) == .orderedSame {
                return true
            }
        }
        return false
    }

    private var isAssignedOrAckTech: Bool {
        if isCreator || isEndUserOrStaffRole || isAdminOrHelpDesk { return false }
        if isAssignedTech { return true }
        let hasExplicitAssignedTech = !currentTicket.assignedToEmail.isEmpty || !currentTicket.assignedTo.isEmpty
        if !hasExplicitAssignedTech {
            if isAssignedCluster { return true }
            if isAssignedDept { return true }
            if !currentTicket.acknowledgedBy.isEmpty {
                let ack = currentTicket.acknowledgedBy.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let ackUser = ack.components(separatedBy: "@").first ?? ack
                let myUser = myEmail.components(separatedBy: "@").first ?? myEmail
                if ack == myEmail || (!ackUser.isEmpty && ackUser == myUser) {
                    return true
                }
            }
        }
        return false
    }

    private var isAdminOrHelpDesk: Bool {
        viewModel.user.isAdmin || viewModel.user.isHelpDesk
    }

    private var canDispatch: Bool {
        if isCreator || isEndUserOrStaffRole { return false }
        return isAdminOrHelpDesk
    }

    private var isClosed: Bool {
        currentTicket.status.uppercased() == "CLOSED" || currentTicket.closedAt > 0
    }

    private var isReopenedActive: Bool {
        !isClosed && (currentTicket.reopenCount > 0 || currentTicket.reopenedAt > 0) &&
        currentTicket.status.uppercased() != "RESOLVED" &&
        !(currentTicket.reopenedAt > 0 && currentTicket.resolvedAt > currentTicket.reopenedAt)
    }

    private var isResolved: Bool {
        !isClosed && !isReopenedActive && (
            currentTicket.status.uppercased() == "RESOLVED" ||
            (currentTicket.reopenCount == 0 && currentTicket.reopenedAt <= 0 && currentTicket.resolvedAt > 0) ||
            (currentTicket.reopenedAt > 0 && currentTicket.resolvedAt > currentTicket.reopenedAt)
        )
    }

    private var isOpen: Bool {
        !isClosed
    }

    private var isTicketDone: Bool {
        isClosed || isResolved || currentTicket.resolvedAt > 0
    }

    private var canReopen: Bool {
        viewModel.isTicketReopenEnabled && isClosed && !currentTicket.isInvalid && currentTicket.reopenCount < 2 && (currentTicket.isWithinQualityTrackingWindow || isAdminOrHelpDesk) && (isCreator || isAdminOrHelpDesk)
    }

    private var effectiveInitialMsg: String {
        let isDispatchOrSystemText: (String) -> Bool = { str in
            let t = str.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.hasPrefix("🔄") || t.hasPrefix("📢") || t.hasPrefix("💡") || t.hasPrefix("✅") ||
                   t.contains("[Điều phối") || t.contains("Điều phối") ||
                   t.contains("chuyển giao yêu cầu") || t.contains("Chuyển giao tới") || t.contains("[Hệ thống") ||
                   t.contains("tự động điều phối") || t.contains("điều phối ngoài giờ") ||
                   t.contains("đã tự xử lý xong sự cố") || t.contains("Dừng KTV")
        }
        // 1. Ưu tiên initialMessage nếu có và không phải tin điều phối
        let initMsg = currentTicket.initialMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        if !initMsg.isEmpty && !isDispatchOrSystemText(initMsg) {
            return initMsg
        }
        // 2. Tiêu đề yêu cầu (subject) nếu không phải tin điều phối
        let subj = currentTicket.subject.trimmingCharacters(in: .whitespacesAndNewlines)
        if !subj.isEmpty && !isDispatchOrSystemText(subj) {
            return subj
        }
        return ""
    }

    public var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.appBackground.ignoresSafeArea()

                VStack(spacing: 0) {
                    // ── 1. TOP BAR ──────────────────────────────────────
                    topBar(safeAreaTop: max(0, geometry.safeAreaInsets.top))

                    // ── 2. TICKET SUMMARY CARD (ĐỒNG BỘ 1:1 VỚI ANDROID) ─
                    ticketSummaryCard

                    // ── 3. SLA COUNTDOWN BAR (Đồng bộ 1:1 với Android: Chỉ đếm ngược khi ticket CHƯA giải quyết và có áp dụng SLA) ───
                    if !isTicketDone && currentTicket.slaTargetMinutes > 0 {
                        slaCountdownBar
                    }

                    // ── 3B. BANNER NỔI BẬT KHI PHIẾU BỊ L2 / TRƯỞNG CỤM TRẢ VỀ HELPDESK ───
                    if currentTicket.isReturnedToHelpdesk {
                        let retRole: String = {
                            if currentTicket.isReturnedFromL2 { return "Chuyên viên L2" }
                            if currentTicket.lastHandoverFromIsLeader { return "Trưởng cụm" }
                            let tidUp = currentTicket.lastHandoverFromTeamId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                            if tidUp == "CLUSTER_QUEUE_HO" { return "Cụm HO" }
                            if tidUp == "CLUSTER_LEADERS_NETCAM" { return "3 Trưởng cụm" }
                            return "KTV"
                        }()
                        let retTeam = currentTicket.lastHandoverFromTeamName.isEmpty ? "" : " (\(currentTicket.lastHandoverFromTeamName))"
                        let retTimeStr: String = {
                            guard currentTicket.lastHandoverAt > 0 else { return "" }
                            return " lúc \(Self.hhMmFormatter.string(from: Date(timeIntervalSince1970: Double(currentTicket.lastHandoverAt) / 1000.0)))"
                        }()
                        let retReasonRaw = currentTicket.lastHandoverReason.isEmpty ? currentTicket.dispatchNote : currentTicket.lastHandoverReason
                        let retReason = retReasonRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? "Không đúng nghiệp vụ / Cần HelpDesk điều phối lại"
                            : retReasonRaw.trimmingCharacters(in: .whitespacesAndNewlines)

                        HStack(alignment: .center, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("↩️ \(retRole) \(currentTicket.lastHandoverFromName)\(retTeam) trả về\(retTimeStr)")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(colorScheme == .dark ? Color(hex: "#EDE9FE") : Color(hex: "#5B21B6"))
                                Text("Lý do: \(retReason)")
                                    .font(.system(size: 11))
                                    .foregroundColor(colorScheme == .dark ? Color(hex: "#DDD6FE") : Color(hex: "#6D28D9"))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 4)
                            if canDispatch {
                                Button(action: { activeFullScreen = .dispatch }) {
                                    Text("⚡ Điều phối lại")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 6)
                                        .background(Color(hex: "#6D28D9"))
                                        .cornerRadius(8)
                                }
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(colorScheme == .dark ? Color(hex: "#2E1065") : Color(hex: "#F5F3FF"))
                        .cornerRadius(10)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(colorScheme == .dark ? Color(hex: "#7C3AED") : Color(hex: "#C4B5FD"), lineWidth: 1)
                        )
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                    }

                    // ── 4. CHAT MESSAGES LIST (CHIẾM TỐI ĐA KHÔNG GIAN MÀN HÌNH) ──
                    messagesListView

                    // ── 5. COMPACT 1-ROW CONTEXTUAL ACTION BAR (NGAY TRÊN Ô NHẬP CHAT) ──
                    contextualActionBanners

                    // ── 6. INPUT BAR (hoặc banner Đã đóng / Đã từ chối) ──────────────
                    if currentTicket.isRejected {
                        ticketRejectedBar
                    } else if isOpen {
                        chatInputBar
                    } else {
                        closedTicketFooter
                    }
                }

                // Full-screen Image Preview Overlay (nếu đang bấm xem ảnh)
                if let previewUrl = selectedPreviewImageUrl {
                    fullscreenImageOverlay(previewUrl)
                }
            }
            .ignoresSafeArea(edges: .top)
        }
        .onAppear {
            VoiceNotificationHelper.shared.stopAlert(ticketId: ticket.id)
            viewModel.fetchMessages(for: ticket.id)
            viewModel.fetchTicketsSilent()
            if viewModel.allStaffList.isEmpty || viewModel.ktvTechnicians.isEmpty {
                viewModel.fetchStaffAndSpecialistTeams()
            }
            chatPollTimer?.invalidate()
            chatPollTickCount = 0
            // SSE đẩy tin nhắn mới < 0.5s; poll dự phòng 24s khi SSE ổn định (8s nếu SSE tạm rớt) giúp tiết kiệm pin tối đa
            chatPollTimer = Timer.scheduledTimer(withTimeInterval: 8.0, repeats: true) { _ in
                chatPollTickCount += 1
                if SseRealtimeClient.shared.isConnected && (chatPollTickCount % 3 != 0) {
                    return
                }
                viewModel.fetchMessages(for: ticket.id)
                viewModel.fetchTicketsSilent()
            }
        }
        .onDisappear {
            chatPollTimer?.invalidate()
            chatPollTimer = nil
        }
        // ĐIỀU PHỐI FULLSCREEN COVER ĐƠN LẺ (KHÔNG CHỒNG NHIỀU .fullScreenCover TRÊN CÙNG 1 VIEW TRÁNH TREO iOS 18/26)
        .fullScreenCover(item: $activeFullScreen) { cover in
            switch cover {
            case .dispatch:
                DispatchTicketSheet(ticket: currentTicket, viewModel: viewModel, onDismiss: {
                    activeFullScreen = nil
                })
            case .previewDoc(let doc):
                IosDocumentPreviewSheet(url: doc.url, fileName: doc.name, onDismiss: {
                    activeFullScreen = nil
                })
            case .callView:
                CallView()
            }
        }
        // ĐIỀU PHỐI SHEET ĐƠN LẺ CHÍNH THỨC TRÊN SWIFTUI (TRÁNH XUNG ĐỘT)
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .techResolve:
                techResolveSheetView
            case .rating:
                ratingSheetView
            case .reopen:
                reopenSheetView
            case .assignKtv:
                EmptyView()
            case .handover:
                HandoverTicketSheetView(ticket: currentTicket, viewModel: viewModel)
            case .objectiveExclusion:
                NavigationView {
                    Form {
                        Section(header: Text("Miễn trừ SLA / KPI nguyên nhân khách quan")) {
                            Toggle("Bật miễn trừ KPI cho phiếu này", isOn: $objExclEnabled)
                            if objExclEnabled {
                                TextField("Lý do khách quan (nhà mạng, đối tác thứ 3...)", text: $objExclReason)
                            }
                        }
                    }
                    .navigationTitle("Miễn trừ KPI")
                    .navigationBarTitleDisplayMode(.inline)
                    .navigationBarItems(
                        leading: Button("Hủy") { activeSheet = nil },
                        trailing: Button(isSavingObjExcl ? "Đang lưu..." : "Lưu") {
                            isSavingObjExcl = true
                            viewModel.updateObjectiveExclusion(
                                ticketId: currentTicket.id,
                                isExcluded: objExclEnabled,
                                reason: objExclReason
                            ) { _ in
                                isSavingObjExcl = false
                                activeSheet = nil
                            }
                        }
                        .disabled(isSavingObjExcl || (objExclEnabled && objExclReason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                    )
                }
            case .liveTracking:
                LiveTrackingMapView(
                    ticket: currentTicket,
                    viewModel: viewModel,
                    onDismiss: { activeSheet = nil },
                    onSelfResolved: (!currentTicket.isAcceptedByHandler) ? {
                        activeSheet = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            activeSheet = .selfResolved
                        }
                    } : nil,
                    onTechResolve: {
                        activeSheet = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            activeSheet = .techResolve
                        }
                    }
                )
            case .rejectReason:
                rejectTicketSheetView
            case .selfResolved:
                selfResolvedSheetView
            case .imagePicker:
                ChatImagePicker(maxSelection: max(1, 5 - pendingAttachments.count)) { images in
                    for img in images {
                        if let data = img.jpegData(compressionQuality: 0.8) {
                            let fileName = "img_\(Int(Date().timeIntervalSince1970))_\(UUID().uuidString.prefix(4)).jpg"
                            let attachment = ChatPendingAttachment(
                                data: data,
                                fileName: fileName,
                                fileSize: Int64(data.count),
                                type: "image"
                            )
                            if pendingAttachments.count < 5 && !pendingAttachments.contains(where: { $0.fileName == attachment.fileName }) {
                                pendingAttachments.append(attachment)
                            }
                        }
                    }
                }
            case .documentPicker:
                ChatDocumentPicker { urls in
                    Task {
                        for url in urls {
                            await addAttachmentFromUrl(url)
                        }
                    }
                }
            case .emailHtml:
                NavigationView {
                    EmailHtmlSheetWebView(
                        html: currentTicket.emailBodyHtml,
                        fallbackText: currentTicket.initialMessage
                    )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .navigationTitle("Định dạng Email gốc")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .navigationBarTrailing) {
                                Button("Đóng") { activeSheet = nil }
                                    .foregroundColor(.white)
                            }
                        }
                }
                .navigationViewStyle(.stack)
            }
        }
        .alert(isPresented: $showCloseTicketAlert) {
            Alert(
                title: Text("Nghiệm thu & Đóng yêu cầu"),
                message: Text("Kỹ thuật viên đã xử lý xong. Xác nhận nghiệm thu và hoàn tất đóng phiếu hỗ trợ này?"),
                primaryButton: .default(Text("Nghiệm thu & Đóng")) {
                    viewModel.closeTicket(ticketId: ticket.id, rating: nil, feedback: "") { _ in }
                },
                secondaryButton: .cancel(Text("Hủy"))
            )
        }
        .confirmationDialog("Điều chỉnh Mức độ ưu tiên (SLA)", isPresented: $showChangePriorityDialog, titleVisibility: .visible) {
            let slaCfg = LiveSlaConfigHolder.current
            let fmtSla: (Int) -> String = { m in
                if m >= 60 && m % 60 == 0 { return "\(m / 60)h" }
                if m >= 60 { return "\(m / 60)h\(m % 60)p" }
                return "\(m)p"
            }
            Button("🔴 Khẩn cấp (P1 - \(fmtSla(slaCfg.resolveMinutesUrgent)))") {
                viewModel.updateTicketPriority(ticketId: currentTicket.id, newPriority: "URGENT")
            }
            Button("🟠 Cần gấp (P2 - \(fmtSla(slaCfg.resolveMinutesHigh)))") {
                viewModel.updateTicketPriority(ticketId: currentTicket.id, newPriority: "HIGH")
            }
            Button("🟢 Bình thường (P3 - \(fmtSla(slaCfg.resolveMinutesNormal)))") {
                viewModel.updateTicketPriority(ticketId: currentTicket.id, newPriority: "NORMAL")
            }
            Button("⚪ Thấp (P4 - \(fmtSla(slaCfg.resolveMinutesLow)))") {
                viewModel.updateTicketPriority(ticketId: currentTicket.id, newPriority: "LOW")
            }
            Button("Hủy", role: .cancel) {}
        }
        .confirmationDialog("⏸️ Tạm ngưng đồng hồ SLA", isPresented: $showPauseSlaDialog, titleVisibility: .visible) {
            Button("Đang phân tích / tìm nguyên nhân lỗi") {
                viewModel.pauseTicketSla(ticketId: currentTicket.id, reason: "Đang phân tích / tìm nguyên nhân lỗi")
            }
            Button("Chờ đối tác thứ 3 / Hãng bảo hành") {
                viewModel.pauseTicketSla(ticketId: currentTicket.id, reason: "Chờ đối tác thứ 3 / Hãng bảo hành")
            }
            Button("Chờ linh kiện / thiết bị thay thế") {
                viewModel.pauseTicketSla(ticketId: currentTicket.id, reason: "Chờ linh kiện / thiết bị thay thế")
            }
            Button("Chờ đơn vị / người dùng phản hồi thêm") {
                viewModel.pauseTicketSla(ticketId: currentTicket.id, reason: "Chờ đơn vị / người dùng phản hồi thêm")
            }
            Button("Hủy", role: .cancel) {}
        }
        .alert("⏳ Xin tạm ngưng đồng hồ SLA", isPresented: $showRequestPauseSlaAlert) {
            TextField("Lý do (VD: Đang tìm nguyên nhân lỗi...)", text: $requestPauseSlaText)
            Button("Gửi yêu cầu") {
                let reason = requestPauseSlaText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !reason.isEmpty {
                    viewModel.requestPauseTicketSla(ticketId: currentTicket.id, reason: reason)
                }
            }
            Button("Hủy", role: .cancel) {}
        } message: {
            Text("Gửi thông báo ngay tới HelpDesk & Admin xem xét duyệt tạm ngưng SLA cho phiếu này.")
        }
        .onReceive(WebRtcCallManager.shared.$isCallPresented) { presented in
            if !presented, case .callView = activeFullScreen {
                activeFullScreen = nil
            }
        }
    }

    // MARK: - TOP BAR (ĐỒNG BỘ 1:1 VỚI ANDROID AdminSupportChatScreen.kt:417-480)
    private func topBar(safeAreaTop: CGFloat) -> some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: safeAreaTop)

            HStack(spacing: 6) {
                // Nút quay lại với Hit Target 48x48 (không lồng highPriorityGesture gây gọi onBack 2 lần)
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .padding(.leading, 4)

                // Tiêu đề TopBar gọn: chỉ hiện mã phiếu "#APP-..." để không bị cắt chữ
                let displayCode = "#\(currentTicket.cleanDisplayCode)"

                Text(displayCode)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(0.5)

                Spacer(minLength: 4)

                // 0. Nút Đánh giá (chỉ khi người tạo & đã giải quyết/đóng & chưa đánh giá & phiếu hợp lệ & không phải tự giải quyết & có KTV)
                let curStatusUp = currentTicket.status.uppercased()
                let isInvalidOrCanceled = currentTicket.isInvalid || ["CANCELED", "CANCELLED", "REJECTED", "TU_CHOI"].contains(curStatusUp)
                if isCreator && isTicketDone && currentTicket.effectiveRating == 0 && !currentTicket.isSelfResolved && !isInvalidOrCanceled && currentTicket.hasAssignee {
                    Button(action: { activeSheet = .rating }) {
                        Image(systemName: "star.fill")
                            .font(.system(size: 14))
                            .foregroundColor(Color(hex: "#F59E0B"))
                            .frame(width: 36, height: 36)
                            .background(Color.white.opacity(0.15))
                            .clipShape(Circle())
                            .contentShape(Rectangle())
                    }
                }

                // 1. Nút Bản đồ lộ trình KTV (CHỈ hiện cho phiếu KTV đi hiện trường đã phân công; ẩn trên phiếu Từ xa, Phòng ban/Chuyên viên, chưa phân công)
                let isSpecOrDept = currentTicket.scope.uppercased() == "DEPARTMENT" ||
                    currentTicket.source.uppercased() == "DEPARTMENT" ||
                    currentTicket.assignedRole.uppercased().contains("SPECIALIST") ||
                    currentTicket.isSpecialistAssigned
                let isRemoteMethod = currentTicket.handlingMethod.uppercased() == "REMOTE"
                let hasActiveTrip = currentTicket.tracking?.status == "EN_ROUTE" || currentTicket.tracking?.status == "ARRIVED"
                let canViewHistoryOnClosed = viewModel.user.isAdmin || viewModel.user.isSuperAdmin || viewModel.user.isHelpDesk || viewModel.user.isManager || viewModel.user.isClusterLeader || viewModel.user.isTechnician || isAssignedTech
                if !isSpecOrDept && !isRemoteMethod && currentTicket.hasAssignee && (!isClosed || (hasActiveTrip && canViewHistoryOnClosed)) {
                    Button(action: { activeSheet = .liveTracking }) {
                        Image(systemName: "bicycle")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 30, height: 30)
                            .background(Color.white.opacity(0.15))
                            .clipShape(Circle())
                            .contentShape(Rectangle())
                    }
                }

                // 2. Nút Gọi thoại nội bộ P2P thông minh theo vai trò (Đồng bộ 100% với Web, Desktop & Android)
                if !isClosed {
                    let myLowerEmail = viewModel.user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    let isAdminRole = viewModel.user.isAdmin || viewModel.user.isSuperAdmin
                    let isHelpDeskRole = !isAdminRole && viewModel.user.isHelpDesk
                    let isViewerTechOrSpec = isAssignedTech || viewModel.user.isTechnician || viewModel.user.isSpecialist

                    let techEmail = currentTicket.assignedToEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    let techName = currentTicket.assignedToName.isEmpty ? "Kỹ thuật viên" : currentTicket.assignedToName
                    let techLabel = currentTicket.assignedRole.uppercased().contains("SPECIALIST") ? "Chuyên viên" : "KTV"
                    let canCallTech = !techEmail.isEmpty && techEmail != myLowerEmail && (!isViewerTechOrSpec || isCreator)

                    let creatorEmail = currentTicket.creatorEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    let creatorName = currentTicket.creatorName.isEmpty ? "Người gửi yêu cầu" : currentTicket.creatorName
                    let canCallCreator = !creatorEmail.isEmpty && creatorEmail != myLowerEmail && !isCreator

                    let canCallHelpDesk = !isHelpDeskRole
                    let canCallAdmin = !isAdminRole

                    if canCallTech || canCallCreator || canCallHelpDesk || canCallAdmin {
                        Menu {
                            if canCallTech {
                                Button(action: {
                                    WebRtcCallManager.shared.companyId = viewModel.companyId
                                    WebRtcCallManager.shared.idToken = viewModel.idToken
                                    WebRtcCallManager.shared.startCall(
                                        targetEmail: techEmail,
                                        targetName: techName,
                                        callerName: viewModel.user.fullName,
                                        callerEmail: viewModel.user.email,
                                        callerRole: viewModel.user.role,
                                        ticketId: currentTicket.id
                                    )
                                    activeFullScreen = .callView
                                }) {
                                    Label("Gọi \(techLabel) (\(techName))", systemImage: "wrench.and.screwdriver.fill")
                                }
                            }

                            if canCallCreator {
                                Button(action: {
                                    WebRtcCallManager.shared.companyId = viewModel.companyId
                                    WebRtcCallManager.shared.idToken = viewModel.idToken
                                    WebRtcCallManager.shared.startCall(
                                        targetEmail: creatorEmail,
                                        targetName: creatorName,
                                        callerName: viewModel.user.fullName,
                                        callerEmail: viewModel.user.email,
                                        callerRole: viewModel.user.role,
                                        ticketId: currentTicket.id
                                    )
                                    activeFullScreen = .callView
                                }) {
                                    Label("Gọi Người gửi (\(creatorName))", systemImage: "phone.fill")
                                }
                            }

                            if canCallHelpDesk {
                                Button(action: {
                                    WebRtcCallManager.shared.companyId = viewModel.companyId
                                    WebRtcCallManager.shared.idToken = viewModel.idToken
                                    WebRtcCallManager.shared.startSmartQueueCall(
                                        companyId: viewModel.companyId,
                                        callerEmail: viewModel.user.email,
                                        callerName: viewModel.user.fullName,
                                        callerRole: viewModel.user.role,
                                        ticketId: ticket.id,
                                        targetGroup: "HELPDESK"
                                    )
                                    activeFullScreen = .callView
                                }) {
                                    Label("Gọi HelpDesk", systemImage: "headphones")
                                }
                            }

                            if canCallAdmin {
                                Button(action: {
                                    WebRtcCallManager.shared.companyId = viewModel.companyId
                                    WebRtcCallManager.shared.idToken = viewModel.idToken
                                    WebRtcCallManager.shared.startSmartQueueCall(
                                        companyId: viewModel.companyId,
                                        callerEmail: viewModel.user.email,
                                        callerName: viewModel.user.fullName,
                                        callerRole: viewModel.user.role,
                                        ticketId: ticket.id,
                                        targetGroup: "ADMIN"
                                    )
                                    activeFullScreen = .callView
                                }) {
                                    Label("Gọi Admin", systemImage: "shield.lefthalf.filled")
                                }
                            }
                        } label: {
                            Image(systemName: "phone.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(.white)
                                .frame(width: 36, height: 36)
                                .background(Color(hex: "#38BDF8"))
                                .clipShape(Circle())
                                .contentShape(Rectangle())
                        }
                    }
                }

                // 4. Nút Bàn giao ca / Chuyển ticket (KTV/Chuyên viên được phân công HOẶC Trưởng cụm điều chuyển hộ trong Cụm mình)
                let isClusterLeaderProxyHandover: Bool = {
                    guard !isAssignedOrAckTech, !isClosed, !isResolved, !isCreator, !isEndUserOrStaffRole else { return false }
                    guard !viewModel.user.isAdmin && !viewModel.user.isSuperAdmin && !viewModel.user.isHelpDesk else { return false }
                    guard viewModel.user.isClusterLeader else { return false }
                    if currentTicket.isSpecialistAssigned || currentTicket.assignedRole.uppercased() == "SPECIALIST" || currentTicket.assignedDepartmentId.uppercased().hasPrefix("TO_") {
                        return false
                    }
                    return isAssignedCluster || currentTicket.assignedGroupLeaderEmail.caseInsensitiveCompare(myEmail) == .orderedSame
                }()
                if (isAssignedOrAckTech || isClusterLeaderProxyHandover) && !isClosed && !isResolved {
                    Button(action: {
                        viewModel.fetchKtvTechnicians()
                        activeSheet = .handover
                    }) {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 36, height: 36)
                            .background(Color(hex: "#6366F1"))
                            .clipShape(Circle())
                            .contentShape(Rectangle())
                    }
                }

                Spacer(minLength: 4)

                // 5. Nút Điều phối KTV (Admin/HelpDesk hoặc Trưởng cụm) - Mở màn hình thường (Full Screen), KHÔNG gọi fetchKtvTechnicians() nặng 4MB
                if isOpen && canDispatch {
                    Button(action: {
                        activeFullScreen = .dispatch
                    }) {
                        let isAssigned = !currentTicket.assignedToEmail.isEmpty || !currentTicket.assignedToName.isEmpty || !currentTicket.assignedCluster.isEmpty || !currentTicket.assignedGroupEmails.isEmpty
                        let techDisplay = !currentTicket.assignedToName.isEmpty ? currentTicket.assignedToName : (!currentTicket.assignedToEmail.isEmpty ? currentTicket.assignedToEmail.components(separatedBy: "@").first ?? "" : "Điều phối")

                        HStack(spacing: 3) {
                            Image(systemName: isAssigned ? "checkmark.circle.fill" : "bolt.fill")
                                .font(.system(size: 10))
                                .foregroundColor(isAssigned ? Color(hex: "#86EFAC") : Color(hex: "#FCA5A5"))
                            Text(isAssigned ? "✓ \(techDisplay)" : "⚡ Điều phối (*)")
                                .font(.system(size: 11, weight: .bold))
                                .lineLimit(1)
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4.5)
                        .background(isAssigned ? Color(hex: "#10B981").opacity(0.3) : Color(hex: "#EF4444").opacity(0.3))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(isAssigned ? Color(hex: "#86EFAC") : Color(hex: "#FCA5A5"), lineWidth: 1)
                        )
                        .cornerRadius(8)
                        .contentShape(Rectangle())
                    }
                }

                // 6. Nút Đóng / Nghiệm thu / Từ chối (Chuẩn Android icon 30pt có gắn Alert)
                if isOpen && isAdminOrHelpDesk {
                    // Nút Từ chối / Đóng yêu cầu (X)
                    Button(action: {
                        rejectReasonText = ""
                        activeSheet = .rejectReason
                    }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(Color(hex: "#FCA5A5"))
                            .frame(width: 36, height: 36)
                            .background(Color.white.opacity(0.15))
                            .clipShape(Circle())
                            .contentShape(Rectangle())
                    }

                    // Nút Nghiệm thu (✓) chỉ hiển thị khi phiếu đã được phân công & KTV/Chuyên viên đã báo xong
                    let isAssignedTop = !currentTicket.assignedToEmail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                        !currentTicket.assignedToName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                        !currentTicket.assignedDepartmentName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    if isResolved && isAssignedTop {
                        Button(action: { showCloseTicketAlert = true }) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(Color(hex: "#86EFAC"))
                                .frame(width: 36, height: 36)
                                .background(Color.white.opacity(0.15))
                                .clipShape(Circle())
                                .contentShape(Rectangle())
                        }
                    }
                }

                // 7. Nút Mở lại phiếu (nếu đủ điều kiện)
                if canReopen {
                    Button(action: { activeSheet = .reopen }) {
                        Image(systemName: "arrow.counterclockwise.circle.fill")
                            .font(.system(size: 16))
                            .foregroundColor(Color(hex: "#FBBF24"))
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
        .background(Color.appTopBarColor)
    }

    // MARK: - TICKET SUMMARY CARD (ĐỒNG BỘ 1:1 VỚI ANDROID AdminSupportChatScreen.kt:736-879)
    private var ticketSummaryCard: some View {
        VStack(alignment: .leading, spacing: 3) {
            // Hàng 1: Mã ticket chuẩn hoá • Tiêu đề sự cố
            HStack(spacing: 6) {
                let subject = currentTicket.subject.isEmpty ? "Chi tiết hỗ trợ" : currentTicket.subject
                Text(subject)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Color.appSecondaryDarkBlue)
                    .lineLimit(1)

                Spacer(minLength: 4)

                // Badge Mức độ ưu tiên: Chỉ hiển thị trên dòng tiêu đề khi KHÔNG có thanh đếm ngược SLA
                // (Khi có thanh SLA, mức ưu tiên đã được hiển thị trên thanh SLA để tránh trùng lặp 2 mục)
                if isTicketDone || currentTicket.slaTargetMinutes <= 0 {
                    Button(action: {
                        if !isTicketDone && (isAdminOrHelpDesk || viewModel.user.isClusterLeader) {
                            showChangePriorityDialog = true
                        }
                    }) {
                        HStack(spacing: 3) {
                            Text(priorityLabel(currentTicket.priority))
                                .font(.system(size: 9.5, weight: .bold))
                            if !isTicketDone && (isAdminOrHelpDesk || viewModel.user.isClusterLeader) {
                                Image(systemName: "pencil")
                                    .font(.system(size: 8))
                            }
                        }
                        .foregroundColor(priorityColor(currentTicket.priority))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(priorityColor(currentTicket.priority).opacity(0.12))
                        .cornerRadius(4)
                    }
                    .buttonStyle(PlainButtonStyle())
                }

                // Badge Trạng thái
                if isClosed {
                    Text("ĐÃ ĐÓNG")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(Color(hex: "#64748B"))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color(hex: "#F1F5F9"))
                        .cornerRadius(4)
                }

                // Điểm đánh giá sao nếu có (+ Điểm đợt 1 nếu Reopen — đồng bộ Android)
                if currentTicket.previousRating > 0 && currentTicket.reopenCount > 0 {
                    Text("⭐ Đợt 1: \(currentTicket.previousRating)★")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(Color(hex: "#64748B"))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color(hex: "#F1F5F9"))
                        .cornerRadius(4)
                }
                if currentTicket.effectiveRating > 0 {
                    Text("⭐ \(currentTicket.effectiveRating)/5")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(Color(hex: "#B45309"))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color(hex: "#FEF3C7"))
                        .cornerRadius(4)
                }

                // Miễn trừ KPI (Admin/HelpDesk có thể bấm để bật/tắt giống Web & Android)
                if currentTicket.isObjectiveExclusion {
                    Button(action: {
                        if viewModel.user.isAdmin || viewModel.user.isHelpDesk {
                            objExclEnabled = currentTicket.isObjectiveExclusion
                            objExclReason = currentTicket.objectiveExclusionReason
                            activeSheet = .objectiveExclusion
                        }
                    }) {
                        Text("🛡️ Miễn trừ KPI")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(Color(hex: "#166534"))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color(hex: "#DCFCE7"))
                            .cornerRadius(4)
                    }
                    .buttonStyle(PlainButtonStyle())
                } else if viewModel.user.isAdmin || viewModel.user.isHelpDesk {
                    Button(action: {
                        objExclEnabled = true
                        objExclReason = currentTicket.objectiveExclusionReason
                        activeSheet = .objectiveExclusion
                    }) {
                        Text("🛡️ KPI")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(Color(hex: "#475569"))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color(hex: "#F1F5F9"))
                            .cornerRadius(4)
                    }
                    .buttonStyle(PlainButtonStyle())
                }

                Button(action: { withAnimation(.easeInOut(duration: 0.18)) { isHeaderExpanded.toggle() } }) {
                    Image(systemName: isHeaderExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Color.appTextSecondary)
                        .padding(4)
                }
                .buttonStyle(PlainButtonStyle())
            }
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.18)) { isHeaderExpanded.toggle() }
            }

            // Hàng 2: Nhóm thông tin Kênh tiếp nhận, Đơn vị, Người gửi & Bộ phận (chỉ hiện khi bấm mở rộng -> tiết kiệm không gian chat)
            if isHeaderExpanded {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    let channelText: String = {
                        switch ticket.source.uppercased() {
                        case "ZALO": return "💬 Zalo"
                        case "EMAIL": return "✉️ Email"
                        default: return "📱 App"
                        }
                    }()
                    Text(channelText)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Color.appTextSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(Color.appSurfaceVariant)
                        .cornerRadius(4)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.appCardBorder, lineWidth: 0.5))

                    let effectiveDonVi: String = {
                        let cLower = ticket.creatorName.lowercased()
                        if ticket.donVi.localizedCaseInsensitiveContains("Điện Biên Phủ") &&
                            (cLower.contains("co.op") || cLower.contains("coop") || cLower.contains("chi nhánh") || cLower.contains("cửa hàng")) {
                            return ticket.creatorName
                        }
                        return ticket.donVi
                    }()
                    if !effectiveDonVi.isEmpty {
                        Text("🏬 \(effectiveDonVi)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(Color.appTextSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(Color.appSurfaceVariant)
                            .cornerRadius(4)
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.appCardBorder, lineWidth: 0.5))
                    }

                    let creatorDisp = ticket.creatorName.isEmpty ? (ticket.creatorEmail.components(separatedBy: "@").first ?? ticket.creatorEmail) : ticket.creatorName
                    let strippedUnitName = effectiveDonVi
                        .replacingOccurrences(of: #"^(?:\d{2,5}|CTY)\s*[-–—]\s*"#, with: "", options: .regularExpression)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .lowercased()
                    let creatorNorm = creatorDisp
                        .replacingOccurrences(of: #"^(?:\d{2,5}|CTY)\s*[-–—]\s*"#, with: "", options: .regularExpression)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .lowercased()
                    let isCreatorDuplicateUnit = !strippedUnitName.isEmpty && (creatorNorm == strippedUnitName || strippedUnitName.contains(creatorNorm) || creatorNorm.contains(strippedUnitName))
                    if !creatorDisp.isEmpty && !isCreatorDuplicateUnit {
                        Text("👤 \(creatorDisp)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(Color.appTextSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(Color.appSurfaceVariant)
                            .cornerRadius(4)
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.appCardBorder, lineWidth: 0.5))
                    }

                    if !currentTicket.assignedDepartmentName.isEmpty {
                        Text("➡️ \(currentTicket.assignedDepartmentName)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(Color.appTextSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(Color.appSurfaceVariant)
                            .cornerRadius(4)
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.appCardBorder, lineWidth: 0.5))
                    }
                }
            }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.appSurface)
        .overlay(
            Rectangle()
                .frame(height: 1)
                .foregroundColor(Color.appCardBorder),
            alignment: .bottom
        )
    }

    // MARK: - SLA COUNTDOWN BAR (Tách sang LiveSlaCountdownBarView để không re-render toàn khung chat mỗi 1s)
    @ViewBuilder
    private var slaCountdownBar: some View {
        LiveSlaCountdownBarView(
            startMs: currentTicket.assignedAt > 0 ? currentTicket.assignedAt : currentTicket.createdAt,
            slaTargetMinutes: currentTicket.slaTargetMinutes,
            slaMode: SlaWorkingHoursCalculator.resolveTicketSlaMode(ticket: currentTicket, forResponseP1: false),
            priorityRaw: currentTicket.priority,
            isPaused: currentTicket.slaPaused || isTicketDone || activeFullScreen != nil || activeSheet != nil,
            slaPaused: currentTicket.slaPaused,
            slaPausedAt: currentTicket.slaPausedAt,
            slaPausedTotalMs: currentTicket.slaPausedTotalMs,
            priorityText: priorityLabel(currentTicket.priority),
            priorityBg: priorityColor(currentTicket.priority),
            canChangePriority: !isTicketDone && (isAdminOrHelpDesk || viewModel.user.isClusterLeader),
            onTapPriority: { showChangePriorityDialog = true }
        )
        if !isTicketDone {
            if currentTicket.slaPaused {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("⏸️ ĐÃ TẠM NGƯNG ĐỒNG HỒ SLA")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(Color(hex: "#5B21B6"))
                        Text(currentTicket.slaPauseReason.isEmpty ? "Đang phân tích / tìm nguyên nhân lỗi" : currentTicket.slaPauseReason)
                            .font(.system(size: 10.5))
                            .foregroundColor(Color(hex: "#6D28D9"))
                            .lineLimit(2)
                    }
                    Spacer()
                    if isAdminOrHelpDesk {
                        Button(action: {
                            viewModel.resumeTicketSla(ticketId: currentTicket.id)
                        }) {
                            Text("▶️ Tiếp tục")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color(hex: "#059669"))
                                .cornerRadius(8)
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color(hex: "#EDE9FE"))
                .overlay(Rectangle().frame(height: 1).foregroundColor(Color(hex: "#C4B5FD")), alignment: .bottom)
            } else if isAdminOrHelpDesk || currentTicket.slaPauseBossApproverEmails.contains(viewModel.user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) {
                let myEmailLowPause = viewModel.user.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let isConfiguredBossPause = !myEmailLowPause.isEmpty && currentTicket.slaPauseBossApproverEmails.contains(myEmailLowPause)
                let needsBossWarnPause = currentTicket.slaPauseRequiresBossApproval && !isConfiguredBossPause
                if currentTicket.slaPauseRequested {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            if currentTicket.slaPauseRequiresBossApproval {
                                Text("⚠️ SLA Chuyên viên L2 — Cần Trưởng phòng phê duyệt")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color(hex: "#E11D48"))
                                    .cornerRadius(4)
                            }
                            Text("⏳ \(currentTicket.slaPauseRequestedBy.isEmpty ? "KTV/Chuyên viên" : currentTicket.slaPauseRequestedBy) xin tạm ngưng SLA")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(Color(hex: "#92400E"))
                            Text(currentTicket.slaPauseRequestReason.isEmpty ? "Đang tìm nguyên nhân lỗi" : currentTicket.slaPauseRequestReason)
                                .font(.system(size: 10.5))
                                .foregroundColor(Color(hex: "#B45309"))
                                .lineLimit(2)
                        }
                        Spacer()
                        Button(action: {
                            if needsBossWarnPause {
                                showBossOverridePauseAlert = true
                            } else {
                                let r = currentTicket.slaPauseRequestReason.isEmpty ? "Đang phân tích / tìm nguyên nhân lỗi" : currentTicket.slaPauseRequestReason
                                viewModel.pauseTicketSla(ticketId: currentTicket.id, reason: r)
                            }
                        }) {
                            Text(needsBossWarnPause ? "⚠️ Duyệt thay" : "✅ Duyệt")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(Color(hex: needsBossWarnPause ? "#D97706" : "#059669"))
                                .cornerRadius(7)
                        }
                        .buttonStyle(PlainButtonStyle())
                        Button(action: {
                            viewModel.rejectPauseTicketSla(ticketId: currentTicket.id)
                        }) {
                            Text("❌")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundColor(Color(hex: "#DC2626"))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 5)
                                .background(Color.white)
                                .cornerRadius(7)
                                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(hex: "#FCA5A5"), lineWidth: 1))
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color(hex: currentTicket.slaPauseRequiresBossApproval ? "#FFF1F2" : "#FEF3C7"))
                    .overlay(Rectangle().frame(height: 1).foregroundColor(Color(hex: currentTicket.slaPauseRequiresBossApproval ? "#FDA4AF" : "#F59E0B")), alignment: .bottom)
                    .alert("⚠️ Cảnh báo: SLA cần Trưởng phòng phê duyệt", isPresented: $showBossOverridePauseAlert) {
                        Button("Hủy", role: .cancel) {}
                        Button("Xác nhận duyệt thay") {
                            let r = currentTicket.slaPauseRequestReason.isEmpty ? "Đang phân tích / tìm nguyên nhân lỗi" : currentTicket.slaPauseRequestReason
                            viewModel.pauseTicketSla(ticketId: currentTicket.id, reason: r)
                        }
                    } message: {
                        Text("Yêu cầu tạm ngưng SLA này của Chuyên viên L2 cần Trưởng phòng phê duyệt. Bạn có chắc chắn muốn duyệt thay Trưởng phòng không?")
                    }
                } else if isAdminOrHelpDesk {
                    HStack {
                        Button(action: { showPauseSlaDialog = true }) {
                            Text("⏸️ Tạm ngưng SLA (KTV/L2 báo tìm nguyên nhân)")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundColor(Color(hex: "#5B21B6"))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color(hex: "#F5F3FF"))
                                .cornerRadius(7)
                                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(hex: "#C4B5FD"), lineWidth: 1))
                        }
                        .buttonStyle(PlainButtonStyle())
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 3)
                }
            } else if !isCreator && !["NHANVIEN", "NHAN_VIEN", "STAFF", "USER", "EMPLOYEE"].contains(viewModel.user.role.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()) {
                HStack {
                    if currentTicket.slaPauseRequested {
                        Text("⏳ Đã gửi xin tạm ngưng SLA (Chờ HD duyệt)")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundColor(Color(hex: "#92400E"))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color(hex: "#FEF3C7"))
                            .cornerRadius(7)
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(hex: "#F59E0B"), lineWidth: 1))
                    } else {
                        Button(action: {
                            requestPauseSlaText = ""
                            showRequestPauseSlaAlert = true
                        }) {
                            Text("⏳ Xin tạm ngưng SLA")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundColor(Color(hex: "#B45309"))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color(hex: "#FFFBEB"))
                                .cornerRadius(7)
                                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(hex: "#F59E0B"), lineWidth: 1))
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 3)
            }
        }
    }

    // MARK: - BANNER CHIỀU VỀ HUB CHO TICKET ONSITE (2 CHIỀU + AUTO-HANDOFF + CHẶN TRẦN +20%)
    private func fetchTicketReturnStatus() {
        let comp = viewModel.companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let tid = currentTicket.id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !comp.isEmpty, !tid.isEmpty,
              let tidEnc = tid.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "\(ServerConfig.serverBaseUrl)/api/companies/\(comp)/tickets/active-return-trip?ticketId=\(tidEnc)") else { return }
        Task {
            var req = URLRequest(url: url)
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            if !viewModel.idToken.isEmpty { req.setValue("Bearer \(viewModel.idToken)", forHTTPHeaderField: "Authorization") }
            if let (data, resp) = await DatabaseHelper.executeSafeRequest(req),
               (200...299).contains(resp.statusCode),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let ret = json["returnTrip"] as? [String: Any] {
                await applyTicketReturnJson(ret)
            }
        }
    }

    @MainActor
    private func applyTicketReturnJson(_ ret: [String: Any]) {
        func dbl(_ k: String) -> Double {
            if let v = ret[k] as? Double { return v }
            if let v = ret[k] as? Int { return Double(v) }
            return 0
        }
        let st = (ret["status"] as? String ?? "READY").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        ticketReturnStatus = st.isEmpty ? "READY" : st
        ticketReturnRawKm = dbl("rawKm")
        ticketReturnRoadKm = dbl("roadKm")
        ticketReturnLockedKm = dbl("lockedKm")
        ticketReturnHandoffCode = (ret["handoffTicketCode"] as? String) ?? ""
        ticketReturnNote = (ret["note"] as? String) ?? ""
        syncTicketReturnPingLoop()
    }

    @MainActor
    private func syncTicketReturnPingLoop() {
        ticketReturnPingTask?.cancel()
        ticketReturnPingTask = nil
        guard ticketReturnStatus == "RETURNING" else {
            returnGpsProvider.stop()
            return
        }
        returnGpsProvider.start(background: true)
        let comp = viewModel.companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let tid = currentTicket.id.trimmingCharacters(in: .whitespacesAndNewlines)
        let tok = viewModel.idToken
        ticketReturnPingTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                guard !Task.isCancelled else { break }
                let (coord, rawAcc) = await MainActor.run {
                    (self.returnGpsProvider.currentCachedCoordinate, self.returnGpsProvider.lastCLLocation?.horizontalAccuracy ?? 25.0)
                }
                let safeAcc = (rawAcc > 0 && rawAcc < 1000) ? rawAcc : 25.0
                guard let c = coord, c.latitude != 0, c.longitude != 0,
                      let url = URL(string: "\(ServerConfig.serverBaseUrl)/api/companies/\(comp)/tickets/\(tid)/return-to-hub/ping") else { continue }
                var req = URLRequest(url: url)
                req.httpMethod = "POST"
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.setValue("application/json", forHTTPHeaderField: "Accept")
                if !tok.isEmpty { req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization") }
                req.httpBody = try? JSONSerialization.data(withJSONObject: [
                    "lat": c.latitude,
                    "lng": c.longitude,
                    "accuracy": safeAcc,
                    "platform": "IOS",
                    "deviceId": AttendanceViewModel.loadOrCreateDeviceId()
                ])
                if let (data, resp) = await DatabaseHelper.executeSafeRequest(req),
                   (200...299).contains(resp.statusCode),
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let ret = json["returnTrip"] as? [String: Any] {
                    await applyTicketReturnJson(ret)
                    if (json["autoArrivedHub"] as? Bool) == true {
                        await MainActor.run {
                            self.returnGpsProvider.stop()
                            ticketReturnFeedback = String(format: "✅ Tự động chốt về Hub: %.1f km (2 chiều)!", ticketReturnLockedKm)
                        }
                        break
                    }
                }
            }
        }
    }

    private func triggerTicketReturnAction(action: String) {
        let comp = viewModel.companyId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let tid = currentTicket.id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !comp.isEmpty, !tid.isEmpty, !isTicketReturnBusy,
              let url = URL(string: "\(ServerConfig.serverBaseUrl)/api/companies/\(comp)/tickets/\(tid)/return-to-hub/\(action)") else { return }
        isTicketReturnBusy = true
        ticketReturnFeedback = nil
        returnGpsProvider.start(background: action == "start")
        let coord = returnGpsProvider.currentCachedCoordinate
        Task {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            if !viewModel.idToken.isEmpty { req.setValue("Bearer \(viewModel.idToken)", forHTTPHeaderField: "Authorization") }
            req.httpBody = try? JSONSerialization.data(withJSONObject: [
                "lat": coord?.latitude ?? 0.0,
                "lng": coord?.longitude ?? 0.0,
                "platform": "IOS",
                "deviceId": AttendanceViewModel.loadOrCreateDeviceId()
            ])
            if let (data, resp) = await DatabaseHelper.executeSafeRequest(req),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if (200...299).contains(resp.statusCode), (json["success"] as? Bool) == true {
                    if let ret = json["returnTrip"] as? [String: Any] {
                        await applyTicketReturnJson(ret)
                    }
                    let msg = (json["message"] as? String) ?? "✅ Đã cập nhật chiều về Hub!"
                    await MainActor.run {
                        ticketReturnFeedback = msg
                        isTicketReturnBusy = false
                    }
                } else {
                    let err = (json["error"] as? String) ?? "Không thể cập nhật chiều về Hub."
                    await MainActor.run {
                        ticketReturnFeedback = "⚠️ \(err)"
                        isTicketReturnBusy = false
                    }
                }
            } else {
                await MainActor.run {
                    ticketReturnFeedback = "⚠️ Lỗi kết nối máy chủ."
                    isTicketReturnBusy = false
                }
            }
        }
    }

    private var ticketReturnToHubBanner: some View {
        let accent: Color = {
            switch ticketReturnStatus {
            case "ARRIVED_HUB": return Color(hex: "#059669")
            case "RETURNING": return Color(hex: "#2563EB")
            case "HANDOFF_TO_TICKET": return Color(hex: "#0284C7")
            case "CANCELLED_CHECKOUT": return Color(hex: "#64748B")
            default: return Color(hex: "#0D9488")
            }
        }()
        let titleTxt: String = {
            switch ticketReturnStatus {
            case "RETURNING": return String(format: "🏠 Đang quay về Hub • %.1f km", ticketReturnRawKm)
            case "ARRIVED_HUB": return String(format: "✅ Đã về Hub • Chốt chiều về %.1f km (2 chiều)", ticketReturnLockedKm)
            case "HANDOFF_TO_TICKET": return String(format: "↩️ Đã chốt %.1f km trước khi rẽ #%@", ticketReturnLockedKm, ticketReturnHandoffCode)
            case "CANCELLED_CHECKOUT": return "⛔ Tan ca ngoài Hub (giữ 1 chiều)"
            default: return "🏠 Xong hiện trường? Bấm về Hub để tính chiều về"
            }
        }()
        let subTxt: String = {
            if let fb = ticketReturnFeedback, !fb.isEmpty { return fb }
            switch ticketReturnStatus {
            case "RETURNING": return String(format: "Chuẩn ~%.1f km • Tự chốt ≤%dm tại Hub (chặn trần +20%%)", ticketReturnRoadKm, Int(LiveSlaConfigHolder.arrivalRadiusMeters))
            case "ARRIVED_HUB": return ticketReturnNote.isEmpty ? "Đã cộng km chiều về vào báo cáo Công tác phí" : ticketReturnNote
            case "HANDOFF_TO_TICKET": return ticketReturnNote.isEmpty ? "Tự động nối km sang phiếu mới không trùng/sót" : ticketReturnNote
            case "CANCELLED_CHECKOUT": return "Không có GPS về vùng Hub trước khi Tan ca"
            default: return "Nếu nhận phiếu ở ST khác, hệ thống tự giữ 1 chiều hoặc chốt đoạn chạy dở"
            }
        }()
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(titleTxt)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundColor(accent)
                    .lineLimit(1)
                Text(subTxt)
                    .font(.system(size: 9.5))
                    .foregroundColor(Color.appTextSecondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 4)
            if ticketReturnStatus == "READY" || ticketReturnStatus == "RETURNING" {
                Button(action: {
                    triggerTicketReturnAction(action: ticketReturnStatus == "RETURNING" ? "arrive" : "start")
                }) {
                    Text(isTicketReturnBusy ? "..." : (ticketReturnStatus == "RETURNING" ? "✓ Đã về Hub" : "🏠 Về Hub"))
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(accent)
                        .cornerRadius(8)
                }
                .disabled(isTicketReturnBusy)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(accent.opacity(0.11))
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(accent.opacity(0.65), lineWidth: 1))
        .padding(.horizontal, 12)
        .onAppear { fetchTicketReturnStatus() }
        .onChange(of: currentTicket.status) { _ in fetchTicketReturnStatus() }
        .onDisappear {
            ticketReturnPingTask?.cancel()
            ticketReturnPingTask = nil
            returnGpsProvider.stop()
        }
    }

    // MARK: - CONTEXTUAL ACTION BANNERS
    private var contextualActionBanners: some View {
        VStack(spacing: 6) {
            // ── Banner 0: Phiếu đã bị từ chối ──
            if currentTicket.isRejected {
                HStack(spacing: 8) {
                    Image(systemName: "xmark.octagon.fill")
                        .foregroundColor(Color(hex: "#DC2626"))
                        .font(.system(size: 16))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Yêu cầu đã bị từ chối / Không phù hợp")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(Color(hex: "#991B1B"))
                        let rz = currentTicket.invalidReason.isEmpty ? "Không thuộc phạm vi CNTT hoặc yêu cầu không hợp lệ" : currentTicket.invalidReason
                        Text("Lý do: \(rz)")
                            .font(.system(size: 11))
                            .foregroundColor(Color(hex: "#B91C1C"))
                    }
                    Spacer()
                }
                .padding(10)
                .background(Color(hex: "#FEE2E2"))
                .cornerRadius(8)
                .padding(.horizontal, 12)
            }

            // ── Banner 1: Live Tracking KTV (cho Người tạo ticket khi KTV đang di chuyển / đã đến) ──
            if isCreator && isOpen && !isResolved, let tr = currentTicket.tracking, tr.status == "EN_ROUTE" || tr.status == "ARRIVED" {
                Button(action: { activeSheet = .liveTracking }) {
                    HStack(spacing: 8) {
                        Image(systemName: tr.status == "ARRIVED" ? "checkmark.circle.fill" : "bicycle")
                            .font(.system(size: 16))
                            .foregroundColor(tr.status == "ARRIVED" ? Color(hex: "#2563EB") : Color(hex: "#059669"))

                        VStack(alignment: .leading, spacing: 2) {
                            let techName = currentTicket.assignedToName.isEmpty ? currentTicket.assignedToEmail : currentTicket.assignedToName
                            Text(tr.status == "ARRIVED" ? "KTV \(techName) đã đến điểm Onsite" : "KTV \(techName) đang di chuyển tới")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(tr.status == "ARRIVED" ? Color(hex: "#1E40AF") : Color(hex: "#065F46"))

                            let dist = tr.distanceKm
                            let eta = tr.etaMinutes
                            let sub = dist > 0.05 && eta > 0 ? "Còn khoảng \(String(format: "%.1f", dist)) km (dự kiến ~\(eta) phút) • Bấm xem lộ trình" : "Bấm để xem vị trí trực tiếp trên bản đồ"
                            Text(sub)
                                .font(.system(size: 10.5))
                                .foregroundColor(tr.status == "ARRIVED" ? Color(hex: "#2563EB") : Color(hex: "#047857"))
                        }

                        Spacer()

                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(Color.gray)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(tr.status == "ARRIVED" ? Color(hex: "#EFF6FF") : Color(hex: "#ECFDF5"))
                    .cornerRadius(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(tr.status == "ARRIVED" ? Color(hex: "#3B82F6") : Color(hex: "#10B981"), lineWidth: 1))
                }
                .buttonStyle(PlainButtonStyle())
            }

            // ── Banner 2: Thẻ "Tôi đã tự xử lý xong" (chỉ hiện khi KTV/Chuyên viên chưa tiếp nhận, ẩn với Admin/KTV/HelpDesk/Chuyên viên) ──
            if isCreator && isOpen && !isResolved && !isAdminOrHelpDesk && !isAssignedOrAckTech && !currentTicket.isAcceptedByHandler {
                Button(action: { activeSheet = .selfResolved }) {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundColor(Color(hex: "#D97706"))

                        VStack(alignment: .leading, spacing: 2) {
                            Text("💡 Bạn đã tự xử lý xong sự cố?")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(Color(hex: "#92400E"))
                            Text("Bấm để đóng yêu cầu & dừng chuyến đi KTV")
                                .font(.system(size: 10.5))
                                .foregroundColor(Color(hex: "#B45309"))
                        }

                        Spacer()

                        Text("Đóng phiếu")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Color(hex: "#D97706"))
                            .cornerRadius(6)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color(hex: "#FFFBEB"))
                    .cornerRadius(10)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: "#FDE68A"), lineWidth: 1))
                    .padding(.horizontal, 12)
                }
                .buttonStyle(PlainButtonStyle())
            }

            // ── Banner 3: Tiếp nhận ca & Chọn phương thức xử lý (ĐỒNG BỘ 1:1 VỚI ANDROID AdminSupportChatScreen.kt:1018-1309) ──
            if isAssignedOrAckTech && !isAdminOrHelpDesk && isOpen && !isResolved {
                let currentMethod = currentTicket.handlingMethod.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                let isSpecTicket = currentTicket.isSpecialistAssigned
                let isAcknowledgedByUser = currentTicket.isUserAcknowledged(email: viewModel.user.email)
                let needsSelection = !isAcknowledgedByUser || (currentMethod.isEmpty && !isSpecTicket && currentTicket.assignedToEmail.lowercased() == viewModel.user.email.lowercased())

                if needsSelection {
                    // Thanh hành động 1 dòng siêu gọn ngay trên ô chat (vùng ngón cái, không chiếm không gian khung chat)
                    HStack(spacing: 6) {
                        Button(action: {
                            viewModel.selectHandlingMethod(ticketId: currentTicket.id, method: "REMOTE") { ok in
                                if !ok { viewModel.fetchTickets() }
                            }
                        }) {
                            Text("💻 Xử lý từ xa")
                                .font(.system(size: 11.5, weight: .bold))
                                .lineLimit(1)
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 36)
                                .background(Color(hex: "#2563EB"))
                                .cornerRadius(8)
                        }

                        Button(action: {
                            viewModel.selectHandlingMethod(ticketId: currentTicket.id, method: "ONSITE") { ok in
                                if ok {
                                    activeSheet = .liveTracking
                                } else {
                                    viewModel.fetchTickets()
                                }
                            }
                        }) {
                            Text("🛵 Đến đơn vị")
                                .font(.system(size: 11.5, weight: .bold))
                                .lineLimit(1)
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 36)
                                .background(Color(hex: "#002A8F"))
                                .cornerRadius(8)
                        }

                        Button(action: {
                            viewModel.fetchKtvTechnicians()
                            activeSheet = .handover
                        }) {
                            Image(systemName: "arrow.left.arrow.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(colorScheme == .dark ? Color(hex: "#A5B4FC") : Color(hex: "#4F46E5"))
                                .frame(width: 40, height: 36)
                                .background(colorScheme == .dark ? Color(hex: "#312E81").opacity(0.35) : Color(hex: "#EEF2FF"))
                                .cornerRadius(8)
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#C7D2FE").opacity(colorScheme == .dark ? 0.35 : 1), lineWidth: 1))
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.appSurface)
                } else {
                    // Đã tiếp nhận -> 1 dòng gọn duy nhất: Đổi phương án + Báo đã xong
                    let isRemoteNow = currentMethod == "REMOTE" || (currentMethod.isEmpty && isSpecTicket && isAcknowledgedByUser)
                    HStack(spacing: 6) {
                        Button(action: {
                            let nextMethod = isRemoteNow ? "ONSITE" : "REMOTE"
                            viewModel.selectHandlingMethod(ticketId: currentTicket.id, method: nextMethod) { ok in
                                if ok {
                                    if nextMethod == "ONSITE" { activeSheet = .liveTracking }
                                } else {
                                    viewModel.fetchTickets()
                                }
                            }
                        }) {
                            Text(isRemoteNow ? "💻 Từ xa • Đổi 🛵" : "🛵 Đến đơn vị • Đổi 💻")
                                .font(.system(size: 11, weight: .bold))
                                .lineLimit(1)
                                .foregroundColor(isRemoteNow ? (colorScheme == .dark ? Color(hex: "#93C5FD") : Color(hex: "#1D4ED8")) : (colorScheme == .dark ? Color(hex: "#FCD34D") : Color(hex: "#92400E")))
                                .frame(maxWidth: .infinity)
                                .frame(height: 36)
                                .background(isRemoteNow ? (colorScheme == .dark ? Color(hex: "#1E3A8A").opacity(0.25) : Color(hex: "#EFF6FF")) : (colorScheme == .dark ? Color(hex: "#78350F").opacity(0.25) : Color(hex: "#FFFBEB")))
                                .cornerRadius(8)
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(isRemoteNow ? Color(hex: "#BFDBFE") : Color(hex: "#FDE68A"), lineWidth: 1))
                        }

                        Button(action: { activeSheet = .techResolve }) {
                            Text("🛠️ Báo đã xong")
                                .font(.system(size: 11.5, weight: .bold))
                                .lineLimit(1)
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 36)
                                .background(Color(hex: "#16A34A"))
                                .cornerRadius(8)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.appSurface)
                }
            }

            // ── Banner 3.5: Chiều về Hub cho Ticket Onsite đã đến/xong (Tính 2 chiều + Auto-Handoff + Chặn trần +20%) ──
            let trStatusUpper = (currentTicket.tracking?.status ?? "").uppercased()
            let isOnsiteArrivedForTech = isAssignedOrAckTech && !isAdminOrHelpDesk &&
                currentTicket.handlingMethod.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "ONSITE" &&
                (trStatusUpper == "ARRIVED" || trStatusUpper == "COMPLETED" || currentTicket.tracking?.isArrivedVerified == true)
            if isOnsiteArrivedForTech {
                ticketReturnToHubBanner
            }

            // ── Banner 4: Nghiệm thu & Đánh giá 5 sao (Đồng bộ 100% Web / Desktop / Android cho cả Người tạo & HelpDesk/Admin) ──
            if isResolved && currentTicket.hasAssignee && !currentTicket.isSelfResolved && !currentTicket.isInvalid {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundColor(Color(hex: "#10B981"))
                        let rolePrefix = currentTicket.isSpecialistAssigned ? "Chuyên viên" : "KTV"
                        let tName = !currentTicket.resolvedByName.isEmpty ? currentTicket.resolvedByName : (!currentTicket.assignedToName.isEmpty ? currentTicket.assignedToName : rolePrefix)
                        Text("🛠️ \(rolePrefix) \(tName) đã báo xử lý xong!")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(Color(hex: "#065F46"))
                        Spacer()

                        // Badge cố định thời hạn SLA đã hoàn tất (Đồng hồ SLA đã dừng khi KTV báo xong)
                        if currentTicket.slaTargetMinutes > 0 && currentTicket.resolvedAt > 0 {
                            let deadlineMs = currentTicket.createdAt + Int64(currentTicket.slaTargetMinutes * 60 * 1000)
                            let isWithinSla = currentTicket.resolvedAt <= deadlineMs
                            Text(isWithinSla ? "⏱️ Đạt chuẩn SLA" : "⚠️ Quá hạn SLA")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundColor(isWithinSla ? Color(hex: "#166534") : Color(hex: "#DC2626"))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(isWithinSla ? Color(hex: "#DCFCE7") : Color(hex: "#FEE2E2"))
                                .cornerRadius(4)
                        }
                    }

                    let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
                    let isOver24h = currentTicket.resolvedAt > 0 && (nowMs - currentTicket.resolvedAt) >= 24 * 3600 * 1000
                    let bannerSubtitle: String = {
                        if currentTicket.effectiveRating > 0 {
                            return "⭐ Người dùng đã đánh giá \(currentTicket.effectiveRating)/5★ • Sẵn sàng nghiệm thu & đóng phiếu"
                        } else if currentTicket.reopenCount > 0 {
                            return "🔄 Sự cố Reopen (Lần \(currentTicket.reopenCount)) • Chờ người dùng kiểm tra & nghiệm thu"
                        } else if isOver24h {
                            return "⏱️ Đã quá 24h kể từ khi báo xong (Tự động ghi nhận 5★)"
                        } else {
                            return "⏳ Chờ người dùng đánh giá chất lượng (Hệ thống tự đóng 5★ sau 24h)"
                        }
                    }()
                    Text(bannerSubtitle)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(currentTicket.effectiveRating > 0 ? Color(hex: "#15803D") : Color(hex: "#B45309"))

                    if isCreator && currentTicket.effectiveRating == 0 {
                        HStack {
                            Text("Vui lòng đánh giá để nghiệm thu đóng phiếu:")
                                .font(.system(size: 11))
                                .foregroundColor(Color.gray)
                            Spacer()
                            Button("⭐ Đánh giá & Đóng") {
                                activeSheet = .rating
                            }
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color(hex: "#D97706"))
                            .cornerRadius(6)
                        }
                    } else if isAdminOrHelpDesk {
                        HStack {
                            Spacer()
                            Button(action: { showCloseTicketAlert = true }) {
                                HStack(spacing: 4) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 12))
                                    Text("Nghiệm thu & Đóng phiếu")
                                        .font(.system(size: 11, weight: .bold))
                                }
                                .foregroundColor(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color(hex: "#059669"))
                                .cornerRadius(6)
                            }
                        }
                    }
                }
                .padding(10)
                .background(Color(hex: "#ECFDF5"))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#86EFAC"), lineWidth: 1))
                .cornerRadius(8)
                .padding(.horizontal, 12)
            }

            // ── Banner 5: Mở lại phiếu nếu còn trong hạn bảo hành chất lượng ──
            if canReopen {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sự cố chưa được giải quyết triệt để?")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundColor(Color(hex: "#92400E"))
                        Text("Còn \(currentTicket.remainingQualityTrackingHours) giờ bảo hành xử lý sự cố.")
                            .font(.system(size: 10.5))
                            .foregroundColor(Color.gray)
                    }
                    Spacer()
                    Button("🔄 Mở lại phiếu") {
                        activeSheet = .reopen
                    }
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(Color.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color(hex: "#D97706"))
                    .cornerRadius(6)
                }
                .padding(10)
                .background(Color(hex: "#FFFBEB"))
                .cornerRadius(8)
                .padding(.horizontal, 12)
            }
        }
        .padding(.top, 4)
    }

    // MARK: - MESSAGES LIST VIEW
    private var messagesListView: some View {
        let initMsg = currentTicket.initialMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        let subjMsg = currentTicket.subject.trimmingCharacters(in: .whitespacesAndNewlines)
        let creatorEmail = currentTicket.creatorEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let canViewInternalMsgs = canViewInternalMessages

        let displayMessages = viewModel.messages.filter { msg in
            if msg.isInternal && !canViewInternalMsgs { return false }
            let text = msg.message.trimmingCharacters(in: .whitespacesAndNewlines)
            // Ẩn thông điệp kỹ thuật khởi tạo ticket
            if !currentTicket.id.isEmpty && (msg.id == "msg_init_\(currentTicket.id)" || msg.id.hasPrefix("msg_init_")) {
                return false
            }
            // Chỉ ẩn tin nhắn khởi tạo trùng mô tả ban đầu nếu được tạo cùng lúc tạo phiếu (<= 15 giây)
            let ticketCreatedAt = currentTicket.createdAt
            let isNearCreation = ticketCreatedAt > 0 && msg.timestamp > 0 && abs(msg.timestamp - ticketCreatedAt) <= 15_000
            let isCreator = !creatorEmail.isEmpty && msg.senderEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == creatorEmail
            if isCreator && isNearCreation {
                if !initMsg.isEmpty && text.caseInsensitiveCompare(initMsg) == .orderedSame {
                    return false
                }
                if !subjMsg.isEmpty && text.caseInsensitiveCompare(subjMsg) == .orderedSame {
                    return false
                }
            }
            return true
        }
        .sorted { a, b in
            if a.timestamp != b.timestamp { return a.timestamp < b.timestamp }
            return a.id < b.id
        }

        let isSysNotifMsg: (SupportMessage) -> Bool = { m in
            if m.isSystemMessage { return true }
            if m.id.hasPrefix("msg_em_") || m.senderName.contains("(Email)") || m.senderName.contains("qua Email)") { return false }
            if m.messageType.uppercased() == "CALL_LOG" { return true }
            let se = m.senderEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let txt = m.message.trimmingCharacters(in: .whitespacesAndNewlines)
            if se == "system@qltb" || se == "system@saigonco-op.com.vn" || se == "system" { return true }
            let prefixes = ["🤖", "🔵 [", "✅ [", "↩️ [", "🔄", "📢", "⚡", "⚠️", "💬 [Ghi chú trả phiếu", "⭐", "🛵", "🛠️", "🔧", "💻", "📵", "📞 Cuộc gọi", "[Hệ thống", "[Điều phối", "[Chuyên viên", "[KTV", "[Trả về"]
            if prefixes.contains(where: { txt.hasPrefix($0) }) { return true }
            let low = txt.lowercased()
            let keywords = ["khách hàng đánh giá", "đã nghiệm thu và đánh giá", "đã tiếp nhận điều phối", "báo cáo đã xử lý xong", "ktv báo xong", "chuyên viên báo xong", "báo hoàn tất", "đã đóng phiếu"]
            return keywords.contains(where: { low.contains($0) })
        }

        let sysNotifMessages = displayMessages.filter { isSysNotifMsg($0) }
        // Ẩn mặc định các dòng thông báo hệ thống lặp lại trong khung chat (đã gom gọn trong thanh Nhật ký phía trên), nhưng LUÔN giữ tin nhắn có ảnh hiện trường / tệp đính kèm & thẻ cuộc gọi
        let humanChatMessages = displayMessages.filter { $0.messageType.uppercased() == "CALL_LOG" || !$0.attachments.isEmpty || !isSysNotifMsg($0) }
        let visibleDisplayMessages = chatFilterOnlySystem ? sysNotifMessages : humanChatMessages
        let humanChatCount = humanChatMessages.count

        return VStack(spacing: 0) {
            // Thanh Ghim Thông Báo Hệ Thống Cố Định (Phương án 3: 1 dòng mới nhất + xổ Nhật ký + lọc Chỉ thông báo)
            if let latestNotif = sysNotifMessages.last {
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        Text("🔔 \(sysNotifMessages.count)")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(hex: "#0284C7"))
                            .cornerRadius(6)
                        Button(action: { withAnimation { showNotifLogPanel.toggle() } }) {
                            Text(latestNotif.message.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(Color(hex: "#0C4A6E"))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if sysNotifMessages.count >= 2 {
                        Button(action: { withAnimation { showNotifLogPanel.toggle() } }) {
                            Text(showNotifLogPanel ? "▲" : "▾")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(showNotifLogPanel ? .white : Color(hex: "#0369A1"))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(showNotifLogPanel ? Color(hex: "#0369A1") : Color.white)
                                .cornerRadius(6)
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: "#BAE6FD"), lineWidth: 1))
                        }
                        }
                        Button(action: { chatFilterOnlySystem.toggle() }) {
                            Text(chatFilterOnlySystem ? "💬 Về chat" : "🔔 Chỉ TB")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(chatFilterOnlySystem ? .white : Color(hex: "#475569"))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(chatFilterOnlySystem ? Color.appSecondaryDarkBlue : Color.white)
                                .cornerRadius(6)
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: "#CBD5E1"), lineWidth: 1))
                        }
                    }
                    if showNotifLogPanel && sysNotifMessages.count >= 2 {
                        Divider().background(Color(hex: "#BAE6FD"))
                        ScrollView {
                            VStack(spacing: 4) {
                                ForEach(sysNotifMessages) { n in
                                    HStack(alignment: .top, spacing: 6) {
                                        Text(n.message.trimmingCharacters(in: .whitespacesAndNewlines))
                                            .font(.system(size: 11))
                                            .foregroundColor(Color(hex: "#1E293B"))
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        Text(formatTimestamp(n.timestamp))
                                            .font(.system(size: 9.5))
                                            .foregroundColor(Color(hex: "#64748B"))
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(Color.white)
                                    .cornerRadius(7)
                                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(hex: "#E0F2FE"), lineWidth: 1))
                                }
                            }
                        }
                        .frame(maxHeight: 150)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color(hex: "#F0F9FF"))
                .overlay(Rectangle().frame(height: 1).foregroundColor(Color(hex: "#BAE6FD")), alignment: .bottom)
            }

            ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 10) {
                    // Mô tả ban đầu (kèm hình ảnh, tệp đính kèm, thông tin thiết bị)
                    let hasInitContent = !currentTicket.subject.isEmpty || !currentTicket.initialMessage.isEmpty || !currentTicket.images.isEmpty || !currentTicket.attachments.isEmpty
                    if hasInitContent {
                        initialMessageCard
                            .id("topTicketHeader")
                    }

                    // Danh sách tin nhắn trao đổi (ẩn tin nhắn text tự động của đánh giá để không bị trùng lặp)
                    if visibleDisplayMessages.isEmpty {
                        VStack(spacing: 6) {
                            Text("Chưa có tin nhắn trao đổi mới. Nội dung yêu cầu ban đầu được hiển thị tại thẻ thông tin phía trên.")
                                .font(.system(size: 12))
                                .foregroundColor(Color.appTextMuted)
                                .multilineTextAlignment(.center)
                                .padding(.vertical, 20)
                                .padding(.horizontal, 16)
                        }
                        .frame(maxWidth: .infinity)
                    } else {
                        ForEach(visibleDisplayMessages) { msg in
                            messageBubbleView(msg)
                                .id(msg.id)
                        }
                    }

                    // Thẻ Đánh giá chất lượng hỗ trợ: Chỉ hiển thị form đánh giá nhanh khi KTV đã xử lý xong và CHƯA đánh giá
                    if isResolved && !isClosed && currentTicket.effectiveRating == 0 {
                        supportRatingSectionView
                    }
                }
                .padding(12)
            }
            .onAppear {
                if visibleDisplayMessages.isEmpty {
                    proxy.scrollTo("topTicketHeader", anchor: .top)
                } else if let lastId = visibleDisplayMessages.last?.id {
                    proxy.scrollTo(lastId, anchor: .bottom)
                    hasInitialScrolled = true
                }
                prevMessageCount = visibleDisplayMessages.count
            }
            .onChange(of: visibleDisplayMessages.count) { newCount in
                if newCount == 0 {
                    proxy.scrollTo("topTicketHeader", anchor: .top)
                } else {
                    if !hasInitialScrolled {
                        if let lastId = visibleDisplayMessages.last?.id {
                            proxy.scrollTo(lastId, anchor: .bottom)
                            hasInitialScrolled = true
                        }
                    } else if newCount > prevMessageCount {
                        if let lastId = visibleDisplayMessages.last?.id {
                            withAnimation { proxy.scrollTo(lastId, anchor: .bottom) }
                        }
                    }
                }
                prevMessageCount = newCount
            }
        }
        }
        .onAppear {
            if !overviewManualToggled {
                overviewCollapsed = humanChatCount > 0
            }
        }
        .onChange(of: humanChatCount) { newHumanCount in
            if !overviewManualToggled {
                overviewCollapsed = newHumanCount > 0
            }
        }
    }

    private var hasTicketActivityOrDispatch: Bool {
        let t = currentTicket
        let st = t.status.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let hasReplyMeta = t.messageCount > 1 ||
            t.hasNewReply ||
            (t.createdAt > 0 && t.lastMessageAt > t.createdAt + 15_000 && !t.lastMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && t.lastMessage.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(t.initialMessage.trimmingCharacters(in: .whitespacesAndNewlines)) != .orderedSame)
        let isDispatchedOrHandled = t.assignedAt > 0 ||
            !t.assignedToEmail.isEmpty ||
            !t.assignedTo.isEmpty ||
            !t.assignedCluster.isEmpty ||
            !t.assignedDepartmentId.isEmpty ||
            t.isAcknowledged ||
            t.acknowledgedAt > 0 ||
            t.resolvedAt > 0 ||
            t.closedAt > 0 ||
            ["ASSIGNED", "IN_PROGRESS", "PROCESSING", "RESOLVED", "CLOSED"].contains(st)
        return hasReplyMeta || isDispatchedOrHandled
    }

    private var effectiveOverviewCollapsed: Bool {
        overviewManualToggled ? overviewCollapsed : (hasTicketActivityOrDispatch || overviewCollapsed)
    }

    private var initialMessageCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Category & Priority & Time (đồng bộ thẻ thông tin Android)
            HStack {
                HStack(spacing: 4) {
                    let catText = categoryBadgeText(currentTicket.category)
                    Text(catText)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(Color(hex: "#0369A1"))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color(hex: "#E0F2FE"))
                        .cornerRadius(4)

                    let (pText, pBg, pCol) = priorityBadgeInfo(currentTicket.priority)
                    Text(pText)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(pCol)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(pBg)
                        .cornerRadius(4)
                }

                Spacer()

                if currentTicket.createdAt > 0 {
                    Text(formatDate(currentTicket.createdAt))
                        .font(.system(size: 10))
                        .foregroundColor(Color.gray)
                }
            }

            // Thiết bị liên quan
            let assetLabel = currentTicket.assetName.isEmpty ? currentTicket.assetId : currentTicket.assetName
            if !assetLabel.isEmpty {
                HStack(spacing: 4) {
                    Text("💻 Thiết bị: \(assetLabel) \(currentTicket.assetId.isEmpty ? "" : "(\(currentTicket.assetId))")")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(Color.appTextPrimary)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Color.appSurfaceVariant)
                .cornerRadius(4)
            }

            // Đơn vị yêu cầu
            if !currentTicket.donVi.isEmpty {
                Text("🏬 Đơn vị: \(currentTicket.donVi)")
                    .font(.system(size: 10.5))
                    .foregroundColor(Color.appTextSecondary)
            }

            // Số điện thoại liên hệ
            if !currentTicket.creatorPhone.isEmpty {
                Text("📞 SĐT người tạo: \(currentTicket.creatorPhone)")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(Color.appPrimary)
            }

            // PHÂN LOẠI NHANH: Đưa lên trên Nội dung yêu cầu & hiển thị gọn 1 dòng duy nhất
            if (currentTicket.source.uppercased() == "EMAIL" || isAdminOrHelpDesk) && isOpen {
                VStack(alignment: .leading, spacing: 5) {
                    Text("⚡ Phân loại sự cố nhanh:")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(Color(hex: "#0369A1"))

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            let cats: [(key: String, label: String)] = [
                                ("HARDWARE", "🖥️ Phần cứng"),
                                ("SOFTWARE", "💾 Phần mềm"),
                                ("NETWORK", "🌐 Mạng/Internet"),
                                ("OTHER", "➕ Khác")
                            ]
                            ForEach(cats, id: \.key) { c in
                                let isCur = currentTicket.category.uppercased() == c.key
                                Button(action: {
                                    if !isCur {
                                        viewModel.updateTicketCategory(ticketId: currentTicket.id, newCategory: c.key)
                                    }
                                }) {
                                    Text(c.label)
                                        .font(.system(size: 10, weight: isCur ? .bold : .medium))
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .foregroundColor(isCur ? Color.white : Color.appTextPrimary)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 4)
                                        .background(isCur ? Color(hex: "#0284C7") : Color.appSurfaceVariant)
                                        .cornerRadius(12)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12)
                                                .stroke(isCur ? Color(hex: "#0369A1") : Color.appCardBorder, lineWidth: 1)
                                        )
                                }
                                .buttonStyle(PlainButtonStyle())
                            }
                        }
                    }
                }
            }

            // Tiêu đề & Nội dung mô tả sự cố (LẤY NỘI DUNG GỐC CỦA NGƯỜI YÊU CẦU, TUYỆT ĐỐI KHÔNG LẤY TIN ĐIỀU PHỐI / HỆ THỐNG)
            VStack(alignment: .leading, spacing: 4) {
                Button(action: {
                    withAnimation {
                        overviewCollapsed = !effectiveOverviewCollapsed
                        overviewManualToggled = true
                    }
                }) {
                    Text(effectiveOverviewCollapsed ? "📝 Xem nội dung gốc ▾" : "⤢ Thu gọn nội dung gốc ▴")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(Color(hex: "#0369A1"))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color(hex: "#E0F2FE"))
                        .cornerRadius(6)
                }
                if !effectiveInitialMsg.isEmpty || !currentTicket.emailBodyHtml.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text("📝 Nội dung yêu cầu:")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundColor(Color(hex: "#D97706"))
                            Spacer(minLength: 4)
                            if !currentTicket.emailBodyHtml.isEmpty {
                                Button(action: { activeSheet = .emailHtml }) {
                                    Text("📧 Xem Email gốc")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundColor(Color(hex: "#0284C7"))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2.5)
                                        .background(Color(hex: "#0284C7").opacity(0.14))
                                        .cornerRadius(6)
                                }
                                .buttonStyle(PlainButtonStyle())
                            }
                        }
                        Text(effectiveInitialMsg)
                            .lineLimit(effectiveOverviewCollapsed ? 2 : nil)
                            .font(.system(size: 13))
                            .foregroundColor(Color.appTextPrimary)
                            .lineSpacing(3.5)
                            .textSelection(.enabled)
                            .contextMenu {
                                Button {
                                    UIPasteboard.general.string = effectiveInitialMsg
                                } label: {
                                    Label("Sao chép", systemImage: "doc.on.doc")
                                }
                            }
                    }
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.appSurfaceVariant.opacity(0.6))
            .cornerRadius(8)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.appCardBorder, lineWidth: 1))

            // Tệp & ảnh đính kèm (Gom tại 1 nơi duy nhất ở phía trên)
            if !allUnifiedAttachments.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 4) {
                        Image(systemName: "paperclip")
                            .foregroundColor(Color.appSecondaryDarkBlue)
                            .font(.system(size: 12))
                        Text("📎 Tệp & ảnh đính kèm (\(allUnifiedAttachments.count)):")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundColor(Color.appTextPrimary)
                    }

                    // Nhóm hình ảnh (thumbnail horizontal scroll — phân loại đúng theo type/đuôi ảnh, không dùng url.contains("image") gây nhận nhầm PDF/Word)
                    let isImageAtt: (AttachmentItem) -> Bool = { att in
                        let tLow = att.type.lowercased()
                        if tLow == "image" || tLow.hasPrefix("image/") { return true }
                        let pathPart = (att.url.components(separatedBy: "?").first ?? att.url).lowercased()
                        let nameLow = att.name.lowercased()
                        let imgExts = [".jpg", ".jpeg", ".png", ".gif", ".webp", ".heic", ".bmp"]
                        return imgExts.contains(where: { pathPart.hasSuffix($0) || nameLow.hasSuffix($0) })
                    }
                    let imageAtts = allUnifiedAttachments.filter(isImageAtt)
                    if !imageAtts.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(imageAtts) { att in
                                    Button(action: {
                                        selectedPreviewImageUrl = att.url
                                    }) {
                                        if let url = URL(string: att.url) {
                                            AsyncImage(url: url) { phase in
                                                switch phase {
                                                case .empty:
                                                    Rectangle().fill(Color.gray.opacity(0.2)).frame(width: 72, height: 72)
                                                case .success(let image):
                                                    image.resizable().scaledToFill().frame(width: 72, height: 72).clipped()
                                                case .failure:
                                                    Image(systemName: "photo").frame(width: 72, height: 72).background(Color.gray.opacity(0.1))
                                                @unknown default:
                                                    EmptyView()
                                                }
                                            }
                                            .cornerRadius(8)
                                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#CBD5E1"), lineWidth: 1))
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Nhóm tệp tin & tài liệu khác (kèm nhãn trạng thái quét virus đồng bộ 100% Web/Desktop/Android)
                    let fileAtts = allUnifiedAttachments.filter { !isImageAtt($0) }
                    if !fileAtts.isEmpty {
                        VStack(spacing: 4) {
                            ForEach(fileAtts) { att in
                                let scanUp = att.scanStatus.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                                let isInfected = scanUp == "INFECTED"
                                let isPending = scanUp == "PENDING"
                                let docKind = iosDetectDocKind(url: att.url, name: att.name)
                                let canPreviewDoc = !isInfected && docKind != "other" && !att.url.isEmpty
                                Button(action: {
                                    guard !isInfected else { return }
                                    if canPreviewDoc {
                                        activeFullScreen = .previewDoc(PreviewDocTarget(url: att.url, name: att.name))
                                    } else if let url = URL(string: att.url) {
                                        UIApplication.shared.open(url)
                                    }
                                }) {
                                    HStack(spacing: 8) {
                                        if canPreviewDoc {
                                            IosDocumentThumbnail(url: att.url, name: att.name, kind: docKind)
                                        } else {
                                            Image(systemName: documentIconName(att.type))
                                                .foregroundColor(Color.appSecondaryDarkBlue)
                                                .font(.system(size: 13))
                                        }
                                        Text(att.name)
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundColor(Color.appTextPrimary)
                                            .lineLimit(1)
                                        Spacer()
                                        if att.size > 0 {
                                            Text("\(max(1, att.size / 1024)) KB")
                                                .font(.system(size: 9.5))
                                                .foregroundColor(Color.gray)
                                        }
                                        Text(isInfected ? "⚠️ Mã độc" : (isPending ? "⏳ Đang quét" : "🛡️ Đã quét sạch"))
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundColor(isInfected ? Color(hex: "#DC2626") : (isPending ? Color(hex: "#D97706") : Color(hex: "#059669")))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1.5)
                                            .background(isInfected ? Color(hex: "#FEE2E2") : (isPending ? Color(hex: "#FEF3C7") : Color(hex: "#ECFDF5")))
                                            .cornerRadius(4)
                                        if !isInfected {
                                            Image(systemName: "arrow.down.circle")
                                                .font(.system(size: 12))
                                                .foregroundColor(Color.appPrimaryPink)
                                        }
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(isInfected ? Color(hex: "#FEF2F2") : Color.appSurfaceVariant)
                                    .cornerRadius(6)
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(isInfected ? Color(hex: "#FCA5A5") : Color.appCardBorder, lineWidth: 1))
                                }
                                .disabled(isInfected)
                            }
                        }
                    }
                }
                .padding(8)
                .background(Color.appSurfaceVariant.opacity(0.5))
                .cornerRadius(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.appCardBorder, lineWidth: 1))
                .padding(.top, 2)
            }

        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.appSurface)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.appCardBorder, lineWidth: 1))
    }

    // MARK: - MESSAGE BUBBLE & SYSTEM EVENT PILL (ĐỒNG NHẤT 1:1 ANDROID, WEB & DESKTOP)
    @ViewBuilder
    private func messageBubbleView(_ msg: SupportMessage) -> some View {
        if msg.messageType.uppercased() == "CALL_LOG" {
            callLogBubbleView(msg)
        } else {
        let isEmailReplyMsg = msg.id.hasPrefix("msg_em_") || msg.senderName.contains("(Email)") || msg.senderName.contains("qua Email)")
        let isSystem = msg.attachments.isEmpty && (msg.isSystemMessage || (
            !isEmailReplyMsg && (
                msg.senderEmail.lowercased() == "system" ||
                msg.senderEmail.lowercased().starts(with: "system") ||
                msg.senderEmail.lowercased().contains("system@") ||
                msg.senderName.contains("Hệ thống") ||
                msg.senderName.contains("Hệ Thống") ||
                msg.senderName.contains("🤖") ||
                isSystemSupportMessage(msg.text)
            )
        ))

        if isSystem {
            systemEventPillView(
                text: msg.text,
                time: msg.timestamp > 0 ? formatMessageTime(msg.timestamp) : ""
            )
        } else {
            let isMine = msg.senderEmail.lowercased() == myEmail
            let senderEmailLow = msg.senderEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let senderUser = viewModel.lookupStaff(email: senderEmailLow)
            let senderRoleUpper = (senderUser?.role ?? (isMine ? viewModel.user.role : "")).trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let senderDeptUpper = (senderUser?.departmentId ?? (isMine ? viewModel.user.departmentId : "")).trimmingCharacters(in: .whitespacesAndNewlines).uppercased()

            let senderNameLow = msg.senderName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let rawCleanName: String = {
                if let re = EmailSplitterRegexCache.roleSuffixRegex {
                    let ns = msg.senderName as NSString
                    return re.stringByReplacingMatches(in: msg.senderName, range: NSRange(location: 0, length: ns.length), withTemplate: "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                }
                return msg.senderName.trimmingCharacters(in: .whitespacesAndNewlines)
            }()

            let genericAdminSet: Set<String> = ["admin", "admin sgcoop", "ban quản trị", "quản trị viên", "quản trị hệ thống", "administrator"]
            let isGenericName: (String?) -> Bool = { val in
                let low = (val ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return low.isEmpty || genericAdminSet.contains(low) || low == "user" || low == "system" || low == "hệ thống"
            }

            // 5 vai trò & bảng màu thống nhất 100% Web / Desktop / Android / iOS
            let isMsgAdmin =
                ["ADMIN", "SUPER_ADMIN", "QUANTRI", "QUAN_TRI"].contains(senderRoleUpper) ||
                senderEmailLow.contains("admin") ||
                genericAdminSet.contains(rawCleanName.lowercased())

            let isExplicitHelpDesk = !isMsgAdmin && (
                senderRoleUpper.contains("HELPDESK") ||
                senderDeptUpper.contains("HELPDESK") ||
                senderEmailLow.contains("helpdesk") ||
                rawCleanName.lowercased().contains("helpdesk") ||
                msg.text.contains("[Điều phối]")
            )

            let isMsgSpecialist = !isMsgAdmin && !isExplicitHelpDesk && (
                ["CHUYENVIEN", "SPECIALIST", "CHUYÊN VIÊN", "CHUYEN_VIEN"].contains(senderRoleUpper) ||
                senderRoleUpper.contains("CHUYENVIEN") || senderRoleUpper.contains("SPECIALIST") ||
                senderDeptUpper.contains("NGHIỆP VỤ") || senderDeptUpper.contains("NGHIEP VU") ||
                senderDeptUpper.contains("ỨNG DỤNG") || senderDeptUpper.contains("UNG DUNG") ||
                senderNameLow.contains("chuyên viên") ||
                (currentTicket.isSpecialistAssigned && (
                    currentTicket.assignedGroupEmails.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == senderEmailLow }) ||
                    senderEmailLow == currentTicket.assignedToEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                ))
            )

            let isMsgTech = !isMsgAdmin && !isExplicitHelpDesk && !isMsgSpecialist && (
                ["KYTHUAT", "TECHNICIAN", "KTV", "KY_THUAT", "TECH"].contains(senderRoleUpper) ||
                senderRoleUpper.contains("KYTHUAT") || senderRoleUpper.contains("TECHNICIAN") ||
                senderNameLow.contains("(ktv") || senderNameLow.contains("kỹ thuật viên") ||
                senderEmailLow.hasPrefix("ktv.") || senderEmailLow.contains("ktv@") ||
                (!currentTicket.assignedToEmail.isEmpty && senderEmailLow == currentTicket.assignedToEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) ||
                (!currentTicket.assignedTo.isEmpty && senderEmailLow == currentTicket.assignedTo.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
            )

            let isMsgHelpDesk = isExplicitHelpDesk || (!isMsgAdmin && !isMsgSpecialist && !isMsgTech && msg.isAdminReply)

            let senderTextColor: Color = {
                if isMsgAdmin { return Color(hex: "#DC2626") }
                if isMsgHelpDesk { return Color(hex: "#9333EA") }
                if isMsgSpecialist { return Color(hex: "#D97706") }
                if isMsgTech { return Color(hex: "#16A34A") }
                return Color(hex: "#1D4ED8")
            }()

            let resolvedBaseName: String? = {
                if let uName = senderUser?.fullName, !isGenericName(uName) { return uName.trimmingCharacters(in: .whitespacesAndNewlines) }
                if !isGenericName(rawCleanName) && rawCleanName.lowercased() != senderEmailLow.components(separatedBy: "@").first { return rawCleanName }
                if isMine && !isGenericName(viewModel.user.fullName) { return viewModel.user.fullName.trimmingCharacters(in: .whitespacesAndNewlines) }
                return nil
            }()

            let isExactPrimaryAssignee = !senderEmailLow.isEmpty && (
                (!currentTicket.assignedToEmail.isEmpty && senderEmailLow == currentTicket.assignedToEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) ||
                (!currentTicket.assignedTo.isEmpty && senderEmailLow == currentTicket.assignedTo.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
            )
            let displayName: String = resolvedBaseName
                ?? (isMsgAdmin ? "Admin"
                    : isMsgHelpDesk ? "HelpDesk"
                    : isMsgSpecialist ? (isExactPrimaryAssignee && !isGenericName(currentTicket.assignedToName) ? currentTicket.assignedToName : "Chuyên viên")
                    : isMsgTech ? (isExactPrimaryAssignee && !isGenericName(currentTicket.assignedToName) ? currentTicket.assignedToName : "Kỹ thuật viên")
                    : (senderEmailLow.components(separatedBy: "@").first?.capitalized ?? "Người dùng"))

            let resolvedAvatarStr = !msg.avatarUrl.isEmpty ? msg.avatarUrl : (senderUser?.avatarUrl ?? "")
            // Phân vai Trái / Phải đồng bộ 100% Web: Nếu người xem là IT/Admin/HelpDesk/KTV/Chuyên viên -> IT bên phải, Người yêu cầu bên trái; nếu người xem là Người dùng thường -> chính mình bên phải, IT bên trái
            let isViewerSupportSide = viewModel.user.isAdmin || viewModel.user.isSuperAdmin || viewModel.user.isHelpDesk || viewModel.user.isTechnician || viewModel.user.isSpecialist || viewModel.user.isManager
            let isRightSide = isViewerSupportSide
                ? (isMine || isMsgAdmin || isMsgHelpDesk || isMsgSpecialist || isMsgTech)
                : isMine

            HStack {
                if isRightSide { Spacer(minLength: 48) }

                VStack(alignment: isRightSide ? .trailing : .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        ZStack {
                            Circle()
                                .fill(Color.white)
                                .frame(width: 20, height: 20)
                                .overlay(Circle().stroke(senderTextColor.opacity(0.45), lineWidth: 0.75))

                            if !resolvedAvatarStr.isEmpty, let avUrl = URL(string: resolvedAvatarStr) {
                                AsyncImage(url: avUrl) { phase in
                                    switch phase {
                                    case .success(let img):
                                        img.resizable()
                                            .scaledToFill()
                                            .frame(width: 20, height: 20)
                                            .clipShape(Circle())
                                    default:
                                        Image("default_user_logo")
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 20, height: 20)
                                            .background(Color.white)
                                            .clipShape(Circle())
                                    }
                                }
                            } else {
                                Image("default_user_logo")
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 20, height: 20)
                                    .background(Color.white)
                                    .clipShape(Circle())
                            }
                        }
                        Text(displayName)
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundColor(senderTextColor)
                    }

                    TicketMessageBubbleContentView(text: msg.text, isMine: isMine, isSupportRight: isRightSide && !isMine)

                    if msg.timestamp > 0 {
                        Text(formatMessageTime(msg.timestamp))
                            .font(.system(size: 9.5))
                            .foregroundColor(Color.gray)
                    }

                    // Hiển thị trực tiếp thumbnail ảnh hiện trường / ảnh đính kèm & tệp tin ngay dưới tin nhắn giống Zalo
                    if !msg.attachments.isEmpty {
                        let validAtts = msg.attachments.filter { !$0.url.isEmpty && !currentTicket.isSignatureUrl($0.url, fileName: $0.name) }
                        let isImgAtt: (AttachmentItem) -> Bool = { att in
                            let t = att.type.lowercased()
                            let n = att.name.lowercased()
                            let u = (att.url.components(separatedBy: "?").first ?? att.url).lowercased()
                            return t == "image" || [".png", ".jpg", ".jpeg", ".webp", ".bmp", ".gif"].contains(where: { n.hasSuffix($0) || u.hasSuffix($0) })
                        }
                        let imgAtts = validAtts.filter(isImgAtt)
                        let fileAtts = validAtts.filter { !isImgAtt($0) }

                        if !imgAtts.isEmpty {
                            if imgAtts.count == 1, let singleImg = imgAtts.first, let url = URL(string: singleImg.url) {
                                Button(action: { selectedPreviewImageUrl = singleImg.url }) {
                                    AsyncImage(url: url) { phase in
                                        switch phase {
                                        case .empty:
                                            Rectangle().fill(Color.gray.opacity(0.18)).frame(width: 190, height: 145)
                                        case .success(let image):
                                            image.resizable().scaledToFill().frame(width: 190, height: 145).clipped()
                                        case .failure:
                                            Image(systemName: "photo").frame(width: 190, height: 145).background(Color.gray.opacity(0.1))
                                        @unknown default:
                                            EmptyView()
                                        }
                                    }
                                    .cornerRadius(10)
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: "#CBD5E1"), lineWidth: 1))
                                }
                                .buttonStyle(PlainButtonStyle())
                            } else {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 6) {
                                        ForEach(imgAtts) { att in
                                            if let url = URL(string: att.url) {
                                                Button(action: { selectedPreviewImageUrl = att.url }) {
                                                    AsyncImage(url: url) { phase in
                                                        switch phase {
                                                        case .empty:
                                                            Rectangle().fill(Color.gray.opacity(0.18)).frame(width: 86, height: 86)
                                                        case .success(let image):
                                                            image.resizable().scaledToFill().frame(width: 86, height: 86).clipped()
                                                        case .failure:
                                                            Image(systemName: "photo").frame(width: 86, height: 86).background(Color.gray.opacity(0.1))
                                                        @unknown default:
                                                            EmptyView()
                                                        }
                                                    }
                                                    .cornerRadius(8)
                                                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#CBD5E1"), lineWidth: 1))
                                                }
                                                .buttonStyle(PlainButtonStyle())
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        if !fileAtts.isEmpty {
                            VStack(alignment: isRightSide ? .trailing : .leading, spacing: 4) {
                                ForEach(fileAtts) { att in
                                    let scanUp = att.scanStatus.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                                    let isInfected = scanUp == "INFECTED"
                                    let docKind = iosDetectDocKind(url: att.url, name: att.name)
                                    let canPreviewDoc = !isInfected && docKind != "other" && !att.url.isEmpty
                                    Button(action: {
                                        guard !isInfected else { return }
                                        if canPreviewDoc {
                                            activeFullScreen = .previewDoc(PreviewDocTarget(url: att.url, name: att.name))
                                        } else if let url = URL(string: att.url) {
                                            UIApplication.shared.open(url)
                                        }
                                    }) {
                                        HStack(spacing: 6) {
                                            Image(systemName: documentIconName(att.type))
                                                .font(.system(size: 12))
                                                .foregroundColor(Color(hex: "#1D4ED8"))
                                            Text(att.name)
                                                .font(.system(size: 11.5, weight: .semibold))
                                                .foregroundColor(Color(hex: "#1D4ED8"))
                                                .lineLimit(1)
                                        }
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(Color(hex: "#EFF6FF"))
                                        .cornerRadius(7)
                                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(hex: "#BFDBFE"), lineWidth: 0.75))
                                    }
                                    .buttonStyle(PlainButtonStyle())
                                }
                            }
                        }
                    }
                }

                if !isRightSide { Spacer(minLength: 48) }
            }
        }
        }
    }

    @ViewBuilder
    private func callLogBubbleView(_ msg: SupportMessage) -> some View {
        let me = myEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cEmail = (msg.callerEmail.isEmpty ? msg.senderEmail : msg.callerEmail).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let tEmail = msg.calleeEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cName = (msg.callerName.isEmpty ? (msg.senderName.isEmpty ? "Người gọi" : msg.senderName) : msg.callerName).trimmingCharacters(in: .whitespacesAndNewlines)
        let tName = (msg.calleeName.isEmpty ? "Người nhận" : msg.calleeName).trimmingCharacters(in: .whitespacesAndNewlines)
        let cStatus = msg.callStatus.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let durSec = msg.durationSeconds
        let isMissed = cStatus == "MISSED" || cStatus == "REJECTED" || cStatus == "CANCELLED" || durSec <= 0
        let isMeCaller = !me.isEmpty && cEmail == me
        let isMeCallee = !me.isEmpty && tEmail == me
        let isThirdParty = !isMeCaller && !isMeCallee

        let callTitle: String = {
            if isMeCaller && isMissed {
                if cStatus == "REJECTED" { return "Người nhận từ chối" }
                if cStatus == "CANCELLED" { return "Đã hủy cuộc gọi" }
                return "Cuộc gọi đi bị nhỡ"
            }
            if isMeCaller { return "Cuộc gọi thoại đi" }
            if isMeCallee && isMissed {
                if cStatus == "REJECTED" { return "Bạn đã từ chối cuộc gọi" }
                if cStatus == "CANCELLED" { return "Cuộc gọi nhỡ" }
                return "Bạn bị nhỡ"
            }
            if isMeCallee { return "Cuộc gọi thoại đến" }
            if isMissed {
                if cStatus == "REJECTED" { return "Cuộc gọi bị từ chối" }
                if cStatus == "CANCELLED" { return "Cuộc gọi đã hủy" }
                return "Cuộc gọi nhỡ"
            }
            return "Cuộc gọi thoại"
        }()

        let durText: String = {
            if isMissed { return "Cuộc gọi thoại" }
            let h = durSec / 3600
            let m = (durSec % 3600) / 60
            let s = durSec % 60
            if h > 0 { return m > 0 ? "\(h) giờ \(m) phút" : "\(h) giờ" }
            if m > 0 { return s > 0 ? "\(m) phút \(s) giây" : "\(m) phút" }
            return "\(s) giây"
        }()

        let isAdminId: (String, String, String) -> Bool = { em, rl, nm in
            em.contains("admin@") || rl.uppercased().contains("ADMIN") || nm.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "admin"
        }
        let (rawCbEmail, rawCbName, _): (String, String, String) = {
            if isMeCaller { return (tEmail, tName, msg.calleeRole) }
            if isMeCallee { return (cEmail, cName, msg.callerRole) }
            let calleeQueue = ["helpdesk", "hotline", "support", "admin"].contains(tEmail) || msg.isSmartQueue
            if calleeQueue && !cEmail.isEmpty { return (cEmail, cName, msg.callerRole) }
            if !tEmail.isEmpty && !calleeQueue { return (tEmail, tName, msg.calleeRole) }
            if !cEmail.isEmpty { return (cEmail, cName, msg.callerRole) }
            return ("", "", "")
        }()
        let cbEmail = rawCbEmail
        let cbName = rawCbName
        let canCallBack = !isClosed && (!cbEmail.isEmpty || msg.isSmartQueue)
        let timeStr = msg.timestamp > 0 ? formatMessageTime(msg.timestamp) : ""

        HStack {
            if isMeCaller { Spacer(minLength: 40) }
            VStack(alignment: isMeCaller ? .trailing : .leading, spacing: 4) {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 6) {
                        if msg.isInternal {
                            Text("🔒 Nội bộ IT")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(Color(hex: "#92400E"))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color(hex: "#FFFBEB"))
                                .cornerRadius(999)
                                .overlay(RoundedRectangle(cornerRadius: 999).stroke(Color(hex: "#FDE68A"), lineWidth: 1))
                        }

                        Text(callTitle)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(isMissed ? Color(hex: "#B91C1C") : Color(hex: "#0F172A"))

                        HStack(spacing: 6) {
                            Image(systemName: isMissed ? "phone.down.fill" : (isMeCaller ? "phone.arrow.up.right" : (isMeCallee ? "phone.arrow.down.left" : "phone.fill")))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(isMissed ? Color(hex: "#DC2626") : Color(hex: "#16A34A"))
                            Text(durText)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(Color(hex: "#475569"))
                        }

                        Text(isMeCaller ? "Tới: \(tName)" : (isMeCallee ? "Từ: \(cName)" : "\(cName) → \(tName)"))
                            .font(.system(size: 11))
                            .foregroundColor(Color(hex: "#94A3B8"))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)

                    if canCallBack {
                        Divider().padding(.horizontal, 12)
                        Button(action: {
                            WebRtcCallManager.shared.companyId = viewModel.companyId
                            WebRtcCallManager.shared.idToken = viewModel.idToken
                            let isQueueTargetCb = ["helpdesk", "hotline", "support", "admin"].contains(cbEmail)
                            if isQueueTargetCb || (msg.isSmartQueue && isMeCaller) {
                                let groupCb = cbEmail == "admin" ? "ADMIN" : (cbEmail == "helpdesk" ? "HELPDESK" : "ALL")
                                WebRtcCallManager.shared.startSmartQueueCall(
                                    companyId: viewModel.companyId,
                                    callerEmail: viewModel.user.email,
                                    callerName: viewModel.user.fullName,
                                    callerRole: viewModel.user.role,
                                    ticketId: currentTicket.id,
                                    targetGroup: groupCb
                                )
                            } else if !cbEmail.isEmpty {
                                WebRtcCallManager.shared.startCall(
                                    targetEmail: cbEmail,
                                    targetName: cbName,
                                    callerName: viewModel.user.fullName,
                                    callerEmail: viewModel.user.email,
                                    callerRole: viewModel.user.role,
                                    ticketId: currentTicket.id
                                )
                            }
                            activeFullScreen = .callView
                        }) {
                            Text("Gọi lại")
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundColor(Color(hex: "#1D6CE0"))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }
                .frame(minWidth: 195, maxWidth: 255, alignment: .leading)
                .background(Color.appSurface)
                .cornerRadius(14)
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.appCardBorder, lineWidth: 1))
                .shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)

                if !timeStr.isEmpty {
                    Text(timeStr)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(Color.appTextSecondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.appSurfaceVariant)
                        .cornerRadius(999)
                }
            }
            if !isMeCaller { Spacer(minLength: 40) }
        }
    }

    private func isSystemSupportMessage(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.hasPrefix("🔄") ||
               t.hasPrefix("🛠️") ||
               (t.hasPrefix("✅") && (t.localizedCaseInsensitiveContains("nghiệm thu") || t.localizedCaseInsensitiveContains("đóng") || t.localizedCaseInsensitiveContains("hoàn tất") || t.localizedCaseInsensitiveContains("hoàn thành") || t.localizedCaseInsensitiveContains("tiếp nhận"))) ||
               t.hasPrefix("💻") ||
               (t.hasPrefix("⭐") && (t.localizedCaseInsensitiveContains("đánh giá") || t.localizedCaseInsensitiveContains("sao") || t.contains("★") || t.localizedCaseInsensitiveContains("xử lý xong"))) ||
               t.hasPrefix("👥") ||
               t.hasPrefix("❌") ||
               t.hasPrefix("🛑") ||
               t.hasPrefix("⚠️") ||
               t.hasPrefix("🚫") ||
               t.hasPrefix("💡") ||
               t.hasPrefix("🛵") ||
               t.hasPrefix("📍") ||
               t.hasPrefix("🤖") ||
               t.hasPrefix("✉️") ||
               t.hasPrefix("📢") ||
               t.hasPrefix("🔔") ||
               t.hasPrefix("🚨") ||
               t.hasPrefix("ℹ️") ||
               t.hasPrefix("⚡") ||
               t.hasPrefix("📌") ||
               t.hasPrefix("[Hệ thống]") ||
               t.contains("[Hệ thống") ||
               t.contains("[Điều phối") ||
               t.contains("Điều phối:") ||
               t.contains("tiếp nhận điều phối") ||
               t.contains("Xử lý từ xa") ||
               t.contains("[Đổi phương án]") ||
               t.contains("đến hiện trường") ||
               t.contains("đến điểm onsite") ||
               t.localizedCaseInsensitiveContains("đã bắt đầu di chuyển tới điểm hỗ trợ") ||
               t.localizedCaseInsensitiveContains("đã đến điểm hỗ trợ an toàn") ||
               t.contains("báo cáo đã xử lý xong") ||
               t.contains("KTV báo xong") ||
               t.contains("Chuyên viên báo xong") ||
               t.contains("tự xử lý xong") ||
               t.contains("đánh giá chất lượng") ||
               t.contains("mở lại sự cố")
    }

    private func systemEventColors(for text: String) -> (textColor: Color, bgColor: Color, borderColor: Color) {
        let t = text.lowercased()
        if t.contains("🔄") || t.contains("điều phối") {
            // Đồng nhất 1:1 Web & Desktop (Image 1): Vàng nhạt / Amber
            return (Color(hex: "#B45309"), Color(hex: "#FEFCE8"), Color(hex: "#FEF08A"))
        } else if t.contains("💻") || t.contains("xử lý từ xa") || t.contains("đổi phương án") {
            // Đồng nhất 1:1 Web & Desktop (Image 1): Xanh dương nhạt
            return (Color(hex: "#1D4ED8"), Color(hex: "#EFF6FF"), Color(hex: "#BFDBFE"))
        } else if t.contains("tiếp nhận điều phối") || t.contains("đã tiếp nhận") {
            // Đồng nhất 1:1 Web & Desktop (Image 1): Xanh lá tiếp nhận
            return (Color(hex: "#15803D"), Color(hex: "#F0FDF4"), Color(hex: "#BBF7D0"))
        } else if t.contains("🛠️") || t.contains("xử lý xong") || t.contains("hoàn thành") {
            // Xanh lá hoàn thành
            return (Color(hex: "#16A34A"), Color(hex: "#F0FDF4"), Color(hex: "#DCFCE7"))
        } else if t.contains("👥") || t.contains("điều động thêm") {
            // Tím điều động thêm
            return (Color(hex: "#7C3AED"), Color(hex: "#FAF5FF"), Color(hex: "#DDD6FE"))
        } else if t.contains("❌") || t.contains("rút điều động") || t.contains("🛑") || t.contains("⚠️") || t.contains("🚫") || t.contains("từ chối") {
            // Đỏ cảnh báo / từ chối
            return (Color(hex: "#DC2626"), Color(hex: "#FEF2F2"), Color(hex: "#FEE2E2"))
        } else if t.contains("⭐") || t.contains("💡") || t.contains("đánh giá") {
            // Vàng hổ phách đánh giá
            return (Color(hex: "#D97706"), Color(hex: "#FFFBEB"), Color(hex: "#FEF3C7"))
        } else if t.contains("🛵") || t.contains("📍") || t.contains("hiện trường") || t.contains("điểm onsite") || t.contains("di chuyển") {
            // Xanh da trời di chuyển
            return (Color(hex: "#0284C7"), Color(hex: "#F0F9FF"), Color(hex: "#E0F2FE"))
        } else {
            // Xám mặc định
            return (Color(hex: "#64748B"), Color(hex: "#F8FAFC"), Color(hex: "#E2E8F0"))
        }
    }

    static func formatClusterOrTeamName(_ raw: String, region: String = "") -> String {
        let c = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let cleanReg = region.trimmingCharacters(in: .whitespacesAndNewlines)
        if c.isEmpty && cleanReg.isEmpty { return "" }
        if c == "TO_HA_TANG_BAO_MAT" || c.contains("HA_TANG") { return "Tổ Hạ tầng mạng & Bảo mật" }
        if c == "TO_KY_THUAT_UNG_DUNG" || c.contains("KY_THUAT_UNG_DUNG") { return "Tổ Kỹ thuật ứng dụng" }
        if c == "TO_PHAN_TICH_NGHIEP_VU" || c.contains("PHAN_TICH_NGHIEP_VU") { return "Tổ Phân tích nghiệp vụ" }
        if c == "TO_NEN_TANG_DU_LIEU" || c.contains("NEN_TANG_DU_LIEU") { return "Tổ Nền tảng dữ liệu" }
        if c == "TO_RND_CONG_NGHE" || c.contains("RND_CONG_NGHE") { return "Tổ Nghiên cứu & PT Công nghệ" }
        if c == "HELPDESK" { return "Phòng Helpdesk" }
        if c == "ITTT" { return "IT Tập trung" }
        if c == "PCNTT" { return "Phòng CNTT & CĐS" }
        if c == "PNV" { return "Phòng Nghiệp Vụ" }
        if c == "QLTB" { return "Phòng Quản lý thiết bị" }
        var base = ""
        if c == "MIENTAY" || c == "MIENTAY_1" || c == "KV_MIENTAY_1" || c.contains("MIEN TAY") || c.contains("MIỀN TÂY") {
            base = "Cụm Miền Tây"
        } else if c == "BACMIENTRUNG" || c == "MIENBAC" || c == "MIEN_BAC" {
            base = "Cụm Bắc Miền Trung và Miền Bắc"
        } else if c == "MIENTRUNG" || c == "MIEN_TRUNG" {
            base = "Cụm Miền Trung và Tây Nguyên"
        } else if c == "MIENDONG" || c == "MIEN_DONG" {
            base = "Cụm Miền Đông"
        } else if c == "HCM_BD" || c == "HCM_BINHDUONG" {
            base = "Cụm HCM - Bình Dương"
        } else if c == "CLUSTER_QUEUE_HO" || c == "HO" {
            base = "Cụm HO (Văn Phòng Liên Hiệp)"
        } else if c == "CLUSTER_LEADERS_NETCAM" {
            base = "3 Trưởng cụm (Network / Camera)"
        } else if c == "HCM_1" || c == "HCM1" {
            base = "Cụm HCM 1"
        } else if c == "HCM_2" || c == "HCM2" {
            base = "Cụm HCM 2"
        } else if c == "HCM_3" || c == "HCM3" {
            base = "Cụm HCM 3"
        } else if c.hasPrefix("CỤM") || c.hasPrefix("CUM") {
            base = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        } else if !c.isEmpty {
            base = "Cụm \(raw.trimmingCharacters(in: .whitespacesAndNewlines))"
        }
        if cleanReg.isEmpty { return base }
        if base.isEmpty { return cleanReg }
        if cleanReg.localizedCaseInsensitiveContains(base) { return cleanReg }
        if base.localizedCaseInsensitiveContains(cleanReg) { return base }
        return "\(base) (\(cleanReg))"
    }

    private func humanizeCodesInText(_ text: String) -> String {
        var s = text
        let pairs: [(String, String)] = [
            ("Cụm BACMIENTRUNG", "Cụm Bắc Miền Trung và Miền Bắc"),
            ("Cụm MIENTRUNG", "Cụm Miền Trung và Tây Nguyên"),
            ("Cụm MIENTAY_1", "Cụm Miền Tây"),
            ("Cụm MIENTAY", "Cụm Miền Tây"),
            ("Cụm MIENDONG", "Cụm Miền Đông"),
            ("Cụm MIENBAC", "Cụm Bắc Miền Trung và Miền Bắc"),
            ("Cụm HCM_BD", "Cụm HCM - Bình Dương"),
            ("Cụm HCM_1", "Cụm HCM 1"),
            ("Cụm HCM_2", "Cụm HCM 2"),
            ("Cụm HCM_3", "Cụm HCM 3"),
            ("TO_HA_TANG_BAO_MAT", "Tổ Hạ tầng mạng & Bảo mật"),
            ("TO_KY_THUAT_UNG_DUNG", "Tổ Kỹ thuật ứng dụng"),
            ("TO_PHAN_TICH_NGHIEP_VU", "Tổ Phân tích nghiệp vụ"),
            ("TO_NEN_TANG_DU_LIEU", "Tổ Nền tảng dữ liệu"),
            ("TO_RND_CONG_NGHE", "Tổ Nghiên cứu & PT Công nghệ")
        ]
        for (from, to) in pairs {
            s = s.replacingOccurrences(of: from, with: to, options: .caseInsensitive)
        }
        s = s.replacingOccurrences(of: #"(Cụm [^,()]+),\s*Khu vực\s+(\1[^)]*)"#, with: "$2", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: #"Khu vực\s+(Cụm )"#, with: "$1", options: [.regularExpression, .caseInsensitive])
        return s
    }

    private func systemEventPillView(text: String, time: String) -> some View {
        let displayText = humanizeCodesInText(text)
        let colors = systemEventColors(for: displayText)

        return HStack {
            Spacer(minLength: 8)
            HStack(alignment: .center, spacing: 6) {
                Text(displayText)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(colors.textColor)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                if !time.isEmpty {
                    Text(time)
                        .font(.system(size: 10))
                        .foregroundColor(Color(hex: "#94A3B8"))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(colors.bgColor)
            .cornerRadius(16)
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(colors.borderColor, lineWidth: 1)
            )
            Spacer(minLength: 8)
        }
        .padding(.vertical, 3)
    }

    // MARK: - CHAT INPUT BAR (ĐỦ TÍNH NĂNG ĐÍNH KÈM FILE NHƯ ANDROID)
    private var chatInputBar: some View {
        VStack(spacing: 0) {
            // Hàng xem trước tệp đính kèm đang chờ gửi
            if !pendingAttachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(pendingAttachments) { att in
                            ZStack(alignment: .topTrailing) {
                                // Preview thumbnail / icon tệp
                                if att.type == "image", let uiImg = UIImage(data: att.data) {
                                    Image(uiImage: uiImg)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 64, height: 64)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                } else {
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(Color(hex: "#F1F5F9"))
                                        .frame(width: 64, height: 64)
                                        .overlay(
                                            VStack(spacing: 4) {
                                                Image(systemName: "doc.fill")
                                                    .foregroundColor(Color.appPrimaryPink)
                                                Text(att.fileName.components(separatedBy: ".").last?.uppercased() ?? "FILE")
                                                    .font(.system(size: 9, weight: .bold))
                                                    .foregroundColor(Color(hex: "#64748B"))
                                            }
                                        )
                                }
                                // Nút xóa attachment
                                Button(action: {
                                    pendingAttachments.removeAll { $0.id == att.id }
                                }) {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 16))
                                        .foregroundColor(Color(hex: "#64748B"))
                                        .background(Color.white.clipShape(Circle()))
                                }
                                .offset(x: 4, y: -4)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                }
                .background(Color.appSurfaceVariant)

                // Thông tin dung lượng
                HStack {
                    Image(systemName: "paperclip")
                        .font(.system(size: 11))
                        .foregroundColor(Color.appPrimaryPink)
                    Text("Tệp chờ gửi (\(pendingAttachments.count)/5 – Tối đa 10MB/tệp)")
                        .font(.system(size: 10.5))
                        .foregroundColor(Color(hex: "#64748B"))
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 4)
            }

            if currentTicket.source.uppercased() == "EMAIL" || currentTicket.externalSenderId.contains("@") {
                let targetMail = !currentTicket.externalSenderId.isEmpty ? currentTicket.externalSenderId : (!currentTicket.creatorEmail.isEmpty ? currentTicket.creatorEmail : "người yêu cầu")
                HStack(spacing: 6) {
                    Image(systemName: "envelope.fill")
                        .font(.system(size: 11))
                        .foregroundColor(Color(hex: "0284C7"))
                    Text("Phản hồi Email hai chiều: Tin nhắn sẽ tự động gửi Email về \(targetMail).")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Color(hex: "075985"))
                        .lineLimit(2)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color(hex: "F0F9FF"))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "BAE6FD"), lineWidth: 1))
                .cornerRadius(8)
                .padding(.bottom, 4)
            }

            // Thanh nhập liệu chính (tách thành View con độc lập để gõ chữ KHÔNG bao giờ re-render toàn bộ danh sách tin nhắn!)
            IsolatedChatInputRowView(
                hasPendingAttachments: !pendingAttachments.isEmpty,
                isAttachmentFull: pendingAttachments.count >= 5,
                isSending: viewModel.isSendingMessage || isUploadingAttachments,
                onPickImage: { activeSheet = .imagePicker },
                onPickDocument: { activeSheet = .documentPicker },
                onSend: { textToSend in
                    Task { await sendMessageWithAttachments(text: textToSend) }
                }
            )
        }
        .background(Color.appSurface)
        .overlay(Rectangle().frame(height: 1).foregroundColor(Color.appCardBorder), alignment: .top)
        .alert(isPresented: Binding(
            get: { attachmentAlertMessage != nil },
            set: { if !$0 { attachmentAlertMessage = nil } }
        )) {
            Alert(
                title: Text("Lỗi tệp đính kèm"),
                message: Text(attachmentAlertMessage ?? ""),
                dismissButton: .default(Text("Đóng"))
            )
        }
    }

    // MARK: - GỬI TIN NHẮN KÈM FILE (ĐỒNG BỘ Android AdminSupportChatScreen.kt sendMessageWithAttachments)
    private func sendMessageWithAttachments(text rawText: String) async {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !pendingAttachments.isEmpty else { return }

        isUploadingAttachments = !pendingAttachments.isEmpty
        var uploadedUrls: [String] = []

        let totalPending = pendingAttachments.count
        var failedCount = 0
        // Upload từng attachment lên máy chủ nội bộ QLTB Server
        let compId = currentTicket.companyId.isEmpty ? viewModel.companyId : currentTicket.companyId
        for att in pendingAttachments {
            let mime = FirebaseStorageService.resolveMimeType(fileName: att.fileName, customMime: att.type)
            let safeName = att.fileName.isEmpty ? "chat_\(Int(Date().timeIntervalSince1970)).\(att.type == "image" ? "jpg" : "dat")" : att.fileName
            if let url = await FirebaseStorageService.uploadTicketAttachment(
                data: att.data,
                companyId: compId,
                ticketId: currentTicket.id,
                fileName: safeName,
                mimeType: mime,
                idToken: viewModel.idToken
            ) {
                uploadedUrls.append(url)
            } else {
                failedCount += 1
            }
        }

        isUploadingAttachments = false
        if totalPending > 0 && uploadedUrls.isEmpty && text.isEmpty {
            attachmentAlertMessage = "Không thể tải tệp đính kèm lên máy chủ. Vui lòng kiểm tra kết nối mạng và thử lại."
            return
        }
        if failedCount > 0 {
            attachmentAlertMessage = "Có \(failedCount)/\(totalPending) tệp đính kèm tải lên thất bại."
        }
        isInternalNote = false
        pendingAttachments = []

        // Gửi tin nhắn kèm danh sách URL ảnh đính kèm
        viewModel.sendMessage(
            ticketId: currentTicket.id,
            text: text,
            isInternal: false,
            attachmentUrls: uploadedUrls
        )
    }

    // MARK: - THÊM FILE TỪ DOCUMENT PICKER (Đọc dữ liệu ngoài Main Thread để không đóng băng UI)
    private func addAttachmentFromUrl(_ url: URL) async {
        let maxBytes: Int64 = 10 * 1024 * 1024 // 10MB
        let data: Data? = await Task.detached(priority: .userInitiated) {
            guard url.startAccessingSecurityScopedResource() else { return nil }
            defer { url.stopAccessingSecurityScopedResource() }
            return try? Data(contentsOf: url)
        }.value
        guard let data = data else { return }
        guard data.count <= maxBytes else {
            attachmentAlertMessage = "Tệp \(url.lastPathComponent) vượt quá 10MB"
            return
        }

        let ext = url.pathExtension.lowercased()
        let type = ["png", "jpg", "jpeg", "webp", "bmp"].contains(ext) ? "image" : "file"
        let att = ChatPendingAttachment(data: data, fileName: url.lastPathComponent, fileSize: Int64(data.count), type: type)

        if pendingAttachments.count < 5 {
            pendingAttachments.append(att)
        } else {
            attachmentAlertMessage = "Tối đa 5 tệp mỗi lần gửi"
        }
    }

    private static let hhMmFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let defaultTimestampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "vi_VN")
        f.dateFormat = "dd/MM HH:mm"
        return f
    }()

    private func formatTimestamp(_ ms: Int64, format: String = "dd/MM HH:mm") -> String {
        guard ms > 0 else { return "" }
        let date = Date(timeIntervalSince1970: Double(ms) / 1000.0)
        if format == "dd/MM HH:mm" {
            return Self.defaultTimestampFormatter.string(from: date)
        }
        if format == "HH:mm" {
            return Self.hhMmFormatter.string(from: date)
        }
        let df = DateFormatter()
        df.locale = Locale(identifier: "vi_VN")
        df.dateFormat = format
        return df.string(from: date)
    }

    private var closedTicketFooter: some View {
        let effectiveRating = currentTicket.effectiveRating
        let hasRating = effectiveRating > 0

        return VStack(spacing: 0) {
            if hasRating {
                // Đã đánh giá hoặc tự động 5 sao sau 24h → hiển thị Card đánh giá cố định ở cuối màn hình với icon ổ khoá
                let isHighRating = effectiveRating >= 3
                let containerBg = isHighRating ? Color(hex: "#F0FDF4") : Color(hex: "#FEF2F2")
                let containerBorder = isHighRating ? Color(hex: "#BBF7D0") : Color(hex: "#FECACA")
                let themeColor = isHighRating ? Color(hex: "#15803D") : Color(hex: "#B91C1C")

                VStack(alignment: .leading, spacing: 8) {
                    // Header sao & thời gian
                    HStack {
                        HStack(spacing: 5) {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(themeColor)

                            // 5 sao
                            HStack(spacing: 2) {
                                ForEach(1...5, id: \.self) { star in
                                    Image(systemName: star <= effectiveRating ? "star.fill" : "star")
                                        .font(.system(size: 14))
                                        .foregroundColor(star <= effectiveRating ? Color(hex: "#F59E0B") : Color(hex: "#CBD5E1"))
                                }
                            }

                            Text("\(effectiveRating)/5 ⭐")
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundColor(themeColor)
                        }

                        Spacer()

                        // Thời gian đánh giá hoặc hoàn tất
                        let displayTime = currentTicket.feedbackAt > 0 ? currentTicket.feedbackAt : (currentTicket.closedAt > 0 ? currentTicket.closedAt : currentTicket.lastMessageAt)
                        if displayTime > 0 {
                            Text(formatTimestamp(displayTime))
                                .font(.system(size: 11))
                                .foregroundColor(Color.gray)
                        }
                    }

                    // Nhận xét (Feedback)
                    let effectiveFb = currentTicket.effectiveFeedback
                    if !effectiveFb.isEmpty {
                        HStack(alignment: .top, spacing: 6) {
                            Text("💬 Nhận xét: \"\(effectiveFb)\"")
                                .font(.system(size: 11.5, weight: .medium))
                                .italic()
                                .foregroundColor(Color.appTextPrimary)
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.appSurfaceVariant)
                                .cornerRadius(8)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(Color.appCardBorder, lineWidth: 1)
                                )
                        }
                    }

                    // Phụ chú khóa
                    HStack(spacing: 4) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 9))
                            .foregroundColor(Color.gray.opacity(0.7))
                        Text("Đánh giá đã được ghi nhận vào hồ sơ KPI và tự động khóa.")
                            .font(.system(size: 10))
                            .foregroundColor(Color.gray.opacity(0.85))
                    }
                }
                .padding(12)
                .background(containerBg)
                .cornerRadius(12)
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(containerBorder, lineWidth: 1)
                )
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            } else {
                // Phiếu đã đóng nhưng chưa đánh giá
                if currentTicket.isSelfResolved {
                    // Người dùng tự đóng / tự xử lý xong: Đóng luôn, KHÔNG gợi ý đánh giá
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(Color(hex: "#10B981"))
                        Text("Phiếu hỗ trợ đã đóng (Người dùng tự xử lý thành công).")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(Color.appTextPrimary)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(Color.appSurfaceVariant)
                } else if !currentTicket.hasAssignee {
                    // Phiếu chưa phân công KTV/Chuyên viên: Đóng luôn, không đánh giá KTV
                    HStack(spacing: 8) {
                        Image(systemName: "lock.fill")
                            .foregroundColor(Color.gray)
                        Text("Phiếu hỗ trợ đã đóng.")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(Color.gray)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(Color.appSurfaceVariant)
                } else if isCreator {
                    // Người tạo yêu cầu và có KTV xử lý: hiển thị nút đánh giá
                    VStack(spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "star.circle.fill")
                                .foregroundColor(Color(hex: "#F59E0B"))
                                .font(.system(size: 16))
                            Text("Yêu cầu đã được đóng. Mời bạn đánh giá dịch vụ hỗ trợ:")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(Color.appTextPrimary)
                        }

                        Button(action: {
                            activeSheet = .rating
                        }) {
                            HStack(spacing: 6) {
                                Image(systemName: "star.fill")
                                    .font(.system(size: 13))
                                Text("Đánh giá ngay (⭐ 1-5 sao)")
                                    .font(.system(size: 13, weight: .bold))
                            }
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color(hex: "#10B981"))
                            .cornerRadius(8)
                        }
                    }
                    .padding(12)
                    .background(Color.appSurface)
                    .overlay(
                        Rectangle().frame(height: 1).foregroundColor(Color.appCardBorder),
                        alignment: .top
                    )
                } else {
                    // KTV / người khác xem: hiển thị chờ đánh giá
                    HStack(spacing: 6) {
                        Image(systemName: "lock.fill")
                            .foregroundColor(Color.gray)
                        Text("Phiếu đã đóng. Đang chờ người dùng đánh giá chất lượng dịch vụ.")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(Color.gray)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(Color.appSurfaceVariant)
                }
            }
        }
    }

    private var ticketRejectedBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "xmark.octagon.fill")
                .foregroundColor(Color(hex: "#DC2626"))
            Text("Yêu cầu này đã bị từ chối / không tiếp nhận")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Color(hex: "#DC2626"))
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(Color.dynamic(light: "#FEE2E2", dark: "#7F1D1D"))
    }

    // MARK: - SHEET: TỪ CHỐI PHIẾU
    private var rejectTicketSheetView: some View {
        NavigationView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Lý do từ chối yêu cầu (không phù hợp / ngoài phạm vi):")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color.appTextPrimary)

                TextEditor(text: $rejectReasonText)
                    .foregroundColor(Color.appTextPrimary)
                    .frame(height: 110)
                    .padding(8)
                    .background(Color.appSurfaceVariant)
                    .cornerRadius(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.appCardBorder, lineWidth: 1))

                if currentTicket.hasAssignee && !currentTicket.isResolvedByHandlerForClose {
                    Button(action: {
                        rejectReasonText = "KTV / Chuyên viên không tiếp nhận hoặc không bấm Hoàn thành"
                    }) {
                        Text("KTV / Chuyên viên không tiếp nhận hoặc không bấm Hoàn thành")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(Color.dynamic(light: "#B91C1C", dark: "#FCA5A5"))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.dynamic(light: "#FEE2E2", dark: "#450A0A"))
                            .cornerRadius(8)
                    }
                }

                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .foregroundColor(Color(hex: "#D97706"))
                    Text("Phiếu sẽ được đánh dấu không hợp lệ và chuyển vào tab 'Đã đóng'. Hệ thống KHÔNG tự động tính 5★ sau 24h và miễn trừ khỏi KPI.")
                        .font(.system(size: 11))
                        .foregroundColor(Color.dynamic(light: "#92400E", dark: "#FDE68A"))
                }
                .padding(10)
                .background(Color.dynamic(light: "#FEF3C7", dark: "#3B2504"))
                .cornerRadius(8)

                Button(action: {
                    let reason = rejectReasonText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Yêu cầu không phù hợp" : rejectReasonText
                    viewModel.rejectTicket(ticketId: ticket.id, reason: reason) { _ in }
                    activeSheet = nil
                }) {
                    HStack {
                        Image(systemName: "xmark.circle.fill")
                        Text("Từ chối & Đóng yêu cầu")
                            .fontWeight(.bold)
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(Color(hex: "#DC2626"))
                    .cornerRadius(10)
                }

                Spacer()
            }
            .padding(16)
            .navigationTitle("Từ chối phiếu")
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarItems(leading: Button("Hủy") { activeSheet = nil })
        }
    }

    // MARK: - SHEET: BÁO CÁO KTV HOÀN THÀNH
    private var techResolveSheetView: some View {
        NavigationView {
            Form {
                Section(header: Text("Ghi chú xử lý sự cố")) {
                    TextEditor(text: $techResolutionNote)
                        .frame(minHeight: 100)
                        .font(.system(size: 13.5))
                }
                Section(
                    header: HStack {
                        Text("Ảnh hiện trường sau xử lý (không bắt buộc)")
                        Spacer()
                        Text("\(techResolutionPhotos.count)/5")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                ) {
                    HStack(spacing: 12) {
                        if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            Button(action: { showResolveCameraPicker = true }) {
                                Label("Chụp ảnh", systemImage: "camera.fill")
                                    .font(.system(size: 13, weight: .semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .disabled(isUploadingResolvePhotos || techResolutionPhotos.count >= 5)
                        }
                        Button(action: { showResolvePhotoPicker = true }) {
                            Label("Thư viện", systemImage: "photo.on.rectangle.angled")
                                .font(.system(size: 13, weight: .semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(isUploadingResolvePhotos || techResolutionPhotos.count >= 5)
                    }

                    if !techResolutionPhotos.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(techResolutionPhotos) { item in
                                    ZStack(alignment: .topTrailing) {
                                        if let uiImg = UIImage(data: item.data) {
                                            Image(uiImage: uiImg)
                                                .resizable()
                                                .scaledToFill()
                                                .frame(width: 68, height: 68)
                                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                        }
                                        Button(action: {
                                            techResolutionPhotos.removeAll { $0.id == item.id }
                                        }) {
                                            Image(systemName: "xmark.circle.fill")
                                                .foregroundColor(.red)
                                                .background(Color.white.clipShape(Circle()))
                                        }
                                        .offset(x: 4, y: -4)
                                        .disabled(isUploadingResolvePhotos)
                                    }
                                    .padding(.top, 4)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
                Section(footer: Text("Sau khi báo cáo, hệ thống sẽ gửi thông báo kèm ảnh hiện trường (nếu có) vào khung chat và Email nghiệm thu để khách hàng đánh giá dịch vụ.")) {
                    if isUploadingResolvePhotos {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Đang tải ảnh hiện trường lên máy chủ...")
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Báo cáo đã xử lý xong")
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarItems(
                leading: Button("Hủy") {
                    if !isUploadingResolvePhotos { activeSheet = nil }
                },
                trailing: Button(isUploadingResolvePhotos ? "Đang gửi..." : "Xác nhận") {
                    guard !isUploadingResolvePhotos else { return }
                    let photosSnapshot = techResolutionPhotos
                    let noteSnapshot = techResolutionNote
                    if photosSnapshot.isEmpty {
                        viewModel.markTicketResolved(ticketId: ticket.id, note: noteSnapshot) { success in
                            if success { activeSheet = nil }
                        }
                    } else {
                        isUploadingResolvePhotos = true
                        Task {
                            let compId = currentTicket.companyId.isEmpty ? viewModel.companyId : currentTicket.companyId
                            var uploaded: [[String: Any]] = []
                            for att in photosSnapshot {
                                let mime = FirebaseStorageService.resolveMimeType(fileName: att.fileName, customMime: "image")
                                if let url = await FirebaseStorageService.uploadTicketAttachment(
                                    data: att.data,
                                    companyId: compId,
                                    ticketId: ticket.id,
                                    fileName: att.fileName,
                                    mimeType: mime,
                                    idToken: viewModel.idToken
                                ) {
                                    uploaded.append([
                                        "name": att.fileName,
                                        "url": url,
                                        "type": "image",
                                        "size": att.fileSize
                                    ])
                                }
                            }
                            await MainActor.run {
                                viewModel.markTicketResolved(
                                    ticketId: ticket.id,
                                    note: noteSnapshot,
                                    resolutionAttachments: uploaded
                                ) { success in
                                    isUploadingResolvePhotos = false
                                    if success {
                                        techResolutionPhotos = []
                                        activeSheet = nil
                                    }
                                }
                            }
                        }
                    }
                }
                .disabled(isUploadingResolvePhotos)
                .font(.system(size: 14, weight: .bold))
            )
            .sheet(isPresented: $showResolvePhotoPicker) {
                ChatImagePicker(maxSelection: max(1, 5 - techResolutionPhotos.count)) { images in
                    for img in images {
                        if techResolutionPhotos.count >= 5 { break }
                        if let data = img.jpegData(compressionQuality: 0.8) {
                            let fileName = "done_\(Int(Date().timeIntervalSince1970))_\(UUID().uuidString.prefix(4)).jpg"
                            techResolutionPhotos.append(
                                ChatPendingAttachment(data: data, fileName: fileName, fileSize: Int64(data.count), type: "image")
                            )
                        }
                    }
                }
            }
            .sheet(isPresented: $showResolveCameraPicker) {
                ChatCameraPicker { img in
                    if techResolutionPhotos.count < 5, let data = img.jpegData(compressionQuality: 0.8) {
                        let fileName = "done_cam_\(Int(Date().timeIntervalSince1970))_\(UUID().uuidString.prefix(4)).jpg"
                        techResolutionPhotos.append(
                            ChatPendingAttachment(data: data, fileName: fileName, fileSize: Int64(data.count), type: "image")
                        )
                    }
                }
            }
        }
    }

    // MARK: - SHEET: ĐÁNH GIÁ 5 SAO & NGHIỆM THU
    private var ratingSheetView: some View {
        let alreadyRated = currentTicket.effectiveRating > 0
        let trimmedComment = ratingComment.trimmingCharacters(in: .whitespacesAndNewlines)
        let needsLowReason = !alreadyRated && selectedRating >= 1 && selectedRating <= 2 && trimmedComment.count < 5
        return NavigationView {
            VStack(spacing: 18) {
                Text("Đánh giá chất lượng hỗ trợ")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Color.appSecondaryDarkBlue)
                    .padding(.top, 16)

                if alreadyRated {
                    HStack(spacing: 8) {
                        Image(systemName: "lock.fill")
                            .foregroundColor(Color.dynamic(light: "#15803D", dark: "#86EFAC"))
                        Text("Phiếu này đã được đánh giá \(currentTicket.effectiveRating)/5⭐ và đã khóa nghiệm thu, không thể chỉnh sửa.")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(Color.dynamic(light: "#15803D", dark: "#86EFAC"))
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.dynamic(light: "#F0FDF4", dark: "#052E16"))
                    .cornerRadius(10)
                    .padding(.horizontal, 20)

                    HStack(spacing: 10) {
                        ForEach(1...5, id: \.self) { star in
                            Image(systemName: star <= currentTicket.effectiveRating ? "star.fill" : "star")
                                .font(.system(size: 30))
                                .foregroundColor(star <= currentTicket.effectiveRating ? Color(hex: "#F59E0B") : Color(hex: "#CBD5E1"))
                        }
                    }

                    if !currentTicket.feedback.isEmpty {
                        Text("\"\(currentTicket.feedback)\"")
                            .font(.system(size: 13))
                            .italic()
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 20)
                    }
                } else {
                    // 5 Interactive Stars
                    HStack(spacing: 12) {
                        ForEach(1...5, id: \.self) { star in
                            Button(action: { selectedRating = star }) {
                                Image(systemName: star <= selectedRating ? "star.fill" : "star")
                                    .font(.system(size: 32))
                                    .foregroundColor(star <= selectedRating ? Color(hex: "#F59E0B") : Color(hex: "#CBD5E1"))
                            }
                        }
                    }

                    if selectedRating <= 0 {
                        Text("Vui lòng chạm để chọn số sao đánh giá (1-5 sao)")
                            .font(.system(size: 11.5))
                            .foregroundColor(Color(hex: "#EF4444"))
                    }

                    TextField(selectedRating > 0 && selectedRating <= 2 ? "Lý do chưa hài lòng (bắt buộc, >= 5 ký tự)..." : "Nhận xét (không bắt buộc)...", text: $ratingComment)
                        .font(.system(size: 13.5))
                        .foregroundColor(Color.appTextPrimary)
                        .accentColor(Color.appPrimaryPink)
                        .padding(12)
                        .background(Color.appSurface)
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(needsLowReason ? Color(hex: "#EF4444") : Color.appCardBorder, lineWidth: 1))
                        .padding(.horizontal, 20)

                    if needsLowReason {
                        Text("Với đánh giá 1-2 sao, vui lòng nhập lý do chưa hài lòng tối thiểu 5 ký tự.")
                            .font(.system(size: 11.5))
                            .foregroundColor(Color(hex: "#DC2626"))
                            .padding(.horizontal, 20)
                    }

                    Button(action: {
                        guard selectedRating > 0, !needsLowReason, !isSubmittingRating else { return }
                        isSubmittingRating = true
                        viewModel.rateTicket(ticketId: ticket.id, rating: selectedRating, feedback: ratingComment) { success in
                            isSubmittingRating = false
                            if success { activeSheet = nil }
                        }
                    }) {
                        Text(isSubmittingRating ? "Đang gửi đánh giá..." : (selectedRating > 0 ? "Nghiệm thu & Đóng phiếu (\(selectedRating) ⭐)" : "Vui lòng chọn số sao để gửi"))
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background((selectedRating > 0 && !needsLowReason && !isSubmittingRating) ? Color.appPrimaryPink : Color.gray.opacity(0.5))
                            .cornerRadius(10)
                    }
                    .disabled(selectedRating <= 0 || needsLowReason || isSubmittingRating)
                    .padding(.horizontal, 20)
                }

                Spacer()
            }
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarItems(leading: Button("Đóng") { activeSheet = nil }.foregroundColor(.white))
        }
    }

    // MARK: - SHEET: MỞ LẠI PHIẾU
    private var reopenSheetView: some View {
        NavigationView {
            Form {
                Section(header: Text("Lý do mở lại sự cố *")) {
                    TextEditor(text: $reopenReason)
                        .frame(minHeight: 100)
                        .font(.system(size: 13.5))
                }
                Section(footer: Text("Phiếu sẽ được kích hoạt lại ở trạng thái MỞ LẠI và chuyển tới kỹ thuật viên phụ trách tiếp tục hỗ trợ.")) {
                    EmptyView()
                }
            }
            .navigationTitle("Mở lại phiếu hỗ trợ")
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarItems(
                leading: Button("Hủy") { activeSheet = nil },
                trailing: Button(action: {
                    if !reopenReason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        viewModel.reopenTicket(ticketId: ticket.id, reason: reopenReason) { success in
                            if success { activeSheet = nil }
                        }
                    }
                }) {
                    Text("Mở lại")
                        .font(.system(size: 14, weight: .bold))
                }
                .disabled(reopenReason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            )
        }
    }

    // MARK: - HELPERS
    private func priorityColor(_ p: String) -> Color {
        switch p.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
        case "URGENT", "CRITICAL": return Color(hex: "#DC2626")
        case "HIGH":               return Color(hex: "#EA580C")
        case "NORMAL":             return Color(hex: "#2563EB")
        case "LOW":                return Color(hex: "#6B7280")
        default:                   return Color(hex: "#2563EB")
        }
    }

    private func priorityLabel(_ p: String) -> String {
        switch p.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
        case "URGENT", "CRITICAL": return "Khẩn cấp"
        case "HIGH":               return "Cần gấp"
        case "NORMAL":             return "Thường"
        case "LOW":                return "Thấp"
        default:                   return p.isEmpty ? "Thường" : p.uppercased()
        }
    }

    private func formatMessageTime(_ ms: Int64) -> String {
        guard ms > 0 else { return "" }
        let d = Date(timeIntervalSince1970: TimeInterval(ms) / 1000)
        return Self.hhMmFormatter.string(from: d)
    }

    // MARK: - QUICK RATING VIEW (Chỉ hiển thị khi KTV đã xử lý xong và CHƯA có đánh giá)
    @ViewBuilder
    private var supportRatingSectionView: some View {
        let ticketRating = currentTicket.effectiveRating
        if ticketRating == 0 && !isClosed && isResolved && currentTicket.hasAssignee && !currentTicket.isSelfResolved {
            if isCreator {
                // Người tạo xem phiếu khi KTV đã xử lý xong và chưa đánh giá -> Hiển thị form đánh giá nhanh
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        Image(systemName: "star.bubble.fill")
                            .foregroundColor(Color.appPrimaryPink)
                            .font(.system(size: 16))
                        Text("Đánh giá chất lượng hỗ trợ")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundColor(Color.appSecondaryDarkBlue)
                    }

                    Text("Kỹ thuật viên đã xử lý xong sự cố. Xin mời bạn đánh giá chất lượng dịch vụ:")
                        .font(.system(size: 11.5))
                        .foregroundColor(Color.gray)

                    HStack(spacing: 8) {
                        ForEach(1...5, id: \.self) { star in
                            Button(action: { selectedRating = star }) {
                                Image(systemName: star <= selectedRating ? "star.fill" : "star")
                                    .font(.system(size: 26))
                                    .foregroundColor(star <= selectedRating ? Color(hex: "#F59E0B") : Color(hex: "#CBD5E1"))
                            }
                        }
                    }

                    if selectedRating <= 0 {
                        Text("Vui lòng chạm để chọn số sao đánh giá (1-5 sao)")
                            .font(.system(size: 11))
                            .foregroundColor(Color(hex: "#EF4444"))
                    }

                    let inlineTrimmed = ratingComment.trimmingCharacters(in: .whitespacesAndNewlines)
                    let inlineNeedsReason = selectedRating >= 1 && selectedRating <= 2 && inlineTrimmed.count < 5
                    TextField(selectedRating > 0 && selectedRating <= 2 ? "Lý do chưa hài lòng (bắt buộc, >= 5 ký tự)..." : "Nhận xét thêm (không bắt buộc)...", text: $ratingComment)
                        .font(.system(size: 12.5))
                        .foregroundColor(Color.appTextPrimary)
                        .accentColor(Color.appPrimaryPink)
                        .padding(8)
                        .background(Color.appSurface)
                        .cornerRadius(8)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(inlineNeedsReason ? Color(hex: "#EF4444") : Color.appCardBorder, lineWidth: 1))

                    if inlineNeedsReason {
                        Text("Với đánh giá 1-2 sao, vui lòng nhập lý do chưa hài lòng tối thiểu 5 ký tự.")
                            .font(.system(size: 11))
                            .foregroundColor(Color(hex: "#DC2626"))
                    }

                    Button(action: {
                        guard selectedRating > 0, !inlineNeedsReason, !isSubmittingRating else { return }
                        isSubmittingRating = true
                        viewModel.rateTicket(ticketId: ticket.id, rating: selectedRating, feedback: ratingComment) { _ in
                            isSubmittingRating = false
                        }
                    }) {
                        Text(isSubmittingRating ? "Đang gửi đánh giá..." : (selectedRating > 0 ? "✅ Gửi đánh giá & Nghiệm thu (\(selectedRating) ⭐)" : "Vui lòng chọn số sao để gửi"))
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 40)
                            .background((selectedRating > 0 && !inlineNeedsReason && !isSubmittingRating) ? Color(hex: "#10B981") : Color.gray.opacity(0.5))
                            .cornerRadius(8)
                    }
                    .disabled(selectedRating <= 0 || inlineNeedsReason || isSubmittingRating)
                }
                .padding(12)
                .background(Color.dynamic(light: "#FFFBEB", dark: "#2C2002"))
                .cornerRadius(12)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.dynamic(light: "#FDE68A", dark: "#78350F"), lineWidth: 1))
            } else {
                // KTV / Quản trị viên xem khi chưa có đánh giá
                HStack(spacing: 6) {
                    Image(systemName: "clock")
                        .foregroundColor(Color.gray)
                    Text("⏳ Chờ người dùng đánh giá chất lượng (Tự động ghi nhận 5★ sau 24h)")
                        .font(.system(size: 11))
                        .foregroundColor(Color.gray)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .center)
                .background(Color.appSurfaceVariant)
                .cornerRadius(8)
            }
        }
    }

    // MARK: - SHEET: XÁC NHẬN TỰ XỬ LÝ (ĐỒNG BỘ 1:1 ANDROID SelfResolvedConfirmDialog)
    private var selfResolvedSheetView: some View {
        NavigationView {
            Form {
                Section(header: Text("Xác nhận sự cố")) {
                    Text("Sự cố của bạn đã hoạt động bình thường? Thao tác này sẽ đóng yêu cầu hỗ trợ và dừng chuyến đi của Kỹ thuật viên an toàn.")
                        .font(.system(size: 13))
                        .foregroundColor(Color.appTextPrimary)
                }

                Section(header: Text("Chọn lý do để lưu nhật ký báo cáo *")) {
                    let reasons = [
                        "Đã cắm lại dây nguồn / dây mạng / cáp kết nối",
                        "Đã khởi động lại máy / thiết bị và chạy tốt",
                        "Đồng nghiệp xung quanh đã hỗ trợ xong",
                        "Sự cố tự hết / Không cần hỗ trợ nữa"
                    ]
                    ForEach(reasons, id: \.self) { r in
                        Button(action: {
                            selfResolvedReason = r
                        }) {
                            HStack {
                                Image(systemName: selfResolvedReason == r ? "largecircle.fill.circle" : "circle")
                                    .foregroundColor(selfResolvedReason == r ? Color(hex: "#10B981") : Color.gray)
                                Text(r)
                                    .font(.system(size: 13))
                                    .foregroundColor(Color.appTextPrimary)
                                Spacer()
                            }
                        }
                    }

                    TextField("Lý do khác (tùy chọn)...", text: $selfResolvedReason)
                        .font(.system(size: 13))
                }

                Section(footer: Text("Hệ thống sẽ cập nhật trạng thái phiếu là ĐÃ ĐÓNG và hủy lệnh di chuyển của KTV.")) {
                    EmptyView()
                }
            }
            .navigationTitle("Tự khắc phục sự cố")
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarItems(
                leading: Button("Hủy") { activeSheet = nil },
                trailing: Button("Xác nhận Đóng") {
                    let reasonToSubmit = selfResolvedReason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? "Đã cắm lại dây nguồn / dây mạng / cáp kết nối"
                        : selfResolvedReason
                    activeSheet = nil
                    viewModel.selfResolveTicket(ticketId: currentTicket.id, reason: reasonToSubmit) { ok in
                        if !ok { viewModel.fetchTickets() }
                    }
                }
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(Color(hex: "#10B981"))
            )
        }
    }

    // MARK: - FULLSCREEN IMAGE OVERLAY (PINCH-TO-ZOOM + PAN + DOUBLE-TAP)
    @ViewBuilder
    private func fullscreenImageOverlay(_ imgUrl: String) -> some View {
        ZoomableFullscreenImageView(imageUrl: imgUrl) {
            selectedPreviewImageUrl = nil
        }
        .zIndex(999)
    }

    private func categoryBadgeText(_ cat: String) -> String {
        switch cat.uppercased() {
        case "HARDWARE", "PRINTER": return "🖥️ Phần cứng"
        case "SOFTWARE", "ACCOUNT": return "💾 Phần mềm"
        case "NETWORK": return "🌐 Mạng/Internet"
        case "OTHER": return "➕ Khác"
        default: return "➕ \(cat.isEmpty ? "Khác" : cat)"
        }
    }

    private func priorityBadgeInfo(_ p: String) -> (String, Color, Color) {
        let sla = LiveSlaConfigHolder.current
        func fmtM(_ m: Int) -> String { m >= 60 ? "\(m / 60)h" : "\(m)p" }
        switch p.uppercased() {
        case "URGENT", "CRITICAL", "KHAN_CAP": return ("🔴 Khẩn cấp (\(fmtM(sla.resolveMinutesUrgent)))", Color(hex: "#FEE2E2"), Color(hex: "#DC2626"))
        case "HIGH", "CAO": return ("🟡 Cần gấp (\(fmtM(sla.resolveMinutesHigh)))", Color(hex: "#FEF3C7"), Color(hex: "#D97706"))
        case "LOW", "THAP": return ("⚪ Thấp (\(fmtM(sla.resolveMinutesLow)))", Color(hex: "#F1F5F9"), Color(hex: "#475569"))
        default: return ("🟢 Thường (\(fmtM(sla.resolveMinutesNormal)))", Color(hex: "#DCFCE7"), Color(hex: "#16A34A"))
        }
    }

    private static let cachedShortDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "dd/MM HH:mm"
        return f
    }()

    private func formatDate(_ ms: Int64) -> String {
        guard ms > 0 else { return "" }
        let d = Date(timeIntervalSince1970: TimeInterval(ms) / 1000)
        return Self.cachedShortDateFormatter.string(from: d)
    }

    private func documentIconName(_ type: String) -> String {
        let t = type.lowercased()
        if t.contains("pdf") { return "doc.text.fill" }
        if t.contains("doc") || t.contains("word") { return "doc.fill" }
        if t.contains("xls") || t.contains("sheet") || t.contains("excel") { return "tablecells.fill" }
        if t.contains("zip") || t.contains("rar") { return "archivebox.fill" }
        return "doc.fill"
    }
}

// MARK: - EMAIL QUOTE & SIGNATURE SPLITTER + MESSAGE BUBBLE VIEW + ISOLATED CHAT INPUT
fileprivate final class SplitEmailBox: NSObject {
    let reply: String
    let quote: String
    init(reply: String, quote: String) {
        self.reply = reply
        self.quote = quote
    }
}

fileprivate enum EmailSplitterRegexCache {
    static let roleSuffixRegex = try? NSRegularExpression(
        pattern: #"\s*\((Ban Quản trị|Admin|HelpDesk|KTV|Kỹ thuật viên|Chuyên viên|Chuyên viên qua Email|KTV qua Email|HelpDesk qua Email|Admin qua Email|Tiếp nhận qua Email|Xác nhận qua Email|Phản hồi qua Email|Đánh giá qua Email|Email)\)"#,
        options: [.caseInsensitive]
    )
    static let resultCache: NSCache<NSString, SplitEmailBox> = {
        let c = NSCache<NSString, SplitEmailBox>()
        c.countLimit = 400
        return c
    }()
    static let cidRegex = try? NSRegularExpression(pattern: #"\[cid:[^\]]+\]"#, options: [.caseInsensitive])
    static let trailingSpaceRegex = try? NSRegularExpression(pattern: #"[ \t]+\n"#, options: [])
    static let multiNewlineRegex = try? NSRegularExpression(pattern: #"\n{3,}"#, options: [])
    static let quoteRegexes: [NSRegularExpression] = [
        #"(?:^|\n)\s*_{5,}"#,
        #"(?:^|\n)\s*-{5,}\s*(?:Original Message|Thư gốc|Forwarded Message)\s*-{5,}"#,
        #"(?:^|\n|\s)(?:From|Từ)\s*:\s*[^\n]{2,140}(?:\n|\s)+(?:Sent|Đã gửi|Ngày gửi|Date)\s*:"#,
        #"(?:^|\n)\s*Vào\s+[^\n]+đã\s+viết\s*:"#,
        #"(?:^|\n)\s*On\s+[^\n]+wrote\s*:"#
    ].compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    static let sigRegexes: [NSRegularExpression] = [
        #"\n\s*-{4,}\s*(?:\n|$)"#,
        #"\n\s*--\s*\n"#,
        #"\n\s*LIÊN\s+HIỆP\s+HỢP\s+TÁC\s+XÃ\s+THƯƠNG\s+MẠI\b"#,
        #"\n\s*131\s+Điện\s+Biên\s+Phủ\b"#,
        #"\n\s*199\s*-\s*205\s+Nguyễn\s+Thái\s+Học\b"#,
        #"\n\s*(?:The\s+SaigonCo-?op\s+IT\s+Services|Send\s+by\s+Outlook|Sent\s+from\s+(?:my\s+iPhone|my\s+iPad|Outlook|Mail)|Get\s+Outlook\s+for)"#,
        #"\n\s*Website\s*:\s*https?://(?:www\.)?saigonco-?op\.com\.vn"#,
        #"\n\s*CO\.?OP\s*(?:MART|XTRA|FOOD|SMILE)[^\n]*\n\s*(?:Address|Địa\s+chỉ)\s*:"#
    ].compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
}

fileprivate func splitEmailMessage(_ raw: String) -> (reply: String, quote: String) {
    let cacheKey = raw as NSString
    if let cached = EmailSplitterRegexCache.resultCache.object(forKey: cacheKey) {
        return (cached.reply, cached.quote)
    }
    let nfc = raw.precomposedStringWithCanonicalMapping.replacingOccurrences(of: "\r\n", with: "\n")
    var mutable = nfc
    if let r = EmailSplitterRegexCache.cidRegex {
        mutable = r.stringByReplacingMatches(in: mutable, range: NSRange(mutable.startIndex..., in: mutable), withTemplate: "")
    }
    if let r = EmailSplitterRegexCache.trailingSpaceRegex {
        mutable = r.stringByReplacingMatches(in: mutable, range: NSRange(mutable.startIndex..., in: mutable), withTemplate: "\n")
    }
    if let r = EmailSplitterRegexCache.multiNewlineRegex {
        mutable = r.stringByReplacingMatches(in: mutable, range: NSRange(mutable.startIndex..., in: mutable), withTemplate: "\n\n")
    }
    var text = mutable.trimmingCharacters(in: .whitespacesAndNewlines)
    if text.isEmpty { return ("", "") }

    var quoted = ""
    for regex in EmailSplitterRegexCache.quoteRegexes {
        let nsString = text as NSString
        if let firstMatch = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: nsString.length)),
           firstMatch.range.location > 0 {
            let cand = nsString.substring(to: firstMatch.range.location).trimmingCharacters(in: .whitespacesAndNewlines)
            if !cand.isEmpty {
                if quoted.isEmpty { quoted = nsString.substring(from: firstMatch.range.location).trimmingCharacters(in: .whitespacesAndNewlines) }
                text = cand
            }
        }
    }

    for regex in EmailSplitterRegexCache.sigRegexes {
        let nsString = text as NSString
        if let firstMatch = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: nsString.length)),
           firstMatch.range.location > 0 {
            let cand = nsString.substring(to: firstMatch.range.location).trimmingCharacters(in: .whitespacesAndNewlines)
            if !cand.isEmpty { text = cand }
        }
    }
    let finalReply = text.trimmingCharacters(in: .whitespacesAndNewlines)
    EmailSplitterRegexCache.resultCache.setObject(SplitEmailBox(reply: finalReply, quote: quoted), forKey: cacheKey)
    return (finalReply, quoted)
}

fileprivate struct IsolatedChatInputRowView: View {
    let hasPendingAttachments: Bool
    let isAttachmentFull: Bool
    let isSending: Bool
    let onPickImage: () -> Void
    let onPickDocument: () -> Void
    let onSend: (String) -> Void

    @State private var draftText: String = ""

    var body: some View {
        HStack(spacing: 8) {
            Menu {
                Button(action: onPickImage) {
                    Label("Chọn ảnh từ thư viện", systemImage: "photo.on.rectangle")
                }
                Button(action: onPickDocument) {
                    Label("Chọn tài liệu", systemImage: "doc.badge.plus")
                }
            } label: {
                Image(systemName: "paperclip")
                    .font(.system(size: 18))
                    .foregroundColor(isAttachmentFull ? Color.gray : Color.appPrimaryPink)
                    .frame(width: 36, height: 36)
                    .background(Color.appSurfaceVariant)
                    .clipShape(Circle())
            }
            .disabled(isAttachmentFull)

            TextField("Nhập nội dung...", text: $draftText)
                .font(.system(size: 13.5))
                .foregroundColor(Color.appTextPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.appSurfaceVariant)
                .cornerRadius(20)
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.appCardBorder, lineWidth: 1))

            Button(action: {
                let toSend = draftText
                draftText = ""
                onSend(toSend)
            }) {
                ZStack {
                    if isSending {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                            .frame(width: 36, height: 36)
                            .background(Color.appPrimaryPink.opacity(0.7))
                            .clipShape(Circle())
                    } else {
                        Image(systemName: "paperplane.fill")
                            .font(.system(size: 14))
                            .foregroundColor(.white)
                            .frame(width: 36, height: 36)
                            .background(Color.appPrimaryPink)
                            .clipShape(Circle())
                    }
                }
            }
            .disabled(
                (draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !hasPendingAttachments) ||
                isSending
            )
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 8)
    }
}

fileprivate struct TicketMessageBubbleContentView: View {
    let text: String
    let isMine: Bool
    var isSupportRight: Bool = false
    @State private var isQuoteExpanded: Bool = false

    var body: some View {
        let (reply, quote) = splitEmailMessage(text)
        let isRightAligned = isMine || isSupportRight

        VStack(alignment: .leading, spacing: 6) {
            Text(reply)
                .font(.system(size: 13.5))
                .foregroundColor(isMine ? Color.white : (isSupportRight ? Color(hex: "#0F172A") : Color.appTextPrimary))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

            if !quote.isEmpty {
                Button(action: {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isQuoteExpanded.toggle()
                    }
                }) {
                    HStack(spacing: 4) {
                        Image(systemName: isQuoteExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .bold))
                        Text(isQuoteExpanded ? "Thu gọn trích dẫn" : "Xem trích dẫn thư trước")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundColor(isMine ? Color.white.opacity(0.85) : Color(hex: "#64748B"))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(isMine ? Color.white.opacity(0.18) : Color(hex: "#F1F5F9"))
                    .cornerRadius(6)
                }
                .buttonStyle(PlainButtonStyle())

                if isQuoteExpanded {
                    Text(quote)
                        .font(.system(size: 11.5))
                        .foregroundColor(isMine ? Color.white.opacity(0.8) : Color(hex: "#64748B"))
                        .padding(8)
                        .fixedSize(horizontal: false, vertical: true)
                        .background(isMine ? Color.black.opacity(0.15) : Color(hex: "#F8FAFC"))
                        .cornerRadius(6)
                        .textSelection(.enabled)
                }
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 8)
        .background(isMine ? Color.appPrimaryPink : (isSupportRight ? Color(hex: "#EFF6FF") : Color.appSurface))
        .cornerRadius(16)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(isMine ? Color.clear : (isSupportRight ? Color(hex: "#BFDBFE") : Color.appCardBorder), lineWidth: 1)
        )
        .frame(maxWidth: UIScreen.main.bounds.width * 0.78, alignment: isRightAligned ? .trailing : .leading)
        .contextMenu {
            Button {
                UIPasteboard.general.string = text
            } label: {
                Label("Sao chép", systemImage: "doc.on.doc")
            }
        }
    }
}

// MARK: - Xem trước tài liệu Excel (lưới ô + Sheet tabs) & Word/PDF/PPT (ảnh trang) đồng bộ 4 nền tảng
struct PreviewDocTarget: Identifiable {
    let id = UUID()
    let url: String
    let name: String
}

func iosDetectDocKind(url: String, name: String) -> String {
    let candidates = [name, url].map { ($0.components(separatedBy: "?").first ?? $0).trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
    for s in candidates {
        if s.hasSuffix(".xlsx") || s.hasSuffix(".xls") || s.hasSuffix(".xlsm") || s.hasSuffix(".csv") || s.hasSuffix(".ods") { return "excel" }
        if s.hasSuffix(".docx") || s.hasSuffix(".doc") || s.hasSuffix(".rtf") || s.hasSuffix(".odt") { return "word" }
        if s.hasSuffix(".pptx") || s.hasSuffix(".ppt") || s.hasSuffix(".odp") { return "ppt" }
        if s.hasSuffix(".pdf") { return "pdf" }
    }
    return "other"
}

private func iosColLetter(_ idx: Int) -> String {
    var n = idx
    var out = ""
    while n >= 0 {
        if let scalar = UnicodeScalar(65 + (n % 26)) {
            out = String(Character(scalar)) + out
        }
        n = n / 26 - 1
    }
    return out
}

struct IosDocumentThumbnail: View {
    let url: String
    let name: String
    let kind: String

    private var badgeInfo: (label: String, bg: Color, soft: Color) {
        switch kind {
        case "excel": return ("XLS", Color(hex: "#16A34A"), Color(hex: "#DCFCE7"))
        case "word": return ("DOC", Color(hex: "#2563EB"), Color(hex: "#DBEAFE"))
        case "ppt": return ("PPT", Color(hex: "#EA580C"), Color(hex: "#FFEDD5"))
        default: return ("PDF", Color(hex: "#DC2626"), Color(hex: "#FEE2E2"))
        }
    }

    private var thumbURL: URL? {
        let base = ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let token = UserDefaults.standard.string(forKey: "saved_auth_token") ?? ""
        var comps = URLComponents(string: "\(base)/api/attachments/thumbnail")
        var items = [
            URLQueryItem(name: "url", value: url),
            URLQueryItem(name: "name", value: name)
        ]
        if !token.isEmpty { items.append(URLQueryItem(name: "token", value: token)) }
        comps?.queryItems = items
        return comps?.url
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if let tUrl = thumbURL {
                AsyncImage(url: tUrl) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().aspectRatio(contentMode: .fill)
                    default:
                        badgeInfo.soft.overlay(
                            Text(badgeInfo.label)
                                .font(.system(size: 9, weight: .bold))
                                .foregroundColor(badgeInfo.bg)
                        )
                    }
                }
            } else {
                badgeInfo.soft
            }
            Text(badgeInfo.label)
                .font(.system(size: 7, weight: .heavy))
                .foregroundColor(.white)
                .padding(.horizontal, 3)
                .padding(.vertical, 1)
                .background(badgeInfo.bg)
                .cornerRadius(3)
        }
        .frame(width: 36, height: 36)
        .background(Color.white)
        .cornerRadius(6)
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: "#E2E8F0"), lineWidth: 1))
        .clipped()
    }
}

private struct IosExcelSheetModel: Identifiable {
    let id = UUID()
    let name: String
    let rows: [[String]]
    let colCount: Int
    let colWidths: [CGFloat]
}

struct IosDocumentPreviewSheet: View {
    let url: String
    let fileName: String
    let onDismiss: () -> Void

    @State private var viewMode: String = "auto"
    @State private var isLoading: Bool = true
    @State private var errorMsg: String? = nil
    @State private var kind: String = "document"
    @State private var sheets: [IosExcelSheetModel] = []
    @State private var pages: [String] = []
    @State private var activeSheetIdx: Int = 0
    @State private var selectedCell: (r: Int, c: Int, val: String)? = nil
    @State private var copiedToast: Bool = false

    private var fileKind: String { iosDetectDocKind(url: url, name: fileName) }
    private var headerColor: Color {
        switch fileKind {
        case "excel": return Color(hex: "#047857")
        case "word": return Color(hex: "#1D4ED8")
        case "ppt": return Color(hex: "#C2410C")
        default: return Color(hex: "#1E293B")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // TopBar
            HStack(spacing: 8) {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                }
                Text(fileName)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer()
                if fileKind == "excel" {
                    Button(action: {
                        viewMode = (viewMode == "pages") ? "auto" : "pages"
                        Task { await loadPreview() }
                    }) {
                        Text(viewMode == "pages" ? "Bảng ô" : "Trang in")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color.white.opacity(0.2))
                            .cornerRadius(8)
                    }
                }
                Button(action: {
                    if let dl = URL(string: url) { UIApplication.shared.open(dl) }
                }) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 20))
                        .foregroundColor(.white)
                        .frame(width: 34, height: 34)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(headerColor)

            // Body
            ZStack {
                Color(hex: "#F1F5F9").ignoresSafeArea()
                if isLoading {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("Đang chuẩn bị bản xem trước...")
                            .font(.system(size: 13))
                            .foregroundColor(Color(hex: "#475569"))
                    }
                } else if let err = errorMsg {
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 32))
                            .foregroundColor(Color(hex: "#DC2626"))
                        Text(err)
                            .font(.system(size: 13))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                        Button("Mở / Tải file gốc") {
                            if let dl = URL(string: url) { UIApplication.shared.open(dl) }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(headerColor)
                        .foregroundColor(.white)
                        .cornerRadius(8)
                    }
                } else if kind == "excel" {
                    excelGridView
                } else {
                    documentPagesView
                }
            }
        }
        .task { await loadPreview() }
    }

    @ViewBuilder
    private var excelGridView: some View {
        let activeSheet = sheets.indices.contains(activeSheetIdx) ? sheets[activeSheetIdx] : sheets.first
        VStack(spacing: 0) {
            // Selected Cell & Copy bar
            HStack(spacing: 8) {
                Text(selectedCell.map { "\(iosColLetter($0.c))\($0.r + 1)" } ?? "Ô")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundColor(Color(hex: "#047857"))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color(hex: "#ECFDF5"))
                    .cornerRadius(5)
                Text(selectedCell?.val.isEmpty == false ? selectedCell!.val : "Chạm vào ô bất kỳ để sao chép nhanh")
                    .font(.system(size: 12))
                    .foregroundColor(Color(hex: "#1E293B"))
                    .lineLimit(1)
                Spacer()
                if copiedToast {
                    Text("Đã chép!")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(Color(hex: "#059669"))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color(hex: "#F8FAFC"))
            Divider()

            if let sheet = activeSheet, !sheet.rows.isEmpty {
                ScrollView([.horizontal, .vertical]) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        // Header A, B, C...
                        HStack(spacing: 0) {
                            Text("#")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(Color(hex: "#1E293B"))
                                .frame(width: 36, height: 28)
                                .background(Color(hex: "#E2E8F0"))
                                .border(Color(hex: "#CBD5E1"), width: 0.5)
                            ForEach(0..<sheet.colCount, id: \.self) { c in
                                let w = c < sheet.colWidths.count ? sheet.colWidths[c] : 100
                                Text(iosColLetter(c))
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundColor(Color(hex: "#1E293B"))
                                    .frame(width: w, height: 28)
                                    .background(Color(hex: "#E2E8F0"))
                                    .border(Color(hex: "#CBD5E1"), width: 0.5)
                            }
                        }
                        ForEach(0..<sheet.rows.count, id: \.self) { rIdx in
                            let row = sheet.rows[rIdx]
                            HStack(spacing: 0) {
                                Text("\(rIdx + 1)")
                                    .font(.system(size: 10))
                                    .foregroundColor(Color(hex: "#64748B"))
                                    .frame(width: 36, height: 30)
                                    .background(Color(hex: "#F1F5F9"))
                                    .border(Color(hex: "#E2E8F0"), width: 0.5)
                                ForEach(0..<sheet.colCount, id: \.self) { cIdx in
                                    let val = cIdx < row.count ? row[cIdx] : ""
                                    let w = cIdx < sheet.colWidths.count ? sheet.colWidths[cIdx] : 100
                                    let isSel = selectedCell?.r == rIdx && selectedCell?.c == cIdx
                                    Text(val)
                                        .font(.system(size: 11.5, weight: (rIdx == 0 || isSel) ? .semibold : .regular))
                                        .foregroundColor(Color(hex: "#0F172A"))
                                        .lineLimit(2)
                                        .frame(width: w, height: 30, alignment: .leading)
                                        .padding(.horizontal, 6)
                                        .background(isSel ? Color(hex: "#D1FAE5") : (rIdx == 0 ? Color(hex: "#F8FAFC") : Color.white))
                                        .border(isSel ? Color(hex: "#059669") : Color(hex: "#E2E8F0"), width: isSel ? 1.2 : 0.5)
                                        .onTapGesture {
                                            selectedCell = (r: rIdx, c: cIdx, val: val)
                                            if !val.isEmpty {
                                                UIPasteboard.general.string = val
                                                copiedToast = true
                                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { copiedToast = false }
                                            }
                                        }
                                }
                            }
                        }
                    }
                }
                .background(Color.white)
            } else {
                Spacer()
                Text("Sheet này chưa có dữ liệu.")
                    .font(.system(size: 13))
                    .foregroundColor(.gray)
                Spacer()
            }

            // Sheet Tabs
            if !sheets.isEmpty {
                Divider()
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(sheets.enumerated()), id: \.offset) { idx, sh in
                            let active = idx == activeSheetIdx
                            Button(action: {
                                activeSheetIdx = idx
                                selectedCell = nil
                            }) {
                                Text(sh.name)
                                    .font(.system(size: 12, weight: active ? .bold : .medium))
                                    .foregroundColor(active ? Color(hex: "#047857") : Color(hex: "#475569"))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(active ? Color.white : Color.clear)
                                    .cornerRadius(6)
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(active ? Color(hex: "#059669") : Color.clear, lineWidth: 1))
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                }
                .background(Color(hex: "#F1F5F9"))
            }
        }
    }

    @ViewBuilder
    private var documentPagesView: some View {
        let base = ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let token = UserDefaults.standard.string(forKey: "saved_auth_token") ?? ""
        ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(Array(pages.enumerated()), id: \.offset) { idx, pPath in
                    let tokQ = token.isEmpty ? "" : "?token=\(token.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? token)"
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Trang \(idx + 1) / \(pages.count)")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(Color(hex: "#64748B"))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(hex: "#F8FAFC"))
                        if let pageUrl = URL(string: "\(base)\(pPath)\(tokQ)") {
                            AsyncImage(url: pageUrl) { phase in
                                switch phase {
                                case .success(let image):
                                    image.resizable().aspectRatio(contentMode: .fit).frame(maxWidth: .infinity)
                                case .failure:
                                    Text("Không thể tải trang \(idx + 1)")
                                        .font(.system(size: 12))
                                        .foregroundColor(.red)
                                        .frame(maxWidth: .infinity, minHeight: 120)
                                default:
                                    ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                                }
                            }
                        }
                    }
                    .background(Color.white)
                    .cornerRadius(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#E2E8F0"), lineWidth: 1))
                }
            }
            .padding(10)
        }
    }

    private func loadPreview() async {
        await MainActor.run {
            isLoading = true
            errorMsg = nil
        }
        let base = ServerConfig.serverBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let token = UserDefaults.standard.string(forKey: "saved_auth_token") ?? ""
        var comps = URLComponents(string: "\(base)/api/attachments/preview")
        var items = [
            URLQueryItem(name: "url", value: url),
            URLQueryItem(name: "name", value: fileName)
        ]
        if viewMode == "pages" { items.append(URLQueryItem(name: "mode", value: "pages")) }
        comps?.queryItems = items
        guard let reqUrl = comps?.url else {
            await MainActor.run { errorMsg = "URL tệp không hợp lệ"; isLoading = false }
            return
        }
        var req = URLRequest(url: reqUrl)
        req.timeoutInterval = 45
        if !token.isEmpty { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        do {
            let (respData, resp) = try await URLSession.shared.data(for: req)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let json = (try? JSONSerialization.jsonObject(with: respData) as? [String: Any]) ?? [:]
            if status < 200 || status >= 300 || (json["ok"] as? Bool) != true {
                let err = (json["error"] as? String) ?? "Không thể tải bản xem trước (HTTP \(status))"
                await MainActor.run { errorMsg = err; isLoading = false }
                return
            }
            let k = (json["kind"] as? String) ?? "document"
            if k == "excel" {
                let rawSheets = (json["sheets"] as? [[String: Any]]) ?? []
                let parsed = rawSheets.map { s -> IosExcelSheetModel in
                    let rList = (s["rows"] as? [[Any]])?.map { row in row.map { "\($0)" } } ?? []
                    let wList = (s["colWidths"] as? [NSNumber])?.map { CGFloat(min(220, max(76, $0.intValue))) } ?? []
                    let cCount = (s["colCount"] as? Int) ?? (rList.map { $0.count }.max() ?? 0)
                    return IosExcelSheetModel(name: (s["name"] as? String) ?? "Sheet", rows: rList, colCount: cCount, colWidths: wList)
                }
                await MainActor.run {
                    kind = "excel"
                    sheets = parsed
                    isLoading = false
                }
            } else {
                let pList = (json["pages"] as? [String]) ?? []
                await MainActor.run {
                    kind = "document"
                    pages = pList
                    isLoading = false
                }
            }
        } catch {
            await MainActor.run {
                errorMsg = error.localizedDescription
                isLoading = false
            }
        }
    }
}


private struct EmailHtmlSheetWebView: UIViewRepresentable {
    let html: String
    var fallbackText: String = ""
    @Environment(\.colorScheme) private var colorScheme

    final class Coordinator {
        var lastRenderKey: String = ""
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = true
        return webView
    }

    private func extractVisibleText(_ frag: String) -> String {
        var s = frag
        let stripPatterns = [
            "<head\\b[^>]*>[\\s\\S]*?</head>",
            "<style\\b[^>]*>[\\s\\S]*?</style>",
            "<script\\b[^>]*>[\\s\\S]*?</script>",
            "<!--[\\s\\S]*?-->",
            "<[^>]+>"
        ]
        for pat in stripPatterns {
            s = s.replacingOccurrences(of: pat, with: " ", options: [.regularExpression, .caseInsensitive])
        }
        s = s.replacingOccurrences(of: "&nbsp;", with: " ", options: .caseInsensitive)
        s = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func isOnlyGreetingOrEmpty(_ txt: String) -> Bool {
        let clean = txt.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "-–—:,!.")))
        if clean.count < 15 { return true }
        if clean.count <= 90,
           clean.range(of: "^(?:dear|hi|hello|chào|kính\\s+gửi|thân\\s+gửi|gửi|anh/?chị|quý\\s+(?:bộ\\s+phận|phòng|trung\\s+tâm))\\b", options: [.regularExpression, .caseInsensitive]) != nil {
            return true
        }
        return false
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        let isDark = (colorScheme == .dark)
        let renderKey = "\(isDark ? "D" : "L")|\(html.hashValue)|\(html.count)"
        if context.coordinator.lastRenderKey == renderKey { return }
        context.coordinator.lastRenderKey = renderKey

        let bgUiColor = isDark
            ? UIColor(red: 0x0F / 255.0, green: 0x17 / 255.0, blue: 0x2A / 255.0, alpha: 1.0)
            : UIColor.white
        uiView.backgroundColor = bgUiColor
        uiView.scrollView.backgroundColor = bgUiColor

        var cleanHtml = html
        let sigPatterns = [
            "<div\\b[^>]*\\bid=[\"']?(?:Signature|ms-outlook-mobile-signature|appendonsend)[\"']?[^>]*>[\\s\\S]*",
            "<div\\b[^>]*\\bdata-signature-name=[\"'][^\"']*[\"'][^>]*>[\\s\\S]*",
            "<div\\b[^>]*\\bclass=[\"'][^\"']*(?:gmail_signature|moz-signature|outlook-signature)[^\"']*[\"'][^>]*>[\\s\\S]*",
            "<table\\b[^>]*\\bclass=[\"'][^\"']*signature[^\"']*[\"'][^>]*>[\\s\\S]*"
        ]
        for pat in sigPatterns {
            if let range = cleanHtml.range(of: pat, options: [.regularExpression, .caseInsensitive]),
               range.lowerBound > cleanHtml.startIndex {
                let candidate = String(cleanHtml[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                let visibleBefore = extractVisibleText(candidate)
                let hasImgBefore = candidate.range(of: "<img\\b", options: [.regularExpression, .caseInsensitive]) != nil
                // Chỉ cắt khối #Signature / appendonsend khi phía trước thực sự có nội dung hiển thị (tránh xóa sạch toàn bộ thân thư Outlook 365)
                if (!visibleBefore.isEmpty && !isOnlyGreetingOrEmpty(visibleBefore)) || hasImgBefore {
                    cleanHtml = candidate
                }
            }
        }
        // Fallback nếu sau khi xử lý vẫn không còn nội dung hiển thị
        let finalVisible = extractVisibleText(cleanHtml)
        let finalHasImg = cleanHtml.range(of: "<img\\b", options: [.regularExpression, .caseInsensitive]) != nil
        if finalVisible.isEmpty && !finalHasImg {
            let escapedFallback = fallbackText
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
                .replacingOccurrences(of: "\n", with: "<br/>")
            cleanHtml = escapedFallback.isEmpty ? html : "<div style=\"white-space:pre-wrap;\">\(escapedFallback)</div>"
        }
        let themeCss = isDark
            ? "html,body{margin:12px;background:#0f172a !important;color:#f1f5f9 !important;font-family:-apple-system,BlinkMacSystemFont,sans-serif;font-size:14px;line-height:1.55;word-wrap:break-word;}body *{color:#f1f5f9 !important;background-color:transparent !important;border-color:#334155 !important;}a,a *{color:#60a5fa !important;}blockquote{border-left:3px solid #475569 !important;padding-left:10px;color:#cbd5e1 !important;}img{max-width:100%;height:auto;background:#ffffff;border-radius:6px;}table{max-width:100%;border-collapse:collapse;}"
            : "html,body{margin:12px;background:#ffffff !important;color:#1e293b !important;font-family:-apple-system,BlinkMacSystemFont,sans-serif;font-size:14px;line-height:1.55;word-wrap:break-word;}a{color:#2563eb;}img{max-width:100%;height:auto;}table{max-width:100%;border-collapse:collapse;}"
        let wrapped = """
        <!DOCTYPE html><html><head><meta charset="utf-8"/>
        <meta name="viewport" content="width=device-width, initial-scale=1.0"/>
        <style>\(themeCss)</style>
        </head><body>\(cleanHtml)</body></html>
        """
        uiView.loadHTMLString(wrapped, baseURL: URL(string: ServerConfig.serverBaseUrl))
    }
}

// MARK: - ISOLATED SLA COUNTDOWN BAR (Không re-render toàn TicketChatDetailView mỗi 1s)
private struct LiveSlaCountdownBarView: View {
    let startMs: Int64
    let slaTargetMinutes: Int
    let slaMode: String
    let priorityRaw: String
    let isPaused: Bool
    let slaPaused: Bool
    let slaPausedAt: Int64
    let slaPausedTotalMs: Int64
    let priorityText: String
    let priorityBg: Color
    let canChangePriority: Bool
    let onTapPriority: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: isPaused ? 60.0 : 1.0)) { context in
            let nowMs = Int64(context.date.timeIntervalSince1970 * 1000)
            let effectiveEndMs = (slaPaused && slaPausedAt > 0) ? slaPausedAt : nowMs
            let rawWorkingMs = SlaWorkingHoursCalculator.computeWorkingMs(
                startMs: startMs,
                endMs: effectiveEndMs,
                mode: slaMode,
                priority: priorityRaw
            )
            let elapsedWorkingMs = max(0, rawWorkingMs - slaPausedTotalMs)
            let isOffHoursPaused = !slaPaused && !SlaWorkingHoursCalculator.isWithinWorkingHours(
                nowMs: nowMs,
                mode: slaMode,
                priority: priorityRaw
            )
            let diffMs = Int64(slaTargetMinutes * 60 * 1000) - elapsedWorkingMs
            let isOverdue = diffMs <= 0
            let totalSec = abs(diffMs) / 1000
            let h = totalSec / 3600
            let m = (totalSec % 3600) / 60
            let s = totalSec % 60
            let textStr = isOverdue
                ? String(format: "+%02d:%02d:%02d", h, m, s)
                : String(format: "%02d:%02d:%02d", h, m, s)
            let statusColor: Color = slaPaused
                ? Color(hex: "#5B21B6")
                : (isOverdue ? Color(hex: "#EF4444") : (isOffHoursPaused ? Color(hex: "#475569") : Color(hex: "#16A34A")))
            let statusText: String = slaPaused
                ? (isOverdue ? "⏸ SLA tạm ngưng • Quá hạn \(textStr)" : "⏸ SLA tạm ngưng • Còn \(textStr)")
                : (isOverdue ? "⚠ QUÁ HẠN SLA: \(textStr)" : (isOffHoursPaused ? "⏸ Tạm dừng SLA (Ngoài giờ) • Còn \(textStr)" : "SLA còn lại: \(textStr)"))

            HStack(spacing: 6) {
                Image(systemName: (slaPaused || isOffHoursPaused) && !isOverdue ? "pause.circle.fill" : "clock.fill")
                    .font(.system(size: 11))
                    .foregroundColor(statusColor)

                Text(statusText)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(statusColor)

                Spacer()

                Button(action: {
                    if canChangePriority { onTapPriority() }
                }) {
                    HStack(spacing: 3) {
                        Text(priorityText)
                            .font(.system(size: 9.5, weight: .bold))
                        if canChangePriority {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8, weight: .bold))
                        }
                    }
                    .foregroundColor(Color.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(priorityBg)
                    .cornerRadius(4)
                }
                .buttonStyle(PlainButtonStyle())
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(slaPaused ? Color(hex: "#EDE9FE") : (isOverdue ? Color(hex: "#FEE2E2") : Color(hex: "#DCFCE7")))
        }
    }
}
