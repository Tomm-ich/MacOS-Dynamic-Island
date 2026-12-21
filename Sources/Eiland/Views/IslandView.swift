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
        /// How many of them stand on the left.
        var left: Int
        var dot: Bool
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
                let r = model.bubbleRect(index)
                BubbleView(model: model, id: id, size: r.width)
                    // Splits off from the island like a drop, and melts back into it.
                    .transition(reduceMotion ? AnyTransition(Fade()) : AnyTransition(Drop(away: r.midX > 0 ? -r.width - 14 : r.width + 14)))
                    .offset(x: r.midX, y: r.minY)
            }
            island(g)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // Whatever moves, the icons stay in sight. The floating pill needs this while it comes down to open.
        .mask(FreeArea(firstIcon: model.firstIcon, barHeight: m.barHeight))
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.7), value: model.hovering)
        .animation(spring, value: Look(presentation: model.presentation, geometry: g, bubbles: model.bubbles,
                                       left: model.strip.leftBubbles, dot: model.showsPrivacyDot))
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

    /// The black circle slides out from under the island. What is on it comes a little later and goes a little
    /// sooner, so that nothing is ever in view twice while it moves from the island to the circle or back.
    private struct Drop: Transition {
        var away: CGFloat
        func body(content: Content, phase: TransitionPhase) -> some View {
            content.environment(\.showsContent, phase.isIdentity)
                .scaleEffect(phase.isIdentity ? 1 : 0.7)
                .offset(x: phase.isIdentity ? 0 : away)
        }
    }

    private struct Fade: Transition {
        func body(content: Content, phase: TransitionPhase) -> some View { content.opacity(phase.isIdentity ? 1 : 0) }
    }

    private func island(_ g: IslandGeometry) -> some View {
        let shape = IslandShape(top: g.topRadius, bottom: g.bottomRadius, bodyCorner: g.isPanel ? g.bottomRadius : 0,
                                neckLeading: g.isPanel ? g.leading : 0, neckTrailing: g.isPanel ? g.trailing : 0,
                                bodyTop: g.isPanel ? g.shoulder : 0,
                                bar: model.metrics.barHeight - g.y, free: min(4000, model.firstIcon - g.centerOffset),
                                floating: model.metrics.floating)
        let lifted = g.isPanel
        return ZStack(alignment: .top) {
            content
            if model.showsPrivacyDot { privacyDot(g) }
        }
            .frame(width: g.width, height: g.height, alignment: .top)
            // One mask for the whole content. Without the group SwiftUI masks every layer apart and loses some.
            .compositingGroup()
            .clipShape(shape)
            .background {
                shape.fill(.black).shadow(color: .black.opacity(lifted ? 0.45 : 0), radius: lifted ? 14 : 0, y: 6)
                    // On the menu bar a shadow would only look like dirt between the icons.
                    .mask {
                        VStack(spacing: 0) {
                            Color.clear.frame(height: max(0, model.metrics.barHeight - g.y))
                            // Fades in below the bar. Cut off right there, it would draw a line under the menu bar.
                            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 22)
                            Rectangle().padding(.bottom, -60)
                        }
                        .padding(.horizontal, -60)
                    }
                shape.fill(.black)
            }
            .overlay { edge(shape, lifted: lifted) }
            .overlay { hairline(shape, shown: !lifted) }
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

    /// Around the strip, so that it does not dissolve in a dark menu bar. Lightly in the colour of what it shows.
    /// On a light bar the black itself is the outline, and this line disappears in its edge. None at rest.
    private func hairline(_ shape: IslandShape, shown: Bool) -> some View {
        let color: Color? = switch model.presentation {
        case .compact(let id): model.color(of: id)
        case .alert: .white
        case .idle where model.showsPrivacyDot: model.privacy.cameraInUse ? .green : .orange
        default: nil
        }
        return Hairline(color: color ?? .white) { shape.stroke($0, lineWidth: $1) }
            .clipShape(shape)
            // Not along the top of the screen.
            .mask { Rectangle().padding(.horizontal, -20).padding(.top, model.metrics.floating ? 0 : 1) }
            .opacity(shown && color != nil ? 1 : 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// On the strip it has a place of its own at the end. On an open island it sits right under the notch, where
    /// the camera of the Mac has its light too.
    private func privacyDot(_ g: IslandGeometry) -> some View {
        let color: Color = model.privacy.cameraInUse ? .green : .orange, rest = model.restingGeometry
        let side: CGFloat = model.strip.dot == .leading ? -1 : 1
        return Circle().fill(color)
            .frame(width: g.isPanel ? 6 : 7, height: g.isPanel ? 6 : 7)
            .offset(x: g.isPanel ? 0 : side * (rest.width / 2 - 1), y: g.isPanel ? g.shoulder + 3 : (g.height - 7) / 2)
            .transition(.scale.combined(with: .opacity))
            .allowsHitTesting(false)
            .accessibilityLabel(model.privacy.cameraInUse ? tr("Camera in use", "Camera in gebruik") : tr("Microphone in use", "Microfoon in gebruik"))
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
        // The old content is gone before the new one comes in: never two things on top of each other.
        let swap: AnyTransition = reduceMotion ? .opacity : .asymmetric(
            insertion: AnyTransition(.blurReplace).combined(with: .scale(scale: 0.92, anchor: .top))
                .animation(.easeOut(duration: 0.24).delay(Swap.pause)),
            removal: .opacity.animation(.easeOut(duration: Swap.out)))
        switch model.presentation {
        case .idle:
            Color.clear.id("idle")
        case .compact(let id):
            let strip = model.strip
            CompactView(model: model, id: id, geometry: g, minimal: strip.minimal)
                // Beside the dot, not underneath it.
                .padding(strip.dot == .leading ? .leading : .trailing, strip.dot == .none ? 0 : StripLayout.dotWidth)
                // Full and minimal are two pictures too: the time moves from one side of the notch to the other.
                .id(id + (strip.minimal ? " minimal" : "")).transition(swap)
        case .alert:
            if let alert = model.alert {
                AlertView(model: model, alert: alert, geometry: g).id(alert.id).transition(swap)
            }
        case .drop:
            DropZone(targeted: model.dragOnIsland, geometry: g).id("drop").transition(swap)
        case .expanded(let page):
            ExpandedView(model: model, page: page, geometry: g, swap: swap, openMenu: openMenu).id("expanded").transition(swap)
        }
    }
}

/// How one picture makes way for the next.
enum Swap {
    static let out = 0.08
    /// Until the old one is really gone.
    static let pause = 0.11
}

private struct ShowsContent: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    /// False while a loose circle is on its way in or out.
    var showsContent: Bool {
        get { self[ShowsContent.self] }
        set { self[ShowsContent.self] = newValue }
    }
}

/// A thin line in a hint of colour, just visible on a dark menu bar.
struct Hairline<Line: View>: View {
    var color: Color
    @ViewBuilder var line: (Color, CGFloat) -> Line
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.displayScale) private var scale

    var body: some View {
        // One pixel. Half of the line falls outside the shape and is cut off.
        let strong = contrast == .increased, width = 2 / max(1, scale)
        ZStack {
            line(.white.opacity(strong ? 0.6 : 0.2), width)
            line(color.opacity(strong ? 0.6 : 0.42), width)
        }
    }
}

/// The strip at notch height: something on the left, something on the right. Everything it needs to know about its
/// place is given to it, so that it stays as it was while it makes way for something else.
struct CompactView: View {
    var model: IslandModel
    var id: String
    var geometry: IslandGeometry
    /// Too little room beside the icons: only the essence, on the left.
    var minimal: Bool

    var body: some View {
        HStack(spacing: 0) {
            // The small pill of a Mac without a notch has no left and right.
            leading.frame(width: geometry.leading > 0 ? geometry.leading : geometry.notchWidth)
            if geometry.leading > 0 {
                Color.clear.frame(width: geometry.notchWidth)
                trailing.frame(width: geometry.trailing)
            }
        }
        .frame(height: model.metrics.height)
        .activityAccessibility(model, id)
    }

    @ViewBuilder private var leading: some View {
        switch id {
        case IslandModel.musicID:
            Artwork(music: model.music, size: model.metrics.symbolSize, radius: 6)
        case IslandModel.timerID where minimal: words { TimerText(timer: model.timer) }
        case IslandModel.timerID:
            Image(systemName: model.timer.isPaused ? "pause.fill" : "timer")
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(.orange)
        default:
            if let task = model.tasks[id] {
                if minimal, task.label != nil {
                    words { TaskLabel(task: task) }
                } else {
                    ZStack {
                        if minimal { TaskRing(task: task, size: model.metrics.symbolSize) }
                        Image(systemName: task.symbol).font(.system(size: minimal ? 9 : 13, weight: minimal ? .bold : .semibold))
                            .foregroundStyle(task.color)
                    }
                }
            }
        }
    }

    @ViewBuilder private var trailing: some View {
        switch id {
        case _ where minimal: EmptyView()
        case IslandModel.musicID: Visualizer(color: model.music.tint, playing: model.music.isPlaying)
        case IslandModel.timerID: words { TimerText(timer: model.timer) }
        default:
            if let task = model.tasks[id] {
                if task.label != nil { words { TaskLabel(task: task) } }
                else { TaskRing(task: task, size: min(18, model.metrics.symbolSize)) }
            }
        }
    }

    private func words(@ViewBuilder _ text: () -> some View) -> some View {
        text().font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 4)
    }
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
            [model.name(of: id), model.tasks[id]?.detail ?? "", model.tasks[id]?.value ?? "",
             model.tasks[id]?.progress.map { tr("\(Int($0 * 100)) percent", "\(Int($0 * 100)) procent") } ?? tr("in progress", "bezig")]
                .filter { !$0.isEmpty }.joined(separator: ", ")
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
    @Environment(\.showsContent) private var showsContent

    var body: some View {
        ZStack {
            Circle().fill(.black)
            Hairline(color: model.color(of: id)) { Circle().stroke($0, lineWidth: $1) }.clipShape(Circle())
            content
                .opacity(showsContent ? 1 : 0)
                .animation(showsContent ? .easeOut(duration: 0.24).delay(Swap.pause) : .easeOut(duration: Swap.out), value: showsContent)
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

    /// Time that is left, around the edge and in the middle. More use than a picture of a clock.
    private func countdown(_ color: Color, paused: Bool, left: @escaping (Date) -> TimeInterval, fraction: @escaping (Date) -> Double) -> some View {
        TimelineView(.periodic(from: Date(timeIntervalSinceNow: left(.now).truncatingRemainder(dividingBy: 1) - 1 + 0.01), by: paused ? 3600 : 1)) { context in
            ZStack {
                Ring(fraction: fraction(context.date), color: color, size: size - 5, lineWidth: 2)
                if paused {
                    Image(systemName: "pause.fill").font(.system(size: size / 3, weight: .bold)).foregroundStyle(color)
                } else {
                    small(shortCountdown(left(context.date)), color)
                }
            }
        }
    }

    private func small(_ text: String, _ color: Color) -> some View {
        Text(text).font(.system(size: text.count > 2 ? size * 0.33 : size * 0.41, weight: .bold)).monospacedDigit()
            .foregroundStyle(color).lineLimit(1).fixedSize()
    }

    @ViewBuilder private var content: some View {
            switch id {
            case IslandModel.musicID:
                Artwork(music: model.music, size: size - 8, radius: size / 2)
            case IslandModel.timerID:
                countdown(.orange, paused: model.timer.isPaused, left: { model.timer.remaining(at: $0) }, fraction: { model.timer.fraction(at: $0) })
            default:
                if let task = model.tasks[id] {
                    switch task.label {
                    // A score fits; a longer text does not, and then the picture says more.
                    case .text(let text) where text.count <= 3: small(text, task.color)
                    case .countdown(let end):
                        countdown(task.color, paused: false, left: { end.timeIntervalSince($0) },
                                  fraction: { end.timeIntervalSince($0) / max(1, end.timeIntervalSince(task.started)) })
                    case .elapsed:
                        Image(systemName: task.symbol).font(.system(size: size * 0.44, weight: .semibold)).foregroundStyle(task.color)
                    default:
                        ZStack {
                            TaskRing(task: task, size: size - 6)
                            Image(systemName: task.symbol).font(.system(size: size * 0.315, weight: .bold)).foregroundStyle(task.color)
                        }
                    }
                }
            }
    }
}
