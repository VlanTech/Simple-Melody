import AppKit
import CryptoKit
import CoreFoundation
import SwiftData
import SwiftUI

/// The sealed delta and its content fingerprints are committed in the library transaction.
@Model
final class MCPWorkReceipt {
    var id: UUID
    var libraryVersion: String
    var source: String
    var completedAt: Date
    var sealed: Data
    var songCount: Int
    var folderCount: Int
    var rolledBackAt: Date?

    init(id: UUID, libraryVersion: String, source: String, completedAt: Date, sealed: Data, songCount: Int, folderCount: Int) {
        self.id = id
        self.libraryVersion = libraryVersion
        self.source = source
        self.completedAt = completedAt
        self.sealed = sealed
        self.songCount = songCount
        self.folderCount = folderCount
    }
    static func sourceRecord(_ client: MCPClientIdentity, session: UUID) -> String {
        "mcp:\(session.uuidString):\(client.displayLabelWithVersion)"
    }

    var client: MCPClientIdentity {
        let fields = source.split(separator: ":", maxSplits: 2)
        if fields.count == 3, fields[0] == "mcp", UUID(uuidString: String(fields[1])) != nil {
            return MCPClientIdentity.resolve(cliClient: String(fields[2]), clientInfo: nil)
        }
        return MCPClientIdentity.fromLegacySource(source)
    }

    func belongs(to session: UUID) -> Bool {
        source.hasPrefix("mcp:\(session.uuidString):")
    }

}

@MainActor
final class MCPWork: ObservableObject {
    static let shared = MCPWork()

    struct Progress: Equatable {
        let source: MCPClientIdentity
        var songCount = 0
        var folderCount = 0
    }

    private struct Owner: Equatable {
        let source: MCPClientIdentity
        let session: UUID
        let generation: UUID
        let channel: UUID
    }

    private struct Mutation {
        let signature: SHA256.Digest
        let response: [String: Any]
    }

    private struct Round {
        let id: UUID
        let turn: UUID
        let owner: Owner
        let key: SymmetricKey
        let file: URL
        var delta = MCPWorkLibrary.Delta()
        var mutations: [UUID: Mutation] = [:]
        var creation: MCPCreation?
        var copies: [UUID: [UUID: String]] = [:]
    }

    private struct Ended {
        let id: UUID
        let turn: UUID
        let owner: Owner
        let result: [String: Any]
    }

    private struct PendingApproval {
        let id = UUID()
        let deadline = ContinuousClock.now.advanced(by: .seconds(120))
        let owner: Owner
        let workID: UUID?
        let receiptID: UUID?
        let action: MCPActivityAction
        let songCount: Int?
        let folderCount: Int?
        let alert: NSAlert
        let isCurrent: () -> Bool
        let apply: () throws -> String
        let settingsAttempt: SettingsAttempt?
        let permitScope: MCPScope
        let permitScopeLabel: String
        let targets: [MCPApprovalTargetSummary]
        let reason: String?
        let settingsChange: MCPGeneralSettingChange?
        let expiresAt = Date().addingTimeInterval(120)

        init(owner: Owner, workID: UUID?, receiptID: UUID?, action: MCPActivityAction,
             songCount: Int?, folderCount: Int?, alert: NSAlert, permit: MCPPermit, scopeLabel: String,
             targets: [MCPApprovalTargetSummary], reason: String, settingsChange: MCPGeneralSettingChange? = nil,
             settingsAttempt: SettingsAttempt? = nil, isCurrent: @escaping () -> Bool, apply: @escaping () throws -> String) {
            self.owner = owner
            self.workID = workID
            self.receiptID = receiptID
            self.action = action
            self.songCount = songCount
            self.folderCount = folderCount
            self.alert = alert
            self.isCurrent = isCurrent
            self.apply = apply
            self.settingsAttempt = settingsAttempt
            permitScope = permit.scope
            permitScopeLabel = scopeLabel
            self.targets = targets
            self.reason = reason.isEmpty ? nil : reason
            self.settingsChange = settingsChange
        }

        var summary: MCPPendingApprovalSummary {
            var actions: [MCPApprovalAction] = []
            for target in targets where !actions.contains(target.action) { actions.append(target.action) }
            return .init(id: id, source: owner.source, verifiedScope: permitScope,
                         verifiedScopeLabel: permitScopeLabel, actions: actions,
                         targets: targets, effect: workID == nil ? .immediateAfterApproval : .stagedUntilCommit,
                         settingsChange: settingsChange, untrustedReason: reason, expiresAt: expiresAt)
        }
    }

    private struct ApprovalThrottle {
        var strikes: [ContinuousClock.Instant] = []
        var cooldownUntil: ContinuousClock.Instant?
    }

    private struct ApprovalResult {
        let id: UUID
        let owner: Owner
        let status: String
        var settingsAttempt: SettingsAttempt?
    }

    private struct SettingsAttempt {
        let mutationID: UUID
        let signature: SHA256.Digest
    }

    private enum SettingChange: Equatable {
        case theme(AppTheme)
        case fontScale(Double)
        case language(AppLanguage?)

        init(key: Any?, value: Any?) throws {
            switch key as? String {
            case "theme":
                switch value as? String {
                case "system": self = .theme(.system)
                case "light": self = .theme(.light)
                case "dark": self = .theme(.dark)
                default: throw MCPWorkError.invalid_arguments
                }
            case "fontScale":
                guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                      let percent = value as? Int, percent % 5 == 0 else { throw MCPWorkError.invalid_arguments }
                let scale = Double(percent) / 100
                guard (Double(AppFontMetrics.minScale)...Double(AppFontMetrics.maxScale)).contains(scale) else {
                    throw MCPWorkError.invalid_arguments
                }
                self = .fontScale(scale)
            case "language":
                guard let code = value as? String else { throw MCPWorkError.invalid_arguments }
                if code == LanguagePreference.followSystemToken {
                    self = .language(nil)
                } else if let language = AppLanguage(rawValue: code) {
                    self = .language(language)
                } else { throw MCPWorkError.invalid_arguments }
            default: throw MCPWorkError.invalid_arguments
            }
        }

        var current: Self {
            switch self {
            case .theme: return .theme(ThemeManager.shared.theme)
            case .fontScale: return .fontScale(AppSettings.shared.fontScale)
            case .language:
                let localization = LocalizationManager.shared
                return .language(localization.followsSystem ? nil : localization.language)
            }
        }

        var title: String {
            switch self {
            case .theme: return L("主题")
            case .fontScale: return L("字体大小")
            case .language: return L("界面语言")
            }
        }

        var displayValue: String {
            switch self {
            case .theme(let theme): return L(theme.rawValue)
            case .fontScale(let scale): return scale.formatted(.percent.precision(.fractionLength(0)))
            case .language(let language): return language?.displayName ?? L("跟随系统")
            }
        }

        func summary(from baseline: Self) -> MCPGeneralSettingChange? {
            switch (baseline, self) {
            case (.theme(let previous), .theme(let requested)):
                return .theme(previous: previous.rawValue, requested: requested.rawValue)
            case (.fontScale(let previous), .fontScale(let requested)):
                return .fontScale(previous: previous, requested: requested)
            case (.language(let previous), .language(let requested)):
                return .language(previous: previous?.rawValue, requested: requested?.rawValue)
            default: return nil
            }
        }

        func apply() {
            switch self {
            case .theme(let theme): ThemeManager.shared.setTheme(theme)
            case .fontScale(let scale): AppSettings.shared.fontScale = scale
            case .language(let language):
                if let language { LocalizationManager.shared.setLanguage(language) }
                else { LocalizationManager.shared.setFollowSystem() }
            }
        }
    }

    private var pendingApproval: PendingApproval?
    var pendingApprovalSummary: MCPPendingApprovalSummary? { pendingApproval?.summary }
    private var approvalResults: [ApprovalResult] = []
    private var approvalTimer: Task<Void, Never>?
    private var approvalObservers: [NSObjectProtocol] = []
    private weak var approvalWindow: NSWindow?
    private var approvalThrottle = ApprovalThrottle()
    private var approvalThrottleWindow: Duration = .seconds(120)
    private var approvalThrottleCooldown: Duration = .seconds(30)
    private let approvalThrottleLimit = 3

    private static let libraryVersionKey = "mcp.work.libraryVersion"
    private static let journalLimit = 4 * 1024 * 1024
    private static let retained = 10

    @Published private(set) var progress: Progress?
    private weak var container: ModelContainer?
    private var active: Round?
    private var handoffOwner: Owner?
    private var handoffCancelled = false
    private var ended: [Ended] = []
    private var lease: Task<Void, Never>?
    private var leaseDeadline: ContinuousClock.Instant?
    private var monitor: Any?
    private let cancelControls = NSMapTable<NSWindow, NSButton>.weakToWeakObjects()
    private let imagineSessions = NSHashTable<ImagineSession>.weakObjects()
    private var hasActiveImagine: Bool {
        imagineSessions.allObjects.contains { session in
            guard let run = session.run else { return false }
            return ImagineRunBook.isRunning(run: run, songID: run.songID)
        }
    }
    private var undoApproval = false
    private var latestCommit = Date.distantPast

    private struct TextAction {
        weak var editor: NSTextView?
        weak var fieldOwner: AnyObject?
        let original: String
        var date: Date
        var synchronize: ((String) -> Void)?
    }

    private struct SavedEditor {
        weak var window: NSWindow?
        weak var responder: NSResponder?
        let selection: NSRange

        @MainActor init(window: NSWindow, editor: NSTextView) {
            self.window = window
            responder = editor.isFieldEditor ? editor.delegate as? NSResponder : editor
            selection = editor.selectedRange()
        }

        @MainActor func restore() {
            guard let window, window.isVisible, let responder,
                  (responder as? NSView)?.window === window,
                  window.makeFirstResponder(responder),
                  let editor = window.firstResponder as? NSTextView, editor.isEditable else { return }
            let length = editor.string.utf16.count
            let start = min(selection.location, length)
            editor.setSelectedRange(NSRange(location: start, length: min(selection.length, length - start)))
        }
    }

    private var textActions: [ObjectIdentifier: TextAction] = [:]
    private var savedEditors: [SavedEditor] = []

    func willEditText(_ editor: NSTextView, original: String? = nil, synchronize: ((String) -> Void)? = nil) {
        guard latestCommit > .distantPast, !isLocked, editor.isEditable else { return }
        let id = ObjectIdentifier(editor)
        let owner = editor.isFieldEditor ? editor.delegate as AnyObject? : nil
        if let current = textActions[id], current.editor === editor, current.fieldOwner === owner {
            textActions[id]?.date = Date()
            if let synchronize { textActions[id]?.synchronize = synchronize }
        } else {
            textActions[id] = TextAction(editor: editor, fieldOwner: owner, original: original ?? editor.string,
                                         date: Date(), synchronize: synchronize)
        }
    }

    func willEditMetadata(_ field: SongMetadataField, song: Song, editor: NSTextView) {
        willEditText(editor, original: field.value(in: song)) { [weak song] text in
            guard let song else { return }
            field.write(text, to: song)
        }
    }

    func willEditTitle(_ song: Song, nextTitle: String) {
        guard latestCommit > .distantPast, !isLocked else { return }
        let preferred = [NSApp.currentEvent?.window, NSApp.keyWindow].compactMap { $0 }
        let editor = (preferred + NSApp.windows).lazy.compactMap { $0.firstResponder as? NSTextView }
            .first { $0.string.utf16.elementsEqual(nextTitle.utf16) }
        if let editor { willEditMetadata(.title, song: song, editor: editor) }
    }

    func routeUndo(localAction: Date, editor: NSTextView?, undoLocal: () -> Void) -> Bool {
        if isLocked { return true }
        guard latestCommit > .distantPast else { return false }
        var textAction = Date.distantPast
        if let editor, let action = textActions[ObjectIdentifier(editor)], action.editor === editor,
           !action.original.utf16.elementsEqual(editor.string.utf16), editor.undoManager?.canUndo == true {
            textAction = action.date
        }
        if max(localAction, textAction) > latestCommit {
            if localAction > textAction {
                undoLocal()
            } else if let editor {
                let synchronize = textActions[ObjectIdentifier(editor)]?.synchronize
                editor.undoManager?.undo()
                synchronize?(editor.string)
            }
            return true
        }
        return offerUndo(after: max(localAction, textAction), window: editor?.window)
    }

    var libraryVersion: String {
        if let value = UserDefaults.standard.string(forKey: Self.libraryVersionKey) { return value }
        let value = UUID().uuidString
        UserDefaults.standard.set(value, forKey: Self.libraryVersionKey)
        return value
    }

    var isLocked: Bool { progress != nil || handoffOwner != nil || undoApproval }

    func attach(_ container: ModelContainer) {
        guard self.container !== container else { return }
        cancel()
        ended = []
        self.container = container
        refreshUndoBaseline()
        textActions.removeAll()
        cleanDrafts()
    }

    func replacedLibrary() {
        cancel()
        ended = []
        UserDefaults.standard.set(UUID().uuidString, forKey: Self.libraryVersionKey)
        latestCommit = .distantPast
        textActions.removeAll()
    }

    private func refreshUndoBaseline() {
        #if DEBUG
        if MCPPhaseBProbe.legacyStore { return }
        #endif
        latestCommit = latestReceipt()?.completedAt ?? .distantPast
    }

    func registerImagine(_ session: ImagineSession) { imagineSessions.add(session) }

    fileprivate func bindCancelControl(_ button: NSButton, to window: NSWindow) {
        cancelControls.setObject(button, forKey: window)
    }

    fileprivate func unbindCancelControl(_ button: NSButton, from window: NSWindow) {
        if cancelControls.object(forKey: window) === button { cancelControls.removeObject(forKey: window) }
    }

    private func handleLockedKey(_ event: NSEvent) -> NSEvent? {
        if event.keyCode == 53 { cancel(); return nil }
        let shortcuts = event.modifierFlags.intersection([.command, .control, .option])
        if shortcuts == [.control, .option], NSWorkspace.shared.isVoiceOverEnabled { return event }
        guard shortcuts.isEmpty, let window = event.window ?? NSApp.keyWindow,
              let button = cancelControls.object(forKey: window), button.isEnabled else {
            return nil
        }
        switch event.keyCode {
        case 48: // Tab and Shift-Tab stay in the overlay's only actionable control.
            window.makeFirstResponder(button)
        case 36, 76:
            if !event.isARepeat { button.performClick(nil) }
        case 49 where !event.isARepeat && window.firstResponder === button:
            button.performClick(nil)
        default:
            break
        }
        return nil
    }

    func cancel(channel: UUID? = nil) {
        if let request = pendingApproval, channel == nil || request.owner.channel == channel {
            closeApproval(request, status: "cancelled")
        }
        if let owner = handoffOwner, channel == nil || owner.channel == channel {
            handoffCancelled = true
        }
        guard let round = active, channel == nil || round.owner.channel == channel else { return }
        complete(round, with: MCPProtocol.status("cancelled"))
    }

    func call(_ tool: MCPProtocol.Tool, args: [String: Any], permit: MCPPermit, channel: UUID,
              context: ModelContext, isCurrent: @escaping () -> Bool) throws -> [String: Any] {
        if let deadline = leaseDeadline, deadline <= .now { expireRound() }
        let owner = Owner(source: permit.source, session: permit.session, generation: permit.generation, channel: channel)
        let library = MCPWorkLibrary(context: context, permit: permit)
        if tool == .approval {
            try MCPWorkLibrary.keys(args, ["requestID"])
            let id = try MCPWorkLibrary.id(args["requestID"])
            if let request = pendingApproval, request.id == id, request.owner == owner {
                return approvalReply("pending", id: id)
            }
            guard let result = approvalResults.last(where: { $0.id == id && $0.owner == owner }) else {
                return MCPProtocol.status("unavailable_or_missing")
            }
            return approvalReply(result.status, id: id)
        }
        if tool == .changeSettings {
            return try requestSettings(args, owner: owner, permit: permit, isCurrent: isCurrent)
        }
        let id = try MCPWorkLibrary.id(args["workID"])
        if tool == .rollback {
            return try requestRollback(id, args: args, owner: owner, library: library, isCurrent: isCurrent)
        }
        if tool == .finish || tool == .cancel {
            try MCPWorkLibrary.keys(args, ["workID"])
            if let previous = ended.last(where: { $0.id == id && $0.owner == owner }) { return previous.result }
        }
        guard var round = active, round.id == id, round.owner == owner else {
            return MCPProtocol.status("work_unavailable")
        }
        switch tool {
        case .trash:
            return try requestTrash(round, args: args, library: library, isCurrent: isCurrent)
        case .deleteSections:
            return try requestSectionDeletion(round, args: args, library: library, isCurrent: isCurrent)
        case .deleteAnnotations:
            return try requestAnnotationDeletion(round, args: args, library: library, isCurrent: isCurrent)
        case .deleteIdeas:
            return try requestIdeaDeletion(round, args: args, library: library, isCurrent: isCurrent)
        case .deleteFolders:
            return try requestFolderDeletion(round, args: args, library: library, isCurrent: isCurrent)
        case .folders:
            var query = args
            query["workID"] = nil
            let result = try MCPReadLibrary.folders(query, permit: permit, context: context, delta: round.delta, workID: round.id)
            renewLease()
            return result
        case .song:
            let item = try library.song(MCPWorkLibrary.id(args["songID"]), delta: round.delta)
            let label = try library.folderLabel(for: item, delta: round.delta)
            var query = args
            query["workID"] = nil
            let result = try MCPReadLibrary.song(query, snapshot: item, folder: label, permit: permit)
            renewLease()
            return result
        case .finish:
            if pendingApproval != nil { return MCPProtocol.status("approval_pending") }
            return try finish(round, library: library)
        case .cancel:
            let result = MCPProtocol.status("cancelled")
            complete(round, with: result)
            return result
        case .editSong, .createSong, .organize:
            if pendingApproval != nil { return MCPProtocol.status("approval_pending") }
            let mutation = try MCPWorkLibrary.id(args["mutationID"])
            let signature = SHA256.hash(data: try JSONSerialization.data(withJSONObject: [
                "tool": tool.rawValue, "args": args
            ], options: [.sortedKeys]))
            if let previous = round.mutations[mutation] {
                guard previous.signature == signature else { throw MCPWorkError.conflict }
                renewLease()
                return previous.response
            }
            guard round.mutations.count < 200 else { return MCPProtocol.status("work_limit") }
            let result = try library.mutate(tool, arguments: args, delta: &round.delta)
            if tool == .createSong, let sourceID = (args["copySongID"] as? String).flatMap(UUID.init(uuidString:)),
               let id = (result["songID"] as? String).flatMap(UUID.init(uuidString:)), let copy = round.delta.songs[id] {
                if let source = round.delta.songs[sourceID] {
                    let stable = round.delta.beforeSongs[sourceID].map {
                        Dictionary(uniqueKeysWithValues: $0.sections.map { ($0.id, $0.body) })
                    } ?? round.copies[sourceID] ?? [:]
                    round.copies[id] = Dictionary(uniqueKeysWithValues: zip(source.sections, copy.sections)
                        .filter { stable[$0.0.id]?.utf16.elementsEqual($0.0.body.utf16) == true }
                        .map { ($0.1.id, $0.1.body) })
                    for (original, cloned) in zip(source.sections, copy.sections) {
                        if let languages = round.delta.lineLanguages?[original.id] {
                            round.delta.lineLanguages?[cloned.id] = languages
                        }
                        if round.delta.currentTranslations?.contains(original.id) == true {
                            round.delta.currentTranslations?.insert(cloned.id)
                        }
                    }
                } else {
                    round.copies[id] = Dictionary(uniqueKeysWithValues: copy.sections.map { ($0.id, $0.body) })
                }
            }
            do { try seal(round).write(to: round.file, options: [.atomic]) }
            catch {
                complete(round, with: MCPProtocol.status("cancelled"))
                throw (error as? MCPWorkError) ?? MCPWorkError.backup_unavailable
            }
            round.mutations[mutation] = Mutation(signature: signature, response: result)
            active = round
            progress = Progress(source: permit.source, songCount: round.delta.songs.count, folderCount: round.delta.affectedFolderCount)
            renewLease()
            return result
        default:
            throw MCPWorkError.invalid_arguments
        }
    }

    func beginCall(_ args: [String: Any], permit: MCPPermit, channel: UUID, context: ModelContext,
                   isCurrent: @escaping () -> Bool) async throws -> [String: Any] {
        if let deadline = leaseDeadline, deadline <= .now { expireRound() }
        try MCPWorkLibrary.keys(args, ["intent", "clientTurnID", "creation"])
        guard args["intent"] as? String == "edit" else { throw MCPWorkError.invalid_arguments }
        let owner = Owner(source: permit.source, session: permit.session, generation: permit.generation, channel: channel)
        return try await begin(MCPWorkLibrary.id(args["clientTurnID"]), creation: MCPCreation.parse(args["creation"]),
                               owner: owner, permit: permit, context: context, isCurrent: isCurrent)
    }

    private func begin(_ turn: UUID, creation: MCPCreation?, owner: Owner, permit: MCPPermit, context: ModelContext,
                       isCurrent: () -> Bool) async throws -> [String: Any] {
        guard handoffOwner == nil, pendingApproval == nil else { return MCPProtocol.status("busy") }
        guard !permit.writes.isEmpty else { throw MCPWorkError.permission_denied }
        if var round = active {
            guard round.owner == owner, round.turn == turn else { return MCPProtocol.status("busy") }
            if let creation {
                guard permit.writes.contains(.editSongs) else { throw MCPWorkError.permission_denied }
                guard round.creation == nil || round.creation == creation else { throw MCPWorkError.conflict }
                round.creation = creation
                active = round
            }
            renewLease()
            return ["result": "active", "workID": round.id.uuidString]
        }
        if let previous = ended.last(where: { $0.owner == owner && $0.turn == turn }) {
            return ["result": "work_ended", "workID": previous.id.uuidString]
        }
        if creation != nil, !permit.writes.contains(.editSongs) { throw MCPWorkError.permission_denied }
        guard !undoApproval, NSApp.modalWindow == nil,
              !NSApp.windows.contains(where: { $0.isVisible && $0 is NSPanel }),
              NSApp.windows.allSatisfy({ $0.attachedSheet == nil }),
              !hasActiveImagine else {
            return MCPProtocol.status("busy")
        }
        let editors = visibleEditors()
        guard canCommit(editors) else { return MCPProtocol.status("input_in_progress") }
        let previousFocus = editors.map { SavedEditor(window: $0.0, editor: $0.1) }
        handoffOwner = owner
        handoffCancelled = false
        installMonitor()
        var locked = false
        defer {
            handoffOwner = nil
            if !locked {
                removeMonitor()
                previousFocus.forEach { $0.restore() }
            }
        }
        for (window, editor) in editors {
            (editor as? PassthroughTextView)?.flushPendingEdits()
            guard window.makeFirstResponder(nil) else { return MCPProtocol.status("input_in_progress") }
        }
        let handoffError = try await settleLocalEdits(context, isCurrent: isCurrent)
        if let handoffError { return MCPProtocol.status(handoffError) }
        let id = UUID()
        let round: Round
        do {
            let directory = try Self.journalDirectory()
            #if DEBUG
            if MCPPhaseBProbe.active, FileManager.default.fileExists(atPath: directory.appendingPathComponent("blocked").path) {
                throw MCPWorkError.backup_unavailable
            }
            #endif
            round = Round(id: id, turn: turn, owner: owner, key: try Self.vaultKey(in: directory),
                          file: directory.appendingPathComponent(id.uuidString + ".draft"), creation: creation)
            try seal(round).write(to: round.file, options: [.atomic])
        } catch {
            throw MCPWorkError.backup_unavailable
        }
        active = round
        savedEditors = previousFocus
        locked = true
        progress = Progress(source: permit.source)
        renewLease()
        return ["result": "active", "workID": id.uuidString]
    }

    private func visibleEditors() -> [(NSWindow, NSTextView)] {
        NSApp.windows.compactMap { window in
            guard window.isVisible, let editor = window.firstResponder as? NSTextView, editor.isEditable else { return nil }
            return (window, editor)
        }
    }

    private func canCommit(_ editors: [(NSWindow, NSTextView)]) -> Bool {
        editors.allSatisfy { window, editor in
            !editor.hasMarkedText() && Self.readyToCommit(editor, in: window.contentView)
        }
    }

    private static func readyToCommit(_ editor: NSTextView, in view: NSView?) -> Bool {
        guard let view else { return true }
        if let field = view as? SongMetadataInput, field.currentEditor() === editor {
            return field.canCommitToLibrary
        }
        return view.subviews.allSatisfy { readyToCommit(editor, in: $0) }
    }

    private func settleLocalEdits(_ context: ModelContext, isCurrent: () -> Bool) async throws -> String? {
        // Resigning first responder can enqueue SwiftUI binding writes after AppKit's end-editing delegate.
        for _ in 0..<4 {
            await withCheckedContinuation { continuation in
                let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue,
                                                                  false, CFIndex.max) { _, _ in
                    DispatchQueue.main.async { continuation.resume() }
                }
                CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
                CFRunLoopWakeUp(CFRunLoopGetMain())
            }
            guard isCurrent() else { return "authorization_revoked" }
            if handoffCancelled { return "cancelled" }
            if !context.hasChanges { return nil }
            try context.save()
        }
        return "input_in_progress"
    }

    private func installMonitor() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            guard let self else { return event }
            if let window = self.approvalWindow, let approval = self.pendingApproval,
               window.attachedSheet === approval.alert.window, event.window === approval.alert.window {
                if event.type == .keyDown && event.keyCode == 53 { self.cancel(); return nil }
                return event
            }
            if MCPService.shared.managementVisible, self.pendingApproval != nil,
               event.type == .keyDown, event.keyCode == 53 {
                self.cancel()
                return nil
            }
            guard self.active != nil || self.handoffOwner != nil else { return event }
            if MCPService.shared.managementVisible, self.pendingApproval != nil,
               self.active != nil, event.type == .keyDown {
                let shortcuts = event.modifierFlags.intersection([.command, .control, .option])
                if shortcuts == [.control, .option], NSWorkspace.shared.isVoiceOverEnabled { return event }
                return shortcuts.isEmpty && [48, 49, 36, 76].contains(event.keyCode) ? event : nil
            }
            if self.active == nil {
                if event.type == .keyDown && event.keyCode == 53 { self.cancel() }
                return nil
            }
            if event.type == .keyDown { return self.handleLockedKey(event) }
            guard let view = event.window?.contentView,
                  view.bounds.contains(view.convert(event.locationInWindow, from: nil)) else { return nil }
            return event
        }
    }

    private func removeMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func finish(_ round: Round, library: MCPWorkLibrary) throws -> [String: Any] {
        let context = library.context
        var result: [String: Any] = ["result": "committed", "workID": round.id.uuidString,
                                      "songCount": round.delta.songs.count, "folderCount": round.delta.affectedFolderCount]
        guard round.delta.changed else {
            result["result"] = "unchanged"
            complete(round, with: result)
            return result
        }
        let issues = MCPCreation.issues(round.creation, delta: round.delta, copies: round.copies)
        if !issues.isEmpty {
            renewLease()
            return ["result": "needs_revision", "workID": round.id.uuidString,
                    "issues": Array(issues.prefix(50)), "issueCount": issues.count]
        }
        do {
            guard !context.hasChanges else { throw MCPWorkError.conflict }
            let data = try Data(contentsOf: round.file)
            let opened = try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: round.key,
                                          authenticating: Data(round.id.uuidString.utf8))
            var delta = try JSONDecoder().decode(MCPWorkLibrary.Delta.self, from: opened)
            guard delta == round.delta else { throw MCPWorkError.backup_unavailable }
            try library.validateScope(delta)
            try MCPWorkApply.validate(delta, undo: false, context: context)
            var sealedReceipt = data
            var receiptNeedsReseal = false
            if !delta.restoredPositions.isEmpty || !delta.restoredFolderPositions.isEmpty {
                try MCPWorkApply.captureRollbackOrder(in: &delta, context: context)
                receiptNeedsReseal = true
            }
            if delta.approvedFolderSubtrees != nil {
                // 批准后子树漂移快照仅用于提交前校验，验证通过后移出持久化回执以保持紧凑。
                delta.approvedFolderSubtrees = nil
                receiptNeedsReseal = true
            }
            if receiptNeedsReseal {
                sealedReceipt = try seal(delta, id: round.id, key: round.key)
            }
            let receipts = try context.fetch(FetchDescriptor<MCPWorkReceipt>(sortBy: [SortDescriptor(\.completedAt, order: .reverse)]))
            let receipt = MCPWorkReceipt(id: round.id, libraryVersion: libraryVersion, source: MCPWorkReceipt.sourceRecord(round.owner.source, session: round.owner.session),
                                         completedAt: Date(), sealed: sealedReceipt, songCount: delta.songs.count, folderCount: delta.affectedFolderCount)
            do {
                try MCPWorkApply.apply(delta, undo: false, context: context)
                context.insert(receipt)
                for old in receipts.dropFirst(Self.retained - 1) { context.delete(old) }
                try context.save()
            } catch {
                context.rollback()
                throw error
            }
            latestCommit = receipt.completedAt
            textActions.removeAll()
            MCPService.shared.recordActivity(
                source: round.owner.source, action: .workCommitted, outcome: .succeeded,
                songCount: delta.songs.count, folderCount: delta.affectedFolderCount
            )
        } catch {
            complete(round, with: MCPProtocol.status("cancelled"))
            throw error
        }
        complete(round, with: result)
        return result
    }

    private func complete(_ round: Round, with result: [String: Any]) {
        if let request = pendingApproval, request.workID == round.id {
            closeApproval(request, status: "cancelled")
        }
        if result["result"] as? String == "cancelled" {
            MCPService.shared.recordActivity(source: round.owner.source, action: .workCancelled, outcome: .cancelled)
        }
        ended.append(Ended(id: round.id, turn: round.turn, owner: round.owner, result: result))
        if ended.count > 128 { ended.removeFirst(ended.count - 128) }
        active = nil
        lease?.cancel()
        lease = nil
        leaseDeadline = nil
        removeMonitor()
        try? FileManager.default.removeItem(at: round.file)
        progress = nil
        let focus = savedEditors
        savedEditors.removeAll()
        DispatchQueue.main.async { [weak self] in
            guard self?.isLocked == false else { return }
            focus.forEach { $0.restore() }
        }
    }

    private func renewLease() {
        lease?.cancel()
        let deadline = ContinuousClock.now.advanced(by: .seconds(120))
        leaseDeadline = deadline
        lease = Task { [weak self] in
            do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
            guard let self, self.leaseDeadline == deadline else { return }
            self.expireRound()
        }
    }

    private func expireRound() {
        if let request = pendingApproval, request.workID == active?.id, request.workID != nil {
            resolveApproval(request.id, decision: "expired")
        } else {
            cancel()
        }
    }

    private func seal(_ round: Round) throws -> Data {
        try seal(round.delta, id: round.id, key: round.key)
    }

    private func seal(_ delta: MCPWorkLibrary.Delta, id: UUID, key: SymmetricKey) throws -> Data {
        let encoded = try MCPWorkLibrary.encode(delta)
        guard encoded.count <= Self.journalLimit else { throw MCPWorkError.backup_too_large }
        guard let data = try AES.GCM.seal(encoded, using: key,
                                          authenticating: Data(id.uuidString.utf8)).combined else {
            throw MCPWorkError.backup_unavailable
        }
        return data
    }

    #if DEBUG
    func blockBackupForProbe(_ blocked: Bool) throws {
        let file = try Self.journalDirectory().appendingPathComponent("blocked")
        if blocked { try Data().write(to: file, options: [.atomic]) }
        else if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
    }

    func omitRollbackOrderForProbe(sharedPositionsOnly: Bool, foldersOnly: Bool = false) throws {
        guard let receipt = latestReceipt(), let context = container?.mainContext else {
            throw MCPWorkError.unavailable_or_missing
        }
        var delta = try decodeReceipt(receipt)
        if foldersOnly {
            if !sharedPositionsOnly { delta.rollbackFolderNeighbors = nil }
            delta.rollbackFolderSharedPositions = nil
        } else {
            if !sharedPositionsOnly {
                delta.rollbackNeighbors = nil
                delta.rollbackFolderNeighbors = nil
            }
            delta.rollbackSharedPositions = nil
            delta.rollbackFolderSharedPositions = nil
        }
        let key = try Self.vaultKey(in: Self.journalDirectory())
        receipt.sealed = try seal(delta, id: receipt.id, key: key)
        try context.save()
    }
    #endif

    private static func journalDirectory() throws -> URL {
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                  appropriateFor: nil, create: true)
        var directory = support.appendingPathComponent("SimpleMelody/MCP/Work", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        return directory
    }

    private static func vaultKey(in directory: URL) throws -> SymmetricKey {
        guard let bundle = Bundle.main.bundleIdentifier else { throw MCPWorkError.backup_unavailable }
        let url = directory.appendingPathComponent("key-id")
        let vault = MCPKeychain(service: bundle + ".mcp.work")
        if FileManager.default.fileExists(atPath: url.path) {
            guard let id = UUID(uuidString: try String(contentsOf: url, encoding: .utf8)) else {
                throw MCPWorkError.backup_unavailable
            }
            return SymmetricKey(data: try vault.read(id))
        }
        let id = UUID()
        let bytes = try vault.create(id)
        do { try Data(id.uuidString.utf8).write(to: url, options: [.atomic]) }
        catch { try? vault.remove(id); throw error }
        return SymmetricKey(data: bytes)
    }

    private func cleanDrafts() {
        guard let directory = try? Self.journalDirectory(),
              let entries = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
        for entry in entries where entry.pathExtension == "draft" { try? FileManager.default.removeItem(at: entry) }
    }

    func resetApprovalThrottle() {
        approvalThrottle = ApprovalThrottle()
    }

    private func secondsUntil(_ deadline: ContinuousClock.Instant, from now: ContinuousClock.Instant) -> Int {
        let delta = now.duration(to: deadline)
        let seconds = Double(delta.components.seconds) + Double(delta.components.attoseconds) / 1_000_000_000_000_000_000.0
        return max(1, Int(ceil(seconds)))
    }

    private func activeRateLimitReply(for source: MCPClientIdentity, action: MCPActivityAction) -> [String: Any]? {
        let now = ContinuousClock.now
        var state = approvalThrottle
        guard let until = state.cooldownUntil else { return nil }
        if until > now {
            MCPService.shared.recordActivity(source: source, action: action, outcome: .rateLimited)
            return ["result": "rate_limited", "retryAfterSeconds": secondsUntil(until, from: now)]
        }
        state.cooldownUntil = nil
        approvalThrottle = state
        return nil
    }

    @discardableResult
    private func recordApprovalStrike(for source: MCPClientIdentity, logAction: MCPActivityAction? = nil) -> [String: Any]? {
        let now = ContinuousClock.now
        var state = approvalThrottle
        state.strikes = state.strikes.filter { $0.duration(to: now) < approvalThrottleWindow }
        state.strikes.append(now)
        if state.strikes.count >= approvalThrottleLimit {
            let until = now.advanced(by: approvalThrottleCooldown)
            state.cooldownUntil = until
            state.strikes.removeAll()
            approvalThrottle = state
            if let logAction {
                MCPService.shared.recordActivity(source: source, action: logAction, outcome: .rateLimited)
            }
            return ["result": "rate_limited", "retryAfterSeconds": secondsUntil(until, from: now)]
        }
        approvalThrottle = state
        return nil
    }

    private func checkPendingConflictOrRateLimit(source: MCPClientIdentity, action: MCPActivityAction,
                                                 inWorkRound round: Round?) -> [String: Any]? {
        if pendingApproval != nil {
            if let throttled = recordApprovalStrike(for: source, logAction: action) { return throttled }
            return MCPProtocol.status(round != nil ? "approval_pending" : "busy")
        }
        if let throttled = activeRateLimitReply(for: source, action: action) {
            if let round { complete(round, with: MCPProtocol.status("cancelled")) }
            return throttled
        }
        return nil
    }

    private func approvalReply(_ status: String, id: UUID) -> [String: Any] {
        ["result": status, "requestID": id.uuidString]
    }

    private func requestTrash(_ round: Round, args: [String: Any], library: MCPWorkLibrary,
                              isCurrent: @escaping () -> Bool) throws -> [String: Any] {
        try MCPWorkLibrary.keys(args, ["workID", "mutationID", "targets", "reason"])
        let mutation = try MCPWorkLibrary.id(args["mutationID"])
        let signature = SHA256.hash(data: try JSONSerialization.data(withJSONObject: ["tool": "song_trash_request", "args": args],
                                                                     options: [.sortedKeys]))
        if let previous = round.mutations[mutation] {
            guard previous.signature == signature else { throw MCPWorkError.conflict }
            return previous.response
        }
        if let blocked = checkPendingConflictOrRateLimit(source: round.owner.source, action: .approvalTrash, inWorkRound: round) {
            return blocked
        }
        guard round.mutations.count < 200 else { return MCPProtocol.status("work_limit") }
        let targets = try library.trashTargets(args["targets"], delta: round.delta)
        let label = L("移到回收站")
        let lines = try targets.map { item in try trashApprovalLine(item, library: library, delta: round.delta) }
        let title = targets.count == 1 ? L("mcp.trash.confirm.one") : "mcp.trash.confirm.many".localized(with: targets.count)
        let reason = try Self.approvalReason(args["reason"])
        let alert = makeApproval(title: title, button: label, permit: library.permit, detail: reason, lines: lines)
        let summaries = try targets.map { item in
            let saved = try library.song(item.id, delta: .init())
            let savedCounts = Self.approvalCounts(sections: saved.sections.count, ideas: saved.ideas.count)
            let draftCounts = Self.approvalCounts(sections: item.sections.count, ideas: item.ideas.count)
            let details = savedCounts == draftCounts
                ? [savedCounts]
                : ["\(L("正式曲库")) · \(savedCounts)", "\(L("本轮草稿")) · \(draftCounts)"]
            return try approvalSongTarget(.trashSongs, kind: .song, saved: saved,
                                          draft: item, count: 1, library: library, delta: round.delta,
                                          destinationPath: "/\(L("回收站"))", detailLines: details,
                                          actionLabel: L("mcp.approval.item.trash_song"))
        }
        let workID = round.id
        let request = PendingApproval(owner: round.owner, workID: workID, receiptID: nil, action: .approvalTrash,
                                      songCount: targets.count, folderCount: nil, alert: alert, permit: library.permit,
                                      scopeLabel: scopeDisplayLabel(library.permit.scope, context: library.context),
                                      targets: summaries, reason: reason, isCurrent: isCurrent) { [weak self] in
            guard let self, var active = self.active, active.id == workID else { throw MCPWorkError.conflict }
            try library.stageTrash(targets, delta: &active.delta)
            try self.seal(active).write(to: active.file, options: [.atomic])
            self.active = active
            self.progress = Progress(source: active.owner.source, songCount: active.delta.songs.count, folderCount: active.delta.affectedFolderCount)
            self.renewLease()
            return "approved_staged"
        }
        let answer = approvalReply("pending", id: request.id)
        var updated = round
        updated.mutations[mutation] = Mutation(signature: signature, response: answer)
        active = updated
        renewLease()
        queueApproval(request)
        return answer
    }

    private func requestSectionDeletion(_ round: Round, args: [String: Any], library: MCPWorkLibrary,
                                        isCurrent: @escaping () -> Bool) throws -> [String: Any] {
        try MCPWorkLibrary.keys(args, ["workID", "mutationID", "targets", "reason"])
        let mutation = try MCPWorkLibrary.id(args["mutationID"])
        let signature = SHA256.hash(data: try JSONSerialization.data(withJSONObject: [
            "tool": MCPProtocol.Tool.deleteSections.rawValue, "args": args
        ], options: [.sortedKeys]))
        if let previous = round.mutations[mutation] {
            guard previous.signature == signature else { throw MCPWorkError.conflict }
            return previous.response
        }
        if pendingApproval != nil {
            if let throttled = recordApprovalStrike(for: round.owner.source, logAction: .approvalDeleteSections) {
                return throttled
            }
            return MCPProtocol.status("approval_pending")
        }
        guard round.mutations.count < 200 else { return MCPProtocol.status("work_limit") }
        do {
            let detail = try Self.approvalReason(args["reason"])
            let targets = try library.sectionDeletionTargets(args["targets"], delta: round.delta)
            let apply: () throws -> String = { [weak self] in
                guard let self, isCurrent(), var current = self.active, current.id == round.id else {
                    throw MCPWorkError.conflict
                }
                try library.stageSectionDeletion(targets, delta: &current.delta)
                try self.seal(current).write(to: current.file, options: [.atomic])
                self.active = current
                self.progress = Progress(source: current.owner.source, songCount: current.delta.songs.count,
                                         folderCount: current.delta.affectedFolderCount)
                self.renewLease()
                return "approved_staged"
            }
            if targets.allSatisfy({ library.permit.automatic.contains($0.permission) }) {
                _ = try apply()
                MCPService.shared.recordActivity(source: round.owner.source, action: .approvalDeleteSections,
                                                 outcome: .approved, songCount: targets.count)
                let reply = MCPProtocol.status("approved_staged")
                active?.mutations[mutation] = Mutation(signature: signature, response: reply)
                return reply
            }
            if let throttled = activeRateLimitReply(for: round.owner.source, action: .approvalDeleteSections) {
                complete(round, with: MCPProtocol.status("cancelled"))
                return throttled
            }
            let lines = try targets.map { try sectionDeletionLine($0, library: library, delta: round.delta) }
            let allClearing = !targets.isEmpty && targets.allSatisfy { $0.permission == .clearSections }
            let alertTitle = allClearing ? L("mcp.approval.alert.clear_sections") : L("批准删除歌词段落？")
            let alertButton = allClearing ? L("mcp.approval.button.clear_sections") : L("允许删除段落")
            let alert = makeApproval(title: alertTitle, button: alertButton,
                                     permit: library.permit, detail: detail, lines: lines)
            let summaries = try targets.map { target in
                let action: MCPApprovalAction = target.permission == .clearSections ? .clearSections : .deleteSections
                let badge = target.permission == .clearSections ? L("mcp.approval.action.clear_sections") : L("申请删除段落")
                return try approvalSongTarget(action, kind: .section, saved: target.savedSong,
                                              draft: target.song, count: target.sections.count,
                                              library: library, delta: round.delta,
                                              detailLines: Self.sectionDeletionDetails(for: target),
                                              actionLabel: badge)
            }
            let request = PendingApproval(owner: round.owner, workID: round.id, receiptID: nil,
                                          action: .approvalDeleteSections, songCount: targets.count, folderCount: nil,
                                          alert: alert, permit: library.permit,
                                          scopeLabel: scopeDisplayLabel(library.permit.scope, context: library.context),
                                          targets: summaries, reason: detail,
                                          isCurrent: isCurrent, apply: apply)
            let reply = approvalReply("pending", id: request.id)
            active?.mutations[mutation] = Mutation(signature: signature, response: reply)
            renewLease()
            queueApproval(request)
            return reply
        } catch {
            complete(round, with: MCPProtocol.status("cancelled"))
            throw error
        }
    }

    private func sectionDeletionLine(_ target: MCPWorkLibrary.SectionDeletion, library: MCPWorkLibrary,
                                     delta: MCPWorkLibrary.Delta) throws -> String {
        let draft = target.song
        var lines = [try approvalLine(draft, action: target.permission.title, context: library.context, delta: delta)]
        if let saved = target.savedSong, saved.title != draft.title || saved.folderID != draft.folderID {
            let path = try MCPWorkLibrary.displayLocation(saved, delta: .init(), context: library.context)
            lines.insert(approvalSummary(saved, path: path, label: L("正式曲库")), at: 0)
        }
        lines.append(contentsOf: Self.sectionDeletionDetails(for: target))
        return lines.joined(separator: "\n")
    }

    private static func sectionDeletionDetails(for target: MCPWorkLibrary.SectionDeletion) -> [String] {
        let draft = target.song
        let sections = target.sections
        let removed = Set(sections.map(\.id))
        let savedSections = target.savedSong?.sections.filter { removed.contains($0.id) } ?? []
        let savedNames = Dictionary(uniqueKeysWithValues: savedSections.map { ($0.id, Self.approvalSectionName($0)) })
        let draftImpact = Self.sectionDeletionImpact(sections)
        var lines: [String] = []
        if target.savedSong != nil, Self.sectionDeletionImpact(savedSections) != draftImpact {
            lines.append(L("正式曲库") + " · " + Self.sectionDeletionImpact(savedSections))
            lines.append(L("本轮草稿") + " · " + draftImpact)
        } else {
            lines.append(draftImpact)
        }
        lines += draft.sections.enumerated().compactMap { index, section in
            guard removed.contains(section.id) else { return nil }
            let name = Self.approvalSectionName(section)
            let item = "\(index + 1). \(name)"
            if let saved = savedNames[section.id], saved != name { return item + " (\(L("正式曲库")) · \(saved))" }
            return item
        }
        return lines
    }

    private static func sectionDeletionImpact(_ sections: [SongContentSnapshot.Section]) -> String {
        L("移除段落 %d · 译文 %d · 笔记 %d · 注音 %d").localized(
            with: sections.count, sections.filter { !$0.translation.isEmpty }.count,
            sections.filter { !$0.notes.isEmpty }.count, sections.reduce(0) { $0 + $1.annotations.count })
    }

    private static func approvalSectionName(_ section: SongContentSnapshot.Section) -> String {
        let type = SectionTypePreset.find(named: section.typeName)?.localizedName ?? section.typeName
        return approvalText(section.customName.isEmpty ? type : section.customName, max: 100)
    }

    private func requestAnnotationDeletion(_ round: Round, args: [String: Any], library: MCPWorkLibrary,
                                           isCurrent: @escaping () -> Bool) throws -> [String: Any] {
        try MCPWorkLibrary.keys(args, ["workID", "mutationID", "targets", "reason"])
        let mutation = try MCPWorkLibrary.id(args["mutationID"])
        let signature = SHA256.hash(data: try JSONSerialization.data(withJSONObject: [
            "tool": MCPProtocol.Tool.deleteAnnotations.rawValue, "args": args
        ], options: [.sortedKeys]))
        if let previous = round.mutations[mutation] {
            guard previous.signature == signature else { throw MCPWorkError.conflict }
            return previous.response
        }
        if let blocked = checkPendingConflictOrRateLimit(source: round.owner.source, action: .approvalDeleteAnnotations, inWorkRound: round) {
            return blocked
        }
        guard round.mutations.count < 200 else { return MCPProtocol.status("work_limit") }
        do {
            let detail = try Self.approvalReason(args["reason"])
            let targets = try library.annotationDeletionTargets(args["targets"], delta: round.delta)
            let apply: () throws -> String = { [weak self] in
                guard let self, isCurrent(), var current = self.active, current.id == round.id else {
                    throw MCPWorkError.conflict
                }
                try library.stageAnnotationDeletion(targets, delta: &current.delta)
                try self.seal(current).write(to: current.file, options: [.atomic])
                self.active = current
                self.progress = Progress(source: current.owner.source, songCount: current.delta.songs.count,
                                         folderCount: current.delta.affectedFolderCount)
                self.renewLease()
                return "approved_staged"
            }
            let lines = try targets.map { try annotationDeletionLine($0, library: library, delta: round.delta) }
            let alert = makeApproval(title: L("批准删除注音？"), button: L("允许删除注音"),
                                     permit: library.permit, detail: detail, lines: lines)
            let uniqueSongs = Set(targets.map(\.song.id)).count
            let summaries = try targets.map { target in
                try approvalSongTarget(.deleteAnnotations, kind: .annotation, saved: target.savedSong,
                                       draft: target.song, count: target.annotations.count,
                                       library: library, delta: round.delta,
                                       detailLines: Self.annotationDeletionDetails(for: target),
                                       actionLabel: L("申请删除注音"))
            }
            let request = PendingApproval(owner: round.owner, workID: round.id, receiptID: nil,
                                          action: .approvalDeleteAnnotations, songCount: uniqueSongs, folderCount: nil,
                                          alert: alert, permit: library.permit,
                                          scopeLabel: scopeDisplayLabel(library.permit.scope, context: library.context),
                                          targets: summaries, reason: detail,
                                          isCurrent: isCurrent, apply: apply)
            let reply = approvalReply("pending", id: request.id)
            active?.mutations[mutation] = Mutation(signature: signature, response: reply)
            renewLease()
            queueApproval(request)
            return reply
        } catch {
            complete(round, with: MCPProtocol.status("cancelled"))
            throw error
        }
    }

    private func annotationDeletionLine(_ target: MCPWorkLibrary.AnnotationDeletion, library: MCPWorkLibrary,
                                        delta: MCPWorkLibrary.Delta) throws -> String {
        let draft = target.song
        var lines = [try approvalLine(draft, action: L("删除注音"), context: library.context, delta: delta)]
        if let saved = target.savedSong, saved.title != draft.title || saved.folderID != draft.folderID {
            let path = try MCPWorkLibrary.displayLocation(saved, delta: .init(), context: library.context)
            lines.insert(approvalSummary(saved, path: path, label: L("正式曲库")), at: 0)
        }
        lines.append(contentsOf: Self.annotationDeletionDetails(for: target))
        return lines.joined(separator: "\n")
    }

    private static func annotationDeletionDetails(for target: MCPWorkLibrary.AnnotationDeletion) -> [String] {
        let draft = target.song
        let sectionIndex = (draft.sections.firstIndex(where: { $0.id == target.section.id }) ?? 0) + 1
        let sectionName = Self.approvalSectionName(target.section)
        var sectionHeader = "\(sectionIndex). \(sectionName)"
        if let savedSec = target.savedSection {
            let savedName = Self.approvalSectionName(savedSec)
            if savedName != sectionName { sectionHeader += " (\(L("正式曲库")) · \(savedName))" }
        }
        var lines = [sectionHeader]
        let removedIDs = Set(target.annotations.map(\.id))
        let savedMatched = target.savedSection?.annotations.filter { removedIDs.contains($0.id) } ?? []
        let draftImpact = L("移除注音 %d").localized(with: target.annotations.count)
        if target.savedSong != nil, savedMatched.count != target.annotations.count {
            lines.append(L("正式曲库") + " · " + L("移除注音 %d").localized(with: savedMatched.count))
            lines.append(L("本轮草稿") + " · " + draftImpact)
        } else {
            lines.append(draftImpact)
        }
        for (idx, ann) in target.annotations.enumerated() {
            let orig = Self.approvalText(ann.original, max: 60)
            let ruby = Self.approvalText(ann.phonetic, max: 60)
            let lang = Self.approvalText(ann.language, max: 20)
            lines.append("\(idx + 1). \(orig) → \(ruby) (\(lang))")
        }
        return lines
    }

    private func requestIdeaDeletion(_ round: Round, args: [String: Any], library: MCPWorkLibrary,
                                     isCurrent: @escaping () -> Bool) throws -> [String: Any] {
        try MCPWorkLibrary.keys(args, ["workID", "mutationID", "targets", "reason"])
        let mutation = try MCPWorkLibrary.id(args["mutationID"])
        let signature = SHA256.hash(data: try JSONSerialization.data(withJSONObject: [
            "tool": MCPProtocol.Tool.deleteIdeas.rawValue, "args": args
        ], options: [.sortedKeys]))
        if let previous = round.mutations[mutation] {
            guard previous.signature == signature else { throw MCPWorkError.conflict }
            return previous.response
        }
        if let blocked = checkPendingConflictOrRateLimit(source: round.owner.source, action: .approvalDeleteIdeas, inWorkRound: round) {
            return blocked
        }
        guard round.mutations.count < 200 else { return MCPProtocol.status("work_limit") }
        do {
            let detail = try Self.approvalReason(args["reason"])
            let targets = try library.ideaDeletionTargets(args["targets"], delta: round.delta)
            let apply: () throws -> String = { [weak self] in
                guard let self, isCurrent(), var current = self.active, current.id == round.id else {
                    throw MCPWorkError.conflict
                }
                try library.stageIdeaDeletion(targets, delta: &current.delta)
                try self.seal(current).write(to: current.file, options: [.atomic])
                self.active = current
                self.progress = Progress(source: current.owner.source, songCount: current.delta.songs.count,
                                         folderCount: current.delta.affectedFolderCount)
                self.renewLease()
                return "approved_staged"
            }
            let lines = try targets.map { try ideaDeletionLine($0, library: library, delta: round.delta) }
            let alert = makeApproval(title: L("批准删除灵感？"), button: L("允许删除灵感"),
                                     permit: library.permit, detail: detail, lines: lines)
            let summaries = try targets.map { target in
                try approvalSongTarget(.deleteIdeas, kind: .idea, saved: target.savedSong,
                                       draft: target.song, count: target.ideas.count,
                                       library: library, delta: round.delta,
                                       detailLines: Self.ideaDeletionDetails(for: target),
                                       actionLabel: L("申请删除灵感"))
            }
            let request = PendingApproval(owner: round.owner, workID: round.id, receiptID: nil,
                                          action: .approvalDeleteIdeas, songCount: targets.count, folderCount: nil,
                                          alert: alert, permit: library.permit,
                                          scopeLabel: scopeDisplayLabel(library.permit.scope, context: library.context),
                                          targets: summaries, reason: detail,
                                          isCurrent: isCurrent, apply: apply)
            let reply = approvalReply("pending", id: request.id)
            active?.mutations[mutation] = Mutation(signature: signature, response: reply)
            renewLease()
            queueApproval(request)
            return reply
        } catch {
            complete(round, with: MCPProtocol.status("cancelled"))
            throw error
        }
    }

    private func ideaDeletionLine(_ target: MCPWorkLibrary.IdeaDeletion, library: MCPWorkLibrary,
                                  delta: MCPWorkLibrary.Delta) throws -> String {
        let draft = target.song
        var lines = [try approvalLine(draft, action: L("删除灵感"), context: library.context, delta: delta)]
        if let saved = target.savedSong, saved.title != draft.title || saved.folderID != draft.folderID {
            let path = try MCPWorkLibrary.displayLocation(saved, delta: .init(), context: library.context)
            lines.insert(approvalSummary(saved, path: path, label: L("正式曲库")), at: 0)
        }
        lines.append(contentsOf: Self.ideaDeletionDetails(for: target))
        return lines.joined(separator: "\n")
    }

    private static func ideaDeletionDetails(for target: MCPWorkLibrary.IdeaDeletion) -> [String] {
        let draft = target.song
        let removedIDs = Set(target.ideas.map(\.id))
        let savedMatched = target.savedSong?.ideas.filter { removedIDs.contains($0.id) } ?? []
        let savedTypes = Dictionary(uniqueKeysWithValues: savedMatched.map { ($0.id, Self.approvalIdeaType($0)) })
        let draftImpact = L("移除灵感 %d").localized(with: target.ideas.count)
        var lines: [String] = []
        if target.savedSong != nil, savedMatched.count != target.ideas.count {
            lines.append(L("正式曲库") + " · " + L("移除灵感 %d").localized(with: savedMatched.count))
            lines.append(L("本轮草稿") + " · " + draftImpact)
        } else {
            lines.append(draftImpact)
        }
        lines += draft.ideas.enumerated().compactMap { index, idea in
            guard removedIDs.contains(idea.id) else { return nil }
            let typeLabel = Self.approvalIdeaType(idea)
            let preview = Self.approvalText(idea.content.replacingOccurrences(of: "\n", with: " "), max: 80)
            var item = "\(index + 1). \(typeLabel)"
            if !preview.isEmpty { item += " · \(preview)" }
            if let savedType = savedTypes[idea.id], savedType != typeLabel {
                item += " (\(L("正式曲库")) · \(savedType))"
            }
            return item
        }
        return lines
    }

    private static func approvalIdeaType(_ idea: SongContentSnapshot.Idea) -> String {
        let label = IdeaTypePreset.find(named: idea.ideaType)?.localizedName ?? idea.ideaType
        return approvalText(label, max: 60)
    }

    private func requestFolderDeletion(_ round: Round, args: [String: Any], library: MCPWorkLibrary,
                                       isCurrent: @escaping () -> Bool) throws -> [String: Any] {
        try MCPWorkLibrary.keys(args, ["workID", "mutationID", "mode", "targets", "reason"])
        let mutation = try MCPWorkLibrary.id(args["mutationID"])
        let signature = SHA256.hash(data: try JSONSerialization.data(withJSONObject: [
            "tool": MCPProtocol.Tool.deleteFolders.rawValue, "args": args
        ], options: [.sortedKeys]))
        if let previous = round.mutations[mutation] {
            guard previous.signature == signature else { throw MCPWorkError.conflict }
            return previous.response
        }
        if let blocked = checkPendingConflictOrRateLimit(source: round.owner.source, action: .approvalDeleteFolders, inWorkRound: round) {
            return blocked
        }
        guard round.mutations.count < 200 else { return MCPProtocol.status("work_limit") }
        do {
            guard let modeRaw = args["mode"] as? String,
                  let mode = MCPWorkLibrary.FolderDeleteMode(rawValue: modeRaw) else {
                throw MCPWorkError.invalid_arguments
            }
            let detail = try Self.approvalReason(args["reason"])
            let targets = try library.folderDeletionTargets(mode: mode, parameters: args["targets"], delta: round.delta)
            let apply: () throws -> String = { [weak self] in
                guard let self, isCurrent(), var current = self.active, current.id == round.id else {
                    throw MCPWorkError.conflict
                }
                try library.stageFolderDeletion(targets, delta: &current.delta)
                try self.seal(current).write(to: current.file, options: [.atomic])
                self.active = current
                self.progress = Progress(source: current.owner.source, songCount: current.delta.songs.count,
                                         folderCount: current.delta.affectedFolderCount)
                self.renewLease()
                return "approved_staged"
            }
            let lines = try targets.map { try folderDeletionLine($0, library: library, delta: round.delta) }
            let title = mode == .disband ? L("批准解散文件夹？") : L("批准删除文件夹并移内容入回收站？")
            let button = mode == .disband ? L("允许解散文件夹") : L("允许删除并移入回收站")
            let alert = makeApproval(title: title, button: button, permit: library.permit, detail: detail, lines: lines)
            let totalFolders = targets.reduce(0) { $0 + ($1.mode == .disband ? 1 : $1.subtreeFolders.count) }
            let totalSongs = targets.reduce(0) { $0 + ($1.mode == .disband ? $1.directSongs.count : $1.subtreeSongs.count) }
            let summaries = try targets.flatMap { target -> [MCPApprovalTargetSummary] in
                let savedFolderPath = try target.savedFolder.map {
                    Self.approvalText(try MCPWorkLibrary.displayFolderPath($0.id, delta: .init(), context: library.context), max: 300)
                }
                let draftFolderPath = Self.approvalText(
                    try MCPWorkLibrary.displayFolderPath(target.folder.id, delta: round.delta, context: library.context),
                    max: 300
                )
                switch target.mode {
                case .disband:
                    let destPath = Self.approvalText(
                        try MCPWorkLibrary.displayFolderPath(target.destinationParentID, delta: round.delta, context: library.context),
                        max: 300
                    )
                    let rootSummary = MCPApprovalTargetSummary(
                        action: .disbandFolders,
                        kind: .folder,
                        savedLabel: target.savedFolder.map { Self.approvalText($0.name, max: 120) },
                        savedPath: savedFolderPath,
                        draftLabel: Self.approvalText(target.folder.name, max: 120),
                        draftPath: draftFolderPath,
                        itemCount: 1,
                        destinationPath: destPath,
                        detailLines: [
                            L("移至目的地 %@").localized(with: destPath),
                            L("移除文件夹 %d · 上移子文件夹 %d · 上移歌曲 %d").localized(
                                with: 1, target.directSubfolders.count, target.directSongs.count)
                        ],
                        actionLabel: L("解散文件夹")
                    )
                    let subfolderSummaries = try target.directSubfolders.map { sub -> MCPApprovalTargetSummary in
                        let subSaved = target.savedSubtreeFolders[sub.id]
                        let subSavedPath = try subSaved.map {
                            Self.approvalText(try MCPWorkLibrary.displayFolderPath($0.id, delta: .init(), context: library.context), max: 300)
                        }
                        let subDraftPath = Self.approvalText(
                            try MCPWorkLibrary.displayFolderPath(sub.id, delta: round.delta, context: library.context),
                            max: 300
                        )
                        return MCPApprovalTargetSummary(
                            action: .disbandFolders,
                            kind: .folder,
                            savedLabel: subSaved.map { Self.approvalText($0.name, max: 120) },
                            savedPath: subSavedPath,
                            draftLabel: Self.approvalText(sub.name, max: 120),
                            draftPath: subDraftPath,
                            itemCount: 1,
                            destinationPath: destPath,
                            detailLines: [],
                            actionLabel: L("mcp.approval.item.move_to_parent")
                        )
                    }
                    let songSummaries = try target.directSongs.map { song in
                        try approvalSongTarget(
                            .disbandFolders,
                            kind: .song,
                            saved: target.savedSubtreeSongs[song.id],
                            draft: song,
                            count: 1,
                            library: library,
                            delta: round.delta,
                            destinationPath: destPath,
                            detailLines: [Self.approvalCounts(sections: song.sections.count, ideas: song.ideas.count)],
                            actionLabel: L("mcp.approval.item.move_to_parent")
                        )
                    }
                    return [rootSummary] + subfolderSummaries + songSummaries
                case .trashContents:
                    let trashPath = "/\(L("回收站"))"
                    let rootSummary = MCPApprovalTargetSummary(
                        action: .trashFolderContents,
                        kind: .folder,
                        savedLabel: target.savedFolder.map { Self.approvalText($0.name, max: 120) },
                        savedPath: savedFolderPath,
                        draftLabel: Self.approvalText(target.folder.name, max: 120),
                        draftPath: draftFolderPath,
                        itemCount: target.subtreeFolders.count,
                        destinationPath: nil,
                        detailLines: [
                            L("删除文件夹 %d · 移入回收站歌曲 %d").localized(
                                with: target.subtreeFolders.count, target.subtreeSongs.count)
                        ],
                        actionLabel: L("删除文件夹并移内容入回收站")
                    )
                    let nestedSubfolderSummaries = try target.subtreeFolders
                        .filter { $0.id != target.folder.id }
                        .map { sub -> MCPApprovalTargetSummary in
                            let subSaved = target.savedSubtreeFolders[sub.id]
                            let subSavedPath = try subSaved.map {
                                Self.approvalText(try MCPWorkLibrary.displayFolderPath($0.id, delta: .init(), context: library.context), max: 300)
                            }
                            let subDraftPath = Self.approvalText(
                                try MCPWorkLibrary.displayFolderPath(sub.id, delta: round.delta, context: library.context),
                                max: 300
                            )
                            return MCPApprovalTargetSummary(
                                action: .trashFolderContents,
                                kind: .folder,
                                savedLabel: subSaved.map { Self.approvalText($0.name, max: 120) },
                                savedPath: subSavedPath,
                                draftLabel: Self.approvalText(sub.name, max: 120),
                                draftPath: subDraftPath,
                                itemCount: 1,
                                destinationPath: nil,
                                detailLines: [],
                                actionLabel: L("mcp.approval.item.delete_folder")
                            )
                        }
                    let songSummaries = try target.subtreeSongs.map { song in
                        try approvalSongTarget(
                            .trashFolderContents,
                            kind: .song,
                            saved: target.savedSubtreeSongs[song.id],
                            draft: song,
                            count: 1,
                            library: library,
                            delta: round.delta,
                            destinationPath: trashPath,
                            detailLines: [Self.approvalCounts(sections: song.sections.count, ideas: song.ideas.count)],
                            actionLabel: L("mcp.approval.item.trash_song")
                        )
                    }
                    return [rootSummary] + nestedSubfolderSummaries + songSummaries
                }
            }
            let request = PendingApproval(owner: round.owner, workID: round.id, receiptID: nil,
                                          action: .approvalDeleteFolders, songCount: totalSongs > 0 ? totalSongs : nil,
                                          folderCount: totalFolders, alert: alert, permit: library.permit,
                                          scopeLabel: scopeDisplayLabel(library.permit.scope, context: library.context),
                                          targets: summaries,
                                          reason: detail, isCurrent: isCurrent, apply: apply)
            let reply = approvalReply("pending", id: request.id)
            active?.mutations[mutation] = Mutation(signature: signature, response: reply)
            renewLease()
            queueApproval(request)
            return reply
        } catch {
            complete(round, with: MCPProtocol.status("cancelled"))
            throw error
        }
    }

    private func folderDeletionLine(_ target: MCPWorkLibrary.FolderDeletion, library: MCPWorkLibrary,
                                    delta: MCPWorkLibrary.Delta) throws -> String {
        let action = target.mode == .disband ? L("解散文件夹") : L("删除文件夹并移内容入回收站")
        let fullPath = try MCPWorkLibrary.displayFolderPath(target.folder.id, delta: delta, context: library.context)
        let name = Self.approvalText(target.folder.name, max: 120)
        var lines = ["\(action) · \(name)\n\(Self.approvalText(fullPath, max: 300))"]
        switch target.mode {
        case .disband:
            let destPath = try MCPWorkLibrary.displayFolderPath(target.destinationParentID, delta: delta, context: library.context)
            lines.append(L("移至目的地 %@").localized(with: Self.approvalText(destPath, max: 300)))
            lines.append(L("移除文件夹 %d · 上移子文件夹 %d · 上移歌曲 %d").localized(
                with: 1, target.directSubfolders.count, target.directSongs.count))
            for sub in target.directSubfolders {
                let subPath = try MCPWorkLibrary.displayFolderPath(sub.id, delta: delta, context: library.context)
                lines.append("• \(Self.approvalText(sub.name, max: 100)) · \(Self.approvalText(subPath, max: 240))")
            }
            for item in target.directSongs {
                let path = try MCPWorkLibrary.displayLocation(item, delta: delta, context: library.context)
                let counts = Self.approvalCounts(sections: item.sections.count, ideas: item.ideas.count)
                lines.append("• \(Self.approvalText(item.title, max: 120)) · \(Self.approvalText(path, max: 240)) · \(counts)")
            }
        case .trashContents:
            lines.append(L("删除文件夹 %d · 移入回收站歌曲 %d").localized(
                with: target.subtreeFolders.count, target.subtreeSongs.count))
            for sub in target.subtreeFolders where sub.id != target.folder.id {
                let subPath = try MCPWorkLibrary.displayFolderPath(sub.id, delta: delta, context: library.context)
                lines.append("• \(Self.approvalText(sub.name, max: 100)) · \(Self.approvalText(subPath, max: 240))")
            }
            for item in target.subtreeSongs {
                let saved = target.savedSubtreeSongs[item.id]
                let path = try MCPWorkLibrary.displayLocation(item, delta: delta, context: library.context)
                let counts = Self.approvalCounts(sections: item.sections.count, ideas: item.ideas.count)
                var row = "• \(Self.approvalText(item.title, max: 120)) · \(Self.approvalText(path, max: 240)) · \(counts)"
                if let saved, saved.title != item.title {
                    row += "\n  " + L("正式曲库") + " · " + Self.approvalText(saved.title, max: 120)
                }
                lines.append(row)
            }
        }
        return lines.joined(separator: "\n")
    }

    private func requestRollback(_ id: UUID, args: [String: Any], owner: Owner, library: MCPWorkLibrary,
                                 isCurrent: @escaping () -> Bool) throws -> [String: Any] {
        try MCPWorkLibrary.keys(args, ["workID", "reason"])
        guard !library.permit.writes.isEmpty else { throw MCPWorkError.permission_denied }
        guard !hasActiveImagine else { return MCPProtocol.status("busy") }
        if let existing = pendingApproval, existing.owner == owner, existing.receiptID == id {
            return approvalReply("pending", id: existing.id)
        }
        if let blocked = checkPendingConflictOrRateLimit(source: owner.source, action: .approvalRollback, inWorkRound: nil) {
            return blocked
        }
        guard !isLocked, NSApp.modalWindow == nil else { return MCPProtocol.status("busy") }
        guard canCommit(visibleEditors()) else { return MCPProtocol.status("input_in_progress") }
        let version = libraryVersion
        let descriptor = FetchDescriptor<MCPWorkReceipt>(predicate: #Predicate {
            $0.id == id && $0.libraryVersion == version
        })
        guard let receipt = try library.context.fetch(descriptor).first, receipt.belongs(to: owner.session) else {
            return MCPProtocol.status("unavailable_or_missing")
        }
        if receipt.rolledBackAt != nil { return MCPProtocol.status("rolled_back") }
        let delta = try decodeReceipt(receipt)
        try library.rollbackAllowed(delta)
        try MCPWorkApply.validate(delta, undo: true, context: library.context)
        let lines = try rollbackLines(delta, context: library.context)
        let label = L("回滚整轮")
        let detail = try Self.approvalReason(args["reason"])
        let alert = makeApproval(title: L("回滚 %@ 的整轮修改？").localized(with: owner.source.displayLabelWithVersion),
                                 button: label, permit: library.permit, detail: detail, lines: lines)
        let summaries = try rollbackTargets(id, delta: delta, context: library.context)
        let request = PendingApproval(owner: owner, workID: nil, receiptID: id, action: .approvalRollback,
                                      songCount: receipt.songCount > 0 ? receipt.songCount : nil,
                                      folderCount: receipt.folderCount > 0 ? receipt.folderCount : nil,
                                      alert: alert, permit: library.permit,
                                      scopeLabel: scopeDisplayLabel(library.permit.scope, context: library.context),
                                      targets: summaries, reason: detail,
                                      isCurrent: isCurrent) { [weak self] in
            guard let self, !self.isLocked else { throw MCPWorkError.conflict }
            guard !self.hasActiveImagine else { throw MCPWorkError.busy }
            guard self.canCommit(self.visibleEditors()) else { throw MCPWorkError.conflict }
            try library.rollbackAllowed(delta)
            try self.undo(receipt)
            return "rolled_back"
        }
        queueApproval(request)
        return approvalReply("pending", id: request.id)
    }

    private func requestSettings(_ args: [String: Any], owner: Owner, permit: MCPPermit,
                                 isCurrent: @escaping () -> Bool) throws -> [String: Any] {
        guard permit.canRequestSettings else { throw MCPWorkError.permission_denied }
        try MCPWorkLibrary.keys(args, ["mutationID", "key", "value", "reason"])
        let mutationID = try MCPWorkLibrary.id(args["mutationID"])
        let change = try SettingChange(key: args["key"], value: args["value"])
        let detail = try Self.approvalReason(args["reason"])
        let attempt = SettingsAttempt(mutationID: mutationID, signature: SHA256.hash(
            data: try JSONSerialization.data(withJSONObject: args, options: [.sortedKeys])))
        if let request = pendingApproval, request.owner == owner,
           let previous = request.settingsAttempt, previous.mutationID == mutationID {
            guard previous.signature == attempt.signature else { throw MCPWorkError.conflict }
            return approvalReply("pending", id: request.id)
        }
        if let result = approvalResults.last(where: { $0.owner == owner && $0.settingsAttempt?.mutationID == mutationID }) {
            guard result.settingsAttempt?.signature == attempt.signature else { throw MCPWorkError.conflict }
            return approvalReply(result.status, id: result.id)
        }
        if let blocked = checkPendingConflictOrRateLimit(source: owner.source, action: .approvalSettings, inWorkRound: nil) {
            return blocked
        }
        guard !isLocked, !hasActiveImagine, NSApp.modalWindow == nil else {
            return MCPProtocol.status("busy")
        }
        let baseline = change.current
        if baseline == change { return MCPProtocol.status("unchanged") }
        let alert = makeApproval(title: L("批准修改一般设置？"), button: L("应用此项设置"),
                                 permit: permit, detail: detail,
                                 lines: [change.title + "\n" + baseline.displayValue + " → " + change.displayValue])
        alert.buttons.first?.keyEquivalent = "\u{1b}"
        let request = PendingApproval(owner: owner, workID: nil, receiptID: nil, action: .approvalSettings,
                                      songCount: nil, folderCount: nil, alert: alert, permit: permit,
                                      scopeLabel: scopeDisplayLabel(permit.scope, context: container?.mainContext),
                                      targets: [.init(action: .changeGeneralSetting, kind: .setting, savedLabel: nil,
                                                      savedPath: nil, draftLabel: nil, draftPath: nil, itemCount: 1)],
                                      reason: detail, settingsChange: change.summary(from: baseline),
                                      settingsAttempt: attempt, isCurrent: isCurrent, apply: { [weak self] in
            guard let self, !self.isLocked, !self.hasActiveImagine else { throw MCPWorkError.busy }
            guard change.current == baseline else { throw MCPWorkError.conflict }
            change.apply()
            return "applied"
        })
        queueApproval(request)
        return approvalReply("pending", id: request.id)
    }

    private func trashApprovalLine(_ draft: SongContentSnapshot, library: MCPWorkLibrary,
                                   delta: MCPWorkLibrary.Delta) throws -> String {
        let official = try library.song(draft.id, delta: .init())
        let baseline = delta.beforeSongs[draft.id] ?? draft
        guard try MCPWorkLibrary.fingerprint(official) == MCPWorkLibrary.fingerprint(baseline) else {
            throw MCPWorkError.conflict
        }
        let officialPath = try MCPWorkLibrary.displayLocation(official, delta: .init(), context: library.context)
        let draftPath = try MCPWorkLibrary.displayLocation(draft, delta: delta, context: library.context)
        let officialLine = approvalSummary(official, path: officialPath, label: L("正式曲库"))
        let changed = draft.title != official.title || draft.folderID != official.folderID ||
            draft.sections.count != official.sections.count || draft.ideas.count != official.ideas.count
        let lines = changed
            ? [officialLine, approvalSummary(draft, path: draftPath, label: L("本轮草稿"))]
            : [officialLine]
        return lines.joined(separator: "\n")
    }

    private func approvalSummary(_ item: SongContentSnapshot, path: String, label: String) -> String {
        let title = Self.approvalText(item.title, max: 120)
        let counts = Self.approvalCounts(sections: item.sections.count, ideas: item.ideas.count)
        return "\(label)  \(title) · \(Self.approvalText(path, max: 300)) · \(counts)"
    }

    private static func approvalCounts(sections: Int, ideas: Int) -> String {
        let sectionText = sections == 1 ? L("mcp.count.section.one") : "mcp.count.section.many".localized(with: sections)
        let ideaText = ideas == 1 ? L("mcp.count.idea.one") : "mcp.count.idea.many".localized(with: ideas)
        return "\(sectionText) · \(ideaText)"
    }

    private func rollbackLines(_ delta: MCPWorkLibrary.Delta, context: ModelContext) throws -> [String] {
        var rows = [String]()
        for current in delta.songs.values.sorted(by: { $0.id.uuidString < $1.id.uuidString }) {
            let previous = delta.beforeSongs[current.id]
            let action = previous == nil ? L("移除本轮新建歌曲") :
                delta.approvedTrash?.contains(current.id) == true ? L("从回收站恢复") : L("还原歌曲")
            let targetSnapshot = previous ?? current
            let targetLocation = try MCPWorkLibrary.displayLocation(targetSnapshot, delta: delta, context: context,
                                                                    includeBeforeFolders: previous != nil)
            let counts = Self.approvalCounts(sections: targetSnapshot.sections.count, ideas: targetSnapshot.ideas.count)
            let title = Self.approvalText(targetSnapshot.title, max: 120)
            var line = "\(action) · \(title)"
            if let previous, previous.title != current.title || previous.folderID != current.folderID {
                let currentLocation = try MCPWorkLibrary.displayLocation(current, delta: delta, context: context)
                line += "\n\(Self.approvalText(currentLocation, max: 240)) → \(Self.approvalText(targetLocation, max: 240)) · \(counts)"
            } else {
                line += "\n\(Self.approvalText(targetLocation, max: 300)) · \(counts)"
            }
            rows.append(line)
        }
        for folder in delta.folders.values.sorted(by: { $0.id.uuidString < $1.id.uuidString }) {
            if let before = delta.beforeFolders?[folder.id] {
                let beforePath = try MCPWorkLibrary.displayFolderPath(before.id, delta: delta, context: context,
                                                                      includeBeforeFolders: true)
                rows.append(L("还原文件夹位置") + " · " + Self.approvalText(before.name, max: 100) + "\n" +
                            Self.approvalText(beforePath, max: 240))
            } else {
                rows.append(L("移除本轮新建文件夹") + " · " + Self.approvalText(folder.name, max: 100))
            }
        }
        for id in (delta.deletedFolders ?? []).sorted(by: { $0.uuidString < $1.uuidString }) {
            guard let before = delta.beforeFolders?[id] else { continue }
            let beforePath = try MCPWorkLibrary.displayFolderPath(before.id, delta: delta, context: context,
                                                                  includeBeforeFolders: true)
            rows.append(L("还原已删除文件夹") + " · " + Self.approvalText(before.name, max: 100) + "\n" +
                        Self.approvalText(beforePath, max: 240))
        }
        return rows
    }

    private func approvalLine(_ item: SongContentSnapshot, action: String, context: ModelContext,
                              delta: MCPWorkLibrary.Delta, includeBeforeFolders: Bool = false) throws -> String {
        let location = try MCPWorkLibrary.displayLocation(item, delta: delta, context: context,
                                                          includeBeforeFolders: includeBeforeFolders)
        let title = Self.approvalText(item.title, max: 120)
        let counts = Self.approvalCounts(sections: item.sections.count, ideas: item.ideas.count)
        return "\(action) · \(title)\n\(Self.approvalText(location, max: 300)) · \(counts)"
    }

    private static func approvalText(_ value: String, max: Int) -> String {
        let scalars = value.unicodeScalars.prefix(max).filter {
            $0.properties.generalCategory != .format && !CharacterSet.controlCharacters.contains($0)
        }
        return String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func rollbackTargets(_ workID: UUID, delta: MCPWorkLibrary.Delta,
                                 context: ModelContext) throws -> [MCPApprovalTargetSummary] {
        var targets = [MCPApprovalTargetSummary(action: .rollbackWork, kind: .workRound,
            savedLabel: workID.uuidString, savedPath: nil, draftLabel: nil, draftPath: nil, itemCount: 1)]
        let songs = delta.songs.values.sorted { $0.id.uuidString < $1.id.uuidString }
        for current in songs {
            let before = delta.beforeSongs[current.id]
            let songAction = before == nil ? L("移除本轮新建歌曲") :
                delta.approvedTrash?.contains(current.id) == true ? L("从回收站恢复") : L("还原歌曲")
            let targetSnapshot = before ?? current
            let currentPath = try MCPWorkLibrary.displayLocation(current, delta: delta, context: context)
            let restoredPath = try before.map {
                try MCPWorkLibrary.displayLocation($0, delta: delta, context: context, includeBeforeFolders: true)
            }
            let counts = Self.approvalCounts(sections: targetSnapshot.sections.count, ideas: targetSnapshot.ideas.count)
            targets.append(.init(action: .rollbackWork, kind: .song,
                savedLabel: Self.approvalText(current.title, max: 120),
                savedPath: Self.approvalText(currentPath, max: 300),
                draftLabel: before.map { Self.approvalText($0.title, max: 120) },
                draftPath: nil,
                itemCount: 1,
                destinationPath: restoredPath.map { Self.approvalText($0, max: 300) },
                detailLines: [counts],
                actionLabel: songAction))
        }
        let folderIDs = Set(delta.folders.keys).union(delta.deletedFolders ?? []).sorted { $0.uuidString < $1.uuidString }
        for id in folderIDs {
            let current = delta.folders[id]
            let before = delta.beforeFolders?[id]
            let folderAction: String
            if delta.deletedFolders?.contains(id) == true {
                folderAction = L("还原已删除文件夹")
            } else if before != nil {
                folderAction = L("还原文件夹位置")
            } else {
                folderAction = L("移除本轮新建文件夹")
            }
            let currentPath = try current.map {
                try MCPWorkLibrary.displayFolderPath($0.id, delta: delta, context: context)
            }
            let restoredPath = try before.map {
                try MCPWorkLibrary.displayFolderPath($0.id, delta: delta, context: context, includeBeforeFolders: true)
            }
            targets.append(.init(action: .rollbackWork, kind: .folder,
                savedLabel: current.map { Self.approvalText($0.name, max: 120) },
                savedPath: currentPath.map { Self.approvalText($0, max: 300) },
                draftLabel: before.map { Self.approvalText($0.name, max: 120) },
                draftPath: nil,
                itemCount: 1,
                destinationPath: restoredPath.map { Self.approvalText($0, max: 300) },
                detailLines: [],
                actionLabel: folderAction))
        }
        return targets
    }

    private func scopeDisplayLabel(_ scope: MCPScope, context: ModelContext?) -> String {
        if case .folders = scope, let context {
            return MCPReadLibrary.scopeTitle(scope, folders: (try? context.fetch(FetchDescriptor<SongFolder>())) ?? [])
        }
        return MCPReadLibrary.scopeTitle(scope)
    }

    private func approvalSongTarget(_ action: MCPApprovalAction, kind: MCPApprovalTargetKind,
                                    saved: SongContentSnapshot?, draft: SongContentSnapshot, count: Int,
                                    library: MCPWorkLibrary, delta: MCPWorkLibrary.Delta,
                                    destinationPath: String? = nil, detailLines: [String] = [],
                                    actionLabel: String? = nil) throws -> MCPApprovalTargetSummary {
        let savedPath = try saved.map {
            Self.approvalText(try MCPWorkLibrary.displayLocation($0, delta: .init(), context: library.context), max: 300)
        }
        let draftPath = try MCPWorkLibrary.displayLocation(draft, delta: delta, context: library.context)
        return .init(action: action, kind: kind, savedLabel: saved.map { Self.approvalText($0.title, max: 120) },
                     savedPath: savedPath, draftLabel: Self.approvalText(draft.title, max: 120),
                     draftPath: Self.approvalText(draftPath, max: 300), itemCount: count,
                     destinationPath: destinationPath, detailLines: detailLines, actionLabel: actionLabel)
    }

    private static func approvalReason(_ reason: Any?) throws -> String {
        guard reason == nil || (reason as? String).map({ $0.utf8.count <= 2_048 }) == true else {
            throw MCPWorkError.invalid_arguments
        }
        return (reason as? String).map { approvalText($0, max: 300) } ?? ""
    }

    private func makeApproval(title: String, button: String, permit: MCPPermit, detail: String, lines: [String]) -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        let message = L("mcp.open.reported_client").localized(with: permit.source.displayLabelWithVersion)
        alert.informativeText = detail.isEmpty ? message : message + "\n\n" + L("对方填写的理由") + "\n" + detail
        alert.addButton(withTitle: L("拒绝")).setAccessibilityIdentifier("mcp-approval-deny")
        let accept = alert.addButton(withTitle: button)
        // The system destructive tint renders red text on dark red in Dark Mode.
        // Keep the explicit action text and require a deliberate button press.
        accept.keyEquivalent = ""
        accept.setAccessibilityIdentifier("mcp-approval-allow")
        addApprovalDetails(lines, to: alert)
        return alert
    }

    private func addApprovalDetails(_ lines: [String], to alert: NSAlert) {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 460, height: min(240, max(68, lines.count * 64 + 16))))
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = true
        scroll.backgroundColor = .textBackgroundColor
        scroll.wantsLayer = true
        scroll.layer?.cornerRadius = 8
        scroll.layer?.borderWidth = 0.75
        scroll.layer?.borderColor = NSColor.separatorColor.cgColor
        let text = NSTextView(frame: NSRect(origin: .zero, size: scroll.contentSize))
        text.isEditable = false
        text.isRichText = false
        text.isVerticallyResizable = true
        text.autoresizingMask = .width
        text.drawsBackground = false
        text.textContainerInset = NSSize(width: 10, height: 8)
        text.textContainer?.widthTracksTextView = true
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3
        text.defaultParagraphStyle = paragraph
        text.font = .systemFont(ofSize: NSFont.smallSystemFontSize + 0.5)
        text.textColor = .labelColor
        text.string = lines.joined(separator: "\n\n")
        scroll.documentView = text
        alert.accessoryView = scroll
    }

    private func queueApproval(_ request: PendingApproval) {
        pendingApproval = request
        MCPService.shared.publishManagement()
        if request.settingsAttempt != nil { installMonitor() }
        for name in [NSApplication.didBecomeActiveNotification, NSWindow.didBecomeKeyNotification, NSWindow.didEndSheetNotification] {
            approvalObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                DispatchQueue.main.async { self?.presentApproval() }
            })
        }
        approvalTimer = Task { [weak self] in
            do { try await Task.sleep(until: request.deadline, clock: .continuous) } catch { return }
            self?.resolveApproval(request.id, decision: "expired")
        }
        DispatchQueue.main.async { [weak self] in self?.presentApproval() }
    }

    private func presentApproval() {
        guard !MCPService.shared.managementVisible, NSApp.isActive, let window = NSApp.keyWindow else { return }
        presentApproval(in: window)
    }

    func resumeNativeApprovalPresentation() { presentApproval() }

    private func presentApproval(in window: NSWindow) {
        guard let request = pendingApproval, approvalWindow == nil, NSApp.modalWindow == nil,
              window.isVisible, window.sheetParent == nil, window.attachedSheet == nil else { return }
        guard request.isCurrent() else { resolveApproval(request.id, decision: "authorization_revoked"); return }
        approvalWindow = window
        if request.settingsAttempt != nil {
            approvalObservers.append(NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification,
                                                                             object: window, queue: .main) { [weak self] _ in
                DispatchQueue.main.async { self?.resolveApproval(request.id, decision: "cancelled") }
            })
        }
        request.alert.beginSheetModal(for: window) { [weak self] response in
            _ = self?.respondToPendingApproval(id: request.id, allow: response == .alertSecondButtonReturn)
        }
    }

    func respondToPendingApproval(id: UUID, allow: Bool) -> MCPPendingApprovalResult {
        let previous = approvalResults.last(where: { $0.id == id }).map { Self.resolution($0.status) }
        return .decide(id: id, pending: pendingApproval?.id, previous: previous) {
            resolveApproval(id, decision: allow ? "allow" : "denied").map(Self.resolution)
        }
    }

    private static func resolution(_ status: String) -> MCPApprovalResolution {
        switch status {
        case "approved_staged": return .approvedStaged
        case "applied": return .applied
        case "rolled_back": return .rolledBack
        case "denied": return .denied
        case "cancelled": return .cancelled
        case "expired": return .expired
        case "authorization_revoked": return .authorizationRevoked
        case "conflict": return .conflict
        case "busy": return .busy
        default: return .failed(MCPErrorCode(rawValue: status) ?? .conflict)
        }
    }

    @discardableResult
    private func resolveApproval(_ id: UUID, decision: String) -> String? {
        guard let request = pendingApproval, request.id == id else { return nil }
        var result = decision
        if !request.isCurrent() { result = "authorization_revoked" }
        if request.isCurrent(), request.deadline <= .now { result = "expired" }
        if result == "allow" {
            do { result = try request.apply() }
            catch let error as MCPWorkError { result = error.rawValue }
            catch { result = "library_unavailable" }
        }
        closeApproval(request, status: result)
        if let round = active, request.workID == round.id, result != "approved_staged" {
            complete(round, with: MCPProtocol.status("cancelled"))
        }
        return result
    }

    private func closeApproval(_ request: PendingApproval, status: String) {
        pendingApproval = nil
        if request.settingsAttempt != nil { removeMonitor() }
        approvalTimer?.cancel()
        approvalTimer = nil
        for observer in approvalObservers { NotificationCenter.default.removeObserver(observer) }
        approvalObservers.removeAll()
        approvalResults.append(ApprovalResult(id: request.id, owner: request.owner, status: status,
                                              settingsAttempt: request.settingsAttempt))
        if approvalResults.count > 128 { approvalResults.removeFirst() }
        let parent = approvalWindow
        approvalWindow = nil
        if let parent, parent.attachedSheet === request.alert.window {
            parent.endSheet(request.alert.window, returnCode: .abort)
        }
        MCPService.shared.publishManagement()
        let outcome: MCPActivityOutcome
        switch status {
        case "approved_staged", "applied", "rolled_back":
            resetApprovalThrottle()
            outcome = .approved
        case "denied":
            recordApprovalStrike(for: request.owner.source)
            outcome = .denied
        case "expired":
            recordApprovalStrike(for: request.owner.source)
            outcome = .expired
        case "conflict":
            outcome = .conflict
        default:
            outcome = .cancelled
        }
        MCPService.shared.recordActivity(
            source: request.owner.source, action: request.action, outcome: outcome,
            songCount: request.songCount, folderCount: request.folderCount
        )
    }

    #if DEBUG
    func removeProbeJournalKey() throws {
        guard MCPPhaseBProbe.active, let bundle = Bundle.main.bundleIdentifier else { return }
        let url = try Self.journalDirectory().appendingPathComponent("key-id")
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        guard let id = UUID(uuidString: try String(contentsOf: url, encoding: .utf8)) else {
            throw MCPWorkError.backup_unavailable
        }
        try MCPKeychain(service: bundle + ".mcp.work").remove(id)
        try FileManager.default.removeItem(at: url)
    }

    func configureApprovalThrottleForProbe(windowSeconds: Double?, cooldownSeconds: Double?, reset: Bool) -> [String: Any] {
        if let windowSeconds, windowSeconds > 0 {
            approvalThrottleWindow = .milliseconds(Int(windowSeconds * 1000))
        }
        if let cooldownSeconds, cooldownSeconds > 0 {
            approvalThrottleCooldown = .milliseconds(Int(cooldownSeconds * 1000))
        }
        if reset { resetApprovalThrottle() }
        return ["result": "ok", "limit": approvalThrottleLimit]
    }

    func settingsForProbe(key: Any?, value: Any?) throws -> [String: Any] {
        if key != nil || value != nil { try SettingChange(key: key, value: value).apply() }
        let locale = LocalizationManager.shared
        return ["result": "settings", "theme": ThemeManager.shared.theme.rawValue,
                "fontScale": AppSettings.shared.fontScale,
                "language": locale.followsSystem ? LanguagePreference.followSystemToken : locale.language.rawValue,
                "appearance": NSApp.appearance?.name.rawValue ?? "system"]
    }

    var approvalSheetForProbe: NSWindow? { approvalWindow?.attachedSheet }

    func expireApprovalForProbe() {
        if let request = pendingApproval { resolveApproval(request.id, decision: "expired") }
    }

    func answerApprovalForProbe(allow: Bool, fixtureWindow: NSWindow?, inspectOnly: Bool = false) -> [String: Any] {
        if let fixtureWindow { presentApproval(in: fixtureWindow) } else { presentApproval() }
        guard let alert = pendingApproval?.alert, approvalWindow?.attachedSheet === alert.window else {
            return ["result": "approval_not_visible", "pending": pendingApproval != nil,
                    "appActive": NSApp.isActive, "keyWindow": NSApp.keyWindow != nil,
                    "modalWindow": NSApp.modalWindow != nil, "parentSet": approvalWindow != nil]
        }
        let message = alert.informativeText
        let lines = ((alert.accessoryView as? NSScrollView)?.documentView as? NSTextView)?.string ?? ""
        if !inspectOnly { alert.buttons[allow ? 1 : 0].performClick(nil) }
        return ["result": inspectOnly ? "visible" : "clicked", "title": alert.messageText,
                "message": message, "lines": lines, "defaultAllows": !alert.buttons[1].keyEquivalent.isEmpty]
    }
    #endif

    func latestReceipt() -> MCPWorkReceipt? {
        guard let context = container?.mainContext else { return nil }
        let version = libraryVersion
        var query = FetchDescriptor<MCPWorkReceipt>(predicate: #Predicate { $0.libraryVersion == version && $0.rolledBackAt == nil },
                                                     sortBy: [SortDescriptor(\.completedAt, order: .reverse)])
        query.fetchLimit = 1
        return try? context.fetch(query).first
    }

    func offerMenuUndo() {
        offerUndo(showBusy: true)
    }

    @discardableResult
    func offerUndo(after localAction: Date = .distantPast, window: NSWindow? = nil, showBusy: Bool = false) -> Bool {
        guard !isLocked, pendingApproval == nil, let receipt = latestReceipt(), receipt.completedAt > localAction else { return false }
        // Consume this shortcut while Imagine owns the library, leaving the recent receipt available.
        if hasActiveImagine {
            if showBusy {
                let notice = NSAlert()
                notice.messageText = L("请在 Imagine 完成或取消后重试回滚。")
                notice.runModal()
            }
            return true
        }
        let editingWindow = window ?? NSApp.keyWindow
        var previousFocus: SavedEditor?
        if let editingWindow, let editor = editingWindow.firstResponder as? NSTextView {
            guard !editor.hasMarkedText() else { return false }
            previousFocus = SavedEditor(window: editingWindow, editor: editor)
            guard editingWindow.makeFirstResponder(nil) else { return false }
        }
        undoApproval = true
        defer {
            undoApproval = false
            previousFocus?.restore()
        }
        let source = receipt.client.displayLabelWithVersion
        let alert = NSAlert()
        alert.messageText = L("回滚 %@ 的整轮修改？").localized(with: source)
        alert.informativeText = L("这将还原 %d 首歌曲和 %d 个文件夹。").localized(with: receipt.songCount, receipt.folderCount)
        do {
            guard let context = container?.mainContext else { throw MCPWorkError.library_unavailable }
            let delta = try decodeReceipt(receipt)
            try MCPWorkApply.validate(delta, undo: true, context: context)
            addApprovalDetails(try rollbackLines(delta, context: context), to: alert)
            alert.addButton(withTitle: L("取消"))
            let accept = alert.addButton(withTitle: L("回滚整轮"))
            accept.keyEquivalent = ""
            guard alert.runModal() == .alertSecondButtonReturn else { return true }
            try undo(receipt)
        } catch {
            let message = NSAlert()
            message.messageText = L("无法回滚该轮")
            switch error as? MCPWorkError {
            case .conflict: message.informativeText = L("部分曲库内容已变化，整轮保持原状。")
            case .busy: message.informativeText = L("请在 Imagine 完成或取消后重试回滚。")
            case .order_baseline_unavailable: message.informativeText = L("旧备份缺少曲目顺序记录，无法核对原位置。")
            default: message.informativeText = L("暂时无法读取回滚记录。")
            }
            message.runModal()
        }
        return true
    }

    private func decodeReceipt(_ receipt: MCPWorkReceipt) throws -> MCPWorkLibrary.Delta {
        guard receipt.rolledBackAt == nil else { throw MCPWorkError.unavailable_or_missing }
        let key = try Self.vaultKey(in: Self.journalDirectory())
        let opened = try AES.GCM.open(AES.GCM.SealedBox(combined: receipt.sealed), using: key,
                                      authenticating: Data(receipt.id.uuidString.utf8))
        return try JSONDecoder().decode(MCPWorkLibrary.Delta.self, from: opened)
    }

    func undo(_ receipt: MCPWorkReceipt) throws {
        guard !hasActiveImagine else { throw MCPWorkError.busy }
        guard progress == nil, receipt.libraryVersion == libraryVersion,
              let context = container?.mainContext else { throw MCPWorkError.conflict }
        if context.hasChanges { try context.save() }
        let delta = try decodeReceipt(receipt)
        try MCPWorkApply.validate(delta, undo: true, context: context)
        do {
            try MCPWorkApply.apply(delta, undo: true, context: context)
            receipt.rolledBackAt = Date()
            receipt.sealed = Data()
            try context.save()
            refreshUndoBaseline()
            MCPService.shared.recordActivity(
                source: receipt.client, action: .workRolledBack, outcome: .succeeded,
                songCount: receipt.songCount, folderCount: receipt.folderCount
            )
        } catch {
            context.rollback()
            throw error
        }
    }
}

private struct MCPWorkMask: ViewModifier {
    @ObservedObject var work = MCPWork.shared
    @ObservedObject var service = MCPService.shared

    func body(content: Content) -> some View {
        content
            .disabled(work.progress != nil)
            .accessibilityHidden(work.progress != nil)
            .overlay {
                if let progress = work.progress {
                    ZStack {
                        Color.black.opacity(0.57)
                            .ignoresSafeArea()
                            .accessibilityHidden(true)
                        if service.managementVisible, let approval = service.managementSnapshot.pendingApprovalSummary {
                            ScrollView {
                                MCPApprovalCard(approval: approval, scope: approval.verifiedScopeLabel) { id, allow in
                                    _ = work.respondToPendingApproval(id: id, allow: allow)
                                }
                                .padding(18)
                            }
                            .frame(maxWidth: 560, maxHeight: 540)
                            .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
                            .padding(16)
                        } else {
                            MCPWorkWarning(progress: progress) { work.cancel() }
                                .padding(20)
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityAddTraits(.isModal)
                }
            }
    }
}

private struct MCPWorkWarning: View {
    let progress: MCPWork.Progress
    let cancel: () -> Void
    @AccessibilityFocusState private var warningFocused: Bool

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "lock.fill")
                .font(.title2.weight(.semibold))
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text(L("曲库编辑已锁定"))
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($warningFocused)
            Text(L("%@ 正在处理曲库").localized(with: progress.source.displayLabelWithVersion))
                .font(.headline)
            Text(L("待提交 %d 首歌曲、%d 个文件夹").localized(with: progress.songCount, progress.folderCount))
                .foregroundStyle(.secondary)
            WorkWarningCancelControl(cancel: cancel) { warningFocused = true }
            Text(L("按 Esc 取消整轮"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 28)
        .padding(.vertical, 22)
        .background {
            RoundedRectangle(cornerRadius: 18)
                .fill(Color(nsColor: .windowBackgroundColor))
                .shadow(color: .black.opacity(0.36), radius: 22, y: 9)
        }
    }
}

private struct WorkWarningCancelControl: NSViewRepresentable {
    let cancel: () -> Void
    let announceWarning: () -> Void

    func makeNSView(context: Context) -> CancelButton {
        let button = CancelButton()
        button.title = L("取消整轮")
        button.bezelStyle = .rounded
        button.controlSize = .large
        button.target = button
        button.action = #selector(CancelButton.performCancellation)
        button.setAccessibilityIdentifier("mcp-cancel-work")
        updateNSView(button, context: context)
        return button
    }

    func updateNSView(_ button: CancelButton, context: Context) {
        button.title = L("取消整轮")
        button.cancel = cancel
        button.announceWarning = announceWarning
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: CancelButton, context: Context) -> CGSize? {
        nsView.intrinsicContentSize
    }

    final class CancelButton: NSButton {
        var cancel: (() -> Void)?
        var announceWarning: (() -> Void)?
        private var observation: NSObjectProtocol?

        override var acceptsFirstResponder: Bool { true }

        @objc func performCancellation() { cancel?() }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if let window, window !== newWindow {
                MCPWork.shared.unbindCancelControl(self, from: window)
            }
            super.viewWillMove(toWindow: newWindow)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observation { NotificationCenter.default.removeObserver(observation) }
            observation = nil
            guard let window else { return }
            MCPWork.shared.bindCancelControl(self, to: window)
            observation = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification,
                                                                  object: window, queue: .main) { [weak self] _ in
                DispatchQueue.main.async { [weak self] in self?.focusInKeyWindow() }
            }
            DispatchQueue.main.async { [weak self] in self?.focusInKeyWindow() }
        }

        private func focusInKeyWindow() {
            guard let window, window.isKeyWindow, MCPWork.shared.progress != nil else { return }
            window.makeFirstResponder(self)
            announceWarning?()
        }

        deinit {
            if let observation { NotificationCenter.default.removeObserver(observation) }
        }
    }
}

extension View {
    func harnessWorkMask() -> some View { modifier(MCPWorkMask()) }
}
