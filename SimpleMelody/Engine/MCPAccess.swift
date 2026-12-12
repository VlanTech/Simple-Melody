import Foundation
import CryptoKit
import LocalAuthentication
import Security

enum MCPScope: Hashable, Codable {
    case songs(Set<UUID>)
    case folders(Set<UUID>, includeChildren: Bool)
    case library

    // Single-folder call sites and previously stored policies use the same scope.
    static func folder(_ id: UUID, includeChildren: Bool) -> Self {
        .folders([id], includeChildren: includeChildren)
    }

    var includesActiveSongs: Bool {
        switch self {
        case .library: return true
        case .folders(let ids, _), .songs(let ids): return !ids.isEmpty
        }
    }

    // The caller supplies a validated chain, immediate parent first.
    func containsFolder(in ancestry: [UUID]) -> Bool {
        switch self {
        case .library: return true
        case .songs: return false
        case .folders(let ids, let includeChildren):
            return includeChildren ? ancestry.contains(where: ids.contains) : ancestry.first.map(ids.contains) == true
        }
    }

    func containsSong(_ id: UUID, folderAncestry: [UUID]) -> Bool {
        if case .songs(let ids) = self { return ids.contains(id) }
        return containsFolder(in: folderAncestry)
    }

    private enum CodingKeys: String, CodingKey { case songs, folder, folders, library }
    private enum ValueKeys: String, CodingKey {
        case value = "_0"
        case includeChildren
    }

    init(from decoder: Decoder) throws {
        let scope = try decoder.container(keyedBy: CodingKeys.self)
        guard scope.allKeys.count == 1, let kind = scope.allKeys.first else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Expected one MCP scope"))
        }
        let values = try scope.nestedContainer(keyedBy: ValueKeys.self, forKey: kind)
        switch kind {
        case .library:
            self = .library
        case .songs:
            self = .songs(try values.decode(Set<UUID>.self, forKey: .value))
        case .folder:
            self = .folder(try values.decode(UUID.self, forKey: .value),
                           includeChildren: try values.decode(Bool.self, forKey: .includeChildren))
        case .folders:
            self = .folders(try values.decode(Set<UUID>.self, forKey: .value),
                            includeChildren: try values.decode(Bool.self, forKey: .includeChildren))
        }
    }

    func encode(to encoder: Encoder) throws {
        var scope = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .library:
            _ = scope.nestedContainer(keyedBy: ValueKeys.self, forKey: .library)
        case .songs(let ids):
            var values = scope.nestedContainer(keyedBy: ValueKeys.self, forKey: .songs)
            try values.encode(ids, forKey: .value)
        case .folders(let ids, let includeChildren):
            if ids.count == 1, let id = ids.first {
                var values = scope.nestedContainer(keyedBy: ValueKeys.self, forKey: .folder)
                try values.encode(id, forKey: .value)
                try values.encode(includeChildren, forKey: .includeChildren)
            } else {
                var values = scope.nestedContainer(keyedBy: ValueKeys.self, forKey: .folders)
                try values.encode(ids.sorted(by: { $0.uuidString < $1.uuidString }), forKey: .value)
                try values.encode(includeChildren, forKey: .includeChildren)
            }
        }
    }
}

enum MCPWritePermission: String, Codable, CaseIterable, Hashable, Identifiable {
    case editSongs, createSongs, createFolders, organize, trashSongs
    case deleteAnnotations, deleteIdeas, deleteFolders
    case deleteSections, clearSections

    var id: String { rawValue }
    var title: String {
        switch self {
        case .editSongs: return L("编辑歌曲")
        case .createSongs: return L("新建或复制歌曲")
        case .createFolders: return L("mcp.permission.createFolders")
        case .organize: return L("移动和排序歌曲")
        case .trashSongs: return L("申请移到回收站")
        case .deleteAnnotations: return L("申请删除注音")
        case .deleteIdeas: return L("申请删除灵感")
        case .deleteFolders: return L("申请删除普通文件夹")
        case .deleteSections: return L("删除歌词段落")
        case .clearSections: return L("删除最后一段或清空全部段落")
        }
    }

    var supportsAutomaticApproval: Bool { self == .deleteSections || self == .clearSections }

    var requiresFolderOrLibraryScope: Bool {
        self == .createSongs || self == .createFolders || self == .organize || self == .deleteFolders
    }

    func available(in scope: MCPScope) -> Bool {
        guard scope.includesActiveSongs else { return false }
        if case .songs = scope {
            return !requiresFolderOrLibraryScope
        }
        return true
    }
}

struct MCPPolicy: Codable, Equatable {
    var scope: MCPScope = .songs([])
    var writes: Set<MCPWritePermission> = []
    var automatic: Set<MCPWritePermission> = []
    var canReadTrash = false
    var canRequestSettings = false

    var effective: Self {
        var policy = self
        policy.writes = writes.filter { $0.available(in: scope) }
        policy.automatic = automatic.intersection(policy.writes).filter(\.supportsAutomaticApproval)
        return policy
    }

    /// The old file encoded an alternating source/grant array. A keyed form is
    /// also accepted. Only overlapping authorizations carry forward.
    static func migrate(_ data: Data) throws -> Self {
        let decoder = JSONDecoder()
        let grants: [LegacyGrant]
        if let dictionary = try? decoder.decode([String: LegacyGrant].self, from: data) {
            grants = Array(dictionary.values)
        } else {
            let list = try decoder.decode(LegacyGrants.self, from: data)
            grants = list.grants
        }
        guard let first = grants.first, !grants.contains(where: { $0.paused == true }) else { return .init() }
        return grants.dropFirst().reduce(first.policy) { policy, grant in
            let next = grant.policy
            return Self(scope: policy.scope.intersection(next.scope),
                        writes: policy.writes.intersection(next.writes),
                        automatic: policy.automatic.intersection(next.automatic),
                        canReadTrash: policy.canReadTrash && next.canReadTrash,
                        canRequestSettings: policy.canRequestSettings && next.canRequestSettings)
        }.effective
    }

    private struct LegacyGrant: Decodable {
        let scope: MCPScope
        let paused: Bool?
        let permissions: Set<MCPWritePermission>?
        let automaticDeletions: Set<MCPWritePermission>?
        let trashRead: Bool?
        let settingsRequests: Bool?

        var policy: MCPPolicy {
            MCPPolicy(scope: scope, writes: permissions ?? [], automatic: automaticDeletions ?? [],
                      canReadTrash: trashRead == true, canRequestSettings: settingsRequests == true)
        }
    }

    private struct LegacyGrants: Decodable {
        let grants: [LegacyGrant]

        init(from decoder: Decoder) throws {
            var list = try decoder.unkeyedContainer()
            var grants: [LegacyGrant] = []
            while !list.isAtEnd {
                _ = try list.decode(String.self)
                grants.append(try list.decode(LegacyGrant.self))
            }
            self.grants = grants
        }
    }
}

private extension MCPScope {
    func intersection(_ other: Self) -> Self {
        switch (self, other) {
        case (.library, _): return other
        case (_, .library): return self
        case let (.songs(left), .songs(right)): return .songs(left.intersection(right))
        case let (.folders(left, children), .folders(right, otherChildren)):
            return .folders(left.intersection(right), includeChildren: children && otherChildren)
        default: return .songs([])
        }
    }
}

struct MCPPermit {
    let source: MCPClientIdentity
    let session: UUID
    let generation: UUID
    let key: SymmetricKey
    let policy: MCPPolicy

    var scope: MCPScope { policy.scope }
    var writes: Set<MCPWritePermission> { policy.writes }
    var automatic: Set<MCPWritePermission> { policy.automatic }
    var canReadTrash: Bool { policy.canReadTrash }
    var canRequestSettings: Bool { policy.canRequestSettings }
}

enum MCPAccessError: Error {
    case credential(OSStatus)
    case retiredCredential(OSStatus)
}

struct MCPKeychain {
    let service: String

    private func query(_ id: UUID) -> [String: Any] {
        let context = LAContext()
        context.interactionNotAllowed = true
        return [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: id.uuidString,
         kSecUseAuthenticationContext as String: context]
    }

    func create(_ id: UUID) throws -> Data {
        var bytes = Data(count: 32)
        let randomStatus = bytes.withUnsafeMutableBytes {
            SecRandomCopyBytes(kSecRandomDefault, $0.count, $0.baseAddress!)
        }
        guard randomStatus == errSecSuccess else { throw MCPAccessError.credential(randomStatus) }
        var attributes = query(id)
        attributes[kSecValueData as String] = bytes
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else { throw MCPAccessError.credential(status) }
        return bytes
    }

    func read(_ id: UUID) throws -> Data {
        var attributes = query(id)
        attributes[kSecReturnData as String] = true
        attributes[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(attributes as CFDictionary, &value)
        guard status == errSecSuccess, let bytes = value as? Data, bytes.count == 32 else {
            throw MCPAccessError.credential(status)
        }
        return bytes
    }

    func remove(_ id: UUID) throws {
        let status = SecItemDelete(query(id) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw MCPAccessError.retiredCredential(status)
        }
    }
}

/// Authorizes authenticated local bridge sessions against the current shared policy.
final class MCPAccess: @unchecked Sendable {
    private struct Channel {
        let connection: MCPConnection
        let key = SymmetricKey(size: .bits256)
    }

    private let lock = NSLock()
    private let file: URL
    private var policy: MCPPolicy
    private var generation = UUID()
    private var channels: [UUID: Channel] = [:]
    private var disconnected: Set<UUID> = []
    private var invalidBefore = ContinuousClock.now

    init(file: URL, legacyFile: URL) throws {
        self.file = file
        if let data = try Self.read(file) {
            policy = try JSONDecoder().decode(MCPPolicy.self, from: data).effective
        } else if let data = try Self.read(legacyFile) {
            policy = (try? MCPPolicy.migrate(data)) ?? .init()
            try Self.save(policy, to: file)
        } else {
            policy = .init()
        }
    }

    func snapshot() -> (MCPPolicy, [MCPConnection]) {
        lock.withLock {
            (policy, channels.values.map(\.connection).sorted { $0.connectedAt > $1.connectedAt })
        }
    }

    func connect(client: MCPClientIdentity, session: UUID, channel: UUID,
                 opened: ContinuousClock.Instant) -> MCPConnection? {
        lock.withLock {
            guard opened >= invalidBefore, !disconnected.contains(session),
                  channels[channel] == nil else { return nil }
            let connection = MCPConnection(id: channel, session: session, client: client, connectedAt: Date())
            channels[channel] = Channel(connection: connection)
            return connection
        }
    }

    func permit(channel: UUID) -> MCPPermit? {
        lock.withLock {
            guard let channel = channels[channel] else { return nil }
            return MCPPermit(source: channel.connection.client, session: channel.connection.session,
                             generation: generation, key: channel.key, policy: policy)
        }
    }

    func isCurrent(_ permit: MCPPermit, channel: UUID) -> Bool {
        lock.withLock {
            generation == permit.generation && channels[channel]?.connection.session == permit.session
        }
    }

    func update(_ policy: MCPPolicy) throws {
        try lock.withLock {
            let effective = policy.effective
            guard effective != self.policy else { return }
            try Self.save(effective, to: file)
            self.policy = effective
            generation = UUID()
        }
    }

    func disconnect(_ channel: UUID) {
        lock.withLock { channels[channel] = nil }
    }

    func disconnectLocally(_ channel: UUID) {
        lock.withLock {
            guard let connection = channels.removeValue(forKey: channel)?.connection else { return }
            disconnected.insert(connection.session)
        }
    }

    func resetConnections() {
        lock.withLock {
            invalidBefore = .now
            channels.removeAll()
        }
    }

    private static func read(_ file: URL) throws -> Data? {
        do { return try Data(contentsOf: file) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return nil }
    }

    private static func save(_ policy: MCPPolicy, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(policy).write(to: file, options: .atomic)
    }
}

/// 最小活动记录动作枚举：严格结构化，绝不保存歌曲标题、目录名、歌词、译文、笔记、灵感正文或对方理由。
enum MCPActivityAction: String, Codable, Equatable {
    case connected
    case workCommitted = "work_committed"
    case workCancelled = "work_cancelled"
    case workRolledBack = "work_rolled_back"
    case approvalTrash = "approval_trash"
    case approvalDeleteSections = "approval_delete_sections"
    case approvalDeleteAnnotations = "approval_delete_annotations"
    case approvalDeleteIdeas = "approval_delete_ideas"
    case approvalDeleteFolders = "approval_delete_folders"
    case approvalRollback = "approval_rollback"
    case approvalSettings = "approval_settings"

    var title: String {
        switch self {
        case .connected: return L("已连接")
        case .workCommitted: return L("提交工作轮")
        case .workCancelled: return L("取消工作轮")
        case .workRolledBack: return L("回滚工作轮")
        case .approvalTrash: return L("申请移到回收站")
        case .approvalDeleteSections: return L("申请删除段落")
        case .approvalDeleteAnnotations: return L("申请删除注音")
        case .approvalDeleteIdeas: return L("申请删除灵感")
        case .approvalDeleteFolders: return L("申请删除文件夹")
        case .approvalRollback: return L("申请回滚工作轮")
        case .approvalSettings: return L("申请修改设置")
        }
    }
}

enum MCPActivityOutcome: String, Codable, Equatable {
    case succeeded
    case approved
    case denied
    case expired
    case cancelled
    case rateLimited = "rate_limited"
    case conflict

    var title: String {
        switch self {
        case .succeeded: return L("已完成")
        case .approved: return L("已批准")
        case .denied: return L("已拒绝")
        case .expired: return L("已过期")
        case .cancelled: return L("已取消")
        case .rateLimited: return L("已限频")
        case .conflict: return L("已冲突")
        }
    }
}

struct MCPActivityEntry: Identifiable, Codable, Equatable {
    let id: UUID
    let timestamp: Date
    let source: MCPClientIdentity
    let action: MCPActivityAction
    let outcome: MCPActivityOutcome
    let songCount: Int?
    let folderCount: Int?

    init(id: UUID = UUID(), timestamp: Date = Date(), source: MCPClientIdentity, action: MCPActivityAction,
         outcome: MCPActivityOutcome, songCount: Int? = nil, folderCount: Int? = nil) {
        self.id = id
        self.timestamp = timestamp
        self.source = source
        self.action = action
        self.outcome = outcome
        self.songCount = songCount
        self.folderCount = folderCount
    }

    private enum CodingKeys: String, CodingKey { case id, timestamp, source, action, outcome, songCount, folderCount }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        id = try fields.decode(UUID.self, forKey: .id)
        timestamp = try fields.decode(Date.self, forKey: .timestamp)
        if let identity = try? fields.decode(MCPClientIdentity.self, forKey: .source) {
            source = identity
        } else {
            source = MCPClientIdentity.fromLegacySource(try fields.decode(String.self, forKey: .source))
        }
        action = try fields.decode(MCPActivityAction.self, forKey: .action)
        outcome = try fields.decode(MCPActivityOutcome.self, forKey: .outcome)
        songCount = try fields.decodeIfPresent(Int.self, forKey: .songCount)
        folderCount = try fields.decodeIfPresent(Int.self, forKey: .folderCount)
    }

}

/// 持久化最小活动日志存储（最多保留最近 50 条，排除备份，支持彻底清除）。
final class MCPActivityStore {
    static let maxEntries = 50
    let file: URL
    private(set) var entries: [MCPActivityEntry]

    init(file: URL) {
        self.file = file
        do {
            let data = try Data(contentsOf: file)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let decoded = try decoder.decode([StoredEntry].self, from: data)
            entries = Array(decoded.compactMap(\.entry).prefix(Self.maxEntries))
        } catch {
            entries = []
        }
    }

    @discardableResult
    func append(_ entry: MCPActivityEntry) -> [MCPActivityEntry] {
        var next = entries
        next.insert(entry, at: 0)
        if next.count > Self.maxEntries {
            next = Array(next.prefix(Self.maxEntries))
        }
        entries = next
        persist()
        return entries
    }

    private struct StoredEntry: Decodable {
        let entry: MCPActivityEntry?
        init(from decoder: Decoder) { entry = try? MCPActivityEntry(from: decoder) }
    }

    func clearConnections() -> [MCPActivityEntry] {
        entries.removeAll { $0.action == .connected }
        persist()
        return entries
    }

    func clear() {
        entries = []
        if FileManager.default.fileExists(atPath: file.path) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private func persist() {
        do {
            let directory = file.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(entries)
            try data.write(to: file, options: .atomic)
            var target = file
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? target.setResourceValues(values)
        } catch { /* 活动日志持久化失败不影响曲库数据与主流程 */ }
    }
}
