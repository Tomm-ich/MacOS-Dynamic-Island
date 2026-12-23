@testable import EilandCore
import XCTest

final class LevelGlideTests: XCTestCase {
    private let frame = 1.0 / 120

    /// Every frame until it rests, or for so long.
    @discardableResult
    private func run(_ glide: inout LevelGlide, for seconds: Double = 3, _ look: (LevelGlide) -> Void = { _ in }) -> Double {
        var time = 0.0
        while time < seconds, !glide.isResting { glide.advance(by: frame); time += frame; look(glide) }
        return time
    }

    func testAStepIsExactAndSoft() {
        for (from, to) in [(0.5, 0.5625), (0.5, 0.4375), (0.5, 0.515625), (0.9, 1), (0.1, 0)] {
            var glide = LevelGlide(at: from), last = from
            glide.go(to: to)
            let time = run(&glide) {
                XCTAssertGreaterThanOrEqual(($0.place - last) * (to - from), 0, "never back")
                XCTAssertLessThanOrEqual(abs($0.place - from), abs(to - from) + 1e-9, "never past it")
                last = $0.place
            }
            XCTAssertEqual(glide.place, to)
            XCTAssertEqual(glide.give, 0)
            XCTAssertLessThan(time, 0.6)
        }
    }

    func testLateFramesChangeNothing() {
        var often = LevelGlide(at: 0.25), once = often
        often.go(to: 0.75)
        once.go(to: 0.75)
        for _ in 0..<12 { often.advance(by: 0.01) }
        once.advance(by: 0.12)
        XCTAssertEqual(often.place, once.place, accuracy: 1e-9)
        XCTAssertEqual(often.speed, once.speed, accuracy: 1e-9)
    }

    func testANewPressTakesOverPlaceAndSpeed() {
        var glide = LevelGlide(at: 0.5), last = glide
        var worst = 0.0
        for press in 1...9 {
            glide.go(to: 0.5 + Double(press <= 5 ? press : 10 - press) / 16)
            let before = glide
            XCTAssertEqual(before.place, last.place)
            XCTAssertEqual(before.speed, last.speed)
            for _ in 0..<13 {
                last = glide
                glide.advance(by: frame)
                worst = max(worst, abs(glide.speed - last.speed))
            }
            last = glide
        }
        // It used to be 1.5 bars per second from one frame to the next, and more.
        XCTAssertLessThan(worst, 0.35)
    }

    func testAHeldKeyGoesEvenly() {
        for speed in [0.75, -0.75, 1.25, 0.1875] {
            var glide = LevelGlide(at: speed > 0 ? 0.0625 : 0.9375)
            glide.hold(speed)
            for _ in 0..<30 { glide.advance(by: frame) }
            let start = glide.place
            for _ in 0..<24 {
                let before = glide.place
                glide.advance(by: frame)
                XCTAssertEqual((glide.place - before) / frame, speed, accuracy: 0.005 * abs(speed))
            }
            XCTAssertEqual(glide.place - start, speed * 0.2, accuracy: 0.001)
        }
    }

    func testItLandsOnTheNextWholeStep() {
        for steps in [16.0, 64] {
            for speed in [0.75, -0.75, 1.25, -1.25] {
                for frames in 1...70 {
                    var glide = LevelGlide(at: 0.5)
                    glide.hold(speed * 16 / steps)
                    for _ in 0..<frames { glide.advance(by: frame) }
                    let there = glide.place, way = speed > 0 ? 1.0 : -1
                    glide.letGo(steps: steps)
                    XCTAssertEqual((glide.goal * steps).rounded(), glide.goal * steps, accuracy: 1e-9)
                    XCTAssertGreaterThanOrEqual((glide.goal - there) * way, -0.001 / steps, "not back")
                    XCTAssertLessThan(abs(glide.goal - there) * steps, 1.65, "close to where the key came up")
                    let goal = glide.goal
                    run(&glide) { XCTAssertLessThanOrEqual(($0.place - goal) * way, 0.0005, "not past it") }
                    XCTAssertEqual(glide.place, goal)
                }
            }
        }
    }

    func testTheEndGivesWayOnce() {
        for up in [true, false] {
            let end = up ? 1.0 : 0, way = up ? 1.0 : -1
            var glide = LevelGlide(at: end), most = 0.0, turns = 0, last = 0.0, grew = true
            glide.press(up: up)
            run(&glide) {
                XCTAssertEqual($0.place, end)
                let give = $0.give * way
                XCTAssertGreaterThanOrEqual(give, -1e-9, "only outwards")
                if (give > last) != grew { grew.toggle(); turns += 1 }
                (most, last) = (max(most, give), give)
            }
            XCTAssertEqual(turns, 1, "out and back, without swinging")
            XCTAssertTrue((0.015...0.035).contains(most), "\(most)")
            XCTAssertTrue(glide.isResting)

            // A held key runs into it.
            glide = LevelGlide(at: 0.5)
            glide.hold(way * 0.75)
            most = 0
            run(&glide) {
                XCTAssertTrue((0...1).contains($0.place))
                most = max(most, $0.give * way)
            }
            XCTAssertEqual(glide.place, end)
            XCTAssertTrue((0.008...0.035).contains(most), "\(most)")
        }
        // Not in the middle.
        var glide = LevelGlide(at: 0.5)
        glide.press(up: true)
        XCTAssertTrue(glide.isResting)
    }

    func testLessMotion() {
        var glide = LevelGlide(at: 0.9375)
        glide.isCalm = true
        glide.go(to: 1)
        XCTAssertLessThan(run(&glide) { XCTAssertEqual($0.give, 0) }, 0.2)
        glide.press(up: true)
        XCTAssertTrue(glide.isResting)
        glide = LevelGlide(at: 0.5)
        glide.isCalm = true
        glide.hold(1)
        run(&glide) { XCTAssertEqual($0.give, 0) }
        XCTAssertEqual(glide.place, 1)
    }
}
