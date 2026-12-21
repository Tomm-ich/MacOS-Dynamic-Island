import CoreGraphics

/// The physical notch, or the virtual camera spot on a screen without one.
public struct NotchMetrics: Equatable {
    public var width: CGFloat
    public var height: CGFloat
    /// No notch: the island floats as a loose pill just below the top edge.
    public var floating: Bool
    public var topInset: CGFloat

    public init(width: CGFloat, height: CGFloat, floating: Bool, topInset: CGFloat = 0) {
        self.width = width
        self.height = height
        self.floating = floating
        self.topInset = topInset
    }
}

/// Outline of the island: how far it sticks out left and right of the notch, and how tall it is.
public struct IslandGeometry: Equatable {
    public var notchWidth: CGFloat
    public var leading: CGFloat
    public var trailing: CGFloat
    public var height: CGFloat
    public var topRadius: CGFloat
    public var bottomRadius: CGFloat

    public var width: CGFloat { leading + notchWidth + trailing }
    /// The notch stays put, so an uneven island shifts sideways.
    public var centerOffset: CGFloat { (trailing - leading) / 2 }

    public static func row(_ m: NotchMetrics, leading: CGFloat, trailing: CGFloat) -> IslandGeometry {
        IslandGeometry(notchWidth: m.width, leading: leading, trailing: trailing, height: m.height,
                       topRadius: m.floating ? m.height / 2 : 6,
                       bottomRadius: m.floating ? m.height / 2 : 11)
    }

    public static func panel(_ m: NotchMetrics, width: CGFloat, body: CGFloat) -> IslandGeometry {
        let side = max(0, (width - m.width) / 2)
        return IslandGeometry(notchWidth: m.width, leading: side, trailing: side, height: m.height + body,
                              topRadius: 10, bottomRadius: body > 100 ? 34 : 28)
    }

    public func grown(side: CGFloat, height extra: CGFloat) -> IslandGeometry {
        var g = self
        g.leading += side
        g.trailing += side
        g.height += extra
        g.bottomRadius += extra / 2
        return g
    }

    /// In a coordinate space with y down, where x = 0 is the middle of the notch and y = 0 the screen's top edge.
    public func rect(topInset: CGFloat) -> CGRect {
        CGRect(x: -notchWidth / 2 - leading, y: topInset, width: width, height: height)
    }

    public static func bubbleSize(_ m: NotchMetrics) -> CGFloat { m.floating ? m.height : m.height - 5 }

    public func bubbleRect(_ index: Int, metrics m: NotchMetrics) -> CGRect {
        let size = Self.bubbleSize(m)
        let gap: CGFloat = 8
        let right = notchWidth / 2 + trailing
        return CGRect(x: right + gap + CGFloat(index) * (size + gap),
                      y: m.topInset + (m.height - size) / 2, width: size, height: size)
    }
}
