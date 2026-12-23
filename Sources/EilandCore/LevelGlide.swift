import Foundation

/// How the bar for volume and brightness moves: as one thing with a speed of its own, and not from step to step. Whatever
/// is asked on the way, it goes on from where it is and as fast as it goes. Everything is a part of the whole bar, per second.
public struct LevelGlide: Equatable, Sendable {
    public private(set) var place: Double
    public private(set) var speed = 0.0
    /// Where it comes to rest.
    public private(set) var goal: Double
    /// How fast a held key pulls it along, below zero on the way down. Zero when nobody holds one.
    public private(set) var pull = 0.0
    /// How far the end of the bar gives way to whoever presses on: above zero at the top, below zero at the bottom.
    public private(set) var give = 0.0
    private var giveSpeed = 0.0, pushed = 0.0, side = 1.0
    private var stiffness = LevelGlide.step
    /// For whoever asked macOS for less motion: short, and nothing gives way.
    public var isCalm = false

    /// How stiff the springs are. None of them swings, so nothing ever goes past its place and back.
    static let step = 22.0, landing = 36.0, calm = 60.0, end = 17.0
    /// How soon a held key has it up to speed.
    static let pickup = 28.0
    /// How far the end would give way if someone went on pushing, and for how long a press pushes.
    static let most = 0.055, push = 0.08

    public init(at place: Double = 0) { (self.place, goal) = (place, place) }

    public var isResting: Bool { pull == 0 && place == goal && speed == 0 && give == 0 && giveSpeed == 0 && pushed == 0 }

    /// One step further, or anywhere else.
    public mutating func go(to new: Double) {
        (goal, pull, stiffness) = (min(1, max(0, new)), 0, isCalm ? Self.calm : Self.step)
    }

    /// From now on at an even speed, for as long as the key is down.
    public mutating func hold(_ speed: Double) { pull = speed }

    /// The key is up. It slows down to the next whole step, never back: that would look like a mistake.
    public mutating func letGo(steps: Double) {
        guard pull != 0 else { return }
        let slows = isCalm ? Self.calm : Self.landing, ahead = (place + speed / slows) * steps
        let whole = pull > 0 ? (ahead - 0.001).rounded(.up) : (ahead + 0.001).rounded(.down)
        (goal, pull, stiffness) = (min(1, max(0, whole / steps)), 0, slows)
    }

    /// Someone presses on at the end. It gives way a little, once. Not before the bar itself is there.
    public mutating func press(up: Bool) {
        guard !isCalm, abs(place - (up ? 1 : 0)) < 0.02 else { return }
        (side, pushed) = (up ? 1 : -1, Self.push)
    }

    /// How it is so much later. Exact, however long that is, so a late frame does no harm.
    public mutating func advance(by time: Double) {
        guard time > 0 else { return }
        if pull != 0 {
            let ease = exp(-time * Self.pickup), behind = speed - pull
            place += pull * time + behind * (1 - ease) / Self.pickup
            speed = pull + behind * ease
        } else {
            Self.settle(&place, &speed, to: goal, stiffness, time)
        }
        if place >= 1 && speed > 0 || place <= 0 && speed < 0 {
            // It arrives with some speed left, and the end takes that over.
            if pull != 0 { goal = pull > 0 ? 1 : 0; if !isCalm { giveSpeed = speed } }
            (place, speed, pull) = (min(1, max(0, place)), 0, 0)
        }
        let pushes = min(time, pushed)
        if pushes > 0 { Self.settle(&give, &giveSpeed, to: side * Self.most, Self.end, pushes) }
        pushed -= pushes
        if time > pushes { Self.settle(&give, &giveSpeed, to: 0, Self.end, time - pushes) }
        // Closer than anyone can see.
        if pull == 0, abs(place - goal) < 0.0004, abs(speed) < 0.01 { (place, speed) = (goal, 0) }
        if pushed == 0, abs(give) < 0.0004, abs(giveSpeed) < 0.01 { (give, giveSpeed) = (0, 0) }
    }

    /// A spring that is damped just enough not to swing.
    private static func settle(_ place: inout Double, _ speed: inout Double, to goal: Double, _ stiffness: Double, _ time: Double) {
        let away = place - goal, push = speed + stiffness * away, ease = exp(-stiffness * time)
        place = goal + (away + push * time) * ease
        speed = (speed - stiffness * push * time) * ease
    }
}
