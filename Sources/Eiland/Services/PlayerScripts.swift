import EilandCore

/// What Eiland says to Spotify and Apple Music, in AppleScript, and what it makes of the answer.
enum PlayerScripts {
    typealias Player = MusicController.Player

    /// Never starts a player that was just quit, and gives up on one that hangs.
    static func script(_ player: Player, _ body: String) -> String {
        """
        if application id "\(player.rawValue)" is running then
            with timeout of 3 seconds
                tell application id "\(player.rawValue)"
                    \(body)
                end tell
            end timeout
        end if
        """
    }

    /// Everything at once. What is missing for this song stays empty, and must not take the rest along.
    static func reading(_ player: Player) -> String {
        let art = player == .spotify ? "artwork url of t" : "\"\""
        return """
            set s to player state as string
            if s is "stopped" then return {s}
            set t to current track
            set {shuffled, repeated, liked} to {"", "", ""}
            \(extras(player))
            return {s, name of t, artist of t, album of t, duration of t, player position, \(art), shuffled, repeated, liked}
            """
    }

    private static func extras(_ player: Player) -> String {
        switch player {
        // Spotify gave "shuffling enabled" and "repeating enabled" the same code, so it answers both questions at once.
        case .spotify: """
            try
                if shuffling enabled then set {shuffled, repeated} to {shuffling, repeating}
            end try
            """
        // By its code, because "loved" became "favorited" in macOS 14, and a word that Music does not know would stop everything.
        case .music: """
            try
                set shuffled to shuffle enabled
                set repeated to (get song repeat) as string
            end try
            try
                set liked to \(favorite) of t
            end try
            """
        }
    }

    private static let favorite = "«property pLov»"

    static func shuffle(_ on: Bool, _ player: Player) -> String { "set \(player == .spotify ? "shuffling" : "shuffle enabled") to \(on)" }
    static func repeats(_ mode: PlayOrder.Repeat, _ player: Player) -> String {
        player == .spotify ? "set repeating to \(mode != .off)" : "set song repeat to \(mode.rawValue)"
    }
    static func favorite(_ on: Bool) -> String { "set \(favorite) of current track to \(on)" }

    /// The last three answers of a reading.
    static func order(shuffled: String?, repeated: String?, _ player: Player) -> PlayOrder {
        PlayOrder(shuffles: shuffled.flatMap(Bool.init),
                  repeats: player == .spotify ? repeated.flatMap(Bool.init).map { $0 ? .all : .off } : repeated.flatMap(PlayOrder.Repeat.init))
    }
}
