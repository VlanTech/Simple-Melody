import CoreFoundation
import CryptoKit
import Foundation
import SwiftData

@MainActor
enum MCPReadLibrary {
    private enum QueryScope: String, Codable {
        case active, trash
    }

    private struct Page: Codable {
        let version: UUID
        let query: String
        let folderID: UUID?
        let limit: Int
        let offset: Int
        let orderDigest: Data?
        let scope: QueryScope?
    }

    private struct FolderPage: Codable {
        let version: UUID
        let limit: Int
        let offset: Int
        let orderDigest: Data
        let workID: UUID?
    }

    static func isInLibrary(_ folder: SongFolder?) -> Bool {
        ancestry(folder) != nil
    }

    static func scopeTitle(_ scope: MCPScope, folders: [SongFolder] = []) -> String {
        switch scope {
        case .library:
            return L("mcp.open.scope_library")
        case .songs(let ids):
            return ids.isEmpty ? L("mcp.open.scope_empty") : L("mcp.open.song_count").localized(with: ids.count)
        case .folders(let ids, let children):
            let valid = folders.filter { ids.contains($0.id) && isInLibrary($0) }
            guard let first = valid.first else { return L("mcp.open.scope_empty") }
            let title = valid.count == 1 ? first.name : L("mcp.open.folder_count").localized(with: valid.count)
            return children ? L("mcp.open.folder_children").localized(with: title) : title
        }
    }

    private static func ancestry(_ folder: SongFolder?) -> [UUID]? {
        var chain = [UUID]()
        var visited = Set<UUID>()
        var current = folder
        while let node = current {
            guard !node.isSystem, visited.insert(node.id).inserted else { return nil }
            chain.append(node.id)
            current = node.parent
        }
        return chain
    }

    private static func isInTrash(_ folder: SongFolder?, root: UUID) -> Bool {
        var current = folder
        var visited = Set<UUID>()
        while let node = current, visited.insert(node.id).inserted {
            if node.isSystem { return node.id == root }
            current = node.parent
        }
        return false
    }

    static func read(_ tool: MCPProtocol.Tool, _ args: [String: Any],
                     permit: MCPPermit, context: ModelContext) throws -> [String: Any] {
        switch tool {
        case .status:
            guard args.isEmpty else { return invalid }
            let scope: String
            switch permit.scope {
            case .library: scope = "library"
            case .folders: scope = "folder"
            case .songs: scope = "songs"
            }
            return ["result": "connected", "libraryScope": scope, "source": permit.source.id, "readOnly": permit.writes.isEmpty,
                    "canReadTrash": permit.canReadTrash,
                    "canRequestSettings": permit.canRequestSettings,
                    "writePermissions": permit.writes.map(\.rawValue).sorted(),
                    "automaticDeletionPermissions": permit.automatic.map(\.rawValue).sorted()]
        case .list, .song:
            let scope: QueryScope
            if let value = args["scope"] {
                guard let raw = value as? String, let requested = QueryScope(rawValue: raw) else { return invalid }
                scope = requested
            } else {
                scope = .active
            }
            guard scope != .trash || permit.canReadTrash else { return MCPProtocol.status("permission_denied") }
            var query = args
            query["scope"] = nil
            let trashRoot: UUID?
            if scope == .trash {
                guard let root = SongFolder.fetchTrashFolder(context: context) else {
                    return MCPProtocol.status("library_unavailable")
                }
                trashRoot = root.id
            } else {
                trashRoot = nil
            }
            if tool == .list { return try list(query, trashRoot: trashRoot, permit: permit, context: context) }
            let id = try MCPWorkLibrary.id(query["songID"])
            if let trashRoot {
                var request = FetchDescriptor<Song>(predicate: #Predicate { $0.id == id })
                request.fetchLimit = 1
                guard let item = try context.fetch(request).first,
                      isInTrash(item.folder, root: trashRoot) else { return missing }
                return try song(query, snapshot: SongContentSnapshot(item), folder: trashFolderLabel(item.folder),
                                permit: permit, includeRevision: false)
            }
            let library = MCPWorkLibrary(context: context, permit: permit)
            let snapshot = try library.song(id, delta: .init())
            return try song(query, snapshot: snapshot, folder: library.folderLabel(for: snapshot, delta: .init()), permit: permit)
        case .folders:
            return try folders(args, permit: permit, context: context, delta: .init(), workID: nil)
        default:
            return invalid
        }
    }

    private static var invalid: [String: Any] { MCPProtocol.status("invalid_arguments") }
    private static var missing: [String: Any] { MCPProtocol.status("unavailable_or_missing") }

    private static func allows(_ song: Song, scope: MCPScope) -> Bool {
        guard let folders = ancestry(song.folder) else { return false }
        return scope.containsSong(song.id, folderAncestry: folders)
    }

    private static func summary(_ song: Song) -> [String: Any] {
        var result: [String: Any] = [
            "id": song.id.uuidString,
            "title": String(song.title.prefix(512)),
            "artist": String(song.artist.prefix(512)),
            "album": String(song.album.prefix(512)),
            "languages": song.languages,
            "tags": song.tags.map { String($0.prefix(256)) }
        ]
        if let folder = song.folder {
            result["folder"] = ["id": folder.id.uuidString, "name": String(folder.name.prefix(512))]
        }
        if let bpm = song.bpm { result["bpm"] = bpm }
        if let key = song.musicalKey { result["musicalKey"] = String(key.prefix(256)) }
        return result
    }

    private static func trashFolderLabel(_ folder: SongFolder?) -> [String: String]? {
        guard let folder else { return nil }
        return ["id": folder.id.uuidString, "name": folder.isSystem ? L("回收站") : String(folder.name.prefix(512))]
    }

    private static func trashSummary(_ song: Song) -> [String: Any] {
        var result: [String: Any] = ["id": song.id.uuidString, "title": String(song.title.prefix(512))]
        result["folder"] = trashFolderLabel(song.folder)
        return result
    }

    private static func list(_ args: [String: Any], trashRoot: UUID?, permit: MCPPermit,
                             context: ModelContext) throws -> [String: Any] {
        guard Set(args.keys).isSubset(of: ["query", "folderID", "limit", "cursor"]),
              args["query"] == nil || (args["query"] as? String).map({ $0.utf8.count <= 256 }) == true,
              args["folderID"] == nil || uuid(args["folderID"]) != nil,
              let limit = number(args["limit"], default: 20, in: 1...25) else { return invalid }
        let query = (args["query"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let folderID = uuid(args["folderID"])
        let scope: QueryScope = trashRoot == nil ? .active : .trash
        var currentPage: Page?
        if let token = args["cursor"] {
            guard let token = token as? String, let page = parse(token, key: permit.key),
                  page.version == permit.generation, page.query == query,
                  (page.scope ?? .active) == scope,
                  page.folderID == folderID, page.limit == limit, page.offset >= 0 else {
                return MCPProtocol.status("invalid_cursor")
            }
            currentPage = page
        }
        let matches = try context.fetch(FetchDescriptor<Song>()).filter { song in
            if let folderID, song.folder?.id != folderID { return false }
            if let trashRoot {
                return isInTrash(song.folder, root: trashRoot) && (query.isEmpty || song.title.localizedStandardContains(query))
            }
            guard allows(song, scope: permit.scope) else { return false }
            return query.isEmpty || song.title.localizedStandardContains(query)
                || song.artist.localizedStandardContains(query) || song.album.localizedStandardContains(query)
                || song.tags.contains { $0.localizedStandardContains(query) }
        }
        let visible = Song.inManualOrder(matches)
        let offset = currentPage?.offset ?? 0
        var digest: Data?
        if currentPage != nil || limit < visible.count {
            var order = SHA256()
            for song in visible { withUnsafeBytes(of: song.id.uuid) { order.update(bufferPointer: $0) } }
            digest = Data(order.finalize())
        }
        if let currentPage, currentPage.orderDigest != digest { return MCPProtocol.status("cursor_changed") }
        let slice = visible.dropFirst(offset).prefix(limit)
        let rows = scope == .trash ? slice.map(trashSummary) : slice.map(summary)
        var result: [String: Any] = ["result": "ok", "total": visible.count, "songs": rows]
        if offset < visible.count, slice.count < visible.count - offset {
            let next = Page(version: permit.generation, query: query, folderID: folderID,
                            limit: limit, offset: offset + slice.count, orderDigest: digest, scope: scope == .trash ? scope : nil)
            let bytes = try JSONEncoder().encode(next)
            let mac = Data(HMAC<SHA256>.authenticationCode(for: bytes, using: permit.key))
            result["nextCursor"] = bytes.base64EncodedString() + "." + mac.base64EncodedString()
        }
        return result
    }

    static func folders(_ args: [String: Any], permit: MCPPermit, context: ModelContext,
                        delta: MCPWorkLibrary.Delta, workID: UUID?) throws -> [String: Any] {
        guard Set(args.keys).isSubset(of: ["offset", "limit", "cursor"]),
              !(args["offset"] != nil && args["cursor"] != nil),
              let limit = number(args["limit"], default: 20, in: 1...25) else { return invalid }
        let explicitOffset = try args["offset"].map { value -> Int in
            guard let parsed = number(value, default: 0, in: 0...Int.max) else { throw MCPWorkError.invalid_arguments }
            return parsed
        }
        var currentPage: FolderPage?
        if let token = args["cursor"] {
            guard let token = token as? String, let page = parseFolderPage(token, key: permit.key),
                  page.version == permit.generation, page.workID == workID,
                  page.limit == limit, page.offset >= 0 else {
                return MCPProtocol.status("invalid_cursor")
            }
            currentPage = page
        }
        let activeFolders = try MCPWorkLibrary.allActiveFolders(delta: delta, context: context)
        let byID = Dictionary(uniqueKeysWithValues: activeFolders.map { ($0.id, $0) })
        func folderAncestry(_ id: UUID) -> [UUID]? {
            var chain = [UUID]()
            var seen = Set<UUID>()
            var current: UUID? = id
            while let cid = current {
                guard seen.insert(cid).inserted, let node = byID[cid], !node.isSystem else { return nil }
                chain.append(cid)
                current = node.parentID
            }
            return chain
        }
        let visible = activeFolders.filter { folder in
            guard let chain = folderAncestry(folder.id) else { return false }
            return permit.scope.containsFolder(in: chain)
        }
        let ids = Set(visible.map(\.id))
        let isParentVisible: (MCPWorkLibrary.Folder) -> Bool = { item in
            item.parentID.map(ids.contains) ?? (permit.scope == .library)
        }
        // 仅依据授权可见结构排序：受限目录范围的根节点排在最前，其外部隐藏父级排序绝不影响对外列表顺序与续页。
        let orderedVisible = visible.sorted { lhs, rhs in
            let lVisible = isParentVisible(lhs)
            let rVisible = isParentVisible(rhs)
            if lVisible != rVisible { return !lVisible }
            let lOrder = lVisible ? lhs.sortOrder : 0
            let rOrder = rVisible ? rhs.sortOrder : 0
            return lOrder == rOrder ? lhs.id.uuidString < rhs.id.uuidString : lOrder < rOrder
        }
        var hasher = SHA256()
        for item in orderedVisible {
            withUnsafeBytes(of: item.id.uuid) { hasher.update(bufferPointer: $0) }
            let parentVisible = isParentVisible(item)
            if parentVisible, let parentID = item.parentID {
                hasher.update(data: Data([1]))
                withUnsafeBytes(of: parentID.uuid) { hasher.update(bufferPointer: $0) }
            } else {
                hasher.update(data: Data([0]))
            }
            hasher.update(data: Data(item.name.utf8))
            // 仅当父目录在授权范围内时才将同级 sortOrder 纳入分页游标，外部换序不破坏已有续页。
            if parentVisible {
                hasher.update(data: Data([1]))
                var order = item.sortOrder.littleEndian
                withUnsafeBytes(of: &order) { hasher.update(bufferPointer: $0) }
            } else {
                hasher.update(data: Data([0]))
            }
        }
        let digest = Data(hasher.finalize())
        if let currentPage, currentPage.orderDigest != digest {
            return MCPProtocol.status("cursor_changed")
        }
        let offset = currentPage?.offset ?? explicitOffset ?? 0
        let page = orderedVisible.dropFirst(offset).prefix(limit)
        // 仅按当前页目录所需的可见子树按需拉取活跃歌曲并缓存指纹，消除翻页时对无关目录的解包与重复编码。
        let visibleMap = Dictionary(uniqueKeysWithValues: orderedVisible.map { ($0.id, $0) })
        let visibleSongsByFolder: [UUID: [SongContentSnapshot]]
        let songFingerprints: [UUID: Data]
        if page.isEmpty {
            visibleSongsByFolder = [:]
            songFingerprints = [:]
        } else {
            var neededFolderIDs = Set<UUID>()
            for item in page {
                neededFolderIDs.formUnion(MCPWorkLibrary.subtreeFolderIDs(root: item.id, folders: visibleMap))
            }
            let activeSongs = try MCPWorkLibrary.allActiveSongs(delta: delta, context: context, inFolders: neededFolderIDs)
            var grouped: [UUID: [SongContentSnapshot]] = [:]
            var prints: [UUID: Data] = [:]
            for song in activeSongs {
                if let fid = song.folderID, neededFolderIDs.contains(fid) {
                    grouped[fid, default: []].append(song)
                    prints[song.id] = try MCPWorkLibrary.fingerprint(song)
                }
            }
            visibleSongsByFolder = grouped
            songFingerprints = prints
        }
        let rows: [[String: String]] = try page.map { item in
            var itemInfo = [
                "id": item.id.uuidString,
                "name": String(item.name.prefix(512)),
                "revision": try MCPWorkLibrary.visibleFolderRevision(
                    item.id, visibleMap: visibleMap, visibleIDs: ids,
                    songsByFolder: visibleSongsByFolder, permit: permit,
                    songFingerprints: songFingerprints
                )
            ]
            if let parent = item.parentID, ids.contains(parent) { itemInfo["parentID"] = parent.uuidString }
            return itemInfo
        }
        var result: [String: Any] = ["result": "ok", "total": orderedVisible.count, "rootAvailable": permit.scope == .library, "folders": rows]
        if offset < orderedVisible.count, page.count < orderedVisible.count - offset {
            let nextOffset = offset + page.count
            result["nextOffset"] = nextOffset
            let next = FolderPage(version: permit.generation, limit: limit, offset: nextOffset, orderDigest: digest, workID: workID)
            let bytes = try JSONEncoder().encode(next)
            let mac = Data(HMAC<SHA256>.authenticationCode(for: bytes, using: permit.key))
            result["nextCursor"] = bytes.base64EncodedString() + "." + mac.base64EncodedString()
        }
        return result
    }

    private static func parseFolderPage(_ token: String, key: SymmetricKey) -> FolderPage? {
        guard token.utf8.count <= 4096 else { return nil }
        let pair = token.split(separator: ".")
        guard pair.count == 2, let data = Data(base64Encoded: String(pair[0])),
              let tag = Data(base64Encoded: String(pair[1])),
              HMAC<SHA256>.isValidAuthenticationCode(tag, authenticating: data, using: key) else { return nil }
        return try? JSONDecoder().decode(FolderPage.self, from: data)
    }

    static func song(_ args: [String: Any], snapshot: SongContentSnapshot,
                     folder: [String: String]?, permit: MCPPermit, includeRevision: Bool = true) throws -> [String: Any] {
        guard Set(args.keys).isSubset(of: ["songID", "sectionID", "ideaID", "part", "offset", "limit"]),
              uuid(args["songID"]) == snapshot.id,
              args["sectionID"] == nil || uuid(args["sectionID"]) != nil,
              args["ideaID"] == nil || uuid(args["ideaID"]) != nil,
              !(args["sectionID"] != nil && args["ideaID"] != nil),
              let offset = number(args["offset"], default: 0, in: 0...Int.max),
              let limit = number(args["limit"], default: 8, in: 1...25) else { return invalid }
        let part = args["part"] as? String ?? "song"
        guard args["part"] == nil || args["part"] is String, ["song", "sections", "ideas"].contains(part),
              part != "song" || offset == 0,
              (args["sectionID"] == nil && args["ideaID"] == nil) ||
              (args["part"] == nil && args["offset"] == nil && args["limit"] == nil) else { return invalid }

        if let sectionID = uuid(args["sectionID"]) {
            guard let section = snapshot.sections.first(where: { $0.id == sectionID }) else { return missing }
            return ["result": "ok", "section": try object(section)]
        }
        if let ideaID = uuid(args["ideaID"]) {
            guard let idea = snapshot.ideas.first(where: { $0.id == ideaID }) else { return missing }
            return ["result": "ok", "idea": try object(idea)]
        }

        var result: [String: Any] = ["result": "ok"]
        if includeRevision { result["revision"] = try MCPWorkLibrary.revision(snapshot, permit: permit) }
        if part == "song" {
            let song = Song(title: snapshot.title, artist: snapshot.artist, album: snapshot.album,
                            bpm: snapshot.bpm, musicalKey: snapshot.musicalKey)
            song.id = snapshot.id
            song.languagesString = snapshot.languagesString
            song.tagsString = snapshot.tagsString
            var metadata = summary(song)
            metadata["beat"] = snapshot.beat
            metadata["folder"] = folder
            result["song"] = metadata
        }
        if part == "song" || part == "sections" {
            let sections = snapshot.sections
            let page = sections.dropFirst(offset).prefix(limit)
            result["sections"] = try page.map { try object($0) }
            result["sectionCount"] = sections.count
            if offset < sections.count, page.count < sections.count - offset {
                result["nextSectionOffset"] = offset + page.count
            }
        }
        if part == "song" || part == "ideas" {
            let ideas = snapshot.ideas
            let page = ideas.dropFirst(offset).prefix(limit)
            result["ideas"] = try page.map { try object($0) }
            result["ideaCount"] = ideas.count
            if offset < ideas.count, page.count < ideas.count - offset {
                result["nextIdeaOffset"] = offset + page.count
            }
        }
        return result
    }

    private static func uuid(_ value: Any?) -> UUID? {
        (value as? String).flatMap(UUID.init(uuidString:))
    }

    private static func number(_ value: Any?, default fallback: Int, in range: ClosedRange<Int>) -> Int? {
        guard let value else { return fallback }
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              let integer = value as? Int, range.contains(integer) else { return nil }
        return integer
    }

    private static func parse(_ token: String, key: SymmetricKey) -> Page? {
        guard token.utf8.count <= 4096 else { return nil }
        let pair = token.split(separator: ".")
        guard pair.count == 2, let data = Data(base64Encoded: String(pair[0])),
              let tag = Data(base64Encoded: String(pair[1])),
              HMAC<SHA256>.isValidAuthenticationCode(tag, authenticating: data, using: key) else { return nil }
        return try? JSONDecoder().decode(Page.self, from: data)
    }

    private static func object(_ value: some Encodable) throws -> Any {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try JSONSerialization.jsonObject(with: encoder.encode(value))
    }
}
