import XCTest
@testable import EilandCore

final class HouseTests: XCTestCase {
    // MARK: Accessories

    private let lamp = HouseDevice(id: "lamp", name: "Lamp", kind: .light, power: true, level: HouseLevel(.brightness, 40), color: HouseColor(hasColor: true, hasWhites: true, kelvin: 2700, isWhite: true))

    func testALevelKnowsOnlyItsOwnSteps() {
        let fan = HouseLevel(.speed, 33.3, step: 100.0 / 3)
        XCTAssertEqual(fan.snapped(40), 33.3, accuracy: 0.1)
        XCTAssertEqual(fan.snapped(95), 100, accuracy: 0.01)
        XCTAssertEqual(fan.snapped(-20), 0)
        let damp = HouseLevel(.humidity, 45, range: 30...80)
        XCTAssertEqual(damp.share(of: 55), 0.5)
        XCTAssertEqual(damp.value(at: 0.5), 55)
        XCTAssertEqual(damp.value(at: 7), 80)
        XCTAssertEqual(HouseLevel(.humidity, 1, range: 5...5).share(of: 5), 0)
    }

    func testALampIsOffAtNothingAndRemembersHowBrightItWas() {
        var lamp = lamp
        lamp.apply(.level(0))
        XCTAssertEqual(lamp.power, false)
        XCTAssertEqual(lamp.shownLevel, 0)
        XCTAssertFalse(lamp.isActive)
        lamp.apply(.power(true))
        XCTAssertEqual(lamp.shownLevel, 40)
        lamp.apply(.level(70))
        XCTAssertEqual(lamp.status, "70%")
        lamp.level?.value = 0
        lamp.apply(.power(true))
        XCTAssertEqual(lamp.shownLevel, 100, "on is never at nothing")
    }

    func testAColourTurnsTheLampOn() {
        var lamp = lamp
        lamp.apply(.power(false))
        lamp.apply(.color(hue: 200, saturation: 80))
        XCTAssertEqual(lamp.power, true)
        XCTAssertEqual(lamp.color?.isWhite, false)
        XCTAssertTrue(lamp.reflects(.color(hue: 203, saturation: 78)))
        XCTAssertFalse(lamp.reflects(.color(hue: 240, saturation: 80)))
        lamp.apply(.color(hue: 359, saturation: 80))
        XCTAssertTrue(lamp.reflects(.color(hue: 1, saturation: 80)), "red is at both ends")
        lamp.apply(.kelvin(4000))
        XCTAssertEqual(lamp.color?.isWhite, true)
    }

    func testWhatAClickDoes() {
        XCTAssertEqual(lamp.toggle, .power(false))
        var lock = HouseDevice(id: "l", name: "Door", kind: .lock, lock: .locked)
        XCTAssertEqual(lock.toggle, .locked(false))
        lock.lock = .jammed
        XCTAssertNil(lock.toggle)
        XCTAssertTrue(lock.isActive, "a lock that is stuck has to stand out")
        let blind = HouseDevice(id: "b", name: "Blind", kind: .blind, level: HouseLevel(.position, 40), opening: .open)
        XCTAssertEqual(blind.toggle, .open(false))
        XCTAssertNil(HouseDevice(id: "t", name: "Heating", kind: .thermostat, climate: HouseClimate()).toggle)
        let speaker = HouseDevice(id: "s", name: "Speaker", kind: .speaker, power: true, player: HousePlayer(isPlaying: true))
        XCTAssertEqual(speaker.toggle, .playing(false))
        var gone = lamp
        gone.isReachable = false
        XCTAssertNil(gone.toggle)
        XCTAssertFalse(gone.isActive)
        XCTAssertFalse(gone.hasControls)
    }

    func testOnlyWhatOpensTheHouseAsksFirst() {
        let garage = HouseDevice(id: "g", name: "Garage", kind: .garage, level: HouseLevel(.position, 0), opening: .closed)
        XCTAssertTrue(garage.asksFirst(.open(true)))
        XCTAssertTrue(garage.asksFirst(.level(50)))
        XCTAssertFalse(garage.asksFirst(.open(false)))
        XCTAssertFalse(garage.slides, "nobody opens a garage by a stray drag")
        let lock = HouseDevice(id: "l", name: "Door", kind: .lock, lock: .locked)
        XCTAssertTrue(lock.asksFirst(.locked(false)))
        XCTAssertFalse(lock.asksFirst(.locked(true)))
        XCTAssertFalse(HouseDevice(id: "b", name: "Blind", kind: .blind, opening: .closed).asksFirst(.open(true)))
    }

    func testTheRoomIsNotSaidTwice() {
        XCTAssertEqual(House.short("Kitchen Spots", in: "Kitchen"), "Spots")
        XCTAssertEqual(House.short("kitchen - spots", in: "Kitchen"), "Spots")
        XCTAssertEqual(House.short("Kitchen", in: "Kitchen"), "Kitchen")
        XCTAssertEqual(House.short("Halloween Lamp", in: "Hall"), "Halloween Lamp")
        XCTAssertEqual(House.short(" Lamp ", in: nil), "Lamp")
    }

    func testPicturesGoWithTheName() {
        func symbol(_ name: String, _ kind: HouseKind = .light) -> String { HouseDevice(id: "", name: name, kind: kind).symbol }
        XCTAssertEqual(symbol("Bureaulamp"), "lamp.desk.fill")
        XCTAssertEqual(symbol("Hanglamp"), "lamp.ceiling.fill")
        XCTAssertEqual(symbol("LED bar"), "lightbulb.led.fill")
        XCTAssertEqual(symbol("Bled"), "lightbulb.fill", "a short word counts only by itself")
        XCTAssertEqual(symbol("Garage light"), "lightbulb.fill", "a lamp stays a lamp")
        XCTAssertEqual(symbol("Good night", .shortcut), "moon.stars.fill")
        XCTAssertEqual(symbol("Curtains", .blind), "curtains.closed")
        XCTAssertEqual(HouseScene(id: "", name: "Movie Night").symbol, "popcorn.fill")
        XCTAssertEqual(HouseRoom(id: "", name: "Badkamer").symbol, "shower.fill")
    }

    func testTheColoursOfLight() {
        XCTAssertEqual(HouseShade.color(hue: 0, saturation: 100), EventColor(red: 1, green: 0, blue: 0))
        XCTAssertEqual(HouseShade.color(hue: 120, saturation: 100), EventColor(red: 0, green: 1, blue: 0))
        XCTAssertEqual(HouseShade.color(hue: 240, saturation: 100), EventColor(red: 0, green: 0, blue: 1))
        XCTAssertEqual(HouseShade.color(hue: -120, saturation: 100), EventColor(red: 0, green: 0, blue: 1))
        XCTAssertEqual(HouseShade.color(hue: 77, saturation: 0), EventColor(red: 1, green: 1, blue: 1))
        XCTAssertGreaterThan(HouseShade.white(6500).blue, HouseShade.white(2000).blue)
        XCTAssertEqual(HouseShade.white(1000), HouseShade.white(2000))
        XCTAssertEqual(HouseShade.white(9000), HouseShade.white(6500))
    }

    // MARK: What was asked

    func testWhatWasAskedShowsUntilTheAccessorySaysSo() {
        var waiting = HouseWaiting(), now = Date()
        let ticket = waiting.begin(.level(80), for: "lamp")
        XCTAssertEqual(waiting.over(lamp).shownLevel, 80)
        now.addTimeInterval(60)
        waiting.settle(with: [lamp], now: now)
        XCTAssertEqual(waiting.over(lamp).shownLevel, 80, "still on its way, however long that takes")
        waiting.arrived(ticket, .level(80), for: "lamp", now: now)
        waiting.settle(with: [lamp], now: now.addingTimeInterval(3))
        XCTAssertEqual(waiting.over(lamp).shownLevel, 80)
        waiting.settle(with: [lamp], now: now.addingTimeInterval(5))
        XCTAssertTrue(waiting.isEmpty, "the accessory knows better")
        XCTAssertEqual(waiting.over(lamp).shownLevel, 40)
    }

    func testAConfirmationEndsTheWait() {
        var waiting = HouseWaiting(), new = lamp
        let ticket = waiting.begin(.level(80), for: "lamp")
        waiting.arrived(ticket, .level(80), for: "lamp")
        new.level?.value = 79
        waiting.settle(with: [new])
        XCTAssertTrue(waiting.isEmpty)
    }

    func testAnOldFailureIsNoNews() {
        var waiting = HouseWaiting()
        let first = waiting.begin(.power(false), for: "lamp"), second = waiting.begin(.power(true), for: "lamp")
        XCTAssertFalse(waiting.failed(first, .power(false), for: "lamp"))
        XCTAssertFalse(waiting.isEmpty)
        XCTAssertTrue(waiting.failed(second, .power(true), for: "lamp"))
        XCTAssertTrue(waiting.isEmpty)
        XCTAssertTrue(waiting.failed(waiting.begin(.next, for: "lamp"), .next, for: "lamp"))
    }

    func testABlindOnItsWayGetsLonger() {
        var waiting = HouseWaiting(), now = Date()
        var blind = HouseDevice(id: "b", name: "Blind", kind: .blind, level: HouseLevel(.position, 100), opening: .open, canStop: true)
        waiting.arrived(waiting.begin(.level(20), for: "b"), .level(20), for: "b", now: now)
        blind.opening = .closing
        blind.level?.value = 60
        now.addTimeInterval(30)
        waiting.settle(with: [blind], now: now)
        XCTAssertEqual(waiting.over(blind).level?.value, 20)
        XCTAssertEqual(waiting.over(blind).opening, .closing, "it may say that it moves")
        _ = waiting.begin(.stop, for: "b")
        XCTAssertTrue(waiting.isEmpty, "stopped, nobody knows where it ends")
    }

    // MARK: Tiles

    private var house: House {
        func device(_ id: String, _ room: String?, _ kind: HouseKind = .light) -> HouseDevice { HouseDevice(id: id, name: id.uppercased(), room: room, kind: kind) }
        return House(rooms: [HouseRoom(id: "k", name: "Kitchen"), HouseRoom(id: "h", name: "Hall"), HouseRoom(id: "e", name: "Empty")],
                     devices: [device("a", "k"), device("b", "k", .sensor), device("c", "h"), device("d", nil)], scenes: (1...4).map { HouseScene(id: "s\($0)", name: "\($0)") })
    }

    func testTheTilesOfAHouse() {
        let list = HouseList(house, tab: .all, favorites: ["c", "gone"])
        XCTAssertEqual(list.tabs, [.all, .scenes, .room("k"), .room("h")], "an empty room is not worth a word")
        XCTAssertEqual(list.sections.map(\.id), ["scenes", "favorites", "k", "loose"])
        XCTAssertEqual(list.sections[0].count, 3)
        XCTAssertEqual(list.sections[1].devices.map(\.id), ["c"])
        XCTAssertEqual(list.sections[2].devices.map(\.id), ["a"], "sensors stay in their room")
        XCTAssertEqual(HouseList(house, tab: .room("k"), favorites: []).sections.flatMap(\.devices).map(\.id), ["a", "b"])
        XCTAssertEqual(HouseList(house, tab: .scenes, favorites: []).sections[0].count, 4)
        XCTAssertEqual(HouseList(house, tab: .room("gone"), favorites: []).sections.first?.id, "scenes")
        XCTAssertEqual(HouseList(House(), tab: .all, favorites: []).sections, [])
    }

    func testFavouritesWithTheSameNameSayTheirRoom() {
        let house = House(rooms: [HouseRoom(id: "k", name: "Kitchen"), HouseRoom(id: "h", name: "Hall")],
                          devices: ["k", "h"].map { HouseDevice(id: $0, name: "Lamp", room: $0, kind: .light) })
        XCTAssertEqual(HouseList(house, tab: .all, favorites: ["h", "k"]).sections[0].devices.map(\.name), ["Hall Lamp", "Kitchen Lamp"])
    }

    func testLampsFirstAndSensorsLast() {
        let kinds: [HouseKind] = [.sensor, .speaker, .lock, .light, .fan, .thermostat]
        let sorted = kinds.map { HouseDevice(id: $0.rawValue, name: "Same", kind: $0) }.sorted(by: House.inOrder)
        XCTAssertEqual(sorted.map(\.kind), [.light, .fan, .thermostat, .lock, .speaker, .sensor])
    }

    // MARK: Shortcuts

    func testTheListOfShortcuts() {
        let id = "0B6CD0F5-6E9A-4B4B-9C41-1C1B0F2C7C11"
        let items = HouseShortcuts.list("Lamp (desk) (\(id))\nNothing here\n (\(id))\nNight (soon)\n")
        XCTAssertEqual(items, [.init(id: id, name: "Lamp (desk)")])
        XCTAssertEqual(HouseShortcuts.folder(in: "Work (\(UUID().uuidString))\neiland (\(id))")?.id, id)
        XCTAssertNil(HouseShortcuts.folder(in: "Work (\(id))"))
        XCTAssertNil(HouseShortcuts.folder(in: ""))
    }

    func testWhatAShortcutSays() {
        XCTAssertEqual(HouseShortcuts.answer(" On\n"), .on)
        XCTAssertEqual(HouseShortcuts.answer("nee"), .off)
        XCTAssertEqual(HouseShortcuts.answer("21,5 °C"), .text("21,5 °C"))
        XCTAssertEqual(HouseShortcuts.answer(""), .nothing)
        XCTAssertEqual(HouseShortcuts.answer("one\ntwo"), .nothing)
        XCTAssertEqual(HouseShortcuts.answer(String(repeating: "x", count: 200)), .nothing)
    }
}
