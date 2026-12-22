import AppKit
import EilandCore
import Observation

/// One countdown. Survives sleep and a restart of the app because it stores the end time.
@MainActor @Observable
final class Countdown {
    enum State: Equatable {
        case off
        case running(end: Date)
        case paused(remaining: TimeInterval)
    }

    private(set) var state: State = .off
    private(set) var total: TimeInterval = 0
    private(set) var kind = TimerKind.plain
    /// When the last one ended by itself.
    @ObservationIgnored private var ended: Date?
    /// The round that comes now, for whoever missed the alert. After an hour that is over.
    var upNext: TimerKind? {
        guard !isActive, let ended, -ended.timeIntervalSinceNow < 3600 else { return nil }
        return kind.next
    }
    @ObservationIgnored var onChange: () -> Void = {}
    /// With the moment at which it ended, because a Mac that sleeps rings too late.
    @ObservationIgnored var onFinish: (_ total: TimeInterval, _ end: Date) -> Void = { _, _ in }
    @ObservationIgnored private var alarm: Timer?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    /// The same moment on two clocks. The second one also runs while the Mac sleeps, and nobody can set it.
    @ObservationIgnored private var clocks = (wall: Date(), steady: ContinuousClock.now)

    var isActive: Bool { state != .off }
    var isPaused: Bool { if case .paused = state { true } else { false } }

    func remaining(at date: Date) -> TimeInterval {
        switch state {
        case .off: 0
        case .running(let end): max(0, end.timeIntervalSince(date))
        case .paused(let remaining): remaining
        }
    }

    /// Rounded up, so a fresh 5 minute timer reads 5:00 and it hits 0:00 when it rings.
    /// A timer that was stopped keeps its time, because the island still shows it while it closes.
    func text(at date: Date) -> String { clockText((isActive ? remaining(at: date) : last).rounded(.up)) }
    @ObservationIgnored private var last: TimeInterval = 0

    func fraction(at date: Date) -> Double { total > 0 ? remaining(at: date) / total : 0 }

    func restore() {
        // A Timer does not count time spent asleep, so check again after waking.
        observers = [
            NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.schedule() }
            },
            NotificationCenter.default.addObserver(forName: .NSSystemClockDidChange, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.clockChanged() }
            },
        ]

        let defaults = UserDefaults.standard
        total = defaults.double(forKey: "timerTotal")
        kind = TimerKind(stored: defaults.integer(forKey: "timerKind"))
        let paused = defaults.double(forKey: "timerPaused")
        if paused > 0 {
            total = max(total, paused)
            set(.paused(remaining: paused))
        } else if let end = defaults.object(forKey: "timerEnd") as? Date {
            if end > Date() {
                total = max(total, end.timeIntervalSinceNow)
                set(.running(end: end))
            } else {
                set(.off)
                ended = end
                // It ended while the app was closed. Better late than never, unless it is really old news.
                if end.timeIntervalSinceNow > -3600 { onFinish(total, end) }
            }
        }
    }

    func start(_ seconds: TimeInterval, _ kind: TimerKind = .plain) {
        (total, self.kind, ended) = (seconds, kind, nil)
        set(.running(end: Date().addingTimeInterval(seconds)))
    }

    func togglePause() {
        switch state {
        case .off: break
        case .running(let end): set(.paused(remaining: max(0, end.timeIntervalSinceNow)))
        case .paused(let remaining): set(.running(end: Date().addingTimeInterval(remaining)))
        }
    }

    /// A day is the most it can hold.
    func add(_ seconds: TimeInterval) {
        let more = min(seconds, 24 * 3600 - remaining(at: Date()))
        guard isActive, more > 0 else { return }
        total += more
        switch state {
        case .off: break
        case .running(let end): set(.running(end: end.addingTimeInterval(more)))
        case .paused(let remaining): set(.paused(remaining: remaining + more))
        }
    }

    /// Someone set the clock, or it corrected itself. Five minutes stay five minutes.
    func clockChanged(to now: Date = Date()) {
        let steady = ContinuousClock.now
        let passed = (steady - clocks.steady) / .seconds(1), jump = now.timeIntervalSince(clocks.wall) - passed
        if case .running(let end) = state, abs(jump) > 0.5 { set(.running(end: end.addingTimeInterval(jump))) }
        clocks = (now, steady)
    }

    func cancel() {
        ended = nil
        set(.off)
    }

    private func set(_ new: State) {
        last = remaining(at: Date())
        state = new
        clocks = (Date(), .now)
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: "timerEnd")
        defaults.removeObject(forKey: "timerPaused")
        switch new {
        case .off: break
        case .running(let end): defaults.set(end, forKey: "timerEnd")
        case .paused(let remaining): defaults.set(remaining, forKey: "timerPaused")
        }
        defaults.set(total, forKey: "timerTotal")
        defaults.set(kind.stored, forKey: "timerKind")
        schedule()
        onChange()
    }

    private func schedule() {
        alarm?.invalidate()
        alarm = nil
        guard case .running(let end) = state else { return }
        let timer = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.ring() }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        alarm = timer
    }

    private func ring() {
        guard case .running(let end) = state else { return }
        // Woken early, for example because the clock was changed.
        if end.timeIntervalSinceNow > 0.2 { return schedule() }
        let finished = total
        set(.off)
        ended = end
        onFinish(finished, end)
    }
}
