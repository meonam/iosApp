import SwiftUI

struct UserAvatarView: View {
    let avatarUrl: String?
    var size: CGFloat = 36
    var borderColor: Color = Color(hex: "#E2E8F0")
    var borderWidth: CGFloat = 0.75

    var body: some View {
        let trimmed = (avatarUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        Group {
            if !trimmed.isEmpty, let url = URL(string: trimmed) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    default:
                        Image("default_user_logo")
                            .resizable()
                            .scaledToFill()
                    }
                }
            } else {
                Image("default_user_logo")
                    .resizable()
                    .scaledToFill()
            }
        }
        .frame(width: size, height: size)
        .background(Color.white)
        .clipShape(Circle())
        .overlay(Circle().stroke(borderColor, lineWidth: borderWidth))
    }
}

// MARK: - 1:1 TICKET ITEM CARD VIEW (ĐỒNG BỘ 3 DÒNG GỌN CHUẨN WEB / DESKTOP / ANDROID)
public struct TicketItemView: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var returnedBadgePulse: Bool = false
    let ticket: SupportTicket
    let isHidden: Bool
    let onClick: () -> Void
    let onToggleHide: () -> Void
    let onDelete: (() -> Void)?
    let onOpenTracking: (() -> Void)?

    public init(
        ticket: SupportTicket,
        isHidden: Bool = false,
        onClick: @escaping () -> Void,
        onToggleHide: @escaping () -> Void = {},
        onDelete: (() -> Void)? = nil,
        onOpenTracking: (() -> Void)? = nil
    ) {
        self.ticket = ticket
        self.isHidden = isHidden
        self.onClick = onClick
        self.onToggleHide = onToggleHide
        self.onDelete = onDelete
        self.onOpenTracking = onOpenTracking
    }

    private var isDark: Bool { colorScheme == .dark }

    private var isRejected: Bool {
        ticket.isRejected || ticket.status.uppercased() == "REJECTED" || ticket.status.uppercased() == "TU_CHOI"
    }

    private var isInvalid: Bool {
        ticket.isInvalid || !ticket.invalidReason.isEmpty
    }

    private var isClosed: Bool {
        ticket.isClosed || ticket.status.uppercased() == "CLOSED" || ticket.closedAt > 0 || isRejected || isInvalid
    }

    private var isReopenedActive: Bool {
        !isClosed && (ticket.reopenCount > 0 || ticket.reopenedAt > 0) &&
        ticket.status.uppercased() != "RESOLVED" &&
        !(ticket.reopenedAt > 0 && ticket.resolvedAt > ticket.reopenedAt)
    }

    private var isResolved: Bool {
        !isClosed && !isReopenedActive && (
            ticket.status.uppercased() == "RESOLVED" ||
            (ticket.reopenCount == 0 && ticket.reopenedAt <= 0 && ticket.resolvedAt > 0) ||
            (ticket.reopenedAt > 0 && ticket.resolvedAt > ticket.reopenedAt)
        )
    }

    private var isOpen: Bool { !isClosed }

    private var isAssigned: Bool {
        !ticket.assignedToEmail.isEmpty ||
        !ticket.assignedToName.isEmpty ||
        !ticket.assignedCluster.isEmpty ||
        !ticket.assignedGroupEmails.isEmpty ||
        (!ticket.assignedDepartmentName.isEmpty && ticket.assignedAt > 0)
    }

    private var isNewTicket: Bool {
        isOpen && !isAssigned && !isResolved && !ticket.hasReplies
    }

    private var isEmailTicket: Bool {
        ticket.source.trimmingCharacters(in: .whitespaces).uppercased() == "EMAIL" ||
        ticket.externalSenderId.contains("@")
    }

    private var isZaloTicket: Bool {
        ticket.source.trimmingCharacters(in: .whitespaces).uppercased() == "ZALO" ||
        ticket.externalChannelName.localizedCaseInsensitiveContains("zalo")
    }

    private var isDeptTicket: Bool {
        if isEmailTicket || isZaloTicket { return false }
        return ticket.scope.uppercased() == "DEPARTMENT" ||
            ticket.source.uppercased() == "DEPARTMENT" ||
            ticket.isSpecialistAssigned ||
            ticket.assignedRole.uppercased() == "SPECIALIST" ||
            ticket.assignedDepartmentId.uppercased().hasPrefix("TO_") ||
            ticket.assignedDepartmentName.localizedCaseInsensitiveContains("ứng dụng") ||
            ticket.assignedDepartmentName.localizedCaseInsensitiveContains("nghiệp vụ") ||
            ticket.subject.localizedCaseInsensitiveContains("kênh phòng ban")
    }

    private var stripeColor: Color {
        if isClosed {
            return Color(hex: "#94A3B8")
        } else if ticket.isReturnedToHelpdesk {
            return Color(hex: "#7C3AED")
        } else if isReopenedActive {
            return Color(hex: "#D97706")
        } else if isResolved {
            return Color(hex: "#F59E0B")
        } else {
            switch ticket.priority.uppercased() {
            case "URGENT", "CRITICAL", "KHAN_CAP": return Color(hex: "#EF4444")
            case "HIGH", "CAO": return Color(hex: "#F59E0B")
            case "LOW", "THAP": return Color(hex: "#94A3B8")
            default: return Color(hex: "#10B981")
            }
        }
    }

    private var channelStyle: (label: String, bg: Color, border: Color, fg: Color) {
        if isEmailTicket {
            return (
                "✉️ Email",
                isDark ? Color(hex: "#4C0519") : Color(hex: "#FFF1F2"),
                isDark ? Color(hex: "#881337") : Color(hex: "#FECDD3"),
                isDark ? Color(hex: "#FDA4AF") : Color(hex: "#BE123C")
            )
        } else if isZaloTicket {
            return (
                "💬 Zalo",
                isDark ? Color(hex: "#0C4A6E") : Color(hex: "#F0F9FF"),
                isDark ? Color(hex: "#0369A1") : Color(hex: "#BAE6FD"),
                isDark ? Color(hex: "#7DD3FC") : Color(hex: "#0369A1")
            )
        } else {
            return (
                "📱 App",
                isDark ? Color(hex: "#064E3B") : Color(hex: "#ECFDF5"),
                isDark ? Color(hex: "#065F46") : Color(hex: "#A7F3D0"),
                isDark ? Color(hex: "#6EE7B7") : Color(hex: "#047857")
            )
        }
    }

    private var statusStyle: (label: String, bg: Color, border: Color, fg: Color) {
        if isRejected {
            return (
                "Đã từ chối",
                isDark ? Color(hex: "#4C0519") : Color(hex: "#FFF1F2"),
                isDark ? Color(hex: "#881337") : Color(hex: "#FECDD3"),
                isDark ? Color(hex: "#FDA4AF") : Color(hex: "#BE123C")
            )
        } else if isInvalid {
            return (
                "Không hợp lệ",
                isDark ? Color(hex: "#451A03") : Color(hex: "#FFFBEB"),
                isDark ? Color(hex: "#78350F") : Color(hex: "#FDE68A"),
                isDark ? Color(hex: "#FCD34D") : Color(hex: "#B45309")
            )
        } else if isClosed {
            return (
                "Đã đóng",
                isDark ? Color(hex: "#1E293B") : Color(hex: "#F1F5F9"),
                isDark ? Color(hex: "#475569") : Color(hex: "#CBD5E1"),
                isDark ? Color(hex: "#CBD5E1") : Color(hex: "#475569")
            )
        } else if isResolved {
            return (
                "Đã xử lý",
                isDark ? Color(hex: "#064E3B") : Color(hex: "#ECFDF5"),
                isDark ? Color(hex: "#065F46") : Color(hex: "#A7F3D0"),
                isDark ? Color(hex: "#6EE7B7") : Color(hex: "#047857")
            )
        } else if ticket.slaPaused && isOpen && !isResolved {
            return (
                "⏸️ Tạm ngưng SLA",
                isDark ? Color(hex: "#3B0764") : Color(hex: "#EDE9FE"),
                isDark ? Color(hex: "#7E22CE") : Color(hex: "#C4B5FD"),
                isDark ? Color(hex: "#DDD6FE") : Color(hex: "#5B21B6")
            )
        } else if isAssigned {
            return (
                "Đang xử lý",
                isDark ? Color(hex: "#1E3A8A") : Color(hex: "#EFF6FF"),
                isDark ? Color(hex: "#1D4ED8") : Color(hex: "#BFDBFE"),
                isDark ? Color(hex: "#93C5FD") : Color(hex: "#1D4ED8")
            )
        } else if ticket.isReturnedToHelpdesk {
            return (
                ticket.isReturnedFromL2 ? "↩️ L2 trả về" : "↩️ Trả về HD",
                isDark ? Color(hex: "#3B0764") : Color(hex: "#F3E8FF"),
                isDark ? Color(hex: "#7E22CE") : Color(hex: "#D8B4FE"),
                isDark ? Color(hex: "#D8B4FE") : Color(hex: "#6B21A8")
            )
        } else {
            return (
                "Chưa điều phối",
                isDark ? Color(hex: "#4C0519") : Color(hex: "#FFF1F2"),
                isDark ? Color(hex: "#881337") : Color(hex: "#FECDD3"),
                isDark ? Color(hex: "#FDA4AF") : Color(hex: "#BE123C")
            )
        }
    }

    private var creatorText: String {
        let trimmed = ticket.creatorName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        let emailPrefix = ticket.creatorEmail.components(separatedBy: "@").first ?? ticket.creatorEmail
        return emailPrefix.isEmpty ? "Người yêu cầu" : emailPrefix
    }

    private var displayUnit: String {
        let raw = ticket.donVi.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = raw.lowercased()
        if raw.isEmpty ||
            lower == "co.op sg" ||
            lower == "sgcoop" ||
            lower == "saigon co.op" ||
            lower == "chưa gán" ||
            lower.contains("điện biên phủ") ||
            lower.contains("khách hàng / đơn vị nội bộ") ||
            raw.caseInsensitiveCompare(creatorText) == .orderedSame {
            return ""
        }
        return raw
    }

    private var totalAttachments: Int {
        var seenUrls = Set<String>()
        for img in ticket.images {
            let trimmed = img.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { seenUrls.insert(trimmed) }
        }
        for att in ticket.attachments {
            let trimmed = att.url.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { seenUrls.insert(trimmed) }
        }
        return seenUrls.count
    }

    public var body: some View {
        Button(action: onClick) {
            HStack(spacing: 0) {
                // Dải màu nhận diện mép trái 4pt
                Rectangle()
                    .fill(stripeColor)
                    .frame(width: 4)

                // Nội dung rút gọn 3 dòng chuẩn Web/Desktop/Android
                VStack(alignment: .leading, spacing: 5) {
                    // ── DÒNG 1: Chấm trạng thái + #Mã + Kênh + [Mới hoặc 5 Sao] + Giờ + Xóa ──
                    HStack(spacing: 5) {
                        Circle()
                            .fill(isOpen ? Color(hex: "#10B981") : Color(hex: "#94A3B8"))
                            .frame(width: 7, height: 7)

                        let displayCode = ticket.cleanDisplayCode
                        if !displayCode.isEmpty {
                            Text("#\(displayCode)")
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundColor(Color.appTextSecondary)
                                .lineLimit(1)
                        }

                        let ch = channelStyle
                        badgeItem(text: ch.label, bgColor: ch.bg, textColor: ch.fg, borderColor: ch.border)

                        if isClosed && ticket.effectiveRating > 0 {
                            let clamped = min(max(ticket.effectiveRating, 1), 5)
                            HStack(spacing: 0.5) {
                                ForEach(1...5, id: \.self) { i in
                                    Text(i <= clamped ? "★" : "☆")
                                        .font(.system(size: 11.5, weight: .bold))
                                        .foregroundColor(i <= clamped ? Color(hex: "#F59E0B") : Color(hex: "#94A3B8"))
                                }
                            }
                        } else if isNewTicket {
                            badgeItem(
                                text: "Mới",
                                bgColor: isDark ? Color(hex: "#451A03") : Color(hex: "#FFFBEB"),
                                textColor: isDark ? Color(hex: "#FCD34D") : Color(hex: "#B45309"),
                                borderColor: isDark ? Color(hex: "#78350F") : Color(hex: "#FDE68A")
                            )
                        }

                        Spacer(minLength: 4)

                        let timeMs = ticket.lastMessageAt > 0 ? ticket.lastMessageAt : ticket.createdAt
                        Text(formatTime(timeMs))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(Color.appTextMuted)

                        if let del = onDelete {
                            Button(action: del) {
                                Image(systemName: "trash")
                                    .font(.system(size: 11))
                                    .foregroundColor(Color(hex: "#EF4444"))
                                    .frame(width: 20, height: 20)
                            }
                        }
                    }

                    // ── DÒNG 2: Tiêu đề sự cố (tối đa 2 dòng, chữ đậm rõ) ──
                    Text(ticket.subject.isEmpty ? "Yêu cầu hỗ trợ kỹ thuật" : ticket.subject)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(isOpen ? Color.appTextPrimary : Color.appTextSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)

                    // ── DÒNG PHỤ NỔI BẬT KHI PHIẾU BỊ L2 / TRƯỞNG CỤM TRẢ VỀ HELPDESK ──
                    if ticket.isReturnedToHelpdesk {
                        let retWho = ticket.lastHandoverFromName.isEmpty
                            ? (ticket.isReturnedFromL2 ? "Chuyên viên L2" : "KTV/Trưởng cụm")
                            : ticket.lastHandoverFromName
                        let retTeam = ticket.lastHandoverFromTeamName.isEmpty ? "" : " (\(ticket.lastHandoverFromTeamName))"
                        let retReasonRaw = ticket.lastHandoverReason.isEmpty ? ticket.dispatchNote : ticket.lastHandoverReason
                        let retReason = retReasonRaw.trimmingCharacters(in: .whitespacesAndNewlines)
                        Text("↩️ \(retWho)\(retTeam)\(retReason.isEmpty ? " trả về điều phối lại" : " • \(retReason)")")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(isDark ? Color(hex: "#DDD6FE") : Color(hex: "#5B21B6"))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(isDark ? Color(hex: "#2E1065") : Color(hex: "#F5F3FF"))
                            .cornerRadius(6)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(isDark ? Color(hex: "#6D28D9") : Color(hex: "#DDD6FE"), lineWidth: 0.8)
                            )
                    }

                    if isOpen && (ticket.isStoreOutageSuspected || !ticket.possibleDuplicateCode.isEmpty) {
                        let isOutage = ticket.isStoreOutageSuspected
                        Text(isOutage ? "🚨 Diện rộng (\(max(3, ticket.sameUnitBurstCount))+ phiếu/60p)" : "🔁 Có thể trùng #\(ticket.possibleDuplicateCode)")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundColor(isOutage ? (isDark ? Color(hex: "#FDA4AF") : Color(hex: "#9F1239")) : (isDark ? Color(hex: "#FCD34D") : Color(hex: "#92400E")))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(isOutage ? (isDark ? Color(hex: "#4C0519") : Color(hex: "#FFE4E6")) : (isDark ? Color(hex: "#451A03") : Color(hex: "#FEF3C7")))
                            .cornerRadius(6)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(isOutage ? Color(hex: "#FDA4AF") : Color(hex: "#FCD34D"), lineWidth: 0.8)
                            )
                    }

                    // ── DÒNG 3: Tên người gửi nổi bật · Đơn vị thực tế + [📎 N] + Trạng thái ──
                    HStack(spacing: 6) {
                        HStack(spacing: 0) {
                            Text(creatorText)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(isDark ? Color(hex: "#38BDF8") : Color(hex: "#2563EB"))
                                .lineLimit(1)
                            if !displayUnit.isEmpty {
                                Text(" · \(displayUnit)")
                                    .font(.system(size: 11.5))
                                    .foregroundColor(Color.appTextSecondary)
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        if totalAttachments > 0 {
                            badgeItem(
                                text: "📎 \(totalAttachments)",
                                bgColor: isDark ? Color(hex: "#1E293B") : Color(hex: "#F1F5F9"),
                                textColor: isDark ? Color(hex: "#CBD5E1") : Color(hex: "#475569"),
                                borderColor: isDark ? Color(hex: "#334155") : Color(hex: "#CBD5E1")
                            )
                        }

                        let st = statusStyle
                        badgeItem(text: st.label, bgColor: st.bg, textColor: st.fg, borderColor: st.border)
                            .opacity(ticket.isReturnedToHelpdesk && returnedBadgePulse ? 0.45 : 1.0)
                            .animation(
                                ticket.isReturnedToHelpdesk && returnedBadgePulse
                                    ? .easeInOut(duration: 0.75).repeatForever(autoreverses: true)
                                    : nil,
                                value: returnedBadgePulse
                            )
                            .onAppear {
                                returnedBadgePulse = ticket.isReturnedToHelpdesk
                            }
                            .onDisappear {
                                returnedBadgePulse = false
                            }
                            .onChange(of: ticket.isReturnedToHelpdesk) { isRet in
                                returnedBadgePulse = isRet
                            }
                    }
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
            }
            .background(isOpen ? Color.appSurface : Color.appSurfaceVariant)
            .opacity(isOpen ? 1.0 : 0.9)
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isOpen ? Color.appCardBorder : Color.appDivider, lineWidth: 1)
            )
        }
        .buttonStyle(PlainButtonStyle())
    }

    private func badgeItem(text: String, bgColor: Color, textColor: Color, borderColor: Color? = nil) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(textColor)
            .lineLimit(1)
            .padding(.horizontal, 5.5)
            .padding(.vertical, 2)
            .background(bgColor)
            .cornerRadius(6)
            .overlay(
                Group {
                    if let borderColor = borderColor {
                        RoundedRectangle(cornerRadius: 6).stroke(borderColor, lineWidth: 0.8)
                    }
                }
            )
    }

    private static let hhMmFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private func formatTime(_ ms: Int64) -> String {
        guard ms > 0 else { return "" }
        let date = Date(timeIntervalSince1970: TimeInterval(ms) / 1000)
        return Self.hhMmFormatter.string(from: date)
    }
}
