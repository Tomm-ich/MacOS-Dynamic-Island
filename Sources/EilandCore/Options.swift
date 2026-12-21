import Foundation

public struct OptionError: Error, Equatable {
    public var message: String
    public init(_ message: String) { self.message = message }
}

/// The options that the `eiland` command and an eiland:// link have in common, in both languages.
extension Command {
    /// Say something by themselves, without a value.
    public static let flags: Set<String> = ["done", "klaar", "failed", "mislukt", "alert", "melding"]

    /// - Parameters:
    ///   - options: the names without dashes. A flag has no value.
    ///   - dashes: what stands before a name where the user typed it, to call it that way in a complaint.
    public mutating func apply(_ options: [(name: String, value: String?)], dashes: String = "", now: Date = Date()) throws {
        // The end of something that starts tomorrow is tomorrow too, wherever it stands in the command.
        for (name, value) in options where ["at", "om"].contains(name) {
            let start = try Self.moment(dashes + name, value, after: now)
            guard start > now else { throw OptionError(tr("\(dashes)\(name): that time has passed", "\(dashes)\(name): die tijd is al geweest")) }
            at = start.timeIntervalSince1970
        }
        for (name, value) in options { try set(name, value, called: dashes + name, now: now) }
    }

    private mutating func set(_ name: String, _ value: String?, called shown: String, now: Date) throws {
        if Self.flags.contains(name) {
            // In a link a flag can also be written as alert=no.
            if let value, ["0", "no", "false", "nee"].contains(value.lowercased()) { return }
            switch name {
            case "done", "klaar": outcome = .success
            case "failed", "mislukt": outcome = .failure
            default: alert = true
            }
            return
        }
        guard let value else { throw OptionError(tr("\(shown) needs a value", "\(shown) heeft een waarde nodig")) }
        switch name {
        case "title", "titel": title = value
        case "text", "tekst": detail = value
        case "icon", "icoon": symbol = value
        case "color", "kleur": color = value
        case "value", "waarde":
            guard value.count <= Self.maxValue else {
                throw OptionError(tr("\(shown) is at most \(Self.maxValue) characters, because it has to fit beside the notch",
                                     "\(shown) is hoogstens \(Self.maxValue) tekens, want het moet naast de notch passen"))
            }
            self.value = value
        case "progress", "voortgang":
            if ["unknown", "onbekend"].contains(value) { progress = -1; return }
            guard let percent = Double(value.replacingOccurrences(of: "%", with: "")), (0...100).contains(percent) else {
                throw OptionError(tr("\(shown) must be between 0 and 100", "\(shown) moet tussen 0 en 100 liggen"))
            }
            progress = percent / 100
        case "until", "tot":
            if value.isEmpty { until = 0; return }
            let start = at.map(Date.init(timeIntervalSince1970:)) ?? now
            let end = try Self.moment(shown, value, after: start)
            guard end > start else { throw OptionError(tr("\(shown): that time has passed", "\(shown): die tijd is al geweest")) }
            until = end.timeIntervalSince1970
        case "at", "om": break
        default: throw OptionError(tr("unknown option \(shown)", "onbekende optie \(shown)"))
        }
    }

    private static func moment(_ name: String, _ value: String?, after date: Date) throws -> Date {
        guard let value, let moment = parseMoment(value, after: date) else {
            throw OptionError(tr("\(name) needs a time, for example 18:40 or \"2026-12-22 20:45\"", "\(name) heeft een tijd nodig, bijvoorbeeld 18:40 of \"2026-12-22 20:45\""))
        }
        guard moment.timeIntervalSince(date) < 366 * 86_400 else { throw OptionError(tr("\(name) is more than a year away", "\(name) is meer dan een jaar weg")) }
        return moment
    }

    /// Reads a link such as `eiland://start?name=pizza&title=Pizza&until=18:40`, for Shortcuts and Siri.
    ///
    /// Any website can offer such a link. So it can only show something and set a timer: it cannot run a command,
    /// open an app or a file, or write on the notepad.
    public init(link: URL, now: Date = Date()) throws {
        guard link.scheme?.lowercased() == "eiland", let parts = URLComponents(url: link, resolvingAgainstBaseURL: false),
              let verb = (parts.host?.isEmpty == false ? parts.host : parts.path.split(separator: "/").first.map(String.init))
                .flatMap({ Verb(rawValue: $0.lowercased()) }), [.start, .update, .stop, .timer].contains(verb) else {
            throw OptionError(tr("a link can start, update or stop an activity, or set a timer", "een link kan een activiteit starten, bijwerken of stoppen, of een timer zetten"))
        }
        self.init(verb)
        var options: [(name: String, value: String?)] = []
        for item in parts.queryItems ?? [] {
            let name = item.name.lowercased()
            switch (verb, name) {
            case (.timer, "duration"), (.timer, "duur"):
                let word = item.value?.lowercased() ?? ""
                guard let length = word == "stop" ? 0 : parseDuration(word) else {
                    throw OptionError(tr("Invalid duration", "Ongeldige duur"))
                }
                seconds = length
            case (.timer, _): throw OptionError(tr("unknown option \(name)", "onbekende optie \(name)"))
            case (_, "name"), (_, "naam"): id = item.value
            default: options.append((name, item.value))
            }
        }
        try apply(options, now: now)
        if verb == .timer { guard seconds != nil else { throw OptionError(tr("Invalid duration", "Ongeldige duur")) } }
        else if id?.isEmpty != false { throw OptionError(tr("No name given", "Geen naam opgegeven")) }
    }
}

/// "18:40", "6:40 pm", "2026-12-22 20:45" or a date from Shortcuts, "2026-12-22T20:45:00+01:00". A time without
/// a date is the first one to come.
public func parseMoment(_ text: String, after date: Date, calendar: Calendar = .current) -> Date? {
    let text = text.trimmingCharacters(in: .whitespaces)
    if let exact = ISO8601DateFormatter().date(from: text) { return exact }
    let parts = text.replacingOccurrences(of: "T", with: " ").split(separator: " ", maxSplits: 1).map(String.init)
    guard let first = parts.first else { return nil }
    if first.contains("-") {
        let numbers = first.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
        guard parts.count == 2, numbers.count == 3, let year = numbers[0], let month = numbers[1], let day = numbers[2],
              year > 2000, let time = clockTime(parts[1]) else { return nil }
        let wanted = DateComponents(calendar: calendar, year: year, month: month, day: day, hour: time.hour, minute: time.minute)
        // Not 30 February.
        return wanted.isValidDate(in: calendar) ? calendar.date(from: wanted) : nil
    }
    guard let time = clockTime(text) else { return nil }
    return calendar.nextDate(after: date, matching: DateComponents(hour: time.hour, minute: time.minute, second: 0), matchingPolicy: .nextTime)
}

private func clockTime(_ text: String) -> (hour: Int, minute: Int)? {
    var word = text.lowercased().filter { !$0.isWhitespace }, half: Int?
    if word.hasSuffix("am") || word.hasSuffix("pm") { half = word.hasSuffix("pm") ? 12 : 0; word.removeLast(2) }
    let parts = word.split(separator: ":", omittingEmptySubsequences: false)
    guard parts.count == 2, (1...2).contains(parts[0].count), parts[1].count == 2,
          let hour = Int(parts[0]), let minute = Int(parts[1]), (0..<60).contains(minute) else { return nil }
    if let half { return (1...12).contains(hour) ? (hour % 12 + half, minute) : nil }
    return (0..<24).contains(hour) ? (hour, minute) : nil
}

/// Time left until a moment that may be days away: "2d 3h", "3h 42m" or "42:10".
public func countdownText(_ seconds: TimeInterval) -> String {
    let total = max(0, Int(seconds.rounded(.up))), hour = tr("h", "u")
    if total >= 86_400 { return "\(total / 86_400)d \(total / 3600 % 24)\(hour)" }
    if total >= 3600 { return "\(total / 3600)\(hour) \(total / 60 % 60)m" }
    return clockText(Double(total))
}

/// The same for a small circle: hours, minutes, or in the last minute seconds. Never more than three characters.
public func shortCountdown(_ seconds: TimeInterval) -> String {
    let total = max(0, Int(seconds.rounded(.up)))
    if total >= 86_400 { return "\(min(99, total / 86_400))d" }
    if total >= 6000 { return "\(total / 3600)" + tr("h", "u") }
    return "\(total >= 60 ? total / 60 : total)"
}
