import Foundation

/// Whether Eiland may hear the sound of an app. macOS has no way to ask: without permission everything seems to work,
/// but there is only perfect silence. Real music has that too for a moment, and so has a player whose own volume is all the way down.
public struct Hearing: Equatable {
    public enum Verdict: Equatable { case unsure, heard, refused }
    public enum Advice: Equatable { case goOn, startAgain, giveUp }

    /// So long an app has to play without one sound coming in.
    public static let patience: TimeInterval = 4
    /// Someone may have needed longer for the question of macOS, so once more soon. After that they may have changed their mind.
    public static let soon: TimeInterval = 30, pause: TimeInterval = 300

    public private(set) var verdict = Verdict.unsure
    private var silent: TimeInterval = 0
    private var last: Date?
    private var tries = 0
    private var refused: Date?
    private var refusals = 0

    public init() {}

    /// Called every second or so while the sound of an app is being followed.
    /// - Parameter sound: whether anything but silence ever came in.
    /// - Parameter plays: whether the app gives sound, as macOS sees it, and no question of macOS is on the screen.
    public mutating func look(sound: Bool, plays: Bool, now: Date) -> Advice {
        defer { last = now }
        if sound { (verdict, tries, silent, refusals) = (.heard, 0, 0, 0) }
        // Once is enough. After that, silence is just silence.
        guard verdict != .heard else { return .goOn }
        guard plays, let last else { return .goOn }
        // The Mac may have been asleep in between.
        silent += min(1.5, max(0, now.timeIntervalSince(last)))
        guard silent >= Self.patience else { return .goOn }
        silent = 0
        tries += 1
        // A tap from before the permission, or one that macOS lost along the way, can stay silent. A new one does not.
        guard tries > 1 else { return .startAgain }
        (verdict, refused) = (.refused, now)
        refusals += 1
        return .giveUp
    }

    /// The time that nobody listened does not count.
    public mutating func rest() { last = nil }

    /// Whether there is a reason to listen at all.
    public func mayTry(now: Date, after pause: TimeInterval? = nil) -> Bool {
        guard verdict == .refused, let refused else { return true }
        return now.timeIntervalSince(refused) >= pause ?? (refusals > 1 ? Self.pause : Self.soon)
    }

    /// Someone was at the switch in System Settings, or is looking at the button that leads there.
    public mutating func tryAgain() {
        guard verdict == .refused else { return }
        refused = .distantPast
        // Once more is enough, because this is a new one.
        (tries, silent) = (1, 0)
    }
}
