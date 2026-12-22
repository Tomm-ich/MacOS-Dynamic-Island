import XCTest
@testable import EilandCore

final class MomentTests: XCTestCase {
    private let amsterdam: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        return calendar
    }()
    private var now: Date { amsterdam.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 18, minute: 0))! }

    func testALengthOfTimeIsAMomentToo() {
        XCTAssertEqual(parseMoment("40m", after: now, calendar: amsterdam), now.addingTimeInterval(2400))
        XCTAssertEqual(parseMoment("1h15m", after: now, calendar: amsterdam), now.addingTimeInterval(4500))
        XCTAssertEqual(parseMoment("1h15", after: now, calendar: amsterdam), now.addingTimeInterval(4500))
        XCTAssertEqual(parseMoment("90 s", after: now, calendar: amsterdam), now.addingTimeInterval(90))
        XCTAssertNil(parseMoment("40", after: now, calendar: amsterdam), "forty what?")
    }

    func testClockTimesStayClockTimes() {
        let evening = amsterdam.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 18, minute: 40))!
        XCTAssertEqual(parseMoment("18:40", after: now, calendar: amsterdam), evening)
        XCTAssertEqual(parseMoment("6:40 pm", after: now, calendar: amsterdam), evening)
        XCTAssertEqual(parseMoment("7 pm", after: now, calendar: amsterdam), evening.addingTimeInterval(1200))
        XCTAssertEqual(parseMoment("18:40:30", after: now, calendar: amsterdam), evening.addingTimeInterval(30))
        for wrong in ["7", "25:00", "18:4", "18:60", "13 pm", "18:40:99", "1:2:3:4", "pm", ""] { XCTAssertNil(parseMoment(wrong, after: now, calendar: amsterdam), wrong) }
    }

    func testDatesFromScriptsAndShortcuts() {
        let wanted = amsterdam.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 20, minute: 45))!
        for text in ["2026-12-24 20:45", "2026-12-24 20:45:00", "2026-12-24T20:45:00", "2026-12-24T20:45:00+01:00", "2026-12-24T19:45:00.000Z"] {
            XCTAssertEqual(parseMoment(text, after: now, calendar: amsterdam), wanted, text)
        }
        XCTAssertNil(parseMoment("2026-02-30 20:45", after: now, calendar: amsterdam))
    }

    func testTheYearIsTheSameOnAMacWithAnotherCalendar() {
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = amsterdam.timeZone
        XCTAssertEqual(parseMoment("2026-12-24 20:45", after: now, calendar: buddhist), now.addingTimeInterval(2.75 * 3600))
    }

    func testUntilCountsFromTheStart() throws {
        var command = Command(.start)
        try command.apply([("until", "40m"), ("at", "2h")], now: now)
        XCTAssertEqual(command.at, now.addingTimeInterval(7200).timeIntervalSince1970)
        XCTAssertEqual(command.until, now.addingTimeInterval(9600).timeIntervalSince1970)
    }
}

final class KeepingTests: XCTestCase {
    private var folder: URL!
    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("eiland-\(UUID().uuidString)")
    }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func start(_ id: String, since: Double? = nil, at: Double? = nil, title: String? = nil) -> Command {
        var c = Command(.start)
        (c.id, c.since, c.at, c.title) = (id, since, at, title)
        return c
    }

    func testRunningActivitiesSurviveARestart() {
        var running = RunningActivities(folder: folder)
        running.add(start("pizza", since: 1000, title: "Pizza"))
        running.add(start("match", since: 2000))
        var news = Command(.update)
        (news.id, news.value) = ("pizza", "2-1")
        running.change(news)
        running.remove("match")
        running.remove("unknown")

        var next = RunningActivities(folder: folder)
        let restored = next.restore()
        XCTAssertEqual(restored.map(\.id), ["pizza"])
        XCTAssertEqual(restored.first?.title, "Pizza")
        XCTAssertEqual(restored.first?.value, "2-1")
        // Whoever does not pick them up again has forgotten them.
        var third = RunningActivities(folder: folder)
        XCTAssertEqual(third.restore(), [])
    }

    func testOnlyThisUserCanReadThem() throws {
        var running = RunningActivities(folder: folder)
        running.add(start("a", since: 1))
        let attributes = try FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent("running.json").path)
        XCTAssertEqual(attributes[.posixPermissions] as? Int, 0o600)
    }

    func testAPlanCanStillChange() {
        let tomorrow = Date().timeIntervalSince1970 + 86_400
        var schedule = Schedule(folder: folder)
        XCTAssertTrue(schedule.add(start("match", at: tomorrow, title: "Ajax")))
        var news = Command(.update)
        (news.id, news.at, news.detail) = ("match", tomorrow + 3600, "Later")
        XCTAssertEqual(schedule.change(news), .done)
        XCTAssertEqual(schedule.commands.count, 1)
        XCTAssertEqual(schedule.commands.first?.title, "Ajax")
        XCTAssertEqual(schedule.commands.first?.detail, "Later")
        XCTAssertEqual(schedule.next?.timeIntervalSince1970, tomorrow + 3600)
        news.id = "other"
        XCTAssertEqual(schedule.change(news), .unknown)
    }

    func testAPlanThatMovesKeepsItsLength() {
        let evening = Date().timeIntervalSince1970 + 86_400
        var schedule = Schedule(folder: folder), plan = start("match", at: evening)
        plan.until = evening + 7200
        XCTAssertTrue(schedule.add(plan))
        var news = Command(.update)
        (news.id, news.at) = ("match", evening + 10_000)
        XCTAssertEqual(schedule.change(news), .done)
        XCTAssertEqual(schedule.commands.first?.until, evening + 17_200)
        XCTAssertEqual(schedule.due(Date(timeIntervalSince1970: evening + 10_001)).count, 1, "and it does begin")
        XCTAssertTrue(schedule.add(plan))
        (news.at, news.until) = (nil, evening - 3600)
        XCTAssertEqual(schedule.change(news), .endsTooEarly)
        XCTAssertEqual(schedule.commands.first?.until, evening + 7200, "and nothing changed")
        news.until = 0
        XCTAssertEqual(schedule.change(news), .done, "without an end it is fine")
    }
}

final class RoundsTests: XCTestCase {
    func testFourRoundsAndThenALongBreak() {
        var kind = TimerKind.focus(round: 1), minutes: [Int] = []
        for _ in 0..<9 {
            minutes.append(Int((kind.length ?? 0) / 60))
            kind = kind.next!
        }
        XCTAssertEqual(minutes, [25, 5, 25, 5, 25, 5, 25, 15, 25])
        XCTAssertEqual(kind, .pause(after: 1), "and it begins again")
        XCTAssertNil(TimerKind.plain.next)
    }

    func testARestartKeepsTheRound() {
        for kind in [TimerKind.plain, .focus(round: 1), .focus(round: 4), .pause(after: 1), .pause(after: 4)] { XCTAssertEqual(TimerKind(stored: kind.stored), kind) }
        XCTAssertEqual(TimerKind(stored: 99), .focus(round: 4))
        XCTAssertEqual(TimerKind(stored: .min), .pause(after: 4))
    }

    func testWordsForATimer() throws {
        var command = Command(.timer)
        XCTAssertTrue(command.setTimer("Focus"))
        XCTAssertEqual(command.seconds, 1500)
        XCTAssertEqual(command.value, Command.focus)
        XCTAssertTrue(command.setTimer("25"))
        XCTAssertEqual(command.seconds, 1500)
        XCTAssertNil(command.value)
        XCTAssertTrue(command.setTimer("stop"))
        XCTAssertEqual(command.seconds, 0)
        XCTAssertFalse(command.setTimer("soon"))
        XCTAssertEqual(try Command(link: URL(string: "eiland://timer?duration=focus")!).value, Command.focus)
    }
}

final class ScreenChoiceTests: XCTestCase {
    private let laptop = ScreenChoice.Screen(id: "laptop", hasNotch: true), desk = ScreenChoice.Screen(id: "desk", hasNotch: false)

    func testTheNotchWinsUntilSomeoneChooses() {
        XCTAssertEqual(ScreenChoice.index(in: [desk, laptop], chosen: nil), 1)
        XCTAssertEqual(ScreenChoice.index(in: [desk, laptop], chosen: "desk"), 0)
        XCTAssertEqual(ScreenChoice.index(in: [desk], chosen: nil), 0)
        XCTAssertNil(ScreenChoice.index(in: [], chosen: "desk"))
    }

    func testAScreenThatIsGoneLeavesTheIslandInView() {
        XCTAssertEqual(ScreenChoice.index(in: [laptop], chosen: "desk"), 0)
        XCTAssertEqual(ScreenChoice.index(in: [desk], chosen: "laptop"), 0)
    }
}
