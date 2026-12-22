import Foundation

/// "4:32" or "1:02:10".
public func clockText(_ seconds: TimeInterval) -> String {
    // More than fits, for example from damaged settings, must not stop the app.
    let total = Int(min(max(0, seconds), 359_999).rounded(.down))
    let (h, m, s) = (total / 3600, total / 60 % 60, total % 60)
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}

/// Accepts "25" (minutes), "5:00", "90s", "10 min", "1.5h", "1h30m" and "1h15", and Dutch "1,5u".
public func parseDuration(_ text: String) -> TimeInterval? {
    let compact = text.lowercased().filter { !$0.isWhitespace }.replacingOccurrences(of: ",", with: ".")
    let parts = compact.split(separator: ":", omittingEmptySubsequences: false)
    if parts.count > 1 {
        // 5:00 or 1:30:00
        guard parts.count <= 3, let numbers = Optional(parts.compactMap { Int($0) }), numbers.count == parts.count,
              numbers.allSatisfy({ $0 >= 0 }), numbers.dropFirst().allSatisfy({ $0 < 60 }) else { return nil }
        return positive(Double(numbers.reduce(0) { $0 * 60 + $1 }))
    }
    let units: [String: Double] = ["s": 1, "sec": 1, "m": 60, "min": 60, "mins": 60, "h": 3600, "hr": 3600, "hour": 3600, "hours": 3600, "u": 3600, "uur": 3600]
    var total = 0.0, last = 0.0, rest = Substring(compact)
    while !rest.isEmpty {
        let digits = rest.prefix { ($0.isASCII && $0.isNumber) || $0 == "." }
        rest = rest.dropFirst(digits.count)
        let unit = rest.prefix { $0.isLetter }
        rest = rest.dropFirst(unit.count)
        guard let value = Double(digits) else { return nil }
        if unit.isEmpty {
            // A bare number means minutes, also after hours. After minutes it could be anything.
            guard rest.isEmpty, last == 0 || last == 3600 else { return nil }
            total += value * 60
        } else {
            guard let size = units[String(unit)] else { return nil }
            total += value * size
            last = size
        }
    }
    return positive(total)
}

private func positive(_ seconds: Double) -> TimeInterval? {
    seconds > 0 && seconds <= 24 * 3600 ? seconds : nil
}
