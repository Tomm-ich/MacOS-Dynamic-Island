import SwiftUI

/// Hangs from the top edge like the notch, with small outward curves at the top, or floats as a pill.
struct IslandShape: Shape {
    var top: CGFloat
    var bottom: CGFloat
    var floating: Bool

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(top, bottom) }
        set { top = newValue.first; bottom = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        if floating {
            return Path(roundedRect: r, cornerRadius: min(bottom, r.height / 2, r.width / 2), style: .continuous)
        }
        let b = max(0, min(bottom, r.height / 2, r.width / 2))
        let t = max(0, min(top, r.height - b))
        // Pulls the corners towards the smooth curve Apple uses instead of a plain circle.
        let k = b * 0.36
        var p = Path()
        p.move(to: CGPoint(x: r.minX - t, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.minY + t), control: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - b))
        p.addCurve(to: CGPoint(x: r.minX + b, y: r.maxY),
                   control1: CGPoint(x: r.minX, y: r.maxY - k), control2: CGPoint(x: r.minX + k, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - b, y: r.maxY))
        p.addCurve(to: CGPoint(x: r.maxX, y: r.maxY - b),
                   control1: CGPoint(x: r.maxX - k, y: r.maxY), control2: CGPoint(x: r.maxX, y: r.maxY - k))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + t))
        p.addQuadCurve(to: CGPoint(x: r.maxX + t, y: r.minY), control: CGPoint(x: r.maxX, y: r.minY))
        p.closeSubpath()
        return p
    }
}
