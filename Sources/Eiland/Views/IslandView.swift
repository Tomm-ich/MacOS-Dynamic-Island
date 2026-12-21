import EilandCore
import SwiftUI

struct IslandView: View {
    var model: IslandModel
    var openMenu: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    private struct Look: Equatable {
        var presentation: IslandModel.Presentation
        var geometry: IslandGeometry
        var bubbles: [String]
    }

    private var spring: Animation {
        if reduceMotion { return .easeOut(duration: 0.15) }
        return switch model.presentation {
        case .expanded, .alert, .drop: .spring(response: 0.42, dampingFraction: 0.76)
        default: .spring(response: 0.34, dampingFraction: 0.88)
        }
    }

    var body: some View {
        let g = model.geometry
        let m = model.metrics
        ZStack(alignment: .top) {
            ForEach(Array(model.bubbles.enumerated()), id: \.element) { index, id in
                let r = g.bubbleRect(index, metrics: m)
                BubbleView(model: model, id: id, size: r.width)
                    .offset(x: r.midX, y: r.minY)
                    // Splits off from the island like a drop, and melts back into it.
                    .transition(reduceMotion ? .opacity : .modifier(active: Slide(x: -r.width - 14, scale: 0.7),
                                                                   identity: Slide(x: 0, scale: 1)))
            }
            island(g)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // Whatever moves, the icons stay in sight. The floating pill needs this while it comes down to open.
        .mask(FreeArea(firstIcon: model.firstIcon, barHeight: m.barHeight))
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.7), value: model.hovering)
        .animation(spring, value: Look(presentation: model.presentation, geometry: g, bubbles: model.bubbles))
        .environment(\.colorScheme, .dark)
        .symbolRenderingMode(.monochrome)
        .ignoresSafeArea()
    }

    /// Everything except the menu bar icons.
    private struct FreeArea: Shape {
        var firstIcon: CGFloat
        var barHeight: CGFloat
        func path(in r: CGRect) -> Path {
            var p = Path(CGRect(x: r.minX, y: r.minY, width: min(r.width, r.width / 2 + firstIcon), height: barHeight))
            p.addRect(CGRect(x: r.minX, y: r.minY + barHeight, width: r.width, height: r.height - barHeight))
            return p
        }
    }

    private struct Slide: ViewModifier {
        var x: CGFloat
        var scale: CGFloat
        func body(content: Content) -> some View { content.scaleEffect(scale).offset(x: x) }
    }

    private func island(_ g: IslandGeometry) -> some View {
        let shape = IslandShape(top: g.topRadius, bottom: g.bottomRadius, bodyCorner: g.isPanel ? g.bottomRadius : 0,
                                neckLeading: g.isPanel ? g.leading : 0, neckTrailing: g.isPanel ? g.trailing : 0,
                                bodyTop: g.isPanel ? g.shoulder : 0,
                                bar: model.metrics.barHeight - g.y, free: min(4000, model.firstIcon - g.centerOffset),
                                floating: model.metrics.floating)
        let lifted = g.isPanel
        return ZStack(alignment: .top) { content }
            .frame(width: g.width, height: g.height, alignment: .top)
            // One mask for the whole content. Without the group SwiftUI masks every layer apart and loses some.
            .compositingGroup()
            .clipShape(shape)
            .background {
                shape.fill(.black).shadow(color: .black.opacity(lifted ? 0.45 : 0), radius: lifted ? 14 : 0, y: 6)
                    // On the menu bar a shadow would only look like dirt between the icons.
                    .mask {
                        Rectangle().padding(.horizontal, -60).padding(.bottom, -60)
                            .padding(.top, model.metrics.barHeight - g.y)
                    }
                shape.fill(.black)
            }
            .overlay { edge(shape, lifted: lifted) }
            .contentShape(Rectangle())
            .gesture(press(IslandModel.mainTarget, size: CGSize(width: g.width, height: g.height)))
            .offset(x: g.centerOffset, y: g.y)
    }

    /// A hint of light along the rim, so the open island stands out on a dark desktop. The neck has none: up
    /// there only pure black disappears against the hardware.
    private func edge(_ shape: IslandShape, lifted: Bool) -> some View {
        let strong = contrast == .increased
        return shape.stroke(.white.opacity(strong ? 0.4 : 0.13), lineWidth: strong ? 1 : 0.5)
            .mask {
                VStack(spacing: 0) {
                    Color.clear.frame(height: max(0, model.restingGeometry.shoulder - IslandGeometry.gap))
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: IslandGeometry.gap)
                    Rectangle().padding(-2)
                }
            }
            .opacity(lifted ? 1 : 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func press(_ target: String, size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { _ in model.pressBegan(target) }
            .onEnded { value in
                model.pressEnded(target, inside: CGRect(origin: .zero, size: size).insetBy(dx: -4, dy: -4).contains(value.location))
            }
    }

    @ViewBuilder private var content: some View {
        let g = model.restingGeometry
        // The old content is gone before the shape gets small, the new one comes in once there is room.
        let swap: AnyTransition = reduceMotion ? .opacity : .asymmetric(
            insertion: AnyTransition(.blurReplace).combined(with: .scale(scale: 0.92, anchor: .top))
                .animation(.easeOut(duration: 0.24).delay(0.05)),
            removal: .opacity.animation(.easeOut(duration: 0.09)))
        switch model.presentation {
        case .idle:
            PrivacyRow(model: model, geometry: g) { EmptyView() } trailing: { EmptyView() }
                .id("idle").transition(.opacity)
        case .compact(let id):
            CompactView(model: model, id: id, geometry: g).id(id).transition(swap)
        case .alert:
            if let alert = model.alert {
                AlertView(model: model, alert: alert, geometry: g).id(alert.id).transition(swap)
            }
        case .drop:
            DropZone(targeted: model.dragOnIsland, geometry: g).id("drop").transition(swap)
        case .expanded(let page):
            ExpandedView(model: model, page: page, geometry: g, openMenu: openMenu).id(page).transition(swap)
        }
    }
}

/// The strip at notch height: something on the left, something on the right, and the privacy dot.
struct PrivacyRow<Leading: View, Trailing: View>: View {
    var model: IslandModel
    var geometry: IslandGeometry
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 0) {
            if model.strip.dot == .leading { dot }
            leading.frame(width: geometry.leading)
            Color.clear.frame(width: geometry.notchWidth)
            trailing.frame(width: geometry.trailing)
            if model.strip.dot == .trailing { dot }
        }
        .frame(height: model.metrics.height)
    }

    private var dot: some View {
        Circle().fill(model.privacy.cameraInUse ? .green : .orange)
            .frame(width: 7, height: 7)
            .frame(width: StripLayout.dotWidth)
            .transition(.scale.combined(with: .opacity))
            .accessibilityLabel(model.privacy.cameraInUse ? tr("Camera in use", "Camera in gebruik") : tr("Microphone in use", "Microfoon in gebruik"))
    }
}

struct CompactView: View {
    var model: IslandModel
    var id: String
    var geometry: IslandGeometry

    var body: some View {
        PrivacyRow(model: model, geometry: geometry) {
            switch id {
            case IslandModel.musicID:
                Artwork(music: model.music, size: model.metrics.symbolSize, radius: 6)
            case IslandModel.timerID where minimal:
                time
            case IslandModel.timerID:
                Image(systemName: model.timer.isPaused ? "pause.fill" : "timer")
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(.orange)
            default:
                if let task = model.tasks[id] {
                    ZStack {
                        if minimal { TaskRing(task: task, size: model.metrics.symbolSize) }
                        Image(systemName: task.symbol).font(.system(size: minimal ? 9 : 13, weight: minimal ? .bold : .semibold))
                            .foregroundStyle(task.color)
                    }
                }
            }
        } trailing: {
            switch id {
            case _ where minimal: EmptyView()
            case IslandModel.musicID:
                Visualizer(color: model.music.tint, playing: model.music.isPlaying)
            case IslandModel.timerID:
                time
            default:
                if let task = model.tasks[id] { TaskRing(task: task, size: min(18, model.metrics.symbolSize)) }
            }
        }
        .activityAccessibility(model, id)
    }

    /// Too little room beside the icons: only the essence, on the left.
    private var minimal: Bool { model.strip.minimal }
    private var time: some View { TimerText(timer: model.timer).font(.system(size: 13, weight: .semibold)) }
}

extension View {
    /// Compact and minimal show little more than a picture; say what it is and let VoiceOver open it.
    func activityAccessibility(_ model: IslandModel, _ id: String) -> some View {
        let label = switch id {
        case IslandModel.musicID:
            [tr("Music", "Muziek"), model.music.track?.title ?? "", model.music.track?.artist ?? "",
             model.music.isPlaying ? tr("playing", "speelt") : tr("paused", "gepauzeerd")].joined(separator: ", ")
        case IslandModel.timerID:
            tr("Timer, \(model.timer.text(at: .now)) left", "Timer, nog \(model.timer.text(at: .now))")
        default:
            [model.tasks[id]?.title ?? tr("Activity", "Activiteit"),
             model.tasks[id]?.progress.map { tr("\(Int($0 * 100)) percent", "\(Int($0 * 100)) procent") } ?? tr("in progress", "bezig")]
                .joined(separator: ", ")
        }
        return accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { model.expand(.activity(id)) }
    }
}

struct TimerText: View {
    var timer: Countdown

    var body: some View {
        TimelineView(.periodic(from: phase, by: timer.isPaused ? 3600 : 1)) { context in
            Text(timer.text(at: context.date))
                .monospacedDigit()
                .foregroundStyle(.orange)
                .lineLimit(1)
                .fixedSize()
        }
    }

    /// Ticks exactly when the shown second changes.
    private var phase: Date {
        if case .running(let end) = timer.state { return end.addingTimeInterval(-timer.total.rounded(.up) - 1 + 0.01) }
        return .now
    }
}

/// The loose circle for a second or third activity.
struct BubbleView: View {
    var model: IslandModel
    var id: String
    var size: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(.black)
            switch id {
            case IslandModel.musicID:
                Artwork(music: model.music, size: size - 8, radius: size / 2)
            case IslandModel.timerID:
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Ring(fraction: model.timer.fraction(at: context.date), color: .orange, size: size - 6, lineWidth: 2.2)
                }
                Image(systemName: model.timer.isPaused ? "pause.fill" : "timer")
                    .font(.system(size: size / 3, weight: .bold)).foregroundStyle(.orange)
            default:
                if let task = model.tasks[id] {
                    TaskRing(task: task, size: size - 6)
                    Image(systemName: task.symbol).font(.system(size: size * 0.315, weight: .bold)).foregroundStyle(task.color)
                }
            }
        }
        .frame(width: size, height: size)
        .scaleEffect(model.pressed == id ? 0.92 : 1)
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in model.pressBegan(id) }
            .onEnded { value in
                model.pressEnded(id, inside: CGRect(x: -4, y: -4, width: size + 8, height: size + 8).contains(value.location))
            })
        .activityAccessibility(model, id)
    }
}
