import Darwin
import Foundation
import Security

/// Owns the listening socket and the shutdown of its accepted connections.
final class MCPListener: @unchecked Sendable {
    typealias Connect = (MCPClientIdentity, UUID, UUID, ContinuousClock.Instant) -> Bool
    typealias Handler = (UUID, MCPProtocol.Tool, [String: Any]) -> [String: Any]

    private enum State { case idle, running, stopping, stopped }

    private let descriptor: Int32
    private let fileLock: Int32
    private let wakeReader: Int32
    private let wakeWriter: Int32
    private let endpoint: String
    private let peerRule: SecRequirement
    private let lock = NSLock()
    private let loopExited = DispatchGroup()
    private var state = State.idle
    private var clients: [UUID: Int32] = [:]

    convenience init(bundle: Bundle) throws {
        guard let identifier = bundle.bundleIdentifier else { throw StageAError.embeddedLocation }
        let endpoint = try MCPProtocol.socketPath(bundleID: identifier)
        let local = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(MCPProtocol.socketName)
        guard local.resolvingSymlinksInPath().path == URL(fileURLWithPath: endpoint).resolvingSymlinksInPath().path else {
            throw StageAError.hostLocationMismatch
        }
        let requirement = try exactRequirement(for: MCPProtocol.bridgeURL(in: bundle.bundleURL))
        try self.init(endpoint: endpoint, peerRule: requirement)
    }

    init(endpoint: String, peerRule: SecRequirement) throws {
        self.endpoint = endpoint
        self.peerRule = peerRule
        let lockFD = open(endpoint + ".lock", O_CREAT | O_CLOEXEC | O_NOFOLLOW | O_RDWR, 0o600)
        guard lockFD >= 0 else { throw StageAError.io }
        do {
            var info = stat()
            guard fstat(lockFD, &info) == 0, info.st_uid == geteuid(),
                  info.st_mode & S_IFMT == S_IFREG, flock(lockFD, LOCK_EX | LOCK_NB) == 0 else {
                throw StageAError.io
            }
            if lstat(endpoint, &info) == 0 {
                guard info.st_uid == geteuid(), info.st_mode & S_IFMT == S_IFSOCK,
                      unlink(endpoint) == 0 else { throw StageAError.io }
            } else if errno != ENOENT {
                throw StageAError.io
            }
            let socket = try socketDescriptor()
            var bound = false
            do {
                try Self.configure(socket, nonblocking: true)
                guard try unixAddress(endpoint, { bind(socket, $0, $1) }) == 0 else { throw StageAError.io }
                bound = true
                guard chmod(endpoint, 0o600) == 0, listen(socket, 12) == 0 else { throw StageAError.io }
                var wake: [Int32] = [-1, -1]
                guard pipe(&wake) == 0 else { throw StageAError.io }
                do {
                    try Self.configure(wake[0], nonblocking: true)
                    try Self.configure(wake[1], nonblocking: true)
                } catch {
                    wake.forEach { close($0) }
                    throw error
                }
                wakeReader = wake[0]
                wakeWriter = wake[1]
            } catch {
                close(socket)
                if bound { unlink(endpoint) }
                throw error
            }
            descriptor = socket
            fileLock = lockFD
        } catch {
            close(lockFD)
            throw error
        }
    }

    deinit { stop() }

    func start(connect: @escaping Connect, handle: @escaping Handler, disconnect: @escaping (UUID) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        guard state == .idle else { return }
        state = .running
        loopExited.enter()
        DispatchQueue.global(qos: .utility).async {
            self.acceptClients(connect: connect, handle: handle, disconnect: disconnect)
        }
    }

    func stop() {
        lock.lock()
        switch state {
        case .idle:
            closeListener()
            lock.unlock()
        case .running, .stopping:
            if state == .running {
                state = .stopping
                var byte: UInt8 = 1
                // The pipe is empty until this single write. Its reader remains
                // open while the lock is held, so the write can only be interrupted.
                while Darwin.write(wakeWriter, &byte, 1) < 0 && errno == EINTR {}
            }
            lock.unlock()
            // Worker callbacks can need the main thread. Wait only for poll/accept
            // to release the endpoint and file lock, never for those callbacks.
            loopExited.wait()
        case .stopped:
            lock.unlock()
        }
    }

    func disconnect(_ channel: UUID) {
        lock.withLock {
            if let peer = clients[channel] { shutdown(peer, SHUT_RDWR) }
        }
    }

    func disconnectClients() {
        lock.withLock { clients.values.forEach { shutdown($0, SHUT_RDWR) } }
    }

    private func acceptClients(connect: @escaping Connect, handle: @escaping Handler, disconnect: @escaping (UUID) -> Void) {
        defer {
            lock.lock()
            closeListener()
            lock.unlock()
            loopExited.leave()
        }
        var watched = [pollfd(fd: wakeReader, events: Int16(POLLIN), revents: 0),
                       pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)]
        let count = nfds_t(watched.count)
        while true {
            let ready = poll(&watched, count, -1)
            if ready < 0, errno == EINTR { continue }
            guard ready > 0, watched[0].revents == 0, watched[1].revents & Int16(POLLIN) != 0 else { return }
            let peer = accept(descriptor, nil, nil)
            if peer < 0 {
                if errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK || errno == ECONNABORTED { continue }
                return
            }
            let channel = UUID()
            let opened = ContinuousClock.now
            lock.lock()
            let permitted = state == .running && clients.count < 12 && (try? Self.configure(peer, nonblocking: false)) != nil
            if permitted { clients[channel] = peer }
            lock.unlock()
            if permitted { serve(peer, channel: channel, opened: opened, connect: connect, handle: handle, disconnect: disconnect) }
            else { close(peer) }
        }
    }

    // The caller holds the lock. Accepted descriptors close on their own workers.
    private func closeListener() {
        clients.values.forEach { shutdown($0, SHUT_RDWR) }
        close(descriptor)
        close(wakeReader)
        close(wakeWriter)
        unlink(endpoint)
        close(fileLock)
        state = .stopped
    }

    private static func configure(_ fd: Int32, nonblocking: Bool) throws {
        let flags = fcntl(fd, F_GETFL)
        guard flags >= 0, fcntl(fd, F_SETFD, FD_CLOEXEC) == 0,
              fcntl(fd, F_SETFL, nonblocking ? flags | O_NONBLOCK : flags & ~O_NONBLOCK) == 0 else {
            throw StageAError.io
        }
    }

    private func serve(_ peer: Int32, channel: UUID, opened: ContinuousClock.Instant,
                       connect: @escaping Connect, handle: @escaping Handler, disconnect: @escaping (UUID) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            defer {
                self.lock.lock()
                self.clients[channel] = nil
                close(peer)
                self.lock.unlock()
                disconnect(channel)
            }
            do {
                try prepareSocket(peer)
                try verifyPeer(peer, rule: self.peerRule)
                let reader = MCPLineReader(peer)
                let nonce = UUID().uuidString
                try setReceiveTimeout(peer, seconds: 3)
                try sendPacket(["challenge": nonce], peer)
                let proof = try reader.read()
                guard proof["challenge"] as? String == nonce,
                      let session = (proof["session"] as? String).flatMap(UUID.init(uuidString:)),
                      let identity = (proof["client"] as? [String: Any]).flatMap(MCPClientIdentity.init(dictionary:))
                else { return }
                guard connect(identity, session, channel, opened) else {
                    try sendPacket(MCPProtocol.status("connection_disconnected"), peer)
                    return
                }
                try sendPacket(MCPProtocol.status("connected"), peer)
                try setReceiveTimeout(peer, seconds: 0)
                while true {
                    // One worker can serve an IDE for hours. Drain temporary JSON objects before waiting again.
                    try autoreleasepool {
                        let frame = try reader.read()
                        guard let name = frame["tool"] as? String, let tool = MCPProtocol.Tool(rawValue: name),
                              let arguments = frame["arguments"] as? [String: Any] else { throw StageAError.invalidFrame }
                        let bytes = try encodedLine(handle(channel, tool, arguments))
                        if bytes.count > MCPProtocol.responseLimit {
                            try sendPacket(MCPProtocol.status("response_too_large"), peer)
                        } else {
                            try sendEncodedLine(bytes, peer)
                        }
                    }
                }
            } catch { /* A closed or unauthenticated peer gets no library data. */ }
        }
    }
}
