import AppKit
import SwiftUI
import SwiftData
import Foundation

// Compiled only by scripts/profile_animations.py, alongside temporary source instrumentation.
enum ProbeMetrics {
    static let command = Notification.Name("isolated.animation.probe")
    static var songIDs: [UUID] = []
    static var songIndex = 0
    static var sections: [UUID: [UUID]] = [:]
    static var fits = 0, ensures = 0, updates = 0
    static var audioPreparations = 0
    static var credentialReads = 0
    static var panelViews: [String: NSView] = [:]
    static var hiddenRows: [UUID: Bool] = [:]
    static var actionStates: [UUID: (enabled: Bool, side: Int)] = [:]
    static var ideas: [UUID: UUID] = [:]
    static var requestedSection: UUID?
    static var liftedSong: UUID?
    static var librarySelection: UUID?
    static var songGhost: CGRect?
    static var songDropIndicator: CGRect?
    static var gaps: [Double] = []
    static var lastTick = 0.0
    static var markers: [String: CGRect] = [:]
    static var bodies: [String: Int] = [:]
    static var actions: [[String: Any]] = []
    static var segmentGaps: [Double] = []
    static var segmentCounters: [Int] = []
    static var segmentBodies: [String: Int] = [:]
    static var segmentName = ""
    static func body(_ name: String) { bodies[name, default: 0] += 1 }
    static func recordActions(_ id: UUID, enabled: Bool, side: Int) {
        actionStates[id] = (enabled, side)
    }
    static func begin(_ name: String) {
        segmentName = name; segmentGaps = []
        segmentCounters = [fits, ensures, updates]; segmentBodies = bodies
    }
    static func end() {
        guard !segmentName.isEmpty else { return }
        let sorted = segmentGaps.sorted()
        actions.append(["action": segmentName, "fits": fits - segmentCounters[0],
            "ensures": ensures - segmentCounters[1], "updates": updates - segmentCounters[2],
            "heartbeatP95ms": sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.95))],
            "heartbeatMaxMs": sorted.last ?? 0,
            "bodies": bodies.mapValues { $0 }.reduce(into: [String: Int]()) { result, pair in
                result[pair.key] = pair.value - (segmentBodies[pair.key] ?? 0)
            }])
        segmentName = ""
    }
    static func reset() {
        fits = 0; ensures = 0; updates = 0; gaps = []
        audioPreparations = 0
        bodies = [:]; actions = []; segmentName = ""
        lastTick = ProcessInfo.processInfo.systemUptime
    }
    static func send(_ command: String) {
        NotificationCenter.default.post(name: self.command, object: command)
    }
}

enum ProbeDefaults {
    static let suite = "com.simplemelody.animation-probe." + UUID().uuidString
    static let settings = UserDefaults(suiteName: suite)!
}

// The script selects the same observation wrapper as the actual App entry.
struct ProbeSettingsRoot: View {
    @ObservedObject private var settings = AppSettings.shared
    var body: some View {
        let _ = ProbeMetrics.body("appRoot")
        ContentView().appTypography(CGFloat(settings.fontScale))
    }
}

struct ProbeMarker: View {
    let key: String
    let column: String
    var body: some View {
        GeometryReader { geometry in
            let frame = geometry.frame(in: .named("probe." + column))
            Color.clear
                .onAppear { ProbeMetrics.markers[key] = frame }
                .onChange(of: frame) { _, value in ProbeMetrics.markers[key] = value }
        }
        .allowsHitTesting(false)
    }
}

/// Native view coordinates include the panel transition's placement.
struct ProbePanelMarker: NSViewRepresentable {
    let key: String
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        ProbeMetrics.panelViews[key] = view
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}

@main
enum AnimationProbe {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let schema = Schema([Song.self, SongSection.self, SongIdea.self, PronunciationAnnotation.self, SongFolder.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let context = container.mainContext
        let dragProbe = CommandLine.arguments.firstIndex(of: "--editor-drag")
        let caretProbe = CommandLine.arguments.contains("--check-caret")
        let libraryProbe = CommandLine.arguments.firstIndex(of: "--library-drag")
        var sampleSongs: [Song] = []
        for songIndex in 0..<(libraryProbe == nil ? 3 : 5) {
            if caretProbe, songIndex == 0 {
                let sample = Song(title: "Legacy caret fixture", languages: ["ja"])
                let section = SongSection(order: 0, typeName: "Outro", body: "恶鬼",
                                          notes: "Legacy note", translation: "Legacy translation")
                section.song = sample
                sample.sections = [section]
                let legacy = SongExporter.exportLegacyFullText(sample).replacingOccurrences(of: "\n", with: "\r\n")
                let imported = try SongImporter.importFromText(legacy, into: context)
                ProbeMetrics.songIDs.append(imported.id)
                ProbeMetrics.sections[imported.id] = imported.orderedSections.map(\.id)
                continue
            }
            let song = Song(title: "动画诊断 \(songIndex + 1)", artist: "测试数据", languages: ["ja"], bpm: 120)
            context.insert(song)
            ProbeMetrics.songIDs.append(song.id)
            if libraryProbe != nil {
                song.sortOrder = songIndex
                sampleSongs.append(song)
                continue
            }
            for index in 0..<8 {
                let section = SongSection(order: index, typeName: dragProbe != nil && index == 0 ? "Chorus" : "Verse",
                    body: Array(repeating: "光の中で夢を見た 星を追いかける", count: 4).joined(separator: "\n"),
                    notes: "Synthetic notes \(index).", translation: "Synthetic translation \(index).")
                section.isCollapsed = dragProbe != nil && !caretProbe && index != 0
                section.song = song; song.sections.append(section)
                for text in ["光", "夢", "星"] {
                    let range = (section.body as NSString).range(of: text)
                    let annotation = PronunciationAnnotation(rangeStart: range.location, rangeLength: range.length, original: text, phonetic: text == "光" ? "ひかり" : "ゆめ")
                    annotation.section = section; section.annotations.append(annotation)
                }
            }
            ProbeMetrics.sections[song.id] = song.orderedSections.map(\.id)
            if dragProbe != nil {
                let content = songIndex == 0 ? "短いメモ" :
                    Array(repeating: "沿着街灯走到旧车站。雨が止むまで、ここで待とう。The light is still on. 🌙", count: 4).joined(separator: "\n")
                let idea = SongIdea(order: 0, content: content)
                idea.song = song; song.ideas.append(idea)
                ProbeMetrics.ideas[song.id] = idea.id
            }
        }
        let libraryFolders = libraryProbe.map { _ in
            let folder = SongFolder(name: "排序诊断")
            let trash = SongFolder(name: "回收站", isSystem: true)
            let child = Song(title: "文件夹内曲目")
            let deleted = Song(title: "回收站内曲目")
            context.insert(folder)
            context.insert(trash)
            context.insert(child)
            context.insert(deleted)
            child.folder = folder
            deleted.folder = trash
            return (folder: folder, child: child, trash: trash, deleted: deleted)
        }
        try context.save()
        let window = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 1440, height: 860), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "Simple Melody 动画诊断（临时测试数据）"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ProbeSettingsRoot().environmentObject(ThemeManager()).modelContainer(container))
        window.orderFront(nil)
        if let libraryProbe, let libraryFolders {
            let directory = URL(fileURLWithPath: CommandLine.arguments[libraryProbe + 1], isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            window.makeKeyAndOrderFront(nil)
            verifyLibraryDrag(window: window, songs: sampleSongs, folders: libraryFolders, directory: directory)
            app.run()
            return
        }
        if let dragProbe, let song = try context.fetch(FetchDescriptor<Song>()).first(where: { $0.id == ProbeMetrics.songIDs.first }) {
            let directory = URL(fileURLWithPath: CommandLine.arguments[dragProbe + 1], isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            window.makeKeyAndOrderFront(nil)
            if caretProbe {
                verifyEditorCaret(window: window, song: song, directory: directory)
            } else {
                verifySectionDrag(window: window, song: song, directory: directory, bottomOnly: CommandLine.arguments.contains("--scroll-bottom"))
            }
            app.run()
            return
        }
        if let argument = CommandLine.arguments.firstIndex(of: "--panels-only") {
            let directory = URL(fileURLWithPath: CommandLine.arguments[argument + 1], isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            checkPanels(window, directory: directory)
            app.run()
            return
        }
        var timer: Timer?
        var index = 0
        let actions = ["settings", "off", "settings", "off", "settings", "confirmDelete", "confirmDelete", "autoUpdate", "autoUpdate", "preview", "idea", "off", "settings", "preview", "idea", "off", "metadata", "metadata", "notes", "notes", "collapse", "collapse", "song", "song"]

        func check(_ condition: Bool, _ message: String) {
            guard condition else { print("FAIL " + message); fflush(stdout); exit(1) }
        }
        func top(_ key: String) -> CGFloat? {
            let column = String(key.prefix(while: { $0 != "." }))
            guard let frame = ProbeMetrics.markers[key], let viewport = ProbeMetrics.markers[column + ".viewport"] else {
                return nil
            }
            return frame.minY - viewport.minY
        }
        func checkFooters() {
            for column in ["editor", "preview"] {
                guard let footer = ProbeMetrics.markers[column + ".footer"],
                      let viewport = ProbeMetrics.markers[column + ".viewport"] else {
                    check(false, "missing footer " + column); return
                }
                let fits = column == "preview" ? abs(footer.height - viewport.height) < 2 :
                    footer.height > 0 && footer.height <= viewport.height + 2
                check(viewport.height > 1 && fits,
                      "\(column) footer must fit inside the scroll viewport: \(footer.height) / \(viewport.height)")
            }
        }
        func waitForLayout(_ description: @autoclosure @escaping () -> String, condition: @escaping () -> Bool, then complete: @escaping () -> Void) {
            let deadline = ProcessInfo.processInfo.systemUptime + 4
            var stable = 0
            func poll() {
                window.contentView?.layoutSubtreeIfNeeded()
                stable = condition() ? stable + 1 : 0
                if stable >= 2 { complete(); return }
                if ProcessInfo.processInfo.systemUptime >= deadline { check(false, description()) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { poll() }
            }
            poll()
        }
        // Correctness runs after measurement, so marker checks and resizing do not affect timings.
        func checkLastSection(_ result: [String: Any], resized: Bool = false) {
            let ids = ProbeMetrics.sections[ProbeMetrics.songIDs[ProbeMetrics.songIndex]]!
            ProbeMetrics.send("first")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                checkFooters()
                let editorKey = "editor." + ids.last!.uuidString
                let previewKey = "preview." + ids.last!.uuidString
                ProbeMetrics.send("last")
                check(ProbeMetrics.requestedSection == ids.last,
                      "last-section command must target the selected song: \(String(describing: ProbeMetrics.requestedSection)) / \(ids.last!)")
                waitForLayout("last section did not scroll into view: editor=\(String(describing: ProbeMetrics.markers[editorKey])), viewport=\(String(describing: ProbeMetrics.markers["editor.viewport"])), previewTop=\(String(describing: top(previewKey))), resized=\(resized)", condition: {
                    guard let editor = ProbeMetrics.markers[editorKey],
                          let viewport = ProbeMetrics.markers["editor.viewport"] else { return false }
                    return editor.minY >= viewport.minY - 2 && editor.midY < viewport.maxY &&
                        abs(top(previewKey) ?? .infinity) < 2
                }) {
                    if !resized {
                        window.setContentSize(NSSize(width: 1440, height: 660))
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { checkLastSection(result, resized: true) }
                    } else {
                        var final = result
                        final["scrollChecks"] = "passed at 860 and 660 point window heights"
                        print(String(data: try! JSONSerialization.data(withJSONObject: final, options: [.sortedKeys]), encoding: .utf8)!)
                        window.close(); ProbeDefaults.settings.removePersistentDomain(forName: ProbeDefaults.suite)
                        fflush(stdout); exit(0)
                    }
                }
            }
        }
        func step() {
            ProbeMetrics.end()
            if index == 0 {
                ProbeMetrics.reset()
                timer = Timer(timeInterval: 1.0 / 120.0, repeats: true) { _ in
                    let now = ProcessInfo.processInfo.systemUptime
                    let gap = (now - ProbeMetrics.lastTick) * 1000
                    ProbeMetrics.gaps.append(gap)
                    ProbeMetrics.segmentGaps.append(gap)
                    ProbeMetrics.lastTick = now
                }
                RunLoop.main.add(timer!, forMode: .common)
            }
            if index < actions.count {
                let action = actions[index]
                ProbeMetrics.begin(action)
                if action == "confirmDelete" {
                    // Same preference setter as the native target/action. performClick has an
                    // AppKit highlight delay and would count its synthetic pause as app work.
                    AppSettings.shared.confirmBeforeDelete.toggle()
                } else if action == "autoUpdate" {
                    AppSettings.shared.autoCheckUpdates.toggle()
                } else { ProbeMetrics.send(action) }
                index += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { step() }
            } else {
                timer?.invalidate()
                let gaps = ProbeMetrics.gaps.sorted()
                let result: [String: Any] = ["fits": ProbeMetrics.fits, "ensures": ProbeMetrics.ensures,
                    "updates": ProbeMetrics.updates, "actions": ProbeMetrics.actions,
                    "audioPreparations": ProbeMetrics.audioPreparations,
                    "heartbeatP95ms": gaps.isEmpty ? 0 : gaps[min(gaps.count - 1, Int(Double(gaps.count) * 0.95))],
                    "heartbeatMaxMs": gaps.last ?? 0]
                let switches = ProbeMetrics.actions.filter { ($0["action"] as? String) == "song" }
                print("SWITCHES " + String(data: try! JSONSerialization.data(withJSONObject: switches), encoding: .utf8)!)
                fflush(stdout)
                ProbeMetrics.send("preview")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { checkLastSection(result) }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { step() }
        app.run()
    }

    @MainActor private static func verifyEditorCaret(window: NSWindow, song: Song, directory: URL) {
        func editor(in root: NSView, text: String) -> PassthroughTextView? {
            if let view = root as? PassthroughTextView, view.string == text, !view.isHiddenOrHasHiddenAncestor { return view }
            return root.subviews.lazy.compactMap { editor(in: $0, text: text) }.first
        }
        func click(_ point: CGPoint, in target: NSWindow? = nil) {
            for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
                let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: (target ?? window).windowNumber, context: nil,
                    eventNumber: 1, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!
                NSApp.postEvent(event, atStart: false)
            }
        }
        func wait(_ milliseconds: Int) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }
        func check(_ condition: @autoclosure () -> Bool, _ message: String) {
            guard condition() else { print("FAIL " + message); fflush(stdout); exit(1) }
        }
        func indicators(in root: NSView) -> [NSTextInsertionIndicator] {
            if let indicator = root as? NSTextInsertionIndicator { return [indicator] }
            return root.subviews.flatMap { indicators(in: $0) }
        }
        func inspectCaret(_ view: PassthroughTextView, _ label: String) -> NSTextInsertionIndicator {
            check(window.firstResponder === view, label + " has keyboard focus")
            let visible = indicators(in: view.enclosingScrollView ?? view).filter {
                !$0.isHiddenOrHasHiddenAncestor && $0.displayMode != .hidden
            }
            check(visible.count == 1, label + " must display exactly one insertion indicator, found \(visible.count)")
            let indicator = visible[0]
            let caret = view.convert(indicator.bounds, from: indicator)
            let systemRect = view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil)
            let boundary = view.convert(window.convertFromScreen(systemRect), from: nil)
            check(abs(caret.midX - boundary.minX) <= 0.6,
                  "\(label) caret center \(caret.midX) does not match the insertion boundary \(boundary.minX)")
            check(view.visibleRect.intersection(caret).height > 5, label + " caret is in the viewport")
            check(indicator.displayMode == .automatic, label + " uses system blink timing")
            check(indicator.color == NSColor.textInsertionPointColor, label + " uses the native text field caret color")
            return indicator
        }
        func save(_ view: PassthroughTextView, around indicator: NSTextInsertionIndicator, _ name: String) {
            let caret = view.convert(indicator.bounds, from: indicator)
            let area = NSRect(x: view.bounds.minX, y: max(0, caret.minY - 20), width: 130, height: 65)
            guard let bitmap = view.bitmapImageRepForCachingDisplay(in: area) else { return }
            view.displayIfNeeded()
            view.cacheDisplay(in: area, to: bitmap)
            try? bitmap.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent(name + ".png"))
        }
        Task { @MainActor in
            window.appearance = NSAppearance(named: .aqua)
            NSApp.activate()
            await wait(1300)
            let section = song.orderedSections[0]
            let host = window.contentView!
            check(section.body == "恶鬼" && section.annotations.isEmpty, "legacy CRLF import preserves the unannotated lyric")
            var results: [String: Bool] = [:]
            guard let trigger = ProbeMetrics.panelViews["meterTrigger"], trigger.window === window else {
                check(false, "metronome trigger mounted"); return
            }
            let center = trigger.convert(CGPoint(x: trigger.bounds.midX, y: trigger.bounds.midY), to: nil)
            let originalTempo = song.bpm
            window.makeFirstResponder(nil)
            click(center)
            await wait(550)
            guard let tempo = ProbeMetrics.panelViews["tempoField"], let panel = tempo.window, panel.isVisible else {
                check(false, "metronome opened"); return
            }
            check(!(panel.firstResponder is NSTextView), "opening does not select the BPM")
            click(tempo.convert(CGPoint(x: tempo.bounds.midX, y: tempo.bounds.midY), to: nil), in: panel)
            await wait(220)
            guard let field = panel.firstResponder as? NSTextView else {
                check(false, "clicking BPM enters text editing"); return
            }
            field.insertText("108", replacementRange: NSRange(location: 0, length: field.string.utf16.count))
            await wait(150)
            check(field.string == "108", "manual BPM input")
            click(center)
            await wait(550)
            check(!panel.isVisible && !(window.firstResponder is NSTextView), "closing does not select the song title")
            check(song.bpm == originalTempo, "closing discards an unsaved tempo")
            results["metronomeFocus"] = true
            for (field, value) in [("lyrics", section.body), ("notes", section.notes), ("translation", section.translation)] {
                if field != "lyrics" {
                    ProbeMetrics.send(field)
                    await wait(380)
                }
                guard let view = editor(in: host, text: value) else { check(false, field + " editor mounted"); return }
                let visible = view.visibleRect
                check(!visible.isEmpty, field + " editor visible")
                click(view.convert(CGPoint(x: visible.midX, y: visible.midY), to: nil))
                await wait(220)
                check(view.selectedRange() == NSRange(location: value.utf16.count, length: 0), field + " clicked at the end")
                let indicator = inspectCaret(view, field + " end")
                if field == "lyrics" {
                    save(view, around: indicator, "legacy-light")
                    await wait(1800)
                    check(inspectCaret(view, "lyrics after pause") === indicator, "one stable indicator instance after a pause")
                    window.appearance = NSAppearance(named: .darkAqua)
                    await wait(250)
                    let dark = inspectCaret(view, "lyrics in dark mode")
                    save(view, around: dark, "legacy-dark")
                    window.appearance = NSAppearance(named: .aqua)
                    await wait(250)
                    let scroll = view.enclosingScrollView!
                    window.makeFirstResponder(nil)
                    scroll.documentView = nil
                    await wait(100)
                    scroll.documentView = view
                    let target = view.visibleRect
                    click(view.convert(CGPoint(x: target.midX, y: target.midY), to: nil))
                    await wait(180)
                    check(view.delegate != nil && view.onSelectedRange != nil, "remount preserves the edit coordinator")
                    _ = inspectCaret(view, "remounted lyrics")
                    let panel = NSPanel(contentRect: NSRect(x: 40, y: 80, width: 160, height: 80),
                                        styleMask: [.titled], backing: .buffered, defer: false)
                    panel.makeKeyAndOrderFront(nil)
                    await wait(120)
                    check(indicator.displayMode == .hidden, "inactive window hides the caret")
                    panel.orderOut(nil)
                    window.makeKeyAndOrderFront(nil)
                    await wait(180)
                    _ = inspectCaret(view, "reactivated lyrics")
                    for offset in [0, 1, 2] {
                        view.setSelectedRange(NSRange(location: offset, length: 0))
                        await wait(60)
                        _ = inspectCaret(view, "lyrics offset \(offset)")
                    }
                    let reading = PronunciationAnnotation(rangeStart: 1, rangeLength: 1, original: "鬼", phonetic: "おに")
                    reading.section = section
                    section.annotations.append(reading)
                    await wait(350)
                    let ruby = inspectCaret(view, "end with ruby")
                    let box = view.convert(ruby.bounds, from: ruby)
                    let lineY = view.textContainerOrigin.y
                    check(box.minY > lineY + 5 && box.height < 27, "caret stays in the lyrics below the reading")
                    save(view, around: ruby, "ruby")
                    view.setSelectedRange(NSRange(location: 0, length: 2))
                    await wait(70)
                    check(ruby.displayMode == .hidden, "text selection hides the insertion line")
                    view.setSelectedRange(NSRange(location: 2, length: 0))
                    await wait(70)
                }
                let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                    characters: "x", charactersIgnoringModifiers: "x", isARepeat: false, keyCode: 7)!
                NSApp.postEvent(key, atStart: false)
                await wait(260)
                check(view.string.utf16.count == value.utf16.count + 1, field + " accepts typing")
                _ = inspectCaret(view, field + " after typing")
                if field == "lyrics" {
                    check(section.body == view.string, "remounted editor still writes the lyric binding")
                    for ending in ["\n", "\r", "\u{2028}", "\u{2029}"] {
                        let text = "恶鬼" + ending
                        view.string = text
                        view.setSelectedRange(NSRange(location: text.utf16.count, length: 0))
                        await wait(80)
                        let afterBreak = inspectCaret(view, "trailing line break " + ending.debugDescription)
                        let caret = view.convert(afterBreak.bounds, from: afterBreak)
                        check(caret.minY > view.textContainerOrigin.y + 8, "line break moves the caret onto the next line")
                    }
                    view.string = "恶鬼🌙"
                    view.setSelectedRange(NSRange(location: view.string.utf16.count, length: 0))
                    await wait(90)
                    _ = inspectCaret(view, "after an emoji grapheme")
                    view.setMarkedText("あ", selectedRange: NSRange(location: 1, length: 0),
                                       replacementRange: NSRange(location: NSNotFound, length: 0))
                    await wait(120)
                    check(view.hasMarkedText(), "the input method retains its composition range")
                    _ = inspectCaret(view, "during marked text")
                    view.unmarkText()
                    view.string = ""
                    view.setSelectedRange(NSRange(location: 0, length: 0))
                    await wait(90)
                    _ = inspectCaret(view, "empty lyrics")
                    window.makeFirstResponder(nil)
                    await wait(90)
                    check(indicator.displayMode == .hidden, "resigning focus hides the caret")
                }
                results[field] = true
            }
            let root = ProbeMetrics.panelViews["dragViewport"]!
            let bounds = root.convert(root.bounds, to: nil)
            click(CGPoint(x: bounds.minX + 8, y: bounds.midY))
            await wait(280)
            check(!(window.firstResponder is PassthroughTextView), "clicking the blank editor gutter clears focus")
            ProbeMetrics.send("song")
            await wait(700)
            ProbeMetrics.send("notes")
            await wait(400)
            guard let notes = editor(in: host, text: "Synthetic notes 0.") else {
                check(false, "note editor mounted after switching songs"); return
            }
            let box = notes.visibleRect
            click(notes.convert(CGPoint(x: box.midX, y: box.midY), to: nil))
            await wait(280)
            _ = inspectCaret(notes, "note after song switch")
            ProbeMetrics.send("focusFirst")
            await wait(480)
            guard let body = window.firstResponder as? PassthroughTextView, body !== notes,
                  body.string.contains("光の中で夢を見た") else {
                check(false, "preview jump focuses the requested lyric"); return
            }
            _ = inspectCaret(body, "preview jump")
            click(notes.convert(CGPoint(x: box.midX, y: box.midY), to: nil))
            await wait(240)
            _ = inspectCaret(notes, "consumed jump does not steal note focus")
            let result: [String: Any] = ["fields": results, "songSwitch": "passed", "previewFocus": "passed", "legacyCRLF": "passed", "idleMilliseconds": 1800,
                                         "remount": "passed", "windowFocus": "passed", "caretMode": "automatic",
                                         "themes": ["light", "dark"], "ruby": "passed", "lineBreaks": "LF, CR, U+2028, U+2029",
                                         "emoji": "passed", "markedText": "passed", "emptyText": "passed", "blankClick": "passed"]
            print(String(data: try JSONSerialization.data(withJSONObject: result), encoding: .utf8)!)
            window.close()
            ProbeDefaults.settings.removePersistentDomain(forName: ProbeDefaults.suite)
            fflush(stdout); exit(0)
        }
    }

    @MainActor private static func verifyLibraryDrag(
        window: NSWindow, songs: [Song], folders: (folder: SongFolder, child: Song, trash: SongFolder, deleted: Song), directory: URL
    ) {
        let folder = folders.folder
        let first = songs[0].id
        let target = songs[2].id
        let below = songs[3].id
        let initial = songs.map(\.id)
        func order() -> [UUID] {
            songs.filter { $0.folder == nil }.sorted { $0.sortOrder < $1.sortOrder }.map(\.id)
        }
        func row(_ id: UUID, prefix: String = "library.") -> CGRect? {
            guard let view = ProbeMetrics.panelViews[prefix + id.uuidString], view.window === window else { return nil }
            return view.convert(view.bounds, to: nil)
        }
        func tableRow(_ id: UUID) -> NSTableRowView? {
            var ancestor = ProbeMetrics.panelViews["library." + id.uuidString]
            while let view = ancestor {
                if let row = view as? NSTableRowView { return row }
                ancestor = view.superview
            }
            return nil
        }
        func check(_ condition: @autoclosure () -> Bool, _ message: String) {
            guard condition() else { print("FAIL " + message); fflush(stdout); exit(1) }
        }
        func send(_ type: NSEvent.EventType, _ point: CGPoint) {
            let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                eventNumber: 1, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!
            NSApp.postEvent(event, atStart: false)
        }
        func key(_ code: UInt16, modifiers: NSEvent.ModifierFlags = [], characters: String) {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
            NSApp.postEvent(event, atStart: false)
        }
        func wait(_ milliseconds: Int) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }
        func click(_ point: CGPoint) async {
            send(.leftMouseDown, point)
            send(.leftMouseUp, point)
            await wait(350)
        }

        Task { @MainActor in
            await wait(1200)
            guard let source = row(first), let upper = row(target), let lower = row(below) else {
                check(false, "the source and target song rows are mounted"); return
            }
            let start = CGPoint(x: source.minX + 8, y: source.midY)
            let noMoveRelease = CGPoint(x: start.x + 46, y: start.y - 8)
            send(.leftMouseDown, start)
            send(.leftMouseDragged, noMoveRelease)
            await wait(160)
            guard let draggedX = row(first, prefix: "libraryMotion.")?.minX else {
                check(false, "a short drag lifts the row"); return
            }
            check(ProbeMetrics.songDropIndicator == nil, "releasing over the source has no insertion line")
            send(.leftMouseUp, noMoveRelease)
            var returnPositions = [draggedX]
            for _ in 0..<40 {
                await wait(14)
                if let x = row(first, prefix: "libraryMotion.")?.minX { returnPositions.append(x) }
            }
            let restX = draggedX - (noMoveRelease.x - start.x)
            let returnSteps = returnPositions.filter { $0 > restX + 2 && $0 < draggedX - 2 }
            check(Set(returnSteps.map { Int($0.rounded()) }).count >= 2 && abs(returnPositions.last! - restX) < 2,
                  "the row animates back to its own slot: \(returnPositions)")
            check(order() == initial && row(first) == source, "returning the row leaves the order and original slot intact")

            let upperHalfOfGap = CGPoint(x: start.x, y: upper.minY + 2)
            let lowerHalfOfGap = CGPoint(x: start.x, y: lower.maxY - 2)
            send(.leftMouseDown, start)
            send(.leftMouseDragged, upperHalfOfGap)
            await wait(200)
            check(ProbeMetrics.liftedSong == first, "dragging the icon area lifts the whole row")
            check(abs((ProbeMetrics.songGhost?.width ?? 0) - source.width) < 1, "the floating source has the full row width")
            check(row(first) == source && row(target) == upper, "the empty source slot and neighboring rows keep their positions")
            check(order() == initial, "the library order stays unchanged during drag")
            let firstIndicator = ProbeMetrics.songDropIndicator
            check(firstIndicator?.height == 2.5, "an insertion line is visible")
            send(.leftMouseDragged, lowerHalfOfGap)
            await wait(140)
            check(ProbeMetrics.songDropIndicator == firstIndicator, "both sides of the same gap use the same line")
            let host = window.contentView!
            if let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: bitmap)
                try bitmap.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("drag-between-songs.png"))
            }
            send(.leftMouseUp, lowerHalfOfGap)
            var movingPositions = [upper.minY]
            for _ in 0..<38 {
                await wait(14)
                if let position = (row(target, prefix: "libraryMotion.") ?? row(target))?.minY { movingPositions.append(position) }
            }
            let reordered = [initial[1], target, first, below, initial[4]]
            check(order() == reordered, "release inserts at the interval shown by the line")
            check(ProbeMetrics.liftedSong == nil && ProbeMetrics.songDropIndicator == nil, "release clears the placeholder and preview")
            let endY = row(target)!.minY
            let intermediate = movingPositions.filter { $0 > min(upper.minY, endY) + 2 && $0 < max(upper.minY, endY) - 2 }
            check(Set(intermediate.map { Int($0.rounded()) }).count >= 2, "rows animate through intermediate positions after release: \(movingPositions)")

            guard let moved = row(first), let folderHeader = row(folder.id) else {
                check(false, "song and folder header are visible"); return
            }
            let movedPoint = CGPoint(x: moved.midX, y: moved.midY)
            let folderPoint = CGPoint(x: folderHeader.midX, y: folderHeader.midY)
            send(.leftMouseDown, movedPoint)
            send(.leftMouseDragged, folderPoint)
            await wait(120)
            check((ProbeMetrics.songDropIndicator?.height ?? 0) > 4, "a folder header shows a folder target")
            check(songs[0].folder == nil, "hovering over a folder does not move the song")
            key(53, characters: "\u{1B}")
            await wait(140)
            send(.leftMouseUp, folderPoint)
            await wait(80)
            check(order() == reordered && ProbeMetrics.liftedSong == nil, "Escape restores the source without changing order")

            send(.leftMouseDown, movedPoint)
            send(.leftMouseDragged, folderPoint)
            await wait(150)
            send(.leftMouseUp, folderPoint)
            await wait(550)
            check(songs[0].folder?.id == folder.id, "dropping on a folder moves the song into it")
            key(6, modifiers: .command, characters: "z")
            await wait(400)
            check(order() == reordered, "Command-Z restores the previous folder and order")
            guard let second = row(initial[1]) else {
                check(false, "another song is available to select"); return
            }
            await click(CGPoint(x: second.midX, y: second.midY))
            check(ProbeMetrics.librarySelection == initial[1], "clicking a row still selects its song")
            for (headerID, childID, startsExpanded) in [
                (folder.id, folders.child.id, true), (folders.trash.id, folders.deleted.id, false)
            ] {
                guard let label = row(headerID), let headerRow = tableRow(headerID) else {
                    check(false, "folder header exposes its normal list row"); return
                }
                let fullRow = headerRow.convert(headerRow.bounds, to: nil)
                let trailingMargin = (label.maxX + fullRow.maxX) / 2
                check(trailingMargin > label.maxX + 1, "the test point is outside the label and inside the folder row")
                await click(CGPoint(x: trailingMargin, y: label.midY))
                check(!headerRow.isSelected && ProbeMetrics.librarySelection == initial[1],
                      "the trailing edge of a folder row cannot select the folder")
                check((row(childID) != nil) == startsExpanded, "folder starts in its expected disclosure state")
                await click(CGPoint(x: label.midX, y: label.midY))
                check((row(childID) != nil) != startsExpanded && !headerRow.isSelected && ProbeMetrics.librarySelection == initial[1],
                      "clicking the folder label toggles it and retains the selected song")
                await click(CGPoint(x: label.midX, y: label.midY))
                check((row(childID) != nil) == startsExpanded && !headerRow.isSelected,
                      "clicking the label again restores its original disclosure state")
            }
            if let child = row(folders.child.id) {
                await click(CGPoint(x: child.midX, y: child.midY))
            }
            check(ProbeMetrics.librarySelection == folders.child.id, "songs inside folders are still selectable")
            let result: [String: Any] = ["libraryDrag": "passed", "rowWidth": source.width,
                                        "returnPositions": returnPositions, "dropPositions": movingPositions,
                                        "folderDrop": "passed", "escapeAndUndo": "passed", "folderDisclosures": "passed"]
            print(String(data: try JSONSerialization.data(withJSONObject: result), encoding: .utf8)!)
            window.close()
            ProbeDefaults.settings.removePersistentDomain(forName: ProbeDefaults.suite)
            fflush(stdout); exit(0)
        }
    }

    @MainActor private static func verifySectionDrag(window: NSWindow, song: Song, directory: URL, bottomOnly: Bool) {
        let initial = song.orderedSections.map(\.id)
        let first = initial[0]
        func frame(_ key: String) -> CGRect? {
            guard let view = ProbeMetrics.panelViews[key], view.window === window else { return nil }
            return view.convert(view.bounds, to: nil)
        }
        func row(_ id: UUID) -> CGRect? { frame("row." + id.uuidString) }
        func findTextEditor(in view: NSView, beginningWith prefix: String) -> PassthroughTextView? {
            if let editor = view as? PassthroughTextView, editor.string.hasPrefix(prefix) { return editor }
            return view.subviews.lazy.compactMap { findTextEditor(in: $0, beginningWith: prefix) }.first
        }
        func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
            guard condition() else { print("FAIL " + message); fflush(stdout); exit(1) }
        }
        func send(_ type: NSEvent.EventType, _ point: CGPoint) {
            let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: type == .leftMouseUp || type == .rightMouseUp ? 0 : 1)!
            NSApp.postEvent(event, atStart: false)
        }
        func key(_ code: UInt16, modifiers: NSEvent.ModifierFlags = [], characters: String) {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
            NSApp.postEvent(event, atStart: false)
        }
        func wait(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
        func capture(_ name: String) throws {
            let view = window.contentView!
            let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name + ".png"))
        }
        func sampleRow(
            _ id: UUID, dimension: @escaping @Sendable (CGRect) -> CGFloat, count: Int = 28,
            afterSample: @escaping () -> Void = {}, action: () -> Void
        ) async -> [CGFloat] {
            let marker = "movingRow." + id.uuidString
            return await withCheckedContinuation { continuation in
                var positions = [dimension(frame(marker)!)]
                var ticks = 0
                afterSample()
                // 和拖动定时器一起采样，即使 AppKit 正在跟踪鼠标事件，也能记录中间位置。
                let timer = Timer(timeInterval: 0.015, repeats: true) { timer in
                    MainActor.assumeIsolated {
                        if let rect = frame(marker) { positions.append(dimension(rect)) }
                        afterSample()
                        ticks += 1
                        if ticks == count {
                            timer.invalidate()
                            continuation.resume(returning: positions)
                        }
                    }
                }
                for mode in SectionDragMath.autoScrollTimerRunLoopModes {
                    RunLoop.main.add(timer, forMode: mode)
                }
                action()
            }
        }
        func showsMove(_ positions: [CGFloat]) -> Bool {
            guard let start = positions.first, let end = positions.last, abs(start - end) > 10 else { return false }
            let interior = positions.filter { $0 > min(start, end) + 2 && $0 < max(start, end) - 2 }
            return Set(interior.map { Int($0.rounded()) }).count > 1
        }

        Task { @MainActor in
            await wait(1300)
            guard let source = row(first),
                  let viewport = frame("dragViewport") else {
                expect(false, "editor row geometry unavailable"); return
            }
            if bottomOnly {
                guard let scroll = ProbeMetrics.panelViews["row." + first.uuidString]?.enclosingScrollView else {
                    expect(false, "native editor scroll view"); return
                }
                var footers: [CGFloat] = []
                for windowHeight: CGFloat in [860, 660] {
                    window.setContentSize(NSSize(width: 1440, height: windowHeight))
                    await wait(350)
                    let clip = scroll.contentView
                    for _ in 0..<5 {
                        let bottom = clip.constrainBoundsRect(clip.bounds.offsetBy(dx: 0, dy: clip.isFlipped ? 10_000 : -10_000))
                        clip.scroll(to: bottom.origin)
                        scroll.reflectScrolledClipView(clip)
                        await wait(100)
                    }
                    guard let last = row(initial.last!), let viewport = frame("dragViewport"),
                          let spacer = ProbeMetrics.markers["editor.footer"] else {
                        expect(false, "last row and footer at the native scroll limit"); return
                    }
                    expect(viewport.contains(CGPoint(x: last.midX, y: last.midY)), "last row is visible at the bottom")
                    expect(spacer.height > 0 && spacer.height <= min(viewport.height * 0.18, 80) + 1,
                           "the bottom spacer scales with resizing: \(spacer.height) / \(viewport.height)")
                    footers.append(spacer.height)
                }
                let result: [String: Any] = ["windowHeights": [860, 660], "editorBottomSpacers": footers]
                print(String(data: try JSONSerialization.data(withJSONObject: result), encoding: .utf8)!)
                window.close(); ProbeDefaults.settings.removePersistentDomain(forName: ProbeDefaults.suite)
                fflush(stdout); exit(0)
            }
            let origin = CGPoint(x: source.minX + 9, y: source.maxY - 25)
            let foldHeights = await sampleRow(first, dimension: { $0.height }, count: 30) {
                send(.leftMouseDown, origin)
                send(.leftMouseDragged, CGPoint(x: origin.x, y: origin.y - 18))
            }
            expect(ProbeMetrics.hiddenRows[first] == true, "source card is hidden in place")
            guard let lifted = frame("liftedCard"), let placeholder = row(first),
                  let second = row(initial[1]), let third = row(initial[2]) else {
                expect(false, "lifted section and compact placeholder are available"); return
            }
            expect(abs(lifted.width - source.width) < 1 && lifted.height < source.height - 30, "dragged card is full-width and folded")
            expect(abs(placeholder.height - lifted.height) < 1, "the empty space has only the folded height")
            expect(showsMove(foldHeights), "the placeholder animates down to the folded height: \(foldHeights)")
            let aboveGap = CGPoint(x: origin.x, y: second.minY + 2)
            let belowGap = CGPoint(x: origin.x, y: third.maxY - 2)
            expect(viewport.contains(belowGap), "the target gap must be visible")
            send(.leftMouseDragged, aboveGap)
            await wait(100)
            guard let line = frame("dropLine") else {
                expect(false, "insertion line is visible"); return
            }
            try capture("drag-expanded-source")
            send(.leftMouseDragged, belowGap)
            await wait(120)
            expect(abs((frame("dropLine")?.midY ?? .infinity) - line.midY) < 1, "both sides of the same gap share one line")
            expect(abs(line.midY - (second.minY + third.maxY) / 2) < 1, "line centers in the gap")
            expect(row(initial[1]) == second && row(initial[2]) == third, "moving the indicator creates no destination gap")
            var moved: [CGFloat] = []
            let expandHeights = await sampleRow(first, dimension: { $0.height }, count: 63, afterSample: {
                if let rect = frame("movingRow." + initial[1].uuidString) { moved.append(rect.minY) }
            }) {
                send(.leftMouseUp, belowGap)
            }
            expect(song.orderedSections.map(\.id) == [initial[1], first] + Array(initial.dropFirst(2)), "mouse-up applies the highlighted order")
            expect(ProbeMetrics.hiddenRows[first] == false && !song.orderedSections[1].isCollapsed, "expanded source returns at its destination")
            expect(abs((row(first)?.height ?? 0) - source.height) < 1, "the dropped card recovers its full height")
            expect(showsMove(expandHeights), "the dropped card animates back to full height: \(expandHeights)")
            let undone = await sampleRow(initial[1], dimension: { $0.minY }) { key(6, modifiers: .command, characters: "z") }
            await wait(220)
            expect(song.orderedSections.map(\.id) == initial, "Command-Z restores order")

            guard let clip = ProbeMetrics.panelViews["row." + first.uuidString]?.enclosingScrollView?.contentView else {
                expect(false, "native scroll viewport is available"); return
            }
            @MainActor func scrollOffset() -> CGFloat { (clip.isFlipped ? 1 : -1) * clip.bounds.minY }
            let initialOffset = scrollOffset()
            let lowerEdge = CGPoint(x: origin.x, y: viewport.minY + 5)
            send(.leftMouseDown, origin)
            send(.leftMouseDragged, lowerEdge)
            await wait(700)
            expect(scrollOffset() > initialOffset + 40, "holding near the lower edge scrolls down")
            let scrolled = scrollOffset()
            let upperEdge = CGPoint(x: origin.x, y: viewport.maxY - 5)
            send(.leftMouseDragged, upperEdge)
            await wait(960)
            expect(scrollOffset() < scrolled - 30, "holding near the upper edge scrolls up")
            key(53, characters: "\u{1b}")
            await wait(650)
            let stoppedAt = scrollOffset()
            await wait(180)
            expect(abs(scrollOffset() - stoppedAt) < 1, "cancellation stops edge scrolling")
            send(.leftMouseUp, upperEdge)
            await wait(100)
            expect(song.orderedSections.map(\.id) == initial && ProbeMetrics.hiddenRows[first] == false, "Escape restores source without reordering")
            expect(abs((row(first)?.height ?? 0) - source.height) < 1, "Escape restores the expanded source height")

            // Drop beyond the original viewport while the source card itself is offscreen.
            guard let startID = initial.dropLast(2).first(where: { id in
                guard let rect = row(id) else { return false }
                return viewport.contains(CGPoint(x: origin.x, y: rect.maxY - 25))
            }), let startRow = row(startID) else {
                expect(false, "a visible source exists for a distant drop"); return
            }
            let lastID = initial.last!
            expect((row(lastID)?.midY ?? -.infinity) < viewport.minY, "last target starts offscreen")
            send(.leftMouseDown, CGPoint(x: origin.x, y: startRow.maxY - 25))
            send(.leftMouseDragged, lowerEdge)
            await wait(100)
            expect(ProbeMetrics.hiddenRows[startID] == true, "distant drag picked up the visible source")
            var distantDrop: CGPoint?
            for _ in 0..<30 {
                await wait(100)
                if let last = row(lastID), last.midY > viewport.minY + 70 {
                    distantDrop = CGPoint(x: origin.x, y: last.midY - 3)
                    break
                }
            }
            guard let distantDrop else {
                let scroll = ProbeMetrics.panelViews["row." + startID.uuidString]?.enclosingScrollView
                print("distant drag: viewport=\(viewport), rows=\(initial.map { row($0) as Any }), start=\(startRow), clip=\(String(describing: scroll?.contentView.bounds)), document=\(String(describing: scroll?.documentView?.frame))")
                expect(false, "edge hold reveals the distant target")
                return
            }
            send(.leftMouseDragged, distantDrop)
            await wait(140)
            expect(frame("dropLine") != nil, "distant destination has a line")
            send(.leftMouseUp, distantDrop)
            await wait(850)
            expect(song.orderedSections.map(\.id) == initial.filter { $0 != startID } + [startID], "one drag can reorder beyond the original viewport")
            key(6, modifiers: .command, characters: "z")
            await wait(550)
            expect(song.orderedSections.map(\.id) == initial, "undo restores a distant reorder")

            ProbeMetrics.send("idea")
            await wait(550)
            ProbeMetrics.send("first")
            await wait(520)
            guard let sourceRow = row(first), let viewport = frame("dragViewport"),
                  let shortIdea = frame("ideaEditor." + ProbeMetrics.ideas[song.id]!.uuidString),
                  let footer = ProbeMetrics.markers["editor.footer"] else {
                expect(false, "editor footer and idea editor geometry"); return
            }
            expect(footer.height > 0 && footer.height <= min(viewport.height * 0.18, 80) + 1,
                   "editor has a capped bottom spacer: \(footer.height) / \(viewport.height)")
            let revealPoint = CGPoint(x: sourceRow.midX, y: min(sourceRow.midY, viewport.maxY - 15))
            let revealedPoint = revealPoint.applying(CGAffineTransform(translationX: 90, y: 0))
            expect(ProbeMetrics.actionStates[first]?.side == 0, "covered actions are hidden")
            send(.rightMouseDown, revealPoint)
            send(.rightMouseDragged, revealedPoint)
            send(.rightMouseUp, revealedPoint)
            await wait(420)
            expect(ProbeMetrics.actionStates[first]?.side == 1, "right swipe reveals Imagine")

            let previousSong = "songEditor." + song.id.uuidString
            let nextSongID = ProbeMetrics.songIDs[1]
            let nextSong = "songEditor." + nextSongID.uuidString
            let incomingFirst = ProbeMetrics.sections[nextSongID]!.first!
            let incomingIdea = "ideaEditor." + ProbeMetrics.ideas[nextSongID]!.uuidString
            guard let initialEditor = frame(previousSong) else {
                expect(false, "song editor transition marker"); return
            }
            ProbeMetrics.send("song")
            var entering: [CGRect] = []
            var leaving: [CGRect] = []
            var ideaHeights: [CGFloat] = []
            for index in 0..<36 {
                await wait(12)
                if let rect = frame(previousSong) {
                    leaving.append(rect)
                    expect(ProbeMetrics.actionStates[first]?.side == 0, "the open outgoing action is hidden")
                    if abs(rect.minX - initialEditor.minX) > 5 {
                        expect(ProbeMetrics.actionStates[incomingFirst]?.enabled != true, "incoming actions wait for the outgoing editor")
                    }
                }
                if let rect = frame(nextSong) {
                    entering.append(rect)
                    if abs(rect.minX - initialEditor.minX) > 5 {
                        expect(ProbeMetrics.actionStates[incomingFirst]?.enabled != true, "incoming actions wait for the slide")
                    }
                }
                if let rect = frame(incomingIdea), rect.height > 0 { ideaHeights.append(rect.height) }
                if index == 5 { try capture("song-switch-with-idea") }
            }
            await wait(450)
            expect(ProbeMetrics.actionStates[incomingFirst]?.enabled == true, "actions enable after the transition")
            expect(ProbeMetrics.actionStates[incomingFirst]?.side == 0, "incoming actions stay covered until revealed")
            expect(ideaHeights.count > 5 && (ideaHeights.last ?? 0) > shortIdea.height + 30 &&
                   ideaHeights.allSatisfy { abs($0 - ideaHeights.last!) < 1 },
                   "multiline idea editor starts at its final height: \(ideaHeights)")
            guard let incomingRow = row(incomingFirst),
                  let ideaEditor = findTextEditor(in: window.contentView!, beginningWith: "沿着街灯") else {
                expect(false, "incoming row and native idea input"); return
            }
            let leftSwipe = CGPoint(x: incomingRow.midX - 90, y: incomingRow.midY)
            let swipeStart = CGPoint(x: incomingRow.midX, y: incomingRow.midY)
            send(.rightMouseDown, swipeStart)
            send(.rightMouseDragged, leftSwipe)
            send(.rightMouseUp, leftSwipe)
            await wait(350)
            expect(ProbeMetrics.actionStates[incomingFirst]?.side == -1, "left swipe reveals deletion after switching")

            let visibleHeight = frame(incomingIdea)!.height
            let actualWidth = ideaEditor.enclosingScrollView!.contentSize.width
            expect(abs(visibleHeight - ideaEditor.fittedHeight(forWidth: actualWidth)) < 2,
                   "the synchronously sized frame fits the native text")
            _ = window.makeFirstResponder(ideaEditor)
            ideaEditor.insertText("\n\n再写一行。", replacementRange: NSRange(location: ideaEditor.string.utf16.count, length: 0))
            await wait(350)
            let editedHeight = frame(incomingIdea)!.height
            expect(editedHeight > visibleHeight + 15, "editing an idea still expands the field to fit")

            let baseX = initialEditor.minX
            expect(entering.contains { $0.minX < baseX - 5 }, "incoming editor slides from the original leading edge")
            expect(leaving.contains { $0.minX > baseX + 5 }, "outgoing editor slides toward the original trailing edge")
            expect(abs((entering.last?.minX ?? .infinity) - baseX) < 2, "new editor settles in its column")
            expect((entering + leaving).allSatisfy { abs($0.width - initialEditor.width) < 1 }, "editor keeps the same width through the song transition")
            expect(showsMove(moved), "drop animates the displaced row through intermediate positions: \(moved)")
            expect(showsMove(undone), "undo animates the displaced row through intermediate positions: \(undone)")
            let result: [String: Any] = ["sectionDrag": "passed", "dropPositions": moved, "undoPositions": undone,
                                         "foldHeights": foldHeights, "expandHeights": expandHeights,
                                         "incomingX": entering.map(\.minX), "outgoingX": leaving.map(\.minX),
                                         "editorBottomSpacer": footer.height, "sectionActionSwitch": "passed",
                                         "shortIdeaHeight": shortIdea.height, "incomingIdeaHeights": ideaHeights,
                                         "editedIdeaHeight": editedHeight]
            print(String(data: try JSONSerialization.data(withJSONObject: result), encoding: .utf8)!)
            window.close(); ProbeDefaults.settings.removePersistentDomain(forName: ProbeDefaults.suite)
            fflush(stdout); exit(0)
        }
    }

    @MainActor private static func checkPanels(_ window: NSWindow, directory: URL) {
        var checks: [[String: Any]] = []
        var samples: [[String: CGFloat]] = []
        var timer: Timer?
        var index = 0
        var resized = false
        let modes = ["idea", "preview", "idea", "settings", "off", "settings", "preview", "off", "idea", "preview", "settings"]
        func frame(_ key: String) -> CGRect? {
            guard let view = ProbeMetrics.panelViews[key], view.window === window else { return nil }
            return view.convert(view.bounds, to: window.contentView)
        }
        func capture(_ name: String) {
            guard let view = window.contentView,
                  let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try? bitmap.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent(name + ".png"))
        }
        func step() {
            if index == modes.count {
                let final: [String: Any] = ["panelChecks": checks, "credentialReads": ProbeMetrics.credentialReads]
                print(String(data: try! JSONSerialization.data(withJSONObject: final, options: [.sortedKeys]), encoding: .utf8)!)
                window.close(); ProbeDefaults.settings.removePersistentDomain(forName: ProbeDefaults.suite)
                fflush(stdout); exit(0)
            }
            if index == 8, !resized {
                resized = true
                window.setContentSize(NSSize(width: 1280, height: 660))
                window.appearance = NSAppearance(named: .darkAqua)
                // 等窗口尺寸和外观提交后，再单独采样右栏自己的过渡。
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { step() }
                return
            }
            let mode = modes[index]
            samples = []
            ProbeMetrics.send(mode)
            let start = ProcessInfo.processInfo.systemUptime
            timer = Timer(timeInterval: 1.0 / 120, repeats: true) { _ in
                MainActor.assumeIsolated {
                    if let rect = frame(mode), let column = frame("rightColumn") {
                        samples.append(["ms": (ProcessInfo.processInfo.systemUptime - start) * 1000,
                                        "x": rect.minX, "y": rect.minY, "width": rect.width, "height": rect.height,
                                        "relativeX": rect.minX - column.minX, "relativeY": rect.minY - column.minY])
                    }
                }
            }
            RunLoop.main.add(timer!, forMode: .common)
            let label = String(index) + "-" + mode
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { capture(label + "-transition") }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                timer?.invalidate()
                window.contentView?.layoutSubtreeIfNeeded()
                var result: [String: Any] = ["mode": mode, "samples": samples]
                if let column = frame("rightColumn"), let separator = frame("separator") {
                    result["separatorWidth"] = separator.width
                    result["separatorHeight"] = separator.height
                    result["separatorAtLeadingEdge"] = abs(separator.minX - column.minX) < 1
                    result["verticalSeparator"] = separator.width <= 1 && abs(separator.height - column.height) < 1
                    result["columnVisibleWidth"] = column.intersection(window.contentView!.bounds).width
                }
                if let settled = frame(mode), let column = frame("rightColumn") {
                    // 靠右展开时，整栏位移和灵感的入场位移可以抵消，仍有栏内过渡。
                    let moving = samples.filter {
                        abs($0["x"]! - settled.minX) > 2 || abs($0["y"]! - settled.minY) > 2
                            || abs($0["relativeX"]! - (settled.minX - column.minX)) > 2
                            || abs($0["relativeY"]! - (settled.minY - column.minY)) > 2
                    }
                    result["intermediatePositions"] = moving.count
                }
                result["credentialReads"] = ProbeMetrics.credentialReads
                checks.append(result)
                capture(label + "-settled")
                index += 1
                step()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { step() }
    }
}
