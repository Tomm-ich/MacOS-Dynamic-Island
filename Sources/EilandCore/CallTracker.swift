import Foundation

/// Tells from who uses the microphone and the speakers whether there is a call or a recording. What is said or
/// who is on the line stays unknown: macOS only tells which app is using sound.
public struct CallTracker {
    /// One process that has something to do with sound.
    public struct User: Equatable {
        public var bundle: String
        public var input: Bool
        public var output: Bool
        public init(bundle: String, input: Bool, output: Bool) {
            (self.bundle, self.input, self.output) = (bundle, input, output)
        }
    }

    public struct App: Equatable {
        /// To open it with.
        public var id: String
        public var name: String
        public var isRecorder = false
        /// Also covers its helpers, such as com.hnc.Discord.helper.
        var prefix: String
    }

    public struct Session: Equatable {
        public var app: App
        public var started: Date
    }

    public private(set) var session: Session?
    private var silentSince: Date?
    /// Joining another room or switching headphones breaks the sound for a moment.
    static let grace: TimeInterval = 3

    /// Only apps made for calling. A browser or a dictation app also uses the microphone, for all sorts of things.
    public static let apps = [
        App(id: "com.apple.FaceTime", name: "FaceTime", prefix: "com.apple.FaceTime"),
        // Does the talking for FaceTime, and for calls through your iPhone.
        App(id: "com.apple.FaceTime", name: "FaceTime", prefix: "com.apple.avconferenced"),
        App(id: "com.apple.mobilephone", name: tr("Phone", "Telefoon"), prefix: "com.apple.mobilephone"),
        App(id: "net.whatsapp.WhatsApp", name: "WhatsApp", prefix: "net.whatsapp."),
        App(id: "com.hnc.Discord", name: "Discord", prefix: "com.hnc.Discord"),
        App(id: "us.zoom.xos", name: "Zoom", prefix: "us.zoom."),
        App(id: "com.microsoft.teams2", name: "Teams", prefix: "com.microsoft.teams"),
        App(id: "com.tinyspeck.slackmacgap", name: "Slack", prefix: "com.tinyspeck.slackmacgap"),
        App(id: "com.apple.VoiceMemos", name: tr("Voice Memos", "Dictafoon"), isRecorder: true, prefix: "com.apple.VoiceMemos"),
        App(id: "com.apple.QuickTimePlayerX", name: "QuickTime Player", isRecorder: true, prefix: "com.apple.QuickTimePlayerX"),
    ]

    public init() {}

    static func app(_ bundle: String) -> App? { apps.first { bundle.hasPrefix($0.prefix) } }

    /// Returns when to look again, if nothing happens before that.
    @discardableResult
    public mutating func update(_ users: [User], now: Date) -> Date? {
        // One app can use several processes, one for each direction.
        var sound: [(app: App, input: Bool, output: Bool)] = []
        for user in users where user.input || user.output {
            guard let app = Self.app(user.bundle) else { continue }
            if let i = sound.firstIndex(where: { $0.app.id == app.id }) {
                sound[i].input = sound[i].input || user.input
                sound[i].output = sound[i].output || user.output
            } else { sound.append((app, user.input, user.output)) }
        }
        let call = sound.first { !$0.app.isRecorder && $0.input && $0.output }?.app
        if let current = session {
            // Whoever mutes the microphone is still in the call.
            let going = sound.contains { $0.app.id == current.app.id && ($0.input || ($0.output && !current.app.isRecorder)) }
            if current.app.isRecorder, call != nil { session = nil }
            else if going { silentSince = nil; return nil }
            else {
                let since = silentSince ?? now
                silentSince = since
                if now.timeIntervalSince(since) < Self.grace { return since.addingTimeInterval(Self.grace) }
                session = nil
            }
        }
        silentSince = nil
        if let app = call ?? sound.first(where: { $0.app.isRecorder && $0.input })?.app { session = Session(app: app, started: now) }
        return nil
    }
}
