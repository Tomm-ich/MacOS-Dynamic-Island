import AppKit
import EilandCore
import Observation
import SwiftUI

@MainActor @Observable
final class IslandModel {
    enum Page: Hashable { case activity(String), home, calendar, house, duplicate(Duplicate), setup }
    enum Presentation: Equatable { case idle, compact(String), alert(UUID), expanded(Page), drop }

    static let musicID = "music"
    static let timerID = "timer"
    static let downloadsID = "downloads"
    static let callID = "call"
    static let filesID = "files"
    static let maxTasks = 10

    var metrics = NotchMetrics(width: 185, height: 32, floating: false)
    /// From the middle of the notch to the first menu bar icon. Careful until it has been measured.
    var firstIcon: CGFloat = 140
    var room: CGFloat { max(0, firstIcon - metrics.width / 2) }
    /// The closed island makes way for a menu beside the notch.
    var retreated = false
    private(set) var stack = ActivityStack()
    private(set) var tasks: [String: TaskInfo] = [:]
    private(set) var alerts: [IslandAlert] = []
    private(set) var page: Page? { didSet { if page != oldValue { pageChanged() } } }
    private(set) var hovering = false
    /// Files that are being dragged hang above the island.
    private(set) var offer: FileOffer?
    private(set) var pressed: String?

    let preferences = Preferences()
    let music = MusicController()
    let timer = Countdown()
    let power = PowerMonitor()
    let audio = AudioMonitor()
    let liveSound = LiveSound()
    let downloads = DownloadMonitor()
    /// What is coming in right now, the one that began first in front.
    private(set) var downloading: [Download] = []
    let files = FileWork()
    let privacy = PrivacyMonitor()
    let network = NetworkMonitor()
    let accessories = AccessoryMonitor()
    let playerInFront = PlayerInFront()
    let duplicates = DuplicateWatch()
    let levels = LevelKeyboard()
    let backlight = Backlight()
    let levelMotion = LevelMotion()
    @ObservationIgnored private var heldLight = false
    let awake = KeepAwake()
    let shortcut = ShortcutKeys()
    let agenda = Agenda()
    let house: HouseControl
    let updater: Updater
    /// Events that were announced. Once is enough.
    @ObservationIgnored private var toldEvents: Set<String> = []
    let slide = TimeSlide()
    let setup = Setup()
    let newSongs = NewSongs()
    /// Opened with the keyboard, so there is no pointer to keep it open.
    @ObservationIgnored var byKeyboard = false { didSet { if byKeyboard != oldValue { shortcut.takeOver(byKeyboard); takeSetupKeys() } } }
    @ObservationIgnored private var keysTask: Task<Void, Never>?
    @ObservationIgnored private var offers: [Duplicate: Task<Void, Never>] = [:]
    @ObservationIgnored private var keyboardTask: Task<Void, Never>?
    /// What starts by itself later on.
    @ObservationIgnored private(set) var schedule: Schedule
    /// What runs now, for after a restart.
    @ObservationIgnored private var running: RunningActivities
    @ObservationIgnored private var planTimer: Timer?
    @ObservationIgnored private var clockObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var calls = CallTracker()
    @ObservationIgnored private var sound: [CallTracker.User] = []
    @ObservationIgnored private var callTask: Task<Void, Never>?

    init(folder: URL = SocketPath.folder) {
        schedule = Schedule(folder: folder)
        running = RunningActivities(folder: folder)
        updater = Updater(folder: folder)
        // A copy with a folder of its own has a key of its own.
        house = HouseControl(preferences: preferences, keys: .keychain("home-assistant" + (folder == SocketPath.standard ? "" : " " + folder.path)))
    }

    /// Nobody at the keyboard or the mouse, and no film either: that keeps the screen awake. Replaceable, for a test.
    @ObservationIgnored var isAway: () -> Bool = { Presence.isAway }

    @ObservationIgnored var mouseIsDown: () -> Bool = { false }
    @ObservationIgnored var pointerIsNear: () -> Bool = { false }
    /// Eiland itself asks something in a window, such as for the length of a timer.
    @ObservationIgnored var hasQuestion: () -> Bool = { NSApplication.shared.modalWindow != nil }
    /// Behind the lock screen nobody sees an alert, so they wait.
    @ObservationIgnored private(set) var locked = false { didSet { liveSound.isAway = locked } }
    private let alarm = NSSound(named: "Glass")
    /// What macOS plays after a key for the volume, for whoever wants to hear that.
    private let pop = NSSound(contentsOfFile: "/System/Library/LoginPlugins/BezelServices.loginPlugin/Contents/Resources/volume.aiff", byReference: true)

    /// True while the context menu is open, so the island does not close underneath it.
    @ObservationIgnored var menuOpen = false { didSet { if menuOpen { byKeyboard = false } } }
    /// Where the strip and its circles were when the island opened. The pointer may still be there, beside the open island.
    @ObservationIgnored var openedFrom: ClosedRange<CGFloat>?
    /// The outline of the page before this one. The pointer that chose this page may stand outside a smaller one.
    @ObservationIgnored var leftBehind: IslandGeometry?
    @ObservationIgnored private var staleTicks = 0
    @ObservationIgnored private var pressTask: Task<Void, Never>?
    /// Not right after opening: the second half of a double click must not press a button that just got there.
    private(set) var takesClicks = true
    @ObservationIgnored private var hoveredCircle: String?
    @ObservationIgnored private var clickTask: Task<Void, Never>?
    @ObservationIgnored private var hoverTask: Task<Void, Never>?
    @ObservationIgnored private var hapticTask: Task<Void, Never>?
    /// For the self test, which checks that nothing important ends up there.
    var looksBehindCamera = false
    /// The self test runs without noise.
    @ObservationIgnored var muted = false
    @ObservationIgnored private var collapseTask: Task<Void, Never>?
    @ObservationIgnored private var alertTask: Task<Void, Never>?
    @ObservationIgnored private var pauseTask: Task<Void, Never>?
    @ObservationIgnored private var lastShown: MusicController.Playback?
    @ObservationIgnored private var ringTask: Task<Void, Never>?
    @ObservationIgnored private var expiryTask: Task<Void, Never>?
    @ObservationIgnored private var demoTask: Task<Void, Never>?

    // MARK: What is on screen

    var alert: IslandAlert? { alerts.first }
    var ringing: IslandAlert? { alerts.first(where: \.isTimer) }

    var presentation: Presentation {
        if offer != nil { return .drop }
        if let page { return .expanded(page) }
        if let alert { return .alert(alert.id) }
        if let primary = stack.primary, !retreated { return .compact(primary) }
        return .idle
    }

    /// Without a notch the bare pill stands where an app may have its menus. While those are in use it is not there at all.
    var isGone: Bool { retreated && metrics.floating && presentation == .idle }

    /// Not every Mac can make glass, and beside a notch it would only show where the notch ends.
    var isGlass: Bool { preferences.finish == .glass && metrics.floating && Finish.hasGlass }

    /// Something that must be seen now, also over a film in full screen.
    var isUrgent: Bool {
        switch alert?.kind {
        case .timerDone, .lowBattery, .level: page == nil
        default: false
        }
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
                 centered: metrics.floating, small: preferences.keepsSmall)
        }
        let whole = fit(sides.trailing)
        guard whole.minimal, records, !preferences.keepsSmall else { return whole }
        // No room for the time of a recording. Then its waveform may still fit.
        let short = fit(side)
        return short.minimal ? whole : short
    }

    /// The room that the menu bar icons should make to show everything in full, or nil when nothing shows. Does not
    /// follow the pointer or a retreat, because then the icons would go back and forth.
    var iconNeed: IconNeed? {
        guard preferences.makesRoom else { return nil }
        let notch = metrics.width / 2
        // The lock stands on the left of the notch, and is no reason to move an icon.
        if page != nil || alert.map({ !$0.sparesIcons }) == true {
            let side = restingGeometry.width / 2 + 4
            return IconNeed(right: side, left: metrics.floating ? side : -notch, coversButton: true)
        }
        if preferences.keepsSmall { return smallNeed }
        var sides: (leading: CGFloat, trailing: CGFloat) = (0, 0)
        if let primary = stack.primary { let its = compactSides(primary); sides = (its.leading, its.trailing) }
        let right = StripLayout.wanted(trailing: sides.trailing, bubbles: stack.bubbles.count,
                                       bubbleSize: IslandGeometry.bubbleSize(metrics), dot: showsPrivacyDot)
        // A notch at rest needs nothing. A loose pill is always there.
        guard right > 0 || metrics.floating else { return nil }
        return IconNeed(right: notch + max(right, StripLayout.margin), left: metrics.floating ? notch + max(sides.leading, sides.trailing) + 8 : -notch)
    }

    /// The same for an island that keeps itself small. Often that is nothing at all: its picture stands on the left of the notch.
    private var smallNeed: IconNeed? {
        let pill = stack.primary.map { compactSides($0).minimal } ?? Self.smallPill, half = (metrics.floating ? pill : metrics.width) / 2
        let right = StripLayout.wanted(trailing: 0, bubbles: min(1, stack.bubbles.count), bubbleSize: IslandGeometry.bubbleSize(metrics),
                                       dot: showsPrivacyDot, share: metrics.floating ? 0.5 : 1)
        guard right > 0 || metrics.floating else { return nil }
        let end = half + max(right, StripLayout.margin)
        return IconNeed(right: end, left: metrics.floating ? end : -half)
    }

    /// A loose pill that keeps itself small is no wider than one picture, also when there is nothing to show.
    static let smallPill: CGFloat = 38
    private var isSmallPill: Bool { metrics.floating && preferences.keepsSmall }

    /// Music that is hidden, but was opened anyway, belongs to them as long as it is open.
    var pages: [Page] {
        let all = stack.reachable.map(Page.activity) + [.home] + (agenda.isOn ? [.calendar] : []) + (house.isOn ? [.house] : [])
        return page.map { all.contains($0) ? all : [$0] + all } ?? all
    }

    /// Beside a notch the camera of the Mac has a light of its own, so there only the microphone needs a dot.
    var showsPrivacyDot: Bool {
        preferences.isOn(.privacy) && (!privacy.microphoneUsers.isEmpty || (metrics.floating && privacy.cameraInUse))
    }

    /// The outline without the hover effect, the privacy dot and a taller notch, which the content is laid out in.
    var restingGeometry: IslandGeometry {
        switch presentation {
        case .idle:
            var bare = metrics
            if isSmallPill { bare.width = Self.smallPill }
            return .idle(bare)
        case .compact: return stripGeometry
        case .alert: return alertGeometry
        case .drop: return dropGeometry
        case .expanded(let page):
            let size = pageSize(page)
            return .panel(metrics, width: size.width, height: size.height)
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
        guard page == nil, offer == nil, hovering else { return g }
        if !metrics.floating { g.topRadius = max(6, g.topRadius) }
        let (side, down): (CGFloat, CGFloat) = pressed == Self.mainTarget ? (2, 1) : (5, 4)
        // Grows only as far as there is room before the icons, and equally on both sides, so it does not seem to move.
        let room = g.isPanel ? side : min(side, strip.slack)
        return g.grown(leading: room, trailing: room, height: down)
    }

    /// Text beside the notch: 10 points from the end, like a picture on the other side, and a little air before the camera.
    static let labelFont = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
    private func slot(_ text: String) -> CGFloat { max(side, min(100, textWidth(text, Self.labelFont) + 12)) }

    /// Room for a picture beside the notch. Without a notch, what the pill is wider than the bare one, on both sides.
    var side: CGFloat {
        guard metrics.floating else { return 40 }
        // Not by `presentation`, because the icons must not notice it when the island makes way for a menu.
        if page == nil, alert == nil, !stack.bubbles.isEmpty { return 30 }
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
        if alert.isLevel {
            let size = metrics.floating ? PanelLayout.levelFloating : PanelLayout.level
            // Always sticks out beside the notch, also when that is wider.
            return .panel(metrics, width: max(size.width, metrics.width + 80), height: size.height)
        }
        let size = alert.face?.size(floating: metrics.floating) ?? PanelLayout.alert
        return .panel(metrics, width: size.width, height: size.height)
    }

    private func pageSize(_ page: Page) -> CGSize {
        let floating = metrics.floating
        var size = floating ? PanelLayout.taskFloating : PanelLayout.task
        switch page {
        case .home: size = floating ? PanelLayout.homeFloating : PanelLayout.home
        case .duplicate: size = floating ? PanelLayout.adviceFloating : PanelLayout.advice
        case .calendar: size = floating ? PanelLayout.calendarFloating : PanelLayout.calendar
        case .setup: size = floating ? PanelLayout.setupFloating : PanelLayout.setup
        case .house: size = HousePage.size(house, floating: floating)
        case .activity(Self.musicID):
            size = floating ? PanelLayout.musicFloating : PanelLayout.music
            if music.track?.kind == .sound { size.height -= SoundButtons.lower }
            if music.controlDenied || liveSound.isRefused { size.height += 24 }
            // The artwork reaches up beside the notch.
            if !floating { size.width = max(size.width, metrics.width + 2 * 86) }
        case .activity(Self.timerID): size = floating ? PanelLayout.timerFloating : PanelLayout.timer
        case .activity(let id):
            size.height += tasks[id].map(TaskPage.extraHeight) ?? 0
            if id == Self.downloadsID, showsEachDownload { size.height += DownloadList.height(downloading.count) }
        }
        // The round buttons have to fit beside the notch, which is wider on some screens.
        if !floating { size.width = max(size.width, metrics.width + 2 * PanelLayout.toolsWidth(tools.count + 1)) }
        return size
    }

    // MARK: Start

    func wire() {
        music.onChange = { [weak self] in self?.musicChanged() }
        music.onSkip = { [weak self] in self?.newSongs.skipped() }
        newSongs.tell = { [weak self] in self?.showSong($0, late: $1) }
        slide.onTurn = { [weak self] in self?.slideTurned($0) }
        timer.onChange = { [weak self] in self?.timerChanged() }
        timer.onFinish = { [weak self] in self?.timerFinished($0, ended: $1) }
        power.onPlugChange = { [weak self] in self?.show(.power($0), feature: .power) }
        power.onChargingChange = { [weak self] in self?.chargingChanged($0) }
        power.onLow = { [weak self] in
            // Whoever forgot about it would come back to an empty Mac.
            self?.awake.stop()
            self?.show(.lowBattery($0), feature: .power)
        }
        downloads.onChange = { [weak self] in self?.downloadsChanged($0) }
        downloads.onFinish = { [weak self] name, file in self?.downloaded(name, file) }
        files.onChange = { [weak self] in self?.filesChanged($0) }
        files.onDone = { [weak self] in self?.filesDone($0) }
        files.onAsk = { [weak self] in self?.showWork(open: false) }
        audio.onConnected = { [weak self] name, symbol, airPlay in self?.connected(name, symbol, airPlay: airPlay) }
        audio.onMute = { [weak self] in self?.show(.status($0 ? .muted : .unmuted), feature: .sound) }
        accessories.onConnected = { [weak self] name, symbol in self?.connected(name, symbol, airPlay: false) }
        network.onNews = { [weak self] in self?.networkChanged($0) }
        privacy.onSound = { [weak self] processes in
            self?.heard(processes.map { .init(bundle: $0.bundle, input: $0.records, output: $0.plays) })
            if self?.preferences.isOn(.video) == true { self?.music.sounds.heard(processes) }
        }
        privacy.isNeeded = { [weak self] in self.map { model in [.calls, .privacy, .video].contains(where: model.preferences.isOn) } ?? false }
        music.isCovered = { [weak self] in self?.setup.isCovered() == true }
        playerInFront.onChange = { [weak self] in self?.playerMoved() }
        duplicates.levelsAreOurs = { [weak self] in self?.preferences.takesLevels == true }
        levels.onKey = { [weak self] in self?.changeLevel($0, fine: $1, shift: $2) }
        levels.onHold = { [weak self] in self?.holdLevel($0, fine: $1) }
        levels.onRelease = { [weak self] in self?.letGoOfLevel(fine: $0) }
        levelMotion.onEnd = { [weak self] in self?.levelAtEnd() }
        levels.onSettings = { [weak self] key in
            let page = LevelKey.brightness.contains(key) ? "com.apple.Displays-Settings.extension" : "com.apple.Sound-Settings.extension"
            URL(string: "x-apple.systempreferences:" + page).map { self?.duplicates.openSettings($0) }
        }
        audio.onVolume = { [weak self] in self?.offer(.levels, after: 2) }
        shortcut.onKey = { [weak self] in self?.key($0) }
        levels.onTurn = { [weak self] in self?.preferences.keysAreOut = $0 }
        // Perhaps the first keyboard there is, so then it can begin after all.
        accessories.onAnything = { [weak self] in self?.keyboardsChanged() }
        duplicates.onSolved = { [weak self] in self?.show(.solved($0)) }
        agenda.onMoment = { [weak self] in self?.agendaChanged() }
        house.onSignedIn = { [weak self] in self?.expandBriefly(.house) }
        house.onTick = { [weak self] in self?.haptic(.alignment) }
        updater.tell = { [weak self] in self?.updateChanged($0) }
        updater.isOn = { [weak self] in self?.preferences.updatesItself == true }
        updater.mayRestart = { [weak self] in self?.mayRestart(asked: $0) == true }
        liveSound.isOn = { [weak self] in self?.preferences.followsSound == true }
        liveSound.app = { [weak self] in self?.soundApp }
        liveSound.start()
    }

    func start() {
        wire()
        if preferences.isOn(.music) { music.start() }
        music.readTitles(preferences.readsEveryPlayer)
        music.followVideo(preferences.isOn(.video))
        playerInFront.start()
        timer.restore()
        power.start()
        audio.start()
        if preferences.isOn(.downloads) { downloads.start() }
        privacy.start()
        network.start()
        accessories.start()
        // Opened behind the lock screen, or for someone who is not at the keyboard right now.
        locked = Self.isLocked
        // Left behind when both the app and its helper were cut short.
        if preferences.keysAreOut { _ = levels.turn([]); preferences.keysAreOut = false }
        takeLevels()
        shortcut.listen(for: preferences.shortcut)
        // What should have started while the Mac was asleep or off, or before the clock was changed.
        clockObservers = [
            NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.startPlanned(); self?.keyboardsChanged() }
            },
            NotificationCenter.default.addObserver(forName: .NSSystemClockDidChange, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.startPlanned(); self?.watchDeadlines() }
            },
            // Another screen may have a brightness that can be changed, or not.
            NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.takeLevels() }
            },
        ]
        restoreActivities()
        startPlanned()
        if preferences.showsCalendar { Task { await agenda.turnOn(asks: false) } }
        let isNew = preferences.consumeFirstLaunch()
        if isNew { show(.welcome) }
        planSetup(isNew: isNew)
        updater.start()
    }

    // MARK: Activities

    private func musicChanged() {
        playerMoved()
        newSongs.heard(music)
        pauseTask?.cancel()
        guard preferences.isOn(music.shown.player.isSongs ? .music : .video), music.track != nil else { return remove(Self.musicID) }
        playerTurned()
        if music.isPlaying {
            stack.add(Self.musicID)
            offer(.music, after: 5)
        } else {
            // Like on iPhone, paused music stays in view for a while.
            pauseTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled, let self else { return }
                if self.page == .activity(Self.musicID) { self.musicChanged() } else { self.remove(Self.musicID); self.music.putAway() }
            }
        }
    }

    /// Swiping away is about one player. Another one that starts comes into view, and when that stops the first stays away.
    private func playerTurned() {
        let now = music.shown, last = lastShown
        guard now !== last else { return }
        lastShown = now
        let hidden = stack.hidden.contains(Self.musicID)
        last?.isAway = hidden
        guard stack.contains(Self.musicID), now.isAway != hidden else { return }
        if now.isAway { stack.hide(Self.musicID) } else { stack.remove(Self.musicID); stack.add(Self.musicID) }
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
            dismissAlerts { $0.isAboutTimer }
            stack.add(Self.timerID)
        } else {
            remove(Self.timerID)
        }
    }

    private func timerFinished(_ total: TimeInterval, ended: Date) {
        // The Mac slept through it. An alarm in the middle of something else, hours later, helps nobody.
        guard -ended.timeIntervalSinceNow < 120 else { show(.timerMissed(total, ended: ended, timer.kind)); return }
        // Not out of the hands of someone who is choosing more time. It rings all the same.
        if !slide.isDragging { page = nil }
        show(.timerDone(total, timer.kind))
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
        if Duplicate.popsUp(for: name) { offer(.headphones, after: 1) }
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

    /// Tells once, in a quiet moment, that macOS shows the same thing.
    func offer(_ duplicate: Duplicate, after seconds: Double) {
        guard !preferences.asked.contains(duplicate), duplicates.isShown(duplicate) != false else { return }
        offers[duplicate]?.cancel()
        offers[duplicate] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self, !self.preferences.asked.contains(duplicate) else { return }
            // Only music can be read. Without an answer there is nothing to say about it yet.
            let shown = self.duplicates.isShown(duplicate)
            guard shown == true || (shown == nil && duplicate == .headphones) else { return }
            self.show(.duplicate(duplicate))
        }
    }

    /// To the switch of macOS, which only the user can turn.
    func settle(_ duplicate: Duplicate) {
        collapse()
        preferences.setAsked(duplicate)
        if duplicate == .levels { setLevels(true) } else { duplicates.open(duplicate) }
    }

    // MARK: Choices, in the menu and on the page for the first start

    func setFollowsSound(_ on: Bool) { preferences.followsSound = on; liveSound.turned(on) }
    func setReadsEveryPlayer(_ on: Bool) {
        preferences.readsEveryPlayer = on
        // Without video in the island there is no place for a title.
        if on, !preferences.isOn(.video) { toggle(.video) }
        // Off first, so that it gets a new chance when it had given up.
        music.readTitles(false)
        music.readTitles(on)
    }
    func setUpdatesItself(_ on: Bool) { preferences.updatesItself = on; updater.turned() }
    /// For someone who had an older version.
    func tellSetup() { show(.setup) }

    /// Whose sound the island shows right now, if it plays.
    var soundApp: String? { music.isPlaying ? music.track?.player.rawValue : nil }

    // MARK: Updates

    /// The answer takes the place of the question.
    private func updateChanged(_ news: UpdateNews) {
        if case .waiting(let name) = news, awake.isOn { return updateChanged(.awake(name)) }
        guard let index = alerts.firstIndex(where: \.isUpdate) else { show(.update(news)); return }
        alerts[index].kind = .update(news)
        alerts[index].created = Date()
        if index == 0 { runAlerts() }
    }

    private func clickUpdate(_ news: UpdateNews) {
        switch news {
        case .available: updater.ask()
        case .done: updater.show(Update.news)
        case .byHand, .ownBuild: updater.show(Update.page)
        default: break
        }
    }

    /// Whether Eiland may start again right now.
    /// - Parameter asked: someone waits for it. Then it only matters that nothing gets lost.
    func mayRestart(asked: Bool) -> Bool {
        // With that on the screen it would not quit for the new one, which then steps aside.
        guard !hasQuestion() else { return false }
        // These do not come back by themselves. A timer, plans and your own activities do.
        guard !files.isBusy, offer == nil, !awake.isOn, ringing == nil, !menuOpen, !slide.isDragging else { return false }
        guard calls.session == nil, privacy.microphoneUsers.isEmpty, !privacy.cameraInUse else { return false }
        if asked { return true }
        // Those do come back, but whoever looks sees them go. The next round and what still has to be told would be gone.
        guard page == nil, alerts.isEmpty, !timer.isActive, timer.upNext == nil else { return false }
        if let next = schedule.next, next.timeIntervalSinceNow < 120 { return false }
        // Behind the lock screen nobody sees the music go and come back.
        if locked { return stack.ids.allSatisfy { $0 == Self.musicID } }
        return stack.ids.isEmpty && !hovering && !pointerIsNear() && isAway()
    }

    // MARK: Volume and brightness

    func setLevels(_ on: Bool) {
        preferences.takesLevels = on
        preferences.setAsked(.levels)
        if on { takeLevels(tell: true) } else { levels.stop() }
    }

    /// Only the keys that do something here. A screen that cannot be changed keeps its keys.
    private func takeLevels(tell: Bool = false) {
        guard preferences.takesLevels, !locked else { return }
        let done = levels.start(backlight.isAdjustable ? LevelKey.volume.union(LevelKey.brightness) : LevelKey.volume)
        guard tell else { return }
        // Without a keyboard at login the choice stays, and it begins when there is one.
        if !done { preferences.takesLevels = false }
        show(done ? .solved(.levels) : .status(.levelsFailed))
    }

    /// A keyboard needs a moment before its keys can be changed.
    private func keyboardsChanged() {
        guard preferences.takesLevels else { return }
        keyboardTask?.cancel()
        keyboardTask = Task { [weak self] in
            for pause in [0.3, 1.5, 4] {
                try? await Task.sleep(for: .seconds(pause))
                guard !Task.isCancelled, let self else { return }
                if self.levels.keys.isEmpty { self.takeLevels() } else { self.levels.refresh() }
            }
        }
    }

    func changeLevel(_ key: LevelKey, fine: Bool, shift: Bool) {
        let light = LevelKey.brightness.contains(key), up = key == .volumeUp || key == .brightnessUp
        // After a held key it may still be on its way. The next step counts from where that ends.
        let known = levelMotion.finish().flatMap { heldLight == light ? $0 : nil }
        guard light else {
            stepLevel(audio.press(key, fine: fine, from: known), up: key == .mute ? nil : up)
            // As macOS does it: with Shift the other way around from what is chosen in the settings for sound.
            if key != .mute, !fine { playPop(shift: shift) }
            return
        }
        guard let now = known ?? backlight.level else { return }
        let next = LevelStep.next(now, up: up, fine: fine)
        stepLevel(Level(symbol: "sun.max.fill", value: backlight.change(to: next) ? next : now, isBrightness: true, before: now), up: up)
    }

    private func playPop(shift: Bool = false) {
        if !muted, UserDefaults.standard.bool(forKey: "com.apple.sound.beep.feedback") != shift { pop?.stop(); pop?.play() }
    }

    /// - Parameter up: nil for a key that has no direction.
    private func stepLevel(_ level: Level, up: Bool?) {
        if let value = level.value {
            // The bar that is there goes on from where it is. A new one begins at the level of before.
            levelMotion.go(to: value, from: alerts.contains(where: \.isLevel) ? nil : level.before ?? value)
            if let up, let before = level.before, abs(value - before) < 0.005, value == (up ? 1 : 0) { pressOn(up) }
        }
        showLevel(level)
    }

    /// There is no further, and that is something to feel.
    private func pressOn(_ up: Bool) {
        levelMotion.press(up: up)
        haptic(.alignment)
    }

    /// The key stays down. The bar glides on, and the sound or the screen along with it.
    private func holdLevel(_ key: LevelKey, fine: Bool) {
        heldLight = LevelKey.brightness.contains(key)
        let up = key == .volumeUp || key == .brightnessUp, goal = levelMotion.glide.goal
        // Something without a level, or it is there already.
        guard heldLight ? backlight.isAdjustable : audio.isAdjustable, goal != (up ? 1 : 0) else { return }
        levelMotion.hold(levels.speed * (fine ? 0.25 : 1) * (up ? 1 : -1)) { [weak self] level in
            guard let self else { return false }
            return self.heldLight ? self.backlight.change(to: level) : self.audio.glide(to: level)
        }
    }

    private func levelAtEnd() {
        haptic(.alignment)
        changeShownLevel(to: levelMotion.glide.goal)
    }

    private func letGoOfLevel(fine: Bool) {
        let moved = levelMotion.isFollowed, goal = levelMotion.letGo(steps: fine ? 64 : 16)
        changeShownLevel(to: goal)
        // From now on it stays as long as after a single press.
        if alert?.isLevel == true { runAlerts() }
        if moved, !heldLight, !fine { playPop() }
    }

    /// Only the picture beside the bar, and what VoiceOver says when asked. The bar itself is on its way.
    private func changeShownLevel(to value: Double) {
        guard let index = alerts.firstIndex(where: \.isLevel), case .level(var level) = alerts[index].kind, level.value != nil, level.isBrightness == heldLight else { return }
        if heldLight { level.value = value } else { level = audio.level(at: value) }
        alerts[index].kind = .level(level)
        alerts[index].created = Date()
    }

    /// The same bar moves on for as long as someone keeps pressing.
    private func showLevel(_ level: Level) {
        // What is open or ringing stays in view. You hear or see the difference anyway.
        guard page == nil, ringing == nil, !locked else { return }
        if let index = alerts.firstIndex(where: \.isLevel) {
            alerts[index].kind = .level(level)
            alerts[index].created = Date()
        } else {
            alerts.insert(IslandAlert(kind: .level(level)), at: 0)
        }
        runAlerts()
    }

    // MARK: The house

    func toggleHouse() {
        guard house.isOn else {
            house.turnOn()
            return expandBriefly(.house)
        }
        if page == .house { collapse() }
        house.turnOff()
    }

    // MARK: Calendar

    static let eventPrefix = "event:"

    /// The switch in the menu. macOS asks for permission once; after that only System Settings can change it.
    func toggleCalendar() {
        if agenda.isOn {
            preferences.showsCalendar = false
            return agenda.turnOff()
        }
        let shows = { [weak self] in
            self?.preferences.showsCalendar = true
            self?.expandBriefly(.calendar)
        }
        Task { if await agenda.turnOn(onceAllowed: shows) { shows() } }
    }

    /// Events that start soon sit in the island like any other activity, the earliest in front.
    private func agendaChanged() {
        if !agenda.isOn, page == .calendar { page = nil }
        let now = agenda.now(), soon = agenda.soon, ids = soon.map { Self.eventPrefix + $0.id }
        // Begun, moved or deleted.
        for id in Array(tasks.keys) where id.hasPrefix(Self.eventPrefix) && !ids.contains(id) { remove(id) }
        dismissAlerts { alert in
            guard case .event(let event, _) = alert.kind else { return false }
            return event.start <= now || !soon.contains { $0.id == event.id }
        }
        let isNew = ids.contains { !stack.contains($0) }
        for (id, event) in zip(ids, soon).reversed() {
            let task = TaskInfo(event, id: id, now: now)
            if tasks[id] != task { tasks[id] = task }
            stack.add(id)
        }
        // Not when nothing was added: the one that someone opened stays in front.
        if isNew { stack.arrange(ids) }
        for event in soon where event.start > now {
            let kind = IslandAlert.Kind.event(event, minutes: HeadsUp.minutes(until: event, now: now))
            // One that still waits for someone to come back must stay right.
            if let index = alerts.firstIndex(where: { if case .event(let old, _) = $0.kind { old.id == event.id } else { false } }) {
                if alerts[index].kind != kind { alerts[index].kind = kind }
            } else if toldEvents.insert(event.id).inserted { show(kind) }
        }
        watchDeadlines()
    }

    /// To the call, and out of the way of what comes next. A swipe brings it back.
    func join(_ call: CallLink, of event: String) {
        agenda.openLink(call.url)
        // First, or it would still come by when the page closes.
        dismissAlerts { if case .event(let old, _) = $0.kind { old.id == event } else { false } }
        collapse()
        hide(Self.eventPrefix + event)
    }

    /// The card that is there goes on to the next song. Not over an open island, nor over the player itself.
    /// - Parameter late: only the cover is new, for a card that may be gone already.
    private func showSong(_ song: SongCard, late: Bool) {
        guard preferences.showsNewSongs, preferences.isOn(.music), page == nil, !locked,
              !playerInFront.shows(music.track?.player.rawValue) else { return }
        guard let index = alerts.firstIndex(where: \.isSong) else {
            if !late { show(.song(song)) }
            return
        }
        alerts[index].kind = .song(song)
        if late { return }
        alerts[index].created = Date()
        if index == 0 { runAlerts() }
    }

    private func slideTurned(_ on: Bool) {
        shortcut.takeEscape(on)
        // It rang in the meantime, and now there is room for its button.
        if !on, ringing != nil, page == .home { page = nil }
    }

    /// Goes from "Plugged In" to "Charging" while it is on screen, but is no news by itself.
    private func chargingChanged(_ reading: PowerMonitor.Reading) {
        guard let index = alerts.firstIndex(where: { if case .power = $0.kind { true } else { false } }) else { return }
        alerts[index].kind = .power(reading)
    }

    private func downloadsChanged(_ now: [Download]) {
        downloading = preferences.isOn(.downloads) ? now : []
        guard let first = downloading.first else { return remove(Self.downloadsID) }
        let isOne = downloading.count == 1
        tasks[Self.downloadsID] = TaskInfo(id: Self.downloadsID, title: isOne ? first.shownName : "\(downloading.count) downloads", detail: Download.size(now.received, of: now.total),
                                           symbol: "arrow.down", color: .blue, progress: now.progress, started: tasks[Self.downloadsID]?.started ?? Date(),
                                           attached: true, file: (isOne ? first.file : nil) ?? DownloadMonitor.folder)
        stack.add(Self.downloadsID)
    }

    /// Underneath what they are together. One download has nothing more to tell.
    var showsEachDownload: Bool { preferences.listsDownloads && downloading.count > 1 }
    func show(_ download: Download) {
        guard let file = download.file ?? DownloadMonitor.folder else { return }
        reveal(file)
        collapse()
    }

    private func downloaded(_ name: String?, _ file: URL?) {
        show(.downloaded(name: name, file: file ?? DownloadMonitor.folder), feature: .downloads)
    }

    /// In Finder, which may look at files that Eiland itself has no access to.
    @ObservationIgnored var reveal: (URL) -> Void = { file in
        if file == DownloadMonitor.folder { NSWorkspace.shared.open(file) } else { NSWorkspace.shared.activateFileViewerSelecting([file]) }
    }

    // MARK: Files that are dropped

    /// Not over a menu, or over the button that stops a ringing timer.
    var takesFiles: Bool { preferences.isOn(.files) && !menuOpen && !locked && ringing == nil && offer?.isDropped != true }

    var dropGeometry: IslandGeometry {
        let size = metrics.floating ? PanelLayout.dropFloating : PanelLayout.drop
        return .panel(metrics, width: max(size.width, metrics.width + 80), height: size.height)
    }

    func offer(_ actions: [FileAction]) -> Bool {
        guard takesFiles, !actions.isEmpty else { return false }
        guard offer == nil else { return true }
        hoverTask?.cancel()
        releasePress()
        offer = FileOffer(actions: actions)
        page = nil
        alertTask?.cancel()
        haptic(.levelChange)
        let names = actions.map(\.title).joined(separator: ", ")
        AccessibilityNotification.Announcement(tr("Drop here: ", "Laat hier los: ") + names).post()
        return true
    }

    func light(_ target: Int?) {
        guard offer?.isDropped == false, offer?.lit != target else { return }
        offer?.lit = target
        if target != nil { haptic(.alignment) }
    }

    func withdrawOffer() {
        guard offer?.isDropped == false else { return }
        offer = nil
        runAlerts()
    }

    func drop(_ dropped: [URL]) -> Bool {
        guard let action = offer?.action, !dropped.isEmpty else { withdrawOffer(); return false }
        guard action != .airDrop else {
            withdrawOffer()
            // Not before the other app has heard that the files arrived.
            Task { [weak self] in
                guard let self, !self.files.share(dropped) else { return }
                self.show(.files(FileReport(action: .airDrop, results: [.init(name: "AirDrop", bytes: 0, outcome: .failed(.noAirDrop))])))
            }
            return true
        }
        offer?.isDropped = true
        files.start(dropped, action)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.5))
            if let self, self.offer?.isDropped == true { self.showWork(open: self.hovering) }
        }
        return true
    }

    /// It takes a while, so it becomes an activity.
    private func showWork(open: Bool) {
        // The pointer stands on the target, which may be lower than the page of the activity.
        let before = geometry
        offer = nil
        filesChanged(files.summary)
        guard open, stack.contains(Self.filesID) else { page = nil; return runAlerts() }
        leftBehind = before
        expand(.activity(Self.filesID))
    }

    private func filesChanged(_ now: FileWork.Summary?) {
        guard let now else {
            // Called off in the panel that asks where to save.
            if offer?.isDropped == true { offer = nil; runAlerts() }
            return remove(Self.filesID)
        }
        guard offer?.isDropped != true || stack.contains(Self.filesID) else { return }
        tasks[Self.filesID] = TaskInfo(now, started: tasks[Self.filesID]?.started ?? Date())
        stack.add(Self.filesID)
    }

    private func filesDone(_ report: FileReport) {
        if offer?.isDropped == true { offer = nil }
        show(.files(report), feature: .files)
        runAlerts()
    }

    func remove(_ id: String) {
        if id.hasPrefix("task:") { running.remove(String(id.dropFirst(5))) }
        stack.remove(id)
        tasks[id] = nil
        if page == .activity(id) { page = nil }
    }

    func screenLocked() {
        locked = true
        slide.end()
        alertTask?.cancel()
        collapse()
        // The lock screen is not ours, and there the keys have to work as well.
        levels.stop()
    }

    private static var isLocked: Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return session["CGSSessionScreenIsLocked"] as? Bool == true || session[kCGSessionOnConsoleKey as String] as? Bool == false
    }

    /// Another user was at work. When the screen was locked too, unlocking it does the rest.
    func sessionReturned() {
        guard !Self.isLocked else { return }
        locked = false
        takeLevels()
        runAlerts()
    }

    func screenUnlocked() {
        locked = false
        takeLevels()
        show(.unlocked, feature: .unlock)
        runAlerts()
    }

    func toggle(_ feature: Feature) {
        preferences.toggle(feature)
        switch feature {
        case .music: if preferences.isOn(.music) { music.start() } else { music.stop() }
        case .video: music.followVideo(preferences.isOn(.video)); privacy.look()
        case .tasks where !preferences.isOn(.tasks): ownTasks.forEach(remove)
        case .calls: privacy.look(); heard(sound)
        case .privacy: privacy.look()
        case .downloads: if preferences.isOn(.downloads) { downloads.start() } else { downloads.stop() }
        case .files where !preferences.isOn(.files): files.cancel()
        default: break
        }
    }

    // MARK: Commands from Terminal

    func handle(_ command: Command) -> Reply {
        switch command.verb {
        case .timer:
            if command.seconds == 0 { timer.cancel(); break }
            guard let seconds = command.seconds, seconds >= 1, seconds <= 24 * 3600 else {
                return Reply(ok: false, error: tr("Invalid duration", "Ongeldige duur"))
            }
            timer.start(seconds, command.value == Command.focus ? .focus(round: 1) : .plain)
        case .demo:
            demo()
        case .status:
            return Reply(ok: true, text: status())
        case .start:
            guard preferences.isOn(.tasks) else {
                return Reply(ok: false, error: tr("Terminal commands are turned off in Eiland's menu", "Opdrachten uit Terminal staan uit in het menu van Eiland"))
            }
            guard let id = taskID(command) else { return Reply(ok: false, error: tr("No name given", "Geen naam opgegeven")) }
            if let at = command.at, at > Date().timeIntervalSince1970 + 0.5 {
                guard schedule.add(command) else {
                    if schedule.commands.count < Schedule.limit { return Reply(ok: false, error: tr("Could not save this activity", "Kon deze activiteit niet opslaan")) }
                    return Reply(ok: false, error: tr("There are already \(Schedule.limit) activities waiting to start", "Er staan al \(Schedule.limit) activiteiten klaar om te starten"))
                }
                planNext()
                return Reply(ok: true, error: Self.remark(command))
            }
            if let until = command.until, until > 0, until <= Date().timeIntervalSince1970 {
                return Reply(ok: false, error: tr("That time has passed", "Die tijd is al geweest"))
            }
            guard tasks[id] != nil || ownTasks.count < Self.maxTasks else {
                return Reply(ok: false, error: tr("There are already \(Self.maxTasks) activities", "Er lopen al \(Self.maxTasks) activiteiten"))
            }
            begin(id, command, started: command.since.map(Date.init(timeIntervalSince1970:)) ?? Date())
            return Reply(ok: true, error: Self.remark(command))
        case .update:
            guard let id = taskID(command), var task = tasks[id] else {
                switch schedule.change(command) {
                case .done: planNext(); return Reply(ok: true, error: Self.remark(command))
                case .unknown: return Reply(ok: false, error: tr("This activity is not running", "Deze activiteit loopt niet"))
                case .endsTooEarly: return Reply(ok: false, error: tr("This activity would end before it begins", "Deze activiteit zou eindigen voordat hij begint"))
                case .notSaved: return Reply(ok: false, error: tr("Could not save this activity", "Kon deze activiteit niet opslaan"))
                }
            }
            guard command.at == nil else { return Reply(ok: false, error: tr("This activity has already begun, so it cannot start later", "Deze activiteit loopt al, dus kan niet later beginnen")) }
            if let title = command.title { task.title = title }
            if let detail = command.detail { task.detail = detail.isEmpty ? nil : detail }
            if let symbol = command.symbol { task.symbol = Self.symbol(symbol) }
            if let color = Self.color(command.color) { task.color = color }
            if let progress = command.progress { task.progress = progress < 0 ? nil : progress }
            if let value = command.value { task.value = value.isEmpty ? nil : value }
            if let until = command.until {
                task.until = until > 0 ? Date(timeIntervalSince1970: until) : nil
                // It takes longer after all.
                if task.saysNow, command.value == nil { task.value = nil }
            }
            if command.until != nil || command.value != nil { task.saysNow = false }
            if !task.attached, command.until != nil { task.expires = Self.expiry(task) }
            tasks[id] = task
            // News about it may still wait for someone to come back. It must not be about how things were.
            if let index = alerts.firstIndex(where: { if case .taskNews(let old) = $0.kind { old.id == id } else { false } }) { alerts[index].kind = .taskNews(task) }
            if !task.attached { running.change(command) }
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
        if !task.attached {
            task.expires = Self.expiry(task)
            var kept = command
            (kept.since, kept.at) = (started.timeIntervalSince1970, nil)
            running.add(kept)
        }
        tasks[id] = task
        stack.add(id)
        watchDeadlines()
        if command.alert == true { show(.taskNews(task)) }
    }

    /// Goes on where it was before Eiland or the Mac started again. Without the alert, because that is not new any more.
    private func restoreActivities() {
        for var command in running.restore() where preferences.isOn(.tasks) {
            guard let id = taskID(command), let since = command.since else { continue }
            command.alert = nil
            begin(id, command, started: Date(timeIntervalSince1970: since))
        }
        // Some of them ended in the meantime.
        passDeadlines(Date())
    }

    /// For the `eiland status` command.
    private func status() -> String {
        var lines: [String] = []
        if timer.isActive { lines.append("timer: " + timer.text(at: Date()) + (timer.isPaused ? tr(" (paused)", " (gepauzeerd)") : "")) }
        for id in stack.ids {
            guard let task = tasks[id] else { continue }
            let words = [task.title, task.detail, task.value, task.until.map { countdownText($0.timeIntervalSinceNow) },
                         task.progress.map { "\(Int(($0 * 100).rounded()))%" }].compactMap { $0 }.filter { !$0.isEmpty }
            let name = id.hasPrefix("task:") ? String(id.dropFirst(5)) : id.hasPrefix(Self.eventPrefix) ? "calendar" : id
            lines.append(name + ": " + words.joined(separator: ", "))
        }
        for command in schedule.commands {
            guard let id = command.id, let at = command.at else { continue }
            let when = Date(timeIntervalSince1970: at).formatted(.dateTime.weekday().day().month().hour().minute())
            lines.append("\(id): " + tr("starts \(when)", "begint \(when)"))
        }
        return lines.isEmpty ? tr("Nothing in the island right now", "Er staat nu niets in het eiland") : lines.joined(separator: "\n")
    }

    /// Something is wrong with a link. Whoever made that shortcut has no other way to find out.
    func linkFailed(_ why: String) { show(.linkFailed(why)) }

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
            // Also when there are many already: it was promised.
            guard let id = taskID(command) else { continue }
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
                if task.value == nil { (task.value, task.saysNow) = (tr("now", "nu"), true) }
                // Not when the Mac slept through it, and an event was announced already.
                if now.timeIntervalSince(until) < 60, !task.id.hasPrefix(Self.eventPrefix) { show(.taskNews(task)) }
            }
            if tasks[task.id] != task { tasks[task.id] = task }
        }
        watchDeadlines()
    }

    /// Takes a running activity away, at once.
    func end(_ id: String) {
        guard tasks[id]?.attached == false else { return }
        haptic(.levelChange)
        if id == Self.filesID { return files.cancel() }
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
            var download = Download(name: name, received: 0, total: size)
            for step in 0...20 {
                download.received = size / 20 * Int64(step)
                self?.downloadsChanged([download])
                guard await pause(0.3) else { break }
            }
            self?.downloadsChanged([])
            self?.downloaded(name, nil)
        }
    }

    // MARK: Opening and closing

    /// Opened without the pointer nearby, for example from Finder: closes again if nobody comes.
    func expandBriefly(_ page: Page = .home) {
        expand(page)
        collapseTask?.cancel()
        collapseTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled, let self, !self.hovering, self.page == page else { return }
            self.collapse()
        }
    }

    // MARK: Keyboard

    /// False when another app has these keys already.
    @discardableResult
    func setShortcut(_ new: Shortcut?) -> Bool {
        let done = shortcut.listen(for: new)
        preferences.shortcut = done ? new : nil
        if !done { shortcut.listen(for: nil) }
        return done
    }

    private func key(_ key: ShortcutKeys.Key) {
        guard !locked else { return }
        if slide.isDragging { if key == .close { slide.callOff() }; return }
        switch key {
        case .open:
            // A ringing timer comes first: these keys stop it.
            if let ringing { return dismiss(ringing.id) }
            if page == nil { expandPrimary() } else if page != .setup || byKeyboard { step(1) }
        case .left, .right: if page == .setup { stepSetup(key == .left ? -1 : 1) } else { step(key == .left ? -1 : 1) }
        case .up, .back: stepSetup(-1)
        case .down, .tab: stepSetup(1)
        case .press: pressPage()
        case .close: return collapse()
        }
        guard let page else { return }
        byKeyboard = true
        AccessibilityNotification.Announcement(pageName(page)).post()
        // Not the task that closes the island: a pointer on the island stops that one, but these keys must always go back.
        keysTask?.cancel()
        keysTask = Task { [weak self] in
            // On the page with choices there is something to read.
            for _ in 0..<(page == .setup ? 300 : 60) {
                try? await Task.sleep(for: .seconds(0.1))
                guard !Task.isCancelled, let self else { return }
                if self.shortcut.isTypingElsewhere { break }
            }
            guard !Task.isCancelled, let self else { return }
            self.byKeyboard = false
            // Not underneath an open menu, or something that is being dragged.
            while !Task.isCancelled, self.menuOpen || self.mouseIsDown() { try? await Task.sleep(for: .seconds(0.3)) }
            guard !Task.isCancelled else { return }
            // The pointer may have taken over in the meantime.
            if !self.hovering, !self.holdsSetup { self.collapse() }
        }
    }

    /// To the next page, and after the last one back to the first.
    private func step(_ by: Int) {
        guard let page, let index = pages.firstIndex(of: page), pages.count > 1 else { return }
        expand(pages[(index + by + pages.count) % pages.count])
    }

    /// What the most important button on this page does.
    private func pressPage() {
        switch page {
        case .activity(Self.musicID): if music.takesPress { music.playPause() }
        case .activity(Self.timerID): timer.togglePause()
        case .activity(let id): openFromPage(id)
        case .calendar: agenda.openCalendar(); collapse()
        case .setup: pressSetup()
        default: break
        }
    }

    private func pageName(_ page: Page) -> String {
        if page == .calendar { return tr("Calendar", "Agenda") }
        if page == .house { return tr("Home", "Woning") }
        if page == .setup { return setupSpoken }
        guard case .activity(let id) = page else { return tr("Overview", "Overzicht") }
        if id == Self.musicID, let track = music.track { return [track.title, track.artist].filter { !$0.isEmpty }.joined(separator: ", ") }
        return name(of: id)
    }

    private func pageChanged() {
        if page != .home { slide.end() }
        if page == nil { byKeyboard = false; keysTask?.cancel() }
        setupTurned()
        if page == .house { house.open() } else { house.close() }
        // An open island covers the alerts, so their time stands still.
        if page == nil { leftBehind = nil; runAlerts() } else { alertTask?.cancel() }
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
        if alerts.count > 4 {
            // While nobody is there, they pile up. What can wait goes last, and the one that shows stays.
            let rest = alerts.indices.dropFirst()
            alerts.remove(at: rest.first { alerts[$0].isStale } ?? rest.first { !alerts[$0].waitsForYou } ?? 1)
        }
        if alert?.id != first { runAlerts() }
        return new.id
    }

    private func runAlerts() {
        alertTask?.cancel()
        guard page == nil, offer == nil, !locked else { return }
        alerts.removeAll(where: \.isStale)
        guard var alert else { return }
        // It rang behind the lock screen.
        if case .timerDone(let total, let kind) = alert.kind, Date().timeIntervalSince(alert.created) > alert.seconds {
            alert.kind = .timerMissed(total, ended: alert.created, kind)
            alerts[0] = alert
        }
        if case .duplicate(let duplicate) = alert.kind { preferences.setAsked(duplicate) }
        if alert.kind == .setup { preferences.sawSetup = true }
        announce(alert)
        alertTask = Task { [weak self] in
            // Nobody there to see it. Then its time only starts when someone is back.
            while alert.waitsForYou, !Task.isCancelled, self?.isAway() == true { try? await Task.sleep(for: .seconds(1)) }
            try? await Task.sleep(for: .seconds(alert.seconds))
            if case .timerDone(let total, let kind) = alert.kind, !Task.isCancelled, let self, self.isAway(), let index = self.alerts.firstIndex(where: { $0.id == alert.id }) {
                // It rang in an empty room. Say so to whoever comes back.
                self.alerts[index].kind = .timerMissed(total, ended: alert.created, kind)
                return self.runAlerts()
            }
            // Keep it while the pointer rests on it, or a key for it is still down.
            while !Task.isCancelled, let self, (self.hovering && self.page == nil) || (alert.isLevel && self.levels.isHeld) {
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

    /// - Parameter circle: the loose circle under the pointer, if there is one.
    func setHovering(_ inside: Bool, on circle: String? = nil) {
        hoveredCircle = circle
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
                if let id = self.hoveredCircle { self.expand(.activity(id)) } else { self.expandPrimary() }
            }
        } else {
            releasePress()
            guard page != nil, page != .setup else { return }
            collapseTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(0.6))
                // Wait for an open menu, and for a drag that started here.
                while !Task.isCancelled, let self, self.menuOpen || self.mouseIsDown() { try? await Task.sleep(for: .seconds(0.3)) }
                // From that menu someone may have gone to the page with choices, which does not go by the pointer.
                guard !Task.isCancelled, let self, !self.hovering, self.page != .setup else { return }
                self.collapse()
            }
        }
    }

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
        if target == Self.mainTarget, alert != nil { return clickAlert() }
        guard let id = target == Self.mainTarget ? stack.primary : target else { return expandPrimary() }
        if preferences.expandMode == .hold, open(id) { return }
        expand(.activity(id))
    }

    /// To what the alert is about, as far as there is something to go to.
    func clickAlert() {
        guard let alert else { return }
        switch alert.kind {
        case .welcome, .setup: return expandPrimary()
        case .duplicate(let duplicate): return expand(.duplicate(duplicate))
        // With a call, the activity has the button for it. Joining takes a click on purpose.
        case .event(let event, _) where event.call != nil && stack.contains(Self.eventPrefix + event.id): return expand(.activity(Self.eventPrefix + event.id))
        case .event: agenda.openCalendar()
        // First away, because the next news about it comes in its place.
        case .update(let news): dismiss(alert.id); return clickUpdate(news)
        case .song where stack.contains(Self.musicID): return expand(.activity(Self.musicID))
        // Nothing to go to, so show the activity itself.
        case .taskNews(let task) where task.source == nil && stack.contains(task.id): return expand(.activity(task.id))
        case .taskDone(let task, _, _), .taskNews(let task): task.source.map(openApp)
        case .files(let report) where !report.made.isEmpty: files.reveal(report.made)
        default: break
        }
        if case .downloaded(_, let file?) = alert.kind { reveal(file) }
        return dismiss(alert.id)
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
        if id.hasPrefix(Self.eventPrefix), let task = tasks[id] {
            if let call = task.call { join(call, of: String(id.dropFirst(Self.eventPrefix.count))) } else { agenda.openCalendar() }
            return true
        }
        guard let source = tasks[id]?.source else { return false }
        openApp(source)
        return true
    }

    /// Music that plays but is out of sight, swiped away or beside its own app, still comes before the overview.
    private func expandPrimary() {
        // Whoever answers the welcome, in whatever way, begins with the page for the first start.
        if alert?.kind == .welcome || alert?.kind == .setup { return expand(.setup) }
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
        if new == .calendar {
            guard agenda.isOn else { return }
            if page != .calendar { agenda.showToday() }
        }
        if new == .house, !house.isOn { return }
        // Whoever opens the island has seen what was on it.
        if page == nil {
            let g = geometry
            let circles = bubbles.indices.map(bubbleRect)
            openedFrom = min(g.minX, circles.map(\.minX).min() ?? 0)...max(g.maxX, circles.map(\.maxX).max() ?? 0)
        }
        if page != nil, page != new { leftBehind = geometry }
        if page == nil, let alert { alerts.removeAll { $0.id == alert.id }; if alert.isTimer { alarm?.stop() } }
        if page == nil {
            takesClicks = false
            clickTask?.cancel()
            clickTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(0.4))
                if !Task.isCancelled { self?.takesClicks = true }
            }
        }
        page = new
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
            case .up: collapse()
            case .down: break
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

    /// For the menu and VoiceOver.
    func name(of id: String) -> String {
        switch id {
        case Self.musicID: music.label
        case Self.timerID: timer.kind.name
        default: tasks[id]?.title ?? tr("Activity", "Activiteit")
        }
    }

    private func announce(_ alert: IslandAlert) {
        let text: String = switch alert.kind {
        case .welcome: tr("Eiland is on", "Eiland staat aan")
        case .setup: tr("Eiland can do more now", "Eiland kan nu meer")
        case .power(let reading):
            (reading.charging ? tr("Charging", "Opladen") : reading.pluggedIn ? tr("Plugged in", "Aangesloten") : tr("On battery", "Op batterij"))
                + tr(", \(reading.level) percent", ", \(reading.level) procent")
        case .lowBattery(let level): tr("Low battery, \(level) percent remaining", "Batterij bijna leeg, nog \(level) procent")
        case .status(let status): status.title
        case .connected(let name, _, _, _): tr("\(name) connected", "\(name) verbonden")
        case .unlocked: ""
        case .timerDone(_, let kind) where kind != .plain, .timerMissed(_, _, let kind) where kind != .plain: kind.news
        case .timerDone, .timerMissed: tr("Timer is done", "Timer is klaar")
        case .linkFailed(let why): tr("This link does not work", "Deze link werkt niet") + ". " + why
        case .update(let news): news.face.title + ". " + news.face.detail
        case .downloaded(let name?, _): tr("\(name) downloaded", "\(name) gedownload")
        case .downloaded: tr("Your download is done", "Je download is klaar")
        case .files(let report): report.title + ", " + report.detail
        case .duplicate(let duplicate): duplicate.question
        case .level: ""
        case .song(let song): [song.title, song.artist].filter { !$0.isEmpty }.joined(separator: ", ")
        case .solved(let duplicate): duplicate.name + ": " + tr("only in the island now", "nu alleen in het eiland")
        case .taskNews(let task): [task.title, task.value, task.detail].compactMap { $0 }.joined(separator: ", ")
        case .event(let event, let minutes): [event.title, IslandAlert.inMinutes(minutes), event.place].compactMap { $0 }.joined(separator: ", ")
        case .taskDone(let task, let success, _): task.title + " " + (success ? tr("done", "klaar") : tr("failed", "mislukt"))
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
    func restoreForTest() { restoreActivities() }
    func passDeadlines(asIf now: Date) { passDeadlines(now) }
    func keepForTest(_ command: Command) { running.add(command) }
    func pretend(_ id: String, lasts seconds: Double) { tasks[id]?.started = Date(timeIntervalSinceNow: -seconds) }
}
#endif
