import EilandCore
import SwiftUI

/// Shuffle and repeat, at both ends of the row with the large buttons. Smaller and quieter than those.
struct OrderButtons: View {
    var music: MusicController

    var body: some View {
        // Whoever may not ask the player knows nothing about it either.
        let order = music.controlDenied ? PlayOrder() : music.extras.order, repeats = order.repeats ?? .off
        HStack(spacing: 0) {
            button("shuffle", tr("Shuffle", "Shuffle"), on: order.shuffles, says: order.shuffles == true ? tr("On", "Aan") : tr("Off", "Uit")) { music.toggleShuffle() }
            Spacer(minLength: 0)
            button(repeats == .one ? "repeat.1" : "repeat", tr("Repeat", "Herhaal"), on: order.repeats.map { $0 != .off }, says: name(repeats)) { music.nextRepeat() }
        }
        // The pictures line up with the times above them, and the buttons are larger than that.
        .padding(.horizontal, -9)
    }

    private func name(_ mode: PlayOrder.Repeat) -> String {
        switch mode {
        case .off: tr("Off", "Uit")
        case .all: music.track?.player == .spotify ? tr("On", "Aan") : tr("All", "Alles")
        case .one: tr("One Song", "Eén nummer")
        }
    }

    /// - Parameter on: nil when the player does not allow it.
    private func button(_ symbol: String, _ label: String, on: Bool?, says: String, action: @escaping () -> Void) -> some View {
        let works = on != nil, isOn = on == true
        return Button(action: action) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .dimmed(isOn ? 1 : 0.55)
                .overlay {
                    Circle().fill(.white).frame(width: 4, height: 4).offset(y: 13).opacity(isOn ? 1 : 0)
                }
        }
        .buttonStyle(RoundButton(size: 36))
        .disabled(!works)
        .opacity(works ? 1 : 0.55)
        .animation(.easeOut(duration: 0.15), value: isOn)
        .help(works ? label + ": " + says.lowercased() : label)
        .accessibilityLabel(label)
        .accessibilityValue(works ? says : "")
    }
}

/// For a moment, when another song starts: its cover, its title and who made it.
struct SongAlert: View {
    var model: IslandModel
    var song: SongCard
    var geometry: IslandGeometry

    /// What the cover and the dancing bars need on top of the picture of an ordinary alert.
    static let extraWidth: CGFloat = 36

    var body: some View {
        let floating = model.metrics.floating
        HStack(spacing: 12) {
            cover(radius: floating ? 14 : 11)
            ZStack(alignment: .leading) {
                VStack(alignment: .leading, spacing: 1) {
                    Marquee(text: song.title, font: .systemFont(ofSize: 17, weight: .bold))
                    if !song.artist.isEmpty { Marquee(text: song.artist, font: .systemFont(ofSize: 13), opacity: 0.63) }
                }
                // The next song comes in when this one is gone.
                .id([song.title, song.artist]).transition(Swap.fade())
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { model.clickAlert() }
            Visualizer(color: song.tint, playing: true, large: true).accessibilityHidden(true)
        }
        .frame(height: 44)
        .padding(.leading, floating ? 14 : 20)
        .padding(.trailing, 23)
        .padding(.top, PanelLayout.rowTop(floating: floating) - (floating ? 2 : 1))
        .frame(width: geometry.width, height: geometry.height, alignment: .top)
    }

    /// The rounder the island around it, the rounder the cover.
    private func cover(radius: CGFloat) -> some View {
        ZStack {
            Rectangle().fill(Color(white: 0.2))
            if let image = song.cover {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill).transition(.opacity)
            } else {
                Image(systemName: "music.note").font(.system(size: 20, weight: .medium)).foregroundStyle(.white.opacity(0.7))
            }
        }
        .frame(width: 44, height: 44)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .compositingGroup()
        .animation(.easeOut(duration: 0.25), value: song.cover)
        .accessibilityHidden(true)
    }
}
