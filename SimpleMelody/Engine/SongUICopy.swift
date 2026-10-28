// 歌词预览的说明来源，以及单曲删除时的计数（含译文）。

import Foundation
import CoreGraphics

enum PreviewCaptionSource: String, CaseIterable, Equatable {
    case notes
    case translation
    /// 歌词预览小字显示罗马音。原始值沿用已有的设置项。
    case ruby = "ruby"
}

struct LyricTranslationRow: Equatable {
    var lyric: String
    /// 这一行歌词没有译文时为空。下标仍与歌词行对齐。
    var translation: String?
}

/// 一段注音。start / length 是正文的 UTF-16 下标，和编辑器的 NSRange 一致。
struct LyricReadingSpan: Equatable {
    var start: Int
    var length: Int
    var phonetic: String
}

struct LyricRomajiRow: Equatable {
    var lyric: String
    /// 这一行没有假名、也没有注音时为空。歌词行仍保留。
    var romaji: String?
}

enum LyricsPreviewCaption {
    /// 选中的字段为空就不显示。笔记仍是歌词下方的一整块。
    /// 注音是逐行的，不从这里返回整段文字。
    static func text(notes: String, translation: String, source: PreviewCaptionSource) -> String? {
        let raw: String
        switch source {
        case .notes:
            raw = notes
        case .translation:
            raw = translation
        case .ruby:
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : raw
    }

    /// 注音预览：第几行罗马音就放在第几行歌词下面。
    /// 只认这一行正文里的假名，以及起点落在这一行的注音；注音用读音，不猜汉字。
    /// 空正文没有行。某一行没有读音时 romaji 为空，歌词仍在。
    static func romajiRows(body: String, readings: [LyricReadingSpan]) -> [LyricRomajiRow] {
        if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return []
        }
        let ns = body as NSString
        let parts = body.components(separatedBy: "\n")
        var rows: [LyricRomajiRow] = []
        var lineStart = 0
        for (index, part) in parts.enumerated() {
            let lineLength = (part as NSString).length
            let lineEnd = lineStart + lineLength
            let tokens = romajiTokens(in: ns, lineStart: lineStart, lineEnd: lineEnd, readings: readings)
            rows.append(LyricRomajiRow(
                lyric: part,
                romaji: tokens.isEmpty ? nil : tokens.joined(separator: " ")
            ))
            lineStart = lineEnd
            if index + 1 < parts.count {
                lineStart += 1
            }
        }
        return rows
    }

    /// 译文预览：第几行译文就放在第几行歌词下面。
    /// 空的译文行保持为空，后面的行不会上移。
    /// 多出来的译文保留，对应歌词为空。
    static func translationRows(body: String, translation: String) -> [LyricTranslationRow] {
        let lyricsBlank = body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let translationBlank = translation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if lyricsBlank && translationBlank { return [] }
        let lyrics = body.components(separatedBy: "\n")
        let translations = translation.components(separatedBy: "\n")
        let count = max(lyrics.count, translations.count)
        return (0..<count).map { index in
            let lyric = index < lyrics.count ? lyrics[index] : ""
            let raw = index < translations.count ? translations[index] : ""
            let shown = raw.trimmingCharacters(in: .whitespaces).isEmpty ? nil : raw
            return LyricTranslationRow(lyric: lyric, translation: shown)
        }
    }

    /// 起点更小的注音优先；同一起点取更长的，被盖住的不再读。
    private static func romajiTokens(
        in body: NSString,
        lineStart: Int,
        lineEnd: Int,
        readings: [LyricReadingSpan]
    ) -> [String] {
        let spans = readings
            .filter { $0.length > 0 && $0.start >= 0 && $0.start < lineEnd && $0.start + $0.length > lineStart }
            .sorted { lhs, rhs in
                if lhs.start != rhs.start { return lhs.start < rhs.start }
                return lhs.length > rhs.length
            }
        var used = Set<Int>()
        var tokens: [String] = []
        var sokuon = false
        var index = lineStart
        while index < lineEnd {
            if let chosen = spans.indices.first(where: { !used.contains($0) && spans[$0].start == index }) {
                let span = spans[chosen]
                let spanEnd = span.start + span.length
                used.insert(chosen)
                for other in spans.indices where !used.contains(other) {
                    let start = spans[other].start
                    if start >= span.start && start < spanEnd {
                        used.insert(other)
                    }
                }
                tokens.append(contentsOf: tokenize(span.phonetic, sokuon: &sokuon))
                index = min(lineEnd, max(spanEnd, index + 1))
                continue
            }
            if let cover = spans.first(where: { $0.start < index && $0.start + $0.length > index }) {
                index = min(lineEnd, max(cover.start + cover.length, index + 1))
                continue
            }
            let next = appendMora(body, index: index, limit: lineEnd, tokens: &tokens, sokuon: &sokuon)
            index = next > index ? next : index + 1
        }
        return tokens
    }

    private static func tokenize(_ text: String, sokuon: inout Bool) -> [String] {
        let ns = text as NSString
        var tokens: [String] = []
        var index = 0
        while index < ns.length {
            let next = appendMora(ns, index: index, limit: ns.length, tokens: &tokens, sokuon: &sokuon)
            index = next > index ? next : index + 1
        }
        return tokens
    }

    /// 拗音用 cha / sho / ja。片假名长音「ー」给当前词加 h。平假名的う、お不合并。
    private static func appendMora(
        _ ns: NSString,
        index: Int,
        limit: Int,
        tokens: inout [String],
        sokuon: inout Bool
    ) -> Int {
        if index >= limit { return limit }
        let unit = ns.character(at: index)
        let next: UInt16? = index + 1 < limit ? ns.character(at: index + 1) : nil
        if unit == 0x30C7, next == 0x30A3 {
            emit("Di", tokens: &tokens, sokuon: &sokuon)
            return index + 2
        }
        if unit == 0x3067, next == 0x3043 {
            emit("di", tokens: &tokens, sokuon: &sokuon)
            return index + 2
        }
        if unit == 0x30FC {
            if let last = tokens.indices.last {
                tokens[last].append("h")
            }
            return index + 1
        }
        let hira = foldKana(unit)
        if hira == 0x3063 {
            sokuon = true
            return index + 1
        }
        if let base = mora[hira], let next, isYouonSmall(foldKana(next)), base.hasSuffix("i") {
            emit(youon(base: base, small: foldKana(next)), tokens: &tokens, sokuon: &sokuon)
            return index + 2
        }
        if let base = mora[hira] {
            emit(base, tokens: &tokens, sokuon: &sokuon)
            return index + 1
        }
        if hira == 0x3083 {
            emit("ya", tokens: &tokens, sokuon: &sokuon)
            return index + 1
        }
        if hira == 0x3085 {
            emit("yu", tokens: &tokens, sokuon: &sokuon)
            return index + 1
        }
        if hira == 0x3087 {
            emit("yo", tokens: &tokens, sokuon: &sokuon)
            return index + 1
        }
        if let vowel = smallVowel[hira] {
            emit(vowel, tokens: &tokens, sokuon: &sokuon)
            return index + 1
        }
        return index + 1
    }

    private static func emit(_ token: String, tokens: inout [String], sokuon: inout Bool) {
        var word = token
        if sokuon {
            sokuon = false
            if word == word.lowercased(), let first = word.first, consonants.contains(first) {
                word = String(first) + word
            }
        }
        tokens.append(word)
    }

    private static func foldKana(_ unit: UInt16) -> UInt16 {
        if unit >= 0x30A1 && unit <= 0x30F6 {
            return unit - 0x60
        }
        return unit
    }

    private static func isYouonSmall(_ unit: UInt16) -> Bool {
        unit == 0x3083 || unit == 0x3085 || unit == 0x3087
    }

    private static func youon(base: String, small: UInt16) -> String {
        let which: Int
        switch small {
        case 0x3083: which = 0
        case 0x3085: which = 1
        default: which = 2
        }
        switch base {
        case "shi": return ["sha", "shu", "sho"][which]
        case "chi": return ["cha", "chu", "cho"][which]
        case "ji": return ["ja", "ju", "jo"][which]
        default:
            let tail = ["ya", "yu", "yo"][which]
            let head = base.hasSuffix("i") ? String(base.dropLast()) : base
            return head + tail
        }
    }

    private static let consonants = Set<Character>("bcdfghjklmnpqrstvwxyz")

    private static let smallVowel: [UInt16: String] = [
        0x3041: "a", 0x3043: "i", 0x3045: "u", 0x3047: "e", 0x3049: "o",
    ]

    private static let mora: [UInt16: String] = [
        0x3042: "a", 0x3044: "i", 0x3046: "u", 0x3048: "e", 0x304A: "o",
        0x304B: "ka", 0x304D: "ki", 0x304F: "ku", 0x3051: "ke", 0x3053: "ko",
        0x304C: "ga", 0x304E: "gi", 0x3050: "gu", 0x3052: "ge", 0x3054: "go",
        0x3055: "sa", 0x3057: "shi", 0x3059: "su", 0x305B: "se", 0x305D: "so",
        0x3056: "za", 0x3058: "ji", 0x305A: "zu", 0x305C: "ze", 0x305E: "zo",
        0x305F: "ta", 0x3061: "chi", 0x3064: "tsu", 0x3066: "te", 0x3068: "to",
        0x3060: "da", 0x3062: "di", 0x3065: "zu", 0x3067: "de", 0x3069: "do",
        0x306A: "na", 0x306B: "ni", 0x306C: "nu", 0x306D: "ne", 0x306E: "no",
        0x306F: "ha", 0x3072: "hi", 0x3075: "fu", 0x3078: "he", 0x307B: "ho",
        0x3070: "ba", 0x3073: "bi", 0x3076: "bu", 0x3079: "be", 0x307C: "bo",
        0x3071: "pa", 0x3074: "pi", 0x3077: "pu", 0x307A: "pe", 0x307D: "po",
        0x307E: "ma", 0x307F: "mi", 0x3080: "mu", 0x3081: "me", 0x3082: "mo",
        0x3084: "ya", 0x3086: "yu", 0x3088: "yo",
        0x3089: "ra", 0x308A: "ri", 0x308B: "ru", 0x308C: "re", 0x308D: "ro",
        0x308F: "wa", 0x3090: "wi", 0x3091: "we", 0x3092: "o", 0x3093: "n",
        0x3094: "vu",
    ]
}

enum SongDeleteSummary {
    static func translationCount(_ translations: [String]) -> Int {
        translations.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
    }

    /// 单曲移入回收站时，标题下面的那一行明细。
    static func formatCountsLine(
        sectionCount: Int,
        ideaCount: Int,
        translationCount: Int,
        includeLabel: String,
        sectionsLabel: String,
        ideasLabel: String,
        translationsLabel: String
    ) -> String {
        "\(includeLabel) \(sectionCount) \(sectionsLabel) · \(ideaCount) \(ideasLabel) · \(translationCount) \(translationsLabel)"
    }
}

/// 右栏模式。灵感、歌词预览、设置互斥。
enum RightPanelMode: String, Hashable, Codable {
    case off
    case idea
    case preview
    case settings
}

/// 右栏进入 / 离开的边。视图把它映射成已有的 move + opacity。
enum RightColumnEnterEdge: Equatable {
    case leading
    case trailing
    case bottom
    case none
}

struct RightColumnLayout: Equatable {
    var minWidth: CGFloat
    var idealWidth: CGFloat
    var maxWidth: CGFloat
    var enterEdge: RightColumnEnterEdge
    var leaveEdge: RightColumnEnterEdge
}

enum RightColumnMetrics {
    /// 设置页现有布局宽度。只在打开设置时使用。
    static let settingsWidth: CGFloat = 480
    /// 灵感 / 歌词预览的默认宽度，也是这一档里最窄的宽度。
    static let flexibleMin: CGFloat = 320

    static func layout(for mode: RightPanelMode) -> RightColumnLayout {
        switch mode {
        case .off:
            return RightColumnLayout(
                minWidth: 0, idealWidth: 0, maxWidth: 0,
                enterEdge: .none, leaveEdge: .none
            )
        case .idea:
            return RightColumnLayout(
                minWidth: flexibleMin, idealWidth: flexibleMin, maxWidth: flexibleMin,
                enterEdge: .leading, leaveEdge: .trailing
            )
        case .preview:
            return RightColumnLayout(
                minWidth: flexibleMin, idealWidth: flexibleMin, maxWidth: flexibleMin,
                enterEdge: .trailing, leaveEdge: .leading
            )
        case .settings:
            return RightColumnLayout(
                minWidth: settingsWidth, idealWidth: settingsWidth, maxWidth: settingsWidth,
                enterEdge: .bottom, leaveEdge: .bottom
            )
        }
    }
}

/// 界面字号比例。只改文字，不改窗口、分栏或页面尺寸。
enum AppFontMetrics {
    static let defaultScale: CGFloat = 1
    static let minScale: CGFloat = 0.85
    static let maxScale: CGFloat = 1.35
    static let defaultBodySize: CGFloat = 13
    static let mainMinWidth: CGFloat = 1280
    static let mainMinHeight: CGFloat = 680
    static let dialogWidth: CGFloat = 420

    static func clamp(_ scale: CGFloat) -> CGFloat {
        min(maxScale, max(minScale, scale))
    }

    static func size(_ base: CGFloat, scale: CGFloat) -> CGFloat {
        max(9, (base * clamp(scale) * 10).rounded() / 10)
    }

    struct WindowFrame: Equatable {
        var minWidth: CGFloat
        var idealWidth: CGFloat
        var maxWidth: CGFloat
        var minHeight: CGFloat
        var idealHeight: CGFloat
        var maxHeight: CGFloat
    }

    static let changelogFrame = WindowFrame(
        minWidth: 560, idealWidth: 640, maxWidth: 720,
        minHeight: 420, idealHeight: 560, maxHeight: 720
    )

    static let usageGuideFrame = WindowFrame(
        minWidth: 560, idealWidth: 640, maxWidth: 720,
        minHeight: 480, idealHeight: 640, maxHeight: 800
    )

    static let skillExportFrame = WindowFrame(
        minWidth: 720, idealWidth: 800, maxWidth: 920,
        minHeight: 720, idealHeight: 780, maxHeight: 900
    )
}

/// 主窗口进入时铺满当前屏幕的可用区域（菜单栏和 Dock 以外）。不是 macOS 全屏空间。
enum MainWindowLaunch {
    static func frame(fitting visible: CGRect) -> CGRect {
        guard visible.width > 1, visible.height > 1 else {
            return CGRect(
                x: 0,
                y: 0,
                width: AppFontMetrics.mainMinWidth,
                height: AppFontMetrics.mainMinHeight
            )
        }
        return visible
    }
}

/// 用户填写的大模型接入信息。只保存，不发起请求。
struct LLMConnection: Equatable {
    var baseURL: String
    var modelName: String
    var apiKey: String

    static let empty = LLMConnection(baseURL: "", modelName: "", apiKey: "")
}

struct LLMAPIKeyStore {
    static let baseURLKey = "llm.api.baseURL"
    static let modelKey = "llm.api.model"
    static let storageKey = "llm.api.key"
    var defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func current() -> LLMConnection {
        LLMConnection(
            baseURL: defaults.string(forKey: Self.baseURLKey) ?? "",
            modelName: defaults.string(forKey: Self.modelKey) ?? "",
            apiKey: defaults.string(forKey: Self.storageKey) ?? ""
        )
    }

    func save(_ connection: LLMConnection) {
        defaults.set(connection.baseURL, forKey: Self.baseURLKey)
        defaults.set(connection.modelName, forKey: Self.modelKey)
        defaults.set(connection.apiKey, forKey: Self.storageKey)
    }

    func clear() {
        defaults.removeObject(forKey: Self.baseURLKey)
        defaults.removeObject(forKey: Self.modelKey)
        defaults.removeObject(forKey: Self.storageKey)
    }
}
