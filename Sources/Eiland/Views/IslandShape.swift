import SwiftUI

/// The outline of the island: a pill when floating, otherwise a body that hangs from the notch.
///
/// With a notch, the island is one rounded body, which grows out of the notch the way it did in version 1. In the
/// menu bar only a column as wide as the neck shows: the rest of the body stays hidden there, as if it slides
/// out from behind the bar. So it never covers the icons, and it keeps its round corners on the way.
struct IslandShape: Shape {
    /// The small outward curves where the island meets the top of the screen.
    var top: CGFloat
    /// The bottom corners of the body.
    var bottom: CGFloat
    /// The top corners of the body. None while it hangs from the top of the screen.
    var bodyCorner: CGFloat
    /// How far the sides of the neck, the column in the menu bar, lie inside the body.
    var neckLeading: CGFloat
    var neckTrailing: CGFloat
    /// Where the body begins. Above it the neck continues on its own.
    var bodyTop: CGFloat
    /// The bottom of the menu bar: above it only the neck shows.
    var bar: CGFloat
    /// How far the island may reach from its middle while it is in the menu bar: up to the first icon.
    var free: CGFloat
    var floating: Bool

    var animatableData: AnimatablePair<AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>>,
                                       AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>>> {
        get { .init(.init(.init(top, bottom), .init(bar, free)), .init(.init(neckLeading, neckTrailing), .init(bodyCorner, bodyTop))) }
        set {
            (top, bottom) = (newValue.first.first.first, newValue.first.first.second)
            (bar, free) = (newValue.first.second.first, newValue.first.second.second)
            (neckLeading, neckTrailing) = (newValue.second.first.first, newValue.second.first.second)
            (bodyCorner, bodyTop) = (newValue.second.second.first, newValue.second.second.second)
        }
    }

    func path(in r: CGRect) -> Path {
        if floating { return floatingPath(in: r) }
        let start = r.minY + max(0, min(bodyTop, r.height)), line = r.minY + bar
        let body = CGRect(x: r.minX, y: start, width: r.width, height: r.maxY - start)
        let b = max(0, min(bottom, body.height / 2, body.width / 2))
        // Just before the body has gone behind the menu bar, or just after it comes out, the neck takes its width:
        // then the island is one rounded strip again, without a step at the bar. That is at most a few points.
        let below = max(0, (r.maxY - line - min(bottom, 16)) / 18), ease = min(1, below)
        let join = 1 - ease * ease * (3 - 2 * ease)
        let left = min(r.minX + max(0, neckLeading) * (1 - join), r.midX)
        let right = max(r.maxX - max(0, neckTrailing) * (1 - join), r.midX)
        // A top corner of the body never reaches into the neck, or it would bite a notch out of it.
        let c = max(0, min(bodyCorner, body.height - b, body.width / 2, left - r.minX, r.maxX - right))
        let t = max(0, min(top, (left - r.minX) + 8, (r.maxX - right) + 8, body.maxY - r.minY))

        // In the menu bar, only the column of the neck.
        var allowed = Path(CGRect(x: left, y: r.minY - 1, width: right - left, height: line - r.minY + 1))
        allowed.addRect(CGRect(x: r.minX - 1, y: line, width: r.width + 2, height: max(0, r.maxY - line) + 1))
        var outline = Self.body(body, top: c, bottom: b).intersection(allowed)

        // From the top of the screen down to where the body begins.
        if start > r.minY + 0.5 {
            outline = outline.union(Path(CGRect(x: left, y: r.minY, width: right - left, height: start - r.minY + 0.5)))
        }
        // The small curves at the top, and a soft curve where the neck runs into the body. They reach one point into
        // the neck and the body: pieces that only touch can leave a seam, which the rim light would then draw.
        let joint = max(line, start)
        for (x, out) in [(left, -1.0), (right, 1.0)] {
            var piece = Path()
            if t > 0.3 {
                piece.move(to: CGPoint(x: x - out, y: r.minY))
                piece.addLine(to: CGPoint(x: x + out * t, y: r.minY))
                piece.addQuadCurve(to: CGPoint(x: x, y: r.minY + t), control: CGPoint(x: x, y: r.minY))
                piece.addLine(to: CGPoint(x: x - out, y: r.minY + t))
                piece.closeSubpath()
            }
            let edge = out < 0 ? body.minX + (joint < start + 0.5 ? c : 0) : body.maxX - (joint < start + 0.5 ? c : 0)
            let f = min(IslandMetrics.fillet, abs(edge - x) / 2, (joint - r.minY - t) / 2, r.maxY - joint)
            if f > 0.3, (edge - x) * out > 0 {
                let into = joint + min(1, r.maxY - joint)
                piece.move(to: CGPoint(x: x - out, y: into))
                piece.addLine(to: CGPoint(x: x - out, y: joint - f))
                piece.addLine(to: CGPoint(x: x, y: joint - f))
                piece.addQuadCurve(to: CGPoint(x: x + out * f, y: joint), control: CGPoint(x: x, y: joint))
                piece.addLine(to: CGPoint(x: x + out * f, y: into))
                piece.closeSubpath()
            }
            outline = outline.union(piece)
        }
        return outline
    }

    /// The floating pill grows into a panel below the menu bar, as one rounded shape. Where the icons leave too
    /// little room, the part that does not fit in the bar stays behind it, and only the middle shows there.
    private func floatingPath(in r: CGRect) -> Path {
        let corner = max(0, min(bottom, r.height / 2, r.width / 2))
        let whole = Path(roundedRect: r, cornerRadius: corner, style: .continuous)
        let line = r.minY + bar, f0 = IslandMetrics.fillet
        let half = max(0, min(free, 4000) - f0)
        let left = max(r.minX, r.midX - half), right = min(r.maxX, r.midX + half)
        guard line > r.minY + 0.5, r.maxY > line + 0.5, left > r.minX + 0.5 else { return whole }

        // In the bar only the middle, with round corners of its own. Below the bar the whole island.
        let cr = max(0, min(corner, (right - left) / 2))
        var allowed = Path(roundedRect: CGRect(x: left, y: r.minY, width: right - left, height: line - r.minY + cr + 1),
                           cornerRadius: cr, style: .continuous)
        allowed.addRect(CGRect(x: r.minX - 1, y: line, width: r.width + 2, height: r.maxY - line + 1))
        var outline = whole.intersection(allowed)

        // A soft curve where the middle runs into the wider island below the bar.
        let f = min(f0, (left - r.minX - min(corner, line - r.minY)) / 2, (line - r.minY - cr) / 2, (r.maxY - line - corner) / 2)
        if f > 0.3 {
            for (x, out) in [(left, -1.0), (right, 1.0)] {
                var piece = Path()
                piece.move(to: CGPoint(x: x - out, y: line + 1))
                piece.addLine(to: CGPoint(x: x - out, y: line - f))
                piece.addLine(to: CGPoint(x: x, y: line - f))
                piece.addQuadCurve(to: CGPoint(x: x + out * f, y: line), control: CGPoint(x: x, y: line))
                piece.addLine(to: CGPoint(x: x + out * f, y: line + 1))
                piece.closeSubpath()
                outline = outline.union(piece)
            }
        }
        return outline
    }

    /// A rectangle with its own corners at the top and at the bottom, in the smooth shape Apple uses.
    private static func body(_ r: CGRect, top c: CGFloat, bottom b: CGFloat) -> Path {
        var p = Path()
        let kb = b * 0.36, kc = c * 0.36
        p.move(to: CGPoint(x: r.minX + c, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - c, y: r.minY))
        p.addCurve(to: CGPoint(x: r.maxX, y: r.minY + c), control1: CGPoint(x: r.maxX - kc, y: r.minY), control2: CGPoint(x: r.maxX, y: r.minY + kc))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - b))
        p.addCurve(to: CGPoint(x: r.maxX - b, y: r.maxY), control1: CGPoint(x: r.maxX, y: r.maxY - kb), control2: CGPoint(x: r.maxX - kb, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + b, y: r.maxY))
        p.addCurve(to: CGPoint(x: r.minX, y: r.maxY - b), control1: CGPoint(x: r.minX + kb, y: r.maxY), control2: CGPoint(x: r.minX, y: r.maxY - kb))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + c))
        p.addCurve(to: CGPoint(x: r.minX + c, y: r.minY), control1: CGPoint(x: r.minX, y: r.minY + kc), control2: CGPoint(x: r.minX + kc, y: r.minY))
        p.closeSubpath()
        return p
    }
}

enum IslandMetrics {
    /// The soft inner curve where the neck runs into the island.
    static let fillet: CGFloat = 6
}
