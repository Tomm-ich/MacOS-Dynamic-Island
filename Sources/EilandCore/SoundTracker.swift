import Foundation

/// What kind of app plays sound, as far as that says something. Everything else is left out: games, calls, the
/// sounds of macOS itself, and whatever has nothing to do with playing.
public enum SoundKind: Equatable, Sendable {
    case web, film, music, podcast

    /// - Parameter category: what the app calls itself, as in the App Store.
    /// - Parameter browsers: every app that opens a web page.
    public static func of(_ app: String, category: String?, browsers: Set<String>) -> SoundKind? {
        // QuickTime Player is in that list because it can record too.
        if let caller = CallTracker.app(app), !caller.isRecorder { return nil }
        if app == "com.apple.podcasts" { return .podcast }
        // A site that was made into an app of its own carries the name of the browser in front.
        if browsers.contains(where: { app == $0 || app.hasPrefix($0 + ".") }) { return .web }
        switch category {
        case "public.app-category.video", "public.app-category.entertainment": return .film
        case "public.app-category.music": return .music
        case "public.app-category.podcasts": return .podcast
        default: return nil
        }
    }
}

/// Which apps have played sound for long enough to show, and which have been quiet for long enough to leave.
public struct SoundTracker {
    /// A sound shorter than this is a signal, and nobody wants to press pause for that.
    public static let patience: TimeInterval = 1.5
    /// A film that loads, or the step to the next one, is no end.
    public static let grace: TimeInterval = 2

    /// Those that show, the one that began last at the end.
    public private(set) var playing: [String] = []
    /// Everyone who makes sound at this very moment.
    public private(set) var sounding: Set<String> = []
    private var began: [String: Date] = [:]
    private var stopped: [String: Date] = [:]

    public init() {}

    /// Returns when to look again, if nothing happens before that.
    @discardableResult
    public mutating func update(_ apps: Set<String>, now: Date) -> Date? {
        sounding = apps
        for app in apps where began[app] == nil { began[app] = now }
        for app in began.keys where !apps.contains(app) && !playing.contains(app) { began[app] = nil }
        for app in playing { stopped[app] = apps.contains(app) ? nil : stopped[app] ?? now }
        for (app, since) in stopped where now.timeIntervalSince(since) >= Self.grace {
            playing.removeAll { $0 == app }
            (began[app], stopped[app]) = (nil, nil)
        }
        let waiting = began.filter { !playing.contains($0.key) }.sorted { ($0.value, $0.key) < ($1.value, $1.key) }
        var next: [Date] = stopped.values.map { $0.addingTimeInterval(Self.grace) }
        for (app, since) in waiting {
            if now.timeIntervalSince(since) >= Self.patience { playing.append(app) } else { next.append(since.addingTimeInterval(Self.patience)) }
        }
        return next.min()
    }
}
