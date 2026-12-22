import Foundation

/// Decides when the closed island makes way for a menu beside the notch. macOS does not tell where the menus of the
/// app in front end, so it goes by the pointer: someone who presses in the menu bar, or rests right beside the island,
/// wants what is there.
public struct Retreat {
    public enum Place: Equatable {
        /// On the island itself. That is never a reason to go.
        case island
        /// In the menu bar, close to the left side of the island or not, with the distance from the middle.
        case menuBar(near: Bool, x: CGFloat)
        case elsewhere
    }

    /// How close to the island counts.
    public static let reach: CGFloat = 90
    static let rest: TimeInterval = 0.25
    static let away: TimeInterval = 0.5
    /// Whoever is on the way to the island moves on. A hand at rest is never quite still.
    static let still: CGFloat = 10

    public private(set) var isActive = false
    private var resting: (since: TimeInterval, x: CGFloat)?
    private var wasOnIsland = false
    private var gone: TimeInterval?

    public init() {}

    /// Nothing to keep an eye on.
    public var isIdle: Bool { !isActive && (resting?.since ?? .infinity) == .infinity }

    public mutating func pressed(_ place: Place) {
        guard case .menuBar = place else { return }
        isActive = true
        resting = nil
        gone = nil
    }

    /// - Parameter menuOpen: only asked for when it matters, because the answer takes some work.
    public mutating func update(_ place: Place, menuOpen: () -> Bool, now: TimeInterval) {
        guard isActive else {
            guard case .menuBar(near: true, let x) = place else {
                resting = nil
                wasOnIsland = place == .island
                return
            }
            if let start = resting, abs(x - start.x) <= Self.still {
                if now - start.since >= Self.rest { pressed(place) }
            } else {
                // Someone who swiped a circle away is now beside the island without having gone anywhere.
                resting = (wasOnIsland ? .infinity : now, x)
                wasOnIsland = false
            }
            return
        }
        if case .menuBar = place { gone = nil; return }
        if menuOpen() { gone = nil; return }
        // Back to the notch: that is asking for the island.
        guard place != .island else { return stop() }
        guard let since = gone else { gone = now; return }
        if now - since >= Self.away { stop() }
    }

    public mutating func stop() {
        isActive = false
        resting = nil
        wasOnIsland = false
        gone = nil
    }
}
