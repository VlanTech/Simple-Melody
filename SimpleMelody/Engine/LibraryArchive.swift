import Foundation
import SwiftData

/// 完整恢复协议与面向作者/模型的歌词文本分开；包含回收站，不包含偏好或凭据。
struct LibraryArchive: Codable, Equatable, Sendable {
    var format = "SimpleMelodyLibrary"
    var version = 1
    var createdAt = Date()
    var folders: [Folder]
    var songs: [SongContentSnapshot]

    struct Folder: Codable, Equatable, Sendable {
        var id: UUID
        var name: String
        var isSystem: Bool
        var createdAt: Date
        var sortOrder: Int
        var colorHex: String
        var parentID: UUID?
        init(_ model: SongFolder) {
            id = model.id; name = model.name; isSystem = model.isSystem
            createdAt = model.createdAt; sortOrder = model.sortOrder
            colorHex = model.colorHex; parentID = model.parent?.id
        }
    }

    enum ArchiveError: LocalizedError {
        case unsupported
        case invalid
        var errorDescription: String? {
            switch self {
            case .unsupported: return L("不支持的曲库备份版本")
            case .invalid: return L("曲库备份内容无效")
            }
        }
    }

    func encoded() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    static func decode(_ data: Data) throws -> Self {
        let archive: Self
        do { archive = try JSONDecoder().decode(Self.self, from: data) }
        catch { throw ArchiveError.invalid }
        try archive.validate()
        return archive
    }

    @MainActor
    static func capture(songs: [Song], folders: [SongFolder]) throws -> Self {
        let snapshot = Self(folders: folders.sorted { $0.id.uuidString < $1.id.uuidString }.map(Folder.init),
                            songs: songs.sorted { $0.id.uuidString < $1.id.uuidString }.map(SongContentSnapshot.init))
        try snapshot.validate()
        return snapshot
    }

    @MainActor
    static func capture(_ context: ModelContext) throws -> Self {
        try capture(songs: context.fetch(FetchDescriptor<Song>()), folders: context.fetch(FetchDescriptor<SongFolder>()))
    }

    func validate() throws {
        guard format == "SimpleMelodyLibrary", version == 1 else { throw ArchiveError.unsupported }
        func unique(_ ids: [UUID]) throws {
            guard Set(ids).count == ids.count else { throw ArchiveError.invalid }
        }
        try unique(folders.map(\.id)); try unique(songs.map(\.id))
        let sections = songs.flatMap(\.sections)
        try unique(sections.map(\.id)); try unique(songs.flatMap(\.ideas).map(\.id))
        try unique(sections.flatMap(\.annotations).map(\.id))
        let folderMap = Dictionary(uniqueKeysWithValues: folders.map { ($0.id, $0) })
        guard folders.filter(\.isSystem).count <= 1 else { throw ArchiveError.invalid }
        for folder in folders {
            var visited: Set<UUID> = [folder.id]
            var parent = folder.parentID
            while let id = parent {
                guard visited.insert(id).inserted, let value = folderMap[id] else { throw ArchiveError.invalid }
                parent = value.parentID
            }
        }
        for song in songs {
            if let folderID = song.folderID, folderMap[folderID] == nil { throw ArchiveError.invalid }
            for section in song.sections {
                let text = section.body as NSString
                for annotation in section.annotations {
                    guard annotation.rangeStart >= 0, annotation.rangeLength > 0, annotation.rangeStart <= text.length,
                          annotation.rangeLength <= text.length - annotation.rangeStart,
                          text.substring(with: NSRange(location: annotation.rangeStart, length: annotation.rangeLength)) == annotation.original else {
                        throw ArchiveError.invalid
                    }
                }
            }
        }
    }

    /// 同目录临时文件 + 不覆盖重命名；恢复前安全副本写入失败时不开始替换。
    func writeSafetyCopy(to directory: URL) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let final = directory.appendingPathComponent("SimpleMelody_PreRestore_\(UUID().uuidString).smelody-backup.json")
        let temporary = directory.appendingPathComponent(".archive-\(UUID().uuidString).tmp")
        defer { try? FileManager.default.removeItem(at: temporary) }
        try encoded().write(to: temporary, options: .withoutOverwriting)
        try FileManager.default.moveItem(at: temporary, to: final)
        return final
    }

    struct RestoreResult {
        var songs: Int
        var safetyURL: URL
    }

    /// 使用独立上下文替换整库。保存前不改变磁盘，失败上下文直接丢弃，不污染界面对象缓存。
    @MainActor
    func restore(in currentContext: ModelContext, safetyDirectory: URL,
                 beforeReplacing: () -> Void = {},
                 save: (ModelContext) throws -> Void = { try $0.save() }) throws -> RestoreResult {
        try validate()
        try currentContext.save()
        let original = try Self.capture(currentContext)
        let safetyURL = try original.writeSafetyCopy(to: safetyDirectory)
        beforeReplacing()
        let wasAutosaving = currentContext.autosaveEnabled
        currentContext.autosaveEnabled = false
        let writer = ModelContext(currentContext.container)
        writer.autosaveEnabled = false
        do {
            try apply(to: writer)
            try save(writer)
        } catch {
            writer.rollback()
            currentContext.autosaveEnabled = wasAutosaving
            throw error
        }
        return RestoreResult(songs: songs.count, safetyURL: safetyURL)
    }

    @MainActor
    private func apply(to context: ModelContext) throws {
        let oldFolders = try context.fetch(FetchDescriptor<SongFolder>())
        let oldSongs = try context.fetch(FetchDescriptor<Song>())
        let oldSections = try context.fetch(FetchDescriptor<SongSection>())
        let oldIdeas = try context.fetch(FetchDescriptor<SongIdea>())
        let oldAnnotations = try context.fetch(FetchDescriptor<PronunciationAnnotation>())
        var foldersByID = Dictionary(uniqueKeysWithValues: oldFolders.map { ($0.id, $0) })
        var songsByID = Dictionary(uniqueKeysWithValues: oldSongs.map { ($0.id, $0) })
        var sectionsByID = Dictionary(uniqueKeysWithValues: oldSections.map { ($0.id, $0) })
        var ideasByID = Dictionary(uniqueKeysWithValues: oldIdeas.map { ($0.id, $0) })
        var annotationsByID = Dictionary(uniqueKeysWithValues: oldAnnotations.map { ($0.id, $0) })
        // 先解除关系。移到其他父项但仍被保留的实体不能被旧父项的 cascade 删除。
        for value in oldSongs { value.sections = []; value.ideas = []; value.folder = nil }
        for value in oldSections { value.annotations = []; value.song = nil }
        for value in oldIdeas { value.song = nil }
        for value in oldAnnotations { value.section = nil }
        for value in oldFolders { value.songs = []; value.parent = nil }
        for folder in folders {
            let value = foldersByID[folder.id] ?? SongFolder(name: folder.name)
            value.id = folder.id; value.name = folder.name; value.isSystem = folder.isSystem
            value.createdAt = folder.createdAt; value.sortOrder = folder.sortOrder; value.colorHex = folder.colorHex
            context.insert(value); foldersByID[folder.id] = value
        }
        for folder in folders { foldersByID[folder.id]!.parent = folder.parentID.flatMap { foldersByID[$0] } }
        for song in songs {
            let value = songsByID[song.id] ?? Song(title: song.title)
            value.id = song.id; value.title = song.title; value.artist = song.artist; value.album = song.album
            value.languagesString = song.languagesString; value.bpm = song.bpm; value.musicalKey = song.musicalKey
            value.beat = song.beat; value.tagsString = song.tagsString
            value.createdAt = song.createdAt; value.updatedAt = song.updatedAt; value.sortOrder = song.sortOrder
            value.folder = song.folderID.flatMap { foldersByID[$0] }
            context.insert(value); songsByID[song.id] = value
            for section in song.sections {
                let item = sectionsByID[section.id] ?? SongSection(order: section.order)
                item.id = section.id; item.order = section.order; item.typeName = section.typeName
                item.customName = section.customName; item.customTag = section.customTag; item.marker = section.marker
                item.body = section.body; item.notes = section.notes; item.translation = section.translation
                item.colorHex = section.colorHex; item.isCollapsed = section.isCollapsed; item.beatCount = section.beatCount
                item.song = value; value.sections.append(item)
                context.insert(item); sectionsByID[section.id] = item
                for annotation in section.annotations {
                    let ruby = annotationsByID[annotation.id] ?? PronunciationAnnotation(rangeStart: annotation.rangeStart, rangeLength: annotation.rangeLength, original: annotation.original, phonetic: annotation.phonetic)
                    ruby.id = annotation.id; ruby.rangeStart = annotation.rangeStart; ruby.rangeLength = annotation.rangeLength
                    ruby.original = annotation.original; ruby.phonetic = annotation.phonetic; ruby.language = annotation.language
                    ruby.isAutoGenerated = annotation.isAutoGenerated; ruby.createdAt = annotation.createdAt
                    ruby.section = item; item.annotations.append(ruby)
                    context.insert(ruby); annotationsByID[annotation.id] = ruby
                }
            }
            for idea in song.ideas {
                let item = ideasByID[idea.id] ?? SongIdea(order: idea.order)
                item.id = idea.id; item.order = idea.order; item.content = idea.content
                item.ideaType = idea.ideaType; item.createdAt = idea.createdAt
                item.song = value; value.ideas.append(item)
                context.insert(item); ideasByID[idea.id] = item
            }
        }
        let folderIDs = Set(folders.map(\.id)), songIDs = Set(songs.map(\.id))
        let sectionIDs = Set(songs.flatMap(\.sections).map(\.id))
        let ideaIDs = Set(songs.flatMap(\.ideas).map(\.id))
        let annotationIDs = Set(songs.flatMap(\.sections).flatMap(\.annotations).map(\.id))
        for value in oldAnnotations where !annotationIDs.contains(value.id) { context.delete(value) }
        for value in oldIdeas where !ideaIDs.contains(value.id) { context.delete(value) }
        for value in oldSections where !sectionIDs.contains(value.id) { context.delete(value) }
        for value in oldSongs where !songIDs.contains(value.id) { context.delete(value) }
        for value in oldFolders where !folderIDs.contains(value.id) { context.delete(value) }
    }
}

extension Notification.Name {
    static let libraryRestored = Notification.Name("SimpleMelody.libraryRestored")
    static let libraryWillRestore = Notification.Name("SimpleMelody.libraryWillRestore")
}
