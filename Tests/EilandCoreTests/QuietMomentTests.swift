import XCTest
@testable import EilandCore

final class QuietMomentTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }

    func testWaitsUntilItHasBeenQuietForAWhile() {
        var moment = QuietMoment(seconds: 3)
        XCTAssertEqual([0, 1, 2, 3].map { moment.isHere(quiet: true, now: at($0)) }, [false, false, false, true])
    }

    func testStartsOverAfterEveryInterruption() {
        var moment = QuietMoment(seconds: 3)
        for second in [0.0, 1, 2] { XCTAssertFalse(moment.isHere(quiet: true, now: at(second))) }
        XCTAssertFalse(moment.isHere(quiet: false, now: at(3)))
        for second in [4.0, 5, 6] { XCTAssertFalse(moment.isHere(quiet: true, now: at(second))) }
        XCTAssertTrue(moment.isHere(quiet: true, now: at(7)))
    }

    func testSleepAndAnotherClockAreNoSilence() {
        var moment = QuietMoment(seconds: 3)
        XCTAssertFalse(moment.isHere(quiet: true, now: at(0)))
        XCTAssertFalse(moment.isHere(quiet: true, now: at(36_000)), "the Mac slept all night")
        XCTAssertTrue(moment.isHere(quiet: true, now: at(36_003)))
        XCTAssertFalse(moment.isHere(quiet: true, now: at(100)), "the clock went back")
        XCTAssertTrue(moment.isHere(quiet: true, now: at(103)))
    }

    func testABusyMacThatLooksLateStillGetsThere() {
        var moment = QuietMoment(seconds: 10)
        XCTAssertEqual([0, 6, 12].map { moment.isHere(quiet: true, now: at($0)) }, [false, false, true])
    }

    func testWithoutPatience() {
        var moment = QuietMoment(seconds: 0)
        XCTAssertFalse(moment.isHere(quiet: false, now: at(0)))
        XCTAssertTrue(moment.isHere(quiet: true, now: at(1)))
    }
}
