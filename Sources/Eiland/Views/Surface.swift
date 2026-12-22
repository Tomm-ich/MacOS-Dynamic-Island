import SwiftUI

/// What the island and its circles are made of.
struct Surface<Outline: Shape>: View {
    var shape: Outline
    var glass: Bool
    /// An open island lies over the windows, and a shadow shows that.
    var shadow = false
    @Environment(\.accessibilityReduceTransparency) private var lessTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    /// So dark that every word on it, in any colour the app uses, keeps a contrast of 4.5:1 over a white window.
    static var tint: Double { 0.86 }

    var body: some View {
        if #available(macOS 26.0, *), Finish.isClear(glass, lessTransparency: lessTransparency, moreContrast: contrast == .increased) {
            // Only clear glass gets darker by a dark tint. The regular kind makes up its own mind about that.
            Color.clear.glassEffect(.clear.tint(.black.opacity(Self.tint)), in: shape)
                // Only around it. Under the glass a shadow would show through.
                .background {
                    shape.fill(.black).shadow(color: .black.opacity(0.35), radius: 12, y: 8)
                        .mask { Around(shape: shape).fill(style: FillStyle(eoFill: true)) }
                        .opacity(shadow ? 1 : 0)
                }
        } else {
            shape.fill(.black).shadow(color: .black.opacity(shadow ? 0.35 : 0), radius: shadow ? 12 : 0, y: shadow ? 8 : 0)
        }
    }
}

/// Everything near a shape, except the shape itself.
private struct Around<Outline: Shape>: Shape {
    var shape: Outline
    var animatableData: Outline.AnimatableData {
        get { shape.animatableData }
        set { shape.animatableData = newValue }
    }

    func path(in r: CGRect) -> Path {
        var p = Path(r.insetBy(dx: -48, dy: -48))
        p.addPath(shape.path(in: r))
        return p
    }
}

/// The light that catches the edge of glass, from above. Without it dark glass is just faded black.
struct GlassEdge<Outline: Shape>: View {
    var shape: Outline
    var glass: Bool
    @Environment(\.accessibilityReduceTransparency) private var lessTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        if Finish.isClear(glass, lessTransparency: lessTransparency, moreContrast: contrast == .increased) {
            // Half of the line falls outside the shape and is cut off.
            shape.stroke(Self.light, lineWidth: 1.5).clipShape(shape).allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    private static var light: LinearGradient {
        LinearGradient(stops: [.init(color: .white.opacity(0.42), location: 0), .init(color: .white.opacity(0.1), location: 0.45),
                               .init(color: .white.opacity(0.24), location: 1)], startPoint: .top, endPoint: .bottom)
    }
}
