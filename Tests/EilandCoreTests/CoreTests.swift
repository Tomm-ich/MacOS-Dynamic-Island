import XCTest
@testable import EilandCore

final class CoreTests: XCTestCase {
    func testNewestActivityTakesTheIslandAndThreeFit() {
        var s = ActivityStack()
        ["music", "timer", "a", "b"].forEach { s.add($0) }
        XCTAssertEqual(s.primary, "b")
        XCTAssertEqual(s.bubbles, ["a", "timer"])
        s.remove("b")
        XCTAssertEqual(s.visible, ["a", "timer", "music"])
    }

    func testAddingAgainKeepsTheOrder() {
        var s = ActivityStack()
        s.add("a"); s.add("b"); s.add("a")
        XCTAssertEqual(s.visible, ["b", "a"])
    }

    func testHideAndRestore() {
        var s = ActivityStack()
        s.add("a"); s.add("b")
        s.hide("b")
        XCTAssertEqual(s.visible, ["a"])
        s.hide("a")
        XCTAssertNil(s.primary)
        XCTAssertEqual(s.restoreLast(), "a")
        XCTAssertEqual(s.restoreLast(), "b")
        XCTAssertEqual(s.visible, ["b", "a"])
        XCTAssertNil(s.restoreLast())
    }

    func testRemovingAHiddenActivityForgetsIt() {
        var s = ActivityStack()
        s.add("a"); s.hide("a"); s.remove("a")
        XCTAssertNil(s.restoreLast())
        s.add("a")
        XCTAssertEqual(s.primary, "a")
    }

    func testNotchStaysInPlaceWhenTheIslandIsUneven() {
        let m = NotchMetrics(width: 185, height: 32, floating: false)
        let g = IslandGeometry.row(m, leading: 40, trailing: 60)
        XCTAssertEqual(g.width, 285)
        let r = CGRect(x: g.minX, y: g.y, width: g.width, height: g.height)
        XCTAssertEqual(r.midX, g.centerOffset)
        XCTAssertEqual(r.minX, -92.5 - 40)
    }

    func testPicturesFitInALowMenuBar() {
        XCTAssertEqual(NotchMetrics(width: 185, height: 32, floating: false).symbolSize, 22)
        XCTAssertEqual(NotchMetrics(width: 74, height: 20, floating: true, topInset: 3, barHeight: 24).symbolSize, 16)
    }

    func testBubblesNeverTouchTheIslandOrEachOther() {
        for m in [NotchMetrics(width: 185, height: 32, floating: false),
                  NotchMetrics(width: 70, height: 24, floating: true, topInset: 3)] {
            let g = IslandGeometry.row(m, leading: 40, trailing: 40)
            let first = g.bubbleRect(0, metrics: m), second = g.bubbleRect(1, metrics: m)
            XCTAssertGreaterThan(first.minX, CGRect(x: g.minX, y: g.y, width: g.width, height: g.height).maxX)
            XCTAssertGreaterThan(second.minX, first.maxX)
            XCTAssertGreaterThanOrEqual(first.minY, 0)
        }
    }

    func testTheStripStaysOffTheIcons() {
        for room in stride(from: CGFloat(0), through: 220, by: 1) {
            for bubbles in 0...2 {
                for dot in [false, true] {
                    let strip = StripLayout.fit(leading: 36, trailing: 54, minimalLeading: 54, bubbles: bubbles, bubbleSize: 27,
                                                dot: dot, room: room)
                    let used = strip.trailing + (strip.dot == .trailing ? 20 : 0) + CGFloat(strip.bubbles) * 35
                    XCTAssertLessThanOrEqual(used, room)
                    XCTAssertGreaterThanOrEqual(strip.slack, 0)
                    XCTAssertEqual(strip.dot != .none, dot, "The dot is about privacy, so it always shows")
                }
            }
        }
        let wide = StripLayout.fit(leading: 38, trailing: 38, minimalLeading: 38, bubbles: 2, bubbleSize: 27, dot: false, room: .infinity)
        XCTAssertEqual([wide.leading, wide.trailing, CGFloat(wide.bubbles)], [38, 38, 2])
        // Two activities next to each other rather than one in full.
        let tight = StripLayout.fit(leading: 38, trailing: 38, minimalLeading: 38, bubbles: 1, bubbleSize: 27, dot: false, room: 60)
        XCTAssertTrue(tight.minimal && tight.bubbles == 1)
    }

    func testBesideTheNeckClicksGoToTheMenuBar() {
        let m = NotchMetrics(width: 185, height: 32, floating: false, barHeight: 33)
        let open = IslandGeometry.panel(m, width: 390, body: 150)
        XCTAssertTrue(open.contains(CGPoint(x: 0, y: 0)))
        XCTAssertTrue(open.contains(CGPoint(x: 90, y: 20)))
        XCTAssertFalse(open.contains(CGPoint(x: 100, y: 20)))
        XCTAssertTrue(open.contains(CGPoint(x: 190, y: 60)))
        let loose = NotchMetrics(width: 74, height: 20, floating: true, topInset: 3, barHeight: 24)
        let panel = IslandGeometry.panel(loose, width: 390, body: 150)
        XCTAssertEqual(panel.y, 30)
        XCTAssertFalse(panel.contains(CGPoint(x: 100, y: 12)))
        XCTAssertTrue(panel.contains(CGPoint(x: 0, y: 25)), "The way down from the pill to the open island")
        XCTAssertTrue(IslandGeometry.row(loose, leading: 38, trailing: 38).contains(CGPoint(x: 60, y: 0)), "Up to the very edge")
    }

    func testDownloadNames() {
        XCTAssertEqual(downloadName("Report.pdf"), "Report.pdf")
        XCTAssertEqual(downloadName("Photos.zip.crdownload"), "Photos.zip")
        XCTAssertEqual(downloadName("Film 2024.mp4.download"), "Film 2024.mp4")
        XCTAssertEqual(downloadName("archive.tar.gz.part"), "archive.tar.gz")
        XCTAssertNil(downloadName("Unconfirmed 866618.crdownload"))
        XCTAssertNil(downloadName("Niet bevestigd 866618.crdownload"))
    }

    func testClock() {
        XCTAssertEqual(clockText(272), "4:32")
        XCTAssertEqual(clockText(3730), "1:02:10")
        XCTAssertEqual(clockText(-3), "0:00")
    }

    func testDurations() {
        XCTAssertEqual(parseDuration("25"), 1500)
        XCTAssertEqual(parseDuration("90s"), 90)
        XCTAssertEqual(parseDuration("1u 15m"), 4500)
        XCTAssertEqual(parseDuration("1h30m"), 5400)
        XCTAssertEqual(parseDuration("5:00"), 300)
        XCTAssertEqual(parseDuration("1:30:00"), 5400)
        XCTAssertEqual(parseDuration("10 min"), 600)
        XCTAssertEqual(parseDuration("1.5h"), 5400)
        XCTAssertEqual(parseDuration("1,5 uur"), 5400)
        XCTAssertEqual(parseDuration("1u15"), 4500)
        XCTAssertEqual(parseDuration("2 hours"), 7200)
        for bad in ["", "0", "m", "5x", "5m3", "-5", "99u", "5:", ":5", "5:60", "-1:00", "1:2:3:4", "1..5u", "5:-1"] { XCTAssertNil(parseDuration(bad), bad) }
    }

    func testLinesSplitAcrossChunks() {
        var b = LineBuffer()
        XCTAssertEqual(b.append(Data("ab".utf8)), [])
        XCTAssertEqual(b.append(Data("c\nd\ne".utf8)), [Data("abc".utf8), Data("d".utf8)])
        XCTAssertEqual(b.append(Data("\n".utf8)), [Data("e".utf8)])
        XCTAssertNil(b.append(Data(count: LineBuffer.maxLine + 1)))
    }

    func testSanitizing() {
        var c = Command(.start)
        c.title = "a\nb" + String(repeating: "x", count: 500)
        c.progress = 7
        let s = c.sanitized()
        XCTAssertEqual(s.title?.count, 120)
        XCTAssertEqual(s.title?.hasPrefix("a b"), true)
        XCTAssertEqual(s.progress, 1)
        c.progress = .nan
        XCTAssertNil(c.sanitized().progress)
    }

    func testTypedNotes() {
        XCTAssertNil(Note(typed: "  \n "))
        XCTAssertEqual(Note(typed: " milk\neggs ")?.text, "milk\neggs")
        XCTAssertEqual(Note(typed: "milk\neggs")?.headline, "milk")
        XCTAssertEqual(Note(typed: "https://www.apple.com/nl/")?.kind, .link)
        XCTAssertEqual(Note(typed: "https://www.apple.com/nl/")?.headline, "apple.com")
        for text in ["see https://apple.com", "file:///etc/passwd", "javascript:alert(1)", "apple", "http://"] {
            XCTAssertEqual(Note(typed: text)?.kind, .text, text)
        }
    }

    private func temporaryArchive() -> NoteArchive {
        NoteArchive(folder: FileManager.default.temporaryDirectory.appendingPathComponent("eiland-test-\(UUID().uuidString)"))
    }

    func testNotepadSurvivesARestart() throws {
        let archive = temporaryArchive()
        defer { try? FileManager.default.removeItem(at: archive.folder) }
        XCTAssertEqual(try archive.load(), .init())
        var note = try XCTUnwrap(Note(typed: "één ✅"))
        note.created = Date(timeIntervalSinceReferenceDate: 1000)
        try archive.save(.init(notes: [note], draft: "half"))
        XCTAssertEqual(try archive.load(), .init(notes: [note], draft: "half"))
        let mode = try FileManager.default.attributesOfItem(atPath: archive.folder.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o700)
    }

    func testUnreadableNotepadIsSetAside() throws {
        let archive = temporaryArchive()
        defer { try? FileManager.default.removeItem(at: archive.folder) }
        try archive.prepare()
        try Data("broken".utf8).write(to: archive.folder.appendingPathComponent("notes.json"))
        XCTAssertEqual(try archive.load(), .init())
        try archive.save(.init(draft: "new"))
        let names = try FileManager.default.contentsOfDirectory(atPath: archive.folder.path)
        XCTAssertTrue(names.contains { $0.hasPrefix("notes-damaged-") }, "\(names)")
    }

    func testNotepadWithoutPermissionIsLeftAlone() throws {
        let archive = temporaryArchive()
        defer { try? FileManager.default.removeItem(at: archive.folder) }
        try archive.save(.init(notes: [Note(kind: .text, text: "important")]))
        let file = archive.folder.appendingPathComponent("notes.json").path
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file)
        XCTAssertThrowsError(try archive.load())
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file)
        XCTAssertEqual(try archive.load().notes.first?.text, "important")
    }

    func testLeftoverFilesGoButNotWhenTheListIsDamaged() throws {
        let archive = temporaryArchive()
        defer { try? FileManager.default.removeItem(at: archive.folder) }
        let kept = try archive.write(Data("a".utf8), extension: "png")
        let own = try archive.newFolder().appendingPathComponent("photo.png")
        try Data("b".utf8).write(to: own)
        try archive.save(.init(notes: [Note(kind: .image, text: "", attachment: kept),
                                       Note(kind: .image, text: "", attachment: archive.name(of: own))]))
        let leftover = try archive.write(Data("c".utf8), extension: "png")
        let exists = { FileManager.default.fileExists(atPath: $0) }
        let damaged = archive.folder.appendingPathComponent("notes-damaged-1.json")
        try Data("?".utf8).write(to: damaged)
        _ = try archive.load()
        XCTAssertTrue(exists(archive.url(leftover).path))
        try FileManager.default.removeItem(at: damaged)
        _ = try archive.load()
        XCTAssertFalse(exists(archive.url(leftover).path))
        XCTAssertTrue(exists(archive.url(kept).path) && exists(own.path))
        archive.removeFiles(of: Note(kind: .image, text: "", attachment: archive.name(of: own)))
        XCTAssertFalse(exists(own.deletingLastPathComponent().path))
    }

    func testOneCopyAtATime() {
        let folder = temporaryArchive().folder
        defer { try? FileManager.default.removeItem(at: folder) }
        XCTAssertTrue(FolderLock.take(folder))
        XCTAssertFalse(FolderLock.take(folder))
    }

    func testAttachmentsStayInsideTheFolder() throws {
        let archive = temporaryArchive()
        defer { try? FileManager.default.removeItem(at: archive.folder) }
        XCTAssertEqual(archive.url("../../gone.txt").deletingLastPathComponent().path, archive.attachments.path)
        let name = try archive.write(Data("x".utf8), extension: "png")
        let note = Note(kind: .image, text: "", attachment: name)
        XCTAssertTrue(FileManager.default.fileExists(atPath: archive.url(name).path))
        archive.removeFiles(of: note)
        XCTAssertFalse(FileManager.default.fileExists(atPath: archive.url(name).path))
    }

    func testSocketAddressRefusesLongPaths() {
        XCTAssertNotNil(SocketPath.address("/tmp/x.sock"))
        XCTAssertNil(SocketPath.address(String(repeating: "x", count: 200)))
    }
}
