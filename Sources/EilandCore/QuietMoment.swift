import Foundation

/// Something that can wait comes only when things have been quiet for a while, and not in the first second of silence.
public struct QuietMoment {
    /// How long it has to be quiet.
    public let seconds: TimeInterval
    /// Nobody looked for longer than this, so the Mac was asleep. What was going on before that says nothing any more.
    static let gap: TimeInterval = 8
    private var since: Date?
    private var last: Date?

    public init(seconds: TimeInterval) { self.seconds = seconds }

    /// Asked again and again. True once it has been quiet all that time.
    public mutating func isHere(quiet: Bool, now: Date) -> Bool {
        defer { last = now }
        guard quiet else { since = nil; return false }
        // A clock that was set back starts over as well.
        if let last, !(0...Self.gap).contains(now.timeIntervalSince(last)) { since = nil }
        guard let since else { self.since = now; return seconds <= 0 }
        return now.timeIntervalSince(since) >= seconds
    }
}
