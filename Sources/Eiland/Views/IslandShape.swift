import SwiftUI

/// The outline of the island, always one line all the way around. With a notch it hangs from the top of the screen,
/// with small outward curves up there. Without one it is loose and evenly round.
struct IslandShape: Shape {
    /// The outward curves at the top.
    var top: CGFloat
    var corner: CGFloat
    var floating: Bool

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(top, corner) }
        set { (top, corner) = (newValue.first, newValue.second) }
    }

    func path(in r: CGRect) -> Path {
        let t = floating ? 0 : max(0, min(top, r.height / 2)), side = floating ? r.height / 2 : r.height - t
        let c = max(0, min(corner, side, r.width / 2))
        // The curve begins a little before the corner itself, as on Apple's own screens. In a pill there is no room
        // for that, and then this is a plain circle.
        let e = min(c * 1.25, side, r.width / 2)
        // How far the handles stay from the corner, so that the curve passes through the middle of the circle.
        let h = (2.3431 * c - e) / 3, th = t * 0.4

        var p = Path()
        if floating {
            p.move(to: CGPoint(x: r.minX + e, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX - e, y: r.minY))
            p.addCurve(to: CGPoint(x: r.maxX, y: r.minY + e), control1: CGPoint(x: r.maxX - h, y: r.minY), control2: CGPoint(x: r.maxX, y: r.minY + h))
        } else {
            p.move(to: CGPoint(x: r.minX - t, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX + t, y: r.minY))
            p.addCurve(to: CGPoint(x: r.maxX, y: r.minY + t), control1: CGPoint(x: r.maxX + th, y: r.minY), control2: CGPoint(x: r.maxX, y: r.minY + th))
        }
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - e))
        p.addCurve(to: CGPoint(x: r.maxX - e, y: r.maxY), control1: CGPoint(x: r.maxX, y: r.maxY - h), control2: CGPoint(x: r.maxX - h, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + e, y: r.maxY))
        p.addCurve(to: CGPoint(x: r.minX, y: r.maxY - e), control1: CGPoint(x: r.minX + h, y: r.maxY), control2: CGPoint(x: r.minX, y: r.maxY - h))
        if floating {
            p.addLine(to: CGPoint(x: r.minX, y: r.minY + e))
            p.addCurve(to: CGPoint(x: r.minX + e, y: r.minY), control1: CGPoint(x: r.minX, y: r.minY + h), control2: CGPoint(x: r.minX + h, y: r.minY))
        } else {
            p.addLine(to: CGPoint(x: r.minX, y: r.minY + t))
            p.addCurve(to: CGPoint(x: r.minX - t, y: r.minY), control1: CGPoint(x: r.minX, y: r.minY + th), control2: CGPoint(x: r.minX - th, y: r.minY))
        }
        p.closeSubpath()
        return p
    }
}
