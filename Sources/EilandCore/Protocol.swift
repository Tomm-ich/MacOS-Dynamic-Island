import Foundation

/// One line of JSON from the `eiland` command to the app, over a Unix socket only this user can open.
public struct Command: Codable, Equatable {
    public enum Verb: String, Codable { case start, update, stop, timer, note, demo }
    public enum Outcome: String, Codable { case success, failure }

    public var verb: Verb
    public var id: String?
    public var title: String?
    public var detail: String?
    public var symbol: String?
    public var color: String?
    /// 0...1. A negative value makes the progress indeterminate again.
    public var progress: Double?
    public var outcome: Outcome?
    /// Bundle identifier of the app to open on a click.
    public var source: String?
    /// Length of a timer; 0 stops it.
    public var seconds: Double?
    /// For the notepad.
    public var text: String?
    /// The activity ends when this connection closes.
    public var attached: Bool?

    public init(_ verb: Verb) { self.verb = verb }

    public static let maxText = 10_000

    /// Keeps oversized input from a script out of the island.
    public func sanitized() -> Command {
        var c = self
        c.id = id.map { String($0.prefix(64)) }
        c.title = title.map(Self.line)
        c.detail = detail.map(Self.line)
        if let p = progress { c.progress = p.isFinite ? min(p, 1) : nil }
        return c
    }

    private static func line(_ text: String) -> String {
        String(text.map { $0.isNewline ? " " : $0 }.prefix(120))
    }
}

public struct Reply: Codable, Equatable {
    public var ok: Bool
    public var error: String?
    public init(ok: Bool, error: String? = nil) {
        self.ok = ok
        self.error = error
    }
}

public enum SocketPath {
    public static var folder: URL {
        // Another folder keeps a test copy apart from the user's own notepad.
        if let other = ProcessInfo.processInfo.environment["EILAND_FOLDER"], !other.isEmpty {
            return URL(fileURLWithPath: other, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Eiland", isDirectory: true)
    }
    public static var socket: String { folder.appendingPathComponent("eiland.sock").path }

    public static func address(_ path: String) -> sockaddr_un? {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        return address
    }
}

/// Splits a byte stream into lines.
public struct LineBuffer {
    public static let maxLine = 64 * 1024
    private var data = Data()
    public init() {}

    /// Returns nil when a line grows past the limit.
    public mutating func append(_ chunk: Data) -> [Data]? {
        data.append(chunk)
        var lines: [Data] = []
        while let newline = data.firstIndex(of: 0x0A) {
            lines.append(Data(data[data.startIndex..<newline]))
            data = Data(data[data.index(after: newline)...])
        }
        return data.count > Self.maxLine ? nil : lines
    }
}
