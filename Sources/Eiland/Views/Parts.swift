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

struct Artwork: View {
    var music: MusicController
    var size: CGFloat
    var radius: CGFloat

    var body: some View {
        ZStack {
            Rectangle().fill(Color(white: 0.2))
            Image(systemName: "music.note").font(.system(size: size * 0.45, weight: .medium)).foregroundStyle(.white.opacity(0.7))
            if let image = music.artwork {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill).transition(.opacity)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .animation(.easeOut(duration: 0.25), value: music.artwork)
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

    func makeBody(configuration: Configuration) -> some View { Face(style: self, configuration: configuration) }

    private struct Face: View {
        var style: RoundButton
        var configuration: Configuration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .frame(width: style.size, height: style.size)
                .background(Circle().fill(style.background))
                .overlay(Circle().fill(.white.opacity(hovering ? 0.12 : 0)))
                .contentShape(Circle())
                .scaleEffect(configuration.isPressed ? 0.88 : 1)
                .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.12), value: hovering)
                .onHover { hovering = $0 }
        }
    }
}
