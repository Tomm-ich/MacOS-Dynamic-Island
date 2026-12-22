@testable import EilandCore
import XCTest

final class LevelTests: XCTestCase {
    private func pair(_ from: Int, _ to: Int) -> KeyMap.Pair { [KeyMap.source: from, KeyMap.target: to] }

    func testKeysGoAndComeBack() {
        let turned = KeyMap.with(LevelKey.volume, in: [])
        XCTAssertEqual(turned, [pair(0xC000000E2, 0x70000006B), pair(0xC000000EA, 0x70000006C), pair(0xC000000E9, 0x70000006D)])
        XCTAssertEqual(KeyMap.with(LevelKey.volume, in: turned), turned)
        XCTAssertEqual(KeyMap.with([], in: turned), [])
        let all = KeyMap.with(Set(LevelKey.allCases), in: turned)
        XCTAssertTrue(all.contains(pair(0xFF00000004, 0x70000006F)), "brightness of the built-in keyboard")
        XCTAssertEqual(KeyMap.with([], in: all), [])
    }

    func testWhatSomeoneSetUpStays() {
        // Caps Lock as Escape, and the mute key as F13.
        let own = [pair(0x700000039, 0x700000029), pair(0xC000000E2, 0x700000068)]
        let turned = KeyMap.with(LevelKey.volume, in: own)
        XCTAssertEqual(Array(turned.prefix(2)), own)
        XCTAssertEqual(turned.filter { $0[KeyMap.source] == 0xC000000E2 }.count, 1)
        XCTAssertEqual(KeyMap.with([], in: turned), own)
    }

    func testEveryKeyHasItsOwnPlace() {
        XCTAssertEqual(LevelKey.allCases.map(\.standIn), [0x70000006B, 0x70000006C, 0x70000006D, 0x70000006E, 0x70000006F])
        XCTAssertEqual(Set(LevelKey.allCases.map(\.keyCode)).count, 5)
        XCTAssertEqual(Set(LevelKey.allCases.flatMap(\.usages)).count, 9)
    }

    func testSteps() {
        XCTAssertEqual(LevelStep.next(0.5, up: true), 0.5625)
        XCTAssertEqual(LevelStep.next(0.5, up: false), 0.4375)
        // From in between to the next whole step, not past it.
        XCTAssertEqual(LevelStep.next(0.52, up: true), 0.5625)
        XCTAssertEqual(LevelStep.next(0.52, up: false), 0.5)
        // What a device makes of it is never exact.
        XCTAssertEqual(LevelStep.next(0.4999, up: true), 0.5625)
        XCTAssertEqual(LevelStep.next(0.5, up: true, fine: true), 0.515625)
        XCTAssertEqual(LevelStep.next(1, up: true), 1)
        XCTAssertEqual(LevelStep.next(0, up: false), 0)
        // Devices that round to so many levels still get all the way, up and down.
        for levels in [16.0, 100, 127] {
            var at = 0.0
            for _ in 0..<16 { at = (LevelStep.next(at, up: true) * levels).rounded() / levels }
            XCTAssertEqual(at, 1)
            for _ in 0..<16 { at = (LevelStep.next(at, up: false) * levels).rounded() / levels }
            XCTAssertEqual(at, 0)
        }
        var level = 0.0, count = 0
        while level < 1 { level = LevelStep.next(level, up: true); count += 1 }
        XCTAssertEqual(count, 16)
    }

    func testWhatShowsTwice() {
        func system(_ major: Int, _ minor: Int) -> [Duplicate] {
            Duplicate.allCases.filter { $0.exists(on: .init(majorVersion: major, minorVersion: minor, patchVersion: 0)) }
        }
        XCTAssertEqual(system(14, 4), [.levels])
        XCTAssertEqual(system(27, 2), [.headphones, .levels])
        XCTAssertEqual(system(27, 3), [.music, .headphones, .levels])
        XCTAssertEqual(system(28, 0), [.music, .headphones, .levels])
        XCTAssertTrue(Duplicate.popsUp(for: "AirPods Pro of someone"))
        XCTAssertFalse(Duplicate.popsUp(for: "JBL Flip 6"))
        XCTAssertEqual(LiveActivitySwitches.showsPlayer(["com.apple.MediaRemoteUIService": 1]), true)
        XCTAssertEqual(LiveActivitySwitches.showsPlayer(["com.apple.MediaRemoteUIService": false]), false)
        XCTAssertNil(LiveActivitySwitches.showsPlayer(["com.apple.other": true]))
        XCTAssertNil(LiveActivitySwitches.showsPlayer(nil))
    }
}
