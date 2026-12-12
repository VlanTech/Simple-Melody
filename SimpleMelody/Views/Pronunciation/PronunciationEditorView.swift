// 读音编辑器
// v1.4: 改回带文字按钮版本（修穿模错位）+ 注音 chip 列表限制高度防错位

import SwiftUI
import SwiftData
import AppKit

struct PronunciationEditorView: View {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var editUndo: SongEditUndoCenter
    @Bindable var section: SongSection
    let language: String
    /// v1.7.2: 当前激活段落 id（与父 SectionEditorView 共享）
    /// 内部判断"我是否刚刚被设为激活" → 聚焦 TextEditor（仅指定段聚焦）
    @Binding var activeSectionID: UUID?
    /// v1.7.9 Delta+: 是否允许本次 activeSectionID 变化触发 TextEditor 聚焦
    /// true = 用户主动点段落 / 歌词预览双击 → 聚焦；false = 切歌 → 不聚焦
    /// 触发一次后会自动清零（设为 false）
    @Binding var focusBodyOnNextSectionChange: Bool

    @State private var showAddPopover: Bool = false
    @State private var showNeedKanjiAlert: Bool = false
    @State private var showClearMenu: Bool = false
    @State private var bodySelectedRange = NSRange(location: 0, length: 0)
    @State private var lastKanjiSelection = NSRange(location: 0, length: 0)
    @State private var pendingBodySelection: NSRange?

    // 添加读音表单
    @State private var newStart: Int = 0
    @State private var newLength: Int = 1
    @State private var newOriginal: String = ""
    @State private var newPhonetic: String = ""

    // 编辑读音表单
    @State private var editingAnnotation: PronunciationAnnotation?
    @State private var editPhonetic: String = ""
    @FocusState private var phoneticFieldFocused: Bool

    /// v1.7.9 Test: 歌词 TextEditor 实际高度回传给父 view，让笔记栏底部对齐
    @Binding var lyricsEditorHeight: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            toolbar
            textEditorSection
        }
        .popover(isPresented: $showAddPopover) {
            addAnnotationPopover
        }
        .alert(L("请先选中要注音的汉字"), isPresented: $showNeedKanjiAlert) {
            Button(L("确定"), role: .cancel) {}
        }
        // v1.7.9 BugStable: 把 TextEditor 实际高度回传给父 view，让笔记栏底部对齐歌词 TextEditor 底部
        .onPreferenceChange(LyricsEditorHeightKey.self) { h in
            if abs(h - lyricsEditorHeight) > 0.5 {
                lyricsEditorHeight = h
            }
        }
    }

    // MARK: 工具栏（v1.4：带文字按钮，修复穿模错位）

    private var toolbar: some View {
        HStack(spacing: 8) {
            beatCountControl
            .fixedSize()

            Spacer(minLength: 8)

            // 右侧：操作按钮组（带文字版，修复穿模）
            HStack(spacing: 6) {
                // 添加读音按钮（带文字）
                Button {
                    prepareAddNew()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus.circle.fill")
                            .imageScale(.small)
                        Text(L("添加读音"))
                            .appFont(12, weight: .medium)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .frame(minHeight: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color.accentColor.opacity(0.15))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(Color.accentColor.opacity(0.45), lineWidth: 1)
                    )
                    .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
                .focusable(false)
                .help(L("为指定位置的文字添加读音"))

                // 删除注音按钮（红色，文字图标）
                Button {
                    deleteAllAnnotations()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "text.badge.minus")
                            .imageScale(.small)
                        Text(L("删除注音"))
                            .appFont(12, weight: .medium)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .frame(minHeight: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color.red.opacity(0.15))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(Color.red.opacity(0.45), lineWidth: 1)
                    )
                    .foregroundStyle(Color.red)
                }
                .buttonStyle(.plain)
                .focusable(false)
                .help(L("删除本段落的全部注音"))
                .disabled(section.annotations.isEmpty)
                .opacity(section.annotations.isEmpty ? 0.4 : 1)
            }
            .fixedSize()
        }
        .frame(minHeight: 32)
    }

    private var beatCountControl: some View {
        let meter = section.song?.beat ?? ""
        let shown = SectionDragMath.effectiveSectionBeatCount(stored: section.beatCount, meter: meter)
        return HStack(spacing: 0) {
            beatStepButton(-1, meter: meter)
                .disabled(shown <= 1)
            Text(String(shown))
                .appFont(13, weight: .semibold)
                .monospacedDigit()
                .frame(minWidth: 32, minHeight: 32)
                .foregroundStyle(.primary)
                .help(L("段落拍子数") + " · " + L("按住 ⌘ 点击可逐拍增减"))
                .accessibilityLabel(L("段落拍子数"))
                .accessibilityValue(String(shown))
            beatStepButton(1, meter: meter)
                .disabled(shown == Int.max)
        }
        .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("段落拍子数"))
    }

    private func beatStepButton(_ delta: Int, meter: String) -> some View {
        let label = L(delta > 0 ? "增加一小节" : "减少一小节")
        let hint = L("按住 ⌘ 点击可逐拍增减")
        return Button {
            let flags = NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags
            stepBeatCount(meter: meter, delta: delta, singleBeat: flags.contains(.command))
        } label: {
            Image(systemName: delta > 0 ? "plus" : "minus")
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 36, height: 32)
                .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label + " · " + hint)
        .accessibilityLabel(label)
        .accessibilityHint(hint)
    }

    private func stepBeatCount(meter: String, delta: Int, singleBeat: Bool) {
        guard isEnabled else { return }
        let next = SectionDragMath.steppedSectionBeatCount(
            stored: section.beatCount, meter: meter, barDelta: delta, singleBeat: singleBeat
        )
        guard next != SectionDragMath.effectiveSectionBeatCount(stored: section.beatCount, meter: meter) else { return }
        editUndo.setSectionBeatCount(next, section: section)
    }

    private func recordRuby() {
        if let song = section.song {
            editUndo.record(.editRuby, songs: [song])
        }
    }

    // MARK: 文本编辑器（v1.4：移除缩进内边距修错位）

    private var textEditorSection: some View {
        // v1.7.9 GT3: 改回 PassthroughScrollTextEditor（NSViewRepresentable NSTextView）
        // 解决：点击空白区域聚焦 + 文字顶格 + 回车换行正常 + 高度随内容自适应
        PassthroughScrollTextEditor(
            text: $section.body,
            // 预览跳转只请求一次原生焦点，不再让 SwiftUI 和 NSTextView 各维护一个焦点。
            isFocused: Binding(
                get: { focusBodyOnNextSectionChange && activeSectionID == section.id },
                set: { if activeSectionID == section.id { focusBodyOnNextSectionChange = $0 } }
            ),
            fontSize: 16,
            minHeight: 120,
            rubyAnnotations: rubySpans,
            editingRubyRange: editingRubyRange,
            onRubyEdit: { span in
                if let anno = annotationMatching(span) {
                    editAnnotation(anno)
                }
            },
            onRubyDelete: { span in
                if let anno = annotationMatching(span) {
                    deleteAnnotation(anno)
                }
            },
            onSelectedRange: { range in
                bodySelectedRange = range
                if LyricsRubyMath.selectedKanjiRun(in: section.body, selection: range) != nil {
                    lastKanjiSelection = range
                }
            },
            onTextEdits: { edits, textBefore in
                remapAnnotations(edits: edits, textBefore: textBefore)
            },
            requestedSelection: $pendingBodySelection
        )
        .popover(item: $editingAnnotation, arrowEdge: .top) { anno in
            editAnnotationSheet(anno)
        }
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(NSColor.textBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(ThemeColor.subtleStroke, lineWidth: 1)
                )
        )
            // v1.7.9 Test: 把 TextEditor 实际高度通过 PreferenceKey 传给父 view，让笔记栏底部对齐
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(key: LyricsEditorHeightKey.self, value: proxy.size.height)
                }
            )
    }

    private var editingRubyRange: NSRange? {
        if let anno = editingAnnotation {
            return NSRange(location: anno.rangeStart, length: anno.rangeLength)
        }
        if showAddPopover, newLength > 0 {
            return NSRange(location: newStart, length: newLength)
        }
        return nil
    }

    private var rubySpans: [LyricsRubySpan] {
        section.orderedAnnotations.map {
            LyricsRubySpan(
                rangeStart: $0.rangeStart,
                rangeLength: $0.rangeLength,
                original: $0.original,
                phonetic: $0.phonetic
            )
        }
    }

    private func annotationMatching(_ span: LyricsRubySpan) -> PronunciationAnnotation? {
        section.annotations.first {
            $0.rangeStart == span.rangeStart && $0.rangeLength == span.rangeLength
        }
    }

    // MARK: 添加读音弹窗

    private var addAnnotationPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("添加读音"))
                .font(.headline)

            VStack(alignment: .leading, spacing: 4) {
                Text(L("原文"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
                Text(newOriginal.isEmpty ? "—" : newOriginal)
                    .font(.callout)
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(ThemeColor.softFill)
                    )
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(phoneticLabel)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
                TextField(phoneticPlaceholder, text: $newPhonetic)
                    .textFieldStyle(.roundedBorder)
                    .focused($phoneticFieldFocused)
            }

            HStack {
                Button(L("取消")) { showAddPopover = false }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button(L("保存")) {
                    saveNewAnnotation()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(newPhonetic.isEmpty || newOriginal.isEmpty || newLength <= 0)
            }
        }
        .padding(16)
        .frame(width: 320)
        .onAppear {
            // onAppear 属于 SwiftUI 的更新事务，这里同步写 @FocusState 会报
            // "Modifying state during view update"；推迟一拍再聚焦
            DispatchQueue.main.async {
                phoneticFieldFocused = true
            }
        }
    }

    private var phoneticLabel: String {
        switch language {
        case "ja": return L("假名读音")
        case "zh", "zh-Hans", "zh-Hant": return L("拼音")
        default: return L("Phonetic")
        }
    }

    private var phoneticPlaceholder: String {
        switch language {
        case "ja": return "せかい"
        case "zh", "zh-Hans", "zh-Hant": return "rú shì jiè"
        default: return "phonetic"
        }
    }

    // MARK: 编辑读音 Sheet

    private func editAnnotationSheet(_ anno: PronunciationAnnotation) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("编辑读音"))
                .font(.headline)

            VStack(alignment: .leading, spacing: 4) {
                Text(L("原文"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
                Text(anno.original)
                    .font(.callout)
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(ThemeColor.softFill)
                    )
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(phoneticLabel)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
                TextField(phoneticPlaceholder, text: $editPhonetic)
                    .textFieldStyle(.roundedBorder)
                    .focused($phoneticFieldFocused)
            }

            HStack {
                Button(L("取消")) { editingAnnotation = nil }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button(role: .destructive) {
                    deleteAnnotation(anno)
                    editingAnnotation = nil
                } label: {
                    Label(L("删除"), systemImage: "trash.fill")
                }
                .tint(.red)
                Button(L("保存")) {
                    guard isEnabled else { return }
                    recordRuby()
                    anno.phonetic = editPhonetic
                    anno.isAutoGenerated = false
                    try? context.save()
                    editingAnnotation = nil
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!isEnabled || editPhonetic.isEmpty)
            }
        }
        .padding(16)
        .frame(width: 320)
        .onAppear {
            // 同上：弹窗内容是在 SwiftUI 更新事务里挂上去的，onAppear 里同步写
            // @State / @FocusState 会触发 "Modifying state during view update"
            let phonetic = anno.phonetic
            DispatchQueue.main.async {
                editPhonetic = phonetic
                phoneticFieldFocused = true
            }
        }
    }

    // MARK: 操作

    private func prepareAddNew() {
        let seed = LyricsRubyMath.selectedKanjiRun(in: section.body, selection: bodySelectedRange)
            ?? LyricsRubyMath.selectedKanjiRun(in: section.body, selection: lastKanjiSelection)
        guard let run = seed, run.length > 0 else {
            showNeedKanjiAlert = true
            return
        }
        bodySelectedRange = run
        lastKanjiSelection = run
        pendingBodySelection = run
        if let existing = section.annotations.first(where: {
            $0.rangeStart == run.location && $0.rangeLength == run.length
        }) {
            editAnnotation(existing)
            return
        }
        newStart = run.location
        newLength = run.length
        newPhonetic = ""
        updateOriginal()
        showAddPopover = true
    }

    private func updateOriginal() {
        let nsBody = section.body as NSString
        let safeStart = max(0, min(newStart, max(0, nsBody.length - 1)))
        let safeLength = max(0, min(newLength, max(0, nsBody.length - safeStart)))
        if safeLength == 0 {
            newOriginal = ""
        } else {
            newOriginal = nsBody.substring(with: NSRange(location: safeStart, length: safeLength))
        }
    }

    private func saveNewAnnotation() {
        guard isEnabled else { return }
        guard !newPhonetic.isEmpty, !newOriginal.isEmpty else { return }
        recordRuby()
        // 检查该位置是否已有注音
        if let existing = section.annotations.first(where: { $0.rangeStart == newStart && $0.rangeLength == newLength }) {
            existing.phonetic = newPhonetic
            existing.isAutoGenerated = false
        } else {
            let anno = PronunciationAnnotation(
                rangeStart: newStart,
                rangeLength: newLength,
                original: newOriginal,
                phonetic: newPhonetic,
                language: languageCodeForPhonetic,
                isAutoGenerated: false
            )
            anno.section = section
            section.annotations.append(anno)
        }
        try? context.save()
        showAddPopover = false
    }

    private var languageCodeForPhonetic: String {
        switch language {
        case "ja": return "ja"
        case "zh", "zh-Hans": return "zh-pinyin"
        case "zh-Hant": return "zh-bopomofo"
        default: return "ipa"
        }
    }

    private func editAnnotation(_ anno: PronunciationAnnotation) {
        editingAnnotation = anno
        editPhonetic = anno.phonetic
    }

    private func deleteAnnotation(_ anno: PronunciationAnnotation) {
        guard isEnabled else { return }
        let title = anno.original
        let message = L("将删除注音") + "「\(anno.phonetic) → \(anno.original)」"
        guard DeleteConfirmator.confirm(title: title, message: message) else { return }
        recordRuby()
        context.delete(anno)
        try? context.save()
    }

    /// 歌词被编辑后，把每一条注音的范围跟着挪，让假名始终压在自己的汉字上。
    /// 编辑在 shouldChangeText 里只是排队，这里（事务结束后的下一拍）按顺序重放：
    /// 编辑点之后的注音整体平移；编辑点落在注音里的按新文本重算，字变了就作废。
    /// 所有范围都会先夹在文本长度内，任何不一致都不会抛异常。
    private func remapAnnotations(edits: [(range: NSRange, replacement: String)], textBefore: String) {
        guard !section.annotations.isEmpty else { return }
        var text = textBefore as NSString
        var changed = false
        var dropped = Set<UUID>()
        for (edit, replacement) in edits {
            let location = max(0, min(edit.location, text.length))
            let length = max(0, min(edit.length, text.length - location))
            let safeEdit = NSRange(location: location, length: length)
            guard let after = text.replacingCharacters(in: safeEdit, with: replacement) as NSString? else { continue }
            for anno in Array(section.annotations) where !dropped.contains(anno.id) {
                switch LyricsRubyMath.remapAnnotation(
                    rangeStart: anno.rangeStart,
                    rangeLength: anno.rangeLength,
                    original: anno.original,
                    edit: safeEdit,
                    replacement: replacement,
                    updatedText: after
                ) {
                case let .keep(rangeStart, rangeLength):
                    if rangeStart != anno.rangeStart || rangeLength != anno.rangeLength {
                        anno.rangeStart = rangeStart
                        anno.rangeLength = rangeLength
                        changed = true
                    }
                case .drop:
                    context.delete(anno)
                    dropped.insert(anno.id)
                    changed = true
                }
            }
            text = after
        }
        if changed { try? context.save() }
    }

    private func deleteAllAnnotations() {
        guard isEnabled else { return }
        let count = section.annotations.count
        guard count > 0 else { return }
        let message = L("将删除 %d 条注音").localized(with: count)
        guard DeleteConfirmator.confirm(title: L("删除注音"), message: message) else { return }
        recordRuby()
        for anno in Array(section.annotations) {
            context.delete(anno)
        }
        try? context.save()
    }
}

// MARK: - v1.7.9 Beta+: 滚轮穿透 TextEditor（光标在歌词编辑栏时滚轮穿透到外层 ScrollView）

/// v1.7.9 Beta+: 自定义 NSScrollView，子类化重写 scrollWheel 不消费滚轮事件，让外层 ScrollView 处理
final class PassthroughScrollView: NSScrollView {
    /// v1.7.9 Delta+: 编辑器最小高度（外部注入，替代硬编码 120）
    var minEditorHeight: CGFloat = 120
    var onViewportWidthChange: ((CGFloat) -> Void)?
    private(set) var lastViewportWidth: CGFloat?

    override func layout() {
        super.layout()
        // 测量实际落下的宽度；SwiftUI 的试探宽度不能改动正在显示的文字容器。
        let width = contentSize.width
        guard width.isFinite, width > 1, width != lastViewportWidth else { return }
        lastViewportWidth = width
        onViewportWidthChange?(width)
    }

    override func scrollWheel(with event: NSEvent) {
        // v1.7.9 Beta+ 修复: 沿视图树向上找外层 NSScrollView，转发滚轮让外层真的滚动
        forwardScrollWheelToOuterScrollView(event: event, from: self)
    }

    // SwiftUI 外框消费实际滚动宽度下回传的高度。试探固有尺寸时无需测正文。
    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: minEditorHeight)
    }
}

private func editorContentHeight(in container: NSTextContainer, verticalInset: CGFloat, minimum: CGFloat) -> CGFloat {
    guard let layout = container.layoutManager else { return minimum }
    layout.ensureLayout(for: container)
    return max(layout.usedRect(for: container).height + verticalInset * 2 + 8, minimum)
}

/// 在正文上方绘制注音。系统文本框自己不会画这段注音属性。
final class LyricsRubyLayoutManager: NSLayoutManager, NSLayoutManagerDelegate {
    var fontSize: CGFloat = 16

    override init() {
        super.init()
        delegate = self
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        delegate = self
    }

    func layoutManager(
        _ layoutManager: NSLayoutManager,
        shouldSetLineFragmentRect lineFragmentRect: UnsafeMutablePointer<NSRect>,
        lineFragmentUsedRect: UnsafeMutablePointer<NSRect>,
        baselineOffset: UnsafeMutablePointer<CGFloat>,
        in textContainer: NSTextContainer,
        forGlyphRange glyphRange: NSRange
    ) -> Bool {
        guard let storage = layoutManager.textStorage else { return false }
        let charRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        var hasRuby = false
        storage.enumerateAttribute(LyricsRubyMath.rubyAttributeName, in: charRange) { value, _, stop in
            if value != nil {
                hasRuby = true
                stop.pointee = true
            }
        }
        guard hasRuby else { return false }
        let extra = LyricsRubyMath.extraLineHeight(fontSize: fontSize)
        lineFragmentRect.pointee.size.height += extra
        lineFragmentUsedRect.pointee.size.height += extra
        baselineOffset.pointee += extra
        return true
    }

    /// 注音不得画出本行和文字视图的左右边。坐标与 drawGlyphs 的 origin 一致。
    fileprivate func rubyColumnLimits(lineRect: NSRect, originX: CGFloat) -> (minX: CGFloat, maxX: CGFloat) {
        let lineMin = originX + lineRect.minX
        let lineMax = originX + lineRect.maxX
        guard let view = firstTextView, view.bounds.width > 1 else {
            return (lineMin, lineMax)
        }
        return LyricsRubyMath.rubyColumnLimit(
            lineMinX: lineMin,
            lineMaxX: lineMax,
            viewMinX: view.bounds.minX,
            viewMaxX: view.bounds.maxX
        )
    }

    override func drawGlyphs(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        super.drawGlyphs(forGlyphRange: glyphsToShow, at: origin)
        guard let storage = textStorage, let container = textContainers.first else { return }
        let charRange = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
        storage.enumerateAttribute(LyricsRubyMath.rubyAttributeName, in: charRange) { value, range, _ in
            guard value != nil,
                  let kana = LyricsRubyMath.rubyText(at: range.location, in: storage),
                  !kana.isEmpty else { return }
            let glyphRange = self.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            var box = boundingRect(forGlyphRange: glyphRange, in: container)
            box.origin.x += origin.x
            box.origin.y += origin.y
            let lineRect = lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
            let rubyFont = NSFont.systemFont(ofSize: max(fontSize * LyricsRubyMath.rubySizeFactor, 8))
            let attrs: [NSAttributedString.Key: Any] = [
                .font: rubyFont,
                .foregroundColor: NSColor.secondaryLabelColor,
            ]
            let rubySize = (kana as NSString).size(withAttributes: attrs)
            let limits = rubyColumnLimits(lineRect: lineRect, originX: origin.x)
            let x = LyricsRubyMath.rubyDrawX(
                baseMinX: box.minX,
                baseWidth: box.width,
                rubyWidth: rubySize.width,
                limitMinX: limits.minX,
                limitMaxX: limits.maxX
            )
            let y = origin.y + lineRect.minY + 1
            let room = limits.maxX - limits.minX
            if room > 0 {
                NSGraphicsContext.saveGraphicsState()
                NSBezierPath(rect: NSRect(
                    x: limits.minX,
                    y: origin.y + lineRect.minY,
                    width: room,
                    height: max(lineRect.height, rubySize.height + 2)
                )).addClip()
                (kana as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: attrs)
                NSGraphicsContext.restoreGraphicsState()
            } else {
                (kana as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: attrs)
            }
        }
    }

    /// 字符选区不动。换行的底色会铺满行尾空白，这里按行裁回到最后一个字。
    /// 跨行选区里，系统会把后面整行收成一个大矩形，不能按其中一行的宽度去裁全部。
    override func fillBackgroundRectArray(
        _ rectArray: UnsafePointer<NSRect>,
        count rectCount: Int,
        forCharacterRange charRange: NSRange,
        color: NSColor
    ) {
        guard rectCount > 0 else { return }
        let origin = firstTextView?.textContainerOrigin ?? .zero
        let lines = selectionLineBands()
        var kept: [NSRect] = []
        kept.reserveCapacity(rectCount)
        for index in 0..<rectCount {
            kept.append(contentsOf: clipBackgroundRect(rectArray[index], origin: origin, lines: lines))
        }
        guard !kept.isEmpty else { return }
        kept.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            super.fillBackgroundRectArray(base, count: buffer.count, forCharacterRange: charRange, color: color)
        }
    }

    private func clipBackgroundRect(
        _ proposed: NSRect,
        origin: NSPoint,
        lines: [LyricsRubyMath.SelectionLineBand]
    ) -> [NSRect] {
        if let slices = backgroundSlices(proposed, origin: origin, lines: lines) {
            return slices
        }
        if origin != .zero, let slices = backgroundSlices(proposed, origin: .zero, lines: lines) {
            return slices
        }
        return [proposed]
    }

    /// 对上了行才返回。原点不对、一行都碰不到时返回 nil，换容器坐标再试。
    private func backgroundSlices(
        _ proposed: NSRect,
        origin: NSPoint,
        lines: [LyricsRubyMath.SelectionLineBand]
    ) -> [NSRect]? {
        let containerRect = proposed.offsetBy(dx: -origin.x, dy: -origin.y)
        guard let slices = LyricsRubyMath.selectionHighlightRects(proposed: containerRect, lines: lines) else {
            return nil
        }
        return slices.map { $0.offsetBy(dx: origin.x, dy: origin.y) }
    }

    private func selectionLineBands() -> [LyricsRubyMath.SelectionLineBand] {
        let count = numberOfGlyphs
        guard count > 0 else { return [] }
        var bands: [LyricsRubyMath.SelectionLineBand] = []
        enumerateLineFragments(forGlyphRange: NSRange(location: 0, length: count)) { rect, _, _, glyphRange, _ in
            bands.append(LyricsRubyMath.SelectionLineBand(
                minY: rect.minY,
                maxY: rect.maxY,
                textEndX: self.textEndX(lineGlyphs: glyphRange, lineRect: rect)
            ))
        }
        let extra = extraLineFragmentRect
        if extra.height > 0.5 {
            bands.append(LyricsRubyMath.SelectionLineBand(
                minY: extra.minY,
                maxY: extra.maxY,
                textEndX: nil
            ))
        }
        return bands
    }

    /// 有字又有换行时，返回换行起点。空行和没有换行的行返回 nil。
    private func textEndX(lineGlyphs: NSRange, lineRect: NSRect) -> CGFloat? {
        guard let storage = textStorage, lineGlyphs.length > 0 else { return nil }
        let ns = storage.string as NSString
        let end = min(NSMaxRange(lineGlyphs), numberOfGlyphs)
        guard end > lineGlyphs.location else { return nil }
        var items: [(character: UInt16, x: CGFloat)] = []
        items.reserveCapacity(end - lineGlyphs.location)
        for glyph in lineGlyphs.location..<end {
            let charIndex = characterIndexForGlyph(at: glyph)
            let character: UInt16 = charIndex < ns.length ? ns.character(at: charIndex) : 0
            items.append((character, location(forGlyphAt: glyph).x))
        }
        return LyricsRubyMath.selectionTextEndX(lineMinX: lineRect.minX, glyphLocations: items)
    }
}

/// 插入线不拦截鼠标，让 AppKit 继续处理点击、拖选和输入法。
private final class LyricsInsertionIndicator: NSTextInsertionIndicator {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// v1.7.9 Beta+: 自定义 NSTextView，重写 scrollWheel 把滚轮事件转发到外层 NSScrollView
final class PassthroughTextView: NSTextView {
    /// v1.7.9 Delta+: 编辑器最小高度（外部注入，替代硬编码 120）
    var minEditorHeight: CGFloat = 120
    var rubySpans: [LyricsRubySpan] = []
    var editingRubyRange: NSRange? {
        didSet {
            if editingRubyRange != oldValue { scheduleCaretUpdate() }
        }
    }
    var onRubyEdit: ((LyricsRubySpan) -> Void)?
    var onRubyDelete: ((LyricsRubySpan) -> Void)?
    var onSelectedRange: ((NSRange) -> Void)?
    /// 歌词编辑结束后统一回报（范围 + 替换文本），用于同步注音范围。
    /// 只在编辑事务之外被调用，见 shouldChangeText / flushPendingEdits。
    var onTextEdits: (([(range: NSRange, replacement: String)], String) -> Void)?
    /// 仅在 SwiftUI 最终拆掉编辑器时收尾，临时换父视图仍保留协调器。
    var onPrepareForRemoval: (() -> Void)?
    private let editingUndoManager = UndoManager()
    private var isRetiring = false
    private struct MeasurementKey: Equatable {
        var width: CGFloat
        var inset: NSSize
        var minimum: CGFloat
        var fontSize: CGFloat
    }
    private var measuredKey: MeasurementKey?
    private var measuredHeight: CGFloat = 0
    private weak var measuredStorage: NSTextStorage?
    private var storageObserver: NSObjectProtocol?

    deinit {
        if let storageObserver { NotificationCenter.default.removeObserver(storageObserver) }
    }

    private func observeMeasurementChanges() {
        guard measuredStorage !== textStorage else { return }
        if let storageObserver { NotificationCenter.default.removeObserver(storageObserver) }
        measuredStorage = textStorage
        measuredKey = nil
        guard let storage = textStorage else { return }
        storageObserver = NotificationCenter.default.addObserver(
            forName: NSTextStorage.didProcessEditingNotification, object: storage, queue: nil
        ) { [weak self] _ in
            // 包括等长替换、外部写回、IME 和注音属性变化，不在这里触发 SwiftUI 更新。
            self?.measuredKey = nil
        }
    }

    private func measuredContentHeight() -> CGFloat {
        observeMeasurementChanges()
        guard let layoutManager, let textContainer else { return minEditorHeight }
        let key = MeasurementKey(
            width: textContainer.containerSize.width, inset: textContainerInset,
            minimum: minEditorHeight,
            fontSize: (layoutManager as? LyricsRubyLayoutManager)?.fontSize ?? font?.pointSize ?? 16
        )
        if measuredKey == key { return measuredHeight }
        let height = editorContentHeight(in: textContainer, verticalInset: textContainerInset.height, minimum: minEditorHeight)
        measuredKey = key
        measuredHeight = height
        return height
    }
    private(set) var interactionLocked = false

    /// SwiftUI 的命中测试不能阻断已取得第一响应者的键盘输入，原生层也必须只读。
    func setInteractionLocked(_ locked: Bool) {
        guard interactionLocked != locked else { return }
        if locked {
            if hasMarkedText() { unmarkText() }
            flushPendingEdits()
            if window?.firstResponder === self { window?.makeFirstResponder(nil) }
            breakUndoCoalescing()
        }
        interactionLocked = locked
        isEditable = !locked
        scheduleCaretUpdate()
    }

    override var acceptsFirstResponder: Bool { !interactionLocked && super.acceptsFirstResponder }

    override func keyDown(with event: NSEvent) {
        guard !interactionLocked else { return }
        super.keyDown(with: event)
    }
    private var menuSpan: LyricsRubySpan?
    private var pointerTracking: NSTrackingArea?
    private var caret: LyricsInsertionIndicator?
    private var caretUpdateScheduled = false
    private weak var suspendedFocusWindow: NSWindow?

    override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override var isOpaque: Bool { false }

    /// 撤回记在自己身上，不记到窗口。收起笔记或译文后窗口里就不会留着已释放的目标。
    override var undoManager: UndoManager? { editingUndoManager }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if let window, newWindow !== window {
            NotificationCenter.default.removeObserver(self, name: NSWindow.didBecomeKeyNotification, object: window)
            NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: window)
            // 重新挂载、调整面板时也会暂时移出窗口。此处销毁 delegate 会让
            // 重新挂回的同一实例既没有光标，又无法再将输入写回绑定。
            if window.firstResponder === self {
                if newWindow == nil && !isRetiring { suspendedFocusWindow = window }
                window.makeFirstResponder(nil)
            }
            hideCaret()
            // 离开窗口即结束本次原生编辑，避免独立撤回栈继续持有已摘下的视图。
            // 保留 delegate、绑定与 allowsUndo，重新挂载后仍能开始新的编辑事务。
            breakUndoCoalescing()
            editingUndoManager.removeAllActions()
            clearWindowUndo(window)
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window {
            if suspendedFocusWindow === window, !isRetiring, isEditable, window.isKeyWindow,
               window.firstResponder == nil || window.firstResponder === window {
                window.makeFirstResponder(self)
            }
            suspendedFocusWindow = nil
            NotificationCenter.default.addObserver(self, selector: #selector(keyWindowChanged),
                                                   name: NSWindow.didBecomeKeyNotification, object: window)
            NotificationCenter.default.addObserver(self, selector: #selector(keyWindowChanged),
                                                   name: NSWindow.didResignKeyNotification, object: window)
        }
        scheduleCaretUpdate()
    }

    @objc private func keyWindowChanged(_ notification: Notification) {
        scheduleCaretUpdate()
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { scheduleCaretUpdate(enteringFocus: true) }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        if accepted { hideCaret() }
        return accepted
    }

    override func layout() {
        super.layout()
        scheduleCaretUpdate()
    }

    /// 拆掉前交还第一响应者，并清掉还指向这个视图的撤回。
    func prepareForRemoval() {
        guard !isRetiring else { return }
        isRetiring = true
        caret?.removeFromSuperview()
        caret = nil
        onPrepareForRemoval?()
        onPrepareForRemoval = nil
        onRubyEdit = nil
        onRubyDelete = nil
        onSelectedRange = nil
        onTextEdits = nil
        breakUndoCoalescing()
        if let window {
            if window.firstResponder === self { window.makeFirstResponder(nil) }
            clearWindowUndo(window)
        }
        allowsUndo = false
        delegate = nil
        editingUndoManager.removeAllActions()
    }

    private func clearWindowUndo(_ host: NSWindow) {
        if let windowUndo = host.undoManager, windowUndo !== editingUndoManager {
            windowUndo.removeAllActions(withTarget: self)
            if let storage = textStorage {
                windowUndo.removeAllActions(withTarget: storage)
            }
        }
    }

    override func paste(_ sender: Any?) {
        guard !interactionLocked else { return }
        pasteAsPlainText(sender)
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting flag: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: flag)
        // 选区变化可能正发生在 SwiftUI 更新 NSViewRepresentable 的过程中：
        // applyRuby 回写 selectedRanges、applyRequestedSelection 设定选区、换字后
        // AppKit 收拢选区，都会走到这里。此刻同步回调会改到 @State，触发
        // "Modifying state during view update"。所以推到下一个 runloop 再回报；
        // 这期间选区又动了就丢掉这一次，只回报最终值。
        let reported = selectedRange()
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isRetiring, self.selectedRange() == reported else { return }
            self.onSelectedRange?(reported)
        }
        scheduleCaretUpdate()
    }

    // 注音行由我们提供正文位置，闪烁和输入时的暂停交给系统。禁止另画一条满行高的光标。
    override var shouldDrawInsertionPoint: Bool { false }

    private func hideCaret() {
        if let caret, caret.displayMode != .hidden { caret.displayMode = .hidden }
    }

    private func scheduleCaretUpdate(enteringFocus: Bool = false) {
        guard !isRetiring, !caretUpdateScheduled,
              enteringFocus || caret?.displayMode == .automatic || window?.firstResponder === self else { return }
        caretUpdateScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.caretUpdateScheduled = false
            self.updateCaret()
        }
    }

    private func updateCaret() {
        let selection = selectedRange()
        guard !isRetiring, !interactionLocked, editingRubyRange == nil, isEditable,
              let window, window.isKeyWindow, window.firstResponder === self,
              selectedRanges.count == 1, selection.length == 0,
              let storage = textStorage, selection.location <= storage.length else {
            hideCaret()
            return
        }

        // 使用 NSTextInputClient 的插入边界。字形包围盒可能含字形外延、换行空白和整段行宽。
        var screenRect = firstRect(forCharacterRange: selection, actualRange: nil)
        if screenRect.height <= 0, selection.location < storage.length {
            let start = (storage.string as NSString).rangeOfComposedCharacterSequence(at: selection.location).location
            screenRect = firstRect(forCharacterRange: NSRange(location: start, length: 0), actualRange: nil)
        }
        if screenRect.height <= 0, let textContainer {
            layoutManager?.ensureLayout(for: textContainer)
            screenRect = firstRect(forCharacterRange: selection, actualRange: nil)
        }
        // TextKit 在排版中途可能暂时不给出坐标，等下一次 layout 再定位。
        guard screenRect.height > 0 else { return }
        let line = convert(window.convertFromScreen(screenRect), from: nil)
        let frame = caretFrame(in: line, characterIndex: selection.location, scale: window.backingScaleFactor)
        let indicator: LyricsInsertionIndicator
        if let caret {
            indicator = caret
        } else {
            indicator = LyricsInsertionIndicator(frame: frame)
            indicator.color = LyricsRubyMath.caretColor
            indicator.automaticModeOptions.insert(.showWhileTracking)
            indicator.setAccessibilityElement(false)
            caret = indicator
        }
        if indicator.superview !== self { addSubview(indicator) }
        if indicator.frame != frame { indicator.frame = frame }
        if indicator.displayMode != .automatic { indicator.displayMode = .automatic }
    }

    private func caretFrame(in line: NSRect, characterIndex: Int, scale: CGFloat) -> NSRect {
        var frame = line
        if !rubySpans.isEmpty, let layout = layoutManager as? LyricsRubyLayoutManager,
           let storage = textStorage, storage.length > 0 {
            let glyphIndex = layout.glyphIndexForCharacter(at: min(characterIndex, storage.length - 1))
            if glyphIndex < layout.numberOfGlyphs {
                var lineGlyphs = NSRange()
                let fragment = layout.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: &lineGlyphs)
                let chars = layout.characterRange(forGlyphRange: lineGlyphs, actualGlyphRange: nil)
                let localY = line.minY - textContainerOrigin.y
                if localY >= fragment.minY - 0.5, localY < fragment.maxY - 0.5,
                   rubySpans.contains(where: { NSIntersectionRange($0.nsRange, chars).length > 0 }) {
                    // 使用已排好的注音行片段，避免把空白尾行当成上一行的注音带。
                    frame.origin.y = fragment.minY + textContainerOrigin.y
                    frame.size.height = fragment.height
                    frame = LyricsRubyMath.caretRect(
                        from: frame,
                        extraRubyHeight: LyricsRubyMath.extraLineHeight(fontSize: layout.fontSize),
                        baseLineHeight: LyricsRubyMath.baseLineHeight(font: font ?? .systemFont(ofSize: layout.fontSize)),
                        lineHasRuby: true
                    )
                }
            }
        }
        return LyricsRubyMath.alignCaret(frame, scale: scale)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let pointerTracking {
            removeTrackingArea(pointerTracking)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .cursorUpdate, .activeInKeyWindow, .inVisibleRect, .mouseEnteredAndExited],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        pointerTracking = area
    }

    override func resetCursorRects() {
        discardCursorRects()
        // 编辑框内一律 I 形指针，只有可点按的注音给箭头
        addCursorRect(bounds, cursor: .iBeam)
        for span in rubySpans {
            guard let rect = rubyHitRect(for: span) else { continue }
            addCursorRect(rect, cursor: .arrow)
        }
    }

    override func cursorUpdate(with event: NSEvent) {
        applyPointer(at: event)
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        applyPointer(at: event)
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        applyPointer(at: event)
    }

    private func applyPointer(at event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if pointerKind(at: point) == .iBeam {
            NSCursor.iBeam.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    private func pointerKind(at point: NSPoint) -> LyricsRubyMath.PointerKind {
        LyricsRubyMath.pointerKind(overTappableRuby: tappableRubySpan(at: point) != nil)
    }

    /// 一条注音的可点按区域（视图坐标）。与绘制同一处起点，不越出栏的左右边。
    private func rubyHitRect(for span: LyricsRubySpan) -> NSRect? {
        guard let layout = layoutManager as? LyricsRubyLayoutManager,
              let container = textContainer,
              layout.numberOfGlyphs > 0 else { return nil }
        let glyphRange = layout.glyphRange(forCharacterRange: span.nsRange, actualCharacterRange: nil)
        guard glyphRange.length > 0, glyphRange.location != NSNotFound else { return nil }
        let box = layout.boundingRect(forGlyphRange: glyphRange, in: container)
        let lineRect = layout.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
        let rubyFont = NSFont.systemFont(ofSize: max(layout.fontSize * LyricsRubyMath.rubySizeFactor, 8))
        let rubyWidth = (span.phonetic as NSString).size(withAttributes: [.font: rubyFont]).width
        let origin = textContainerOrigin
        let viewMin = bounds.width > 1 ? bounds.minX - origin.x : lineRect.minX
        let viewMax = bounds.width > 1 ? bounds.maxX - origin.x : lineRect.maxX
        let limits = LyricsRubyMath.rubyColumnLimit(
            lineMinX: lineRect.minX,
            lineMaxX: lineRect.maxX,
            viewMinX: viewMin,
            viewMaxX: viewMax
        )
        return LyricsRubyMath.rubyHitRect(
            baseBox: box,
            rubyWidth: rubyWidth,
            lineMinY: lineRect.minY,
            extraRubyHeight: LyricsRubyMath.extraLineHeight(fontSize: layout.fontSize),
            limitMinX: limits.minX,
            limitMaxX: limits.maxX
        ).offsetBy(dx: origin.x, dy: origin.y)
    }

    /// 注音带里真正能点的那一块：点按进入编辑，右键出「编辑读音 / 删除」菜单
    private func tappableRubySpan(at point: NSPoint) -> LyricsRubySpan? {
        rubySpans.first { span in
            rubyHitRect(for: span)?.contains(point) ?? false
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard !interactionLocked else { return }
        if let span = tappableRubySpan(at: convert(event.locationInWindow, from: nil)) {
            window?.makeFirstResponder(nil)
            onRubyEdit?(span)
            return
        }
        // 文本框里按下并拖动只选字，不开始段落重排。
        super.mouseDown(with: event)
    }

    /// 双击行尾空白会选中换行，只剩一条比光标还细的缝。改到这一行最后一个字再选词。
    override func selectionRange(forProposedRange proposedCharRange: NSRange, granularity: NSSelectionGranularity) -> NSRange {
        guard granularity == .selectByWord, let storage = textStorage else {
            return super.selectionRange(forProposedRange: proposedCharRange, granularity: granularity)
        }
        let proposed = LyricsRubyMath.proposedWordHit(in: storage.string as NSString, proposed: proposedCharRange)
        return super.selectionRange(forProposedRange: proposed, granularity: granularity)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard !interactionLocked else { return nil }
        guard let span = tappableRubySpan(at: convert(event.locationInWindow, from: nil)) else {
            return super.menu(for: event)
        }
        menuSpan = span
        let menu = NSMenu()
        let edit = NSMenuItem(title: L("编辑读音"), action: #selector(editRubyFromMenu(_:)), keyEquivalent: "")
        edit.target = self
        menu.addItem(edit)
        let del = NSMenuItem(title: L("删除"), action: #selector(deleteRubyFromMenu(_:)), keyEquivalent: "")
        del.target = self
        menu.addItem(del)
        return menu
    }

    @objc private func editRubyFromMenu(_ sender: Any?) {
        if let span = menuSpan { onRubyEdit?(span) }
    }

    @objc private func deleteRubyFromMenu(_ sender: Any?) {
        if let span = menuSpan { onRubyDelete?(span) }
    }

    override func scrollWheel(with event: NSEvent) {
        // v1.7.9 Beta+ 修复: 不调 super（NSTextView 默认不消费滚轮，但 enclosingScrollView 会消费）
        // 沿视图树向上找外层 NSScrollView，转发滚轮让外层真的滚动
        forwardScrollWheelToOuterScrollView(event: event, from: self)
    }

    // v1.7.9 Delta+: 高度自适应——按内容撑开（最小值由外部 minEditorHeight 决定）
    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: measuredContentHeight())
    }

    override func didChangeText() {
        super.didChangeText()
        relayoutForContent()
        // 普通输入/删除：当帧就把注音范围重算到位，避免下一帧才挪的错位闪烁
        flushPendingEdits()
    }

    /// 输入法组词更新不触发 didChangeText，这里补上同样的当帧重算
    override func setMarkedText(_ string: Any?, selectedRange: NSRange, replacementRange: NSRange) {
        guard !interactionLocked else { return }
        // 父类签名是 Any!/Any，直接传 Any? 会触发「隐式从 Any? 转 Any」的
        // 编译告警；输入系统实际不会传 nil，空串兜底不改变行为。
        super.setMarkedText(string ?? "", selectedRange: selectedRange, replacementRange: replacementRange)
        flushPendingEdits()
    }

    /// 编辑事务里绝不能动模型：一旦触发界面更新，注音会重建富文本，
    /// 文字系统的标记范围就失效，下一次按键会因替换范围越界而卡死输入。
    /// 所以这里只记录，等事务结束后的下一拍再统一回报。
    private var pendingEdits: [(range: NSRange, replacement: String, textBefore: String)] = []
    private var flushScheduled = false

    override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool {
        guard !interactionLocked else { return false }
        #if !SMELODY_XCTEST
        guard !MCPWork.shared.isLocked else { return false }
        #endif
        // 拖放编号有时不走拖放回调，而在这里才变成要插入的字符串。
        if let replacementString, SectionDragMath.isSectionIDPayload(replacementString) {
            return false
        }
        let allowed = super.shouldChangeText(in: affectedCharRange, replacementString: replacementString)
        if allowed {
            #if !SMELODY_XCTEST
            MCPWork.shared.willEditText(self)
            #endif
            pendingEdits.append((affectedCharRange, replacementString ?? "", string))
            if !flushScheduled {
                flushScheduled = true
                DispatchQueue.main.async { [weak self] in self?.flushPendingEdits() }
            }
        }
        return allowed
    }

    func flushPendingEdits() {
        flushScheduled = false
        guard !pendingEdits.isEmpty else { return }
        let edits = pendingEdits
        pendingEdits.removeAll()
        // 按序重放出最终文本；与文字视图当前内容不一致（整段换字/换段）就放弃。
        // 注意：不能拿 section.body 比——输入法标记文本期间绑定会滞后，
        // 重放文本比绑定新是正常现象，误判会导致注音永远不挪。
        var text = edits[0].textBefore as NSString
        for edit in edits {
            let loc = max(0, min(edit.range.location, text.length))
            let len = max(0, min(edit.range.length, text.length - loc))
            text = text.replacingCharacters(in: NSRange(location: loc, length: len), with: edit.replacement) as NSString
        }
        guard text as String == string else {
            return
        }
        onTextEdits?(edits.map { (range: $0.range, replacement: $0.replacement) }, edits[0].textBefore)
    }

    /// 只重算内容高度，不整页刷新。边框伸缩由外层 SwiftUI 的 frame 来做。
    func relayoutForContent() {
        guard let layoutManager, let textContainer else { return }
        layoutManager.ensureLayout(for: textContainer)
        window?.invalidateCursorRects(for: self)
        scheduleCaretUpdate()
    }

    func fittedHeight(forWidth width: CGFloat) -> CGFloat {
        guard width.isFinite, width > 1 else { return measuredContentHeight() }
        let inset = textContainerInset.width * 2
        let size = NSSize(
            width: max(width - inset, 1),
            height: CGFloat.greatestFiniteMagnitude
        )
        if textContainer?.containerSize != size {
            textContainer?.containerSize = size
            scheduleCaretUpdate()
        }
        return measuredContentHeight()
    }

    // 进入、移动、准备放下、真正写下之前都问同一份判定。编号可能晚一点才变成字符串。
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if Self.shouldRejectSectionDrag(sender) { return [] }
        return super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        if Self.shouldRejectSectionDrag(sender) { return [] }
        return super.draggingUpdated(sender)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if Self.shouldRejectSectionDrag(sender) { return false }
        return super.prepareForDragOperation(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if Self.shouldRejectSectionDrag(sender) { return false }
        return super.performDragOperation(sender)
    }

    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        if Self.pasteboardCarriesSectionID(pboard, extraType: type) { return false }
        return super.readSelection(from: pboard, type: type)
    }

    static func shouldRejectSectionDrag(_ sender: NSDraggingInfo) -> Bool {
        pasteboardCarriesSectionID(sender.draggingPasteboard)
    }

    /// 只收集类型和字符串，收不收交给 SectionDragMath。
    static func pasteboardCarriesSectionID(
        _ pasteboard: NSPasteboard,
        extraType: NSPasteboard.PasteboardType? = nil
    ) -> Bool {
        var typeIDs = (pasteboard.types ?? []).map(\.rawValue)
        var strings: [String] = []
        let stringTypes: [NSPasteboard.PasteboardType] = [
            .string,
            NSPasteboard.PasteboardType("public.utf8-plain-text"),
            NSPasteboard.PasteboardType("public.plain-text"),
            NSPasteboard.PasteboardType("NSStringPboardType"),
            NSPasteboard.PasteboardType(SectionDragMath.sectionIDTypeIdentifier)
        ]
        func absorb(type: NSPasteboard.PasteboardType, string: String?, data: Data?) {
            typeIDs.append(type.rawValue)
            if let string { strings.append(string) }
            if let data, let text = String(data: data, encoding: .utf8) {
                strings.append(text)
            }
        }
        if let extraType {
            absorb(
                type: extraType,
                string: pasteboard.string(forType: extraType),
                data: pasteboard.data(forType: extraType)
            )
        }
        let items = pasteboard.pasteboardItems ?? []
        if items.isEmpty {
            for type in stringTypes {
                absorb(
                    type: type,
                    string: pasteboard.string(forType: type),
                    data: pasteboard.data(forType: type)
                )
            }
        } else {
            for item in items {
                for type in item.types {
                    absorb(
                        type: type,
                        string: item.string(forType: type),
                        data: item.data(forType: type)
                    )
                }
                for type in stringTypes where !item.types.contains(type) {
                    absorb(
                        type: type,
                        string: item.string(forType: type),
                        data: item.data(forType: type)
                    )
                }
            }
        }
        return SectionDragMath.shouldRejectLyricsDrop(
            pasteboardStrings: strings,
            pasteboardTypeIDs: typeIDs
        )
    }
}

/// v1.7.9 Beta+: 沿视图树向上找第一个不是当前 ScrollView 的 NSScrollView，转发滚轮事件
private func forwardScrollWheelToOuterScrollView(event: NSEvent, from view: NSView) {
    // 从 view 的 enclosingScrollView 之上开始找（跳过自己这层 NSScrollView）
    let startView: NSView? = (view is NSScrollView) ? view.superview : (view.enclosingScrollView?.superview ?? view.superview)
    var current: NSView? = startView
    while let v = current {
        if let sv = v as? NSScrollView {
            // 找到外层 NSScrollView → 让它自己处理滚轮
            sv.scrollWheel(with: event)
            return
        }
        current = v.superview
    }
    // 找不到外层 NSScrollView → 不做任何事
}

/// 外层只动画边框高度（和段落展开/收起同一套 easeInOut 0.2），文字本身不跟着拉伸或闪。
struct PassthroughScrollTextEditor: View {
    @Environment(\.appFontScale) private var fontScale
    @Binding var text: String
    @Binding var isFocused: Bool
    var fontSize: CGFloat = 16
    var minHeight: CGFloat = 120
    var rubyAnnotations: [LyricsRubySpan] = []
    var editingRubyRange: NSRange? = nil
    var onRubyEdit: (LyricsRubySpan) -> Void = { _ in }
    var onRubyDelete: (LyricsRubySpan) -> Void = { _ in }
    var onSelectedRange: (NSRange) -> Void = { _ in }
    var onTextEdits: ([(range: NSRange, replacement: String)], String) -> Void = { _, _ in }
    var requestedSelection: Binding<NSRange?> = .constant(nil)
    var onEditingSessionEnd: (String) -> Void = { _ in }
    var dropsFieldUndoOnSessionEnd: Bool = false
    var sizesInLayout: Bool = false
    @State private var boxHeight: CGFloat = 120

    private var resolvedFontSize: CGFloat {
        AppFontMetrics.size(fontSize, scale: fontScale)
    }

    var body: some View {
        PassthroughScrollTextEditorNS(
            text: $text,
            isFocused: $isFocused,
            fontSize: resolvedFontSize,
            minHeight: minHeight,
            rubyAnnotations: rubyAnnotations,
            editingRubyRange: editingRubyRange,
            onRubyEdit: onRubyEdit,
            onRubyDelete: onRubyDelete,
            onSelectedRange: onSelectedRange,
            onTextEdits: onTextEdits,
            requestedSelection: requestedSelection,
            onEditingSessionEnd: onEditingSessionEnd,
            dropsFieldUndoOnSessionEnd: dropsFieldUndoOnSessionEnd,
            onFittedHeight: sizesInLayout ? nil : { h, animated in
                let target = max(minHeight, h)
                guard abs(target - boxHeight) > 1 else { return }
                if animated {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        boxHeight = target
                    }
                } else {
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        boxHeight = target
                    }
                }
            }
        )
        .frame(height: sizesInLayout ? nil : max(boxHeight, minHeight), alignment: .top)
        .clipped()
        .onChange(of: minHeight) { _, newMin in
            if !sizesInLayout && boxHeight < newMin {
                withAnimation(.easeInOut(duration: 0.2)) {
                    boxHeight = newMin
                }
            }
        }
        .onAppear {
            if !sizesInLayout && boxHeight < minHeight { boxHeight = minHeight }
        }
    }
}

/// v1.7.9 Beta+: NSViewRepresentable 包装 NSTextView，禁用内部垂直滚动，让滚轮穿透
private struct PassthroughScrollTextEditorNS: NSViewRepresentable {
    @Environment(\.isEnabled) private var isEnabled
    @Binding var text: String
    @Binding var isFocused: Bool
    var fontSize: CGFloat = 16
    var minHeight: CGFloat = 120
    var rubyAnnotations: [LyricsRubySpan] = []
    var editingRubyRange: NSRange? = nil
    var onRubyEdit: (LyricsRubySpan) -> Void = { _ in }
    var onRubyDelete: (LyricsRubySpan) -> Void = { _ in }
    var onSelectedRange: (NSRange) -> Void = { _ in }
    var onTextEdits: ([(range: NSRange, replacement: String)], String) -> Void = { _, _ in }
    var requestedSelection: Binding<NSRange?> = .constant(nil)
    var onEditingSessionEnd: (String) -> Void = { _ in }
    var dropsFieldUndoOnSessionEnd: Bool = false
    var onFittedHeight: ((CGFloat, Bool) -> Void)?

    func makeNSView(context: Context) -> NSScrollView {
        // 用自定义 PassthroughScrollView（禁用垂直滚动）
        let scrollView = PassthroughScrollView()
        scrollView.minEditorHeight = minHeight  // v1.7.9 Delta+: 注入最小高度
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

        let storage = NSTextStorage()
        let layout = LyricsRubyLayoutManager()
        layout.fontSize = fontSize
        let container = NSTextContainer(size: NSSize(width: 200, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        container.lineFragmentPadding = 5
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)

        let textView = PassthroughTextView(frame: .zero, textContainer: container)
        textView.minEditorHeight = minHeight  // v1.7.9 Delta+: 注入最小高度
        textView.rubySpans = rubyAnnotations
        textView.editingRubyRange = editingRubyRange
        textView.onRubyEdit = onRubyEdit
        textView.onRubyDelete = onRubyDelete
        textView.onSelectedRange = onSelectedRange
        textView.onTextEdits = onTextEdits
        textView.onPrepareForRemoval = { [weak coordinator = context.coordinator] in
            guard let coordinator else { return }
            coordinator.retired = true
            guard let view = coordinator.textViewRef else { return }
            coordinator.closeEditingSession(view)
        }
        let resolvedFont = NSFont.systemFont(ofSize: fontSize)
        textView.font = resolvedFont
        textView.typingAttributes = [
            .font: resolvedFont,
            .foregroundColor: NSColor.labelColor,
        ]
        textView.textColor = .labelColor
        textView.backgroundColor = .clear
        textView.drawsBackground = false
        textView.isRichText = true
        textView.importsGraphics = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.allowsUndo = true
        textView.isEditable = true
        textView.setInteractionLocked(!isEnabled)
        textView.isSelectable = true
        textView.delegate = context.coordinator
        let extraTop = LyricsRubyMath.extraTopInset(fontSize: fontSize, hasRuby: !rubyAnnotations.isEmpty)
        textView.textContainerInset = NSSize(width: 8, height: 6 + extraTop)
        textView.minSize = NSSize(width: 0, height: minHeight)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 200, height: CGFloat.greatestFiniteMagnitude)
        // 首次挂载直接写入带注音的正文，避免先排版空文本再重设整段属性。
        applyRuby(to: textView, lyrics: text, font: resolvedFont, coordinator: context.coordinator)
        context.coordinator.textViewRef = textView

        scrollView.documentView = textView
        if onFittedHeight == nil {
            // 共享文字存储，独立计算 SwiftUI 提议宽度下的排版。试探尺寸不会移动可见的文字。
            let sizingLayout = LyricsRubyLayoutManager()
            let sizingContainer = NSTextContainer()
            sizingContainer.lineFragmentPadding = container.lineFragmentPadding
            storage.addLayoutManager(sizingLayout)
            sizingLayout.addTextContainer(sizingContainer)
            context.coordinator.sizingContainer = sizingContainer
        } else {
            scrollView.onViewportWidthChange = { [weak textView, weak coordinator = context.coordinator] width in
                guard let textView, let coordinator, !coordinator.retired else { return }
                coordinator.enqueueHeight(textView.fittedHeight(forWidth: width), animated: false)
            }
        }
        return scrollView
    }

    static func dismantleNSView(_ scrollView: NSScrollView, coordinator: Coordinator) {
        coordinator.retired = true
        (scrollView as? PassthroughScrollView)?.onViewportWidthChange = nil
        (scrollView.documentView as? PassthroughTextView)?.prepareForRemoval()
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        if context.coordinator.retired { return }
        context.coordinator.onEditingSessionEnd = onEditingSessionEnd
        context.coordinator.dropsFieldUndoOnSessionEnd = dropsFieldUndoOnSessionEnd
        guard let textView = scrollView.documentView as? NSTextView else { return }
        let minimum = NSSize(width: 0, height: minHeight)
        let heightInputsChanged = textView.minSize != minimum || textView.font?.pointSize != fontSize
        if let passthrough = textView as? PassthroughTextView {
            passthrough.setInteractionLocked(!isEnabled)
            passthrough.minEditorHeight = minHeight
            passthrough.rubySpans = rubyAnnotations
            passthrough.editingRubyRange = editingRubyRange
            passthrough.onRubyEdit = onRubyEdit
            passthrough.onRubyDelete = onRubyDelete
            passthrough.onSelectedRange = onSelectedRange
            passthrough.onTextEdits = onTextEdits
        }
        if let passthroughScroll = scrollView as? PassthroughScrollView {
            passthroughScroll.minEditorHeight = minHeight
        }
        if let layout = textView.layoutManager as? LyricsRubyLayoutManager, layout.fontSize != fontSize {
            layout.fontSize = fontSize
        }
        if textView.minSize != minimum { textView.minSize = minimum }
        let resolvedFont = NSFont.systemFont(ofSize: fontSize)
        // 相同字体和边距的 setter 也会使 AppKit 文字布局失效，动画中不要反复写。
        if textView.font != resolvedFont { textView.font = resolvedFont }
        if textView.typingAttributes[.font] as? NSFont != resolvedFont {
            textView.typingAttributes[.font] = resolvedFont
        }
        if textView.typingAttributes[.foregroundColor] as? NSColor != NSColor.labelColor {
            textView.typingAttributes[.foregroundColor] = NSColor.labelColor
        }
        let extraTop = LyricsRubyMath.extraTopInset(fontSize: fontSize, hasRuby: !rubyAnnotations.isEmpty)
        let inset = NSSize(width: 8, height: 6 + extraTop)
        if textView.textContainerInset != inset { textView.textContainerInset = inset }
        let width = (scrollView as? PassthroughScrollView)?.lastViewportWidth
        let textChanged = textView.string != text
        // 输入法组词（标记文本）期间绑定不会跟着更新，此刻绝不能拿绑定覆盖
        // 文字视图：会毁掉标记文本并把光标重置到句子末尾。
        // 组词提交后 textDidChange 会更新绑定，下一次更新自然就一致了。
        if textChanged && !textView.hasMarkedText() {
            // 只换字，边框高度由外层 frame 动画，文字不做透明度/位移。
            // 外部写回不要再登记撤回，否则收起后撤回会打到正在拆掉的视图。
            let undo = textView.undoManager
            undo?.disableUndoRegistration()
            textView.string = text
            undo?.enableUndoRegistration()
        }
        // 用文字视图当前的字符串（组词期间比绑定新），属性重建才与文本同帧
        let rubyChanged = applyRuby(to: textView, lyrics: textView.string, font: resolvedFont, coordinator: context.coordinator)
        applySelectionHighlight(to: textView, coordinator: context.coordinator)
        applyRequestedSelection(to: textView)
        if onFittedHeight != nil, let width, width == scrollView.contentSize.width,
           rubyChanged || heightInputsChanged, let passthrough = textView as? PassthroughTextView {
            context.coordinator.enqueueHeight(passthrough.fittedHeight(forWidth: width), animated: textChanged)
        }
        if isEnabled, isFocused {
            let request = $isFocused
            DispatchQueue.main.async { [weak textView, weak coordinator = context.coordinator] in
                guard let textView, let coordinator, !coordinator.retired, request.wrappedValue,
                      textView.isEditable, let window = textView.window,
                      (textView as? PassthroughTextView)?.interactionLocked != true else { return }
                request.wrappedValue = false
                if window.firstResponder !== textView { window.makeFirstResponder(textView) }
            }
        }
    }

    struct RubySignature: Equatable {
        let lyrics: String
        let annotations: [LyricsRubySpan]
        let fontSize: CGFloat
        let editingRange: NSRange?
        let dark: Bool
    }

    @discardableResult
    private func applyRuby(to textView: NSTextView, lyrics: String, font: NSFont, coordinator: Coordinator) -> Bool {
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let signature = RubySignature(lyrics: lyrics, annotations: rubyAnnotations, fontSize: font.pointSize,
                                      editingRange: editingRubyRange, dark: dark)
        guard coordinator.lastRubySignature != signature, let storage = textView.textStorage else { return false }
        let attributed = LyricsRubyMath.attributedString(
            lyrics: lyrics,
            annotations: rubyAnnotations,
            font: font,
            textColor: .labelColor,
            editingRange: editingRubyRange,
            darkAppearance: dark
        )
        let selected = textView.selectedRanges
        if storage.string == attributed.string {
            storage.beginEditing()
            let full = NSRange(location: 0, length: storage.length)
            if full.length > 0 {
                // setAttributes 是整段替换属性，会把输入法的 NSMarkedClauseSegment
                // 抹掉（等于替用户提前提交组词）；先把标记摘出来，更新完再贴回去
                var marks: [(range: NSRange, value: Any)] = []
                storage.enumerateAttribute(.markedClauseSegment, in: full) { value, range, _ in
                    if let value { marks.append((range, value)) }
                }
                attributed.enumerateAttributes(in: full) { attrs, range, _ in
                    storage.setAttributes(attrs, range: range)
                }
                for mark in marks {
                    storage.addAttribute(.markedClauseSegment, value: mark.value, range: mark.range)
                }
            } else {
                storage.setAttributedString(attributed)
            }
            storage.endEditing()
        } else {
            storage.setAttributedString(attributed)
        }
        let maxLen = storage.length
        let clipped: [NSValue] = selected.compactMap { value in
            var range = value.rangeValue
            if range.location > maxLen { return nil }
            if NSMaxRange(range) > maxLen {
                range.length = maxLen - range.location
            }
            return NSValue(range: range)
        }
        if !clipped.isEmpty {
            textView.selectedRanges = clipped
        }
        coordinator.lastRubySignature = signature
        return true
    }

    private func applySelectionHighlight(to textView: NSTextView, coordinator: Coordinator) {
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let hasRubyEdit = editingRubyRange != nil
        guard coordinator.selectionHighlight?.dark != dark ||
              coordinator.selectionHighlight?.editing != hasRubyEdit else { return }
        coordinator.selectionHighlight = (dark, hasRubyEdit)
        if hasRubyEdit {
            let fill = LyricsRubyMath.editingHighlightColor(dark: dark)
            textView.selectedTextAttributes = [
                .backgroundColor: fill,
                .foregroundColor: NSColor.labelColor,
            ]
        } else {
            textView.selectedTextAttributes = [
                .backgroundColor: NSColor.selectedTextBackgroundColor,
                .foregroundColor: NSColor.selectedTextColor,
            ]
        }
    }

    private func applyRequestedSelection(to textView: NSTextView) {
        guard let range = requestedSelection.wrappedValue else { return }
        let maxLen = (textView.string as NSString).length
        var clipped = range
        if clipped.location > maxLen {
            // 仍在 updateNSView 里，不能同步写 Binding，推迟一拍再清掉
            DispatchQueue.main.async {
                if requestedSelection.wrappedValue == range {
                    requestedSelection.wrappedValue = nil
                }
            }
            return
        }
        if NSMaxRange(clipped) > maxLen {
            clipped.length = max(0, maxLen - clipped.location)
        }
        textView.setSelectedRange(clipped)
        DispatchQueue.main.async {
            if requestedSelection.wrappedValue == range {
                requestedSelection.wrappedValue = nil
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        let width = proposal.width ?? nsView.bounds.width
        if let container = context.coordinator.sizingContainer {
            guard width.isFinite, width > 1, let textView = nsView.documentView as? NSTextView else { return nil }
            let inset = textView.textContainerInset
            let size = NSSize(width: max(width - inset.width * 2, 1), height: .greatestFiniteMagnitude)
            if container.containerSize != size { container.containerSize = size }
            if let layout = container.layoutManager as? LyricsRubyLayoutManager, layout.fontSize != fontSize {
                layout.fontSize = fontSize
            }
            return CGSize(width: width, height: editorContentHeight(in: container, verticalInset: inset.height, minimum: minHeight))
        }
        let height = proposal.height ?? minHeight
        // 外层 frame 已指定高度。此阶段仅回答尺寸，不重排正文、不排队修改高度。
        // 实际宽度变化由 PassthroughScrollView.layout 在落下尺寸后测量。
        return CGSize(width: width, height: max(height, minHeight))
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            text: $text,
            onFittedHeight: onFittedHeight,
            onEditingSessionEnd: onEditingSessionEnd,
            dropsFieldUndoOnSessionEnd: dropsFieldUndoOnSessionEnd
        )
    }

    class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        let onFittedHeight: ((CGFloat, Bool) -> Void)?
        var onEditingSessionEnd: (String) -> Void
        var dropsFieldUndoOnSessionEnd: Bool
        weak var textViewRef: NSTextView?
        var sizingContainer: NSTextContainer?
        var lastRubySignature: RubySignature?
        var selectionHighlight: (dark: Bool, editing: Bool)?
        var retired = false
        private var sessionBaseline: String?
        private var lastReported: CGFloat = 0
        private var queuedHeight: (height: CGFloat, animated: Bool)?
        private var heightReportScheduled = false

        init(
            text: Binding<String>,
            onFittedHeight: ((CGFloat, Bool) -> Void)?,
            onEditingSessionEnd: @escaping (String) -> Void,
            dropsFieldUndoOnSessionEnd: Bool
        ) {
            self.text = text
            self.onFittedHeight = onFittedHeight
            self.onEditingSessionEnd = onEditingSessionEnd
            self.dropsFieldUndoOnSessionEnd = dropsFieldUndoOnSessionEnd
        }

        func reportHeight(_ height: CGFloat, animated: Bool) {
            guard !retired else { return }
            guard abs(height - lastReported) > 1 else { return }
            lastReported = height
            onFittedHeight?(height, animated)
        }

        func enqueueHeight(_ height: CGFloat, animated: Bool) {
            guard !retired else { return }
            queuedHeight = (height, animated || (queuedHeight?.animated ?? false))
            guard !heightReportScheduled else { return }
            heightReportScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.heightReportScheduled = false
                guard !self.retired, let value = self.queuedHeight else { return }
                self.queuedHeight = nil
                self.reportHeight(value.height, animated: value.animated)
            }
        }

        /// 这次聚焦开始时的文字。收起或离开输入后用来记一笔歌曲撤回。
        func closeEditingSession(_ textView: NSTextView) {
            guard let before = sessionBaseline else { return }
            sessionBaseline = nil
            let current = textView.string
            if text.wrappedValue != current {
                text.wrappedValue = current
            }
            if dropsFieldUndoOnSessionEnd {
                textView.undoManager?.removeAllActions()
            }
            guard before != current else { return }
            onEditingSessionEnd(before)
        }

        func textDidBeginEditing(_ notification: Notification) {
            guard !retired, sessionBaseline == nil else { return }
            guard let textView = notification.object as? NSTextView else { return }
            sessionBaseline = textView.string
        }

        func textDidEndEditing(_ notification: Notification) {
            guard !retired else { return }
            guard let textView = notification.object as? NSTextView else { return }
            closeEditingSession(textView)
        }

        func textDidChange(_ notification: Notification) {
            guard !retired else { return }
            guard let textView = notification.object as? NSTextView else { return }
            if text.wrappedValue != textView.string {
                text.wrappedValue = textView.string
            }
            if onFittedHeight != nil, let passthrough = textView as? PassthroughTextView {
                let width = max(textView.bounds.width, 1)
                reportHeight(passthrough.fittedHeight(forWidth: width), animated: false)
            }
        }
    }
}

// MARK: - v1.7.9 BugStable: 歌词 TextEditor 实际高度 PreferenceKey
/// 父 view 通过 onPreferenceChange 拿到 lyrics TextEditor 渲染高度，动态计算笔记栏 minHeight 使其底部对齐
struct LyricsEditorHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 120
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
