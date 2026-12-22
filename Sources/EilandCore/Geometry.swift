import CoreGraphics

/// The physical notch, or the virtual camera spot on a screen without one.
public struct NotchMetrics: Equatable {
    public var width: CGFloat
    public var height: CGFloat
    /// No notch: the island floats as a loose pill just below the top edge.
    public var floating: Bool
    public var topInset: CGFloat
    /// The menu bar, usually a point taller than the notch.
    public var barHeight: CGFloat

    public init(width: CGFloat, height: CGFloat, floating: Bool, topInset: CGFloat = 0, barHeight: CGFloat? = nil) {
        self.width = width
        self.height = height
        self.floating = floating
        self.topInset = topInset
        self.barHeight = barHeight ?? height + topInset
    }

    /// For the picture or ring in the strip. The loose pill is lower.
    public var symbolSize: CGFloat { min(floating ? 18 : 22, height - 4) }
}

/// Outline of the island. At rest it is a strip in the menu bar. Open, it hangs from the top of the screen, or
/// floats just below it when there is no notch, over the menu bar.
public struct IslandGeometry: Equatable {
    public var notchWidth: CGFloat
    public var leading: CGFloat
    public var trailing: CGFloat
    /// Distance from the top of the screen.
    public var y: CGFloat
    public var height: CGFloat
    public var isPanel: Bool
    public var floating: Bool
    /// Of the small outward curves at the top corners. A loose island has none.
    public var topRadius: CGFloat
    public var bottomRadius: CGFloat
    /// How many round buttons hang loose under the island.
    public var looseTools = 0

    public var width: CGFloat { leading + notchWidth + trailing }
    /// The notch stays put, so an uneven island shifts sideways.
    public var centerOffset: CGFloat { (trailing - leading) / 2 }
    public var minX: CGFloat { -notchWidth / 2 - leading }
    public var maxX: CGFloat { notchWidth / 2 + trailing }

    public static func row(_ m: NotchMetrics, leading: CGFloat, trailing: CGFloat) -> IslandGeometry {
        IslandGeometry(notchWidth: m.width, leading: leading, trailing: trailing, y: m.topInset, height: m.height,
                       isPanel: false, floating: m.floating, topRadius: m.floating ? 0 : 6, bottomRadius: m.floating ? m.height / 2 : 12)
    }

    /// Nothing to show: the notch itself, or the bare pill.
    public static func idle(_ m: NotchMetrics) -> IslandGeometry {
        var g = row(m, leading: 0, trailing: 0)
        if !m.floating { (g.topRadius, g.bottomRadius) = (0, 9) }
        return g
    }

    /// - Parameter height: of all the black, so with a notch from the top of the screen.
    public static func panel(_ m: NotchMetrics, width: CGFloat, height: CGFloat) -> IslandGeometry {
        let side = max(0, (width - m.width) / 2)
        return IslandGeometry(notchWidth: m.width, leading: side, trailing: side, y: m.floating ? 6 : 0, height: height,
                              isPanel: true, floating: m.floating, topRadius: m.floating ? 0 : 10,
                              bottomRadius: m.floating ? min(44, height / 2) : min(42, 26 + height * 0.1))
    }

    public func grown(leading left: CGFloat, trailing right: CGFloat, height extra: CGFloat) -> IslandGeometry {
        var g = self
        g.leading += left
        g.trailing += right
        g.height += extra
        // From a notch it can only grow down, a loose island grows on all sides.
        if floating { g.y -= extra / 2 }
        g.bottomRadius += extra / 2
        return g
    }

    /// For the pointer, with x = 0 in the middle of the notch and y down from the top of the screen. Reaches up to
    /// the very edge, and down to the loose buttons, with the way there.
    public func contains(_ p: CGPoint) -> Bool {
        guard p.y >= -2 else { return false }
        if p.y <= y + height + 2 { return p.x >= minX && p.x <= maxX }
        return looseTools > 0 && looseToolsRect.insetBy(dx: -12, dy: -6).contains(p)
    }

    public static let looseToolSize: CGFloat = 30
    public static let looseToolGap: CGFloat = 8

    /// The row of round buttons under a loose island, in the middle.
    public var looseToolsRect: CGRect {
        let count = CGFloat(looseTools), width = count * Self.looseToolSize + max(0, count - 1) * Self.looseToolGap
        return CGRect(x: centerOffset - width / 2, y: y + height + Self.looseToolGap, width: width, height: Self.looseToolSize)
    }

    public static func bubbleSize(_ m: NotchMetrics) -> CGFloat { m.floating ? m.height : m.height - 4 }
    public static let bubbleGap: CGFloat = 8

    /// - Parameter index: 0 is the circle right beside the island.
    public func bubbleRect(_ index: Int, left: Bool = false, metrics m: NotchMetrics) -> CGRect {
        let size = Self.bubbleSize(m), out = Self.bubbleGap + CGFloat(index) * (size + Self.bubbleGap)
        return CGRect(x: left ? minX - out - size : maxX + out, y: m.topInset + (m.height - size) / 2, width: size, height: size)
    }
}

/// Divides the room between the notch and the first menu bar icon.
public struct StripLayout: Equatable {
    public enum Dot { case none, leading, trailing }

    public var leading: CGFloat
    public var trailing: CGFloat
    /// The activity shows only its essence, on the left of the notch.
    public var minimal: Bool
    /// How many of the circles fit on the right.
    public var bubbles: Int
    /// And how many stand on the left, when the right is full.
    public var leftBubbles: Int
    public var dot: Dot
    /// What is left on the right, for growing under the pointer.
    public var slack: CGFloat

    public static let dotWidth: CGFloat = 12
    /// On the left are the menus of the app in front, so no more than one circle goes there.
    public static let maxLeft = 1
    /// For the curve at the top corner, and a little air before the first icon.
    public static let margin: CGFloat = 8

    /// - Parameters:
    ///   - room: from the right edge of the notch to the first icon.
    ///   - minimalRoom: the same for an activity that shows only its essence, when the pill is smaller then.
    ///   - centered: without a notch the island stands in the middle together with its circles, so only half of
    ///     a circle counts on the right, and there is nothing to win on the left.
    ///   - small: only the essence, with one circle at most, however much room there is.
    public static func fit(leading: CGFloat, trailing: CGFloat, minimalLeading: CGFloat, bubbles: Int, bubbleSize: CGFloat,
                           dot: Bool, room: CGFloat, minimalRoom: CGFloat? = nil, centered: Bool = false, small: Bool = false) -> StripLayout {
        let share: CGFloat = centered ? 0.5 : 1, bubbles = small ? min(1, bubbles) : bubbles
        // Showing every activity matters more than showing one of them in full, as on iPhone. A circle goes to the
        // left only when nothing else makes it fit.
        for count in stride(from: bubbles, through: 0, by: -1) {
            for left in 0...min(centered ? 0 : maxLeft, count) {
                for minimal in small ? [true] : [false, true] {
                    for side in !dot ? [Dot.none] : centered ? [.trailing] : [.trailing, .leading] {
                        let width = minimal ? 0 : trailing, right = count - left
                        let used = width + share * ((side == .trailing ? dotWidth : 0) + CGFloat(right) * (bubbleSize + IslandGeometry.bubbleGap))
                        let slack = (minimal ? minimalRoom ?? room : room) - (used == 0 ? 0 : used + margin)
                        guard slack >= 0 else { continue }
                        return StripLayout(leading: minimal ? minimalLeading : leading, trailing: width, minimal: minimal,
                                           bubbles: right, leftBubbles: left, dot: side, slack: slack)
                    }
                }
            }
        }
        return StripLayout(leading: minimalLeading, trailing: 0, minimal: true, bubbles: 0, leftBubbles: 0,
                           dot: !dot ? .none : centered ? .trailing : .leading, slack: 0)
    }
}
