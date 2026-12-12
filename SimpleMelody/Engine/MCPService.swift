import AppKit
import Combine
import Darwin
import Foundation
import SwiftData
#if DEBUG
import SwiftUI
#endif

private final class MCPBeginResponse: @unchecked Sendable {
    let ready = DispatchSemaphore(value: 0)
    var result = MCPProtocol.status("authorization_revoked")
}

@MainActor
final class MCPService: ObservableObject {
    static let shared = MCPService()
    // The prior switch authorized paired clients only. Opening the shared
    // service requires a new local opt-in.
    private static let enabledPreference = "mcp.open.enabled"

    @Published private(set) var managementSnapshot = MCPManagementSnapshot(
        enabled: UserDefaults.standard.bool(forKey: enabledPreference)
    )
    @Published private(set) var policy = MCPPolicy()
    @Published private(set) var activities: [MCPActivityEntry] = []
    @Published private(set) var message = ""
    private var managementViews: Set<UUID> = []
    var managementVisible: Bool { !managementViews.isEmpty }
    var enabled: Bool { managementSnapshot.enabled }
    var listening: Bool { managementSnapshot.listening }

    private var access: MCPAccess?
    private var activityStore: MCPActivityStore?
    private var listener: MCPListener?
    private var container: ModelContainer?
    private var serverEpoch = UUID()

    #if DEBUG
    private var probeImagine: ImagineSession?
    private var probeWindow: NSWindow?
    private var probeGuideWindow: NSWindow?
    private var probeManagementWindow: NSWindow?
    private var probeManagementShowsGuide: Bool?
    #endif

    func attach(_ container: ModelContainer) {
        if self.container !== container {
            self.container = container
            MCPWork.shared.attach(container)
            invalidateLibrarySessions()
        }
        initializeAccess()
        if enabled { listen() }
    }

    func invalidateLibrarySessions() {
        MCPWork.shared.cancel()
        access?.resetConnections()
        listener?.disconnectClients()
        publishManagement()
    }

    func setEnabled(_ desired: Bool) {
        UserDefaults.standard.set(desired, forKey: Self.enabledPreference)
        managementSnapshot.enabled = desired
        message = ""
        if desired {
            initializeAccess()
            listen()
        } else {
            shutdown()
        }
    }

    func shutdown() {
        serverEpoch = UUID()
        managementSnapshot.listening = false
        MCPWork.shared.cancel()
        MCPWork.shared.resetApprovalThrottle()
        listener?.stop()
        listener = nil
        access?.resetConnections()
        publishManagement()
    }

    func disconnect(_ id: UUID) {
        access?.disconnectLocally(id)
        listener?.disconnect(id)
        MCPWork.shared.cancel(channel: id)
        publishManagement()
    }

    func updatePolicy(_ next: MCPPolicy) throws {
        initializeAccess()
        guard let access else { throw MCPErrorCode.conflict }
        guard next.effective != policy else { return }
        try access.update(next)
        MCPWork.shared.cancel()
        publishManagement()
    }

    func recordActivity(source: MCPClientIdentity, action: MCPActivityAction, outcome: MCPActivityOutcome,
                        songCount: Int? = nil, folderCount: Int? = nil) {
        let entry = MCPActivityEntry(source: source, action: action, outcome: outcome,
                                     songCount: songCount, folderCount: folderCount)
        if let store = activityStore {
            activities = store.append(entry)
        } else {
            activities = Array(([entry] + activities).prefix(MCPActivityStore.maxEntries))
        }
    }

    func clearConnectionHistory() {
        activities = activityStore?.clearConnections() ?? activities.filter { $0.action != .connected }
    }

    func clearActivities() {
        activityStore?.clear()
        activities = []
    }

    func publishManagement() {
        var snapshot = managementSnapshot
        if let access {
            let state = access.snapshot()
            if policy != state.0 { policy = state.0 }
            snapshot.connections = state.1
        }
        snapshot.pendingApprovalSummary = MCPWork.shared.pendingApprovalSummary
        managementSnapshot = snapshot
    }

    func setManagementVisible(_ visible: Bool, view: UUID) {
        if visible { managementViews.insert(view) }
        else { managementViews.remove(view) }
        if !managementVisible { MCPWork.shared.resumeNativeApprovalPresentation() }
    }

    func respondToPendingApproval(id: UUID, allow: Bool) -> MCPPendingApprovalResult {
        MCPWork.shared.respondToPendingApproval(id: id, allow: allow)
    }

    func rollbackLatest() {
        _ = MCPWork.shared.offerUndo()
    }

    func universalConfiguration(at selected: URL? = nil,
                                format: MCPProtocol.ConfigurationFormat = .common) async throws -> String {
        let candidates = selected.map { [$0] } ?? [Bundle.main.bundleURL,
            URL(fileURLWithPath: "/Applications/SimpleMelody.app"),
            URL(fileURLWithPath: NSHomeDirectoryForUser(NSUserName()) ?? NSHomeDirectory())
                .appendingPathComponent("Applications/SimpleMelody.app")]
        let configuration = await Task.detached(priority: .userInitiated) { () -> String? in
            for url in candidates {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if let bridge = MCPStableBridge.validate(url) {
                    return MCPProtocol.configurationSnippet(bridgePath: bridge.url.path, format: format)
                }
            }
            return nil as String?
        }.value
        guard let configuration else { throw MCPErrorCode.stableAppMissing }
        return configuration
    }

    private func initializeAccess() {
        guard access == nil else { return }
        do {
            let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                      appropriateFor: nil, create: false)
                .appendingPathComponent("SimpleMelody/MCP", isDirectory: true)
            let store = MCPActivityStore(file: support.appendingPathComponent("activity.json"))
            activityStore = store
            activities = store.entries
            access = try MCPAccess(file: support.appendingPathComponent("policy.json"),
                                   legacyFile: support.appendingPathComponent("grants.json"))
            publishManagement()
        } catch {
            message = L("mcp.open.policy_error")
        }
    }

    private func listen() {
        guard enabled, let access, container != nil, listener == nil else { return }
        do {
            let listener = try MCPListener(bundle: .main)
            let epoch = UUID()
            serverEpoch = epoch
            self.listener = listener
            managementSnapshot.listening = true
            listener.start { [weak self] client, session, channel, opened in
                guard let connection = access.connect(client: client, session: session, channel: channel, opened: opened)
                else { return false }
                DispatchQueue.main.async {
                    guard let self, self.serverEpoch == epoch else { return }
                    self.recordActivity(source: connection.client, action: .connected, outcome: .succeeded)
                    self.publishManagement()
                }
                return true
            } handle: { [weak self] channel, tool, args in
                if tool == .begin {
                    let response = MCPBeginResponse()
                    Task { @MainActor [weak self] in
                        defer { response.ready.signal() }
                        guard let self, let context = self.container?.mainContext,
                              self.serverEpoch == epoch, let permit = access.permit(channel: channel) else { return }
                        do {
                            response.result = try await MCPWork.shared.beginCall(args, permit: permit, channel: channel, context: context) {
                                self.serverEpoch == epoch && access.isCurrent(permit, channel: channel)
                            }
                        } catch {
                            response.result = Self.toolError(error)
                        }
                    }
                    response.ready.wait()
                    return response.result
                }
                return DispatchQueue.main.sync {
                    guard let self, let context = self.container?.mainContext, self.serverEpoch == epoch,
                          let permit = access.permit(channel: channel) else {
                        return MCPProtocol.status("authorization_revoked")
                    }
                    do {
                        @MainActor func work(_ args: [String: Any]) throws -> [String: Any] {
                            try MCPWork.shared.call(tool, args: args, permit: permit, channel: channel, context: context) {
                                self.serverEpoch == epoch && access.isCurrent(permit, channel: channel)
                            }
                        }
                        switch tool {
                        case .finish, .cancel, .editSong, .createSong, .organize, .trash, .deleteSections,
                             .deleteAnnotations, .deleteIdeas, .deleteFolders, .rollback, .approval, .changeSettings:
                            return try work(args)
                        case .song where args["workID"] != nil:
                            var workArgs = args
                            if let scope = workArgs.removeValue(forKey: "scope"), scope as? String != "active" {
                                return MCPProtocol.status("invalid_arguments")
                            }
                            return try work(workArgs)
                        case .folders where args["workID"] != nil:
                            return try work(args)
                        default:
                            return try MCPReadLibrary.read(tool, args, permit: permit, context: context)
                        }
                    } catch {
                        return Self.toolError(error)
                    }
                }
            } disconnect: { [weak self] channel in
                access.disconnect(channel)
                DispatchQueue.main.async {
                    MCPWork.shared.cancel(channel: channel)
                    self?.publishManagement()
                }
            }
        } catch {
            message = L("无法启动本机 MCP 服务")
        }
    }

    private static func toolError(_ error: Error) -> [String: Any] {
        if let error = error as? MCPWorkDetailError {
            return error.detail.merging(["result": error.status]) { _, status in status }
        }
        return MCPProtocol.status((error as? MCPWorkError)?.rawValue ?? "library_unavailable")
    }
}

#if DEBUG
/// Isolated protocol regression entry. Release builds never read local control stdin.
@MainActor
enum MCPPhaseBProbe {
    private static var started = false

    static let selectFixture = Notification.Name("sm.mcp.selectFixture")
    static var openPrimaryScene: (() -> Void)?

    static var active: Bool {
        Bundle.main.bundleIdentifier?.hasPrefix("org.smb.") == true &&
        CommandLine.arguments.contains("--mcp-b-probe")
    }

    private static func id(_ value: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", value))!
    }

    static var persistent: Bool {
        active && CommandLine.arguments.contains("--mcp-c-persistent-probe")
    }

    static var primaryScene: Bool {
        active && CommandLine.arguments.contains("--mcp-d-primary-scene")
    }

    static var legacyStore: Bool {
        persistent && CommandLine.arguments.contains("--mcp-c-legacy-store")
    }

    static func seed(_ context: ModelContext) {
        guard (try? context.fetchCount(FetchDescriptor<Song>())) == 0 else { return }
        guard let trash = SongFolder.fetchTrashFolder(context: context) else { return }
        trash.id = id(190)
        let folder = SongFolder(name: "Authorized Folder")
        folder.id = id(101)
        let nested = SongFolder(name: "Nested Folder", parent: folder)
        nested.id = id(102)
        let other = SongFolder(name: "Outside Folder")
        other.id = id(103)
        let nestedTrash = SongFolder(name: "Nested Trash", parent: trash)
        nestedTrash.id = id(191)
        for item in [folder, nested, other, nestedTrash] { context.insert(item) }
        let examples: [(String, SongFolder?)] = [
            ("Ocean Dawn", folder), ("Ocean Tide", nested), ("Unshared Meadow", other),
            ("Root Sun", nil), ("Hidden Trash Song", trash), ("Hidden Nested Trash", nestedTrash)
        ]
        for (index, (title, location)) in examples.enumerated() {
            let number = index + 1
            let song = Song(title: title, artist: "Fixture Artist", album: "Fixture Album",
                            bpm: 105, musicalKey: "C Major", tags: ["fixture"], sortOrder: index, folder: location)
            song.id = id(number)
            context.insert(song)
            let verse = SongSection(order: 0, body: "海と光 🌊", notes: "Verse note", translation: "The ocean and the light")
            verse.id = id(200 + number)
            let annotation = PronunciationAnnotation(rangeStart: 0, rangeLength: 1, original: "海", phonetic: "うみ")
            annotation.id = id(400 + number)
            verse.annotations = [annotation]
            song.sections = [verse, SongSection(order: 1, typeName: "Chorus", body: "Second section")]
            let idea = SongIdea(order: 0, content: "Test idea", ideaType: "general")
            idea.id = id(300 + number)
            song.ideas = [idea, SongIdea(order: 1, content: "Second idea", ideaType: "general")]
        }
        try? context.save()
    }

    static func start() {
        guard !started else { return }
        started = true
        DispatchQueue.global().async {
            while let line = readLine() {
                guard let request = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
                Task { @MainActor in
                    let reply = await MCPService.shared.handleProbe(request)
                    try? FileHandle.standardOutput.write(contentsOf: encodedLine(["mcpB": reply]))
                }
            }
            DispatchQueue.main.async { NSApplication.shared.terminate(nil) }
        }
    }
}

extension MCPService {
    private static func probeButtons(in view: NSView) -> [NSButton] {
        if let button = view as? NSButton { return [button] }
        return view.subviews.flatMap(probeButtons)
    }

    private static func probeMenuItem(_ title: String, in menu: NSMenu) -> (NSMenu, Int)? {
        for (index, item) in menu.items.enumerated() {
            if item.title == title { return (menu, index) }
            if let child = item.submenu, let match = probeMenuItem(title, in: child) { return match }
        }
        return nil
    }

    private static func fixtureEditor(in view: NSView, text: String) -> NSView? {
        if let textView = view as? NSTextView, textView.isEditable, textView.string == text {
            return textView
        }
        if let field = view as? NSTextField, field.isEditable, field.stringValue == text { return field }
        return view.subviews.lazy.compactMap { fixtureEditor(in: $0, text: text) }.first
    }

    private static func fixtureTexts(in view: NSView, editableOnly: Bool = true) -> [String] {
        let current: String?
        if let editor = view as? NSTextView, !editableOnly || editor.isEditable { current = editor.string }
        else if let field = view as? NSTextField, !editableOnly || field.isEditable { current = field.stringValue }
        else { current = nil }
        return (current.map { [String($0.prefix(240))] } ?? []) +
            view.subviews.flatMap { fixtureTexts(in: $0, editableOnly: editableOnly) }
    }

    private func openFixtureWindow() -> NSWindow? {
        if let probeWindow { return probeWindow }
        guard let container else { return nil }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 760),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "SimpleMelody · MCP fixture"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ContentView()
            .modelContainer(container)
            .environmentObject(ThemeManager.shared)
            .harnessWorkMask())
        window.center()
        probeWindow = window
        return window
    }

    private func fixtureWindow(_ name: String?) -> NSWindow? {
        switch name {
        case "main":
            return probeWindow
        case "guide":
            if let probeGuideWindow { return probeGuideWindow }
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 560),
                                  styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            window.title = L("使用指南")
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: UsageGuideWindow().harnessWorkMask())
            window.center()
            probeGuideWindow = window
            return window
        default:
            return nil
        }
    }

    private func fixtureFocus(in window: NSWindow) -> [String: Any] {
        let button = window.firstResponder as? NSButton
        return ["result": "focus", "key": window.isKeyWindow, "frontWindow": NSApp.keyWindow === window,
                "cancelFocused": button?.title == L("取消整轮") && button?.isEnabled == true]
    }

    private static func queueKey(_ key: UInt16, characters: String, in window: NSWindow,
                                 flags: NSEvent.ModifierFlags = []) -> Bool {
        let windowNumber = window.windowNumber
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                                          timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: windowNumber, context: nil, characters: characters,
                                          charactersIgnoringModifiers: characters, isARepeat: false, keyCode: key) else { return false }
        NSApp.postEvent(event, atStart: false)
        return true
    }

    fileprivate func handleProbe(_ request: [String: Any]) async -> [String: Any] {
        let action = request["action"] as? String
        let scope: MCPScope?
        switch request["scope"] as? String {
        case "songs":
            let ids = (request["ids"] as? [String] ?? []).compactMap(UUID.init(uuidString:))
            scope = .songs(Set(ids))
        case "folder":
            scope = (request["id"] as? String).flatMap(UUID.init(uuidString:)).map {
                .folder($0, includeChildren: request["children"] as? Bool ?? false)
            }
        case "folders":
            let ids = (request["ids"] as? [String] ?? []).compactMap(UUID.init(uuidString:))
            scope = .folders(Set(ids), includeChildren: request["children"] as? Bool ?? false)
        case "library": scope = .library
        default: scope = nil
        }
        let writes = (request["writes"] as? [String]).map { Set($0.compactMap(MCPWritePermission.init(rawValue:))) }
        let usesFixtureApprovalParent = CommandLine.arguments.contains("--mcp-d-fixture-approval-parent")
        switch action {
        case "state": break
        case "openMCPConfig":
            do { return ["result": "ok", "configuration": try await universalConfiguration()] }
            catch { return MCPProtocol.status("stable_app_missing") }
        case "openMCPCleanup":
            do { try MCPWork.shared.removeProbeJournalKey(); return MCPProtocol.status("ok") }
            catch { return MCPProtocol.status("fixture_error") }
        case "activate": NSApplication.shared.activate()
        case "showOpenMCP":
            guard let container else { return MCPProtocol.status("library_unavailable") }
            let dark = request["dark"] as? Bool == true
            LocalizationManager.shared.setLanguage(.english)
            NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let guide = request["guide"] as? Bool == true
            let window = probeManagementWindow ?? NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 648, height: 640),
                styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false
            )
            probeManagementWindow = window
            window.title = guide ? "Simple Melody · MCP Setup Guide" : "Simple Melody · MCP Access Management"
            window.appearance = NSApp.appearance
            if probeManagementShowsGuide != guide {
                probeManagementShowsGuide = guide
                window.contentView = NSHostingView(rootView:
                    Group {
                        if guide {
                            MCPConnectionGuide()
                        } else {
                            MCPSettingsView(back: { [weak window] in window?.orderOut(nil) })
                                .modelContainer(container)
                                .harnessWorkMask()
                        }
                    }
                    .background(Color(nsColor: .windowBackgroundColor))
                )
            }
            window.setContentSize(NSSize(width: 648, height: 650))
            window.center()
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            try? await Task.sleep(for: .milliseconds(350))
            return ["result": "shown", "window": window.windowNumber, "scale": window.backingScaleFactor,
                    "active": NSApp.isActive, "key": window.isKeyWindow]
        case "showNativeMCPApproval":
            guard let window = probeManagementWindow else { return MCPProtocol.status("window_missing") }
            return MCPWork.shared.answerApprovalForProbe(allow: false, fixtureWindow: window, inspectOnly: true)
        case "captureOpenMCP":
            guard let window = probeManagementWindow, let view = window.contentView,
                  let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
                return MCPProtocol.status("fixture_error")
            }
            window.displayIfNeeded()
            view.cacheDisplay(in: view.bounds, to: bitmap)
            guard let png = bitmap.representation(using: .png, properties: [:]) else {
                return MCPProtocol.status("fixture_error")
            }
            return ["result": "captured", "png": png.base64EncodedString(),
                    "window": window.windowNumber, "scale": window.backingScaleFactor,
                    "pixelWidth": bitmap.pixelsWide, "pixelHeight": bitmap.pixelsHigh,
                    "pointWidth": view.bounds.width, "pointHeight": view.bounds.height,
                    "active": NSApp.isActive, "key": window.isKeyWindow]

        case "enable": setEnabled(true)
        case "disable": setEnabled(false)
        case "update":
            var next = policy
            next.scope = scope ?? next.scope
            next.writes = writes ?? next.writes
            next.automatic = (request["automatic"] as? [String]).map {
                Set($0.compactMap(MCPWritePermission.init(rawValue:)))
            } ?? next.automatic
            next.canReadTrash = request["trashRead"] as? Bool ?? next.canReadTrash
            next.canRequestSettings = request["settingsRequests"] as? Bool ?? next.canRequestSettings
            do { try updatePolicy(next) } catch { return MCPProtocol.status("fixture_error") }
        case "disconnect":
            guard let raw = request["id"] as? String, let id = UUID(uuidString: raw) else {
                return MCPProtocol.status("invalid_arguments")
            }
            disconnect(id)
        case "clearConnections":
            clearConnectionHistory()
        case "phase2ApprovalSummary":
            guard let summary = managementSnapshot.pendingApprovalSummary else { return MCPProtocol.status("no_pending_approval") }
            return ["result": "pending", "id": summary.id.uuidString, "source": summary.source.id,
                    "targets": summary.targets.count, "reason": summary.untrustedReason ?? "",
                    "effect": summary.effect == .stagedUntilCommit ? "staged" : "immediate"]
        case "phase2Respond":
            guard let raw = request["id"] as? String, let id = UUID(uuidString: raw) else {
                return MCPProtocol.status("invalid_arguments")
            }
            let status: String
            let resolution: MCPApprovalResolution
            switch respondToPendingApproval(id: id, allow: request["allow"] as? Bool == true) {
            case .stale: return MCPProtocol.status("stale")
            case .resolved(let value): status = "resolved"; resolution = value
            case .alreadyResolved(let value): status = "already_resolved"; resolution = value
            }
            return ["result": status, "resolution": String(describing: resolution)]
        case "expireWorkApproval":
            MCPWork.shared.expireApprovalForProbe()
        case "answerWorkApproval":
            let fixtureWindow = usesFixtureApprovalParent ? probeWindow : nil
            return MCPWork.shared.answerApprovalForProbe(allow: request["allow"] as? Bool == true, fixtureWindow: fixtureWindow,
                                                        inspectOnly: request["inspectOnly"] as? Bool == true)
        case "holdImagine":
            if request["enabled"] as? Bool == true {
                probeImagine?.cancel()
                let imagine = ImagineSession()
                let songID = request["songID"] as? String ?? "fixture"
                imagine.begin(songID: songID, flight: .song) { _ in
                    try? await Task.sleep(for: .seconds(10))
                }
                guard imagine.run != nil else { return MCPProtocol.status("busy") }
                probeImagine = imagine
            } else {
                probeImagine?.cancel()
                probeImagine = nil
            }
        case "completeImagine":
            guard let imagine = probeImagine, let started = imagine.run, let id = UUID(uuidString: started.songID),
                  let title = request["title"] as? String, let context = container?.mainContext,
                  let song = try? context.fetch(FetchDescriptor<Song>(predicate: #Predicate { $0.id == id })).first
            else { return MCPProtocol.status("fixture_missing") }
            if request["cancelFirst"] as? Bool == true { imagine.cancel() }
            let decision = ImagineRunBook.finish(current: imagine.run, generation: started.generation)
            imagine.settle(decision, cancelled: false) { song.title = title }
            if decision.mayWrite {
                do { try context.save() }
                catch { return MCPProtocol.status("fixture_error") }
            }
            probeImagine = nil
            return MCPProtocol.status(decision.mayWrite ? "written" : "ignored")
        case "cancelWork": MCPWork.shared.cancel()
        case "selectFixture":
            guard let id = (request["songID"] as? String).flatMap(UUID.init(uuidString:)) else {
                return MCPProtocol.status("invalid_arguments")
            }
            let useScene = request["scene"] as? Bool == true
            if !usesFixtureApprovalParent {
                NSApp.activate()
                try? await Task.sleep(for: .milliseconds(180))
            }
            let window: NSWindow
            if useScene {
                if NSApp.windows.isEmpty {
                    MCPPhaseBProbe.openPrimaryScene?()
                    for _ in 0..<15 where NSApp.windows.isEmpty {
                        try? await Task.sleep(for: .milliseconds(100))
                    }
                }
                guard let scene = NSApp.windows.first(where: {
                    $0.contentView != nil && $0.styleMask.contains(.titled) && !($0 is NSPanel) && $0 !== probeGuideWindow
                }) else {
                    return ["result": "main_scene_missing", "openAction": MCPPhaseBProbe.openPrimaryScene != nil,
                            "windows": NSApp.windows.map {
                        ["title": $0.title, "visible": $0.isVisible, "width": Int($0.frame.width), "style": $0.styleMask.rawValue]
                    }]
                }
                window = scene
                probeWindow = scene
            } else {
                guard let fixture = openFixtureWindow() else { return MCPProtocol.status("window_missing") }
                window = fixture
            }
            for other in NSApp.windows where other !== window && other.isVisible { other.orderOut(nil) }
            if usesFixtureApprovalParent { window.orderFront(nil) } else { window.makeKeyAndOrderFront(nil) }
            NotificationCenter.default.post(name: MCPPhaseBProbe.selectFixture, object: id,
                                            userInfo: ["settings": request["settings"] as? Bool == true])
            if useScene { return MCPProtocol.status("main_scene") }
        case "endFixtureEditing":
            guard let window = probeWindow, window.makeFirstResponder(nil) else {
                return MCPProtocol.status("input_in_progress")
            }
            return MCPProtocol.status("editing_ended")
        case "keyFixtureWindow":
            guard let window = fixtureWindow(request["window"] as? String) else {
                return MCPProtocol.status("window_missing")
            }
            if !NSApp.isActive {
                NSApp.setActivationPolicy(.regular)
                NSApp.activate()
                NSRunningApplication.current.activate(options: [.activateAllWindows])
            }
            window.makeKeyAndOrderFront(nil)
            for _ in 0..<12 where NSApp.keyWindow !== window {
                try? await Task.sleep(for: .milliseconds(100))
                window.makeKey()
            }
            try? await Task.sleep(for: .milliseconds(150))
            var focus = fixtureFocus(in: window)
            if !window.isKeyWindow {
                focus["appActive"] = NSApp.isActive
                focus["canBecomeKey"] = window.canBecomeKey
                focus["activationPolicy"] = NSApp.activationPolicy().rawValue
            }
            return focus
        case "pressFixtureKey":
            guard let window = fixtureWindow(request["window"] as? String), window.isKeyWindow else {
                return MCPProtocol.status("window_not_key")
            }
            let key: (UInt16, String)
            switch request["key"] as? String {
            case "tab": key = (48, "\t")
            case "space": key = (49, " ")
            case "return": key = (36, "\r")
            default: return MCPProtocol.status("invalid_arguments")
            }
            let count = min(8, max(1, request["count"] as? Int ?? 1))
            for _ in 0..<count {
                guard Self.queueKey(key.0, characters: key.1, in: window) else { return MCPProtocol.status("fixture_error") }
            }
            try? await Task.sleep(for: .milliseconds(150))
            return fixtureFocus(in: window)
        case "focusFixture", "typeFixture":
            guard let expected = request["text"] as? String, let window = probeWindow, let root = window.contentView else {
                return MCPProtocol.status("window_missing")
            }
            guard let target = Self.fixtureEditor(in: root, text: expected) else {
                return ["result": "editor_missing", "windowIsKey": window.isKeyWindow, "texts": Self.fixtureTexts(in: root)]
            }
            window.makeKeyAndOrderFront(nil)
            guard window.makeFirstResponder(target), let editor = window.firstResponder as? NSTextView else {
                return MCPProtocol.status("focus_missing")
            }
            let offset = min(max(0, request["offset"] as? Int ?? editor.string.utf16.count), editor.string.utf16.count)
            editor.setSelectedRange(NSRange(location: offset, length: 0))
            if action == "focusFixture" { return MCPProtocol.status("focused") }
            let keys: [(UInt16, String)] = request["numeric"] as? Bool == true ? [(28, "8")] : [(12, "q"), (13, "w")]
            guard keys.allSatisfy({ Self.queueKey($0.0, characters: $0.1, in: window) }) else {
                return MCPProtocol.status("fixture_error")
            }
            try? await Task.sleep(for: .milliseconds(250))
            return ["result": "typed", "text": editor.string]
        case "fixtureCaret":
            guard let editor = probeWindow?.firstResponder as? NSTextView else { return MCPProtocol.status("unfocused") }
            return ["result": "focused", "text": editor.string, "offset": editor.selectedRange().location]
        case "captureFixture":
            guard let view = probeWindow?.contentView, !view.bounds.isEmpty,
                  let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
                return MCPProtocol.status("fixture_error")
            }
            view.cacheDisplay(in: view.bounds, to: bitmap)
            guard let png = bitmap.representation(using: .png, properties: [:]) else {
                return MCPProtocol.status("fixture_error")
            }
            return ["result": "captured", "png": png.base64EncodedString()]
        case "undoFixture":
            guard let window = probeWindow else { return MCPProtocol.status("window_missing") }
            let direct = usesFixtureApprovalParent
            if !direct {
                window.makeKeyAndOrderFront(nil)
                if !NSApp.isActive {
                    NSApp.activate()
                    try? await Task.sleep(for: .milliseconds(220))
                }
            }
            let initial = (window.firstResponder as? NSTextView)?.string ?? ""
            var prompted = false
            let timer = Timer(timeInterval: 0.05, repeats: true) { _ in
                MainActor.assumeIsolated {
                    guard let modal = NSApp.modalWindow, let view = modal.contentView,
                          let cancel = Self.probeButtons(in: view).first(where: { $0.title == L("取消") }) else { return }
                    prompted = true
                    cancel.performClick(nil)
                }
            }
            RunLoop.main.add(timer, forMode: .modalPanel)
            defer { timer.invalidate() }
            if direct {
                guard MCPWork.shared.routeUndo(localAction: .distantPast, editor: nil, undoLocal: {}) else {
                    return MCPProtocol.status("undo_unhandled")
                }
            } else {
                guard Self.queueKey(6, characters: "z", in: window, flags: .command) else { return MCPProtocol.status("fixture_error") }
                try? await Task.sleep(for: .milliseconds(300))
            }
            let text = (window.firstResponder as? NSTextView)?.string
            return ["result": prompted ? "prompted" : "undo_sent", "text": text ?? "",
                    "initial": initial, "windowIsKey": window.isKeyWindow, "usedShortcutHandlerDirectly": direct]
        case "sendEscape":
            let modifiers: NSEvent.ModifierFlags = request["command"] as? Bool == true ? [.command] : []
            let window = request["approvalSheet"] as? Bool == true ? MCPWork.shared.approvalSheetForProbe : NSApp.keyWindow
            let windowNumber = window?.windowNumber ?? 0
            guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers,
                                              timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: windowNumber,
                                              context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                              isARepeat: false, keyCode: 53) else { return MCPProtocol.status("fixture_error") }
            NSApp.postEvent(event, atStart: true)
        case "fixtureSettings":
            do { return try MCPWork.shared.settingsForProbe(key: request["key"], value: request["value"]) }
            catch { return MCPProtocol.status("fixture_error") }
        case "closeApprovalParent":
            guard let parent = MCPWork.shared.approvalSheetForProbe?.sheetParent else {
                return MCPProtocol.status("fixture_missing")
            }
            parent.close()
            return MCPProtocol.status("closed")
        case "rollbackPrompt":
            let confirm = request["confirm"] as? Bool == true
            let timer = Timer(timeInterval: 0.1, repeats: true) { _ in
                MainActor.assumeIsolated {
                    guard let modal = NSApp.modalWindow else { return }
                    let buttons = modal.contentView.map { Self.probeButtons(in: $0) } ?? []
                    buttons.first(where: { $0.title == L(confirm ? "回滚整轮" : "取消") })?.performClick(nil)
                }
            }
            RunLoop.main.add(timer, forMode: .modalPanel)
            let timeout = Timer(timeInterval: 2, repeats: false) { _ in
                MainActor.assumeIsolated {
                    if NSApp.modalWindow != nil { NSApp.abortModal() }
                }
            }
            RunLoop.main.add(timeout, forMode: .modalPanel)
            let offered = MCPWork.shared.offerUndo()
            timer.invalidate()
            timeout.invalidate()
            return MCPProtocol.status(offered ? "prompted" : "no_receipt")
        case "rollbackMenu":
            guard let main = NSApp.mainMenu, let (menu, index) = Self.probeMenuItem(L("回滚 Harness 工作轮"), in: main)
            else { return MCPProtocol.status("menu_missing") }
            var messages: [String] = []
            let timer = Timer(timeInterval: 0.06, repeats: true) { _ in
                MainActor.assumeIsolated {
                    guard let view = NSApp.modalWindow?.contentView else { return }
                    messages = Self.fixtureTexts(in: view, editableOnly: false)
                    let buttons = Self.probeButtons(in: view)
                    let preferred = request["confirm"] as? Bool == true ? L("回滚整轮") : L("取消")
                    (buttons.first { $0.title == preferred } ?? buttons.first)?.performClick(nil)
                }
            }
            RunLoop.main.add(timer, forMode: .modalPanel)
            defer { timer.invalidate() }
            if usesFixtureApprovalParent {
                MCPWork.shared.offerMenuUndo()
            } else {
                menu.update()
                let item = menu.items[index]
                guard let action = item.action, NSApp.sendAction(action, to: item.target, from: item) else {
                    return ["result": "menu_action_unavailable", "appActive": NSApp.isActive, "enabled": item.isEnabled]
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
            return ["result": "invoked", "messages": messages, "nativeMenuAction": !usesFixtureApprovalParent]
        case "blockBackup":
            do { try MCPWork.shared.blockBackupForProbe(request["enabled"] as? Bool ?? true) }
            catch { return MCPProtocol.status("fixture_error") }
        case "omitRollbackNeighbors":
            do {
                try MCPWork.shared.omitRollbackOrderForProbe(
                    sharedPositionsOnly: request["sharedPositionsOnly"] as? Bool == true,
                    foldersOnly: request["foldersOnly"] as? Bool == true
                )
            }
            catch { return MCPProtocol.status("fixture_error") }
        case "workState": return MCPProtocol.status(MCPWork.shared.progress == nil ? "idle" : "locked")
        case "rollbackWork":
            guard let receipt = MCPWork.shared.latestReceipt() else { return MCPProtocol.status("no_receipt") }
            do { try MCPWork.shared.undo(receipt); return MCPProtocol.status("rolled_back") }
            catch let error as MCPWorkError { return MCPProtocol.status(error.rawValue) }
            catch { return MCPProtocol.status("library_unavailable") }
        case "fixtureSongOrder":
            guard let context = container?.mainContext, let songs = try? context.fetch(FetchDescriptor<Song>()) else {
                return MCPProtocol.status("fixture_error")
            }
            let rows: [[String: Any]] = songs.sorted { $0.id.uuidString < $1.id.uuidString }.map { song in
                ["id": song.id.uuidString, "title": song.title, "order": song.sortOrder,
                 "folderID": song.folder?.id.uuidString as Any? ?? NSNull()]
            }
            return ["result": "ok", "songs": rows]
        case "fixtureFolderOrder":
            guard let context = container?.mainContext,
                  let id = (request["folderID"] as? String).flatMap(UUID.init(uuidString:)),
                  let folder = try? context.fetch(FetchDescriptor<SongFolder>(predicate: #Predicate { $0.id == id })).first
            else { return MCPProtocol.status("fixture_missing") }
            return ["result": "ok", "ids": folder.orderedSongs.map { $0.id.uuidString }]
        case "move":
            guard let context = container?.mainContext,
                  let id = (request["song"] as? String).flatMap(UUID.init(uuidString:)),
                  let destination = (request["folder"] as? String).flatMap(UUID.init(uuidString:)),
                  let song = try? context.fetch(FetchDescriptor<Song>(predicate: #Predicate { $0.id == id })).first,
                  let folder = try? context.fetch(FetchDescriptor<SongFolder>(predicate: #Predicate { $0.id == destination })).first
                  else { return MCPProtocol.status("fixture_missing") }
            song.folder = folder
            if let order = request["order"] as? Int { song.sortOrder = order }
            try? context.save()
        case "renameFolder":
            guard let context = container?.mainContext,
                  let id = (request["folder"] as? String).flatMap(UUID.init(uuidString:)),
                  let name = request["name"] as? String,
                  let folder = try? context.fetch(FetchDescriptor<SongFolder>(predicate: #Predicate { $0.id == id })).first,
                  !folder.isSystem else { return MCPProtocol.status("fixture_missing") }
            folder.name = name
            try? context.save()
        case "moveFolder":
            guard let context = container?.mainContext,
                  let id = (request["folder"] as? String).flatMap(UUID.init(uuidString:)),
                  let folder = try? context.fetch(FetchDescriptor<SongFolder>(predicate: #Predicate { $0.id == id })).first,
                  !folder.isSystem else { return MCPProtocol.status("fixture_missing") }
            if let parentStr = request["parent"] as? String {
                guard let pid = UUID(uuidString: parentStr),
                      let parent = try? context.fetch(FetchDescriptor<SongFolder>(predicate: #Predicate { $0.id == pid })).first,
                      !parent.isSystem else { return MCPProtocol.status("fixture_missing") }
                folder.parent = parent
            } else if request["parent"] is NSNull {
                folder.parent = nil
            }
            if let order = request["order"] as? Int { folder.sortOrder = order }
            try? context.save()
        case "createLocalFolder":
            guard let context = container?.mainContext,
                  let name = request["name"] as? String else { return MCPProtocol.status("invalid_arguments") }
            var parent: SongFolder?
            if let parentStr = request["parent"] as? String {
                guard let pid = UUID(uuidString: parentStr),
                      let found = try? context.fetch(FetchDescriptor<SongFolder>(predicate: #Predicate { $0.id == pid })).first,
                      !found.isSystem else { return MCPProtocol.status("fixture_missing") }
                parent = found
            }
            let existingOrders = ((try? context.fetch(FetchDescriptor<SongFolder>())) ?? [])
                .filter { !$0.isSystem && $0.parent?.id == parent?.id }
                .map(\.sortOrder)
            let order = (request["order"] as? Int) ?? ((existingOrders.max() ?? -1) + 1)
            let created = SongFolder(name: name, parent: parent, sortOrder: order)
            context.insert(created)
            try? context.save()
            return ["result": "ok", "folderID": created.id.uuidString, "order": created.sortOrder]
        case "fixtureAllFolderOrder":
            guard let context = container?.mainContext,
                  let all = try? context.fetch(FetchDescriptor<SongFolder>()) else {
                return MCPProtocol.status("fixture_error")
            }
            let rows: [[String: Any]] = all
                .filter { !$0.isSystem && MCPReadLibrary.isInLibrary($0) }
                .sorted { $0.sortOrder == $1.sortOrder ? $0.id.uuidString < $1.id.uuidString : $0.sortOrder < $1.sortOrder }
                .map { f in
                    ["id": f.id.uuidString, "name": f.name, "order": f.sortOrder,
                     "parentID": f.parent?.id.uuidString as Any? ?? NSNull()]
                }
            return ["result": "ok", "folders": rows]
        case "setApprovalThrottle":
            return MCPWork.shared.configureApprovalThrottleForProbe(
                windowSeconds: request["windowSeconds"] as? Double,
                cooldownSeconds: request["cooldownSeconds"] as? Double,
                reset: request["reset"] as? Bool == true
            )
        case "activities":
            let fmt = ISO8601DateFormatter()
            let rows: [[String: Any]] = activities.map { item in
                var row: [String: Any] = [
                    "id": item.id.uuidString,
                    "timestamp": fmt.string(from: item.timestamp),
                    "source": item.source.id,
                    "action": item.action.rawValue,
                    "outcome": item.outcome.rawValue
                ]
                if let sc = item.songCount { row["songCount"] = sc }
                if let fc = item.folderCount { row["folderCount"] = fc }
                return row
            }
            let path = activityStore?.file.path ?? ""
            return [
                "result": "ok",
                "count": activities.count,
                "file": path,
                "fileExists": !path.isEmpty && FileManager.default.fileExists(atPath: path),
                "entries": rows
            ]
        case "clearActivities":
            clearActivities()
            let path = activityStore?.file.path ?? ""
            return [
                "result": "ok",
                "count": activities.count,
                "file": path,
                "fileExists": !path.isEmpty && FileManager.default.fileExists(atPath: path)
            ]
        case "createLocalSong":
            guard let context = container?.mainContext,
                  let title = request["title"] as? String else { return MCPProtocol.status("invalid_arguments") }
            var folder: SongFolder?
            if let fidStr = request["folderID"] as? String {
                guard let fid = UUID(uuidString: fidStr),
                      let found = try? context.fetch(FetchDescriptor<SongFolder>(predicate: #Predicate { $0.id == fid })).first,
                      !found.isSystem else { return MCPProtocol.status("fixture_missing") }
                folder = found
            }
            let existingOrders = ((try? context.fetch(FetchDescriptor<Song>())) ?? [])
                .filter { $0.folder?.id == folder?.id }
                .map(\.sortOrder)
            let order = (request["order"] as? Int) ?? ((existingOrders.max() ?? -1) + 1)
            let song = Song(title: title, artist: request["artist"] as? String ?? "Fixture Artist",
                            album: request["album"] as? String ?? "Fixture Album",
                            bpm: 108, musicalKey: "C Major", tags: ["fixture"], sortOrder: order, folder: folder)
            if let idStr = request["songID"] as? String, let customID = UUID(uuidString: idStr) {
                song.id = customID
            }
            context.insert(song)
            let body = request["body"] as? String ?? "海と光 🌊"
            let verse = SongSection(order: 0, body: body,
                                    notes: request["notes"] as? String ?? "Local fixture note",
                                    translation: request["translation"] as? String ?? "Local fixture translation")
            if let annotations = request["annotations"] as? [[String: Any]] {
                verse.annotations = annotations.compactMap { item in
                    guard let start = item["rangeStart"] as? Int,
                          let len = item["rangeLength"] as? Int,
                          let orig = item["original"] as? String,
                          let phon = item["phonetic"] as? String else { return nil }
                    return PronunciationAnnotation(rangeStart: start, rangeLength: len, original: orig, phonetic: phon)
                }
            }
            song.sections = [verse]
            if let ideaText = request["idea"] as? String {
                song.ideas = [SongIdea(order: 0, content: ideaText, ideaType: "Inspiration")]
            }
            try? context.save()
            return ["result": "ok", "songID": song.id.uuidString, "sectionID": verse.id.uuidString]
        case "seedSyntheticLibrary":
            guard let context = container?.mainContext else { return MCPProtocol.status("fixture_error") }
            let folderCount = max(1, min(100, request["folderCount"] as? Int ?? 10))
            let songCount = max(1, min(500, request["songCount"] as? Int ?? 40))
            let sectionsPerSong = max(1, min(12, request["sectionsPerSong"] as? Int ?? 3))
            let annotationsPerSection = max(0, min(60, request["annotationsPerSection"] as? Int ?? 4))
            if request["clearExisting"] as? Bool == true {
                for s in (try? context.fetch(FetchDescriptor<Song>())) ?? [] { context.delete(s) }
                for f in (try? context.fetch(FetchDescriptor<SongFolder>())) ?? [] where !f.isSystem { context.delete(f) }
                try? context.save()
            }
            var createdFolders: [SongFolder] = []
            for idx in 0..<folderCount {
                let parent: SongFolder? = idx >= 5 ? createdFolders[(idx - 5) % min(5, createdFolders.count)] : nil
                let f = SongFolder(name: String(format: "BenchFolder-%03d", idx + 1), parent: parent, sortOrder: idx)
                f.id = UUID(uuidString: String(format: "00000000-0000-4000-8100-%012d", idx + 1))!
                context.insert(f)
                createdFolders.append(f)
            }
            var songIDs: [String] = []
            for sIdx in 0..<songCount {
                let targetFolder = createdFolders[sIdx % createdFolders.count]
                let song = Song(title: String(format: "BenchSong-%03d", sIdx + 1),
                                artist: "Bench Artist", album: "Bench Album",
                                bpm: 120, musicalKey: "A Minor", tags: ["bench"], sortOrder: sIdx, folder: targetFolder)
                song.id = UUID(uuidString: String(format: "00000000-0000-4000-8200-%012d", sIdx + 1))!
                context.insert(song)
                var secs: [SongSection] = []
                for secIdx in 0..<sectionsPerSong {
                    let baseLine = "海と光 🌊 空と風と星と月を数える夜 "
                    let body = String(repeating: baseLine, count: max(1, (annotationsPerSection + 3) / 4))
                    let sec = SongSection(order: secIdx, typeName: secIdx == 0 ? "Verse" : "Chorus",
                                          body: body, notes: "Synthetic benchmark note \(secIdx)",
                                          translation: "Synthetic benchmark translation \(secIdx)")
                    sec.id = UUID(uuidString: String(format: "00000000-0000-4000-8300-%06d%06d", sIdx + 1, secIdx + 1))!
                    var anns: [PronunciationAnnotation] = []
                    let strideLen = (baseLine as NSString).length
                    for aIdx in 0..<annotationsPerSection {
                        let block = aIdx / 2
                        let isFirst = (aIdx % 2 == 0)
                        let offset = block * strideLen + (isFirst ? 0 : 2)
                        let orig = isFirst ? "海" : "光"
                        let phon = isFirst ? "うみ" : "ひかり"
                        if offset + 1 <= (body as NSString).length {
                            anns.append(PronunciationAnnotation(rangeStart: offset, rangeLength: 1, original: orig, phonetic: phon))
                        }
                    }
                    sec.annotations = anns
                    secs.append(sec)
                }
                song.sections = secs
                song.ideas = [SongIdea(order: 0, content: "Synthetic idea for song \(sIdx + 1)", ideaType: "Inspiration")]
                songIDs.append(song.id.uuidString)
            }
            try? context.save()
            return [
                "result": "ok",
                "folderCount": createdFolders.count,
                "songCount": songIDs.count,
                "firstFolderID": createdFolders.first?.id.uuidString ?? "",
                "firstSongID": songIDs.first ?? ""
            ]
        default: return MCPProtocol.status("invalid_arguments")
        }
        publishManagement()
        return [
            "result": "state", "listening": listening, "enabled": enabled, "message": message,
            "clients": managementSnapshot.connections.map { connection in
                connection.client.dictionary.merging([
                    "channel": connection.id.uuidString,
                    "active": true
                ]) { _, value in value }
            },
            "connectionHistory": activities.filter { $0.action == .connected }.count
        ]
    }
}
#endif
