import XCTest
@testable import EilandCore

final class HomeAssistantTests: XCTestCase {
    // MARK: The address

    private func address(_ text: String) -> String? { try? HomeAssistantAddress.parse(text).get().absoluteString }
    private func problem(_ text: String) -> HomeAssistantAddress.Problem? { if case .failure(let problem) = HomeAssistantAddress.parse(text) { problem } else { nil } }

    func testAddressesAsPeopleTypeThem() {
        XCTAssertEqual(address(" homeassistant.local "), "http://homeassistant.local:8123")
        XCTAssertEqual(address("192.168.1.20"), "http://192.168.1.20:8123")
        XCTAssertEqual(address("192.168.1.20:80"), "http://192.168.1.20:80")
        XCTAssertEqual(address("http://ha.lan/lovelace/0?x=1"), "http://ha.lan")
        XCTAssertEqual(address("HA"), "http://ha:8123")
        XCTAssertEqual(address("https://Home.Example.com/"), "https://home.example.com")
        XCTAssertEqual(address("home.example.com"), "https://home.example.com", "outside the own network only with a lock on it")
        XCTAssertEqual(address("https://user:secret@home.example.com"), "https://home.example.com", "no password in an address")
        XCTAssertEqual(address("http://[fe80::1]:8123"), "http://[fe80::1]:8123")
    }

    func testAddressesThatAreNone() {
        XCTAssertEqual(problem("  "), .empty)
        XCTAssertEqual(problem("ftp://ha.local"), .invalid)
        XCTAssertEqual(problem("http://"), .invalid)
        XCTAssertEqual(problem("http://home.example.com"), .insecure)
        XCTAssertEqual(problem("http://8.8.8.8:8123"), .insecure)
        XCTAssertEqual(problem("http://172.32.0.1"), .insecure)
        XCTAssertEqual(problem("http://192.168.1.20.example.com"), .insecure, "only looks like an address at home")
        XCTAssertEqual(problem("http://fd.example.com"), .insecure)
    }

    /// Otherwise macOS refuses an address that Eiland calls fine.
    func testMacOSAllowsTheSameNames() throws {
        let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../scripts/build-app.sh")
        let line = try XCTUnwrap(String(contentsOf: script, encoding: .utf8).split(separator: "\n").first { $0.hasPrefix("AT_HOME=") })
        XCTAssertEqual(line.split(separator: "\"").last?.split(separator: " ").map(String.init), HomeAssistantAddress.namesAtHome)
        XCTAssertEqual(address("ha.fritz.box"), "http://ha.fritz.box:8123")
        XCTAssertEqual(problem("http://100.100.1.1:8123"), .insecure, "macOS refuses that one")
    }

    func testTheSocketIsAsSafeAsTheAddress() {
        XCTAssertEqual(HomeAssistantAddress.webSocket(URL(string: "https://home.example.com")!)?.absoluteString, "wss://home.example.com/api/websocket")
        XCTAssertEqual(HomeAssistantAddress.webSocket(URL(string: "http://ha.local:8123")!)?.absoluteString, "ws://ha.local:8123/api/websocket")
    }

    // MARK: JSON

    func testJSON() {
        let json = JSONValue(data: Data(#"{"a":true,"b":1,"c":"2.5","d":null,"e":[1,"x"],"f":{"g":0}}"#.utf8))
        XCTAssertEqual(json?["a"], .bool(true), "yes is not the number one")
        XCTAssertEqual(json?["b"], .number(1))
        XCTAssertNil(json?["b"]?.bool)
        XCTAssertEqual(json?["c"]?.number, 2.5)
        XCTAssertNil(json?["d"])
        XCTAssertEqual(json?["e"]?.strings, ["x"])
        XCTAssertEqual(json?["f"]?["g"]?.int, 0)
        XCTAssertEqual(JSONValue.object(["n": 3]).text, #"{"n":3}"#, "a whole number has no point")
        XCTAssertEqual(JSONValue.string("nan").number, nil)
        XCTAssertNil(JSONValue(data: Data("<html>".utf8)))
    }

    // MARK: What it tells

    private func device(_ id: String, _ state: String, _ attributes: [String: JSONValue] = [:]) -> HouseDevice? {
        HomeAssistant.device(HomeEntity(id, state, attributes), room: nil, called: nil)
    }

    func testLamps() {
        let lamp = device("light.a", "on", ["friendly_name": "A", "supported_color_modes": ["color_temp", "hs"], "color_mode": "color_temp", "brightness": 128,
                                            "color_temp_kelvin": 2700, "hs_color": [28, 65], "min_color_temp_kelvin": 2200, "max_color_temp_kelvin": 6500])
        XCTAssertEqual(lamp?.level?.value, 50)
        XCTAssertEqual(lamp?.color, HouseColor(hasColor: true, hasWhites: true, hue: 28, saturation: 65, kelvin: 2700, whites: 2200...6500, isWhite: true))
        XCTAssertEqual(device("light.a", "on", ["supported_color_modes": ["brightness"], "brightness": 1])?.level?.value, 1, "faint is not off")
        XCTAssertNil(device("light.a", "on", ["supported_color_modes": ["onoff"]])?.level)
        XCTAssertNil(device("light.a", "off")?.color)
        XCTAssertEqual(device("light.a", "unavailable")?.isReachable, false)
    }

    func testFans() {
        let fan = device("fan.a", "on", ["percentage": 33, "percentage_step": 33.33, "supported_features": 15, "oscillating": true, "direction": "reverse", "preset_modes": ["auto"], "preset_mode": "auto"])
        XCTAssertEqual(fan?.level, HouseLevel(.speed, 33, step: 33.33))
        XCTAssertEqual(fan?.fan, HouseFan(swings: true, isReversed: true, presets: ["auto"], preset: "auto"))
        XCTAssertEqual(fan?.status, "Auto")
        let plain = device("fan.a", "off", ["supported_features": 48])
        XCTAssertNil(plain?.level)
        XCTAssertEqual(plain?.hasControls, false)
    }

    func testTheRest() {
        XCTAssertEqual(device("cover.a", "open", ["current_position": 40, "supported_features": 15, "device_class": "curtain"])?.level?.value, 40)
        XCTAssertEqual(device("cover.a", "closed", ["supported_features": 3, "device_class": "garage"])?.kind, .garage)
        XCTAssertEqual(device("lock.a", "unlocking")?.lock, .unlocking)
        XCTAssertEqual(device("vacuum.a", "docked")?.power, false)
        XCTAssertEqual(device("switch.a", "on", ["device_class": "outlet"])?.kind, .outlet)
        XCTAssertEqual(device("humidifier.a", "on", ["humidity": 45, "min_humidity": 30, "max_humidity": 80])?.level, HouseLevel(.humidity, 45, range: 30...80))
        let player = device("media_player.a", "playing", ["supported_features": 16437, "volume_level": 0.35, "media_title": "Song", "media_artist": "Band", "device_class": "tv"])
        XCTAssertEqual(player?.kind, .television)
        XCTAssertEqual(player?.level?.value, 35)
        XCTAssertEqual(player?.player, HousePlayer(isPlaying: true, title: "Song", artist: "Band", canSkip: true))
        XCTAssertNil(device("media_player.a", "off", ["supported_features": 16437])?.player?.isPlaying, "nothing to play while it is off")
        XCTAssertEqual(device("binary_sensor.a", "on", ["device_class": "smoke"])?.isActive, true)
        XCTAssertNil(device("binary_sensor.a", "on"), "nobody knows what that says")
        XCTAssertNil(device("sensor.a", "230", ["device_class": "voltage"]))
        XCTAssertEqual(device("sensor.a", "unknown", ["device_class": "temperature"])?.status, "–")
        XCTAssertNil(device("sun.sun", "above_horizon"))
    }

    func testThermostats() {
        let heat = device("climate.a", "heat", ["current_temperature": 19.4, "temperature": 21, "min_temp": 5, "max_temp": 30, "target_temp_step": 0.5, "hvac_modes": ["off", "heat", "made_up"], "hvac_action": "heating"])
        XCTAssertEqual(heat?.climate, HouseClimate(current: 19.4, target: 21, range: 5...30, mode: .heat, modes: [.off, .heat], action: .heating))
        let both = device("climate.a", "heat_cool", ["target_temp_low": 19, "target_temp_high": 23, "temperature": .null])
        XCTAssertEqual(both?.climate?.isBetween, true)
        XCTAssertEqual(both?.status, "19–23°")
    }

    func testOnlyTheDifferenceIsSent() {
        var home = HomeAssistant()
        XCTAssertTrue(home.hear(["a": ["light.a": ["s": "on", "a": ["friendly_name": "A", "brightness": 200, "effect": "x"]]]]))
        XCTAssertTrue(home.hear(["c": ["light.a": ["+": ["s": "off", "a": ["brightness": .null]], "-": ["a": ["effect"]]]]]))
        XCTAssertEqual(home.entities["light.a"], HomeEntity("light.a", "off", ["friendly_name": "A", "brightness": .null]))
        XCTAssertFalse(home.hear(["a": ["sun.sun": ["s": "up"]]]), "of no interest to a house")
        XCTAssertTrue(home.hear(["r": ["light.a"]]))
        XCTAssertNil(home.entities["light.a"])
    }

    func testAHouseWithRooms() {
        var home = HomeAssistant()
        home.read(areas: [["area_id": "k", "name": "Kitchen"], ["area_id": "h", "name": "Hall"]], devices: [["id": "d1", "area_id": "k"], ["id": "d2"]],
                  entries: ["entities": [["ei": "light.spots", "di": "d1"], ["ei": "light.moved", "di": "d1", "ai": "h"], ["ei": "switch.led", "ec": 0], ["ei": "switch.hidden", "hb": true], ["ei": "light.loose", "di": "d2"]]])
        _ = home.hear(["a": ["light.spots": ["s": "on", "a": ["friendly_name": "Kitchen Spots"]], "light.moved": ["s": "on"], "switch.led": ["s": "on"], "switch.hidden": ["s": "on"],
                             "light.loose": ["s": "on"], "scene.b": ["s": "x", "a": ["friendly_name": "B"]], "script.a": ["s": "off", "a": ["friendly_name": "A"]], "automation.x": ["s": "on"]]])
        let house = home.house
        XCTAssertEqual(house.rooms.map(\.id), ["k", "h", HomeAssistant.elsewhere])
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: house.devices.map { ($0.id, $0.room) }), ["light.spots": "k", "light.moved": "h", "light.loose": HomeAssistant.elsewhere])
        XCTAssertEqual(house.devices.first { $0.id == "light.spots" }?.name, "Spots")
        XCTAssertEqual(house.scenes.map(\.name), ["A", "B"])
    }

    // MARK: Orders

    private func call(_ order: HouseOrder, _ id: String, _ attributes: [String: JSONValue] = [:]) -> HomeCall? { HomeAssistant.call(order, for: HomeEntity(id, "on", attributes)) }

    func testOrders() {
        XCTAssertEqual(call(.power(false), "light.a"), HomeCall("light", "turn_off"))
        XCTAssertEqual(call(.power(true), "vacuum.a"), HomeCall("vacuum", "start"))
        XCTAssertEqual(call(.power(false), "valve.a"), HomeCall("valve", "close_valve"))
        XCTAssertEqual(call(.level(0.4), "light.a"), HomeCall("light", "turn_on", ["brightness_pct": 1]))
        XCTAssertEqual(call(.level(0), "light.a"), HomeCall("light", "turn_off"))
        XCTAssertEqual(call(.level(66.6), "fan.a"), HomeCall("fan", "set_percentage", ["percentage": 67]))
        XCTAssertEqual(call(.level(35), "media_player.a"), HomeCall("media_player", "volume_set", ["volume_level": 0.35]))
        XCTAssertEqual(call(.level(35), "cover.a"), HomeCall("cover", "set_cover_position", ["position": 35]))
        XCTAssertNil(call(.level(35), "switch.a"))
        XCTAssertEqual(call(.color(hue: 200.4, saturation: 80), "light.a"), HomeCall("light", "turn_on", ["hs_color": [200, 80]]))
        XCTAssertEqual(call(.mode(.heatCool), "climate.a"), HomeCall("climate", "set_hvac_mode", ["hvac_mode": "heat_cool"]))
        XCTAssertEqual(call(.between(19, 23.5), "climate.a"), HomeCall("climate", "set_temperature", ["target_temp_low": 19, "target_temp_high": 23.5]))
        XCTAssertEqual(call(.playing(false), "media_player.a", ["supported_features": 4096]), HomeCall("media_player", "media_stop"))
        XCTAssertEqual(call(.reversed(true), "fan.a"), HomeCall("fan", "set_direction", ["direction": "reverse"]))
    }

    func testALockWithACodeStaysShut() {
        XCTAssertEqual(call(.locked(false), "lock.a"), HomeCall("lock", "unlock"))
        XCTAssertNil(call(.locked(false), "lock.a", ["code_format": "^\\d{4}$"]))
    }
}
