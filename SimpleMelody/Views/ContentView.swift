// 三栏根视图：左侧曲目 / 中间编辑 / 右侧（灵感 / 歌词预览）
// v1.7: 右栏两个互斥模块（灵感与设定 / 歌词预览），toolbar 双 toggle 切换

import SwiftUI
import SwiftData
import Observation

/// v1.7.9 Gamma+: 切换歌词动画方向枚举（保留兼容）
/// v1.7.9 Delta+: 实际动画统一强制从右往左（不再根据索引算方向，避免快速切换下的反向 bug）
enum SongTransitionDirection: Equatable {
    case none
    case forward
    case backward
}

private struct SongSwitchTransactionKey: TransactionKey {
    static let defaultValue = false
}

@Observable
final class SectionActionAvailability {
    private var settledSongID: UUID?
    private var switchToken: UUID?

    func allowsActions(for songID: UUID) -> Bool {
        switchToken == nil && settledSongID == songID
    }

    func beginSwitch(to songID: UUID?, transaction: inout Transaction) {
        let token = UUID()
        switchToken = token
        settledSongID = songID
        transaction.addAnimationCompletion(criteria: .removed) { [weak self] in
            guard self?.switchToken == token else { return }
            self?.switchToken = nil
        }
    }

    func synchronize(with songID: UUID?) {
        guard settledSongID != songID else { return }
        settledSongID = songID
        switchToken = nil
    }
}

struct ContentView: View {
    private static let panelAnimation = Animation.spring(response: 0.35, dampingFraction: 0.85)
    @Environment(\.modelContext) private var context
    @Environment(\.displayScale) private var displayScale
    @EnvironmentObject private var themeManager: ThemeManager
    @StateObject private var editUndo = SongEditUndoCenter()
    /// 切歌会按 song.id 重建编辑器，Imagine 的遮罩和取消要留在这里。
    @StateObject private var imagineSession = ImagineSession()

    // Share a single live query with the sidebar. Only the selection needs recency order.
    @Query private var songs: [Song]

    @State private var selectedSongIDs: Set<UUID> = []
    // Explicit selection inside Trash remains valid until the song leaves Trash.
    @State private var selectedTrashIDs: Set<UUID> = []
    @State private var primarySongID: UUID?
    @State private var sectionActions = SectionActionAvailability()
    /// v1.7.9 Delta+: 曲目库排序 + 搜索（在 ContentView 持有，与 SongSidebarView 双向同步）
    @State private var sidebarSortMode: SongSortMode = .manual
    @State private var sidebarSearchText: String = ""
    /// v1.7.9 Delta+: 是否允许下一次 activeSectionID 变化触发 TextEditor 聚焦
    /// false = 切歌/系统行为（不聚焦）；true = 用户主动点击段落 / 双击歌词预览（聚焦）
    @State private var focusBodyOnNextSectionChange: Bool = false
    /// v1.7.5 Gamma: ⌘D 触发删除时需要的当前选中的 [Song]
    private var selectedSongs: [Song] { selectedSongs(in: selectedSongIDs, trashIDs: selectedTrashIDs) }
    private var validSelectedSongIDs: Set<UUID> { Set(selectedSongs.map(\.id)) }

    private func selectedSongs(in ids: Set<UUID>, trashIDs: Set<UUID>) -> [Song] {
        guard !ids.isEmpty else { return [] }
        var matches: [Song] = []
        for song in songs {
            let id = song.id
            guard ids.contains(id), MCPReadLibrary.isInLibrary(song.folder) != trashIDs.contains(id) else { continue }
            matches.append(song)
            if matches.count == ids.count { break }
        }
        return matches.sorted { $0.updatedAt > $1.updatedAt }
    }

    private func editingSong(in selection: [Song], primary: UUID?) -> Song? {
        selection.first { $0.id == primary } ?? selection.first
    }

    private var editingSong: Song? { editingSong(in: selectedSongs, primary: primarySongID) }
    private var editingSongID: UUID? { editingSong?.id }

    /// 右栏模式（互斥：off / idea / preview / settings）
    @State private var rightPanelMode: RightPanelMode = .off
    private var visibleRightPanel: RightPanelMode { rightPanelMode.visibleMode(hasSong: editingSongID != nil) }

    @State private var showSectionPanel: Bool = true
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    /// v1.7: 当前激活段落（编辑区 / 预览区共享）
    @State private var sectionSelection: (songID: UUID, sectionID: UUID?)?
    @State private var departingSelection: (songID: UUID, sectionID: UUID?)?

    private var activeSectionID: UUID? {
        get { editingSong.flatMap { selectedSection(in: $0) } }
        nonmutating set {
            if let songID = editingSongID { sectionSelection = (songID, newValue) }
        }
    }

    private func selectedSection(in song: Song) -> UUID? {
        if let sectionSelection, sectionSelection.songID == song.id { return sectionSelection.sectionID }
        if let departingSelection, departingSelection.songID == song.id { return departingSelection.sectionID }
        return song.sections.min { $0.order < $1.order }?.id
    }

    private func selectSongs(_ ids: Set<UUID>, primary: UUID? = nil) {
        let previous = selectedSongs
        let oldID = editingSong(in: previous, primary: primarySongID)?.id
        let previousIDs = Set(previous.map(\.id))
        let added = ids.subtracting(previousIDs)
        let enteringTrashSelection = songs.lazy.filter {
            added.contains($0.id) && !MCPReadLibrary.isInLibrary($0.folder)
        }.map(\.id)
        let trashIDs = selectedTrashIDs.intersection(previousIDs).intersection(ids).union(enteringTrashSelection)
        let selection = selectedSongs(in: ids, trashIDs: trashIDs)
        let next = editingSong(in: selection, primary: primary ?? oldID)
        let validIDs = Set(selection.map(\.id))
        guard oldID != next?.id else {
            selectedSongIDs = validIDs
            selectedTrashIDs = trashIDs.intersection(validIDs)
            primarySongID = next?.id
            return
        }
        var transaction = Transaction()
        transaction[SongSwitchTransactionKey.self] = true
        sectionActions.beginSwitch(to: next?.id, transaction: &transaction)
        withTransaction(transaction) {
            selectedSongIDs = validIDs
            selectedTrashIDs = trashIDs.intersection(validIDs)
            primarySongID = next?.id
            departingSelection = sectionSelection
            sectionSelection = next.map { ($0.id, $0.sections.min { $0.order < $1.order }?.id) }
            focusBodyOnNextSectionChange = false
        }
    }

    var body: some View {
        // A List can read its selection binding once for each row. Validate once per render,
        // while keeping mutations on the live query in selectSongs.
        let selection = validSelectedSongIDs
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SongSidebarView(
                songs: songs,
                selectedSongIDs: Binding(get: { selection }, set: { selectSongs($0) }),
                sortMode: $sidebarSortMode,
                searchText: $sidebarSearchText
            )
                .navigationSplitViewColumnWidth(min: 260, ideal: 300, max: 380)
        } detail: {
            // 一次性给出目标排版宽度；SwiftUI 只插值位置/过渡，不逐帧重排歌词。
            StableDetailColumns(rightWidth: RightColumnMetrics.layout(for: visibleRightPanel).idealWidth) {
                editorColumn
                    .animation(nil, value: visibleRightPanel)
                rightColumn
            }
            .clipped()
        }
        .navigationTitle("")
        .focusedValue(\.selectedSongID, editingSongID)
        .background(UndoWindowAnchor(undo: editUndo))
        .onChange(of: selection) { _, validIDs in
            if selectedSongIDs != validIDs {
                primarySongID = editingSongID
                selectedSongIDs = validIDs
                selectedTrashIDs.formIntersection(validIDs)
            }
        }
        // v1.7.8 Delta: 切歌时重置激活段落（去掉 .id(song.id) 后移到外层监听 editingSongID）
        .onChange(of: editingSongID, initial: true) { _, nextID in
            // 曲库恢复等外部模型更新也可能切换当前歌曲。
            sectionActions.synchronize(with: nextID)
            if nextID == nil && rightPanelMode.needsSong {
                rightPanelMode = .off
            }
            if sectionSelection?.songID != nextID {
                departingSelection = sectionSelection
                sectionSelection = editingSong.map { ($0.id, $0.sections.min { $0.order < $1.order }?.id) }
                focusBodyOnNextSectionChange = false
            }
        }
        // v1.7.3 Delta: 主视图（侧栏 + 编辑区 + 详情）跟 ThemeManager 主题变化
        // 之前 SettingsView popover 内应用主题后主视图不会立即变色，要切歌 / 重新打开窗口才生效
        .preferredColorScheme(themeManager.preferredColorScheme)
        .toolbar { toolbarContent }
        .onReceive(NotificationCenter.default.publisher(for: .newSongRequested)) { _ in
            createNewSong()
        }
        .onReceive(NotificationCenter.default.publisher(for: .libraryWillRestore)) { _ in
            imagineSession.cancel()
        }
        // v1.7.5 Gamma: ⌘D 删除多选歌曲
        .onReceive(NotificationCenter.default.publisher(for: .deleteSelectedSongsRequested)) { _ in
            handleDeleteSelected()
        }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: MCPPhaseBProbe.selectFixture)) { note in
            guard MCPPhaseBProbe.active, let id = note.object as? UUID else { return }
            selectSongs([id], primary: id)
            if note.userInfo?["settings"] as? Bool == true { rightPanelMode = .settings }
        }
        #endif
        .environmentObject(editUndo)
        .environmentObject(imagineSession)
        .onAppear {
            UpdateChecker.shared.checkOnLaunch()
            let undoLocal = {
                // Imagine 比文本快捷键的撤销早取得写入锁。
                if let run = imagineSession.run, run.flight != .idle { return }
                editUndo.undo(in: context)
            }
            editUndo.installShortcut(intercept: { localAction, editor in
                MCPWork.shared.routeUndo(localAction: localAction, editor: editor, undoLocal: undoLocal)
            }, observeTyping: { MCPWork.shared.willEditText($0) }, undo: undoLocal)
        }
        .onDisappear {
            editUndo.removeShortcut()
            imagineSession.cancel()
        }
    }

    /// v1.7.5 Gamma: ⌘D 删除多选歌曲
    /// 逻辑与 SongSidebarView.moveToTrash 一致（不在回收站的歌曲移到回收站）
    private func handleDeleteSelected() {
        guard !MCPWork.shared.isLocked else { return }
        let songs = selectedSongs
        guard !songs.isEmpty else { return }
        let notInTrash = songs.filter { $0.folder?.isSystem != true }
        let toTrash = notInTrash.isEmpty ? [] : notInTrash

        guard !toTrash.isEmpty else { return }

        let title = toTrash.count == 1
            ? (toTrash[0].title.isEmpty ? L("未命名") : toTrash[0].title)
            : L("已选 %d 项").localized(with: toTrash.count)
        let message = toTrash.count == 1
            ? DeleteConfirmator.singleSongTrashMessage(
                sectionCount: toTrash[0].orderedSections.count,
                ideaCount: toTrash[0].orderedIdeas.count,
                translations: toTrash[0].orderedSections.map(\.translation)
            )
            : L("将 %d 首歌曲移到回收站？\n\n").localized(with: toTrash.count)
                + L("在回收站中再次删除才能永久删除")

        guard DeleteConfirmator.confirm(title: title, message: message) else { return }
        guard let trash = SongFolder.fetchTrashFolder(context: context) else { return }
        editUndo.record(.moveSongToTrash, songs: toTrash)

        if let run = imagineSession.run,
           toTrash.contains(where: { $0.id.uuidString == run.songID }) {
            imagineSession.cancel()
        }
        let idsToRemove = Set(toTrash.map { $0.id })
        for song in toTrash {
            song.folder = trash
        }
        try? context.save()
        TrashSound.play()
        selectSongs(selectedSongIDs.subtracting(idsToRemove), primary: primarySongID)
    }

    /// 中间歌词编辑区。最小宽度固定，不跟右栏一起被挤没。
    private var editorColumn: some View {
        ZStack {
            if let song = editingSong {
                SongEditorView(
                    song: song,
                    showSectionPanel: $showSectionPanel,
                    activeSectionID: Binding(
                        get: { selectedSection(in: song) },
                        set: { if editingSongID == song.id { sectionSelection = (song.id, $0) } }
                    ),
                    focusBodyOnNextSectionChange: $focusBodyOnNextSectionChange,
                    sectionActions: sectionActions
                )
                .transaction {
                    // 外壳仍滑动、淡入淡出。刚建好的文字控件直接落在最终布局上。
                    if $0[SongSwitchTransactionKey.self] {
                        $0.animation = nil
                        $0.disablesAnimations = true
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .clipped()
                .id(song.id)
                .transition(panelTransition(enter: .leading, leave: .trailing))
                .zIndex(1)
            } else {
                EmptySongView()
                    .transition(.opacity)
            }
        }
        .animation(Self.panelAnimation, value: editingSongID)
        .frame(minWidth: 600, maxWidth: .infinity, maxHeight: .infinity)
        // 进出中的编辑页只能绘制在自己的栏位内。
        .clipped()
        .background(Color(nsColor: .textBackgroundColor))
    }

    /// 灵感、歌词预览、设置共用这一条。宽度按模式在 0、320、480 之间伸缩。
    private var rightColumn: some View {
        return detailContent
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            // 自定义 Layout 没有 HStack 的方向信息，Divider 会退回横向。
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(Color(nsColor: .separatorColor))
                    .frame(width: 1 / max(1, displayScale))
                    .allowsHitTesting(false)
            }
            .clipped()
            .allowsHitTesting(visibleRightPanel != .off)
    }

    /// 右栏内容。灵感、歌词预览、设置互斥。
    @ViewBuilder
    private var detailContent: some View {
        ZStack {
            switch visibleRightPanel {
            case .off:
                Color.clear
                    .transition(.opacity)
            case .idea:
                if let song = editingSong {
                    IdeaPanelView(song: song)
                        .id("idea")
                        .transition(rightPanelTransition(target: .idea))
                }
            case .preview:
                if let song = editingSong {
                    LyricsPreviewView(
                        song: song,
                        activeSectionID: activeSectionID,
                        onSelectSection: { id in
                            // v1.7.2: 双击预览段落 → 跳转到编辑区对应位置
                            // v1.7.9 Delta+: 歌词预览双击 → 允许触发 TextEditor 聚焦（用户主动行为）
                            focusBodyOnNextSectionChange = true
                            activeSectionID = id
                        }
                    )
                    .id("preview")
                    .transition(rightPanelTransition(target: .preview))
                }
            case .settings:
                SettingsView()
                    .environmentObject(themeManager)
                    .id("settings")
                    .transition(rightPanelTransition(target: .settings))
            }
        }
    }

    /// 进入边来自 RightColumnMetrics。move + opacity，spring 仍是右栏已有的那一个。
    private func rightPanelTransition(target: RightPanelMode) -> AnyTransition {
        let layout = RightColumnMetrics.layout(for: target)
        return panelTransition(enter: layout.enterEdge, leave: layout.leaveEdge)
    }

    private func panelTransition(enter: RightColumnEnterEdge, leave: RightColumnEnterEdge) -> AnyTransition {
        return .asymmetric(
            insertion: moveFade(enter),
            removal: moveFade(leave)
        ).animation(Self.panelAnimation)
    }

    private func moveFade(_ edge: RightColumnEnterEdge) -> AnyTransition {
        let side: Edge
        switch edge {
        case .leading: side = .leading
        case .trailing: side = .trailing
        case .bottom: side = .bottom
        case .none: return .opacity
        }
        return .move(edge: side).combined(with: .opacity)
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Toggle(isOn: panelBinding(.idea)) {
                Label(L("灵感分栏"), systemImage: "lightbulb")
            }
            .disabled(editingSongID == nil)
            .help(visibleRightPanel == .idea ? L("关闭灵感与设定") : L("显示灵感与设定分栏"))
            .accessibilityIdentifier("right-panel-idea")

            Toggle(isOn: panelBinding(.preview)) {
                Label(L("歌词预览"), systemImage: "text.viewfinder")
            }
            .disabled(editingSongID == nil)
            .help(visibleRightPanel == .preview ? L("关闭歌词预览") : L("显示歌词预览"))
            .accessibilityIdentifier("right-panel-preview")

            Toggle(isOn: panelBinding(.settings)) {
                Label(L("设置"), systemImage: "gearshape")
            }
            .help(L("设置"))
            .accessibilityIdentifier("right-panel-settings")
        }
    }

    private func panelBinding(_ panel: RightPanelMode) -> Binding<Bool> {
        Binding(get: { visibleRightPanel == panel }, set: { on in
            let next = rightPanelMode.toggling(panel, on: on, hasSong: editingSongID != nil)
            guard next != rightPanelMode else { return }
            withAnimation(Self.panelAnimation) { rightPanelMode = next }
        })
    }

    private func createNewSong() {
        guard !MCPWork.shared.isLocked else { return }
        let new = Song(title: L("新歌曲"), sortOrder: songs.count)
        context.insert(new)
        let section = SongSection(order: 0, typeName: "Verse")
        section.song = new
        new.sections.append(section)
        try? context.save()
        editUndo.recordCreated(.createSong, songs: [new])
        selectSongs([new.id], primary: new.id)
        sectionSelection = (new.id, section.id)
    }
}

/// 目标宽度用于排版，显示宽度只控制位置。关闭时缓存上次内容宽度，
/// 避免把仍在退出的原生表单压到零宽后反复排版。
private struct StableDetailColumns: Layout {
    var rightWidth: CGFloat
    var visibleWidth: CGFloat

    init(rightWidth: CGFloat) {
        self.rightWidth = rightWidth
        self.visibleWidth = rightWidth
    }

    var animatableData: CGFloat {
        get { visibleWidth }
        set { visibleWidth = newValue }
    }

    struct Cache { var contentWidth: CGFloat }
    func makeCache(subviews: Subviews) -> Cache { Cache(contentWidth: rightWidth) }
    func updateCache(_ cache: inout Cache, subviews: Subviews) {
        if rightWidth > 0 { cache.contentWidth = rightWidth }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let minimumWidth = 600 + rightWidth
        var size = proposal.replacingUnspecifiedDimensions(by: CGSize(width: minimumWidth, height: 680))
        // Match the previous HStack's minimum, so a narrow proposal cannot clip settings.
        size.width = max(minimumWidth, size.width)
        return size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        guard subviews.count == 2 else { return }
        if rightWidth > 0 { cache.contentWidth = rightWidth }
        let editorWidth = max(600, bounds.width - rightWidth)
        subviews[0].place(at: bounds.origin, anchor: .topLeading,
                          proposal: ProposedViewSize(width: editorWidth, height: bounds.height))
        let width = cache.contentWidth
        let revealed = min(width, max(0, visibleWidth))
        subviews[1].place(at: CGPoint(x: bounds.maxX - revealed, y: bounds.minY), anchor: .topLeading,
                          proposal: ProposedViewSize(width: width, height: bounds.height))
    }
}

private struct EmptySongView: View {
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var editUndo: SongEditUndoCenter

    @Query(sort: [SortDescriptor(\Song.updatedAt, order: .reverse)])
    private var songs: [Song]

    var body: some View {
        VStack(spacing: 16) {
            Image(nsImage: NSImage(named: "logo_monogram") ?? NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)!)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 96, height: 96)
                .shadow(color: .accentColor.opacity(0.3), radius: 12)

            Text("Simple Melody")
                .appFont(28, weight: .semibold, design: .rounded)

            Text(L("选择左侧的歌曲开始创作，或新建一首新歌。"))
                .font(.body)
                .foregroundStyle(.secondary)

            Button {
                let new = Song(title: L("新歌曲"), sortOrder: songs.count)
                context.insert(new)
                let section = SongSection(order: 0, typeName: "Verse")
                section.song = new
                new.sections.append(section)
                try? context.save()
                editUndo.recordCreated(.createSong, songs: [new])
            } label: {
                Label(L("新建歌曲"), systemImage: "plus")
                    .padding(.horizontal, 8)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(NSColor.windowBackgroundColor))
    }
}

#Preview {
    ContentView()
        .environmentObject(ThemeManager())
        .environmentObject(SongEditUndoCenter())
        .modelContainer(for: [Song.self, SongSection.self, PronunciationAnnotation.self, SongIdea.self], inMemory: true)
}

private struct UndoWindowAnchor: NSViewRepresentable {
    let undo: SongEditUndoCenter

    func makeNSView(context: Context) -> Anchor {
        let view = Anchor()
        view.undo = undo
        return view
    }

    func updateNSView(_ view: Anchor, context: Context) {
        view.undo = undo
        undo.bindShortcut(to: view.window)
    }

    final class Anchor: NSView {
        weak var undo: SongEditUndoCenter?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            undo?.bindShortcut(to: window)
        }
    }
}
