import Foundation

/// One thing as Home Assistant knows it.
public struct HomeEntity: Equatable, Sendable {
    public var id: String
    public var state: String
    public var attributes: [String: JSONValue]

    public init(_ id: String, _ state: String, _ attributes: [String: JSONValue] = [:]) { (self.id, self.state, self.attributes) = (id, state, attributes) }

    public var domain: String { String(id.prefix { $0 != "." }) }
    public var name: String { attributes["friendly_name"]?.string ?? id }
    public var isReachable: Bool { state != "unavailable" }
    var features: Int { attributes["supported_features"]?.int ?? 0 }
    var sort: String? { attributes["device_class"]?.string }
    func number(_ key: String) -> Double? { attributes[key]?.number }

    /// A message with only what is different now.
    public mutating func change(_ difference: JSONValue) {
        if let new = difference["+"] {
            if let state = new["s"]?.string { self.state = state }
            // Empty is news too: a lamp that is off has no brightness any more.
            for (key, value) in new["a"]?.object ?? [:] { attributes[key] = value }
        }
        for key in difference["-"]?["a"]?.strings ?? [] { attributes[key] = nil }
    }
}

public struct HomeCall: Equatable, Sendable {
    public var domain: String
    public var service: String
    public var data: [String: JSONValue]
    public init(_ domain: String, _ service: String, _ data: [String: JSONValue] = [:]) { (self.domain, self.service, self.data) = (domain, service, data) }
}

/// Everything Home Assistant told, and what kind of house that makes.
public struct HomeAssistant: Sendable {
    /// Where someone put it in Home Assistant.
    public struct Place: Equatable, Sendable {
        public var area: String?
        public var device: String?
        /// Hidden, or only there to set something up.
        public var isHidden: Bool
        public init(area: String? = nil, device: String? = nil, isHidden: Bool = false) { (self.area, self.device, self.isHidden) = (area, device, isHidden) }
    }

    public var rooms: [HouseRoom] = []
    public var roomOfDevice: [String: String] = [:]
    public var places: [String: Place] = [:]
    public var entities: [String: HomeEntity] = [:]

    public init() {}

    static let kinds: Set<String> = ["light", "switch", "input_boolean", "fan", "climate", "cover", "lock", "media_player", "vacuum", "humidifier", "valve",
                                     "sensor", "binary_sensor", "alarm_control_panel", "scene", "script"]

    // MARK: What it tells

    /// The rooms, the devices and what is in them. Each is an answer of its own.
    public mutating func read(areas: JSONValue, devices: JSONValue, entries: JSONValue) {
        rooms = (areas.array ?? []).compactMap { area in
            guard let id = area["area_id"]?.string, let name = area["name"]?.string else { return nil }
            return HouseRoom(id: id, name: name)
        }
        roomOfDevice = [:]
        for device in devices.array ?? [] {
            if let id = device["id"]?.string, let area = device["area_id"]?.string { roomOfDevice[id] = area }
        }
        places = [:]
        for entry in entries["entities"]?.array ?? [] {
            guard let id = entry["ei"]?.string else { continue }
            let isHidden = entry["hb"]?.bool == true || entry["ec"] != nil
            places[id] = Place(area: entry["ai"]?.string, device: entry["di"]?.string, isHidden: isHidden)
        }
    }

    /// "a" is new, "c" has changed and "r" is gone. True when it matters to the house.
    public mutating func hear(_ event: JSONValue) -> Bool {
        var matters = false
        func note(_ id: String) { if Self.kinds.contains(String(id.prefix { $0 != "." })) { matters = true } }
        for (id, new) in event["a"]?.object ?? [:] {
            entities[id] = HomeEntity(id, new["s"]?.string ?? "unknown", new["a"]?.object ?? [:])
            note(id)
        }
        for (id, difference) in event["c"]?.object ?? [:] {
            entities[id]?.change(difference)
            note(id)
        }
        for id in event["r"]?.strings ?? [] {
            entities[id] = nil
            note(id)
        }
        return matters
    }

    static let elsewhere = "eiland.elsewhere"

    public var house: House {
        let names = Dictionary(rooms.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        var house = House(rooms: rooms)
        for entity in entities.values {
            let place = places[entity.id]
            if place?.isHidden == true { continue }
            if entity.domain == "scene" || entity.domain == "script" {
                if entity.isReachable { house.scenes.append(HouseScene(id: entity.id, name: entity.name)) }
                continue
            }
            let area = place?.area ?? place?.device.flatMap { roomOfDevice[$0] }
            let known = area.flatMap { names[$0] }
            if let device = Self.device(entity, room: known == nil ? Self.elsewhere : area, called: known) { house.devices.append(device) }
        }
        if house.devices.contains(where: { $0.room == Self.elsewhere }) {
            house.rooms.append(HouseRoom(id: Self.elsewhere, name: rooms.isEmpty ? tr("Accessories", "Accessoires") : tr("Other", "Overige")))
        }
        house.devices.sort(by: House.inOrder)
        house.scenes.sort { ($0.name, $0.id) < ($1.name, $1.id) }
        return house
    }

    // MARK: From Home Assistant to the island

    static func device(_ entity: HomeEntity, room: String?, called: String?) -> HouseDevice? {
        guard let kind = kind(of: entity) else { return nil }
        let features = entity.features, isOn = entity.state == "on"
        var device = HouseDevice(id: entity.id, name: House.short(entity.name, in: called), room: room, kind: kind, isReachable: entity.isReachable)
        switch entity.domain {
        case "light":
            device.power = isOn
            light(entity, &device)
        case "switch", "input_boolean": device.power = isOn
        case "fan":
            device.power = isOn
            if features & 1 != 0 { device.level = HouseLevel(.speed, entity.number("percentage") ?? 0, step: max(entity.number("percentage_step") ?? 1, 0.1)) }
            var fan = HouseFan()
            if features & 2 != 0 { fan.swings = entity.attributes["oscillating"]?.bool ?? false }
            if features & 4 != 0 { fan.isReversed = entity.attributes["direction"]?.string == "reverse" }
            if features & 8 != 0 { (fan.presets, fan.preset) = (entity.attributes["preset_modes"]?.strings ?? [], entity.attributes["preset_mode"]?.string) }
            device.fan = fan
        case "climate": device.climate = climate(entity)
        case "cover":
            device.canStop = features & 8 != 0
            if features & 4 != 0, let position = entity.number("current_position") { device.level = HouseLevel(.position, position) }
            device.opening = switch entity.state {
            case "opening": .opening
            case "closing": .closing
            case "closed": .closed
            default: .open
            }
        case "lock":
            device.lock = switch entity.state {
            case "locked": .locked
            case "unlocked", "open", "opening": .unlocked
            case "locking": .locking
            case "unlocking": .unlocking
            case "jammed": .jammed
            default: .unknown
            }
        case "media_player": player(entity, &device)
        case "vacuum": device.power = entity.state == "cleaning"
        case "humidifier":
            device.power = isOn
            let low = entity.number("min_humidity") ?? 0, high = entity.number("max_humidity") ?? 100
            device.level = HouseLevel(.humidity, entity.number("humidity") ?? 50, range: low...max(low + 1, high))
        case "valve": device.power = entity.state == "open" || entity.state == "opening"
        default:
            guard let reading = reading(entity) else { return nil }
            device.reading = reading
        }
        return device
    }

    private static func kind(of entity: HomeEntity) -> HouseKind? {
        switch entity.domain {
        case "light": .light
        case "switch": entity.sort == "outlet" ? .outlet : .switchButton
        case "input_boolean": .switchButton
        case "fan": .fan
        case "climate": .thermostat
        case "lock": .lock
        case "vacuum": .vacuum
        case "humidifier": .humidifier
        case "valve": .valve
        case "media_player": ["tv", "receiver"].contains(entity.sort) ? .television : .speaker
        case "cover":
            switch entity.sort {
            case "garage", "gate": .garage
            case "door": .door
            case "window": .window
            default: .blind
            }
        case "alarm_control_panel": .alarm
        case "sensor", "binary_sensor": .sensor
        default: nil
        }
    }

    private static func light(_ entity: HomeEntity, _ device: inout HouseDevice) {
        let modes = Set(entity.attributes["supported_color_modes"]?.strings ?? [])
        if !modes.subtracting(["onoff", "unknown"]).isEmpty {
            let brightness = entity.number("brightness") ?? 0
            // The faintest light is still light.
            device.level = HouseLevel(.brightness, brightness <= 0 ? 0 : max(1, (brightness / 255 * 100).rounded()))
        }
        let hasColor = !modes.isDisjoint(with: ["hs", "xy", "rgb", "rgbw", "rgbww"]), hasWhites = modes.contains("color_temp")
        guard hasColor || hasWhites else { return }
        var color = HouseColor(hasColor: hasColor, hasWhites: hasWhites)
        if let pair = entity.attributes["hs_color"]?.array?.compactMap(\.number), pair.count == 2 { (color.hue, color.saturation) = (pair[0], pair[1]) }
        color.kelvin = entity.number("color_temp_kelvin")
        let warmest = entity.number("min_color_temp_kelvin") ?? 2000
        color.whites = warmest...max(entity.number("max_color_temp_kelvin") ?? 6500, warmest + 1)
        color.isWhite = entity.attributes["color_mode"]?.string == "color_temp" || !hasColor
        device.color = color
    }

    private static func player(_ entity: HomeEntity, _ device: inout HouseDevice) {
        let features = entity.features, isAsleep = ["off", "standby", "unknown", "unavailable"].contains(entity.state)
        if features & (128 | 256) != 0 { device.power = !isAsleep }
        if features & 4 != 0 { device.level = HouseLevel(.volume, ((entity.number("volume_level") ?? 0) * 100).rounded()) }
        var player = HousePlayer()
        if features & (1 | 4096 | 16384) != 0, !isAsleep { player.isPlaying = entity.state == "playing" || entity.state == "buffering" }
        player.title = entity.attributes["media_title"]?.string
        player.artist = entity.attributes["media_artist"]?.string ?? entity.attributes["app_name"]?.string
        player.canSkip = features & 32 != 0 && !isAsleep
        device.player = player
    }

    private static let modes: [(String, HouseClimate.Mode)] = [("off", .off), ("heat", .heat), ("cool", .cool), ("heat_cool", .heatCool), ("auto", .auto),
                                                               ("dry", .dry), ("fan_only", .fanOnly)]

    private static func climate(_ entity: HomeEntity) -> HouseClimate {
        func mode(_ name: String) -> HouseClimate.Mode? { modes.first { $0.0 == name }?.1 }
        var climate = HouseClimate()
        climate.current = entity.number("current_temperature")
        let coldest = entity.number("min_temp") ?? 7
        climate.range = coldest...max(entity.number("max_temp") ?? 35, coldest + 1)
        climate.step = max(entity.number("target_temp_step") ?? 0.5, 0.1)
        climate.mode = mode(entity.state) ?? .off
        climate.modes = (entity.attributes["hvac_modes"]?.strings ?? []).compactMap(mode)
        if climate.modes.isEmpty { climate.modes = [climate.mode] }
        climate.target = entity.number("temperature")
        if climate.target == nil { (climate.low, climate.high) = (entity.number("target_temp_low"), entity.number("target_temp_high")) }
        climate.action = switch entity.attributes["hvac_action"]?.string {
        case "heating", "preheating", "defrosting": .heating
        case "cooling": .cooling
        case "drying": .drying
        case "fan": .fan
        case "idle": .idle
        case "off": .off
        default: nil
        }
        return climate
    }

    private static func reading(_ entity: HomeEntity) -> HouseReading? {
        if entity.domain == "alarm_control_panel" { return HouseReading(.alarm, alarm(entity.state), isTriggered: entity.state == "triggered") }
        guard entity.domain == "sensor" else {
            let isOn = entity.state == "on"
            func either(_ kind: HouseReading.Kind, _ yes: String, _ no: String) -> HouseReading { HouseReading(kind, isOn ? yes : no, isTriggered: isOn) }
            switch entity.sort {
            case "motion", "moving": return either(.motion, tr("Motion", "Beweging"), tr("No motion", "Geen beweging"))
            case "occupancy", "presence": return either(.presence, tr("Someone there", "Aanwezig"), tr("Nobody", "Niemand"))
            case "door", "window", "garage_door", "opening": return either(.contact, tr("Open", "Open"), tr("Closed", "Dicht"))
            case "smoke": return either(.smoke, tr("Smoke!", "Rook!"), tr("No smoke", "Geen rook"))
            case "carbon_monoxide", "gas": return either(.gas, tr("Gas!", "Gas!"), tr("Safe", "Veilig"))
            case "moisture": return either(.leak, tr("Leak!", "Lek!"), tr("Dry", "Droog"))
            default: return nil
            }
        }
        let unit = entity.attributes["unit_of_measurement"]?.string ?? ""
        let number = Double(entity.state).flatMap { $0.isFinite ? $0 : nil }
        func measure(_ kind: HouseReading.Kind, _ text: (Double) -> String) -> HouseReading { HouseReading(kind, number.map(text) ?? "–") }
        switch entity.sort {
        case "temperature": return measure(.temperature) { HouseText.degrees($0) }
        case "humidity": return measure(.humidity) { HouseText.percent($0) }
        case "illuminance": return measure(.light) { HouseText.number($0) + " " + unit }
        case "carbon_dioxide": return measure(.carbonDioxide) { HouseText.number($0) + " " + unit }
        case "pm25", "pm10", "aqi", "volatile_organic_compounds": return measure(.air) { HouseText.number($0) + " " + unit }
        default: return nil
        }
    }

    private static func alarm(_ state: String) -> String {
        switch state {
        case "disarmed": tr("Off", "Uit")
        case "armed_home": tr("On, at home", "Aan, thuis")
        case "armed_away": tr("On, away", "Aan, afwezig")
        case "armed_night": tr("On, night", "Aan, nacht")
        case "armed_vacation": tr("On, vacation", "Aan, vakantie")
        case "armed_custom_bypass": tr("On", "Aan")
        case "arming", "pending": tr("Turning on…", "Gaat aan…")
        case "disarming": tr("Turning off…", "Gaat uit…")
        case "triggered": tr("Alarm!", "Alarm!")
        default: tr("Unknown", "Onbekend")
        }
    }

    // MARK: From the island to Home Assistant

    /// nil when this accessory cannot do that.
    public static func call(_ order: HouseOrder, for entity: HomeEntity) -> HomeCall? {
        let domain = entity.domain
        switch order {
        case .power(let on):
            switch domain {
            case "vacuum": return HomeCall(domain, on ? "start" : "return_to_base")
            case "valve": return HomeCall(domain, on ? "open_valve" : "close_valve")
            default: return HomeCall(domain, on ? "turn_on" : "turn_off")
            }
        case .level(let raw):
            let value = raw.rounded()
            switch domain {
            case "light": return raw <= 0 ? HomeCall(domain, "turn_off") : HomeCall(domain, "turn_on", ["brightness_pct": .number(max(1, value))])
            case "fan": return raw <= 0 ? HomeCall(domain, "turn_off") : HomeCall(domain, "set_percentage", ["percentage": .number(max(1, value))])
            case "cover": return HomeCall(domain, "set_cover_position", ["position": .number(value)])
            case "media_player": return HomeCall(domain, "volume_set", ["volume_level": .number(value / 100)])
            case "humidifier": return HomeCall(domain, "set_humidity", ["humidity": .number(value)])
            default: return nil
            }
        case .color(let hue, let saturation): return HomeCall("light", "turn_on", ["hs_color": [.number(hue.rounded()), .number(saturation.rounded())]])
        case .kelvin(let kelvin): return HomeCall("light", "turn_on", ["color_temp_kelvin": .number(kelvin.rounded())])
        case .target(let value): return HomeCall("climate", "set_temperature", ["temperature": .number(value)])
        case .between(let low, let high): return HomeCall("climate", "set_temperature", ["target_temp_low": .number(low), "target_temp_high": .number(high)])
        case .mode(let mode): return HomeCall("climate", "set_hvac_mode", ["hvac_mode": .string(modes.first { $0.1 == mode }?.0 ?? "off")])
        case .locked(let locked): return needsCode(entity) ? nil : HomeCall("lock", locked ? "lock" : "unlock")
        case .open(let open): return HomeCall("cover", open ? "open_cover" : "close_cover")
        case .stop: return HomeCall("cover", "stop_cover")
        case .swings(let on): return HomeCall("fan", "oscillate", ["oscillating": .bool(on)])
        case .reversed(let on): return HomeCall("fan", "set_direction", ["direction": .string(on ? "reverse" : "forward")])
        case .preset(let preset): return HomeCall("fan", "set_preset_mode", ["preset_mode": .string(preset)])
        // A radio often knows no pause, only stop.
        case .playing(let playing): return HomeCall("media_player", playing ? "media_play" : entity.features & 1 != 0 ? "media_pause" : "media_stop")
        case .next: return HomeCall("media_player", "media_next_track")
        case .previous: return HomeCall("media_player", "media_previous_track")
        }
    }

    /// The code of a lock belongs in Home Assistant, not here.
    public static func needsCode(_ entity: HomeEntity) -> Bool { entity.domain == "lock" && entity.attributes["code_format"]?.string != nil }
}
