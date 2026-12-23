import AppKit
import EilandCore

/// Carries out what someone wants with the files they dropped: one after another, and each drop with a report of its own.
/// Keeps nothing: once it is done, it has forgotten about them.
@MainActor
final class FileWork: NSObject, NSSharingServiceDelegate {
    /// Everything that is still to do, as one activity.
    struct Summary: Equatable {
        var action: FileAction
        var name: String
        var number: Int
        var count: Int
        var progress: Double
    }

    var onChange: (Summary?) -> Void = { _ in }
    var onDone: (FileReport) -> Void = { _ in }
    /// Before a panel of macOS asks where to save.
    var onAsk: () -> Void = {}
    private(set) var summary: Summary? { didSet { if summary != oldValue { onChange(summary) } } }

    /// Replaceable, because a test must not really send, open or ask anything.
    lazy var share: ([URL]) -> Bool = { [weak self] in self?.airDrop($0) ?? false }
    var reveal: ([URL]) -> Void = { NSWorkspace.shared.activateFileViewerSelecting($0) }
    /// Where to save when it cannot be next to the original. For one file with a name, for more only a folder.
    lazy var ask: (_ name: String, _ count: Int, _ folder: URL) async -> URL? = { [weak self] in await self?.panel($0, $1, $2) }

    private struct Drop { var files: [URL], action: FileAction }
    private var waiting: [Drop] = []
    private var work: Task<Void, Never>?
    private var done = 0, total = 0
    /// Hidden folders where something is being made.
    private var workshops: Set<URL> = []
    private var service: NSSharingService?
    private var lastApp: NSRunningApplication?

    var isBusy: Bool { work != nil }

    func start(_ files: [URL], _ action: FileAction) {
        guard !files.isEmpty, action != .airDrop else { return }
        waiting.append(Drop(files: files, action: action))
        total += files.count
        if work == nil { work = Task { [weak self] in await self?.run() } }
        if var now = summary { now.count = total; summary = now }
    }

    /// Everything that is not finished yet, as if it was never dropped.
    func cancel() {
        work?.cancel()
        reset()
    }

    /// Eiland quits, so nobody comes back to clean up.
    func quit() {
        cancel()
        workshops.forEach { try? FileManager.default.removeItem(at: $0) }
    }

    private func reset() {
        (work, waiting, done, total) = (nil, [], 0, 0)
        summary = nil
    }

    private func run() async {
        // A long film goes on when nobody is at the Mac, and macOS does not slow it down because Eiland has no window.
        let awake = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Working on files")
        defer { ProcessInfo.processInfo.endActivity(awake) }
        while !waiting.isEmpty {
            let drop = waiting.removeFirst()
            let report = await carryOut(drop)
            // Called off. By now there may be a new one, which is none of our business.
            guard !Task.isCancelled else { return }
            if let report { onDone(report) }
        }
        reset()
    }

    /// Nil when it was called off, also in the panel.
    private func carryOut(_ drop: Drop) async -> FileReport? {
        show(drop, 0, 0)
        let folders = Set(drop.files.map { $0.deletingLastPathComponent() })
        let shut = await Self.shut(folders)
        var elsewhere: URL?
        let homeless = drop.files.filter { shut.contains($0.deletingLastPathComponent()) }
        if let first = homeless.first {
            onAsk()
            let kind: FileKind = if case .convert(let wanted) = drop.action { wanted } else { FileKind(first) }
            let name = FileRules.name(for: first.lastPathComponent, drop.action, suffix: kind.suffix) { _ in false }
            elsewhere = await ask(name, homeless.count, first.deletingLastPathComponent())
            guard !Task.isCancelled else { return nil }
            guard elsewhere != nil else { done += drop.files.count; return nil }
        }
        // Everything is made out of sight, on the same disk as where it will be. So it appears in one go, or not at all.
        var own: [URL: URL] = [:], results: [FileReport.Result] = [], made: [(index: Int, new: URL, folder: URL, name: String?)] = []
        defer {
            own.values.forEach { try? FileManager.default.removeItem(at: $0) }
            workshops.subtract(own.values)
        }
        for (index, file) in drop.files.enumerated() {
            show(drop, index, 0)
            let before = FileMaker.size(file)
            var place = (folder: file.deletingLastPathComponent(), name: String?.none)
            if shut.contains(place.folder), let elsewhere {
                place = homeless.count == 1 ? (elsewhere.deletingLastPathComponent(), elsewhere.lastPathComponent) : (elsewhere, nil)
            }
            var outcome = FileReport.Outcome.noSmaller
            do {
                guard FileManager.default.fileExists(atPath: file.path) else { throw FileFailure.gone }
                let workshop = try own[place.folder] ?? FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: place.folder, create: true)
                own[place.folder] = workshop
                workshops.insert(workshop)
                let bench = workshop.appendingPathComponent("\(index)", isDirectory: true)
                try FileManager.default.createDirectory(at: bench, withIntermediateDirectories: false)
                let new = try await FileMaker.make(file, drop.action, in: bench) { [weak self] part in
                    Task { @MainActor in self?.moved(file, index, part, drop) }
                }
                if let new { made.append((index, new, place.folder, place.name)) }
            } catch {
                outcome = .failed(error as? FileFailure ?? .notSaved)
            }
            guard !Task.isCancelled else { return nil }
            results.append(.init(name: file.lastPathComponent, bytes: before, outcome: outcome))
            done += 1
        }
        for one in made {
            let bytes = FileMaker.size(one.new)
            do {
                let file = try Self.place(one.new, in: one.folder, for: drop.files[one.index], drop.action, called: one.name)
                results[one.index].outcome = .made(file, bytes: bytes)
            } catch { results[one.index].outcome = .failed(FileMaker.failure(error) as? FileFailure == .diskFull ? .diskFull : .notSaved) }
        }
        return FileReport(action: drop.action, results: results)
    }

    /// The number on screen moves in whole percents, so that it is not drawn again for nothing.
    private func show(_ drop: Drop, _ index: Int, _ part: Double) {
        guard !Task.isCancelled, total > 0 else { return }
        let whole = (Double(done) + min(1, max(0, part))) / Double(total)
        let progress = max((whole * 100).rounded(.down) / 100, summary?.count == total ? summary?.progress ?? 0 : 0)
        summary = Summary(action: drop.action, name: drop.files[index].lastPathComponent, number: min(total, done + 1), count: total, progress: progress)
    }

    /// News from the file itself, which may arrive when that is already done or called off.
    private func moved(_ file: URL, _ index: Int, _ part: Double, _ drop: Drop) {
        guard work != nil, summary?.name == file.lastPathComponent, summary?.number == done + 1 else { return }
        show(drop, index, part)
    }

    /// Next to the original, under a name that is free. Never over something else, not even when that appeared just now.
    nonisolated private static func place(_ new: URL, in folder: URL, for original: URL, _ action: FileAction, called name: String?) throws -> URL {
        for _ in 0..<100 {
            let isTaken = { (name: String) in
                var info = stat()
                return lstat(folder.appendingPathComponent(name).path, &info) == 0
            }
            let free = if let name { FileRules.free((name as NSString).deletingPathExtension, new.pathExtension, isTaken) }
                else { FileRules.name(for: original.lastPathComponent, action, suffix: new.pathExtension, isTaken: isTaken) }
            let file = folder.appendingPathComponent(free)
            if renamex_np(new.path, file.path, UInt32(RENAME_EXCL)) == 0 { return file }
            switch errno {
            case EEXIST: continue
            // Some disks do not know that way. The name was free a moment ago, and this refuses a taken one as well.
            case ENOTSUP, EINVAL: try FileManager.default.moveItem(at: new, to: file); return file
            default: throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            }
        }
        throw FileFailure.notSaved
    }

    /// The folders where nothing can be added. Looking inside lets macOS ask now whether Eiland may, and not after a long film.
    nonisolated private static func shut(_ folders: Set<URL>) async -> Set<URL> {
        folders.filter { folder in
            // Gone is something else than shut.
            if let open = opendir(folder.path) { closedir(open) } else if errno == EPERM { return true } else if errno == ENOENT { return false }
            return access(folder.path, W_OK) != 0
        }
    }

    // MARK: Panels of macOS

    private func panel(_ name: String, _ count: Int, _ folder: URL) async -> URL? {
        let panel = count == 1 ? NSSavePanel() : NSOpenPanel()
        let place = FileManager.default.displayName(atPath: folder.path)
        panel.message = tr("Eiland cannot save in “\(place)”. Choose another folder.", "Eiland kan niet bewaren in “\(place)”. Kies een andere map.")
        panel.canCreateDirectories = true
        if let open = panel as? NSOpenPanel {
            (open.canChooseFiles, open.canChooseDirectories) = (false, true)
            open.prompt = tr("Save Here", "Bewaar hier")
        } else {
            panel.nameFieldStringValue = name
        }
        takeOver()
        defer { giveBack() }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { answer in
                panel.begin { answer.resume(returning: $0 == .OK ? panel.url : nil) }
            }
        } onCancel: { Task { @MainActor in panel.cancel(nil) } }
    }

    private func airDrop(_ files: [URL]) -> Bool {
        guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: files) else { return false }
        service.delegate = self
        self.service = service
        takeOver()
        service.perform(withItems: files)
        return true
    }

    /// Eiland has no windows, so without this a panel opens behind the app in front.
    private func takeOver() {
        lastApp = NSWorkspace.shared.frontmostApplication
        NSApp.activate(ignoringOtherApps: true)
    }

    private func giveBack() {
        guard NSApp.isActive, let lastApp, lastApp != .current, !lastApp.isTerminated else { return }
        NSApp.yieldActivation(to: lastApp)
        lastApp.activate(from: .current)
    }

    private func shared() { service = nil; giveBack() }
    nonisolated func sharingService(_ service: NSSharingService, didShareItems items: [Any]) { Task { @MainActor in self.shared() } }
    nonisolated func sharingService(_ service: NSSharingService, didFailToShareItems items: [Any], error: Error) { Task { @MainActor in self.shared() } }
}
