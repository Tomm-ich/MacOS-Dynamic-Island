import EilandCore
import Foundation

/// Follows downloads of Safari, Firefox, Chrome and other apps. They share their progress with macOS, which is how
/// Finder shows a bar under the file. Listening to that needs no access to the files themselves.
@MainActor
final class DownloadMonitor {
    /// Everything that is coming in right now, as one activity.
    struct Summary: Equatable {
        var count: Int
        /// nil when the browser has not settled on a name yet.
        var name: String?
        var file: URL?
        /// nil when the server does not say how much there is to come.
        var progress: Double?
        var received: Int64
        var total: Int64?
    }

    var onChange: (Summary?) -> Void = { _ in }
    var onFinish: (_ name: String?, _ file: URL?) -> Void = { _, _ in }
    private var active: [(id: UUID, progress: Progress, since: Date)] = []
    private var token: Any?
    private var timer: Timer?
    private var shown: Summary?

    static var folder: URL? {
        if let other = ProcessInfo.processInfo.environment["EILAND_DOWNLOADS"] { return URL(fileURLWithPath: other, isDirectory: true) }
        return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
    }

    func start() {
        guard token == nil, let folder = Self.folder else { return }
        token = Progress.addSubscriber(forFileURL: folder) { [weak self] progress in
            guard Self.isDownload(progress) else { return nil }
            let id = UUID()
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.began(id, progress) } }
            return {
                let done = progress.isFinished || progress.fractionCompleted >= 1
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.ended(id, done: done) } }
            }
        }
    }

    func stop() {
        if let token { Progress.removeSubscriber(token) }
        token = nil
        active = []
        refresh()
    }

    /// AirDrop calls it receiving. Copying in Finder is something else.
    nonisolated private static func isDownload(_ progress: Progress) -> Bool {
        let value = progress.userInfo[.fileOperationKindKey]
        let kind = value as? Progress.FileOperationKind ?? (value as? String).map(Progress.FileOperationKind.init(rawValue:))
        return kind == .downloading || kind == .receiving
    }

    private static func file(_ progress: Progress) -> URL? { progress.fileURL ?? progress.userInfo[.fileURLKey] as? URL }

    private func began(_ id: UUID, _ progress: Progress) {
        active.append((id, progress, Date()))
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func ended(_ id: UUID, done: Bool) {
        guard let index = active.firstIndex(where: { $0.id == id }) else { return }
        let progress = active.remove(at: index).progress
        refresh()
        let file = Self.file(progress).flatMap { url in
            downloadName(url.lastPathComponent).map { url.deletingLastPathComponent().appendingPathComponent($0) }
        }
        if done { return onFinish(file?.lastPathComponent, file) }
        // Firefox stops counting somewhat before the end, so look whether everything is there. If not, it was
        // cancelled or went wrong, which the browser itself tells.
        let expected = max(progress.totalUnitCount, progress.completedUnitCount, 1)
        guard let file else { return }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.3))
            guard let self, self.token != nil, Self.size(file) >= expected else { return }
            self.onFinish(file.lastPathComponent, file)
        }
    }

    /// Asks for the size of this one file. macOS allows that without permission for the folder.
    private static func size(_ file: URL) -> Int64 {
        var info = stat()
        return stat(file.path, &info) == 0 ? Int64(info.st_size) : 0
    }

    private func refresh() {
        if active.isEmpty { timer?.invalidate(); timer = nil }
        // Something small is there before anyone could look at a progress bar.
        let list = active.filter { Date().timeIntervalSince($0.since) > 0.5 }.map(\.progress)
        var new: Summary?
        if !list.isEmpty {
            let sized = list.allSatisfy { $0.totalUnitCount > 0 }
            let received = list.reduce(0) { $0 + max(0, $1.completedUnitCount) }, total = list.reduce(0) { $0 + $1.totalUnitCount }
            let file = list.count == 1 ? Self.file(list[0]) : nil
            new = Summary(count: list.count, name: file.flatMap { downloadName($0.lastPathComponent) }, file: file,
                          progress: sized ? min(1, Double(received) / Double(total)) : nil,
                          received: received, total: sized ? total : nil)
        }
        guard new != shown else { return }
        shown = new
        onChange(new)
    }
}
