import Foundation

/// What macOS says about the app that plays now: one line of JSON from the helper. Everything can be missing.
public struct NowPlaying: Equatable, Decodable, Sendable {
    public var app: String?
    public var playing: Bool?
    public var title: String?
    public var artist: String?
    public var album: String?
    public var duration: Double?
    public var elapsed: Double?
    public var rate: Double?
    /// When that place in the film was right, in seconds since 1970.
    public var at: Double?
    public var type: String?
    /// The numbers of the commands that it listens to.
    public var can: [Int]?
    /// A picture comes in a line of its own, with the title that it belongs to.
    public var picture: String?

    public init(app: String? = nil, playing: Bool? = nil, title: String? = nil, artist: String? = nil, duration: Double? = nil) {
        (self.app, self.playing, self.title, self.artist, self.duration) = (app, playing, title, artist, duration)
    }

    public init?(line: Data) {
        guard let new = try? JSONDecoder().decode(NowPlaying.self, from: line) else { return nil }
        self = new
    }

    public static let seek = 24, next = 4, previous = 5

    /// 0 when it has no end. Some sites then give an absurdly high number instead.
    public var length: TimeInterval {
        guard let duration, duration.isFinite, duration > 0, duration < 360_000 else { return 0 }
        return duration
    }

    public func position(at now: Date) -> TimeInterval {
        guard let elapsed, elapsed.isFinite else { return 0 }
        let since = at.map { max(0, now.timeIntervalSince1970 - $0) } ?? 0
        let place = max(0, elapsed + (playing == true ? since * (rate.flatMap { $0 > 0 ? $0 : nil } ?? 1) : 0))
        return length > 0 ? min(place, length) : place
    }

    /// Whether another one is news, as with the songs of a music player. A video is not.
    public func isSong(from kind: SoundKind?) -> Bool {
        if type?.hasSuffix("Video") == true { return false }
        switch kind {
        case .music: return true
        // A site that knows an album plays music.
        case .web: return album?.isEmpty == false
        default: return false
        }
    }
}

/// The name of a film from the name of its file.
public func filmTitle(_ file: String) -> String {
    let endings: Set = ["mov", "mp4", "m4v", "mkv", "avi", "webm", "mpg", "mpeg", "wmv", "flv", "ts", "m2ts", "3gp", "ogv", "mp3", "m4a", "aac", "wav", "aif", "aiff", "flac", "ogg", "opus", "caf"]
    let name = file as NSString, bare = name.deletingPathExtension
    return endings.contains(name.pathExtension.lowercased()) && !bare.isEmpty ? bare : file
}
