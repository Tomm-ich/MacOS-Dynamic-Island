import Foundation

/// Numbers in the language of the app.
public enum HouseText {
    public static func number(_ value: Double, digits: Int = 0) -> String {
        value.formatted(.number.precision(.fractionLength(0...digits)).locale(Locale(identifier: tr("en", "nl"))))
    }
    public static func degrees(_ value: Double, digits: Int = 1) -> String { number(value, digits: digits) + "°" }
    public static func percent(_ value: Double) -> String { "\(Int(value.rounded()))%" }
}

extension HouseClimate.Mode {
    public var title: String {
        switch self {
        case .off: tr("Off", "Uit")
        case .heat: tr("Heat", "Verwarmen")
        case .cool: tr("Cool", "Koelen")
        case .heatCool: tr("Heat and Cool", "Beide")
        case .auto: tr("Auto", "Automatisch")
        case .dry: tr("Dry", "Drogen")
        case .fanOnly: tr("Fan", "Ventileren")
        }
    }
    var tint: EventColor {
        switch self {
        case .off: EventColor(red: 0.55, green: 0.55, blue: 0.55)
        case .heat: EventColor(red: 1, green: 0.52, blue: 0.1)
        case .cool, .fanOnly: EventColor(red: 0.2, green: 0.68, blue: 1)
        case .heatCool, .auto: EventColor(red: 0.25, green: 0.78, blue: 0.5)
        case .dry: EventColor(red: 0.3, green: 0.75, blue: 0.85)
        }
    }
}

extension HouseDevice {
    /// The line under its name.
    public var status: String {
        guard isReachable else { return tr("No Response", "Reageert niet") }
        if let reading { return reading.text }
        if let climate { return Self.status(climate) }
        if let lock {
            switch lock {
            case .locked: return tr("Locked", "Op slot")
            case .unlocked: return tr("Unlocked", "Van slot")
            case .locking: return tr("Locking…", "Gaat op slot…")
            case .unlocking: return tr("Unlocking…", "Gaat van slot…")
            case .jammed: return tr("Jammed", "Zit vast")
            case .unknown: return tr("Unknown", "Onbekend")
            }
        }
        if let opening {
            switch opening {
            case .opening: return tr("Opening…", "Gaat open…")
            case .closing: return tr("Closing…", "Gaat dicht…")
            case .closed: return tr("Closed", "Dicht")
            case .open:
                guard let level, level.role == .position, level.value < 99 else { return tr("Open", "Open") }
                return HouseText.percent(level.value) + tr(" Open", " open")
            }
        }
        let on = tr("On", "Aan"), off = tr("Off", "Uit")
        if let player {
            if power == false { return off }
            switch player.isPlaying {
            case true?: return player.title ?? tr("Playing", "Speelt")
            case false?: return tr("Paused", "Gepauzeerd")
            case nil: return on
            }
        }
        // Of a shortcut only its own words tell something.
        guard let power else { return "" }
        guard power else { return off }
        if kind == .vacuum { return tr("Cleaning", "Zuigt") }
        if kind == .valve { return tr("Open", "Open") }
        if let preset = fan?.preset { return preset.prefix(1).uppercased() + preset.dropFirst() }
        if let level, level.zeroIsOff { return HouseText.percent(level.value) }
        return on
    }

    private static func status(_ climate: HouseClimate) -> String {
        switch climate.mode {
        case .off, .dry, .fanOnly: return climate.mode.title
        case .heat, .cool, .heatCool, .auto:
            if climate.isBetween, let low = climate.low, let high = climate.high { return HouseText.number(low, digits: 1) + "–" + HouseText.degrees(high) }
            guard let target = climate.target else { return climate.mode.title }
            let to = HouseText.degrees(target)
            switch climate.action {
            case .heating: return tr("Heating to \(to)", "Naar \(to)")
            case .cooling: return tr("Cooling to \(to)", "Naar \(to)")
            default: return tr("Set to \(to)", "Op \(to)")
            }
        }
    }

    /// Its picture, which for some says how it is.
    public var symbol: String {
        switch kind {
        case .light: HousePictures.first(HousePictures.lamps, in: name) ?? "lightbulb.fill"
        case .shortcut: Self.symbol(named: name) ?? "square.2.layers.3d.fill"
        case .outlet: "powerplug.fill"
        case .switchButton: "lightswitch.on.fill"
        case .fan: "fan.fill"
        case .airPurifier: "air.purifier.fill"
        case .humidifier: "humidifier.fill"
        case .thermostat: "thermometer.medium"
        case .blind: (["curtain", "gordijn"].contains { name.lowercased().contains($0) && !name.lowercased().contains("rolgordijn") } ? "curtains" : "blinds.horizontal") + (isActive ? ".open" : ".closed")
        case .window: isActive ? "window.vertical.open" : "window.vertical.closed"
        case .door: isActive ? "door.left.hand.open" : "door.left.hand.closed"
        case .garage: isActive ? "door.garage.open" : "door.garage.closed"
        case .lock: isActive ? "lock.open.fill" : "lock.fill"
        case .valve: "spigot.fill"
        case .television: "tv.fill"
        case .speaker: "hifispeaker.fill"
        case .vacuum: "robotic.vacuum.fill"
        case .alarm: "shield.fill"
        case .sensor:
            switch reading?.kind {
            case .temperature: "thermometer.medium"
            case .humidity: "humidity.fill"
            case .light: "sun.max.fill"
            case .air: "aqi.medium"
            case .carbonDioxide: "carbon.dioxide.cloud.fill"
            case .gas: "carbon.monoxide.cloud.fill"
            case .motion: "figure.walk.motion"
            case .presence: "person.fill"
            case .contact: isActive ? "door.left.hand.open" : "door.left.hand.closed"
            case .smoke: "smoke.fill"
            case .leak: "drop.triangle.fill"
            case .alarm: "shield.fill"
            case .words, nil: "sensor.fill"
            }
        }
    }

    /// A picture that goes with a name, in English and in Dutch.
    static func symbol(named name: String) -> String? { HousePictures.first(HousePictures.things, in: name) ?? HousePictures.first(HousePictures.moments, in: name) }

    /// The colour of its circle while it is on.
    public var tint: EventColor {
        switch kind {
        case .light: return color.map(HouseShade.shown) ?? HouseShade.lamp
        case .outlet, .switchButton: return EventColor(red: 0.2, green: 0.78, blue: 0.35)
        case .fan, .airPurifier, .humidifier: return EventColor(red: 0.2, green: 0.72, blue: 0.9)
        case .thermostat:
            switch climate?.action {
            case .heating: return HouseClimate.Mode.heat.tint
            case .cooling: return HouseClimate.Mode.cool.tint
            default: return (climate?.mode ?? .off).tint
            }
        case .blind, .window: return EventColor(red: 0.25, green: 0.65, blue: 0.95)
        case .door, .garage, .lock: return EventColor(red: 0.1, green: 0.75, blue: 0.72)
        case .valve: return EventColor(red: 0.2, green: 0.55, blue: 1)
        case .television, .speaker: return EventColor(red: 0.45, green: 0.45, blue: 0.95)
        case .vacuum: return EventColor(red: 0.55, green: 0.45, blue: 0.95)
        case .shortcut: return symbol.hasPrefix("lamp") || symbol.hasPrefix("light") ? HouseShade.lamp : EventColor(red: 0.45, green: 0.45, blue: 0.95)
        case .alarm: return HouseShade.alarm
        case .sensor:
            switch reading?.kind {
            case .smoke, .gas, .leak, .alarm: return HouseShade.alarm
            default: return EventColor(red: 0.25, green: 0.65, blue: 0.95)
            }
        }
    }
}

extension HouseScene {
    public var symbol: String { HousePictures.first(HousePictures.moments, in: name) ?? "sparkles" }
}

extension HouseRoom {
    public var symbol: String { HousePictures.first(HousePictures.rooms, in: name) ?? "square.split.bottomrightquarter.fill" }
}

/// Which picture goes with which word.
enum HousePictures {
    /// The first that has a word in this name. Short words count only by themselves: "led" is not in "bled".
    static func first(_ pictures: [(String, [String])], in name: String) -> String? {
        let name = name.lowercased(), words = Set(name.split { !$0.isLetter && !$0.isNumber }.map(String.init))
        return pictures.first { $0.1.contains { $0.count < 4 ? words.contains($0) : name.contains($0) } }?.0
    }

    static let lamps: [(String, [String])] = [
        ("lamp.ceiling.fill", ["ceiling", "pendant", "plafond", "hanglamp", "eettafel"]),
        ("lamp.floor.fill", ["floor lamp", "standing", "staande", "vloerlamp", "leeslamp"]),
        ("lamp.desk.fill", ["desk", "bureau"]),
        ("lamp.table.fill", ["table lamp", "bedside", "nachtkast", "tafellamp", "bedlamp"]),
        ("light.recessed.fill", ["spot", "recessed", "inbouw"]),
        ("lightbulb.led.fill", ["strip", "led"]),
    ]
    static let things: [(String, [String])] = lamps + [
        ("fan.fill", ["ventilator", "fan", "afzuig"]),
        ("tv.fill", ["televisie", "television", "tv"]),
        ("thermometer.medium", ["thermostaat", "thermostat", "verwarming", "heating", "temperatuur", "temperature"]),
        ("curtains.closed", ["gordijn", "curtain"]),
        ("blinds.horizontal.closed", ["blind", "rolluik", "zonwering", "shade"]),
        ("door.garage.closed", ["garage"]),
        ("lock.fill", ["slot", "lock", "voordeur", "front door"]),
        ("powerplug.fill", ["stekker", "plug", "stopcontact", "outlet"]),
        ("lightbulb.fill", ["lamp", "light", "licht", "verlichting"]),
        ("power", ["alles uit", "all off", "everything off"]),
    ]
    static let moments: [(String, [String])] = [
        ("popcorn.fill", ["movie", "film", "cinema", "bioscoop"]),
        ("sunrise.fill", ["morning", "wake", "ochtend", "goedemorgen", "wakker"]),
        ("moon.stars.fill", ["night", "sleep", "nacht", "slaap", "welterusten"]),
        ("figure.walk.departure", ["leave", "leaving", "away", "ik ga weg", "vertrek", "afwezig"]),
        ("figure.walk.arrival", ["arrive", "i'm home", "i’m home", "aankomst", "thuiskomen", "ik ben thuis"]),
        ("fork.knife", ["dinner", "cooking", "eten", "diner", "koken"]),
        ("book.fill", ["reading", "lezen"]),
        ("party.popper.fill", ["party", "feest"]),
        ("sunset.fill", ["evening", "relax", "avond", "gezellig"]),
        ("power", ["off", "uit"]),
    ]
    static let rooms: [(String, [String])] = [
        ("sofa.fill", ["living", "lounge", "woonkamer", "zitkamer"]),
        ("refrigerator.fill", ["kitchen", "keuken"]),
        ("fork.knife", ["dining", "eetkamer"]),
        ("bed.double.fill", ["bedroom", "slaapkamer", "guest", "logeer"]),
        ("shower.fill", ["bathroom", "badkamer", "douche"]),
        ("toilet.fill", ["toilet", "wc"]),
        ("desktopcomputer", ["office", "study", "kantoor", "werkkamer", "studeer"]),
        ("tree.fill", ["garden", "patio", "balcony", "outside", "tuin", "balkon", "terras", "buiten"]),
        ("car.fill", ["garage", "driveway", "oprit"]),
        ("washer.fill", ["laundry", "wasruimte", "bijkeuken"]),
        ("door.left.hand.closed", ["hall", "entrance", "gang", "hal", "entree"]),
    ]
}

/// The light of a lamp as a colour on the screen.
public enum HouseShade {
    static let lamp = EventColor(red: 1, green: 0.72, blue: 0.1), alarm = EventColor(red: 1, green: 0.27, blue: 0.23)

    /// From warm to cold. The real colours look far too orange on a screen; these look like the light in a room does.
    private static let whites: [(kelvin: Double, color: EventColor)] = [
        (2000, EventColor(red: 1, green: 0.68, blue: 0.36)), (2700, EventColor(red: 1, green: 0.82, blue: 0.57)), (3500, EventColor(red: 1, green: 0.91, blue: 0.77)),
        (4500, EventColor(red: 1, green: 0.98, blue: 0.94)), (5500, EventColor(red: 0.92, green: 0.96, blue: 1)), (6500, EventColor(red: 0.8, green: 0.89, blue: 1)),
    ]

    public static func white(_ kelvin: Double) -> EventColor {
        guard let last = whites.last, kelvin < last.kelvin else { return whites[whites.count - 1].color }
        guard let next = whites.firstIndex(where: { $0.kelvin > kelvin }), next > 0 else { return whites[0].color }
        let a = whites[next - 1], b = whites[next], part = (kelvin - a.kelvin) / (b.kelvin - a.kelvin)
        func mix(_ x: Double, _ y: Double) -> Double { x + (y - x) * part }
        return EventColor(red: mix(a.color.red, b.color.red), green: mix(a.color.green, b.color.green), blue: mix(a.color.blue, b.color.blue))
    }

    /// - Parameters: the hue from 0 to 360, and the saturation from 0 to 100.
    public static func color(hue: Double, saturation: Double) -> EventColor {
        let wheel = (hue.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 60, amount = min(100, max(0, saturation)) / 100
        func part(_ shift: Double) -> Double {
            let k = (shift + wheel).truncatingRemainder(dividingBy: 6), bump = max(0, min(k, 4 - k, 1))
            return 1 - amount * bump
        }
        return EventColor(red: part(5), green: part(3), blue: part(1))
    }

    /// The light itself, for its slider.
    public static func light(_ color: HouseColor?) -> EventColor {
        guard let color else { return white(2700) }
        if color.isWhite || color.hue == nil { return white(color.kelvin ?? 2700) }
        return self.color(hue: color.hue ?? 0, saturation: color.saturation ?? 0)
    }

    /// For the circle on a white tile, where warm white itself would be gone.
    static func shown(_ color: HouseColor) -> EventColor {
        if color.isWhite || color.hue == nil {
            guard let kelvin = color.kelvin else { return lamp }
            if kelvin > 4600 { return EventColor(red: 0.42, green: 0.68, blue: 1) }
            return kelvin > 3400 ? EventColor(red: 1, green: 0.79, blue: 0.3) : lamp
        }
        let saturation = color.saturation ?? 0
        return saturation < 12 ? EventColor(red: 1, green: 0.79, blue: 0.3) : self.color(hue: color.hue ?? 0, saturation: max(saturation, 55))
    }
}
