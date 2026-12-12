import Foundation

struct MCPConnection: Identifiable, Equatable {
    let id: UUID
    let session: UUID
    let client: MCPClientIdentity
    let connectedAt: Date
}

enum MCPErrorCode: String, Error {
    case stableAppMissing, conflict
}

enum MCPApprovalResolution {
    case approvedStaged, applied, rolledBack, denied, cancelled, expired
    case authorizationRevoked, conflict, busy, failed(MCPErrorCode)
}
enum MCPPendingApprovalResult {
    case resolved(MCPApprovalResolution), alreadyResolved(MCPApprovalResolution), stale
}

enum MCPApprovalAction: Equatable {
    case trashSongs, deleteSections, clearSections, deleteAnnotations, deleteIdeas
    case disbandFolders, trashFolderContents, rollbackWork, changeGeneralSetting
}
enum MCPApprovalTargetKind: Equatable { case song, folder, section, annotation, idea, workRound, setting }
enum MCPApprovalEffect: Equatable { case stagedUntilCommit, immediateAfterApproval }
enum MCPGeneralSettingChange: Equatable {
    case theme(previous: String, requested: String)
    case fontScale(previous: Double, requested: Double)
    case language(previous: String?, requested: String?)
}

struct MCPApprovalTargetSummary: Equatable {
    let action: MCPApprovalAction
    let kind: MCPApprovalTargetKind
    let savedLabel: String?
    let savedPath: String?
    let draftLabel: String?
    let draftPath: String?
    let itemCount: Int
    let destinationPath: String?
    let detailLines: [String]
    let actionLabel: String?

    init(
        action: MCPApprovalAction,
        kind: MCPApprovalTargetKind,
        savedLabel: String?,
        savedPath: String?,
        draftLabel: String?,
        draftPath: String?,
        itemCount: Int,
        destinationPath: String? = nil,
        detailLines: [String] = [],
        actionLabel: String? = nil
    ) {
        self.action = action
        self.kind = kind
        self.savedLabel = savedLabel
        self.savedPath = savedPath
        self.draftLabel = draftLabel
        self.draftPath = draftPath
        self.itemCount = itemCount
        self.destinationPath = destinationPath
        self.detailLines = detailLines
        self.actionLabel = actionLabel
    }
}

struct MCPPendingApprovalSummary {
    let id: UUID
    let source: MCPClientIdentity
    let verifiedScope: MCPScope
    let verifiedScopeLabel: String?
    let actions: [MCPApprovalAction]
    let targets: [MCPApprovalTargetSummary]
    let effect: MCPApprovalEffect
    let settingsChange: MCPGeneralSettingChange?
    let untrustedReason: String?
    let expiresAt: Date

    init(
        id: UUID,
        source: MCPClientIdentity,
        verifiedScope: MCPScope,
        verifiedScopeLabel: String? = nil,
        actions: [MCPApprovalAction],
        targets: [MCPApprovalTargetSummary],
        effect: MCPApprovalEffect,
        settingsChange: MCPGeneralSettingChange?,
        untrustedReason: String?,
        expiresAt: Date
    ) {
        self.id = id
        self.source = source
        self.verifiedScope = verifiedScope
        self.verifiedScopeLabel = verifiedScopeLabel
        self.actions = actions
        self.targets = targets
        self.effect = effect
        self.settingsChange = settingsChange
        self.untrustedReason = untrustedReason
        self.expiresAt = expiresAt
    }
}

struct MCPManagementSnapshot {
    var enabled = false
    var listening = false
    var connections: [MCPConnection] = []
    var pendingApprovalSummary: MCPPendingApprovalSummary?
}

extension MCPPendingApprovalResult {
    static func decide(id: UUID, pending: UUID?, previous: MCPApprovalResolution?,
                       resolve: () -> MCPApprovalResolution?) -> Self {
        if let previous { return .alreadyResolved(previous) }
        guard id == pending, let result = resolve() else { return .stale }
        return .resolved(result)
    }
}
