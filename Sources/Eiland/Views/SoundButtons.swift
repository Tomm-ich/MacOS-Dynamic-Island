import EilandCore
import SwiftUI

/// For an app of which only its sound is known: pause it, or go there. Words, because there is nothing else to tell.
struct SoundButtons: View {
    var music: MusicController
    var open: () -> Void
    /// So much lower than a player with a timeline.
    static let lower: CGFloat = 23

    var body: some View {
        let name = music.track?.player.name ?? ""
        HStack(spacing: 10) {
            // Not when a press went to another app: a button that does nothing is worse than none.
            if music.hasButton {
                button(music.isPlaying ? tr("Pause", "Pauze") : tr("Play", "Speel af"), music.isPlaying ? "pause.fill" : "play.fill") { music.playPause() }
                    .disabled(!music.takesPress)
                    .opacity(music.takesPress ? 1 : 0.45)
            }
            button("Open " + name, nil, action: open)
        }
        .animation(.easeOut(duration: 0.15), value: music.takesPress)
    }

    private func button(_ title: String, _ symbol: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).contentTransition(.symbolEffect(.replace)) }
                Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
        }
        .buttonStyle(WideButton())
        .accessibilityLabel(title)
    }

    /// As wide as there is room, and it gives way under the pointer like the round ones.
    private struct WideButton: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

        private struct Face: View {
            var configuration: Configuration
            @State private var hovering = false

            var body: some View {
                configuration.label
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .background(Capsule().fill(.white.opacity(hovering ? 0.29 : 0.2)))
                    .contentShape(Capsule())
                    .scaleEffect(configuration.isPressed ? 0.95 : 1)
                    .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
                    .animation(.easeOut(duration: 0.12), value: hovering)
                    .onHover { hovering = $0 }
            }
        }
    }
}
