import EilandCore
import SwiftUI

struct IslandView: View {
    var model: IslandModel
    var openMenu: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
            if m.floating, case .expanded = model.presentation {
                Tools(model: model, openMenu: openMenu).offset(x: g.centerOffset, y: g.looseToolsRect.minY)
                    // Not before the island itself is down there.
                    .transition(appear(after: 0.3))
            }
            ForEach(Array(model.bubbles.enumerated()), id: \.element) { index, id in
                let r = model.bubbleRect(index)
                BubbleView(model: model, id: id, size: r.width)
                    // Splits off from the island like a drop, and melts back into it.
                    .transition(reduceMotion ? AnyTransition(Fade()) : AnyTransition(Drop(away: r.midX > g.centerOffset ? -r.width - 14 : r.width + 14, down: m.floating ? 3 : 0)))
                    .offset(x: r.midX, y: r.minY)
            }
            island(g)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // In the menu bar the icons stay in sight, whatever moves there. An open island lies over them.
        .mask(FreeArea(edge: g.isPanel ? max(model.firstIcon, IslandPanel.size.width / 2) : model.firstIcon, barHeight: m.barHeight))
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.7), value: model.hovering)
        .animation(spring, value: Look(presentation: model.presentation, geometry: g, bubbles: model.bubbles,
                                       left: model.strip.leftBubbles, dot: model.showsPrivacyDot))
        .environment(\.colorScheme, .dark)
        .symbolRenderingMode(.monochrome)
        .ignoresSafeArea()
    }

    /// Everything except the menu bar icons. The edge moves along with the island, and always lies outside it.
    private struct FreeArea: Shape {
        var edge: CGFloat
        var barHeight: CGFloat
        var animatableData: CGFloat { get { edge } set { edge = newValue } }

        func path(in r: CGRect) -> Path {
            var p = Path(CGRect(x: r.minX, y: r.minY, width: min(r.width, r.width / 2 + edge), height: barHeight))
            p.addRect(CGRect(x: r.minX, y: r.minY + barHeight, width: r.width, height: r.height - barHeight))
            return p
        }
    }

    /// The black circle slides out from under the island. What is on it comes a little later and goes a little
    /// sooner, so that nothing is ever in view twice while it moves from the island to the circle or back.
    private struct Drop: Transition {
        var away: CGFloat
        /// A loose island opens a little lower than its strip, and must still cover the circle.
        var down: CGFloat
        func body(content: Content, phase: TransitionPhase) -> some View {
            content.environment(\.showsContent, phase.isIdentity)
                .scaleEffect(phase.isIdentity ? 1 : 0.7)
                .offset(x: phase.isIdentity ? 0 : away, y: phase.isIdentity ? 0 : down)
        }
    }

    private struct Fade: Transition {
        func body(content: Content, phase: TransitionPhase) -> some View { content.opacity(phase.isIdentity ? 1 : 0) }
    }

    private func island(_ g: IslandGeometry) -> some View {
        let shape = IslandShape(top: g.topRadius, corner: g.bottomRadius, floating: g.floating)
        return ZStack(alignment: .top) {
            content
            if !g.floating, case .expanded = model.presentation {
                // In the strip beside the notch, on the right.
                Tools(model: model, openMenu: openMenu)
                    .padding(.top, (model.metrics.height - PanelLayout.toolSize) / 2 + 1)
                    .padding(.trailing, 10)
                    .frame(width: model.restingGeometry.width, alignment: .trailing)
                    .transition(appear(after: Swap.pause))
            }
            if model.showsPrivacyDot { privacyDot(g) }
        }
            .frame(width: g.width, height: g.height, alignment: .top)
            // One mask for the whole content. Without the group SwiftUI masks every layer apart and loses some.
            .compositingGroup()
            .clipShape(shape)
            // On the menu bar a shadow would only look like dirt between the icons, so only an open island has one.
            .background { shape.fill(.black).shadow(color: .black.opacity(g.isPanel ? 0.35 : 0), radius: g.isPanel ? 12 : 0, y: g.isPanel ? 8 : 0) }
            .overlay { rim(shape, lifted: g.isPanel) }
            .overlay {
                ContrastLine(shape: shape)
                    // Not along the top of the screen, and not around the notch itself.
                    .mask { Rectangle().padding(.horizontal, -20).padding(.top, g.floating ? 0 : 1) }
                    .opacity(g.floating || g.topRadius > 0 ? 1 : 0)
            }
            .contentShape(Rectangle())
            .gesture(press(IslandModel.mainTarget, size: CGSize(width: g.width, height: g.height)))
            .offset(x: g.centerOffset, y: g.y)
    }

    /// A hint of light along the bottom, so the open island stands out on a dark desktop. The top has none: up there
    /// only pure black disappears against the hardware.
    private func rim(_ shape: IslandShape, lifted: Bool) -> some View {
        shape.stroke(.white.opacity(0.1), lineWidth: 1).clipShape(shape)
            .mask(LinearGradient(colors: [.clear, .black], startPoint: .center, endPoint: .bottom))
            .opacity(lifted ? 1 : 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// In the strip it stands at the end, on the right if it fits there. On an open island it is out of the way of
    /// the page: beside the notch, or right under the top edge.
    private func privacyDot(_ g: IslandGeometry) -> some View {
        let camera = g.floating && model.privacy.cameraInUse, rest = model.restingGeometry
        let size: CGFloat = g.isPanel ? 6 : 7
        let x: CGFloat = if g.isPanel { g.floating ? 0 : -g.notchWidth / 2 - 10 }
            else if g.floating { rest.width / 2 - (model.presentation == .idle ? 12.5 : 6.5) }
            else { (model.strip.dot == .leading ? -1 : 1) * (rest.width / 2 - 1) }
        return Circle().fill(camera ? .green : .orange)
            .frame(width: size, height: size)
            .offset(x: x, y: g.isPanel ? (g.floating ? 4 : (model.metrics.height - size) / 2) : (g.height - size) / 2)
            .transition(.scale.combined(with: .opacity))
            .allowsHitTesting(false)
            .accessibilityLabel(camera ? tr("Camera in use", "Camera in gebruik") : tr("Microphone in use", "Microfoon in gebruik"))
    }

    private func press(_ target: String, size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { _ in model.pressBegan(target) }
            .onEnded { value in
                model.pressEnded(target, inside: CGRect(origin: .zero, size: size).insetBy(dx: -4, dy: -4).contains(value.location))
            }
    }

    /// The old content is gone before the new one comes in: never two things on top of each other.
    private var swap: AnyTransition {
        reduceMotion ? .opacity : .asymmetric(
            insertion: AnyTransition(.blurReplace).combined(with: .scale(scale: 0.92, anchor: .top))
                .animation(.easeOut(duration: 0.24).delay(Swap.pause)),
            removal: .opacity.animation(.easeOut(duration: Swap.out)))
    }

    private func appear(after delay: Double) -> AnyTransition {
        .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.24).delay(delay)), removal: .opacity.animation(.easeOut(duration: Swap.out)))
    }

    @ViewBuilder private var content: some View {
        let g = model.restingGeometry
        let top = g.isPanel ? model.extraTop : 0
        switch model.presentation {
        case .idle:
            Color.clear.id("idle")
        case .compact(let id):
            let strip = model.strip, waves = model.tasks[id]?.records == true && strip.trailing <= model.side
            CompactView(model: model, id: id, geometry: g, minimal: strip.minimal)
                // Beside the dot, not underneath it.
                .padding(strip.dot == .leading ? .leading : .trailing, strip.dot == .none ? 0 : StripLayout.dotWidth)
                // Other pictures for less room: the time moves to the other side of the notch, or makes way for a waveform.
                .id(id + (strip.minimal ? " minimal" : waves ? " waves" : "")).transition(swap)
        case .alert:
            if let alert = model.alert {
                AlertView(model: model, alert: alert, geometry: g).padding(.top, top).id(alert.id).transition(swap)
            }
        case .drop:
            DropZone(targeted: model.dragOnIsland, geometry: g).padding(.top, top).id("drop").transition(swap)
        case .expanded(let page):
            ExpandedView(model: model, page: page, geometry: g, swap: swap, openMenu: openMenu)
                .padding(.top, top).id("expanded").transition(swap)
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

/// Black on black has no outline. Whoever asks macOS for more contrast gets one.
struct ContrastLine<Outline: Shape>: View {
    var shape: Outline
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        // Half of the line falls outside the shape and is cut off.
        shape.stroke(.white.opacity(contrast == .increased ? 0.6 : 0), lineWidth: 2).clipShape(shape)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The icon of another app, as Finder shows it.
struct AppIcon<Other: View>: View {
    var app: String
    var size: CGFloat
    /// For an app that is not here.
    @ViewBuilder var other: Other

    var body: some View {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) {
            // Every icon has an empty border of a tenth around it.
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().interpolation(.high)
                .frame(width: size / 0.805, height: size / 0.805)
                .frame(width: size, height: size)
        } else { other }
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

    private var task: TaskInfo? { model.tasks[id] }
    private var picture: CGFloat { model.metrics.symbolSize }

    var body: some View {
        HStack(spacing: 0) {
            if minimal, geometry.floating || (hasWords && task?.app == nil) {
                leading.frame(width: geometry.floating ? geometry.width : geometry.leading)
                Spacer(minLength: 0)
            } else if geometry.floating {
                leading.frame(width: picture).padding(.leading, 5)
                Spacer(minLength: 0)
                trailing.padding(.trailing, 11)
            } else {
                leading.frame(width: picture).padding(.leading, 10)
                Spacer(minLength: 0)
                // Words stand in the middle of their side, a picture has its own distance from the end.
                if !minimal, hasWords { trailing.frame(width: geometry.trailing) } else if !minimal { trailing.padding(.trailing, 12) }
            }
        }
        .frame(width: geometry.width, height: model.metrics.height)
        .activityAccessibility(model, id)
    }

    private var hasWords: Bool { id == IslandModel.timerID || (task?.label != nil && !onlyWaves) }
    /// A recording with little room beside the notch.
    private var onlyWaves: Bool { task?.records == true && !geometry.floating && geometry.trailing <= model.side }

    @ViewBuilder private var leading: some View {
        switch id {
        case IslandModel.musicID:
            Artwork(music: model.music, size: picture, radius: 6)
        case IslandModel.timerID where minimal: words { TimerText(timer: model.timer) }
        case IslandModel.timerID:
            Image(systemName: model.timer.isPaused ? "pause.fill" : "timer")
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(.orange)
        default:
            if let task {
                if let app = task.app {
                    AppIcon(app: app, size: picture) { symbol(task) }
                } else if minimal, task.label != nil {
                    words { TaskLabel(task: task) }
                } else {
                    symbol(task)
                }
            }
        }
    }

    private func symbol(_ task: TaskInfo) -> some View {
        let ring = minimal && task.label == nil
        return ZStack {
            if ring { TaskRing(task: task, size: picture) }
            Image(systemName: task.symbol).font(.system(size: ring ? 9 : 13, weight: ring ? .bold : .semibold))
                .foregroundStyle(task.color)
        }
    }

    @ViewBuilder private var trailing: some View {
        switch id {
        case IslandModel.musicID: Visualizer(color: model.music.tint, playing: model.music.isPlaying)
        case IslandModel.timerID: words { TimerText(timer: model.timer) }
        default:
            if let task {
                HStack(spacing: geometry.floating ? 6 : 2) {
                    if hasWords { words { TaskLabel(task: task) } }
                    if task.records { Visualizer(color: task.color, playing: true) }
                    if task.label == nil { TaskRing(task: task, size: min(18, picture)) }
                }
            }
        }
    }

    private func words(@ViewBuilder _ text: () -> some View) -> some View {
        text().font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, geometry.floating && !minimal ? 0 : 4)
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
            ContrastLine(shape: Circle())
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
                Ring(fraction: fraction(context.date), color: color, size: size - 6, lineWidth: 2.4)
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
