import Foundation

/// Activities that start by themselves later on. Kept in a file, so a restart does not lose them.
public struct Schedule {
    public static let limit = 20
    /// An activity lasts eight hours. Whatever should have started longer ago is no news any more.
    static let tooLate: TimeInterval = 8 * 3600

    /// The first to come first.
    public private(set) var commands: [Command] = []
    private let file: URL

    public init(folder: URL) {
        file = folder.appendingPathComponent("scheduled.json")
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode([Readable].self, from: data) {
            commands = Array(saved.compactMap(\.command).filter { $0.verb == .start && $0.id != nil && $0.at != nil }.map { $0.sanitized() }.prefix(Self.limit))
        }
    }

    /// One plan that makes no sense, such as one of a later version, must not take the others along.
    private struct Readable: Decodable {
        var command: Command?
        init(from decoder: Decoder) { command = try? Command(from: decoder) }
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
    private func save() -> Bool {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(commands).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            return true
        } catch { return false }
    }
}
