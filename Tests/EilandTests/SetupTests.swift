import Carbon.HIToolbox
import EilandCore
import XCTest
@testable import Eiland

/// The page with choices, without its window.
@MainActor
final class SetupTests: XCTestCase {
    private static let keys = ["followsSound", "everyPlayer", "asksToUpdate", "levelKeys", "keysAreOut", "sawSetup", "askedAbout"]
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("eiland-\(UUID().uuidString)")
        Self.keys.forEach(UserDefaults.standard.removeObject)
    }
    override func tearDown() async throws {
        Self.keys.forEach(UserDefaults.standard.removeObject)
        try? FileManager.default.removeItem(at: folder)
    }

    private func model() -> IslandModel {
        let model = IslandModel(folder: folder)
        model.muted = true
        model.levels.turn = { $0.isEmpty ? 0 : 1 }
        model.levels.register = { _ in true }
        model.levels.startHelper = { nil }
        model.shortcut.register = { _, _ in nil }
        model.shortcut.sinceAnyKey = { 100 }
        model.isAway = { false }
        model.playerInFront.frontApp = { nil }
        model.setup.macOSAsks = { false }
        (model.setup.pace, model.setup.rest) = (0.01, (0.05, 0.05))
        model.wire()
        // Other tests of other copies may write to the same place at the same time.
        let preferences = model.preferences
        (preferences.followsSound, preferences.readsEveryPlayer, preferences.updatesItself, preferences.takesLevels, preferences.sawSetup) = (false, false, true, false, false)
        return model
    }

    /// Waits for it, however busy the machine is.
    private func comes(_ happened: @autoclosure () -> Bool, _ what: String = "", file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<500 where !happened() { try await Task.sleep(for: .seconds(0.01)) }
        XCTAssertTrue(happened(), what, file: file, line: line)
    }

    func testEverySwitchChangesItsOwnSetting() {
        let model = model()
        model.expand(.setup)
        for choice in SetupChoice.allCases where choice != .levels {
            let before = SetupChoice.allCases.map(model.isOn), index = SetupChoice.allCases.firstIndex(of: choice)!
            model.choose(choice, !before[index])
            var expected = before
            expected[index].toggle()
            XCTAssertEqual(SetupChoice.allCases.map(model.isOn), expected, "\(choice)")
            XCTAssertFalse(model.hasFailed(choice))
        }
        model.collapse()
        XCTAssertTrue(model.preferences.followsSound && model.preferences.readsEveryPlayer && !model.preferences.updatesItself, "closing the page keeps what was chosen")
    }

    func testASwitchThatGoesBackSaysSo() {
        let model = model()
        model.expand(.setup)
        // Without a helper that gives them back, the keys stay with macOS.
        model.choose(.levels, true)
        XCTAssertFalse(model.isOn(.levels))
        XCTAssertTrue(model.hasFailed(.levels))
        XCTAssertTrue(model.alerts.isEmpty, "the page itself says so")
        model.choose(.sound, true)
        XCTAssertFalse(model.hasFailed(.sound))
        // Someone says no to macOS.
        model.setFollowsSound(false)
        XCTAssertTrue(model.hasFailed(.sound))
        model.collapse()
        model.expand(.setup)
        XCTAssertFalse(model.hasFailed(.sound), "the next time that is no news any more")
    }

    func testStaysWhileMacOSMayBeAsking() async throws {
        let model = model()
        model.expand(.setup)
        model.setHovering(true)
        model.setHovering(false)
        try await Task.sleep(for: .seconds(0.9))
        XCTAssertEqual(model.page, .setup, "the pointer may go anywhere")
        model.choose(.sound, true)
        model.clickedBeside()
        XCTAssertEqual(model.page, .setup)
        model.choose(.sound, false)
        model.clickedBeside()
        XCTAssertNil(model.page)
        model.expand(.home)
        model.clickedBeside()
        XCTAssertNil(model.page, "every other page closes as it did")
    }

    func testAPageThatWasOpenBeforeDoesNotTakeItAlong() async throws {
        let model = model()
        model.expand(.home)
        model.setHovering(true)
        // The pointer leaves for the menu, and that is where the page is chosen.
        model.menuOpen = true
        model.setHovering(false)
        model.expand(.setup)
        model.menuOpen = false
        try await Task.sleep(for: .seconds(1.2))
        XCTAssertEqual(model.page, .setup)
    }

    func testComesOnceAndCountsAsSeen() async throws {
        let model = model()
        model.planSetup(isNew: true)
        try await comes(model.page == .setup)
        XCTAssertTrue(model.preferences.sawSetup)
        XCTAssertTrue(Preferences().sawSetup, "also after a restart")
        XCTAssertTrue(model.preferences.asked.contains(.levels), "the same question does not come as an alert too")
        model.collapse()
        model.planSetup(isNew: true)
        model.planSetup(isNew: false)
        try await Task.sleep(for: .seconds(0.4))
        XCTAssertNil(model.page)
        XCTAssertNil(model.alert)
    }

    func testAnOlderVersionGetsAnAlert() async throws {
        let model = model()
        model.planSetup(isNew: false)
        try await comes(model.alert?.kind == .setup)
        XCTAssertNil(model.page)
        XCTAssertTrue(model.preferences.sawSetup)
        model.clickAlert()
        XCTAssertEqual(model.page, .setup)
        XCTAssertNil(model.alert)
        // Behind a timer that rings, and in the meantime someone found the page in the menu.
        model.collapse()
        model.tellSetup()
        model.timer.onFinish(60, Date())
        model.expand(.setup)
        XCTAssertFalse(model.alerts.contains { $0.kind == .setup })
    }

    func testTheWelcomeLeadsToIt() {
        let model = model()
        model.pretendWelcome()
        model.clickAlert()
        XCTAssertEqual(model.page, .setup)
        model.collapse()
        model.pretendWelcome()
        model.swipe(.down)
        XCTAssertEqual(model.page, .setup, "in whatever way it is opened")
    }

    func testWhatIsMoreImportant() {
        let model = model()
        XCTAssertTrue(model.isQuiet)
        func disturbs(_ what: String, _ begin: () -> Void, _ end: () -> Void) {
            begin()
            XCTAssertFalse(model.isQuiet, what)
            end()
            XCTAssertTrue(model.isQuiet, "after \(what)")
        }
        disturbs("an open page", { model.expand(.home) }, { model.collapse() })
        disturbs("an alert", { model.linkFailed("") }, { model.alert.map { model.dismiss($0.id) } })
        disturbs("a timer that rings", { model.timer.onFinish(60, Date()) }, { model.ringing.map { model.dismiss($0.id) } })
        disturbs("a round of focus", { model.timer.start(1500, .focus(round: 1)) }, { model.timer.cancel() })
        disturbs("a microphone", { model.privacy.pretend(microphone: ["Browser"]) }, { model.privacy.pretend(microphone: []) })
        disturbs("a camera", { model.privacy.pretend(microphone: [], camera: true) }, { model.privacy.pretend(microphone: []) })
        disturbs("nobody there", { model.isAway = { true } }, { model.isAway = { false } })
        disturbs("a film", { model.setup.isCovered = { true } }, { model.setup.isCovered = { false } })
        disturbs("a question of macOS", { model.setup.macOSAsks = { true } }, { model.setup.macOSAsks = { false } })
        disturbs("the pointer", { model.setHovering(true) }, { model.setHovering(false) })
        disturbs("the menu", { model.menuOpen = true }, { model.menuOpen = false })
        disturbs("the lock screen", { model.screenLocked() }, { model.sessionReturned(); model.alert.map { model.dismiss($0.id) } })
        model.timer.start(300)
        XCTAssertTrue(model.isQuiet, "an ordinary timer is no reason to wait")
        model.timer.cancel()
    }

    func testTheKeysOfThePageAreOnlyTakenThere() {
        let model = model()
        var held: Set<ShortcutKeys.Key> = [], modifiers: [ShortcutKeys.Key: Int] = [:]
        model.shortcut.register = { key, modifier in
            held.insert(key)
            modifiers[key] = modifier
            return OpaquePointer(bitPattern: Int(key.rawValue) * 16)
        }
        model.shortcut.unregister = { reference in held = held.filter { OpaquePointer(bitPattern: Int($0.rawValue) * 16) != reference } }
        let steps: Set<ShortcutKeys.Key> = [.up, .down, .tab, .back]
        model.expand(.setup)
        XCTAssertTrue(held.isEmpty, "opened with the pointer, the keyboard belongs to someone else")
        model.shortcut.touched(.open, down: true)
        XCTAssertEqual(held, steps.union([.left, .right, .press, .close]))
        XCTAssertEqual(modifiers[.back], shiftKey)
        XCTAssertEqual(modifiers[.tab], 0)
        model.shortcut.touched(.open, down: true)
        XCTAssertNotEqual(model.page, .setup)
        XCTAssertTrue(held.isDisjoint(with: steps), "on every other page they go back")
        XCTAssertTrue(held.contains(.left))
        model.shortcut.touched(.close, down: true)
        XCTAssertTrue(held.isEmpty)
    }

    func testTheKeysWalkInACircle() {
        let model = model()
        model.expand(.setup)
        model.shortcut.touched(.open, down: true)
        var seen: [Setup.Stop] = []
        for _ in Setup.stops { model.setup.stop.map { seen.append($0) }; model.shortcut.touched(.down, down: true) }
        XCTAssertEqual(seen, Setup.stops)
        XCTAssertEqual(model.setup.stop, .choice(.sound))
        model.shortcut.touched(.press, down: true)
        XCTAssertTrue(model.preferences.followsSound)
        model.shortcut.touched(.back, down: true)
        model.shortcut.touched(.press, down: true)
        XCTAssertNil(model.page, "the last one is the button")
    }

    func testNobodyIsInterested() async throws {
        let model = model()
        model.setup.patience = 0.1
        model.expand(.setup)
        try await comes(model.page == nil)
        // Nobody there at all: then it waits.
        model.isAway = { true }
        model.expand(.setup)
        try await Task.sleep(for: .seconds(0.5))
        XCTAssertEqual(model.page, .setup)
        model.isAway = { false }
        try await comes(model.page == nil)
    }
}
