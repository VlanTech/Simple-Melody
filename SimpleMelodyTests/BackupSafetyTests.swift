// 独立集成检查：真实 SwiftData 模型只使用临时库，后台备份只接收 Sendable 值。
import Foundation
import SwiftData

#if SMELODY_XCTEST
import XCTest
#endif
enum BackupSafetyTests {
    @MainActor
    static func main() async throws {
        let fileManager = FileManager.default
        let scratch = fileManager.temporaryDirectory.appendingPathComponent("SimpleMelody-BackupSafety-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: scratch) }
        let destination = scratch.appendingPathComponent("backups", isDirectory: true)
        try fileManager.createDirectory(at: destination, withIntermediateDirectories: false)
        let schema = Schema([Song.self, SongSection.self, PronunciationAnnotation.self, SongIdea.self, SongFolder.self])
        let config = ModelConfiguration(schema: schema, url: scratch.appendingPathComponent("test.store"))
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = ModelContext(container)
        var passed = 0
        var failed = 0
        func expect(_ value: @autoclosure () -> Bool, _ message: String) {
            if value() { passed += 1; print("PASS \(message)") }
            else { failed += 1; print("FAIL \(message)") }
        }
        func contents(_ root: URL) -> [URL] {
            (fileManager.enumerator(at: root, includingPropertiesForKeys: nil)?.allObjects as? [URL]) ?? []
        }
        func songFiles(_ root: URL) -> [URL] {
            contents(root).filter { $0.lastPathComponent.hasSuffix(".smelody.txt") }
        }
        func requireSendable<T: Sendable>(_ value: T) { _ = value }
        func folder(_ name: String, parent: SongFolder? = nil) -> SongFolder {
            let value = SongFolder(name: name, parent: parent)
            context.insert(value)
            return value
        }
        func song(_ name: String, folder: SongFolder? = nil, text: String) -> Song {
            let value = Song(title: name, sortOrder: 3, folder: folder)
            context.insert(value)
            let section = SongSection(order: 0, body: text, notes: "notes", translation: "translation")
            section.song = value
            value.sections.append(section)
            return value
        }
        let a = folder("A/B")
        let b = folder("A:B")
        let sameA = folder("Same")
        let sameB = folder("Same")
        let child = folder("Child", parent: a)
        let grandchild = folder("Grandchild", parent: child)
        let empty = folder(String(repeating: "空", count: 300))
        let trash = SongFolder(name: "Trash", isSystem: true)
        context.insert(trash)
        let first = song("同名", text: "same-one")
        let second = song("同名", text: "same-two")
        let cleanedA = song("X/Y", text: "clean-one")
        let cleanedB = song("X:Y", text: "clean-two")
        let long = song(String(repeating: "歌", count: 500), text: "long-title")
        let inA = song("Nested", folder: a, text: "folder-a")
        let inB = song("Nested", folder: b, text: "folder-b")
        let inChild = song("Nested", folder: child, text: "child-body")
        let inGrandchild = song("Nested", folder: grandchild, text: "grandchild-body")
        let deleted = song("Deleted", folder: trash, text: "trash-body")
        _ = [second, cleanedA, cleanedB, long, inB, deleted, sameA, sameB]
        try context.save()
        let allSongs = try context.fetch(FetchDescriptor<Song>())
        let allFolders = try context.fetch(FetchDescriptor<SongFolder>())
        let originalFolders = Dictionary(uniqueKeysWithValues: allSongs.map { ($0.id, $0.folder?.id) })
        let snapshot = try SongExporter.captureLibrarySnapshot(songs: allSongs, folders: allFolders)
        requireSendable(snapshot)
        expect(snapshot.songCount == 9, "capture includes each regular song once and preserves the existing trash exclusion")
        expect(snapshot.rootFolders.count == 5, "only folders without parents become roots")
        expect(snapshot.rootFolders.first(where: { $0.id == a.id })?.children.first?.children.first?.id == grandchild.id, "nested folders keep their hierarchy")
        first.sections[0].body = "edited-after-capture"
        let fixedDate = Date(timeIntervalSince1970: 1_800_000_000)
        let firstResult = await Task.detached {
            SongExporter.backupLibrary(snapshot, to: destination, date: fixedDate)
        }.value
        requireSendable(firstResult)
        expect(firstResult.isComplete && firstResult.success == 9 && firstResult.failures.isEmpty, "background value-only backup writes all expected songs")
        let firstURL = firstResult.directoryURL!
        let files = songFiles(firstURL)
        expect(files.count == 9, "same titles and sanitized collisions produce nine separate files")
        let written = try files.map { try String(contentsOf: $0, encoding: .utf8) }
        expect(written.contains(where: { $0.contains("same-one") }) && written.contains(where: { $0.contains("same-two") }), "both same-name songs retain their content")
        expect(written.contains(where: { $0.contains("clean-one") }) && written.contains(where: { $0.contains("clean-two") }), "sanitized-name collisions retain both contents")
        expect(!written.contains(where: { $0.contains("edited-after-capture") }), "captured text does not follow later model edits")
        expect(written.filter { $0.contains("grandchild-body") }.count == 1, "a nested song is not exported twice as a root")
        expect(files.first(where: { $0.lastPathComponent.contains(inGrandchild.id.uuidString) })?.path.contains(child.id.uuidString) == true, "deep song stays inside its parent path")
        expect(contents(firstURL).allSatisfy { $0.lastPathComponent.utf8.count <= 255 }, "long Unicode titles and folder names fit the filesystem byte limit")
        expect(contents(firstURL).filter { $0.lastPathComponent.hasPrefix("Same--") }.count == 2, "same-name empty folders remain separate")
        expect(contents(firstURL).contains(where: { $0.lastPathComponent.contains(empty.id.uuidString) }), "empty folders are retained")
        expect(!written.contains(where: { $0.contains("trash-body") }), "trash content is not accidentally added to the regular library backup")
        expect(allSongs.allSatisfy { originalFolders[$0.id] == .some($0.folder?.id) }, "backup leaves live song folder relationships untouched")
        let secondResult = SongExporter.backupLibrary(snapshot, to: destination, date: fixedDate)
        expect(secondResult.isComplete && secondResult.directoryURL != firstURL, "two backups with the same timestamp get distinct directories")
        expect(songFiles(firstURL).count == 9 && songFiles(secondResult.directoryURL!).count == 9, "a repeated backup preserves both complete sets")

        let blockedDestination = scratch.appendingPathComponent("not-a-directory")
        try Data("existing file".utf8).write(to: blockedDestination)
        let blocked = SongExporter.backupLibrary(snapshot, to: blockedDestination)
        expect(!blocked.isComplete && blocked.success == 0 && blocked.failedSongCount == 9, "root creation failure reports every affected song")
        expect(blocked.failures.contains(where: { $0.item == .directory }), "root creation failure includes the directory itself")
        expect(blocked.totalProcessed == blocked.expectedSongs, "root failure accounting covers all expected songs")

        let blockedFolderID = a.id.uuidString
        let failure = NSError(domain: "BackupSafetyTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Injected write failure"])
        let directoryOperations = SongExporter.BackupFileOperations(
            createDirectory: { url in
                if url.lastPathComponent.contains(blockedFolderID) { throw failure }
                try SongExporter.BackupFileOperations.live.createDirectory(url)
            },
            writeText: SongExporter.BackupFileOperations.live.writeText
        )
        let partialDirectory = SongExporter.backupLibrary(snapshot, to: destination, operations: directoryOperations)
        expect(!partialDirectory.isComplete && partialDirectory.failedSongCount == 3 && partialDirectory.success == 6, "a failed parent directory accounts for every descendant song")
        expect(partialDirectory.failures.filter { $0.item == .directory }.count == 3, "failed and skipped descendant directories are reported")
        expect([inA, inChild, inGrandchild].allSatisfy { song in partialDirectory.failures.contains { $0.relativePath.contains(song.id.uuidString) } }, "each skipped song has its own path in the failure report")
        expect(partialDirectory.totalProcessed == partialDirectory.expectedSongs, "partial directory failure counts remain complete")

        let blockedSongID = cleanedA.id.uuidString
        let fileOperations = SongExporter.BackupFileOperations(
            createDirectory: SongExporter.BackupFileOperations.live.createDirectory,
            writeText: { text, url in
                if url.lastPathComponent.contains(blockedSongID) { throw failure }
                try SongExporter.BackupFileOperations.live.writeText(text, url)
            }
        )
        let partialFile = SongExporter.backupLibrary(snapshot, to: destination, operations: fileOperations)
        expect(!partialFile.isComplete && partialFile.failedSongCount == 1 && partialFile.success == 8, "one file failure does not hide or block other songs")
        expect(partialFile.failures.first?.relativePath.contains(blockedSongID) == true, "file failure identifies the affected song")

        let emptyFolder = SongExporter.BackupFolder(id: UUID(), name: "Empty", songs: [], children: [])
        let emptySnapshot = SongExporter.LibrarySnapshot(rootFolders: [emptyFolder], rootSongs: [])
        let emptyOperations = SongExporter.BackupFileOperations(
            createDirectory: { url in
                if url.lastPathComponent.contains(emptyFolder.id.uuidString) { throw failure }
                try SongExporter.BackupFileOperations.live.createDirectory(url)
            },
            writeText: SongExporter.BackupFileOperations.live.writeText
        )
        let emptyFailure = SongExporter.backupLibrary(emptySnapshot, to: destination, operations: emptyOperations)
        expect(!emptyFailure.isComplete && emptyFailure.failedSongCount == 0 && emptyFailure.failures.count == 1, "failure of an empty directory is not reported as success")

        let reusedID = UUID()
        let collision = SongExporter.LibrarySnapshot(rootFolders: [], rootSongs: [
            SongExporter.BackupSong(id: reusedID, title: "same", text: "first"),
            SongExporter.BackupSong(id: reusedID, title: "same", text: "second"),
        ])
        let collisionResult = SongExporter.backupLibrary(collision, to: destination)
        expect(collisionResult.success == 1 && collisionResult.failedSongCount == 1 && !collisionResult.isComplete, "an existing target file is rejected instead of overwritten")
        let collisionText = try String(contentsOf: songFiles(collisionResult.directoryURL!).first!, encoding: .utf8)
        expect(collisionText == "first", "the first file survives a destination collision")
        expect(!contents(collisionResult.directoryURL!).contains(where: { $0.pathExtension == "tmp" }), "failed writes clean their temporary files")

        a.parent = grandchild
        do {
            _ = try SongExporter.captureLibrarySnapshot(songs: allSongs, folders: allFolders)
            expect(false, "a rootless cycle must prevent a false successful snapshot")
        } catch { expect(true, "a rootless cycle is surfaced as a capture error") }
        a.parent = nil
        do {
            _ = try SongExporter.captureLibrarySnapshot(songs: [inA], folders: [])
            expect(false, "a song whose folder was not fetched must not disappear silently")
        } catch { expect(true, "an incomplete folder fetch is surfaced as a capture error") }
        let noContent = SongExporter.backupLibrary(.init(rootFolders: [], rootSongs: []), to: destination)
        expect(noContent.isComplete && noContent.success == 0, "a truly empty library can complete an empty backup")
        print("passed=\(passed) failed=\(failed)")
        if failed > 0 {
#if SMELODY_XCTEST
            XCTFail("Legacy assertion failures: \(failed)")
#else
            exit(1)
#endif
        }
    }
}

#if !SMELODY_XCTEST
@main
enum BackupSafetyTestsCommand {
    @MainActor static func main() async throws { try await BackupSafetyTests.main() }
}
#endif
