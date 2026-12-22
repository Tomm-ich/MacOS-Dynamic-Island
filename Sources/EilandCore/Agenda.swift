import Foundation

/// The colour of a calendar, with every part from 0 to 1.
public struct EventColor: Equatable {
    public var red: Double, green: Double, blue: Double

    public init(red: Double, green: Double, blue: Double) { (self.red, self.green, self.blue) = (red, green, blue) }

    /// How light it looks, from 0 for black to 1 for white.
    public var luminance: Double {
        func linear(_ part: Double) -> Double { part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// The island is black, and a navy blue calendar would disappear in it. As light as words need to be, 4.5 to 1.
    public var onBlack: EventColor {
        var color = self
        for _ in 0..<40 where color.luminance < 0.18 {
            color.red += (1 - color.red) * 0.05
            color.green += (1 - color.green) * 0.05
            color.blue += (1 - color.blue) * 0.05
        }
        return color
    }
}

/// One event, or one time of an event that repeats.
public struct AgendaEvent: Equatable, Identifiable {
    /// Another one when it moves, because then it is news again.
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    /// In which an all-day event was made, if it says so.
    public var zone: TimeZone?
    public var place: String?
    public var color: EventColor
    public var call: CallLink?
    /// The user said no.
    public var declined: Bool
    public var cancelled: Bool

    public init(id: String, title: String, start: Date, end: Date, isAllDay: Bool = false, zone: TimeZone? = nil, place: String? = nil,
                color: EventColor = EventColor(red: 0.2, green: 0.6, blue: 1), call: CallLink? = nil, declined: Bool = false, cancelled: Bool = false) {
        (self.id, self.title, self.start, self.end) = (id, title, start, max(start, end))
        (self.isAllDay, self.zone, self.place, self.color) = (isAllDay, zone, place, color)
        (self.call, self.declined, self.cancelled) = (call, declined, cancelled)
    }

    /// The first and the last day it is on, both as the start of that day.
    public func days(_ calendar: Calendar) -> (first: Date, last: Date) {
        // Until midnight is not yet the next day.
        let last = max(start, end.addingTimeInterval(-1))
        guard isAllDay, let zone, calendar.startOfDay(for: start) != start else { return (calendar.startOfDay(for: start), calendar.startOfDay(for: last)) }
        // Christmas is on the 25th, also when it was written down on the other side of the world.
        var there = Calendar(identifier: .gregorian), here = there
        (there.timeZone, here.timeZone) = (zone, calendar.timeZone)
        func day(_ date: Date) -> Date {
            let parts = there.dateComponents([.era, .year, .month, .day], from: date)
            return calendar.startOfDay(for: here.date(from: parts) ?? date)
        }
        return (day(start), day(last))
    }

    public func isOn(_ day: Date, _ calendar: Calendar) -> Bool {
        let days = days(calendar)
        return days.first <= day && day <= days.last
    }

    /// Without what was declined or cancelled, in order of time. What is in two calendars shows once.
    public static func counted(_ events: [AgendaEvent]) -> [AgendaEvent] {
        var kept: [AgendaEvent] = []
        for event in events where !event.declined && !event.cancelled {
            let same = kept.firstIndex { $0.start == event.start && $0.end == event.end && $0.title == event.title && $0.isAllDay == event.isAllDay }
            guard let same else { kept.append(event); continue }
            // The one that you can join says more.
            if kept[same].call == nil, event.call != nil { kept[same] = event }
        }
        return kept.sorted(by: isBefore)
    }

    static func isBefore(_ a: AgendaEvent, _ b: AgendaEvent) -> Bool {
        if a.start != b.start { return a.start < b.start }
        if a.end != b.end { return a.end < b.end }
        return a.title == b.title ? a.id < b.id : a.title < b.title
    }

    /// Every day that has something, for the dots.
    public static func busyDays(_ events: [AgendaEvent], in days: [Date], _ calendar: Calendar) -> Set<Date> {
        let spans = events.map { $0.days(calendar) }
        return Set(days.filter { day in spans.contains { $0.first <= day && day <= $0.last } })
    }
}

/// When the island tells about an event by itself.
public enum HeadsUp {
    public static let ahead: TimeInterval = 5 * 60
    /// Whoever is late can still join for a while.
    public static let late: TimeInterval = 5 * 60

    /// What starts soon, or has a call that just began. The earliest first.
    public static func current(_ events: [AgendaEvent], now: Date) -> [AgendaEvent] {
        AgendaEvent.counted(events).filter { !$0.isAllDay && $0.start.addingTimeInterval(-ahead) <= now && now < over($0) }
    }

    /// From a little before it starts until it ends.
    public static func canJoin(_ event: AgendaEvent, now: Date) -> Bool {
        event.call != nil && !event.isAllDay && event.start.addingTimeInterval(-ahead) <= now && now < event.end
    }

    /// From then on there is no reason to show it.
    public static func over(_ event: AgendaEvent) -> Date {
        event.call == nil ? event.start : max(event.start, min(event.end, event.start.addingTimeInterval(late)))
    }

    /// Rounded up: at 4 minutes and 59 seconds it still says 5.
    public static func minutes(until event: AgendaEvent, now: Date) -> Int { max(1, Int((event.start.timeIntervalSince(now) / 60).rounded(.up))) }

    /// The next moment that something changes, which is every whole minute of the last five.
    public static func next(_ events: [AgendaEvent], after now: Date) -> Date? {
        AgendaEvent.counted(events).filter { !$0.isAllDay }.flatMap { event in
            (0...Int(ahead / 60)).map { event.start.addingTimeInterval(Double(-60 * $0)) } + [over(event)]
        }
        .filter { $0 > now }.min()
    }
}

/// What the page shows about one day.
public struct DayPlan: Equatable {
    public enum Time: Equatable { case at(Date), between(Date, Date), from(Date), until(Date) }
    public struct Entry: Equatable, Identifiable {
        public var event: AgendaEvent
        public var time: Time
        public var id: String { event.id }
    }

    /// The whole day, or a part of something that takes days.
    public private(set) var whole: [AgendaEvent] = []
    public private(set) var timed: [Entry] = []
    /// What there is no room for.
    public private(set) var more = 0
    /// There was something today, but that is behind us.
    public private(set) var isOver = false
    public var isEmpty: Bool { whole.isEmpty && timed.isEmpty }

    /// - Parameter day: as the start of that day.
    public init(_ events: [AgendaEvent], on day: Date, now: Date, _ calendar: Calendar) {
        let next = calendar.date(byAdding: .day, value: 1, to: day).map(calendar.startOfDay) ?? day.addingTimeInterval(86_400)
        let isToday = calendar.startOfDay(for: now) == day
        for event in AgendaEvent.counted(events) where event.isOn(day, calendar) {
            if event.isAllDay || (event.start <= day && event.end >= next) { whole.append(event); continue }
            if isToday, event.end <= now, event.start <= now { isOver = true; continue }
            timed.append(Entry(event: event, time: Self.time(of: event, from: day, to: next)))
        }
        let all = whole.count + timed.count
        // Four events fit, or three with something for the whole day above them.
        timed = Array(timed.prefix(whole.isEmpty ? 4 : 3))
        whole = Array(whole.prefix(timed.count == 3 ? 2 : timed.count == 2 ? 3 : 4))
        more = all - whole.count - timed.count
    }

    private static func time(of event: AgendaEvent, from day: Date, to next: Date) -> Time {
        if event.start < day { return .until(event.end) }
        if event.end == event.start { return .at(event.start) }
        // A party ends after midnight, a conference after days.
        return event.end <= next || event.end.timeIntervalSince(event.start) < 86_400 ? .between(event.start, event.end) : .from(event.start)
    }
}

/// The days of a month in rows of a week, that begins on the day that is usual here.
public struct MonthGrid: Equatable {
    /// Its first day. Every day is given as its start, which is not always midnight.
    public let month: Date
    public let next: Date
    /// nil belongs to the month before or after it.
    public let weeks: [[Date?]]
    public var days: [Date] { weeks.joined().compactMap { $0 } }

    public init(_ date: Date, _ calendar: Calendar) {
        let first = calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
        let count = calendar.range(of: .day, in: .month, for: date)?.count ?? 30
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: first).map(calendar.startOfDay) ?? first }
        let before = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        var cells: [Date?] = Array(repeating: nil, count: before) + (0..<count).map(day)
        cells += Array(repeating: nil, count: (7 - cells.count % 7) % 7)
        month = calendar.startOfDay(for: first)
        next = day(count)
        weeks = stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
    }

    /// The days of the week in the order of the columns, counted from Sunday as 0.
    public static func weekdays(_ calendar: Calendar) -> [Int] { (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 } }

    /// Another month, counted from this one.
    public func moved(by months: Int, _ calendar: Calendar) -> MonthGrid {
        MonthGrid(calendar.date(byAdding: .month, value: months, to: month) ?? month, calendar)
    }
}
