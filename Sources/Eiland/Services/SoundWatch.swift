import AppKit
import EilandCore

/// Knows which apps play sound that is worth showing. It only hears from macOS who plays, and never listens itself.
@MainActor
final class SoundWatch {
    /// Who shows, the one that began last at the end, and who makes sound at this very moment.
    var onChange: (_ playing: [String], _ sounding: Set<String>) -> Void = { _, _ in }
    /// Replaceable, because a test must not look at what plays on the Mac it runs on.
    var active: ([SoundProcess]) -> [SoundProcess] = { $0 }
    /// Who plays and who records, as macOS told last. While there is any sound, that is less than a second ago.
    private var known: [SoundProcess] = []
    var kindOf: (String) -> SoundKind? = SoundWatch.kind
    /// What an app is does not change while it runs.
    private var kinds: [String: SoundKind?] = [:]
    private var tracker = SoundTracker()
    private var next: Task<Void, Never>?

    func kind(_ app: String) -> SoundKind? {
        if let known = kinds[app] { return known }
        let kind = kindOf(app)
        kinds[app] = .some(kind)
        return kind
    }

    func heard(_ processes: [SoundProcess]) {
        known = processes
        look()
    }

    func look() {
        next?.cancel()
        let users = active(known).filter { !$0.app.isEmpty && $0.pid != getpid() }
        // Whoever records is busy with something else, such as a call in the browser.
        let recording = Set(users.filter(\.records).map(\.app))
        let apps = Set(users.filter(\.plays).map(\.app)).subtracting(recording).filter { kind($0) != nil }
        let again = tracker.update(apps, now: Date())
        next = again.map { moment in
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(max(0, moment.timeIntervalSinceNow) + 0.03))
                if !Task.isCancelled { self?.look() }
            }
        }
        onChange(tracker.playing, tracker.sounding)
    }

    func forget() {
        next?.cancel()
        (tracker, known) = (SoundTracker(), [])
    }

    private static func kind(_ app: String) -> SoundKind? {
        guard app != Bundle.main.bundleIdentifier, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) else { return nil }
        let web = URL(string: "https://example.com").map(NSWorkspace.shared.urlsForApplications(toOpen:)) ?? []
        let category = Bundle(url: url)?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String
        return SoundKind.of(app, category: category, browsers: Set(web.compactMap { Bundle(url: $0)?.bundleIdentifier }))
    }
}
