import Foundation

/// Decides which changes of the network are worth telling. Knows nothing of the network itself, so it can be tested.
public struct NetworkWatch {
    public enum News: Equatable { case wifiOff, offline, online, hotspot }

    /// A short hiccup, such as walking from one access point to the next, is not worth a word.
    public static let patience: TimeInterval = 3
    /// After waking, a Mac always needs a moment to find its network again.
    public static let waking: TimeInterval = 10

    private var online: Bool?
    private var offlineSince: Date?
    private var toldOffline = false
    private var onHotspot = false
    private var wifi: Bool?
    private var wifiOffAt: Date?
    private var quietUntil = Date.distantPast

    public init() {}

    /// When to call `check`, if nothing happens before that.
    public var next: Date? {
        guard let since = offlineSince, !toldOffline else { return nil }
        return max(since.addingTimeInterval(Self.patience), quietUntil)
    }

    public mutating func fellAsleep(_ now: Date) { quietUntil = .distantFuture }
    public mutating func woke(_ now: Date) { quietUntil = now.addingTimeInterval(Self.waking) }

    public mutating func wifi(on: Bool, now: Date) -> News? {
        defer { wifi = on }
        guard let wifi, wifi != on else { return nil }
        if on { return nil }
        wifiOffAt = now
        return now >= quietUntil ? .wifiOff : nil
    }

    /// - Parameter shared: the connection goes through someone's phone.
    public mutating func path(online: Bool, shared: Bool, now: Date) -> News? {
        let before = self.online
        self.online = online
        guard online else {
            // Offline from the start is no change.
            if before == true { offlineSince = now }
            return nil
        }
        let wasOffline = toldOffline, joined = shared && !onHotspot
        (offlineSince, toldOffline, onHotspot) = (nil, false, shared)
        if joined, before != nil, now >= quietUntil { return .hotspot }
        return wasOffline ? .online : nil
    }

    public mutating func check(_ now: Date) -> News? {
        guard let since = offlineSince, !toldOffline, let next, now >= next else { return nil }
        onHotspot = false
        // Whoever turned Wi-Fi off knows why there is no internet, and has just been told.
        if wifi == false, let off = wifiOffAt, abs(off.timeIntervalSince(since)) < Self.patience + 2 { offlineSince = nil; return nil }
        toldOffline = true
        return .offline
    }
}
