// 段落编辑器
// v1.4: 段落笔记放在注音列表旁边（横向并排）

import SwiftUI
import SwiftData
import AppKit
import Observation

@Observable
final class SectionRevealProgress {
    var fraction: CGFloat = 1
}

struct SectionEditorView: View {
    static let foldAnimation = Animation.easeInOut(duration: 0.2)
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var editUndo: SongEditUndoCenter
    @Bindable var section: SongSection
    /// 歌曲支持的语言列表（用于注音等语言相关逻辑）
    let languages: [String]
    /// v1.7.2: 当前激活段落 id（与右栏预览 / List 滚动共享）
    /// 内部判断"我是否刚刚被设为激活" → 触发闪烁（仅指定段闪）
    @Binding var activeSectionID: UUID?
    /// v1.7.9 Delta+: 是否允许下一次 activeSectionID 变化触发 TextEditor 聚焦
    /// 用户主动点段落时设为 true，触发一次后清零；切歌时为 false
    @Binding var focusBodyOnNextSectionChange: Bool

    /// v1.7.9 BugStable: 歌词 TextEditor 实际高度（来自 PronunciationEditorView PreferenceKey）
    /// 用它动态计算笔记 TextEditor minHeight，使笔记栏底部对齐歌词 TextEditor 底部
    @State private var lyricsEditorHeight: CGFloat = 120

    /// v1.7.9 BugStable: matchedGeometryEffect 用 namespace 做伸缩过渡
    @Namespace private var animNamespace

    @Binding var sidePanel: SectionSidePanel
    /// 笔记 / 译文 / 折叠。Command 是否按住由调用方读取。
    let onHeaderControl: (SectionHeaderControl) -> Void
    /// Imagine 正在处理这一段时，段内不再接收操作。
    let imagineBlocked: Bool
    var isDragPreview = false
    var dragReveal: SectionRevealProgress?
    var isLifted = false
    @State private var showTypePicker: Bool = false
    /// v1.7.1: 闪烁状态（跳转后临时高亮，800ms 后自动消失）
    @State private var isFlashing: Bool = false

    /// 主要语言（用于 UI 展示）
    var primaryLanguage: String {
        languages.first ?? "ja"
    }

    var preset: SectionTypePreset? { section.preset }
    private var isCollapsed: Bool { isDragPreview || dragReveal != nil || section.isCollapsed }

    var body: some View {
        // 折叠的两侧都挂同一段过渡，靠动画事务驱动。
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader
                .opacity(isLifted ? 0 : 1)
            if !isDragPreview && !section.isCollapsed {
                // 拖动时只动画正文可见高度，正文保持完整尺寸，展开时不重新创建文字视图。
                SectionBodyClip(progress: dragReveal) {
                    sectionBody
                }
                    .allowsHitTesting(dragReveal == nil)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                    .animation(Self.foldAnimation, value: section.isCollapsed)
            } else {
                Color.clear
                    .frame(height: 0)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                    .animation(Self.foldAnimation, value: section.isCollapsed)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(
                    isFlashing
                        ? ThemeColor.flashStroke
                        : (preset?.color ?? .secondary).opacity(0.35),
                    lineWidth: isFlashing ? 1.5 : 1
                )
                .opacity(isLifted ? 0 : 1)
        )
        .padding(5)  // 与外层系统色粗边框间隔 5pt（避免两层 border 接触）
        .overlay(
            RoundedRectangle(cornerRadius: 15)
                .strokeBorder(
                    isFlashing
                        ? ThemeColor.flashStroke
                        : Color(NSColor.separatorColor).opacity(0.6),
                    lineWidth: 2
                )
                .opacity(isLifted ? 0 : 1)
        )
        .contentShape(Rectangle())
        // 点按和拖动同时认。独占的点按会把外层段落拖动吃掉。
        .simultaneousGesture(TapGesture().onEnded {
            guard !imagineBlocked else { return }
            if activeSectionID != section.id {
                // 点按译文或笔记时，原生编辑器已经获得焦点，不能再把它抢到正文。
                focusBodyOnNextSectionChange = !(NSApp.keyWindow?.firstResponder is PassthroughTextView)
                activeSectionID = section.id
            }
        })
        .disabled(imagineBlocked)
        .overlay {
            if imagineBlocked {
                ImagineBusyMask()
            }
        }
        // v1.7.2: 只有"我刚刚被设为激活"的那一段才闪烁（不再所有段落一起闪）
        .onChange(of: activeSectionID) { oldValue, newValue in
            let wasMine = (oldValue == section.id)
            let isNowMine = (newValue == section.id)
            if !wasMine && isNowMine {
                triggerFlash()
            }
        }
        .contextMenu {
            // v1.7.8 Delta: 上移至顶部 + 上移
            Button(L("上移至顶部"), systemImage: "arrow.up.to.line") { moveSection(.top) }
            Button(L("上移"), systemImage: "arrow.up") { moveSection(.up) }
            // v1.7.8 Delta: 下移 + 下移至底部
            Button(L("下移"), systemImage: "arrow.down") { moveSection(.down) }
            Button(L("下移至底部"), systemImage: "arrow.down.to.line") { moveSection(.bottom) }
            Divider()
            Button(L("复制段落"), systemImage: "doc.on.doc") { duplicate() }
            Divider()
            // v1.7.9 Beta: 删除按钮改成红色更显眼（Label + tint + destructive role）
            Button(role: .destructive) {
                delete()
            } label: {
                Label(L("删除"), systemImage: "trash.fill")
            }
            .tint(.red)
        }
    }

    /// 触发闪烁动画（v1.7.3: 500ms 后自动消失）
    private func triggerFlash() {
        withAnimation(.easeOut(duration: 0.1)) {
            isFlashing = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            withAnimation(.easeIn(duration: 0.25)) {
                isFlashing = false
            }
        }
    }

    // MARK: 段落头

    private var sectionHeader: some View {
        HStack(spacing: 8) {
            // 类型图标 + 颜色圆点（固定 28×28）
            ZStack {
                Circle()
                    .fill((preset?.color ?? .primary).opacity(0.15))
                    .frame(width: 28, height: 28)
                Image(systemName: preset?.symbol ?? "text.alignleft")
                    .foregroundStyle(preset?.color ?? .primary)
                    .appFont(13, weight: .semibold)
            }
            .frame(width: 28, height: 28)

            // 段落类型按钮（点击选择类型）
            Button {
                showTypePicker.toggle()
            } label: {
                HStack(spacing: 4) {
                    Text(section.displayName)
                        .appFont(14, weight: .semibold)
                        .foregroundStyle(preset?.color ?? .primary)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .imageScale(.small)
                        .foregroundStyle(.primary)
                }
                .frame(minWidth: 60, alignment: .leading)
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showTypePicker) {
                SectionTypePicker(
                    currentType: section.typeName,
                    currentCustom: section.customName,
                    onPick: { name in
                        guard !imagineBlocked else { return }
                        if name != section.typeName {
                            editUndo.record(.editSectionType, songs: [section.song].compactMap { $0 })
                        }
                        section.typeName = name
                        let p = SectionTypePreset.find(named: name)
                        if let p {
                            section.colorHex = p.colorHex
                            // v1.5: 切换段落类型时强制更新 marker（不再保留旧 customTag）
                            section.marker = p.defaultTag
                            section.customTag = ""  // 清掉旧 customTag
                        }
                        try? context.save()
                        showTypePicker = false
                    },
                    onCustom: { custom in
                        guard !imagineBlocked else { return }
                        editUndo.record(.editSectionType, songs: [section.song].compactMap { $0 })
                        section.typeName = "Custom"
                        section.customName = custom
                        section.marker = "[\(custom)]"
                        section.customTag = ""
                        try? context.save()
                        showTypePicker = false
                    }
                )
                .frame(width: 320, height: 360)
            }

            // Tag 显示（v1.5：自动跟随段落类型变化，不可手动编辑）
            HStack(spacing: 4) {
                Image(systemName: "tag.fill")
                    .imageScale(.small)
                    .foregroundStyle(.secondary)
                Text(section.marker)
                    .appFont(11, weight: .medium, design: .monospaced)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(ThemeColor.mediumFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(ThemeColor.subtleStroke, lineWidth: 0.5)
            )
            .frame(width: 110)
            .help(L("Tag 跟随段落类型自动变化，可在选中后点击段落类型手动调整"))

            Spacer(minLength: 4)

            // 右侧操作按钮组
            HStack(spacing: 2) {
                // 拖动手柄（视觉提示）
                Image(systemName: "line.3.horizontal")
                    .imageScale(.small)
                    .foregroundStyle(Color.primary.opacity(0.4))
                    .frame(width: 22, height: 28)
                    .help(L("长按段落空白处可拖动重排，正文框里拖动只选字"))

                // 译文开关（在笔记左侧；与笔记互斥展开，同一套伸缩动画）
                Button {
                    onHeaderControl(.translation)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "character.book.closed")
                            .imageScale(.small)
                        Text(L("译文"))
                            .appFont(11, weight: .medium)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .frame(minHeight: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(sidePanel == .translation ? Color.accentColor.opacity(0.15) : ThemeColor.subtleFill)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(sidePanel == .translation ? Color.accentColor.opacity(0.45) : Color.clear, lineWidth: 1)
                    )
                    .foregroundStyle(sidePanel == .translation ? Color.accentColor : .primary)
                }
                .buttonStyle(.plain)
                .help(L("段落译文"))
                .fixedSize()

                // 段落笔记开关（带文字 + 图标）
                Button {
                    onHeaderControl(.notes)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "note.text")
                            .imageScale(.small)
                        Text(L("笔记"))
                            .appFont(11, weight: .medium)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .frame(minHeight: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(sidePanel == .notes ? Color.accentColor.opacity(0.15) : ThemeColor.subtleFill)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(sidePanel == .notes ? Color.accentColor.opacity(0.45) : Color.clear, lineWidth: 1)
                    )
                    .foregroundStyle(sidePanel == .notes ? Color.accentColor : .primary)
                }
                .buttonStyle(.plain)
                .help(L("段落笔记"))
                .fixedSize()

                // 折叠
                Button {
                    onHeaderControl(.collapse)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: isCollapsed ? "chevron.down" : "chevron.up")
                            .imageScale(.small)
                        Text(isCollapsed ? L("展开") : L("折叠"))
                            .appFont(11, weight: .medium)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .frame(minHeight: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(ThemeColor.softFill)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(ThemeColor.mediumStroke, lineWidth: 1)
                    )
                    .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)
                .help(isCollapsed ? L("展开") : L("折叠"))
                .fixedSize()
            }
            .fixedSize()
        }
    }

    // MARK: 段落正文（v1.4：注音 + 笔记横向并排）

    private var sectionBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 注音 + 笔记横向并排（笔记可隐藏）
            HStack(alignment: .top, spacing: 10) {
                PronunciationEditorView(
                    section: section,
                    language: primaryLanguage,
                    activeSectionID: $activeSectionID,
                    focusBodyOnNextSectionChange: $focusBodyOnNextSectionChange,
                    lyricsEditorHeight: $lyricsEditorHeight
                )
                .frame(maxWidth: .infinity, alignment: .leading)

                // v1.7.9 GT3 / Extra: if-else 各支都挂 transition；译文与笔记互斥
                if sidePanel == .notes {
                    notesPanel
                        .frame(width: 220)
                        .transition(.opacity.combined(with: .move(edge: .trailing)))
                        .animation(.easeInOut(duration: 0.2), value: sidePanel)
                } else if sidePanel == .translation {
                    translationPanel
                        .frame(width: 220)
                        .transition(.opacity.combined(with: .move(edge: .trailing)))
                        .animation(.easeInOut(duration: 0.2), value: sidePanel)
                } else {
                    Color.clear
                        .frame(width: 0)
                        .transition(.opacity.combined(with: .move(edge: .trailing)))
                        .animation(.easeInOut(duration: 0.2), value: sidePanel)
                }
            }
        }
        .padding(.top, 4)
    }

    /// 段落笔记面板
    private var notesPanel: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: "note.text")
                    .imageScale(.small)
                    .foregroundStyle(.primary)
                Text(L("段落笔记"))
                    .appFont(12, weight: .medium)
                    .foregroundStyle(.primary)
            }
            .fixedSize()

            // v1.7.9 GT3: 改回 PassthroughScrollTextEditor（NSViewRepresentable NSTextView）
            // 解决：点击空白区域聚焦 + 文字顶格 + 回车换行正常 + 高度随内容自适应
            // textContainerInset = (8, 6) 让文字从顶部 6pt 开始
            // 动态 minHeight 同步歌词栏底部：notesHeight = max(120, lyricsEditorHeight + 20)
            PassthroughScrollTextEditor(
                text: $section.notes,
                isFocused: .constant(false),
                fontSize: 13,
                minHeight: max(120, lyricsEditorHeight + 20),
                onEditingSessionEnd: { before in
                    commitSectionText(.notes, before: before)
                },
                dropsFieldUndoOnSessionEnd: true
            )
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(ThemeColor.subtleFill)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(ThemeColor.subtleStroke, lineWidth: 1)
                    )
            )
        }
    }

    /// 段落译文面板（交互与笔记相同）
    private var translationPanel: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: "character.book.closed")
                    .imageScale(.small)
                    .foregroundStyle(.primary)
                Text(L("段落译文"))
                    .appFont(12, weight: .medium)
                    .foregroundStyle(.primary)
            }
            .fixedSize()

            PassthroughScrollTextEditor(
                text: $section.translation,
                isFocused: .constant(false),
                fontSize: 13,
                minHeight: max(120, lyricsEditorHeight + 20),
                onEditingSessionEnd: { before in
                    commitSectionText(.translation, before: before)
                },
                dropsFieldUndoOnSessionEnd: true
            )
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(ThemeColor.subtleFill)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(ThemeColor.subtleStroke, lineWidth: 1)
                    )
            )
        }
    }

    // MARK: 操作

    /// 右键上下移动。顺序先算好，再在移动动画里写回，列表项身份仍是段落自己。
    private func moveSection(_ move: SectionDragMath.SectionOrderMove) {
        guard !imagineBlocked else { return }
        guard let song = section.song else { return }
        let ordered = song.orderedSections
        guard let newIDs = SectionDragMath.sectionIDs(
            after: move,
            orderedIDs: ordered.map(\.id),
            movingID: section.id
        ) else { return }
        editUndo.record(.reorderSections, songs: [song])
        let byID = Dictionary(uniqueKeysWithValues: ordered.map { ($0.id, $0) })
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
            for (index, id) in newIDs.enumerated() {
                byID[id]?.order = index
            }
            try? context.save()
        }
    }

    private func duplicate() {
        guard !imagineBlocked, let song = section.song else { return }
        let before = SongUndoSnapshot.capture(song)
        do {
            guard try SongCopyService.duplicateSection(section, in: context) != nil else { return }
            editUndo.recordRestore(.duplicateSection, snapshot: before)
        } catch { NSAlert(error: error).runModal() }
    }

    /// 离开笔记或译文，或收起那一栏时记一笔。输入过程中仍先撤回这次打字。
    private func commitSectionText(_ field: SongFieldUndo.SectionTextField, before: String) {
        guard let song = section.song else { return }
        let current = SongUndoSnapshot.capture(song)
        guard let snapshot = SongFieldUndo.committedSectionText(
            current: current,
            sectionID: section.id.uuidString,
            field: field,
            before: before
        ) else { return }
        let action: SongEditAction = field == .notes ? .editSectionNotes : .editSectionTranslation
        editUndo.recordRestore(action, snapshot: snapshot)
    }

    private func delete() {
        guard !imagineBlocked else { return }
        guard let song = section.song else { return }
        // 删除前确认
        let title = section.displayName
        let message = L("将删除段落") + "「\(section.marker)」"
        guard DeleteConfirmator.confirm(title: title, message: message) else { return }
        editUndo.record(.deleteSection, songs: [song])
        // 重新排序
        for s in song.orderedSections where s.order > section.order {
            s.order -= 1
        }
        context.delete(section)
        try? context.save()
    }
}

private struct SectionBodyClip<Content: View>: View {
    let progress: SectionRevealProgress?
    @ViewBuilder let content: Content

    var body: some View {
        let fraction = progress?.fraction ?? 1
        SectionBodyReveal(fraction: fraction) { content }
            .clipped()
            .opacity(fraction)
    }
}

private struct SectionBodyReveal: Layout {
    let fraction: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let body = subviews.first else { return .zero }
        let size = body.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: size.width, height: size.height * min(1, max(0, fraction)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading,
                              proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
}

// MARK: - 段落类型选择器（v1.4：跟随界面语言）

private struct SectionTypePicker: View {
    let currentType: String
    let currentCustom: String
    let onPick: (String) -> Void
    let onCustom: (String) -> Void

    @State private var customInput: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("段落类型"))
                .font(.headline)
                .padding(.bottom, 4)

            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 6)], spacing: 6) {
                    ForEach(SectionTypePreset.presets) { preset in
                        Button {
                            onPick(preset.name)
                        } label: {
                            HStack(spacing: 8) {
Image(systemName: preset.symbol)
                                    .foregroundStyle(Color(hex: preset.colorHex) ?? .primary)
                                    // v1.4: 用 preset.localizedName（key 驱动，自动随界面语言切换）
                                    Text(preset.localizedName)
                                        .foregroundStyle(.primary)
                                Spacer()
                                if preset.name == currentType {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.tint)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(preset.name == currentType
                                          ? (Color(hex: preset.colorHex)?.opacity(0.15) ?? Color.accentColor.opacity(0.15))
                                          : ThemeColor.subtleFill)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: 240)

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text(L("自定义段落名"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                HStack {
                    TextField(L("如 Spoken Word"), text: $customInput)
                        .textFieldStyle(.roundedBorder)
                    Button(L("应用")) {
                        guard !customInput.isEmpty else { return }
                        onCustom(customInput)
                    }
                    .disabled(customInput.isEmpty)
                }
            }
        }
        .padding(16)
    }
}
