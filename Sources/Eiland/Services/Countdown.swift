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
    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored var onFinish: (TimeInterval) -> Void = { _ in }
    @ObservationIgnored private var alarm: Timer?
    @ObservationIgnored private var wakeObserver: NSObjectProtocol?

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
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.schedule() } }

        let defaults = UserDefaults.standard
        total = defaults.double(forKey: "timerTotal")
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
                // It ended while the app was closed. Better late than never, unless it is really old news.
                if end.timeIntervalSinceNow > -3600 { onFinish(total) }
            }
        }
    }

    func start(_ seconds: TimeInterval) {
        total = seconds
        set(.running(end: Date().addingTimeInterval(seconds)))
    }

    func togglePause() {
        switch state {
        case .off: break
        case .running(let end): set(.paused(remaining: max(0, end.timeIntervalSinceNow)))
        case .paused(let remaining): set(.running(end: Date().addingTimeInterval(remaining)))
        }
    }

    func addMinute() {
        total += 60
        switch state {
        case .off: break
        case .running(let end): set(.running(end: end.addingTimeInterval(60)))
        case .paused(let remaining): set(.paused(remaining: remaining + 60))
        }
    }

    func cancel() { set(.off) }

    private func set(_ new: State) {
        last = remaining(at: Date())
        state = new
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: "timerEnd")
        defaults.removeObject(forKey: "timerPaused")
        switch new {
        case .off: break
        case .running(let end): defaults.set(end, forKey: "timerEnd")
        case .paused(let remaining): defaults.set(remaining, forKey: "timerPaused")
        }
        defaults.set(total, forKey: "timerTotal")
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
        onFinish(finished)
    }
}
