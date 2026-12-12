import XCTest

/// 同一份检查同时支持 Xcode Test 和轻量独立命令，不启动正式 App。
final class LegacySafetySuites: XCTestCase {
    @MainActor func testExistingRules() async { SectionDragMathTests.main() }
    @MainActor func testStoreRecovery() async throws { try StoreRecoveryTests.main() }
    @MainActor func testImagineSafety() async throws { try await ImagineWriteSafetyTests.main() }
    @MainActor func testBackupSafety() async throws { try await BackupSafetyTests.main() }
    @MainActor func testNativeEditorLayout() async throws { try await EditorLayoutTests.main() }
}
