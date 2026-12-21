import EilandCore
import SwiftUI

struct ExpandedView: View {
    var model: IslandModel
    var page: IslandModel.Page
    var geometry: IslandGeometry
    /// Only the page changes; the row of buttons above it stays.
    var swap: AnyTransition
    var openMenu: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: geometry.shoulder)
            HStack(spacing: 2) {
                ForEach(model.pages.filter { if case .activity = $0 { true } else { false } }, id: \.self, content: tab)
                Spacer()
                ForEach(model.pages.filter { if case .activity = $0 { false } else { true } }, id: \.self, content: tab)
                Button(action: openMenu) {
                    Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold)).dimmed(0.5)
                }
                .buttonStyle(RoundButton(size: 24))
                .help(tr("Options", "Opties"))
                .accessibilityLabel(tr("Options", "Opties"))
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .frame(height: IslandModel.tabsHeight)

            ZStack {
                Group {
                switch page {
                case .home: HomePage(model: model)
                case .notes: NotesPage(model: model, store: model.notes)
                case .activity(IslandModel.musicID): MusicPage(music: model.music) { model.openFromPage(IslandModel.musicID) }
                case .activity(IslandModel.timerID): TimerPage(timer: model.timer)
                case .activity(let id):
                    if let task = model.tasks[id] { TaskPage(task: task) { model.openFromPage(id) } end: { model.end(id) } }
                }
                }
                .id(page).transition(swap)
            }
            .padding(.horizontal, 22)
            .frame(maxHeight: .infinity)
        }
        .frame(width: geometry.width, height: geometry.height)
        .background { if page == .activity(IslandModel.musicID) { glow.transition(.opacity) } }
    }

    /// The colour of the artwork shines softly through. It fades out towards the neck, where only pure black blends in.
    private var glow: some View {
        RadialGradient(colors: [model.music.tint.opacity(0.34), model.music.tint.opacity(0.1), .clear],
                       center: UnitPoint(x: 0.13, y: 0.45), startRadius: 0, endRadius: 230)
            .mask {
                VStack(spacing: 0) {
                    Color.clear.frame(height: geometry.shoulder)
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 24)
                    Rectangle()
                }
            }
            .opacity(model.music.artwork == nil ? 0 : 1)
            .animation(.easeInOut(duration: 0.6), value: model.music.tint)
            .animation(.easeInOut(duration: 0.6), value: model.music.artwork == nil)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func tab(_ tab: IslandModel.Page) -> some View {
        Button { model.expand(tab) } label: {
            Image(systemName: symbol(tab)).font(.system(size: 11, weight: .semibold)).dimmed(tab == page ? 1 : 0.45)
        }
        .buttonStyle(RoundButton(background: .white.opacity(tab == page ? 0.14 : 0), size: 24))
        .help(label(tab))
        .accessibilityLabel(label(tab))
        .accessibilityAddTraits(tab == page ? .isSelected : [])
    }

    private func symbol(_ tab: IslandModel.Page) -> String {
        switch tab {
        case .home: "house.fill"
        case .notes: "note.text"
        case .activity(IslandModel.musicID): "music.note"
        case .activity(IslandModel.timerID): "timer"
        case .activity(let id): model.tasks[id]?.symbol ?? "terminal.fill"
        }
    }

    private func label(_ tab: IslandModel.Page) -> String {
        switch tab {
        case .home: tr("Overview", "Overzicht")
        case .notes: tr("Notepad", "Kladblok")
        case .activity(let id): model.name(of: id)
        }
    }
}

private struct MusicPage: View {
    var music: MusicController
    var openPlayer: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Artwork(music: music, size: 56, radius: 12)
                    .shadow(color: .black.opacity(0.4), radius: 6, y: 3)
                VStack(alignment: .leading, spacing: 2) {
                    Marquee(text: music.track?.title ?? "", font: .systemFont(ofSize: 15, weight: .semibold))
                    Marquee(text: music.track?.artist ?? "", font: .systemFont(ofSize: 13), opacity: 0.6)
                }
                .padding(.trailing, 4)
                .accessibilityElement(children: .combine)
                Visualizer(color: music.tint, playing: music.isPlaying)
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: openPlayer)
            .help("Open \(music.track?.player.name ?? tr("the player", "de speler"))")
            TimelineView(.periodic(from: .now, by: 0.5)) { context in
                Scrubber(position: music.position(at: context.date), duration: music.track?.duration ?? 0) { music.seek(to: $0) }
            }
            HStack(spacing: 22) {
                button("backward.fill", size: 18, label: tr("Previous", "Vorige")) { music.previous() }
                button(music.isPlaying ? "pause.fill" : "play.fill", size: 26, label: music.isPlaying ? tr("Pause", "Pauze") : tr("Play", "Speel af")) {
                    music.playPause()
                }
                button("forward.fill", size: 18, label: tr("Next", "Volgende")) { music.next() }
            }
            .frame(height: 36)
            if music.controlDenied { PermissionHint(player: music.track?.player.name ?? tr("the player", "de speler")) }
        }
        .task {
            // Keeps the bar right when someone jumps ahead in the player itself.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                music.sync()
            }
        }
    }

    private func button(_ symbol: String, size: CGFloat, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size)).foregroundStyle(.white).contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(RoundButton(size: 40))
        .disabled(music.controlDenied)
        .opacity(music.controlDenied ? 0.35 : 1)
        .accessibilityLabel(label)
    }
}

private struct PermissionHint: View {
    var player: String

    var body: some View {
        Button {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                NSWorkspace.shared.open(url)
            }
        } label: {
            Text(tr("Allow Eiland to control \(player)…", "Sta Eiland toe \(player) te bedienen…")).font(.system(size: 11, weight: .medium)).foregroundStyle(.cyan)
        }
        .buttonStyle(.plain)
    }
}

private struct Scrubber: View {
    var position: TimeInterval
    var duration: TimeInterval
    var seek: (TimeInterval) -> Void
    @State private var dragged: Double?
    @State private var hovering = false

    var body: some View {
        if duration > 0 { bar } else {
            // Live radio has no length to jump around in.
            Text("Live").font(.system(size: 11, weight: .semibold)).dimmed(0.6).frame(maxWidth: .infinity).frame(height: 14)
        }
    }

    private var bar: some View {
        let fraction = min(1, dragged ?? position / duration)
        let shown = dragged.map { $0 * duration } ?? position
        let long = duration >= 3600
        return HStack(spacing: 8) {
            Text(clockText(shown)).frame(width: long ? 48 : 38, alignment: .leading)
            GeometryReader { space in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.22))
                    Capsule().fill(.white.opacity(0.9)).frame(width: space.size.width * fraction)
                }
                .frame(height: dragged == nil && !hovering ? 5 : 8)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { dragged = min(1, max(0, $0.location.x / space.size.width)) }
                    .onEnded { _ in
                        if let dragged { seek(dragged * duration) }
                        dragged = nil
                    })
                .onHover { hovering = $0 }
                .animation(.spring(response: 0.25, dampingFraction: 0.75), value: dragged == nil && !hovering)
            }
            Text("-" + clockText(max(0, duration - shown))).frame(width: long ? 54 : 42, alignment: .trailing)
        }
        .font(.system(size: 11, weight: .medium)).monospacedDigit()
        .dimmed(0.55)
        // Twice as tall to the pointer as it looks.
        .frame(height: 28)
        .padding(.vertical, -7)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Position", "Positie"))
        .accessibilityValue(tr("\(clockText(shown)) of \(clockText(duration))", "\(clockText(shown)) van \(clockText(duration))"))
        .accessibilityAdjustableAction { direction in
            seek(min(duration, max(0, position + (direction == .increment ? 15 : -15))))
        }
    }
}

private struct TimerPage: View {
    var timer: Countdown

    var body: some View {
        HStack(spacing: 10) {
            Button { timer.togglePause() } label: {
                Image(systemName: timer.isPaused ? "play.fill" : "pause.fill").font(.system(size: 18)).foregroundStyle(.orange)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(RoundButton(background: .orange.opacity(0.25), size: 46))
            .accessibilityLabel(timer.isPaused ? tr("Resume", "Ga verder") : tr("Pause", "Pauze"))
            Button { timer.cancel() } label: {
                Image(systemName: "xmark").font(.system(size: 18, weight: .medium)).foregroundStyle(.white)
            }
            .buttonStyle(RoundButton(background: Color(white: 0.25), size: 46))
            .accessibilityLabel(tr("Cancel timer", "Annuleer timer"))
            Button { timer.addMinute() } label: {
                Text("+1").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
            }
            .buttonStyle(RoundButton(background: Color(white: 0.25), size: 46))
            .accessibilityLabel(tr("Add a minute", "Minuut erbij"))
            Spacer()
            TimerText(timer: timer).font(.system(size: 40, weight: .light))
        }
        .padding(.bottom, 8)
    }
}

struct TaskPage: View {
    var task: TaskInfo
    var openSource: () -> Void
    var end: () -> Void

    private static let detailFont = NSFont.systemFont(ofSize: 12), valueFont = NSFont.monospacedDigitSystemFont(ofSize: 22, weight: .light)

    /// Two lines of explanation need more room than one, and no bar needs less.
    static func height(_ task: TaskInfo) -> CGFloat {
        let taken = rightWidth(task) + (task.attached ? 0 : 42) + 34 + 12 + 44
        let twoLines = textWidth(task.detail ?? "", detailFont) > 390 - taken - 10
        return 74 + (task.progress == nil ? 0 : 18) + (twoLines ? 15 : 0) + (task.value != nil && task.until != nil ? 6 : 0)
    }

    private static func rightWidth(_ task: TaskInfo) -> CGFloat {
        let text = task.widestLabel ?? (task.progress != nil ? "100%" : task.attached ? "00:00" : "")
        return textWidth(text, valueFont)
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                HStack(spacing: 12) {
                    Image(systemName: task.symbol).font(.system(size: 22, weight: .medium)).foregroundStyle(task.color).frame(width: 34)
                    VStack(alignment: .leading, spacing: 1) {
                        Marquee(text: task.title, font: .systemFont(ofSize: 14, weight: .semibold))
                        if let detail = task.detail {
                            Text(detail).font(.system(size: 12)).dimmed(0.6).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    right.font(.system(size: 22, weight: .light)).monospacedDigit().lineLimit(1).fixedSize()
                }
                .contentShape(Rectangle())
                .onTapGesture(perform: openSource)
                if !task.attached {
                    Button(action: end) {
                        Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                    }
                    .buttonStyle(RoundButton(background: Color(white: 0.25), size: 32))
                    .help(tr("End", "Beëindig"))
                    .accessibilityLabel(tr("End \(task.title)", "Beëindig \(task.title)"))
                }
            }
            if let progress = task.progress {
                GeometryReader { space in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.18))
                        Capsule().fill(task.color).frame(width: max(5, space.size.width * progress))
                    }
                }
                .frame(height: 5)
                .animation(.easeOut(duration: 0.3), value: progress)
            }
        }
        .padding(.bottom, 10)
    }

    /// What it says beside the notch, else how far it is. How long it has been running says something only of a
    /// command that is really running.
    @ViewBuilder private var right: some View {
        if let value = task.value, let until = task.until {
            VStack(alignment: .trailing, spacing: 0) {
                Text(value).foregroundStyle(task.color)
                TaskLabel(task: { var t = task; t.value = nil; t.until = until; t.color = .white; return t }()).font(.system(size: 11, weight: .medium)).opacity(0.6)
            }
        } else if task.label != nil {
            TaskLabel(task: task)
        } else if let progress = task.progress {
            Text("\(Int((progress * 100).rounded()))%").foregroundStyle(task.color)
        } else if task.attached {
            TimelineView(.periodic(from: task.started, by: 1)) { context in
                Text(clockText(context.date.timeIntervalSince(task.started))).foregroundStyle(task.color)
            }
        }
    }
}

private struct HomePage: View {
    var model: IslandModel

    var body: some View {
        VStack(spacing: 12) {
            if let track = model.music.track, !model.stack.visible.contains(IslandModel.musicID) {
                HStack(spacing: 10) {
                    Artwork(music: model.music, size: 34, radius: 8)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(track.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                        Text(track.artist).font(.system(size: 11)).dimmed(0.6)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 8)
                    Button { model.music.playPause() } label: {
                        Image(systemName: model.music.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 17)).foregroundStyle(.white)
                    }
                    .buttonStyle(RoundButton(size: 34))
                    .disabled(model.music.controlDenied)
                    .opacity(model.music.controlDenied ? 0.35 : 1)
                    .accessibilityLabel(model.music.isPlaying ? tr("Pause", "Pauze") : tr("Play", "Speel af"))
                }
            }
            HStack {
                Text("Timer").font(.system(size: 14, weight: .semibold)).foregroundStyle(.orange)
                Spacer()
                HStack(spacing: 8) {
                    ForEach([1, 5, 10, 25, 60], id: \.self) { minutes in
                        Button {
                            model.timer.start(Double(minutes) * 60)
                            model.expand(.activity(IslandModel.timerID))
                        } label: {
                            Text("\(minutes)").font(.system(size: 16, weight: .medium)).monospacedDigit().foregroundStyle(.orange)
                        }
                        .buttonStyle(RoundButton(background: .orange.opacity(0.22), size: 42))
                        .accessibilityLabel(tr("\(minutes) minute timer", "Timer van \(minutes) \(minutes == 1 ? "minuut" : "minuten")"))
                    }
                }
                Text("min").font(.system(size: 12)).dimmed(0.5)
            }
            HStack(spacing: 14) {
                if let reading = model.power.reading {
                    HStack(spacing: 5) {
                        BatteryGlyph(reading: reading)
                        Text("\(reading.level)%").monospacedDigit()
                    }
                }
                Label(model.audio.outputName, systemImage: model.audio.outputSymbol)
                Spacer(minLength: 0)
                if model.privacy.cameraInUse {
                    Label(tr("Camera on", "Camera aan"), systemImage: "video.fill").foregroundStyle(.green)
                }
                if !model.privacy.microphoneUsers.isEmpty {
                    Label(model.privacy.microphoneUsers.joined(separator: ", "), systemImage: "mic.fill").foregroundStyle(.orange)
                }
            }
            .font(.system(size: 12, weight: .medium))
            .dimmed(0.65)
            .lineLimit(1)
        }
        .padding(.bottom, 10)
    }
}
