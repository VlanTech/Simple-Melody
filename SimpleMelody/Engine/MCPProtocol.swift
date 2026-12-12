import Darwin
import Foundation
import Security

enum MCPProtocol {
    static let version = "2025-11-25"
    static let bridgeName = "simplemelody-mcp"
    static let socketName = "sm-mcp.sock"
    static let homepageURL = "https://github.com/VlanTech/Simple-Melody"
    static let connectDocFilename = "MCP_CONNECT.md"
    static let workflowDocFilename = "HarnessWorkflow.md"
    static let connectResourceURI = "simplemelody://docs/connect"
    static let workflowResourceURI = "simplemelody://docs/workflow"
    static let requestLimit = 65_536
    static let responseLimit = 512 * 1024

    static let initializeInstructions = """
    Simple Melody exposes an open local MCP stdio server. No per-client pairing is required; once the user enables the single MCP switch in Simple Melody Settings -> MCP Access Management, any MCP client can connect directly. Read resource simplemelody://docs/connect for setup and security boundaries, or call workflow_get / read simplemelody://docs/workflow for library and write-round rules. Permissions are configured centrally by the user in Simple Melody and take effect immediately. IDE clients never have access to read, list, or modify API keys, LLM provider settings, or Keychain credentials.
    """

    enum Tool: String, CaseIterable {
        case workflow = "workflow_get"
        case folders = "library_folders"
        case begin = "work_begin"
        case finish = "work_finish"
        case cancel = "work_cancel"
        case createSong = "song_create"
        case editSong = "song_edit"
        case organize = "library_organize"
        case status = "connection_status"
        case list = "library_list"
        case song = "song_get"
        case trash = "song_trash_request"
        case deleteSections = "song_sections_delete_request"
        case deleteAnnotations = "song_annotations_delete_request"
        case deleteIdeas = "song_ideas_delete_request"
        case deleteFolders = "folder_delete_request"
        case rollback = "work_rollback_request"
        case approval = "request_status"
        case changeSettings = "settings_change_request"

        var definition: [String: Any] {
            let string = ["type": "string"]
            let uuid = ["type": "string", "format": "uuid"]
            let limit: [String: Any] = ["type": "integer", "minimum": 1, "maximum": 25]
            let properties: [String: Any]
            let description: String
            let work = ["workID": uuid]
            let change: [String: Any] = ["workID": uuid, "mutationID": uuid]
            let required: [String]
            switch self {
            case .workflow:
                description = "Read the SimpleMelody Harness guide first (also available at simplemelody://docs/workflow). Publicly readable even when MCP is disabled."
                properties = [:]
                required = []
            case .folders:
                description = "List visible active folders (including empty folders) within the unified library scope. For non-recursive folder scopes, revisions reflect only visible items and never unshared descendants. Reuse the same limit with cursor; restart from page 1 on cursor_changed. Pass workID to inspect the active round draft."
                properties = ["offset": ["type": "integer", "minimum": 0], "limit": limit, "cursor": string, "workID": uuid]
                required = []
            case .begin:
                description = "Begin one exclusive write round. Declare creation for new or rewritten lyrics. See workflow_get."
                properties = [
                    "intent": ["type": "string", "enum": ["edit"]], "clientTurnID": uuid,
                    "creation": [
                        "type": "object", "additionalProperties": false, "required": ["instructionLanguage", "lyricsLanguage"],
                        "properties": [
                            "instructionLanguage": string, "lyricsLanguage": string, "translationLanguage": string,
                            "delivery": ["type": "string", "enum": ["complete", "lyrics_only"]],
                            "includeTranslation": ["type": "boolean"], "includeNotes": ["type": "boolean"],
                            "includeReadings": ["type": "boolean"]
                        ] as [String: Any]
                    ] as [String: Any]
                ]
                required = ["intent", "clientTurnID"]
            case .finish, .cancel:
                description = self == .finish ? "Validate and atomically save the round. If needs_revision, fix the listed draft fields within the same round." : "Discard the round's draft and unlock SimpleMelody."
                properties = work
                required = ["workID"]
            case .createSong:
                description = "Stage a new song or a copy of a visible song. Omit folderID only for library root. See workflow_get."
                properties = change.merging(["title": string, "folderID": uuid, "copySongID": uuid,
                    "languages": ["type": "array", "items": string], "artist": string, "album": string],
                    uniquingKeysWith: { first, _ in first })
                required = ["workID", "mutationID", "title"]
            case .editSong:
                description = "Stage metadata, lyric sections, translations, notes, readings, or ideas using typed operations. See workflow_get."
                properties = change.merging(["songID": uuid, "expectedRevision": string,
                    "operations": ["type": "array", "items": ["type": "object"]]],
                    uniquingKeysWith: { first, _ in first })
                required = ["workID", "mutationID", "songID", "expectedRevision", "operations"]
            case .organize:
                description = "Stage a folder creation or song move/reorder. An omitted folderID means library root. See workflow_get."
                properties = change.merging([
                    "action": ["type": "string", "enum": ["create_folder", "move_song"]],
                    "folderID": uuid, "name": string, "songID": uuid, "beforeID": uuid, "expectedRevision": string
                ], uniquingKeysWith: { first, _ in first })
                required = ["workID", "mutationID", "action"]
            case .trash:
                description = "Request local approval to move explicitly versioned songs to Trash. Approval stages the change. Finish the work round to commit."
                let target: [String: Any] = ["type": "object", "properties": ["songID": uuid, "expectedRevision": string],
                                             "required": ["songID", "expectedRevision"], "additionalProperties": false]
                properties = change.merging([
                    "targets": ["type": "array", "items": target, "minItems": 1, "maxItems": 10],
                    "reason": string
                ], uniquingKeysWith: { first, _ in first })
                required = ["workID", "mutationID", "targets"]
            case .deleteSections:
                description = "Remove lyric sections as one batch. Provide sectionIDs or clear=true per versioned song. The whole batch waits for local approval unless automatic deletion is enabled in SimpleMelody's unified MCP policy. Poll request_status when pending; finish the work round to save."
                let target: [String: Any] = [
                    "type": "object", "properties": [
                        "songID": uuid, "expectedRevision": string,
                        "sectionIDs": ["type": "array", "items": uuid, "minItems": 1, "maxItems": 200, "uniqueItems": true],
                        "clear": ["const": true]
                    ] as [String: Any], "required": ["songID", "expectedRevision"], "additionalProperties": false,
                    "oneOf": [["required": ["sectionIDs"]], ["required": ["clear"]]]
                ]
                properties = change.merging(["targets": ["type": "array", "items": target, "minItems": 1, "maxItems": 10],
                                             "reason": string], uniquingKeysWith: { first, _ in first })
                required = ["workID", "mutationID", "targets"]
            case .deleteAnnotations:
                description = "Request local approval to remove specific pronunciation annotations by stable ID within an active write round. Ordinary song_edit cannot silently drop existing annotations; update or relocate readings in song_edit, or request removal here first. Poll request_status when pending; finish the work round to commit."
                let target: [String: Any] = [
                    "type": "object", "properties": [
                        "songID": uuid, "expectedRevision": string, "sectionID": uuid,
                        "annotationIDs": ["type": "array", "items": uuid, "minItems": 1, "maxItems": 200, "uniqueItems": true]
                    ] as [String: Any],
                    "required": ["songID", "expectedRevision", "sectionID", "annotationIDs"],
                    "additionalProperties": false
                ]
                properties = change.merging(["targets": ["type": "array", "items": target, "minItems": 1, "maxItems": 10],
                                             "reason": string], uniquingKeysWith: { first, _ in first })
                required = ["workID", "mutationID", "targets"]
            case .deleteIdeas:
                description = "Request local approval to remove specific song ideas by stable ID within an active write round. Requires local confirmation. Poll request_status when pending; finish the work round to commit."
                let target: [String: Any] = [
                    "type": "object", "properties": [
                        "songID": uuid, "expectedRevision": string,
                        "ideaIDs": ["type": "array", "items": uuid, "minItems": 1, "maxItems": 200, "uniqueItems": true]
                    ] as [String: Any],
                    "required": ["songID", "expectedRevision", "ideaIDs"],
                    "additionalProperties": false
                ]
                properties = change.merging(["targets": ["type": "array", "items": target, "minItems": 1, "maxItems": 10],
                                             "reason": string], uniquingKeysWith: { first, _ in first })
                required = ["workID", "mutationID", "targets"]
            case .deleteFolders:
                description = "Request local approval to delete visible regular folders within an active write round. mode=disband removes only the folder and moves its direct subfolders and songs to its parent; mode=trash_contents removes the entire folder subtree and moves all contained songs to Trash. Every folder, parent destination, and contained item in the full real subtree must be within scope and unchanged until commit. Never affects system Trash. Poll request_status; finish the work round to commit."
                let target: [String: Any] = [
                    "type": "object", "properties": [
                        "folderID": uuid, "expectedRevision": string
                    ] as [String: Any],
                    "required": ["folderID", "expectedRevision"],
                    "additionalProperties": false
                ]
                properties = change.merging([
                    "mode": ["type": "string", "enum": ["disband", "trash_contents"]],
                    "targets": ["type": "array", "items": target, "minItems": 1, "maxItems": 10],
                    "reason": string
                ], uniquingKeysWith: { first, _ in first })
                required = ["workID", "mutationID", "mode", "targets"]
            case .rollback:
                description = "Ask the owner in SimpleMelody to roll back a completed round created by your client."
                properties = ["workID": uuid, "reason": string]
                required = ["workID"]
            case .approval:
                description = "Check the decision on a local approval request from this connection."
                properties = ["requestID": uuid]
                required = ["requestID"]
            case .changeSettings:
                description = "When enabled in SimpleMelody's unified MCP policy, request one local approval to change theme (system/light/dark), fontScale (whole percent from 85 to 135, in steps of five), or language (system/zh-Hans/zh-Hant/en/ja/ko/es). API keys and LLM settings are never accessible. Use a fresh mutationID for each new intent. Poll request_status and report a change only when applied. Runs outside library write rounds."
                properties = [
                    "mutationID": uuid, "key": ["enum": ["theme", "fontScale", "language"], "type": "string"],
                    "value": ["oneOf": [
                        ["enum": ["system", "light", "dark", "zh-Hans", "zh-Hant", "en", "ja", "ko", "es"], "type": "string"],
                        ["type": "integer", "minimum": 85, "maximum": 135, "multipleOf": 5]
                    ] as [[String: Any]]], "reason": string
                ]
                required = ["mutationID", "key", "value"]
            case .status:
                required = []
                description = "Check the current MCP connection state, identified client label, and active unified permission policy configured in SimpleMelody."
                properties = [:]
            case .list:
                required = []
                description = "List visible active songs by default. Only when the user explicitly asks to check the Trash and Trash read-only access is enabled, use scope=trash for a brief title search. Reuse the same scope, filters and limit with a cursor."
                properties = ["query": string, "folderID": uuid, "limit": limit, "cursor": string,
                              "scope": ["type": "string", "enum": ["active", "trash"]]]
            case .song:
                required = ["songID"]
                description = "Read one visible active song by default. Only when explicitly requested and Trash read-only access is enabled, use scope=trash to read a trashed song found through library_list. Trash is always read-only, never includes a write revision, and cannot be combined with workID. Use sectionID, ideaID or paging for details."
                properties = [
                    "songID": uuid, "sectionID": uuid, "ideaID": uuid, "workID": uuid,
                    "scope": ["type": "string", "enum": ["active", "trash"]],
                    "part": ["type": "string", "enum": ["song", "sections", "ideas"]],
                    "offset": ["type": "integer", "minimum": 0], "limit": limit
                ]
            }
            return [
                "name": rawValue, "description": description,
                "inputSchema": [
                    "type": "object", "properties": properties,
                    "required": required, "additionalProperties": false
                ]
            ]
        }
    }

    static func status(_ result: String) -> [String: Any] {
        ["result": result]
    }

    static func socketPath(bundleID: String) throws -> String {
        guard bundleID.range(of: #"^[A-Za-z0-9.-]+$"#, options: .regularExpression) != nil,
              let user = getpwuid(geteuid()), let home = user.pointee.pw_dir else {
            throw StageAError.embeddedLocation
        }
        return URL(fileURLWithPath: String(cString: home))
            .appendingPathComponent("Library/Containers/\(bundleID)/Data/tmp/\(socketName)").path
    }

    static func bridgeURL(in app: URL) -> URL {
        app.appendingPathComponent("Contents/Helpers/" + bridgeName)
    }

    static func connectDocURL(in app: URL) -> URL {
        app.appendingPathComponent("Contents/Resources/" + connectDocFilename)
    }

    static func workflowDocURL(in app: URL) -> URL {
        app.appendingPathComponent("Contents/Resources/" + workflowDocFilename)
    }

    static func shellArgument(_ argument: String) -> String {
        "'" + argument.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    enum ConfigurationFormat: String, CaseIterable {
        case common, copilot, vscodeEditor
    }

    static func universalConfigSnippet(bridgePath: String, clientName: String? = nil) -> String {
        configurationSnippet(bridgePath: bridgePath, format: .common, clientName: clientName)
    }

    static func configurationSnippet(bridgePath: String, format: ConfigurationFormat, clientName: String? = nil) -> String {
        var args = ["serve"]
        if let cleaned = MCPClientIdentity.sanitize(clientName) {
            args.append(contentsOf: ["--client", cleaned])
        }
        var entry: [String: Any] = ["command": bridgePath, "args": args]
        if format != .common { entry["type"] = "stdio" }
        if format == .copilot { entry["tools"] = ["*"] }
        let key = format == .vscodeEditor ? "servers" : "mcpServers"
        let payload = [key: ["simplemelody": entry]]
        guard let data = try? JSONSerialization.data(
            withJSONObject: payload,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        ) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    static func appVersion(in app: URL) -> (shortVersion: String, build: String) {
        let bundle = Bundle(url: app)
        let short = (bundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.8.6"
        let build = (bundle?.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "2"
        return (short, build)
    }

    static func readConnectGuide(in app: URL) -> String {
        let url = connectDocURL(in: app)
        if let content = try? String(contentsOf: url, encoding: .utf8), !content.isEmpty {
            return content
        }
        let bridgePath = bridgeURL(in: app).path
        return """
        # Simple Melody MCP 公开接入指南

        - 项目主页：\(homepageURL)
        - 协议：MCP \(version) (stdio)
        - 桥接程序：\(bridgePath)

        在任意支持 MCP 的 IDE 中配置：

        ```json
        \(universalConfigSnippet(bridgePath: bridgePath))
        ```

        在 Simple Melody「设置 → MCP 接入管理」打开「启用 MCP」总开关即可直接连通，无需配对。IDE 绝对无权访问或修改 API Key 与大模型配置。
        """
    }

    static func readWorkflowGuide(in app: URL) -> String? {
        let url = workflowDocURL(in: app)
        if let content = try? String(contentsOf: url, encoding: .utf8), !content.isEmpty {
            return content
        }
        return nil
    }

    static func guideMetadata(for app: URL) -> [String: Any] {
        let versionInfo = appVersion(in: app)
        let bridgePath = bridgeURL(in: app).path
        let docPath = connectDocURL(in: app).path
        let workflowPath = workflowDocURL(in: app).path
        return [
            "appName": "Simple Melody",
            "version": versionInfo.shortVersion,
            "build": versionInfo.build,
            "homepage": homepageURL,
            "bridgePath": bridgePath,
            "docPath": docPath,
            "workflowDocPath": workflowPath,
            "protocolVersion": version,
            "transport": "stdio",
            "command": bridgePath,
            "args": ["serve"],
            "capabilities": [
                "tools": true,
                "resources": true
            ],
            "resources": [
                ["uri": connectResourceURI, "mimeType": "text/markdown"],
                ["uri": workflowResourceURI, "mimeType": "text/markdown"]
            ],
            "securityPolicy": [
                "singleMasterToggle": true,
                "pairingRequired": false,
                "signatureWhitelistRequired": false,
                "unifiedPermissions": true,
                "apiKeysAccessible": false,
                "llmSettingsAccessible": false,
                "trashReadOnly": true,
                "localApprovalForSensitiveActions": true
            ]
        ]
    }

    static func publicResourcesList() -> [[String: Any]] {
        [
            [
                "uri": connectResourceURI,
                "name": "Simple Melody MCP Connect Guide",
                "description": "Public MCP setup guide, unified stdio configuration, client identification, and security boundaries.",
                "mimeType": "text/markdown"
            ],
            [
                "uri": workflowResourceURI,
                "name": "Simple Melody Harness Workflow",
                "description": "Complete guide for MCP tools, exclusive write rounds, local approvals, and lyric writing workflow.",
                "mimeType": "text/markdown"
            ]
        ]
    }

    static func readPublicResource(uri: String, in app: URL) -> [String: Any]? {
        switch uri {
        case connectResourceURI:
            return [
                "uri": connectResourceURI,
                "mimeType": "text/markdown",
                "text": readConnectGuide(in: app)
            ]
        case workflowResourceURI:
            guard let text = readWorkflowGuide(in: app) else { return nil }
            return [
                "uri": workflowResourceURI,
                "mimeType": "text/markdown",
                "text": text
            ]
        default:
            return nil
        }
    }
}

/// 桥接 CLI 命令行参数解析（供可执行目标与单元测试共用）。
enum MCPBridgeCommand: Equatable {
    case serve(clientName: String?)
    case guide(json: Bool)
    case legacySetupInfo(target: String)

    static func parse(_ arguments: [String]) throws -> MCPBridgeCommand {
        if arguments.isEmpty {
            throw StageAError.usage
        }
        let guideFlags: Set<String> = ["--guide", "--info", "--setup-info"]
        if let first = arguments.first, guideFlags.contains(first) {
            let rest = Array(arguments.dropFirst())
            if rest.isEmpty {
                return .guide(json: false)
            }
            if rest == ["--json"] {
                return .guide(json: true)
            }
            if first == "--setup-info", rest.count == 1, rest[0] == "codex" || rest[0] == "managed-dsh" {
                return .legacySetupInfo(target: rest[0])
            }
            throw StageAError.usage
        }
        if arguments.count == 2, arguments[0] == "--json", guideFlags.contains(arguments[1]) {
            return .guide(json: true)
        }

        // 解析 serve 及可选 --client <name> / --client=<name>
        var sawServe = false
        var clientName: String?
        var index = 0
        while index < arguments.count {
            let token = arguments[index]
            if token == "serve" {
                sawServe = true
                index += 1
            } else if token == "--client" {
                guard index + 1 < arguments.count else { throw StageAError.usage }
                clientName = MCPClientIdentity.sanitize(arguments[index + 1])
                guard clientName != nil else { throw StageAError.usage }
                index += 2
            } else if token.hasPrefix("--client=") {
                let raw = String(token.dropFirst("--client=".count))
                clientName = MCPClientIdentity.sanitize(raw)
                guard clientName != nil else { throw StageAError.usage }
                index += 1
            } else {
                throw StageAError.usage
            }
        }
        guard sawServe else { throw StageAError.usage }
        return .serve(clientName: clientName)
    }

    static func renderGuideOutput(for app: URL, json: Bool) throws -> Data {
        if json {
            let data = try JSONSerialization.data(
                withJSONObject: MCPProtocol.guideMetadata(for: app),
                options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            )
            return data + Data([10])
        }
        let text = MCPProtocol.readConnectGuide(in: app)
        return Data((text.hasSuffix("\n") ? text : text + "\n").utf8)
    }
}

/// 可测试的 MCP JSON-RPC 2.0 桥接会话路由：
/// 公开文档（initialize / resources/list / resources/read / tools/list / workflow_get）在总开关关闭或主应用未运行时亦可直出。
final class MCPBridgeRouter {
    private let app: URL
    private let cliClient: String?
    private let bridgeID: String
    private let parentProcess: MCPClientIdentity.ParentProcessHint?
    private let onClientInitialized: ((MCPClientIdentity) -> Void)?
    private let invokeRemoteTool: (MCPClientIdentity, MCPProtocol.Tool, [String: Any]) -> [String: Any]

    private(set) var initialized = false
    private(set) var ready = false
    private(set) var clientIdentity: MCPClientIdentity

    init(
        app: URL,
        cliClient: String? = nil,
        bridgeID: String = UUID().uuidString,
        parentProcess: MCPClientIdentity.ParentProcessHint? = nil,
        onClientInitialized: ((MCPClientIdentity) -> Void)? = nil,
        invokeRemoteTool: @escaping (MCPClientIdentity, MCPProtocol.Tool, [String: Any]) -> [String: Any]
    ) {
        self.app = app
        self.cliClient = cliClient
        self.bridgeID = bridgeID
        self.parentProcess = parentProcess
        self.onClientInitialized = onClientInitialized
        self.invokeRemoteTool = invokeRemoteTool
        self.clientIdentity = MCPClientIdentity.resolve(
            cliClient: cliClient,
            clientInfo: nil,
            parentProcess: parentProcess
        )
    }

    func handle(_ request: [String: Any]) throws -> [String: Any]? {
        guard request["jsonrpc"] as? String == "2.0",
              let method = request["method"] as? String else { return nil }
        guard let id = request["id"] else {
            if method == "notifications/initialized" { ready = initialized }
            return nil
        }
        let parameters = request["params"] as? [String: Any]
        var response: [String: Any] = ["jsonrpc": "2.0", "id": id]

        switch method {
        case "initialize" where !initialized:
            initialized = true
            let clientInfo = parameters?["clientInfo"] as? [String: Any]
            clientIdentity = MCPClientIdentity.resolve(
                cliClient: cliClient,
                clientInfo: clientInfo,
                parentProcess: parentProcess
            )
            onClientInitialized?(clientIdentity)
            let versionInfo = MCPProtocol.appVersion(in: app)
            response["result"] = [
                "serverInfo": ["name": "simplemelody", "version": versionInfo.shortVersion],
                "protocolVersion": MCPProtocol.version,
                "capabilities": [
                    "tools": [:],
                    "resources": [:]
                ],
                "instructions": MCPProtocol.initializeInstructions
            ]
        case "ping":
            response["result"] = [String: String]()
        case "resources/list" where initialized:
            response["result"] = ["resources": MCPProtocol.publicResourcesList()]
        case "resources/read" where initialized:
            guard let uri = parameters?["uri"] as? String else {
                response["error"] = ["code": -32602, "message": "Missing resource uri"]
                break
            }
            if let content = MCPProtocol.readPublicResource(uri: uri, in: app) {
                response["result"] = ["contents": [content]]
            } else {
                response["error"] = ["code": -32002, "message": "Resource not found"]
            }
        case "tools/list" where initialized:
            response["result"] = ["tools": MCPProtocol.Tool.allCases.map(\.definition)]
        case "tools/call" where initialized:
            guard let name = parameters?["name"] as? String,
                  let tool = MCPProtocol.Tool(rawValue: name),
                  parameters?["arguments"] == nil || parameters?["arguments"] is [String: Any] else {
                response["error"] = ["code": -32602, "message": "Invalid tool or arguments"]
                break
            }
            let arguments = parameters?["arguments"] as? [String: Any] ?? [:]
            var result: [String: Any]
            if tool == .workflow {
                if !arguments.isEmpty {
                    result = MCPProtocol.status("invalid_arguments")
                } else if let guide = MCPProtocol.readWorkflowGuide(in: app) {
                    result = ["result": "ok", "guide": guide]
                } else {
                    result = MCPProtocol.status("guide_unavailable")
                }
            } else {
                result = invokeRemoteTool(clientIdentity, tool, arguments)
            }
            if tool == .status {
                result["bridge"] = bridgeID
                result["protocolVersion"] = MCPProtocol.version
                if result["client"] == nil {
                    result["client"] = clientIdentity.dictionary
                }
            }
            let body = try JSONSerialization.data(withJSONObject: result)
            response["result"] = ["content": [["type": "text", "text": String(decoding: body, as: UTF8.self)]]]
        default:
            response["error"] = ["code": -32601, "message": "Method not found"]
        }
        return response
    }
}

final class MCPLineReader {
    private let descriptor: Int32
    private var buffer = [UInt8](repeating: 0, count: 8192)
    private var unread = 0..<0

    init(_ descriptor: Int32) { self.descriptor = descriptor }

    func read(maxBytes: Int = MCPProtocol.requestLimit) throws -> [String: Any] {
        var line = Data()
        while true {
            if unread.isEmpty {
                let count = buffer.withUnsafeMutableBytes {
                    Darwin.read(descriptor, $0.baseAddress, $0.count)
                }
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else { throw StageAError.io }
                unread = 0..<count
            }
            // Search each byte once, keeping the next frame in the fixed-size read buffer.
            let end = buffer[unread].firstIndex(of: 10) ?? unread.upperBound
            guard line.count + (end - unread.lowerBound) <= maxBytes else { throw StageAError.invalidFrame }
            line.append(contentsOf: buffer[unread.lowerBound..<end])
            if end == unread.upperBound {
                unread = 0..<0
                continue
            }
            unread = (end + 1)..<unread.upperBound
            guard let object = try JSONSerialization.jsonObject(with: line) as? [String: Any] else {
                throw StageAError.invalidFrame
            }
            return object
        }
    }
}

#if SIMPLEMELODY_MCP_BRIDGE
@main
enum SimpleMelodyMCPBridge {
    static func main() {
        signal(SIGPIPE, SIG_IGN)
        do {
            let app = try embeddedApplication(bridgeName: MCPProtocol.bridgeName)
            let arguments = Array(CommandLine.arguments.dropFirst())
            let command = try MCPBridgeCommand.parse(arguments)
            switch command {
            case .guide(let json):
                let output = try MCPBridgeCommand.renderGuideOutput(for: app, json: json)
                try FileHandle.standardOutput.write(contentsOf: output)
            case .legacySetupInfo(let target):
                if target == "codex" {
                    let bridgePath = MCPProtocol.bridgeURL(in: app).path
                    try FileHandle.standardOutput.write(contentsOf: encodedLine([
                        "name": "simplemelody",
                        "command": bridgePath,
                        "args": ["serve"],
                        "docPath": MCPProtocol.connectDocURL(in: app).path,
                        "instructions": "Add simplemelody stdio MCP server pointing to command + [\"serve\"], enable MCP in Simple Melody Settings -> MCP Access Management (no pairing needed), then call workflow_get and connection_status."
                    ]))
                } else {
                    try FileHandle.standardOutput.write(contentsOf: encodedLine([
                        "name": "simplemelody",
                        "docPath": MCPProtocol.connectDocURL(in: app).path,
                        "instructions": "Enable MCP in Simple Melody Settings -> MCP Access Management. You may start DeepSeek Harness directly or connect any MCP client using the standard stdio bridge."
                    ]))
                }
            case .serve(let clientName):
                let requirement = try exactRequirement(for: app)
                guard let bundleID = Bundle(url: app)?.bundleIdentifier else {
                    throw StageAError.embeddedLocation
                }
                try serve(
                    app: app,
                    endpoint: MCPProtocol.socketPath(bundleID: bundleID),
                    requirement: requirement,
                    cliClient: clientName
                )
            }
        } catch {
            FileHandle.standardError.write(Data("SimpleMelody MCP: \(error)\n".utf8))
            exit(2)
        }
    }

    private static func serve(
        app: URL,
        endpoint: String,
        requirement: SecRequirement,
        cliClient: String?
    ) throws {
        let input = MCPLineReader(STDIN_FILENO)
        let bridgeID = UUID().uuidString
        let parentHint = MCPClientIdentity.observeParentProcess()
        var peer: Int32?
        var reader: MCPLineReader?
        defer { if let peer { close(peer) } }

        func disconnectPeer() {
            if let fd = peer { close(fd) }
            peer = nil
            reader = nil
        }

        func ensureConnected(identity: MCPClientIdentity) throws -> (Int32, MCPLineReader) {
            if let fd = peer, let existingReader = reader {
                var state = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
                if poll(&state, 1, 0) == 0 { return (fd, existingReader) }
                disconnectPeer()
            }
            let fd = try socketDescriptor()
            do {
                try prepareSocket(fd)
                try setReceiveTimeout(fd, seconds: 8)
                guard try unixAddress(endpoint, { connect(fd, $0, $1) }) == 0 else {
                    throw StageAError.io
                }
                try verifyPeer(fd, rule: requirement)
                let lineReader = MCPLineReader(fd)
                guard let nonce = try lineReader.read()["challenge"] as? String else { throw StageAError.peer }
                try sendPacket(["challenge": nonce, "session": bridgeID, "client": identity.dictionary], fd)
                let status = try lineReader.read()["result"] as? String
                if status == "connection_disconnected" { throw StageAError.disconnected }
                guard status == "connected" else { throw StageAError.peer }
                peer = fd
                reader = lineReader
                return (fd, lineReader)
            } catch {
                close(fd)
                throw error
            }
        }

        func unavailableStatus() -> [String: Any] {
            if isMainApplicationRunning(appURL: app) {
                return MCPProtocol.status("mcp_disabled")
            }
            return MCPProtocol.status("app_not_running")
        }

        let router = MCPBridgeRouter(
            app: app,
            cliClient: cliClient,
            bridgeID: bridgeID,
            parentProcess: parentHint,
            onClientInitialized: { identity in
                _ = try? ensureConnected(identity: identity)
            },
            invokeRemoteTool: { identity, tool, arguments in
                do {
                    let (fd, lineReader) = try ensureConnected(identity: identity)
                    // Never replay a write after a dropped response.
                    try sendPacket(["tool": tool.rawValue, "arguments": arguments], fd)
                    return try lineReader.read(maxBytes: MCPProtocol.responseLimit)
                } catch StageAError.disconnected {
                    return MCPProtocol.status("connection_disconnected")
                } catch {
                    disconnectPeer()
                    return unavailableStatus()
                }
            }
        )

        while true {
            let received = try autoreleasepool {
                guard let request = try? input.read() else { return false }
                if let response = try router.handle(request) {
                    try FileHandle.standardOutput.write(contentsOf: encodedLine(response))
                }
                return true
            }
            if !received { return }
        }
    }
}
#endif
