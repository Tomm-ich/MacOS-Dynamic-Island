import EilandCore
import SwiftUI

struct Ring: View {
    var fraction: Double
    var color: Color
    var size: CGFloat
    var lineWidth: CGFloat = 2.5

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.28), lineWidth: lineWidth)
            Circle().trim(from: 0, to: max(0.001, min(1, fraction)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2)
        .frame(width: size, height: size)
        .animation(.easeOut(duration: 0.3), value: fraction)
    }
}

/// How far something is. As high as it is given room for.
struct Bar: View {
    var fraction: Double
    var color: Color

    var body: some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Rectangle().fill(.white.opacity(0.28))
                Rectangle().fill(color).frame(width: max(space.size.height, space.size.width * fraction))
            }
            .clipShape(Capsule())
        }
        .animation(.easeOut(duration: 0.3), value: fraction)
        .accessibilityHidden(true)
    }
}

struct TaskRing: View {
    var task: TaskInfo
    var size: CGFloat

    var body: some View {
        if let progress = task.progress {
            Ring(fraction: progress, color: task.color, size: size)
        } else {
            Spinner(color: task.color, size: size)
        }
    }
}

/// The words on the right side of an activity: a score, a countdown, or how long a call lasts.
struct TaskLabel: View {
    var task: TaskInfo

    var body: some View {
        switch task.label {
        case .text(let text): line(text)
        // The time shown rounds up on the way down, so both kinds change exactly with the second.
        case .countdown(let end): ticking(from: end) { countdownText(end.timeIntervalSince($0)) }
        case .elapsed(let start): ticking(from: start) { clockText($0.timeIntervalSince(start)) }
        case nil: EmptyView()
        }
    }

    private func ticking(from moment: Date, _ text: @escaping (Date) -> String) -> some View {
        let whole = (moment.timeIntervalSinceNow).truncatingRemainder(dividingBy: 1)
        return TimelineView(.periodic(from: Date(timeIntervalSinceNow: whole - 1 + 0.01), by: 1)) { line(text($0.date)) }
    }

    private func line(_ text: String) -> some View {
        Text(text).monospacedDigit().contentTransition(.identity).foregroundStyle(task.color).lineLimit(1)
    }
}

struct Artwork: View {
    var music: MusicController
    var size: CGFloat
    var radius: CGFloat

    var body: some View {
        ZStack {
            Group {
                // A picture of its own needs no tile, and in a circle it has to fit.
                if let app = music.icon { AppIcon(app: app, size: radius < size / 2 ? size : size * 0.84) { tile("play.fill") } } else { tile("music.note") }
            }
            // Gone as soon as a cover lies on top of it, or it would shine through when the two fade together.
            .opacity(music.artwork == nil ? 1 : 0)
            .animation(music.artwork == nil ? nil : .linear(duration: 0.01).delay(0.25), value: music.artwork == nil)
            if let image = music.artwork {
                // The old one stays underneath until the new one covers it. Two half ones on top of each other are too light.
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill).id(ObjectIdentifier(image))
                    .transition(.asymmetric(insertion: .opacity, removal: .opacity.animation(.linear(duration: 0.01).delay(0.25))))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        // Fades as one picture. Otherwise the note underneath shines through.
        .compositingGroup()
        .animation(.easeOut(duration: 0.25), value: music.artwork)
        .accessibilityHidden(true)
    }

    private func tile(_ symbol: String) -> some View {
        ZStack {
            Rectangle().fill(Color(white: 0.2))
            Image(systemName: symbol).font(.system(size: size * 0.45, weight: .medium)).foregroundStyle(.white.opacity(0.7))
        }
    }
}

/// The icon of the app behind a call or a recording. Everything else has its symbol on a tile in its own colour.
struct ActivityIcon: View {
    var task: TaskInfo
    private let size: CGFloat = 48

    var body: some View {
        Group {
            if task.id == IslandModel.callID, let source = task.source,
               let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: source) {
                // An app icon has a clear edge of a tenth all around, which does not count for the size.
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().padding(-size * 0.122)
            } else {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(task.color)
                    .overlay {
                        // Beside the green button one camera is enough.
                        Symbol(name: task.call == nil ? task.symbol : "calendar", size: 23, weight: .semibold, widest: 32).foregroundStyle(task.color.onTop)
                    }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A symbol that is never wider than this. A bicycle or a battery is much wider than the rest.
struct Symbol: View {
    var name: String
    var size: CGFloat
    var weight: Font.Weight
    var widest: CGFloat

    var body: some View {
        let natural = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: .medium))?.size.width ?? 0
        Image(systemName: name).font(.system(size: size * min(1, widest / max(1, natural)), weight: weight))
    }
}

extension View {
    /// On one line as wide as it is, and only smaller when it would push everything else aside.
    @ViewBuilder func oneLine(_ natural: CGFloat, atMost most: CGFloat = 150) -> some View {
        if natural > most { lineLimit(1).minimumScaleFactor(0.5).frame(width: most, alignment: .trailing) } else { lineLimit(1).fixedSize() }
    }
}

extension Color {
    /// For a symbol on this colour: white disappears on the light ones.
    var onTop: Color { [.white, .yellow, .cyan].contains(self) || isLight ? .black : .white }
    /// The colour of a calendar can be anything.
    private var isLight: Bool {
        guard let rgb = NSColor(self).usingColorSpace(.sRGB) else { return false }
        return EventColor(red: rgb.redComponent, green: rgb.greenComponent, blue: rgb.blueComponent).luminance > 0.6
    }
}

struct BatteryGlyph: View {
    var reading: PowerMonitor.Reading

    private var color: Color {
        if reading.pluggedIn { return .green }
        return reading.level <= 20 ? .red : .white
    }

    var body: some View {
        HStack(spacing: 1.5) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3.5).fill(color.opacity(0.3))
                RoundedRectangle(cornerRadius: 3.5).fill(color).frame(width: max(4, 23 * CGFloat(reading.level) / 100))
            }
            .frame(width: 23, height: 11.5)
            Capsule().fill(color.opacity(0.5)).frame(width: 1.5, height: 4)
        }
        .accessibilityHidden(true)
    }
}

/// Round button that gives way under the pointer.
struct RoundButton: ButtonStyle {
    var background: Color = .clear
    var size: CGFloat = 38
    /// For one that has to hold a word.
    var width: CGFloat?
    /// One that stands by itself, beside an island of glass.
    var glass = false

    func makeBody(configuration: Configuration) -> some View { Face(style: self, configuration: configuration) }

    private struct Face: View {
        var style: RoundButton
        var configuration: Configuration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .frame(width: style.width ?? style.size, height: style.size)
                .background {
                    if style.glass {
                        Surface(shape: Circle(), glass: true).overlay { GlassEdge(shape: Circle(), glass: true) }
                    } else { Capsule(style: .circular).fill(style.background) }
                }
                .overlay(Capsule(style: .circular).fill(.white.opacity(hovering ? 0.12 : 0)))
                .contentShape(Capsule(style: .circular))
                .scaleEffect(configuration.isPressed ? 0.88 : 1)
                .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.12), value: hovering)
                .onHover { hovering = $0 }
        }
    }
}
