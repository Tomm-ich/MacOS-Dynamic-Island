import CoreGraphics

/// What matters about a screen. The self test makes some up.
public struct Display: Equatable {
    /// Stays the same when the screen is connected again.
    public var id: String
    /// As AppKit counts: up from the bottom of the main screen.
    public var frame: CGRect
    /// The height of the menu bar. Nothing when it hides by itself.
    public var bar: CGFloat
    /// The camera housing, if there is one.
    public var notch: CGSize?

    public init(id: String, frame: CGRect, bar: CGFloat, notch: CGSize? = nil) {
        self.id = id
        self.frame = frame
        self.bar = bar
        self.notch = notch
    }

    /// - Parameter floating: a loose island, also when there is a notch.
    public func metrics(floating: Bool = false) -> NotchMetrics {
        if let notch, !floating {
            return NotchMetrics(width: notch.width, height: notch.height, floating: false, barHeight: max(notch.height, bar))
        }
        let bar = max(24, bar)
        return NotchMetrics(width: 100, height: min(bar - 6, 24), floating: true, topInset: 3, barHeight: bar)
    }

    /// In the middle, against the top edge. On whole points, as AppKit would make of it anyway.
    public func place(for size: CGSize) -> CGRect {
        CGRect(x: (frame.midX - size.width / 2).rounded(.down), y: (frame.maxY - size.height).rounded(.down), width: size.width, height: size.height)
    }

    /// Whether this window lies over all of the screen, the menu bar included. A larger one does too.
    /// - Parameter window: as the window list of macOS counts: down from the top of the main screen.
    /// - Parameter mainTop: the top of the main screen, as AppKit counts.
    public func isCovered(by window: CGRect, mainTop: CGFloat) -> Bool {
        let mine = CGRect(x: frame.minX, y: mainTop - frame.maxY, width: frame.width, height: frame.height)
        return !frame.isEmpty && window.insetBy(dx: -1, dy: -1).contains(mine)
    }
}

extension ScreenChoice {
    public static func pick(from displays: [Display], chosen: String?) -> Display? {
        index(in: displays.map { Screen(id: $0.id, hasNotch: $0.notch != nil) }, chosen: chosen).map { displays[$0] }
    }
}
