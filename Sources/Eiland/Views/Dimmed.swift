import SwiftUI

extension View {
    /// Secondary white. Brighter when the user asked macOS for more contrast.
    func dimmed(_ opacity: Double) -> some View { modifier(Dimmed(opacity: opacity)) }
}

private struct Dimmed: ViewModifier {
    var opacity: Double
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content.foregroundStyle(.white.opacity(contrast == .increased ? max(0.85, opacity) : opacity))
    }
}
