import AppKit
import EilandCore
import XCTest
@testable import Eiland

/// Files above the island, up to the moment that they are let go.
@MainActor
final class FileDragTests: XCTestCase {
    private var down = true, sent: [URL] = []
    private let file = URL(fileURLWithPath: "/nowhere/Report.docx")

    /// With a file above the first target, and the button of the mouse still down.
    private func dragged() -> (FileDrag, IslandModel, NSPanel) {
        let model = IslandModel(folder: FileManager.default.temporaryDirectory.appendingPathComponent("eiland-drag-\(UUID().uuidString)"))
        model.muted = true
        model.levels.turn = { _ in 1 }
        model.levels.register = { _ in true }
        model.shortcut.register = { _, _ in nil }
        model.isAway = { false }
        model.playerInFront.frontApp = { nil }
        model.files.share = { [weak self] in self?.sent += $0; return true }
        model.firstIcon = 400
        model.wire()
        let panel = NSPanel(contentRect: CGRect(x: -3000, y: -3000, width: 860, height: 400), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.orderFrontRegardless()
        var count = 1
        let drag = FileDrag(model: model, panel: panel) { CGPoint(x: 0, y: 60) }
        drag.isDown = { [weak self] in self?.down ?? false }
        drag.count = { count }
        drag.types = { [DragWatch.file] }
        (down, sent) = (true, [])
        drag.pressed()
        count += 1
        let info = PretendDrag(panel, [file as NSURL])
        for y in [380.0, 340] {
            info.draggingLocation = CGPoint(x: 430, y: y)
            XCTAssertTrue(drag.isOver(info))
        }
        XCTAssertEqual(model.offer?.action, .airDrop)
        return (drag, model, panel)
    }

    /// First the button goes up, and a moment later macOS tells that something was dropped.
    func testADropThatComesAfterTheButtonIsUp() async throws {
        for late in [0.0, 0.03, 0.1, 0.17] {
            let (drag, model, panel) = dragged()
            defer { panel.orderOut(nil) }
            down = false
            // What the timer does all that time.
            for _ in 0..<Int(late / 0.08) + 1 { drag.moved() }
            try await Task.sleep(for: .seconds(late))
            XCTAssertTrue(drag.drop(), "\(late) s later")
            for _ in 0..<50 where sent.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertEqual(sent, [file])
            XCTAssertNil(model.offer)
            XCTAssertFalse(drag.isNear)
        }
    }

    func testWithoutADropItCloses() async throws {
        let (drag, model, panel) = dragged()
        defer { panel.orderOut(nil) }
        down = false
        for _ in 0..<7 { drag.moved() }
        XCTAssertNil(model.offer)
        XCTAssertFalse(drag.isNear)
        XCTAssertFalse(drag.drop(), "and then there is nothing left to drop")
    }

    func testEscapeClosesAtOnce() async throws {
        let (drag, model, panel) = dragged()
        defer { panel.orderOut(nil) }
        drag.left()
        XCTAssertNil(model.offer)
        down = false
        drag.moved()
        XCTAssertFalse(drag.isNear)
    }

    /// A look every second is for whoever has something to hide from a film, and not for a notch at rest.
    func testLooksForFilmsOnlyWhereThatMatters() {
        let watch = FilmWatch()
        var display: Display?
        watch.display = { display }
        watch.hidesMenuBar = { false }
        watch.look()
        XCTAssertFalse(watch.isLooking)
        watch.start()
        XCTAssertFalse(watch.isLooking)
        display = Display(id: "one", frame: CGRect(x: 0, y: 0, width: 1512, height: 982), bar: 33)
        watch.look()
        XCTAssertTrue(watch.isLooking)
        display = nil
        watch.look()
        XCTAssertFalse(watch.isLooking)
    }
}
