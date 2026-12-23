import AppKit
import EilandCore
import Observation

/// Moves the bar for volume and brightness at every frame of the screen. While a key is held, the sound or the screen
/// goes along with it, so that these glide too.
@MainActor @Observable
final class LevelMotion {
    private(set) var glide = LevelGlide()
    /// How many of the three waves beside the speaker show. Apart, because it hardly ever changes.
    private(set) var waves = 0
    /// Sets the sound or the screen. Nil when that is where it should be.
    @ObservationIgnored private var follow: ((Double) -> Bool)?
    @ObservationIgnored private var written = 0.0
    @ObservationIgnored private var sinceWritten = 0.0
    @ObservationIgnored private var pause = 0.0
    @ObservationIgnored private var stop: (@MainActor () -> Void)?
    /// A held key brought it to the end.
    @ObservationIgnored var onEnd: () -> Void = {}

    var isFollowed: Bool { follow != nil }
    /// The bar went away only just now, or is still on its way out.
    @ObservationIgnored private(set) var comesBack = false
    @ObservationIgnored private var touched = 0.0

    /// The screen the island is on.
    @ObservationIgnored var screen: () -> NSScreen? = { NSScreen.main }
    @ObservationIgnored var isCalm: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// Calls back at every frame with the time since the last one, until what it returns is called. Replaceable, for a test.
    @ObservationIgnored var everyFrame: @MainActor (NSScreen?, @escaping @MainActor (Double) -> Void) -> @MainActor () -> Void = { screen, onFrame in
        let clock = FrameClock(screen, onFrame)
        return { clock.stop() }
    }

    /// No faster than sixty times a second, and slower for a device that needs its time.
    static let pace = 1.0 / 60
    /// A clock that is silent for this long belongs to a screen that is gone or asleep, and may never tick again.
    static let patience = 0.5
    @ObservationIgnored private var ticked = 0.0
    private var isStuck: Bool { stop != nil && CACurrentMediaTime() - ticked > Self.patience }

    /// A key was pressed. It goes on from where the bar is, or from where the level was when the bar is not there yet.
    func go(to level: Double, from start: Double?) {
        if let start {
            glide = LevelGlide(at: start)
            comesBack = CACurrentMediaTime() - touched < IslandAlert.levelSeconds + 0.35
        }
        touched = CACurrentMediaTime()
        glide.isCalm = isCalm()
        glide.go(to: level)
        run()
    }

    /// At the end there is nowhere to go, but whoever presses gets an answer.
    func press(up: Bool) {
        glide.isCalm = isCalm()
        glide.press(up: up)
        run()
    }

    /// - Parameter follow: false when the device did not take it. Then it stays where it was.
    func hold(_ speed: Double, follow: @escaping (Double) -> Bool) {
        (written, sinceWritten, pause) = (glide.goal, 0, Self.pace)
        self.follow = follow
        glide.hold(speed)
        run()
    }

    /// - Returns: the level where it comes to rest.
    func letGo(steps: Double) -> Double {
        glide.letGo(steps: steps)
        touched = CACurrentMediaTime()
        run()
        return glide.goal
    }

    /// Something else comes. What is still on its way goes there at once.
    /// - Returns: where that is, or nil when nothing was on its way.
    @discardableResult
    func finish() -> Double? {
        guard let follow else { return nil }
        self.follow = nil
        // Not let go yet, so where it is now.
        if glide.pull != 0 { glide.go(to: written) }
        // That was some time ago. The sound may be a lot softer by now, and must not jump back to that.
        if isStuck { return nil }
        if written != glide.goal { _ = follow(glide.goal) }
        return glide.goal
    }

    private func run() {
        if isStuck { stop?(); stop = nil }
        if stop == nil, !glide.isResting {
            ticked = CACurrentMediaTime()
            stop = everyFrame(screen()) { [weak self] in self?.frame($0) }
        }
        count()
    }

    private func frame(_ time: Double) {
        let held = glide.pull != 0
        var next = glide
        // The Mac was busy. A held key must not leap ahead because of that.
        next.advance(by: min(time, 0.1))
        glide = next
        count()
        sinceWritten += time
        write()
        if held, next.pull == 0 { onEnd() }
        if next.isResting { stop?(); stop = nil }
        ticked = CACurrentMediaTime()
    }

    private func count() {
        let now = Int((glide.place * 3).rounded(.up))
        if now != waves { waves = now }
    }

    private func write() {
        guard let follow else { return }
        let arrived = glide.pull == 0 && glide.place == glide.goal, level = arrived ? glide.goal : glide.place
        guard arrived || sinceWritten >= pause - 0.001 else { return }
        // Never back: the bar starts a little behind the sound, which took its first step at once.
        let ahead = glide.pull != 0 ? (level - written) * glide.pull > 0 : level != written
        if ahead {
            let start = CACurrentMediaTime()
            guard follow(level) else { self.follow = nil; return glide.go(to: written) }
            (written, sinceWritten, pause) = (level, 0, max(Self.pace, (CACurrentMediaTime() - start) * 5))
        }
        if arrived { self.follow = nil }
    }
}

/// The frames of a screen. Without a screen, for example with the lid closed, a timer does the same.
@MainActor
private final class FrameClock: NSObject {
    private let onFrame: @MainActor (Double) -> Void
    private var link: CADisplayLink?
    private var timer: Timer?
    private var last = CACurrentMediaTime()

    init(_ screen: NSScreen?, _ onFrame: @escaping @MainActor (Double) -> Void) {
        self.onFrame = onFrame
        super.init()
        link = screen?.displayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
        guard link == nil else { return }
        let timer = Timer(timeInterval: LevelMotion.pace, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    @objc private func tick() {
        // For the moment at which the picture will be there.
        let now = link?.targetTimestamp ?? CACurrentMediaTime(), time = now - last
        guard time > 0 else { return }
        last = now
        onFrame(time)
    }

    func stop() {
        link?.invalidate()
        timer?.invalidate()
    }
}
