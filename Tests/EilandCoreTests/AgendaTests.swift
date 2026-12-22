import XCTest
@testable import EilandCore

final class AgendaTests: XCTestCase {
    private func calendar(_ zone: String = "Europe/Amsterdam", monday: Bool = true) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        calendar.firstWeekday = monday ? 2 : 1
        return calendar
    }
    private func at(_ text: String, _ calendar: Calendar? = nil) -> Date {
        let numbers = text.split { !$0.isNumber }.compactMap { Int($0) }
        let parts = DateComponents(year: numbers[0], month: numbers[1], day: numbers[2], hour: numbers.count > 3 ? numbers[3] : 0, minute: numbers.count > 4 ? numbers[4] : 0)
        return (calendar ?? self.calendar()).date(from: parts)!
    }
    private func event(_ title: String, _ from: String, _ to: String, allDay: Bool = false, call: Bool = false, _ calendar: Calendar? = nil, _ change: (inout AgendaEvent) -> Void = { _ in }) -> AgendaEvent {
        var event = AgendaEvent(id: title, title: title, start: at(from, calendar), end: at(to, calendar), isAllDay: allDay, call: call ? CallLink("https://zoom.us/j/1") : nil)
        change(&event)
        return event
    }
    private func plan(_ events: [AgendaEvent], _ day: String, now: String = "2026-12-24 08:00", _ calendar: Calendar? = nil) -> DayPlan {
        let calendar = calendar ?? self.calendar()
        return DayPlan(events, on: calendar.startOfDay(for: at(day, calendar)), now: at(now, calendar), calendar)
    }

    // MARK: Which ones count

    func testDeclinedAndCancelledStayOut() {
        let events = [event("Yes", "2026-12-24 10:00", "2026-12-24 11:00"),
                      event("No", "2026-12-24 10:00", "2026-12-24 11:00") { $0.declined = true },
                      event("Off", "2026-12-24 10:00", "2026-12-24 11:00") { $0.cancelled = true }]
        XCTAssertEqual(AgendaEvent.counted(events).map(\.title), ["Yes"])
        XCTAssertEqual(plan(events, "2026-12-24").timed.map(\.event.title), ["Yes"])
        XCTAssertEqual(HeadsUp.current(events, now: at("2026-12-24 09:56")).map(\.title), ["Yes"])
        XCTAssertNil(HeadsUp.next(Array(events.dropFirst()), after: at("2026-12-24 09:00")))
        XCTAssertTrue(AgendaEvent.busyDays(AgendaEvent.counted(Array(events.dropFirst())), in: [at("2026-12-24")], calendar()).isEmpty)
    }

    func testInTwoCalendarsShowsOnce() {
        let plain = event("Standup", "2026-12-24 10:00", "2026-12-24 10:15") { $0.id = "work" }
        let joinable = event("Standup", "2026-12-24 10:00", "2026-12-24 10:15", call: true) { $0.id = "own" }
        XCTAssertEqual(AgendaEvent.counted([plain, joinable]).map(\.id), ["own"], "the one that you can join")
        XCTAssertEqual(AgendaEvent.counted([joinable, plain]).map(\.id), ["own"])
        let later = event("Standup", "2026-12-24 15:00", "2026-12-24 15:15")
        XCTAssertEqual(AgendaEvent.counted([later, plain]).count, 2)
    }

    func testInOrderOfTime() {
        let events = [event("C", "2026-12-24 12:00", "2026-12-24 13:00"), event("B", "2026-12-24 10:00", "2026-12-24 12:00"),
                      event("A", "2026-12-24 10:00", "2026-12-24 11:00"), event("D", "2026-12-24 10:00", "2026-12-24 11:00")]
        XCTAssertEqual(AgendaEvent.counted(events).map(\.title), ["A", "D", "B", "C"])
        XCTAssertEqual(AgendaEvent.counted(events.reversed()).map(\.title), ["A", "D", "B", "C"])
    }

    // MARK: A day

    func testTodayIsWhatIsLeftOfIt() {
        let events = [event("Early", "2026-12-24 09:00", "2026-12-24 10:00"), event("Now", "2026-12-24 10:00", "2026-12-24 11:00"), event("Later", "2026-12-24 15:00", "2026-12-24 16:00")]
        XCTAssertEqual(plan(events, "2026-12-24", now: "2026-12-24 10:30").timed.map(\.event.title), ["Now", "Later"])
        let evening = plan(events, "2026-12-24", now: "2026-12-24 16:00")
        XCTAssertTrue(evening.isEmpty && evening.isOver)
        XCTAssertFalse(plan([], "2026-12-24").isOver, "nothing at all is something else than nothing more")
        XCTAssertEqual(plan(events, "2026-12-24", now: "2026-12-25 10:30").timed.count, 3, "another day shows all of it")
        XCTAssertEqual(plan(events, "2026-12-24", now: "2026-12-23 10:30").timed.count, 3)
    }

    func testAtMostFourAndItSaysHowManyMore() {
        let hours = (9...14).map { event("\($0)", "2026-12-24 \($0):00", "2026-12-24 \($0):30") }
        XCTAssertEqual(plan(hours, "2026-12-24").timed.map(\.event.title), ["9", "10", "11", "12"])
        XCTAssertEqual(plan(hours, "2026-12-24").more, 2)
        XCTAssertEqual(plan(Array(hours.prefix(4)), "2026-12-24").more, 0)
        let days = (1...5).map { event("day \($0)", "2026-12-24", "2026-12-25", allDay: true) }
        let mixed = plan(hours + days, "2026-12-24")
        XCTAssertEqual([mixed.timed.count, mixed.whole.count, mixed.more], [3, 2, 6])
        XCTAssertEqual(plan(days, "2026-12-24").whole.count, 4)
        XCTAssertEqual(plan(Array(hours.prefix(2)) + days, "2026-12-24").whole.count, 3)
        XCTAssertEqual(plan(Array(hours.prefix(4)) + days.prefix(1), "2026-12-24").timed.count, 3)
    }

    func testOverMidnight() {
        let party = event("Party", "2026-12-24 21:00", "2026-12-25 02:00")
        XCTAssertEqual(plan([party], "2026-12-24").timed.map(\.time), [.between(party.start, party.end)])
        XCTAssertEqual(plan([party], "2026-12-25", now: "2026-12-25 01:00").timed.map(\.time), [.until(party.end)])
        XCTAssertTrue(plan([party], "2026-12-25", now: "2026-12-25 03:00").isEmpty)
        XCTAssertTrue(plan([party], "2026-12-26").isEmpty)
        // Until midnight is not on the next day.
        let film = event("Film", "2026-12-24 21:00", "2026-12-25 00:00")
        XCTAssertTrue(plan([film], "2026-12-25").isEmpty)
        XCTAssertEqual(plan([film], "2026-12-24").timed.map(\.time), [.between(film.start, film.end)])
        XCTAssertEqual(AgendaEvent.busyDays([party, film], in: MonthGrid(party.start, calendar()).days, calendar()), [at("2026-12-24"), at("2026-12-25")])
    }

    func testSomethingThatTakesDays() {
        let trip = event("Trip", "2026-12-24 14:00", "2026-12-27 11:00")
        XCTAssertEqual(plan([trip], "2026-12-24").timed.map(\.time), [.from(trip.start)])
        XCTAssertEqual(plan([trip], "2026-12-25").whole.map(\.title), ["Trip"])
        XCTAssertEqual(plan([trip], "2026-12-27").timed.map(\.time), [.until(trip.end)])
        XCTAssertEqual(plan([event("Moment", "2026-12-24 14:00", "2026-12-24 14:00")], "2026-12-24").timed.map(\.time), [.at(at("2026-12-24 14:00"))])
    }

    // MARK: All day

    func testAllDayIsADateAndNotAMoment() {
        // Both ways in which a program may write down the end.
        for end in ["2026-12-25 23:59", "2026-12-26 00:00"] {
            let christmas = event("Christmas", "2026-12-25", end, allDay: true)
            XCTAssertTrue(plan([christmas], "2026-12-24").isEmpty)
            XCTAssertEqual(plan([christmas], "2026-12-25").whole.count, 1)
            XCTAssertTrue(plan([christmas], "2026-12-26").isEmpty)
        }
        let week = event("Holiday", "2026-12-21", "2026-12-28", allDay: true)
        XCTAssertEqual(AgendaEvent.busyDays([week], in: MonthGrid(week.start, calendar()).days, calendar()).count, 7)
    }

    func testAllDayFromTheOtherSideOfTheWorld() {
        for zone in ["America/Los_Angeles", "Pacific/Auckland", "Pacific/Kiritimati", "Pacific/Pago_Pago", "Asia/Kolkata", "Europe/Amsterdam"] {
            let there = calendar(zone)
            let christmas = event("Christmas", "2026-12-25", "2026-12-26", allDay: true, there) { $0.zone = there.timeZone }
            XCTAssertEqual(plan([christmas], "2026-12-25").whole.count, 1, zone)
            XCTAssertTrue(plan([christmas], "2026-12-24").isEmpty, zone)
            XCTAssertTrue(plan([christmas], "2026-12-26").isEmpty, zone)
            XCTAssertEqual(AgendaEvent.busyDays([christmas], in: MonthGrid(at("2026-12-10"), calendar()).days, calendar()), [at("2026-12-25")], zone)
        }
        // macOS gives it as midnight here already. Then it must not be moved once more.
        let translated = event("Christmas", "2026-12-25", "2026-12-26", allDay: true) { $0.zone = TimeZone(identifier: "America/Los_Angeles") }
        XCTAssertEqual(AgendaEvent.busyDays([translated], in: MonthGrid(translated.start, calendar()).days, calendar()), [at("2026-12-25")])
    }

    // MARK: The heads-up

    func testFiveMinutesBefore() {
        let talk = event("Talk", "2026-12-24 10:00", "2026-12-24 11:00")
        XCTAssertTrue(HeadsUp.current([talk], now: at("2026-12-24 09:54")).isEmpty)
        XCTAssertEqual(HeadsUp.current([talk], now: at("2026-12-24 09:55")), [talk])
        XCTAssertEqual(HeadsUp.current([talk], now: at("2026-12-24 10:00").addingTimeInterval(-0.01)), [talk])
        XCTAssertTrue(HeadsUp.current([talk], now: at("2026-12-24 10:00")).isEmpty, "nothing to join, so it is over")
        XCTAssertTrue(HeadsUp.current([talk], now: at("2026-12-24 13:00")).isEmpty, "after a long sleep")
    }

    func testAfterTheStartOnlyWithACall() {
        let call = event("Call", "2026-12-24 10:00", "2026-12-24 11:00", call: true)
        XCTAssertEqual(HeadsUp.current([call], now: at("2026-12-24 10:04")), [call])
        XCTAssertTrue(HeadsUp.current([call], now: at("2026-12-24 10:05")).isEmpty)
        let short = event("Short", "2026-12-24 10:00", "2026-12-24 10:02", call: true)
        XCTAssertTrue(HeadsUp.current([short], now: at("2026-12-24 10:02")).isEmpty, "it is over")
        let moment = event("Moment", "2026-12-24 10:00", "2026-12-24 10:00", call: true)
        XCTAssertEqual(HeadsUp.over(moment), moment.start)
    }

    func testNeverForTheWholeDay() {
        let day = event("Birthday", "2026-12-25", "2026-12-26", allDay: true, call: true)
        XCTAssertTrue(HeadsUp.current([day], now: at("2026-12-24 23:58")).isEmpty)
        XCTAssertTrue(HeadsUp.current([day], now: at("2026-12-25 00:01")).isEmpty)
        XCTAssertNil(HeadsUp.next([day], after: at("2026-12-24 23:00")))
    }

    func testTheEarliestFirst() {
        let events = [event("B", "2026-12-24 10:03", "2026-12-24 11:00"), event("A", "2026-12-24 10:00", "2026-12-24 11:00")]
        XCTAssertEqual(HeadsUp.current(events, now: at("2026-12-24 09:59")).map(\.title), ["A", "B"])
        XCTAssertEqual(HeadsUp.current(events, now: at("2026-12-24 09:56")).map(\.title), ["A"])
    }

    func testWhenToLookAgain() {
        let call = event("Call", "2026-12-24 10:00", "2026-12-24 11:00", call: true), start = call.start
        XCTAssertEqual(HeadsUp.next([call], after: at("2026-12-24 08:00")), at("2026-12-24 09:55"))
        XCTAssertEqual(HeadsUp.next([call], after: at("2026-12-24 09:55")), at("2026-12-24 09:56"))
        XCTAssertEqual(HeadsUp.next([call], after: start.addingTimeInterval(-1)), start)
        XCTAssertEqual(HeadsUp.next([call], after: start), at("2026-12-24 10:05"))
        XCTAssertNil(HeadsUp.next([call], after: at("2026-12-24 10:05")))
        XCTAssertEqual(HeadsUp.minutes(until: call, now: start.addingTimeInterval(-300)), 5)
        XCTAssertEqual(HeadsUp.minutes(until: call, now: start.addingTimeInterval(-299.9)), 5, "a timer is never exactly on time")
        XCTAssertEqual(HeadsUp.minutes(until: call, now: start.addingTimeInterval(-240)), 4)
        XCTAssertEqual(HeadsUp.minutes(until: call, now: start.addingTimeInterval(-3)), 1)
    }

    // MARK: Summer time

    func testTheNightTheClockGoesForward() {
        // At 2:00 on 29 March 2026 it becomes 3:00.
        let early = event("Early", "2026-03-29 03:00", "2026-03-29 04:00")
        XCTAssertEqual(early.start.timeIntervalSince(at("2026-03-29 01:55")), 300)
        XCTAssertEqual(HeadsUp.current([early], now: at("2026-03-29 01:55")), [early])
        XCTAssertTrue(HeadsUp.current([early], now: at("2026-03-29 01:54")).isEmpty)
        // The day has 23 hours and is still one day.
        let day = event("Day", "2026-03-29", "2026-03-30", allDay: true)
        XCTAssertEqual(AgendaEvent.busyDays([day], in: MonthGrid(day.start, calendar()).days, calendar()), [at("2026-03-29")])
        let late = event("Late", "2026-03-29 23:00", "2026-03-30 00:00")
        XCTAssertTrue(plan([late], "2026-03-30", now: "2026-03-01").isEmpty)
        XCTAssertEqual(plan([late], "2026-03-29", now: "2026-03-01").timed.count, 1)
    }

    func testTheNightTheClockGoesBack() {
        // On 25 October 2026 the hour from 2:00 to 3:00 happens twice, so this day has 25 hours.
        let last = event("Last", "2026-10-25 23:30", "2026-10-26 00:00")
        XCTAssertEqual(plan([last], "2026-10-25", now: "2026-10-01").timed.count, 1)
        XCTAssertTrue(plan([last], "2026-10-26", now: "2026-10-01").isEmpty)
        let second = event("Second time", "2026-10-25 01:59", "2026-10-25 04:00") { $0.start = self.at("2026-10-25 01:30").addingTimeInterval(5400) }
        XCTAssertEqual(HeadsUp.current([second], now: second.start.addingTimeInterval(-240)), [second])
        XCTAssertTrue(HeadsUp.current([second], now: second.start.addingTimeInterval(-3600)).isEmpty, "the same time on the clock, an hour earlier")
        let night = event("Night", "2026-10-24 22:00", "2026-10-25 22:30")
        XCTAssertEqual(plan([night], "2026-10-24", now: "2026-10-01").timed.map(\.time), [.from(night.start)], "25 and a half hours")
    }

    func testEveryDayOfEveryMonthOnce() {
        // In Chile and Lebanon the clock goes forward at midnight, so there the day begins at 1:00.
        for zone in ["Europe/Amsterdam", "America/New_York", "America/Santiago", "Asia/Beirut", "Australia/Lord_Howe", "Asia/Kathmandu"] {
            for monday in [true, false] {
                let calendar = calendar(zone, monday: monday)
                var grid = MonthGrid(at("2026-01-15", calendar), calendar), last = grid.month.addingTimeInterval(-3600)
                for month in 1...24 {
                    XCTAssertEqual(calendar.component(.month, from: grid.month), (month - 1) % 12 + 1)
                    XCTAssertEqual(grid.days.map { calendar.component(.day, from: $0) }, Array(1...calendar.range(of: .day, in: .month, for: grid.month)!.count), zone)
                    XCTAssertTrue((4...6).contains(grid.weeks.count))
                    for week in grid.weeks {
                        XCTAssertEqual(week.count, 7)
                        for (column, day) in week.enumerated() {
                            guard let day else { continue }
                            XCTAssertEqual(calendar.component(.weekday, from: day) - 1, MonthGrid.weekdays(calendar)[column])
                            XCTAssertEqual(day, calendar.startOfDay(for: day))
                            XCTAssertGreaterThan(day, last)
                            last = day
                        }
                    }
                    let next = grid.moved(by: 1, calendar)
                    XCTAssertEqual(grid.next, next.month)
                    XCTAssertEqual(next.moved(by: -1, calendar), grid)
                    grid = next
                }
            }
        }
    }

    func testTheWeekStartsAsItDoesHere() {
        let december = at("2026-12-24")
        let monday = MonthGrid(december, calendar()), sunday = MonthGrid(december, calendar(monday: false))
        XCTAssertEqual(MonthGrid.weekdays(calendar()), [1, 2, 3, 4, 5, 6, 0])
        XCTAssertEqual(MonthGrid.weekdays(calendar(monday: false)), [0, 1, 2, 3, 4, 5, 6])
        // 1 December 2026 is a Tuesday.
        XCTAssertEqual(monday.weeks[0].firstIndex { $0 != nil }, 1)
        XCTAssertEqual(sunday.weeks[0].firstIndex { $0 != nil }, 2)
        XCTAssertEqual(monday.days, sunday.days)
        // February 2027 begins on a Monday and has exactly four weeks.
        XCTAssertEqual(MonthGrid(at("2027-02-10"), calendar()).weeks.count, 4)
        XCTAssertEqual(MonthGrid(at("2027-02-10"), calendar(monday: false)).weeks.count, 5)
        XCTAssertEqual(MonthGrid(at("2027-05-10"), calendar()).weeks.count, 6)
        XCTAssertEqual(MonthGrid(at("2027-01-31"), calendar()).moved(by: 1, calendar()).days.count, 28)
    }

    func testAnotherCalendarThanTheGregorian() {
        for identifier in [Calendar.Identifier.buddhist, .hebrew, .islamicUmmAlQura, .persian, .chinese, .japanese] {
            var other = Calendar(identifier: identifier)
            other.timeZone = calendar().timeZone
            let grid = MonthGrid(at("2026-12-24"), other)
            XCTAssertTrue((29...32).contains(grid.days.count), "\(identifier)")
            XCTAssertTrue(grid.days.contains(at("2026-12-24")), "\(identifier)")
            let christmas = event("Christmas", "2026-12-25", "2026-12-26", allDay: true, calendar("Pacific/Auckland")) { $0.zone = TimeZone(identifier: "Pacific/Auckland") }
            XCTAssertTrue(christmas.isOn(at("2026-12-25"), other) && !christmas.isOn(at("2026-12-24"), other), "\(identifier)")
        }
    }

    // MARK: The rest

    func testDarkColoursCanBeReadOnBlack() {
        for color in [EventColor(red: 0, green: 0, blue: 0), .init(red: 0, green: 0, blue: 0.5), .init(red: 0.4, green: 0.1, blue: 0), .init(red: 0, green: 0, blue: 1)] {
            XCTAssertGreaterThanOrEqual((color.onBlack.luminance + 0.05) / 0.05, 4.5)
        }
        let orange = EventColor(red: 1, green: 0.6, blue: 0)
        XCTAssertEqual(orange.onBlack, orange, "what is light enough stays as it is")
    }

    func testEventsKeepTheirPlacesTogether() {
        var stack = ActivityStack()
        for id in ["late", "music", "early", "timer"] { stack.add(id) }
        XCTAssertEqual(stack.ids, ["timer", "early", "music", "late"])
        stack.arrange(["late", "gone", "early"])
        XCTAssertEqual(stack.ids, ["timer", "late", "music", "early"])
        stack.arrange([])
        XCTAssertEqual(stack.ids, ["timer", "late", "music", "early"])
    }
}
