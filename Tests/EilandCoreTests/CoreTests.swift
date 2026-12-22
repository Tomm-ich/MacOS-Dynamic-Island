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
        XCTAssertEqual(NotchMetrics(width: 100, height: 24, floating: true, topInset: 3).symbolSize, 18)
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
                    let strip = StripLayout.fit(leading: 36, trailing: 54, minimalLeading: 54, bubbles: bubbles, bubbleSize: 28,
                                                dot: dot, room: room)
                    let used = strip.trailing + (strip.dot == .trailing ? 12 : 0) + CGFloat(strip.bubbles) * 36
                    XCTAssertLessThanOrEqual(used, room)
                    XCTAssertGreaterThanOrEqual(strip.slack, 0)
                    XCTAssertEqual(strip.dot != .none, dot, "The dot is about privacy, so it always shows")
                }
            }
        }
        let wide = StripLayout.fit(leading: 40, trailing: 40, minimalLeading: 38, bubbles: 2, bubbleSize: 28, dot: false, room: .infinity)
        XCTAssertEqual([wide.leading, wide.trailing, CGFloat(wide.bubbles)], [40, 40, 2])
        // Two activities next to each other rather than one in full.
        let tight = StripLayout.fit(leading: 40, trailing: 40, minimalLeading: 38, bubbles: 1, bubbleSize: 28, dot: false, room: 60)
        XCTAssertTrue(tight.minimal && tight.bubbles == 1)
    }

    private let notch = NotchMetrics(width: 185, height: 32, floating: false, barHeight: 33)
    private let loose = NotchMetrics(width: 100, height: 24, floating: true, topInset: 3, barHeight: 30)

    func testTheOpenIslandIsOneBodyFromTheTopOfTheScreen() {
        let open = IslandGeometry.panel(notch, width: 372, height: 184)
        XCTAssertEqual([open.y, open.height, open.minX, open.maxX, open.topRadius, open.bottomRadius], [0, 184, -186, 186, 10, 42])
        XCTAssertEqual(IslandGeometry.panel(notch, width: 344, height: 98).bottomRadius, 35.8, accuracy: 0.001)
        XCTAssertTrue(open.contains(CGPoint(x: 0, y: -1)), "Up to the very edge")
        XCTAssertTrue(open.contains(CGPoint(x: 180, y: 20)), "Also in the menu bar")
        XCTAssertTrue(open.contains(CGPoint(x: -180, y: 180)))
        XCTAssertFalse(open.contains(CGPoint(x: 190, y: 20)))
        XCTAssertFalse(open.contains(CGPoint(x: 0, y: 190)))
    }

    func testTheLooseIslandIsEvenlyRound() {
        let open = IslandGeometry.panel(loose, width: 372, height: 190), low = IslandGeometry.panel(loose, width: 344, height: 76)
        XCTAssertEqual([open.y, open.height, open.topRadius, open.bottomRadius], [6, 190, 0, 44])
        XCTAssertEqual(low.bottomRadius, 38, "A low one is a pill")
        XCTAssertTrue(open.contains(CGPoint(x: 180, y: 12)), "Also in the menu bar")
        XCTAssertTrue(open.contains(CGPoint(x: 0, y: 0)), "Up to the very edge")
        XCTAssertTrue(IslandGeometry.row(loose, leading: 38, trailing: 38).contains(CGPoint(x: 60, y: 0)))
    }

    func testTheWayToTheLooseButtonsBelongsToTheIsland() {
        var open = IslandGeometry.panel(loose, width: 372, height: 190)
        XCTAssertFalse(open.contains(CGPoint(x: 0, y: 210)), "Without buttons there is nothing under it")
        open.looseTools = 3
        XCTAssertEqual(open.looseToolsRect, CGRect(x: -53, y: 204, width: 106, height: 30))
        for y in stride(from: CGFloat(190), through: 236, by: 1) {
            for x in [CGFloat(-50), 0, 50] { XCTAssertTrue(open.contains(CGPoint(x: x, y: y)), "\(x), \(y)") }
        }
        XCTAssertFalse(open.contains(CGPoint(x: 0, y: 245)))
        XCTAssertFalse(open.contains(CGPoint(x: 120, y: 215)), "Beside them clicks go to what is behind it")
    }

    func testAtRestTheIslandIsTheNotchItself() {
        let idle = IslandGeometry.idle(notch)
        XCTAssertEqual([idle.width, idle.height, idle.y, idle.topRadius], [185, 32, 0, 0])
        XCTAssertGreaterThan(IslandGeometry.row(notch, leading: 40, trailing: 40).topRadius, 0)
        let pill = IslandGeometry.idle(loose)
        XCTAssertEqual([pill.width, pill.height, pill.y, pill.bottomRadius], [100, 24, 3, 12])
    }

    func testALoosePillSharesTheMiddleWithItsCircles() {
        for room in stride(from: CGFloat(0), through: 160, by: 1) {
            for bubbles in 0...2 {
                for dot in [false, true] {
                    let strip = StripLayout.fit(leading: 30, trailing: 30, minimalLeading: 38, bubbles: bubbles, bubbleSize: 24,
                                                dot: dot, room: room, minimalRoom: room + 50 - 19, centered: true)
                    let pill: CGFloat = strip.minimal ? 38 : 160, circles = CGFloat(strip.bubbles) * 32
                    let half = (pill + (dot ? 12 : 0) + circles) / 2
                    if strip.bubbles > 0 || !strip.minimal { XCTAssertLessThanOrEqual(half + 8, room + 50, "Half of it all stays off the icons") }
                    XCTAssertEqual(strip.leftBubbles, 0)
                }
            }
        }
        // In the room of a real Mac: two activities in full, three with only the essence of the first.
        let two = StripLayout.fit(leading: 30, trailing: 30, minimalLeading: 38, bubbles: 1, bubbleSize: 24, dot: false, room: 60, minimalRoom: 91, centered: true)
        XCTAssertTrue(two.bubbles == 1 && !two.minimal)
        let three = StripLayout.fit(leading: 30, trailing: 30, minimalLeading: 38, bubbles: 2, bubbleSize: 24, dot: false, room: 60, minimalRoom: 91, centered: true)
        XCTAssertTrue(three.bubbles == 2 && three.minimal)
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

    // MARK: What the client asked for in 2.2

    private func fit(_ activities: Int, dot: Bool, room: CGFloat) -> StripLayout {
        .fit(leading: 40, trailing: 40, minimalLeading: 38, bubbles: activities - 1, bubbleSize: 28, dot: dot, room: room)
    }

    func testThreeActivitiesAreThreeInTheRoomOfARealMac() {
        for room in [CGFloat(56), 58, 60] {
            for dot in [false, true] {
                let three = fit(3, dot: dot, room: room), two = fit(2, dot: dot, room: room)
                XCTAssertEqual([three.bubbles, three.leftBubbles], [1, 1])
                XCTAssertEqual([two.bubbles, two.leftBubbles], [1, 0])
                XCTAssertEqual(three.dot, dot ? .trailing : .none)
            }
        }
    }

    func testTheLeftIsOnlyForWhatDoesNotFitOnTheRight() {
        for step in 0...300 {
            let room = CGFloat(step)
            for dot in [false, true] {
                for count in 1...3 {
                    let strip = fit(count, dot: dot, room: room)
                    guard strip.leftBubbles > 0 else { continue }
                    // One more on the right would not have fitted, not even with the least of everything else.
                    XCTAssertLessThan(room, CGFloat(strip.bubbles + 1) * 36 + 8)
                    XCTAssertEqual(strip.leftBubbles, 1)
                }
            }
        }
        XCTAssertEqual(fit(3, dot: true, room: .infinity).leftBubbles, 0)
        // Even without any room, two activities are two.
        XCTAssertEqual(fit(2, dot: false, room: 0).leftBubbles, 1)
    }

    func testLeftCirclesMirrorTheRightOnes() {
        for m in [NotchMetrics(width: 185, height: 32, floating: false), NotchMetrics(width: 74, height: 26, floating: true, topInset: 3)] {
            let g = IslandGeometry.row(m, leading: 38, trailing: 12)
            let left = g.bubbleRect(0, left: true, metrics: m), right = g.bubbleRect(0, metrics: m)
            XCTAssertEqual(g.minX - left.maxX, right.minX - g.maxX)
            XCTAssertEqual(left.minY, right.minY)
        }
    }

    func testAnActivityStepsAsideWhileItsAppIsInFront() {
        var stack = ActivityStack()
        ["timer", "music", "task"].forEach { stack.add($0) }
        stack.aside = ["music"]
        XCTAssertEqual(stack.visible, ["task", "timer"])
        XCTAssertTrue(stack.hidden.isEmpty)
        stack.aside = []
        XCTAssertEqual(stack.visible, ["task", "music", "timer"])
    }

    private var amsterdam: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        return calendar
    }
    private func date(_ text: String) -> Date { parseMoment(text, after: .distantPast, calendar: amsterdam)! }

    func testMoments() {
        let now = date("2026-12-21 23:30")
        func read(_ text: String) -> Date? { parseMoment(text, after: now, calendar: amsterdam) }
        XCTAssertEqual(read("23:45"), date("2026-12-21 23:45"))
        XCTAssertEqual(read("18:40"), date("2026-12-22 18:40"))
        XCTAssertEqual(read("6:40 pm"), date("2026-12-22 18:40"))
        XCTAssertEqual(read("12:05am"), date("2026-12-22 00:05"))
        XCTAssertEqual(read("2026-12-22T20:45"), date("2026-12-22 20:45"))
        // As Shortcuts writes a date.
        XCTAssertEqual(read("2026-12-22T20:45:00+01:00"), date("2026-12-22 20:45"))
        XCTAssertEqual(read("2026-12-22T19:45:00Z"), date("2026-12-22 20:45"))
        for wrong in ["", "25:00", "18:60", "1840", "18", "13:00 pm", "2026-02-30 10:00", "2026-12-22", "-1:30", "tomorrow", "2026-12-22 20:45 extra"] {
            XCTAssertNil(read(wrong), wrong)
        }
    }

    func testCountdowns() {
        XCTAssertEqual(countdownText(59.2), "1:00")
        XCTAssertEqual(countdownText(2530), "42:10")
        XCTAssertEqual(countdownText(3 * 3600 + 42 * 60 + 5), tr("3h 42m", "3u 42m"))
        XCTAssertEqual(countdownText(51 * 3600), tr("2d 3h", "2d 3u"))
        XCTAssertEqual(countdownText(-5), "0:00")
        XCTAssertEqual([272, 60, 59.4, 59, 1, 0, 5999, 7300, 200_000].map(shortCountdown), ["4", "1", "1", "59", "1", "0", "99", tr("2h", "2u"), "2d"])
    }

    private func link(_ text: String, now: Date = Date()) throws -> Command { try Command(link: URL(string: text)!, now: now) }

    func testLinks() throws {
        var c = try link("eiland://start?name=pizza&title=Pizza%20oven&text=Bakker&icon=fork.knife&color=orange&value=2-1&progress=40&alert")
        XCTAssertEqual([c.id, c.title, c.detail, c.symbol, c.color, c.value], ["pizza", "Pizza oven", "Bakker", "fork.knife", "orange", "2-1"])
        XCTAssertEqual(c.verb, .start)
        XCTAssertEqual(c.progress, 0.4)
        XCTAssertEqual(c.alert, true)
        c = try link("eiland://stop?naam=pizza&klaar=1")
        XCTAssertEqual(c.outcome, .success)
        XCTAssertEqual(try link("eiland://timer?duration=25").seconds, 1500)
        XCTAssertEqual(try link("eiland://timer?duur=stop").seconds, 0)
        XCTAssertNil(try link("eiland://update?name=x&alert=no").alert)
    }

    func testLinksCannotDoMoreThanShowSomething() {
        for text in ["eiland://note?text=hello", "eiland://demo", "eiland://run?name=x", "eiland://", "https://start?name=x", "eiland://start",
                     "eiland://start?name=x&source=com.apple.Terminal", "eiland://start?name=x&attached=1", "eiland://start?name=x&file=/etc/passwd",
                     "eiland://timer", "eiland://timer?duration=-5", "eiland://timer?duration=5&title=x", "eiland://start?name=x&at=yesterday"] {
            XCTAssertThrowsError(try link(text), text)
        }
    }

    func testTheEndOfSomethingLaterIsLaterToo() throws {
        let now = Date(), day: TimeInterval = 86_400
        let later = now.addingTimeInterval(3 * day), format = DateFormatter()
        format.dateFormat = "yyyy-MM-dd HH:mm"
        format.locale = Locale(identifier: "en_US_POSIX")
        var c = Command(.start)
        // Written the other way around on purpose.
        try c.apply([("until", "12:00"), ("at", format.string(from: later))], now: now)
        XCTAssertGreaterThan(c.until!, c.at!)
        XCTAssertLessThanOrEqual(c.until! - c.at!, day + 3600)
        XCTAssertThrowsError(try c.apply([("at", "2020-01-01 10:00")], now: now))
        XCTAssertThrowsError(try c.apply([("value", "much too long a value")], now: now))
        try c.apply([("until", ""), ("value", "")], now: now)
        XCTAssertEqual(c.until, 0)
        XCTAssertEqual(c.value, "")
    }

    func testAPlanSurvivesARestartAndKnowsWhatIsOver() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("eiland-plan-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date()
        func plan(_ id: String, _ at: TimeInterval, until: TimeInterval? = nil) -> Command {
            var c = Command(.start)
            c.id = id
            c.at = now.timeIntervalSince1970 + at
            c.until = until.map { now.timeIntervalSince1970 + $0 }
            return c
        }
        var schedule = Schedule(folder: folder)
        XCTAssertTrue(schedule.add(plan("later", 100)))
        XCTAssertTrue(schedule.add(plan("first", 50, until: 500)))
        XCTAssertTrue(schedule.add(plan("over", 60, until: 90)))
        XCTAssertTrue(schedule.add(plan("later", 200)))
        schedule = Schedule(folder: folder)
        XCTAssertEqual(schedule.commands.map(\.id), ["first", "over", "later"])
        XCTAssertEqual(schedule.due(now), [])
        // Asleep through both: only the one that still runs starts.
        XCTAssertEqual(schedule.due(now.addingTimeInterval(120)).map(\.id), ["first"])
        XCTAssertEqual(Schedule(folder: folder).commands.map(\.id), ["later"])
        XCTAssertTrue(schedule.due(now.addingTimeInterval(9 * 3600)).isEmpty)
        XCTAssertFalse(schedule.remove("later"))
        for i in 0..<Schedule.limit { XCTAssertTrue(schedule.add(plan("\(i)", 100))) }
        XCTAssertFalse(schedule.add(plan("one too many", 100)))
        XCTAssertTrue(schedule.remove("3"))
    }

    func testCalls() {
        var calls = CallTracker()
        let start = Date()
        func hear(_ after: TimeInterval, _ users: [(String, Bool, Bool)]) -> String? {
            calls.update(users.map { .init(bundle: $0.0, input: $0.1, output: $0.2) }, now: start.addingTimeInterval(after))
            return calls.session?.app.name
        }
        // Dictation, a browser, a voice message and just listening are no calls.
        for (i, users) in [[("com.superduper.dictation", true, true)], [("com.google.Chrome.helper", true, true)], [("net.whatsapp.WhatsApp", true, false)],
                           [("com.hnc.Discord", false, true)], [("com.apple.corespeechd", true, false), ("com.hnc.Discord", false, true)]].enumerated() {
            XCTAssertNil(hear(Double(i), users))
        }
        XCTAssertEqual(hear(10, [("com.hnc.Discord.helper.Renderer", true, false), ("com.hnc.Discord.helper", false, true)]), "Discord")
        // Muted, and later talking again.
        XCTAssertEqual(hear(60, [("com.hnc.Discord.helper", false, true)]), "Discord")
        XCTAssertEqual(hear(300, [("com.hnc.Discord.helper", false, true)]), "Discord")
        XCTAssertEqual(calls.session?.started, start.addingTimeInterval(10))
        // Silent for a moment only.
        XCTAssertEqual(hear(400, []), "Discord")
        XCTAssertEqual(hear(402, [("com.hnc.Discord", true, true)]), "Discord")
        XCTAssertEqual(hear(500, []), "Discord")
        XCTAssertNil(hear(503, []))
        // The sound of a message afterwards does not bring it back.
        XCTAssertNil(hear(504, [("com.hnc.Discord", false, true)]))
        XCTAssertEqual(hear(600, [("com.apple.VoiceMemos", true, false)]), tr("Voice Memos", "Dictafoon"))
        XCTAssertEqual(calls.session?.app.isRecorder, true)
        XCTAssertEqual(hear(610, [("com.apple.VoiceMemos", true, false), ("com.apple.avconferenced", true, true)]), "FaceTime")
        // Playing a recording back is not recording.
        _ = hear(700, []); _ = hear(704, [])
        XCTAssertNil(hear(705, [("com.apple.VoiceMemos", false, true)]))
    }

    func testNetworkNews() {
        let start = Date()
        func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }
        var watch = NetworkWatch()
        XCTAssertNil(watch.wifi(on: true, now: at(0)))
        XCTAssertNil(watch.path(online: true, shared: false, now: at(0)))
        // A hiccup.
        XCTAssertNil(watch.path(online: false, shared: false, now: at(10)))
        XCTAssertNil(watch.check(at(12)))
        XCTAssertNil(watch.path(online: true, shared: false, now: at(12.5)))
        XCTAssertNil(watch.next)
        // Really gone, and back.
        XCTAssertNil(watch.path(online: false, shared: false, now: at(20)))
        XCTAssertEqual(watch.next, at(23))
        XCTAssertEqual(watch.check(at(23)), .offline)
        XCTAssertNil(watch.check(at(40)))
        XCTAssertEqual(watch.path(online: true, shared: false, now: at(50)), .online)
        // Wi-Fi off gives one message, in whatever order macOS tells it, and none about the internet.
        XCTAssertNil(watch.path(online: false, shared: false, now: at(60)))
        XCTAssertEqual(watch.wifi(on: false, now: at(60.2)), .wifiOff)
        XCTAssertNil(watch.check(at(63)))
        XCTAssertNil(watch.wifi(on: true, now: at(80)))
        XCTAssertNil(watch.path(online: true, shared: false, now: at(83)))
        // Asleep and awake again.
        watch.fellAsleep(at(100))
        XCTAssertNil(watch.path(online: false, shared: false, now: at(101)))
        XCTAssertNil(watch.check(at(110)))
        watch.woke(at(1000))
        XCTAssertNil(watch.check(at(1005)))
        XCTAssertNil(watch.path(online: true, shared: false, now: at(1008)))
        XCTAssertNil(watch.path(online: false, shared: false, now: at(1009)))
        XCTAssertEqual(watch.next, at(1012))
        XCTAssertEqual(watch.check(at(1012)), .offline)
        // A phone as hotspot: once per connection.
        XCTAssertEqual(watch.path(online: true, shared: true, now: at(1020)), .hotspot)
        XCTAssertNil(watch.path(online: true, shared: true, now: at(1021)))
        XCTAssertNil(watch.path(online: true, shared: false, now: at(1030)))
        XCTAssertEqual(watch.path(online: true, shared: true, now: at(1040)), .hotspot)
        // Without a connection from the start there is no change to tell.
        var other = NetworkWatch()
        for second in 0..<20 { XCTAssertNil(other.path(online: false, shared: false, now: at(Double(second)))); XCTAssertNil(other.check(at(Double(second)))) }
        XCTAssertNil(other.path(online: true, shared: false, now: at(30)))
    }
}
