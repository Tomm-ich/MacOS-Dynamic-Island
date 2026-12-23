import Foundation

/// One version takes the place of another. The old version begins it and the new one ends it, so what they have to know
/// about each other is in a file. A small helper watches from the side: a new version that does not come to life cannot
/// put the old one back itself, and by then the old one may be gone too.
public struct UpdateSwap: Codable, Equatable, Sendable {
    public enum State: String, Codable, Sendable {
        /// They are about to change places, or are halfway.
        case replacing
        /// The new version stands there. Nobody has heard from it yet.
        case replaced
        /// The new version runs. It has to keep that up for a moment.
        case arrived
        /// All is well. Only the old version still has to be thrown away.
        case settled
        /// The old version could not open the new one.
        case failed
        /// The old version is back.
        case undone
    }

    public private(set) var id = UUID()
    public let from: String, to: String
    public let app: URL
    /// The old version, hidden beside the new one. There it needs no room and no time to come back.
    public let backup: URL
    let old: pid_t
    private var new: pid_t?
    public private(set) var state = State.replacing
    public private(set) var began = Date()
    /// The new version really stood there before the old one came back. Without that nothing can be said about it.
    public private(set) var wasTried = false
    /// How many seconds each step may take.
    var patience: Double

    public init(from: String, to: String, app: URL, patience: Double = 20) {
        (self.from, self.to, self.app, self.patience, old) = (from, to, app, patience, getpid())
        // Without .app at the end, so that macOS does not take it for a second Eiland.
        backup = app.deletingLastPathComponent().appendingPathComponent(".Eiland-\(from)-\(id.uuidString.prefix(8))", isDirectory: true)
    }

    /// How long the helper waits for the step after this one. The first start of an app can take an old and busy Mac a
    /// while. And a new version only settles after it ran for some time, which one day may be longer than it is now: the
    /// helper always comes from the version before.
    private func seconds(after state: State) -> Double {
        switch state {
        case .replaced: patience * 3
        case .arrived: patience * 30
        default: patience
        }
    }

    // MARK: On paper

    private static func file(_ folder: URL) -> URL { folder.appendingPathComponent("updating.json") }

    public static func read(_ folder: URL) -> UpdateSwap? {
        (try? Data(contentsOf: file(folder))).flatMap { try? JSONDecoder().decode(Self.self, from: $0) }
    }

    public mutating func move(to state: State, in folder: URL) throws {
        self.state = state
        if state == .arrived { new = getpid() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(self).write(to: Self.file(folder), options: .atomic)
    }

    /// This is over, and nobody has to do anything about it any more.
    public static func forget(_ folder: URL) { try? FileManager.default.removeItem(at: file(folder)) }

    // MARK: The old version

    /// Whether this app can be replaced without asking anyone for anything: no password, and no question of macOS either.
    public static func canReplace(_ app: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
        let path = app.path, folder = app.deletingLastPathComponent().path
        // First what the path says, because looking into some of these folders is what makes macOS ask. Other disks also
        // cover the disk image it came in, and macOS runs an app that was never moved from a copy in a hidden place.
        let shut = ["Desktop", "Documents", "Downloads", "Library/Mobile Documents"].map { home.path + "/" + $0 + "/" } + ["/Volumes/"]
        guard app.pathExtension == "app", !path.contains("/AppTranslocation/"), !shut.contains(where: path.hasPrefix) else { return false }
        var info = stat(), disk = statfs()
        // Someone else's app is theirs, and a link means that it really is somewhere else.
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR, info.st_uid == getuid() else { return false }
        guard statfs(path, &disk) == 0, disk.f_flags & UInt32(MNT_RDONLY) == 0 else { return false }
        return access(folder, W_OK) == 0 && access(path, W_OK) == 0
    }

    /// Changes places. From here on the helper takes care that there is always a version that works.
    public mutating func replace(with new: URL, in folder: URL, helper: () throws -> Void) throws {
        try move(to: .replacing, in: folder)
        do {
            // Before anything changes: without it there is no way back.
            try helper()
            _ = try FileManager.default.replaceItemAt(app, withItemAt: new, backupItemName: backup.lastPathComponent,
                                                      options: [.withoutDeletingBackupItem, .usingNewMetadataOnly])
            try move(to: .replaced, in: folder)
        } catch {
            try? move(to: .failed, in: folder)
            throw error
        }
    }

    // MARK: The new version

    /// The new version works, so the old one can go.
    public mutating func settle(in folder: URL) {
        // First on paper. An old version that is half gone must never come back.
        guard (try? move(to: .settled, in: folder)) != nil else { return }
        try? FileManager.default.removeItem(at: backup)
        Self.forget(folder)
    }

    // MARK: The helper

    /// Starts the command inside the app, which will watch.
    public static func startHelper(_ tool: URL, for folder: URL) throws {
        let process = Process()
        process.executableURL = tool
        process.arguments = ["guard-update", folder.path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    /// Returns when there is nothing left to watch, with true when the old version had to come back.
    /// - Parameter open: opens an app, for when nobody is left that runs.
    @discardableResult
    public static func watch(_ folder: URL, open: (URL) -> Void = open) -> Bool {
        guard let first = read(folder) else { return false }
        var seen = first.state, left = first.seconds(after: seen)
        // Counted and not read from the clock: a Mac that sleeps in between is not a version that hangs.
        while true {
            usleep(100_000)
            left -= 0.1
            guard let now = read(folder), now.id == first.id, now.state != .settled, now.state != .undone else { return false }
            if now.state != seen { (seen, left) = (now.state, first.seconds(after: now.state)) }
            let isLost = switch now.state {
            case .failed: true
            case .replacing: !isAlive(now.old)
            case .arrived: !isAlive(now.new)
            default: false
            }
            guard isLost || left <= 0 else { continue }
            // It may have been done in the very last moment, and then have quit.
            guard let last = read(folder), last.state == now.state, last.id == now.id else { continue }
            return last.undo(folder, open)
        }
    }

    private func undo(_ folder: URL, _ open: (URL) -> Void) -> Bool {
        var now = self
        // Only what Eiland itself put beside the app may take its place.
        let isOurs = backup.lastPathComponent.hasPrefix(".Eiland-") && backup.deletingLastPathComponent().path == app.deletingLastPathComponent().path
        let files = FileManager.default, moved = isOurs && files.fileExists(atPath: backup.path)
        if moved {
            // Stuck, or it would go on with files that are gone.
            Self.stop(everythingIn: app, except: old)
            do {
                if files.fileExists(atPath: app.path) {
                    _ = try files.replaceItemAt(app, withItemAt: backup, options: .usingNewMetadataOnly)
                } else {
                    try files.moveItem(at: backup, to: app)
                }
            } catch { return false }
        }
        now.wasTried = moved
        try? now.move(to: .undone, in: folder)
        if !Self.isAlive(old) { open(app) }
        return moved
    }

    /// In the background, and also when macOS thinks that it runs already.
    public static func open(_ app: URL) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-n", "-g", app.path]
        try? process.run()
        process.waitUntilExit()
    }

    static func isAlive(_ process: pid_t?) -> Bool {
        guard let process, process > 0 else { return false }
        return kill(process, 0) == 0 || errno == EPERM
    }

    private static func stop(everythingIn app: URL, except old: pid_t) {
        guard let real = realpath(app.path, nil) else { return }
        let inside = String(cString: real) + "/"
        free(real)
        var all = [pid_t](repeating: 0, count: 8192)
        let count = Int(proc_listallpids(&all, Int32(all.count * MemoryLayout<pid_t>.size)))
        let found = all.prefix(max(0, count)).filter { process in
            guard process > 0, process != old, process != getpid() else { return false }
            var path = [CChar](repeating: 0, count: 4096)
            return proc_pidpath(process, &path, UInt32(path.count)) > 0 && String(cString: path).hasPrefix(inside)
        }
        found.forEach { kill($0, SIGTERM) }
        for _ in 0..<10 where found.contains(where: isAlive) { usleep(100_000) }
        found.filter(isAlive).forEach { kill($0, SIGKILL) }
    }
}
