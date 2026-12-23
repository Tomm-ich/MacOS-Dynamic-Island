/// The slider for a timer: from a place on it, between 0 and 1, to minutes and back. Half of it goes to the first half
/// hour, so that a small movement there is precise. Whole minutes up to an hour, then steps of five up to three hours.
public enum TimeScale {
    public static let most = 180
    private static let marks: [(place: Double, minutes: Double)] = [(0, 1), (0.5, 30), (0.8, 60), (1, 180)]

    public static func minutes(at place: Double) -> Int {
        guard place > 0 else { return 1 }
        guard place < 1 else { return most }
        for (from, to) in zip(marks, marks.dropFirst()) where place <= to.place {
            let part = (place - from.place) / (to.place - from.place)
            let exact = from.minutes + part * (to.minutes - from.minutes)
            return Int(exact <= 60 ? exact.rounded() : (exact / 5).rounded() * 5)
        }
        // Not a number.
        return 1
    }

    public static func place(of minutes: Int) -> Double {
        let wanted = Double(min(max(1, minutes), most))
        for (from, to) in zip(marks, marks.dropFirst()) where wanted <= to.minutes {
            let part = (wanted - from.minutes) / (to.minutes - from.minutes)
            return from.place + part * (to.place - from.place)
        }
        return 1
    }

    /// Where VoiceOver stops. Every minute would take whoever listens too long.
    private static let stops = Array(1...10) + Array(stride(from: 15, through: 60, by: 5)) + Array(stride(from: 75, through: most, by: 15))

    public static func stop(after minutes: Int, up: Bool) -> Int {
        up ? stops.first { $0 > minutes } ?? most : stops.last { $0 < minutes } ?? 1
    }
}
