import XCTest
@testable import EilandCore

final class FileTests: XCTestCase {
    private func offered(_ names: String...) -> [FileAction] { FileAction.offered(for: names.map { FileKind(name: $0) }) }

    // MARK: Targets

    func testWhatThereIsToDoWithAFile() {
        XCTAssertEqual(offered("a.heic"), [.airDrop, .smaller, .convert(.jpeg)])
        XCTAssertEqual(offered("a.JPG"), [.airDrop, .smaller, .convert(.png)])
        XCTAssertEqual(offered("a.mov"), [.airDrop, .smaller, .convert(.mp4)])
        XCTAssertEqual(offered("a.m4v"), [.airDrop, .smaller, .convert(.mp4)])
        XCTAssertEqual(offered("a.mp4"), [.airDrop, .smaller], "it is what it would become")
        for sound in ["a.wav", "a.aiff", "a.aif", "a.caf", "a.flac"] { XCTAssertEqual(offered(sound), [.airDrop, .convert(.m4a)], sound) }
        for other in ["a.zip", "a.docx", "a.mp3", "a.gif", "a.pdf", "a", ".jpg", ""] { XCTAssertEqual(offered(other), [.airDrop], other) }
        XCTAssertEqual(FileAction.offered(for: []), [])
    }

    func testSeveralFilesGetOnlyWhatWorksForAll() {
        XCTAssertEqual(offered("a.heic", "b.png", "c.tiff", "d.webp"), [.airDrop, .smaller, .convert(.jpeg)])
        XCTAssertEqual(offered("a.heic", "b.jpg"), [.airDrop, .smaller], "one would become JPEG, the other PNG")
        XCTAssertEqual(offered("a.heic", "b.mov", "c.mp4"), [.airDrop, .smaller])
        XCTAssertEqual(offered("a.heic", "b.zip"), [.airDrop])
        XCTAssertEqual(offered("a.wav", "b.flac"), [.airDrop, .convert(.m4a)])
        XCTAssertEqual(offered("a.wav", "b.heic"), [.airDrop])
    }

    func testAFolderIsNoPicture() {
        XCTAssertEqual(FileKind(URL(fileURLWithPath: "/tmp/holiday.jpg", isDirectory: true)), .other)
        XCTAssertEqual(FileKind(URL(fileURLWithPath: "/tmp/holiday.jpg", isDirectory: false)), .jpeg)
    }

    func testEverythingItBecomesIsKnown() {
        for kind in FileKind.allCases {
            if let next = kind.becomes { XCTAssertNotEqual(next, kind); XCTAssertEqual(FileKind(name: "x." + next.suffix), next) }
        }
    }

    // MARK: Names

    func testNames() {
        let mark = tr("smaller", "kleiner")
        func name(_ original: String, _ action: FileAction = .smaller, _ suffix: String = "jpg", taken: Set<String> = []) -> String {
            FileRules.name(for: original, action, suffix: suffix) { taken.contains($0) }
        }
        XCTAssertEqual(name("Holiday.jpg"), "Holiday (\(mark)).jpg")
        XCTAssertEqual(name("Holiday.png"), "Holiday (\(mark)).jpg", "the name says what it is now")
        XCTAssertEqual(name("Holiday.jpg", taken: ["Holiday (\(mark)).jpg"]), "Holiday (\(mark)) 2.jpg")
        XCTAssertEqual(name("Holiday.jpg", taken: ["Holiday (\(mark)).jpg", "Holiday (\(mark)) 2.jpg"]), "Holiday (\(mark)) 3.jpg")
        XCTAssertEqual(name("Holiday (\(mark)).jpg", taken: ["Holiday (\(mark)).jpg"]), "Holiday (\(mark)) 2.jpg")
        XCTAssertEqual(name("Holiday (\(mark)) 2.jpg", taken: ["Holiday (\(mark)) 2.jpg"]), "Holiday (\(mark)).jpg")
        XCTAssertEqual(name("Holiday.heic", .convert(.jpeg)), "Holiday.jpg")
        XCTAssertEqual(name("Holiday.heic", .convert(.jpeg), taken: ["Holiday.jpg"]), "Holiday 2.jpg")
        XCTAssertEqual(name("v1.2 final.mov", .convert(.mp4), "mp4"), "v1.2 final.mp4")
    }

    func testALongNameStillFits() {
        let long = String(repeating: "é👩‍👩‍👧", count: 60) + ".jpg"
        for action in [FileAction.smaller, .convert(.png)] {
            let name = FileRules.name(for: long, action, suffix: "jpg") { $0.contains("2") == false }
            XCTAssertLessThanOrEqual(name.utf8.count, 255)
            XCTAssertTrue(name.hasSuffix(" 2.jpg"), name)
        }
    }

    // MARK: Words

    private let made = URL(fileURLWithPath: "/tmp/Holiday (smaller).jpg")

    func testTheAlertOfOneFile() {
        let good = FileReport(action: .smaller, results: [.init(name: "Holiday.jpg", bytes: 8_400_000, outcome: .made(made, bytes: 2_100_000))])
        XCTAssertEqual(good.title, "Holiday.jpg")
        let size = { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
        XCTAssertEqual(good.detail, "\(size(2_100_000)), was \(size(8_400_000))")
        XCTAssertEqual(good.mood, .good)
        XCTAssertEqual(good.made, [made])

        let same = FileReport(action: .smaller, results: [.init(name: "Holiday.jpg", bytes: 10, outcome: .noSmaller)])
        XCTAssertEqual([same.title, same.detail], ["Holiday.jpg", tr("Already as small as it gets", "Kan niet kleiner")])
        XCTAssertEqual(same.mood, .unchanged)
        XCTAssertEqual(same.made, [])

        let bad = FileReport(action: .convert(.jpeg), results: [.init(name: "Holiday.heic", bytes: 10, outcome: .failed(.diskFull))])
        XCTAssertEqual([bad.title, bad.detail], ["Holiday.heic", FileFailure.diskFull.words])
        XCTAssertEqual(bad.mood, .bad)

        let other = FileReport(action: .convert(.jpeg), results: [.init(name: "Holiday.heic", bytes: 10, outcome: .made(URL(fileURLWithPath: "/tmp/Holiday.jpg"), bytes: 20))])
        XCTAssertEqual([other.title, other.detail], ["Holiday.jpg", tr("Converted to JPEG", "Omgezet naar JPEG")])
    }

    func testTheAlertOfSeveralFiles() {
        let good = FileReport.Result(name: "a.jpg", bytes: 4_000_000, outcome: .made(made, bytes: 1_000_000))
        XCTAssertEqual(FileReport(action: .smaller, results: [good, good]).title, tr("2 Files", "2 bestanden"))
        let mixed = FileReport(action: .smaller, results: [good, .init(name: "b.jpg", bytes: 1, outcome: .noSmaller), good])
        XCTAssertEqual([mixed.title, mixed.detail], [tr("2 of 3 Files", "2 van 3 bestanden"), tr("The rest is already small", "De rest is al klein genoeg")])
        XCTAssertEqual(mixed.mood, .unchanged)
        let bad = FileReport(action: .smaller, results: [good, .init(name: "b.jpg", bytes: 1, outcome: .failed(.unreadable))])
        XCTAssertEqual(bad.detail, FileFailure.unreadable.words + ": b.jpg")
        XCTAssertEqual(bad.mood, .bad)
    }

    func testAFewPercentIsNotWorthIt() {
        XCTAssertTrue(FileRules.isWorthIt(95, was: 100))
        XCTAssertFalse(FileRules.isWorthIt(96, was: 100))
        XCTAssertFalse(FileRules.isWorthIt(200, was: 100))
        XCTAssertFalse(FileRules.isWorthIt(0, was: 0) && FileRules.isWorthIt(1, was: 0))
    }

    // MARK: Dragging

    func testOnlyFilesCount() {
        var watch = DragWatch(count: 5), looked = 0
        watch.pressed(count: 5)
        let files = { () -> [String] in looked += 1; return ["public.file-url", "NSFilenamesPboardType"] }
        XCTAssertFalse(watch.isDraggingFiles(count: { 5 }, types: files), "a window that is moved, or text that is being selected")
        XCTAssertEqual(looked, 0, "and nobody looked")
        XCTAssertTrue(watch.isDraggingFiles(count: { 6 }, types: files))
        XCTAssertTrue(watch.isDraggingFiles(count: { 7 }, types: files))
        XCTAssertEqual(looked, 1, "once per drag")
        watch.pressed(count: 7)
        XCTAssertFalse(watch.isDraggingFiles(count: { 7 }, types: files), "the files of the drag before this one")
        XCTAssertFalse(watch.isDraggingFiles(count: { 8 }, types: { [] }), "not filled yet")
        XCTAssertFalse(watch.isDraggingFiles(count: { 8 }, types: { ["public.utf8-plain-text"] }))
        XCTAssertFalse(watch.isDraggingFiles(count: { 9 }, types: files), "text stays text")
    }

    func testWhereAFileCountsAsAboveTheIsland() {
        for m in [NotchMetrics(width: 185, height: 32, floating: false, barHeight: 33), NotchMetrics(width: 100, height: 24, floating: true, topInset: 3, barHeight: 30)] {
            let closed = IslandGeometry.idle(m), page = IslandGeometry.panel(m, width: 372, height: 130)
            func opens(_ x: CGFloat, _ y: CGFloat) -> Bool { DropZone.opens(CGPoint(x: x, y: y), closed: closed, page: page, barHeight: m.barHeight) }
            XCTAssertTrue(opens(0, 0), "pushed against the top of the screen")
            XCTAssertTrue(opens(m.width / 2 + 40, 20), "beside it")
            XCTAssertTrue(opens(0, m.barHeight + 10), "just below it")
            XCTAssertFalse(opens(0, 80), "a tab of a browser")
            XCTAssertFalse(opens(m.width / 2 + 60, 20), "a menu bar icon")
            XCTAssertFalse(opens(0, -40), "on a screen above this one")
            // Never flutters: wherever it opens, it stays open and something is lit.
            for x in stride(from: CGFloat(-400), through: 400, by: 7) {
                for y in stride(from: CGFloat(-2), through: 200, by: 7) where opens(x, y) {
                    XCTAssertTrue(DropZone.stays(CGPoint(x: x, y: y), page: page))
                    XCTAssertNotNil(DropZone.target(at: CGPoint(x: x, y: y), of: 3, page: page))
                }
            }
            XCTAssertFalse(DropZone.stays(CGPoint(x: 0, y: 190), page: page))
        }
    }

    func testEveryTargetHasItsOwnPartOfTheIsland() {
        let g = IslandGeometry.panel(NotchMetrics(width: 185, height: 32, floating: false), width: 360, height: 130)
        func target(_ x: CGFloat, _ count: Int, y: CGFloat = 60) -> Int? { DropZone.target(at: CGPoint(x: x, y: y), of: count, page: g) }
        XCTAssertEqual([target(-180, 3), target(-61, 3), target(-59, 3), target(59, 3), target(61, 3), target(180, 3)], [0, 0, 1, 1, 2, 2])
        XCTAssertEqual([target(-1, 2), target(1, 2)], [0, 1])
        XCTAssertEqual([target(-180, 1), target(180, 1)], [0, 0])
        XCTAssertNil(target(181, 3))
        XCTAssertNil(target(0, 3, y: 140))
        XCTAssertNil(target(0, 0))
    }
}
