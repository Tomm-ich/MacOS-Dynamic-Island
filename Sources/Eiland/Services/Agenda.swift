import AppKit
import EilandCore
import Observation

/// The calendar of the island. Does nothing at all until the user turns it on.
@MainActor @Observable
final class Agenda {
    /// One month as it was read, with the days that have something.
    private struct Month { var events: [AgendaEvent], busy: Set<Date> }

    /// On, and allowed to read.
    private(set) var isOn = false
    private var loaded: [Date: Month] = [:]
    /// The day and the month that someone chose on the page. nil is today, whichever day that has become.
    private var pickedDay: Date?
    private var pickedMonth: Date?

    /// Something starts soon, began, moved or disappeared.
    @ObservationIgnored var onMoment: () -> Void = {}
    /// Replaceable, because a test must never ask for the real calendar, nor open anything.
    @ObservationIgnored var makeSource: () -> CalendarSource = { SystemCalendar() }
    @ObservationIgnored var now: () -> Date = { Date() }
    @ObservationIgnored var calendar: () -> Calendar = { Calendar.current }
    @ObservationIgnored var openLink: (URL) -> Void = { NSWorkspace.shared.open($0) }
    @ObservationIgnored var openCalendar: () -> Void = { openApp(Agenda.app) }

    nonisolated static let app = "com.apple.iCal"
    private static let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")

    @ObservationIgnored private var source: CalendarSource?
    /// Today and tomorrow, for what the island tells by itself.
    @ObservationIgnored private var near: [AgendaEvent] = []
    @ObservationIgnored private var isStale = false
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var changing: Task<Void, Never>?
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var moment: Timer?
    @ObservationIgnored private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    // MARK: On and off

    /// - Parameter asks: whether someone just chose it. When Eiland starts, nobody waits for a question or for System Settings.
    /// - Returns: whether it is on now. When it was refused before, only the user can change that, in System Settings.
    @discardableResult
    func turnOn(asks: Bool = true, onceAllowed: @escaping () -> Void = {}) async -> Bool {
        guard !isOn else { return true }
        let source = source ?? makeSource()
        self.source = source
        switch source.access {
        case .granted: break
        // Asked and answered with no. macOS may take a moment before it says so itself.
        case .unknown: guard asks, await source.ask() else { turnOff(); return false }
        case .refused:
            guard asks, let url = Self.settings else { turnOff(); return false }
            openLink(url)
            wait(for: source, onceAllowed)
            return false
        }
        // Someone may have changed their mind while the question was there.
        guard self.source === source, !isOn else { return isOn }
        begin(source)
        return true
    }

    func turnOff() {
        for task in [loading, changing, waiting] { task?.cancel() }
        for (center, observer) in observers { center.removeObserver(observer) }
        moment?.invalidate()
        (source, moment, observers, near, loaded) = (nil, nil, [], [], [:])
        showToday()
        guard isOn else { return }
        isOn = false
        onMoment()
    }

    /// Looks for a while whether the switch in System Settings goes on.
    private func wait(for source: CalendarSource, _ onceAllowed: @escaping () -> Void) {
        waiting?.cancel()
        waiting = Task { [weak self] in
            for _ in 0..<180 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                // Someone may have been quicker, with the menu.
                guard !self.isOn else { return }
                guard source.access == .granted else { continue }
                self.begin(source)
                return onceAllowed()
            }
            // No reason to keep it around.
            if let self, !self.isOn { self.source = nil }
        }
    }

    private func begin(_ source: CalendarSource) {
        guard !isOn else { return }
        isOn = true
        source.onChange = { [weak self] in self?.changed() }
        func watch(_ center: NotificationCenter, _ name: Notification.Name, _ then: @escaping @MainActor (Agenda) -> Void) {
            observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self { then(self) } }
            }))
        }
        // Midnight, a night's sleep, another time or another country.
        watch(.default, .NSCalendarDayChanged) { $0.refresh() }
        watch(.default, .NSSystemClockDidChange) { $0.refresh() }
        watch(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification) { $0.refresh() }
        watch(.default, NSLocale.currentLocaleDidChangeNotification) { $0.refresh() }
        watch(.default, .NSSystemTimeZoneDidChange) {
            NSTimeZone.resetSystemTimeZone()
            // The days that were chosen began at another moment.
            $0.showToday()
            $0.refresh()
        }
        refresh()
    }

    // MARK: Reading

    /// While calendars synchronize this comes many times in a row.
    private func changed() {
        changing?.cancel()
        changing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.4))
            guard !Task.isCancelled, let self, let source = self.source else { return }
            // The permission may be gone.
            if source.access == .granted { self.refresh() } else { self.turnOff() }
        }
    }

    /// Reads everything again.
    func refresh() {
        guard isOn else { return }
        isStale = true
        load()
        // What is known already must not wait for that, right after waking.
        tell()
    }

    private func load() {
        guard isOn, let source else { return }
        let again = isStale, calendar = calendar(), today = today
        let wanted = Set([today, day, pickedMonth ?? today].map { MonthGrid($0, calendar) }.map(\.month))
        guard again || !wanted.isSubset(of: loaded.keys) else { return }
        loading?.cancel()
        loading = Task { [weak self] in
            var fresh: [Date: Month] = [:]
            for month in wanted where again || self?.loaded[month] == nil {
                let grid = MonthGrid(month, calendar), events = AgendaEvent.counted(await source.events(from: grid.month, to: grid.next))
                fresh[month] = Month(events: events, busy: AgendaEvent.busyDays(events, in: grid.days, calendar))
            }
            var soon: [AgendaEvent]?
            // From a little earlier, for a call that began just before midnight.
            if again { soon = await source.events(from: today.addingTimeInterval(-3600), to: today.addingTimeInterval(49 * 3600)) }
            guard !Task.isCancelled, let self, self.isOn else { return }
            if let soon { (self.near, self.loaded, self.isStale) = (soon, fresh, false) } else { self.loaded.merge(fresh) { $1 } }
            if soon != nil { self.tell() }
        }
    }

    /// Until everything that was asked for is there, for a test.
    func settled() async {
        await changing?.value
        await loading?.value
    }

    // MARK: What the island tells by itself

    /// What starts soon, the earliest first.
    var soon: [AgendaEvent] { isOn ? Array(HeadsUp.current(near, now: now()).prefix(3)) : [] }

    private func tell() {
        moment?.invalidate()
        moment = nil
        onMoment()
        guard let next = HeadsUp.next(near, after: now()) else { return }
        let timer = Timer(timeInterval: max(0.01, next.timeIntervalSince(now())), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.tell() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        moment = timer
    }

    // MARK: The page

    var today: Date { calendar().startOfDay(for: now()) }
    var day: Date { pickedDay ?? today }
    var grid: MonthGrid { MonthGrid(pickedMonth ?? now(), calendar()) }
    var showsThisMonth: Bool { pickedMonth == nil }
    /// Another number for another month, except for one that comes right after the last.
    private(set) var turn = 0
    @ObservationIgnored private var turned = Date.distantPast
    var plan: DayPlan {
        let calendar = calendar(), month = MonthGrid(day, calendar).month
        return DayPlan(loaded[month]?.events ?? [], on: day, now: now(), calendar)
    }

    func isBusy(_ day: Date, in grid: MonthGrid) -> Bool { loaded[grid.month]?.busy.contains(day) == true }

    func pick(_ day: Date) {
        pickedDay = day == today ? nil : day
        load()
    }

    func move(by months: Int) {
        let calendar = calendar(), month = grid.moved(by: months, calendar).month
        pickedMonth = month == MonthGrid(now(), calendar).month ? nil : month
        // The first one fades in. For whoever keeps pressing, the next ones are there at once, or there would be nothing to see.
        if Date().timeIntervalSince(turned) > 0.4 { turn += 1 }
        turned = Date()
        load()
    }

    func showToday() {
        if pickedDay != nil { pickedDay = nil }
        if pickedMonth != nil { pickedMonth = nil; turn += 1 }
    }
}
