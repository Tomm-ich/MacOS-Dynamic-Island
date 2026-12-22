import EilandCore
import XCTest

/// How small the closed island can be, where it stands on which screen, and whether words can be read on it.
final class LookTests: XCTestCase {
    // MARK: Small

    func testSmallIsAlwaysOnlyTheEssence() {
        for room in stride(from: CGFloat(0), through: 400, by: 4) {
            for bubbles in 0...2 {
                for (dot, centered) in [(false, false), (true, false), (false, true), (true, true)] {
                    let strip = StripLayout.fit(leading: 40, trailing: 60, minimalLeading: 38, bubbles: bubbles, bubbleSize: 28, dot: dot,
                                                room: room, minimalRoom: centered ? room + 31 : nil, centered: centered, small: true)
                    XCTAssertTrue(strip.minimal)
                    XCTAssertEqual([strip.leading, strip.trailing], [38, 0])
                    XCTAssertLessThanOrEqual(strip.bubbles + strip.leftBubbles, 1)
                    XCTAssertEqual(strip.dot != .none, dot, "The dot is about privacy, so it always shows")
                }
            }
        }
        // Even without any room on the right, a second activity still shows beside a notch.
        XCTAssertEqual(StripLayout.fit(leading: 40, trailing: 60, minimalLeading: 38, bubbles: 2, bubbleSize: 28, dot: false, room: 0, small: true).leftBubbles, 1)
    }

    func testWithoutTheSwitchNothingChanges() {
        for room in stride(from: CGFloat(0), through: 400, by: 4) {
            let strip = StripLayout.fit(leading: 40, trailing: 60, minimalLeading: 38, bubbles: 2, bubbleSize: 28, dot: false, room: room)
            XCTAssertEqual(strip, .fit(leading: 40, trailing: 60, minimalLeading: 38, bubbles: 2, bubbleSize: 28, dot: false, room: room, small: false))
        }
    }

    func testALoosePillSharesItsCirclesWithTheOtherSide() {
        XCTAssertEqual(StripLayout.wanted(trailing: 0, bubbles: 1, bubbleSize: 24, dot: false, share: 0.5), 24)
        XCTAssertEqual(StripLayout.wanted(trailing: 0, bubbles: 1, bubbleSize: 24, dot: true, share: 0.5), 30)
        // Exactly the room in which it then fits.
        let strip = StripLayout.fit(leading: 38, trailing: 38, minimalLeading: 38, bubbles: 1, bubbleSize: 24, dot: false, room: 0, minimalRoom: 24, centered: true, small: true)
        XCTAssertEqual(strip.bubbles, 1)
        XCTAssertEqual(strip.slack, 0)
    }

    // MARK: Screens

    private let laptop = Display(id: "laptop", frame: CGRect(x: 0, y: 0, width: 1512, height: 982), bar: 33, notch: CGSize(width: 185, height: 32))
    private let desk = Display(id: "desk", frame: CGRect(x: 1512, y: -300, width: 2560, height: 1440), bar: 30)

    func testTheNotchDecidesTheMeasures() {
        XCTAssertEqual(laptop.metrics(), NotchMetrics(width: 185, height: 32, floating: false, barHeight: 33))
        XCTAssertEqual(laptop.metrics(floating: true), NotchMetrics(width: 100, height: 24, floating: true, topInset: 3, barHeight: 33))
        XCTAssertEqual(desk.metrics(), NotchMetrics(width: 100, height: 24, floating: true, topInset: 3, barHeight: 30))
        // A menu bar that hides by itself, and the low one of an older Mac.
        for bar in [CGFloat(0), 24] {
            var low = desk
            low.bar = bar
            XCTAssertEqual(low.metrics(), NotchMetrics(width: 100, height: 18, floating: true, topInset: 3, barHeight: 24))
        }
    }

    func testAlwaysInTheMiddleOfItsOwnScreen() {
        let size = CGSize(width: 860, height: 400)
        XCTAssertEqual(laptop.place(for: size), CGRect(x: 326, y: 582, width: 860, height: 400))
        XCTAssertEqual(desk.place(for: size), CGRect(x: 2362, y: 740, width: 860, height: 400))
        // Left of and below the main screen, with an odd width. AppKit rounds down, and so does this.
        let odd = Display(id: "odd", frame: CGRect(x: -1707, y: -960, width: 1707, height: 960), bar: 24)
        XCTAssertEqual(odd.place(for: size), CGRect(x: -1284, y: -400, width: 860, height: 400))
        XCTAssertFalse(laptop.frame.intersects(odd.place(for: size)))
    }

    func testWhichScreen() {
        XCTAssertEqual(ScreenChoice.pick(from: [desk, laptop], chosen: nil)?.id, "laptop")
        XCTAssertEqual(ScreenChoice.pick(from: [laptop, desk], chosen: "desk")?.id, "desk")
        XCTAssertEqual(ScreenChoice.pick(from: [laptop], chosen: "desk")?.id, "laptop")
        XCTAssertEqual(ScreenChoice.pick(from: [desk], chosen: nil)?.id, "desk")
        XCTAssertNil(ScreenChoice.pick(from: [], chosen: "desk"))
    }

    func testAFilmCoversTheWholeScreen() {
        // The window list counts down from the top of the main screen, which is the laptop here.
        XCTAssertTrue(laptop.isCovered(by: CGRect(x: 0, y: 0, width: 1512, height: 982), mainTop: 982))
        XCTAssertFalse(laptop.isCovered(by: CGRect(x: 0, y: 33, width: 1512, height: 949), mainTop: 982), "the menu bar is still in sight")
        // The other screen begins 158 points higher.
        let film = CGRect(x: 1512, y: -158, width: 2560, height: 1440)
        XCTAssertTrue(desk.isCovered(by: film, mainTop: 982))
        XCTAssertFalse(laptop.isCovered(by: film, mainTop: 982), "a film on one screen leaves the other alone")
        XCTAssertTrue(laptop.isCovered(by: CGRect(x: -100, y: -200, width: 5000, height: 2000), mainTop: 982))
        XCTAssertFalse(Display(id: "none", frame: .zero, bar: 0).isCovered(by: film, mainTop: 982))
    }

    // MARK: Contrast

    func testContrastAsWCAGCountsIt() {
        let white: Contrast.RGB = (1, 1, 1), black: Contrast.RGB = (0, 0, 0)
        XCTAssertEqual(Contrast.ratio(white, black), 21, accuracy: 0.001)
        XCTAssertEqual(Contrast.ratio(black, white), 21, accuracy: 0.001)
        XCTAssertEqual(Contrast.ratio(white, white), 1, accuracy: 0.001)
        // The well-known lightest grey for words on white.
        let grey = 118.0 / 255
        XCTAssertEqual(Contrast.ratio((grey, grey, grey), white), 4.54, accuracy: 0.01)
        let half = Contrast.mix(white, 0.5, over: black)
        XCTAssertEqual(half.red, 0.5, accuracy: 0.001)
    }
}
