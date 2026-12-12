import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class MCPPlatformIconProvider {
    static let shared = MCPPlatformIconProvider()

    private enum CachedIcon { case image(NSImage), unavailable }
    private var cache: [MCPKnownPlatform: CachedIcon] = [:]
    private let bundle: Bundle
    private lazy var genericAppFingerprint = Self.rasterFingerprint(of: NSWorkspace.shared.icon(for: .applicationBundle))

    init(bundle: Bundle = .main) { self.bundle = bundle }

    static func fallbackAssetName(for platform: MCPKnownPlatform) -> String? {
        switch platform {
        case .antigravity: return "mcp_platform_antigravity"
        case .vscodeCopilot: return "mcp_platform_vscode_copilot"
        case .cursor: return "mcp_platform_cursor"
        case .jetBrains: return "mcp_platform_jetbrains"
        case .codex: return "mcp_platform_codex"
        case .dsh: return "mcp_platform_dsh"
        case .claude, .windsurf, .zed, .trae: return nil
        }
    }

    func icon(for client: MCPClientIdentity) -> NSImage? {
        guard let platform = client.platform else { return nil }
        if let cached = cache[platform] {
            if case .image(let image) = cached { return image }
            return nil
        }
        let image = nativeIcon(for: platform) ?? Self.fallbackAssetName(for: platform).flatMap { name in
            bundle.image(forResource: NSImage.Name(name)) ?? NSImage(named: NSImage.Name(name))
        }
        cache[platform] = image.map(CachedIcon.image) ?? .unavailable
        return image
    }

    private func nativeIcon(for platform: MCPKnownPlatform) -> NSImage? {
        let appNames = platform.usualAppNames
        let directories = ["/Applications", (NSHomeDirectoryForUser(NSUserName()) ?? NSHomeDirectory()) + "/Applications"]
        let installed = platform.knownBundleIDs.flatMap { NSWorkspace.shared.urlsForApplications(withBundleIdentifier: $0) }
        let conventional = directories.flatMap { directory in
            appNames.map { URL(fileURLWithPath: directory).appendingPathComponent($0) }
        }
        for url in installed + conventional {
            guard let bundleID = Bundle(url: url)?.bundleIdentifier,
                  MCPKnownPlatform.match(name: nil, bundleID: bundleID) == platform else { continue }
            let candidate = NSWorkspace.shared.icon(forFile: url.path)
            if candidate.isValid, !isGenericApplicationIcon(candidate) { return candidate }
        }
        return nil
    }

    /// 将候选图标与系统通用应用图标缩放到 16×16 RGBA 比对，防止退化占位图遮盖辨识度。
    private func isGenericApplicationIcon(_ image: NSImage) -> Bool {
        guard let generic = genericAppFingerprint,
              let candidate = Self.rasterFingerprint(of: image) else {
            return false
        }
        return generic == candidate
    }

    private static func rasterFingerprint(of image: NSImage) -> Data? {
        let side = 16
        let bytesPerRow = side * 4
        var buffer = Data(count: side * bytesPerRow)
        let rendered = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress,
                  let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(
                      data: base,
                      width: side,
                      height: side,
                      bitsPerComponent: 8,
                      bytesPerRow: bytesPerRow,
                      space: colorSpace,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else {
                return false
            }
            var rect = CGRect(x: 0, y: 0, width: side, height: side)
            guard let cgImage = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else {
                return false
            }
            context.clear(CGRect(x: 0, y: 0, width: side, height: side))
            context.interpolationQuality = .medium
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return rendered ? buffer : nil
    }
}

/// 为无对应平台 Logo 的未知/自研 IDE 生成克制的纯文字首字微标（绝不塞假图标）。
enum MCPClientTextBadge {
    static func abbreviatedText(for displayName: String) -> String {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "MC" }

        // 非 ASCII 字符（如中文/日文/韩文）直接取首字，清晰不挤
        if let firstScalar = trimmed.unicodeScalars.first, !firstScalar.isASCII {
            return String(trimmed.prefix(1))
        }

        let words = trimmed.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        if words.count >= 2 {
            let initials = words.prefix(2).compactMap { $0.first.map(String.init) }.joined()
            if !initials.isEmpty { return initials.uppercased() }
        }

        // 支持驼峰命名提取首字，例如 IndieEditor -> IE、CustomIDE -> CI
        if let word = words.first {
            let chars = Array(word)
            if chars.count >= 2 {
                var capitals: [Character] = [chars[0]]
                for index in 1..<chars.count {
                    if chars[index].isUppercase && !chars[index - 1].isUppercase {
                        capitals.append(chars[index])
                        break
                    }
                }
                if capitals.count == 2 {
                    return String(capitals).uppercased()
                }
                return String(chars.prefix(2)).uppercased()
            }
            return word.uppercased()
        }

        return String(trimmed.prefix(2)).uppercased()
    }

    static func formattedVersion(_ version: String?) -> String? {
        guard let raw = version?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if raw.lowercased().hasPrefix("v") {
            return raw
        }
        return "v\(raw)"
    }
}

/// 客户端连接状态指示样式。
enum MCPClientSubtitleStyle: Equatable {
    case connected(String)
    case offline(String)
    case plain(String)

    var text: String {
        switch self {
        case .connected(let text), .offline(let text), .plain(let text):
            return text
        }
    }
}

/// 统一客户端标识视图：已知平台显示原生/矢量图标，未知 IDE 显示精致纯文字徽标，左侧严格对齐。
struct MCPClientLabel: View {
    let client: MCPClientIdentity
    let subtitle: MCPClientSubtitleStyle
    @Environment(\.colorScheme) private var colorScheme

    init(client: MCPClientIdentity, detail: String) {
        self.client = client
        self.subtitle = .plain(detail)
    }

    init(client: MCPClientIdentity, subtitle: MCPClientSubtitleStyle) {
        self.client = client
        self.subtitle = subtitle
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            leadingBadge

            VStack(alignment: .leading, spacing: 2.5) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(verbatim: client.displayName)
                        .appFont(13, weight: .semibold)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if let versionBadge = MCPClientTextBadge.formattedVersion(client.version) {
                        Text(verbatim: versionBadge)
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.06))
                            )
                            .fixedSize()
                    }
                }

                subtitleRow
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(client.displayLabelWithVersion)，\(subtitle.text)")
    }

    @ViewBuilder
    private var leadingBadge: some View {
        if let icon = MCPPlatformIconProvider.shared.icon(for: client) {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: 24, height: 24)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)
        } else {
            // 无对应 Logo 的自研/未知客户端：采用精致纯文字首字微标，不硬塞假图标，同时保持与图标行左边缘完全对齐。
            Text(verbatim: MCPClientTextBadge.abbreviatedText(for: client.displayName))
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.055))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.15 : 0.11), lineWidth: 0.75)
                )
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var subtitleRow: some View {
        switch subtitle {
        case .connected(let text):
            HStack(spacing: 5) {
                Circle()
                    .fill(Color.green)
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)
                Text(verbatim: text)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .offline(let text):
            HStack(spacing: 5) {
                Circle()
                    .fill(Color.secondary.opacity(0.45))
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)
                Text(verbatim: text)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .plain(let text):
            Text(verbatim: text)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
