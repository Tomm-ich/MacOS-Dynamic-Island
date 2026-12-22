import Foundation

/// Activities that start by themselves later on. Kept in a file, so a restart does not lose them.
public struct Schedule {
    public static let limit = 20
    /// An activity lasts eight hours. Whatever should have started longer ago is no news any more.
    static let tooLate: TimeInterval = 8 * 3600

    /// The first to come first.
    public private(set) var commands: [Command] = []
    private let file: CommandFile

    public init(folder: URL) {
        file = CommandFile(folder.appendingPathComponent("scheduled.json"))
        commands = Array(file.read().filter { $0.at != nil }.prefix(Self.limit))
    }

    public var next: Date? { commands.first?.at.map(Date.init(timeIntervalSince1970:)) }

    /// Replaces an earlier plan with the same name. False when it is full or cannot be saved.
    public mutating func add(_ command: Command) -> Bool {
        let before = commands
        commands.removeAll { $0.id == command.id }
        guard commands.count < Self.limit else { commands = before; return false }
        commands.append(command)
        commands.sort { ($0.at ?? 0) < ($1.at ?? 0) }
        guard save() else { commands = before; return false }
        return true
    }

    @discardableResult
    public mutating func remove(_ id: String) -> Bool {
        guard commands.contains(where: { $0.id == id }) else { return false }
        commands.removeAll { $0.id == id }
        save()
        return true
    }

    public enum Change { case done, unknown, endsTooEarly, notSaved }

    /// Changes a plan that is still waiting.
    public mutating func change(_ news: Command) -> Change {
        guard var plan = commands.first(where: { $0.id == news.id }) else { return .unknown }
        // A match that starts later also ends later.
        if let old = plan.at, let new = news.at, news.until == nil, let end = plan.until, end > 0 { plan.until = end + new - old }
        plan.take(news)
        if let start = plan.at, let end = plan.until, end > 0, end <= start { return .endsTooEarly }
        return add(plan) ? .done : .notSaved
    }

    /// Takes out what should have started by now. What is already over by now is dropped.
    public mutating func due(_ now: Date) -> [Command] {
        let time = now.timeIntervalSince1970
        let due = commands.filter { $0.at ?? 0 <= time }
        guard !due.isEmpty else { return [] }
        commands.removeAll { $0.at ?? 0 <= time }
        save()
        return due.filter { command in
            if let until = command.until, until > 0, until <= time { return false }
            return time - (command.at ?? 0) < Self.tooLate
        }
    }

    @discardableResult
    private func save() -> Bool { file.write(commands) }
}

/// What runs right now, so that a restart of the app does not lose it. Only what stands by itself: a call, a download
/// or a command that is being followed tells its own story.
public struct RunningActivities {
    public private(set) var commands: [Command] = []
    private let file: CommandFile

    public init(folder: URL) { file = CommandFile(folder.appendingPathComponent("running.json")) }

    /// What was running when the app stopped, the oldest first.
    public mutating func restore() -> [Command] {
        let saved = file.read().filter { $0.since != nil }
        commands = []
        if !saved.isEmpty { file.write(commands) }
        return saved
    }

    public mutating func add(_ command: Command) {
        commands.removeAll { $0.id == command.id }
        commands.append(command)
        file.write(commands)
    }

    public mutating func change(_ news: Command) {
        guard let index = commands.firstIndex(where: { $0.id == news.id }) else { return }
        commands[index].take(news)
        file.write(commands)
    }

    public mutating func remove(_ id: String) {
        guard commands.contains(where: { $0.id == id }) else { return }
        commands.removeAll { $0.id == id }
        file.write(commands)
    }
}

/// A list of commands on disk that only this user can read.
struct CommandFile {
    private let url: URL
    init(_ url: URL) { self.url = url }

    /// One command that makes no sense, such as one of a later version, must not take the others along.
    private struct Readable: Decodable {
        var command: Command?
        init(from decoder: Decoder) { command = try? Command(from: decoder) }
    }

    func read() -> [Command] {
        guard let data = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode([Readable].self, from: data) else { return [] }
        return saved.compactMap(\.command).filter { $0.verb == .start && $0.id?.isEmpty == false }.map { $0.sanitized() }
    }

    @discardableResult
    func write(_ commands: [Command]) -> Bool {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(commands).write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            return true
        } catch { return false }
    }
}
