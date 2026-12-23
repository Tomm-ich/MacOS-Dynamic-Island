import EilandCore
import SwiftUI

extension Color {
    init(_ color: EventColor) {
        let light = color.onBlack
        self.init(red: light.red, green: light.green, blue: light.blue)
    }
}

extension IslandAlert {
    static func inMinutes(_ minutes: Int) -> String {
        minutes == 1 ? tr("In 1 minute", "Over 1 minuut") : tr("In \(minutes) minutes", "Over \(minutes) minuten")
    }
}

extension TaskInfo {
    /// Counts down to the start, and says "now" for whoever still has to join.
    init(_ event: AgendaEvent, id: String, now: Date) {
        let begun = event.start <= now
        self.init(id: id, title: event.title, detail: event.place ?? DayPlan.Time.between(event.start, event.end).text, symbol: event.call == nil ? "calendar" : "video.fill",
                  color: Color(event.color), value: begun ? tr("now", "nu") : nil, saysNow: begun, until: begun ? nil : event.start,
                  started: event.start.addingTimeInterval(-HeadsUp.ahead), expires: HeadsUp.over(event), source: Agenda.app, attached: true, call: event.call)
    }
}

extension DayPlan.Time {
    /// The clock of the user, with 12 or 24 hours.
    var text: String {
        func clock(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
        switch self {
        case .at(let time): return clock(time)
        case .between(let start, let end): return clock(start) + " – " + clock(end)
        case .from(let start): return tr("From ", "Vanaf ") + clock(start)
        case .until(let end): return tr("Until ", "Tot ") + clock(end)
        }
    }
}

/// To a video call. Green, as on every iPhone and Mac.
struct JoinButton: View {
    var call: CallLink
    var title: String
    var size: CGFloat
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "video.fill").font(.system(size: size * 0.4, weight: .semibold)).foregroundStyle(.white)
        }
        .buttonStyle(RoundButton(background: .green, size: size))
        .help(tr("Join with \(call.service.rawValue)", "Neem deel met \(call.service.rawValue)"))
        .accessibilityLabel(tr("Join \(title) with \(call.service.rawValue)", "Neem deel aan \(title) met \(call.service.rawValue)"))
    }
}

/// The month on the left, and on the right what there is to do on one day of it.
struct CalendarPage: View {
    var model: IslandModel
    private var agenda: Agenda { model.agenda }

    var body: some View {
        // What is over disappears with the minute.
        TimelineView(.everyMinute) { _ in
            let grid = agenda.grid, day = agenda.day
            HStack(alignment: .top, spacing: 22) {
                VStack(spacing: 5) {
                    MonthTitle(agenda: agenda, grid: grid)
                    MonthDays(agenda: agenda, grid: grid, today: agenda.today, day: day)
                        .id(agenda.turn).transition(Swap.fade())
                }
                .frame(width: 7 * MonthDays.column)
                .animation(.easeOut(duration: 0.2), value: agenda.turn)
                DayEvents(model: model, plan: agenda.plan, day: day, month: grid, isToday: day == agenda.today, now: agenda.now())
                    .id(day).transition(Swap.fade())
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .animation(.easeOut(duration: 0.2), value: day)
            }
        }
        .padding(.horizontal, 20)
    }

    /// Names in the language of the app, and the calendar of the user.
    static func words(_ date: Date, _ calendar: Calendar, _ style: (Date.FormatStyle) -> Date.FormatStyle) -> String {
        let plain = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        let text = date.formatted(style(plain))
        return text.prefix(1).uppercased() + text.dropFirst()
    }
    static let locale = Locale(identifier: tr("en", "nl"))
}

private struct MonthTitle: View {
    var agenda: Agenda
    var grid: MonthGrid

    var body: some View {
        let calendar = agenda.calendar()
        let sameYear = calendar.isDate(grid.month, equalTo: agenda.today, toGranularity: .year)
        let name = CalendarPage.words(grid.month, calendar) { sameYear ? $0.month(.wide) : $0.month(.wide).year() }
        HStack(spacing: 2) {
            Button { agenda.showToday() } label: {
                Text(name).font(.system(size: 14, weight: .bold)).foregroundStyle(.white).lineLimit(1).contentTransition(.identity).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .allowsHitTesting(!agenda.showsThisMonth)
            .help(agenda.showsThisMonth ? "" : tr("Back to Today", "Terug naar vandaag"))
            .accessibilityHint(agenda.showsThisMonth ? "" : tr("Back to today", "Terug naar vandaag"))
            Spacer(minLength: 0)
            arrow("chevron.left", tr("Previous Month", "Vorige maand"), -1)
            arrow("chevron.right", tr("Next Month", "Volgende maand"), 1)
        }
        .padding(.leading, 5)
        .frame(height: 20)
    }

    private func arrow(_ symbol: String, _ label: String, _ months: Int) -> some View {
        Button { agenda.move(by: months) } label: {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold)).dimmed(0.78)
        }
        .buttonStyle(RoundButton(size: 24))
        .help(label)
        .accessibilityLabel(label)
    }
}

private struct MonthDays: View {
    var agenda: Agenda
    var grid: MonthGrid
    var today: Date
    var day: Date

    static let column: CGFloat = 25
    private static let height: CGFloat = 132

    var body: some View {
        let calendar = agenda.calendar()
        // A month of six weeks is as high as one of four.
        let row = min(26.4, Self.height / CGFloat(grid.weeks.count))
        VStack(spacing: 2) {
            HStack(spacing: 0) {
                ForEach(MonthGrid.weekdays(calendar), id: \.self) { weekday in
                    Text(letters(calendar)[weekday]).font(.system(size: 10, weight: .semibold)).dimmed(0.55).frame(width: Self.column, height: 13)
                }
            }
            .accessibilityHidden(true)
            VStack(spacing: 0) {
                ForEach(grid.weeks.indices, id: \.self) { week in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { column in
                            if let date = grid.weeks[week][column] { cell(date, calendar, row) } else { Color.clear.frame(width: Self.column, height: row) }
                        }
                    }
                }
            }
        }
        .frame(height: Self.height + 15, alignment: .top)
    }

    private func letters(_ calendar: Calendar) -> [String] {
        var calendar = calendar
        calendar.locale = CalendarPage.locale
        return calendar.veryShortStandaloneWeekdaySymbols
    }

    private func cell(_ date: Date, _ calendar: Calendar, _ row: CGFloat) -> some View {
        DayCell(number: calendar.component(.day, from: date), isToday: date == today, isChosen: date == day, isWeekend: calendar.isDateInWeekend(date),
                isBusy: agenda.isBusy(date, in: grid), height: row, name: CalendarPage.words(date, calendar) { $0.weekday(.wide).day().month(.wide) }) { agenda.pick(date) }
    }
}

private struct DayCell: View {
    var number: Int
    var isToday: Bool
    var isChosen: Bool
    var isWeekend: Bool
    var isBusy: Bool
    var height: CGFloat
    var name: String
    var action: () -> Void
    @State private var hovering = false

    /// A little deeper than the red of macOS, on which a small white number is hard to read.
    private static let red = Color(red: 0.88, green: 0.15, blue: 0.15)

    var body: some View {
        let size = min(22, height - 2)
        Button(action: action) {
            ZStack(alignment: .top) {
                Circle().fill(isToday ? Self.red : .white.opacity(isChosen ? 0.26 : hovering ? 0.12 : 0)).frame(width: size, height: size)
                Text("\(number)").font(.system(size: 12, weight: isToday ? .bold : .medium)).monospacedDigit()
                    .dimmed(isToday || isChosen || !isWeekend ? 1 : 0.63)
                    .frame(height: size)
                // Close to its own number, or it could as well belong to the one below.
                Circle().fill(.white.opacity(!isBusy ? 0 : isToday ? 0.9 : 0.5)).frame(width: 3, height: 3).padding(.top, size / 2 + 6.5)
            }
            .frame(width: MonthDays.column, height: height, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .accessibilityLabel([name, isToday ? tr("today", "vandaag") : "", isBusy ? tr("has events", "met activiteiten") : ""].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

private struct DayEvents: View {
    var model: IslandModel
    var plan: DayPlan
    var day: Date
    /// The one on the left.
    var month: MonthGrid
    var isToday: Bool
    var now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(title).font(.system(size: 14, weight: .bold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                if plan.more > 0 { Text(tr("\(plan.more) more", "nog \(plan.more)")).font(.system(size: 11, weight: .medium)).dimmed(0.63).fixedSize() }
            }
            .frame(height: 20)
            ForEach(plan.whole) { event in wholeDay(event) }
            ForEach(plan.timed) { entry in row(entry) }
            if plan.isEmpty { Text(nothing).font(.system(size: 12)).dimmed(0.63).lineLimit(2) }
        }
    }

    private var title: String {
        if isToday { return tr("Today", "Vandaag") }
        let calendar = model.agenda.calendar()
        // Beside another month the number alone would say the wrong thing.
        guard day < month.month || day >= month.next else { return CalendarPage.words(day, calendar) { $0.weekday(.wide).day() } }
        return CalendarPage.words(day, calendar) { $0.weekday(.abbreviated).day().month(.wide) }
    }

    private var nothing: String {
        guard isToday else { return tr("No events", "Geen activiteiten") }
        return plan.isOver ? tr("No more events today", "Geen activiteiten meer") : tr("No events today", "Geen activiteiten")
    }

    private func open() {
        model.agenda.openCalendar()
        model.collapse()
    }

    private func wholeDay(_ event: AgendaEvent) -> some View {
        Button(action: open) {
            Text(event.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 17)
                .background(Capsule().fill(Color(event.color).opacity(0.35)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(tr("Open Calendar", "Open Agenda"))
        .accessibilityLabel(event.title + ", " + tr("all day", "hele dag"))
        .accessibilityHint(tr("Opens Calendar", "Opent Agenda"))
    }

    private func row(_ entry: DayPlan.Entry) -> some View {
        let event = entry.event
        return HStack(spacing: 6) {
            Button(action: open) {
                HStack(spacing: 8) {
                    Capsule().fill(Color(event.color)).frame(width: 3)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(event.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                        Text(entry.time.text).font(.system(size: 11)).monospacedDigit().dimmed(0.63).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(tr("Open Calendar", "Open Agenda"))
            .accessibilityLabel([event.title, entry.time.text, event.place ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
            .accessibilityHint(tr("Opens Calendar", "Opent Agenda"))
            if let call = event.call, HeadsUp.canJoin(event, now: now) {
                JoinButton(call: call, title: event.title, size: 27) { model.join(call, of: event.id) }
            }
        }
        .frame(height: 29)
    }
}
