#if DEBUG
import AppKit
import EilandCore

/// A house that never comes, never answers or says no. For what the demo cannot show.
@MainActor
final class PretendHouse: HouseSource {
    var onHouse: (House) -> Void = { _ in }
    var onState: (HouseState) -> Void = { _ in }
    var house: House
    var state: HouseState
    var refusal: String?
    private(set) var orders: [(order: HouseOrder, device: String)] = []

    init(_ house: House, _ state: HouseState) { (self.house, self.state) = (house, state) }
    func start() { onHouse(house); onState(state) }
    func stop() {}
    func send(_ order: HouseOrder, to device: String) async throws {
        orders.append((order, device))
        if let refusal { throw HouseError(text: refusal) }
    }
    func run(_ id: String) async throws { if let refusal { throw HouseError(text: refusal) } }
}

/// Part 28 of the self test: the house.
extension SelfTest {
    /// The middle of the picture on a tile, as long as nobody scrolled.
    private func tile(_ id: String) -> CGPoint {
        var y = row + HousePage.header + HousePage.gap
        for section in model.house.list.sections {
            if section.title != nil { y += HousePage.title }
            let ids = section.scenes.map(\.id) + section.devices.map(\.id)
            if let place = ids.firstIndex(of: id) {
                let column = CGFloat(place % HouseList.columns), line = CGFloat(place / HouseList.columns)
                return CGPoint(x: -HousePage.inside / 2 + column * (HousePage.column + HousePage.gap) + 26, y: y + line * (HousePage.tile + HousePage.gap) + HousePage.tile / 2)
            }
            let rows = CGFloat((ids.count + HouseList.columns - 1) / HouseList.columns)
            y += rows * HousePage.tile + (rows - 1) * HousePage.gap + HousePage.between
        }
        check(false, "\(id) has a tile")
        return .zero
    }

    private func device(_ id: String) -> HouseDevice? { model.house.house.devices.first { $0.id == id } }

    /// Goes down at one place and up at another, with the mouse events in between.
    private func drag(from start: CGPoint, to end: CGPoint, during: () async -> Void = {}) async {
        move(start.x, start.y)
        await wait(0.15)
        down = true
        send(.leftMouseDown)
        for step in 1...12 {
            let part = CGFloat(step) / 12
            move(start.x + (end.x - start.x) * part, start.y + (end.y - start.y) * part)
            send(.leftMouseDragged)
            await wait(0.02)
        }
        await during()
        send(.leftMouseUp)
        down = false
        await wait(0.15)
    }

    func theHouse() async {
        let house = model.house, item = { [self] in controller.menu().items.first { $0.title == tr("Home", "Woning") } }
        let left = -HousePage.inside / 2, content = row + HousePage.header + HousePage.gap
        check(!model.pages.contains(.house) && item()?.state == .off, "without a house there is no page for it, and the menu says that it is off")
        guard let entry = item(), let action = entry.action else { return check(false, "the menu has the house") }
        NSApp.sendAction(action, to: entry.target, from: entry)
        check(model.page == .house && house.isOn, "one click in the menu opens its page")
        move(0, row + 60)
        await look("house-choice")
        var asked = 0
        house.askAddress = { asked += 1 }
        await press(0, content + 26)
        check(asked == 1, "the first choice asks where Home Assistant is")
        await press(0, content + 2 * 60 + 26)
        check(house.kind == .demo && house.state == .ready, "the last one is a made-up house")
        await look("house-demo")
        check(item()?.state == .on && item()?.submenu?.items.contains { $0.title == tr("Turn Off", "Zet uit") } == true, "the menu has the rest of it")

        // Lamps.
        let lamp = "demo.floor", other = "demo.pendant"
        await press(tile(lamp).x, tile(lamp).y)
        check(device(lamp)?.power == false && house.opened == nil, "a click on the picture of a lamp turns it off")
        await wait(0.4)
        check(device(lamp)?.power == false && (house.house.devices.first { $0.id == lamp }?.level?.value ?? 0) == 45, "and it stays off, and knows how bright it was")
        await press(tile(lamp).x, tile(lamp).y)
        check(device(lamp)?.isActive == true, "and on again")
        let start = tile(other)
        await drag(from: CGPoint(x: start.x + 60, y: start.y), to: CGPoint(x: start.x - 12, y: start.y)) {
            await look("house-dimming")
            check(house.sliding == other, "sideways over a tile dims the lamp")
        }
        check(house.sliding == nil && house.opened == nil, "letting go is not a click")
        check(abs((device(other)?.shownLevel ?? 0) - 30) <= 2, "half a tile is half of the light: \(device(other)?.shownLevel ?? -1)")
        await drag(from: CGPoint(x: start.x, y: start.y), to: CGPoint(x: start.x - 190, y: start.y + 170)) {
            check(model.hovering && model.page == .house, "whoever holds a slider holds the island")
        }
        check(model.page == .house, "still there")
        await press(tile(lamp).x + 60, tile(lamp).y)
        check(house.opened == lamp, "a click beside the picture opens its controls")
        await look("house-lamp")
        let slider = left + 39, high = HousePage.controls
        await press(slider, row + high * 0.25)
        check(abs((device(lamp)?.shownLevel ?? 0) - 75) <= 2, "a click on the large slider goes there: \(device(lamp)?.shownLevel ?? -1)")
        await drag(from: CGPoint(x: slider, y: row + high * 0.5), to: CGPoint(x: slider, y: row + high + 30))
        check(device(lamp)?.power == false, "all the way down is off")
        await press(slider, row + high * 0.1)
        check(device(lamp)?.power == true, "and up is on")
        // The last colour of the last row.
        await press(left + 98 + 7 * 41 + 14, row + high - 14)
        check(device(lamp)?.color?.isWhite == false && device(lamp)?.color?.hue == 325, "a colour")
        await look("house-lamp-pink")
        await press(-left - 14, row + 20)
        check(house.opened == nil && model.page == .house, "the cross goes back to the tiles")

        // Everything else that has controls.
        for id in ["demo.pendant", "demo.fan", "demo.heating", "demo.curtains", "demo.speaker", "demo.air", "demo.blind"] {
            guard let one = device(id) else { check(false, id); continue }
            check(one.hasControls, "\(id) has controls")
            house.show(one)
            await look("house-" + id.dropFirst(5))
        }
        for (id, order) in [("demo.fan", HouseOrder.preset(tr("sleep", "nacht"))), ("demo.heating", .mode(.cool)), ("demo.speaker", .playing(false))] {
            guard let one = device(id) else { continue }
            house.show(one)
            house.ask(order, of: one)
            await look("house-" + id.dropFirst(5) + "-changed")
        }
        if let curtains = device("demo.curtains") {
            house.show(curtains)
            house.ask(.open(false), of: curtains)
            await wait(0.6)
            check(device("demo.curtains")?.opening == .closing, "curtains take a while")
            await look("house-curtains-closing")
            await wait(2)
            check(device("demo.curtains")?.opening == .closed, "and then they are closed")
        }
        swipe(dx: 8, dy: 0.5)
        check(house.opened == nil && model.page == .house, "a swipe to the right goes back to the tiles")

        // Rooms, and more than fits.
        move(0, content + 80)
        swipe(dx: 0.5, dy: -8)
        check(model.page == .house, "two fingers scroll through the tiles, so the island stays")
        for tab in house.list.tabs {
            house.choose(tab)
            if case .room(let id) = tab { await look("house-room-" + id) }
        }
        house.choose(.all)
        await wait(0.3)

        // A door.
        house.choose(.room("hall"))
        await wait(0.5)
        let door = tile("demo.door")
        await press(door.x, door.y)
        check(house.question != nil && device("demo.door")?.lock == .locked, "a door asks first")
        await look("house-question")
        await press(-left - 44, row + 15)
        check(house.question == nil, "answered")
        await wait(0.4)
        check(device("demo.door")?.lock == .unlocked, "and then it unlocks")
        await press(door.x, door.y)
        await wait(0.4)
        check(device("demo.door")?.lock == .locked && house.question == nil, "locking does not ask")

        // Scenes, favourites and something that does not respond.
        house.choose(.all)
        await wait(0.5)
        house.run("demo.night")
        await wait(0.3)
        await look("house-scene")
        check(house.house.devices.allSatisfy { $0.kind != .light || $0.power == false }, "a scene turns all lamps off")
        ["demo.pendant", "demo.fan", "demo.bedside", "demo.door"].forEach(house.toggleFavorite)
        await wait(0.3)
        await look("house-favorites")
        check(house.list.sections.dropFirst().first?.id == "favorites", "favourites come first")
        ["demo.pendant", "demo.fan", "demo.bedside", "demo.door"].forEach(house.toggleFavorite)
        if let pump = device("demo.pump") { house.press(pump) }
        await look("house-news")
        check(house.news != nil, "tells that something does not respond")

        // Without a connection.
        house.use(.assistant)
        house.listen(to: PretendHouse(House(), .connecting))
        await look("house-connecting")
        for (name, problem) in [("signed-out", HouseState.Problem.signedOut), ("unreachable", .unreachable(HomeAssistantError.text(URLError(.notConnectedToInternet)))), ("no-folder", .noFolder), ("empty-folder", .emptyFolder)] {
            house.listen(to: PretendHouse(House(), .problem(problem)))
            await look("house-" + name)
        }
        house.listen(to: PretendHouse(DemoHouse.made, .problem(.unreachable("Test"))))
        await look("house-lost")
        if model.metrics.floating {
            model.preferences.finish = .glass
            await snap("house-glass")
            model.preferences.finish = .black
        }
        house.use(.shortcuts)
        house.listen(to: PretendHouse(House(devices: [tr("Desk Lamp", "Bureaulamp"), tr("Ceiling Light in the Office", "Plafondlamp op kantoor"), tr("Good Night", "Welterusten"), "TV"].enumerated().map {
            var device = HouseDevice(id: "s\($0)", name: $1, kind: .shortcut)
            if $0 == 0 { device.power = true }
            if $0 == 3 { device.reading = HouseReading(.words, "21.5 °C") }
            return device
        }), .ready))
        await look("house-shortcuts")

        away()
        await wait(1.2)
        check(model.page == nil, "closes when the pointer leaves")
        model.toggleHouse()
        check(!house.isOn && house.kind == nil && !model.pages.contains(.house), "turned off, nothing is left of it")
    }
}
#endif
