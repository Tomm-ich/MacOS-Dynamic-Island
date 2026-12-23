@testable import EilandCore
import XCTest

final class PictureRowTests: XCTestCase {
    func testToAndFro() {
        var row = PictureRow("pause")
        for _ in 0..<5 {
            row.turn(to: "play")
            XCTAssertEqual(row.place, 1)
            row.turn(to: "pause")
            XCTAssertEqual(row.place, 0, "back, and not on")
        }
        XCTAssertEqual(row.names, ["pause", "play"], "it does not get longer")
        row.turn(to: "pause")
        XCTAssertEqual(row.place, 0, "nothing changed")
    }

    func testAThirdOne() {
        var row = PictureRow("speaker")
        row.turn(to: "slash")
        row.turn(to: "sun")
        XCTAssertEqual(row.place, 2)
        row.turn(to: "slash")
        XCTAssertEqual(row.place, 1)
        row.turn(to: "bell")
        XCTAssertEqual(row.names, ["speaker", "slash", "bell"])
        XCTAssertEqual(row.face(at: 2).name, "bell")
    }

    func testOnTheWay() {
        var row = PictureRow("play")
        row.turn(to: "pause")
        XCTAssertEqual(row.face(at: 0).name, "play")
        XCTAssertEqual(row.face(at: 0).size, 1)
        XCTAssertEqual(row.face(at: 1).name, "pause")
        XCTAssertEqual(row.face(at: 1).size, 1, accuracy: 1e-9)
        // They change when nobody sees it.
        var before = row.face(at: 0)
        for step in 1...100 {
            let now = row.face(at: Double(step) / 100)
            XCTAssertLessThan(abs(now.size - before.size), 0.04)
            if now.name != before.name { XCTAssertLessThan(max(now.size, before.size), 0.05) }
            before = now
        }
        // A spring that goes a little too far finds something too.
        XCTAssertEqual(row.face(at: 1.6).name, "pause")
        XCTAssertEqual(row.face(at: -0.6).name, "play")
    }
}
