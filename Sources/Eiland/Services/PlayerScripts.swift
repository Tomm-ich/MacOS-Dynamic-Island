import EilandCore
import Foundation

/// What Eiland says to the players in AppleScript, and what it makes of the answer.
enum PlayerScripts {
    typealias Player = MusicController.Player

    /// Never starts a player that was just quit, and gives up on one that hangs.
    static func script(_ player: Player, _ body: String) -> String {
        // VLC keeps its words to itself: a script with its name in it opens VLC to ask for them, also right after someone
        // quit it. So its name is only known once the script runs, and the script uses codes instead of words.
        let named = player == .vlc
        let app = named ? "player" : "\"\(player.rawValue)\""
        return """
        \(named ? "set player to \"\(player.rawValue)\"\n" : "")if application id \(app) is running then
            with timeout of 3 seconds
                tell application id \(app)
                    \(body)
                end tell
            end timeout
        end if
        """
    }

    /// Everything at once. What is missing for this song stays empty, and must not take the rest along.
    static func reading(_ player: Player) -> String {
        switch player {
        case .tv: return tv
        case .quickTime: return quickTime
        case .vlc: return vlc
        default: return song(player)
        }
    }

    private static func song(_ player: Player) -> String {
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
        // Spotify gave "shuffling enabled" and "repeating enabled" the same code, so it answers both questions at once.
        guard player == .music else {
            return """
                try
                    if shuffling enabled then set {shuffled, repeated} to {shuffling, repeating}
                end try
                """
        }
        // By its code, because "loved" became "favorited" in macOS 14, and a word that Music does not know would stop everything.
        return """
            try
                set shuffled to shuffle enabled
                set repeated to (get song repeat) as string
            end try
            try
                set liked to \(favorite) of t
            end try
            """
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

    // MARK: Films

    /// What it shows is made by the director, or belongs to a show. A film that is only streamed has no track to ask about.
    private static let tv = """
        set s to player state as string
        if s is "stopped" then return {s}
        set t to current track
        set maker to ""
        try
            set maker to show of t
            if maker is "" then set maker to director of t
        end try
        return {s, name of t, maker, "", duration of t, player position, "", "", "", ""}
        """

    /// Its codes for: playing, name of current item, duration of current item, current time, and play.
    private static let vlc = """
        set s to "paused"
        if «property AAPL» then set s to "playing"
        set n to «property AANA»
        if n is missing value then return {"stopped"}
        return {s, n, "", "", «property AADU», «property AACT», "", "", "", ""}
        """

    private static let quickTime = """
        \(film(named: ""))
        if f is missing value then return {"stopped"}
        set s to "paused"
        if playing of f then set s to "playing"
        return {s, name of f, "", name of f, duration of f, current time of f, "", "", "", ""}
        """

    /// The film that plays, else the one with this name, else the one in front. A recording does not know whether it plays,
    /// so it is never touched.
    private static func film(named name: String) -> String {
        """
        set f to missing value
        repeat with d in documents
            try
                if playing of d then
                    set f to contents of d
                    exit repeat
                end if
                if f is missing value or name of d is \(quoted(name)) then set f to contents of d
            end try
        end repeat
        """
    }

    static func quoted(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// - Parameter file: for QuickTime Player, which can have several films open.
    static func press(play: Bool, _ player: Player, file: String = "") -> String {
        switch player {
        // Here the same word does both.
        case .vlc: "if «property AAPL» is \(!play) then «event VLC#VLC1»"
        case .quickTime: film(named: file) + "\nif f is not missing value then \(play ? "play" : "pause") f"
        default: play ? "play" : "pause"
        }
    }

    static func seek(to seconds: Int, _ player: Player, file: String = "") -> String {
        switch player {
        case .vlc: "set «property AACT» to \(seconds)"
        case .quickTime: film(named: file) + "\nif f is not missing value then set current time of f to \(seconds)"
        default: "set player position to \(seconds)"
        }
    }
}
