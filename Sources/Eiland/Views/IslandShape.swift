import SwiftUI

/// Hangs from the top edge like the notch, with small outward curves at the top, or floats as a pill.
/// Below `shoulder` it can be wider than above it, by `leading` and `trailing`. It only gets wider once there is
/// some height below the shoulder, so an island that opens or closes never passes over the menu bar icons.
struct IslandShape: Shape {
    var top: CGFloat
    var bottom: CGFloat
    var shoulder: CGFloat
    var leading: CGFloat
    var trailing: CGFloat
    var floating: Bool

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>>> {
        get { .init(.init(top, bottom), .init(shoulder, .init(leading, trailing))) }
        set {
            (top, bottom) = (newValue.first.first, newValue.first.second)
            (shoulder, leading, trailing) = (newValue.second.first, newValue.second.second.first, newValue.second.second.second)
        }
    }

    func path(in r: CGRect) -> Path {
        if floating {
            return Path(roundedRect: r, cornerRadius: max(0, min(bottom, r.height / 2, r.width / 2)), style: .continuous)
        }
        let s = max(0, min(shoulder, r.height)), body = r.height - s
        let open = max(0, min(1, (body - 14) / 26)), wide = open * open * (3 - 2 * open)
        let b = max(0, min(bottom, r.height / 2, r.width / 2, open > 0 ? body * (1 - wide / 2) : .infinity))
        let t = max(0, min(top, s / 2))
        let left = r.minX + max(0, leading), right = r.maxX - max(0, trailing)
        // The edges of the body, for the bottom and its corners.
        let r = CGRect(x: left - (left - r.minX) * wide, y: r.minY,
                       width: right - left + (left - r.minX + r.maxX - right) * wide, height: r.height)
        // Pulls the corners towards the smooth curve Apple uses instead of a plain circle.
        let k = b * 0.36
        var p = Path()
        side(&p, r, edge: r.minX, neck: left, out: -1, s: s, t: t, b: b, down: true)
        p.addCurve(to: CGPoint(x: r.minX + b, y: r.maxY),
                   control1: CGPoint(x: r.minX, y: r.maxY - k), control2: CGPoint(x: r.minX + k, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - b, y: r.maxY))
        p.addCurve(to: CGPoint(x: r.maxX, y: r.maxY - b),
                   control1: CGPoint(x: r.maxX - k, y: r.maxY), control2: CGPoint(x: r.maxX, y: r.maxY - k))
        side(&p, r, edge: r.maxX, neck: right, out: 1, s: s, t: t, b: b, down: false)
        p.closeSubpath()
        return p
    }

    /// One side, from the top of the screen to where the bottom corner starts, or the other way round.
    private func side(_ p: inout Path, _ r: CGRect, edge: CGFloat, neck: CGFloat, out: CGFloat,
                      s: CGFloat, t: CGFloat, b: CGFloat, down: Bool) {
        let wide = abs(edge - neck)
        // The corner where the neck meets the body, and the outer corner of the body.
        let f = min(IslandMetrics.fillet, wide / 2, s - t), c = max(0, min(b, wide - f, r.height - s - b))
        typealias Step = (to: CGPoint, bend: CGPoint?)
        var steps: [Step] = [
            (CGPoint(x: neck + out * t, y: r.minY), nil),
            (CGPoint(x: neck, y: r.minY + t), CGPoint(x: neck, y: r.minY)),
        ]
        if wide > 0.5, s > 0.5 {
            steps += [
                (CGPoint(x: neck, y: r.minY + s - f), nil),
                (CGPoint(x: neck + out * f, y: r.minY + s), CGPoint(x: neck, y: r.minY + s)),
                (CGPoint(x: edge - out * c, y: r.minY + s), nil),
                (CGPoint(x: edge, y: r.minY + s + c), CGPoint(x: edge, y: r.minY + s)),
            ]
        }
        steps.append((CGPoint(x: edge, y: r.maxY - b), nil))
        if down {
            p.move(to: steps[0].to)
            for step in steps.dropFirst() {
                if let bend = step.bend { p.addQuadCurve(to: step.to, control: bend) } else { p.addLine(to: step.to) }
            }
        } else {
            for i in stride(from: steps.count - 1, to: 0, by: -1) {
                let to = steps[i - 1].to
                if let bend = steps[i].bend { p.addQuadCurve(to: to, control: bend) } else { p.addLine(to: to) }
            }
        }
    }
}

enum IslandMetrics { static let fillet: CGFloat = 6 }
