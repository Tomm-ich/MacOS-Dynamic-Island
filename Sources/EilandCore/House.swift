import Foundation

/// What kind of accessory it is. Decides its picture, its colour and what you can do with it.
public enum HouseKind: String, CaseIterable, Sendable {
    case light, outlet, switchButton, fan, airPurifier, humidifier, thermostat, blind, window, door, garage, lock, valve
    case television, speaker, vacuum, sensor, alarm
    /// A shortcut of the user. Nobody knows what it does until it says so.
    case shortcut
}

/// Something with a value in between: how bright, how fast, how far open, how loud or how humid.
public struct HouseLevel: Equatable, Sendable {
    public enum Role: Sendable { case brightness, speed, position, volume, humidity }

    public var role: Role
    public var value: Double
    public var range: ClosedRange<Double>
    public var step: Double

    public init(_ role: Role, _ value: Double, range: ClosedRange<Double> = 0...100, step: Double = 1) {
        (self.role, self.value, self.range, self.step) = (role, value, range, step)
    }

    /// For a lamp or a fan nothing is the same as off.
    public var zeroIsOff: Bool { role == .brightness || role == .speed }

    /// The nearest value that the accessory knows. A fan may have only three speeds.
    public func snapped(_ raw: Double) -> Double {
        let inside = min(max(raw, range.lowerBound), range.upperBound)
        guard step > 0 else { return inside }
        let steps = ((inside - range.lowerBound) / step).rounded()
        return min(range.lowerBound + steps * step, range.upperBound)
    }

    /// From 0 at one end to 1 at the other, and back.
    public func share(of value: Double) -> Double {
        let length = range.upperBound - range.lowerBound
        return length > 0 ? min(1, max(0, (value - range.lowerBound) / length)) : 0
    }
    public func value(at share: Double) -> Double { range.lowerBound + min(1, max(0, share)) * (range.upperBound - range.lowerBound) }
}

public struct HouseColor: Equatable, Sendable {
    public var hasColor = false
    public var hasWhites = false
    /// From 0 to 360.
    public var hue: Double?
    /// From 0 to 100.
    public var saturation: Double?
    public var kelvin: Double?
    public var whites: ClosedRange<Double> = 2000...6500
    /// It shines white now, not in a colour.
    public var isWhite = false

    public init(hasColor: Bool = false, hasWhites: Bool = false, hue: Double? = nil, saturation: Double? = nil, kelvin: Double? = nil,
                whites: ClosedRange<Double> = 2000...6500, isWhite: Bool = false) {
        (self.hasColor, self.hasWhites, self.hue, self.saturation) = (hasColor, hasWhites, hue, saturation)
        (self.kelvin, self.whites, self.isWhite) = (kelvin, whites, isWhite)
    }
}

public struct HouseClimate: Equatable, Sendable {
    public enum Mode: String, CaseIterable, Sendable { case off, heat, cool, heatCool, auto, dry, fanOnly }
    public enum Action: Sendable { case heating, cooling, drying, fan, idle, off }

    public var current: Double?
    public var target: Double?
    /// Some thermostats keep the temperature between two of them.
    public var low: Double?
    public var high: Double?
    public var range: ClosedRange<Double> = 7...35
    public var step = 0.5
    public var mode = Mode.off
    public var modes: [Mode] = [.off, .heat]
    public var action: Action?

    public init(current: Double? = nil, target: Double? = nil, low: Double? = nil, high: Double? = nil, range: ClosedRange<Double> = 7...35,
                step: Double = 0.5, mode: Mode = .off, modes: [Mode] = [.off, .heat], action: Action? = nil) {
        (self.current, self.target, self.low, self.high) = (current, target, low, high)
        (self.range, self.step, self.mode, self.modes, self.action) = (range, step, mode, modes, action)
    }

    public var isBetween: Bool { target == nil && low != nil && high != nil }

    public func snapped(_ raw: Double) -> Double {
        let near = step > 0 ? (raw / step).rounded() * step : raw
        return min(max(near, range.lowerBound), range.upperBound)
    }
}

public enum HouseLock: Sendable { case locked, unlocked, locking, unlocking, jammed, unknown }

public enum HouseOpening: Sendable {
    case open, closed, opening, closing
    public var isMoving: Bool { self == .opening || self == .closing }
}

public struct HouseFan: Equatable, Sendable {
    public var swings: Bool?
    public var isReversed: Bool?
    public var presets: [String]
    public var preset: String?

    public init(swings: Bool? = nil, isReversed: Bool? = nil, presets: [String] = [], preset: String? = nil) {
        (self.swings, self.isReversed, self.presets, self.preset) = (swings, isReversed, presets, preset)
    }
}

public struct HousePlayer: Equatable, Sendable {
    public var isPlaying: Bool?
    public var title: String?
    public var artist: String?
    public var canSkip: Bool

    public init(isPlaying: Bool? = nil, title: String? = nil, artist: String? = nil, canSkip: Bool = false) {
        (self.isPlaying, self.title, self.artist, self.canSkip) = (isPlaying, title, artist, canSkip)
    }
}

/// What a sensor or a shortcut says.
public struct HouseReading: Equatable, Sendable {
    public enum Kind: Sendable {
        case temperature, humidity, light, air, carbonDioxide, gas, motion, presence, contact, smoke, leak, alarm
        /// The words of a shortcut.
        case words
    }

    public var kind: Kind
    public var text: String
    /// There is something to know right now: movement, an open door, smoke or water.
    public var isTriggered: Bool

    public init(_ kind: Kind, _ text: String, isTriggered: Bool = false) { (self.kind, self.text, self.isTriggered) = (kind, text, isTriggered) }
}

/// One accessory, wherever it comes from.
public struct HouseDevice: Equatable, Identifiable, Sendable {
    public let id: String
    public var name: String
    public var room: String?
    public var kind: HouseKind
    public var isReachable: Bool
    public var power: Bool?
    public var level: HouseLevel?
    public var color: HouseColor?
    public var climate: HouseClimate?
    public var lock: HouseLock?
    public var opening: HouseOpening?
    public var canStop: Bool
    public var fan: HouseFan?
    public var player: HousePlayer?
    public var reading: HouseReading?

    public init(id: String, name: String, room: String? = nil, kind: HouseKind, isReachable: Bool = true, power: Bool? = nil, level: HouseLevel? = nil,
                color: HouseColor? = nil, climate: HouseClimate? = nil, lock: HouseLock? = nil, opening: HouseOpening? = nil, canStop: Bool = false,
                fan: HouseFan? = nil, player: HousePlayer? = nil, reading: HouseReading? = nil) {
        (self.id, self.name, self.room, self.kind, self.isReachable) = (id, name, room, kind, isReachable)
        (self.power, self.level, self.color, self.climate, self.lock) = (power, level, color, climate, lock)
        (self.opening, self.canStop, self.fan, self.player, self.reading) = (opening, canStop, fan, player, reading)
    }
}

public struct HouseRoom: Equatable, Identifiable, Hashable, Sendable {
    public let id: String
    public var name: String
    public init(id: String, name: String) { (self.id, self.name) = (id, name) }
}

public struct HouseScene: Equatable, Identifiable, Hashable, Sendable {
    public let id: String
    public var name: String
    public init(id: String, name: String) { (self.id, self.name) = (id, name) }
}

/// Everything there is in a house at one moment.
public struct House: Equatable, Sendable {
    public var rooms: [HouseRoom]
    public var devices: [HouseDevice]
    public var scenes: [HouseScene]

    public init(rooms: [HouseRoom] = [], devices: [HouseDevice] = [], scenes: [HouseScene] = []) {
        (self.rooms, self.devices, self.scenes) = (rooms, devices, scenes)
    }
}

/// Something to do for an accessory.
public enum HouseOrder: Equatable, Sendable {
    case power(Bool)
    case level(Double)
    case color(hue: Double, saturation: Double)
    case kelvin(Double)
    case target(Double)
    case between(Double, Double)
    case mode(HouseClimate.Mode)
    case locked(Bool)
    case open(Bool)
    case stop
    case swings(Bool)
    case reversed(Bool)
    case preset(String)
    case playing(Bool)
    case next, previous

    /// Of two orders with the same slot only the last one counts.
    public var slot: String {
        switch self {
        case .power, .level, .open, .stop: "main"
        case .color, .kelvin: "color"
        case .target, .between: "target"
        case .mode: "mode"
        case .locked: "lock"
        case .swings: "swings"
        case .reversed: "reversed"
        case .preset: "preset"
        case .playing: "playing"
        case .next, .previous: "skip"
        }
    }

    /// Nothing about the accessory says afterwards that this was done.
    public var isPassing: Bool { self == .next || self == .previous || self == .stop }
}

extension HouseDevice {
    /// Whether its tile lights up.
    public var isActive: Bool {
        guard isReachable else { return false }
        if let reading { return reading.isTriggered }
        if let climate { return climate.mode != .off }
        if let lock { return lock == .unlocked || lock == .unlocking || lock == .jammed }
        if let opening { return opening != .closed }
        if let playing = player?.isPlaying { return playing }
        return power ?? false
    }

    /// What a slider shows. A lamp that is off is at nothing.
    public var shownLevel: Double {
        guard let level else { return 0 }
        return level.zeroIsOff && power == false ? level.range.lowerBound : level.value
    }

    public var isSensor: Bool { kind == .sensor || kind == .alarm }

    /// What a click on its picture does. nil: there is more to choose.
    public var toggle: HouseOrder? {
        guard isReachable else { return nil }
        if let lock {
            switch lock {
            case .locked, .locking: return .locked(false)
            case .unlocked, .unlocking: return .locked(true)
            case .jammed, .unknown: return nil
            }
        }
        if let opening { return .open(opening == .closed || opening == .closing) }
        if climate != nil { return nil }
        if let playing = player?.isPlaying, power != false { return .playing(!playing) }
        return power.map { .power(!$0) }
    }

    /// A door never opens by one stray click. Closing it is always fine.
    public func asksFirst(_ order: HouseOrder) -> Bool {
        switch order {
        case .locked(false): true
        case .open(true): kind == .garage || kind == .door
        case .level(let value): (kind == .garage || kind == .door) && value > shownLevel
        default: false
        }
    }

    /// Does the order right away, so that the tile answers at once.
    public mutating func apply(_ order: HouseOrder) {
        func wake() { if power != nil { power = true } }
        switch order {
        case .power(let on):
            power = on
            if on, let level, level.zeroIsOff, level.value <= level.range.lowerBound { self.level?.value = level.range.upperBound }
        case .level(let value):
            guard let level else { return }
            if level.zeroIsOff {
                if value <= level.range.lowerBound { power = false; return }
                wake()
                fan?.preset = nil
            }
            self.level?.value = value
            if level.role == .position, let opening, !opening.isMoving { self.opening = value <= level.range.lowerBound ? .closed : .open }
        case .color(let hue, let saturation):
            color?.hue = hue
            color?.saturation = saturation
            color?.isWhite = false
            wake()
        case .kelvin(let kelvin):
            color?.kelvin = kelvin
            color?.isWhite = true
            wake()
        case .target(let value): climate?.target = value
        case .between(let low, let high):
            climate?.low = low
            climate?.high = high
        case .mode(let mode):
            climate?.mode = mode
            climate?.action = nil
        case .locked(let locked): lock = locked ? .locking : .unlocking
        case .open(let open): opening = open ? .opening : .closing
        case .swings(let on): fan?.swings = on
        case .reversed(let on): fan?.isReversed = on
        case .preset(let preset):
            fan?.preset = preset
            wake()
        case .playing(let playing): player?.isPlaying = playing
        case .stop, .next, .previous: break
        }
    }

    /// The accessory says itself that it is as was asked.
    public func reflects(_ order: HouseOrder) -> Bool {
        func near(_ a: Double?, _ b: Double, _ room: Double) -> Bool { a.map { abs($0 - b) <= room } ?? false }
        switch order {
        case .power(let on): return power == on
        case .level(let value):
            guard let level else { return true }
            if level.zeroIsOff, value <= level.range.lowerBound { return power != true }
            if level.zeroIsOff, power == false { return false }
            return near(level.value, value, max(1.5, level.step / 2))
        case .color(let hue, let saturation):
            guard let color, !color.isWhite, let now = color.hue else { return false }
            let apart = abs(now - hue).truncatingRemainder(dividingBy: 360)
            return min(apart, 360 - apart) <= 5 && near(color.saturation, saturation, 5)
        case .kelvin(let kelvin): return color?.isWhite == true && near(color?.kelvin, kelvin, 80)
        case .target(let value): return near(climate?.target, value, 0.05)
        case .between(let low, let high): return near(climate?.low, low, 0.05) && near(climate?.high, high, 0.05)
        case .mode(let mode): return climate?.mode == mode
        case .locked(let locked): return locked ? lock == .locked || lock == .locking : lock == .unlocked || lock == .unlocking
        case .open(let open): return open ? opening == .open || opening == .opening : opening == .closed || opening == .closing
        case .swings(let on): return fan?.swings == on
        case .reversed(let on): return fan?.isReversed == on
        case .preset(let preset): return fan?.preset == preset
        case .playing(let playing): return player?.isPlaying == playing
        case .stop, .next, .previous: return true
        }
    }
}

extension House {
    /// "Kitchen Spots" is simply "Spots" in the kitchen.
    public static func short(_ name: String, in room: String?) -> String {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard let room = room?.trimmingCharacters(in: .whitespaces), !room.isEmpty,
              let match = name.range(of: room, options: [.caseInsensitive, .anchored, .diacriticInsensitive]) else { return name }
        let rest = name[match.upperBound...]
        // Only at the end of a word: "Hall" has nothing to do with "Halloween".
        guard let next = rest.first, " -:".contains(next) else { return name }
        let short = rest.trimmingCharacters(in: CharacterSet(charactersIn: " -:"))
        return short.isEmpty ? name : short.prefix(1).uppercased() + short.dropFirst()
    }

    /// Lamps first, sensors last, and by name after that.
    public static func inOrder(_ a: HouseDevice, _ b: HouseDevice) -> Bool {
        func rank(_ kind: HouseKind) -> Int {
            switch kind {
            case .light: 0
            case .fan, .airPurifier, .humidifier: 1
            case .thermostat: 2
            case .blind, .window: 3
            case .lock, .door, .garage: 4
            case .television, .speaker: 5
            case .outlet, .switchButton, .valve, .vacuum, .shortcut: 6
            case .alarm: 7
            case .sensor: 8
            }
        }
        if rank(a.kind) != rank(b.kind) { return rank(a.kind) < rank(b.kind) }
        let order = a.name.localizedStandardCompare(b.name)
        return order == .orderedSame ? a.id < b.id : order == .orderedAscending
    }
}

extension HouseDevice {
    /// There is more to it than on and off, so it gets a page of its own.
    public var hasControls: Bool {
        guard isReachable, !isSensor, kind != .shortcut else { return false }
        if lock != nil { return false }
        if opening != nil { return slides || canStop }
        if level != nil || color != nil || climate != nil { return true }
        if let fan, fan.swings != nil || fan.isReversed != nil || !fan.presets.isEmpty { return true }
        return player?.isPlaying != nil || player?.canSkip == true
    }

    /// A slider for a door would open it by a stray drag.
    public var slides: Bool { isReachable && level != nil && kind != .garage && kind != .door }
}
