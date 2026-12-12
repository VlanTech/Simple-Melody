import Darwin
import Foundation
import Security
import XCTest

final class MCPIDEBackendTests: XCTestCase {
    private func directory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: url) }
        return url
    }

    func testDecisionGateDoesNotRepeatAResolutionOrAcceptAnUnrelatedID() {
        let request = UUID()
        var writes = 0
        let apply: () -> MCPApprovalResolution? = { writes += 1; return .approvedStaged }
        let first = MCPPendingApprovalResult.decide(id: request, pending: request, previous: nil, resolve: apply)
        if case .resolved(.approvedStaged) = first {} else { XCTFail() }
        let repeated = MCPPendingApprovalResult.decide(id: request, pending: nil, previous: .approvedStaged, resolve: apply)
        if case .alreadyResolved(.approvedStaged) = repeated {} else { XCTFail() }
        let unrelated = MCPPendingApprovalResult.decide(id: UUID(), pending: request, previous: nil, resolve: apply)
        if case .stale = unrelated {} else { XCTFail() }
        XCTAssertEqual(writes, 1)
    }

    func testPolicyIsSharedAndUpdatesExistingChannelsWithoutReconnection() throws {
        let root = try directory()
        let policy = root.appendingPathComponent("policy.json")
        let legacy = root.appendingPathComponent("grants.json")
        let access = try MCPAccess(file: policy, legacyFile: legacy)
        let known = MCPClientIdentity.resolve(cliClient: "Antigravity IDE", clientInfo: ["version": "2.38.0"])
        let custom = MCPClientIdentity.resolve(cliClient: "My Custom Studio", clientInfo: ["version": "0.9.1"])
        let first = UUID(), second = UUID(), firstSession = UUID()
        XCTAssertNotNil(access.connect(client: known, session: firstSession, channel: first, opened: .now))
        XCTAssertNotNil(access.connect(client: custom, session: UUID(), channel: second, opened: .now))
        let original = try XCTUnwrap(access.permit(channel: first))
        XCTAssertEqual(original.scope, .songs([]))

        let next = MCPPolicy(scope: .library, writes: [.editSongs, .deleteSections, .trashSongs],
                             automatic: [.deleteSections, .trashSongs], canReadTrash: true, canRequestSettings: true)
        try access.update(next)
        XCTAssertFalse(access.isCurrent(original, channel: first))
        for id in [first, second] {
            let permit = try XCTUnwrap(access.permit(channel: id))
            XCTAssertEqual(permit.policy, next.effective)
            XCTAssertEqual(permit.automatic, [.deleteSections])
            XCTAssertTrue(access.isCurrent(permit, channel: id))
        }
        XCTAssertEqual(try MCPAccess(file: policy, legacyFile: legacy).snapshot().0, next.effective)
        access.disconnectLocally(first)
        XCTAssertNil(access.permit(channel: first))
        XCTAssertNil(access.connect(client: custom, session: firstSession, channel: UUID(), opened: .now))
        XCTAssertNotNil(access.permit(channel: second))
        let openedBeforeReset = ContinuousClock.now
        access.resetConnections()
        XCTAssertNil(access.connect(client: known, session: UUID(), channel: UUID(), opened: openedBeforeReset))
        XCTAssertTrue(access.snapshot().1.isEmpty)
    }

    func testLegacyPolicyMigrationIntersectsGrantsAndDefaultsToNoAccess() throws {
        struct LegacyGrant: Encodable {
            let scope: MCPScope
            var paused = false
            var permissions: Set<MCPWritePermission> = []
            var automaticDeletions: Set<MCPWritePermission> = []
            var trashRead = false
            var settingsRequests = false
        }
        let id = UUID()
        let wide = LegacyGrant(scope: .library, permissions: [.editSongs, .deleteSections, .trashSongs],
                               automaticDeletions: [.deleteSections], trashRead: true, settingsRequests: true)
        var narrow = LegacyGrant(scope: .songs([id]), permissions: [.editSongs, .deleteSections],
                                 settingsRequests: true)
        let encoder = JSONEncoder()
        let wideData = try encoder.encode(wide)
        let narrowData = try encoder.encode(narrow)
        let alternating = Data("[\"codex\",\(String(decoding: wideData, as: UTF8.self)),\"antigravity\",\(String(decoding: narrowData, as: UTF8.self))]".utf8)

        let root = try directory()
        let legacyFile = root.appendingPathComponent("grants.json")
        try alternating.write(to: legacyFile)
        let access = try MCPAccess(file: root.appendingPathComponent("policy.json"), legacyFile: legacyFile)
        XCTAssertEqual(access.snapshot().0,
                       MCPPolicy(scope: .songs([id]), writes: [.editSongs, .deleteSections], canRequestSettings: true))
        XCTAssertEqual(try Data(contentsOf: legacyFile), alternating)
        narrow.paused = true
        XCTAssertEqual(try MCPPolicy.migrate(encoder.encode(["codex": wide, "antigravity": narrow])), MCPPolicy())
    }

    func testFolderScopeDecodesLegacyPolicyAndPersistsMultipleRoots() throws {
        let a = UUID(), b = UUID(), child = UUID(), excluded = UUID(), song = UUID()
        let legacy = Data("""
        {"folder":{"_0":"\(a.uuidString)","includeChildren":true}}
        """.utf8)
        let decoded = try JSONDecoder().decode(MCPScope.self, from: legacy)
        XCTAssertEqual(decoded, .folders([a], includeChildren: true))
        XCTAssertTrue(decoded.containsSong(song, folderAncestry: [child, a]))
        XCTAssertThrowsError(try JSONDecoder().decode(MCPScope.self, from:
            Data(#"{"folders":{"_0":["broken"],"includeChildren":true}}"#.utf8)))
        XCTAssertThrowsError(try JSONDecoder().decode(MCPScope.self, from:
            Data(#"{"library":{},"folders":{"_0":[],"includeChildren":false}}"#.utf8)))

        let root = try directory()
        let policy = root.appendingPathComponent("policy.json")
        let legacyFile = root.appendingPathComponent("grants.json")
        let owner = MCPClientIdentity.resolve(cliClient: nil, clientInfo: nil)
        let access = try MCPAccess(file: policy, legacyFile: legacyFile)
        let channel = UUID()
        XCTAssertNotNil(access.connect(client: owner, session: UUID(), channel: channel, opened: .now))
        let union = MCPScope.folders([a, b], includeChildren: false)
        try access.update(.init(scope: union, writes: [.editSongs, .organize]))
        let original = try XCTUnwrap(access.permit(channel: channel))
        let reopened = try MCPAccess(file: policy, legacyFile: legacyFile)
        XCTAssertEqual(reopened.snapshot().0.scope, union)
        XCTAssertTrue(union.containsSong(song, folderAncestry: [a]))
        XCTAssertTrue(union.containsSong(song, folderAncestry: [b, excluded]))
        XCTAssertFalse(union.containsSong(song, folderAncestry: [child, a]))
        XCTAssertFalse(union.containsSong(song, folderAncestry: []))
        XCTAssertFalse(union.containsFolder(in: [excluded]))

        let recursive = MCPScope.folders([a, child, b], includeChildren: true)
        XCTAssertTrue(recursive.containsFolder(in: [child, a]))
        XCTAssertFalse(recursive.containsFolder(in: [excluded]))
        let shrunk = MCPScope.folders([b], includeChildren: true)
        try access.update(.init(scope: shrunk, writes: [.editSongs]))
        XCTAssertFalse(access.isCurrent(original, channel: channel))
        XCTAssertEqual(access.permit(channel: channel)?.scope, shrunk)
        XCTAssertFalse(shrunk.containsSong(song, folderAncestry: [child, a]))

        let empty = MCPPolicy(scope: .folders([], includeChildren: true), writes: Set(MCPWritePermission.allCases),
                              canReadTrash: true)
        XCTAssertFalse(empty.scope.containsFolder(in: [a]))
        XCTAssertFalse(empty.scope.containsSong(song, folderAncestry: []))
        XCTAssertFalse(empty.effective.scope.includesActiveSongs)
        XCTAssertTrue(empty.effective.writes.isEmpty)
        XCTAssertTrue(empty.effective.canReadTrash)
    }

    func testConfigurationFormatsEncodePathsAndSendNoCredentialFields() throws {
        let path = "/Applications/Space & \"Quote\".app/Contents/Helpers/simplemelody-mcp"
        for format in MCPProtocol.ConfigurationFormat.allCases {
            let snippet = MCPProtocol.configurationSnippet(bridgePath: path, format: format)
            let document = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(snippet.utf8)) as? [String: [String: [String: Any]]])
            let key = format == .vscodeEditor ? "servers" : "mcpServers"
            XCTAssertEqual(Set(document.keys), [key])
            let entry = try XCTUnwrap(document[key]?["simplemelody"])
            XCTAssertEqual(entry["command"] as? String, path)
            XCTAssertEqual(entry["args"] as? [String], ["serve"])
            XCTAssertEqual(entry["type"] as? String, format == .common ? nil : "stdio")
            XCTAssertEqual(entry["tools"] as? [String], format == .copilot ? ["*"] : nil)
            XCTAssertTrue(Set(entry.keys).isSubset(of: ["command", "args", "type", "tools"]))
        }
    }

    func testClientLabelsNeverSelectAccessAndRespectDeclarationPriority() {
        let parent = MCPClientIdentity.ParentProcessHint(name: "Cursor", bundleID: "com.todesktop.230313mzl4w4u92")
        let info = ["title": "My Custom Studio", "name": "antigravity", "version": "0.9.1"]
        XCTAssertEqual(MCPClientIdentity.resolve(cliClient: "IndieEditor", clientInfo: info, parentProcess: parent)
            .displayLabelWithVersion, "IndieEditor 0.9.1")
        let custom = MCPClientIdentity.resolve(cliClient: nil, clientInfo: info, parentProcess: parent)
        XCTAssertEqual(custom.displayLabelWithVersion, "My Custom Studio 0.9.1")
        XCTAssertNil(custom.platform)
        XCTAssertEqual(MCPClientIdentity.resolve(cliClient: nil, clientInfo: ["title": "MCP", "name": "Antigravity IDE"])
            .platform, .antigravity)
        XCTAssertEqual(MCPClientIdentity.resolve(cliClient: nil, clientInfo: nil, parentProcess: parent).platform, .cursor)
        XCTAssertEqual(MCPClientIdentity.resolve(cliClient: nil, clientInfo: nil).displayName, "MCP Client")
    }

    func testPublishedResourcesAndToolCatalogHaveNoCredentialOrEnableEndpoint() throws {
        let app = try directory()
        let resources = app.appendingPathComponent("Contents/Resources")
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        try Data("connect".utf8).write(to: MCPProtocol.connectDocURL(in: app))
        try Data("workflow".utf8).write(to: MCPProtocol.workflowDocURL(in: app))
        var calls: [MCPProtocol.Tool] = []
        let router = MCPBridgeRouter(app: app) { _, tool, _ in
            calls.append(tool)
            return MCPProtocol.status("mcp_disabled")
        }
        func response(_ method: String, _ params: [String: Any] = [:]) throws -> [String: Any] {
            let frame = try XCTUnwrap(router.handle(["jsonrpc": "2.0", "id": 1, "method": method, "params": params]))
            return try XCTUnwrap(frame["result"] as? [String: Any])
        }
        let initialize = try response("initialize")
        XCTAssertEqual(initialize["protocolVersion"] as? String, "2025-11-25")
        XCTAssertNotNil((initialize["capabilities"] as? [String: Any])?["resources"])
        let listed = try XCTUnwrap(response("resources/list")["resources"] as? [[String: Any]])
        XCTAssertEqual(Set(listed.compactMap { $0["uri"] as? String }), [MCPProtocol.connectResourceURI, MCPProtocol.workflowResourceURI])
        for (uri, text) in [(MCPProtocol.connectResourceURI, "connect"), (MCPProtocol.workflowResourceURI, "workflow")] {
            let contents = try XCTUnwrap(response("resources/read", ["uri": uri])["contents"] as? [[String: Any]])
            XCTAssertEqual(contents.first?["text"] as? String, text)
        }
        _ = try response("tools/call", ["name": "workflow_get"])
        XCTAssertTrue(calls.isEmpty)
        _ = try response("tools/call", ["name": "library_list"])
        XCTAssertEqual(calls, [.list])
        let catalog = try XCTUnwrap(response("tools/list")["tools"] as? [[String: Any]])
        XCTAssertEqual(Set(catalog.compactMap { $0["name"] as? String }), Set(MCPProtocol.Tool.allCases.map(\.rawValue)))
        let settings = try XCTUnwrap(catalog.first { $0["name"] as? String == "settings_change_request" })
        let schema = try XCTUnwrap(settings["inputSchema"] as? [String: Any])
        let fields = try XCTUnwrap(schema["properties"] as? [String: Any])
        let key = try XCTUnwrap(fields["key"] as? [String: Any])
        XCTAssertEqual(Set(try XCTUnwrap(key["enum"] as? [String])), ["theme", "fontScale", "language"])
    }

    func testStableBridgeRequiresRegularFileAndExecutableModeBits() throws {
        let root = try directory()
        let bridge = root.appendingPathComponent("simplemelody-mcp")
        try Data("fixture".utf8).write(to: bridge)
        XCTAssertEqual(chmod(bridge.path, 0o600), 0)
        XCTAssertFalse(MCPStableBridge.hasExecutableMode(bridge))
        XCTAssertEqual(chmod(bridge.path, 0o100), 0)
        XCTAssertTrue(MCPStableBridge.hasExecutableMode(bridge))
        XCTAssertFalse(MCPStableBridge.hasExecutableMode(root))
        let fifo = root.appendingPathComponent("fifo")
        XCTAssertEqual(mkfifo(fifo.path, 0o755), 0)
        XCTAssertFalse(MCPStableBridge.hasExecutableMode(fifo))
        XCTAssertFalse(MCPStableBridge.hasExecutableMode(root.appendingPathComponent("absent")))
        XCTAssertFalse(MCPStableBridge.isStable(URL(fileURLWithPath: "/Users/test/Downloads/SimpleMelody.app")))
    }

    private func ownCodeRequirement() throws -> SecRequirement {
        var code: SecCode?
        XCTAssertEqual(SecCodeCopySelf([], &code), errSecSuccess)
        var staticCode: SecStaticCode?
        XCTAssertEqual(SecCodeCopyStaticCode(try XCTUnwrap(code), [], &staticCode), errSecSuccess)
        var requirement: SecRequirement?
        XCTAssertEqual(SecCodeCopyDesignatedRequirement(try XCTUnwrap(staticCode), [], &requirement), errSecSuccess)
        return try XCTUnwrap(requirement)
    }

    func testReaderKeepsPipelinedFramesAndLimitsEachLineSeparately() throws {
        let url = try directory().appendingPathComponent("frames")
        let small = try encodedLine(["id": 1])
        let lyrics = String(repeating: "歌", count: 7000)
        let large = try encodedLine(["body": lyrics])
        try (small + large + small + large).write(to: url)
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let reader = MCPLineReader(file.fileDescriptor)
        XCTAssertEqual(try reader.read(maxBytes: small.count - 1)["id"] as? Int, 1)
        XCTAssertEqual(try reader.read(maxBytes: large.count - 1)["body"] as? String, lyrics)
        XCTAssertEqual(try reader.read(maxBytes: small.count - 1)["id"] as? Int, 1)
        XCTAssertThrowsError(try reader.read(maxBytes: large.count - 2)) { error in
            guard case StageAError.invalidFrame = error else { return XCTFail("Expected a frame size error") }
        }
    }

    func testListenerStopsWithOpenClientAndReleasesEndpointForImmediateReuse() throws {
        let path = NSTemporaryDirectory() + "sm-" + UUID().uuidString.prefix(8)
        let rule = try ownCodeRequirement()
        defer { _ = unlink(path + ".lock") }
        for _ in 0..<3 {
            let listener = try MCPListener(endpoint: path, peerRule: rule)
            defer { listener.stop() }
            let disconnected = expectation(description: "accepted descriptor closed")
            listener.start(connect: { _, _, _, _ in true }, handle: { _, tool, _ in ["result": tool.rawValue] },
                           disconnect: { _ in disconnected.fulfill() })
            do {
                let fd = try socketDescriptor()
                defer { close(fd) }
                try prepareSocket(fd)
                try setReceiveTimeout(fd, seconds: 2)
                XCTAssertEqual(try unixAddress(path) { connect(fd, $0, $1) }, 0)
                XCTAssertThrowsError(try MCPListener(endpoint: path, peerRule: rule))
                let reader = MCPLineReader(fd)
                let nonce = try XCTUnwrap(reader.read()["challenge"] as? String)
                try sendPacket(["challenge": nonce, "session": UUID().uuidString,
                                "client": ["displayName": "Unregistered Test IDE"]], fd)
                XCTAssertEqual(try reader.read()["result"] as? String, "connected")
                try sendPacket(["tool": MCPProtocol.Tool.status.rawValue, "arguments": [:]], fd)
                XCTAssertEqual(try reader.read()["result"] as? String, MCPProtocol.Tool.status.rawValue)
                listener.stop()
                var stale = stat()
                XCTAssertEqual(lstat(path, &stale), -1)
                XCTAssertEqual(errno, ENOENT)
                XCTAssertThrowsError(try reader.read())
            }
            wait(for: [disconnected], timeout: 2)
        }
    }

    func testListenerCanStopBeforeStartingAndConcurrentStopsAreIdempotent() throws {
        let path = NSTemporaryDirectory() + "sm-" + UUID().uuidString.prefix(8)
        let rule = try ownCodeRequirement()
        defer { _ = unlink(path + ".lock") }
        let abandoned = try MCPListener(endpoint: path, peerRule: rule)
        abandoned.stop()
        abandoned.start(connect: { _, _, _, _ in false }, handle: { _, _, _ in XCTFail("Stopped listener accepted a call"); return [:] },
                        disconnect: { _ in XCTFail("Stopped listener accepted a peer") })

        let active = try MCPListener(endpoint: path, peerRule: rule)
        active.start(connect: { _, _, _, _ in true }, handle: { _, _, _ in [:] }, disconnect: { _ in })
        DispatchQueue.concurrentPerform(iterations: 8) { _ in active.stop() }
        let next = try MCPListener(endpoint: path, peerRule: rule)
        defer { next.stop() }
        abandoned.stop()
        active.stop()
        XCTAssertTrue(FileManager.default.fileExists(atPath: path))
        XCTAssertThrowsError(try MCPListener(endpoint: path, peerRule: rule))
    }

    func testStablePathRejectsTemporaryAndSymlinkLocations() throws {
        let root = try directory()
        let symlink = root.appendingPathComponent("Installed.app")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: URL(fileURLWithPath: "/tmp/fixture.app"))
        XCTAssertFalse(MCPStableBridge.isStable(symlink))
        for path in ["/tmp/SimpleMelody.app", "/private/var/folders/ab/abc/T/SimpleMelody.app",
                     "/Users/test/Library/Developer/Xcode/DerivedData/Debug/SimpleMelody.app", "/repo/build/Release/SimpleMelody.app"] {
            XCTAssertFalse(MCPStableBridge.isStable(URL(fileURLWithPath: path)), path)
        }
        XCTAssertTrue(MCPStableBridge.isStable(URL(fileURLWithPath: "/Applications/SimpleMelody.app")))
    }
}
