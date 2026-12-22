import Foundation

/// What a timer is for. Working in rounds: 25 minutes of focus, then a break of 5, and a long one after every fourth round.
/// Eiland only suggests what comes next. When someone starts it, is up to them.
public enum TimerKind: Equatable {
    case plain
    case focus(round: Int)
    case pause(after: Int)

    public static let rounds = 4

    public var length: TimeInterval? {
        switch self {
        case .plain: nil
        case .focus: 25 * 60
        case .pause(let round): round >= Self.rounds ? 15 * 60 : 5 * 60
        }
    }

    public var next: TimerKind? {
        switch self {
        case .plain: nil
        case .focus(let round): .pause(after: round)
        case .pause(let round): .focus(round: round >= Self.rounds ? 1 : round + 1)
        }
    }

    /// To keep it over a restart: 2 is the second round, -2 the break after it.
    public init(stored: Int) {
        let round = Int(min(stored.magnitude, UInt(Self.rounds)))
        self = stored == 0 ? .plain : stored > 0 ? .focus(round: round) : .pause(after: round)
    }
    public var stored: Int {
        switch self {
        case .plain: 0
        case .focus(let round): round
        case .pause(let round): -round
        }
    }
}
