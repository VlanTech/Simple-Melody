import AppKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

enum MCPManagementPresenter {
    static func status(_ snapshot: MCPManagementSnapshot) -> String {
        if snapshot.listening { return L("mcp.open.listening") }
        if snapshot.enabled { return L("mcp.open.unavailable") }
        return L("mcp.open.off")
    }
}

// MARK: - 审批卡片纯展示呈现器（结构化动作、完整清单、按类型隐藏内部 ID、清晰去向与明细）

struct MCPApprovalDisplayItem: Equatable, Identifiable {
    struct PathTransition: Equatable {
        let from: String
        let to: String
    }

    struct PathChange: Equatable {
        let saved: String
        let draft: String
        let destination: String?
    }

    let id: Int
    let action: MCPApprovalAction
    let kind: MCPApprovalTargetKind
    let title: String
    let subtitle: String?
    let actionBadge: String?
    let pathChange: PathChange?
    let pathTransition: PathTransition?
    let singlePath: String?
    let detailLines: [String]
    let itemCount: Int
    let isDestructiveDestination: Bool
}

enum MCPApprovalTargetPresenter {
    static func nonEmpty(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    static func actionTitle(_ action: MCPApprovalAction) -> String {
        switch action {
        case .trashSongs: return L("申请移到回收站")
        case .deleteSections: return L("申请删除段落")
        case .clearSections: return L("mcp.approval.action.clear_sections")
        case .deleteAnnotations: return L("申请删除注音")
        case .deleteIdeas: return L("申请删除灵感")
        case .disbandFolders: return L("mcp.approval.action.disband_folders")
        case .trashFolderContents: return L("mcp.approval.action.trash_folder_contents")
        case .rollbackWork: return L("申请回滚工作轮")
        case .changeGeneralSetting: return L("申请修改设置")
        }
    }

    /// 合并去重动作标题，避免同一操作在审批卡内重复打印多次，同时严格区分语义不同的动作。
    static func deduplicatedActionTitle(for approval: MCPPendingApprovalSummary) -> String {
        var seen = Set<String>()
        var titles: [String] = []
        let sources = approval.actions.isEmpty ? approval.targets.map(\.action) : approval.actions
        for action in sources {
            let label = actionTitle(action)
            if seen.insert(label).inserted {
                titles.append(label)
            }
        }
        return titles.joined(separator: " · ")
    }

    /// 针对高敏或易混淆动作给出明确、无歧义的后果说明（例如区分「解散移至父目录」与「删除并移入回收站」）。
    static func consequenceSummary(for approval: MCPPendingApprovalSummary) -> String? {
        let sources = approval.actions.isEmpty ? approval.targets.map(\.action) : approval.actions
        var seen = Set<String>()
        var lines: [String] = []
        for action in sources {
            let text: String?
            switch action {
            case .disbandFolders:
                text = L("mcp.approval.consequence.disband_folders")
            case .trashFolderContents:
                text = L("mcp.approval.consequence.trash_folder_contents")
            case .clearSections:
                text = L("mcp.approval.consequence.clear_sections")
            case .trashSongs:
                text = L("mcp.approval.consequence.trash_songs")
            case .deleteSections, .deleteAnnotations, .deleteIdeas, .rollbackWork, .changeGeneralSetting:
                text = nil
            }
            if let text, seen.insert(text).inserted {
                lines.append(text)
            }
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    static func targetCountText(for count: Int) -> String {
        count == 1
            ? L("mcp.approval.target_count.one")
            : L("mcp.approval.target_count.many").localized(with: count)
    }

    static func isDestructiveAction(_ action: MCPApprovalAction) -> Bool {
        switch action {
        case .trashSongs, .trashFolderContents, .clearSections:
            return true
        case .disbandFolders, .deleteSections, .deleteAnnotations, .deleteIdeas, .rollbackWork, .changeGeneralSetting:
            return false
        }
    }

    private static func defaultActionBadge(for target: MCPApprovalTargetSummary) -> String? {
        if let explicit = nonEmpty(target.actionLabel) {
            return explicit
        }
        switch target.action {
        case .trashSongs:
            return L("mcp.approval.item.trash_song")
        case .disbandFolders:
            return target.kind == .folder ? L("解散文件夹") : L("mcp.approval.item.move_to_parent")
        case .trashFolderContents:
            return target.kind == .folder ? L("mcp.approval.item.delete_folder") : L("mcp.approval.item.trash_song")
        case .clearSections:
            return L("mcp.approval.action.clear_sections")
        case .deleteSections, .deleteAnnotations, .deleteIdeas, .rollbackWork, .changeGeneralSetting:
            return nil
        }
    }

    private static func defaultDestinationPath(for target: MCPApprovalTargetSummary) -> String? {
        if let explicit = nonEmpty(target.destinationPath) {
            return explicit
        }
        switch target.action {
        case .trashSongs:
            return "/\(L("回收站"))"
        case .trashFolderContents where target.kind == .song:
            return "/\(L("回收站"))"
        default:
            return nil
        }
    }

    /// 仅按字段类型跳过内部工作轮占位项（.workRound）与顶部设置变更占位项（.setting）；
    /// 绝不按字符串 UUID 外形过滤用户真实曲名或文件夹名，且全量保留全部目标（不做截断）。
    static func displayItems(for targets: [MCPApprovalTargetSummary]) -> [MCPApprovalDisplayItem] {
        var result: [MCPApprovalDisplayItem] = []
        for (index, target) in targets.enumerated() {
            if target.kind == .workRound {
                // workRound 属于内部工作轮 ID 字段类型，不向用户裸露
                continue
            }
            if target.kind == .setting {
                // 设置变更已在顶部 settingsChange 区块清晰展示前后值，避免重复
                continue
            }

            let savedName = nonEmpty(target.savedLabel)
            let draftName = nonEmpty(target.draftLabel)
            let primaryTitle = savedName ?? draftName ?? actionTitle(target.action)
            let renamedSubtitle: String? = (savedName != nil && draftName != nil && savedName != draftName)
                ? "\(savedName!) → \(draftName!)"
                : nil

            let savedPath = nonEmpty(target.savedPath)
            let draftPath = nonEmpty(target.draftPath)
            let explicitDestination = defaultDestinationPath(for: target)

            let pathChange: MCPApprovalDisplayItem.PathChange?
            if let savedPath, let draftPath, savedPath != draftPath {
                pathChange = .init(saved: savedPath, draft: draftPath, destination: explicitDestination)
            } else {
                pathChange = nil
            }

            let transition: MCPApprovalDisplayItem.PathTransition?
            let singlePath: String?
            if let destination = explicitDestination {
                let origin = draftPath ?? savedPath
                if let origin, origin != destination {
                    transition = .init(from: origin, to: destination)
                    singlePath = nil
                } else {
                    transition = nil
                    singlePath = destination
                }
            } else if let from = savedPath, let to = draftPath, from != to {
                transition = .init(from: from, to: to)
                singlePath = nil
            } else {
                transition = nil
                singlePath = savedPath ?? draftPath
            }

            let cleanedDetails = target.detailLines.compactMap { nonEmpty($0) }
            let isDestructive: Bool
            switch target.action {
            case .trashSongs, .trashFolderContents, .clearSections:
                isDestructive = true
            case .disbandFolders, .deleteSections, .deleteAnnotations, .deleteIdeas, .rollbackWork, .changeGeneralSetting:
                isDestructive = false
            }

            result.append(MCPApprovalDisplayItem(
                id: index,
                action: target.action,
                kind: target.kind,
                title: primaryTitle,
                subtitle: renamedSubtitle,
                actionBadge: defaultActionBadge(for: target),
                pathChange: pathChange,
                pathTransition: transition,
                singlePath: singlePath,
                detailLines: cleanedDetails,
                itemCount: target.itemCount,
                isDestructiveDestination: isDestructive
            ))
        }
        return result
    }
}

// MARK: - 轻量原生 Markdown 解析器（供 MCP 接入指南弹窗与单元测试共用）

enum MCPMarkdownBlock: Equatable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case bulletItem(String)
    case orderedItem(number: String, text: String)
    case quote(String)
    case codeBlock(language: String?, code: String)
    case divider
}

enum MCPMarkdownParser {
    static func parse(_ source: String) -> [MCPMarkdownBlock] {
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
        var blocks: [MCPMarkdownBlock] = []
        var paragraphBuffer: [String] = []
        var quoteBuffer: [String] = []
        var index = 0

        func flushParagraph() {
            guard !paragraphBuffer.isEmpty else { return }
            let joined = paragraphBuffer.joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                blocks.append(.paragraph(joined))
            }
            paragraphBuffer.removeAll()
        }

        func flushQuote() {
            guard !quoteBuffer.isEmpty else { return }
            let joined = quoteBuffer.joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                blocks.append(.quote(joined))
            }
            quoteBuffer.removeAll()
        }

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // 代码围栏 ```lang
            if trimmed.hasPrefix("```") {
                flushParagraph()
                flushQuote()
                let language = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var codeLines: [String] = []
                index += 1
                while index < lines.count {
                    let current = lines[index]
                    if current.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                        index += 1
                        break
                    }
                    codeLines.append(current)
                    index += 1
                }
                blocks.append(.codeBlock(
                    language: language.isEmpty ? nil : language,
                    code: codeLines.joined(separator: "\n")
                ))
                continue
            }

            // 空行分隔块
            if trimmed.isEmpty {
                flushParagraph()
                flushQuote()
                index += 1
                continue
            }

            // 水平分割线 --- / ***
            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                flushParagraph()
                flushQuote()
                blocks.append(.divider)
                index += 1
                continue
            }

            // 标题 # / ## / ###
            if trimmed.hasPrefix("### ") {
                flushParagraph()
                flushQuote()
                blocks.append(.heading(level: 3, text: String(trimmed.dropFirst(4))))
                index += 1
                continue
            }
            if trimmed.hasPrefix("## ") {
                flushParagraph()
                flushQuote()
                blocks.append(.heading(level: 2, text: String(trimmed.dropFirst(3))))
                index += 1
                continue
            }
            if trimmed.hasPrefix("# ") {
                flushParagraph()
                flushQuote()
                blocks.append(.heading(level: 1, text: String(trimmed.dropFirst(2))))
                index += 1
                continue
            }

            // 引用块 > ...
            if trimmed.hasPrefix("> ") || trimmed == ">" {
                flushParagraph()
                let content = trimmed.hasPrefix("> ") ? String(trimmed.dropFirst(2)) : ""
                quoteBuffer.append(content)
                index += 1
                continue
            } else {
                flushQuote()
            }

            // 无序列表 - / *
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                flushParagraph()
                blocks.append(.bulletItem(String(trimmed.dropFirst(2))))
                index += 1
                continue
            }

            // 有序列表 1. / 2.
            if let dotIndex = trimmed.firstIndex(of: "."),
               dotIndex > trimmed.startIndex,
               trimmed[..<dotIndex].allSatisfy(\.isNumber) {
                let afterDot = trimmed.index(after: dotIndex)
                if afterDot < trimmed.endIndex, trimmed[afterDot] == " " {
                    flushParagraph()
                    let number = String(trimmed[..<dotIndex])
                    let body = String(trimmed[trimmed.index(after: afterDot)...])
                    blocks.append(.orderedItem(number: number, text: body))
                    index += 1
                    continue
                }
            }

            paragraphBuffer.append(line)
            index += 1
        }

        flushParagraph()
        flushQuote()
        return blocks
    }
}

// MARK: - 统一卡片容器（与 SettingsView 对齐的原生 macOS 极简轻盈材质卡片）

struct MCPSectionCard<Content: View>: View {
    let title: String
    let icon: String
    var accentTone: Color? = nil
    var trailing: AnyView? = nil
    @ViewBuilder let content: () -> Content
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .imageScale(.small)
                    .foregroundStyle(accentTone ?? .secondary)
                    .accessibilityHidden(true)
                Text(title)
                    .appFont(12, weight: .semibold)
                    .foregroundStyle(accentTone ?? .secondary)
                    .textCase(.uppercase)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                if let trailing {
                    trailing
                }
            }
            .padding(.horizontal, 2)

            content()
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color(NSColor.controlBackgroundColor))
                        if let accentTone {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(accentTone.opacity(colorScheme == .dark ? 0.08 : 0.055))
                        }
                    }
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(
                            accentTone?.opacity(colorScheme == .dark ? 0.36 : 0.30)
                                ?? Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08),
                            lineWidth: accentTone == nil ? 0.75 : 1
                        )
                )
        }
    }
}

// MARK: - sRGB 颜色与高对比度按钮成对配色引擎（主操作 + 清透原生次要操作）

/// sRGB 颜色分量（0...1），用于确定性 WCAG 相对亮度对比度计算与成对按钮配色。
struct MCPSRGBColor: Equatable {
    let r: Double
    let g: Double
    let b: Double

    var swiftUIColor: Color {
        Color(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
    }

    /// WCAG 2.x 精确 sRGB 相对亮度。
    var relativeLuminance: Double {
        func linearize(_ c: Double) -> Double {
            c <= 0.04045 ? (c / 12.92) : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(r) + 0.7152 * linearize(g) + 0.0722 * linearize(b)
    }

    static func contrastRatio(_ a: MCPSRGBColor, _ b: MCPSRGBColor) -> Double {
        let l1 = max(a.relativeLuminance, b.relativeLuminance)
        let l2 = min(a.relativeLuminance, b.relativeLuminance)
        return (l1 + 0.05) / (l2 + 0.05)
    }

    func clamped() -> MCPSRGBColor {
        MCPSRGBColor(
            r: min(max(r, 0), 1),
            g: min(max(g, 0), 1),
            b: min(max(b, 0), 1)
        )
    }
}

/// 共用按钮成对配色引擎：
/// - 主操作（resolve）：跟随系统强调色（如 SimpleMelody 标志性草木绿）并确保浅/深/失焦/按下全态对比度 >= 5.5:1（审批 >= 8:1）；
/// - 次要操作（resolveNeutral）：浅色模式下为清透云白微描边 + 深炭黑文字（>= 13:1，彻底告别黑块），深色模式下为柔和深灰表面 + 柔白文字（>= 10:1）。
enum MCPProminentButtonPalette {
    struct Colors: Equatable {
        let background: MCPSRGBColor
        let foreground: MCPSRGBColor
        let borderOpacity: Double

        var contrastRatio: Double {
            MCPSRGBColor.contrastRatio(background, foreground)
        }
    }

    /// 深墨色前景色（#10160A），在浅绿/浅黄等高亮度主题色底上对比度 > 10:1 且审美协调。
    static let darkInk = MCPSRGBColor(r: 16.0 / 255.0, g: 22.0 / 255.0, b: 10.0 / 255.0)
    /// 深炭黑前景色（#1A1E24），用于浅色模式清透次要按钮文字。
    static let charcoalInk = MCPSRGBColor(r: 26.0 / 255.0, g: 30.0 / 255.0, b: 36.0 / 255.0)
    /// 柔白前景色（#F4F6F9），用于深色模式次要按钮文字。
    static let softWhite = MCPSRGBColor(r: 244.0 / 255.0, g: 246.0 / 255.0, b: 249.0 / 255.0)
    static let pureWhite = MCPSRGBColor(r: 1.0, g: 1.0, b: 1.0)
    static let fallbackAccent = MCPSRGBColor(r: 0.12, g: 0.42, b: 0.78)
    /// 启用态最低目标对比度（高于 WCAG 4.5:1 门槛，为抗锯齿边缘留足余量）。
    static let minimumEnabledContrast: Double = 5.5

    /// 从当前外观解析系统强调色的 sRGB 分量。
    static func systemAccentSRGB(for colorScheme: ColorScheme) -> MCPSRGBColor {
        let appearanceName: NSAppearance.Name = (colorScheme == .dark) ? .darkAqua : .aqua
        var resolved = fallbackAccent
        if let appearance = NSAppearance(named: appearanceName) {
            appearance.performAsCurrentDrawingAppearance {
                if let srgb = NSColor.controlAccentColor.usingColorSpace(.sRGB) {
                    resolved = MCPSRGBColor(
                        r: Double(srgb.redComponent),
                        g: Double(srgb.greenComponent),
                        b: Double(srgb.blueComponent)
                    ).clamped()
                }
            }
        }
        return resolved
    }

    static func resolve(
        accentSRGB: MCPSRGBColor,
        colorScheme: ColorScheme,
        isEnabled: Bool,
        isPressed: Bool,
        isInactive: Bool,
        minimumContrast: Double = minimumEnabledContrast
    ) -> Colors {
        guard isEnabled else {
            return disabledColors(for: colorScheme)
        }

        var bg = accentSRGB.clamped()
        if isInactive {
            // 失焦窗口（与 IDE 并排）柔和降低 28% 饱和度，保持实体底色不漂白
            let gray = 0.299 * bg.r + 0.587 * bg.g + 0.114 * bg.b
            let amount = 0.28
            bg = MCPSRGBColor(
                r: bg.r * (1.0 - amount) + gray * amount,
                g: bg.g * (1.0 - amount) + gray * amount,
                b: bg.b * (1.0 - amount) + gray * amount
            ).clamped()
        }

        let useDarkText = MCPSRGBColor.contrastRatio(bg, darkInk) >= MCPSRGBColor.contrastRatio(bg, pureWhite)
        if isPressed {
            let factor = useDarkText ? 0.86 : 0.82
            bg = MCPSRGBColor(r: bg.r * factor, g: bg.g * factor, b: bg.b * factor).clamped()
        }

        let fg = useDarkText ? darkInk : pureWhite
        if MCPSRGBColor.contrastRatio(bg, fg) < minimumContrast {
            for _ in 0..<40 {
                if useDarkText {
                    bg = MCPSRGBColor(
                        r: bg.r + (1.0 - bg.r) * 0.08,
                        g: bg.g + (1.0 - bg.g) * 0.08,
                        b: bg.b + (1.0 - bg.b) * 0.08
                    ).clamped()
                } else {
                    bg = MCPSRGBColor(r: bg.r * 0.90, g: bg.g * 0.90, b: bg.b * 0.90).clamped()
                }
                if MCPSRGBColor.contrastRatio(bg, fg) >= minimumContrast {
                    break
                }
            }
        }

        return Colors(
            background: bg,
            foreground: fg,
            borderOpacity: colorScheme == .dark ? 0.18 : 0.14
        )
    }

    /// 次要操作按钮（中性清透样式）：浅色云白微描边 + 深炭黑文字；深色柔和深灰表面 + 柔白文字。
    static func resolveNeutral(
        colorScheme: ColorScheme,
        isEnabled: Bool,
        isPressed: Bool,
        isInactive: Bool,
        minimumContrast: Double = 8.0
    ) -> Colors {
        guard isEnabled else {
            return disabledColors(for: colorScheme)
        }

        var bg: MCPSRGBColor
        let fg: MCPSRGBColor
        let borderOpacity: Double

        if colorScheme == .dark {
            if isPressed {
                bg = MCPSRGBColor(r: 46.0 / 255.0, g: 49.0 / 255.0, b: 54.0 / 255.0)
            } else if isInactive {
                bg = MCPSRGBColor(r: 50.0 / 255.0, g: 53.0 / 255.0, b: 58.0 / 255.0)
            } else {
                bg = MCPSRGBColor(r: 56.0 / 255.0, g: 59.0 / 255.0, b: 64.0 / 255.0)
            }
            fg = softWhite
            borderOpacity = 0.22
        } else {
            if isPressed {
                bg = MCPSRGBColor(r: 232.0 / 255.0, g: 235.0 / 255.0, b: 239.0 / 255.0)
            } else if isInactive {
                bg = MCPSRGBColor(r: 242.0 / 255.0, g: 243.0 / 255.0, b: 245.0 / 255.0)
            } else {
                bg = MCPSRGBColor(r: 245.0 / 255.0, g: 246.0 / 255.0, b: 248.0 / 255.0)
            }
            fg = charcoalInk
            borderOpacity = 0.16
        }

        // 防御性对比度保障
        if MCPSRGBColor.contrastRatio(bg, fg) < minimumContrast {
            for _ in 0..<24 {
                if colorScheme == .dark {
                    bg = MCPSRGBColor(r: bg.r * 0.90, g: bg.g * 0.90, b: bg.b * 0.90).clamped()
                } else {
                    bg = MCPSRGBColor(
                        r: bg.r + (1.0 - bg.r) * 0.12,
                        g: bg.g + (1.0 - bg.g) * 0.12,
                        b: bg.b + (1.0 - bg.b) * 0.12
                    ).clamped()
                }
                if MCPSRGBColor.contrastRatio(bg, fg) >= minimumContrast {
                    break
                }
            }
        }

        return Colors(background: bg, foreground: fg, borderOpacity: borderOpacity)
    }

    private static func disabledColors(for colorScheme: ColorScheme) -> Colors {
        if colorScheme == .dark {
            return Colors(
                background: MCPSRGBColor(r: 50.0 / 255.0, g: 54.0 / 255.0, b: 59.0 / 255.0),
                foreground: MCPSRGBColor(r: 176.0 / 255.0, g: 182.0 / 255.0, b: 188.0 / 255.0),
                borderOpacity: 0.14
            )
        }
        return Colors(
            background: MCPSRGBColor(r: 226.0 / 255.0, g: 229.0 / 255.0, b: 233.0 / 255.0),
            foreground: MCPSRGBColor(r: 74.0 / 255.0, g: 80.0 / 255.0, b: 86.0 / 255.0),
            borderOpacity: 0.10
        )
    }
}

/// 高对比度主操作 / 清透次要操作按钮样式：
/// 在浅/深色模式、激活/失焦（与 IDE 并排）窗口及常态/按下/禁用态下，
/// 均严格满足 WCAG AA/AAA 对比度要求，同时彻底消除浅色模式下的沉重黑块。
struct MCPProminentButtonStyle: ButtonStyle {
    var minimumContrast = MCPProminentButtonPalette.minimumEnabledContrast
    var neutral = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.controlActiveState) private var controlActiveState

    func makeBody(configuration: Configuration) -> some View {
        let isSmall = controlSize == .small || controlSize == .mini
        let palette: MCPProminentButtonPalette.Colors = neutral
            ? MCPProminentButtonPalette.resolveNeutral(
                colorScheme: colorScheme,
                isEnabled: isEnabled,
                isPressed: configuration.isPressed,
                isInactive: controlActiveState == .inactive,
                minimumContrast: max(minimumContrast, 8.0)
            )
            : MCPProminentButtonPalette.resolve(
                accentSRGB: MCPProminentButtonPalette.systemAccentSRGB(for: colorScheme),
                colorScheme: colorScheme,
                isEnabled: isEnabled,
                isPressed: configuration.isPressed,
                isInactive: controlActiveState == .inactive,
                minimumContrast: minimumContrast
            )
        let radius: CGFloat = isSmall ? 7 : 8
        configuration.label
            .font(isSmall ? .callout.weight(.semibold) : .body.weight(.semibold))
            .foregroundStyle(palette.foreground.swiftUIColor)
            .padding(.horizontal, isSmall ? 12 : 15)
            .padding(.vertical, isSmall ? 5.5 : 7)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(palette.background.swiftUIColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(palette.borderOpacity), lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

// MARK: - 原生 Markdown 结构化渲染视图（支持标题、加粗、行内代码、链接、列表、引用与可复制代码块）

struct MCPMarkdownGuideView: View {
    let markdown: String
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var copiedCodeIndex: Int?

    private var blocks: [MCPMarkdownBlock] {
        MCPMarkdownParser.parse(markdown)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                blockView(block, index: index)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func blockView(_ block: MCPMarkdownBlock, index: Int) -> some View {
        switch block {
        case .heading(let level, let text):
            switch level {
            case 1:
                Text(inlineAttributed(text))
                    .appFont(18, weight: .bold, design: .rounded)
                    .foregroundStyle(.primary)
                    .padding(.top, index == 0 ? 0 : 6)
                    .padding(.bottom, 2)
                    .textSelection(.enabled)
            case 2:
                VStack(alignment: .leading, spacing: 6) {
                    Text(inlineAttributed(text))
                        .appFont(14.5, weight: .semibold)
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                    Divider().opacity(0.35)
                }
                .padding(.top, 8)
            default:
                Text(inlineAttributed(text))
                    .appFont(13, weight: .semibold)
                    .foregroundStyle(.primary)
                    .padding(.top, 4)
                    .textSelection(.enabled)
            }

        case .paragraph(let text):
            Text(inlineAttributed(text))
                .appFont(12.5)
                .foregroundStyle(.primary.opacity(0.92))
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

        case .bulletItem(let text):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Circle()
                    .fill(Color.accentColor.opacity(0.85))
                    .frame(width: 4.5, height: 4.5)
                    .offset(y: -2)
                    .accessibilityHidden(true)
                Text(inlineAttributed(text))
                    .appFont(12.5)
                    .foregroundStyle(.primary.opacity(0.92))
                    .lineSpacing(3.5)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            .padding(.leading, 4)

        case .orderedItem(let number, let text):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: "\(number).")
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 18, alignment: .trailing)
                    .accessibilityHidden(true)
                Text(inlineAttributed(text))
                    .appFont(12.5)
                    .foregroundStyle(.primary.opacity(0.92))
                    .lineSpacing(3.5)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }

        case .quote(let text):
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(Color.accentColor.opacity(0.75))
                    .frame(width: 3)
                    .accessibilityHidden(true)
                Text(inlineAttributed(text))
                    .appFont(12)
                    .foregroundStyle(.secondary)
                    .lineSpacing(3.5)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.035))
            )

        case .codeBlock(let language, let code):
            codeBlockCard(language: language, code: code, index: index)

        case .divider:
            Divider()
                .opacity(0.45)
                .padding(.vertical, 4)
        }
    }

    private func codeBlockCard(language: String?, code: String, index: Int) -> some View {
        let isCopied = copiedCodeIndex == index
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(verbatim: (language ?? "code").uppercased())
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.17)) {
                        copiedCodeIndex = index
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                        if copiedCodeIndex == index {
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.17)) {
                                copiedCodeIndex = nil
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                            .imageScale(.small)
                        Text(isCopied ? L("mcp.open.copied") : L("mcp.open.copy_code"))
                            .font(.caption2.weight(.medium))
                    }
                    .foregroundStyle(isCopied ? Color.green : Color.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05))
                    )
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(colorScheme == .dark ? 0.05 : 0.03))

            Divider().opacity(0.35)

            ScrollView(.horizontal, showsIndicators: true) {
                Text(verbatim: code)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.primary.opacity(0.92))
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .padding(11)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.075 : 0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.09), lineWidth: 0.75)
        )
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func inlineAttributed(_ raw: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        if var attributed = try? AttributedString(markdown: raw, options: options) {
            for run in attributed.runs where run.inlinePresentationIntent?.contains(.code) == true {
                attributed[run.range].font = .system(size: 11.5, design: .monospaced)
                attributed[run.range].backgroundColor = Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.07)
            }
            return attributed
        }
        return AttributedString(raw)
    }
}

// MARK: - 统一右对齐开关行与交互式范围选择器

private struct OptionalAccessibilityIDModifier: ViewModifier {
    let id: String?
    func body(content: Content) -> some View {
        if let id {
            content.accessibilityIdentifier(id)
        } else {
            content
        }
    }
}

private struct MCPToggleRow: View {
    let title: String
    var subtitle: String? = nil
    @Binding var isOn: Bool
    var disabled: Bool = false
    var accessibilityID: String? = nil

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2.5) {
                Text(title)
                    .appFont(13, weight: .medium)
                    .foregroundStyle(disabled ? .secondary : .primary)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .disabled(disabled)
                .modifier(OptionalAccessibilityIDModifier(id: accessibilityID))
        }
        .padding(.vertical, 2)
    }
}

private struct MCPScopeSelectorRow: View {
    let title: String
    let value: String
    let icon: String
    let action: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: icon)
                    .imageScale(.medium)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.accentColor.opacity(colorScheme == .dark ? 0.18 : 0.12))
                    )
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .appFont(13, weight: .medium)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(value)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.primary.opacity(
                        isHovered
                            ? (colorScheme == .dark ? 0.10 : 0.075)
                            : (colorScheme == .dark ? 0.065 : 0.045)
                    ))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(
                        Color.primary.opacity(isHovered ? 0.16 : 0.08),
                        lineWidth: 0.75
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .accessibilityIdentifier("mcp-scope")
    }
}

private struct MCPConnectionRow<Trailing: View>: View {
    let client: MCPClientIdentity
    let subtitle: MCPClientSubtitleStyle
    @ViewBuilder let trailing: () -> Trailing
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            MCPClientLabel(client: client, subtitle: subtitle)
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isHovered ? Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.04) : .clear)
        )
        .onHover { isHovered = $0 }
    }
}

// MARK: - 待批准敏感操作卡片（完整逐项可审视清单、明确区分目录去向与细节、隐藏内部工作轮 ID、macOS 右对齐操作栏）

struct MCPApprovalCard: View {
    static let compactListThreshold = 4

    let approval: MCPPendingApprovalSummary
    var scope: String? = nil
    let respond: (UUID, Bool) -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isExpanded = false

    var body: some View {
        let actionHeader = MCPApprovalTargetPresenter.deduplicatedActionTitle(for: approval)
        let consequence = MCPApprovalTargetPresenter.consequenceSummary(for: approval)
        let displayItems = MCPApprovalTargetPresenter.displayItems(for: approval.targets)
        let resolvedScope = MCPApprovalTargetPresenter.nonEmpty(scope) ?? MCPApprovalTargetPresenter.nonEmpty(approval.verifiedScopeLabel)
        let effectText = L(approval.effect == .stagedUntilCommit
                           ? "mcp.approval.effect.staged"
                           : "mcp.approval.effect.immediate")
        let hasDestructiveAction = (approval.actions.isEmpty ? approval.targets.map(\.action) : approval.actions)
            .contains(where: MCPApprovalTargetPresenter.isDestructiveAction)

        return MCPSectionCard(
            title: L("mcp.open.pending_approval"),
            icon: "exclamationmark.shield.fill",
            accentTone: .orange
        ) {
            VStack(alignment: .leading, spacing: 11) {
                // 顶部：来源客户端 + 已核准访问范围胶囊
                HStack(alignment: .top, spacing: 8) {
                    MCPClientLabel(client: approval.source, detail: L("mcp.open.reported_label"))
                    Spacer(minLength: 6)
                    if let resolvedScope {
                        Text(resolvedScope)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.06))
                            )
                            .accessibilityIdentifier("mcp-approval-scope")
                    }
                }

                Divider().opacity(0.4)

                // 单一去重动作标题 + 生效时机标签
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(actionHeader)
                            .appFont(13.5, weight: .semibold)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("mcp-approval-action-title")
                        Spacer(minLength: 6)
                        Text(effectText)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(Color.orange)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(Color.orange.opacity(colorScheme == .dark ? 0.18 : 0.12))
                            )
                            .fixedSize()
                    }

                    if let consequence {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: hasDestructiveAction ? "exclamationmark.triangle.fill" : "info.circle.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(hasDestructiveAction ? Color.orange : Color.accentColor)
                                .padding(.top, 1.5)
                                .accessibilityHidden(true)
                            Text(consequence)
                                .font(.caption)
                                .foregroundStyle(.primary.opacity(0.88))
                                .lineSpacing(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(
                                    (hasDestructiveAction ? Color.orange : Color.accentColor)
                                        .opacity(colorScheme == .dark ? 0.14 : 0.09)
                                )
                        )
                        .accessibilityIdentifier("mcp-approval-consequence")
                    }
                }

                // 一般设置修改前后值
                if let change = approval.settingsChange {
                    HStack(spacing: 6) {
                        Image(systemName: "gearshape")
                            .imageScale(.small)
                            .foregroundStyle(.secondary)
                        Text(settingChangeDescription(change))
                            .font(.callout.weight(.medium))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.07 : 0.045))
                    )
                }

                // 完整受影响条目列表（100% 覆盖全部目标，绝不静默截断）
                if !displayItems.isEmpty {
                    let needsScrollableMode = displayItems.count > Self.compactListThreshold
                    VStack(alignment: .leading, spacing: 8) {
                        // 清单头：目标总数徽标 + 长清单展开/收起切换
                        HStack(alignment: .center, spacing: 8) {
                            Text(MCPApprovalTargetPresenter.targetCountText(for: displayItems.count))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.primary.opacity(0.85))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08))
                                )
                                .accessibilityIdentifier("mcp-approval-target-count")

                            Spacer(minLength: 6)

                            if needsScrollableMode {
                                Button {
                                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                                        isExpanded.toggle()
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Text(
                                            isExpanded
                                                ? L("mcp.approval.collapse_list")
                                                : L("mcp.approval.expand_all").localized(with: displayItems.count)
                                        )
                                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                            .font(.system(size: 9.5, weight: .semibold))
                                    }
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(Color.accentColor)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("mcp-approval-toggle-expand")
                            }
                        }

                        if needsScrollableMode && !isExpanded {
                            ScrollView(.vertical, showsIndicators: true) {
                                targetListRows(displayItems)
                                    .padding(.trailing, 4)
                            }
                            .frame(maxHeight: 240)

                            Text(L("mcp.approval.scroll_hint").localized(with: displayItems.count))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            targetListRows(displayItems)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.07 : 0.04))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                    )
                } else if approval.settingsChange == nil {
                    Text(L("mcp.open.approval_summary_round"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                // 对方理由隔离展示
                if let reason = approval.untrustedReason?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !reason.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Label(L("对方填写的理由"), systemImage: "text.quote")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(verbatim: reason)
                            .font(.caption)
                            .foregroundStyle(.primary.opacity(0.9))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.orange.opacity(colorScheme == .dark ? 0.11 : 0.07))
                    )
                }

                // 底部操作栏（macOS 标准右对齐；窄栏自动折行）
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        Spacer(minLength: 0)
                        approvalButtons(approval.id)
                    }
                    VStack(alignment: .trailing, spacing: 6) {
                        approvalButtons(approval.id)
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .controlSize(.small)
                .padding(.top, 2)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("mcp-pending-approval-card")
    }

    @ViewBuilder
    private func targetListRows(_ items: [MCPApprovalDisplayItem]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                targetItemRow(item, rowNumber: items.count > 1 ? index + 1 : nil)
                if index < items.count - 1 {
                    Divider().opacity(0.35)
                }
            }
        }
    }

    @ViewBuilder
    private func targetItemRow(_ item: MCPApprovalDisplayItem, rowNumber: Int?) -> some View {
        let badgeTone: Color = item.isDestructiveDestination ? .orange : .accentColor

        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let rowNumber {
                    Text("\(rowNumber).")
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
                Image(systemName: iconForKind(item.kind))
                    .imageScale(.small)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(verbatim: item.title)
                    .appFont(12.5, weight: .semibold)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                if let badge = item.actionBadge {
                    Text(verbatim: badge)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(badgeTone)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(badgeTone.opacity(colorScheme == .dark ? 0.18 : 0.12))
                        )
                        .fixedSize()
                }
                if item.itemCount > 1 {
                    Text("×\(item.itemCount)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(Color.primary.opacity(0.08)))
                        .fixedSize()
                }
            }

            if let subtitle = item.subtitle {
                Text(verbatim: subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 18)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let change = item.pathChange {
                VStack(alignment: .leading, spacing: 2.5) {
                    Text(verbatim: L("mcp.approval.path.saved").localized(with: change.saved))
                    Text(verbatim: L("mcp.approval.path.draft").localized(with: change.draft))
                    if let destination = change.destination {
                        Text(verbatim: L("移至目的地 %@").localized(with: destination))
                            .foregroundStyle(item.isDestructiveDestination ? Color.orange : .primary)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.leading, 18)
                .fixedSize(horizontal: false, vertical: true)
            } else if let transition = item.pathTransition {
                HStack(alignment: .center, spacing: 5) {
                    Text(verbatim: transition.from)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(badgeTone)
                        .accessibilityHidden(true)
                    Text(verbatim: transition.to)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(item.isDestructiveDestination ? Color.orange : .primary.opacity(0.92))
                }
                .padding(.leading, 18)
                .fixedSize(horizontal: false, vertical: true)
            } else if let path = item.singlePath {
                HStack(spacing: 4) {
                    Image(systemName: "folder")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(verbatim: path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.leading, 18)
                .fixedSize(horizontal: false, vertical: true)
            }

            if !item.detailLines.isEmpty {
                VStack(alignment: .leading, spacing: 2.5) {
                    ForEach(Array(item.detailLines.enumerated()), id: \.offset) { _, detail in
                        Text(verbatim: detail)
                            .font(.caption)
                            .foregroundStyle(.primary.opacity(0.84))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.leading, 8)
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(Color.primary.opacity(0.14))
                        .frame(width: 1.5)
                }
                .padding(.leading, 18)
                .padding(.top, 2)
            }
        }
    }

    private func iconForKind(_ kind: MCPApprovalTargetKind) -> String {
        switch kind {
        case .song: return "music.note"
        case .folder: return "folder"
        case .section: return "text.alignleft"
        case .annotation: return "character.phonetic"
        case .idea: return "lightbulb"
        case .workRound: return "arrow.uturn.backward.circle"
        case .setting: return "gearshape"
        }
    }

    @ViewBuilder
    private func approvalButtons(_ id: UUID) -> some View {
        Button(L("拒绝")) { respond(id, false) }
            .buttonStyle(MCPProminentButtonStyle(minimumContrast: 8, neutral: true))
            .accessibilityIdentifier("mcp-approval-deny")
        Button(L("mcp.approval.allow_button")) { respond(id, true) }
            .buttonStyle(MCPProminentButtonStyle(minimumContrast: 8))
            .accessibilityIdentifier("mcp-approval-allow")
    }

    private func settingChangeDescription(_ change: MCPGeneralSettingChange) -> String {
        func language(_ rawValue: String?) -> String {
            rawValue.flatMap(AppLanguage.init(rawValue:))?.displayName ?? L("跟随系统")
        }
        switch change {
        case .theme(let previous, let requested):
            return "\(L("主题")) · \(L(previous)) → \(L(requested))"
        case .fontScale(let previous, let requested):
            return "\(L("字体大小")) · \(Int((previous * 100).rounded()))% → \(Int((requested * 100).rounded()))%"
        case .language(let previous, let requested):
            return "\(L("界面语言")) · \(language(previous)) → \(language(requested))"
        }
    }
}

// MARK: - 极简聚焦「MCP 接入管理」主视图

#if !SMELODY_XCTEST
struct MCPSettingsView: View {
    @ObservedObject private var service = MCPService.shared
    @ObservedObject private var localization = LocalizationManager.shared
    @Query private var folders: [SongFolder]
    @Query private var songs: [Song]
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var viewID = UUID()
    @State private var sheet: Sheet?
    @State private var feedback = ""
    @State private var confirmAutomaticDeletion = false
    @State private var backHovered = false
    let back: () -> Void

    private enum Sheet: String, Identifiable {
        case scope, documents
        var id: String { rawValue }
    }

    var body: some View {
        let _ = localization.language
        VStack(spacing: 0) {
            headerBar
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let approval = service.managementSnapshot.pendingApprovalSummary {
                        MCPApprovalCard(approval: approval, scope: MCPReadLibrary.scopeTitle(approval.verifiedScope, folders: folders)) { id, allow in
                            _ = service.respondToPendingApproval(id: id, allow: allow)
                        }
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    overviewCard
                    policyCard
                    connectionsCard
                    activityCard
                }
                .padding(16)
                .animation(
                    reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.85),
                    value: service.managementSnapshot.pendingApprovalSummary?.id
                )
            }
        }
        .background(Color(NSColor.windowBackgroundColor))
        .onAppear { service.setManagementVisible(true, view: viewID) }
        .onDisappear { service.setManagementVisible(false, view: viewID) }
        .sheet(item: $sheet) { item in
            switch item {
            case .scope:
                MCPScopeEditor(scope: service.policy.scope, folders: activeFolders, songs: activeSongs) { scope in
                    changePolicy { $0.scope = scope }
                }
            case .documents:
                MCPConnectionGuide()
            }
        }
        .confirmationDialog(
            L("mcp.open.confirm_automatic"),
            isPresented: $confirmAutomaticDeletion,
            titleVisibility: .visible
        ) {
            Button(L("mcp.open.automatic"), role: .destructive) { setAutomaticDeletion(true) }
            Button(L("取消"), role: .cancel) {}
        } message: {
            Text(L("mcp.open.confirm_automatic_message"))
        }
    }

    // MARK: - 顶部导航栏

    private var headerBar: some View {
        HStack(spacing: 10) {
            Button(action: back) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text(L("设置"))
                        .appFont(12.5, weight: .medium)
                }
                .foregroundStyle(.primary.opacity(0.85))
                .padding(.horizontal, 8)
                .padding(.vertical, 4.5)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(backHovered ? 0.09 : 0.055))
                )
            }
            .buttonStyle(.plain)
            .onHover { backHovered = $0 }
            .accessibilityLabel(L("设置"))

            Text(L("MCP 接入管理"))
                .appFont(15.5, weight: .semibold)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 8)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.regularMaterial)
    }

    // MARK: - 1. 顶部主控区卡片（总开关右对齐 + 脉冲状态点 + 主/次高对比操作）

    private var overviewCard: some View {
        let isListening = service.listening
        let isError = service.enabled && !service.listening

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("启用 MCP"))
                        .appFont(14, weight: .semibold)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 6) {
                        ZStack {
                            if isListening {
                                Circle()
                                    .fill(Color.green.opacity(0.22))
                                    .frame(width: 13, height: 13)
                            }
                            Circle()
                                .fill(isListening ? Color.green : (isError ? Color.orange : Color.secondary.opacity(0.55)))
                                .frame(width: 7, height: 7)
                        }
                        .frame(width: 13, height: 13)
                        .accessibilityHidden(true)

                        Text(MCPManagementPresenter.status(service.managementSnapshot))
                            .font(.caption)
                            .foregroundStyle(isError ? Color.orange : .secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        if isError {
                            Button(L("重试")) { service.setEnabled(true) }
                                .buttonStyle(.link)
                                .font(.caption.weight(.medium))
                        }
                    }
                    .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.85), value: isListening)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Toggle(L("启用 MCP"), isOn: Binding(
                    get: { service.enabled },
                    set: { service.setEnabled($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .accessibilityIdentifier("mcp-enable")
            }

            Divider().opacity(0.45)

            Button {
                sheet = .documents
            } label: {
                Label(L("mcp.open.view_guide"), systemImage: "book.pages")
            }
            .buttonStyle(MCPProminentButtonStyle())
            .controlSize(.small)
            .accessibilityIdentifier("mcp-view-guide")

            if !service.message.isEmpty {
                Label(service.message, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !feedback.isEmpty {
                HStack(spacing: 5) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .imageScale(.small)
                        .foregroundStyle(Color.orange)
                    Text(feedback)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .transition(.opacity)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(NSColor.controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08), lineWidth: 0.75)
        )
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.17), value: feedback)
    }

    // MARK: - 2. 统一权限区卡片（所有开关笔直右对齐）

    private var policyCard: some View {
        MCPSectionCard(title: L("mcp.open.policy"), icon: "slider.horizontal.3") {
            VStack(alignment: .leading, spacing: 11) {
                Text(L("mcp.open.policy_summary"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineSpacing(2.5)
                    .fixedSize(horizontal: false, vertical: true)

                MCPScopeSelectorRow(
                    title: L("mcp.open.scope"),
                    value: MCPReadLibrary.scopeTitle(service.policy.scope, folders: folders),
                    icon: scopeIcon(service.policy.scope)
                ) {
                    sheet = .scope
                }

                Divider().opacity(0.45)

                MCPToggleRow(
                    title: L("mcp.open.writes"),
                    isOn: Binding(
                        get: { !service.policy.writes.isEmpty },
                        set: { enabled in
                            changePolicy {
                                $0.writes = enabled ? Set(MCPWritePermission.allCases) : []
                                if !enabled { $0.automatic = [] }
                            }
                        }
                    ),
                    disabled: !service.policy.scope.includesActiveSongs
                )

                Divider().opacity(0.45)

                MCPToggleRow(
                    title: L("mcp.open.automatic"),
                    subtitle: L("mcp.open.automatic_hint"),
                    isOn: Binding(
                        get: { !service.policy.automatic.isEmpty },
                        set: { enabled in
                            if enabled { confirmAutomaticDeletion = true }
                            else { setAutomaticDeletion(false) }
                        }
                    ),
                    disabled: service.policy.writes.allSatisfy { !$0.supportsAutomaticApproval }
                )

                Divider().opacity(0.45)

                MCPToggleRow(
                    title: L("mcp.open.trash"),
                    isOn: Binding(
                        get: { service.policy.canReadTrash },
                        set: { value in changePolicy { $0.canReadTrash = value } }
                    )
                )

                Divider().opacity(0.45)

                MCPToggleRow(
                    title: L("mcp.open.settings"),
                    isOn: Binding(
                        get: { service.policy.canRequestSettings },
                        set: { value in changePolicy { $0.canRequestSettings = value } }
                    )
                )
            }
        }
    }

    // MARK: - 3. 已接入 IDE 与工具卡片（严格左对齐 + 行分割 + 右上角清除历史）

    private var connectionsCard: some View {
        let active = service.managementSnapshot.connections
        let activeIDs = Set(active.map { $0.client.id })
        let history = service.activities.filter { $0.action == .connected }
        let recent = Self.recentConnections(history, excluding: activeIDs)

        return MCPSectionCard(
            title: L("mcp.section.connected_sources"),
            icon: "link",
            trailing: history.isEmpty ? nil : AnyView(
                Button(L("mcp.open.clear_history")) {
                    service.clearConnectionHistory()
                }
                .buttonStyle(.plain)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("mcp-clear-history")
            )
        ) {
            VStack(alignment: .leading, spacing: 2) {
                if active.isEmpty && recent.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(L("mcp.open.no_clients"))
                            .appFont(13, weight: .medium)
                            .foregroundStyle(.primary.opacity(0.85))
                        Text(L("mcp.open.no_clients_hint"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineSpacing(2.5)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 4)
                } else {
                    ForEach(Array(active.enumerated()), id: \.element.id) { index, connection in
                        MCPConnectionRow(
                            client: connection.client,
                            subtitle: .connected(L("mcp.open.active"))
                        ) {
                            Button(L("mcp.open.disconnect")) {
                                service.disconnect(connection.id)
                            }
                            .buttonStyle(MCPProminentButtonStyle(neutral: true))
                            .controlSize(.small)
                        }
                        if index < active.count - 1 || !recent.isEmpty {
                            Divider()
                                .opacity(0.45)
                                .padding(.leading, 44)
                        }
                    }

                    ForEach(Array(recent.enumerated()), id: \.element.id) { index, entry in
                        MCPConnectionRow(
                            client: entry.source,
                            subtitle: .offline(entry.timestamp.formatted(date: .abbreviated, time: .shortened))
                        ) {
                            EmptyView()
                        }
                        if index < recent.count - 1 {
                            Divider()
                                .opacity(0.45)
                                .padding(.leading, 44)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 4. 最近活动卡片（区头右侧提供回滚与清除）

    private var activityCard: some View {
        let entries = service.activities.filter { $0.action != .connected }
        let canRollback = entries.contains(where: { $0.action == .workCommitted })

        return MCPSectionCard(
            title: L("最近活动"),
            icon: "clock.arrow.circlepath",
            trailing: entries.isEmpty ? nil : AnyView(
                HStack(spacing: 10) {
                    if canRollback {
                        Button(L("回滚整轮")) {
                            service.rollbackLatest()
                        }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                    }
                    Button(L("mcp.open.clear_activity")) {
                        service.clearActivities()
                    }
                    .buttonStyle(.plain)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                }
            )
        ) {
            VStack(alignment: .leading, spacing: 2) {
                if entries.isEmpty {
                    Text(L("mcp.open.no_activity"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 2)
                } else {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                        MCPClientLabel(
                            client: entry.source,
                            subtitle: .plain(
                                "\(entry.action.title) · \(entry.outcome.title) · \(entry.timestamp.formatted(date: .omitted, time: .shortened))"
                            )
                        )
                        .padding(.vertical, 5)
                        if index < entries.count - 1 {
                            Divider()
                                .opacity(0.45)
                                .padding(.leading, 38)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 辅助方法

    private var activeFolders: [SongFolder] {
        folders.filter { MCPReadLibrary.isInLibrary($0) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var activeSongs: [Song] {
        songs.filter { MCPReadLibrary.isInLibrary($0.folder) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private func scopeIcon(_ scope: MCPScope) -> String {
        switch scope {
        case .library: return "music.note.list"
        case .folders: return "folder"
        case .songs: return "checkmark.rectangle.stack"
        }
    }

    private func changePolicy(_ change: (inout MCPPolicy) -> Void) {
        var next = service.policy
        change(&next)
        do {
            try service.updatePolicy(next)
            feedback = ""
        } catch {
            feedback = L("mcp.open.policy_error")
        }
    }

    private func setAutomaticDeletion(_ enabled: Bool) {
        changePolicy { $0.automatic = enabled ? $0.writes.filter(\.supportsAutomaticApproval) : [] }
    }

    private static func recentConnections(_ entries: [MCPActivityEntry], excluding activeIDs: Set<String>) -> [MCPActivityEntry] {
        var seen = activeIDs
        return Array(entries.filter { seen.insert($0.source.id).inserted }.prefix(10))
    }
}

// MARK: - 曲库范围编辑弹窗

private struct MCPScopeEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var kind: Kind
    @State private var folderIDs: Set<UUID> = []
    @State private var includeChildren = false
    @State private var songIDs: Set<UUID> = []
    @State private var search = ""
    let folders: [SongFolder]
    let songs: [Song]
    let save: (MCPScope) -> Void

    private enum Kind { case library, folders, songs }

    init(scope: MCPScope, folders: [SongFolder], songs: [Song], save: @escaping (MCPScope) -> Void) {
        self.folders = folders
        self.songs = songs
        self.save = save
        switch scope {
        case .library: _kind = State(initialValue: .library)
        case .folders(let ids, let children):
            _kind = State(initialValue: .folders)
            _folderIDs = State(initialValue: ids)
            _includeChildren = State(initialValue: children)
        case .songs(let ids):
            _kind = State(initialValue: .songs)
            _songIDs = State(initialValue: ids)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "music.note.list")
                    .foregroundStyle(Color.accentColor)
                Text(L("mcp.open.scope"))
                    .appFont(15, weight: .semibold)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
            .background(.regularMaterial)

            Divider()

            VStack(alignment: .leading, spacing: 14) {
                Picker(L("mcp.open.scope"), selection: $kind) {
                    Text(L("mcp.open.scope_library")).tag(Kind.library)
                    Text(L("mcp.open.scope_folder")).tag(Kind.folders)
                    Text(L("mcp.open.scope_songs")).tag(Kind.songs)
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                if kind == .folders {
                    VStack(alignment: .leading, spacing: 8) {
                        List(folders) { folder in
                            Toggle(isOn: Binding(get: { folderIDs.contains(folder.id) }, set: { selected in
                                if selected { folderIDs.insert(folder.id) } else { folderIDs.remove(folder.id) }
                            })) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: folder.name)
                                    if let parent = folder.parent {
                                        let path = sequence(first: parent, next: { $0.parent }).map(\.name).reversed()
                                        Text(verbatim: "/" + path.joined(separator: " / "))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .fixedSize(horizontal: false, vertical: true)
                            }
                            .toggleStyle(.checkbox)
                            .accessibilityIdentifier("mcp-scope-folder-\(folder.id.uuidString)")
                        }
                        .frame(minHeight: 150, maxHeight: 260)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        MCPToggleRow(title: L("包含子文件夹"), isOn: $includeChildren)
                    }
                } else if kind == .songs {
                    VStack(alignment: .leading, spacing: 8) {
                        TextField(L("mcp.open.search_songs"), text: $search)
                            .textFieldStyle(.roundedBorder)
                        List {
                            ForEach(songs.filter { search.isEmpty || $0.title.localizedStandardContains(search) }) { song in
                                Toggle(isOn: Binding(get: { songIDs.contains(song.id) }, set: {
                                    if $0 { songIDs.insert(song.id) } else { songIDs.remove(song.id) }
                                })) {
                                    VStack(alignment: .leading, spacing: 1.5) {
                                        Text(verbatim: song.title)
                                            .appFont(12.5, weight: .medium)
                                        if let folder = song.folder {
                                            Text(verbatim: folder.name)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                        .frame(minHeight: 170, maxHeight: 300)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }
            .padding(18)

            Divider()

            HStack(spacing: 8) {
                Spacer()
                Button(L("取消")) { dismiss() }
                    .buttonStyle(MCPProminentButtonStyle(neutral: true))
                    .keyboardShortcut(.cancelAction)
                Button(L("保存")) {
                    let scope: MCPScope
                    switch kind {
                    case .library: scope = .library
                    case .folders:
                        let validIDs = Set(folders.filter { MCPReadLibrary.isInLibrary($0) }.map(\.id))
                        scope = .folders(folderIDs.intersection(validIDs), includeChildren: includeChildren)
                    case .songs: scope = .songs(songIDs)
                    }
                    save(scope)
                    dismiss()
                }
                .buttonStyle(MCPProminentButtonStyle())
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("mcp-scope-save")
            }
            .controlSize(.small)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(.regularMaterial)
        }
        .frame(minWidth: 380, idealWidth: 440)
    }
}

// MARK: - MCP 接入指南弹窗（名词标题 + 紧凑单行路径胶囊 + 原生 Markdown 渲染 + 清晰底部隔离栏）

struct MCPConnectionGuide: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var copiedKind: CopiedKind?
    @State private var copyingConfiguration = false
    @State private var copyError: String?
    @State private var resetFeedback: Task<Void, Never>?

    private enum CopiedKind: Equatable { case guide, path, config(MCPProtocol.ConfigurationFormat) }

    var pasteboard: NSPasteboard = .general
    private let url = MCPProtocol.connectDocURL(in: Bundle.main.bundleURL)
    private let guide = MCPProtocol.readConnectGuide(in: Bundle.main.bundleURL)

    var body: some View {
        VStack(spacing: 0) {
            // 顶部标题与单行紧凑路径微胶囊
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    Image(systemName: "book.pages")
                        .appFont(16, weight: .semibold)
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                    Text(L("mcp.open.guide_title"))
                        .appFont(16, weight: .bold, design: .rounded)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                }

                HStack(spacing: 8) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(verbatim: url.path)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .help(url.path)
                    Spacer(minLength: 4)
                    Button {
                        copy(url.path, kind: .path)
                    } label: {
                        Image(systemName: copiedKind == .path ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(copiedKind == .path ? Color.green : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help(L("mcp.open.copy_path"))
                    .accessibilityLabel(L("mcp.open.copy_path"))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.07 : 0.045))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                )
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 12)
            .background(.regularMaterial)

            Divider()

            // 正文滚动区：原生 Markdown 结构化排版，底部留足缓冲绝不被底栏裁切
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    configurationActions
                    Divider()
                    MCPMarkdownGuideView(markdown: guide)
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 24)
            }
            .background(Color(NSColor.textBackgroundColor))

            Divider()

            // 底部独立操作栏
            HStack(spacing: 8) {
                Button {
                    copy(guide, kind: .guide)
                } label: {
                    Label(
                        copiedKind == .guide ? L("mcp.open.copied") : L("mcp.open.copy_guide"),
                        systemImage: copiedKind == .guide ? "checkmark" : "doc.on.doc"
                    )
                }
                .buttonStyle(MCPProminentButtonStyle())

                Spacer(minLength: 8)

                Button(L("关闭")) { dismiss() }
                    .buttonStyle(MCPProminentButtonStyle(neutral: true))
                    .keyboardShortcut(.cancelAction)
            }
            .controlSize(.small)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(.regularMaterial)
        }
        .frame(minWidth: 380, idealWidth: 620, minHeight: 390, idealHeight: 580)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.17), value: copiedKind)
        .onDisappear { resetFeedback?.cancel() }
    }

    private var configurationActions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("mcp.open.guide_steps"))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)

            ForEach(MCPProtocol.ConfigurationFormat.allCases, id: \.self) { format in
                VStack(alignment: .leading, spacing: 3) {
                    Button {
                        copyConfiguration(format)
                    } label: {
                        Label(L("mcp.open.copy_\(format.rawValue)"),
                              systemImage: copiedKind == .config(format) ? "checkmark" : "doc.on.doc")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .buttonStyle(MCPProminentButtonStyle(neutral: true))
                    .disabled(copyingConfiguration)
                    .accessibilityIdentifier("mcp-guide-copy-\(format.rawValue)")

                    Text(L("mcp.open.paste_\(format.rawValue)"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if copiedKind == .config(format) {
                        Label(L("mcp.open.copied"), systemImage: "checkmark.circle")
                            .font(.caption)
                            .accessibilityIdentifier("mcp-guide-copy-success")
                    }
                }
            }

            if let copyError {
                Label(copyError, systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .controlSize(.small)
    }

    private func copyConfiguration(_ format: MCPProtocol.ConfigurationFormat) {
        copyingConfiguration = true
        copiedKind = nil
        copyError = nil
        Task { @MainActor in
            defer { copyingConfiguration = false }
            do {
                let text = try await MCPService.shared.universalConfiguration(format: format)
                copy(text, kind: .config(format))
            } catch {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.applicationBundle]
                panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
                panel.message = L("mcp.open.select_app")
                guard await panel.begin() == .OK, let url = panel.url else { return }
                do {
                    let text = try await MCPService.shared.universalConfiguration(at: url, format: format)
                    copy(text, kind: .config(format))
                } catch {
                    copyError = L("mcp.open.stable_error")
                }
            }
        }
    }

    private func copy(_ value: String, kind: CopiedKind) {
        resetFeedback?.cancel()
        copiedKind = nil
        copyError = nil
        guard !value.isEmpty else { copyError = L("mcp.open.copy_error"); return }
        pasteboard.clearContents()
        guard pasteboard.setString(value, forType: .string) else {
            copyError = L("mcp.open.copy_error")
            return
        }
        copiedKind = kind
        resetFeedback = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            copiedKind = nil
        }
    }
}
#endif
