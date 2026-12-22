import AppKit
import EilandCore
@preconcurrency import EventKit

/// Where the events come from. The real one asks macOS for permission, and a test makes them up.
@MainActor
protocol CalendarSource: AnyObject {
    var access: CalendarAccess { get }
    /// Something changed, in the events or in the permission.
    var onChange: () -> Void { get set }
    /// Shows the question of macOS, if it was not answered before.
    func ask() async -> Bool
    func events(from start: Date, to end: Date) async -> [AgendaEvent]
}

enum CalendarAccess { case unknown, granted, refused }

/// The calendars of this Mac. Only made after the user turned the calendar on, and it only reads.
@MainActor
final class SystemCalendar: CalendarSource {
    var onChange: () -> Void = {}
    private let store = EKEventStore()
    /// A year with a lot in it takes a moment, and the island must not stand still for that.
    private let queue = DispatchQueue(label: "local.eiland.calendar", qos: .userInitiated)
    private var observer: NSObjectProtocol?

    init() {
        #if DEBUG
        precondition(SelfTest.folder == nil && NSClassFromString("XCTestCase") == nil, "A test must never read somebody's calendar")
        #endif
        // Also sent when the user gives or takes back the permission.
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onChange() }
        }
    }

    deinit { observer.map(NotificationCenter.default.removeObserver) }

    var access: CalendarAccess {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .notDetermined: .unknown
        // Also when Eiland may only add events, which is of no use here.
        default: .refused
        }
    }

    func ask() async -> Bool {
        await withCheckedContinuation { answer in
            store.requestFullAccessToEvents { granted, _ in answer.resume(returning: granted) }
        }
    }

    func events(from start: Date, to end: Date) async -> [AgendaEvent] {
        // Only ever read on this one queue.
        nonisolated(unsafe) let store = store
        return await withCheckedContinuation { answer in
            queue.async {
                let found = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil))
                answer.resume(returning: found.compactMap(AgendaEvent.init))
            }
        }
    }
}

private extension AgendaEvent {
    init?(_ event: EKEvent) {
        guard let start = event.startDate, let end = event.endDate else { return nil }
        let title = (event.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let call = CallLink.find(url: event.url, place: event.location, notes: event.notes)
        let declined = event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } == true
        // Every time of a repeating event has the same identifier.
        self.init(id: "\(event.eventIdentifier ?? title)/\(Int(start.timeIntervalSince1970))",
                  title: title.isEmpty ? tr("Untitled Event", "Naamloze activiteit") : title, start: start, end: end,
                  isAllDay: event.isAllDay, zone: event.timeZone, place: CallLink.place(event.location, call: call),
                  color: EventColor(event.calendar?.cgColor), call: call, declined: declined, cancelled: event.status == .canceled)
    }
}

private extension EventColor {
    init(_ color: CGColor?) {
        let rgb = color.flatMap(NSColor.init(cgColor:))?.usingColorSpace(.sRGB) ?? .white
        self.init(red: rgb.redComponent, green: rgb.greenComponent, blue: rgb.blueComponent)
    }
}
