import CryptoKit
import Darwin
import Foundation
import Security

struct MCPStableBridge {
    let url: URL
    let signature: Data

    static func validate(_ selected: URL, against running: Bundle = .main) -> MCPStableBridge? {
        let app = selected.standardizedFileURL.resolvingSymlinksInPath()
        guard app.isFileURL, app.pathExtension == "app", isStable(app),
              let bundle = Bundle(url: app), bundle.bundleIdentifier == running.bundleIdentifier,
              bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ==
                running.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ==
                running.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
              let executable = bundle.executableURL else { return nil }
        let bridge = MCPProtocol.bridgeURL(in: app)
        let runningBridge = MCPProtocol.bridgeURL(in: running.bundleURL)
        guard bridge.resolvingSymlinksInPath().path == bridge.path,
              executable.resolvingSymlinksInPath().path == executable.path,
              hasExecutableMode(bridge),
              let sealedApp = try? exactRequirement(for: running.bundleURL),
              let sealedBridge = try? exactRequirement(for: runningBridge),
              matches(app, requirement: sealedApp), matches(bridge, requirement: sealedBridge),
              let bytes = try? Data(contentsOf: bridge, options: .mappedIfSafe) else { return nil }
        return MCPStableBridge(url: bridge, signature: Data(SHA256.hash(data: bytes)))
    }

    // A Sandbox file scope grants access to the file's metadata, while X_OK
    // still asks whether this process is permitted to execute an external helper.
    static func hasExecutableMode(_ path: URL) -> Bool {
        var info = stat()
        return stat(path.path, &info) == 0 && info.st_mode & S_IFMT == S_IFREG && info.st_mode & 0o111 != 0
    }

    static func isStable(_ path: URL) -> Bool {
        guard path.isFileURL else { return false }
        let components = path.resolvingSymlinksInPath().pathComponents.map { $0.lowercased() }
        let transient: Set<String> = ["deriveddata", "build", ".build", "downloads", "tmp", "temporaryitems", "apptranslocation"]
        guard !components.contains(where: transient.contains) else { return false }
        let location = path.resolvingSymlinksInPath().path
        return !location.hasPrefix("/private/var/folders/") && !location.hasPrefix("/var/folders/")
    }

    private static func matches(_ url: URL, requirement: SecRequirement) -> Bool {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &staticCode) == errSecSuccess, let staticCode else { return false }
        let flags = SecCSFlags(rawValue: UInt32(kSecCSStrictValidate | kSecCSCheckAllArchitectures))
        return SecStaticCodeCheckValidity(staticCode, flags, requirement) == errSecSuccess
    }
}
