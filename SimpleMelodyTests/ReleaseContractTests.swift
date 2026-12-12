import XCTest
import Observation
import SwiftUI
import SwiftData
import AppKit

final class ReleaseContractTests: XCTestCase {
    func testVersionRemainsAuthorizedAndBundleDeclaresAllSixLanguages() throws {
        XCTAssertEqual(AppReleaseMath.marketingVersion, "1.8.6")
        XCTAssertEqual(AppReleaseMath.displayVersion, "v1.8.6")
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("SimpleMelody/Info.plist"))
        let info = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        XCTAssertEqual(info["CFBundleShortVersionString"] as? String, "1.8.6")
        XCTAssertEqual(info["CFBundleVersion"] as? String, "2")
        XCTAssertEqual(Set(info["CFBundleLocalizations"] as? [String] ?? []), Set(["zh-Hans", "zh-Hant", "en", "ja", "ko", "es"]))
    }

    func testEveryLanguageCoversTheSameUIKeys() {
        let reference = Set(LocalizationManager.translationTable[.simplifiedChinese]!.keys)
        // Equal dictionaries alone can hide a UI key omitted from every language.
        let requiredP1Keys: Set<String> = [
            "完整备份作品、文件夹和回收站", "恢复", "恢复备份", "恢复曲目库",
            "选择完整备份中的 library.smelody-backup.json",
            "将恢复 %d 首歌曲并替换当前曲库。替换前会自动保存当前曲库的完整副本。",
            "已恢复 %d 首歌曲。恢复前的曲库副本：\n%@", "恢复完成", "恢复失败",
            "不支持的歌词文件版本", "歌词文件内容无效",
            "不支持的曲库备份版本", "曲库备份内容无效",
            "无法访问系统钥匙串，请重试", "钥匙串操作失败，请重试",
            "已保存到系统钥匙串", "重试", "读取已保存的 Key",
            "留空保留已保存的 Key；点击清除才会删除"
        ]
        for language in AppLanguage.allCases {
            let table = LocalizationManager.translationTable[language]!
            XCTAssertEqual(Set(table.keys), reference, language.rawValue)
            XCTAssertTrue(requiredP1Keys.isSubset(of: Set(table.keys)), language.rawValue)
            XCTAssertTrue(table.values.allSatisfy { !$0.isEmpty }, language.rawValue)
        }
    }

    func testGuidesAndChangelogExplainNewCapabilitiesInAllLanguages() throws {
        let latest = try XCTUnwrap(ChangelogContent.displayedEntries.first(where: \.isLatest))
        XCTAssertEqual(latest.version, "v1.8.6")
        let mcpNotes = [
            AppLanguage.simplifiedChinese: "• 开通MCP服务，支持IDE控制",
            .traditionalChinese: "• 開通 MCP 服務，支援 IDE 控制",
            .english: "• Added MCP service with IDE control support",
            .japanese: "• MCP サービスを開放し、IDE からの操作に対応しました",
            .korean: "• MCP 서비스를 개방하여 IDE 제어를 지원합니다",
            .spanish: "• Se habilitó el servicio MCP con compatibilidad para control desde IDE"
        ]
        for language in AppLanguage.allCases {
            let sections = UsageGuideContent.sections(for: language)
            XCTAssertTrue(sections.contains(where: { $0.bodyMarkdown.contains("library.smelody-backup.json") }))
            XCTAssertTrue(sections.contains(where: {
                $0.bodyMarkdown.contains("MCP_CONNECT.md") && $0.bodyMarkdown.contains("workflow_get")
            }))
            let notes = latest.markdown(for: language)
            XCTAssertTrue(sections.contains { section in
                ["Command (⌘)", "−", "+", "4/4", "7", "8", "BPM"].allSatisfy(section.bodyMarkdown.contains)
            }, language.rawValue)
            XCTAssertTrue(["BPM", "⌘", "−", "+"].allSatisfy(notes.contains), language.rawValue)
            XCTAssertTrue(notes.contains("API"))
            XCTAssertTrue(notes.contains(try XCTUnwrap(mcpNotes[language])))
        }
    }
}

private final class ObservationSignal: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func fire() { lock.lock(); count += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return count }
}

private final class SwitchFixture: ObservableObject {
    @Published var value = true
}

private struct SwitchFixtureView: View {
    @ObservedObject var fixture: SwitchFixture
    var body: some View {
        SystemSwitchToggle(isOn: $fixture.value).frame(width: 38, height: 22)
            .frame(width: 200, height: 100)
    }
}

final class SettingsInteractionTests: XCTestCase {
    func testUnavailableSongPanelsDoNotChangeCurrentSettingsOrReserveWidth() {
        for mode in [RightPanelMode.idea, .preview, .off] {
            XCTAssertEqual(RightColumnMetrics.layout(for: mode.visibleMode(hasSong: false)).idealWidth, 0)
        }
        for panel in [RightPanelMode.idea, .preview] {
            XCTAssertEqual(RightPanelMode.off.toggling(panel, on: true, hasSong: false), .off)
            XCTAssertEqual(RightPanelMode.settings.toggling(panel, on: true, hasSong: false), .settings)
            XCTAssertEqual(RightPanelMode.settings.toggling(panel, on: false, hasSong: false), .settings)
            XCTAssertEqual(RightPanelMode.settings.toggling(panel, on: true, hasSong: true), panel)
            XCTAssertEqual(panel.toggling(panel, on: false, hasSong: true), .off)
        }
        XCTAssertEqual(RightPanelMode.off.toggling(.settings, on: true, hasSong: false), .settings)
    }

    func testSectionCreationReceivesATargetedSchemaWithoutWholeSongExamples() throws {
        let document = ImagineDocument(title: "桥灯", artist: "", languages: "ja", bpm: 84,
            musicalKey: "A Minor", beat: "4/4", ideas: "保留灯与钥匙的意象",
            sections: [ImagineSection(id: "target", marker: "[Verse]", body: "橋の灯", translation: "桥灯", notes: "克制独唱")])
        let request = try XCTUnwrap(ImagineWorkflow.compose(action: .create, scope: .section("target"),
            document: document, targetLanguage: "", userPrompt: "只润色这一段"))
        XCTAssertTrue(request.system.contains("Section: target"))
        XCTAssertFalse(request.system.contains("Title: <"))
        XCTAssertFalse(request.system.contains("Idea: <"))
        XCTAssertFalse(request.system.contains("音节数必须正好等于"))
        XCTAssertTrue(ImagineWorkflow.reference(for: .create).contains("Title: <"))
    }

    @MainActor func testOrdinaryPreferencesDoNotInvalidateFontConsumersAndStillPersist() throws {
        let suite = "com.simplemelody.tests.settings." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        let signal = ObservationSignal()
        _ = withObservationTracking { settings.fontScale } onChange: { signal.fire() }
        settings.confirmBeforeDelete = false
        settings.autoCheckUpdates = false
        settings.previewCaptionSource = .translation
        XCTAssertEqual(signal.value, 0, "The application typography must not refresh for an unrelated switch")
        let reopened = AppSettings(defaults: defaults)
        XCTAssertFalse(reopened.confirmBeforeDelete)
        XCTAssertFalse(reopened.autoCheckUpdates)
        XCTAssertEqual(reopened.previewCaptionSource, .translation)
        settings.fontScale = 1.15
        XCTAssertEqual(signal.value, 1)
        XCTAssertEqual(AppSettings(defaults: defaults).fontScale, 1.15, accuracy: 0.0001)
        settings.fontScale = 99
        XCTAssertEqual(AppSettings(defaults: defaults).fontScale, Double(AppFontMetrics.maxScale))
    }

    @MainActor func testNativeSwitchFirstLayoutClickAndExternalStateStayInSync() async throws {
        _ = NSApplication.shared
        let fixture = SwitchFixture()
        let window = NSWindow(contentRect: NSRect(x: 50, y: 50, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: SwitchFixtureView(fixture: fixture))
        window.contentView = host; window.orderFront(nil)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(100))
        host.layoutSubtreeIfNeeded()
        func findSwitch(_ view: NSView) -> NSSwitch? {
            if let control = view as? NSSwitch { return control }
            return view.subviews.lazy.compactMap(findSwitch).first
        }
        let control = try XCTUnwrap(findSwitch(host))
        XCTAssertEqual(control.frame.width, 38, accuracy: 0.5)
        XCTAssertEqual(control.frame.height, 22, accuracy: 0.5)
        XCTAssertEqual(control.state, .on)
        // Unhosted XCTest does not run NSApplication's mouse-event pump. This invokes
        // NSSwitch's own click/target-action path; its highlight pause is not a timing metric.
        control.performClick(nil)
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertFalse(fixture.value)
        XCTAssertEqual(control.state, .off)
        fixture.value = true
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(control.state, .on)
    }
}

@MainActor
private final class SilentMetronomeSounds: MetronomeSoundPlaying {
    var accents: [Bool] = []
    func play(accent: Bool, volume: Float) { accents.append(accent) }
}

@MainActor
private final class MetronomeSoundGate {
    var requests = 0
    let sounds = SilentMetronomeSounds()
    private var ready = false
    private var waiters: [CheckedContinuation<any MetronomeSoundPlaying, Never>] = []
    func load() async -> any MetronomeSoundPlaying {
        requests += 1
        if ready { return sounds }
        return await withCheckedContinuation { waiters.append($0) }
    }
    func finish() {
        ready = true
        let pending = waiters; waiters = []
        for waiter in pending { waiter.resume(returning: sounds) }
    }
}

final class MetronomePreparationTests: XCTestCase {
    func testSectionStepKeepsPartialBarsUntilAnOrdinaryDirectionalClick() {
        for size in 1...12 {
            let meter = "\(size)/8"
            for stored in 0...(size * 4) {
                let current = stored == 0 ? size : stored
                func step(_ delta: Int, single: Bool = false) -> Int {
                    SectionDragMath.steppedSectionBeatCount(stored: stored, meter: meter, barDelta: delta, singleBeat: single)
                }
                XCTAssertEqual(step(1, single: true), current + 1)
                XCTAssertEqual(step(-1, single: true), max(1, current - 1))
                XCTAssertEqual(step(1), (current / size + 1) * size)
                XCTAssertEqual(step(-1), current <= size ? current : ((current - 1) / size) * size)
                XCTAssertEqual(step(0), current)
            }
        }
        for single in [false, true] {
            XCTAssertEqual(SectionDragMath.steppedSectionBeatCount(stored: Int.max, meter: "4/4",
                                                                  barDelta: 1, singleBeat: single), Int.max)
        }
    }

    @MainActor func testFollowUsesExactPartialBarBoundary() async throws {
        let sounds = SilentMetronomeSounds()
        let controller = MetronomeController(loadSounds: { sounds })
        defer { controller.stopAll() }
        controller.update(bpm: 300, beat: "4/4")
        controller.startFollow(counts: [2, 1].map { SectionDragMath.effectiveSectionBeatCount(stored: $0, meter: "4/4") })
        try await waitUntil { !controller.isFollowing }
        XCTAssertEqual(controller.pulse, 3)
        XCTAssertEqual(sounds.accents, [false, false, false])
    }

    func testTempoDraftAndTapNeverWriteOrInventAnUnsetSongTempo() {
        let original = SongTiming(bpm: nil, beat: "4/4")
        var draft = MetronomeDraft(original)
        XCTAssertEqual(draft.timing, original)
        draft.meter = "7/8"
        XCTAssertEqual(draft.timing, SongTiming(bpm: nil, beat: "7/8"))
        for text in ["19", "301", "-100", "9a", "12345678901234567890123456789"] {
            draft.tempo = text
            XCTAssertNil(draft.timing)
        }
        draft.tempo = "300"
        draft.step(1)
        XCTAssertEqual(draft.timing?.bpm, 300)
        draft.tempo = "20"
        draft.step(-1)
        XCTAssertEqual(draft.timing?.bpm, 20)
        var taps = TapTempo()
        XCTAssertNil(taps.tap(at: 1))
        XCTAssertNil(taps.tap(at: 1.01))
        XCTAssertEqual(taps.tap(at: 1.5), 120)
        XCTAssertEqual(taps.tap(at: 2), 120)
        XCTAssertNil(taps.tap(at: 6))
        XCTAssertEqual(taps.tap(at: 6.625), 96)
    }

    @MainActor func testTrialAndSingleUndoPreserveOtherEditsAndRejectStaleTempo() throws {
        let schema = Schema([Song.self, SongSection.self, PronunciationAnnotation.self, SongIdea.self, SongFolder.self])
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        let context = container.mainContext
        let song = Song(title: "Before", bpm: 92)
        context.insert(song)
        try context.save()
        let undo = SongEditUndoCenter()
        let original = song.timing
        var draft = MetronomeDraft(original)
        draft.tempo = "96"
        draft.meter = "5/8"
        XCTAssertEqual(song.timing, original)
        XCTAssertFalse(undo.canUndo)
        let trial = try XCTUnwrap(draft.timing)
        XCTAssertTrue(try undo.saveTiming(trial, replacing: original, song: song, context: context))
        let reader = ModelContext(container)
        XCTAssertEqual(try reader.fetch(FetchDescriptor<Song>()).first?.timing, trial)
        XCTAssertFalse(try undo.saveTiming(original, replacing: original, song: song, context: context))
        song.title = "Keep"
        undo.undo(in: context)
        XCTAssertEqual(song.timing, original)
        XCTAssertEqual(song.title, "Keep")
        XCTAssertFalse(undo.canUndo)
        XCTAssertTrue(try undo.saveTiming(trial, replacing: original, song: song, context: context))
        song.bpm = 123
        undo.undo(in: context)
        XCTAssertEqual(song.bpm, 123)
        XCTAssertEqual(song.beat, "5/8")
    }

    @MainActor func testRunningTempoRearmsWithoutExtraBeatAndStopsCleanly() async throws {
        let sounds = SilentMetronomeSounds()
        let controller = MetronomeController(loadSounds: { sounds })
        defer { controller.stopAll() }
        controller.update(bpm: 20, beat: "2/4")
        controller.start()
        try await waitUntil { sounds.accents.count == 1 }
        controller.update(bpm: 300, beat: "2/4")
        XCTAssertEqual(sounds.accents, [false])
        try await waitUntil { sounds.accents.count >= 2 }
        XCTAssertEqual(Array(sounds.accents.prefix(2)), [false, true])
        controller.stopAll()
        let pulse = controller.pulse
        try await Task.sleep(for: .milliseconds(260))
        XCTAssertEqual(controller.pulse, pulse)
    }

    @MainActor func testMutedSubdivisionsAndOneBeatMeterStayInSync() async throws {
        let sounds = SilentMetronomeSounds()
        let controller = MetronomeController(loadSounds: { sounds })
        defer { controller.stopAll() }
        controller.update(bpm: 300, beat: "1/4")
        XCTAssertEqual(controller.strengths, [.strong])
        controller.cycleBeat(0)
        controller.cycleBeat(0)
        XCTAssertEqual(controller.strengths, [.silent])
        controller.setSubdivision(3)
        controller.start()
        try await waitUntil { controller.pulse >= 2 }
        XCTAssertEqual(controller.currentBeat, 0)
        XCTAssertTrue(sounds.accents.isEmpty)
        controller.cycleBeat(0)
        try await waitUntil { sounds.accents.count >= 3 }
        XCTAssertEqual(Array(sounds.accents.prefix(3)), [true, false, false])
        controller.startFollow(counts: [1, 1])
        XCTAssertFalse(controller.isRunning)
        XCTAssertTrue(controller.isFollowing)
        controller.update(bpm: 96, beat: "12/8")
        XCTAssertFalse(controller.isFollowing)
        XCTAssertEqual(controller.strengths.count, 12)
    }

    @MainActor func testFollowRespectsSubdivisionsIncludingLastBeatAndSkipsEmptySections() async throws {
        let sounds = SilentMetronomeSounds()
        let controller = MetronomeController(loadSounds: { sounds })
        defer { controller.stopAll() }
        controller.update(bpm: 300, beat: "2/4")
        controller.setSubdivision(2)
        controller.startFollow(counts: [0, 1, 0, 1])
        try await waitUntil { controller.followSectionIndex == 1 }
        try await waitUntil { controller.followSectionIndex == 3 }
        try await waitUntil { !controller.isFollowing }
        XCTAssertEqual(controller.pulse, 2)
        XCTAssertEqual(sounds.accents, [false, false, true, false])
        XCTAssertNil(controller.followSectionIndex)
    }

    @MainActor func testBeatFlashDoesNotInvalidateSectionFollowConsumers() {
        let sounds = SilentMetronomeSounds()
        let controller = MetronomeController(loadSounds: { sounds })
        let signal = ObservationSignal()
        withObservationTracking {
            _ = controller.followSectionIndex
            _ = controller.isFollowing
        } onChange: { signal.fire() }
        controller.currentBeat = 1
        controller.currentBeat = 2
        XCTAssertEqual(signal.value, 0, "A beat flash must not rebuild the song editor")
        controller.followSectionIndex = 0
        XCTAssertEqual(signal.value, 1, "An actual section change still updates the follow consumer")
    }

    @MainActor private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<200 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTFail("Metronome preparation did not settle")
    }

    @MainActor func testOpeningEditorDoesNotPrepareAudioAndStoppingCancelsDeferredStart() async throws {
        let gate = MetronomeSoundGate()
        let controller = MetronomeController(loadSounds: { await gate.load() })
        defer { controller.stopAll(); gate.finish() }
        controller.update(bpm: 20, beat: "4/4")
        XCTAssertEqual(gate.requests, 0, "Creating an editor must not prepare audio players")
        controller.start()
        try await waitUntil { gate.requests == 1 }
        XCTAssertEqual(controller.currentBeat, 0, "The clock must not advance before sound is ready")
        controller.stopAll()
        gate.finish()
        try await Task.sleep(nanoseconds: 20_000_000)
        XCTAssertTrue(gate.sounds.accents.isEmpty)
        XCTAssertFalse(controller.isRunning)
        controller.start()
        try await waitUntil { !gate.sounds.accents.isEmpty }
        XCTAssertEqual(gate.sounds.accents, [false])
        XCTAssertEqual(controller.currentBeat, 1)
    }

    @MainActor func testFollowPreparationCannotRestartAfterCancellation() async throws {
        let gate = MetronomeSoundGate()
        let controller = MetronomeController(loadSounds: { await gate.load() })
        defer { controller.stopAll(); gate.finish() }
        controller.update(bpm: 20, beat: "4/4")
        controller.startFollow(counts: [4, 4])
        try await waitUntil { gate.requests == 1 }
        XCTAssertNil(controller.followSectionIndex)
        controller.stopFollow()
        gate.finish()
        try await Task.sleep(nanoseconds: 20_000_000)
        XCTAssertFalse(controller.isFollowing)
        XCTAssertNil(controller.followSectionIndex)
        XCTAssertTrue(gate.sounds.accents.isEmpty)
        controller.startFollow(counts: [4, 4])
        try await waitUntil { !gate.sounds.accents.isEmpty }
        XCTAssertEqual(gate.sounds.accents, [false])
        XCTAssertEqual(controller.followSectionIndex, 0)
        XCTAssertEqual(controller.currentBeat, 1)
    }
}

final class ImagineStrictContractTests: XCTestCase {
    private func makeDiskContainer() throws -> (URL, ModelContainer) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ImagineStrict-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let storeURL = dir.appendingPathComponent("sample.store")
        let schema = Schema([Song.self, SongSection.self, PronunciationAnnotation.self, SongIdea.self, SongFolder.self])
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: storeURL)])
        return (dir, container)
    }

    @MainActor
    func testWholeSongKeepFormatLocatesByUUIDHandlesReversedAndRejectsPartialDuplicateUnknown() throws {
        let (dir, container) = try makeDiskContainer()
        defer { try? FileManager.default.removeItem(at: dir) }
        let ctx = ModelContext(container)
        let song = Song(title: "夜航灯", languages: ["ja"], beat: "4/4")
        ctx.insert(song)
        let a = SongSection(order: 0, typeName: "Verse", body: "雨")
        a.translation = "旧译"
        let b = SongSection(order: 1, typeName: "Chorus", body: "星")
        for s in [a, b] { s.song = song; song.sections.append(s) }
        try ctx.save()

        func makeReq(keepFormat: Bool = true) -> ImagineWriteRequest {
            ImagineWriteRequest(
                songID: song.id,
                baseline: ImagineModelWriter.capture(song),
                action: .create,
                scope: .song,
                keepCurrentFormat: keepFormat,
                interfaceLanguage: .simplifiedChinese
            )
        }

        // 1. 仅返回 B（缺必需段 A）→ 拒绝并指出缺段 A，原稿保留
        let onlyB = """
        Section: \(b.id.uuidString)
        Lyrics:
        星が降る
        Translation:
        星辰坠落
        Notes:
        副歌尾音拉长
        Ruby:
        星｜ほし
        降｜ふ
        """
        let onlyBOutcome = try ImagineModelWriter.apply(reply: onlyB, request: makeReq(), context: ctx)
        guard case .invalid(let onlyBIssues) = onlyBOutcome else {
            return XCTFail("Expected .invalid for secondOnly, got \(onlyBOutcome)")
        }
        XCTAssertTrue(onlyBIssues.contains(where: { $0.sectionID == a.id.uuidString && $0.reason == .missingSection }))
        XCTAssertEqual(a.body, "雨")
        XCTAssertEqual(a.translation, "旧译")
        XCTAssertEqual(b.body, "星")

        // 2. 重复段 ID（UUID_A + 原始段号 1 指向同一段）→ 拒绝并保留原稿
        let dupReply = """
        Section: \(a.id.uuidString)
        Lyrics:
        海を渡る
        Translation:
        渡过海面
        Notes:
        主歌缓入
        Ruby:
        海｜うみ
        渡｜わた
        Section: 1
        Lyrics:
        海を渡る
        Translation:
        渡过海面
        Notes:
        重复段
        Ruby:
        海｜うみ
        渡｜わた
        Section: \(b.id.uuidString)
        Lyrics:
        星が降る
        Translation:
        星辰坠落
        Notes:
        副歌展开
        Ruby:
        星｜ほし
        降｜ふ
        """
        let dupOutcome = try ImagineModelWriter.apply(reply: dupReply, request: makeReq(), context: ctx)
        guard case .invalid(let dupIssues) = dupOutcome else {
            return XCTFail("Expected .invalid for duplicate section")
        }
        XCTAssertTrue(dupIssues.contains(where: { $0.sectionID == a.id.uuidString && $0.reason == .duplicateSection }))
        XCTAssertEqual(a.body, "雨")

        // 3. 未知段 ID → 拒绝并保留原稿
        let unknownReply = """
        Section: \(UUID().uuidString)
        Lyrics:
        海を渡る
        Translation:
        渡过海面
        Notes:
        未知段
        Ruby:
        海｜うみ
        渡｜わた
        Section: \(b.id.uuidString)
        Lyrics:
        星が降る
        Translation:
        星辰坠落
        Notes:
        副歌
        Ruby:
        星｜ほし
        降｜ふ
        """
        let unknownOutcome = try ImagineModelWriter.apply(reply: unknownReply, request: makeReq(), context: ctx)
        guard case .invalid(let unknownIssues) = unknownOutcome else {
            return XCTFail("Expected .invalid for unknown section")
        }
        XCTAssertTrue(unknownIssues.contains(where: { $0.reason == .unknownSection }))
        XCTAssertEqual(a.body, "雨")

        // 4. 合法倒序（先回 B 再回 A，携带真实 UUID）→ 精确写对原段且顺序不变
        let reversedValid = """
        Section: \(b.id.uuidString)
        Lyrics:
        星が降る
        Translation:
        星辰坠落
        Notes:
        副歌抬高声场并在「降る」后留白
        Ruby:
        星｜ほし
        降｜ふ
        Section: \(a.id.uuidString)
        Lyrics:
        海を渡る
        Translation:
        渡过海面
        Notes:
        主歌轻声独唱，第二拍换气
        Ruby:
        海｜うみ
        渡｜わた
        """
        let reversedOutcome = try ImagineModelWriter.apply(reply: reversedValid, request: makeReq(), context: ctx)
        XCTAssertEqual(reversedOutcome, .applied)

        // 模拟重启：全新打开同一磁盘库按段 ID 回读
        let reopened = try ModelContainer(
            for: Schema([Song.self, SongSection.self, PronunciationAnnotation.self, SongIdea.self, SongFolder.self]),
            configurations: [ModelConfiguration(url: dir.appendingPathComponent("sample.store"))]
        )
        let readCtx = ModelContext(reopened)
        let reloaded = try XCTUnwrap(try readCtx.fetch(FetchDescriptor<Song>()).first)
        XCTAssertEqual(reloaded.orderedSections.map(\.id), [a.id, b.id])
        XCTAssertEqual(reloaded.orderedSections[0].body, "海を渡る")
        XCTAssertEqual(reloaded.orderedSections[0].translation, "渡过海面")
        XCTAssertEqual(reloaded.orderedSections[0].notes, "主歌轻声独唱，第二拍换气")
        XCTAssertEqual(reloaded.orderedSections[0].annotations.count, 2)
        XCTAssertEqual(reloaded.orderedSections[1].body, "星が降る")
        XCTAssertEqual(reloaded.orderedSections[1].translation, "星辰坠落")
        XCTAssertEqual(reloaded.orderedSections[1].annotations.count, 2)

        // 5. 整曲允许变更结构（keepCurrentFormat: false）正常路径 + 重复新编号拒收
        let dupNew = try ImagineModelWriter.apply(
            reply: "Section: 1\nMarker: [Verse]\nLyrics:\n風\nTranslation:\n风\nNotes:\n起句\nRuby:\n風｜かぜ\nSection: 1\nMarker: [Chorus]\nLyrics:\n空\nTranslation:\n空\nNotes:\n副歌\nRuby:\n空｜そら",
            request: makeReq(keepFormat: false),
            context: ctx
        )
        guard case .invalid(let dupNewIssues) = dupNew else {
            return XCTFail("Expected duplicate section rejection when keepFormat == false")
        }
        XCTAssertTrue(dupNewIssues.contains(where: { $0.reason == .duplicateSection }))

        let validRestructure = try ImagineModelWriter.apply(
            reply: "Section: 1\nMarker: [Pre-Chorus]\nLyrics:\n風を待つ\nTranslation:\n等待风起\nNotes:\n预副歌蓄势\nRuby:\n風｜かぜ\n待｜ま",
            request: makeReq(keepFormat: false),
            context: ctx
        )
        XCTAssertEqual(validRestructure, .applied)
        XCTAssertEqual(song.orderedSections.count, 3)
        XCTAssertEqual(song.orderedSections[0].body, "風を待つ")
    }

    @MainActor
    func testMissingFieldsMisplacedNotesTruncationAndDuplicatesAreRejected() throws {
        let (dir, container) = try makeDiskContainer()
        defer { try? FileManager.default.removeItem(at: dir) }
        let ctx = ModelContext(container)
        let song = Song(title: "复现", languages: ["ja"], beat: "4/4")
        ctx.insert(song)
        let a = SongSection(order: 0, typeName: "Verse", body: "雨")
        a.translation = "旧译"
        let b = SongSection(order: 1, typeName: "Chorus", body: "星")
        for s in [a, b] { s.song = song; song.sections.append(s) }
        try ctx.save()

        // 1. 原 P1 missing：改写为「海を渡る」却缺新译文、缺笔记、缺注音
        let missingReq = ImagineWriteRequest(
            songID: song.id, baseline: ImagineModelWriter.capture(song),
            action: .create, scope: .section(a.id.uuidString), keepCurrentFormat: true
        )
        let missingOutcome = try ImagineModelWriter.apply(
            reply: "Section: \(a.id.uuidString)\nLyrics:\n海を渡る",
            request: missingReq, context: ctx
        )
        guard case .invalid(let missingIssues) = missingOutcome else {
            return XCTFail("Expected .invalid for missing reply, got \(missingOutcome)")
        }
        XCTAssertTrue(missingIssues.contains(where: { $0.field == .translation && $0.reason == .staleTranslation }))
        XCTAssertTrue(missingIssues.contains(where: { $0.field == .notes && $0.reason == .missingField }))
        XCTAssertTrue(missingIssues.contains(where: { $0.field == .ruby && $0.reason == .missingField }))
        XCTAssertEqual(a.body, "雨")
        XCTAssertEqual(a.translation, "旧译")
        XCTAssertEqual(a.notes, "")
        XCTAssertEqual(a.annotations.count, 0)

        // 2. 原 P1 misplaced：单独翻译只交 Notes
        let transReq = ImagineWriteRequest(
            songID: song.id, baseline: ImagineModelWriter.capture(song),
            action: .translate, scope: .section(a.id.uuidString), keepCurrentFormat: true,
            targetLanguage: "中文"
        )
        let misplacedOutcome = try ImagineModelWriter.apply(
            reply: "Section: \(a.id.uuidString)\nNotes:\n在第二拍换气。",
            request: transReq, context: ctx
        )
        guard case .invalid(let misplacedIssues) = misplacedOutcome else {
            return XCTFail("Expected .invalid for misplaced notes, got \(misplacedOutcome)")
        }
        XCTAssertTrue(misplacedIssues.contains(where: { $0.field == .translation && $0.reason == .missingField }))
        XCTAssertTrue(misplacedIssues.contains(where: { $0.field == .notes && $0.reason == .forbiddenField }))
        XCTAssertEqual(a.translation, "旧译")

        // 3. 同一字段重复、截断 Ruby、笔记只复述歌词、译文行数不对齐 → 全部拒收
        let dupField = try ImagineModelWriter.apply(
            reply: "Section: \(a.id.uuidString)\nTranslation:\n雨水\nTranslation:\n细雨",
            request: transReq, context: ctx
        )
        guard case .invalid(let dupFieldIssues) = dupField else { return XCTFail("Expected duplicate field failure") }
        XCTAssertTrue(dupFieldIssues.contains(where: { $0.field == .translation && $0.reason == .duplicateField }))

        let truncatedRuby = try ImagineModelWriter.apply(
            reply: "Section: \(a.id.uuidString)\nLyrics:\n海を渡る\nTranslation:\n渡过海面\nNotes:\n主歌轻声\nRuby:\n海｜うみ\n渡｜",
            request: missingReq, context: ctx
        )
        guard case .invalid(let truncIssues) = truncatedRuby else { return XCTFail("Expected truncated ruby failure") }
        XCTAssertTrue(truncIssues.contains(where: { $0.field == .ruby && $0.reason == .invalidRubySyntax }))
        XCTAssertTrue(truncIssues.contains(where: { $0.field == .ruby && $0.reason == .missingKanjiReadings }))

        let repeatingNotes = try ImagineModelWriter.apply(
            reply: "Section: \(a.id.uuidString)\nLyrics:\n海を渡る\nTranslation:\n渡过海面\nNotes:\n渡过海面\nRuby:\n海｜うみ\n渡｜わた",
            request: missingReq, context: ctx
        )
        guard case .invalid(let noteIssues) = repeatingNotes else { return XCTFail("Expected repeating notes failure") }
        XCTAssertTrue(noteIssues.contains(where: { $0.field == .notes && $0.reason == .misplacedContent }))

        let lineMismatch = try ImagineModelWriter.apply(
            reply: "Section: \(a.id.uuidString)\nTranslation:\n第一行\n第二行",
            request: transReq, context: ctx
        )
        guard case .invalid(let lineIssues) = lineMismatch else { return XCTFail("Expected line count mismatch") }
        XCTAssertTrue(lineIssues.contains(where: { $0.field == .translation && $0.reason == .lineCountMismatch }))

        let untranslated = try ImagineModelWriter.apply(
            reply: "Section: \(a.id.uuidString)\nLyrics:\n海を渡る\nTranslation:\n海を渡る\nNotes:\n第二拍换气\nRuby:\n海｜うみ\n渡｜わた",
            request: missingReq, context: ctx
        )
        guard case .invalid(let untranslatedIssues) = untranslated else { return XCTFail("Expected untranslated text failure") }
        XCTAssertTrue(untranslatedIssues.contains(where: { $0.field == .translation && $0.reason == .untranslatedText }))

        // 4. 合法翻译对照 → 通过
        let validOutcome = try ImagineModelWriter.apply(
            reply: "Section: \(a.id.uuidString)\nTranslation:\n雨水",
            request: transReq, context: ctx
        )
        XCTAssertEqual(validOutcome, .applied)
        XCTAssertEqual(a.translation, "雨水")
    }

    func testLanguageExceptionsLyricsOnlyInstrumentalAndMixedLanguage() {
        let jaDoc = ImagineDocument(
            title: "橋の灯", artist: "", languages: "ja", bpm: 84, musicalKey: "A Minor", beat: "4/4", ideas: "",
            sections: [
                ImagineSection(id: "s1", marker: "[Verse 1]", body: "橋の灯が揺れる", translation: "", notes: ""),
                ImagineSection(id: "s2", marker: "[Interlude]", body: "", translation: "", notes: ""),
            ]
        )

        // 1. 日语提示写日语歌（同语）→ 可省译文，但仍须 Notes 和日语 Ruby
        let jaSameNoRuby = ImagineWorkflow.applyResult(
            reply: "Section: s1\nLyrics:\n海を渡る\nNotes:\n静かに歌い出す",
            action: .create, scope: .section("s1"), document: jaDoc,
            userPrompt: "この段落をもう少し静かに書き直して", interfaceLanguage: .simplifiedChinese
        )
        XCTAssertFalse(jaSameNoRuby.issues.contains(where: { $0.field == .translation }), "same-language Japanese skips default translation")
        XCTAssertTrue(jaSameNoRuby.issues.contains(where: { $0.field == .ruby && $0.reason == .missingField }), "same-language Japanese still demands Ruby")

        let jaSameValid = ImagineWorkflow.applyResult(
            reply: "Section: s1\nLyrics:\n海を渡る\nNotes:\n静かに歌い出す\nRuby:\n海｜うみ\n渡｜わた",
            action: .create, scope: .section("s1"), document: jaDoc,
            userPrompt: "この段落をもう少し静かに書き直して", interfaceLanguage: .simplifiedChinese
        )
        XCTAssertTrue(jaSameValid.issues.isEmpty)
        XCTAssertEqual(jaSameValid.document.sections[0].body, "海を渡る")
        XCTAssertEqual(jaSameValid.document.sections[0].annotations.count, 2)

        // 2. 简中提示写繁中歌（同一语言正字法变体）→ 免默认译文，仍需 Notes
        let hantDoc = ImagineDocument(
            title: "橋燈", artist: "", languages: "zh-Hant", bpm: 84, musicalKey: "C", beat: "4/4", ideas: "",
            sections: [ImagineSection(id: "s1", marker: "[Verse]", body: "橋上的燈", translation: "", notes: "")]
        )
        let hantRes = ImagineWorkflow.applyResult(
            reply: "Section: s1\nLyrics:\n風吹過老橋的燈火\nNotes:\n主歌放慢呼吸节奏",
            action: .create, scope: .section("s1"), document: hantDoc,
            userPrompt: "把这段改得更有画面感", interfaceLanguage: .simplifiedChinese
        )
        XCTAssertTrue(hantRes.issues.isEmpty)
        XCTAssertEqual(hantRes.document.sections[0].body, "風吹過老橋的燈火")

        // 3. 中文提示含大段引用日语歌词 → 指令语言仍识别为中文，不误判为日语同语
        let quotedPrompt = "请把「橋の灯が揺れる\n返せない鍵を握る\n消えない灯を守る\n君の帰る場所を残す」改写得更克制一点"
        let quotedReq = ImagineWorkflow.requirements(
            action: .create, scope: .section("s1"), document: jaDoc,
            userPrompt: quotedPrompt, interfaceLanguage: .japanese
        )
        XCTAssertEqual(ImagineWorkflow.baseLanguage(quotedReq.instructionLanguage), "zh")
        let quotedMissingTrans = ImagineWorkflow.applyResult(
            reply: "Section: s1\nLyrics:\n海を渡る\nNotes:\n第二拍换气\nRuby:\n海｜うみ\n渡｜わた",
            action: .create, scope: .section("s1"), document: jaDoc,
            userPrompt: quotedPrompt, interfaceLanguage: .japanese
        )
        XCTAssertTrue(quotedMissingTrans.issues.contains(where: { $0.field == .translation }))

        // 4. 显式「只要歌词」与显式「译成英文」「不要注音」覆盖
        let lyricsOnlyRes = ImagineWorkflow.applyResult(
            reply: "Section: s1\nLyrics:\n海を渡る",
            action: .create, scope: .section("s1"), document: jaDoc,
            userPrompt: "只要唱词，改成出海意象", interfaceLanguage: .simplifiedChinese
        )
        XCTAssertTrue(lyricsOnlyRes.issues.isEmpty)
        XCTAssertEqual(lyricsOnlyRes.document.sections[0].body, "海を渡る")

        let explicitEnReq = ImagineWorkflow.requirements(
            action: .create, scope: .section("s1"), document: hantDoc,
            userPrompt: "改写这段，并译成英文", interfaceLanguage: .simplifiedChinese
        )
        XCTAssertTrue(explicitEnReq.explicitTranslationTarget)
        XCTAssertEqual(explicitEnReq.translationLanguage, "en")

        // 5. 无词器乐段 Interlude：保留空白正文不强迫编造词/译文/注音
        let instrumentalWhole = ImagineWorkflow.applyResult(
            reply: """
            Section: s1
            Lyrics:
            🌊橋の灯が揺れる
            橋の上で負けずに待つ
            Translation:
            桥上的灯摇晃
            在桥上不服输地等待
            Notes:
            第二行「負けず」收紧气口
            Ruby:
            橋｜はし
            灯｜ひ
            揺｜ゆ
            橋｜はし
            上｜うえ
            負｜ま
            待｜ま
            Section: s2
            Notes:
            木吉他分解过渡 8 拍
            """,
            action: .create, scope: .song, document: jaDoc,
            keepCurrentFormat: true, userPrompt: "扩写主歌并保留间奏", interfaceLanguage: .simplifiedChinese
        )
        XCTAssertTrue(instrumentalWhole.issues.isEmpty, "Unexpected issues: \(instrumentalWhole.issues)")
        XCTAssertEqual(instrumentalWhole.document.sections[0].annotations.count, 7)
        XCTAssertEqual(instrumentalWhole.document.sections[0].annotations[0].rangeStart, 2) // 🌊 占 2 UTF-16
        XCTAssertEqual(instrumentalWhole.document.sections[1].body, "")
        XCTAssertEqual(instrumentalWhole.document.sections[1].notes, "木吉他分解过渡 8 拍")

        // 6. 中日混唱：逐行对齐译文，只对日语行汉字要求注音
        let mixedDoc = ImagineDocument(
            title: "双语夜", artist: "", languages: "zh,ja", bpm: 92, musicalKey: "D", beat: "4/4", ideas: "",
            sections: [ImagineSection(id: "s1", marker: "[Verse]", body: "旧词", translation: "", notes: "")]
        )
        let mixedRes = ImagineWorkflow.applyResult(
            reply: """
            Section: s1
            Lyrics:
            走过老街的夜
            橋の灯が揺れる
            Translation:
            走过老街的夜
            桥上的灯摇晃
            Notes:
            第一句中文平叙，第二句转日语轻唱
            Ruby:
            橋｜はし
            灯｜ひ
            揺｜ゆ
            """,
            action: .create, scope: .section("s1"), document: mixedDoc,
            userPrompt: "写成中日混唱", interfaceLanguage: .simplifiedChinese
        )
        XCTAssertTrue(mixedRes.issues.isEmpty, "Mixed language should only require Ruby on Japanese lines: \(mixedRes.issues)")
        XCTAssertEqual(mixedRes.document.sections[0].annotations.count, 3)
    }

    @MainActor
    func testSingleTargetedRepairChecksCancellationGenerationBaselineAndCommitsOnce() async throws {
        let (dir, container) = try makeDiskContainer()
        defer { try? FileManager.default.removeItem(at: dir) }
        let ctx = ModelContext(container)
        let song = Song(title: "修复测试", languages: ["ja"], beat: "4/4")
        ctx.insert(song)
        let a = SongSection(order: 0, typeName: "Verse", body: "雨")
        a.translation = "旧译"
        a.song = song; song.sections.append(a)
        try ctx.save()

        func setup() -> (ImagineComposeResult, ImagineWriteRequest) {
            let doc = ImagineModelWriter.capture(song)
            let composed = ImagineWorkflow.compose(
                action: .create, scope: .section(a.id.uuidString), document: doc,
                targetLanguage: "", userPrompt: "改写为出海的画面", interfaceLanguage: .simplifiedChinese
            )!
            let req = ImagineWriteRequest(
                songID: song.id, baseline: doc, action: .create, scope: .section(a.id.uuidString),
                keepCurrentFormat: true, userPrompt: "改写为出海的画面",
                interfaceLanguage: .simplifiedChinese, requirements: composed.requirements
            )
            return (composed, req)
        }

        // 1. 首轮缺项 → 触发且仅触发 1 次定向修复 → 修复合规后只提交 1 次（1 条撤销记录）
        let (composed1, req1) = setup()
        var sendCount1 = 0
        var repairUserText = ""
        var undoCommits1 = 0
        let res1 = await ImagineExecutionCoordinator.run(
            composed: composed1, writeRequest: req1, context: ctx,
            isStillActive: { true },
            send: { payload in
                sendCount1 += 1
                if sendCount1 == 1 {
                    return .success("Section: \(a.id.uuidString)\nLyrics:\n海を渡る")
                }
                repairUserText = payload.user
                return .success("Section: \(a.id.uuidString)\nLyrics:\n海を渡る\nTranslation:\n渡过海面\nNotes:\n第二拍轻轻换气\nRuby:\n海｜うみ\n渡｜わた")
            },
            beforeWrite: { _ in { undoCommits1 += 1 } }
        )
        XCTAssertEqual(res1, .writeOutcome(.applied))
        XCTAssertEqual(sendCount1, 2)
        XCTAssertEqual(undoCommits1, 1)
        XCTAssertTrue(repairUserText.contains("海を渡る"), "repair prompt preserves finalized lyrics")
        XCTAssertTrue(repairUserText.contains("staleTranslation") || repairUserText.contains("translation"))
        XCTAssertEqual(a.body, "海を渡る")
        XCTAssertEqual(a.translation, "渡过海面")
        XCTAssertEqual(a.annotations.count, 2)

        // 2. 修复仍不合格 → 最多 2 次请求即止，不循环重试，原稿完好且无撤销记录
        let (composed2, req2) = setup()
        var sendCount2 = 0
        var undoCommits2 = 0
        let res2 = await ImagineExecutionCoordinator.run(
            composed: composed2, writeRequest: req2, context: ctx,
            isStillActive: { true },
            send: { _ in
                sendCount2 += 1
                return .success("Section: \(a.id.uuidString)\nLyrics:\n空を飛ぶ")
            },
            beforeWrite: { _ in { undoCommits2 += 1 } }
        )
        guard case .writeOutcome(.invalid(let stillInvalid)) = res2 else {
            return XCTFail("Expected .invalid after single failed repair, got \(res2)")
        }
        XCTAssertFalse(stillInvalid.isEmpty)
        XCTAssertEqual(sendCount2, 2)
        XCTAssertEqual(undoCommits2, 0)
        XCTAssertEqual(a.body, "海を渡る")

        // 3. 修复等待期间用户按 Command-Esc 取消 / generation 失效 → 晚到回复绝不落盘
        let (composed3, req3) = setup()
        var active = true
        var sendCount3 = 0
        var undoCommits3 = 0
        let res3 = await ImagineExecutionCoordinator.run(
            composed: composed3, writeRequest: req3, context: ctx,
            isStillActive: { active },
            send: { _ in
                sendCount3 += 1
                if sendCount3 == 1 {
                    return .success("Section: \(a.id.uuidString)\nLyrics:\n夜を行く")
                }
                // 模拟用户在修复请求在途期间取消
                active = false
                return .success("Section: \(a.id.uuidString)\nLyrics:\n夜を行く\nTranslation:\n穿行夜色\nNotes:\n低声推进\nRuby:\n夜｜よる\n行｜い")
            },
            beforeWrite: { _ in { undoCommits3 += 1 } }
        )
        XCTAssertEqual(res3, .cancelled)
        XCTAssertEqual(undoCommits3, 0)
        XCTAssertEqual(a.body, "海を渡る")

        // 4. 等待期间作者手动修改了目标段（基线变化）→ 拒绝修复且不写入，返回 .stale
        let (composed4, req4) = setup()
        var sendCount4 = 0
        var undoCommits4 = 0
        let res4 = await ImagineExecutionCoordinator.run(
            composed: composed4, writeRequest: req4, context: ctx,
            isStillActive: { true },
            send: { _ in
                sendCount4 += 1
                a.body = "作者刚改的新词"
                return .success("Section: \(a.id.uuidString)\nLyrics:\nAI旧词")
            },
            beforeWrite: { _ in { undoCommits4 += 1 } }
        )
        XCTAssertEqual(res4, .writeOutcome(.stale))
        XCTAssertEqual(sendCount4, 1, "stale baseline stops before wasting a repair call")
        XCTAssertEqual(undoCommits4, 0)
        XCTAssertEqual(a.body, "作者刚改的新词")
    }

    func testPromptGuideAndSixLanguageIssueFormattingMatchContract() throws {
        let createWholeRef = ImagineWorkflow.reference(for: .create, scope: .song)
        XCTAssertFalse(createWholeRef.contains("只有译文时才写"))
        XCTAssertFalse(createWholeRef.contains("只有创作备注时才写"))
        XCTAssertTrue(createWholeRef.contains("错误对照"))
        XCTAssertTrue(createWholeRef.contains("橋の灯が揺れる"))

        let doc = ImagineDocument(
            title: "Test", artist: "", languages: "ja", bpm: 84, musicalKey: "A Minor", beat: "4/4", ideas: "",
            sections: [ImagineSection(id: "s1", marker: "[Verse 1]", body: "雨", translation: "旧译", notes: "")]
        )
        let issues = ImagineWorkflow.applyResult(
            reply: "Section: s1\nLyrics:\n海を渡る",
            action: .create, scope: .section("s1"), document: doc, interfaceLanguage: .simplifiedChinese
        ).issues
        XCTAssertFalse(issues.isEmpty)

        let savedLang = LocalizationManager.shared.language
        defer { LocalizationManager.shared.setLanguage(savedLang) }
        let lockedIssue = ImagineValidationIssue(
            sectionID: "s1", sectionIndex: 1, sectionLabel: "[Verse 1]",
            field: .lyrics, reason: .lockedFieldModified, detail: "Lyrics"
        )
        for lang in AppLanguage.allCases {
            LocalizationManager.shared.setLanguage(lang)
            let message = ImagineWorkflow.formatIssuesMessage(issues, action: .create, document: doc)
            XCTAssertFalse(message.isEmpty, lang.rawValue)
            XCTAssertTrue(message.contains("[Verse 1]"), lang.rawValue)
            let lockedMsg = ImagineWorkflow.formatIssuesMessage([lockedIssue], action: .create, document: doc)
            XCTAssertFalse(lockedMsg.isEmpty, lang.rawValue)
            XCTAssertTrue(lockedMsg.contains("[Verse 1]"), lang.rawValue)
            XCTAssertFalse(lockedMsg.contains("%@"), "format placeholder must be substituted for \(lang.rawValue)")
            let guide = UsageGuideContent.sections(for: lang).first(where: { $0.title == "Imagine" })
            XCTAssertNotNil(guide, lang.rawValue)
        }

        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let lyricSkill = try String(contentsOf: root.appendingPathComponent("SimpleMelody/Resources/smelody-lyric-create.SKILL"), encoding: .utf8)
        XCTAssertTrue(lyricSkill.contains("默认译文"))
        XCTAssertTrue(lyricSkill.contains("同语或近似语例外"))
        XCTAssertTrue(lyricSkill.contains("不因共享汉字或字母而免译"))
        XCTAssertTrue(lyricSkill.contains("日语汉字注音独立判断"))
    }

    @MainActor
    func testRepairLockRejectsLyricsSwapNFDDriftAndModifiedPassedFields() async throws {
        let (dir, container) = try makeDiskContainer()
        defer { try? FileManager.default.removeItem(at: dir) }
        let ctx = ModelContext(container)
        let song = Song(title: "锁定校验", languages: ["ja"], beat: "4/4")
        ctx.insert(song)
        let a = SongSection(order: 0, typeName: "Verse", body: "雨")
        a.translation = "旧译"
        a.song = song
        song.sections.append(a)
        try ctx.save()

        func makeSession() -> (ImagineComposeResult, ImagineWriteRequest) {
            let doc = ImagineModelWriter.capture(song)
            let composed = ImagineWorkflow.compose(
                action: .create, scope: .section(a.id.uuidString), document: doc,
                targetLanguage: "", userPrompt: "改写这一段", interfaceLanguage: .simplifiedChinese
            )!
            let req = ImagineWriteRequest(
                songID: song.id, baseline: doc, action: .create, scope: .section(a.id.uuidString),
                keepCurrentFormat: true, userPrompt: "改写这一段",
                interfaceLanguage: .simplifiedChinese, requirements: composed.requirements
            )
            return (composed, req)
        }

        // 1. 单段换词（首轮「海を渡る」，二轮换成「空を飛ぶ」并补齐字段）→ 拒绝、指出段 ID 与 .lyrics、原稿保留、撤销为 0
        let (c1, r1) = makeSession()
        var calls1 = 0
        var undo1 = 0
        var prompt1 = ""
        let out1 = await ImagineExecutionCoordinator.run(
            composed: c1, writeRequest: r1, context: ctx, isStillActive: { true },
            send: { payload in
                calls1 += 1
                if calls1 == 1 {
                    return .success("Section: \(a.id.uuidString)\nLyrics:\n海を渡る")
                }
                prompt1 = payload.user
                return .success("""
                Section: \(a.id.uuidString)
                Lyrics:
                空を飛ぶ
                Translation:
                飞向天空
                Notes:
                第二拍起音，尾音渐弱
                Ruby:
                空｜そら
                飛｜と
                """)
            },
            beforeWrite: { _ in { undo1 += 1 } }
        )
        XCTAssertEqual(calls1, 2)
        XCTAssertEqual(undo1, 0)
        XCTAssertTrue(prompt1.contains("请保留以下已定稿的唱词不变") && prompt1.contains("海を渡る"))
        guard case .writeOutcome(.invalid(let issues1)) = out1 else {
            return XCTFail("Expected .invalid for swapped lyrics in repair, got \(out1)")
        }
        XCTAssertTrue(issues1.contains(where: {
            $0.sectionID == a.id.uuidString && $0.field == .lyrics && $0.reason == .lockedFieldModified
        }))
        XCTAssertEqual(a.body, "雨")
        XCTAssertEqual(a.translation, "旧译")
        XCTAssertEqual(a.notes, "")
        XCTAssertEqual(a.annotations.count, 0)

        // 2. 视觉相同但 UTF-16 不同（NFC が U+304C vs NFD か+U+3099）→ 严格 UTF-16 拦截
        let nfcLyrics = "雨が降る"
        let nfdLyrics = "雨か\u{3099}降る"
        XCTAssertEqual(nfcLyrics, nfdLyrics, "Swift String == treats NFC/NFD as equal")
        XCTAssertFalse(nfcLyrics.utf16.elementsEqual(nfdLyrics.utf16), "UTF-16 sequences differ")
        let (c2, r2) = makeSession()
        var calls2 = 0
        var undo2 = 0
        let out2 = await ImagineExecutionCoordinator.run(
            composed: c2, writeRequest: r2, context: ctx, isStillActive: { true },
            send: { _ in
                calls2 += 1
                if calls2 == 1 {
                    return .success("Section: \(a.id.uuidString)\nLyrics:\n\(nfcLyrics)")
                }
                return .success("""
                Section: \(a.id.uuidString)
                Lyrics:
                \(nfdLyrics)
                Translation:
                雨落下来
                Notes:
                轻声进入，注意浊音呼吸
                Ruby:
                雨｜あめ
                降｜ふ
                """)
            },
            beforeWrite: { _ in { undo2 += 1 } }
        )
        XCTAssertEqual(calls2, 2)
        XCTAssertEqual(undo2, 0)
        guard case .writeOutcome(.invalid(let issues2)) = out2 else {
            return XCTFail("Expected .invalid for NFD UTF-16 drift in repair, got \(out2)")
        }
        XCTAssertTrue(issues2.contains(where: {
            $0.sectionID == a.id.uuidString && $0.field == .lyrics && $0.reason == .lockedFieldModified
        }))
        XCTAssertEqual(a.body, "雨")

        // 3. 首轮已通过的合格字段（Notes）在二轮被夹改 → 精准指出 .notes，保留原稿，撤销为 0
        let (c3, r3) = makeSession()
        var calls3 = 0
        var undo3 = 0
        let out3 = await ImagineExecutionCoordinator.run(
            composed: c3, writeRequest: r3, context: ctx, isStillActive: { true },
            send: { _ in
                calls3 += 1
                if calls3 == 1 {
                    return .success("""
                    Section: \(a.id.uuidString)
                    Lyrics:
                    海を渡る
                    Notes:
                    第二拍轻声换气，尾音渐弱
                    """)
                }
                return .success("""
                Section: \(a.id.uuidString)
                Lyrics:
                海を渡る
                Translation:
                渡过海面
                Notes:
                改成强拍高声收尾
                Ruby:
                海｜うみ
                渡｜わた
                """)
            },
            beforeWrite: { _ in { undo3 += 1 } }
        )
        XCTAssertEqual(calls3, 2)
        XCTAssertEqual(undo3, 0)
        guard case .writeOutcome(.invalid(let issues3)) = out3 else {
            return XCTFail("Expected .invalid when passed Notes is tampered, got \(out3)")
        }
        XCTAssertTrue(issues3.contains(where: {
            $0.sectionID == a.id.uuidString && $0.field == .notes && $0.reason == .lockedFieldModified
        }))
        XCTAssertEqual(a.body, "雨")
        XCTAssertEqual(a.notes, "")

        let sharedLyrics = "Section: \(a.id.uuidString)\nLyrics:\n海を渡る"
        let repairedReply = """
        \(sharedLyrics)
        Translation:
        渡过海面
        Notes:
        第二拍轻声换气
        Ruby:
        海｜うみ
        渡｜わた
        """

        func runNotesRepair(firstReply: String) async -> (
            outcome: ImagineExecutionResult, calls: Int, undoCommits: Int
        ) {
            let (composed, request) = makeSession()
            var calls = 0
            var undoCommits = 0
            let outcome = await ImagineExecutionCoordinator.run(
                composed: composed, writeRequest: request, context: ctx, isStillActive: { true },
                send: { _ in
                    calls += 1
                    return .success(calls == 1 ? firstReply : repairedReply)
                },
                beforeWrite: { _ in { undoCommits += 1 } }
            )
            return (outcome, calls, undoCommits)
        }

        // 只有首轮自身能判定错栏时，第二轮才可改写 Notes。
        let locked = await runNotesRepair(firstReply: "\(sharedLyrics)\nNotes:\n渡过海面")
        XCTAssertEqual(locked.calls, 2)
        XCTAssertEqual(locked.undoCommits, 0)
        guard case .writeOutcome(.invalid(let lockedIssues)) = locked.outcome else {
            return XCTFail("Expected .invalid when repair copies locked Notes into Translation, got \(locked.outcome)")
        }
        XCTAssertTrue(lockedIssues.contains {
            $0.sectionID == a.id.uuidString && $0.field == .notes && $0.reason == .lockedFieldModified
        })
        XCTAssertEqual(a.body, "雨")
        XCTAssertEqual(a.translation, "旧译")
        XCTAssertEqual(a.notes, "")

        let misplaced = await runNotesRepair(
            firstReply: "\(sharedLyrics)\nTranslation:\n渡过海面\nNotes:\n渡过海面"
        )
        XCTAssertEqual(misplaced.outcome, .writeOutcome(.applied))
        XCTAssertEqual(misplaced.calls, 2)
        XCTAssertEqual(misplaced.undoCommits, 1)
        XCTAssertEqual(a.body, "海を渡る")
        XCTAssertEqual(a.translation, "渡过海面")
        XCTAssertEqual(a.notes, "第二拍轻声换气")
    }

    @MainActor
    func testRepairLockProtectsMultiSectionReversedNonTargetAndAllowsMissingFirstLyrics() async throws {
        let (dir, container) = try makeDiskContainer()
        defer { try? FileManager.default.removeItem(at: dir) }
        let ctx = ModelContext(container)
        let song = Song(title: "多段修复锁", languages: ["ja"], beat: "4/4")
        ctx.insert(song)
        let a = SongSection(order: 0, typeName: "Verse", body: "雨")
        a.translation = "旧译"
        let b = SongSection(order: 1, typeName: "Chorus", body: "星")
        b.translation = "旧星"
        for s in [a, b] { s.song = song; song.sections.append(s) }
        try ctx.save()

        func makeWholeSession(keepFormat: Bool = true) -> (ImagineComposeResult, ImagineWriteRequest) {
            let doc = ImagineModelWriter.capture(song)
            let composed = ImagineWorkflow.compose(
                action: .create, scope: .song, document: doc,
                targetLanguage: "", userPrompt: "重写全曲两段",
                keepCurrentFormat: keepFormat, interfaceLanguage: .simplifiedChinese
            )!
            let req = ImagineWriteRequest(
                songID: song.id, baseline: doc, action: .create, scope: .song,
                keepCurrentFormat: keepFormat, userPrompt: "重写全曲两段",
                interfaceLanguage: .simplifiedChinese, requirements: composed.requirements
            )
            return (composed, req)
        }

        let firstWholeReply = """
        Section: \(a.id.uuidString)
        Lyrics:
        橋の灯が揺れる
        Translation:
        桥上的灯摇晃
        Notes:
        主歌克制独唱，第二拍换气
        Ruby:
        橋｜はし
        灯｜ひ
        揺｜ゆ
        Section: \(b.id.uuidString)
        Lyrics:
        海を渡る
        """

        // 1. 多段倒序后夹改非目标段 A 的唱词 → 拒绝，指出 A 段与 .lyrics，两段皆留原稿
        let (c1, r1) = makeWholeSession()
        var calls1 = 0
        var undo1 = 0
        let out1 = await ImagineExecutionCoordinator.run(
            composed: c1, writeRequest: r1, context: ctx, isStillActive: { true },
            send: { _ in
                calls1 += 1
                if calls1 == 1 { return .success(firstWholeReply) }
                return .success("""
                Section: \(b.id.uuidString)
                Lyrics:
                海を渡る
                Translation:
                渡过海面
                Notes:
                副歌展开声场
                Ruby:
                海｜うみ
                渡｜わた
                Section: \(a.id.uuidString)
                Lyrics:
                風を待つ
                Translation:
                等待风起
                Notes:
                主歌克制独唱，第二拍换气
                Ruby:
                風｜かぜ
                待｜ま
                """)
            },
            beforeWrite: { _ in { undo1 += 1 } }
        )
        XCTAssertEqual(calls1, 2)
        XCTAssertEqual(undo1, 0)
        guard case .writeOutcome(.invalid(let issues1)) = out1 else {
            return XCTFail("Expected .invalid when reversed repair tampers non-target section A, got \(out1)")
        }
        XCTAssertTrue(issues1.contains(where: {
            $0.sectionID == a.id.uuidString && $0.field == .lyrics && $0.reason == .lockedFieldModified
        }))
        XCTAssertEqual(a.body, "雨")
        XCTAssertEqual(b.body, "星")

        // 2. 多段倒序后夹改非目标段 A 的合格 Ruby → 拒绝，指出 A 段与 .ruby，两段皆留原稿
        let (c2, r2) = makeWholeSession()
        var calls2 = 0
        var undo2 = 0
        let out2 = await ImagineExecutionCoordinator.run(
            composed: c2, writeRequest: r2, context: ctx, isStillActive: { true },
            send: { _ in
                calls2 += 1
                if calls2 == 1 { return .success(firstWholeReply) }
                return .success("""
                Section: \(b.id.uuidString)
                Lyrics:
                海を渡る
                Translation:
                渡过海面
                Notes:
                副歌展开声场
                Ruby:
                海｜うみ
                渡｜わた
                Section: \(a.id.uuidString)
                Lyrics:
                橋の灯が揺れる
                Translation:
                桥上的灯摇晃
                Notes:
                主歌克制独唱，第二拍换气
                Ruby:
                橋｜はし
                灯｜あかり
                揺｜ゆ
                """)
            },
            beforeWrite: { _ in { undo2 += 1 } }
        )
        XCTAssertEqual(calls2, 2)
        XCTAssertEqual(undo2, 0)
        guard case .writeOutcome(.invalid(let issues2)) = out2 else {
            return XCTFail("Expected .invalid when non-target section A Ruby is tampered, got \(out2)")
        }
        XCTAssertTrue(issues2.contains(where: {
            $0.sectionID == a.id.uuidString && $0.field == .ruby && $0.reason == .lockedFieldModified
        }))
        XCTAssertEqual(a.body, "雨")
        XCTAssertEqual(b.body, "星")

        // 3. 首轮本来缺词（空 Lyrics 报 emptyField）→ 不把基线旧词「雨」误锁成首轮定稿，二轮补写新词可提交一次
        let docForMissing = ImagineModelWriter.capture(song)
        let composedMissing = ImagineWorkflow.compose(
            action: .create, scope: .section(a.id.uuidString), document: docForMissing,
            targetLanguage: "", userPrompt: "改写主歌", interfaceLanguage: .simplifiedChinese
        )!
        let reqMissing = ImagineWriteRequest(
            songID: song.id, baseline: docForMissing, action: .create, scope: .section(a.id.uuidString),
            keepCurrentFormat: true, userPrompt: "改写主歌",
            interfaceLanguage: .simplifiedChinese, requirements: composedMissing.requirements
        )
        var callsMissing = 0
        var undoMissing = 0
        var missingRepairPrompt = ""
        let outMissing = await ImagineExecutionCoordinator.run(
            composed: composedMissing, writeRequest: reqMissing, context: ctx, isStillActive: { true },
            send: { payload in
                callsMissing += 1
                if callsMissing == 1 {
                    return .success("Section: \(a.id.uuidString)\nLyrics:\n\nNotes:\n轻声进入")
                }
                missingRepairPrompt = payload.user
                return .success("""
                Section: \(a.id.uuidString)
                Lyrics:
                夜を行く
                Translation:
                穿行夜色
                Notes:
                低声推进
                Ruby:
                夜｜よる
                行｜い
                """)
            },
            beforeWrite: { _ in { undoMissing += 1 } }
        )
        XCTAssertFalse(missingRepairPrompt.contains("请保留以下已定稿的唱词不变"), "baseline old lyrics must not be locked as finalized draft")
        XCTAssertEqual(outMissing, .writeOutcome(.applied))
        XCTAssertEqual(callsMissing, 2)
        XCTAssertEqual(undoMissing, 1)
        XCTAssertEqual(a.body, "夜を行く")

        // 4. 修复等待期间发生基线漂移（二轮在途时本地手改）→ 返回 .stale，保留最新手改，撤销为 0
        let (cDrift, rDrift) = makeWholeSession()
        var callsDrift = 0
        var undoDrift = 0
        let outDrift = await ImagineExecutionCoordinator.run(
            composed: cDrift, writeRequest: rDrift, context: ctx, isStillActive: { true },
            send: { _ in
                callsDrift += 1
                if callsDrift == 1 { return .success(firstWholeReply) }
                // 模拟用户在修复请求在途时手动修改了副歌
                b.body = "用户本地新改的副歌"
                return .success("""
                Section: \(b.id.uuidString)
                Lyrics:
                海を渡る
                Translation:
                渡过海面
                Notes:
                副歌展开声场
                Ruby:
                海｜うみ
                渡｜わた
                Section: \(a.id.uuidString)
                Lyrics:
                橋の灯が揺れる
                Translation:
                桥上的灯摇晃
                Notes:
                主歌克制独唱，第二拍换气
                Ruby:
                橋｜はし
                灯｜ひ
                揺｜ゆ
                """)
            },
            beforeWrite: { _ in { undoDrift += 1 } }
        )
        XCTAssertEqual(callsDrift, 2)
        XCTAssertEqual(undoDrift, 0)
        XCTAssertEqual(outDrift, .writeOutcome(.stale))
        XCTAssertEqual(b.body, "用户本地新改的副歌")

        // 5. 多段倒序合法补齐 → 成功提交一次，独立重开读盘按段 ID 精准写入
        let (cValid, rValid) = makeWholeSession()
        var callsValid = 0
        var undoValid = 0
        let outValid = await ImagineExecutionCoordinator.run(
            composed: cValid, writeRequest: rValid, context: ctx, isStillActive: { true },
            send: { _ in
                callsValid += 1
                if callsValid == 1 { return .success(firstWholeReply) }
                return .success("""
                Section: \(b.id.uuidString)
                Lyrics:
                海を渡る
                Translation:
                渡过海面
                Notes:
                副歌展开声场
                Ruby:
                海｜うみ
                渡｜わた
                Section: \(a.id.uuidString)
                Lyrics:
                橋の灯が揺れる
                Translation:
                桥上的灯摇晃
                Notes:
                主歌克制独唱，第二拍换气
                Ruby:
                橋｜はし
                灯｜ひ
                揺｜ゆ
                """)
            },
            beforeWrite: { _ in { undoValid += 1 } }
        )
        XCTAssertEqual(outValid, .writeOutcome(.applied))
        XCTAssertEqual(callsValid, 2)
        XCTAssertEqual(undoValid, 1)

        // 6. 允许变更结构（keepCurrentFormat: false）下，二轮偷换首轮新段唱词同样被拦截
        let (cUnstruct, rUnstruct) = makeWholeSession(keepFormat: false)
        var callsUnstruct = 0
        var undoUnstruct = 0
        let outUnstruct = await ImagineExecutionCoordinator.run(
            composed: cUnstruct, writeRequest: rUnstruct, context: ctx, isStillActive: { true },
            send: { _ in
                callsUnstruct += 1
                if callsUnstruct == 1 {
                    return .success("Section: 1\nMarker: [Bridge]\nLyrics:\n風を待つ")
                }
                return .success("Section: 1\nMarker: [Bridge]\nLyrics:\n月を見る\nTranslation:\n望见明月\nNotes:\n桥段收束\nRuby:\n月｜つき\n見｜み")
            },
            beforeWrite: { _ in { undoUnstruct += 1 } }
        )
        XCTAssertEqual(callsUnstruct, 2)
        XCTAssertEqual(undoUnstruct, 0)
        guard case .writeOutcome(.invalid(let issuesUnstruct)) = outUnstruct else {
            return XCTFail("Expected .invalid when unstructured repair swaps lyrics, got \(outUnstruct)")
        }
        XCTAssertTrue(issuesUnstruct.contains(where: {
            $0.sectionID == "1" && $0.field == .lyrics && $0.reason == .lockedFieldModified
        }))
        XCTAssertEqual(song.orderedSections.count, 2)
    }
}
