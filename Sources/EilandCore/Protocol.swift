import Foundation

/// One line of JSON from the `eiland` command to the app, over a Unix socket only this user can open.
public struct Command: Codable, Equatable {
    public enum Verb: String, Codable { case start, update, stop, timer, demo, status }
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
    /// A short text for the right side of the island, such as "2-1". Empty takes it away.
    public var value: String?
    /// Counts down to this moment, in seconds since 1970. 0 takes it away.
    public var until: Double?
    /// Starts at this moment instead of now.
    public var at: Double?
    /// Opens the island for a few seconds, because this matters.
    public var alert: Bool?
    /// Began at this moment, when the app was not there yet or had to start again.
    public var since: Double?
    /// The activity ends when this connection closes.
    public var attached: Bool?

    public init(_ verb: Verb) { self.verb = verb }

    public static let maxValue = 12
    /// The value of a timer that works in rounds.
    public static let focus = "focus"

    /// What comes after `eiland timer`: how long, "focus" or "stop".
    public mutating func setTimer(_ word: String) -> Bool {
        let word = word.lowercased()
        value = word == Self.focus ? Self.focus : nil
        seconds = word == "stop" ? 0 : value != nil ? TimerKind.focus(round: 1).length : parseDuration(word)
        return seconds != nil
    }

    /// Keeps oversized input from a script out of the island.
    public func sanitized() -> Command {
        var c = self
        c.id = id.map { String($0.prefix(64)) }
        c.title = title.map(Self.line)
        c.detail = detail.map(Self.line)
        c.value = value.map { String(Self.line($0).prefix(Self.maxValue)) }
        c.symbol = symbol.map { String($0.prefix(60)) }
        c.color = color.map { String($0.prefix(60)) }
        if let p = progress { c.progress = p.isFinite ? min(p, 1) : nil }
        let year = Date().timeIntervalSince1970 + 366 * 86_400
        if let u = until { c.until = u.isFinite && u <= year ? max(0, u) : nil }
        if let a = at { c.at = a.isFinite && a <= year ? a : nil }
        if let s = since { c.since = s.isFinite && s > 0 ? min(s, Date().timeIntervalSince1970) : nil }
        return c
    }

    private static func line(_ text: String) -> String {
        String(text.map { $0.isNewline ? " " : $0 }.prefix(120))
    }
}

public struct Reply: Codable, Equatable {
    public var ok: Bool
    public var error: String?
    /// The answer to a question.
    public var text: String?
    public init(ok: Bool, error: String? = nil, text: String? = nil) {
        self.ok = ok
        self.error = error
        self.text = text
    }
}

public enum SocketPath {
    public static var folder: URL {
        // Another folder keeps a test copy apart from the user's own app.
        if let other = ProcessInfo.processInfo.environment["EILAND_FOLDER"], !other.isEmpty {
            return URL(fileURLWithPath: other, isDirectory: true)
        }
        return standard
    }
    public static var standard: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Eiland", isDirectory: true)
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
    private let limit: Int
    public init(limit: Int = maxLine) { self.limit = limit }

    /// Returns nil when a line grows past the limit.
    public mutating func append(_ chunk: Data) -> [Data]? {
        data.append(chunk)
        var lines: [Data] = []
        while let newline = data.firstIndex(of: 0x0A) {
            lines.append(Data(data[data.startIndex..<newline]))
            data = Data(data[data.index(after: newline)...])
        }
        return data.count > limit ? nil : lines
    }
}
