import AppKit
import EilandCore
import Observation
import SwiftUI

struct TaskInfo: Equatable, Identifiable {
    var id: String
    var title: String
    var detail: String?
    var symbol: String
    var color: Color
    /// nil: still running, but nobody knows how far.
    var progress: Double?
    var started = Date()
    var source: String?
    /// Belongs to a running `eiland run`, which ends it itself.
    var attached = false
    /// For a download: what Finder shows after a click.
    var file: URL?
}

struct IslandAlert: Equatable, Identifiable {
    enum Kind: Equatable {
        case welcome
        case power(PowerMonitor.Reading)
        case lowBattery(Int)
        case audio(name: String, symbol: String, battery: Int?)
        case unlocked
        case timerDone(TimeInterval)
        case taskDone(TaskInfo, success: Bool, elapsed: TimeInterval)
        case downloaded(name: String?, file: URL?)
        case noteAdded(Note)
    }

    let id = UUID()
    let created = Date()
    var kind: Kind

    /// Old news is no news: a charger from a minute ago needs no announcement.
    var isStale: Bool {
        switch kind {
        case .power, .audio, .unlocked, .noteAdded: Date().timeIntervalSince(created) > 8
        // Still worth knowing when the island was open for a while.
        case .downloaded: Date().timeIntervalSince(created) > 120
        default: false
        }
    }
    var isTimer: Bool { if case .timerDone = kind { true } else { false } }

    var seconds: Double {
        switch kind {
        case .welcome: 7
        case .power, .unlocked, .noteAdded: 2.5
        case .audio: 3.5
        case .lowBattery, .taskDone, .downloaded: 5
        case .timerDone: 60
        }
    }
}

@MainActor @Observable
final class IslandModel {
    enum Page: Hashable { case activity(String), home, notes }
    enum Presentation: Equatable { case idle, compact(String), alert(UUID), expanded(Page), drop }

    static let musicID = "music"
    static let timerID = "timer"
    static let downloadsID = "downloads"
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
    let notes: NotesStore

    init(notesFolder: URL = SocketPath.folder) { notes = NotesStore(folder: notesFolder) }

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
    /// Where the strip was when the island opened. The pointer is still there, beside the neck of the open island.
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
        if case .compact = presentation { Array(stack.bubbles.prefix(strip.bubbles)) } else { [] }
    }

    /// What fits between the notch and the menu bar icons.
    var strip: StripLayout {
        var sides: (leading: CGFloat, trailing: CGFloat, minimal: CGFloat) = (0, 0, 0)
        var bubbles = 0
        if case .compact(let id) = presentation {
            sides = compactSides(id)
            bubbles = stack.bubbles.count
        }
        return .fit(leading: sides.leading, trailing: sides.trailing, minimalLeading: sides.minimal, bubbles: bubbles,
                    bubbleSize: IslandGeometry.bubbleSize(metrics), dot: showsPrivacyDot, room: room)
    }

    var pages: [Page] { stack.visible.map(Page.activity) + [.home] + (preferences.isOn(.notes) ? [.notes] : []) }

    var showsPrivacyDot: Bool {
        guard preferences.isOn(.privacy), privacy.cameraInUse || !privacy.microphoneUsers.isEmpty else { return false }
        switch presentation {
        case .idle, .compact: return true
        default: return false
        }
    }

    /// The outline without the hover effect, which the content is laid out in.
    var restingGeometry: IslandGeometry {
        switch presentation {
        case .idle:
            var g = IslandGeometry.row(metrics, leading: 0, trailing: 0)
            // Exactly the notch itself, so nothing shows until there is something to show.
            if !metrics.floating { g.topRadius = 0 }
            return g
        case .compact:
            let strip = strip
            // Without a notch to keep in the middle, the pill itself stands there.
            let leading = metrics.floating && !strip.minimal ? max(strip.leading, strip.trailing) : strip.leading
            return .row(metrics, leading: leading, trailing: strip.trailing)
        case .alert: return alertGeometry
        case .expanded(let page): return .panel(metrics, width: 390, body: Self.tabsHeight + bodyHeight(page))
        case .drop: return .panel(metrics, width: dragOnIsland ? 350 : 330, body: dragOnIsland ? 92 : 84)
        }
    }

    var geometry: IslandGeometry {
        var g = outline
        // The little curves at the top reach outside the island. With an icon right there, they have to go.
        if !metrics.floating { g.topRadius = min(g.topRadius, max(0, firstIcon - (g.isPanel ? metrics.width / 2 : g.maxX))) }
        return g
    }

    private var outline: IslandGeometry {
        var g = restingGeometry
        let strip = strip
        if strip.dot != .none {
            if strip.dot == .leading { g.leading += StripLayout.dotWidth } else { g.trailing += StripLayout.dotWidth }
            if !metrics.floating { g.topRadius = 6 }
        }
        guard page == nil, !dragNearby, hovering else { return g }
        if !metrics.floating { g.topRadius = max(6, g.topRadius) }
        let (side, down): (CGFloat, CGFloat) = pressed == Self.mainTarget ? (2, 1) : (5, 4)
        // Grows only as far as there is room before the icons, and equally on both sides, so it does not seem to move.
        let room = g.isPanel ? side : min(side, strip.slack)
        return g.grown(leading: room, trailing: room, height: down)
    }

    private func compactSides(_ id: String) -> (leading: CGFloat, trailing: CGFloat, minimal: CGFloat) {
        switch id {
        case Self.timerID:
            // Too little room: the time itself, without the symbol.
            let time: CGFloat = timer.total >= 3600 ? 68 : 54
            return (36, time, time)
        default: return (38, 38, 38)
        }
    }

    /// The row of buttons at the top of an open island.
    static let tabsHeight: CGFloat = 36

    private var alertGeometry: IslandGeometry {
        switch alert?.kind {
        case .power: .panel(metrics, width: 250, body: 44)
        case .unlocked, nil: .row(metrics, leading: 38, trailing: room >= 46 ? 38 : 0)
        case .timerDone: .panel(metrics, width: 360, body: 74)
        case .welcome: .panel(metrics, width: 380, body: 66)
        case .lowBattery, .audio, .taskDone, .noteAdded, .downloaded: .panel(metrics, width: 340, body: 64)
        }
    }

    private func bodyHeight(_ page: Page) -> CGFloat {
        switch page {
        case .home: music.track != nil && !stack.visible.contains(Self.musicID) ? 158 : 112
        case .notes: NotesPage.height(count: notes.notes.count)
        case .activity(Self.musicID): music.controlDenied ? 180 : 156
        case .activity(Self.timerID): 78
        case .activity: 92
        }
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
        audio.onBluetoothConnected = { [weak self] name, symbol in self?.audioConnected(name, symbol) }
    }

    func start() {
        wire()
        if preferences.isOn(.music) { music.start() }
        timer.restore()
        power.start()
        audio.start()
        if preferences.isOn(.downloads) { downloads.start() }
        privacy.start()
        if preferences.consumeFirstLaunch() { show(.welcome) }
    }

    // MARK: Activities

    private func musicChanged() {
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

    private func audioConnected(_ name: String, _ symbol: String) {
        guard let id = show(.audio(name: name, symbol: symbol, battery: nil), feature: .audio) else { return }
        Task {
            // Right after connecting, the battery is often not known yet.
            for _ in 0..<4 {
                let level = await AudioMonitor.bluetoothBattery(of: name)
                guard let index = alerts.firstIndex(where: { $0.id == id }) else { return }
                if let level { alerts[index].kind = .audio(name: name, symbol: symbol, battery: level); return }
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

    private func remove(_ id: String) {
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
        case .tasks where !preferences.isOn(.tasks): tasks.keys.filter { $0 != Self.downloadsID }.forEach(remove)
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
            guard tasks[id] != nil || tasks.keys.filter({ $0 != Self.downloadsID }).count < Self.maxTasks else {
                return Reply(ok: false, error: tr("There are already \(Self.maxTasks) activities", "Er lopen al \(Self.maxTasks) activiteiten"))
            }
            tasks[id] = TaskInfo(id: id, title: command.title ?? command.id ?? "", detail: command.detail,
                                 symbol: Self.symbol(command.symbol), color: Self.color(command.color) ?? .cyan,
                                 progress: command.progress.flatMap { $0 < 0 ? nil : $0 }, source: command.source,
                                 attached: command.attached ?? false)
            stack.add(id)
            expireLater()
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
            tasks[id] = task
            return Reply(ok: true, error: Self.remark(command))
        case .stop:
            guard let id = taskID(command), let task = tasks[id] else {
                return Reply(ok: false, error: tr("This activity is not running", "Deze activiteit loopt niet"))
            }
            remove(id)
            if let outcome = command.outcome {
                show(.taskDone(task, success: outcome == .success, elapsed: Date().timeIntervalSince(task.started)))
            }
        }
        return Reply(ok: true)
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

    /// Like ActivityKit, an activity lasts eight hours at most, unless a command is still running behind it.
    private func expireLater() {
        guard expiryTask == nil else { return }
        expiryTask = Task { [weak self] in
            while let self, !self.tasks.isEmpty {
                for task in self.tasks.values where !task.attached && Date().timeIntervalSince(task.started) > 8 * 3600 {
                    self.remove(task.id)
                }
                try? await Task.sleep(for: .seconds(300))
            }
            self?.expiryTask = nil
        }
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
            self?.show(.audio(name: "AirPods (demo)", symbol: "airpods.pro", battery: 92))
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
        // Only the latest matters.
        dismissAlerts { if case .noteAdded = $0.kind { true } else { false } }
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
        // Plugging in and out quickly: only the latest state counts.
        if case .power(let reading) = kind {
            alerts.removeAll {
                switch $0.kind {
                case .power: true
                case .lowBattery: reading.pluggedIn
                default: false
                }
            }
        }
        let new = IslandAlert(kind: kind)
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
            if case .taskDone(let task, _, _) = alert.kind, let source = task.source { openApp(source) }
            if case .downloaded(_, let file?) = alert.kind { reveal(file) }
            return dismiss(alert.id)
        }
        guard let id = target == Self.mainTarget ? stack.primary : target else { return expand(.home) }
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

    private func expandPrimary() { expand(stack.primary.map(Page.activity) ?? .home) }

    func expand(_ new: Page) {
        hoverTask?.cancel()
        if case .activity(let id) = new {
            guard stack.contains(id) else { return }
            if page == nil { stack.promote(id) }
            if id == Self.musicID { music.sync() }
        }
        // Whoever opens the island has seen what was on it.
        if page == nil {
            let g = geometry
            openedFrom = g.minX...max(g.maxX, bubbles.indices.last.map { g.bubbleRect($0, metrics: metrics).maxX } ?? 0)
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

    func swipe(_ direction: Swipe) {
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
            haptic(.levelChange)
            if let alert { dismiss(alert.id) }
            else if let primary = stack.primary { stack.hide(primary) }
            else { stack.restoreLast() }
        }
    }

    private func announce(_ alert: IslandAlert) {
        let text: String = switch alert.kind {
        case .welcome: tr("Eiland is on", "Eiland staat aan")
        case .power(let reading):
            (reading.charging ? tr("Charging", "Opladen") : reading.pluggedIn ? tr("Plugged in", "Aangesloten") : tr("On battery", "Op batterij"))
                + tr(", \(reading.level) percent", ", \(reading.level) procent")
        case .lowBattery(let level): tr("Low battery, \(level) percent remaining", "Batterij bijna leeg, nog \(level) procent")
        case .audio(let name, _, _): tr("\(name) connected", "\(name) verbonden")
        case .unlocked: ""
        case .timerDone: tr("Timer is done", "Timer is klaar")
        case .downloaded(let name?, _): tr("\(name) downloaded", "\(name) gedownload")
        case .downloaded: tr("Your download is done", "Je download is klaar")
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
