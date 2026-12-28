import EilandCore
import Foundation

/// A made-up house, to look around in without anything connected.
@MainActor
final class DemoHouse: HouseSource {
    var onHouse: (House) -> Void = { _ in }
    var onState: (HouseState) -> Void = { _ in }
    private(set) var house = DemoHouse.made
    private var moving: [String: Task<Void, Never>] = [:]
    /// How long an accessory takes to answer, and a blind to go one step.
    var pace = (answer: 0.12, step: 0.15)

    func start() {
        onHouse(house)
        onState(.ready)
    }

    func stop() {
        moving.values.forEach { $0.cancel() }
        moving = [:]
    }

    func send(_ order: HouseOrder, to id: String) async throws {
        try? await Task.sleep(for: .seconds(pace.answer))
        guard let place = house.devices.firstIndex(where: { $0.id == id }) else { return }
        guard house.devices[place].isReachable else { throw HouseError(text: tr("\(house.devices[place].name) does not respond.", "\(house.devices[place].name) reageert niet.")) }
        switch order {
        case .open(let open): return move(id, to: open ? 100 : 0)
        case .level(let value) where house.devices[place].opening != nil: return move(id, to: value)
        case .stop:
            moving[id]?.cancel()
            house.devices[place].opening = (house.devices[place].level?.value ?? 100) > 0 ? .open : .closed
        case .locked(let locked): house.devices[place].lock = locked ? .locked : .unlocked
        case .next, .previous:
            let songs = Self.songs, now = songs.firstIndex(of: house.devices[place].player?.title ?? "") ?? 0
            house.devices[place].player?.title = songs[(now + (order == .next ? 1 : songs.count - 1)) % songs.count]
        default:
            house.devices[place].apply(order)
            if let climate = house.devices[place].climate { house.devices[place].climate?.action = Self.action(climate) }
        }
        onHouse(house)
    }

    func run(_ id: String) async throws {
        try? await Task.sleep(for: .seconds(pace.answer))
        for place in house.devices.indices {
            let device = house.devices[place]
            switch (id, device.kind) {
            case ("demo.morning", .light): house.devices[place].apply(.power(device.room != "garden"))
            case ("demo.morning", .blind): move(device.id, to: 100)
            case ("demo.movie", .light) where device.room == "living": house.devices[place].apply(.level(15))
            case ("demo.movie", .blind) where device.room == "living": move(device.id, to: 0)
            case ("demo.night", .light), ("demo.night", .fan): house.devices[place].apply(.power(false))
            case ("demo.night", .lock): house.devices[place].lock = .locked
            default: break
            }
        }
        onHouse(house)
    }

    private func move(_ id: String, to end: Double) {
        moving[id]?.cancel()
        moving[id] = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let place = self.house.devices.firstIndex(where: { $0.id == id }) else { return }
                let now = self.house.devices[place].level?.value ?? (self.house.devices[place].opening == .closed ? 0 : 100)
                let next = end > now ? min(end, now + 10) : max(end, now - 10)
                self.house.devices[place].level?.value = next
                // One that does not tell how far it is, is simply there after a while.
                let isThere = next == end
                self.house.devices[place].opening = isThere ? (end > 0 ? .open : .closed) : end > now ? .opening : .closing
                self.onHouse(self.house)
                if isThere { return }
                try? await Task.sleep(for: .seconds(self.house.devices[place].level == nil ? self.pace.step * 8 : self.pace.step))
                if self.house.devices[place].level == nil, !Task.isCancelled {
                    self.house.devices[place].opening = end > 0 ? .open : .closed
                    return self.onHouse(self.house)
                }
            }
        }
    }

    private static func action(_ climate: HouseClimate) -> HouseClimate.Action {
        guard climate.mode != .off, let now = climate.current, let target = climate.target else { return .off }
        if climate.mode != .cool, now < target { return .heating }
        return climate.mode != .heat && now > target ? .cooling : .idle
    }

    private static let songs = [tr("Sunrise", "Zonsopkomst"), tr("Rain on the Roof", "Regen op het dak"), tr("Last Train Home", "Laatste trein")]

    static var made: House {
        func light(_ id: String, _ name: String, _ room: String, _ value: Double, on: Bool, _ color: HouseColor? = nil) -> HouseDevice {
            HouseDevice(id: "demo." + id, name: name, room: room, kind: .light, power: on, level: HouseLevel(.brightness, value), color: color)
        }
        let whites = HouseColor(hasWhites: true, kelvin: 2700, whites: 2200...5000, isWhite: true)
        let all = HouseColor(hasColor: true, hasWhites: true, hue: 32, saturation: 60, kelvin: 2700, isWhite: true)
        let purple = HouseColor(hasColor: true, hasWhites: true, hue: 280, saturation: 75, kelvin: 2700)
        let climate = HouseClimate(current: 19.5, target: 21, range: 5...30, mode: .heat, modes: [.off, .heat, .cool, .auto], action: .heating)
        let rooms = [HouseRoom(id: "living", name: tr("Living Room", "Woonkamer")), HouseRoom(id: "kitchen", name: tr("Kitchen", "Keuken")),
                     HouseRoom(id: "bedroom", name: tr("Bedroom", "Slaapkamer")), HouseRoom(id: "hall", name: tr("Hall", "Hal")),
                     HouseRoom(id: "garden", name: tr("Garden", "Tuin"))]
        let living: [HouseDevice] = [
            light("pendant", tr("Pendant", "Hanglamp"), "living", 80, on: true, whites),
            light("floor", tr("Floor Lamp", "Vloerlamp"), "living", 45, on: true, all),
            light("strip", tr("LED Strip", "Ledstrip"), "living", 60, on: true, purple),
            HouseDevice(id: "demo.fan", name: tr("Fan", "Ventilator"), room: "living", kind: .fan, power: true, level: HouseLevel(.speed, 50, step: 25),
                        fan: HouseFan(swings: true, isReversed: false, presets: [tr("auto", "auto"), tr("sleep", "nacht"), tr("breeze", "briesje")])),
            HouseDevice(id: "demo.heating", name: tr("Heating", "Verwarming"), room: "living", kind: .thermostat, climate: climate),
            HouseDevice(id: "demo.curtains", name: tr("Curtains", "Gordijnen"), room: "living", kind: .blind, level: HouseLevel(.position, 100), opening: .open, canStop: true),
            HouseDevice(id: "demo.tv", name: "TV", room: "living", kind: .television, power: false),
            HouseDevice(id: "demo.speaker", name: tr("Speaker", "Speaker"), room: "living", kind: .speaker, power: true, level: HouseLevel(.volume, 35),
                        player: HousePlayer(isPlaying: true, title: songs[0], artist: "Demo", canSkip: true)),
        ]
        let kitchen: [HouseDevice] = [
            light("spots", "Spots", "kitchen", 100, on: true, whites),
            light("table", tr("Table", "Eettafel"), "kitchen", 70, on: false, whites),
            HouseDevice(id: "demo.coffee", name: tr("Coffee", "Koffie"), room: "kitchen", kind: .outlet, power: true),
            HouseDevice(id: "demo.leak", name: tr("Leak Sensor", "Lekkage"), room: "kitchen", kind: .sensor, reading: HouseReading(.leak, tr("Dry", "Droog"))),
        ]
        let bedroom: [HouseDevice] = [
            light("bedside", tr("Bedside Lamp", "Nachtlamp"), "bedroom", 30, on: false, all),
            HouseDevice(id: "demo.blind", name: tr("Blind", "Rolgordijn"), room: "bedroom", kind: .blind, level: HouseLevel(.position, 40), opening: .open, canStop: true),
            HouseDevice(id: "demo.air", name: tr("Air Purifier", "Luchtreiniger"), room: "bedroom", kind: .airPurifier, power: true, level: HouseLevel(.speed, 33)),
            HouseDevice(id: "demo.temperature", name: tr("Temperature", "Temperatuur"), room: "bedroom", kind: .sensor, reading: HouseReading(.temperature, HouseText.degrees(18.2))),
        ]
        let rest: [HouseDevice] = [
            HouseDevice(id: "demo.door", name: tr("Front Door", "Voordeur"), room: "hall", kind: .lock, lock: .locked),
            light("hall", tr("Hall Light", "Hallamp"), "hall", 55, on: false),
            HouseDevice(id: "demo.motion", name: tr("Motion", "Beweging"), room: "hall", kind: .sensor, reading: HouseReading(.motion, tr("No motion", "Geen beweging"))),
            HouseDevice(id: "demo.garage", name: "Garage", room: "garden", kind: .garage, opening: .closed),
            light("garden", tr("Garden Lights", "Tuinlampen"), "garden", 65, on: false, all),
            HouseDevice(id: "demo.pump", name: tr("Pond Pump", "Vijverpomp"), room: "garden", kind: .outlet, isReachable: false, power: false),
        ]
        let scenes = [HouseScene(id: "demo.morning", name: tr("Good Morning", "Goedemorgen")), HouseScene(id: "demo.movie", name: tr("Movie Night", "Film kijken")),
                      HouseScene(id: "demo.night", name: tr("Good Night", "Welterusten"))]
        return House(rooms: rooms, devices: (living + kitchen + bedroom + rest).sorted(by: House.inOrder), scenes: scenes)
    }
}
