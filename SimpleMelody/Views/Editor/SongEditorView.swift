// 中间主编辑视图：歌曲元信息 + 段落编辑器列表
// v1.1: 多语言支持 + 本地化

import SwiftUI
import SwiftData
import AppKit
import Observation

struct SongEditorView: View {
    @Environment(\.modelContext) private var context
    @Bindable var song: Song
    @Binding var showSectionPanel: Bool
    /// v1.7: 当前激活段落（从右栏预览共享过来）
    @Binding var activeSectionID: UUID?
    /// v1.7.9 Delta+: 是否允许下一次 activeSectionID 变化触发 TextEditor 聚焦
    /// true = 用户主动点击段落（需要聚焦）；false = 系统切歌（不聚焦）
    @Binding var focusBodyOnNextSectionChange: Bool
    let sectionActions: SectionActionAvailability

    @State private var showMetadata = true
    /// v1.7.7 Delta: 节拍器
    @State private var metronome = MetronomeController()
    @State private var sectionReorder = SectionReorderController()

    /// 各段落笔记/译文侧栏。Command 点击时整首歌共用这一份状态。
    @State private var sectionPanels: [UUID: SectionSidePanel] = [:]
    @State private var imagineRequest: ImagineRequest?
    @State private var imagineMessage: String?
    @EnvironmentObject private var editUndo: SongEditUndoCenter
    @EnvironmentObject private var imagineSession: ImagineSession
    @State private var showExportDialog = false
    private var wholeSongLocked: Bool {
        ImagineRunBook.locksWholeSong(run: imagineSession.run, songID: song.id.uuidString)
    }

    private func sectionLocked(_ id: UUID) -> Bool {
        ImagineRunBook.blocks(run: imagineSession.run, songID: song.id.uuidString, sectionID: id.uuidString)
    }

    var body: some View {
        VStack(spacing: 0) {
            songHeader
                .disabled(wholeSongLocked)
                .overlay { if wholeSongLocked { ImagineBusyMask() } }
            Divider()
            sectionsScroll
        }
        .background(Color(NSColor.textBackgroundColor))
        .onReceive(NotificationCenter.default.publisher(for: .newSectionRequested)) { _ in
            addSection(typeName: "Verse")
        }
        .sheet(item: $imagineRequest) { request in
            ImagineDialog(wholeSong: request.sectionID == nil) { action, language, prompt, keepFormat in
                let sectionID = request.sectionID
                imagineRequest = nil
                performImagine(
                    action: action,
                    targetLanguage: language,
                    prompt: prompt,
                    sectionID: sectionID,
                    keepCurrentFormat: keepFormat
                )
            } onCancel: {
                imagineRequest = nil
            }
        }
        .sheet(isPresented: $showExportDialog) {
            ExportDialog { options in
                showExportDialog = false
                DispatchQueue.main.async {
                    exportToText(options: options)
                }
            } onCopyAll: {
                showExportDialog = false
                copyFullBodyToPasteboard()
            } onCancel: {
                showExportDialog = false
            }
        }
        .overlay {
            if ImagineRunBook.isRunning(run: imagineSession.run, songID: song.id.uuidString) {
                VStack(spacing: 8) {
                    ProgressView(L("正在请模型处理"))
                    Text(L("按 Command-Esc 取消"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(16)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                .background {
                    Button(action: cancelImagine) {}
                        .keyboardShortcut(.escape, modifiers: .command)
                        .labelsHidden()
                        .frame(width: 0, height: 0)
                }
            }
        }
        .alert(L("Imagine"), isPresented: Binding(
            get: { imagineMessage != nil },
            set: { if !$0 { imagineMessage = nil } }
        )) {
            Button(L("确定"), role: .cancel) { imagineMessage = nil }
        } message: {
            Text(imagineMessage ?? "")
        }
    }

    // MARK: 头部元信息

    private var songHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    TextField(L("歌曲标题"), text: Binding(
                        get: { song.title },
                        set: { value in
                            guard MCPWork.shared.progress == nil, song.title != value else { return }
                            MCPWork.shared.willEditTitle(song, nextTitle: value)
                            SongMetadataField.title.write(value, to: song)
                        }
                    ), axis: .horizontal)
                        .appFont(24, weight: .bold, design: .rounded)
                        .textFieldStyle(.plain)

                    HStack(spacing: 8) {
                        Image(systemName: "person.fill")
                            .foregroundStyle(.primary)
                            .imageScale(.small)
                        metadataField(.artist, placeholder: L("艺术家"), plain: true)
                    }
                    .font(.callout)
                }
                Spacer()
                // 页操作区：导出/复制，并预留以后再加页面按钮的宽度
                HStack(spacing: 8) {
                    Button {
                        imagineRequest = ImagineRequest(sectionID: nil)
                    } label: {
                        Image(systemName: "sparkles")
                            .appFont(14, weight: .semibold)
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(Capsule().fill(Color.blue))
                    }
                    .buttonStyle(.plain)
                    .help(L("Imagine"))
                    .accessibilityLabel(L("Imagine"))
                    Button {
                        showExportDialog = true
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .appFont(14, weight: .semibold)
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(Capsule().fill(Color.blue))
                    }
                    .buttonStyle(.plain)
                    .help(L("导出"))
                    .accessibilityLabel(L("导出"))
                }
                .frame(minWidth: 64, minHeight: 32, alignment: .trailing)
            }

            HStack(spacing: 14) {
                metadataChip(icon: "globe", label: languageSummaryLabel)
                if !showMetadata {
                    metadataChip(icon: "metronome", label: (song.beat.isEmpty ? "4/4" : song.beat) + " · " +
                                 (song.bpm.map { "\($0) BPM" } ?? "— BPM"))
                }
                metadataChip(icon: "music.quarternote.3", label: song.musicalKey ?? "— Key")
                metadataChip(icon: "textformat.alt", label: "\(song.totalCharacters) \(L("字"))")
                Spacer()
                Button {
                    // v1.7.9 Beta+: 元信息展开/收起 spring 动画（最丝滑手感）
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { showMetadata.toggle() }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: showMetadata ? "chevron.up" : "chevron.down")
                            .imageScale(.small)
                        Text(showMetadata ? L("收起") : L("展开元信息"))
                            .appFont(11, weight: .medium)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background(
                    Capsule()
                        .fill(Color.accentColor.opacity(0.10))
                )
                .overlay(
                    Capsule()
                        .strokeBorder(Color.accentColor.opacity(0.25), lineWidth: 1)
                )
                .foregroundStyle(Color.accentColor)
                .help(showMetadata ? L("收起") : L("展开元信息（语言/BPM/调式/标签）"))
                .frame(minWidth: 80, minHeight: 28)
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            if showMetadata {
                metadataEditor
                    .transition(.opacity.combined(with: .move(edge: .top)))
            } else {
                // v1.7.9 BugStable: if-else 都挂 transition（v1.7.8 Delta 二进制反汇编确认 transition 是 Optional 标记——必须两边都挂才能触发 transition pair 动画）
                Color.clear
                    .frame(height: 0)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }

    private func metadataChip(icon: String, label: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
            Text(label)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            Capsule()
                .fill(ThemeColor.mediumFill)
        )
    }

    private var languageSummaryLabel: String {
        let langs = song.languages
        if langs.isEmpty { return "—" }
        let names = langs.compactMap { SongLanguage.find(code: $0)?.localizedDisplayName }
        return names.joined(separator: " · ")
    }

    private var metadataEditor: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 歌曲语言（多选）
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(L("歌词语言"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("\(song.languages.count)/\(SongLanguage.all.count)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                    Spacer()
                }
                .fixedSize()
                languageMultiSelect
            }

            FlowLayout(spacing: 14, lineSpacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("调式")).font(.caption)
                    metadataField(.key, placeholder: "C Major").frame(width: 140)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("标签（逗号分隔）")).font(.caption)
                    metadataField(.tags, placeholder: "ballad, sad, summer").frame(width: 184)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("节拍器")).font(.caption)
                    MetronomeView(controller: metronome, timing: song.timing, followCounts: { meter in
                        song.orderedSections.map {
                            SectionDragMath.effectiveSectionBeatCount(stored: $0.beatCount, meter: meter)
                        }
                    }, save: { timing, original in
                        guard !wholeSongLocked, MCPWork.shared.progress == nil else { return false }
                        return try editUndo.saveTiming(timing, replacing: original, song: song, context: context)
                    })
                }
            }
        }
        .padding(.top, 4)
    }

    // MARK: 多语言选择器（v1.4：chip 锁定 fixedSize 防错位）

    private var languageMultiSelect: some View {
        FlowLayout(spacing: 8) {
            ForEach(SongLanguage.all) { lang in
                let isOn = song.languages.contains(lang.code)
                LanguageToggleChip(
                    language: lang,
                    isOn: isOn,
                    onToggle: { toggleLanguage(lang.code) }
                )
                .fixedSize()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func metadataField(_ field: SongMetadataField, placeholder: String, plain: Bool = false) -> some View {
        SongMetadataTextField(song: song, field: field, value: field.value(in: song), placeholder: placeholder,
                              plain: plain, undo: editUndo)
    }

    private func toggleLanguage(_ code: String) {
        guard !wholeSongLocked else { return }
        guard let langs = SongLanguageEdit.toggled(song.languages, code: code) else { return }
        editUndo.record(.editSongLanguages, songs: [song])
        song.languages = langs
        song.updatedAt = Date()
        try? context.save()
    }

    private var sectionsScroll: some View {
        ScrollViewReader { proxy in
            scrollableSectionsView(proxy: proxy)
        }
    }

    /// 左键拖动重排，右键拖动滑出 Imagine 和删除。两件事同时在，不再看设置开关。
    @ViewBuilder
    private func scrollableSectionsView(proxy: ScrollViewProxy) -> some View {
        let sections = song.orderedSections
        let sectionIDs = sections.map(\.id)
        ScrollView {
            VStack(spacing: sections.isEmpty ? 0 : 6) {
                // 只在要显示时创建正文的原生编辑器，换序继续沿用稳定的段落 ID。
                LazyVStack(spacing: 6) {
                    ForEach(sections) { section in
                        SwipeDeleteSectionWrapper(
                            section: section,
                            languages: song.languages,
                            sidePanel: panelBinding(for: section.id),
                            onHeaderControl: { applyHeaderControl($0, sectionID: section.id) },
                            activeSectionID: $activeSectionID,
                            focusBodyOnNextSectionChange: $focusBodyOnNextSectionChange,
                            onDelete: { deleteSectionsByID(section.id) },
                            onImagine: { imagineRequest = ImagineRequest(sectionID: section.id) },
                            imagineBlocked: ImagineRunBook.blocks(
                                run: imagineSession.run,
                                songID: song.id.uuidString,
                                sectionID: section.id.uuidString
                            ),
                            reorder: sectionReorder,
                            canRevealActions: { sectionActions.allowsActions(for: song.id) }
                        )
                        .id(section.id)
                        .transition(.opacity)
                    }
                }
                addSectionBar
                    .disabled(wholeSongLocked)
                    .padding(.top, 12)
                // 让末段和添加按钮下方留一点空间，避免出现整屏空白。
                Color.clear
                    .containerRelativeFrame(.vertical) { height, _ in min(height * 0.18, 80) }
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 24)
            // 换序只改 order，不改段落 id 集合。动画跟着排好的顺序走。
            .animation(SongEditUndoCenter.sectionReorderAnimation, value: sectionIDs)
        }
        .contentMargins(.vertical, 0, for: .scrollContent)
        .background(Color(NSColor.textBackgroundColor))
        .background {
            SectionReorderAnchor { view in
                sectionReorder.viewport = view
                sectionReorder.configure(
                    orderedIDs: sectionIDs,
                    canMove: { [song, imagineSession] id in
                        !ImagineRunBook.blocks(run: imagineSession.run, songID: song.id.uuidString, sectionID: id.uuidString)
                    },
                    onDrop: { [song, context, editUndo, message = $imagineMessage] ids in
                        Self.applySectionOrder(ids, song: song, context: context, editUndo: editUndo, message: message)
                    }
                )
            }
        }
        .overlay {
            SectionReorderOverlay(reorder: sectionReorder, song: song)
                .clipped()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .onAppear { sectionReorder.start() }
        .onDisappear { sectionReorder.stop() }
        .onChange(of: activeSectionID) { _, newID in
            if let id = newID, song.sections.contains(where: { $0.id == id }) {
                // 跟段自己用 0.45 秒滚，这里不要再弹一次。
                if metronome.isFollowing { return }
                withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                    proxy.scrollTo(id, anchor: .top)
                }
            }
        }
        .onChange(of: metronome.followSectionIndex) { _, index in
            guard let index else { return }
            let sections = song.orderedSections
            guard sections.indices.contains(index) else { return }
            let id = sections[index].id
            // 跟段换选中段，歌词预览跟着高亮。不要把光标抢进歌词框。
            focusBodyOnNextSectionChange = false
            if activeSectionID != id {
                activeSectionID = id
            }
            // 顶到元信息下面的分界线，不把段落中心对到歌词栏中心。
            withAnimation(.easeInOut(duration: 0.45)) {
                proxy.scrollTo(id, anchor: .top)
            }
        }
    }

    // MARK: 拖拽（文本框以外才重排）

    private func panelBinding(for id: UUID) -> Binding<SectionSidePanel> {
        Binding(
            get: { sectionPanels[id] ?? .none },
            set: { sectionPanels[id] = $0 }
        )
    }

    /// Command 按住时对整首歌应用同一开/合；否则只改当前段。
    private func applyHeaderControl(_ control: SectionHeaderControl, sectionID: UUID) {
        guard !sectionLocked(sectionID) else { return }
        if NSEvent.modifierFlags.contains(.command),
           ImagineRunBook.isRunning(run: imagineSession.run, songID: song.id.uuidString) { return }
        let ordered = song.orderedSections
        guard let index = ordered.firstIndex(where: { $0.id == sectionID }) else { return }
        let commandHeld = NSEvent.modifierFlags.contains(.command)
        let before = ordered.map {
            SectionPanelState(panel: sectionPanels[$0.id] ?? .none, collapsed: $0.isCollapsed)
        }
        let after = SectionBatchAction.apply(
            states: before,
            clickedIndex: index,
            control: control,
            commandHeld: commandHeld
        )
        let collapseChanges = zip(ordered, after).contains { section, state in
            section.isCollapsed != state.collapsed
        }
        if collapseChanges {
            editUndo.record(.collapseSection, songs: [song])
        }
        withAnimation(.easeInOut(duration: 0.2)) {
            for (offset, section) in ordered.enumerated() {
                sectionPanels[section.id] = after[offset].panel
                if section.isCollapsed != after[offset].collapsed {
                    section.isCollapsed = after[offset].collapsed
                }
            }
        }
    }

    private static func applySectionOrder(
        _ newIDs: [UUID], song: Song, context: ModelContext,
        editUndo: SongEditUndoCenter, message: Binding<String?>
    ) {
        guard !MCPWork.shared.isLocked else { return }
        let ordered = song.orderedSections
        let previous = ordered.map(\.id)
        guard newIDs != previous, Set(newIDs) == Set(previous) else { return }
        let byID = Dictionary(uniqueKeysWithValues: ordered.map { ($0.id, $0) })
        let oldTimestamp = song.updatedAt
        let oldOrders = ordered.map(\.order)
        for (index, id) in newIDs.enumerated() {
            if let section = byID[id], section.order != index { section.order = index }
        }
        song.updatedAt = Date()
        do {
            try context.save()
            editUndo.recordSectionOrder(songID: song.id, orders: Dictionary(uniqueKeysWithValues: zip(previous, oldOrders)))
        } catch {
            for (section, order) in zip(ordered, oldOrders) where section.order != order { section.order = order }
            song.updatedAt = oldTimestamp
            message.wrappedValue = L("保存失败") + "\n" + error.localizedDescription
        }
    }

    /// 删除段落（来自 List 的 swipe-to-delete / 编辑模式）
    private func deleteSections(at offsets: IndexSet) {
        guard !wholeSongLocked else { return }
        let ordered = song.orderedSections
        let indices = offsets.sorted(by: >)
        // 收集要删除的段落信息
        var toDelete: [SongSection] = []
        for index in indices {
            guard index < ordered.count else { continue }
            toDelete.append(ordered[index])
        }
        guard !toDelete.isEmpty, !toDelete.contains(where: { sectionLocked($0.id) }) else { return }

        // v1.3：删除前确认
        let message = L("将删除 %d 个段落").localized(with: toDelete.count)
        let title = toDelete.first.map { $0.marker } ?? ""
        guard DeleteConfirmator.confirm(title: title, message: message) else { return }
        editUndo.record(.deleteSection, songs: [song])

        for section in toDelete {
            // 重新排序
            for s in song.orderedSections where s.order > section.order {
                s.order -= 1
            }
            context.delete(section)
        }
        try? context.save()
    }

    /// v1.7.9 Beta: 按 ID 删除单个段落（来自 SwipeDeleteModifier 的 swipeAction）
    private func deleteSectionsByID(_ id: UUID) {
        guard !sectionLocked(id) else { return }
        guard let section = song.sections.first(where: { $0.id == id }) else { return }
        let message = L("将删除 %d 个段落").localized(with: 1)
        let title = section.marker
        guard DeleteConfirmator.confirm(title: title, message: message) else { return }
        editUndo.record(.deleteSection, songs: [song])
        for s in song.orderedSections where s.order > section.order {
            s.order -= 1
        }
        context.delete(section)
        try? context.save()
    }

    private var addSectionBar: some View {
        Menu {
            ForEach(SectionTypePreset.presets) { preset in
                Button {
                    addSection(typeName: preset.name)
                } label: {
                    // v1.4: localizedName 已是 key 驱动的翻译字符串，不再包 L()
                    Label(preset.localizedName, systemImage: preset.symbol)
                }
            }
        } label: {
            HStack {
                Image(systemName: "plus.circle.fill")
                    .font(.title3)
                Text(L("添加段落"))
                    .appFont(14, weight: .medium)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.accentColor.opacity(0.08))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [4]))
                            .foregroundStyle(Color.accentColor.opacity(0.4))
                    )
            )
        }
        .menuStyle(.borderlessButton)
    }

    // MARK: 操作

    private func addSection(typeName: String) {
        guard !MCPWork.shared.isLocked else { return }
        guard !wholeSongLocked else { return }
        editUndo.record(.addSection, songs: [song])
        let next = SongSection(order: song.orderedSections.count, typeName: typeName)
        next.song = song
        song.sections.append(next)
        song.updatedAt = Date()
        try? context.save()
    }

    private func copyFullBodyToPasteboard() {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(song.fullBody, forType: .string)
    }

    /// 导出为文本文件。默认含全部信息；对话框按勾选写回，仍可再导入。
    private func exportToText(options: SongExportOptions = .all) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        let safeTitle = song.title.isEmpty ? L("未命名") : song.title
        panel.nameFieldStringValue = "\(safeTitle)_\(SongExporter.filenameTimestamp()).smelody.txt"
        panel.prompt = L("保存")
        panel.message = options == .all
            ? L("将歌词的全部信息导出为文本文件")
            : L("导出选中内容")
        panel.title = L("导出歌词")
        panel.canCreateDirectories = true

        panel.begin { response in
            if response == .OK, let url = panel.url {
                let text = SongExporter.exportFullText(song, options: options)
                do {
                    try text.write(to: url, atomically: true, encoding: .utf8)
                } catch {
                    NSAlert(error: error).runModal()
                }
            }
        }
    }
}


// MARK: 段落拖动

/// 曲目库自带拖放，只共享拖动对象，避免在两个列表之间混用判定线。
final class ReorderDragCenter {
    static let shared = ReorderDragCenter()
    private(set) var subject: SectionDragMath.ReorderDragSubject = .none

    func setSubject(_ next: SectionDragMath.ReorderDragSubject) {
        subject = next
    }
}

private struct SectionReorderAnchor: NSViewRepresentable {
    let register: (AnchorView) -> Void

    func makeNSView(context: Context) -> AnchorView { AnchorView() }

    func updateNSView(_ view: AnchorView, context: Context) {
        register(view)
    }

    final class AnchorView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// 每个歌词列表只装一个事件监听。源段落折叠、换序、复原，期间只保存临时界面状态。
@Observable
final class SectionReorderController {
    struct Presentation: Equatable {
        let id: UUID
        let cardLeading: CGFloat
        let cardTop: CGFloat
        let width: CGFloat
        let line: CGRect?
    }

    private(set) var sourceID: UUID?
    private(set) var foldedID: UUID?
    let revealProgress = SectionRevealProgress()
    private(set) var presentation: Presentation?
    @ObservationIgnored weak var viewport: NSView?
    @ObservationIgnored private var rows: [UUID: WeakRow] = [:]
    @ObservationIgnored private var orderedIDs: [UUID] = []
    @ObservationIgnored private var canMove: (UUID) -> Bool = { _ in false }
    @ObservationIgnored private var onDrop: ([UUID]) -> Void = { _ in }
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var windowObserver: NSObjectProtocol?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var pointer: CGPoint?
    @ObservationIgnored private var press: (id: UUID, point: CGPoint)?
    @ObservationIgnored private var sourceFrame: CGRect?
    @ObservationIgnored private weak var scrollView: NSScrollView?
    @ObservationIgnored private var grabY: CGFloat = 0
    @ObservationIgnored private var consumedDrag = false
    @ObservationIgnored private var bodyMotion: BodyMotion?

    private struct BodyMotion {
        var lastTick: TimeInterval
        var elapsed: TimeInterval = 0
        let from: CGFloat
        let to: CGFloat
        let completion: () -> Void
    }

    private final class WeakRow {
        weak var view: NSView?
        let enabled: Bool
        init(_ view: NSView, enabled: Bool) {
            self.view = view
            self.enabled = enabled
        }
    }

    func register(id: UUID, row: NSView, enabled: Bool) {
        if let current = rows[id], current.view === row, current.enabled == enabled { return }
        rows[id] = WeakRow(row, enabled: enabled)
    }

    func configure(orderedIDs: [UUID], canMove: @escaping (UUID) -> Bool, onDrop: @escaping ([UUID]) -> Void) {
        if self.orderedIDs != orderedIDs {
            self.orderedIDs = orderedIDs
            rows = rows.filter { $0.value.view != nil }
        }
        self.canMove = canMove
        self.onDrop = onDrop
    }

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .keyDown]) { [weak self] event in
            guard let self else { return event }
            return self.handle(event)
        }
        windowObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: nil, queue: nil
        ) { [weak self] notification in
            guard let self, notification.object as? NSWindow === self.viewport?.window else { return }
            self.finishDrag()
        }
    }

    func stop() {
        clearDrag()
        foldedID = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let windowObserver { NotificationCenter.default.removeObserver(windowObserver) }
        monitor = nil
        windowObserver = nil
    }

    deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let windowObserver { NotificationCenter.default.removeObserver(windowObserver) }
        timer?.invalidate()
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        guard let viewport, let window = viewport.window,
              event.window === window else { return event }
        let point = event.locationInWindow
        let bounds = viewport.convert(viewport.bounds, to: nil)
        switch event.type {
        case .leftMouseDown:
            if sourceID != nil, pointer != nil { finishDrag() }
            consumedDrag = false
            press = nil
            guard foldedID == nil, bounds.contains(point), ReorderDragCenter.shared.subject == .none,
                  !startsInTextOrControl(event, window: window) else { return event }
            // 先根据按下位置区分空白和原生输入框，避免外层点按在文字框取得焦点后把它清掉。
            if window.firstResponder is PassthroughTextView {
                window.makeFirstResponder(nil)
            }
            guard let id = rowUnderPointer(at: point), rows[id]?.enabled == true, canMove(id) else { return event }
            press = (id, point)
        case .leftMouseDragged:
            if sourceID == nil {
                guard !consumedDrag, let press, canMove(press.id),
                      let row = rowFrame(press.id) else { return event }
                let intent = SectionDragMath.sectionGestureIntent(
                    button: .primary, translationX: point.x - press.point.x,
                    translationY: point.y - press.point.y, ended: false
                )
                guard intent == .reorder else { return event }
                window.makeFirstResponder(nil)
                grabY = min(max(row.maxY - press.point.y, 0), 58)
                sourceFrame = row
                scrollView = rows[press.id]?.view?.enclosingScrollView
                consumedDrag = true
                ReorderDragCenter.shared.setSubject(.section)
                pointer = point
                withAnimation(SectionEditorView.foldAnimation) {
                    revealProgress.fraction = 1
                    foldedID = press.id
                    sourceID = press.id
                    refresh(at: point)
                }
                animateBody(to: 0) {}
                return nil
            }
            pointer = point
            refresh(at: point)
            updateTimer()
            return nil
        case .leftMouseUp:
            press = nil
            guard consumedDrag else { return event }
            consumedDrag = false
            let order = sourceID.flatMap { hit(at: point, sourceID: $0)?.order }
            finishDrag(order: order)
            return nil
        case .keyDown:
            if event.keyCode == 53, sourceID != nil {
                finishDrag()
                return nil
            }
        default:
            break
        }
        return event
    }

    private func startsInTextOrControl(_ event: NSEvent, window: NSWindow) -> Bool {
        guard let content = window.contentView else { return true }
        // AppKit 的 hitTest 接收父视图坐标。内容视图可能使用翻转的纵轴。
        let point = content.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow
        var node: NSView? = content.hitTest(point)
        while let view = node {
            if view is NSTextView || view is NSTextField || view is PassthroughScrollView || view is NSControl {
                return true
            }
            node = view.superview
        }
        return false
    }

    private func rowFrame(_ id: UUID) -> CGRect? {
        guard let view = rows[id]?.view, let window = viewport?.window, view.window === window else { return nil }
        return view.convert(view.bounds, to: nil)
    }

    private func rowUnderPointer(at point: CGPoint) -> UUID? {
        SectionDragMath.sectionRowID(at: point, rows: bands(), slack: 0)
    }

    private func bands() -> [SectionDragMath.SectionRowBand] {
        orderedIDs.compactMap { id in
            rowFrame(id).map { SectionDragMath.SectionRowBand(id: id, rect: $0) }
        }
    }

    private func hit(at point: CGPoint, sourceID: UUID) -> SectionDragMath.SectionDropSlot? {
        guard canMove(sourceID), let viewport,
              viewport.convert(viewport.bounds, to: nil).contains(point) else { return nil }
        let slot = SectionDragMath.sectionDropSlot(at: point, rows: bands(), orderedIDs: orderedIDs, sourceID: sourceID)
        guard let slot, canMove(slot.targetID) else { return nil }
        return slot
    }

    private func refresh(at point: CGPoint) {
        guard let id = sourceID, let row = rowFrame(id) ?? sourceFrame, let viewport, canMove(id) else {
            finishDrag()
            return
        }
        let bounds = viewport.convert(viewport.bounds, to: nil)
        let line = hit(at: point, sourceID: id).map { slot in
            CGRect(x: row.minX - bounds.minX - 12, y: bounds.maxY - slot.lineY,
                   width: row.width + 24, height: 2.5)
        }
        // 水平始终贴着段落列，竖向跟随鼠标，指针离开视口会清除判定线。
        let next = Presentation(id: id, cardLeading: row.minX - bounds.minX,
                                cardTop: bounds.maxY - point.y - grabY, width: row.width, line: line)
        if presentation != next { presentation = next }
    }

    private func updateTimer() {
        // 收折时即使光标不动，相邻段落也在移动，判定线须跟随新的缝隙。
        guard bodyMotion != nil || scrollSpeed() != 0 else { stopTimer(); return }
        guard timer == nil else { return }
        timer = SectionDragMath.scheduleAutoScrollTimer(interval: 1.0 / 60) { [weak self] in
            self?.scrollTick()
        }
    }

    private func scrollSpeed() -> CGFloat {
        guard let pointer, let viewport else { return 0 }
        return SectionDragMath.sectionAutoScrollSpeed(
            pointer: pointer, viewport: viewport.convert(viewport.bounds, to: nil)
        )
    }

    private func scrollTick() {
        if let id = sourceID, !canMove(id) {
            finishDrag()
            return
        }
        if var motion = bodyMotion {
            let now = ProcessInfo.processInfo.systemUptime
            // 首帧布局较忙时，从下一个中间尺寸继续，避免把整段收折跳过去。
            motion.elapsed += min(1.0 / 30, now - motion.lastTick)
            motion.lastTick = now
            let t = min(1, motion.elapsed / 0.2)
            let eased = CGFloat(t * t * (3 - 2 * t))
            revealProgress.fraction = motion.from + (motion.to - motion.from) * eased
            if t >= 1 {
                bodyMotion = nil
                motion.completion()
            } else {
                bodyMotion = motion
            }
        }
        guard let pointer, sourceID != nil else {
            updateTimer()
            return
        }
        let speed = scrollSpeed()
        if speed != 0, let scroll = scrollView {
            let clip = scroll.contentView
            var proposed = clip.bounds
            proposed.origin.y += (clip.isFlipped ? speed : -speed) / 60
            let next = clip.constrainBoundsRect(proposed)
            if next.origin != clip.bounds.origin {
                clip.scroll(to: next.origin)
                scroll.reflectScrolledClipView(clip)
            }
        }
        refresh(at: pointer)
        updateTimer()
    }

    private func animateBody(to fraction: CGFloat, completion: @escaping () -> Void) {
        if revealProgress.fraction == fraction {
            bodyMotion = nil
            completion()
        } else {
            bodyMotion = BodyMotion(lastTick: ProcessInfo.processInfo.systemUptime,
                                    from: revealProgress.fraction, to: fraction, completion: completion)
        }
        updateTimer()
    }

    private func finishDrag(order: [UUID]? = nil) {
        guard let id = sourceID else { return }
        if let order {
            pointer = nil
            animateBody(to: 0) { [weak self] in
                guard let self, self.sourceID == id else { return }
                // 即使快速松手，也先收折到目标高度，再回填和展开。
                withAnimation(SongEditUndoCenter.sectionReorderAnimation, completionCriteria: .logicallyComplete) {
                    self.clearDrag()
                    self.onDrop(order)
                } completion: { [weak self] in
                    guard let self, self.foldedID == id, self.sourceID == nil else { return }
                    self.restoreBody()
                }
            }
        } else {
            withAnimation(SectionEditorView.foldAnimation) { clearDrag() }
            restoreBody()
        }
    }

    private func restoreBody() {
        animateBody(to: 1) { [weak self] in self?.foldedID = nil }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func clearDrag() {
        stopTimer()
        press = nil
        pointer = nil
        bodyMotion = nil
        sourceFrame = nil
        scrollView = nil
        presentation = nil
        if sourceID != nil {
            sourceID = nil
            if ReorderDragCenter.shared.subject == .section {
                ReorderDragCenter.shared.setSubject(.none)
            }
        }
    }
}

private struct SectionReorderOverlay: View {
    let reorder: SectionReorderController
    let song: Song

    var body: some View {
        Color.clear.overlay(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                if let state = reorder.presentation,
                   let section = song.sections.first(where: { $0.id == state.id }) {
                    if let line = state.line {
                        Rectangle()
                            .fill(Color.accentColor)
                            .frame(width: line.width, height: line.height)
                            .offset(x: line.minX, y: line.minY - line.height / 2)
                            .transition(.identity)
                    }
                    SectionEditorView(
                        section: section,
                        languages: song.languages,
                        activeSectionID: .constant(nil),
                        focusBodyOnNextSectionChange: .constant(false),
                        sidePanel: .constant(.none),
                        onHeaderControl: { _ in },
                        imagineBlocked: false,
                        isDragPreview: true
                    )
                    .frame(width: state.width)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 15))
                    .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
                    .offset(x: state.cardLeading, y: state.cardTop)
                    .transition(.opacity)
                }
            }
        }
    }
}

private struct ImagineRequest: Identifiable {
    let id = UUID()
    var sectionID: UUID?
}

extension SongEditorView {
    fileprivate func imagineDocument() -> ImagineDocument {
        ImagineModelWriter.capture(song)
    }

    fileprivate func presentImagineResult(_ execution: ImagineExecutionResult, request: ImagineWriteRequest) {
        switch execution {
        case .cancelled:
            break
        case .sendFailed(.cancelled):
            break
        case .sendFailed:
            imagineMessage = L("连接失败")
        case .saveFailed(let reason):
            imagineMessage = L("保存失败") + "\n" + reason
        case .writeOutcome(let outcome):
            switch outcome {
            case .applied:
                break
            case .unchanged:
                imagineMessage = L("回复格式无法识别，没有改动歌词")
            case .overreach:
                imagineMessage = L("段落Imagine不能改整首歌或其他段落")
            case .invalid(let issues):
                imagineMessage = ImagineWorkflow.formatIssuesMessage(
                    issues, action: request.action, document: request.baseline
                )
            case .stale:
                imagineMessage = L("Imagine 请求期间内容已变化，未写入回复")
            case .unavailable:
                imagineMessage = L("Imagine 目标已删除或移到回收站，未写入回复")
            }
        }
    }

    fileprivate func performImagine(
        action: ImagineAction,
        targetLanguage: String,
        prompt: String,
        sectionID: UUID?,
        keepCurrentFormat: Bool
    ) {
        guard !ImagineRunBook.isRunning(run: imagineSession.run, songID: song.id.uuidString),
              !song.isDeleted, song.folder?.isSystem != true else { return }
        // 先提交当前输入（含输入法标记文本），再拍下基线和锁定编辑。
        NSApp.keyWindow?.makeFirstResponder(nil)
        let document = imagineDocument()
        let scope: ImagineScope = sectionID.map { .section($0.uuidString) } ?? .song
        let allowSongBasics = action == .create && scope == .song && ImagineWorkflow.asksToChangeSongBasics(prompt)
        guard let composed = ImagineWorkflow.compose(
            action: action,
            scope: scope,
            document: document,
            targetLanguage: targetLanguage,
            userPrompt: prompt,
            keepCurrentFormat: keepCurrentFormat,
            allowSongBasics: allowSongBasics
        ) else {
            if action == .translate {
                imagineMessage = L("没有歌词的段落不会翻译，笔记也不会被当成歌词")
            } else if action == .furigana {
                imagineMessage = L("没有歌词的段落不会注音")
            } else {
                imagineMessage = L("回复格式无法识别，没有改动歌词")
            }
            return
        }
        let writeRequest = ImagineWriteRequest(
            songID: song.id,
            baseline: document,
            action: action,
            scope: scope,
            keepCurrentFormat: keepCurrentFormat,
            allowSongBasics: allowSongBasics,
            targetLanguage: targetLanguage,
            userPrompt: prompt,
            requirements: composed.requirements
        )
        let songID = song.id.uuidString
        let flight: ImagineFlight = sectionID.map { .section($0.uuidString) } ?? .song
        let session = imagineSession
        session.begin(songID: songID, flight: flight) { [weak session] generation in
            let saved: LLMConnection
            do { saved = try await LLMAPIKeyStore.shared.loadAsync() }
            catch {
                guard let session else { return }
                let decision = ImagineRunBook.finish(current: session.run, generation: generation)
                session.settle(decision, cancelled: Task.isCancelled) {
                    imagineMessage = L("钥匙串操作失败，请重试")
                }
                return
            }
            guard !Task.isCancelled else { return }
            guard ImagineAPI.chatRequest(connection: saved, system: composed.system, user: composed.user) != nil else {
                guard let session else { return }
                let decision = ImagineRunBook.finish(current: session.run, generation: generation)
                session.settle(decision, cancelled: false) {
                    imagineMessage = L("请先填写供应商网址和 API Key")
                }
                return
            }
            let execution = await ImagineExecutionCoordinator.run(
                composed: composed,
                writeRequest: writeRequest,
                context: context,
                isStillActive: { [weak session] in
                    guard let session, !Task.isCancelled else { return false }
                    return session.run?.generation == generation && session.run?.flight != .idle
                },
                send: { payload in
                    guard let request = ImagineAPI.chatRequest(
                        connection: saved, system: payload.system, user: payload.user
                    ) else {
                        return .failure(.rejected)
                    }
                    return await ImagineAPI.send(request)
                },
                beforeWrite: { liveSong in
                    let snapshot = SongUndoSnapshot.capture(liveSong)
                    return { editUndo.recordRestore(.imagineWrite, snapshot: snapshot) }
                }
            )
            let cancelled = Task.isCancelled
            guard let session else { return }
            // 先核对是不是这一次请求。过期完成不能清掉新的遮罩和任务。
            let decision = ImagineRunBook.finish(current: session.run, generation: generation)
            session.settle(decision, cancelled: cancelled) {
                presentImagineResult(execution, request: writeRequest)
            }
        }
    }

    fileprivate func cancelImagine() {
        imagineSession.cancel()
    }
}

private struct ImagineDialog: View {
    let wholeSong: Bool
    let onRun: (ImagineAction, String, String, Bool) -> Void
    let onCancel: () -> Void

    @State private var action: ImagineAction = .translate
    @State private var targetLanguage = ImagineDialog.initialLanguage()
    @State private var prompt = ""
    @State private var keepCurrentFormat = true
    @State private var showCreateWarning = false

    private var languageChoices: [String] {
        var names = SongLanguage.all.map(\.name)
        if !targetLanguage.isEmpty, !names.contains(targetLanguage) {
            names.insert(targetLanguage, at: 0)
        }
        return names
    }

    private static func initialLanguage() -> String {
        let last = ImagineLanguageMemory.last()
        if !last.isEmpty { return last }
        return SongLanguage.all.first?.name ?? ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(wholeSong ? L("Imagine") : L("段落Imagine"))
                .font(.title3.weight(.semibold))
            if action == .create && wholeSong {
                Text(L("也可填写歌曲语言、速度、调式和节拍"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if !wholeSong {
                Text(L("只修改这一段"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Picker(L("Imagine"), selection: $action) {
                Text(L("翻译")).tag(ImagineAction.translate)
                Text(L("创意")).tag(ImagineAction.create)
                Text(L("注音")).tag(ImagineAction.furigana)
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()

            if action == .create && wholeSong {
                Toggle(L("依照当前格式"), isOn: $keepCurrentFormat)
            }

            if action == .translate {
                Picker(L("目标语言"), selection: $targetLanguage) {
                    ForEach(languageChoices, id: \.self) { name in
                        Text(L(name)).tag(name)
                    }
                }
                .pickerStyle(.menu)
            }

            Text(L("提示词可留空"))
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField(L("提示词可留空"), text: $prompt, axis: .vertical)
                .lineLimit(3...6)
                .textFieldStyle(.roundedBorder)

            HStack {
                Spacer()
                Button(L("取消"), action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button(L("开始")) {
                    if action == .create || action == .furigana {
                        showCreateWarning = true
                    } else {
                        startImagine()
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(action == .translate && targetLanguage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: AppFontMetrics.dialogWidth)
        .alert(changeWarningTitle, isPresented: $showCreateWarning) {
            Button(L("取消"), role: .cancel) {}
            Button(L("继续")) { startImagine() }
        } message: {
            Text(changeWarningMessage)
        }
    }

    private var changeWarningTitle: String {
        action == .furigana ? L("注音可以撤回") : L("创意可以撤回")
    }

    private var changeWarningMessage: String {
        action == .furigana
            ? L("注音会改动读音，可以用 Command+Z 撤回。模型仍可能写错。确定要继续吗？")
            : L("创意会改动歌词，可以用 Command+Z 撤回。模型仍可能写错。确定要继续吗？")
    }

    private func startImagine() {
        if action == .translate {
            ImagineLanguageMemory.remember(targetLanguage)
        }
        onRun(action, targetLanguage, prompt, keepCurrentFormat)
    }
}

private struct ExportDialog: View {
    enum Kind: String, CaseIterable, Identifiable, Hashable {
        case allFile
        case selectedFile
        case copyAll
        var id: String { rawValue }
    }

    // AppStorage 的偏好通知只影响弹窗，避免无关开关使整个歌词编辑器刷新。
    @AppStorage("export.includeLyrics") private var includeLyrics = true
    @AppStorage("export.includeTranslation") private var includeTranslation = true
    @AppStorage("export.includeRuby") private var includeRuby = true
    @AppStorage("export.includeNotes") private var includeNotes = true
    @AppStorage("export.includeIdeas") private var includeIdeas = true
    @AppStorage("export.includeBeats") private var includeBeats = true
    let onExportFile: (SongExportOptions) -> Void
    let onCopyAll: () -> Void
    let onCancel: () -> Void

    @State private var kind: Kind = .allFile

    private var selectedOptions: SongExportOptions {
        SongExportOptions(
            lyrics: includeLyrics,
            translation: includeTranslation,
            ruby: includeRuby,
            notes: includeNotes,
            ideas: includeIdeas,
            beats: includeBeats
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("导出"))
                .font(.title3.weight(.semibold))

            Picker(L("导出"), selection: $kind) {
                Text(L("导出为文本文件（含全部信息）")).tag(Kind.allFile)
                Text(L("按内容导出")).tag(Kind.selectedFile)
                Text(L("复制全文到剪贴板")).tag(Kind.copyAll)
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()

            if kind == .selectedFile {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle(L("歌词正文"), isOn: $includeLyrics)
                    Toggle(L("翻译"), isOn: $includeTranslation)
                    Toggle(L("注音"), isOn: $includeRuby)
                    Toggle(L("段落笔记"), isOn: $includeNotes)
                    Toggle(L("灵感与设定"), isOn: $includeIdeas)
                    Toggle(L("段落拍子数"), isOn: $includeBeats)
                    if !selectedOptions.includesAnything {
                        Text(L("至少勾选一项再导出"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            HStack {
                Spacer()
                Button(L("取消"), action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button(kind == .copyAll ? L("复制") : L("导出")) {
                    switch kind {
                    case .allFile:
                        onExportFile(.all)
                    case .selectedFile:
                        onExportFile(selectedOptions)
                    case .copyAll:
                        onCopyAll()
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(kind == .selectedFile && !selectedOptions.includesAnything)
            }
        }
        .padding(20)
        .frame(width: AppFontMetrics.dialogWidth)
    }
}

/// Imagine 挂在窗口上。编辑器按歌曲重建时，遮罩和 Command-Esc 还在这一次请求上。
@MainActor
final class ImagineSession: ObservableObject {
    @Published private(set) var run: ImagineRun?
    private var task: Task<Void, Never>?
    private let cancelMonitor = ImagineCancelMonitor()

    func begin(songID: String, flight: ImagineFlight, work: @escaping @MainActor (Int) async -> Void) {
        guard !MCPWork.shared.isLocked else { return }
        MCPWork.shared.registerImagine(self)
        task?.cancel()
        let started = ImagineRunBook.start(previous: run, songID: songID, flight: flight)
        run = started
        cancelMonitor.start { [weak self] in
            self?.cancel()
        }
        let generation = started.generation
        task = Task { @MainActor in
            await work(generation)
        }
    }

    /// 过期的一代直接返回，不碰当前任务，也不写回。
    func settle(_ decision: (run: ImagineRun?, mayWrite: Bool), cancelled: Bool, write: () -> Void) {
        guard decision.mayWrite else { return }
        run = decision.run
        task = nil
        if !ImagineRunBook.isRunning(run: run, songID: run?.songID ?? "") {
            cancelMonitor.stop()
        }
        if !cancelled {
            write()
        }
    }

    func cancel() {
        task?.cancel()
        // 代数留在 run 里。下一次 begin 会接着加，不会再发成 1。
        run = ImagineRunBook.cancel(current: run)
        task = nil
        cancelMonitor.stop()
    }

    deinit {
        cancelMonitor.stop()
    }
}

final class ImagineCancelMonitor: ObservableObject {
    private var token: Any?

    func start(_ onCancel: @escaping () -> Void) {
        stop()
        token = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            // 键码 53 是 Esc。
            if flags.contains(.command), event.keyCode == 53 {
                onCancel()
                return nil
            }
            return event
        }
    }

    func stop() {
        if let token {
            NSEvent.removeMonitor(token)
            self.token = nil
        }
    }
}

/// Imagine 处理中盖住这一段。浅红色，挡住段内的点击和拖动。
struct ImagineBusyMask: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color.red.opacity(0.16))
            .allowsHitTesting(true)
    }
}

/// 右键按住再拖，把段落滑开，露出左边的 Imagine 和右边的删除。
/// 左键拖动不走这里，交给里面的重排。只点右键、不拖，仍是段落菜单。
struct SwipeDeleteSectionWrapper: View {
    let section: SongSection
    let languages: [String]
    @Binding var sidePanel: SectionSidePanel
    let onHeaderControl: (SectionHeaderControl) -> Void
    @Binding var activeSectionID: UUID?
    @Binding var focusBodyOnNextSectionChange: Bool
    let onDelete: () -> Void
    let onImagine: () -> Void
    let imagineBlocked: Bool
    let reorder: SectionReorderController
    let canRevealActions: () -> Bool

    @State private var offsetX: CGFloat = 0
    @State private var startOffsetX: CGFloat = 0

    private let actionWidth: CGFloat = 80

    var body: some View {
        let isLifted = reorder.sourceID == section.id
        let actionsEnabled = canRevealActions() && !isLifted && !imagineBlocked
        let showsImagine = actionsEnabled && offsetX > 0
        let showsDelete = actionsEnabled && offsetX < 0
        ZStack {
            HStack(spacing: 0) {
                Button {
                    guard canRevealActions() else { return }
                    closeSwipe()
                    onImagine()
                } label: {
                    Image(systemName: "sparkles")
                        .appFont(16)
                        .foregroundStyle(.white)
                        .frame(width: actionWidth - 10, height: 36)
                        .background(Capsule().fill(Color.blue))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .padding(.leading, 5)
                .opacity(showsImagine ? 1 : 0)
                .disabled(!showsImagine)
                .allowsHitTesting(showsImagine)
                .accessibilityHidden(!showsImagine)
                .accessibilityLabel(L("段落Imagine"))
                Spacer(minLength: 0)
                Button(role: .destructive) {
                    guard canRevealActions() else { return }
                    onDelete()
                } label: {
                    Image(systemName: "trash.fill")
                        .appFont(16)
                        .foregroundStyle(.white)
                        .frame(width: actionWidth - 10, height: 36)
                        .background(Capsule().fill(Color.red))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .padding(.trailing, 5)
                .opacity(showsDelete ? 1 : 0)
                .disabled(!showsDelete)
                .allowsHitTesting(showsDelete)
                .accessibilityHidden(!showsDelete)
            }
            .animation(nil, value: actionsEnabled)

            // 上层：段落内容。左键拖动重排；右键拖动才把这一层推开。
            SectionEditorView(
                section: section,
                languages: languages,
                activeSectionID: $activeSectionID,
                focusBodyOnNextSectionChange: $focusBodyOnNextSectionChange,
                sidePanel: $sidePanel,
                onHeaderControl: onHeaderControl,
                imagineBlocked: imagineBlocked,
                dragReveal: reorder.foldedID == section.id ? reorder.revealProgress : nil,
                isLifted: isLifted
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(NSColor.textBackgroundColor))
            .offset(x: actionsEnabled ? offsetX : 0)
            // 按钮展开时禁用内容交互，才能点到 Imagine 和删除。处理中整段都不接收操作。
            .allowsHitTesting(offsetX == 0 && !imagineBlocked && !isLifted)
        }
        .overlay {
            if imagineBlocked {
                ImagineBusyMask()
            }
        }
        .clipped()
        .contentShape(Rectangle())
        .background {
            SectionRightDragCatcher(
                canTrack: { canRevealActions() && !imagineBlocked && reorder.sourceID != section.id },
                register: {
                    reorder.register(id: section.id, row: $0, enabled: offsetX == 0 && !imagineBlocked)
                },
                onTranslation: { dx in
                    NSApp.keyWindow?.makeFirstResponder(nil)
                    let newOffset = startOffsetX + dx
                    withAnimation(.interactiveSpring()) {
                        offsetX = min(max(newOffset, -actionWidth), actionWidth)
                    }
                },
                onFinish: { intent in
                    guard intent == .revealImagine || intent == .revealDelete else { return }
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        if offsetX > actionWidth / 2 {
                            offsetX = actionWidth
                            startOffsetX = actionWidth
                        } else if offsetX < -actionWidth / 2 {
                            offsetX = -actionWidth
                            startOffsetX = -actionWidth
                        } else {
                            offsetX = 0
                            startOffsetX = 0
                        }
                    }
                }
            )
            .allowsHitTesting(false)
        }
        // 点击内容区：若按钮已展开则先关闭
        .onTapGesture {
            if offsetX != 0 {
                closeSwipe()
            }
        }
        // v1.7.9 GT3: 激活段落变化时（点击其他段落）自动关闭删除按钮
        .onChange(of: activeSectionID) { _, _ in
            if offsetX != 0 {
                closeSwipe()
            }
        }
        .onChange(of: actionsEnabled) { _, enabled in
            if !enabled {
                offsetX = 0
                startOffsetX = 0
            }
        }
    }

    private func closeSwipe() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            offsetX = 0
            startOffsetX = 0
        }
    }
}

/// 右键拖动，或触控板双指拖动（按下或不按下）时滑开段落。不挡左键，竖直滑动仍滚动页面。
private struct SectionRightDragCatcher: NSViewRepresentable {
    var canTrack: () -> Bool
    var register: (NSView) -> Void
    var onTranslation: (CGFloat) -> Void
    var onFinish: (SectionDragMath.SectionGestureIntent) -> Void

    func makeNSView(context: Context) -> SectionRightDragCatcherView {
        let view = SectionRightDragCatcherView()
        view.canTrack = canTrack
        view.onTranslation = onTranslation
        view.onFinish = onFinish
        return view
    }

    func updateNSView(_ nsView: SectionRightDragCatcherView, context: Context) {
        nsView.canTrack = canTrack
        if !canTrack() { nsView.resetTracking() }
        nsView.onTranslation = onTranslation
        nsView.onFinish = onFinish
        register(nsView)
    }

    static func dismantleNSView(_ nsView: SectionRightDragCatcherView, coordinator: ()) {
        nsView.teardown()
    }
}

private final class SectionRightDragCatcherView: NSView {
    var canTrack: () -> Bool = { false }
    var onTranslation: ((CGFloat) -> Void)?
    var onFinish: ((SectionDragMath.SectionGestureIntent) -> Void)?
    /// 重放右键给段落菜单时，其他段落不要再把这次点击吃掉。
    private static var passingReplay = false

    private var monitor: Any?
    private var tracking = false
    private var revealed = false
    private var origin = NSPoint.zero
    private var downEvent: NSEvent?
    /// 不按下的双指滑动。只有认领的那一段吃掉水平滑动。
    private var scrollTracking = false
    private var scrollHeld = false
    private var scrollX: CGFloat = 0
    private var scrollY: CGFloat = 0
    private static var scrollOwner: ObjectIdentifier?
    /// 水平滑动松手后，系统还会送惯性滚动。认领过的那段要继续吃掉，避免页面跟着跳。
    private static var momentumSwallow: ObjectIdentifier?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        install()
    }

    override func removeFromSuperview() {
        teardown()
        super.removeFromSuperview()
    }

    func teardown() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        resetTracking()
    }

    func resetTracking() {
        tracking = false
        revealed = false
        downEvent = nil
        if Self.scrollOwner == ObjectIdentifier(self) {
            Self.scrollOwner = nil
        }
        if Self.momentumSwallow == ObjectIdentifier(self) {
            Self.momentumSwallow = nil
        }
        scrollTracking = false
        scrollHeld = false
    }

    private func install() {
        teardown()
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.rightMouseDown, .rightMouseDragged, .rightMouseUp, .scrollWheel]
        ) { [weak self] event in
            guard let self else { return event }
            return self.handle(event)
        }
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        if Self.passingReplay { return event }
        guard let window, event.window === window, !isHiddenOrHasHiddenAncestor else { return event }
        guard canTrack() else {
            resetTracking()
            return event
        }
        if event.type == .scrollWheel {
            return handleScroll(event)
        }
        let button = SectionDragMath.sectionPointerButton(rightButton: true)
        switch event.type {
        case .rightMouseDown:
            let local = convert(event.locationInWindow, from: nil)
            guard bounds.width > 1, bounds.height > 1, bounds.contains(local) else { return event }
            tracking = true
            revealed = false
            origin = event.locationInWindow
            downEvent = event
            return nil
        case .rightMouseDragged:
            guard tracking else { return event }
            let dx = event.locationInWindow.x - origin.x
            let dy = event.locationInWindow.y - origin.y
            let intent = SectionDragMath.sectionGestureIntent(
                button: button,
                translationX: dx,
                translationY: dy,
                ended: false,
                alreadyRevealing: revealed
            )
            if intent == .revealImagine || intent == .revealDelete {
                revealed = true
                onTranslation?(dx)
            }
            return nil
        case .rightMouseUp:
            guard tracking else { return event }
            tracking = false
            let dx = event.locationInWindow.x - origin.x
            let dy = event.locationInWindow.y - origin.y
            let intent = SectionDragMath.sectionGestureIntent(
                button: button,
                translationX: dx,
                translationY: dy,
                ended: true,
                alreadyRevealing: revealed
            )
            let down = downEvent
            downEvent = nil
            revealed = false
            if intent == .contextMenu, let down {
                replayContextClick(down)
            } else {
                onFinish?(intent)
            }
            return nil
        default:
            return event
        }
    }

    /// 不按下的双指滑动。水平的滑出按钮；竖直的留给页面滚动。
    private func handleScroll(_ event: NSEvent) -> NSEvent? {
        if tracking { return event }
        let id = ObjectIdentifier(self)
        let momentum = event.phase == [] && event.momentumPhase != []
        if momentum {
            guard Self.momentumSwallow == id else { return event }
            if event.momentumPhase.contains(.ended) || event.momentumPhase.contains(.cancelled) {
                Self.momentumSwallow = nil
            }
            return nil
        }
        guard event.hasPreciseScrollingDeltas, event.phase != [] else { return event }
        let ending = event.phase.contains(.ended) || event.phase.contains(.cancelled)
        if event.phase.contains(.began) {
            Self.momentumSwallow = nil
            let local = convert(event.locationInWindow, from: nil)
            let inside = bounds.width > 1 && bounds.height > 1 && bounds.contains(local)
            if inside {
                if let owner = Self.scrollOwner, owner != id { return event }
                Self.scrollOwner = id
                scrollTracking = true
                scrollHeld = false
                revealed = false
                scrollX = 0
                scrollY = 0
            }
            if !ending {
                return event
            }
            guard scrollTracking, Self.scrollOwner == id else { return event }
        }
        if ending {
            guard scrollTracking, Self.scrollOwner == id else { return event }
            let held = scrollHeld
            let result = applyScroll(event, ended: true)
            scrollTracking = false
            scrollHeld = false
            revealed = false
            Self.scrollOwner = nil
            if result == nil || held {
                Self.momentumSwallow = id
                return nil
            }
            return event
        }
        guard scrollTracking, Self.scrollOwner == id else { return event }
        return applyScroll(event, ended: false)
    }

    private func applyScroll(_ event: NSEvent, ended: Bool) -> NSEvent? {
        let delta = SectionDragMath.trackpadFingerDelta(
            scrollingDeltaX: event.scrollingDeltaX,
            scrollingDeltaY: event.scrollingDeltaY,
            naturalScrolling: event.isDirectionInvertedFromDevice
        )
        scrollX += delta.x
        scrollY += delta.y
        let claim = SectionDragMath.trackpadSectionScroll(
            fingerX: scrollX,
            fingerY: scrollY,
            ended: ended,
            alreadyRevealing: revealed
        )
        switch claim {
        case .pass:
            return event
        case .hold:
            scrollHeld = true
            return nil
        case .reveal(let intent):
            scrollHeld = true
            revealed = true
            onTranslation?(scrollX)
            if ended {
                onFinish?(intent)
            }
            return nil
        }
    }

    /// 没拖成滑动时，把按下再交给系统，段落菜单照旧弹出。
    private func replayContextClick(_ down: NSEvent) {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        Self.passingReplay = true
        down.window?.sendEvent(down)
        Self.passingReplay = false
        install()
    }
}

// MARK: - 语言切换 Chip

struct LanguageToggleChip: View {
    let language: SongLanguage
    let isOn: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 6) {
                Text(language.localizedDisplayName)
                    .appFont(12, weight: isOn ? .semibold : .regular)
                if isOn {
                    Image(systemName: "checkmark.circle.fill")
                        .appFont(12)
                        .foregroundStyle(.tint)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(isOn ? Color.accentColor.opacity(0.18) : ThemeColor.softFill)
            )
            .overlay(
                Capsule()
                    .strokeBorder(isOn ? Color.accentColor.opacity(0.5) : ThemeColor.mediumStroke,
                                  lineWidth: 1)
            )
            .foregroundStyle(isOn ? Color.accentColor : .primary)
        }
        .buttonStyle(.plain)
        .help(language.localizedDisplayName)
    }
}


final class SongMetadataInput: NSTextField {
    var field: SongMetadataField = .artist

    var canCommitToLibrary: Bool {
        guard field == .bpm, let editor = currentEditor() as? NSTextView else { return true }
        return SongMetadataField.parsedTempo(editor.string) != nil
    }
}

/// AppKit publishes the live value and final edit synchronously, including when a write round resigns the editor.
private struct SongMetadataTextField: NSViewRepresentable {
    let song: Song
    let field: SongMetadataField
    let value: String
    let placeholder: String
    let plain: Bool
    let undo: SongEditUndoCenter

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let input = SongMetadataInput(string: value)
        input.field = field
        input.delegate = context.coordinator
        input.placeholderString = placeholder
        // isBordered 与 isBezeled 互斥，后写边框会丢失系统圆角和内边距。
        input.isBordered = false
        input.isBezeled = !plain
        input.drawsBackground = !plain
        if !plain { input.bezelStyle = .roundedBezel }
        input.lineBreakMode = .byTruncatingTail
        input.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        input.usesSingleLineMode = true
        input.setAccessibilityLabel(field == .bpm ? "BPM" : field == .key ? L("调式") :
                                    field == .tags ? L("标签（逗号分隔）") : placeholder)
        return input
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextField, context: Context) -> CGSize? {
        guard !plain, let width = proposal.width, width.isFinite else { return nil }
        return CGSize(width: width, height: max(26, nsView.intrinsicContentSize.height))
    }

    func updateNSView(_ input: NSTextField, context: Context) {
        input.isEnabled = context.environment.isEnabled
        if input.placeholderString != placeholder { input.placeholderString = placeholder }
        let coordinator = context.coordinator
        coordinator.fieldView = self
        let pointSize = NSFont.systemFontSize * context.environment.appFontScale
        if input.font?.pointSize != pointSize {
            input.font = .systemFont(ofSize: pointSize)
        }
        guard coordinator.modelValue != value else { return }
        coordinator.modelValue = value
        if let editor = input.currentEditor() as? NSTextView { editor.string = value }
        input.stringValue = value
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var fieldView: SongMetadataTextField
        var modelValue: String
        private var before: String?

        init(_ fieldView: SongMetadataTextField) {
            self.fieldView = fieldView
            modelValue = fieldView.value
        }

        func controlTextDidBeginEditing(_ notification: Notification) {
            before = fieldView.field.value(in: fieldView.song)
            if let editor = (notification.object as? NSTextField)?.currentEditor() as? NSTextView {
                editor.allowsUndo = true
                editor.breakUndoCoalescing()
            }
        }

        func controlTextDidChange(_ notification: Notification) {
            guard MCPWork.shared.progress == nil,
                  let editor = (notification.object as? NSTextField)?.currentEditor() as? NSTextView,
                  !editor.hasMarkedText() else { return }
            let field = fieldView.field
            let song = fieldView.song
            MCPWork.shared.willEditMetadata(field, song: song, editor: editor)
            field.write(editor.string, to: song)
            modelValue = field.value(in: song)
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            guard let input = notification.object as? NSTextField else { return }
            let field = fieldView.field
            let song = fieldView.song
            if MCPWork.shared.progress == nil { field.write(input.stringValue, to: song) }
            modelValue = field.value(in: song)
            if input.stringValue != modelValue { input.stringValue = modelValue }
            if let before { fieldView.undo.recordMetadata(song: song, field: field, before: before) }
            before = nil
        }
    }
}
