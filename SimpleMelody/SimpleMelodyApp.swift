// 应用入口

import SwiftUI
import SwiftData
import AppKit

@main
struct SimpleMelodyApp: App {
    #if SIMPLEMELODY_MCP_PHASE_A
    @NSApplicationDelegateAdaptor(MCPStageAAppDelegate.self) private var mcpStageADelegate
    #endif
    #if DEBUG
    @Environment(\.openWindow) private var openWindow
    #endif
    @StateObject private var themeManager = ThemeManager.shared
    @ObservedObject private var localization = LocalizationManager.shared
    @State private var appSettings = AppSettings.shared

    @StateObject private var storeRecovery = SimpleMelodyApp.makeStoreRecovery()

    private static func makeStoreRecovery() -> StoreRecoveryController {
        var models: [any PersistentModel.Type] = [Song.self, SongSection.self, PronunciationAnnotation.self, SongIdea.self, SongFolder.self]
        #if DEBUG
        if !MCPPhaseBProbe.legacyStore { models.append(MCPWorkReceipt.self) }
        #else
        models.append(MCPWorkReceipt.self)
        #endif
        let schema = Schema(models)
        #if SIMPLEMELODY_MCP_PHASE_A
        let isStageAProbe = MCPStageAAppDelegate.endpoint != nil
        #else
        let isStageAProbe = false
        #endif
        #if DEBUG
        let useInMemoryStore = isStageAProbe || (MCPPhaseBProbe.active && !MCPPhaseBProbe.persistent)
        #else
        let useInMemoryStore = isStageAProbe
        #endif
        let config = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: useInMemoryStore,
            allowsSave: true,
        )
        return StoreRecoveryController(
            schema: schema,
            configuration: config,
            onOpen: { container in
                // v1.5: 启动时确保系统回收站存在
                Self.ensureSystemFolders(in: container)
                #if DEBUG
                if MCPPhaseBProbe.active { MCPPhaseBProbe.seed(container.mainContext) }
                #endif
                #if SIMPLEMELODY_MCP_PHASE_A
                if !isStageAProbe { MCPService.shared.attach(container) }
                #else
                MCPService.shared.attach(container)
                #endif
                #if DEBUG
                if MCPPhaseBProbe.active { MCPPhaseBProbe.start() }
                #endif
            }
        )
    }

    /// v1.5: 启动时确保系统回收站存在
    private static func ensureSystemFolders(in container: ModelContainer) {
        let context = ModelContext(container)
        let descriptor = FetchDescriptor<SongFolder>(
            predicate: #Predicate { $0.isSystem == true }
        )
        let existing = (try? context.fetch(descriptor)) ?? []
        if existing.isEmpty {
            let trash = SongFolder(
                name: "回收站",
                isSystem: true,
                parent: nil,
                sortOrder: Int.max,
                colorHex: "#E74C3C"
            )
            context.insert(trash)
            try? context.save()
            print("🗑️ Created system Trash folder")
        }
    }

    var body: some Scene {
        #if DEBUG
        let _ = storePrimaryProbeAction()
        #endif
        WindowGroup { libraryWindowContent }
        .defaultSize(
            width: mainLaunchSize.width,
            height: mainLaunchSize.height
        )
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified)
        .commands {
            SongCommands()
        }

        #if DEBUG
        if #available(macOS 15.0, *) {
            WindowGroup("SimpleMelody · MCP main scene", id: "mcp-library-probe") { libraryWindowContent }
                .defaultSize(width: mainLaunchSize.width, height: mainLaunchSize.height)
                .windowStyle(.titleBar)
                .windowToolbarStyle(.unified)
                .defaultLaunchBehavior(MCPPhaseBProbe.primaryScene ? .presented : .suppressed)
                .commandsRemoved()
        }
        #endif

        // v1.4: 更新日志独立 Window scene（自带标题栏 + cmd+W 关闭）
        Window("更新日志", id: "changelog") {
            ChangelogWindow()
                .environment(\.locale, Locale(identifier: localization.language.rawValue))
                .appTypography(CGFloat(appSettings.fontScale))
                .harnessWorkMask()
                .id(localization.language)
        }
        .defaultSize(width: 640, height: 560)
        .windowResizability(.contentSize)

        // v1.7.5 Beta: 使用指南独立 Window scene（与更新日志同格式）
        Window("使用指南", id: "usage") {
            UsageGuideWindow()
                .environment(\.locale, Locale(identifier: localization.language.rawValue))
                .appTypography(CGFloat(appSettings.fontScale))
                .harnessWorkMask()
                .id(localization.language)
        }
        .defaultSize(width: 640, height: 560)
        .windowResizability(.contentSize)

        // v1.7.6 Beta: 技能炼成独立 Window（导出词炼成 + 曲炼成 Skill 文件）
        Window("技能炼成", id: "skill-export") {
            SkillExportWindow()
                .environment(\.locale, Locale(identifier: localization.language.rawValue))
                .appTypography(CGFloat(appSettings.fontScale))
                .harnessWorkMask()
                .id(localization.language)
        }
        .defaultSize(width: 800, height: 780)
        .windowResizability(.contentSize)
    }

    #if DEBUG
    private func storePrimaryProbeAction() {
        if MCPPhaseBProbe.primaryScene {
            MCPPhaseBProbe.openPrimaryScene = { openWindow(id: "mcp-library-probe") }
        }
    }
    #endif

    private var libraryWindowContent: some View {
        mainContent
            .id(storeRecovery.viewRevision)
            .onReceive(NotificationCenter.default.publisher(for: .libraryWillRestore)) { _ in
                MCPService.shared.invalidateLibrarySessions()
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                MCPService.shared.shutdown()
            }
            .onReceive(NotificationCenter.default.publisher(for: .libraryRestored)) { note in
                guard let token = note.object as? UUID else { return }
                MCPWork.shared.replacedLibrary()
                storeRecovery.reloadAfterRestore(token: token)
            }
            .environmentObject(themeManager)
            .preferredColorScheme(themeManager.preferredColorScheme)
            .environment(\.locale, Locale(identifier: localization.language.rawValue))
            .appTypography(CGFloat(appSettings.fontScale))
            .harnessWorkMask()
            .id(localization.language) // 语言变化时重置整个 view 树
            .frame(
                minWidth: AppFontMetrics.mainMinWidth,
                minHeight: AppFontMetrics.mainMinHeight
            )
            .background(FillVisibleScreenOnOpen())
    }

    private var mainLaunchSize: CGSize {
        MainWindowLaunch.frame(fitting: NSScreen.main?.visibleFrame ?? .zero).size
    }

    @ViewBuilder
    private var mainContent: some View {
        switch storeRecovery.state {
        case .opening:
            ProgressView(L("正在打开作品库"))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .ready(let container):
            ContentView()
                .modelContainer(container)
        case .failed(let failure):
            StoreRecoveryView(
                failure: failure,
                storeURL: storeRecovery.storeURL,
                retry: storeRecovery.retry
            )
        }
    }
}

/// 打开失败时不创建编辑器，避免把无法保存的临时会话呈现为正常作品库。
private struct StoreRecoveryView: View {
    let failure: StoreOpenFailure
    let storeURL: URL
    let retry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label(L("作品库无法打开"), systemImage: "externaldrive.badge.exclamationmark")
                .appFont(24, weight: .semibold)

            Text(L("应用尚未进入编辑模式，不会自动删除或重建曲库。请重试；如持续失败，可打开数据目录保留文件副本。"))
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 6) {
                Text(L("数据目录"))
                    .appFont(12, weight: .semibold)
                Text(storeURL.deletingLastPathComponent().path)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text(failure.description)
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 12) {
                Button(L("重试打开作品库"), action: retry)
                    .buttonStyle(.borderedProminent)
                Button(L("打开数据目录")) {
                    NSWorkspace.shared.open(storeURL.deletingLastPathComponent())
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(32)
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(NSColor.windowBackgroundColor))
    }
}

/// 主窗口打开时铺满当前屏幕可用区域一次，之后仍可拖改大小。
private struct FillVisibleScreenOnOpen: NSViewRepresentable {
    private static var filledWindowNumbers = Set<Int>()

    func makeNSView(context: Context) -> NSView {
        NSView(frame: .zero)
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            guard let window = nsView.window else { return }
            let number = window.windowNumber
            guard !Self.filledWindowNumbers.contains(number) else { return }
            let screen = window.screen ?? NSScreen.main
            guard let screen else { return }
            let target = MainWindowLaunch.frame(fitting: screen.visibleFrame)
            Self.filledWindowNumbers.insert(number)
            if abs(window.frame.width - target.width) > 2
                || abs(window.frame.height - target.height) > 2
                || abs(window.frame.minX - target.minX) > 2
                || abs(window.frame.minY - target.minY) > 2 {
                window.setFrame(target, display: true, animate: false)
            }
        }
    }
}

struct SongCommands: Commands {
    @FocusedValue(\.selectedSongID) var selectedSongID
    @ObservedObject private var work = MCPWork.shared

    var body: some Commands {
        // v1.7.5 Gamma: 用 replacing 替换默认 .newItem 组，让 ⌘N 真正接管新建歌曲
        // （之前用 after，新 button 排在系统默认"新建窗口"之后，⌘N 仍触发系统行为）
        CommandGroup(replacing: .newItem) {
            Button(L("新建歌曲")) {
                guard !work.isLocked else { return }
                NotificationCenter.default.post(name: .newSongRequested, object: nil)
            }
            .keyboardShortcut("n", modifiers: [.command])
            .disabled(work.progress != nil)

            Button(L("新建段落")) {
                guard !work.isLocked else { return }
                NotificationCenter.default.post(name: .newSectionRequested, object: nil)
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            .disabled(work.progress != nil)
        }
        CommandGroup(after: .pasteboard) {
            Divider()
            // v1.7.5 Gamma: ⌘D 触发删除多选歌曲
            Button(L("移到回收站")) {
                guard !work.isLocked else { return }
                NotificationCenter.default.post(name: .deleteSelectedSongsRequested, object: nil)
            }
            .keyboardShortcut("d", modifiers: [.command])
            .disabled(work.progress != nil)
        }
        CommandGroup(after: .undoRedo) {
            Button(L("回滚 Harness 工作轮"), action: work.offerMenuUndo)
                .disabled(work.progress != nil)
        }
        CommandGroup(replacing: .help) {
            Button(L("Simple Melody 帮助")) {
                guard !work.isLocked else { return }
                NotificationCenter.default.post(name: .showHelpRequested, object: nil)
            }
        }
    }
}

extension Notification.Name {
    static let newSongRequested = Notification.Name("sm.newSongRequested")
    static let newSectionRequested = Notification.Name("sm.newSectionRequested")
    static let showHelpRequested = Notification.Name("sm.showHelpRequested")
    static let deleteSelectedSongsRequested = Notification.Name("sm.deleteSelectedSongsRequested")
}

// FocusedValue 让 command 可以访问当前选中的歌曲
struct SelectedSongIDKey: FocusedValueKey {
    typealias Value = UUID
}

extension FocusedValues {
    var selectedSongID: UUID? {
        get { self[SelectedSongIDKey.self] }
        set { self[SelectedSongIDKey.self] = newValue }
    }
}
