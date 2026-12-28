import EilandCore
import XCTest
@testable import Eiland

/// Against a pretend Home Assistant on this Mac, which refuses everything that the real one would refuse.
@MainActor
final class HomeAssistantTests: XCTestCase {
    private var server: Process!
    private var leash: Pipe!
    private var address: URL!
    private var control: HouseControl!
    private var states: [HouseState] = []

    override func setUp() async throws {
        clean()
        let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../scripts/pretend-home-assistant.py").standardizedFileURL
        (server, leash) = (Process(), Pipe())
        let said = Pipe()
        server.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        server.arguments = [script.path, "--with-parent"]
        server.standardInput = leash
        server.standardOutput = said
        try server.run()
        let line = try await said.fileHandleForReading.bytes.lines.first { _ in true }
        address = try XCTUnwrap(line.flatMap(URL.init))
        control = HouseControl(preferences: Preferences(), keys: .memory())
        control.askAddress = {}
        control.turnOn()
    }
    override func tearDown() async throws {
        control.use(nil)
        try? leash.fileHandleForWriting.close()
        server.waitUntilExit()
        clean()
    }
    private func clean() { for key in ["showsHouse", "house", "houseFavorites"] { UserDefaults.standard.removeObject(forKey: key) } }

    private func until(_ what: String = "", _ done: () async -> Bool) async throws {
        for _ in 0..<200 { if await done() { return }; try await Task.sleep(for: .seconds(0.05)) }
        XCTFail("too late: " + what)
    }

    private func test(_ path: String, _ items: [String: String] = [:]) async throws -> JSONValue {
        let url = address.appending(path: "_test/" + path).appending(queryItems: items.map { URLQueryItem(name: $0.key, value: $0.value) })
        return JSONValue(data: try await URLSession.shared.data(from: url).0) ?? .null
    }
    private func calls() async throws -> [JSONValue] { try await test("log")["calls"]?.array ?? [] }

    /// Does what someone does in the browser: read the page, and sign in there.
    private func signIn(on page: URL, password: String = "test") {
        Task {
            var form = URLRequest(url: address.appending(path: "auth/authorize"))
            form.httpMethod = "POST"
            let items = URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems ?? []
            var parts = URLComponents()
            parts.queryItems = items + [URLQueryItem(name: "user", value: "test"), URLQueryItem(name: "password", value: password)]
            form.httpBody = Data((parts.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").utf8)
            if let answer = try? await URLSession.shared.data(for: form) { pages.append(String(decoding: answer.0, as: UTF8.self)) }
        }
    }
    private var pages: [String] = []

    private func connect() async throws {
        control.open()
        control.openPage = { [unowned self] in signIn(on: $0) }
        XCTAssertNil(control.signIn(at: address.absoluteString))
        XCTAssertTrue(control.isSigningIn)
        try await until("connected") { control.state == .ready && !control.isEmpty }
    }
    private func device(_ id: String) -> HouseDevice? { control.house.devices.first { $0.id == id } }

    func testSigningInShowsTheHouse() async throws {
        var isSeen = false
        control.onSignedIn = { isSeen = true }
        try await connect()
        XCTAssertTrue(isSeen)
        XCTAssertEqual(control.kind, .assistant)
        try await until("the browser says so") { pages.count == 1 }
        XCTAssertTrue(pages[0].contains(tr("Eiland is connected", "Eiland is verbonden")))
        XCTAssertEqual(control.house.rooms.map(\.name), ["Living Room", "Kitchen", "Bedroom", "Hall", tr("Other", "Overige")])
        XCTAssertEqual(device("light.pendant")?.name, "Pendant")
        XCTAssertEqual(device("light.pendant")?.status, "50%")
        XCTAssertNil(device("switch.hidden"))
        XCTAssertNil(device("switch.led_status"))
        XCTAssertEqual(device("switch.broken")?.isReachable, false)
        XCTAssertEqual(control.house.scenes.count, 2)
        // A new start needs no browser.
        control.close()
        let again = HouseControl(preferences: Preferences(), keys: control.keys)
        again.openPage = { _ in XCTFail("no browser") }
        again.open()
        try await until("back by itself") { again.state == .ready && !again.isEmpty }
        // Signing out tells Home Assistant too.
        again.signOut()
        try await until("revoked") { (try? await test("log")["refresh"]?.int) == 0 }
        XCTAssertNil(again.keys.load())
        XCTAssertNil(again.kind)
    }

    func testEveryOrderIsUnderstood() async throws {
        try await connect()
        let orders: [(String, HouseOrder)] = [
            ("light.pendant", .level(80)), ("light.pendant", .color(hue: 325, saturation: 90)), ("light.pendant", .kelvin(4000)), ("light.spots", .power(true)),
            ("fan.ceiling", .level(66.7)), ("fan.ceiling", .swings(true)), ("fan.ceiling", .reversed(true)), ("fan.ceiling", .preset("sleep")),
            ("climate.thermostat", .target(22.5)), ("climate.thermostat", .mode(.heatCool)), ("cover.curtain", .level(60)), ("lock.front_door", .locked(false)), ("cover.garage", .open(true)),
            ("media_player.speaker", .level(55)), ("media_player.speaker", .next), ("media_player.speaker", .playing(false)), ("switch.coffee", .power(true)), ("input_boolean.vacation", .power(true)),
        ]
        for (id, order) in orders {
            let one = try XCTUnwrap(device(id), id), before = try await calls().count
            control.ask(order, of: one)
            if control.question != nil { control.answer(true) }
            XCTAssertTrue(device(id)?.reflects(order) == true, "\(id) \(order) shows at once")
            try await until("\(id) \(order) arrives") { (try? await calls().count) == before + 1 }
        }
        control.ask(.between(18, 24), of: try XCTUnwrap(device("climate.thermostat")))
        control.run("scene.movie")
        try await until("all are done") { (try? await calls().count) == orders.count + 2 }
        XCTAssertTrue(control.done.contains("scene.movie") || control.running.contains("scene.movie"))
        for call in try await calls() { XCTAssertNil(call["refused"], call.text) }
        XCTAssertNil(control.news)
        // After the wait only what the accessories say themselves is left.
        try await until("the curtain is there") { device("cover.curtain")?.opening == .open && device("cover.curtain")?.level?.value == 60 }
        try await until("the door is open") { device("lock.front_door")?.lock == .unlocked }
        try await until("the lamp follows the scene") { device("light.pendant")?.shownLevel == 15 }
        XCTAssertEqual(device("climate.thermostat")?.status, "18–24°")
        XCTAssertEqual(device("media_player.speaker")?.player?.title, "Next Song")
    }

    /// Nobody opened the page, so nobody closes it either.
    func testTheConnectionEndsAlsoWithoutThePage() async throws {
        control.linger = 1
        control.openPage = { [unowned self] in signIn(on: $0) }
        XCTAssertNil(control.signIn(at: address.absoluteString))
        try await until("signed in") { control.kind == .assistant }
        try await until("connected") { (try? await test("log")["connected"]?.int) == 1 || control.state == .ready }
        try await until("and gone") { (try? await test("log")["connected"]?.int) == 0 }
    }

    func testSomeoneWithoutEveryRight() async throws {
        _ = try await test("limit")
        try await connect()
        XCTAssertEqual(control.house.rooms.count, 5)
    }

    func testNewsComesInByItself() async throws {
        try await connect()
        _ = try await test("set", ["id": "sensor.temperature", "state": "21.0"])
        try await until("the sensor") { device("sensor.temperature")?.status == "21°" }
    }

    func testALockWithACodeSaysSo() async throws {
        try await connect()
        control.ask(.locked(false), of: try XCTUnwrap(device("lock.back_door")))
        control.answer(true)
        try await until("says why") { control.news?.contains("code") == true }
        let calls = try await calls()
        XCTAssertTrue(calls.isEmpty)
        XCTAssertEqual(device("lock.back_door")?.lock, .locked)
    }

    func testALostConnectionComesBack() async throws {
        try await connect()
        _ = try? await test("drop")
        try await until("notices") { control.state != .ready }
        XCTAssertFalse(control.isEmpty, "the last that was known stays")
        // Right away, while it is not back yet.
        control.press(try XCTUnwrap(device("switch.coffee")))
        try await until("back") { control.state == .ready }
        try await until("and the order arrives") { (try? await calls().count) == 1 }
        XCTAssertNil(control.news)
    }

    func testAKeyThatIsWithdrawnAsksToSignInAgain() async throws {
        try await connect()
        let key = try JSONDecoder().decode(HomeAssistantKey.self, from: try XCTUnwrap(control.keys.load()))
        await HomeAssistantAccess(address: address, session: .shared).signOut(key)
        let again = HouseControl(preferences: Preferences(), keys: control.keys)
        again.open()
        try await until("asks") { again.state == .problem(.signedOut) }
    }

    func testSigningInCanBeCalledOff() async throws {
        control.open()
        var page: URL?
        control.openPage = { page = $0 }
        _ = control.signIn(at: address.absoluteString)
        try await until("the page opens") { page != nil }
        let client = try XCTUnwrap(URLComponents(url: page!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "client_id" }?.value.flatMap(URL.init))
        // Someone else at the door, without the right word.
        let (data, response) = try await URLSession.shared.data(from: client.appending(queryItems: [URLQueryItem(name: "code", value: "x"), URLQueryItem(name: "state", value: "guess")]))
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 404)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("guess"))
        XCTAssertTrue(control.isSigningIn, "and that changes nothing")
        control.cancelSignIn()
        XCTAssertFalse(control.isSigningIn)
        try await until("the door closes") { (try? await URLSession.shared.data(from: client)) == nil }
        XCTAssertNil(control.kind)
        XCTAssertNil(control.news)
    }

    func testWhatIsFoundInTheNetwork() {
        let fields = ["location_name": "Home", "internal_url": "http://192.168.1.20:8123", "base_url": "https://home.example.com"]
        XCTAssertEqual(HomeAssistantFinder.found("x", fields), .init(name: "Home", address: URL(string: "http://192.168.1.20:8123")!))
        XCTAssertEqual(HomeAssistantFinder.found("x", ["internal_url": "", "base_url": "https://home.example.com"])?.address.absoluteString, "https://home.example.com")
        XCTAssertNil(HomeAssistantFinder.found("x", ["base_url": "http://evil.example.com"]), "an address that is not safe is not offered")
        XCTAssertNil(HomeAssistantFinder.found("x", [:]))
    }

    func testWrongAddresses() async throws {
        XCTAssertNotNil(control.signIn(at: "http://example.com"))
        XCTAssertFalse(control.isSigningIn)
        // Something else that answers.
        XCTAssertNil(control.signIn(at: address.absoluteString.replacingOccurrences(of: ":\(address.port!)", with: ":9")))
        try await until("says that nobody is there") { control.news != nil && !control.isSigningIn }
        XCTAssertNil(control.kind)
    }
}
