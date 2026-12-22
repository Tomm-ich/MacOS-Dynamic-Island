import Foundation

/// Decides which song is news: another one that starts by itself or in the player, and not one that was chosen in the
/// island. Whoever skips quickly only wants to know where they ended.
public struct SongNews {
    public struct Song: Equatable, Sendable {
        public var title: String
        public var artist: String
        public init(title: String, artist: String) {
            self.title = title
            self.artist = artist
        }

        /// The artist may come a moment later than the title.
        func isSame(_ other: Song) -> Bool { title == other.title && (artist == other.artist || artist.isEmpty || other.artist.isEmpty) }
    }

    public enum Decision: Equatable {
        /// Nothing changed. What waits goes on waiting.
        case same
        /// Another song, but no news. What waited is off.
        case quiet
        /// News, if nothing else comes in the next moment.
        case news
    }

    /// For so long after a click in the island a change is the answer to it. A player may have to fetch the song first.
    public static let answer: TimeInterval = 4

    /// What plays now, and what played the last time it was quiet.
    private var now: Song?
    private var known: Song?
    private var clicked = Date.distantPast

    public init() {}

    /// Next or previous was pressed in the island itself.
    public mutating func skipped(at date: Date) { clicked = date }

    public mutating func heard(_ song: Song?, playing: Bool, at date: Date) -> Decision {
        // One that is only ready to play has not started.
        guard playing, let song else { return .same }
        if let now, now.isSame(song) { self.now = song; return .same }
        now = song
        // The first one says no more than that there is music, and the island shows that anyway.
        guard let known, !(0..<Self.answer).contains(date.timeIntervalSince(clicked)) else { settled(); return .quiet }
        // On to the next one and back again.
        return known.isSame(song) ? .quiet : .news
    }

    /// Nothing else came.
    public mutating func settled() { known = now }
}
