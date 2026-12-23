import EilandCore
import SwiftUI
import XCTest
@testable import Eiland

/// The calendar in the island, with a calendar that does not exist.
@MainActor
final class CalendarTests: XCTestCase {
    private var folder: URL!
    private var source: PretendCalendar!
    private var made = 0
    private var opened: [String] = []
    private var now = Date()
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        calendar.firstWeekday = 2
        return calendar
    }()
    private let zoom = CallLink("https://zoom.us/j/1")!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("eiland-\(UUID().uuidString)")
        for key in ["calendar", "disabledFeatures", "timerEnd", "timerPaused"] { UserDefaults.standard.removeObject(forKey: key) }
        (source, made, opened, now) = (PretendCalendar(), 0, [], Date())
    }
    override func tearDown() async throws {
        UserDefaults.standard.removeObject(forKey: "calendar")
        try? FileManager.default.removeItem(at: folder)
    }

    private func model() -> IslandModel {
        let model = IslandModel(folder: folder)
        model.muted = true
        model.shortcut.register = { _, _ in nil }
        model.isAway = { false }
        model.playerInFront.frontApp = { nil }
        model.firstIcon = 400
        model.agenda.makeSource = { [unowned self] in made += 1; return source }
        model.agenda.now = { [unowned self] in now }
        model.agenda.calendar = { [calendar] in calendar }
        model.agenda.openLink = { [unowned self] in opened.append($0.absoluteString) }
        model.agenda.openCalendar = { [unowned self] in opened.append("Calendar") }
        model.wire()
        return model
    }

    private func event(_ title: String, in minutes: Double, lasts: Double = 60, call: Bool = false) -> AgendaEvent {
        let start = now.addingTimeInterval(minutes * 60)
        return AgendaEvent(id: "\(title)/\(start.timeIntervalSince1970)", title: title, start: start, end: start.addingTimeInterval(lasts * 60), call: call ? zoom : nil)
    }

    /// A machine that is busy gets the time it needs.
    private func until(_ what: String = "", _ done: () -> Bool) async throws {
        for _ in 0..<200 where !done() { try await Task.sleep(for: .seconds(0.05)) }
        XCTAssertTrue(done(), what)
    }

    private func titles(_ model: IslandModel) -> [String] { model.stack.ids.compactMap { model.tasks[$0]?.title } }
    private func announced(_ model: IslandModel) -> [String] {
        model.alerts.compactMap { if case .event(let event, let minutes) = $0.kind { "\(event.title) \(minutes)" } else { nil } }
    }
    private func follow(_ model: IslandModel) async { model.agenda.refresh(); await model.agenda.settled() }

    // MARK: On and off

    func testNothingHappensUntilTheUserTurnsItOn() async {
        let model = model()
        source.events = [event("Standup", in: 3)]
        await follow(model)
        XCTAssertEqual(made, 0, "not even a look at the permission")
        XCTAssertFalse(model.preferences.showsCalendar)
        XCTAssertEqual(model.pages, [.home])
        model.expand(.calendar)
        XCTAssertNil(model.page)
        XCTAssertNil(model.alert)
    }

    func testTurningItOnAsksOnceAndShowsThePage() async throws {
        let model = model()
        source.access = .unknown
        model.toggleCalendar()
        try await until { model.page == .calendar }
        XCTAssertEqual(source.asked, 1)
        XCTAssertTrue(model.preferences.showsCalendar)
        XCTAssertEqual(model.pages, [.home, .calendar])
        model.toggleCalendar()
        XCTAssertFalse(model.agenda.isOn || model.preferences.showsCalendar)
        XCTAssertNil(model.page, "its page goes with it")
        XCTAssertEqual(model.pages, [.home])
    }

    func testAfterANoOnlySystemSettingsCanChangeIt() async throws {
        let model = model()
        (source.access, source.answer) = (.unknown, false)
        model.toggleCalendar()
        try await until { source.asked == 1 }
        try await until { source.access == .refused }
        XCTAssertFalse(model.agenda.isOn || model.preferences.showsCalendar)
        XCTAssertEqual(opened, [], "whoever just said no is left alone")
        model.toggleCalendar()
        try await until { !opened.isEmpty }
        XCTAssertEqual(opened, ["x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars"])
        XCTAssertEqual(source.asked, 1)
        XCTAssertFalse(model.agenda.isOn)
        // The user turns the switch there.
        source.access = .granted
        try await until("notices it by itself") { model.agenda.isOn }
        XCTAssertTrue(model.preferences.showsCalendar)
        XCTAssertEqual(model.page, .calendar)
        model.agenda.turnOff()
    }

    func testTheMenuIsQuickerThanTheWait() async throws {
        let model = model()
        source.access = .refused
        model.toggleCalendar()
        try await until { !opened.isEmpty }
        source.access = .granted
        model.toggleCalendar()
        try await until { model.agenda.isOn }
        // Off again, and the wait from before does not turn it on.
        model.toggleCalendar()
        try await Task.sleep(for: .seconds(1.3))
        XCTAssertFalse(model.agenda.isOn || model.preferences.showsCalendar)
        XCTAssertNil(model.page)
    }

    func testAtTheStartItNeverOpensSystemSettings() async {
        let model = model()
        source.access = .refused
        let on = await model.agenda.turnOn(asks: false)
        XCTAssertFalse(on)
        XCTAssertEqual(opened, [])
    }

    func testAtTheStartItNeverAsks() async {
        let model = model()
        // It was on, but macOS forgot the answer after an update.
        source.access = .unknown
        let on = await model.agenda.turnOn(asks: false)
        XCTAssertFalse(on || model.agenda.isOn)
        XCTAssertEqual(source.asked, 0)
        await model.agenda.turnOn()
        XCTAssertTrue(model.agenda.isOn)
        XCTAssertEqual(source.asked, 1, "a click in the menu does ask")
    }

    func testWhenThePermissionIsTakenBack() async throws {
        let model = model()
        source.events = [event("Standup", in: 3)]
        await model.agenda.turnOn()
        await model.agenda.settled()
        model.expand(.calendar)
        source.access = .refused
        source.onChange()
        try await until { !model.agenda.isOn }
        XCTAssertNil(model.page)
        XCTAssertEqual(titles(model), [])
        XCTAssertNil(model.alert)
    }

    // MARK: The heads-up

    func testFiveMinutesBeforeAnEvent() async throws {
        let model = model()
        var declined = event("Declined", in: 4), day = event("Birthday", in: 4)
        (declined.declined, day.isAllDay) = (true, true)
        source.events = [event("Dentist", in: 5), event("Later", in: 6), declined, day]
        await model.agenda.turnOn()
        await model.agenda.settled()
        XCTAssertEqual(announced(model), ["Dentist 5"])
        let task = try XCTUnwrap(model.tasks.values.first)
        XCTAssertEqual(titles(model), ["Dentist"])
        XCTAssertEqual(task.until, source.events[0].start)
        XCTAssertEqual(task.symbol, "calendar")
        XCTAssertNil(task.call)
        XCTAssertTrue(model.handle(Command(.status)).text?.hasPrefix("calendar: Dentist") == true)
        // It says it once, also when the calendar synchronizes.
        model.alert.map { model.dismiss($0.id) }
        await follow(model)
        XCTAssertNil(model.alert)
        // And without a call it is over when it starts.
        now.addTimeInterval(300)
        await follow(model)
        XCTAssertEqual(titles(model), ["Later"])
        XCTAssertEqual(announced(model), ["Later 1"])
        model.agenda.turnOff()
    }

    func testTheTimerItselfComesByInTime() async throws {
        let model = model()
        now = Date()
        model.agenda.now = { Date() }
        source.events = [event("Soon", in: 5 + 0.02)]
        await model.agenda.turnOn()
        await model.agenda.settled()
        XCTAssertNil(model.alert)
        try await until { !announced(model).isEmpty }
        XCTAssertEqual(announced(model), ["Soon 5"])
        model.agenda.turnOff()
    }

    func testACallCanStillBeJoinedJustAfterTheStart() async throws {
        let model = model()
        source.events = [event("Call", in: 2, call: true)]
        await model.agenda.turnOn()
        await model.agenda.settled()
        model.alert.map { model.dismiss($0.id) }
        let id = try XCTUnwrap(model.stack.primary)
        XCTAssertEqual(model.tasks[id]?.symbol, "video.fill")
        now.addTimeInterval(121)
        model.passDeadlines(asIf: now)
        XCTAssertNil(model.alert, "it was announced already")
        XCTAssertEqual(model.tasks[id]?.label, .text(tr("now", "nu")))
        await follow(model)
        XCTAssertEqual(model.tasks[id]?.label, .text(tr("now", "nu")))
        now.addTimeInterval(300)
        await follow(model)
        XCTAssertEqual(model.stack.ids, [])
        model.agenda.turnOff()
    }

    func testNothingOldAfterSleepOrARestart() async {
        let model = model()
        source.events = [event("Missed", in: 10), event("Missed call", in: 12, call: true), event("Next", in: 482)]
        await model.agenda.turnOn()
        await model.agenda.settled()
        XCTAssertNil(model.alert)
        // Eight hours later the Mac wakes up.
        now.addTimeInterval(8 * 3600)
        await follow(model)
        XCTAssertEqual(announced(model), ["Next 2"], "that one is still to come")
        XCTAssertEqual(titles(model), ["Next"])
        model.agenda.turnOff()
        let second = self.model()
        now.addTimeInterval(180)
        await second.agenda.turnOn(asks: false)
        await second.agenda.settled()
        XCTAssertNil(second.alert)
        XCTAssertEqual(second.stack.ids, [])
        second.agenda.turnOff()
    }

    func testAnAlertThatWaitsKeepsTellingTheTruth() async {
        let model = model()
        model.isAway = { true }
        source.events = [event("Dentist", in: 5)]
        await model.agenda.turnOn()
        await model.agenda.settled()
        XCTAssertEqual(announced(model), ["Dentist 5"])
        XCTAssertTrue(model.alert?.waitsForYou == true)
        now.addTimeInterval(150)
        await follow(model)
        XCTAssertEqual(announced(model), ["Dentist 3"])
        XCTAssertEqual(model.alert?.face?.detail, tr("In 3 minutes", "Over 3 minuten"))
        now.addTimeInterval(151)
        await follow(model)
        XCTAssertNil(model.alert, "it has begun, so whoever comes back now has no use for this")
        model.agenda.turnOff()
    }

    func testMovedAndDeleted() async throws {
        let model = model()
        source.events = [event("Review", in: 4)]
        await model.agenda.turnOn()
        await model.agenda.settled()
        XCTAssertEqual(announced(model), ["Review 4"])
        source.events = [event("Review", in: 60)]
        try await until { titles(model).isEmpty }
        XCTAssertNil(model.alert, "not in four minutes any more")
        now.addTimeInterval(55 * 60)
        await follow(model)
        XCTAssertEqual(announced(model), ["Review 5"], "and announced again at its new time")
        source.events = []
        try await until { titles(model).isEmpty }
        XCTAssertNil(model.alert)
        model.agenda.turnOff()
    }

    func testTheEarliestInFront() async {
        let model = model()
        source.events = [event("Third", in: 4), event("First", in: 1), event("Second", in: 2), event("Fourth", in: 5)]
        await model.agenda.turnOn()
        await model.agenda.settled()
        XCTAssertEqual(titles(model), ["First", "Second", "Third"], "no more than three at once")
        XCTAssertEqual(announced(model), ["First 1", "Second 2", "Third 4"])
        // What someone opened stays in front.
        model.expand(.activity(model.stack.ids[1]))
        model.collapse()
        await follow(model)
        XCTAssertEqual(titles(model), ["Second", "First", "Third"])
        now.addTimeInterval(61)
        await follow(model)
        XCTAssertEqual(titles(model).first, "Second")
        XCTAssertEqual(Set(titles(model)), ["Second", "Third", "Fourth"])
        model.agenda.turnOff()
    }

    // MARK: Going there

    func testJoining() async throws {
        let model = model()
        source.events = [event("Call", in: 4, call: true)]
        await model.agenda.turnOn()
        await model.agenda.settled()
        let id = try XCTUnwrap(model.stack.primary)
        model.clickAlert()
        XCTAssertEqual(model.page, .activity(id), "a click on the alert shows the button, and joins nothing")
        XCTAssertEqual(opened, [])
        model.openFromPage(id)
        XCTAssertEqual(opened, ["https://zoom.us/j/1"])
        XCTAssertNil(model.page)
        XCTAssertEqual(model.stack.hidden, [id])
        await follow(model)
        XCTAssertNil(model.stack.primary, "and it stays out of the way")
        model.agenda.turnOff()
    }

    func testWithoutACallItGoesToTheCalendar() async {
        let model = model()
        source.events = [event("Dentist", in: 4)]
        await model.agenda.turnOn()
        await model.agenda.settled()
        model.clickAlert()
        XCTAssertEqual(opened, ["Calendar"])
        XCTAssertNil(model.alert)
        XCTAssertNil(model.page)
        model.openFromPage(model.stack.ids[0])
        XCTAssertEqual(opened, ["Calendar", "Calendar"])
        model.agenda.turnOff()
    }

    // MARK: The page

    func testWalkingThroughTheMonths() async {
        now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 22))!
        let model = model(), agenda = model.agenda
        source.events = [event("Party", in: 60, lasts: 180), event("Skating", in: 60 * 48)]
        await agenda.turnOn()
        await agenda.settled()
        model.expand(.calendar)
        XCTAssertEqual(agenda.plan.timed.map(\.event.title), ["Party"])
        XCTAssertTrue(agenda.isBusy(agenda.today, in: agenda.grid))
        agenda.move(by: 1)
        await agenda.settled()
        XCTAssertEqual(calendar.component(.month, from: agenda.grid.month), 1)
        XCTAssertEqual(agenda.plan.timed.map(\.event.title), ["Party"], "the day on the right stays until another one is chosen")
        XCTAssertEqual(agenda.grid.days.filter { agenda.isBusy($0, in: agenda.grid) }.map { calendar.component(.day, from: $0) }, [1, 2])
        agenda.pick(agenda.grid.days[1])
        XCTAssertEqual(agenda.plan.timed.map(\.event.title), ["Skating"])
        // Midnight passes with the page open.
        now.addTimeInterval(2 * 3600)
        await follow(model)
        XCTAssertEqual(calendar.component(.year, from: agenda.today), 2027)
        XCTAssertEqual(agenda.plan.timed.map(\.event.title), ["Skating"])
        // The next time it begins with today again.
        model.collapse()
        model.expand(.calendar)
        XCTAssertEqual(agenda.day, agenda.today)
        XCTAssertTrue(agenda.showsThisMonth)
        XCTAssertEqual(agenda.plan.timed.map(\.event.title), ["Party"], "until one o'clock")
        agenda.turnOff()
    }

    func testWhoeverKeepsTurningSeesTheMonths() async {
        let agenda = model().agenda
        await agenda.turnOn()
        let start = agenda.turn, month = agenda.grid.month
        agenda.move(by: 1)
        let turn = agenda.turn
        XCTAssertNotEqual(turn, start, "the first one fades in")
        for _ in 0..<3 { agenda.move(by: 1) }
        XCTAssertEqual(agenda.turn, turn, "the next ones are there at once")
        XCTAssertEqual(calendar.dateComponents([.month], from: month, to: agenda.grid.month).month, 4)
        agenda.showToday()
        XCTAssertNotEqual(agenda.turn, turn)
        XCTAssertEqual(agenda.grid.month, month)
        agenda.turnOff()
    }

    func testTheArrowKeysAndTheRoundButtonsComeByIt() async {
        let model = model()
        await model.agenda.turnOn()
        model.expand(.home)
        XCTAssertEqual(model.tools, [.calendar])
        model.swipe(.left)
        XCTAssertEqual(model.page, .calendar)
        model.swipe(.right)
        XCTAssertEqual(model.page, .home)
        model.shortcut.touched(.right, down: true)
        XCTAssertEqual(model.page, .calendar)
        model.shortcut.touched(.press, down: true)
        XCTAssertEqual(opened, ["Calendar"])
        XCTAssertNil(model.page)
        model.agenda.turnOff()
    }

    func testAColourOfTheIslandKeepsItsSymbol() {
        for color in [Color.green, .orange, .red, .blue, .purple, .pink] { XCTAssertEqual(color.onTop, .white, "\(color)") }
        XCTAssertEqual(Color(EventColor(red: 1, green: 0.9, blue: 0.5)).onTop, .black)
        XCTAssertEqual(Color(EventColor(red: 0.1, green: 0.1, blue: 0.4)).onTop, .white)
    }
}
