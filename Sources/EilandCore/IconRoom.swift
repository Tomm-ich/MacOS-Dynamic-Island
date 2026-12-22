import CoreGraphics

/// The room the island wants in the menu bar, measured from the middle of the screen.
public struct IconNeed: Equatable, Sendable {
    /// The icons may begin here.
    public var right: CGFloat
    /// What makes room has to reach at least to here: the right side of the notch, which is on the right of the
    /// middle, or the left end of a loose pill.
    public var left: CGFloat
    /// An open island may lie over the « of macOS. A closed one may not: it is the way to the hidden icons.
    public var coversButton: Bool

    public init(right: CGFloat, left: CGFloat, coversButton: Bool = false) {
        self.right = right
        self.left = left
        self.coversButton = coversButton
    }
}

extension StripLayout {
    /// What a closed island needs on the right of the notch to show everything in full.
    /// - Parameter share: how much of the dot and the circles is on the right. Half, for a pill that stays in the middle with them.
    public static func wanted(trailing: CGFloat, bubbles: Int, bubbleSize: CGFloat, dot: Bool, share: CGFloat = 1) -> CGFloat {
        let used = trailing + share * ((dot ? dotWidth : 0) + CGFloat(bubbles) * (bubbleSize + IslandGeometry.bubbleGap))
        return used == 0 ? 0 : used + margin
    }
}

/// Looks for the place in the row of icons where a spacer frees enough room. macOS wants a "preferred position" for
/// it, but only roughly keeps to that: it puts a new icon between two others. So this starts too far to the left and
/// goes to the right until it is enough. Distances are from the right edge of the screen, where the row starts.
public struct SpacerSearch {
    /// How wide the « is that macOS 27 shows beside the icons when some are hidden.
    public static let button: CGFloat = 43
    /// About as wide as one icon.
    static let step: CGFloat = 40
    static let limit = 8
    /// Hiding something this much wider than needed, such as an icon with a long text, is too high a price.
    static let waste: CGFloat = 120

    public let target: CGFloat
    /// When the icons come no further than this, the island can already show something in full.
    public let decent: CGFloat
    public private(set) var position: CGFloat
    private var before: (position: CGFloat, reach: CGFloat)?
    private var tries = 1
    private var settled = false

    /// - Parameters:
    ///   - target: the icons may come this far.
    ///   - start: the first place to try, from `start(target:offset:)` or from the last time.
    public init(target: CGFloat, decent: CGFloat, start: CGFloat) {
        self.target = target
        self.decent = decent
        position = start
    }

    /// In tens, so there are only a few places, each with a name of its own.
    /// - Parameter offset: how much further to the left than its preferred position macOS puts an icon, more or less.
    public static func start(target: CGFloat, offset: CGFloat) -> CGFloat { max(0, ((target - offset) / 10).rounded() * 10) }

    /// - Parameter reach: how far the icons, and the « if there is one, come with the spacer in this place.
    /// - Returns: whether the spacer has to move to another `position`.
    public mutating func moves(after reach: CGFloat) -> Bool {
        guard !settled else { return false }
        if reach <= target {
            settled = true
            guard let before, before.reach <= decent, target - reach > Self.waste else { return false }
            position = before.position
            return true
        }
        guard tries < Self.limit, position > 0 else { settled = true; return false }
        tries += 1
        before = (position, reach)
        position = max(0, position - Self.step)
        return true
    }

}
