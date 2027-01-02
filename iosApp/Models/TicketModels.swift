import Foundation
import SwiftUI

// MARK: - ATTACHMENT ITEM
public struct AttachmentItem: Identifiable, Codable, Hashable {
    public var id: String
    public var name: String
    public var url: String
    public var size: Int64
    public var type: String // pdf, word, excel, text, image, html, archive, other
    public var uploadedAt: Int64
    public var sha256: String
    public var scanStatus: String
    public var scanResult: String

    public init(
        id: String = UUID().uuidString,
        name: String = "",
        url: String = "",
        size: Int64 = 0,
        type: String = "other",
        uploadedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        sha256: String = "",
        scanStatus: String = "CLEAN",
        scanResult: String = ""
    ) {
        self.id = id
        self.name = name
        self.url = url
        self.size = size
        self.type = type
        self.uploadedAt = uploadedAt
        self.sha256 = sha256
        self.scanStatus = scanStatus
        self.scanResult = scanResult
    }
}

// MARK: - CO-TECHNICIAN (KTV PHỐI HỢP)
public struct CoTechnician: Identifiable, Codable, Hashable {
    public var id: String { email }
    public var email: String
    public var name: String
    public var phone: String
    public var role: String // ASSISTANT, SPECIALIST
    public var assignedAt: Int64
    public var assignedBy: String
    public var isAcknowledged: Bool
    public var acknowledgedAt: Int64

    public init(
        email: String = "",
        name: String = "",
        phone: String = "",
        role: String = "ASSISTANT",
        assignedAt: Int64 = 0,
        assignedBy: String = "",
        isAcknowledged: Bool = false,
        acknowledgedAt: Int64 = 0
    ) {
        self.email = email
        self.name = name
        self.phone = phone
        self.role = role
        self.assignedAt = assignedAt
        self.assignedBy = assignedBy
        self.isAcknowledged = isAcknowledged
        self.acknowledgedAt = acknowledgedAt
    }
}

// MARK: - HANDOVER RECORD (LỊCH SỬ BÀN GIAO)
public struct HandoverRecord: Identifiable, Codable, Hashable {
    public var id: String { handoverId.isEmpty ? UUID().uuidString : handoverId }
    public var handoverId: String
    public var fromEmail: String
    public var fromName: String
    public var fromTitle: String // KTV, Chuyên viên
    public var toType: String // TECHNICIAN, HELPDESK
    public var toEmail: String
    public var toName: String
    public var toTitle: String // KTV, Chuyên viên, HelpDesk
    public var toCluster: String
    public var reason: String
    public var timestamp: Int64

    public init(
        handoverId: String = UUID().uuidString,
        fromEmail: String = "",
        fromName: String = "",
        fromTitle: String = "KTV",
        toType: String = "",
        toEmail: String = "",
        toName: String = "",
        toTitle: String = "KTV",
        toCluster: String = "",
        reason: String = "",
        timestamp: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.handoverId = handoverId
        self.fromEmail = fromEmail
        self.fromName = fromName
        self.fromTitle = fromTitle
        self.toType = toType
        self.toEmail = toEmail
        self.toName = toName
        self.toTitle = toTitle
        self.toCluster = toCluster
        self.reason = reason
        self.timestamp = timestamp
    }
}

// MARK: - TICKET TRACKING (TỌA ĐỘ VÀ LỘ TRÌNH KTV - ĐỒNG BỘ 1:1 ANDROID TICKETTRACKING)
public struct TicketTracking: Codable, Hashable {
    public var ticketId: String
    public var technicianEmail: String
    public var technicianName: String
    public var technicianPhone: String
    public var currentLat: Double
    public var currentLng: Double
    public var speedKmh: Float
    public var heading: Float
    public var startLat: Double
    public var startLng: Double
    public var startAddress: String
    public var startName: String
    public var destLat: Double
    public var destLng: Double
    public var destAddress: String
    public var destName: String
    public var distanceKm: Double
    public var initialDistanceKm: Double
    public var traveledDistanceKm: Double
    public var etaMinutes: Int
    public var status: String // IDLE, EN_ROUTE, ARRIVED, COMPLETED, CANCELLED, CANCELLED_SELF_RESOLVED, CANCELLED_BY_HELPDESK
    public var lastUpdatedAt: Int64
    public var isGpsLost: Bool
    public var lastGpsLostAt: Int64
    public var isArrivedVerified: Bool
    public var cancelledBy: String
    public var cancelReason: String
    public var cancelledAt: Int64
    public var routeCoordinates: [[Double]]
    public var trailPoints: [[Double]]

    public init(
        ticketId: String = "",
        technicianEmail: String = "",
        technicianName: String = "",
        technicianPhone: String = "",
        currentLat: Double = 0.0,
        currentLng: Double = 0.0,
        speedKmh: Float = 0.0,
        heading: Float = 0.0,
        startLat: Double = 0.0,
        startLng: Double = 0.0,
        startAddress: String = "",
        startName: String = "",
        destLat: Double = 0.0,
        destLng: Double = 0.0,
        destAddress: String = "",
        destName: String = "",
        distanceKm: Double = 0.0,
        initialDistanceKm: Double = 0.0,
        traveledDistanceKm: Double = 0.0,
        etaMinutes: Int = 0,
        status: String = "IDLE",
        lastUpdatedAt: Int64 = 0,
        isGpsLost: Bool = false,
        lastGpsLostAt: Int64 = 0,
        isArrivedVerified: Bool = false,
        cancelledBy: String = "",
        cancelReason: String = "",
        cancelledAt: Int64 = 0,
        routeCoordinates: [[Double]] = [],
        trailPoints: [[Double]] = []
    ) {
        self.ticketId = ticketId
        self.technicianEmail = technicianEmail
        self.technicianName = technicianName
        self.technicianPhone = technicianPhone
        self.currentLat = currentLat
        self.currentLng = currentLng
        self.speedKmh = speedKmh
        self.heading = heading
        self.startLat = startLat
        self.startLng = startLng
        self.startAddress = startAddress
        self.startName = startName
        self.destLat = destLat
        self.destLng = destLng
        self.destAddress = destAddress
        self.destName = destName
        self.distanceKm = distanceKm
        self.initialDistanceKm = initialDistanceKm
        self.traveledDistanceKm = traveledDistanceKm
        self.etaMinutes = etaMinutes
        self.status = status
        self.lastUpdatedAt = lastUpdatedAt
        self.isGpsLost = isGpsLost
        self.lastGpsLostAt = lastGpsLostAt
        self.isArrivedVerified = isArrivedVerified
        self.cancelledBy = cancelledBy
        self.cancelReason = cancelReason
        self.cancelledAt = cancelledAt
        self.routeCoordinates = routeCoordinates
        self.trailPoints = trailPoints
    }
}

// MARK: - SUPPORT TICKET MODEL (ĐỒNG BỘ 1:1 VỚI SUPPORTMODELS.KT TRÊN ANDROID)
public struct SupportTicket: Identifiable, Codable, Hashable {
    public var id: String
    public var ticketCode: String
    public var creatorEmail: String
    public var creatorName: String
    public var creatorPhone: String
    public var creatorUserId: String
    public var creatorLat: Double
    public var creatorLng: Double
    public var creatorAddress: String
    public var subject: String
    public var status: String // OPEN, CLOSED, RESOLVED, CANCELED
    public var category: String // HARDWARE, SOFTWARE, NETWORK, OTHER
    public var priority: String // NORMAL, HIGH, URGENT, CRITICAL
    public var assetId: String
    public var assetName: String
    public var images: [String]
    public var attachments: [AttachmentItem]
    public var createdAt: Int64
    public var lastMessage: String
    public var lastMessageAt: Int64
    public var companyId: String
    public var departmentId: String
    public var donVi: String
    public var initialMessage: String
    public var emailBodyHtml: String
    public var rating: Int
    public var feedback: String
    public var feedbackAt: Int64
    public var parentTicketId: String
    public var assignedTo: String
    public var assignedDepartmentId: String
    public var assignedDepartmentName: String
    public var assignedToEmail: String
    public var assignedToName: String
    public var assignedCluster: String
    public var assignedRegion: String
    public var assignedByEmail: String
    public var assignedAt: Int64
    public var dispatchNote: String
    public var handlingMethod: String // REMOTE, ONSITE
    public var handlingMethodUpdatedAt: Int64
    public var coTechnicians: [CoTechnician]
    public var tracking: TicketTracking?
    public var collaboratorTrackings: [String: TicketTracking]
    public var isAcknowledged: Bool
    public var acknowledgedAt: Int64
    public var acknowledgedBy: String
    public var acknowledgedByName: String
    public var helpdeskAcknowledgedAt: Int64
    public var helpdeskAcknowledgedBy: String
    public var resolvedAt: Int64
    public var resolvedBy: String
    public var resolvedByName: String
    public var resolutionNote: String
    public var resolvedReason: String
    public var closedAt: Int64
    public var closedByEmail: String
    public var closedByName: String
    public var ratingResponse: Int
    public var ratingResolve: Int
    public var ratingAttitude: Int
    public var ratingQuality: Int
    public var ratingRequested: Bool
    public var ratingRequestedAt: Int64
    public var ratingEmailSent: Bool
    public var ratingEmailSentAt: Int64
    public var isAutoRated: Bool
    public var reopenCount: Int
    public var isQualityPassed: Bool
    public var source: String // APP, ZALO, EMAIL
    public var externalSenderId: String
    public var externalThreadId: String
    public var externalChannelName: String
    public var isInvalid: Bool
    public var invalidReason: String
    public var previousRating: Int
    public var previousFeedback: String
    public var isObjectiveExclusion: Bool
    public var objectiveExclusionReason: String
    public var slaPaused: Bool
    public var slaPausedAt: Int64
    public var slaPausedTotalMs: Int64
    public var slaPauseReason: String
    public var slaPausedBy: String
    public var slaPauseRequested: Bool
    public var slaPauseRequestedBy: String
    public var slaPauseRequestReason: String
    public var slaPauseRequiresBossApproval: Bool
    public var slaPauseBossApproverEmails: [String]
    public var isStoreOutageSuspected: Bool
    public var sameUnitBurstCount: Int
    public var possibleDuplicateOf: String
    public var possibleDuplicateCode: String
    public var possibleDuplicateSubject: String
    public var reopenedAt: Int64
    public var reopenedByEmail: String
    public var reopenedByName: String
    public var reopenReason: String
    public var handoverHistory: [HandoverRecord]
    public var lastHandoverType: String
    public var lastHandoverFromName: String
    public var lastHandoverFromCluster: String
    public var lastHandoverFromTeamId: String
    public var lastHandoverFromTeamName: String
    public var lastHandoverFromIsLeader: Bool
    public var lastHandoverFromIsSpecialist: Bool
    public var lastHandoverToIsLeader: Bool
    public var lastHandoverReason: String
    public var lastHandoverAt: Int64
    public var returnedFromTeamIds: [String]
    public var escalationHandedBackToHelpdesk: Bool
    public var returnedToHelpdesk: Bool
    public var assignedApplication: String
    public var assignedGroupEmails: [String]
    public var assignedGroupLeaderEmail: String
    public var assignedRole: String
    public var scope: String // UNIT, DEPARTMENT
    public var toNghiepVu: String
    public var messageCount: Int
    public var hasNewReply: Bool
    public var isThreadActive: Bool
    public var lastSenderName: String
    public var lastSenderEmail: String
    public var conversationId: String
    public var normalizedSubject: String

    public init(
        id: String = "",
        ticketCode: String = "",
        creatorEmail: String = "",
        creatorName: String = "",
        creatorPhone: String = "",
        creatorUserId: String = "",
        creatorLat: Double = 0.0,
        creatorLng: Double = 0.0,
        creatorAddress: String = "",
        subject: String = "",
        status: String = "OPEN",
        category: String = "HARDWARE",
        priority: String = "NORMAL",
        assetId: String = "",
        assetName: String = "",
        images: [String] = [],
        attachments: [AttachmentItem] = [],
        createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        lastMessage: String = "",
        lastMessageAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        companyId: String = "",
        departmentId: String = "",
        donVi: String = "",
        initialMessage: String = "",
        emailBodyHtml: String = "",
        rating: Int = 0,
        feedback: String = "",
        feedbackAt: Int64 = 0,
        parentTicketId: String = "",
        assignedTo: String = "",
        assignedDepartmentId: String = "",
        assignedDepartmentName: String = "",
        assignedToEmail: String = "",
        assignedToName: String = "",
        assignedCluster: String = "",
        assignedRegion: String = "",
        assignedByEmail: String = "",
        assignedAt: Int64 = 0,
        dispatchNote: String = "",
        handlingMethod: String = "",
        handlingMethodUpdatedAt: Int64 = 0,
        coTechnicians: [CoTechnician] = [],
        tracking: TicketTracking? = nil,
        collaboratorTrackings: [String: TicketTracking] = [:],
        isAcknowledged: Bool = false,
        acknowledgedAt: Int64 = 0,
        acknowledgedBy: String = "",
        acknowledgedByName: String = "",
        helpdeskAcknowledgedAt: Int64 = 0,
        helpdeskAcknowledgedBy: String = "",
        resolvedAt: Int64 = 0,
        resolvedBy: String = "",
        resolvedByName: String = "",
        resolutionNote: String = "",
        resolvedReason: String = "",
        closedAt: Int64 = 0,
        closedByEmail: String = "",
        closedByName: String = "",
        ratingResponse: Int = 0,
        ratingResolve: Int = 0,
        ratingAttitude: Int = 0,
        ratingQuality: Int = 0,
        ratingRequested: Bool = false,
        ratingRequestedAt: Int64 = 0,
        ratingEmailSent: Bool = false,
        ratingEmailSentAt: Int64 = 0,
        isAutoRated: Bool = false,
        reopenCount: Int = 0,
        isQualityPassed: Bool = true,
        source: String = "APP",
        externalSenderId: String = "",
        externalThreadId: String = "",
        externalChannelName: String = "",
        isInvalid: Bool = false,
        invalidReason: String = "",
        previousRating: Int = 0,
        previousFeedback: String = "",
        isObjectiveExclusion: Bool = false,
        objectiveExclusionReason: String = "",
        slaPaused: Bool = false,
        slaPausedAt: Int64 = 0,
        slaPausedTotalMs: Int64 = 0,
        slaPauseReason: String = "",
        slaPausedBy: String = "",
        slaPauseRequested: Bool = false,
        slaPauseRequestedBy: String = "",
        slaPauseRequestReason: String = "",
        slaPauseRequiresBossApproval: Bool = false,
        slaPauseBossApproverEmails: [String] = [],
        isStoreOutageSuspected: Bool = false,
        sameUnitBurstCount: Int = 0,
        possibleDuplicateOf: String = "",
        possibleDuplicateCode: String = "",
        possibleDuplicateSubject: String = "",
        reopenedAt: Int64 = 0,
        reopenedByEmail: String = "",
        reopenedByName: String = "",
        reopenReason: String = "",
        handoverHistory: [HandoverRecord] = [],
        lastHandoverType: String = "",
        lastHandoverFromName: String = "",
        lastHandoverFromCluster: String = "",
        lastHandoverFromTeamId: String = "",
        lastHandoverFromTeamName: String = "",
        lastHandoverFromIsLeader: Bool = false,
        lastHandoverFromIsSpecialist: Bool = false,
        lastHandoverToIsLeader: Bool = false,
        lastHandoverReason: String = "",
        lastHandoverAt: Int64 = 0,
        returnedFromTeamIds: [String] = [],
        escalationHandedBackToHelpdesk: Bool = false,
        returnedToHelpdesk: Bool = false,
        assignedApplication: String = "",
        assignedGroupEmails: [String] = [],
        assignedGroupLeaderEmail: String = "",
        assignedRole: String = "TECH",
        scope: String = "UNIT",
        toNghiepVu: String = "",
        messageCount: Int = 1,
        hasNewReply: Bool = false,
        isThreadActive: Bool = false,
        lastSenderName: String = "",
        lastSenderEmail: String = "",
        conversationId: String = "",
        normalizedSubject: String = ""
    ) {
        self.id = id
        self.ticketCode = ticketCode
        self.creatorEmail = creatorEmail
        self.creatorName = creatorName
        self.creatorPhone = creatorPhone
        self.creatorUserId = creatorUserId
        self.creatorLat = creatorLat
        self.creatorLng = creatorLng
        self.creatorAddress = creatorAddress
        self.subject = subject
        self.status = status
        self.category = category
        self.priority = priority
        self.assetId = assetId
        self.assetName = assetName
        self.images = images
        self.attachments = attachments
        self.createdAt = createdAt
        self.lastMessage = lastMessage
        self.lastMessageAt = lastMessageAt
        self.companyId = companyId
        self.departmentId = departmentId
        self.donVi = donVi
        self.initialMessage = initialMessage
        self.emailBodyHtml = emailBodyHtml
        self.rating = rating
        self.feedback = feedback
        self.feedbackAt = feedbackAt
        self.parentTicketId = parentTicketId
        self.assignedTo = assignedTo
        self.assignedDepartmentId = assignedDepartmentId
        self.assignedDepartmentName = assignedDepartmentName
        self.assignedToEmail = assignedToEmail
        self.assignedToName = assignedToName
        self.assignedCluster = assignedCluster
        self.assignedRegion = assignedRegion
        self.assignedByEmail = assignedByEmail
        self.assignedAt = assignedAt
        self.dispatchNote = dispatchNote
        self.handlingMethod = handlingMethod
        self.handlingMethodUpdatedAt = handlingMethodUpdatedAt
        self.coTechnicians = coTechnicians
        self.tracking = tracking
        self.collaboratorTrackings = collaboratorTrackings
        self.isAcknowledged = isAcknowledged
        self.acknowledgedAt = acknowledgedAt
        self.acknowledgedBy = acknowledgedBy
        self.acknowledgedByName = acknowledgedByName
        self.helpdeskAcknowledgedAt = helpdeskAcknowledgedAt
        self.helpdeskAcknowledgedBy = helpdeskAcknowledgedBy
        self.resolvedAt = resolvedAt
        self.resolvedBy = resolvedBy
        self.resolvedByName = resolvedByName
        self.resolutionNote = resolutionNote
        self.resolvedReason = resolvedReason
        self.closedAt = closedAt
        self.closedByEmail = closedByEmail
        self.closedByName = closedByName
        self.ratingResponse = ratingResponse
        self.ratingResolve = ratingResolve
        self.ratingAttitude = ratingAttitude
        self.ratingQuality = ratingQuality
        self.ratingRequested = ratingRequested
        self.ratingRequestedAt = ratingRequestedAt
        self.ratingEmailSent = ratingEmailSent
        self.ratingEmailSentAt = ratingEmailSentAt
        self.isAutoRated = isAutoRated
        self.reopenCount = reopenCount
        self.isQualityPassed = isQualityPassed
        self.source = source
        self.externalSenderId = externalSenderId
        self.externalThreadId = externalThreadId
        self.externalChannelName = externalChannelName
        self.isInvalid = isInvalid
        self.invalidReason = invalidReason
        self.previousRating = previousRating
        self.previousFeedback = previousFeedback
        self.isObjectiveExclusion = isObjectiveExclusion
        self.objectiveExclusionReason = objectiveExclusionReason
        self.slaPaused = slaPaused
        self.slaPausedAt = slaPausedAt
        self.slaPausedTotalMs = slaPausedTotalMs
        self.slaPauseReason = slaPauseReason
        self.slaPausedBy = slaPausedBy
        self.slaPauseRequested = slaPauseRequested
        self.slaPauseRequestedBy = slaPauseRequestedBy
        self.slaPauseRequestReason = slaPauseRequestReason
        self.slaPauseRequiresBossApproval = slaPauseRequiresBossApproval
        self.slaPauseBossApproverEmails = slaPauseBossApproverEmails
        self.isStoreOutageSuspected = isStoreOutageSuspected
        self.sameUnitBurstCount = sameUnitBurstCount
        self.possibleDuplicateOf = possibleDuplicateOf
        self.possibleDuplicateCode = possibleDuplicateCode
        self.possibleDuplicateSubject = possibleDuplicateSubject
        self.reopenedAt = reopenedAt
        self.reopenedByEmail = reopenedByEmail
        self.reopenedByName = reopenedByName
        self.reopenReason = reopenReason
        self.handoverHistory = handoverHistory
        self.lastHandoverType = lastHandoverType
        self.lastHandoverFromName = lastHandoverFromName
        self.lastHandoverFromCluster = lastHandoverFromCluster
        self.lastHandoverFromTeamId = lastHandoverFromTeamId
        self.lastHandoverFromTeamName = lastHandoverFromTeamName
        self.lastHandoverFromIsLeader = lastHandoverFromIsLeader
        self.lastHandoverFromIsSpecialist = lastHandoverFromIsSpecialist
        self.lastHandoverToIsLeader = lastHandoverToIsLeader
        self.lastHandoverReason = lastHandoverReason
        self.lastHandoverAt = lastHandoverAt
        self.returnedFromTeamIds = returnedFromTeamIds
        self.escalationHandedBackToHelpdesk = escalationHandedBackToHelpdesk
        self.returnedToHelpdesk = returnedToHelpdesk
        self.assignedApplication = assignedApplication
        self.assignedGroupEmails = assignedGroupEmails
        self.assignedGroupLeaderEmail = assignedGroupLeaderEmail
        self.assignedRole = assignedRole
        self.scope = scope
        self.toNghiepVu = toNghiepVu
        self.messageCount = messageCount
        self.hasNewReply = hasNewReply
        self.isThreadActive = isThreadActive
        self.lastSenderName = lastSenderName
        self.lastSenderEmail = lastSenderEmail
        self.conversationId = conversationId
        self.normalizedSubject = normalizedSubject
    }

    public var hasReplies: Bool {
        return messageCount > 1 || hasNewReply || isThreadActive || (lastMessageAt > createdAt + 60000)
    }

    public var isReturnedToHelpdesk: Bool {
        let st = status.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if st == "CLOSED" || closedAt > 0 || st == "RESOLVED" || (resolvedAt > 0 && resolvedAt > reopenedAt) {
            return false
        }
        let hasCurrentAssignee =
            !assignedToEmail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            !assignedTo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            !assignedDepartmentId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            isSpecialistAssigned ||
            !assignedGroupEmails.isEmpty
        if hasCurrentAssignee { return false }
        return lastHandoverType.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "TO_HELPDESK" || escalationHandedBackToHelpdesk || returnedToHelpdesk
    }

    public var isReturnedFromL2: Bool {
        guard isReturnedToHelpdesk, !lastHandoverFromIsLeader else { return false }
        let tId = lastHandoverFromTeamId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let tName = lastHandoverFromTeamName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let isTechOrCluster =
            tId == "PCNTT" ||
            tId == "HO" ||
            tId.hasPrefix("CLUSTER_") ||
            tId.hasPrefix("HCM") ||
            tName.contains("PHÒNG CNTT") ||
            tName.contains("CỤM ") ||
            tName == "HO" ||
            tName.contains("TRƯỞNG CỤM")
        if isTechOrCluster && !lastHandoverFromIsSpecialist { return false }
        return lastHandoverFromIsSpecialist || tId.hasPrefix("TO_") || (!tName.isEmpty && !isTechOrCluster)
    }

    public var effectiveSortTime: Int64 {
        if isReturnedToHelpdesk && lastHandoverAt > createdAt {
            return lastHandoverAt
        }
        return createdAt
    }

    public var cleanDisplayCode: String {
        let code = ticketCode.trimmingCharacters(in: .whitespacesAndNewlines)
        if !code.isEmpty && !code.contains("TICKET_") && !code.contains("TK-TICKET") {
            return code.replacingOccurrences(of: "#", with: "")
        }
        let cleanId = id.replacingOccurrences(of: "ticket_", with: "")
            .replacingOccurrences(of: "ticket-", with: "")
            .replacingOccurrences(of: "TK_", with: "")
            .replacingOccurrences(of: "TK-", with: "")
        let sub = cleanId.count >= 8 ? String(cleanId.prefix(8)).uppercased() : cleanId.uppercased()
        let prefix = (source.uppercased() == "EMAIL") ? "EML" : ((departmentId.isEmpty) ? "APP" : "DEP")
        return "\(prefix)-\(sub)"
    }

    public var isRejected: Bool {
        isInvalid || !invalidReason.isEmpty || status.uppercased() == "REJECTED" || status.uppercased() == "TU_CHOI"
    }

    public var isOpen: Bool {
        !isRejected && status.uppercased() != "CLOSED" && closedAt <= 0
    }

    public var isClosed: Bool {
        status.uppercased() == "CLOSED" || closedAt > 0 || isRejected
    }

    public var isReopenedActive: Bool {
        !isRejected && !isClosed && (reopenCount > 0 || reopenedAt > 0) &&
        status.uppercased() != "RESOLVED" &&
        !(reopenedAt > 0 && resolvedAt > reopenedAt)
    }

    public var isResolved: Bool {
        !isRejected && !isClosed && !isReopenedActive && (
            status.uppercased() == "RESOLVED" ||
            (reopenCount == 0 && reopenedAt <= 0 && resolvedAt > 0) ||
            (reopenedAt > 0 && resolvedAt > reopenedAt)
        )
    }

    public var hasAssignee: Bool {
        let hasTech = !assignedTo.trimmingCharacters(in: .whitespaces).isEmpty ||
                      !assignedToEmail.trimmingCharacters(in: .whitespaces).isEmpty ||
                      !coTechnicians.isEmpty
        return hasTech || isSpecialistAssigned
    }

    public var isSelfResolved: Bool {
        resolvedReason.uppercased() == "SELF_RESOLVED" ||
        status.uppercased() == "CANCELLED_SELF_RESOLVED" ||
        tracking?.status.uppercased() == "CANCELLED_SELF_RESOLVED"
    }

    public var isResolvedByHandlerForClose: Bool {
        let st = status.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return st == "RESOLVED" || (resolvedAt > 0 && (reopenedAt <= 0 || resolvedAt > reopenedAt))
    }

    public var isAcceptedByHandler: Bool {
        let trSt = (tracking?.status ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let st = status.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let hasCoAck = coTechnicians.contains { $0.isAcknowledged || ($0.acknowledgedAt > 0 && (reopenedAt <= 0 || $0.acknowledgedAt >= reopenedAt)) }
        let hasCoTrack = collaboratorTrackings.values.contains { ["EN_ROUTE", "ARRIVED", "COMPLETED"].contains($0.status.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()) }
        let hasAck = isAcknowledged ||
            (acknowledgedAt > 0 && (reopenedAt <= 0 || acknowledgedAt >= reopenedAt)) ||
            (reopenedAt <= 0 && (!acknowledgedBy.trimmingCharacters(in: .whitespaces).isEmpty || !acknowledgedByName.trimmingCharacters(in: .whitespaces).isEmpty)) ||
            hasCoAck
        let hasActiveHandling = !handlingMethod.trimmingCharacters(in: .whitespaces).isEmpty ||
            ["EN_ROUTE", "ARRIVED", "COMPLETED"].contains(trSt) ||
            hasCoTrack ||
            ["IN_PROGRESS", "PROCESSING"].contains(st)
        let isRes = st == "RESOLVED" || (resolvedAt > 0 && (reopenedAt <= 0 || resolvedAt > reopenedAt))
        return hasAck || hasActiveHandling || isRes
    }

    public var isAutoRateEligible: Bool {
        if isRejected || isInvalid || !invalidReason.isEmpty || status.uppercased() == "CANCELED" { return false }
        if isSelfResolved || resolvedReason.uppercased() == "BM710_PENDING_FORM" || !hasAssignee { return false }
        if rating >= 1 && rating <= 5 { return false }
        let isDone = status.uppercased() == "CLOSED" || resolvedAt > 0 || ratingRequested || ratingEmailSent
        if !isDone { return false }
        let finishTime = ratingRequestedAt > 0 ? ratingRequestedAt : (ratingEmailSentAt > 0 ? ratingEmailSentAt : (resolvedAt > 0 ? resolvedAt : (closedAt > 0 ? closedAt : (lastMessageAt > 0 ? lastMessageAt : 0))))
        if finishTime <= 0 { return false }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let elapsed = now - finishTime
        return elapsed >= (24 * 3600 * 1000) && isQualityPassed && reopenCount == 0
    }

    public var effectiveRating: Int {
        if isRejected || isInvalid || !invalidReason.isEmpty || status.uppercased() == "CANCELED" { return 0 }
        if isSelfResolved || !hasAssignee { return rating }
        if rating >= 1 && rating <= 5 { return rating }
        if isAutoRated || isAutoRateEligible { return 5 }
        return 0
    }

    public var effectiveFeedback: String {
        if isInvalid || !invalidReason.isEmpty || status.uppercased() == "CANCELED" { return "" }
        if isSelfResolved || !hasAssignee { return feedback }
        if !feedback.isEmpty { return feedback }
        if isAutoRated || isAutoRateEligible {
            return "[Hệ thống tự động ghi nhận Rất hài lòng (5★) sau 24h hoàn tất]"
        }
        return ""
    }

    public var isEffectivelyAutoRated: Bool {
        let st = status.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if isInvalid || !invalidReason.isEmpty || st == "CANCELED" || st == "CANCELLED" || st == "REJECTED" || st == "TU_CHOI" { return false }
        if isAutoRated { return true }
        if isSelfResolved || resolvedReason.uppercased() == "BM710_PENDING_FORM" || !hasAssignee { return false }
        return rating <= 0 && isAutoRateEligible
    }

    public var isSpecialistAssigned: Bool {
        if assignedRole.uppercased() == "TECH" { return false }
        if assignedRole.uppercased() == "SPECIALIST" { return true }
        return !assignedApplication.isEmpty ||
            !toNghiepVu.isEmpty ||
            assignedDepartmentId.uppercased().hasPrefix("TO_") ||
            assignedDepartmentName.localizedCaseInsensitiveContains("Ứng Dụng") ||
            assignedDepartmentName.localizedCaseInsensitiveContains("Nghiệp Vụ") ||
            assignedDepartmentName.localizedCaseInsensitiveContains("Dữ Liệu") ||
            assignedDepartmentName.localizedCaseInsensitiveContains("Hạ Tầng Mạng") ||
            assignedDepartmentName.localizedCaseInsensitiveContains("Bảo Mật")
    }

    public var assigneeTitle: String {
        isSpecialistAssigned ? "Chuyên viên" : "KTV"
    }

    public func isSignatureUrl(_ url: String, fileName: String = "") -> Bool {
        let rawUrl = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawName = fileName.trimmingCharacters(in: .whitespacesAndNewlines)
        if rawUrl.isEmpty && rawName.isEmpty { return false }
        let clean = rawUrl.lowercased().components(separatedBy: "/").last?.components(separatedBy: "?").first ?? ""
        let cleanNoPrefix = clean.replacingOccurrences(of: "^(email|att)_\\d+_\\d+_", with: "", options: .regularExpression)
        let cleanName = rawName.lowercased()
        // Tuyệt đối KHÔNG bao giờ lọc nhầm tệp tài liệu (PDF, Word, Excel, ZIP...) thành ảnh chữ ký email
        let imageExts = [".png", ".jpg", ".jpeg", ".gif", ".webp", ".bmp", ".ico", ".svg"]
        let isImageFile = imageExts.contains(where: { clean.hasSuffix($0) || cleanName.hasSuffix($0) })
        if !isImageFile { return false }
        let signatureKeywords = [
            "signature", "sign", "sigimg", "mysig", "chuky", "chu_ky", "chu-ky", "chữ ký",
            "logo", "icon", "facebook", "zalo", "linkedin", "twitter", "instagram", "youtube",
            "footer", "banner", "divider", "spacer", "pixel", "avatar", "hotline",
            "image001", "image002", "image003", "image004", "image005", "clip_image", "outlook-", "outlookemoji",
            "saigonco-op", "saigoncoop", "coopmart", "coopfood", "vcard"
        ]
        if signatureKeywords.contains(where: { cleanNoPrefix.contains($0) || (!cleanName.isEmpty && cleanName.contains($0)) }) {
            return true
        }
        return false
    }

    public func getLegitimateImages() -> [String] {
        if images.isEmpty { return [] }
        let isEmail = source.uppercased() == "EMAIL" || (!externalSenderId.isEmpty && externalSenderId.contains("@"))
        if !isEmail { return images }
        return images.filter { !isSignatureUrl($0) }
    }

    public var slaTargetMinutes: Int {
        getSlaTargetMinutes()
    }

    public var isWithinQualityTrackingWindow: Bool {
        isWithinQualityTrackingWindow()
    }

    public func getSlaTargetMinutes(deptResolveMinutes: Int? = nil, slaConfig: SlaConfig? = LiveSlaConfigHolder.current) -> Int {
        if let d = deptResolveMinutes {
            if d == 0 { return 0 }
            if d > 0 { return d }
        }
        if let cfg = slaConfig {
            switch priority.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
            case "CRITICAL", "URGENT", "KHANCAP": return cfg.resolveMinutesUrgent
            case "HIGH", "CAO":                   return cfg.resolveMinutesHigh
            case "LOW", "THAP":                   return cfg.resolveMinutesLow
            default:                              return cfg.resolveMinutesNormal
            }
        }
        switch priority.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
        case "CRITICAL", "URGENT", "KHANCAP": return 60
        case "HIGH", "CAO":                   return 240
        case "LOW", "THAP":                   return 2880
        default:                              return 1440
        }
    }

    public func getQualityTrackingWindowHours(slaConfig: SlaConfig? = LiveSlaConfigHolder.current) -> Int64 {
        if let cfg = slaConfig {
            switch priority.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
            case "CRITICAL", "URGENT", "KHANCAP": return Int64(cfg.qualityTrackingHoursUrgent)
            case "HIGH", "CAO":                   return Int64(cfg.qualityTrackingHoursHigh)
            case "LOW", "THAP":                   return Int64(cfg.qualityTrackingHoursLow)
            default:                              return Int64(cfg.qualityTrackingHoursNormal)
            }
        }
        switch priority.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
        case "CRITICAL", "URGENT": return 120
        case "HIGH":               return 72
        case "MEDIUM", "NORMAL":   return 48
        case "LOW":                return 24
        default:                   return 48
        }
    }

    public func isWithinQualityTrackingWindow(eventTimeMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000), slaConfig: SlaConfig? = LiveSlaConfigHolder.current) -> Bool {
        let finishTime = closedAt > 0 ? closedAt : (resolvedAt > 0 ? resolvedAt : 0)
        if finishTime <= 0 { return true }
        let windowMs = getQualityTrackingWindowHours(slaConfig: slaConfig) * 3600 * 1000
        return (eventTimeMs - finishTime) <= windowMs
    }

    public var remainingQualityTrackingHours: Int64 {
        getRemainingQualityTrackingHours()
    }

    public func getRemainingQualityTrackingHours(eventTimeMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000), slaConfig: SlaConfig? = LiveSlaConfigHolder.current) -> Int64 {
        let finishTime = closedAt > 0 ? closedAt : (resolvedAt > 0 ? resolvedAt : 0)
        if finishTime <= 0 { return getQualityTrackingWindowHours(slaConfig: slaConfig) }
        let windowMs = getQualityTrackingWindowHours(slaConfig: slaConfig) * 3600 * 1000
        let elapsedMs = eventTimeMs - finishTime
        let remainMs = max(0, windowMs - elapsedMs)
        return remainMs / (3600 * 1000)
    }

    public func getResolveDurationMinutes() -> Int64 {
        let endTime: Int64
        if resolvedAt > 0 {
            endTime = resolvedAt
        } else if closedAt > 0 {
            endTime = closedAt
        } else if feedbackAt > 0 {
            endTime = feedbackAt
        } else if status.uppercased() == "CLOSED" && lastMessageAt > 0 {
            endTime = lastMessageAt
        } else {
            endTime = Int64(Date().timeIntervalSince1970 * 1000)
        }
        // KTV/Chuyên viên tính thời gian xử lý từ lúc được điều phối (assignedAt).
        // Nếu chưa có điều phối (ticket trực tiếp), tính từ createdAt.
        let startTime = (assignedAt > 0) ? assignedAt : ((createdAt > 0) ? createdAt : endTime)
        let diffMs = max(0, endTime - startTime)
        return diffMs / (60 * 1000)
    }

    public func isSlaBreached(deptResolveMinutes: Int? = nil, slaConfig: SlaConfig? = LiveSlaConfigHolder.current) -> Bool {
        let st = status.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if isInvalid || !invalidReason.isEmpty || st == "CANCELED" || st == "CANCELLED" || st == "REJECTED" || st == "TU_CHOI" {
            return false
        }
        let targetMin = getSlaTargetMinutes(deptResolveMinutes: deptResolveMinutes, slaConfig: slaConfig)
        if targetMin <= 0 { return false }
        let actualMin = getResolveDurationMinutes()
        return actualMin > Int64(targetMin)
    }

    public func isResponseSlaBreached(slaConfig: SlaConfig? = LiveSlaConfigHolder.current) -> Bool {
        let st = status.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if isInvalid || !invalidReason.isEmpty || st == "CANCELED" || st == "CANCELLED" || st == "REJECTED" || st == "TU_CHOI" {
            return false
        }
        let targetMin = slaConfig?.responseMinutesDefault ?? 30
        let respTime: Int64
        if acknowledgedAt > 0 {
            respTime = acknowledgedAt
        } else if assignedAt > 0 {
            respTime = assignedAt
        } else if helpdeskAcknowledgedAt > 0 {
            respTime = helpdeskAcknowledgedAt
        } else if let tr = tracking, tr.status.uppercased() == "ACCEPTED" && tr.lastUpdatedAt > 0 {
            respTime = tr.lastUpdatedAt
        } else {
            respTime = Int64(Date().timeIntervalSince1970 * 1000)
        }
        let diffMs = max(0, respTime - createdAt)
        let diffMinutes = diffMs / (60 * 1000)
        return diffMinutes > Int64(targetMin)
    }

    public func isUserAssigned(email: String) -> Bool {
        let clean = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !clean.isEmpty else { return false }
        let cleanPrefix = clean.components(separatedBy: "@").first ?? clean

        let aEmail = assignedToEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let aEmailPrefix = aEmail.components(separatedBy: "@").first ?? aEmail
        if !aEmail.isEmpty && (aEmail == clean || (!cleanPrefix.isEmpty && aEmailPrefix == cleanPrefix)) {
            return true
        }

        let aTo = assignedTo.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let aToPrefix = aTo.components(separatedBy: "@").first ?? aTo
        if !aTo.isEmpty && (aTo == clean || (!cleanPrefix.isEmpty && aToPrefix == cleanPrefix)) {
            return true
        }

        if coTechnicians.contains(where: {
            let co = $0.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let coPrefix = co.components(separatedBy: "@").first ?? co
            return co == clean || (!cleanPrefix.isEmpty && coPrefix == cleanPrefix)
        }) {
            return true
        }

        if collaboratorTrackings.values.contains(where: {
            let co = $0.technicianEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let coPrefix = co.components(separatedBy: "@").first ?? co
            return co == clean || (!cleanPrefix.isEmpty && coPrefix == cleanPrefix)
        }) {
            return true
        }

        // Hàng đợi chung (Cụm HO / 3 Trưởng cụm / Tổ L2): khi chưa có người tiếp nhận chính
        if aEmail.isEmpty && aTo.isEmpty {
            if assignedGroupEmails.contains(where: {
                let g = $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let gPrefix = g.components(separatedBy: "@").first ?? g
                return !g.isEmpty && (g == clean || (!cleanPrefix.isEmpty && gPrefix == cleanPrefix))
            }) {
                return true
            }
            let gl = assignedGroupLeaderEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let glPrefix = gl.components(separatedBy: "@").first ?? gl
            if !gl.isEmpty && (gl == clean || (!cleanPrefix.isEmpty && glPrefix == cleanPrefix)) {
                return true
            }
        }
        return false
    }

    // MARK: - KIỂM TRA TIẾP NHẬN TOÀN DIỆN (ĐỒNG BỘ 1:1 VỚI ANDROID & DESKTOP)
    public var isEffectivelyAcknowledged: Bool {
        if isAcknowledged || acknowledgedAt > 0 || !acknowledgedBy.isEmpty { return true }
        if !handlingMethod.isEmpty { return true }
        let st = status.uppercased()
        if ["PROCESSING", "IN_PROGRESS", "RESOLVED", "CLOSED"].contains(st) { return true }
        if let tr = tracking, !tr.status.isEmpty && tr.status.uppercased() != "IDLE" { return true }
        return false
    }

    public func isUserAcknowledged(email: String) -> Bool {
        guard !email.isEmpty else { return false }
        let clean = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanPrefix = clean.components(separatedBy: "@").first ?? clean

        // 1. KTV chính
        let aEmail = assignedToEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let aEmailPrefix = aEmail.components(separatedBy: "@").first ?? aEmail
        let aTo = assignedTo.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let aToPrefix = aTo.components(separatedBy: "@").first ?? aTo

        let isPrimary = (!aEmail.isEmpty && (aEmail == clean || (!cleanPrefix.isEmpty && aEmailPrefix == cleanPrefix))) ||
                        (!aTo.isEmpty && (aTo == clean || (!cleanPrefix.isEmpty && aToPrefix == cleanPrefix)))
        if isPrimary {
            return isEffectivelyAcknowledged
        }

        // 2. KTV phối hợp (CoTechnician)
        if let myCo = coTechnicians.first(where: {
            let co = $0.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let coPrefix = co.components(separatedBy: "@").first ?? co
            return co == clean || (!cleanPrefix.isEmpty && coPrefix == cleanPrefix)
        }) {
            return myCo.isAcknowledged || myCo.acknowledgedAt > 0
        }

        // 3. Nếu là vé điều phối theo Cụm / Tổ (chưa gán đích danh) nhưng đã có KTV tiếp nhận
        if isEffectivelyAcknowledged || (!aEmail.isEmpty && !aEmail.contains("null")) {
            return true
        }

        return false
    }

    public func isDispatchedOrHandled() -> Bool {
        if helpdeskAcknowledgedAt > 0 || !helpdeskAcknowledgedBy.isEmpty { return true }
        if isEffectivelyAcknowledged { return true }
        if isClosed || isResolved || isRejected { return true }
        let st = status.uppercased()
        if ["ASSIGNED", "IN_PROGRESS", "PROCESSING", "RESOLVED", "CLOSED"].contains(st) { return true }
        if !assignedToEmail.isEmpty || !assignedToName.isEmpty || !assignedTo.isEmpty { return true }
        if !assignedGroupEmails.isEmpty { return true }
        if !assignedCluster.isEmpty || !assignedRegion.isEmpty { return true }
        if assignedAt > 0 { return true }
        if !handlingMethod.isEmpty { return true }
        return false
    }
}

// MARK: - SUPPORT MESSAGE (CHAT REALTIME)
public struct SupportMessage: Identifiable, Codable, Hashable {
    public var id: String
    public var senderEmail: String
    public var senderName: String
    public var message: String
    public var timestamp: Int64
    public var isAdminReply: Bool
    public var donVi: String
    public var departmentId: String
    public var reactions: [String: String]
    public var avatarUrl: String
    public var isSystemMessage: Bool
    public var isInternal: Bool
    public var attachments: [AttachmentItem]
    public var messageType: String
    public var callId: String
    public var callStatus: String
    public var durationSeconds: Int
    public var callerEmail: String
    public var callerName: String
    public var callerRole: String
    public var calleeEmail: String
    public var calleeName: String
    public var calleeRole: String
    public var isSmartQueue: Bool

    public var text: String {
        get { message }
        set { message = newValue }
    }

    public var isSystem: Bool {
        get { isSystemMessage }
        set { isSystemMessage = newValue }
    }

    public init(
        id: String = UUID().uuidString,
        senderEmail: String = "",
        senderName: String = "",
        message: String = "",
        timestamp: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        isAdminReply: Bool = false,
        donVi: String = "",
        departmentId: String = "",
        reactions: [String: String] = [:],
        avatarUrl: String = "",
        isSystemMessage: Bool = false,
        isInternal: Bool = false,
        attachments: [AttachmentItem] = [],
        messageType: String = "TEXT",
        callId: String = "",
        callStatus: String = "",
        durationSeconds: Int = 0,
        callerEmail: String = "",
        callerName: String = "",
        callerRole: String = "",
        calleeEmail: String = "",
        calleeName: String = "",
        calleeRole: String = "",
        isSmartQueue: Bool = false
    ) {
        self.id = id
        self.senderEmail = senderEmail
        self.senderName = senderName
        self.message = message
        self.timestamp = timestamp
        self.isAdminReply = isAdminReply
        self.donVi = donVi
        self.departmentId = departmentId
        self.reactions = reactions
        self.avatarUrl = avatarUrl
        self.isSystemMessage = isSystemMessage
        self.isInternal = isInternal
        self.attachments = attachments
        self.messageType = messageType
        self.callId = callId
        self.callStatus = callStatus
        self.durationSeconds = durationSeconds
        self.callerEmail = callerEmail
        self.callerName = callerName
        self.callerRole = callerRole
        self.calleeEmail = calleeEmail
        self.calleeName = calleeName
        self.calleeRole = calleeRole
        self.isSmartQueue = isSmartQueue
    }
}

// MARK: - SLA CONFIG (CẤU HÌNH MA TRẬN SLA & THEO DÕI CHẤT LƯỢNG)
public struct SlaConfig: Codable, Hashable {
    public var responseMinutesDefault: Int = 30         // Thời gian phản hồi mặc định (phút)
    public var resolveMinutesUrgent: Int = 120          // Xử lý mức KHẨN CẤP / URGENT (phút = 2h)
    public var resolveMinutesHigh: Int = 240            // Xử lý mức CAO / HIGH (phút = 4h)
    public var resolveMinutesNormal: Int = 480          // Xử lý mức BÌNH THƯỜNG / NORMAL (phút = 8h)
    public var resolveMinutesLow: Int = 1440            // Xử lý mức THẤP / LOW (phút = 24h)
    public var qualityTrackingHoursUrgent: Int = 120    // Theo dõi chất lượng Khẩn cấp (giờ)
    public var qualityTrackingHoursHigh: Int = 72       // Theo dõi chất lượng Cao (giờ)
    public var qualityTrackingHoursNormal: Int = 48     // Theo dõi chất lượng Bình thường (giờ)
    public var qualityTrackingHoursLow: Int = 24        // Theo dõi chất lượng Thấp (giờ)
    public var warningBeforeBreachMinutes: Int = 15     // Cảnh báo âm thanh trước khi trễ (phút)
    public var slaPenaltyPercentDefault: Int = 0         // % Trừ KPI khi vi phạm SLA
    public var enableHelpdeskSla: Bool = true           // Bật/tắt SLA cho Tổng đài tiếp nhận HelpDesk (mặc định true)
    public var enableAutoDispatchOffHours: Bool = true  // Tự động điều phối ngoài ca trực HelpDesk
    public var enableAutoDispatchBusinessHours: Bool = false // Tự động điều phối trong giờ hành chính (Group + Ca + GPS + Online)
    public var autoDispatchUseGpsProximity: Bool = true      // Ưu tiên KTV đứng gần đơn vị nhất theo GPS
    public var enableAutoDispatchMaxConcurrentLimit: Bool = false // Bật/tắt giới hạn phiếu đang mở tối đa / KTV
    public var autoDispatchMaxConcurrentTickets: Int = 3     // Ngưỡng tải tối đa mỗi KTV trong giờ hành chính
    public var autoDispatchOnsiteKtv: Bool = false           // Điều phối tự động luôn cho KTV đang Onsite (BẬT: ẩn nút Về Hub; TẮT: hiện nút Về Hub)
    public var enableUnitEmailAutoDispatch: Bool = false     // Tự động điều phối Email Đơn vị (thuộc Cụm) về KTV Cụm
    public var unitEmailL1Keywords: String = ""              // Từ khóa sự cố hiện trường L1 tùy chỉnh
    public var unitEmailExcludeKeywords: String = ""         // Từ khóa loại trừ giữ tại HelpDesk
    public var helpdeskWeekdayStart: String = "08:00"   // Giờ bắt đầu trực T2 - T6
    public var helpdeskWeekdayEnd: String = "17:30"     // Giờ kết thúc trực T2 - T6
    public var helpdeskSaturdayStart: String = "08:00"  // Giờ bắt đầu trực T7
    public var helpdeskSaturdayEnd: String = "12:00"    // Giờ kết thúc trực T7 (sau 12:00 là ngoài giờ)
    public var specialistAutoDispatchStart: String = "08:30" // Giờ bắt đầu tự đẩy phiếu L2 buổi sáng
    public var ktvSlaStart: String = "07:00"            // Giờ bắt đầu tính SLA KTV hiện trường (Ca 1)
    public var ktvSlaEnd: String = "22:00"              // Giờ kết thúc tính SLA KTV hiện trường (hết Ca 2)
    public var pauseSlaOffHours: Bool = true            // Tạm dừng SLA ngoài giờ làm việc
    public var urgentSla24x7: Bool = false              // Phiếu Khẩn cấp có đếm 24/7 hay tạm dừng ngoài giờ
    public var enableAutoCategoryClassification: Bool = true // Tự động phân loại & tự học Loại sự cố 2 lớp
    public var escalationTimeoutMinutes: Int = 15       // Thời hạn KTV xác nhận tiếp nhận trước khi báo cáo lên Trưởng nhóm Cụm
    public var holidaysList: [String] = [               // Danh sách ngày nghỉ Lễ/Tết do HelpDesk tự điền
        "2026-01-01",
        "2026-04-30 (Giải Phóng Miền Nam)",
        "2026-05-01 (Quốc Tế Lao Động)",
        "2026-09-02 (Quốc Khánh)"
    ]

    public init(
        responseMinutesDefault: Int = 30,
        resolveMinutesUrgent: Int = 120,
        resolveMinutesHigh: Int = 240,
        resolveMinutesNormal: Int = 480,
        resolveMinutesLow: Int = 1440,
        qualityTrackingHoursUrgent: Int = 120,
        qualityTrackingHoursHigh: Int = 72,
        qualityTrackingHoursNormal: Int = 48,
        qualityTrackingHoursLow: Int = 24,
        warningBeforeBreachMinutes: Int = 15,
        slaPenaltyPercentDefault: Int = 0,
        enableHelpdeskSla: Bool = true,
        enableAutoDispatchOffHours: Bool = true,
        enableAutoDispatchBusinessHours: Bool = false,
        autoDispatchUseGpsProximity: Bool = true,
        enableAutoDispatchMaxConcurrentLimit: Bool = false,
        autoDispatchMaxConcurrentTickets: Int = 3,
        autoDispatchOnsiteKtv: Bool = false,
        enableUnitEmailAutoDispatch: Bool = false,
        unitEmailL1Keywords: String = "",
        unitEmailExcludeKeywords: String = "",
        helpdeskWeekdayStart: String = "08:00",
        helpdeskWeekdayEnd: String = "17:30",
        helpdeskSaturdayStart: String = "08:00",
        helpdeskSaturdayEnd: String = "12:00",
        specialistAutoDispatchStart: String = "08:30",
        ktvSlaStart: String = "07:00",
        ktvSlaEnd: String = "22:00",
        pauseSlaOffHours: Bool = true,
        urgentSla24x7: Bool = false,
        enableAutoCategoryClassification: Bool = true,
        escalationTimeoutMinutes: Int = 15,
        holidaysList: [String] = [
            "2026-01-01",
            "2026-04-30 (Giải Phóng Miền Nam)",
            "2026-05-01 (Quốc Tế Lao Động)",
            "2026-09-02 (Quốc Khánh)"
        ]
    ) {
        self.responseMinutesDefault = responseMinutesDefault
        self.resolveMinutesUrgent = resolveMinutesUrgent
        self.resolveMinutesHigh = resolveMinutesHigh
        self.resolveMinutesNormal = resolveMinutesNormal
        self.resolveMinutesLow = resolveMinutesLow
        self.qualityTrackingHoursUrgent = qualityTrackingHoursUrgent
        self.qualityTrackingHoursHigh = qualityTrackingHoursHigh
        self.qualityTrackingHoursNormal = qualityTrackingHoursNormal
        self.qualityTrackingHoursLow = qualityTrackingHoursLow
        self.warningBeforeBreachMinutes = warningBeforeBreachMinutes
        self.slaPenaltyPercentDefault = slaPenaltyPercentDefault
        self.enableHelpdeskSla = enableHelpdeskSla
        self.enableAutoDispatchOffHours = enableAutoDispatchOffHours
        self.enableAutoDispatchBusinessHours = enableAutoDispatchBusinessHours
        self.autoDispatchUseGpsProximity = autoDispatchUseGpsProximity
        self.enableAutoDispatchMaxConcurrentLimit = enableAutoDispatchMaxConcurrentLimit
        self.autoDispatchMaxConcurrentTickets = autoDispatchMaxConcurrentTickets
        self.autoDispatchOnsiteKtv = autoDispatchOnsiteKtv
        self.enableUnitEmailAutoDispatch = enableUnitEmailAutoDispatch
        self.unitEmailL1Keywords = unitEmailL1Keywords
        self.unitEmailExcludeKeywords = unitEmailExcludeKeywords
        self.helpdeskWeekdayStart = helpdeskWeekdayStart
        self.helpdeskWeekdayEnd = helpdeskWeekdayEnd
        self.helpdeskSaturdayStart = helpdeskSaturdayStart
        self.helpdeskSaturdayEnd = helpdeskSaturdayEnd
        self.specialistAutoDispatchStart = specialistAutoDispatchStart
        self.ktvSlaStart = ktvSlaStart
        self.ktvSlaEnd = ktvSlaEnd
        self.pauseSlaOffHours = pauseSlaOffHours
        self.urgentSla24x7 = urgentSla24x7
        self.enableAutoCategoryClassification = enableAutoCategoryClassification
        self.escalationTimeoutMinutes = escalationTimeoutMinutes
        self.holidaysList = holidaysList
    }
}

/// Bộ nhớ trạng thái SLA & bán kính đến nơi live đồng bộ từ Web
public final class LiveSlaConfigHolder {
    public static var current: SlaConfig = SlaConfig()
    public static var arrivalRadiusMeters: Double = 150.0
}

/// Bộ tính SLA theo Giờ làm việc (UTC+7 — đồng bộ 1:1 với Server, Web, Desktop, Android)
public enum SlaWorkingHoursCalculator {
    private static let vnOffsetMs: Int64 = 7 * 3600 * 1000
    private static let dayMs: Int64 = 24 * 3600 * 1000

    public static func parseClockMinutes(_ clockStr: String?, defH: Int, defM: Int) -> Int {
        let parts = (clockStr ?? "").trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":")
        guard parts.count >= 2 else { return defH * 60 + defM }
        let hh = min(23, max(0, Int(parts[0]) ?? defH))
        let mm = min(59, max(0, Int(parts[1].prefix(2)) ?? defM))
        return hh * 60 + mm
    }

    private static func epochDayToYmd(_ z0: Int64) -> (Int, Int, Int) {
        let z = z0 + 719468
        let era = (z >= 0 ? z : z - 146096) / 146097
        let doe = z - era * 146097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        let y = yoe + era * 400
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp + (mp < 10 ? 3 : -9)
        return (Int(y + (m <= 2 ? 1 : 0)), Int(m), Int(d))
    }

    private static func epochDayToDow(_ epochDay: Int64) -> Int {
        let r = Int((epochDay + 4) % 7)
        return r < 0 ? r + 7 : r
    }

    private static func isHoliday(_ epochDay: Int64, holidaysList: [String]) -> Bool {
        guard !holidaysList.isEmpty else { return false }
        let (y, m, d) = epochDayToYmd(epochDay)
        let yyyyMmDd = String(format: "%04d-%02d-%02d", y, m, d)
        let ddMm = String(format: "%02d/%02d", d, m)
        let dM = "\(d)/\(m)"
        for h in holidaysList {
            let c = h.trimmingCharacters(in: .whitespacesAndNewlines)
            if c.isEmpty { continue }
            let token = c.split(whereSeparator: { $0 == " " || $0 == "(" || $0 == "\t" }).first.map(String.init) ?? ""
            if token == yyyyMmDd || token == ddMm || token == dM { return true }
        }
        return false
    }

    public static func resolveTicketSlaMode(ticket: SupportTicket, forResponseP1: Bool = false) -> String {
        if forResponseP1 { return "BUSINESS" }
        let isSpec = ticket.isSpecialistAssigned ||
            ticket.assignedRole.uppercased() == "SPECIALIST" ||
            ticket.assignedDepartmentId.uppercased().hasPrefix("TO_")
        if isSpec { return "BUSINESS" }
        let hasField = !ticket.assignedToEmail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            !ticket.assignedTo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            !ticket.assignedCluster.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            !ticket.assignedGroupEmails.isEmpty
        return hasField ? "KTV" : "BUSINESS"
    }

    public static func shouldPauseOffHours(priority: String, cfg: SlaConfig) -> Bool {
        if !cfg.pauseSlaOffHours { return false }
        if cfg.urgentSla24x7 {
            let p = priority.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if p == "URGENT" || p == "CRITICAL" || p == "KHANCAP" || p == "KHAN_CAP" { return false }
        }
        return true
    }

    private static func dayIntervalMin(_ epochDay: Int64, mode: String, cfg: SlaConfig) -> (Int, Int)? {
        if mode == "KTV" {
            let s = parseClockMinutes(cfg.ktvSlaStart, defH: 7, defM: 0)
            let e = parseClockMinutes(cfg.ktvSlaEnd, defH: 22, defM: 0)
            return e > s ? (s, e) : nil
        }
        let dow = epochDayToDow(epochDay)
        if dow == 0 || isHoliday(epochDay, holidaysList: cfg.holidaysList) { return nil }
        if dow == 6 {
            let s = parseClockMinutes(cfg.helpdeskSaturdayStart, defH: 8, defM: 0)
            let e = parseClockMinutes(cfg.helpdeskSaturdayEnd, defH: 12, defM: 0)
            return e > s ? (s, e) : nil
        }
        let s = parseClockMinutes(cfg.helpdeskWeekdayStart, defH: 8, defM: 0)
        let e = parseClockMinutes(cfg.helpdeskWeekdayEnd, defH: 17, defM: 30)
        return e > s ? (s, e) : nil
    }

    public static func computeWorkingMs(startMs: Int64, endMs: Int64, mode: String, priority: String, cfg: SlaConfig = LiveSlaConfigHolder.current) -> Int64 {
        guard startMs > 0, endMs > startMs else { return 0 }
        if !shouldPauseOffHours(priority: priority, cfg: cfg) { return endMs - startMs }
        let startDay = (startMs + vnOffsetMs) / dayMs
        let endDay = (endMs + vnOffsetMs) / dayMs
        var totalMs: Int64 = 0
        var days = 0
        var day = startDay
        while day <= endDay && days < 366 {
            if let interval = dayIntervalMin(day, mode: mode, cfg: cfg) {
                let dayUtcStart = day * dayMs - vnOffsetMs
                let winStart = dayUtcStart + Int64(interval.0) * 60_000
                let winEnd = dayUtcStart + Int64(interval.1) * 60_000
                let oStart = max(startMs, winStart)
                let oEnd = min(endMs, winEnd)
                if oEnd > oStart { totalMs += (oEnd - oStart) }
            }
            day += 1
            days += 1
        }
        return totalMs
    }

    public static func isWithinWorkingHours(nowMs: Int64, mode: String, priority: String, cfg: SlaConfig = LiveSlaConfigHolder.current) -> Bool {
        if !shouldPauseOffHours(priority: priority, cfg: cfg) { return true }
        let vnMs = nowMs + vnOffsetMs
        let day = vnMs / dayMs
        guard let interval = dayIntervalMin(day, mode: mode, cfg: cfg) else { return false }
        let curMin = Int((vnMs % dayMs) / 60_000)
        return curMin >= interval.0 && curMin < interval.1
    }
}
