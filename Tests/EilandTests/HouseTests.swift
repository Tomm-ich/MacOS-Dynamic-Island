import EilandCore
import XCTest
@testable import Eiland

/// The house in the island, with houses that do not exist.
@MainActor
final class HouseTests: XCTestCase {
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("eiland-\(UUID().uuidString)")
        clean()
    }
    override func tearDown() async throws {
        clean()
        try? FileManager.default.removeItem(at: folder)
    }
    private func clean() { for key in ["showsHouse", "house", "houseFavorites", "disabledFeatures", "timerEnd", "timerPaused"] { UserDefaults.standard.removeObject(forKey: key) } }

    private func model(keys: KeyStore = .memory()) -> IslandModel {
        let model = IslandModel(folder: folder)
        model.muted = true
        model.shortcut.register = { _, _ in nil }
        model.isAway = { false }
        model.playerInFront.frontApp = { nil }
        model.firstIcon = 400
        model.house.keys = keys
        model.house.openPage = { _ in XCTFail("opens no page by itself") }
        model.house.makeShortcuts = { XCTFail("looks at no shortcuts by itself"); return DemoHouse() }
        model.wire()
        return model
    }

    private let lamp = HouseDevice(id: "lamp", name: "Lamp", kind: .light, power: true, level: HouseLevel(.brightness, 40))
    private let door = HouseDevice(id: "door", name: "Door", kind: .lock, lock: .locked)

    private func until(_ what: String = "", _ done: () -> Bool) async throws {
        for _ in 0..<200 where !done() { try await Task.sleep(for: .seconds(0.05)) }
        XCTAssertTrue(done(), what)
    }

    /// Open, with these accessories in it.
    private func open(_ devices: [HouseDevice]) -> (HouseControl, PretendHouse) {
        let model = model(), source = PretendHouse(House(devices: devices), .ready)
        kept = model
        model.toggleHouse()
        model.house.listen(to: source)
        return (model.house, source)
    }
    private var kept: IslandModel?

    // MARK: On and off

    func testNothingHappensUntilTheUserWantsIt() {
        let model = model()
        XCTAssertEqual(model.pages, [.home])
        model.expand(.house)
        XCTAssertNil(model.page)
        model.toggleHouse()
        XCTAssertEqual(model.page, .house)
        XCTAssertEqual(model.pages, [.home, .house])
        XCTAssertNil(model.house.kind, "first the user says where the house is")
        model.toggleHouse()
        XCTAssertNil(model.page)
        XCTAssertEqual(model.pages, [.home])
    }

    func testTheChoiceIsKept() {
        let first = model()
        first.toggleHouse()
        first.house.use(.demo)
        first.house.toggleFavorite("demo.fan")
        let second = model()
        XCTAssertEqual(second.pages, [.home, .house])
        XCTAssertEqual(second.house.kind, .demo)
        XCTAssertEqual(second.house.favorites, ["demo.fan"])
        XCTAssertTrue(second.house.isEmpty, "looks only when someone else does")
        second.expand(.house)
        XCTAssertFalse(second.house.isEmpty)
        second.house.turnOff()
        XCTAssertNil(model().house.kind)
    }

    func testTheConnectionGoesAwhileAfterThePage() async throws {
        final class Counting: HouseSource {
            var onHouse: (House) -> Void = { _ in }, onState: (HouseState) -> Void = { _ in }
            var starts = 0, stops = 0
            func start() { starts += 1 }
            func stop() { stops += 1 }
            func send(_ order: HouseOrder, to device: String) async throws {}
            func run(_ id: String) async throws {}
        }
        let model = model(), source = Counting()
        model.house.linger = 0.3
        model.toggleHouse()
        model.house.listen(to: source)
        model.collapse()
        XCTAssertEqual(source.stops, 0)
        model.expand(.house)
        try await Task.sleep(for: .seconds(0.6))
        XCTAssertEqual(source.stops, 0, "back in time")
        XCTAssertEqual(source.starts, 2)
        model.collapse()
        try await until { source.stops == 1 }
    }

    /// The browser is in front by then, so the island opens by itself. The reason has to be there still.
    func testWhySigningInFailedShows() async throws {
        let model = model()
        model.toggleHouse()
        model.collapse()
        XCTAssertNil(model.house.signIn(at: "http://127.0.0.1:9"))
        try await until { !model.house.isSigningIn }
        XCTAssertEqual(model.page, .house)
        XCTAssertNotNil(model.house.news)
        XCTAssertNil(model.house.kind)
    }

    // MARK: Orders

    func testATileAnswersAtOnce() async throws {
        let (house, source) = open([lamp])
        house.press(house.house.devices[0])
        XCTAssertEqual(house.house.devices[0].power, false)
        try await until { source.orders.count == 1 }
        XCTAssertEqual(source.orders[0].order, .power(false))
        source.onHouse(source.house)
        XCTAssertEqual(house.house.devices[0].power, false, "old news does not turn it back on")
    }

    func testASliderSendsOnlyWhatStillMatters() async throws {
        let (house, source) = open([lamp])
        for value in 1...60 { house.slide(house.house.devices[0], to: Double(value) / 100) }
        XCTAssertEqual(house.sliding, "lamp")
        house.letGo()
        try await until { source.orders.last?.order == .level(60) }
        XCTAssertLessThan(source.orders.count, 4)
        XCTAssertEqual(house.house.devices[0].shownLevel, 60)
    }

    func testARefusalPutsItBackAndSaysWhy() async throws {
        let (house, source) = open([lamp])
        source.refusal = "No way"
        house.press(house.house.devices[0])
        try await until { house.news == "No way" }
        XCTAssertEqual(house.house.devices[0].power, true)
    }

    func testADoorAsksFirst() async throws {
        let (house, source) = open([door])
        house.press(house.house.devices[0])
        XCTAssertNotNil(house.question)
        house.answer(false)
        try await Task.sleep(for: .seconds(0.2))
        XCTAssertTrue(source.orders.isEmpty)
        house.press(house.house.devices[0])
        house.answer(true)
        XCTAssertNil(house.question)
        try await until { source.orders.map(\.order) == [.locked(false)] }
    }

    func testASlideIsNoClick() {
        let (house, _) = open([lamp])
        let tile = house.house.devices[0]
        house.pull(tile, by: .zero, width: 144)
        house.pull(tile, by: CGSize(width: 2, height: 9), width: 144)
        XCTAssertFalse(house.tookPress)
        XCTAssertNil(house.sliding)
        house.pull(tile, by: CGSize(width: 28.8, height: 9), width: 144)
        XCTAssertTrue(house.tookPress)
        XCTAssertEqual(house.house.devices[0].shownLevel, 60)
        house.letGo()
        XCTAssertTrue(house.tookPress, "the button hears of the same release")
        house.pull(tile, by: .zero, width: 144)
        XCTAssertFalse(house.tookPress)
        for _ in 0..<5 { house.watch(mouseIsDown: false) }
        house.pull(tile, by: CGSize(width: 28.8, height: 0), width: 144)
        XCTAssertEqual(house.sliding, "lamp", "a release that got lost does not matter")
    }

    func testAnotherHouseHearsNothingOfThisOne() async throws {
        let (house, source) = open([lamp])
        house.press(house.house.devices[0])
        house.use(.demo)
        XCTAssertEqual(house.house.devices.count, DemoHouse.made.devices.count)
        source.onHouse(House())
        source.onState(.problem(.signedOut))
        XCTAssertEqual(house.state, .ready)
        XCTAssertFalse(house.isEmpty)
    }

    func testEveryPageFits() {
        let model = model()
        model.toggleHouse()
        let house = model.house
        func fits(_ what: String) {
            for floating in [false, true] {
                let size = HousePage.size(house, floating: floating)
                // Below it come the loose buttons and the shadow.
                XCTAssertLessThanOrEqual(size.height, 330, what)
                XCTAssertGreaterThan(size.height, 90, what)
            }
        }
        fits("choice")
        house.use(.demo)
        for tab in house.list.tabs { house.choose(tab); fits("\(tab)") }
        for device in house.house.devices where device.hasControls { house.show(device); fits(device.id) }
        house.listen(to: PretendHouse(House(), .problem(.noFolder)))
        fits("steps")
    }

    // MARK: Shortcuts

    private let one = "0B6CD0F5-6E9A-4B4B-9C41-1C1B0F2C7C11", two = "1B6CD0F5-6E9A-4B4B-9C41-1C1B0F2C7C12", eiland = "2B6CD0F5-6E9A-4B4B-9C41-1C1B0F2C7C13"

    func testWithoutTheFolderNoShortcutShows() async throws {
        let asked = Asked(), model = model()
        model.toggleHouse()
        model.house.listen(to: ShortcutsSource { [two] in
            await asked.add($0)
            // What macOS really does when it does not know the folder.
            return $0.contains("--folders") ? ("Work (\(two))\n", true) : ("Private (\(two))\n", true)
        })
        try await until { model.house.state == .problem(.noFolder) }
        XCTAssertTrue(model.house.isEmpty)
        let calls = await asked.all
        XCTAssertEqual(calls, [["list", "--folders", "--show-identifiers"]])
    }

    func testShortcutsBecomeTiles() async throws {
        let model = model()
        model.toggleHouse()
        model.house.listen(to: ShortcutsSource { [one, two, eiland] arguments in
            if arguments.contains("--folders") { return ("Eiland (\(eiland))\n", true) }
            if arguments.starts(with: ["list", "--folder-name", eiland]) { return ("Desk Lamp (\(one))\nBroken (\(two))\n", true) }
            return arguments == ["run", one] ? ("On", true) : ("", false)
        })
        try await until { model.house.state == .ready }
        XCTAssertEqual(model.house.house.devices.map(\.name), ["Desk Lamp", "Broken"])
        XCTAssertEqual(model.house.house.devices[0].status, "")
        model.house.press(model.house.house.devices[0])
        XCTAssertEqual(model.house.running, [one])
        try await until { model.house.house.devices[0].isActive }
        XCTAssertTrue(model.house.running.isEmpty)
        model.house.press(model.house.house.devices[1])
        try await until { model.house.news != nil }
    }

    /// The real tool of macOS, with a question that changes nothing.
    func testTheToolOfMacOSAnswers() async throws {
        // Nobody is logged in there.
        guard ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == nil else { throw XCTSkip("not on GitHub") }
        let folders = await ShortcutsSource.shortcuts(["list", "--folders", "--show-identifiers"])
        XCTAssertTrue(folders.isFine)
        let nothing = await ShortcutsSource.shortcuts(["run", UUID().uuidString])
        XCTAssertFalse(nothing.isFine)
        XCTAssertEqual(nothing.output, "")
    }

    /// Leaves nothing behind, but it is the real keychain. So only where someone asked for it.
    func testTheKeychainKeepsTheKey() throws {
        guard ProcessInfo.processInfo.environment["EILAND_KEYCHAIN"] != nil else { throw XCTSkip("only with EILAND_KEYCHAIN") }
        let store = KeyStore.keychain("test " + UUID().uuidString)
        defer { store.remove() }
        XCTAssertNil(store.load())
        XCTAssertTrue(store.save(Data("one".utf8)))
        XCTAssertTrue(store.save(Data("two".utf8)))
        XCTAssertEqual(store.load(), Data("two".utf8))
        store.remove()
        XCTAssertNil(store.load())
    }
}

private actor Asked {
    var all: [[String]] = []
    func add(_ arguments: [String]) { all.append(arguments) }
}
