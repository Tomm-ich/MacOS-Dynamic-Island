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

    /// For the picture or ring in the strip. A Mac without a notch has a lower menu bar.
    public var symbolSize: CGFloat { min(22, height - 4) }
}

/// Outline of the island. At rest it is a strip in the menu bar. Open, it hangs below the menu bar, joined to the
/// notch by a neck as wide as the notch itself, so the icons beside it stay in view and can be clicked.
public struct IslandGeometry: Equatable {
    public var notchWidth: CGFloat
    public var leading: CGFloat
    public var trailing: CGFloat
    /// Distance from the top of the screen.
    public var y: CGFloat
    public var height: CGFloat
    /// How far down the island the wide part starts. 0 for a strip, and for a loose pill, which has no neck.
    public var shoulder: CGFloat
    public var isPanel: Bool
    public var topRadius: CGFloat
    public var bottomRadius: CGFloat

    public var width: CGFloat { leading + notchWidth + trailing }
    /// The notch stays put, so an uneven island shifts sideways.
    public var centerOffset: CGFloat { (trailing - leading) / 2 }
    public var minX: CGFloat { -notchWidth / 2 - leading }
    public var maxX: CGFloat { notchWidth / 2 + trailing }

    /// Between the menu bar and an open island.
    public static let gap: CGFloat = 6

    public static func row(_ m: NotchMetrics, leading: CGFloat, trailing: CGFloat) -> IslandGeometry {
        IslandGeometry(notchWidth: m.width, leading: leading, trailing: trailing, y: m.topInset, height: m.height,
                       shoulder: 0, isPanel: false,
                       topRadius: m.floating ? m.height / 2 : 6,
                       bottomRadius: m.floating ? m.height / 2 : 11)
    }

    public static func panel(_ m: NotchMetrics, width: CGFloat, body: CGFloat) -> IslandGeometry {
        let side = max(0, (width - m.width) / 2), start = m.barHeight + gap
        return IslandGeometry(notchWidth: m.width, leading: side, trailing: side, y: m.floating ? start : 0,
                              height: m.floating ? body : start + body, shoulder: m.floating ? 0 : start, isPanel: true,
                              topRadius: 6, bottomRadius: body > 100 ? 32 : min(28, body / 2))
    }

    public func grown(leading left: CGFloat, trailing right: CGFloat, height extra: CGFloat) -> IslandGeometry {
        var g = self
        g.leading += left
        g.trailing += right
        g.height += extra
        g.bottomRadius += extra / 2
        return g
    }

    /// For the pointer, with x = 0 in the middle of the notch and y down from the top of the screen. Reaches up to
    /// the very edge. Beside the neck clicks belong to the menu bar.
    public func contains(_ p: CGPoint) -> Bool {
        guard p.y >= -2, p.y <= y + height + 2 else { return false }
        if isPanel, p.y < y + shoulder { return abs(p.x) <= notchWidth / 2 }
        return p.x >= minX && p.x <= maxX
    }

    public static func bubbleSize(_ m: NotchMetrics) -> CGFloat { m.floating ? m.height : m.height - 5 }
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
    static let margin: CGFloat = 8

    /// - Parameters:
    ///   - room: from the right edge of the notch to the first icon.
    ///   - minimalRoom: the same for an activity that shows only its essence, when the pill is smaller then.
    public static func fit(leading: CGFloat, trailing: CGFloat, minimalLeading: CGFloat, bubbles: Int, bubbleSize: CGFloat,
                           dot: Bool, room: CGFloat, minimalRoom: CGFloat? = nil) -> StripLayout {
        // Showing every activity matters more than showing one of them in full, as on iPhone. A circle goes to the
        // left only when nothing else makes it fit.
        for count in stride(from: bubbles, through: 0, by: -1) {
            for left in 0...min(maxLeft, count) {
                for minimal in [false, true] {
                    for side in dot ? [Dot.trailing, .leading] : [.none] {
                        let width = minimal ? 0 : trailing, right = count - left
                        let used = width + (side == .trailing ? dotWidth : 0) + CGFloat(right) * (bubbleSize + IslandGeometry.bubbleGap)
                        let slack = (minimal ? minimalRoom ?? room : room) - (used == 0 ? 0 : used + margin)
                        guard slack >= 0 else { continue }
                        return StripLayout(leading: minimal ? minimalLeading : leading, trailing: width, minimal: minimal,
                                           bubbles: right, leftBubbles: left, dot: side, slack: slack)
                    }
                }
            }
        }
        return StripLayout(leading: minimalLeading, trailing: 0, minimal: true, bubbles: 0, leftBubbles: 0,
                           dot: dot ? .leading : .none, slack: 0)
    }
}
