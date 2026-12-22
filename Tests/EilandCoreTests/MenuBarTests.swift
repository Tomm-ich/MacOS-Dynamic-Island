import EilandCore
import XCTest

final class MenuBarTests: XCTestCase {
    // MARK: Room among the icons

    /// Where the icons end, « included, with the spacer at a preferred position. As measured on macOS 27.3.
    private func measured(_ position: CGFloat) -> CGFloat {
        switch position {
        case 400...: 605
        case 270...: 567
        case 200...: 362
        default: 211
        }
    }

    private func search(_ wanted: CGFloat, known: CGFloat? = nil, reach: (CGFloat) -> CGFloat) -> (places: [CGFloat], reach: CGFloat) {
        let notch: CGFloat = 663.5
        var search = SpacerSearch(target: notch - wanted, decent: notch - 46, start: known ?? SpacerSearch.start(target: notch - wanted, offset: 133))
        var places = [search.position]
        while search.moves(after: reach(search.position)) { places.append(search.position) }
        return (places, reach(search.position))
    }

    func testSpacerGoesNoFurtherThanNeeded() {
        // One side of the closed island: the first icon is enough.
        XCTAssertEqual(search(48, reach: measured).places.count, 1)
        XCTAssertEqual(search(48, reach: measured).reach, 605)
        // With a circle: one more icon, from the left to the right, so nothing comes back in between.
        let circle = search(84, reach: measured)
        XCTAssertEqual(circle.reach, 567)
        XCTAssertEqual(circle.places, circle.places.sorted(by: >))
        // The next time it goes there at once.
        XCTAssertEqual(search(84, known: circle.places.last, reach: measured).places, [circle.places.last])
    }

    func testSpacerSparesAWideIcon() {
        // The third icon is 205 points wide, and there is room for one side already.
        let much = search(130, reach: measured)
        XCTAssertEqual(much.reach, 567)
        // But without any room at all it has to go.
        XCTAssertEqual(search(84, reach: { $0 > 300 ? 640 : 362 }).reach, 362)
    }

    func testSpacerGivesUp() {
        let never = search(84, reach: { _ in 640 })
        XCTAssertLessThanOrEqual(never.places.count, 8)
        XCTAssertTrue(never.places.allSatisfy { $0 >= 0 })
        XCTAssertEqual(Set(never.places).count, never.places.count)
    }

    func testWantedRoomShowsEverythingInFull() {
        for (trailing, bubbles, dot) in [(38.0, 0, false), (38, 1, false), (62, 1, true), (38, 2, false), (0, 0, true)] as [(CGFloat, Int, Bool)] {
            let room = StripLayout.wanted(trailing: trailing, bubbles: bubbles, bubbleSize: 27, dot: dot)
            let strip = StripLayout.fit(leading: 38, trailing: trailing, minimalLeading: 38, bubbles: bubbles, bubbleSize: 27, dot: dot, room: room)
            XCTAssertEqual(strip.bubbles, bubbles)
            XCTAssertEqual(strip.trailing, trailing)
            XCTAssertEqual(strip.minimal, false)
            XCTAssertEqual(strip.dot, dot ? .trailing : .none)
        }
        XCTAssertEqual(StripLayout.wanted(trailing: 0, bubbles: 0, bubbleSize: 27, dot: false), 0)
    }

    // MARK: Making way for a menu

    private let near = Retreat.Place.menuBar(near: true, x: -160), far = Retreat.Place.menuBar(near: false, x: 500)

    func testRetreatsForAPress() {
        var retreat = Retreat()
        retreat.pressed(.elsewhere)
        XCTAssertFalse(retreat.isActive)
        retreat.pressed(.island)
        XCTAssertFalse(retreat.isActive)
        retreat.pressed(far)
        XCTAssertTrue(retreat.isActive)
        // As long as the pointer is in the menu bar, however long that is.
        retreat.update(far, menuOpen: { XCTFail("asked for nothing"); return false }, now: 100)
        XCTAssertTrue(retreat.isActive)
        // In the menu that opened.
        for now in [101.0, 102, 110] { retreat.update(.elsewhere, menuOpen: { true }, now: now) }
        XCTAssertTrue(retreat.isActive)
        retreat.update(.elsewhere, menuOpen: { false }, now: 111)
        retreat.update(.elsewhere, menuOpen: { false }, now: 111.4)
        XCTAssertTrue(retreat.isActive)
        retreat.update(.elsewhere, menuOpen: { false }, now: 111.5)
        XCTAssertFalse(retreat.isActive)
        XCTAssertTrue(retreat.isIdle)
    }

    func testTheWaitStartsAgain() {
        var retreat = Retreat()
        retreat.pressed(near)
        retreat.update(.elsewhere, menuOpen: { false }, now: 1)
        retreat.update(near, menuOpen: { false }, now: 1.4)
        retreat.update(.elsewhere, menuOpen: { false }, now: 1.6)
        retreat.update(.elsewhere, menuOpen: { false }, now: 2)
        XCTAssertTrue(retreat.isActive)
        // A menu that opens after all.
        retreat.update(.elsewhere, menuOpen: { true }, now: 2.05)
        retreat.update(.elsewhere, menuOpen: { false }, now: 3)
        XCTAssertTrue(retreat.isActive)
        retreat.update(.elsewhere, menuOpen: { false }, now: 3.5)
        XCTAssertFalse(retreat.isActive)
    }

    func testRetreatsForAPointerAtRest() {
        var retreat = Retreat()
        retreat.update(near, menuOpen: { false }, now: 0)
        XCTAssertFalse(retreat.isIdle)
        retreat.update(.menuBar(near: true, x: -155), menuOpen: { false }, now: 0.2)
        XCTAssertFalse(retreat.isActive)
        retreat.update(near, menuOpen: { false }, now: 0.25)
        XCTAssertTrue(retreat.isActive)

        // Further away, and below the menu bar, nothing happens.
        retreat.stop()
        for now in stride(from: 1.0, to: 3, by: 0.1) {
            retreat.update(far, menuOpen: { false }, now: now)
            XCTAssertTrue(retreat.isIdle)
            retreat.update(.elsewhere, menuOpen: { false }, now: now)
            XCTAssertTrue(retreat.isIdle)
        }
    }

    func testStaysForAPointerOnItsWay() {
        // Slowly through the menu bar to the island, and then resting on it.
        var retreat = Retreat()
        for step in 0...20 { retreat.update(.menuBar(near: true, x: -220 + CGFloat(step) * 4), menuOpen: { false }, now: Double(step) * 0.08) }
        XCTAssertFalse(retreat.isActive)
        for step in 0...20 { retreat.update(.island, menuOpen: { false }, now: 2 + Double(step)) }
        XCTAssertTrue(retreat.isIdle)
    }

    func testStaysWhenTheIslandShrinksUnderThePointer() {
        // A circle on the left was swiped away.
        var retreat = Retreat()
        retreat.update(.island, menuOpen: { false }, now: 0)
        for now in [0.1, 0.5, 5] { retreat.update(near, menuOpen: { false }, now: now) }
        XCTAssertTrue(retreat.isIdle)
        // Only once the pointer goes somewhere by itself.
        for now in [6.0, 6.3] { retreat.update(.menuBar(near: true, x: -190), menuOpen: { false }, now: now) }
        XCTAssertTrue(retreat.isActive)
    }

    func testTheNotchBringsItBackAtOnce() {
        var retreat = Retreat()
        retreat.pressed(near)
        // Not while a menu is open: then the pointer only passes by.
        retreat.update(.island, menuOpen: { true }, now: 1)
        XCTAssertTrue(retreat.isActive)
        retreat.update(.island, menuOpen: { false }, now: 1.1)
        XCTAssertFalse(retreat.isActive)
    }
}
