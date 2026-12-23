import AppKit
import CoreAudio
import EilandCore
import Observation

/// Lets the bars beside the music move with the sound itself, for whoever turned that on. It listens only while there are
/// bars in sight and the app that the island shows gives sound, and stops half a second after that.
@MainActor @Observable
final class LiveSound {
    /// macOS lets Eiland hear nothing. Only the user can change that, in System Settings.
    private(set) var isRefused = false
    /// The bars follow the sound right now. Otherwise they dance.
    @ObservationIgnored private(set) var isLive = false { didSet { if isLive != oldValue { bars.allObjects.forEach { $0.soundChanged() } } } }
    /// Behind the lock screen.
    @ObservationIgnored var isAway = false { didSet { if isAway != oldValue { look() } } }

    @ObservationIgnored private var isAsleep = false

    @ObservationIgnored var isOn: () -> Bool = { false }
    /// Whose sound the island shows, if it plays.
    @ObservationIgnored var app: () -> String? = { nil }

    // Replaceable, because a test must never listen to the Mac it runs on.
    @ObservationIgnored var isPossible: () -> Bool = { SoundTap.isPossible }
    @ObservationIgnored var makeSource: @MainActor () -> SoundSource = { SoundTap() }
    /// macOS needs longer for the answer than a frame may take, so the question is asked in the background.
    @ObservationIgnored var find: (_ app: String, _ isNew: Bool, _ tell: @escaping @MainActor (Found) -> Void) -> Void = { app, isNew, tell in
        LiveSound.background.async {
            let objects = sounding(app, among: SoundProcess.active())
            let found = Found(objects: objects, route: objects.min().flatMap(SoundRoute.init(of:)), asks: isNew && SoundTap.isAsking())
            DispatchQueue.main.async { MainActor.assumeIsolated { tell(found) } }
        }
    }
    /// The processes to listen to for an app. None while it records, because then it may be a call, such as one in the browser
    /// that also plays the music.
    nonisolated static func sounding(_ app: String, among processes: [SoundProcess]) -> Set<AudioObjectID> {
        let own = processes.filter { $0.app == app }
        return own.contains(where: \.records) ? [] : Set(own.filter(\.plays).map(\.object))
    }
    @ObservationIgnored var openLink: (URL) -> Void = { NSWorkspace.shared.open($0) }
    @ObservationIgnored var now: () -> Date = { Date() }
    /// How long it leaves macOS alone after that could not do it.
    @ObservationIgnored var recess = 60.0
    @ObservationIgnored var sees: (NSWindow) -> Bool = { $0.isVisible && $0.occlusionState.contains(.visible) }
    @ObservationIgnored var savesPower: () -> Bool = { ProcessInfo.processInfo.isLowPowerModeEnabled }

    /// Who gives sound for an app, where that comes out, and whether macOS has a question on the screen.
    struct Found { var objects: Set<AudioObjectID>, route: SoundRoute?, asks = false }
    private nonisolated static let background = DispatchQueue(label: "local.eiland.find", qos: .userInitiated)
    /// Waiting for that answer.
    @ObservationIgnored private var isFinding = false
    /// Something changed in the meantime.
    @ObservationIgnored private var again = false

    @ObservationIgnored private var meter = SoundMeter()
    /// Whose sound that meter knows.
    @ObservationIgnored private var known: String?
    private struct Tapped { var app: String, objects: Set<AudioObjectID>, route: SoundRoute?, since: Double }
    /// What is being heard, or nothing.
    @ObservationIgnored private var tapped: Tapped?
    @ObservationIgnored private var source: SoundSource?
    @ObservationIgnored private var hearing = Hearing()
    @ObservationIgnored private let bars = NSHashTable<Visualizer.BarsView>.weakObjects()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var leaving: Task<Void, Never>?
    @ObservationIgnored private var soon: Task<Void, Never>?
    /// When the app last gave sound, or began to play. Then its sound will come, or come back, any moment.
    @ObservationIgnored private var lately: Date?
    /// The user went to System Settings.
    @ObservationIgnored private var visited: Date?
    /// macOS did not want to, or stopped halfway.
    @ObservationIgnored private var stalls = 0
    @ObservationIgnored private var brokenUntil: Date?
    @ObservationIgnored private var watched: Set<AudioObjectID> = []
    @ObservationIgnored private var isWatching = false
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    var isListening: Bool { tapped != nil }

    // MARK: What the user does

    func turned(_ on: Bool) {
        if on, hearing.verdict == .refused { openSettings() }
        look()
    }

    /// The page of macOS with the switch for this. Eiland keeps an eye on it for a while.
    func openSettings() {
        // The first name is only known to newer versions. Both lead to Screen & System Audio Recording.
        var page = "Privacy_ScreenCapture"
        if #available(macOS 27.0, *) { page = "Privacy_AudioCapture" }
        URL(string: "x-apple.systempreferences:com.apple.preference.security?" + page).map(openLink)
        visited = now()
        look()
    }

    /// Someone looks at the button that leads there. Perhaps it is allowed by now.
    func reconsider() {
        // Not when it has only just become clear, because then the button comes up by itself.
        guard hearing.mayTry(now: now(), after: 20) else { return }
        hearing.tryAgain()
        look()
    }

    // MARK: When to listen

    func start() {
        guard observers.isEmpty else { return }
        follow()
        func watch(_ name: Notification.Name, asleep: Bool) {
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.slept(asleep) }
            })
        }
        watch(NSWorkspace.willSleepNotification, asleep: true)
        watch(NSWorkspace.screensDidSleepNotification, asleep: true)
        watch(NSWorkspace.didWakeNotification, asleep: false)
        watch(NSWorkspace.screensDidWakeNotification, asleep: false)
        observers.append(NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.bars.allObjects.forEach { $0.soundChanged() } }
        })
    }

    func slept(_ asleep: Bool) {
        isAsleep = asleep
        // After waking up the sound of the Mac needs a moment itself.
        if asleep { stop() } else { lookSoon(after: 1) }
    }

    /// Nothing stays behind in macOS.
    func quit() {
        stop()
        source?.finish()
    }

    private func follow() {
        withObservationTracking { _ = isOn(); _ = app() } onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.look(); self?.follow() } }
        }
    }

    /// These bars came, went, or changed what they show.
    func changed(_ view: Visualizer.BarsView) {
        if !bars.contains(view) { bars.add(view) }
        look()
    }

    /// The app to listen to, if there is someone to see it.
    private var wanted: String? {
        isOn() && !isAway && !isAsleep && isPossible() && bars.allObjects.contains(where: \.wantsSound) ? app() : nil
    }

    /// Looks whether what is being heard is still what should be heard.
    func look() {
        let time = now(), refused = isOn() && hearing.verdict == .refused
        if isRefused != refused { isRefused = refused }
        guard let wanted else {
            lately = nil
            return rest(atOnce: isAway || isAsleep)
        }
        if let visited, time.timeIntervalSince(visited) < 180, hearing.verdict == .refused {
            hearing.tryAgain()
            // One from before the permission can stay silent for good, so now and then a new one.
            if let since = tapped?.since, SoundMeter.now - since > 5, !meter.heardSound { end() }
        }
        guard hearing.mayTry(now: time), brokenUntil.map({ $0 <= time }) ?? true else { return rest(atOnce: false) }
        watchDevices()
        keepLooking(true)
        if lately == nil {
            lately = time
            // Its sound was heard before, so no dance first for the moment it takes.
            if hearing.verdict == .heard { isLive = true }
        }
        guard !isFinding else { return again = true }
        isFinding = true
        find(wanted, hearing.verdict != .heard) { [weak self] in self?.use($0, for: wanted) }
    }

    private func use(_ found: Found, for app: String) {
        isFinding = false
        defer { if again { again = false; look() } }
        // Paused or out of sight by now, or another player.
        guard wanted == app else { return look() }
        let time = now(), since = lately ?? time, objects = found.objects
        lately = objects.isEmpty ? since : time
        guard !objects.isEmpty else {
            // Between two songs, or it plays through something else than this Mac.
            quiet()
            return isLive = hearing.verdict == .heard && time.timeIntervalSince(since) < 1.2
        }
        leaving?.cancel()
        leaving = nil
        let way = found.route, same = tapped.map { $0.app == app && objects.isSubset(of: $0.objects) && $0.route?.device == way?.device && $0.route?.rate == way?.rate }
        if same != true { listen(to: app, objects, way) } else { tapped?.route = way }
        judge(time, asks: found.asks)
        isLive = tapped != nil && hearing.verdict == .heard
    }

    private func listen(to app: String, _ objects: Set<AudioObjectID>, _ route: SoundRoute?) {
        if tapped?.app != app {
            // Another app may be a lot louder, and the last sound of the old one can still be on its way. So that gets a new one.
            if known == app { meter.clear() } else { (meter, known) = (SoundMeter(), app) }
        }
        // A number can come back for another process.
        watched.formIntersection(AudioProperty.system(kAudioHardwarePropertyProcessObjectList).objects())
        for object in objects where watched.insert(object).inserted {
            AudioProperty(object, kAudioProcessPropertyIsRunning).listen { [weak self] in self?.look() }
        }
        let source = source ?? makeSource()
        self.source = source
        tapped = Tapped(app: app, objects: objects, route: route, since: SoundMeter.now)
        source.start(objects.sorted(), into: meter)
        // The first sound decides whether the bars may follow, so that should not have to wait for a whole second.
        if hearing.verdict != .heard { lookOften() }
    }

    /// Whether anything comes in, and what to do if not.
    private func judge(_ time: Date, asks: Bool) {
        guard let now = tapped else { return }
        if source?.failed == true { return pause(time) }
        let sound = meter.heardSound
        let advice = hearing.look(sound: sound, plays: sound || !(asks || source?.isWaiting == true), now: time)
        switch advice {
        case .startAgain: listen(to: now.app, now.objects, now.route)
        case .giveUp:
            isRefused = true
            stop()
            lookSoon(after: Hearing.soon + 1)
            // Someone may be at the switch right now.
            keepLooking(visited.map { time.timeIntervalSince($0) < 180 } ?? false)
        case .goOn:
            guard hearing.verdict == .heard else { return }
            if isRefused { isRefused = false }
            visited = nil
            guard SoundMeter.now - max(meter.lastBlock, now.since) > 3 else { if meter.lastBlock > now.since { stalls = 0 }; return }
            // It broke off without a word.
            stalls += 1
            if stalls > 2 { pause(time) } else { listen(to: now.app, now.objects, now.route) }
        }
    }

    private func pause(_ time: Date) {
        brokenUntil = time.addingTimeInterval(recess)
        stalls = 0
        stop()
        // Nothing else may happen for the rest of a long album.
        lookSoon(after: recess + 0.5)
    }

    /// No sound now, but there may be some again soon, as between two songs.
    private func quiet() {
        hearing.rest()
        guard tapped != nil, leaving == nil else { return }
        leaving = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.5))
            if !Task.isCancelled { self?.end() }
        }
    }

    private func rest(atOnce: Bool) {
        keepLooking(false)
        isLive = false
        if atOnce { stop() } else { quiet() }
    }

    func stop() {
        end()
        keepLooking(false)
        isLive = false
    }

    private func end() {
        leaving?.cancel()
        leaving = nil
        soon?.cancel()
        hearing.rest()
        guard tapped != nil else { return }
        tapped = nil
        source?.stop()
    }

    // MARK: Looking again

    /// Another device, another process: macOS tells most of it, and the rest is noticed within a second.
    private func keepLooking(_ on: Bool) {
        guard on != (timer != nil) else { return }
        timer?.invalidate()
        timer = nil
        guard on else { return }
        let new = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        new.tolerance = 0.1
        RunLoop.main.add(new, forMode: .common)
        timer = new
    }

    private func lookOften() {
        soon?.cancel()
        soon = Task { [weak self] in
            for _ in 0..<60 {
                try? await Task.sleep(for: .seconds(0.1))
                guard !Task.isCancelled, let self, self.tapped != nil else { return }
                if self.meter.heardSound { return self.look() }
            }
        }
    }

    private func lookSoon(after seconds: Double) {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            self?.look()
        }
    }

    private func watchDevices() {
        guard !isWatching else { return }
        isWatching = true
        for selector in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyProcessObjectList] {
            // The new device needs a moment before it knows how it is.
            AudioProperty.system(selector).listen { [weak self] in if self?.timer != nil { self?.lookSoon(after: 0.2) } }
        }
    }

    // MARK: For the bars

    /// What is heard at this moment, by the clock of the screen. Headphones are late, so the bars wait for them.
    func levels(at time: Double) -> Bands.Levels? {
        meter.levels(at: time - max(0, (tapped?.route?.latency ?? 0) - SoundMeter.lag))
    }

    #if DEBUG
    /// As after a new start of the app.
    func forget() {
        stop()
        (meter, known, hearing, isRefused, visited, brokenUntil) = (SoundMeter(), nil, Hearing(), false, nil, nil)
    }

    /// As if macOS had said no, for a picture.
    func pretendRefused() {
        forget()
        for second in 0...10 { _ = hearing.look(sound: false, plays: true, now: now().addingTimeInterval(Double(second) - 10)) }
        look()
    }
    #endif
}
