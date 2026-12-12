import Foundation
import SwiftData

@Model
final class StoreRecoveryFixture {
    var title: String
    var beatCount: Int = 0

    init(title: String) {
        self.title = title
    }
}

/// 从仓库根目录独立编译，实际依赖只有下面两个源码文件：
/// xcrun swiftc -parse-as-library SimpleMelody/Engine/StoreRecovery.swift \
///   SimpleMelodyTests/StoreRecoveryTests.swift -o /private/tmp/sm-store-recovery-tests
/// 所有持久库都创建在唯一的临时目录，不使用应用的默认配置或正式曲库。
#if SMELODY_XCTEST
import XCTest
#endif
@MainActor
enum StoreRecoveryTests {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("sm-store-recovery-tests-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        var passed = 0
        func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
            precondition(condition(), message)
            passed += 1
            print("PASS  \(message)")
        }

        let schema = Schema([StoreRecoveryFixture.self])
        let injectedDirectory = root.appendingPathComponent("injected-failure")
        try fm.createDirectory(at: injectedDirectory, withIntermediateDirectories: true)
        let injectedURL = injectedDirectory.appendingPathComponent("default.store")
        let originalFiles = [
            injectedURL: Data("original store bytes".utf8),
            URL(fileURLWithPath: injectedURL.path + "-wal"): Data("original wal bytes".utf8),
            URL(fileURLWithPath: injectedURL.path + "-shm"): Data("original shm bytes".utf8),
        ]
        for (url, data) in originalFiles { try data.write(to: url) }
        let injectedConfig = ModelConfiguration(schema: schema, url: injectedURL)
        var failedAttempts = 0
        let failed = StoreRecoveryController(schema: schema, configuration: injectedConfig, openStore: { _, config in
            failedAttempts += 1
            expect(!config.isStoredInMemoryOnly, "the failing attempt keeps the persistent configuration")
            throw NSError(domain: "StoreRecoveryFixture", code: 17)
        })
        if case .failed(let failure) = failed.state {
            expect(failure.description.contains("StoreRecoveryFixture (17)"), "failure retains a diagnostic reason")
        } else {
            preconditionFailure("failed opening must not yield an editable container")
        }
        expect(failedAttempts == 1, "failure does not automatically rebuild or retry")
        expect(failed.storeURL == injectedURL, "the recovery folder comes from the actual configuration")
        for (url, data) in originalFiles {
            let after = try Data(contentsOf: url)
            expect(after == data, "opening failure preserves \(url.lastPathComponent)")
        }
        failed.retry()
        expect(failedAttempts == 2, "explicit retry performs one more opening attempt")
        for (url, data) in originalFiles {
            let after = try Data(contentsOf: url)
            expect(after == data, "failed retry preserves \(url.lastPathComponent)")
        }

        let persistentDirectory = root.appendingPathComponent("compatible-library")
        try fm.createDirectory(at: persistentDirectory, withIntermediateDirectories: true)
        let persistentURL = persistentDirectory.appendingPathComponent("default.store")
        let persistentConfig = ModelConfiguration(schema: schema, url: persistentURL)
        try autoreleasepool {
            let container = try ModelContainer(for: schema, configurations: [persistentConfig])
            let context = ModelContext(container)
            context.insert(StoreRecoveryFixture(title: "keep this lyric"))
            try context.save()
        }
        var attempts = 0
        var prepared = 0
        let recovery = StoreRecoveryController(
            schema: schema,
            configuration: persistentConfig,
            openStore: { schema, config in
                attempts += 1
                expect(config.url == persistentURL, "retry opens the original persistent URL")
                expect(!config.isStoredInMemoryOnly, "retry never substitutes an in-memory configuration")
                if attempts == 1 { throw NSError(domain: "TemporaryOpenFailure", code: 1) }
                return try ModelContainer(for: schema, configurations: [config])
            },
            onOpen: { _ in prepared += 1 }
        )
        if case .failed = recovery.state {} else { preconditionFailure("the injected first attempt should fail") }
        expect(prepared == 0, "normal library setup is not run on failure")
        recovery.retry()
        if case .ready(let container) = recovery.state {
            let rows = try ModelContext(container).fetch(FetchDescriptor<StoreRecoveryFixture>())
            expect(rows.count == 1, "a compatible persistent library keeps its record")
            expect(rows.first?.title == "keep this lyric", "a successful retry keeps the lyric")
        } else {
            preconditionFailure("retry must enter the ready state when opening succeeds")
        }
        expect(prepared == 1, "normal library setup runs once after success")
        recovery.retry()
        expect(attempts == 2 && prepared == 1, "a ready library is not reopened or replaced")

        let corruptDirectory = root.appendingPathComponent("unreadable-library")
        try fm.createDirectory(at: corruptDirectory, withIntermediateDirectories: true)
        let corruptURL = corruptDirectory.appendingPathComponent("default.store")
        let corruptBytes = Data("this is a damaged fixture, not a SQLite store".utf8)
        try corruptBytes.write(to: corruptURL)
        let corrupt = StoreRecoveryController(
            schema: schema,
            configuration: ModelConfiguration(schema: schema, url: corruptURL)
        )
        if case .failed = corrupt.state {} else { preconditionFailure("a damaged library must not open as an empty editor") }
        let afterCorruptOpen = try Data(contentsOf: corruptURL)
        expect(afterCorruptOpen == corruptBytes, "real SwiftData opening failure preserves the original main file")

        print("passed=\(passed) failed=0")
    }
}

#if !SMELODY_XCTEST
@main
enum StoreRecoveryTestsCommand {
    @MainActor static func main() throws { try StoreRecoveryTests.main() }
}
#endif
