/// In what order a player goes on. nil: it does not allow that now, or nobody knows yet.
public struct PlayOrder: Equatable, Sendable {
    public enum Repeat: String, Sendable {
        case off, all, one

        /// What a click makes of it. Not every player can repeat a single song.
        public func next(knowsOne: Bool) -> Repeat {
            switch self {
            case .off: .all
            case .all: knowsOne ? .one : .off
            case .one: .off
            }
        }
    }

    public var shuffles: Bool?
    public var repeats: Repeat?

    public init(shuffles: Bool? = nil, repeats: Repeat? = nil) {
        self.shuffles = shuffles
        self.repeats = repeats
    }
}
