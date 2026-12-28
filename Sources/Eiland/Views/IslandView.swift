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
                    .transition(Swap.fade(after: 0.3))
            }
            ForEach(circles, id: \.name) { _, index, id in
                let r = model.bubbleRect(index)
                BubbleView(model: model, id: id, size: r.width)
                    .transition(drop(r, from: g))
                    .offset(x: r.midX, y: r.minY)
            }
            // Apart from the circles, because these come later and go sooner.
            ForEach(circles, id: \.name) { _, index, id in
                let r = model.bubbleRect(index)
                BubblePicture(model: model, id: id, size: r.width)
                    .transition(reduceMotion ? AnyTransition(.opacity) : .asymmetric(
                        insertion: drop(r, from: g).combined(with: .opacity.animation(.easeOut(duration: 0.2).delay(0.17))),
                        removal: drop(r, from: g).combined(with: .opacity.animation(.easeOut(duration: 0.045)))))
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
        .environment(model.liveSound)
        .symbolRenderingMode(.monochrome)
        .ignoresSafeArea()
    }

    /// On the other side of the island a circle is a new one, so that it does not pass underneath with its picture on.
    private var circles: [(name: String, index: Int, id: String)] {
        model.bubbles.enumerated().map { ($1 + ($0 < model.strip.bubbles ? "" : " left"), $0, $1) }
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

    /// A black circle splits off from the island like a drop, and melts back into it. Its picture shows only when it
    /// is clear of the island, so that nothing is ever cut in half, or in view twice while it moves from one to the other.
    private func drop(_ circle: CGRect, from g: IslandGeometry) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        // A loose island opens a little lower than its strip, and must still cover the circle.
        return AnyTransition(Drop(away: circle.midX > g.centerOffset ? -circle.width - 14 : circle.width + 14, down: g.floating ? 3 : 0))
    }

    private struct Drop: Transition {
        var away: CGFloat
        var down: CGFloat
        func body(content: Content, phase: TransitionPhase) -> some View {
            content.scaleEffect(phase.isIdentity ? 1 : 0.7)
                .offset(x: phase.isIdentity ? 0 : away, y: phase.isIdentity ? 0 : down)
        }
    }

    private func island(_ g: IslandGeometry) -> some View {
        let shape = IslandShape(top: g.topRadius, corner: g.bottomRadius, floating: g.floating)
        return ZStack(alignment: .top) {
            // Under the pointer a loose island also grows upwards, and then its content stays where it was.
            content.offset(y: model.restingGeometry.y - g.y)
            if !g.floating, case .expanded = model.presentation {
                // In the strip beside the notch, on the right.
                Tools(model: model, openMenu: openMenu)
                    .padding(.top, (model.metrics.height - PanelLayout.toolSize) / 2 + 1)
                    .padding(.trailing, 10)
                    .frame(width: model.restingGeometry.width, alignment: .trailing)
                    .transition(Swap.fade())
            }
            if model.showsPrivacyDot { privacyDot(g) }
            // Nothing shows where the camera is, not even while something passes or fades in beside it.
            if !g.floating, !model.looksBehindCamera {
                Rectangle().fill(.black).frame(width: g.notchWidth, height: model.metrics.height).offset(x: -g.centerOffset).allowsHitTesting(false)
            }
        }
            .frame(width: g.width, height: g.height, alignment: .top)
            // One mask for the whole content. Without the group SwiftUI masks every layer apart and loses some.
            .compositingGroup()
            .clipShape(shape)
            // On the menu bar a shadow would only look like dirt between the icons, so only an open island has one.
            .background { Surface(shape: shape, glass: model.isGlass, shadow: g.isPanel) }
            .overlay { GlassEdge(shape: shape, glass: model.isGlass) }
            .overlay {
                ContrastLine(shape: shape)
                    // Not along the top of the screen, and not around the notch itself.
                    .mask { Rectangle().padding(.horizontal, -20).padding(.top, g.floating ? 0 : 1) }
                    .opacity(g.floating || g.topRadius > 0 ? 1 : 0)
            }
            // Whoever pushes the pointer against the top of the screen means the loose island too.
            .contentShape(Reach(edge: g.y))
            .gesture(press(IslandModel.mainTarget, size: CGSize(width: g.width, height: g.height)))
            .opacity(model.isGone ? 0 : 1)
            .animation(.easeOut(duration: 0.15), value: model.isGone)
            .offset(x: g.centerOffset, y: g.y)
    }

    /// In the strip it stands at the end, on the right if it fits there. On an open island it is out of the way of
    /// the page: beside the notch, or right under the top edge.
    private func privacyDot(_ g: IslandGeometry) -> some View {
        let camera = g.floating && model.privacy.cameraInUse, rest = model.restingGeometry
        let size: CGFloat = g.isPanel ? 6 : 7
        let x: CGFloat = if g.isPanel { g.floating ? 0 : -g.notchWidth / 2 - 10 }
            // In the smallest pill there is nothing else, so there it stands in the middle.
            else if g.floating { model.presentation == .idle && rest.width < 60 ? 0 : rest.width / 2 - (model.presentation == .idle ? 12.5 : 6.5) }
            // Beside the bare notch it stands in the middle of its own room, or the camera would cover part of it.
            else if model.strip.dot == .leading { -rest.width / 2 + (rest.leading > 0 ? 4.5 : 0) }
            else { rest.width / 2 - (rest.trailing > 0 ? 4.5 : 0) }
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
                model.pressEnded(target, inside: CGRect(origin: .zero, size: size).insetBy(dx: -4, dy: -8).contains(value.location))
            }
    }

    /// The old content is gone before the new one comes in: never two things on top of each other.
    private var swap: AnyTransition { swap(out: Swap.out) }
    /// Sooner gone, because the island gets smaller and would cut it off.
    private var closing: AnyTransition { swap(out: 0.045) }

    /// Pressed again while it goes away: as soon as the island is low enough again to show all of it.
    private var back: AnyTransition { .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.12).delay(0.07)), removal: .opacity.animation(.easeOut(duration: 0.045))) }

    private func swap(out: Double) -> AnyTransition {
        reduceMotion ? Swap.fade() : .asymmetric(
            insertion: AnyTransition(.blurReplace).combined(with: .scale(scale: 0.92, anchor: .top))
                .animation(.easeOut(duration: 0.24).delay(Swap.pause)),
            removal: .opacity.animation(.easeOut(duration: out)))
    }

    @ViewBuilder private var content: some View {
        let g = model.restingGeometry
        let top = g.isPanel ? model.extraTop : 0
        switch model.presentation {
        case .idle:
            Color.clear.id("idle")
                // Without a pointer this is the way to the overview.
                .accessibilityElement().accessibilityLabel("Eiland").accessibilityAddTraits(.isButton)
                .accessibilityAction { model.expand(.home) }
        case .compact(let id):
            let strip = model.strip, waves = model.tasks[id]?.records == true && strip.trailing <= model.side
            CompactView(model: model, id: id, geometry: g, minimal: strip.minimal)
                // Beside the dot, not underneath it.
                .padding(strip.dot == .leading ? .leading : .trailing, strip.dot == .none ? 0 : StripLayout.dotWidth)
                // Other pictures for less room: the time moves to the other side of the notch, or makes way for a waveform.
                .id(id + (strip.minimal ? " minimal" : waves ? " waves" : "")).transition(swap)
        case .alert:
            if let alert = model.alert {
                // The bar for the volume is always the same one, also when a key brings it back while it goes away.
                AlertView(model: model, alert: alert, geometry: g).padding(.top, top).id(alert.isLevel ? AnyHashable("level") : alert.id)
                    .transition(alert.isLevel && model.levelMotion.comesBack ? back : closing)
            }
        case .drop:
            if let offer = model.offer {
                FileDropPage(offer: offer, floating: g.floating, glass: model.isGlass).frame(width: g.width, height: g.height).padding(.top, top).id("drop").transition(closing)
            }
        case .expanded(let page):
            ExpandedView(model: model, page: page, geometry: g, swap: swap)
                .allowsHitTesting(model.takesClicks)
                .accessibilityAction(.escape) { model.collapse() }
                .padding(.top, top).id("expanded").transition(closing)
        }
    }
}

/// How one picture makes way for the next.
enum Swap {
    static let out = 0.08
    /// Until the old one is really gone.
    static let pause = 0.11

    static func fade(after delay: Double = pause) -> AnyTransition {
        .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.24).delay(delay)), removal: .opacity.animation(.easeOut(duration: out)))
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
        Spoken(changes: hasWords) { strip.activityAccessibility(model, id) }
    }

    private var strip: some View {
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
                // Words get smaller before they come under the notch.
                if !minimal { trailing.frame(maxWidth: geometry.trailing - 11, alignment: .trailing).padding(.trailing, hasWords ? 10 : 12) }
            }
        }
        .frame(width: geometry.width, height: model.metrics.height)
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
            Image(systemName: model.timer.isPaused ? "pause.fill" : model.timer.kind.symbol)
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
            Symbol(name: task.symbol, size: ring ? 9 : 13, weight: ring ? .bold : .semibold, widest: ring ? picture * 0.6 : 18)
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
                    if task.records { Visualizer(color: task.color, playing: true, follows: false) }
                    if task.label == nil { TaskRing(task: task, size: min(18, picture)) }
                }
            }
        }
    }

    private func words(@ViewBuilder _ text: () -> some View) -> some View {
        text().font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, minimal ? 4 : 0)
    }
}

extension View {
    /// Compact and minimal show little more than a picture; say what it is and let VoiceOver open it.
    func activityAccessibility(_ model: IslandModel, _ id: String) -> some View {
        let label = switch id {
        case IslandModel.musicID:
            [model.music.label, model.music.track?.kind == .sound ? "" : model.music.track?.title ?? "", model.music.track?.artist ?? "",
             model.music.isPlaying ? tr("playing", "speelt") : tr("paused", "gepauzeerd")].filter { !$0.isEmpty }.joined(separator: ", ")
        case IslandModel.timerID:
            tr("\(model.name(of: id)), \(model.timer.text(at: .now)) left", "\(model.name(of: id)), nog \(model.timer.text(at: .now))")
        default:
            [model.name(of: id), model.tasks[id]?.detail ?? "", model.tasks[id]?.value ?? "",
             model.tasks[id]?.howFar ?? tr("in progress", "bezig")]
                .filter { !$0.isEmpty }.joined(separator: ", ")
        }
        return accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { model.expand(.activity(id)) }
    }
}

/// VoiceOver reads the time as it is now, not as it was when the island was last drawn. For everyone else that costs nothing.
struct Spoken<Content: View>: View {
    var changes: Bool
    @ViewBuilder var content: () -> Content
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        if changes, voiceOver { TimelineView(.periodic(from: .now, by: 1)) { _ in content() } } else { content() }
    }
}

struct TimerText: View {
    var timer: Countdown

    var body: some View {
        TimelineView(.periodic(from: phase, by: timer.isPaused ? 3600 : 1)) { context in
            Text(timer.text(at: context.date))
                .monospacedDigit().contentTransition(.identity)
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
        Spoken(changes: id == IslandModel.timerID || model.tasks[id]?.label != nil) { circle.activityAccessibility(model, id) }
    }

    private var circle: some View {
        ZStack {
            Surface(shape: Circle(), glass: model.isGlass)
            ContrastLine(shape: Circle())
        }
        .frame(width: size, height: size)
        .scaleEffect(model.pressed == id ? 0.92 : 1)
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in model.pressBegan(id) }
            .onEnded { value in
                model.pressEnded(id, inside: CGRect(x: -4, y: -4, width: size + 8, height: size + 8).contains(value.location))
            })
    }
}

/// What is on that circle.
struct BubblePicture: View {
    var model: IslandModel
    var id: String
    var size: CGFloat

    var body: some View {
        content
            .frame(width: size, height: size)
            // Here and not on the circle itself, where it would shine through the island while the circle is under it.
            .overlay { GlassEdge(shape: Circle(), glass: model.isGlass) }
            .scaleEffect(model.pressed == id ? 0.92 : 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// Time that is left, around the edge and in the middle. More use than a picture of a clock.
    private func countdown(_ color: Color, paused: Bool, left: @escaping (Date) -> TimeInterval, fraction: @escaping (Date) -> Double) -> some View {
        TimelineView(.periodic(from: Date(timeIntervalSinceNow: left(.now).truncatingRemainder(dividingBy: 1) - 1 + 0.01), by: paused ? 3600 : 1)) { context in
            ZStack {
                Ring(fraction: fraction(context.date), color: color, size: size - 6, lineWidth: size > 24 ? 2.4 : 2)
                if paused {
                    Image(systemName: "pause.fill").font(.system(size: size / 3, weight: .bold)).foregroundStyle(color)
                } else if size > 20 {
                    // In the low menu bar of an older Mac there is only room for the ring.
                    small(shortCountdown(left(context.date)), color)
                }
            }
        }
    }

    private func small(_ text: String, _ color: Color) -> some View {
        Text(text).font(.system(size: size * (text.count > 2 ? 0.33 : text.count == 2 ? 0.36 : 0.41), weight: .bold)).monospacedDigit()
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
                    case .text(let text) where text.count <= 3 && textWidth(text, .systemFont(ofSize: size * 0.33, weight: .bold)) <= size - 6: small(text, task.color)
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

/// Where a click counts. Always far enough up, also while a loose island is still on its way there.
private struct Reach: Shape {
    let edge: CGFloat
    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX - edge, y: rect.minY - 12, width: rect.width + 2 * edge, height: rect.height + 12 + edge))
    }
}
