import EilandCore
import Foundation

/// Listens for the `eiland` command on a Unix socket in the user's own Library folder.
final class CommandServer: @unchecked Sendable {
    typealias Handler = @MainActor (Command) -> Reply

    private let queue = DispatchQueue(label: "local.eiland.server")
    private let handler: Handler
    private var listener: DispatchSourceRead?
    private var clients: [Int32: Client] = [:]

    private final class Client {
        let source: DispatchSourceRead
        var buffer = LineBuffer()
        var attached: Set<String> = []
        init(source: DispatchSourceRead) { self.source = source }
    }

    init(handler: @escaping Handler) { self.handler = handler }

    func start() throws {
        let folder = SocketPath.folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        // A command that gives up early must not take the app down with it.
        signal(SIGPIPE, SIG_IGN)
        let path = SocketPath.socket
        guard var address = SocketPath.address(path) else { throw POSIXError(.ENAMETOOLONG) }
        // This copy holds the lock on the folder, so a socket that is still here is left over from a crash.
        unlink(path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw Self.lastError }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0, chmod(path, 0o600) == 0, listen(fd, SOMAXCONN) == 0 else {
            let error = Self.lastError
            close(fd)
            throw error
        }
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.accept(fd) }
        source.setCancelHandler { close(fd) }
        source.resume()
        listener = source
    }

    func stop() {
        listener?.cancel()
        listener = nil
        unlink(SocketPath.socket)
        // Not at once: right now one of them may be waiting for the main thread, which is this one.
        queue.async { [self] in
            clients.values.forEach { $0.source.cancel() }
            clients = [:]
        }
    }

    private static var lastError: POSIXError { POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }

    private func accept(_ listener: Int32) {
        let fd = Darwin.accept(listener, nil, nil)
        guard fd >= 0 else { return }
        var user: uid_t = 0, group: gid_t = 0
        guard getpeereid(fd, &user, &group) == 0, user == getuid() else { close(fd); return }
        // One client that never reads its answers must not hold up all the others.
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.read(fd) }
        source.setCancelHandler { close(fd) }
        clients[fd] = Client(source: source)
        source.resume()
    }

    private func read(_ fd: Int32) {
        guard let client = clients[fd] else { return }
        var bytes = [UInt8](repeating: 0, count: 16 * 1024)
        let count = Darwin.read(fd, &bytes, bytes.count)
        if count < 0, errno == EAGAIN || errno == EINTR { return }
        guard count > 0, let lines = client.buffer.append(Data(bytes[0..<count])) else { return drop(fd) }
        for line in lines {
            var reply = Reply(ok: false, error: tr("Unreadable command", "Onleesbare opdracht"))
            if let command = try? JSONDecoder().decode(Command.self, from: line).sanitized() {
                reply = DispatchQueue.main.sync { MainActor.assumeIsolated { handler(command) } }
                if reply.ok, let id = command.id {
                    if command.verb == .start, command.attached == true { client.attached.insert(id) }
                    if command.verb == .stop { client.attached.remove(id) }
                }
            }
            guard var data = try? JSONEncoder().encode(reply) else { continue }
            data.append(0x0A)
            guard data.withUnsafeBytes({ Darwin.write(fd, $0.baseAddress, $0.count) }) == data.count else { return drop(fd) }
        }
    }

    /// The other side is gone. An activity that belonged to it would otherwise run forever.
    private func drop(_ fd: Int32) {
        guard let client = clients.removeValue(forKey: fd) else { return }
        client.source.cancel()
        for id in client.attached {
            var command = Command(.stop)
            command.id = id
            DispatchQueue.main.sync { _ = MainActor.assumeIsolated { handler(command) } }
        }
    }
}
