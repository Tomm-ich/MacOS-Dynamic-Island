#if DEBUG
import AppKit
import EilandCore

/// A calendar with made-up events. No test ever looks in the real one.
@MainActor
final class PretendCalendar: CalendarSource {
    var access = CalendarAccess.granted
    var answer = true
    var asked = 0
    var events: [AgendaEvent] = [] { didSet { onChange() } }
    var onChange: () -> Void = {}

    func ask() async -> Bool {
        asked += 1
        access = answer ? .granted : .refused
        return answer
    }
    func events(from start: Date, to end: Date) async -> [AgendaEvent] { events.filter { $0.start < end && ($0.end > start || $0.start >= start) } }
}

/// Belongs to part 10 of the self test: the calendar page, the alert for an event, and the event in the island.
extension SelfTest {
    func calendarPages() async {
        let agenda = model.agenda, source = PretendCalendar(), real = agenda.now
        agenda.makeSource = { source }
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        agenda.calendar = { calendar }
        defer { agenda.turnOff(); agenda.now = real; agenda.calendar = { Calendar.current } }
        func at(_ day: Int, _ hour: Int = 0, _ minute: Int = 0, month: Int = 12) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute)) ?? Date()
        }
        let blue = EventColor(red: 0.11, green: 0.6, blue: 0.96), green = EventColor(red: 0.39, green: 0.85, blue: 0.22), navy = EventColor(red: 0.05, green: 0.1, blue: 0.4)
        let orange = EventColor(red: 1, green: 0.58, blue: 0), purple = EventColor(red: 0.8, green: 0.45, blue: 0.88)
        let zoom = CallLink("https://zoom.us/j/123456789")
        func event(_ title: String, _ start: Date, minutes: Double = 60, allDay: Bool = false, place: String? = nil, _ color: EventColor, call: CallLink? = nil) -> AgendaEvent {
            AgendaEvent(id: title + "\(start.timeIntervalSince1970)", title: title, start: start, end: start.addingTimeInterval(minutes * 60), isAllDay: allDay, place: place, color: color, call: call)
        }
        let long = "An unreasonably long title that goes on and on, far past the edge of any island"
        let standups = [1, 2, 3, 4, 7, 8, 9, 10, 11, 14, 15, 16, 17, 18, 21, 22, 23].map { event("Stand-up", at($0, 9, 30), minutes: 15, blue) }
        let usual = standups + [event("Design Review", at(17, 14), blue, call: zoom), event("Lunch with Noor", at(17, 12, 30), orange), event("Dentist", at(17, 16, 15), minutes: 30, green),
                                event("Climbing", at(17, 19), minutes: 90, purple), event("Dinner", at(19, 19), orange), event("Christmas Day", at(25), minutes: 1440, allDay: true, green)]
        var now = at(17, 8, 40)
        agenda.now = { now }

        await agenda.turnOn()
        let item = controller.menu().items.first { $0.title == tr("Calendar", "Agenda") }
        check(item?.state == .on, "the menu has a switch for the calendar, and it is on")
        func page(_ name: String, _ events: [AgendaEvent], _ change: () -> Void = {}) async {
            source.events = events
            await agenda.settled()
            model.expand(.calendar)
            change()
            await agenda.settled()
            await look("calendar-" + name)
            model.collapse()
        }
        await page("plain", usual)
        now = at(17, 13, 57)
        await page("call-soon", usual)
        now = at(17, 21)
        await page("evening", usual)
        await page("another-day", usual) { agenda.pick(at(25)) }
        await page("another-month", usual) { agenda.move(by: 5) }
        await page("four-weeks", usual) { agenda.move(by: 2); agenda.pick(at(20, month: 14)) }
        now = at(17, 8, 40)
        await page("full", usual + (10...18).map { event(long, at(17, $0), navy, call: zoom) }
            + [event("Conference", at(16), minutes: 4 * 1440, allDay: true, purple), event(long, at(17), minutes: 1440, allDay: true, navy)])
        await page("empty", [])
        check(model.page == nil && model.pages.last == .calendar, "the calendar comes after the overview")

        // With the pointer: a day, the arrows, back to today, and a call that begins soon.
        now = at(17, 13, 57)
        source.events = usual
        await agenda.settled()
        model.expand(.calendar)
        await wait(0.6)
        let left = -PanelLayout.calendar.width / 2 + 20, first = row + (model.metrics.floating ? 4 : 0)
        await press(left + 25 * 4 + 12, first + 40 + 26.4 * 3 + 10)
        check(agenda.day == at(25), "a click on a day shows that day")
        await press(left + 7 * 25 - 12, first + 10)
        await press(left + 7 * 25 - 12, first + 10)
        check(agenda.grid.month == at(1, month: 14) && agenda.day == at(25), "the arrow goes to the next month, and the day stays")
        await look("calendar-pointer")
        await press(left + 7 * 25 - 38, first + 10)
        check(agenda.grid.month == at(1, month: 13), "and the other one goes back")
        await press(left + 20, first + 10)
        check(agenda.showsThisMonth && agenda.day == at(17), "the name of the month goes back to today")
        var joined: [URL] = []
        agenda.openLink = { joined.append($0) }
        await wait(0.3)
        await press(-left - 13, first + 25 + 14)
        check(joined == [zoom?.url] && model.page == nil, "the green button of an event opens its call")
        away()
        await wait(0.5)

        // The alert and the activity count in real time.
        source.events = []
        await agenda.settled()
        agenda.now = real
        func soon(_ title: String, in seconds: Double, place: String? = nil, _ color: EventColor, call: CallLink? = nil) -> AgendaEvent {
            event(title, Date(timeIntervalSinceNow: seconds), place: place, color, call: call)
        }
        func heads(_ name: String, _ event: AgendaEvent) async {
            let id = IslandModel.eventPrefix + event.id
            source.events = [event]
            await wait(0.5)
            await agenda.settled()
            if case .event? = model.alert?.kind { check(true, "announces \(name)") } else { check(event.start < Date(), "says nothing about \(name), which has begun") }
            if model.alert != nil { await look("event-alert-" + name) }
            model.alert.map { model.dismiss($0.id) }
            await snap("event-\(name)-closed")
            model.expand(.activity(id))
            await look("event-" + name)
            model.collapse()
            source.events = []
            await wait(0.5)
            await agenda.settled()
            check(!model.stack.contains(id), "an event that is gone leaves the island: \(name)")
        }
        await heads("call", soon("Design Review", in: 298, place: "Zoom", blue, call: zoom))
        await heads("place", soon("Dentist", in: 275, place: "Main Street 12", green))
        await heads("long", soon(long, in: 290, place: "The large meeting room on the fourth floor, behind the kitchen", navy, call: zoom))
        await heads("begun", soon("Design Review", in: -40, place: "Zoom", blue, call: zoom))
        // Two at once, with music.
        source.events = [soon("Lunch", in: 290, orange), soon("Design Review", in: 200, blue, call: zoom)]
        await wait(0.5)
        check(model.alerts.count == 2, "both are announced")
        while let alert = model.alert { model.dismiss(alert.id) }
        await snap("event-two-closed")
        check(model.stack.primary.flatMap { model.tasks[$0]?.title } == "Design Review", "the earliest is in front")
        var opened: [URL] = []
        agenda.openLink = { opened.append($0) }
        if let id = model.stack.primary {
            model.expand(.activity(id))
            await wait(0.6)
            await press(model.geometry.width / 2 - 20 - 23, row + 24)
            check(opened == [zoom?.url], "the green button opens the call")
            check(model.page == nil && model.stack.hidden == [id], "and the event makes way")
            away()
        }
    }
}
#endif
