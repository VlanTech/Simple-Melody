import CoreFoundation
import CryptoKit
import Foundation
import SwiftData

enum MCPWorkError: String, Error {
    case invalid_arguments, permission_denied, unavailable_or_missing, conflict
    case backup_unavailable, backup_too_large, order_limit, order_baseline_unavailable, library_unavailable, busy
}

/// 携带结构化引导信息的错误，用于向调用方给出可执行的下一步工具与目标 ID。
struct MCPWorkDetailError: Error {
    let status: String
    let detail: [String: Any]
}

@MainActor
struct MCPWorkLibrary {
    typealias Folder = LibraryArchive.Folder

    struct SongPlacement: Codable, Equatable, Hashable {
        let folderID: UUID?
        let order: Int

        init(_ song: Song) {
            folderID = song.folder?.id
            order = song.sortOrder
        }

        init(_ song: SongContentSnapshot) {
            folderID = song.folderID
            order = song.sortOrder
        }
    }

    struct FolderPlacement: Codable, Equatable, Hashable {
        let parentID: UUID?
        let order: Int

        init(_ folder: SongFolder) {
            parentID = folder.parent?.id
            order = folder.sortOrder
        }

        init(_ folder: Folder) {
            parentID = folder.parentID
            order = folder.sortOrder
        }
    }

    /// 文件夹删除/解散获批时刻记录的正式库完整子树基线与同轮已披露草稿边界，用于提交前防漂移校验。
    struct ApprovedFolderSubtree: Codable, Equatable {
        let targetID: UUID
        let mode: String
        let destinationAncestry: [Folder]
        let officialFolders: [UUID: Folder]
        let officialSongFingerprints: [UUID: Data]
        let draftFolderIDs: Set<UUID>
        let draftSongIDs: Set<UUID>
    }

    struct Delta: Codable, Equatable {
        var beforeSongs: [UUID: SongContentSnapshot] = [:]
        var songs: [UUID: SongContentSnapshot] = [:]
        var folders: [UUID: Folder] = [:]
        var beforeFolders: [UUID: Folder]?
        var deletedFolders: Set<UUID>?
        var lineLanguages: [UUID: [String]]?
        // A section's translation must have been supplied after its final lyric edit.
        var currentTranslations: Set<UUID>?
        var approvedTrash: Set<UUID>?
        var sectionDeletes: [UUID: [MCPWritePermission: Set<UUID>]]?
        var annotationDeletes: [UUID: [UUID: Set<UUID>]]?
        var ideaDeletes: [UUID: Set<UUID>]?
        // Stored in committed receipts for rounds that change existing placements.
        var rollbackNeighbors: [UUID: SongPlacement]?
        var rollbackSharedPositions: [UUID: SongPlacement]?
        var rollbackFolderNeighbors: [UUID: FolderPlacement]?
        var rollbackFolderSharedPositions: [UUID: FolderPlacement]?
        // Stored in active drafts between approval and commit; cleared before sealing final receipts.
        var approvedFolderSubtrees: [ApprovedFolderSubtree]?

        var changed: Bool { !songs.isEmpty || !folders.isEmpty || !(deletedFolders?.isEmpty ?? true) }

        var affectedFolderCount: Int {
            Set(folders.keys).union(deletedFolders ?? []).count
        }

        var restoredPositions: [SongPlacement] {
            beforeSongs.values.compactMap { before in
                guard let after = songs[before.id] else { return nil }
                let previous = SongPlacement(before)
                return previous == SongPlacement(after) ? nil : previous
            }
        }

        var restoredFolderPositions: [FolderPlacement] {
            var positions: [FolderPlacement] = []
            for (id, before) in beforeFolders ?? [:] {
                let previous = FolderPlacement(before)
                if deletedFolders?.contains(id) == true {
                    positions.append(previous)
                } else if let after = folders[id], previous != FolderPlacement(after) {
                    positions.append(previous)
                }
            }
            return positions
        }

        mutating func stage(_ next: SongContentSnapshot, previous: SongContentSnapshot?) {
            if songs[next.id] == nil { beforeSongs[next.id] = previous }
            songs[next.id] = next
            if next == beforeSongs[next.id] {
                songs.removeValue(forKey: next.id)
                beforeSongs.removeValue(forKey: next.id)
            }
        }

        mutating func stageFolder(_ next: Folder, previous: Folder?) {
            if folders[next.id] == nil && deletedFolders?.contains(next.id) != true {
                if let previous {
                    if beforeFolders == nil { beforeFolders = [:] }
                    beforeFolders?[next.id] = previous
                }
            }
            deletedFolders?.remove(next.id)
            if deletedFolders?.isEmpty == true { deletedFolders = nil }
            folders[next.id] = next
            if let before = beforeFolders?[next.id], next == before {
                folders.removeValue(forKey: next.id)
                beforeFolders?.removeValue(forKey: next.id)
                if beforeFolders?.isEmpty == true { beforeFolders = nil }
            }
        }

        mutating func removeFolder(_ id: UUID, saved: Folder?) {
            let previous = beforeFolders?[id] ?? saved
            folders.removeValue(forKey: id)
            if let previous {
                if beforeFolders == nil { beforeFolders = [:] }
                beforeFolders?[id] = previous
                if deletedFolders == nil { deletedFolders = [] }
                deletedFolders?.insert(id)
            }
        }
    }

    let context: ModelContext
    let permit: MCPPermit

    static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(value)
    }

    static func revision(_ song: SongContentSnapshot, permit: MCPPermit) throws -> String {
        var mac = HMAC<SHA256>(key: permit.key)
        mac.update(data: Data((MCPWork.shared.libraryVersion + permit.generation.uuidString).utf8))
        mac.update(data: try fingerprint(song))
        return Data(mac.finalize()).base64EncodedString()
    }

    /// 确定性流式内容摘要（跳过 updatedAt，保留全部业务字段，定长分帧 + SHA-256，消除 JSONEncoder 键排序开销与随机键序风险）。
    static func fingerprint(_ snapshot: SongContentSnapshot?) throws -> Data {
        var hasher = SHA256()
        func feedByte(_ value: UInt8) {
            var b = value
            withUnsafeBytes(of: &b) { hasher.update(bufferPointer: $0) }
        }
        func feedInt(_ value: Int) {
            var v = Int64(value).littleEndian
            withUnsafeBytes(of: &v) { hasher.update(bufferPointer: $0) }
        }
        func feedBool(_ value: Bool) { feedByte(value ? 1 : 0) }
        func feedUUID(_ value: UUID) {
            withUnsafeBytes(of: value.uuid) { hasher.update(bufferPointer: $0) }
        }
        func feedDate(_ value: Date) {
            var bits = value.timeIntervalSinceReferenceDate.bitPattern.littleEndian
            withUnsafeBytes(of: &bits) { hasher.update(bufferPointer: $0) }
        }
        func feedString(_ value: String) {
            let utf8 = value.utf8
            feedInt(utf8.count)
            hasher.update(data: Data(utf8))
        }
        guard let song = snapshot else {
            feedByte(0)
            return Data(hasher.finalize())
        }
        feedByte(1)
        feedUUID(song.id)
        feedString(song.title)
        feedString(song.artist)
        feedString(song.album)
        feedString(song.languagesString)
        if let bpm = song.bpm { feedByte(1); feedInt(bpm) } else { feedByte(0) }
        if let key = song.musicalKey { feedByte(1); feedString(key) } else { feedByte(0) }
        feedString(song.beat)
        feedString(song.tagsString)
        feedDate(song.createdAt)
        // User undo and field bindings can refresh updatedAt independently of content.
        feedInt(song.sortOrder)
        if let folderID = song.folderID { feedByte(1); feedUUID(folderID) } else { feedByte(0) }
        feedInt(song.sections.count)
        for sec in song.sections {
            feedUUID(sec.id)
            feedInt(sec.order)
            feedString(sec.typeName)
            feedString(sec.customName)
            feedString(sec.customTag)
            feedString(sec.marker)
            feedString(sec.notes)
            feedString(sec.translation)
            feedString(sec.colorHex)
            feedString(sec.body)
            feedBool(sec.isCollapsed)
            feedInt(sec.beatCount)
            feedInt(sec.annotations.count)
            for ann in sec.annotations {
                feedUUID(ann.id)
                feedInt(ann.rangeStart)
                feedInt(ann.rangeLength)
                feedString(ann.original)
                feedString(ann.phonetic)
                feedBool(ann.isAutoGenerated)
                feedString(ann.language)
                feedDate(ann.createdAt)
            }
        }
        feedInt(song.ideas.count)
        for idea in song.ideas {
            feedUUID(idea.id)
            feedInt(idea.order)
            feedString(idea.content)
            feedString(idea.ideaType)
            feedDate(idea.createdAt)
        }
        return Data(hasher.finalize())
    }

    private static func allowed(_ chain: [UUID], scope: MCPScope) -> Bool {
        scope.containsFolder(in: chain)
    }

    private func folder(_ id: UUID, delta: Delta) throws -> Folder? {
        try Self.folder(id, delta: delta, context: context)
    }

    private static func folder(_ id: UUID, delta: Delta, context: ModelContext) throws -> Folder? {
        if delta.deletedFolders?.contains(id) == true { return nil }
        if let staged = delta.folders[id] { return staged }
        var request = FetchDescriptor<SongFolder>(predicate: #Predicate { $0.id == id })
        request.fetchLimit = 1
        return try context.fetch(request).first.map(Folder.init)
    }

    static func allActiveFolders(delta: Delta, context: ModelContext) throws -> [Folder] {
        let deleted = delta.deletedFolders ?? []
        var byID: [UUID: Folder] = [:]
        for model in try context.fetch(FetchDescriptor<SongFolder>()) where !model.isSystem && !deleted.contains(model.id) {
            byID[model.id] = Folder(model)
        }
        for (id, value) in delta.folders where !deleted.contains(id) && !value.isSystem {
            byID[id] = value
        }
        // 排除位于系统回收站子树或有环的目录
        func valid(_ id: UUID) -> Bool {
            var current: UUID? = id
            var seen = Set<UUID>()
            while let cid = current {
                guard seen.insert(cid).inserted, let node = byID[cid], !node.isSystem else { return false }
                current = node.parentID
            }
            return true
        }
        return byID.values.filter { valid($0.id) }.sorted {
            $0.sortOrder == $1.sortOrder ? $0.id.uuidString < $1.id.uuidString : $0.sortOrder < $1.sortOrder
        }
    }

    static func allActiveSongs(delta: Delta, context: ModelContext, inFolders: Set<UUID>? = nil) throws -> [SongContentSnapshot] {
        let trashed = delta.approvedTrash ?? []
        var byID: [UUID: SongContentSnapshot] = [:]
        for model in try context.fetch(FetchDescriptor<Song>()) where delta.songs[model.id] == nil {
            if let inFolders {
                guard let fid = model.folder?.id, inFolders.contains(fid) else { continue }
                byID[model.id] = SongContentSnapshot(model)
            } else if MCPReadLibrary.isInLibrary(model.folder) {
                byID[model.id] = SongContentSnapshot(model)
            }
        }
        for (id, value) in delta.songs where !trashed.contains(id) {
            if let inFolders {
                guard let fid = value.folderID, inFolders.contains(fid) else { continue }
            }
            byID[id] = value
        }
        return Array(byID.values).sorted {
            $0.sortOrder == $1.sortOrder ? $0.id.uuidString < $1.id.uuidString : $0.sortOrder < $1.sortOrder
        }
    }

    static func subtreeFolderIDs(root: UUID, folders: [UUID: Folder]) -> [UUID] {
        var result: [UUID] = []
        var visited = Set<UUID>()
        var queue = [root]
        while !queue.isEmpty {
            let current = queue.removeFirst()
            guard visited.insert(current).inserted, folders[current] != nil else { continue }
            result.append(current)
            let children = folders.values
                .filter { $0.parentID == current }
                .sorted { $0.sortOrder == $1.sortOrder ? $0.id.uuidString < $1.id.uuidString : $0.sortOrder < $1.sortOrder }
            queue.append(contentsOf: children.map(\.id))
        }
        return result
    }

    private struct VisibleFolderProjection: Encodable {
        let id: UUID
        let name: String
        let parentID: UUID?
        let sortOrder: Int?
        let colorHex: String
        let createdAt: Date

        init(_ folder: Folder, visibleIDs: Set<UUID>, scope: MCPScope) {
            id = folder.id
            name = folder.name
            // 仅当父目录处于授权范围内（或全库授权下的根目录）时才暴露父 ID 与同级排序值，
            // 杜绝未授权父目录中的外部换序或跨隐藏目录迁移通过 revision 泄露。
            let parentVisible = folder.parentID.map(visibleIDs.contains) ?? (scope == .library)
            parentID = parentVisible ? folder.parentID : nil
            sortOrder = parentVisible ? folder.sortOrder : nil
            colorHex = folder.colorHex
            createdAt = folder.createdAt
        }
    }

    static func visibleFolderRevision(_ id: UUID, visibleMap: [UUID: Folder], visibleIDs: Set<UUID>,
                                      songsByFolder: [UUID: [SongContentSnapshot]], permit: MCPPermit,
                                      songFingerprints: [UUID: Data]? = nil) throws -> String {
        let subIDs = subtreeFolderIDs(root: id, folders: visibleMap)
        guard !subIDs.isEmpty else { throw MCPWorkError.unavailable_or_missing }
        let subFolders = subIDs.compactMap { visibleMap[$0] }
            .sorted { $0.id.uuidString < $1.id.uuidString }
            .map { VisibleFolderProjection($0, visibleIDs: visibleIDs, scope: permit.scope) }
        var subSongs: [SongContentSnapshot] = []
        for fid in subIDs {
            if let list = songsByFolder[fid] { subSongs.append(contentsOf: list) }
        }
        subSongs.sort { $0.id.uuidString < $1.id.uuidString }
        var mac = HMAC<SHA256>(key: permit.key)
        mac.update(data: Data((MCPWork.shared.libraryVersion + permit.generation.uuidString + ":folder:" + id.uuidString).utf8))
        mac.update(data: try encode(subFolders))
        for item in subSongs {
            if let cached = songFingerprints?[item.id] {
                mac.update(data: cached)
            } else {
                mac.update(data: try fingerprint(item))
            }
        }
        return Data(mac.finalize()).base64EncodedString()
    }

    static func visibleFolderRevision(_ id: UUID, delta: Delta, context: ModelContext, permit: MCPPermit) throws -> String {
        let activeFolders = try allActiveFolders(delta: delta, context: context)
        let byID = Dictionary(uniqueKeysWithValues: activeFolders.map { ($0.id, $0) })
        func folderAncestry(_ fid: UUID) -> [UUID]? {
            var chain = [UUID]()
            var seen = Set<UUID>()
            var current: UUID? = fid
            while let cid = current {
                guard seen.insert(cid).inserted, let node = byID[cid], !node.isSystem else { return nil }
                chain.append(cid)
                current = node.parentID
            }
            return chain
        }
        let visible = activeFolders.filter { folder in
            guard let chain = folderAncestry(folder.id) else { return false }
            return allowed(chain, scope: permit.scope)
        }
        let visibleIDs = Set(visible.map(\.id))
        let visibleMap = Dictionary(uniqueKeysWithValues: visible.map { ($0.id, $0) })
        guard visibleMap[id] != nil else { throw MCPWorkError.unavailable_or_missing }
        let subSet = Set(subtreeFolderIDs(root: id, folders: visibleMap))
        let activeSongs = try allActiveSongs(delta: delta, context: context)
        var songsByFolder: [UUID: [SongContentSnapshot]] = [:]
        for item in activeSongs {
            if let fid = item.folderID, subSet.contains(fid) {
                songsByFolder[fid, default: []].append(item)
            }
        }
        return try visibleFolderRevision(id, visibleMap: visibleMap, visibleIDs: visibleIDs,
                                         songsByFolder: songsByFolder, permit: permit)
    }

    static func officialDestinationAncestry(of parentID: UUID?, liveFolders: [UUID: Folder]) throws -> [Folder] {
        var ancestry: [Folder] = []
        var seen = Set<UUID>()
        var current = parentID
        while let cid = current {
            guard seen.insert(cid).inserted, let node = liveFolders[cid], !node.isSystem else {
                throw MCPWorkError.conflict
            }
            ancestry.append(node)
            current = node.parentID
        }
        return ancestry
    }

    static func officialSubtree(root: UUID, liveFolders: [UUID: Folder],
                                liveSongs: [UUID: SongContentSnapshot]) throws -> (folders: [UUID: Folder], songFingerprints: [UUID: Data]) {
        guard let rootFolder = liveFolders[root], !rootFolder.isSystem else { return ([:], [:]) }
        let nonSystem = liveFolders.filter { !$0.value.isSystem }
        let ids = subtreeFolderIDs(root: root, folders: nonSystem)
        let idSet = Set(ids)
        var subFolders: [UUID: Folder] = [:]
        for fid in ids {
            if let folder = nonSystem[fid] { subFolders[fid] = folder }
        }
        var songPrints: [UUID: Data] = [:]
        for (sid, snap) in liveSongs {
            if let fid = snap.folderID, idSet.contains(fid) {
                songPrints[sid] = try fingerprint(snap)
            }
        }
        return (subFolders, songPrints)
    }

    private func chain(_ id: UUID?, delta: Delta) throws -> [UUID] {
        var current = id
        var visited = Set<UUID>()
        var result: [UUID] = []
        while let id = current {
            guard let node = try folder(id, delta: delta), !node.isSystem, visited.insert(id).inserted else {
                throw MCPWorkError.unavailable_or_missing
            }
            result.append(id)
            current = node.parentID
        }
        return result
    }

    func song(_ id: UUID, delta: Delta) throws -> SongContentSnapshot {
        var request = FetchDescriptor<Song>(predicate: #Predicate { $0.id == id })
        request.fetchLimit = 1
        guard let snapshot = try delta.songs[id] ?? context.fetch(request).first.map(SongContentSnapshot.init) else {
            throw MCPWorkError.unavailable_or_missing
        }
        let ancestry = try chain(snapshot.folderID, delta: delta)
        guard permit.scope.containsSong(id, folderAncestry: ancestry) else {
            throw MCPWorkError.unavailable_or_missing
        }
        return snapshot
    }

    func folderLabel(for song: SongContentSnapshot, delta: Delta) throws -> [String: String]? {
        guard let id = song.folderID, let folder = try folder(id, delta: delta) else { return nil }
        return ["id": id.uuidString, "name": String(folder.name.prefix(512))]
    }

    private func destination(_ args: [String: Any], delta: Delta) throws -> UUID? {
        let id = try Self.optionalID("folderID", args)
        guard Self.allowed(try chain(id, delta: delta), scope: permit.scope) else {
            throw MCPWorkError.unavailable_or_missing
        }
        return id
    }

    private func require(_ permission: MCPWritePermission) throws {
        guard permit.writes.contains(permission), permission.available(in: permit.scope) else {
            throw MCPWorkError.permission_denied
        }
    }

    func mutate(_ tool: MCPProtocol.Tool, arguments: [String: Any], delta: inout Delta) throws -> [String: Any] {
        var args = arguments
        args["mutationID"] = nil
        args["workID"] = nil
        switch tool {
        case .createSong:
            try require(.createSongs)
            try Self.keys(args, ["title", "artist", "album", "languages", "folderID", "copySongID"])
            let title = try Self.name(args["title"])
            let folderID = try destination(args, delta: delta)
            let base: Song
            if let copyID = try Self.optionalID("copySongID", args) {
                base = try song(copyID, delta: delta).makeModel(preservingIdentity: false)
            } else {
                base = Song(title: title)
            }
            var snapshot = SongContentSnapshot(base)
            snapshot.title = title
            snapshot.folderID = folderID
            snapshot.sortOrder = try Self.nextOrder(songPlacement(folderID, delta: delta).map(\.order))
            try Self.setMetadata(args, in: &snapshot)
            delta.stage(snapshot, previous: nil)
            return try staged(snapshot)

        case .editSong:
            try require(.editSongs)
            try Self.keys(args, ["songID", "expectedRevision", "operations"])
            let original = try checkedSong(args, delta: delta)
            guard let operations = args["operations"] as? [[String: Any]],
                  !operations.isEmpty, operations.count <= 40 else { throw MCPWorkError.invalid_arguments }
            var changed = original
            for op in operations { try Self.edit(op, song: &changed, delta: &delta) }
            if changed != original {
                changed.updatedAt = Date()
                delta.stage(changed, previous: original)
            }
            return try staged(changed)

        case .organize:
            switch args["action"] as? String {
            case "create_folder":
                try require(.createFolders)
                try Self.keys(args, ["action", "folderID", "name"])
                let parent = try destination(args, delta: delta)
                let orders = try Self.allActiveFolders(delta: delta, context: context)
                    .filter { $0.parentID == parent }
                    .map(\.sortOrder)
                let model = SongFolder(name: try Self.name(args["name"]), sortOrder: try Self.nextOrder(orders))
                var folder = Folder(model)
                folder.parentID = parent
                delta.folders[folder.id] = folder
                return ["result": "staged", "folderID": folder.id.uuidString]
            case "move_song":
                try require(.organize)
                try Self.keys(args, ["action", "songID", "expectedRevision", "folderID", "beforeID"])
                let original = try checkedSong(args, delta: delta)
                let folderID = try destination(args, delta: delta)
                var ids = try songPlacement(folderID, delta: delta).map(\.id)
                let previous = ids
                ids.removeAll { $0 == original.id }
                if let before = try Self.optionalID("beforeID", args) {
                    guard let index = ids.firstIndex(of: before) else { throw MCPWorkError.unavailable_or_missing }
                    ids.insert(original.id, at: index)
                } else {
                    ids.append(original.id)
                }
                guard previous != ids else { return try staged(original) }
                guard ids.count <= 400 else { throw MCPWorkError.order_limit }
                for (index, id) in ids.enumerated() {
                    let item = id == original.id ? original : try song(id, delta: delta)
                    guard item.folderID != folderID || item.sortOrder != index else { continue }
                    var changed = item
                    changed.folderID = folderID
                    changed.sortOrder = index
                    delta.stage(changed, previous: item)
                }
                return try staged(song(original.id, delta: delta))
            default:
                throw MCPWorkError.invalid_arguments
            }
        default:
            throw MCPWorkError.invalid_arguments
        }
    }

    func validateScope(_ delta: Delta) throws {
        try validateSectionDeletionPermissions(delta)
        try validateEntityDeletionPermissions(delta)
        for value in delta.beforeSongs.values {
            _ = try song(value.id, delta: .init())
        }
        for value in delta.songs.values {
            if delta.approvedTrash?.contains(value.id) == true {
                guard permit.writes.contains(.trashSongs), delta.beforeSongs[value.id] != nil else {
                    throw MCPWorkError.permission_denied
                }
            } else {
                _ = try song(value.id, delta: delta)
            }
        }
        for (id, folder) in delta.folders {
            if delta.beforeFolders?[id] != nil {
                // 既有文件夹调整父目录（如解散父目录时上移子文件夹）
                guard Self.allowed(try chain(folder.parentID, delta: delta), scope: permit.scope) else {
                    throw MCPWorkError.unavailable_or_missing
                }
            } else {
                guard Self.allowed(try chain(folder.parentID, delta: delta), scope: permit.scope) else {
                    throw MCPWorkError.unavailable_or_missing
                }
            }
        }
        for id in delta.deletedFolders ?? [] {
            guard let before = delta.beforeFolders?[id] else { throw MCPWorkError.conflict }
            guard Self.allowed(try chain(before.id, delta: .init()), scope: permit.scope),
                  Self.allowed(try chain(before.parentID, delta: .init()), scope: permit.scope) else {
                throw MCPWorkError.unavailable_or_missing
            }
        }
    }

    func trashTargets(_ value: Any?, delta: Delta) throws -> [SongContentSnapshot] {
        try require(.trashSongs)
        guard let targets = value as? [[String: Any]], (1...10).contains(targets.count) else {
            throw MCPWorkError.invalid_arguments
        }
        var seen = Set<UUID>()
        return try targets.map { target in
            try Self.keys(target, ["songID", "expectedRevision"])
            let snapshot = try checkedSong(target, delta: delta)
            guard seen.insert(snapshot.id).inserted else { throw MCPWorkError.invalid_arguments }
            _ = try song(snapshot.id, delta: .init())
            return snapshot
        }
    }

    func stageTrash(_ targets: [SongContentSnapshot], delta: inout Delta) throws {
        try require(.trashSongs)
        guard let trash = SongFolder.fetchTrashFolder(context: context) else { throw MCPWorkError.library_unavailable }
        for original in targets {
            guard try song(original.id, delta: delta) == original else { throw MCPWorkError.conflict }
            let live = try song(original.id, delta: .init())
            let before = delta.beforeSongs[original.id] ?? original
            guard try Self.fingerprint(live) == Self.fingerprint(before) else { throw MCPWorkError.conflict }
            var trashed = original
            trashed.folderID = trash.id
            delta.stage(trashed, previous: original)
            if delta.approvedTrash == nil { delta.approvedTrash = [] }
            delta.approvedTrash?.insert(original.id)
        }
    }

    func rollbackAllowed(_ delta: Delta) throws {
        try validateSectionDeletionPermissions(delta)
        try validateEntityDeletionPermissions(delta)
        let deletedFolderIDs = delta.deletedFolders ?? []
        for value in delta.songs.values {
            let trashed = delta.approvedTrash?.contains(value.id) == true
            if let before = delta.beforeSongs[value.id] {
                if trashed { try require(.trashSongs) }
                let movedByDisband = before.folderID.map(deletedFolderIDs.contains) == true
                if !trashed && !movedByDisband && (before.folderID != value.folderID || before.sortOrder != value.sortOrder) {
                    try require(.organize)
                }
                var aligned = before
                aligned.folderID = value.folderID
                aligned.sortOrder = value.sortOrder
                if let deletions = delta.sectionDeletes?[value.id] {
                    Self.removeSections(deletions.values.reduce(into: Set<UUID>()) { $0.formUnion($1) }, from: &aligned)
                }
                if let annDeletes = delta.annotationDeletes?[value.id] {
                    Self.removeAnnotations(annDeletes, from: &aligned)
                }
                if let ideaDel = delta.ideaDeletes?[value.id] {
                    Self.removeIdeas(ideaDel, from: &aligned)
                }
                if try Self.fingerprint(aligned) != Self.fingerprint(value) { try require(.editSongs) }
                try checkRollbackScope(before, delta: delta)
            } else {
                try require(.createSongs)
            }
            if !trashed { try checkRollbackScope(value, delta: delta) }
        }
        for (id, folder) in delta.folders {
            if let before = delta.beforeFolders?[id] {
                // 解散父目录时上移的既有子文件夹，回滚时校验前后位置均在授权范围内
                guard Self.allowed(try rollbackChain(before.parentID, delta: delta), scope: permit.scope),
                      Self.allowed(try rollbackChain(folder.parentID, delta: delta), scope: permit.scope) else {
                    throw MCPWorkError.unavailable_or_missing
                }
            } else {
                try require(.createFolders)
                guard Self.allowed(try rollbackChain(folder.parentID, delta: delta), scope: permit.scope) else {
                    throw MCPWorkError.unavailable_or_missing
                }
            }
        }
        for id in deletedFolderIDs {
            guard let before = delta.beforeFolders?[id] else { throw MCPWorkError.conflict }
            guard Self.allowed(try rollbackChain(before.id, delta: delta), scope: permit.scope),
                  Self.allowed(try rollbackChain(before.parentID, delta: delta), scope: permit.scope) else {
                throw MCPWorkError.unavailable_or_missing
            }
        }
    }

    private func rollbackChain(_ id: UUID?, delta: Delta) throws -> [UUID] {
        var current = id
        var visited = Set<UUID>()
        var result: [UUID] = []
        while let cid = current {
            guard visited.insert(cid).inserted else { throw MCPWorkError.unavailable_or_missing }
            let node: Folder?
            if let before = delta.beforeFolders?[cid] {
                node = before
            } else if let staged = delta.folders[cid] {
                node = staged
            } else {
                var request = FetchDescriptor<SongFolder>(predicate: #Predicate { $0.id == cid })
                request.fetchLimit = 1
                node = try context.fetch(request).first.map(Folder.init)
            }
            guard let node, !node.isSystem else { throw MCPWorkError.unavailable_or_missing }
            result.append(cid)
            current = node.parentID
        }
        return result
    }

    private func checkRollbackScope(_ value: SongContentSnapshot, delta: Delta) throws {
        let ancestry = try rollbackChain(value.folderID, delta: delta)
        guard permit.scope.containsSong(value.id, folderAncestry: ancestry) else {
            throw MCPWorkError.unavailable_or_missing
        }
    }

    struct SectionDeletion {
        let song: SongContentSnapshot
        let savedSong: SongContentSnapshot?
        let sections: [SongContentSnapshot.Section]
        let permission: MCPWritePermission
    }

    func sectionDeletionTargets(_ parameters: Any?, delta: Delta) throws -> [SectionDeletion] {
        guard let targets = parameters as? [[String: Any]], (1...10).contains(targets.count) else {
            throw MCPWorkError.invalid_arguments
        }
        var seen = Set<UUID>()
        return try targets.map { target in
            try Self.keys(target, ["songID", "expectedRevision", "sectionIDs", "clear"])
            let draft = try checkedSong(target, delta: delta)
            guard seen.insert(draft.id).inserted else { throw MCPWorkError.invalid_arguments }
            let ids: Set<UUID>
            if let clear = target["clear"] {
                guard let flag = clear as? NSNumber, CFGetTypeID(flag) == CFBooleanGetTypeID(),
                      flag.boolValue, target["sectionIDs"] == nil else { throw MCPWorkError.invalid_arguments }
                ids = Set(draft.sections.map(\.id))
            } else {
                guard let values = target["sectionIDs"] as? [String], (1...200).contains(values.count) else {
                    throw MCPWorkError.invalid_arguments
                }
                ids = Set(try values.map { try Self.id($0) })
                guard ids.count == values.count else { throw MCPWorkError.invalid_arguments }
            }
            let sections = draft.sections.filter { ids.contains($0.id) }
            guard !sections.isEmpty, sections.count == ids.count else { throw MCPWorkError.unavailable_or_missing }
            let saved = try savedSectionTarget(draft, delta: delta)
            let draftIDs = Set(draft.sections.map(\.id))
            let remainingSaved = draftIDs.intersection(saved?.sections.map(\.id) ?? [])
            let clearsSavedLyrics = !remainingSaved.isEmpty && remainingSaved.isSubset(of: ids)
            let permission: MCPWritePermission = ids == draftIDs || clearsSavedLyrics ? .clearSections : .deleteSections
            try require(permission)
            return SectionDeletion(song: draft, savedSong: saved, sections: sections, permission: permission)
        }
    }

    private func savedSectionTarget(_ draft: SongContentSnapshot, delta: Delta) throws -> SongContentSnapshot? {
        if delta.songs[draft.id] != nil, delta.beforeSongs[draft.id] == nil { return nil }
        let saved = try song(draft.id, delta: .init())
        guard try Self.fingerprint(saved) == Self.fingerprint(delta.beforeSongs[draft.id] ?? draft) else {
            throw MCPWorkError.conflict
        }
        return saved
    }

    func stageSectionDeletion(_ targets: [SectionDeletion], delta: inout Delta) throws {
        for target in targets {
            try require(target.permission)
            let id = target.song.id
            let current = try song(id, delta: delta)
            guard current == target.song,
                  try Self.fingerprint(savedSectionTarget(current, delta: delta)) == Self.fingerprint(target.savedSong) else {
                throw MCPWorkError.conflict
            }
            let ids = Set(target.sections.map(\.id))
            var changed = current
            Self.removeSections(ids, from: &changed)
            changed.updatedAt = Date()
            delta.stage(changed, previous: current)
            var deletions = delta.sectionDeletes ?? [:]
            deletions[id, default: [:]][target.permission, default: []].formUnion(ids)
            delta.sectionDeletes = deletions
        }
    }

    private func validateSectionDeletionPermissions(_ delta: Delta) throws {
        for deletions in (delta.sectionDeletes ?? [:]).values {
            for permission in deletions.keys { try require(permission) }
        }
    }

    private func validateEntityDeletionPermissions(_ delta: Delta) throws {
        if let ann = delta.annotationDeletes, !ann.isEmpty { try require(.deleteAnnotations) }
        if let ideas = delta.ideaDeletes, !ideas.isEmpty { try require(.deleteIdeas) }
        if let folders = delta.deletedFolders, !folders.isEmpty { try require(.deleteFolders) }
    }

    private static func removeSections(_ ids: Set<UUID>, from song: inout SongContentSnapshot) {
        song.sections.removeAll { ids.contains($0.id) }
        for index in song.sections.indices { song.sections[index].order = index }
    }

    private static func removeAnnotations(_ deletions: [UUID: Set<UUID>], from song: inout SongContentSnapshot) {
        for index in song.sections.indices {
            if let ids = deletions[song.sections[index].id] {
                song.sections[index].annotations.removeAll { ids.contains($0.id) }
            }
        }
    }

    private static func removeIdeas(_ ids: Set<UUID>, from song: inout SongContentSnapshot) {
        song.ideas.removeAll { ids.contains($0.id) }
        for index in song.ideas.indices { song.ideas[index].order = index }
    }

    // MARK: - 独立删除注音

    struct AnnotationDeletion {
        let song: SongContentSnapshot
        let savedSong: SongContentSnapshot?
        let section: SongContentSnapshot.Section
        let savedSection: SongContentSnapshot.Section?
        let annotations: [SongContentSnapshot.Annotation]
    }

    func annotationDeletionTargets(_ parameters: Any?, delta: Delta) throws -> [AnnotationDeletion] {
        try require(.deleteAnnotations)
        guard let targets = parameters as? [[String: Any]], (1...10).contains(targets.count) else {
            throw MCPWorkError.invalid_arguments
        }
        var seenPairs = Set<String>()
        return try targets.map { target in
            try Self.keys(target, ["songID", "expectedRevision", "sectionID", "annotationIDs"])
            let draft = try checkedSong(target, delta: delta)
            let sectionID = try Self.id(target["sectionID"])
            let pairKey = draft.id.uuidString + ":" + sectionID.uuidString
            guard seenPairs.insert(pairKey).inserted else { throw MCPWorkError.invalid_arguments }
            guard let section = draft.sections.first(where: { $0.id == sectionID }) else {
                throw MCPWorkError.unavailable_or_missing
            }
            guard let values = target["annotationIDs"] as? [String], (1...200).contains(values.count) else {
                throw MCPWorkError.invalid_arguments
            }
            let ids = Set(try values.map { try Self.id($0) })
            guard ids.count == values.count else { throw MCPWorkError.invalid_arguments }
            let matched = section.annotations.filter { ids.contains($0.id) }
            guard matched.count == ids.count else { throw MCPWorkError.unavailable_or_missing }
            let saved = try savedSectionTarget(draft, delta: delta)
            let savedSection = saved?.sections.first(where: { $0.id == sectionID })
            return AnnotationDeletion(song: draft, savedSong: saved, section: section,
                                      savedSection: savedSection, annotations: matched)
        }
    }

    func stageAnnotationDeletion(_ targets: [AnnotationDeletion], delta: inout Delta) throws {
        try require(.deleteAnnotations)
        // 按歌曲聚合（支持同一首歌的多个段落出现在同一批删除请求中）
        var grouped: [UUID: [AnnotationDeletion]] = [:]
        var order: [UUID] = []
        for target in targets {
            if grouped[target.song.id] == nil { order.append(target.song.id) }
            grouped[target.song.id, default: []].append(target)
        }
        for songID in order {
            guard let items = grouped[songID], let first = items.first else { continue }
            let current = try song(songID, delta: delta)
            guard current == first.song,
                  try Self.fingerprint(savedSectionTarget(current, delta: delta)) == Self.fingerprint(first.savedSong) else {
                throw MCPWorkError.conflict
            }
            var changed = current
            var songDeletions = delta.annotationDeletes?[songID] ?? [:]
            for item in items {
                let ids = Set(item.annotations.map(\.id))
                guard let sIdx = changed.sections.firstIndex(where: { $0.id == item.section.id }),
                      changed.sections[sIdx].annotations.filter({ ids.contains($0.id) }).count == ids.count else {
                    throw MCPWorkError.conflict
                }
                changed.sections[sIdx].annotations.removeAll { ids.contains($0.id) }
                songDeletions[item.section.id, default: []].formUnion(ids)
            }
            changed.updatedAt = Date()
            delta.stage(changed, previous: current)
            var allDeletes = delta.annotationDeletes ?? [:]
            allDeletes[songID] = songDeletions
            delta.annotationDeletes = allDeletes
        }
    }

    // MARK: - 独立删除灵感

    struct IdeaDeletion {
        let song: SongContentSnapshot
        let savedSong: SongContentSnapshot?
        let ideas: [SongContentSnapshot.Idea]
    }

    func ideaDeletionTargets(_ parameters: Any?, delta: Delta) throws -> [IdeaDeletion] {
        try require(.deleteIdeas)
        guard let targets = parameters as? [[String: Any]], (1...10).contains(targets.count) else {
            throw MCPWorkError.invalid_arguments
        }
        var seen = Set<UUID>()
        return try targets.map { target in
            try Self.keys(target, ["songID", "expectedRevision", "ideaIDs"])
            let draft = try checkedSong(target, delta: delta)
            guard seen.insert(draft.id).inserted else { throw MCPWorkError.invalid_arguments }
            guard let values = target["ideaIDs"] as? [String], (1...200).contains(values.count) else {
                throw MCPWorkError.invalid_arguments
            }
            let ids = Set(try values.map { try Self.id($0) })
            guard ids.count == values.count else { throw MCPWorkError.invalid_arguments }
            let matched = draft.ideas.filter { ids.contains($0.id) }
            guard matched.count == ids.count else { throw MCPWorkError.unavailable_or_missing }
            let saved = try savedSectionTarget(draft, delta: delta)
            return IdeaDeletion(song: draft, savedSong: saved, ideas: matched)
        }
    }

    func stageIdeaDeletion(_ targets: [IdeaDeletion], delta: inout Delta) throws {
        try require(.deleteIdeas)
        for target in targets {
            let id = target.song.id
            let current = try song(id, delta: delta)
            guard current == target.song,
                  try Self.fingerprint(savedSectionTarget(current, delta: delta)) == Self.fingerprint(target.savedSong) else {
                throw MCPWorkError.conflict
            }
            let ids = Set(target.ideas.map(\.id))
            guard current.ideas.filter({ ids.contains($0.id) }).count == ids.count else {
                throw MCPWorkError.conflict
            }
            var changed = current
            Self.removeIdeas(ids, from: &changed)
            changed.updatedAt = Date()
            delta.stage(changed, previous: current)
            var allDeletes = delta.ideaDeletes ?? [:]
            allDeletes[id, default: []].formUnion(ids)
            delta.ideaDeletes = allDeletes
        }
    }

    // MARK: - 独立删除普通文件夹

    enum FolderDeleteMode: String {
        case disband = "disband"
        case trashContents = "trash_contents"
    }

    struct FolderDeletion {
        let mode: FolderDeleteMode
        let folder: Folder
        let savedFolder: Folder?
        let destinationParentID: UUID?
        let directSubfolders: [Folder]
        let directSongs: [SongContentSnapshot]
        let subtreeFolders: [Folder]
        let subtreeSongs: [SongContentSnapshot]
        let savedSubtreeFolders: [UUID: Folder]
        let savedSubtreeSongs: [UUID: SongContentSnapshot]
        let officialParentID: UUID?
        let officialDestinationAncestry: [Folder]
        let officialSubtreeFolders: [UUID: Folder]
        let officialSubtreeSongFingerprints: [UUID: Data]
        let expectedRevision: String
    }

    func folderDeletionTargets(mode: FolderDeleteMode, parameters: Any?, delta: Delta) throws -> [FolderDeletion] {
        try require(.deleteFolders)
        guard let targets = parameters as? [[String: Any]], (1...10).contains(targets.count) else {
            throw MCPWorkError.invalid_arguments
        }
        let activeFolders = try Self.allActiveFolders(delta: delta, context: context)
        let folderMap = Dictionary(uniqueKeysWithValues: activeFolders.map { ($0.id, $0) })
        let activeSongs = try Self.allActiveSongs(delta: delta, context: context)
        let liveFolders = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<SongFolder>()).map { ($0.id, Folder($0)) })
        let liveSongs = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<Song>()).map { ($0.id, SongContentSnapshot($0)) })

        var seen = Set<UUID>()
        var allCoveredFolders = Set<UUID>()
        var results: [FolderDeletion] = []

        for target in targets {
            try Self.keys(target, ["folderID", "expectedRevision"])
            let folderID = try Self.id(target["folderID"])
            guard let expectedRev = target["expectedRevision"] as? String else { throw MCPWorkError.invalid_arguments }
            guard seen.insert(folderID).inserted else { throw MCPWorkError.invalid_arguments }
            guard let targetFolder = folderMap[folderID], !targetFolder.isSystem else {
                throw MCPWorkError.unavailable_or_missing
            }
            // 校验目标文件夹自身与父目录均在当前授权范围内（禁止越权删除授权根边界或把歌曲移出授权范围）
            guard Self.allowed(try chain(folderID, delta: delta), scope: permit.scope),
                  Self.allowed(try chain(targetFolder.parentID, delta: delta), scope: permit.scope) else {
                throw MCPWorkError.unavailable_or_missing
            }

            // 枚举真实完整目录树（包含子文件夹与所有歌曲），不得先过滤范围，确保检出混有的越权内容
            let subIDs = Self.subtreeFolderIDs(root: folderID, folders: folderMap)
            let subSet = Set(subIDs)
            let subtreeFolders = subIDs.compactMap { folderMap[$0] }
            let subtreeSongs = activeSongs.filter { $0.folderID.map(subSet.contains) == true }

            // 核对完整子树中的每一个文件夹与每一首歌曲都落在当前授权范围内（先验权后验版本，避免越权侧信道）
            for sub in subtreeFolders {
                guard !sub.isSystem, Self.allowed(try chain(sub.id, delta: delta), scope: permit.scope) else {
                    throw MCPWorkError.unavailable_or_missing
                }
            }
            for item in subtreeSongs {
                try checkScope(item, delta: delta)
            }

            // 完整子树均在授权范围内，此时可见版本即覆盖完整子树；校验乐观锁
            let actualRev = try Self.visibleFolderRevision(folderID, delta: delta, context: context, permit: permit)
            guard actualRev == expectedRev else { throw MCPWorkError.conflict }

            // 权限二次检查：连同内容移入回收站且子树含任意歌曲时，必须同时拥有 trashSongs
            if mode == .trashContents && !subtreeSongs.isEmpty {
                try require(.trashSongs)
            }

            // 校验子树正式库基线（防止待批前已被本机修改，且 trash_contents 不允许将本轮未提交新歌送入回收站）
            var savedSubFolders: [UUID: Folder] = [:]
            for sub in subtreeFolders {
                let isCreatedThisRound = delta.folders[sub.id] != nil && delta.beforeFolders?[sub.id] == nil
                if !isCreatedThisRound {
                    guard let live = liveFolders[sub.id], !live.isSystem else { throw MCPWorkError.conflict }
                    let baseline = delta.beforeFolders?[sub.id] ?? sub
                    guard live == baseline else { throw MCPWorkError.conflict }
                    savedSubFolders[sub.id] = live
                }
            }
            var savedSubSongs: [UUID: SongContentSnapshot] = [:]
            for item in subtreeSongs {
                let isCreatedThisRound = delta.songs[item.id] != nil && delta.beforeSongs[item.id] == nil
                if isCreatedThisRound {
                    if mode == .trashContents { throw MCPWorkError.unavailable_or_missing }
                } else {
                    guard let live = liveSongs[item.id] else { throw MCPWorkError.conflict }
                    let baseline = delta.beforeSongs[item.id] ?? item
                    guard try Self.fingerprint(live) == Self.fingerprint(baseline) else { throw MCPWorkError.conflict }
                    savedSubSongs[item.id] = live
                }
            }

            // 拍下此刻正式库中的完整目的地祖先链与完整子树基线（含所有层级子目录及歌曲）
            var officialParentID = savedSubFolders[folderID]?.parentID ?? targetFolder.parentID
            while let pid = officialParentID, liveFolders[pid] == nil, let draftParent = delta.folders[pid] {
                officialParentID = draftParent.parentID
            }
            let destAncestry = try Self.officialDestinationAncestry(of: officialParentID, liveFolders: liveFolders)
            let officialSub = try Self.officialSubtree(root: folderID, liveFolders: liveFolders, liveSongs: liveSongs)

            let directSubfolders = subtreeFolders.filter { $0.parentID == folderID }
            let directSongs = subtreeSongs.filter { $0.folderID == folderID }

            results.append(FolderDeletion(
                mode: mode, folder: targetFolder, savedFolder: savedSubFolders[folderID],
                destinationParentID: targetFolder.parentID, directSubfolders: directSubfolders,
                directSongs: directSongs, subtreeFolders: subtreeFolders, subtreeSongs: subtreeSongs,
                savedSubtreeFolders: savedSubFolders, savedSubtreeSongs: savedSubSongs,
                officialParentID: officialParentID, officialDestinationAncestry: destAncestry,
                officialSubtreeFolders: officialSub.folders, officialSubtreeSongFingerprints: officialSub.songFingerprints,
                expectedRevision: expectedRev
            ))
        }

        // 同批不允许存在祖先/后代嵌套重叠目标
        for item in results {
            let subSet = Set(item.subtreeFolders.map(\.id))
            guard allCoveredFolders.isDisjoint(with: subSet) else { throw MCPWorkError.invalid_arguments }
            allCoveredFolders.formUnion(subSet)
        }
        return results
    }

    func stageFolderDeletion(_ targets: [FolderDeletion], delta: inout Delta) throws {
        try require(.deleteFolders)
        let needsTrash = targets.contains { $0.mode == .trashContents && !$0.subtreeSongs.isEmpty }
        if needsTrash { try require(.trashSongs) }
        let trash = needsTrash ? SongFolder.fetchTrashFolder(context: context) : nil
        if needsTrash && trash == nil { throw MCPWorkError.library_unavailable }

        let liveFolders = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<SongFolder>()).map { ($0.id, Folder($0)) })
        let liveSongs = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<Song>()).map { ($0.id, SongContentSnapshot($0)) })

        // 先整体复验每个目标在批准等待期间未被本机或草稿修改（覆盖完整正式子树及目的地祖先链）
        for target in targets {
            let currentRev = try Self.visibleFolderRevision(target.folder.id, delta: delta, context: context, permit: permit)
            guard currentRev == target.expectedRevision else { throw MCPWorkError.conflict }
            guard try Self.officialDestinationAncestry(of: target.officialParentID, liveFolders: liveFolders) == target.officialDestinationAncestry else {
                throw MCPWorkError.conflict
            }
            let liveSub = try Self.officialSubtree(root: target.folder.id, liveFolders: liveFolders, liveSongs: liveSongs)
            guard liveSub.folders == target.officialSubtreeFolders,
                  liveSub.songFingerprints == target.officialSubtreeSongFingerprints else {
                throw MCPWorkError.conflict
            }
            for (fid, expectedLive) in target.savedSubtreeFolders {
                guard let live = liveFolders[fid], live == expectedLive else { throw MCPWorkError.conflict }
            }
            for (sid, expectedLive) in target.savedSubtreeSongs {
                guard let live = liveSongs[sid],
                      try Self.fingerprint(live) == Self.fingerprint(expectedLive) else { throw MCPWorkError.conflict }
            }
        }

        // 执行暂存变更并记录批准后的正式子树与草稿边界快照，供 work_finish 二次复验
        for target in targets {
            let approvedRecord = ApprovedFolderSubtree(
                targetID: target.folder.id,
                mode: target.mode.rawValue,
                destinationAncestry: target.officialDestinationAncestry,
                officialFolders: target.officialSubtreeFolders,
                officialSongFingerprints: target.officialSubtreeSongFingerprints,
                draftFolderIDs: Set(target.subtreeFolders.map(\.id)),
                draftSongIDs: Set(target.subtreeSongs.map(\.id))
            )
            switch target.mode {
            case .disband:
                let dest = target.destinationParentID
                var folderOrders = try Self.allActiveFolders(delta: delta, context: context)
                    .filter { $0.parentID == dest }
                    .map(\.sortOrder)
                for child in target.directSubfolders {
                    let order = try Self.nextOrder(folderOrders)
                    folderOrders.append(order)
                    var moved = child
                    moved.parentID = dest
                    moved.sortOrder = order
                    delta.stageFolder(moved, previous: child)
                }
                var songOrders = try songPlacement(dest, delta: delta).map(\.order)
                for item in target.directSongs {
                    let order = try Self.nextOrder(songOrders)
                    songOrders.append(order)
                    var moved = item
                    moved.folderID = dest
                    moved.sortOrder = order
                    delta.stage(moved, previous: item)
                }
                delta.removeFolder(target.folder.id, saved: target.savedFolder)

            case .trashContents:
                guard let trashID = trash?.id else {
                    for sub in target.subtreeFolders {
                        delta.removeFolder(sub.id, saved: target.savedSubtreeFolders[sub.id])
                    }
                    if delta.approvedFolderSubtrees == nil { delta.approvedFolderSubtrees = [] }
                    delta.approvedFolderSubtrees?.append(approvedRecord)
                    continue
                }
                for item in target.subtreeSongs {
                    var trashed = item
                    trashed.folderID = trashID
                    delta.stage(trashed, previous: item)
                    if delta.approvedTrash == nil { delta.approvedTrash = [] }
                    delta.approvedTrash?.insert(item.id)
                }
                for sub in target.subtreeFolders {
                    delta.removeFolder(sub.id, saved: target.savedSubtreeFolders[sub.id])
                }
            }
            if delta.approvedFolderSubtrees == nil { delta.approvedFolderSubtrees = [] }
            delta.approvedFolderSubtrees?.append(approvedRecord)
        }
    }

    private func checkScope(_ value: SongContentSnapshot, delta: Delta) throws {
        let ancestry = try chain(value.folderID, delta: delta)
        guard permit.scope.containsSong(value.id, folderAncestry: ancestry) else {
            throw MCPWorkError.unavailable_or_missing
        }
    }

    static func displayLocation(_ song: SongContentSnapshot, delta: Delta, context: ModelContext,
                                includeBeforeFolders: Bool = false) throws -> String {
        try displayFolderPath(song.folderID, delta: delta, context: context, includeBeforeFolders: includeBeforeFolders)
    }

    static func displayFolderPath(_ folderID: UUID?, delta: Delta, context: ModelContext,
                                  includeBeforeFolders: Bool = false) throws -> String {
        var currentID = folderID
        var names: [String] = []
        var seen = Set<UUID>()
        while let id = currentID, seen.insert(id).inserted {
            let value: Folder?
            if includeBeforeFolders, let before = delta.beforeFolders?[id] {
                value = before
            } else {
                value = try folder(id, delta: delta, context: context)
            }
            guard let value else { break }
            let label = value.isSystem ? L("回收站") : value.name
            names.append(String(label.prefix(100)))
            currentID = value.parentID
        }
        return "/" + names.reversed().joined(separator: " / ")
    }

    private func staged(_ song: SongContentSnapshot) throws -> [String: Any] {
        ["result": "staged", "songID": song.id.uuidString, "revision": try Self.revision(song, permit: permit)]
    }

    private func checkedSong(_ args: [String: Any], delta: Delta) throws -> SongContentSnapshot {
        let snapshot = try song(Self.id(args["songID"]), delta: delta)
        guard let revision = args["expectedRevision"] as? String else { throw MCPWorkError.invalid_arguments }
        guard try Self.revision(snapshot, permit: permit) == revision else { throw MCPWorkError.conflict }
        return snapshot
    }

    private func songPlacement(_ folderID: UUID?, delta: Delta) throws -> [(id: UUID, order: Int)] {
        let live = try context.fetch(FetchDescriptor<Song>()).filter {
            $0.folder?.id == folderID && delta.songs[$0.id] == nil
        }.map { (id: $0.id, order: $0.sortOrder) }
        let pending = delta.songs.values.filter { $0.folderID == folderID }.map { (id: $0.id, order: $0.sortOrder) }
        return (live + pending).sorted {
            $0.order == $1.order ? $0.id.uuidString < $1.id.uuidString : $0.order < $1.order
        }
    }

    private static func edit(_ op: [String: Any], song: inout SongContentSnapshot, delta: inout Delta) throws {
        let fields: Set<String> = ["body", "translation", "notes", "beatCount", "annotations", "typeName", "customName", "customTag", "lineLanguages"]
        switch op["op"] as? String {
        case "set_metadata":
            try keys(op, ["op", "title", "artist", "album", "languages", "bpm", "musicalKey", "beat", "tags"])
            if op["title"] != nil { song.title = try name(op["title"]) }
            try setMetadata(op, in: &song)
        case "add_section":
            try keys(op, fields.union(["op", "beforeID"]))
            let index = try sectionInsertion(op, song: song)
            var section = SongContentSnapshot.Section(SongSection(order: index))
            try editSection(op, section: &section, delta: &delta)
            song.sections.insert(section, at: index)
            for index in song.sections.indices { song.sections[index].order = index }
        case "set_section", "move_section":
            let sectionID = try id(op["sectionID"])
            guard let index = song.sections.firstIndex(where: { $0.id == sectionID }) else { throw MCPWorkError.unavailable_or_missing }
            if op["op"] as? String == "set_section" {
                try keys(op, fields.union(["op", "sectionID"]))
                try editSection(op, section: &song.sections[index], delta: &delta)
            } else {
                try keys(op, ["op", "sectionID", "beforeID"])
                if try optionalID("beforeID", op) == sectionID { return }
                let section = song.sections.remove(at: index)
                let target = try sectionInsertion(op, song: song)
                song.sections.insert(section, at: target)
                for index in song.sections.indices { song.sections[index].order = index }
            }
        case "add_idea", "set_idea":
            let content = try string(op["content"], limit: 12_000)
            let type = try op["ideaType"].map { value in
                let type = try name(value)
                guard IdeaTypePreset.find(named: type) != nil else { throw MCPWorkError.invalid_arguments }
                return type
            }
            if op["op"] as? String == "add_idea" {
                try keys(op, ["op", "content", "ideaType"])
                let order = try nextOrder(song.ideas.map(\.order))
                song.ideas.append(.init(SongIdea(order: order, content: content, ideaType: type ?? IdeaTypePreset.inspiration.name)))
            } else {
                try keys(op, ["op", "ideaID", "content", "ideaType"])
                let ideaID = try id(op["ideaID"])
                guard let index = song.ideas.firstIndex(where: { $0.id == ideaID }) else { throw MCPWorkError.unavailable_or_missing }
                song.ideas[index].content = content
                if let type { song.ideas[index].ideaType = type }
            }
        default:
            throw MCPWorkError.invalid_arguments
        }
    }

    private static func editSection(_ op: [String: Any], section: inout SongContentSnapshot.Section,
                                    delta: inout Delta) throws {
        let previous = section.body
        try setSection(op, section: &section)
        try setLineLanguages(op, section: section, previous: previous, into: &delta.lineLanguages)
        if op["translation"] != nil {
            if delta.currentTranslations == nil { delta.currentTranslations = [] }
            delta.currentTranslations?.insert(section.id)
        } else if !previous.utf16.elementsEqual(section.body.utf16) {
            delta.currentTranslations?.remove(section.id)
        }
    }

    private static func setLineLanguages(_ op: [String: Any], section: SongContentSnapshot.Section,
                                         previous: String?, into values: inout [UUID: [String]]?) throws {
        if let input = op["lineLanguages"] {
            guard let codes = input as? [String], codes.count == MCPCreation.sungLines(section.body).count else {
                throw MCPWorkError.invalid_arguments
            }
            let normalized = try codes.map { try MCPCreation.language($0) }
            if values == nil { values = [:] }
            values?[section.id] = normalized
        } else if !(previous?.utf16.elementsEqual(section.body.utf16) ?? false) {
            values?[section.id] = nil
        }
    }

    private static func setMetadata(_ values: [String: Any], in song: inout SongContentSnapshot) throws {
        if let artist = values["artist"] { song.artist = try string(artist, limit: 512) }
        if let album = values["album"] { song.album = try string(album, limit: 512) }
        if let value = values["languages"] {
            let languages = try words(value, count: 9, size: 20)
            guard !languages.isEmpty, languages.allSatisfy({ $0.range(of: #"^[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8})*$"#, options: .regularExpression) != nil }) else {
                throw MCPWorkError.invalid_arguments
            }
            song.languagesString = languages.normalizedLanguageCodes().joined(separator: ",")
        }
        if let bpm = values["bpm"] { song.bpm = try bpm is NSNull ? nil : integer(bpm, in: 1...400) }
        if let key = values["musicalKey"] { song.musicalKey = try key is NSNull ? nil : string(key, limit: 64) }
        if let beat = values["beat"] {
            let value = try string(beat, limit: 8)
            guard value.range(of: #"^([1-9]|[12][0-9]|3[0-2])/(1|2|4|8|16|32)$"#, options: .regularExpression) != nil else {
                throw MCPWorkError.invalid_arguments
            }
            song.beat = value
        }
        if let tags = values["tags"] { song.tagsString = try words(tags, count: 40, size: 128).joined(separator: ",") }
    }

    private static func sectionInsertion(_ args: [String: Any], song: SongContentSnapshot) throws -> Int {
        guard let before = try optionalID("beforeID", args) else { return song.sections.count }
        guard let index = song.sections.firstIndex(where: { $0.id == before }) else { throw MCPWorkError.unavailable_or_missing }
        return index
    }

    private static func setSection(_ op: [String: Any], section: inout SongContentSnapshot.Section) throws {
        let oldBody = section.body
        if let value = op["body"] { section.body = try string(value, limit: 24_000) }
        if let value = op["translation"] { section.translation = try string(value, limit: 24_000) }
        if let value = op["notes"] { section.notes = try string(value, limit: 16_000) }
        if let value = op["beatCount"] { section.beatCount = try integer(value, in: 0...1024) }
        if let type = op["typeName"] {
            let value = try name(type)
            guard let preset = SectionTypePreset.find(named: value) else { throw MCPWorkError.invalid_arguments }
            section.typeName = preset.name
            section.colorHex = preset.colorHex
        }
        if let name = op["customName"] { section.customName = try string(name, limit: 256) }
        if let tag = op["customTag"] { section.customTag = try string(tag, limit: 256) }
        if op["typeName"] != nil || op["customTag"] != nil {
            section.marker = section.customTag.isEmpty
                ? (SectionTypePreset.find(named: section.typeName)?.defaultTag ?? "[\(section.typeName)]") : section.customTag
        }
        let previous = section.annotations
        let body = section.body
        let provenRanges = provenAnnotationRanges(for: previous, from: oldBody, to: body)

        if let readings = op["annotations"] {
            guard let values = readings as? [[String: Any]], values.count <= 300 else { throw MCPWorkError.invalid_arguments }

            struct ParsedReading {
                let explicitID: UUID?
                let rangeStart: Int
                let rangeLength: Int
                let original: String
                let phonetic: String
                let language: String
            }

            var seenExplicitIDs = Set<UUID>()
            let parsed: [ParsedReading] = try values.map { value in
                try keys(value, ["id", "rangeStart", "rangeLength", "original", "phonetic", "language"])
                let explicitID = try optionalID("id", value)
                if let explicitID {
                    guard seenExplicitIDs.insert(explicitID).inserted else { throw MCPWorkError.invalid_arguments }
                }
                let start = try integer(value["rangeStart"], in: 0...body.utf16.count)
                let length = try integer(value["rangeLength"], in: 1...max(1, body.utf16.count))
                let original = try string(value["original"], limit: 256)
                let phonetic = try name(value["phonetic"])
                let language = try name(value["language"])
                guard validRange(start, length, original, body) else { throw MCPWorkError.invalid_arguments }
                return ParsedReading(explicitID: explicitID, rangeStart: start, rangeLength: length,
                                     original: original, phonetic: phonetic, language: language)
            }

            var unmatched = previous
            var resolved = [SongContentSnapshot.Annotation?](repeating: nil, count: parsed.count)

            // 第一遍：按显式稳定 ID 绑定已有注音；必须精确匹配同一文字出现位置的唯一确定映射，严禁改绑到另一处同字。
            for (idx, item) in parsed.enumerated() {
                guard let explicitID = item.explicitID else { continue }
                guard let prevIdx = unmatched.firstIndex(where: { $0.id == explicitID }) else {
                    throw MCPWorkError.unavailable_or_missing
                }
                let old = unmatched.remove(at: prevIdx)
                guard let proven = provenRanges[old.id],
                      item.rangeStart == proven.start,
                      item.rangeLength == proven.length,
                      item.original.utf16.elementsEqual(old.original.utf16) else {
                    throw MCPWorkDetailError(status: MCPWorkError.permission_denied.rawValue, detail: [
                        "reason": "annotation_identity_unproven",
                        "requiredTool": MCPProtocol.Tool.deleteAnnotations.rawValue,
                        "unresolvedAnnotationIDs": [old.id.uuidString],
                        "hint": "Existing annotation identity cannot be proved or reassigned to another occurrence. Request approval via song_annotations_delete_request in this work round first, then retry song_edit."
                    ])
                }
                var updated = old
                updated.rangeStart = item.rangeStart
                updated.rangeLength = item.rangeLength
                updated.original = item.original
                updated.phonetic = item.phonetic
                updated.language = item.language
                resolved[idx] = updated
            }

            // 第二遍：未带 ID 的项，仅在已证明的同一文字出现位置上做一对一完全一致匹配。
            for (idx, item) in parsed.enumerated() where resolved[idx] == nil {
                if let prevIdx = unmatched.firstIndex(where: { old in
                    guard let proven = provenRanges[old.id] else { return false }
                    return proven.start == item.rangeStart && proven.length == item.rangeLength &&
                        old.original.utf16.elementsEqual(item.original.utf16) &&
                        old.phonetic.utf16.elementsEqual(item.phonetic.utf16) &&
                        old.language.utf16.elementsEqual(item.language.utf16)
                }) {
                    var updated = unmatched.remove(at: prevIdx)
                    updated.rangeStart = item.rangeStart
                    updated.rangeLength = item.rangeLength
                    resolved[idx] = updated
                }
            }

            // 第三遍：未带 ID 的项，仅在已证明的同一文字出现位置上匹配原地或确定重定位后的改读音/语言。
            for (idx, item) in parsed.enumerated() where resolved[idx] == nil {
                if let prevIdx = unmatched.firstIndex(where: { old in
                    guard let proven = provenRanges[old.id] else { return false }
                    return proven.start == item.rangeStart && proven.length == item.rangeLength &&
                        old.original.utf16.elementsEqual(item.original.utf16)
                }) {
                    var updated = unmatched.remove(at: prevIdx)
                    updated.rangeStart = item.rangeStart
                    updated.rangeLength = item.rangeLength
                    updated.phonetic = item.phonetic
                    updated.language = item.language
                    resolved[idx] = updated
                }
            }

            // 禁止通过 song_edit 静默删减、替换或绕过无法证明归属的既有注音实体；必须先经 song_annotations_delete_request 批准。
            guard unmatched.isEmpty else {
                let reason = unmatched.contains(where: { provenRanges[$0.id] == nil })
                    ? "annotation_identity_unproven" : "annotation_deletion_requires_approval"
                throw MCPWorkDetailError(status: MCPWorkError.permission_denied.rawValue, detail: [
                    "reason": reason,
                    "requiredTool": MCPProtocol.Tool.deleteAnnotations.rawValue,
                    "unresolvedAnnotationIDs": unmatched.map { $0.id.uuidString },
                    "hint": "Existing pronunciation annotations cannot be removed or reassigned through song_edit. Request approval via song_annotations_delete_request in this work round first, then retry song_edit."
                ])
            }

            section.annotations = parsed.enumerated().map { idx, item in
                resolved[idx] ?? SongContentSnapshot.Annotation(PronunciationAnnotation(
                    rangeStart: item.rangeStart, rangeLength: item.rangeLength,
                    original: item.original, phonetic: item.phonetic,
                    language: item.language, isAutoGenerated: true))
            }.sorted { $0.rangeStart < $1.rangeStart }

            for (left, right) in zip(section.annotations, section.annotations.dropFirst()) {
                guard left.rangeStart + left.rangeLength <= right.rangeStart else { throw MCPWorkError.invalid_arguments }
            }
        } else if !section.body.utf16.elementsEqual(oldBody.utf16), !section.annotations.isEmpty {
            // 未传 annotations 但修改了正文（含 Unicode 等价写法变换）：仅当全部既有注音均可双向唯一确定归属且无重叠时自动保留原稳定 ID；否则返回 conflict 并附可执行提示。
            let unresolved = section.annotations.filter { provenRanges[$0.id] == nil }.map { $0.id.uuidString }
            guard unresolved.isEmpty else {
                throw MCPWorkDetailError(status: MCPWorkError.conflict.rawValue, detail: [
                    "reason": "annotation_remapping_ambiguous_or_removed",
                    "requiredTool": MCPProtocol.Tool.deleteAnnotations.rawValue,
                    "unresolvedAnnotationIDs": unresolved,
                    "hint": "This lyric edit modifies or makes ambiguous an existing annotated span. Request approval via song_annotations_delete_request in this work round first, then retry song_edit."
                ])
            }
            var remapped: [SongContentSnapshot.Annotation] = []
            for old in section.annotations {
                guard let proven = provenRanges[old.id] else { throw MCPWorkError.conflict }
                var kept = old
                kept.rangeStart = proven.start
                kept.rangeLength = proven.length
                remapped.append(kept)
            }
            remapped.sort { $0.rangeStart < $1.rangeStart }
            for (left, right) in zip(remapped, remapped.dropFirst()) {
                guard left.rangeStart + left.rangeLength <= right.rangeStart else { throw MCPWorkError.conflict }
            }
            section.annotations = remapped
        }
        if op["annotations"] != nil || !section.body.utf16.elementsEqual(oldBody.utf16) {
            guard hasValidAnnotations(in: section) else { throw MCPWorkError.conflict }
        }
    }

    private static func commonAffixLengths(from oldUnits: [UInt16], to newUnits: [UInt16]) -> (prefix: Int, suffix: Int) {
        let minLen = min(oldUnits.count, newUnits.count)
        var prefix = 0
        while prefix < minLen && oldUnits[prefix] == newUnits[prefix] {
            prefix += 1
        }
        let maxSuffix = minLen - prefix
        var suffix = 0
        while suffix < maxSuffix &&
              oldUnits[oldUnits.count - 1 - suffix] == newUnits[newUnits.count - 1 - suffix] {
            suffix += 1
        }
        return (prefix, suffix)
    }

    private static func alignedUTF16Map(from oldUnits: [UInt16], to newUnits: [UInt16],
                                        prefix: Int, suffix: Int) -> (mapping: [Int?], lcs: Int) {
        let oldCount = oldUnits.count
        let newCount = newUnits.count
        var mapping = [Int?](repeating: nil, count: oldCount)
        for i in 0..<prefix { mapping[i] = i }
        for s in 0..<suffix {
            mapping[oldCount - 1 - s] = newCount - 1 - s
        }
        let oldMidEnd = oldCount - suffix
        let newMidEnd = newCount - suffix
        if prefix >= oldMidEnd || prefix >= newMidEnd {
            return (mapping, prefix + suffix)
        }
        let oldMid = Array(oldUnits[prefix..<oldMidEnd])
        let newMid = Array(newUnits[prefix..<newMidEnd])
        let diff = newMid.difference(from: oldMid)
        var removed = Set<Int>()
        var inserted = Set<Int>()
        for change in diff {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): inserted.insert(offset)
            }
        }
        let keptOld = (0..<oldMid.count).filter { !removed.contains($0) }
        let keptNew = (0..<newMid.count).filter { !inserted.contains($0) }
        for (o, n) in zip(keptOld, keptNew) {
            mapping[prefix + o] = prefix + n
        }
        return (mapping, prefix + suffix + keptOld.count)
    }

    /// 带公共前后缀剥离与计算预算护栏的精确 LCS 长度；若中间差异超出安全预算返回 nil，交由调用方保守拦截。
    private static func boundedLCSLength(from oldUnits: [UInt16], to newUnits: [UInt16],
                                         maxSpan: Int, spent: inout Int, budgetLimit: Int) -> Int? {
        guard !oldUnits.isEmpty, !newUnits.isEmpty else { return 0 }
        let (prefix, suffix) = commonAffixLengths(from: oldUnits, to: newUnits)
        let oldMidEnd = oldUnits.count - suffix
        let newMidEnd = newUnits.count - suffix
        if prefix >= oldMidEnd || prefix >= newMidEnd {
            return prefix + suffix
        }
        let span = (oldMidEnd - prefix) + (newMidEnd - prefix)
        guard span <= maxSpan, spent + span <= budgetLimit else { return nil }
        spent += span
        let oldMid = Array(oldUnits[prefix..<oldMidEnd])
        let newMid = Array(newUnits[prefix..<newMidEnd])
        let diff = newMid.difference(from: oldMid)
        var removedCount = 0
        for change in diff {
            if case .remove = change { removedCount += 1 }
        }
        return prefix + suffix + (oldMid.count - removedCount)
    }

    /// 充要归属证明（三层优化版）：
    /// 1. 通道 A（O(N) 零 diff）：落在未动前缀/后缀且自身全部码元均未出现在变更区间的注音，严格唯一对应平移后位置；
    /// 2. 通道 B（剥离前后缀的精确桥点反证）：对受波及注音执行正向映射 + 双边 LCS 桥点反证（剔除旧/新区间均使总 LCS 严格下降 rangeLength）；
    /// 3. 预算护栏：等长大替换或大范围重排超过安全计算预算时，保守不自动放行受波及注音，引导走 song_annotations_delete_request 审批，保护主线程不阻塞。
    static func provenAnnotationRanges(
        for previous: [SongContentSnapshot.Annotation],
        from oldBody: String,
        to newBody: String
    ) -> [UUID: (start: Int, length: Int)] {
        guard !previous.isEmpty else { return [:] }
        if newBody.utf16.elementsEqual(oldBody.utf16) {
            var fixed: [UUID: (start: Int, length: Int)] = [:]
            for old in previous where validRange(old.rangeStart, old.rangeLength, old.original, newBody) {
                fixed[old.id] = (old.rangeStart, old.rangeLength)
            }
            return fixed
        }
        let oldUnits = Array(oldBody.utf16)
        let newUnits = Array(newBody.utf16)
        let oldCount = oldUnits.count
        let newCount = newUnits.count
        guard oldCount > 0, newCount > 0 else { return [:] }

        let (rawPrefix, rawSuffix) = commonAffixLengths(from: oldUnits, to: newUnits)
        let oldMidEnd = oldCount - rawSuffix
        let newMidEnd = newCount - rawSuffix
        let editSpan = (oldMidEnd - rawPrefix) + (newMidEnd - rawPrefix)

        var editedCodeUnits = Set<UInt16>()
        editedCodeUnits.reserveCapacity(min(editSpan, 1024))
        if rawPrefix < oldMidEnd {
            for i in rawPrefix..<oldMidEnd { editedCodeUnits.insert(oldUnits[i]) }
        }
        if rawPrefix < newMidEnd {
            for i in rawPrefix..<newMidEnd { editedCodeUnits.insert(newUnits[i]) }
        }

        // 通道 A：O(N) 零 diff 字符集铁证，覆盖合法局部编辑与 emoji 平移
        var proven: [UUID: (start: Int, length: Int)] = [:]
        var remaining: [SongContentSnapshot.Annotation] = []
        let shift = newCount - oldCount
        for old in previous {
            let start = old.rangeStart
            let length = old.rangeLength
            guard start >= 0, length > 0, start + length <= oldCount else { continue }
            var touchesEdited = false
            for idx in start..<(start + length) {
                if editedCodeUnits.contains(oldUnits[idx]) {
                    touchesEdited = true
                    break
                }
            }
            if !touchesEdited {
                if start + length <= rawPrefix {
                    if validRange(start, length, old.original, newBody) {
                        proven[old.id] = (start, length)
                        continue
                    }
                } else if start >= oldMidEnd {
                    let targetStart = start + shift
                    if targetStart >= 0, validRange(targetStart, length, old.original, newBody) {
                        proven[old.id] = (targetStart, length)
                        continue
                    }
                }
            }
            remaining.append(old)
        }
        guard !remaining.isEmpty else { return proven }

        // 通道 C 预算护栏：限制单次与累计差异计算量，防止长段落等长大替换拖慢主线程
        let maxDiffSpan = 800
        let maxTotalDiffBudget = 4_000
        guard editSpan <= maxDiffSpan else { return proven }

        var spentBudget = editSpan
        let fwdResult = alignedUTF16Map(from: oldUnits, to: newUnits, prefix: rawPrefix, suffix: rawSuffix)
        let totalLCS = fwdResult.lcs
        let fwd = fwdResult.mapping

        // 通道 B：正向连续映射 + 双边 LCS 桥点充要反证
        for old in remaining {
            let start = old.rangeStart
            let length = old.rangeLength
            guard let targetStart = fwd[start] else { continue }
            var contiguous = true
            for offset in 1..<length {
                if fwd[start + offset] != targetStart + offset {
                    contiguous = false
                    break
                }
            }
            guard contiguous, validRange(targetStart, length, old.original, newBody) else { continue }

            // 桥点反证 1：剔除旧注音区间后全局最优 LCS 必须严格下降 length
            var oldWithout = oldUnits
            oldWithout.removeSubrange(start..<(start + length))
            guard let withoutOldLCS = boundedLCSLength(
                from: oldWithout, to: newUnits,
                maxSpan: maxDiffSpan, spent: &spentBudget, budgetLimit: maxTotalDiffBudget
            ) else {
                if spentBudget >= maxTotalDiffBudget { break }
                continue
            }
            guard withoutOldLCS == totalLCS - length else { continue }

            // 桥点反证 2：剔除新目标区间后全局最优 LCS 必须严格下降 length
            var newWithout = newUnits
            newWithout.removeSubrange(targetStart..<(targetStart + length))
            guard let withoutNewLCS = boundedLCSLength(
                from: oldUnits, to: newWithout,
                maxSpan: maxDiffSpan, spent: &spentBudget, budgetLimit: maxTotalDiffBudget
            ) else {
                if spentBudget >= maxTotalDiffBudget { break }
                continue
            }
            guard withoutNewLCS == totalLCS - length else { continue }

            proven[old.id] = (targetStart, length)
        }
        return proven
    }

    nonisolated static func validRange(_ start: Int, _ count: Int, _ original: String, _ text: String) -> Bool {
        let units = text.utf16
        guard start >= 0, count > 0, start <= units.count, count <= units.count - start else { return false }
        let lower = units.index(units.startIndex, offsetBy: start)
        let upper = units.index(lower, offsetBy: count)
        guard lower.samePosition(in: text.unicodeScalars) != nil,
              upper.samePosition(in: text.unicodeScalars) != nil else { return false }
        return units[lower..<upper].elementsEqual(original.utf16)
    }

    nonisolated static func hasValidAnnotations(in section: SongContentSnapshot.Section) -> Bool {
        let sorted = section.annotations.sorted {
            $0.rangeStart == $1.rangeStart ? $0.rangeLength < $1.rangeLength : $0.rangeStart < $1.rangeStart
        }
        for ann in sorted {
            guard validRange(ann.rangeStart, ann.rangeLength, ann.original, section.body) else { return false }
        }
        for (left, right) in zip(sorted, sorted.dropFirst()) {
            guard left.rangeStart + left.rangeLength <= right.rangeStart else { return false }
        }
        return true
    }

    static func id(_ value: Any?) throws -> UUID {
        guard let str = value as? String, let id = UUID(uuidString: str) else { throw MCPWorkError.invalid_arguments }
        return id
    }

    private static func optionalID(_ key: String, _ args: [String: Any]) throws -> UUID? {
        try args[key].map { try id($0) }
    }

    static func keys(_ args: [String: Any], _ valid: Set<String>) throws {
        guard Set(args.keys).isSubset(of: valid) else { throw MCPWorkError.invalid_arguments }
    }

    private static func integer(_ value: Any?, in range: ClosedRange<Int>) throws -> Int {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              let integer = value as? Int, range.contains(integer) else { throw MCPWorkError.invalid_arguments }
        return integer
    }

    private static func string(_ value: Any?, limit: Int) throws -> String {
        guard let value = value as? String, value.utf8.count <= limit, !value.contains("\0") else {
            throw MCPWorkError.invalid_arguments
        }
        return value
    }

    private static func name(_ value: Any?) throws -> String {
        let name = try string(value, limit: 512).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.rangeOfCharacter(from: .controlCharacters) == nil else { throw MCPWorkError.invalid_arguments }
        return name
    }

    private static func words(_ value: Any, count: Int, size: Int) throws -> [String] {
        guard let values = value as? [String], values.count <= count,
              values.allSatisfy({ !$0.isEmpty && $0.utf8.count <= size && !$0.contains(",") &&
                  $0.rangeOfCharacter(from: .controlCharacters) == nil }) else { throw MCPWorkError.invalid_arguments }
        return values
    }

    private static func nextOrder(_ orders: [Int]) throws -> Int {
        let highest = orders.max() ?? -1
        guard highest < Int.max else { throw MCPWorkError.order_limit }
        return highest + 1
    }
}

@MainActor
enum MCPWorkApply {
    typealias Delta = MCPWorkLibrary.Delta
    private typealias SongPlacement = MCPWorkLibrary.SongPlacement
    private typealias FolderPlacement = MCPWorkLibrary.FolderPlacement

    private static func isFolderBefore(_ lhs: SongFolder, _ rhs: SongFolder) -> Bool {
        lhs.sortOrder == rhs.sortOrder ? lhs.id.uuidString < rhs.id.uuidString : lhs.sortOrder < rhs.sortOrder
    }

    static func captureRollbackOrder(in delta: inout Delta, context: ModelContext) throws {
        let restored = Set(delta.restoredPositions)
        if !restored.isEmpty {
            let affectedFolders = Set(restored.map(\.folderID))
            let untouched = try context.fetch(FetchDescriptor<Song>()).filter {
                delta.songs[$0.id] == nil && affectedFolders.contains($0.folder?.id)
            }
            let siblings = Dictionary(grouping: untouched, by: { $0.folder?.id })
            var neighbors: [UUID: SongPlacement] = [:]
            for position in restored {
                guard let group = siblings[position.folderID] else { continue }
                // The round's own songs are already checked against their full saved snapshots.
                let previous = group.lazy.filter { $0.sortOrder < position.order }.max(by: Song.isBeforeInManualOrder)
                let next = group.lazy.filter { $0.sortOrder > position.order }.min(by: Song.isBeforeInManualOrder)
                for song in [previous, next].compactMap({ $0 }) {
                    neighbors[song.id] = SongPlacement(song)
                }
            }
            delta.rollbackNeighbors = neighbors
            delta.rollbackSharedPositions = occupants(of: restored, among: untouched, delta: delta)
        }

        let restoredFolders = Set(delta.restoredFolderPositions)
        if !restoredFolders.isEmpty {
            let affectedParents = Set(restoredFolders.map(\.parentID))
            let deleted = delta.deletedFolders ?? []
            let untouchedFolders = try context.fetch(FetchDescriptor<SongFolder>()).filter {
                !$0.isSystem && MCPReadLibrary.isInLibrary($0) &&
                delta.folders[$0.id] == nil && !deleted.contains($0.id) &&
                affectedParents.contains($0.parent?.id)
            }
            let siblings = Dictionary(grouping: untouchedFolders, by: { $0.parent?.id })
            var folderNeighbors: [UUID: FolderPlacement] = [:]
            for position in restoredFolders {
                guard let group = siblings[position.parentID] else { continue }
                let previous = group.lazy.filter { $0.sortOrder < position.order }.max(by: Self.isFolderBefore)
                let next = group.lazy.filter { $0.sortOrder > position.order }.min(by: Self.isFolderBefore)
                for folder in [previous, next].compactMap({ $0 }) {
                    folderNeighbors[folder.id] = FolderPlacement(folder)
                }
            }
            delta.rollbackFolderNeighbors = folderNeighbors
            delta.rollbackFolderSharedPositions = folderOccupants(of: restoredFolders, among: untouchedFolders, delta: delta)
        }
    }

    private static func occupants(of positions: Set<SongPlacement>, among songs: [Song],
                                  delta: Delta) -> [UUID: SongPlacement] {
        guard !positions.isEmpty else { return [:] }
        var occupants: [UUID: SongPlacement] = [:]
        for song in songs where delta.songs[song.id] == nil {
            let placement = SongPlacement(song)
            if positions.contains(placement) { occupants[song.id] = placement }
        }
        return occupants
    }

    private static func folderOccupants(of positions: Set<FolderPlacement>, among folders: [SongFolder],
                                        delta: Delta) -> [UUID: FolderPlacement] {
        guard !positions.isEmpty else { return [:] }
        let deleted = delta.deletedFolders ?? []
        var occupants: [UUID: FolderPlacement] = [:]
        for folder in folders where !folder.isSystem && MCPReadLibrary.isInLibrary(folder)
            && delta.folders[folder.id] == nil && !deleted.contains(folder.id) {
            let placement = FolderPlacement(folder)
            if positions.contains(placement) { occupants[folder.id] = placement }
        }
        return occupants
    }

    static func validate(_ delta: Delta, undo: Bool, context: ModelContext) throws {
        let allFolders = try context.fetch(FetchDescriptor<SongFolder>())
        let allSongs = try context.fetch(FetchDescriptor<Song>())
        let folders = Dictionary(uniqueKeysWithValues: allFolders.map { ($0.id, $0) })
        let songs = Dictionary(uniqueKeysWithValues: allSongs.map { ($0.id, $0) })
        let deletedFolders = delta.deletedFolders ?? []
        let createdFolderIDs = Set(delta.folders.keys.filter { delta.beforeFolders?[$0] == nil })
        for (id, folder) in delta.folders {
            let before = delta.beforeFolders?[id]
            if undo {
                guard folders[id].map(LibraryArchive.Folder.init) == folder else { throw MCPWorkError.conflict }
                if let before, let parent = before.parentID, !deletedFolders.contains(parent),
                   delta.beforeFolders?[parent] == nil,
                   !MCPReadLibrary.isInLibrary(folders[parent]) || folders[parent] == nil {
                    throw MCPWorkError.conflict
                }
            } else if let before {
                guard let current = folders[id], !current.isSystem,
                      LibraryArchive.Folder(current) == before else { throw MCPWorkError.conflict }
            } else {
                guard folders[id] == nil else { throw MCPWorkError.conflict }
            }
            if !undo, let parent = folder.parentID, delta.folders[parent] == nil {
                guard !deletedFolders.contains(parent),
                      let liveParent = folders[parent], MCPReadLibrary.isInLibrary(liveParent) else {
                    throw MCPWorkError.conflict
                }
            }
        }
        for id in deletedFolders {
            guard let before = delta.beforeFolders?[id], !before.isSystem else { throw MCPWorkError.conflict }
            if undo {
                guard folders[id] == nil else { throw MCPWorkError.conflict }
                if let parent = before.parentID, !deletedFolders.contains(parent), delta.beforeFolders?[parent] == nil {
                    guard let liveParent = folders[parent], MCPReadLibrary.isInLibrary(liveParent) else {
                        throw MCPWorkError.conflict
                    }
                }
            } else {
                guard let current = folders[id], !current.isSystem,
                      LibraryArchive.Folder(current) == before else { throw MCPWorkError.conflict }
            }
        }
        if !undo && !deletedFolders.isEmpty {
            // 提交前二次核对：正式库中不得存在未纳入本轮 delta 的新子文件夹或新歌曲位于待删目录下
            guard !allFolders.contains(where: {
                !deletedFolders.contains($0.id) && delta.folders[$0.id] == nil &&
                $0.parent.map { deletedFolders.contains($0.id) } == true
            }), !allSongs.contains(where: {
                delta.songs[$0.id] == nil && $0.folder.map { deletedFolders.contains($0.id) } == true
            }) else { throw MCPWorkError.conflict }
        }
        if !undo, let approvedList = delta.approvedFolderSubtrees, !approvedList.isEmpty {
            // 提交前核验每项已批准文件夹删除/解散的正式完整子树、目的地祖先链与草稿边界，拦截批准后本机或草稿的任何越界漂移。
            let liveFolderMap = Dictionary(uniqueKeysWithValues: allFolders.map { ($0.id, LibraryArchive.Folder($0)) })
            let liveSongMap = Dictionary(uniqueKeysWithValues: allSongs.map { ($0.id, SongContentSnapshot($0)) })
            let draftFolders = try MCPWorkLibrary.allActiveFolders(delta: delta, context: context)
            let draftSongs = try MCPWorkLibrary.allActiveSongs(delta: delta, context: context)
            for approved in approvedList {
                let officialParentID = approved.destinationAncestry.first?.id
                let liveAncestry = try MCPWorkLibrary.officialDestinationAncestry(of: officialParentID, liveFolders: liveFolderMap)
                guard liveAncestry == approved.destinationAncestry else { throw MCPWorkError.conflict }

                let liveSub = try MCPWorkLibrary.officialSubtree(root: approved.targetID, liveFolders: liveFolderMap, liveSongs: liveSongMap)
                guard liveSub.folders == approved.officialFolders,
                      liveSub.songFingerprints == approved.officialSongFingerprints else {
                    throw MCPWorkError.conflict
                }

                for folder in draftFolders {
                    if let pid = folder.parentID, approved.draftFolderIDs.contains(pid),
                       !approved.draftFolderIDs.contains(folder.id) {
                        throw MCPWorkError.conflict
                    }
                }
                for song in draftSongs {
                    if let fid = song.folderID, approved.draftFolderIDs.contains(fid),
                       !approved.draftSongIDs.contains(song.id) {
                        throw MCPWorkError.conflict
                    }
                }
            }
        }
        if !undo {
            // 提交前独立复核本轮新占用的目标文件夹排序位与在库歌曲排序位，拦截批准后本机在目的地插入占位造成的重复排序碰撞。
            var claimedFolderPositions = Set<FolderPlacement>()
            for (id, after) in delta.folders {
                let targetPos = FolderPlacement(after)
                let previousPos = delta.beforeFolders?[id].map(FolderPlacement.init)
                if previousPos != targetPos {
                    guard claimedFolderPositions.insert(targetPos).inserted else { throw MCPWorkError.conflict }
                }
            }
            if !claimedFolderPositions.isEmpty {
                guard folderOccupants(of: claimedFolderPositions, among: allFolders, delta: delta).isEmpty else {
                    throw MCPWorkError.conflict
                }
            }

            let activeLiveSongs = allSongs.filter { MCPReadLibrary.isInLibrary($0.folder) }
            var claimedSongPositions = Set<SongPlacement>()
            for (id, after) in delta.songs where delta.approvedTrash?.contains(id) != true {
                let targetPos = SongPlacement(after)
                let previousPos = delta.beforeSongs[id].map(SongPlacement.init)
                if previousPos != targetPos {
                    guard claimedSongPositions.insert(targetPos).inserted else { throw MCPWorkError.conflict }
                }
            }
            if !claimedSongPositions.isEmpty {
                guard occupants(of: claimedSongPositions, among: activeLiveSongs, delta: delta).isEmpty else {
                    throw MCPWorkError.conflict
                }
            }
        }
        if undo {
            guard !allFolders.contains(where: {
                $0.parent.map { createdFolderIDs.contains($0.id) } == true && !createdFolderIDs.contains($0.id)
            }), !allSongs.contains(where: {
                $0.folder.map { createdFolderIDs.contains($0.id) } == true && delta.songs[$0.id] == nil
            }) else { throw MCPWorkError.conflict }

            let restored = Set(delta.restoredPositions)
            // Receipts predating shared-position tracking still require every restored slot to be vacant.
            guard occupants(of: restored, among: allSongs, delta: delta) == (delta.rollbackSharedPositions ?? [:]) else {
                throw MCPWorkError.conflict
            }
            guard restored.isEmpty || delta.rollbackNeighbors != nil else { throw MCPWorkError.order_baseline_unavailable }
            for (id, expected) in delta.rollbackNeighbors ?? [:] {
                guard songs[id].map(SongPlacement.init) == expected else { throw MCPWorkError.conflict }
            }

            let restoredFolders = Set(delta.restoredFolderPositions)
            if !restoredFolders.isEmpty {
                guard delta.rollbackFolderNeighbors != nil else { throw MCPWorkError.order_baseline_unavailable }
                guard folderOccupants(of: restoredFolders, among: allFolders, delta: delta) == (delta.rollbackFolderSharedPositions ?? [:]) else {
                    throw MCPWorkError.conflict
                }
                for (id, expected) in delta.rollbackFolderNeighbors ?? [:] {
                    guard let live = folders[id], !live.isSystem, MCPReadLibrary.isInLibrary(live),
                          FolderPlacement(live) == expected else { throw MCPWorkError.conflict }
                }
            }
        }
        let trashID = SongFolder.fetchTrashFolder(context: context)?.id
        for id in delta.songs.keys {
            let allowedTrash = delta.approvedTrash?.contains(id) == true && delta.songs[id]?.folderID == trashID && trashID != nil
            if delta.approvedTrash?.contains(id) == true && !allowedTrash { throw MCPWorkError.conflict }
            let expected = undo ? delta.songs[id] : delta.beforeSongs[id]
            let found = songs[id].map(SongContentSnapshot.init)
            guard try MCPWorkLibrary.fingerprint(found) == MCPWorkLibrary.fingerprint(expected) else { throw MCPWorkError.conflict }
            if let model = songs[id], !MCPReadLibrary.isInLibrary(model.folder), !(undo && allowedTrash) {
                throw MCPWorkError.conflict
            }
        }
        for value in (undo ? delta.beforeSongs : delta.songs).values {
            guard let folderID = value.folderID else { continue }
            if undo {
                if deletedFolders.contains(folderID) || delta.beforeFolders?[folderID] != nil { continue }
                guard let folder = folders[folderID], MCPReadLibrary.isInLibrary(folder) else { throw MCPWorkError.conflict }
            } else {
                if delta.folders[folderID] != nil { continue }
                if delta.approvedTrash?.contains(value.id) == true, folderID == trashID { continue }
                guard !deletedFolders.contains(folderID),
                      let folder = folders[folderID], MCPReadLibrary.isInLibrary(folder) else { throw MCPWorkError.conflict }
            }
        }
        // 提交与回滚前最终不变量守卫：所有新增或相对基线有精确 UTF-16 变动的段落，注音范围必须精确匹配正文原字且不重叠。
        let targetSongs = undo ? delta.beforeSongs : delta.songs
        let referenceSongs = undo ? delta.songs : delta.beforeSongs
        for (id, value) in targetSongs {
            if !undo && delta.approvedTrash?.contains(id) == true { continue }
            let baselineSections = Dictionary(uniqueKeysWithValues: (referenceSongs[id]?.sections ?? []).map { ($0.id, $0) })
            for section in value.sections {
                if let baseline = baselineSections[section.id], baseline == section { continue }
                guard MCPWorkLibrary.hasValidAnnotations(in: section) else { throw MCPWorkError.conflict }
            }
        }
    }

    static func apply(_ delta: Delta, undo: Bool, context: ModelContext) throws {
        var folders = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<SongFolder>()).map { ($0.id, $0) })
        let songs = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<Song>()).map { ($0.id, $0) })
        let deletedFolders = delta.deletedFolders ?? []
        if !undo {
            for (id, value) in delta.folders {
                if let existing = folders[id] {
                    existing.name = value.name
                    existing.sortOrder = value.sortOrder
                    existing.colorHex = value.colorHex
                } else {
                    let folder = SongFolder(name: value.name, sortOrder: value.sortOrder, colorHex: value.colorHex)
                    folder.id = value.id
                    folder.createdAt = value.createdAt
                    context.insert(folder)
                    folders[value.id] = folder
                }
            }
            for value in delta.folders.values {
                folders[value.id]?.parent = value.parentID.flatMap { folders[$0] }
            }
        } else {
            // 回滚时先按原稳定 ID 与元数据重建所有被删除的文件夹，再连接父子关系
            for id in deletedFolders {
                guard let value = delta.beforeFolders?[id] else { continue }
                let folder = SongFolder(name: value.name, sortOrder: value.sortOrder, colorHex: value.colorHex)
                folder.id = value.id
                folder.createdAt = value.createdAt
                context.insert(folder)
                folders[value.id] = folder
            }
            for (id, value) in delta.beforeFolders ?? [:] {
                guard let folder = folders[id] else { continue }
                folder.name = value.name
                folder.sortOrder = value.sortOrder
                folder.colorHex = value.colorHex
                folder.parent = value.parentID.flatMap { folders[$0] }
            }
        }
        for (id, value) in (undo ? delta.beforeSongs : delta.songs) {
            let current = songs[id]
            let song = current ?? value.makeModel(preservingIdentity: true)
            if current == nil {
                context.insert(song)
            } else {
                update(song, from: value, context: context)
            }
            song.folder = value.folderID.flatMap { folders[$0] }
        }
        if !undo {
            for id in deletedFolders {
                if let folder = folders[id] { context.delete(folder) }
            }
        } else {
            for id in delta.songs.keys where delta.beforeSongs[id] == nil {
                if let song = songs[id] { context.delete(song) }
            }
            for id in delta.folders.keys where delta.beforeFolders?[id] == nil {
                if let folder = folders[id] { context.delete(folder) }
            }
        }
    }

    private static func update(_ song: Song, from value: SongContentSnapshot, context: ModelContext) {
        let before = SongContentSnapshot(song)
        song.title = value.title; song.artist = value.artist; song.album = value.album
        song.languagesString = value.languagesString; song.bpm = value.bpm; song.musicalKey = value.musicalKey
        song.beat = value.beat; song.tagsString = value.tagsString
        song.createdAt = value.createdAt; song.updatedAt = value.updatedAt; song.sortOrder = value.sortOrder
        if before.sections != value.sections {
            let sections = Dictionary(uniqueKeysWithValues: song.sections.map { ($0.id, $0) })
            let retained = Set(value.sections.map(\.id))
            for old in sections.values where !retained.contains(old.id) { context.delete(old) }
            for section in value.sections {
                if let current = sections[section.id] {
                    update(current, from: section, context: context)
                } else {
                    let item = section.makeModel(preservingIdentity: true)
                    context.insert(item)
                    item.song = song
                }
            }
        }
        if before.ideas != value.ideas {
            let ideas = Dictionary(uniqueKeysWithValues: song.ideas.map { ($0.id, $0) })
            let retained = Set(value.ideas.map(\.id))
            for old in ideas.values where !retained.contains(old.id) { context.delete(old) }
            for idea in value.ideas {
                let item = ideas[idea.id] ?? SongIdea(order: idea.order)
                if ideas[idea.id] == nil {
                    item.id = idea.id
                    context.insert(item)
                    item.song = song
                }
                item.order = idea.order
                item.content = idea.content
                item.ideaType = idea.ideaType
                item.createdAt = idea.createdAt
            }
        }
    }

    private static func update(_ section: SongSection, from value: SongContentSnapshot.Section, context: ModelContext) {
        let previous = SongContentSnapshot.Section(section)
        guard previous != value else { return }
        section.order = value.order; section.typeName = value.typeName; section.customName = value.customName
        section.customTag = value.customTag; section.marker = value.marker; section.notes = value.notes
        section.translation = value.translation; section.colorHex = value.colorHex; section.body = value.body
        section.isCollapsed = value.isCollapsed; section.beatCount = value.beatCount
        guard previous.annotations != value.annotations else { return }
        let annotations = Dictionary(uniqueKeysWithValues: section.annotations.map { ($0.id, $0) })
        let retained = Set(value.annotations.map(\.id))
        for old in annotations.values where !retained.contains(old.id) { context.delete(old) }
        for reading in value.annotations {
            if let existing = annotations[reading.id] {
                existing.rangeStart = reading.rangeStart
                existing.rangeLength = reading.rangeLength
                existing.original = reading.original
                existing.phonetic = reading.phonetic
                existing.language = reading.language
                existing.isAutoGenerated = reading.isAutoGenerated
                existing.createdAt = reading.createdAt
            } else {
                let item = PronunciationAnnotation(rangeStart: reading.rangeStart, rangeLength: reading.rangeLength,
                    original: reading.original, phonetic: reading.phonetic, language: reading.language, isAutoGenerated: reading.isAutoGenerated)
                item.id = reading.id
                item.createdAt = reading.createdAt
                context.insert(item)
                item.section = section
            }
        }
    }
}

/// A declaration of the creator's requested deliverables. Stored with the active round.
struct MCPCreation: Equatable {
    let instructionLanguage: String
    let lyricsLanguage: String
    let translationLanguage: String?
    let includeTranslation: Bool
    let includeNotes: Bool
    let includeReadings: Bool

    private static let han = try! NSRegularExpression(pattern: "\\p{Han}")
    private static let instrumental: Set<String> = ["Intro", "Interlude", "Solo", "Outro", "Coda"]

    static func parse(_ value: Any?) throws -> Self? {
        guard let value else { return nil }
        guard let args = value as? [String: Any],
              Set(args.keys).isSubset(of: [
                "instructionLanguage", "lyricsLanguage", "delivery", "translationLanguage",
                "includeTranslation", "includeNotes", "includeReadings"
              ]) else { throw MCPWorkError.invalid_arguments }
        let delivery = args["delivery"] as? String ?? "complete"
        guard args["delivery"] == nil || args["delivery"] is String,
              ["complete", "lyrics_only"].contains(delivery) else { throw MCPWorkError.invalid_arguments }
        let explicitTarget = try args["translationLanguage"].map { try language($0) }
        func flag(_ key: String) throws -> Bool {
            guard let value = args[key] else { return delivery == "complete" }
            guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else {
                throw MCPWorkError.invalid_arguments
            }
            return number.boolValue
        }
        let translation = try flag("includeTranslation")
        guard translation || explicitTarget == nil else { throw MCPWorkError.invalid_arguments }
        let notes = try flag("includeNotes")
        let readings = try flag("includeReadings")
        guard delivery != "lyrics_only" || (!translation && !notes && !readings) else {
            throw MCPWorkError.invalid_arguments
        }
        return try Self(instructionLanguage: language(args["instructionLanguage"]),
                        lyricsLanguage: language(args["lyricsLanguage"]), translationLanguage: explicitTarget,
                        includeTranslation: translation, includeNotes: notes, includeReadings: readings)
    }

    static func language(_ value: Any?) throws -> String {
        guard let value = value as? String, value.utf8.count <= 64,
              value.range(of: #"^[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8})*$"#, options: .regularExpression) != nil else {
            throw MCPWorkError.invalid_arguments
        }
        return value.lowercased()
    }

    private static func base(_ language: String) -> String {
        String(language.prefix(while: { $0 != "-" }))
    }

    private static func lines(_ value: String) -> [String] {
        value.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
    }

    static func sungLines(_ value: String) -> [String] {
        lines(value).map(trim).filter { !$0.isEmpty }
    }

    private static func trim(_ value: String) -> String { value.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// IDs refer to the current draft. Existing lyrics, copies, and changes to other fields keep their original requirements.
    static func issues(_ task: Self?, delta: MCPWorkLibrary.Delta,
                       copies: [UUID: [UUID: String]]) -> [[String: Any]] {
        var issues: [[String: Any]] = []
        for song in delta.songs.values.sorted(by: { $0.id.uuidString < $1.id.uuidString }) {
            if delta.approvedTrash?.contains(song.id) == true { continue }
            let original = delta.beforeSongs[song.id]
            let baseline = original.map { Dictionary(uniqueKeysWithValues: $0.sections.map { ($0.id, $0.body) }) }
                ?? copies[song.id] ?? [:]
            if task != nil, original == nil, copies[song.id] == nil, song.sections.isEmpty {
                issues.append(["songID": song.id.uuidString, "missing": ["body"]])
                continue
            }
            for (index, section) in song.sections.enumerated() {
                if let body = baseline[section.id], body.utf16.elementsEqual(section.body.utf16) { continue }
                let lines = sungLines(section.body)
                let missing: [String]
                if lines.isEmpty {
                    missing = task != nil && !instrumental.contains(section.typeName) ? ["body"] : []
                } else if let task {
                    let codes = delta.lineLanguages?[section.id] ?? Array(repeating: task.lyricsLanguage, count: lines.count)
                    let currentTranslation = delta.currentTranslations?.contains(section.id) == true
                    missing = task.missing(in: section, codes: codes, sung: lines, currentTranslation: currentTranslation)
                } else {
                    missing = ["creation"]
                }
                if !missing.isEmpty {
                    issues.append(["songID": song.id.uuidString, "sectionID": section.id.uuidString,
                                   "sectionIndex": index + 1, "missing": missing])
                }
            }
        }
        return issues
    }

    private func missing(in section: SongContentSnapshot.Section, codes: [String], sung: [String],
                         currentTranslation: Bool) -> [String] {
        let target = Self.base(translationLanguage ?? instructionLanguage)
        let translated = Self.sungLines(section.translation)
        let requiresTranslation = includeTranslation && (translationLanguage != nil || codes.contains { Self.base($0) != target })
        var missing: [String] = []
        if requiresTranslation {
            let sourceLines = Self.lines(Self.trim(section.body))
            let targetLines = Self.lines(Self.trim(section.translation))
            let aligned = sourceLines.count == targetLines.count && zip(sourceLines, targetLines).allSatisfy {
                Self.trim($0).isEmpty == Self.trim($1).isEmpty
            }
            let repeatsSource = translated == sung && codes.contains { Self.base($0) != target }
            if !currentTranslation || !aligned || repeatsSource { missing.append("translation") }
        }
        if includeNotes {
            let existingLines = Set(sung + translated)
            if Self.sungLines(section.notes).allSatisfy(existingLines.contains) { missing.append("notes") }
        }
        if includeReadings, codes.contains(where: { Self.base($0) == "ja" }),
           !Self.hasJapaneseReadings(section, codes: codes) {
            missing.append("annotations")
        }
        return missing
    }

    private static func hasJapaneseReadings(_ section: SongContentSnapshot.Section, codes: [String]) -> Bool {
        let source = section.body as NSString
        var hasAll = true
        var index = 0
        section.body.enumerateSubstrings(in: section.body.startIndex..<section.body.endIndex, options: .byLines) { line, range, _, stop in
            guard let line, !trim(line).isEmpty, index < codes.count else { return }
            let japanese = base(codes[index]) == "ja"
            index += 1
            guard japanese else { return }
            let range = NSRange(range, in: section.body)
            let words = han.matches(in: section.body, range: range)
            hasAll = words.allSatisfy { word in
                section.annotations.contains { reading in
                    let start = reading.rangeStart
                    let length = reading.rangeLength
                    return start >= 0 && length > 0 && start <= source.length && length <= source.length - start
                        && start <= word.range.location && start + length >= NSMaxRange(word.range)
                        && base(reading.language) == "ja" && !trim(reading.phonetic).isEmpty
                        && MCPWorkLibrary.validRange(start, length, reading.original, section.body)
                }
            }
            if !hasAll { stop = true }
        }
        return hasAll
    }
}
