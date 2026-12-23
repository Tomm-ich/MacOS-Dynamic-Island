import EilandCore
import XCTest
@testable import Eiland

/// Keys, a screen and speakers that do not exist, and frames that come when the test says so.
@MainActor
final class LevelMotionTests: XCTestCase {
    private var folder: URL!
    private var model: IslandModel!
    private var volume: Double? = 0.5, silent: Bool? = false, light: Double? = 0.5
    private var written: [Double] = [], device: UInt32 = 4_000_000_001
    private var onFrame: (@MainActor (Double) -> Void)?

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("eiland-\(UUID().uuidString)")
        model = IslandModel(folder: folder)
        model.muted = true
        model.levels.turn = { _ in 1 }
        model.levels.register = { _ in true }
        model.shortcut.register = { _, _ in nil }
        model.isAway = { false }
        model.awake.hold = { _ in 7 }
        model.awake.letGo = { _ in }
        model.playerInFront.frontApp = { nil }
        model.firstIcon = 400
        model.wire()
        (volume, silent, light, written, device, onFrame) = (0.5, false, 0.5, [], 4_000_000_001, nil)
        model.audio.output = { [unowned self] in device }
        model.audio.readVolume = { [unowned self] _ in volume }
        model.audio.writeVolume = { [unowned self] in volume = $1; written.append($1); return true }
        model.audio.isMuted = { [unowned self] _ in silent }
        model.audio.writeMute = { [unowned self] in silent = $1; return true }
        model.audio.isWireless = { _ in false }
        model.audio.outputChanged(announce: false)
        model.backlight.read = { [unowned self] in light }
        model.backlight.write = { [unowned self] in light = $0; written.append($0); return true }
        model.levels.rhythm = { (0.1, 1.0 / 12) }
        model.levelMotion.isCalm = { false }
        model.levelMotion.everyFrame = { [unowned self] _, onFrame in
            self.onFrame = onFrame
            return { [unowned self] in self.onFrame = nil }
        }
    }
    override func tearDown() async throws {
        model.levels.stop()
        model = nil
        try? FileManager.default.removeItem(at: folder)
    }

    private func frames(_ count: Int, _ each: () -> Void = {}) { for _ in 0..<count { onFrame?(1.0 / 120); each() } }
    private func down(_ key: LevelKey, _ modifier: Int = 0) { model.levels.pressed(key.rawValue * 8 + modifier, down: true) }
    private func up(_ key: LevelKey, _ modifier: Int = 0) { model.levels.pressed(key.rawValue * 8 + modifier, down: false) }
    private func tap(_ key: LevelKey, _ modifier: Int = 0) { down(key, modifier); up(key, modifier) }
    private var shown: Level? { if case .level(let level) = model.alert?.kind { level } else { nil } }
    private func comes(_ what: String, within seconds: Double = 5, _ happened: () -> Bool) async {
        let start = Date()
        while !happened(), Date().timeIntervalSince(start) < seconds { try? await Task.sleep(for: .seconds(0.01)) }
        XCTAssertTrue(happened(), what)
    }
    private func hold(_ key: LevelKey, _ modifier: Int = 0) async {
        down(key, modifier)
        // The first step is nearly over by then.
        frames(36)
        await comes("counts as held") { model.levels.isHeld }
    }

    func testAPressIsOneStepAtOnce() {
        tap(.volumeUp)
        XCTAssertEqual(written, [0.5625])
        XCTAssertEqual(shown?.value, 0.5625)
        // The bar goes there by itself, and does not touch the sound again.
        XCTAssertEqual(model.levelMotion.glide.place, 0.5)
        frames(120)
        XCTAssertEqual(model.levelMotion.glide.place, 0.5625)
        XCTAssertNil(onFrame, "nothing runs once it is there")
        XCTAssertEqual(written, [0.5625])
        for _ in 0..<5 { tap(.volumeDown); frames(4) }
        XCTAssertEqual(volume, 0.25)
        tap(.volumeUp, 5)
        XCTAssertEqual(volume, 0.265625)
        tap(.brightnessUp)
        XCTAssertEqual(light, 0.5625)
        XCTAssertEqual(shown?.isBrightness, true)
    }

    func testAHeldKeyGlides() async {
        for (key, end) in [(LevelKey.volumeUp, 1.0), (.volumeDown, 0), (.brightnessUp, 1), (.brightnessDown, 0)] {
            (volume, light, written) = (0.5, 0.5, [])
            await hold(key)
            let first = key.rawValue % 2 == 0 ? 0.5625 : 0.4375
            XCTAssertEqual(written, [first], "one step at first: \(key)")
            let alert = model.alert?.id
            var count = 0
            // Until just before the end.
            frames(48) { count += 1 }
            XCTAssertLessThanOrEqual(written.count, count / 2 + 2, "sixty times a second at most")
            XCTAssertGreaterThan(written.count, 15)
            for (a, b) in zip(written, written.dropFirst()) {
                XCTAssertGreaterThan((b - a) * (end - 0.5), 0, "always the same way")
                XCTAssertLessThan(abs(b - a), 0.015, "in small steps")
            }
            let there = written.last ?? 0
            up(key)
            frames(120)
            let now = (key == .volumeUp || key == .volumeDown ? volume : light) ?? 0
            XCTAssertEqual(now * 16, (now * 16).rounded(), "a whole step: \(now)")
            XCTAssertLessThan(abs(now - there), 0.11)
            XCTAssertEqual(shown?.value, now)
            XCTAssertEqual(model.levelMotion.glide.place, now)
            XCTAssertEqual(model.alert?.id, alert, "the same bar all the time")
            XCTAssertNil(onFrame)
        }
    }

    func testAllTheWay() async {
        await hold(.volumeDown)
        frames(200)
        XCTAssertEqual(volume, 0)
        XCTAssertEqual(shown?.off, true)
        XCTAssertEqual(shown?.symbol, "speaker.slash.fill")
        let count = written.count
        up(.volumeDown)
        frames(60)
        XCTAssertEqual(written.count, count, "nothing after that")
        await hold(.volumeUp)
        XCTAssertEqual(shown?.off, false)
        frames(200)
        XCTAssertEqual(volume, 1)
        up(.volumeUp)
        // Pressed on: the end gives way, and the sound stays.
        frames(200)
        tap(.volumeUp)
        XCTAssertEqual(volume, 1)
        frames(8)
        XCTAssertGreaterThan(model.levelMotion.glide.give, 0.005)
        frames(200)
        XCTAssertEqual(model.levelMotion.glide.give, 0)
    }

    func testTheNextPressCountsFromWhereItLands() async {
        await hold(.volumeUp)
        frames(30)
        up(.volumeUp)
        let goal = model.levelMotion.glide.goal
        frames(3)
        XCTAssertNotEqual(volume, goal, "still on its way")
        tap(.volumeUp)
        XCTAssertEqual(volume, goal + 1.0 / 16)
        frames(120)
        XCTAssertEqual(volume, goal + 1.0 / 16)
        // And the other thing has nothing to do with it.
        await hold(.volumeDown)
        frames(20)
        up(.volumeDown)
        let landed = model.levelMotion.glide.goal
        tap(.brightnessUp)
        XCTAssertEqual(volume, landed)
        XCTAssertEqual(light, 0.5625)
    }

    func testAnotherKeyTakesOver() async {
        await hold(.volumeUp)
        frames(20)
        down(.volumeDown)
        let there = volume
        // The first one comes up only now. That does not stop the second.
        up(.volumeUp)
        await comes("the second is held") { model.levels.isHeld }
        frames(30)
        XCTAssertLessThan(volume ?? 1, there ?? 0)
        up(.volumeDown)
        XCTAssertFalse(model.levels.isHeld)
    }

    func testAReleaseThatGetsLost() async {
        model.levels.rhythm = { (0.1, 0.05) }
        await hold(.volumeUp)
        frames(300)
        XCTAssertEqual(volume, 1, "no further than all the way")
        await comes("ends by itself", within: 8) { !model.levels.isHeld }
    }

    func testOnAnotherDeviceItStops() async {
        await hold(.volumeUp)
        frames(10)
        let there = volume
        device = 4_000_000_002
        volume = 0.1
        frames(60)
        XCTAssertEqual(volume, 0.1, "headphones do not get the level of the speakers")
        XCTAssertEqual(model.levelMotion.glide.place, there ?? 0, accuracy: 0.01)
        up(.volumeUp)
        frames(60)
        XCTAssertEqual(volume, 0.1)
    }

    func testABusyMacDoesNotLeap() async {
        await hold(.volumeUp)
        frames(20)
        let there = volume ?? 0
        onFrame?(5)
        XCTAssertLessThan(volume ?? 1, there + 0.1)
        up(.volumeUp)
    }

    /// Someone unplugs the screen of the island, or it falls asleep, while the bar moves. The clock of that screen never ticks again.
    func testAScreenThatWentAwayDoesNotStopTheBarForGood() async {
        var clocks = 0, ended = 0
        model.levelMotion.everyFrame = { [unowned self] _, onFrame in
            clocks += 1
            self.onFrame = onFrame
            return { ended += 1 }
        }
        await hold(.volumeUp)
        frames(10)
        up(.volumeUp)
        XCTAssertNotEqual(volume, model.levelMotion.glide.goal, "still on its way")
        onFrame = nil
        try? await Task.sleep(for: .seconds(LevelMotion.patience + 0.1))
        tap(.volumeUp)
        XCTAssertEqual(clocks, 2, "another clock")
        XCTAssertEqual(ended, 1, "and only one at a time")
        frames(200)
        XCTAssertEqual(model.levelMotion.glide.place, volume, "the bar is where the sound is")
        XCTAssertEqual(ended, 2)
        // It goes away while the key is down. Then letting go still brings it to a whole step.
        await hold(.volumeDown)
        frames(10)
        onFrame = nil
        try? await Task.sleep(for: .seconds(LevelMotion.patience + 0.1))
        up(.volumeDown)
        frames(200)
        XCTAssertEqual((volume ?? 0) * 16, ((volume ?? 0) * 16).rounded())
        XCTAssertEqual(shown?.value, volume)
        XCTAssertEqual(clocks, 4)
        XCTAssertEqual(ended, 4)
    }

    /// The same, and by the next key someone has turned the sound down in another way. It must not become loud all at once.
    func testWhatWasOnItsWayLongAgoIsForgotten() async {
        await hold(.volumeUp)
        frames(20)
        up(.volumeUp)
        frames(2)
        onFrame = nil
        try? await Task.sleep(for: .seconds(LevelMotion.patience + 0.1))
        volume = 0.125
        written = []
        tap(.volumeUp)
        XCTAssertEqual(written, [0.1875], "one step from where the sound is now")
    }

    func testItStaysAsLongAsTheKeyIsDown() async {
        await hold(.volumeUp)
        try? await Task.sleep(for: .seconds(2))
        XCTAssertNotNil(shown)
        up(.volumeUp)
        XCTAssertNotNil(shown)
        await comes("and goes soon after that") { model.alert == nil }
    }

    func testBehindAnOpenPage() async {
        model.expand(.home)
        await hold(.volumeUp)
        frames(40)
        up(.volumeUp)
        frames(60)
        XCTAssertEqual(model.page, .home)
        XCTAssertTrue(model.alerts.isEmpty)
        XCTAssertGreaterThan(volume ?? 0, 0.7)
        XCTAssertEqual((volume ?? 0) * 16, ((volume ?? 0) * 16).rounded())
    }

    func testWithoutALevelNothingGlides() async {
        volume = nil
        await hold(.volumeUp)
        frames(30)
        XCTAssertTrue(written.isEmpty)
        XCTAssertNotNil(shown)
        XCTAssertNil(shown?.value)
        up(.volumeUp)
        XCTAssertNil(shown?.value)
        // Whoever turned off the repeating of keys gets one step.
        volume = 0.5
        model.levels.rhythm = { (0.1, 4000) }
        down(.volumeUp)
        try? await Task.sleep(for: .seconds(0.5))
        XCTAssertFalse(model.levels.isHeld)
        XCTAssertEqual(written, [0.5625])
    }
}
