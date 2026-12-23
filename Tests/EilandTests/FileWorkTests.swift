import EilandCore
import XCTest
@testable import Eiland

/// Files that are dropped on the island, from the drop to the alert. Nothing is really sent, opened or asked.
@MainActor
final class FileWorkTests: XCTestCase {
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("eiland-work-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        UserDefaults.standard.removeObject(forKey: "disabledFeatures")
    }
    override func tearDown() async throws {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file("shut").path)
        try? FileManager.default.removeItem(at: folder)
        UserDefaults.standard.removeObject(forKey: "disabledFeatures")
    }

    private func file(_ name: String) -> URL { folder.appendingPathComponent(name) }
    private var names: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }
    private let smaller = tr("smaller", "kleiner")

    private func until(_ what: String, _ done: () -> Bool) async throws {
        for _ in 0..<600 where !done() { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(done(), what)
    }

    /// A queue that must not ask anything, unless the test says so.
    private func queue() -> (work: FileWork, reports: () -> [FileReport]) {
        let work = FileWork()
        var all: [FileReport] = []
        work.onDone = { all.append($0) }
        work.ask = { name, _, _ in XCTFail("asked for \(name)"); return nil }
        work.share = { _ in XCTFail("shared"); return false }
        work.reveal = { _ in XCTFail("opened Finder") }
        return (work, { all })
    }

    // MARK: The queue

    func testNextToTheOriginalAndNeverOverSomethingElse() async throws {
        Sample.picture(file("Holiday.jpg"), .jpeg, [Sample.image(3000, 2000)])
        try Data("mine".utf8).write(to: file("Holiday (\(smaller)).jpg"))
        let before = try Data(contentsOf: file("Holiday.jpg")), (work, reports) = queue()
        work.start([file("Holiday.jpg")], .smaller)
        XCTAssertTrue(work.isBusy)
        try await until("done") { !work.isBusy }
        XCTAssertEqual(names, ["Holiday (\(smaller)) 2.jpg", "Holiday (\(smaller)).jpg", "Holiday.jpg"])
        XCTAssertEqual(try Data(contentsOf: file("Holiday.jpg")), before, "the original is as it was")
        XCTAssertEqual(try String(contentsOf: file("Holiday (\(smaller)).jpg"), encoding: .utf8), "mine")
        XCTAssertEqual(reports().map(\.mood), [.good])
        XCTAssertEqual(reports().first?.made.map(\.lastPathComponent), ["Holiday (\(smaller)) 2.jpg"])
        XCTAssertNil(work.summary)
    }

    func testSeveralAreOneActivityAndOneReport() async throws {
        for name in ["a.png", "b.png"] { Sample.picture(file(name), .png, [Sample.image(600, 400)]) }
        try Data("no picture".utf8).write(to: file("c.png"))
        let (work, reports) = queue()
        var seen: [FileWork.Summary] = []
        work.onChange = { if let now = $0 { seen.append(now) } }
        work.start(["a.png", "c.png", "b.png"].map(file), .convert(.jpeg))
        try await until("done") { !work.isBusy }
        XCTAssertEqual(names, ["a.jpg", "a.png", "b.jpg", "b.png", "c.png"], "the good ones are made, whatever is wrong with another")
        XCTAssertEqual(reports().count, 1)
        XCTAssertEqual(reports().first?.mood, .bad)
        XCTAssertEqual(reports().first?.made.count, 2)
        XCTAssertEqual(Set(seen.map(\.count)), [3])
        XCTAssertEqual(seen.map(\.number), seen.map(\.number).sorted())
        XCTAssertEqual(seen.map(\.progress), seen.map(\.progress).sorted(), "it never goes back")
    }

    func testASecondDropWaitsForTheFirst() async throws {
        for name in ["a.png", "b.png"] { Sample.picture(file(name), .png, [Sample.image(600, 400)]) }
        let (work, reports) = queue()
        work.start([file("a.png")], .convert(.jpeg))
        work.start([file("b.png")], .convert(.jpeg))
        try await until("done") { !work.isBusy }
        XCTAssertEqual(reports().map(\.title), ["a.jpg", "b.jpg"])
    }

    func testNotSmallerLeavesNothing() async throws {
        Sample.picture(file("Holiday.jpg"), .jpeg, [Sample.image(3000, 2000)])
        let (work, reports) = queue()
        work.start([file("Holiday.jpg")], .smaller)
        try await until("done") { !work.isBusy }
        let small = file("Holiday (\(smaller)).jpg")
        try FileManager.default.moveItem(at: small, to: file("Small.jpg"))
        work.start([file("Small.jpg")], .smaller)
        try await until("done") { !work.isBusy }
        XCTAssertEqual(reports().last?.mood, .unchanged)
        XCTAssertEqual(names, ["Holiday.jpg", "Small.jpg"])
    }

    func testCalledOffLeavesNothing() async throws {
        try await Sample.film(file("Party.mov"), 1920, 1080, frames: 240)
        Sample.picture(file("a.jpg"), .jpeg, [Sample.image(3000, 2000)])
        let (work, reports) = queue()
        var progress = 0.0, last: FileWork.Summary?
        work.onChange = { last = $0; progress = max(progress, $0?.progress ?? 0) }
        // The photo is ready by the time the film is under way, and does not stay either.
        work.start([file("a.jpg"), file("Party.mov")], .smaller)
        try await until("the film is under way") { last?.number == 2 || !work.isBusy }
        XCTAssertTrue(work.isBusy, "too fast to be called off")
        work.cancel()
        XCTAssertNil(last)
        XCTAssertFalse(work.isBusy)
        try await Task.sleep(for: .seconds(1.5))
        XCTAssertEqual(names, ["Party.mov", "a.jpg"])
        XCTAssertEqual(reports().count, 0, "nobody has to hear about it")
    }

    func testAFolderWhereNothingCanBeAdded() async throws {
        try FileManager.default.createDirectory(at: file("shut"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: file("open"), withIntermediateDirectories: true)
        for name in ["a.png", "b.png"] { Sample.picture(file("shut/" + name), .png, [Sample.image(600, 400)]) }
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: file("shut").path)
        let (work, reports) = queue()
        var asked: [String] = [], warned = 0
        work.onAsk = { warned += 1 }
        work.ask = { [self] name, count, _ in asked.append("\(name) \(count)"); return count == 1 ? file("open/Mine.jpg") : file("open") }
        work.start([file("shut/a.png")], .convert(.jpeg))
        try await until("done") { !work.isBusy }
        work.start([file("shut/a.png"), file("shut/b.png")], .convert(.jpeg))
        try await until("done") { !work.isBusy }
        XCTAssertEqual(asked, ["a.jpg 1", "a.jpg 2"])
        XCTAssertEqual(warned, 2)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: file("open").path).sorted(), ["Mine.jpg", "a.jpg", "b.jpg"])
        XCTAssertEqual(reports().map(\.mood), [.good, .good])
        // Someone changes their mind in the panel.
        work.ask = { _, _, _ in nil }
        work.start([file("shut/a.png")], .convert(.jpeg))
        try await until("done") { !work.isBusy }
        XCTAssertEqual(reports().count, 2)
        XCTAssertNil(work.summary)
    }

    func testAFolderThatIsGoneIsNotShut() async throws {
        // The queue itself fails the test when it asks where to save.
        let (work, reports) = queue()
        work.start([file("gone/a.png")], .convert(.jpeg))
        try await until("done") { !work.isBusy }
        XCTAssertEqual(reports().last?.results.map(\.outcome), [.failed(.gone)])
    }

    // MARK: The island

    private func model() -> IslandModel {
        let model = IslandModel(folder: file("own"))
        model.muted = true
        model.levels.turn = { _ in 1 }
        model.levels.register = { _ in true }
        model.shortcut.register = { _, _ in nil }
        model.isAway = { false }
        model.playerInFront.frontApp = { nil }
        model.files.share = { _ in XCTFail("shared"); return false }
        model.files.reveal = { _ in XCTFail("opened Finder") }
        model.files.ask = { _, _, _ in nil }
        model.firstIcon = 400
        model.wire()
        return model
    }

    func testAnOfferComesAndGoes() {
        let model = model()
        model.expand(.home)
        XCTAssertTrue(model.offer([.airDrop, .smaller]))
        XCTAssertEqual(model.presentation, .drop)
        XCTAssertNil(model.page, "one thing at a time")
        model.light(1)
        XCTAssertEqual(model.offer?.action, .smaller)
        model.light(nil)
        XCTAssertFalse(model.drop([file("a.jpg")]), "between the targets nothing happens")
        XCTAssertEqual(model.presentation, .idle)
        XCTAssertFalse(model.files.isBusy)
    }

    func testMoreImportantThings() {
        let model = model()
        model.menuOpen = true
        XCTAssertFalse(model.offer([.airDrop]))
        model.menuOpen = false
        model.toggle(.files)
        XCTAssertFalse(model.offer([.airDrop]))
        model.toggle(.files)
        XCTAssertTrue(model.offer([.airDrop]))
        model.withdrawOffer()
        model.timer.onFinish(300, Date())
        XCTAssertNotNil(model.ringing)
        XCTAssertFalse(model.offer([.airDrop]), "the button that stops it stays")
    }

    func testAnAlertWaitsForTheDrag() {
        let model = model()
        XCTAssertTrue(model.offer([.airDrop]))
        model.files.onDone(FileReport(action: .smaller, results: [.init(name: "a.jpg", bytes: 1, outcome: .noSmaller)]))
        XCTAssertEqual(model.presentation, .drop)
        model.withdrawOffer()
        guard case .alert = model.presentation else { return XCTFail("\(model.presentation)") }
    }

    func testAirDropGetsTheFiles() async throws {
        let model = model()
        var sent: [URL] = []
        model.files.share = { sent = $0; return false }
        XCTAssertTrue(model.offer([.airDrop, .smaller]))
        model.light(0)
        XCTAssertTrue(model.drop([file("a.jpg"), file("b.jpg")]))
        XCTAssertNil(model.offer)
        try await until("an alert") { model.alert != nil }
        XCTAssertEqual(sent, [file("a.jpg"), file("b.jpg")])
        XCTAssertEqual(model.alert?.face?.title, "AirDrop", "and it says so when that is not possible")
    }

    func testAPhotoFromDropToAlert() async throws {
        Sample.picture(file("Holiday.jpg"), .jpeg, [Sample.image(3000, 2000)])
        let model = model()
        var shown: [URL] = []
        model.files.reveal = { shown = $0 }
        XCTAssertTrue(model.offer([.airDrop, .smaller, .convert(.png)]))
        model.light(1)
        XCTAssertTrue(model.drop([file("Holiday.jpg")]))
        XCTAssertEqual(model.offer?.isDropped, true)
        model.withdrawOffer()
        XCTAssertNotNil(model.offer, "the end of the drag is not the end of the work")
        try await until("an alert") { model.alert != nil }
        XCTAssertNil(model.offer)
        XCTAssertFalse(model.stack.contains(IslandModel.filesID))
        model.clickAlert()
        XCTAssertEqual(shown.map(\.lastPathComponent), ["Holiday (\(smaller)).jpg"])
    }

    func testTheCrossAndTheMenuCallItOff() async throws {
        try await Sample.film(file("Party.mov"), 1920, 1080, frames: 240)
        let model = model()
        for stop in [{ model.end(IslandModel.filesID) }, { model.toggle(.files) }] {
            model.files.start([file("Party.mov")], .smaller)
            try await until("an activity") { model.stack.contains(IslandModel.filesID) }
            XCTAssertEqual(model.tasks[IslandModel.filesID]?.title, "Party.mov")
            stop()
            XCTAssertFalse(model.files.isBusy)
            XCTAssertFalse(model.stack.contains(IslandModel.filesID))
        }
        try await Task.sleep(for: .seconds(1.5))
        XCTAssertFalse(names.contains("Party (\(smaller)).mp4"), "\(names)")
        XCTAssertNil(model.alert)
    }
}
