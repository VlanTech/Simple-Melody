// 译文和笔记不能同时打开。导出器和段落编辑器、测试都调用这一份。

import Foundation

/// 侧栏互斥：笔记和译文不能同时打开。
enum SectionSidePanel: Equatable {
    case none
    case notes
    case translation

    /// 再点当前已打开的笔记或译文就收起，否则切换过去。
    static func toggling(_ current: SectionSidePanel, targeting: SectionSidePanel) -> SectionSidePanel {
        guard targeting == .notes || targeting == .translation else { return current }
        return current == targeting ? .none : targeting
    }
}

enum SectionHeaderControl: Equatable {
    case notes
    case translation
    case collapse
}

struct SectionPanelState: Equatable {
    var panel: SectionSidePanel
    var collapsed: Bool
}

enum SectionBatchAction {
    /// 按住 Command 时，把所点段落的方向应用到每一段。
    /// 已经处于结果状态的段落不动。
    /// 没按 Command 时只改所点的那一段。打开笔记或译文时，
    /// 只在状态真正变化的段落上关掉另一栏。
    static func apply(
        states: [SectionPanelState],
        clickedIndex: Int,
        control: SectionHeaderControl,
        commandHeld: Bool
    ) -> [SectionPanelState] {
        guard clickedIndex >= 0, clickedIndex < states.count else { return states }
        if !commandHeld {
            var next = states
            next[clickedIndex] = applyOne(states[clickedIndex], control: control)
            return next
        }
        let clicked = states[clickedIndex]
        return states.map { state in
            switch control {
            case .notes:
                if clicked.panel == .notes {
                    return state.panel == .notes
                        ? SectionPanelState(panel: .none, collapsed: state.collapsed)
                        : state
                }
                return state.panel == .notes
                    ? state
                    : SectionPanelState(panel: .notes, collapsed: state.collapsed)
            case .translation:
                if clicked.panel == .translation {
                    return state.panel == .translation
                        ? SectionPanelState(panel: .none, collapsed: state.collapsed)
                        : state
                }
                return state.panel == .translation
                    ? state
                    : SectionPanelState(panel: .translation, collapsed: state.collapsed)
            case .collapse:
                if clicked.collapsed {
                    return state.collapsed
                        ? SectionPanelState(panel: state.panel, collapsed: false)
                        : state
                }
                return state.collapsed
                    ? state
                    : SectionPanelState(panel: state.panel, collapsed: true)
            }
        }
    }

    static func applyOne(_ state: SectionPanelState, control: SectionHeaderControl) -> SectionPanelState {
        switch control {
        case .notes:
            return SectionPanelState(
                panel: SectionSidePanel.toggling(state.panel, targeting: .notes),
                collapsed: state.collapsed
            )
        case .translation:
            return SectionPanelState(
                panel: SectionSidePanel.toggling(state.panel, targeting: .translation),
                collapsed: state.collapsed
            )
        case .collapse:
            return SectionPanelState(panel: state.panel, collapsed: !state.collapsed)
        }
    }
}

struct SectionLyricSnapshot: Equatable {
    var marker: String
    var body: String
    var translation: String
    var notes: String
    var ruby: String = ""
    /// 文件里的拍数。0 表示这一段没写 Beats。
    var beatCount: Int = 0
}

/// 一次文本导出写哪些块。歌曲信息始终写入，否则文件无法再导入。
struct SongExportOptions: Equatable {
    var lyrics: Bool = true
    var translation: Bool = true
    var ruby: Bool = true
    var notes: Bool = true
    var ideas: Bool = true
    /// 段落拍数 `Beats:`。歌曲拍号 `Beat:` 不归这一项。
    var beats: Bool = true

    static let all = SongExportOptions()

    var includesLyricsSection: Bool { lyrics || translation || ruby || notes || beats }
    /// 注音依附歌词；只有注音、没有歌词正文的文件无法往返导入。
    var writesLyricBody: Bool { lyrics || ruby }
    var includesAnything: Bool { includesLyricsSection || ideas }
}

enum SectionLyricCodec {
    /// 导出标签固定，不随界面语言变化，文件才能往返导入。
    static let translationExportLabel = "Translation"
    /// 与创意写回相同：每条注音一行，汉字和读音用全角竖线分开。
    static let rubyExportLabel = "Ruby"

    /// 歌曲拍号。按内容导出取消段落拍数时，这一行仍然要写。
    static func songMeterLine(_ beat: String) -> String {
        "Beat: \(beat.isEmpty ? "4/4" : beat)"
    }

    static func isTranslationMarker(_ trimmed: String) -> Bool {
        let key = markerKey(trimmed).lowercased()
        switch key {
        case "translation", "译文", "譯文", "訳文",
             "段落译文", "段落譯文", "section translation", "セクションの訳文":
            return true
        default:
            return false
        }
    }

    static func isRubyMarker(_ trimmed: String) -> Bool {
        let key = markerKey(trimmed).lowercased()
        switch key {
        case "ruby", "furigana", "注音", "ふりがな", "振り仮名", "후리가나":
            return true
        default:
            return false
        }
    }

    static func rubyExportText(_ pairs: [(original: String, phonetic: String)]) -> String {
        pairs.compactMap { original, phonetic in
            let base = original.trimmingCharacters(in: .whitespacesAndNewlines)
            let reading = phonetic.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !base.isEmpty, !reading.isEmpty else { return nil }
            return "\(base)｜\(reading)"
        }
        .joined(separator: "\n")
    }

    static func isNotesMarker(_ trimmed: String, extraLabels: [String] = []) -> Bool {
        let key = markerKey(trimmed)
        let lower = key.lowercased()
        if ["notes", "section notes", "セクションのメモ", "セクションメモ", "섹션 메모", "단락 메모", "notas de sección", "notas de la sección"].contains(lower) { return true }
        if key.contains("段落笔记") || key.contains("段落筆記") { return true }
        if extraLabels.contains(where: { label in
            key == label || key.contains(label) || lower == label.lowercased()
        }) {
            return true
        }
        return false
    }

    /// 缩进块。内容为空就不输出，导出时整段省略。
    static func indentedBlock(label: String, content: String) -> [String] {
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        var lines = ["", "  \(label):"]
        for line in content.split(separator: "\n", omittingEmptySubsequences: false) {
            lines.append("    " + line)
        }
        return lines
    }

    /// 旧格式也可存非整小节。没写 Beats 时保持未设定。
    static func storedBeatCount(parsed: Int, meter _: String) -> Int {
        max(0, parsed)
    }

    /// `Beats: 16` 或 `拍数: 16`。歌曲节拍 `Beat: 4/4` 不是这一段的拍数。
    static func sectionBeatCount(in trimmed: String) -> Int? {
        let line = trimmed.trimmingCharacters(in: .whitespaces)
        guard let colon = line.firstIndex(where: { $0 == ":" || $0 == "：" }) else { return nil }
        let key = line[..<colon].trimmingCharacters(in: .whitespaces)
        let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        let folded = key.lowercased()
        guard folded == "beats" || key == "拍数" || key == "拍數" || key == "拍子数" || key == "拍子數" else {
            return nil
        }
        guard let count = Int(value), count > 0 else { return nil }
        return count
    }

    static func encode(
        marker: String,
        body: String,
        translation: String,
        notes: String,
        notesLabel: String,
        ruby: String = "",
        beatCount: Int = 0,
        meter: String = "",
        options: SongExportOptions = .all
    ) -> [String] {
        var lines: [String] = [marker]
        if options.beats {
            let played = SectionDragMath.effectiveSectionBeatCount(stored: beatCount, meter: meter)
            lines.append("  Beats: \(played)")
        }
        if options.writesLyricBody {
            if body.isEmpty {
                lines.append("  ")
            } else {
                lines.append(contentsOf: body.components(separatedBy: "\n"))
            }
        }
        if options.ruby {
            lines += indentedBlock(label: rubyExportLabel, content: ruby)
        }
        if options.translation {
            lines += indentedBlock(label: translationExportLabel, content: translation)
        }
        if options.notes {
            lines += indentedBlock(label: notesLabel, content: notes)
        }
        return lines
    }

    /// 解析歌词行：标记、正文，以及可选的注音、译文、笔记。
    /// 没有注音块的旧文件仍然有效，注音为空。
    static func parseLyrics(_ lines: [String], extraNotesLabels: [String] = []) -> [SectionLyricSnapshot] {
        var snapshots: [SectionLyricSnapshot] = []
        var marker: String?
        var body: [String] = []
        var translation: [String] = []
        var notes: [String] = []
        var ruby: [String] = []
        var beatCount = 0
        enum Block { case body, translation, notes, ruby }
        var block: Block = .body

        func flush() {
            guard let marker else { return }
            snapshots.append(SectionLyricSnapshot(
                marker: marker,
                body: body.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines),
                translation: translation.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines),
                notes: notes.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines),
                ruby: ruby.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines),
                beatCount: beatCount
            ))
        }

        func reset() {
            marker = nil
            body = []
            translation = []
            notes = []
            ruby = []
            beatCount = 0
            block = .body
        }

        for raw in lines {
            let line = raw
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if marker != nil {
                    switch block {
                    case .body: body.append("")
                    case .translation: translation.append("")
                    case .notes: notes.append("")
                    case .ruby: ruby.append("")
                    }
                }
                continue
            }
            if trimmed.hasPrefix("#") { continue }
            if line.hasPrefix("===") { continue }
            if line.hasPrefix("【") && line.hasSuffix("】") { break }

            if trimmed.hasPrefix("[") && trimmed.hasSuffix("]") {
                flush()
                reset()
                marker = trimmed
                continue
            }
            if isRubyMarker(trimmed) {
                block = .ruby
                continue
            }
            if isTranslationMarker(trimmed) {
                block = .translation
                continue
            }
            if isNotesMarker(trimmed, extraLabels: extraNotesLabels) {
                block = .notes
                continue
            }
            if let beats = sectionBeatCount(in: trimmed) {
                beatCount = beats
                continue
            }
            switch block {
            case .translation:
                translation.append(unindent(line))
            case .notes:
                notes.append(unindent(line))
            case .ruby:
                ruby.append(unindent(line))
            case .body:
                body.append(line)
            }
        }
        flush()
        return snapshots
    }

    private static func markerKey(_ trimmed: String) -> String {
        var s = trimmed.trimmingCharacters(in: .whitespaces)
        if s.hasSuffix(":") || s.hasSuffix("：") {
            s.removeLast()
        }
        return s.trimmingCharacters(in: .whitespaces)
    }

    private static func unindent(_ trimmed: String) -> String {
        if trimmed.hasPrefix("    ") {
            return String(trimmed.dropFirst(4))
        }
        return trimmed
    }
}
