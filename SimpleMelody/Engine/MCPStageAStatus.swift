import Darwin
import Foundation
import MachO
import Security

// 本地 MCP 通信原语、对端签名校验与开放式客户端身份识别。
enum StageAError: Error {
    case usage, io, peer, invalidFrame, embeddedLocation, hostLocationMismatch, disconnected
    case codeSeal(OSStatus)
}


/// 常见已知 IDE / Agent 平台枚举（仅用于图标匹配与界面展示，绝不用于拦截任何客户端）。
enum MCPKnownPlatform: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case antigravity
    case vscodeCopilot = "vscode_copilot"
    case cursor
    case jetBrains = "jetbrains"
    case codex
    case dsh = "managed_dsh"
    case claude
    case windsurf
    case zed
    case trae

    var id: String { rawValue }

    var defaultDisplayName: String {
        switch self {
        case .antigravity: return "Antigravity"
        case .vscodeCopilot: return "VS Code / Copilot"
        case .cursor: return "Cursor"
        case .jetBrains: return "JetBrains"
        case .codex: return "Codex"
        case .dsh: return "DeepSeek Harness"
        case .claude: return "Claude"
        case .windsurf: return "Windsurf"
        case .zed: return "Zed"
        case .trae: return "Trae"
        }
    }

    var knownBundleIDs: [String] {
        switch self {
        case .antigravity: return ["com.google.antigravity"]
        case .vscodeCopilot: return ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders"]
        case .cursor: return ["com.todesktop.230313mzl4w4u92"]
        case .jetBrains: return [
            "com.jetbrains.intellij", "com.jetbrains.intellij.ce", "com.jetbrains.AppCode",
            "com.jetbrains.WebStorm", "com.jetbrains.pycharm", "com.jetbrains.pycharm.ce",
            "com.jetbrains.CLion", "com.jetbrains.rider", "com.jetbrains.goland",
            "com.jetbrains.PhpStorm", "com.google.android.studio"
        ]
        case .codex: return ["com.openai.codex"]
        case .dsh: return ["com.deepseek.dsh"]
        case .claude: return ["com.anthropic.claudefordesktop"]
        case .windsurf: return ["com.exafunction.windsurf", "com.codeium.windsurf"]
        case .zed: return ["dev.zed.Zed", "dev.zed.Zed-Preview"]
        case .trae: return ["com.trae.app", "com.bytedance.trae", "ai.trae.app"]
        }
    }

    var usualAppNames: [String] {
        switch self {
        case .antigravity: return ["Antigravity.app"]
        case .vscodeCopilot: return ["Visual Studio Code.app", "Visual Studio Code - Insiders.app"]
        case .cursor: return ["Cursor.app"]
        case .jetBrains: return [
            "IntelliJ IDEA.app", "IntelliJ IDEA CE.app", "PyCharm.app", "PyCharm CE.app",
            "WebStorm.app", "CLion.app", "GoLand.app", "Rider.app", "PhpStorm.app"
        ]
        case .codex: return ["Codex.app"]
        case .dsh: return ["DeepSeek Harness.app"]
        case .claude: return ["Claude.app"]
        case .windsurf: return ["Windsurf.app"]
        case .zed: return ["Zed.app", "Zed Preview.app"]
        case .trae: return ["Trae.app", "TRAE.app"]
        }
    }

    /// 按名称与 Bundle ID 匹配常见已知平台；未匹配返回 nil（绝不误归类自研/未知客户端）。
    static func match(name: String?, bundleID: String?) -> MCPKnownPlatform? {
        let lowerBundle = (bundleID ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !lowerBundle.isEmpty {
            if lowerBundle == "com.google.antigravity" || lowerBundle.contains("antigravity") { return .antigravity }
            if lowerBundle.hasPrefix("com.microsoft.vscode") { return .vscodeCopilot }
            if lowerBundle == "com.todesktop.230313mzl4w4u92" || lowerBundle.contains(".cursor") { return .cursor }
            if lowerBundle.hasPrefix("com.jetbrains.") || lowerBundle == "com.google.android.studio" { return .jetBrains }
            if lowerBundle == "com.openai.codex" || lowerBundle.contains(".codex") { return .codex }
            if lowerBundle == "com.deepseek.dsh" { return .dsh }
            if lowerBundle.contains("anthropic") && lowerBundle.contains("claude") { return .claude }
            if lowerBundle.contains("windsurf") || lowerBundle.contains("codeium") { return .windsurf }
            if lowerBundle.hasPrefix("dev.zed.") { return .zed }
            if lowerBundle.contains("trae") { return .trae }
        }

        let lowerName = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lowerName.isEmpty else { return nil }
        let tokens = Set(lowerName.split { !$0.isLetter && !$0.isNumber }.map(String.init))

        if lowerName.contains("antigravity") { return .antigravity }
        if lowerName.contains("visual studio code") || lowerName.contains("vs code")
            || lowerName.contains("vscode") || tokens.contains("copilot") {
            return .vscodeCopilot
        }
        if tokens.contains("cursor") || lowerName.hasPrefix("cursor") { return .cursor }
        if lowerName.contains("jetbrains") || lowerName.contains("intellij")
            || lowerName.contains("pycharm") || lowerName.contains("webstorm")
            || lowerName.contains("clion") || lowerName.contains("goland")
            || lowerName.contains("phpstorm") || tokens.contains("rider")
            || lowerName.contains("android studio") {
            return .jetBrains
        }
        if tokens.contains("codex") || lowerName.hasPrefix("codex") { return .codex }
        if lowerName == "managed_dsh" || lowerName.contains("deepseek harness")
            || tokens.contains("dsh") {
            return .dsh
        }
        if tokens.contains("claude") || lowerName.contains("claude") { return .claude }
        if lowerName.contains("windsurf") || lowerName.contains("codeium") { return .windsurf }
        if tokens.contains("zed") { return .zed }
        if tokens.contains("trae") { return .trae }
        return nil
    }
}

/// 开放式客户端身份：仅用于展示来源图标或纯文字名称徽标、活动记录归类与会话管理，绝不用于拦截。
struct MCPClientIdentity: Codable, Equatable, Hashable, Identifiable, Sendable {
    struct ParentProcessHint: Equatable, Sendable {
        let name: String?
        let bundleID: String?
    }

    static let defaultDisplayName = "MCP Client"

    let id: String
    let displayName: String
    let version: String?
    let platform: MCPKnownPlatform?
    let bundleID: String?

    var displayLabelWithVersion: String {
        guard let version, !version.isEmpty else { return displayName }
        return "\(displayName) \(version)"
    }

    static func sanitize(_ raw: String?, maxLength: Int = 60) -> String? {
        guard let raw else { return nil }
        let scalars = raw.unicodeScalars.prefix(maxLength * 4).filter {
            $0.properties.generalCategory != .format && !CharacterSet.controlCharacters.contains($0)
        }
        let cleaned = String(String.UnicodeScalarView(scalars))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        return String(cleaned.prefix(maxLength))
    }

    static func isGenericClientName(_ raw: String) -> Bool {
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let genericNames: Set<String> = [
            "", "mcp", "mcp-client", "mcp client", "mcp_client", "client", "unknown",
            "stdio", "stdio-client", "default", "node", "nodejs", "python", "python3",
            "sh", "zsh", "bash", "env", "ruby", "perl", "swift", "osascript", "electron"
        ]
        return genericNames.contains(normalized)
    }

    static func slug(from name: String) -> String {
        var result = ""
        var previousDash = false
        for scalar in name.lowercased().unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                result.unicodeScalars.append(scalar)
                previousDash = false
            } else if !previousDash && !result.isEmpty {
                result.append("-")
                previousDash = true
            }
        }
        while result.last == "-" { result.removeLast() }
        return result.isEmpty ? "client" : String(result.prefix(48))
    }

    /// 识别优先级：
    /// 1. 命令行 `--client <name>`
    /// 2. 标准 MCP `initialize.params.clientInfo`（`title` > `name`，记录 `version`）
    /// 3. 轻量父进程名 / `.app` Bundle ID 推断
    /// 4. 可读默认名 `MCP Client`
    static func resolve(
        cliClient: String?,
        clientInfo: [String: Any]?,
        parentProcess: ParentProcessHint? = nil
    ) -> MCPClientIdentity {
        let cliName = sanitize(cliClient)
        let infoTitle = sanitize(clientInfo?["title"] as? String)
        let infoName = sanitize(clientInfo?["name"] as? String)
        let infoVersion = sanitize(clientInfo?["version"] as? String, maxLength: 32)
        let parentName = sanitize(parentProcess?.name)
        let parentBundleID = sanitize(parentProcess?.bundleID, maxLength: 120)
        // 步骤 1：命令行显式指定 --client
        var chosenName: String? = cliName

        // 步骤 2：initialize.params.clientInfo（title > name）
        if chosenName == nil {
            if let infoTitle, !isGenericClientName(infoTitle) {
                chosenName = infoTitle
            } else if let infoName, !isGenericClientName(infoName) {
                chosenName = infoName
            }
        }

        // 步骤 3：轻量父进程推断
        if chosenName == nil {
            if let parentName, !isGenericClientName(parentName) {
                chosenName = parentName
            } else if let parentPlatform = MCPKnownPlatform.match(name: nil, bundleID: parentBundleID) {
                chosenName = parentPlatform.defaultDisplayName
            }
        }

        // 步骤 4：可读默认名
        let finalDisplayName = chosenName ?? defaultDisplayName

        // 匹配已知平台（优先按已选定名称匹配；若显式传入了未知自定义名，则不强行套用父进程平台）
        let matchedByName = MCPKnownPlatform.match(name: finalDisplayName, bundleID: nil)
        let matchedByParent = MCPKnownPlatform.match(name: parentName, bundleID: parentBundleID)
        let platform: MCPKnownPlatform?
        let effectiveBundleID: String?
        if let matchedByName {
            platform = matchedByName
            effectiveBundleID = (matchedByParent == matchedByName) ? parentBundleID : nil
        } else if cliName != nil || (chosenName != nil && chosenName != parentName) {
            // 客户端显式自报了非已知平台名称（如 CustomIDE/1.0），保留为未知客户端以显示纯文字徽标
            platform = nil
            effectiveBundleID = nil
        } else {
            platform = matchedByParent
            effectiveBundleID = parentBundleID
        }

        let stableID: String
        if let platform {
            stableID = platform.rawValue
        } else if finalDisplayName == defaultDisplayName {
            stableID = "mcp_client"
        } else {
            stableID = "custom:" + slug(from: finalDisplayName)
        }

        return MCPClientIdentity(
            id: stableID,
            displayName: finalDisplayName,
            version: infoVersion,
            platform: platform,
            bundleID: effectiveBundleID
        )
    }

    /// 兼容历史 source rawValue（如 "codex"、"managed_dsh"、"antigravity" 或自定义客户端 ID）。
    static func fromLegacySource(_ raw: String) -> MCPClientIdentity {
        let cleaned = sanitize(raw) ?? defaultDisplayName
        if cleaned == "jetbrains_ai" {
            return MCPClientIdentity(
                id: MCPKnownPlatform.jetBrains.rawValue,
                displayName: MCPKnownPlatform.jetBrains.defaultDisplayName,
                version: nil,
                platform: .jetBrains,
                bundleID: nil
            )
        }
        if let known = MCPKnownPlatform(rawValue: cleaned) ?? MCPKnownPlatform.match(name: cleaned, bundleID: nil) {
            return MCPClientIdentity(
                id: known.rawValue,
                displayName: known.defaultDisplayName,
                version: nil,
                platform: known,
                bundleID: nil
            )
        }
        if cleaned.hasPrefix("custom:") {
            let name = String(cleaned.dropFirst("custom:".count))
            return MCPClientIdentity(
                id: cleaned,
                displayName: name.isEmpty ? defaultDisplayName : name,
                version: nil,
                platform: nil,
                bundleID: nil
            )
        }
        return MCPClientIdentity(
            id: cleaned == defaultDisplayName ? "mcp_client" : "custom:" + slug(from: cleaned),
            displayName: cleaned,
            version: nil,
            platform: nil,
            bundleID: nil
        )
    }

    var dictionary: [String: Any] {
        var payload: [String: Any] = [
            "id": id,
            "displayName": displayName
        ]
        if let version { payload["version"] = version }
        if let platform { payload["platform"] = platform.rawValue }
        if let bundleID { payload["bundleID"] = bundleID }
        return payload
    }

    init?(dictionary: [String: Any]) {
        guard let rawDisplayName = Self.sanitize(dictionary["displayName"] as? String) else {
            return nil
        }
        let rawVersion = Self.sanitize(dictionary["version"] as? String, maxLength: 32)
        let rawBundleID = Self.sanitize(dictionary["bundleID"] as? String, maxLength: 120)
        let rawPlatform = (dictionary["platform"] as? String).flatMap(MCPKnownPlatform.init(rawValue:))
            ?? MCPKnownPlatform.match(name: rawDisplayName, bundleID: rawBundleID)
        let rawID = Self.sanitize(dictionary["id"] as? String, maxLength: 80)
            ?? rawPlatform?.rawValue
            ?? (rawDisplayName == Self.defaultDisplayName ? "mcp_client" : "custom:" + Self.slug(from: rawDisplayName))
        self.init(
            id: rawID,
            displayName: rawDisplayName,
            version: rawVersion,
            platform: rawPlatform,
            bundleID: rawBundleID
        )
    }

    init(
        id: String,
        displayName: String,
        version: String? = nil,
        platform: MCPKnownPlatform? = nil,
        bundleID: String? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.version = version
        self.platform = platform
        self.bundleID = bundleID
    }

    /// 轻量探测父进程及最多 4 层祖先进程，提取可读客户端名或宿主 `.app` Bundle ID（绝不阻塞或拒绝连接）。
    static func observeParentProcess(startingAt initialPID: pid_t = getppid()) -> ParentProcessHint? {
        var pid = initialPID
        var visited = Set<pid_t>()
        var fallbackName: String?

        for _ in 0..<4 {
            guard pid > 1, visited.insert(pid).inserted else { break }
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { break }

            if let path = processExecutablePath(pid) {
                if let appBundle = enclosingAppBundle(forExecutablePath: path) {
                    let bundle = Bundle(url: appBundle)
                    let bundleID = bundle?.bundleIdentifier
                    let appName = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                        ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
                        ?? appBundle.deletingPathExtension().lastPathComponent
                    return ParentProcessHint(
                        name: sanitize(appName),
                        bundleID: sanitize(bundleID, maxLength: 120)
                    )
                }

                let execName = URL(fileURLWithPath: path).lastPathComponent
                if let known = MCPKnownPlatform.match(name: execName, bundleID: nil) {
                    return ParentProcessHint(
                        name: known.defaultDisplayName,
                        bundleID: nil
                    )
                }
                if fallbackName == nil, let cleaned = sanitize(execName), !isGenericClientName(cleaned) {
                    fallbackName = cleaned
                }
            }

            let parent = pid_t(info.pbi_ppid)
            if parent == pid || parent <= 1 { break }
            pid = parent
        }

        return fallbackName.map { ParentProcessHint(name: $0, bundleID: nil) }
    }

    private static func enclosingAppBundle(forExecutablePath path: String) -> URL? {
        var current = URL(fileURLWithPath: path).standardizedFileURL
        while current.path != "/" && !current.path.isEmpty {
            if current.pathExtension == "app" {
                return current
            }
            let parent = current.deletingLastPathComponent()
            if parent == current { break }
            current = parent
        }
        return nil
    }
}

func processExecutablePath(_ pid: pid_t) -> String? {
    var path = [CChar](repeating: 0, count: Int(MAXPATHLEN * 4))
    let count = UInt32(path.count)
    guard proc_pidpath(pid, &path, count) > 0 else { return nil }
    return String(cString: path)
}

/// 纯 Darwin 检查同用户下目标 SimpleMelody.app 主进程是否在运行（用于区分 mcp_disabled 与 app_not_running）。
func isMainApplicationRunning(appURL: URL) -> Bool {
    let resolvedApp = appURL.resolvingSymlinksInPath()
    let macosPrefix = resolvedApp.appendingPathComponent("Contents/MacOS/").path
    let expectedBundleID = Bundle(url: resolvedApp)?.bundleIdentifier
    let selfPID = getpid()
    let uid = geteuid()

    let estimatedCount = proc_listallpids(nil, 0)
    guard estimatedCount > 0 else { return false }
    let capacity = Int(estimatedCount) + 64
    var pids = [pid_t](repeating: 0, count: capacity)
    let actualCount = pids.withUnsafeMutableBytes { buffer in
        proc_listallpids(buffer.baseAddress, Int32(buffer.count))
    }
    guard actualCount > 0 else { return false }
    let count = Int(actualCount)

    for pid in pids.prefix(count) where pid > 0 && pid != selfPID {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
              info.pbi_uid == uid,
              let path = processExecutablePath(pid) else { continue }
        let normalized = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        if normalized.hasPrefix(macosPrefix) {
            return true
        }
        if let expectedBundleID, normalized.contains(".app/Contents/MacOS/") {
            let candidateApp = URL(fileURLWithPath: normalized)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
            if Bundle(url: candidateApp)?.bundleIdentifier == expectedBundleID {
                return true
            }
        }
    }
    return false
}

func unixAddress<T>(_ path: String, _ action: (UnsafePointer<sockaddr>, socklen_t) -> T) throws -> T {
    var address = sockaddr_un()
    guard path.utf8.count < MemoryLayout.size(ofValue: address.sun_path) else { throw StageAError.usage }
    address.sun_family = sa_family_t(AF_UNIX)
    address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    let length = socklen_t(address.sun_len)
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
    return withUnsafePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { action($0, length) }
    }
}

func socketDescriptor() throws -> Int32 {
    let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
    guard descriptor >= 0 else { throw StageAError.io }
    return descriptor
}

func prepareSocket(_ descriptor: Int32) throws {
    var flag: Int32 = 1
    var timeout = timeval(tv_sec: 5, tv_usec: 0)
    guard setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &flag, socklen_t(MemoryLayout<Int32>.size)) == 0,
          setsockopt(descriptor, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size)) == 0 else {
        throw StageAError.io
    }
}

func setReceiveTimeout(_ descriptor: Int32, seconds: Int) throws {
    var timeout = timeval(tv_sec: seconds, tv_usec: 0)
    guard setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size)) == 0 else {
        throw StageAError.io
    }
}

func exactRequirement(for url: URL) throws -> SecRequirement {
    var code: SecStaticCode?
    guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code else {
        throw StageAError.peer
    }
    let flags = SecCSFlags(rawValue: UInt32(kSecCSStrictValidate | kSecCSCheckAllArchitectures))
    let validity = SecStaticCodeCheckValidity(code, flags, nil)
    guard validity == errSecSuccess else { throw StageAError.codeSeal(validity) }

    var seals: Set<String> = []
    for architecture in [CPU_TYPE_ARM64, CPU_TYPE_X86_64] {
        let attributes = [kSecCodeAttributeArchitecture as String: architecture] as CFDictionary
        var slice: SecStaticCode?
        guard SecStaticCodeCreateWithPathAndAttributes(url as CFURL, [], attributes, &slice) == errSecSuccess,
              let slice else { continue }
        var information: CFDictionary?
        guard SecCodeCopySigningInformation(slice, [], &information) == errSecSuccess,
              let seal = (information as? [String: Any])?[kSecCodeInfoUnique as String] as? Data else {
            throw StageAError.peer
        }
        seals.insert(seal.map { String(format: "%02x", $0) }.joined())
    }
    var rule: SecRequirement?
    let expression = seals.sorted().map { "cdhash H\"\($0)\"" }.joined(separator: " or ")
    guard !expression.isEmpty,
          SecRequirementCreateWithString(expression as CFString, [], &rule) == errSecSuccess,
          let rule else { throw StageAError.peer }
    return rule
}

func embeddedApplication(bridgeName: String = "phase-a-bridge") throws -> URL {
    var size: UInt32 = 0
    _ = _NSGetExecutablePath(nil, &size)
    var path = [CChar](repeating: 0, count: Int(size))
    guard size > 0, _NSGetExecutablePath(&path, &size) == 0 else { throw StageAError.embeddedLocation }
    let binary = URL(fileURLWithPath: String(cString: path)).resolvingSymlinksInPath()
    let helpers = binary.deletingLastPathComponent()
    let contents = helpers.deletingLastPathComponent()
    let app = contents.deletingLastPathComponent()
    guard binary.lastPathComponent == bridgeName, helpers.lastPathComponent == "Helpers",
          contents.lastPathComponent == "Contents", app.pathExtension == "app" else { throw StageAError.embeddedLocation }
    return app
}

func verifyPeer(_ descriptor: Int32, rule: SecRequirement) throws {
    var user: uid_t = 0
    var group: gid_t = 0
    var audit = audit_token_t()
    var length = socklen_t(MemoryLayout<audit_token_t>.size)
    guard getpeereid(descriptor, &user, &group) == 0, user == geteuid(),
          getsockopt(descriptor, SOL_LOCAL, LOCAL_PEERTOKEN, &audit, &length) == 0,
          length == MemoryLayout<audit_token_t>.size else { throw StageAError.peer }
    let attributes = [kSecGuestAttributeAudit as String: withUnsafeBytes(of: audit) { Data($0) }] as CFDictionary
    var code: SecCode?
    guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess, let code,
          SecCodeCheckValidity(code, [], rule) == errSecSuccess else { throw StageAError.peer }
}

func encodedLine(_ object: [String: Any]) throws -> Data {
    var data = try JSONSerialization.data(withJSONObject: object)
    data.append(10)
    return data
}

func sendPacket(_ object: [String: Any], _ descriptor: Int32) throws {
    try sendEncodedLine(encodedLine(object), descriptor)
}

func sendEncodedLine(_ data: Data, _ descriptor: Int32) throws {
    try data.withUnsafeBytes { buffer in
        var written = 0
        while written < buffer.count {
            let size = write(descriptor, buffer.baseAddress!.advanced(by: written), buffer.count - written)
            guard size > 0 else { throw StageAError.io }
            written += size
        }
    }
}
