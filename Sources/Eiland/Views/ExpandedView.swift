import EilandCore
import SwiftUI

/// The page of an open island. With a notch the strip beside the camera housing is part of it, so every page
/// starts its words below that. Only the artwork reaches up beside the notch.
struct ExpandedView: View {
    var model: IslandModel
    var page: IslandModel.Page
    var geometry: IslandGeometry
    var swap: AnyTransition

    var body: some View {
        let row = PanelLayout.rowTop(floating: model.metrics.floating)
        ZStack(alignment: .top) {
            Group {
                switch page {
                case .home: HomePage(model: model).padding(.top, row + 4)
                case .calendar: CalendarPage(model: model).padding(.top, model.metrics.floating ? row + 4 : row)
                case .setup: SetupPage(model: model).padding(.top, row)
                case .house: HousePage(model: model).padding(.top, row)
                case .duplicate(let duplicate): AdvicePage(model: model, duplicate: duplicate).padding(.top, row)
                case .activity(IslandModel.musicID): MusicPage(music: model.music) { model.openFromPage(IslandModel.musicID) }
                case .activity(IslandModel.timerID): TimerPage(timer: model.timer).padding(.top, row)
                case .activity(let id):
                    if let task = model.tasks[id] {
                        // Several downloads can be folded out.
                        let isUnfolded = id == IslandModel.downloadsID && model.downloading.count > 1 ? model.preferences.listsDownloads : nil
                        VStack(spacing: 0) {
                            TaskPage(task: task, isUnfolded: isUnfolded) { model.preferences.listsDownloads.toggle() } openSource: { model.openFromPage(id) } end: { model.end(id) }
                            if isUnfolded == true { DownloadList(downloads: model.downloading, show: model.show).transition(DownloadList.appears) }
                        }
                        .padding(.top, row)
                    }
                }
            }
            .id(page).transition(swap)
        }
        .frame(width: geometry.width, height: geometry.height, alignment: .top)
    }
}

private struct MusicPage: View {
    var music: MusicController
    var openPlayer: () -> Void
    @Environment(LiveSound.self) private var sound: LiveSound?

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                Artwork(music: music, size: 62, radius: 15)
                VStack(alignment: .leading, spacing: 2) {
                    Marquee(text: music.track?.title ?? "", font: .systemFont(ofSize: 17, weight: .bold))
                    Marquee(text: second, font: .systemFont(ofSize: 15), opacity: 0.63)
                }
                // Below the notch, which a long title would otherwise run into.
                .padding(.top, 15)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(.default, openPlayer)
                Visualizer(color: music.tint, playing: music.isPlaying, large: true).frame(height: 62).padding(.trailing, 2)
            }
            .frame(height: 62)
            .contentShape(Rectangle())
            .onTapGesture(perform: openPlayer)
            .help("Open \(music.track?.player.name ?? tr("the player", "de speler"))")
            // An app that only plays sound has no time to show, and gets buttons with words instead.
            if kind == .sound { SoundButtons(music: music, open: openPlayer).padding(.top, 14).transition(Swap.fade()) } else { player.transition(Swap.fade()) }
            if music.controlDenied { PermissionHint(player: music.track?.player.name ?? tr("the player", "de speler")).padding(.top, 10) }
            else if let sound, sound.isRefused { SoundHint(sound: sound).padding(.top, 10) }
        }
        .padding(.horizontal, 24)
        .padding(.top, 24)
        .task {
            // Keeps the bar right when someone jumps ahead in the player itself.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                music.sync()
            }
        }
    }

    private var kind: MusicController.Track.Kind { music.track?.kind ?? .song }
    /// Who made it, or what the app does.
    private var second: String {
        guard kind == .sound else { return music.track?.artist ?? "" }
        return music.isPlaying ? tr("Playing sound", "Speelt geluid") : tr("Paused", "Gepauzeerd")
    }

    @ViewBuilder private var player: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            // Not a moment from before someone jumped ahead, or the time would tick back first.
            Scrubber(position: music.position(at: max(context.date, .now)), duration: music.track?.duration ?? 0) { music.seek(to: $0) }
        }
        .allowsHitTesting(music.canSeek)
        .padding(.top, 16)
        HStack(spacing: 32) {
            if kind == .video {
                button("gobackward.10", size: 25, label: tr("10 seconds back", "10 seconden terug"), works: music.canSeek) { music.jump(-10) }
            } else {
                button("backward.fill", size: 26, label: tr("Previous", "Vorige"), works: music.canSkip(false)) { music.previous() }
            }
            button(music.isPlaying ? "pause.fill" : "play.fill", size: 42,
                   label: music.isPlaying ? tr("Pause", "Pauze") : tr("Play", "Speel af"), works: music.takesPress) { music.playPause() }
            if kind == .video {
                button("goforward.10", size: 25, label: tr("10 seconds forward", "10 seconden vooruit"), works: music.canSeek) { music.jump(10) }
            } else {
                button("forward.fill", size: 26, label: tr("Next", "Volgende"), works: music.canSkip(true)) { music.next() }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 34)
        // Only Spotify and Apple Music tell in what order they play.
        .overlay { if music.icon == nil { OrderButtons(music: music) } }
        .padding(.top, 9)
    }

    private func button(_ symbol: String, size: CGFloat, label: String, works: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            // The triangle looks as large as the two bars when it is a little smaller.
            TurningSymbol(name: symbol) { Image(systemName: $0).font(.system(size: $0 == "play.fill" ? 38 : size)).foregroundStyle(.white) }
        }
        .buttonStyle(RoundButton(size: 48))
        .disabled(!works)
        .opacity(works ? 1 : 0.35)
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
            Text(tr("Allow Eiland to control \(player)…", "Sta Eiland toe \(player) te bedienen…")).font(.system(size: 12, weight: .medium)).foregroundStyle(.cyan)
        }
        .buttonStyle(.plain)
    }
}

/// For whoever wants the bars to follow the sound, while macOS does not let Eiland hear it.
private struct SoundHint: View {
    var sound: LiveSound

    var body: some View {
        Button { sound.openSettings() } label: {
            Text(tr("Allow Eiland to hear the sound…", "Sta Eiland toe het geluid te horen…")).font(.system(size: 12, weight: .medium)).foregroundStyle(.cyan)
                // Easier to hit, and it takes no more room.
                .padding(6).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(-6)
        .onAppear { sound.reconsider() }
    }
}

private struct Scrubber: View {
    var position: TimeInterval
    var duration: TimeInterval
    var seek: (TimeInterval) -> Void
    @State private var dragged: Double?
    @State private var hovering = false

    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)

    var body: some View {
        if duration > 0 { bar } else {
            // Live radio has no length to jump around in.
            Text("Live").font(.system(size: 12, weight: .semibold)).dimmed(0.63).frame(maxWidth: .infinity).frame(height: 15)
        }
    }

    private var bar: some View {
        let fraction = min(1, dragged ?? position / duration)
        let shown = dragged.map { $0 * duration } ?? position
        // As wide as they will ever be, so that the bar keeps its length.
        let widest = clockText(duration)
        return HStack(spacing: 10) {
            Text(clockText(shown)).fixedSize().frame(width: textWidth(widest, Self.font), alignment: .leading)
            GeometryReader { space in
                ZStack(alignment: .leading) {
                    Rectangle().fill(.white.opacity(0.28))
                    Rectangle().fill(.white).frame(width: space.size.width * fraction)
                }
                .clipShape(Capsule())
                // Only the height springs. The bar itself is where the pointer is, also when that is thrown aside.
                .animation(.spring(response: 0.25, dampingFraction: 0.75)) { $0.frame(height: dragged == nil && !hovering ? 6 : 9) }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { dragged = min(1, max(0, $0.location.x / space.size.width)) }
                    .onEnded { _ in
                        if let dragged { seek(dragged * duration) }
                        dragged = nil
                    })
                .onHover { hovering = $0 }
            }
            Text("-" + clockText(max(0, duration - shown))).fixedSize().frame(width: textWidth("-" + widest, Self.font), alignment: .trailing)
        }
        .font(Font(Self.font as CTFont))
        .dimmed(0.63)
        // Taller to the pointer than it looks.
        .frame(height: 27)
        .padding(.vertical, -6)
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
        HStack(spacing: 0) {
            Button { timer.togglePause() } label: {
                TurningSymbol(name: timer.isPaused ? "play.fill" : "pause.fill") { Image(systemName: $0).font(.system(size: 22)).foregroundStyle(.orange) }
            }
            .buttonStyle(RoundButton(background: .orange.opacity(0.29), size: 48))
            .accessibilityLabel(timer.isPaused ? tr("Resume", "Ga verder") : tr("Pause", "Pauze"))
            .padding(.trailing, 10)
            Button { timer.cancel() } label: {
                Image(systemName: "xmark").font(.system(size: 19, weight: .medium)).foregroundStyle(.white)
            }
            .buttonStyle(RoundButton(background: .white.opacity(0.23), size: 48))
            .accessibilityLabel(tr("Cancel timer", "Annuleer timer"))
            Spacer(minLength: 0)
            HStack(alignment: .lastTextBaseline, spacing: 10) {
                Text(timer.kind.name).font(.system(size: 15, weight: .medium)).foregroundStyle(.orange).fixedSize()
                TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                    TimerText(timer: timer).font(.system(size: size, weight: .light))
                }
            }
        }
        .frame(height: 48)
        .padding(.leading, 20)
        .padding(.trailing, 24)
    }

    /// An hour or more needs smaller digits.
    private var size: CGFloat {
        let left = timer.remaining(at: .now).rounded(.up)
        return left >= 36_000 ? 28 : left >= 3600 ? 34 : 42
    }
}

/// The page of a call, a recording, a download, or something of your own.
struct TaskPage: View {
    var task: TaskInfo
    /// For one with a list underneath: whether that shows. A click on the words then does that.
    var isUnfolded: Bool?
    var unfold: () -> Void = {}
    var openSource: () -> Void
    var end: () -> Void

    @State private var isTouched = false

    private static let detailFont = NSFont.systemFont(ofSize: 13), valueFont = NSFont.monospacedDigitSystemFont(ofSize: 17, weight: .medium)

    /// What it needs on top of `PanelLayout.task`: for a second line of explanation, and for a bar.
    static func extraHeight(_ task: TaskInfo) -> CGFloat { (wraps(task) ? 8 : 0) + (task.progress == nil ? 0 : 20) }

    private static func wraps(_ task: TaskInfo) -> Bool {
        let right = rightWidth(task)
        var taken: CGFloat = 22 + 48 + 12
        if right > 0 { taken += 12 + right }
        taken += hasButton(task) ? 12 + 46 + 20 : 26
        return textWidth(task.detail ?? "", detailFont) > PanelLayout.task.width - taken
    }

    private static func rightWidth(_ task: TaskInfo) -> CGFloat {
        let text = task.widestLabel ?? (task.progress != nil ? "100%" : task.attached ? "00:00" : "")
        return max(textWidth(text, valueFont), task.value != nil && task.until != nil ? 48 : 0)
    }

    /// Your own activity can be ended here. A call or a command ends by itself, so there the button opens the app.
    private static func hasButton(_ task: TaskInfo) -> Bool { !task.attached || task.source != nil || task.file != nil }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                HStack(spacing: 12) {
                    ActivityIcon(task: task)
                    VStack(alignment: .leading, spacing: 1) {
                        if let detail = task.detail {
                            Text(detail).font(.system(size: 13)).dimmed(0.63).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        }
                        if let isUnfolded {
                            HStack(spacing: 6) {
                                Text(task.title).font(.system(size: 17, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                                Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold)).dimmed(isTouched ? 1 : 0.63)
                                    .rotationEffect(.degrees(isUnfolded ? 180 : 0))
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        } else { Marquee(text: task.title, font: .systemFont(ofSize: 17, weight: .bold)) }
                    }
                    right.font(.system(size: 17, weight: .medium)).monospacedDigit().oneLine(Self.rightWidth(task))
                }
                .contentShape(Rectangle())
                .onTapGesture(perform: isUnfolded == nil ? openSource : unfold)
                .onHover { isTouched = $0 }
                .modifier(Unfolds(isUnfolded: isUnfolded, unfold: unfold))
                if Self.hasButton(task) { button }
            }
            .frame(height: Self.wraps(task) ? 56 : 48)
            .padding(.leading, 22)
            .padding(.trailing, Self.hasButton(task) ? 20 : 26)
            if let progress = task.progress { Bar(fraction: progress, color: task.color).frame(height: 6).padding(.horizontal, 28) }
        }
    }

    /// Says what a click on the words does, also to VoiceOver.
    private struct Unfolds: ViewModifier {
        var isUnfolded: Bool?
        var unfold: () -> Void

        func body(content: Content) -> some View {
            if let isUnfolded {
                content.help(isUnfolded ? tr("Hide the list", "Verberg de lijst") : tr("Show each download", "Toon elke download"))
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint(isUnfolded ? tr("Hides the list", "Verbergt de lijst") : tr("Shows each download", "Toont elke download"))
                    .accessibilityAction(.default, unfold)
            } else { content }
        }
    }

    @ViewBuilder private var button: some View {
        if let call = task.call {
            JoinButton(call: call, title: task.title, size: 46, action: openSource)
        } else if task.attached {
            Button(action: openSource) {
                Image(systemName: "arrow.up.right").font(.system(size: 19, weight: .bold)).foregroundStyle(task.color.onTop)
            }
            .buttonStyle(RoundButton(background: task.color, size: 46))
            .help("Open \(task.title)")
            .accessibilityLabel("Open \(task.title)")
        } else {
            Button(action: end) {
                Image(systemName: "xmark").font(.system(size: 18, weight: .medium)).foregroundStyle(.white)
            }
            .buttonStyle(RoundButton(background: .white.opacity(0.23), size: 46))
            .help(task.id == IslandModel.filesID ? tr("Cancel", "Annuleer") : tr("End", "Beëindig"))
            .accessibilityLabel(task.id == IslandModel.filesID ? tr("Cancel \(task.title)", "Annuleer \(task.title)") : tr("End \(task.title)", "Beëindig \(task.title)"))
        }
    }

    /// What it says beside the notch, else how far it is. How long it has been running says something only of a
    /// command that is really running.
    @ViewBuilder private var right: some View {
        if let value = task.value, let until = task.until {
            VStack(alignment: .trailing, spacing: 1) {
                Text(value).foregroundStyle(task.color)
                TaskLabel(task: { var t = task; t.value = nil; t.until = until; t.color = .white; return t }()).font(.system(size: 13)).opacity(0.63)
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

/// What macOS shows as well, and where to switch that off.
private struct AdvicePage: View {
    var model: IslandModel
    var duplicate: Duplicate

    var body: some View {
        VStack(spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.pink)
                    .overlay { Symbol(name: duplicate.symbol, size: 23, weight: .semibold, widest: 32).foregroundStyle(.white) }
                    .frame(width: 48, height: 48)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(duplicate.question).font(.system(size: 17, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                    Text(duplicate.advice).font(.system(size: 13)).dimmed(0.63).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
            .frame(height: 74, alignment: .top)
            HStack(spacing: 10) {
                button(tr("Leave It", "Zo laten"), .white.opacity(0.23)) { model.collapse() }
                button(duplicate.action, .blue) { model.settle(duplicate) }
            }
        }
        .padding(.horizontal, 22)
    }

    private func button(_ title: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white) }
            .buttonStyle(RoundButton(background: color, size: 36, width: (PanelLayout.advice.width - 44 - 10) / 2))
    }
}

private struct HomePage: View {
    var model: IslandModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach([1, 5, 10, 25, 60], id: \.self) { minutes in
                    if minutes > 1 { Spacer(minLength: 0) }
                    let more = model.timer.isActive
                    // A slide that began here is not a click.
                    Button { if !model.slide.tookPress { model.pickTime(minutes) } } label: {
                        VStack(spacing: -1) {
                            Text(more ? "+\(minutes)" : "\(minutes)").font(.system(size: more ? 18 : 20, weight: .semibold)).monospacedDigit().foregroundStyle(.orange)
                            Text("min").font(.system(size: 10)).dimmed(0.63)
                        }
                    }
                    .buttonStyle(RoundButton(background: .white.opacity(model.isGlass ? 0.13 : 0.175), size: 52))
                    .help(more ? tr("Add to the timer. Drag sideways for any other time.", "Bij de timer. Sleep opzij voor een andere tijd.")
                        : tr("Start a timer. Drag sideways for any other time.", "Start een timer. Sleep opzij voor een andere tijd."))
                    .accessibilityLabel(more ? tr("\(minutes) more minutes", "\(minutes) \(minutes == 1 ? "minuut" : "minuten") erbij") : tr("\(minutes) minute timer", "Timer van \(minutes) \(minutes == 1 ? "minuut" : "minuten")"))
                }
            }
            .slidesToATime(model)
            .padding(.horizontal, 22)
            HStack(spacing: 16) {
                left.layoutPriority(1)
                Spacer(minLength: 0)
                right
            }
            .givesWay(to: model.slide)
            .overlay { SlideHint(model: model) }
            .font(.system(size: 12, weight: .medium))
            .dimmed(0.63)
            .lineLimit(1)
            .frame(height: 15)
            .padding(.horizontal, 26)
            .padding(.top, model.metrics.floating ? 17 : 13)
        }
        .task { await model.audio.readOutputBattery() }
    }

    /// Who is listening or watching matters more than the battery.
    @ViewBuilder private var left: some View {
        if model.privacy.cameraInUse || !model.privacy.microphoneUsers.isEmpty {
            HStack(spacing: 12) {
                if model.privacy.cameraInUse {
                    Label(tr("Camera on", "Camera aan"), systemImage: "video.fill").foregroundStyle(.green)
                }
                if !model.privacy.microphoneUsers.isEmpty {
                    Label(model.privacy.microphoneUsers.joined(separator: ", "), systemImage: "mic.fill").foregroundStyle(.orange)
                }
            }
            .labelStyle(Tight())
        } else if model.awake.isOn {
            // Easy to forget, so it can be turned off right here.
            Button { model.awake.stop() } label: {
                Label(model.awake.text, systemImage: "cup.and.saucer.fill").labelStyle(Tight()).foregroundStyle(.white)
                    .frame(height: 27).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.vertical, -6)
            .help(tr("Turn off", "Zet uit"))
            .accessibilityHint(tr("Turns it off", "Zet het uit"))
        } else if let reading = model.power.reading {
            Text(tr("Battery \(reading.level)%", "Batterij \(reading.level)%")).monospacedDigit()
        }
    }

    /// Music that went out of sight can go on from here.
    @ViewBuilder private var right: some View {
        if let track = model.music.track, !model.stack.visible.contains(IslandModel.musicID), model.music.hasButton {
            Button { model.music.playPause() } label: {
                Label(track.title, systemImage: model.music.isPlaying ? "pause.fill" : "play.fill").labelStyle(Tight())
                    .foregroundStyle(.white)
                    .frame(height: 27).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.vertical, -6)
            .disabled(!model.music.takesPress)
            .accessibilityLabel((model.music.isPlaying ? tr("Pause", "Pauze") : tr("Play", "Speel af")) + " " + track.title)
        } else if !model.audio.outputName.isEmpty, !(model.privacy.cameraInUse && !model.privacy.microphoneUsers.isEmpty) {
            // "MacBook Pro Speakers" is a long name for the Mac itself.
            let name = [" Speakers", " luidsprekers", "-luidsprekers"].reduce(model.audio.outputName) { $0.replacingOccurrences(of: $1, with: "") }
            if let battery = model.audio.outputBattery {
                // The number comes first: however long the name is, it must not push the number out.
                HStack(spacing: 4) {
                    Image(systemName: model.audio.outputSymbol)
                    Text("\(battery)%").monospacedDigit().fixedSize()
                    Text(name)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(tr("Sound via \(name), battery \(battery) percent", "Geluid via \(name), batterij \(battery) procent"))
            } else {
                Text(tr("Sound via \(name)", "Geluid via \(name)"))
            }
        }
    }

    private struct Tight: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 4) { configuration.icon; configuration.title }
        }
    }
}
