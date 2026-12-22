import AppKit
import EilandCore
import Observation
import SwiftUI

@MainActor @Observable
final class IslandModel {
    enum Page: Hashable { case activity(String), home, notes }
    enum Presentation: Equatable { case idle, compact(String), alert(UUID), expanded(Page), drop }

    static let musicID = "music"
    static let timerID = "timer"
    static let downloadsID = "downloads"
    static let callID = "call"
    static let maxTasks = 10

    var metrics = NotchMetrics(width: 185, height: 32, floating: false)
    /// From the middle of the notch to the first menu bar icon. Careful until it has been measured.
    var firstIcon: CGFloat = 140
    var room: CGFloat { max(0, firstIcon - metrics.width / 2) }
    private(set) var stack = ActivityStack()
    private(set) var tasks: [String: TaskInfo] = [:]
    private(set) var alerts: [IslandAlert] = []
    private(set) var page: Page? { didSet { if page != oldValue { pageChanged() } } }
    /// Something is being dragged close to the island, or right above it.
    private(set) var dragNearby = false
    private(set) var dragOnIsland = false
    /// Goes up every time the text field of the notepad should take the keyboard.
    private(set) var keyboardRequests = 0
    private(set) var hovering = false
    private(set) var pressed: String?

    let preferences = Preferences()
    let music = MusicController()
    let timer = Countdown()
    let power = PowerMonitor()
    let audio = AudioMonitor()
    let downloads = DownloadMonitor()
    let privacy = PrivacyMonitor()
    let network = NetworkMonitor()
    let accessories = AccessoryMonitor()
    let playerInFront = PlayerInFront()
    let notes: NotesStore
    /// What starts by itself later on.
    @ObservationIgnored private(set) var schedule: Schedule
    @ObservationIgnored private var planTimer: Timer?
    @ObservationIgnored private var clockObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var calls = CallTracker()
    @ObservationIgnored private var sound: [CallTracker.User] = []
    @ObservationIgnored private var callTask: Task<Void, Never>?

    init(notesFolder: URL = SocketPath.folder) {
        notes = NotesStore(folder: notesFolder)
        schedule = Schedule(folder: notesFolder)
    }

    /// Lets the window take the keyboard from the app the user works in, and give it back.
    @ObservationIgnored var onKeyboard: (Bool) -> Void = { _ in }
    @ObservationIgnored var onPreferences: () -> Void = {}
    @ObservationIgnored var mouseIsDown: () -> Bool = { false }
    /// Opened with the shortcut: closes by itself after one note.
    @ObservationIgnored private var quickEntry = false
    /// Behind the lock screen nobody sees an alert, so they wait.
    @ObservationIgnored private var locked = false
    private let alarm = NSSound(named: "Glass")

    /// True while the context menu is open, so the island does not close underneath it.
    @ObservationIgnored var menuOpen = false
    /// Where the strip and its circles were when the island opened. The pointer may still be there, beside the open island.
    @ObservationIgnored var openedFrom: ClosedRange<CGFloat>?
    @ObservationIgnored private var staleTicks = 0
    @ObservationIgnored private var pressTask: Task<Void, Never>?
    @ObservationIgnored private var hoverTask: Task<Void, Never>?
    @ObservationIgnored private var hapticTask: Task<Void, Never>?
    /// The self test runs without noise.
    @ObservationIgnored var muted = false
    @ObservationIgnored private var collapseTask: Task<Void, Never>?
    @ObservationIgnored private var alertTask: Task<Void, Never>?
    @ObservationIgnored private var pauseTask: Task<Void, Never>?
    @ObservationIgnored private var ringTask: Task<Void, Never>?
    @ObservationIgnored private var expiryTask: Task<Void, Never>?
    @ObservationIgnored private var demoTask: Task<Void, Never>?

    // MARK: What is on screen

    var alert: IslandAlert? { alerts.first }
    var ringing: IslandAlert? { alerts.first(where: \.isTimer) }

    var presentation: Presentation {
        if dragNearby { return .drop }
        if let page { return .expanded(page) }
        if let alert { return .alert(alert.id) }
        if let primary = stack.primary { return .compact(primary) }
        return .idle
    }

    var bubbles: [String] {
        guard case .compact = presentation else { return [] }
        let strip = strip
        return Array(stack.bubbles.prefix(strip.bubbles + strip.leftBubbles))
    }

    /// The first circles stand on the right of the island. What does not fit there goes to the left.
    func bubbleRect(_ index: Int) -> CGRect {
        let right = strip.bubbles, g = geometry
        return index < right ? g.bubbleRect(index, metrics: metrics) : g.bubbleRect(index - right, left: true, metrics: metrics)
    }

    /// The circle at this place, with x from the middle of the notch and y down from the top.
    func bubble(at point: CGPoint) -> String? {
        let all = bubbles
        return all.indices.first { bubbleRect($0).insetBy(dx: -3, dy: -3).contains(point) }.map { all[$0] }
    }

    /// What fits between the notch and the menu bar icons.
    var strip: StripLayout {
        var sides: (leading: CGFloat, trailing: CGFloat, minimal: CGFloat) = (0, 0, 0)
        var bubbles = 0, records = false
        switch presentation {
        case .compact(let id):
            sides = compactSides(id)
            bubbles = stack.bubbles.count
            records = tasks[id]?.records == true
        case .alert where alert?.kind == .unlocked: sides = (side, side, side)
        default: break
        }
        func fit(_ trailing: CGFloat) -> StripLayout {
            .fit(leading: sides.leading, trailing: trailing, minimalLeading: sides.minimal, bubbles: bubbles,
                 bubbleSize: IslandGeometry.bubbleSize(metrics), dot: showsPrivacyDot, room: room,
                 // Without a notch to go around, the pill is then only as wide as what it shows.
                 minimalRoom: metrics.floating && sides.minimal > 0 ? max(0, firstIcon - sides.minimal / 2) : nil,
                 centered: metrics.floating)
        }
        let whole = fit(sides.trailing)
        guard whole.minimal, records else { return whole }
        // No room for the time of a recording. Then its waveform may still fit.
        let short = fit(side)
        return short.minimal ? whole : short
    }

    var pages: [Page] { stack.visible.map(Page.activity) + [.home] + (preferences.isOn(.notes) ? [.notes] : []) }

    /// Beside a notch the camera of the Mac has a light of its own, so there only the microphone needs a dot.
    var showsPrivacyDot: Bool {
        preferences.isOn(.privacy) && (!privacy.microphoneUsers.isEmpty || (metrics.floating && privacy.cameraInUse))
    }

    /// The outline without the hover effect, the privacy dot and a taller notch, which the content is laid out in.
    var restingGeometry: IslandGeometry {
        switch presentation {
        case .idle: return .idle(metrics)
        case .compact: return stripGeometry
        case .alert: return alertGeometry
        case .expanded(let page):
            let size = pageSize(page)
            return .panel(metrics, width: size.width, height: size.height)
        case .drop: return .panel(metrics, width: dragOnIsland ? 350 : 330, height: 122)
        }
    }

    private var stripGeometry: IslandGeometry {
        let strip = strip
        guard metrics.floating else { return .row(metrics, leading: strip.leading, trailing: strip.trailing) }
        // Without a notch to keep in the middle, the pill stands there together with its circles. A small one is all content.
        let circles = CGFloat(strip.bubbles) * (IslandGeometry.bubbleSize(metrics) + IslandGeometry.bubbleGap) / 2
        var pill = metrics
        if strip.minimal { pill.width = strip.leading }
        let side = strip.minimal ? 0 : strip.trailing
        return .row(pill, leading: side + circles, trailing: side - circles)
    }

    var geometry: IslandGeometry {
        var g = outline
        // The little curves at the top reach outside the strip. With an icon right there, they have to go.
        if !g.isPanel { g.topRadius = min(g.topRadius, max(0, firstIcon - g.maxX)) }
        return g
    }

    /// The pages count on a notch of 32 points. On a screen that shows more, it is taller.
    var extraTop: CGFloat { metrics.floating ? 0 : max(0, metrics.height - 32) }

    private var outline: IslandGeometry {
        var g = restingGeometry
        if g.isPanel { g.height += extraTop }
        if metrics.floating, page != nil { g.looseTools = tools.count + 1 }
        let strip = strip
        if !g.isPanel, strip.dot != .none {
            if !metrics.floating {
                if strip.dot == .leading { g.leading += StripLayout.dotWidth } else { g.trailing += StripLayout.dotWidth }
                (g.topRadius, g.bottomRadius) = (6, 12)
            } else if presentation != .idle {
                // Stays in the middle. The bare pill has room enough as it is.
                g.leading += StripLayout.dotWidth / 2
                g.trailing += StripLayout.dotWidth / 2
            }
        }
        guard page == nil, !dragNearby, hovering else { return g }
        if !metrics.floating { g.topRadius = max(6, g.topRadius) }
        let (side, down): (CGFloat, CGFloat) = pressed == Self.mainTarget ? (2, 1) : (5, 4)
        // Grows only as far as there is room before the icons, and equally on both sides, so it does not seem to move.
        let room = g.isPanel ? side : min(side, strip.slack)
        return g.grown(leading: room, trailing: room, height: down)
    }

    /// Text beside the notch, with a little air on both sides.
    static let labelFont = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
    private func slot(_ text: String) -> CGFloat { max(side, min(100, textWidth(text, Self.labelFont) + 12)) }

    /// Room for a picture beside the notch. Without a notch, what the pill is wider than the bare one, on both sides.
    var side: CGFloat {
        guard metrics.floating else { return 40 }
        if case .compact = presentation, !stack.bubbles.isEmpty { return 30 }
        return 38
    }

    private func compactSides(_ id: String) -> (leading: CGFloat, trailing: CGFloat, minimal: CGFloat) {
        let task = tasks[id]
        let text = id != Self.timerID ? task?.widestLabel : timer.total >= 3600 ? "0:00:00" : timer.total >= 600 ? "00:00" : "0:00"
        // The icon of its app says more about a call than how long it lasts.
        let minimal = text.flatMap { task?.app == nil ? slot($0) : nil } ?? (metrics.floating ? 38 : side)
        // Without a notch there is room for everything inside the pill.
        guard !metrics.floating, let text else { return (side, side, minimal) }
        return (side, slot(text) + (task?.records == true ? 24 : 0), minimal)
    }

    private var alertGeometry: IslandGeometry {
        guard let alert, alert.kind != .unlocked else { return stripGeometry }
        let size = alert.face(notes: notes)?.size(floating: metrics.floating) ?? PanelLayout.alert
        return .panel(metrics, width: size.width, height: size.height)
    }

    private func pageSize(_ page: Page) -> CGSize {
        let floating = metrics.floating
        var size = floating ? PanelLayout.taskFloating : PanelLayout.task
        switch page {
        case .home: size = floating ? PanelLayout.homeFloating : PanelLayout.home
        case .notes: size = CGSize(width: 390, height: 36 + NotesPage.height(count: notes.notes.count))
        case .activity(Self.musicID):
            size = floating ? PanelLayout.musicFloating : PanelLayout.music
            if music.controlDenied { size.height += 24 }
        case .activity(Self.timerID): size = floating ? PanelLayout.timerFloating : PanelLayout.timer
        case .activity(let id): size.height += tasks[id].map(TaskPage.extraHeight) ?? 0
        }
        return size
    }

    // MARK: Start

    func wire() {
        music.onChange = { [weak self] in self?.musicChanged() }
        timer.onChange = { [weak self] in self?.timerChanged() }
        timer.onFinish = { [weak self] total in self?.timerFinished(total) }
        power.onPlugChange = { [weak self] in self?.show(.power($0), feature: .power) }
        power.onChargingChange = { [weak self] in self?.chargingChanged($0) }
        power.onLow = { [weak self] in self?.show(.lowBattery($0), feature: .power) }
        downloads.onChange = { [weak self] in self?.downloadsChanged($0) }
        downloads.onFinish = { [weak self] name, file in self?.downloaded(name, file) }
        audio.onConnected = { [weak self] name, symbol, airPlay in self?.connected(name, symbol, airPlay: airPlay) }
        audio.onMute = { [weak self] in self?.show(.status($0 ? .muted : .unmuted), feature: .sound) }
        accessories.onConnected = { [weak self] name, symbol in self?.connected(name, symbol, airPlay: false) }
        network.onNews = { [weak self] in self?.networkChanged($0) }
        privacy.onSound = { [weak self] in self?.heard($0) }
        playerInFront.onChange = { [weak self] in self?.playerMoved() }
    }

    func start() {
        wire()
        if preferences.isOn(.music) { music.start() }
        playerInFront.start()
        timer.restore()
        power.start()
        audio.start()
        if preferences.isOn(.downloads) { downloads.start() }
        privacy.start()
        network.start()
        accessories.start()
        // What should have started while the Mac was asleep or off, or before the clock was changed.
        clockObservers = [
            NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.startPlanned() }
            },
            NotificationCenter.default.addObserver(forName: .NSSystemClockDidChange, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.startPlanned(); self?.watchDeadlines() }
            },
        ]
        startPlanned()
        if preferences.consumeFirstLaunch() { show(.welcome) }
    }

    // MARK: Activities

    private func musicChanged() {
        playerMoved()
        pauseTask?.cancel()
        guard preferences.isOn(.music), music.track != nil else { return remove(Self.musicID) }
        if music.isPlaying {
            stack.add(Self.musicID)
        } else {
            // Like on iPhone, paused music stays in view for a while.
            pauseTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled, let self else { return }
                if self.page == .activity(Self.musicID) { self.musicChanged() } else { self.remove(Self.musicID) }
            }
        }
    }

    /// The music steps aside while its own app is in view, and grows back out of the notch when you leave that app.
    func playerMoved() {
        let player = stack.contains(Self.musicID) || music.isPlaying ? music.track?.player.rawValue : nil
        let aside: Set<String> = playerInFront.shows(player) ? [Self.musicID] : []
        if stack.aside != aside { stack.aside = aside }
    }

    /// Someone uses the microphone or the speakers, or stopped doing so.
    func heard(_ users: [CallTracker.User]) {
        sound = users
        let next = calls.update(users, now: Date())
        callTask?.cancel()
        callTask = next.map { next in
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(max(0, next.timeIntervalSinceNow) + 0.05))
                guard !Task.isCancelled, let self else { return }
                self.heard(self.sound)
            }
        }
        guard preferences.isOn(.calls), let session = calls.session else {
            if tasks[Self.callID] != nil { remove(Self.callID) }
            return
        }
        guard tasks[Self.callID]?.started != session.started else { return }
        var app = session.app
        // The same part of macOS does the talking for FaceTime and for calls through your iPhone.
        let phone = CallTracker.apps.first { $0.id == "com.apple.mobilephone" }
        if app.id == "com.apple.FaceTime", let phone, !Self.isRunning(app.id), Self.isRunning(phone.id) { app = phone }
        remove(Self.callID)
        tasks[Self.callID] = TaskInfo(id: Self.callID, title: app.name,
                                      detail: app.isRecorder ? tr("Recording", "Neemt op") : tr("In a call", "In gesprek"),
                                      symbol: app.isRecorder ? "waveform" : "phone.fill", color: app.isRecorder ? .red : .green,
                                      started: session.started, source: app.id, attached: true, counts: true, records: app.isRecorder)
        stack.add(Self.callID)
        watchDeadlines()
    }

    private static func isRunning(_ bundleID: String) -> Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }

    private func networkChanged(_ news: NetworkWatch.News) {
        switch news {
        case .wifiOff: show(.status(.wifiOff), feature: .wifi)
        case .offline: show(.status(.offline), feature: .internet)
        case .online: show(.status(.online), feature: .internet)
        case .hotspot: show(.status(.hotspot), feature: .internet)
        }
    }

    private func timerChanged() {
        if timer.isActive {
            dismissAlerts { $0.isTimer }
            stack.add(Self.timerID)
        } else {
            remove(Self.timerID)
        }
    }

    private func timerFinished(_ total: TimeInterval) {
        // Whoever is typing goes on typing; the notepad then shows the timer itself.
        if page != .notes { page = nil }
        show(.timerDone(total))
        ringTask?.cancel()
        ringTask = Task { [weak self] in
            // For a minute, or until someone stops it. The sound itself lasts 1.65 seconds.
            for _ in 0..<30 {
                guard !Task.isCancelled, let self, self.ringing != nil else { return }
                if !self.muted { self.alarm?.play() }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func connected(_ name: String, _ symbol: String, airPlay: Bool) {
        let how = airPlay ? "AirPlay" : tr("Connected", "Verbonden")
        guard let id = show(.connected(name: name, symbol: symbol, how: how, battery: nil), feature: .audio), !airPlay else { return }
        Task {
            // Right after connecting, the battery is often not known yet.
            for _ in 0..<4 {
                let level = await AudioMonitor.bluetoothBattery(of: name)
                guard let index = alerts.firstIndex(where: { $0.id == id }) else { return }
                if let level { alerts[index].kind = .connected(name: name, symbol: symbol, how: how, battery: level); return }
                try? await Task.sleep(for: .seconds(0.7))
            }
        }
    }

    /// Goes from "Plugged In" to "Charging" while it is on screen, but is no news by itself.
    private func chargingChanged(_ reading: PowerMonitor.Reading) {
        guard let index = alerts.firstIndex(where: { if case .power = $0.kind { true } else { false } }) else { return }
        alerts[index].kind = .power(reading)
    }

    private func downloadsChanged(_ summary: DownloadMonitor.Summary?) {
        guard preferences.isOn(.downloads), let summary else { return remove(Self.downloadsID) }
        let format = { (bytes: Int64) in ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
        let title = summary.count > 1 ? "\(summary.count) downloads" : summary.name ?? "Download"
        let detail = summary.total.map { tr("\(format(summary.received)) of \(format($0))", "\(format(summary.received)) van \(format($0))") }
            ?? (summary.received > 0 ? format(summary.received) : nil)
        tasks[Self.downloadsID] = TaskInfo(id: Self.downloadsID, title: title, detail: detail, symbol: "arrow.down", color: .blue,
                                           progress: summary.progress, started: tasks[Self.downloadsID]?.started ?? Date(),
                                           attached: true, file: summary.file ?? DownloadMonitor.folder)
        stack.add(Self.downloadsID)
    }

    private func downloaded(_ name: String?, _ file: URL?) {
        show(.downloaded(name: name, file: file ?? DownloadMonitor.folder), feature: .downloads)
    }

    /// In Finder, which may look at files that Eiland itself has no access to.
    private func reveal(_ file: URL) {
        if file == DownloadMonitor.folder { NSWorkspace.shared.open(file) } else { NSWorkspace.shared.activateFileViewerSelecting([file]) }
    }

    func remove(_ id: String) {
        stack.remove(id)
        tasks[id] = nil
        if page == .activity(id) { page = nil }
    }

    func screenLocked() {
        locked = true
        alertTask?.cancel()
        collapse()
    }

    func screenUnlocked() {
        locked = false
        show(.unlocked, feature: .unlock)
        runAlerts()
    }

    func toggle(_ feature: Feature) {
        preferences.toggle(feature)
        switch feature {
        case .music: if preferences.isOn(.music) { music.start() } else { music.stop() }
        case .tasks where !preferences.isOn(.tasks): ownTasks.forEach(remove)
        case .calls: heard(sound)
        case .downloads: if preferences.isOn(.downloads) { downloads.start() } else { downloads.stop() }
        case .notes where page == .notes: collapse()
        default: break
        }
        onPreferences()
    }

    // MARK: Commands from Terminal

    func handle(_ command: Command) -> Reply {
        switch command.verb {
        case .timer:
            if command.seconds == 0 { timer.cancel(); break }
            guard let seconds = command.seconds, seconds >= 1, seconds <= 24 * 3600 else {
                return Reply(ok: false, error: tr("Invalid duration", "Ongeldige duur"))
            }
            timer.start(seconds)
        case .note:
            guard preferences.isOn(.notes) else {
                return Reply(ok: false, error: tr("The notepad is turned off in Eiland's menu", "Het kladblok staat uit in het menu van Eiland"))
            }
            guard let text = command.text, Note(typed: text) != nil else { return Reply(ok: false, error: tr("The note is empty", "De notitie is leeg")) }
            guard let note = notes.add([.text(text)]) else { return Reply(ok: false, error: tr("Could not save. Is the disk full?", "Bewaren lukt niet. Is de schijf vol?")) }
            confirm(note)
        case .demo:
            demo()
        case .start:
            guard preferences.isOn(.tasks) else {
                return Reply(ok: false, error: tr("Terminal commands are turned off in Eiland's menu", "Opdrachten uit Terminal staan uit in het menu van Eiland"))
            }
            guard let id = taskID(command) else { return Reply(ok: false, error: tr("No name given", "Geen naam opgegeven")) }
            if let at = command.at, at > Date().timeIntervalSince1970 + 0.5 {
                guard schedule.add(command) else { return Reply(ok: false, error: tr("There are already \(Schedule.limit) activities waiting to start", "Er staan al \(Schedule.limit) activiteiten klaar om te starten")) }
                planNext()
                return Reply(ok: true, error: Self.remark(command))
            }
            if let until = command.until, until > 0, until <= Date().timeIntervalSince1970 {
                return Reply(ok: false, error: tr("That time has passed", "Die tijd is al geweest"))
            }
            guard tasks[id] != nil || ownTasks.count < Self.maxTasks else {
                return Reply(ok: false, error: tr("There are already \(Self.maxTasks) activities", "Er lopen al \(Self.maxTasks) activiteiten"))
            }
            begin(id, command, started: Date())
            return Reply(ok: true, error: Self.remark(command))
        case .update:
            guard let id = taskID(command), var task = tasks[id] else {
                return Reply(ok: false, error: tr("This activity is not running", "Deze activiteit loopt niet"))
            }
            if let title = command.title { task.title = title }
            if let detail = command.detail { task.detail = detail.isEmpty ? nil : detail }
            if let symbol = command.symbol { task.symbol = Self.symbol(symbol) }
            if let color = Self.color(command.color) { task.color = color }
            if let progress = command.progress { task.progress = progress < 0 ? nil : progress }
            if let value = command.value { task.value = value.isEmpty ? nil : value }
            if let until = command.until { task.until = until > 0 ? Date(timeIntervalSince1970: until) : nil }
            if !task.attached, command.until != nil { task.expires = Self.expiry(task) }
            tasks[id] = task
            watchDeadlines()
            if command.alert == true { show(.taskNews(task)) }
            return Reply(ok: true, error: Self.remark(command))
        case .stop:
            guard let id = taskID(command) else { return Reply(ok: false, error: tr("No name given", "Geen naam opgegeven")) }
            // One that has yet to start is simply called off.
            let planned = command.id.map { schedule.remove($0) } ?? false
            planNext()
            guard let task = tasks[id] else {
                return planned ? Reply(ok: true) : Reply(ok: false, error: tr("This activity is not running", "Deze activiteit loopt niet"))
            }
            remove(id)
            dismissAlerts { if case .taskNews(let old) = $0.kind { old.id == id } else { false } }
            if let outcome = command.outcome {
                show(.taskDone(task, success: outcome == .success, elapsed: Date().timeIntervalSince(task.started)))
            }
        }
        return Reply(ok: true)
    }

    /// Those from Terminal, links and Shortcuts.
    private var ownTasks: [String] { tasks.keys.filter { $0.hasPrefix("task:") } }

    private func begin(_ id: String, _ command: Command, started: Date) {
        var task = TaskInfo(id: id, title: command.title ?? command.id ?? "", detail: command.detail.flatMap { $0.isEmpty ? nil : $0 },
                            symbol: Self.symbol(command.symbol), color: Self.color(command.color) ?? .cyan,
                            progress: command.progress.flatMap { $0 < 0 ? nil : $0 }, value: command.value.flatMap { $0.isEmpty ? nil : $0 },
                            until: command.until.flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }, started: started,
                            source: command.source, attached: command.attached ?? false)
        if !task.attached { task.expires = Self.expiry(task) }
        tasks[id] = task
        stack.add(id)
        watchDeadlines()
        if command.alert == true { show(.taskNews(task)) }
    }

    /// Like ActivityKit, an activity lasts eight hours at most. One with an end of its own stays a little longer
    /// than that end, because the pizza may be late.
    private static func expiry(_ task: TaskInfo) -> Date {
        task.until?.addingTimeInterval(15 * 60) ?? task.started.addingTimeInterval(8 * 3600)
    }

    // MARK: Later

    /// A plan from Terminal or a link waits here for its moment.
    private func planNext() {
        planTimer?.invalidate()
        planTimer = nil
        guard let next = schedule.next else { return }
        let timer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.startPlanned() } }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        planTimer = timer
    }

    func startPlanned() {
        for command in schedule.due(Date()) where preferences.isOn(.tasks) {
            guard let id = taskID(command), tasks[id] != nil || ownTasks.count < Self.maxTasks else { continue }
            begin(id, command, started: command.at.map(Date.init(timeIntervalSince1970:)) ?? Date())
        }
        planNext()
    }

    func callOff(_ id: String) {
        schedule.remove(id)
        planNext()
    }

    /// Something about a running activity changes at a known moment: its countdown ends, or its time is up.
    private func watchDeadlines() {
        expiryTask?.cancel()
        let moments = tasks.values.flatMap { [$0.until, $0.expires, $0.counts && !$0.isLong ? $0.started.addingTimeInterval(3600) : nil] }
        guard let next = moments.compactMap({ $0 }).min() else { return }
        expiryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, next.timeIntervalSinceNow) + 0.02))
            guard !Task.isCancelled else { return }
            self?.passDeadlines(Date())
        }
    }

    private func passDeadlines(_ now: Date) {
        for var task in Array(tasks.values) {
            if let expires = task.expires, expires <= now { remove(task.id); continue }
            if task.counts, now.timeIntervalSince(task.started) >= 3600 { task.isLong = true }
            if let until = task.until, until <= now {
                task.until = nil
                task.value = task.value ?? tr("now", "nu")
                // Not when the Mac slept through it.
                if now.timeIntervalSince(until) < 60 { show(.taskNews(task)) }
            }
            if tasks[task.id] != task { tasks[task.id] = task }
        }
        watchDeadlines()
    }

    /// Takes a running activity away, at once.
    func end(_ id: String) {
        guard tasks[id]?.attached == false else { return }
        haptic(.levelChange)
        remove(id)
    }

    private func taskID(_ command: Command) -> String? {
        guard let id = command.id, !id.isEmpty else { return nil }
        return "task:" + id
    }

    /// Works anyway, but not quite as asked.
    private static func remark(_ command: Command) -> String? {
        var remarks: [String] = []
        if let name = command.symbol, symbol(name) != name { remarks.append(tr("unknown icon '\(name)', see Apple's SF Symbols app", "onbekend icoon '\(name)', kijk in Apple's app SF Symbols")) }
        if let name = command.color, color(name) == nil { remarks.append(tr("unknown color '\(name)'", "onbekende kleur '\(name)'")) }
        return remarks.isEmpty ? nil : remarks.joined(separator: "; ")
    }

    private static func symbol(_ name: String?) -> String {
        guard let name, NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil else {
            return "terminal.fill"
        }
        return name
    }

    private static func color(_ name: String?) -> Color? {
        switch name?.lowercased() {
        case "groen", "green": .green
        case "oranje", "orange": .orange
        case "rood", "red": .red
        case "geel", "yellow": .yellow
        case "paars", "purple": .purple
        case "roze", "pink": .pink
        case "wit", "white": .white
        case "cyaan", "cyan", "blauw", "blue": .cyan
        default: nil
        }
    }

    func demo() {
        demoTask?.cancel()
        demoTask = Task { [weak self] in
            func pause(_ seconds: Double) async -> Bool {
                try? await Task.sleep(for: .seconds(seconds))
                return !Task.isCancelled
            }
            self?.show(.power(.init(level: self?.power.reading?.level ?? 80, pluggedIn: true, charging: true)))
            guard await pause(3) else { return }
            self?.show(.connected(name: "AirPods (demo)", symbol: "airpods.pro", how: tr("Connected", "Verbonden"), battery: 92))
            guard await pause(4) else { return }
            let name = tr("Holiday photos (demo).zip", "Vakantiefoto's (demo).zip"), size: Int64 = 48_000_000
            for step in 0...20 {
                self?.downloadsChanged(.init(count: 1, name: name, progress: Double(step) / 20,
                                             received: size / 20 * Int64(step), total: size))
                guard await pause(0.3) else { break }
            }
            self?.downloadsChanged(nil)
            self?.downloaded(name, nil)
        }
    }

    // MARK: Notepad

    @discardableResult
    func addNotes(_ incoming: [NotesStore.Incoming]) -> Bool {
        let note = notes.add(incoming)
        confirm(note)
        return note != nil
    }

    /// On the notepad itself the new row says enough.
    func confirm(_ note: Note?) {
        guard page != .notes else { return }
        // The page itself tells what went wrong.
        guard let note else { if notes.failed { expand(.notes) }; return }
        haptic(.levelChange)
        show(.noteAdded(note))
    }

    func paste(_ providers: [NSItemProvider]) async { addNotes(await NotesStore.read(providers)) }

    func commitNote() {
        guard let note = notes.commitDraft() else { return }
        guard quickEntry else { return }
        collapse()
        confirm(note)
    }

    /// The keyboard shortcut.
    func toggleNotes() {
        guard preferences.isOn(.notes) else { return }
        if page == .notes { return collapse() }
        expand(.notes)
        quickEntry = true
    }

    /// Escape: first out of a change, then out of the island.
    func escape() {
        if notes.editing != nil { notes.cancelEditing() } else { collapse() }
    }

    func setDrag(nearby: Bool, onIsland: Bool = false) {
        let nearby = nearby && preferences.isOn(.notes)
        if nearby != dragNearby {
            dragNearby = nearby
            if nearby { page = nil; alertTask?.cancel() } else { runAlerts() }
        }
        let onIsland = nearby && onIsland
        guard onIsland != dragOnIsland else { return }
        dragOnIsland = onIsland
        if onIsland { haptic(.alignment) }
    }

    /// Opened without the pointer nearby, for example from Finder: closes again if nobody comes.
    func expandBriefly() {
        expand(.home)
        collapseTask?.cancel()
        collapseTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled, let self, !self.hovering, self.page == .home else { return }
            self.collapse()
        }
    }

    private func pageChanged() {
        // An open island covers the alerts, so their time stands still.
        if page == nil { runAlerts() } else { alertTask?.cancel() }
        if page != .notes { quickEntry = false; notes.settleEditing() }
        onKeyboard(page == .notes)
    }

    // MARK: Alerts

    @discardableResult
    private func show(_ kind: IslandAlert.Kind, feature: Feature? = nil) -> UUID? {
        if let feature, !preferences.isOn(feature) { return nil }
        let first = alert?.id
        let new = IslandAlert(kind: kind)
        // Plugging in and out quickly: only the latest state counts.
        alerts.removeAll { new.replaces($0) }
        if new.isTimer { alerts.insert(new, at: 0) } else { alerts.append(new) }
        if alerts.count > 4 { alerts.remove(at: 1) }
        if alert?.id != first { runAlerts() }
        return new.id
    }

    private func runAlerts() {
        alertTask?.cancel()
        guard page == nil, !dragNearby, !locked else { return }
        alerts.removeAll(where: \.isStale)
        guard let alert else { return }
        announce(alert)
        alertTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(alert.seconds))
            // Keep it while the pointer rests on it.
            while !Task.isCancelled, self?.hovering == true, self?.page == nil {
                try? await Task.sleep(for: .seconds(0.7))
            }
            guard !Task.isCancelled else { return }
            self?.dismiss(alert.id)
        }
    }

    func dismiss(_ id: UUID) { dismissAlerts { $0.id == id } }

    private func dismissAlerts(where matches: (IslandAlert) -> Bool) {
        let first = alert?.id
        alerts.removeAll(where: matches)
        if !alerts.contains(where: \.isTimer) { alarm?.stop() }
        if alert?.id != first { runAlerts() }
    }

    // MARK: Pointer, press and swipe

    static let mainTarget = "eiland"

    func setHovering(_ inside: Bool) {
        if inside { collapseTask?.cancel(); collapseTask = nil }
        guard inside != hovering else { return }
        hovering = inside
        hoverTask?.cancel()
        hapticTask?.cancel()
        if inside {
            // A tap only when there is something here, and not when the pointer merely passes by.
            if page == nil, presentation != .idle {
                hapticTask = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(0.1))
                    if !Task.isCancelled { self?.haptic(.alignment) }
                }
            }
            guard preferences.expandMode == .hover, page == nil, alert == nil else { return }
            hoverTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(0.25))
                guard !Task.isCancelled, let self, self.hovering, self.page == nil else { return }
                self.expandPrimary()
            }
        } else {
            releasePress()
            guard page != nil else { return }
            collapseTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(0.6))
                // Wait for an open menu, a drag that started here and half-written notes.
                while !Task.isCancelled, let self, self.menuOpen || self.mouseIsDown() || self.isWriting { try? await Task.sleep(for: .seconds(0.3)) }
                guard !Task.isCancelled, let self, !self.hovering else { return }
                self.collapse()
            }
        }
    }

    private var isWriting: Bool { page == .notes && (quickEntry || !notes.draft.isEmpty) }

    func pressBegan(_ target: String) {
        // Sliding off the island cancels a press; it must not start again out there.
        guard hovering, pressed == nil, pressTask == nil else { return }
        pressed = target
        guard page == nil else { return }
        pressTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.3))
            guard !Task.isCancelled, let self else { return }
            // Stays set until the button is let go, so that release does not count as a click.
            self.pressed = nil
            self.longPress(target)
        }
    }

    func pressEnded(_ target: String, inside: Bool) {
        let clicked = pressed == target && inside
        releasePress()
        if clicked { click(target) }
    }

    func releasePress() {
        pressTask?.cancel()
        pressTask = nil
        pressed = nil
        staleTicks = 0
    }

    /// The release can get lost, for example when a menu opens halfway. Called when no button is down.
    func releaseStalePress() {
        guard pressed != nil || pressTask != nil else { return }
        staleTicks += 1
        if staleTicks > 3 { releasePress() }
    }

    private func click(_ target: String) {
        // An open island has its own buttons. A near miss must not throw you out of it.
        guard page == nil else { return }
        if target == Self.mainTarget, let alert {
            switch alert.kind {
            case .taskDone(let task, _, _), .taskNews(let task): task.source.map(openApp)
            default: break
            }
            if case .downloaded(_, let file?) = alert.kind { reveal(file) }
            return dismiss(alert.id)
        }
        guard let id = target == Self.mainTarget ? stack.primary : target else { return expandPrimary() }
        if preferences.expandMode == .hold, open(id) { return }
        expand(.activity(id))
    }

    /// The artwork or title on an open page.
    func openFromPage(_ id: String) { if open(id) { collapse() } }

    private func longPress(_ target: String) {
        // Would cover a ringing timer together with its stop button.
        guard alert?.isTimer != true else { return }
        if target != Self.mainTarget { expand(.activity(target)) } else { expandPrimary() }
    }

    /// Opens the app behind an activity. False when there is none, such as for the timer.
    private func open(_ id: String) -> Bool {
        if id == Self.musicID { music.openPlayer(); return true }
        if let file = tasks[id]?.file { reveal(file); return true }
        guard let source = tasks[id]?.source else { return false }
        openApp(source)
        return true
    }

    /// Music that plays but is out of sight, swiped away or beside its own app, still comes before the overview.
    private func expandPrimary() {
        let id = stack.primary ?? (music.isPlaying && stack.contains(Self.musicID) ? Self.musicID : nil)
        expand(id.map(Page.activity) ?? .home)
    }

    func expand(_ new: Page) {
        hoverTask?.cancel()
        if case .activity(let id) = new {
            guard stack.contains(id) else { return }
            // What was swiped away stays away after a look at it.
            if page == nil, stack.visible.contains(id) { stack.promote(id) }
            if id == Self.musicID { music.sync() }
        }
        // Whoever opens the island has seen what was on it.
        if page == nil {
            let g = geometry
            let circles = bubbles.indices.map(bubbleRect)
            openedFrom = min(g.minX, circles.map(\.minX).min() ?? 0)...max(g.maxX, circles.map(\.maxX).max() ?? 0)
        }
        if page == nil, let alert { alerts.removeAll { $0.id == alert.id }; if alert.isTimer { alarm?.stop() } }
        page = new
        if new == .notes { keyboardRequests += 1 }
        haptic(.levelChange)
    }

    func collapse() {
        collapseTask?.cancel()
        page = nil
        if music.track != nil, !music.isPlaying { musicChanged() }
    }

    enum Swipe { case up, down, left, right }

    /// - Parameter circle: the loose circle under the pointer, if there is one.
    func swipe(_ direction: Swipe, on circle: String? = nil) {
        if page == nil, let circle, bubbles.contains(circle) {
            if direction == .down { expand(.activity(circle)) } else { hide(circle) }
            return
        }
        if let page {
            switch direction {
            // A long list scrolls instead.
            case .up where page != .notes || notes.notes.count <= NotesPage.visibleRows: collapse()
            case .up, .down: break
            case .left, .right:
                guard let index = pages.firstIndex(of: page) else { return }
                let next = index + (direction == .left ? 1 : -1)
                if pages.indices.contains(next) { expand(pages[next]) }
            }
            return
        }
        switch direction {
        case .down: expandPrimary()
        case .up where alert == nil: break
        case .up, .left, .right:
            if let alert { haptic(.levelChange); dismiss(alert.id) }
            else if let primary = stack.primary { hide(primary) }
            else { haptic(.levelChange); stack.restoreLast() }
        }
    }

    /// Out of sight. The activity itself goes on.
    func hide(_ id: String) {
        haptic(.levelChange)
        stack.hide(id)
        if page == .activity(id) { page = nil }
    }

    func color(of id: String) -> Color {
        switch id {
        case Self.musicID: music.tint
        case Self.timerID: .orange
        default: tasks[id]?.color ?? .white
        }
    }

    /// For the menu and VoiceOver.
    func name(of id: String) -> String {
        switch id {
        case Self.musicID: tr("Music", "Muziek")
        case Self.timerID: "Timer"
        default: tasks[id]?.title ?? tr("Activity", "Activiteit")
        }
    }

    private func announce(_ alert: IslandAlert) {
        let text: String = switch alert.kind {
        case .welcome: tr("Eiland is on", "Eiland staat aan")
        case .power(let reading):
            (reading.charging ? tr("Charging", "Opladen") : reading.pluggedIn ? tr("Plugged in", "Aangesloten") : tr("On battery", "Op batterij"))
                + tr(", \(reading.level) percent", ", \(reading.level) procent")
        case .lowBattery(let level): tr("Low battery, \(level) percent remaining", "Batterij bijna leeg, nog \(level) procent")
        case .status(let status): status.title
        case .connected(let name, _, _, _): tr("\(name) connected", "\(name) verbonden")
        case .unlocked: ""
        case .timerDone: tr("Timer is done", "Timer is klaar")
        case .downloaded(let name?, _): tr("\(name) downloaded", "\(name) gedownload")
        case .downloaded: tr("Your download is done", "Je download is klaar")
        case .taskNews(let task): [task.title, task.value, task.detail].compactMap { $0 }.joined(separator: ", ")
        case .taskDone(let task, let success, _): task.title + " " + (success ? tr("done", "klaar") : tr("failed", "mislukt"))
        case .noteAdded(let note): tr("Added to notepad: \(note.headline)", "Op je kladblok: \(note.headline)")
        }
        if !text.isEmpty { AccessibilityNotification.Announcement(text).post() }
    }

    func restoreHidden() { stack.restoreLast() }

    private func haptic(_ pattern: NSHapticFeedbackManager.FeedbackPattern) {
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }
}

#if DEBUG
extension IslandModel {
    /// For the self test, which does not have the patience for a long call.
    func pretendWelcome() { show(.welcome) }
    func pretend(_ id: String, lasts seconds: Double) { tasks[id]?.started = Date(timeIntervalSinceNow: -seconds) }
}
#endif
