import AppKit
import EilandCore
import SwiftUI

/// An activity from Terminal, a link or Shortcuts, a download, or a call.
struct TaskInfo: Equatable, Identifiable {
    /// What stands on the right side of the island in words. Without it there is a ring.
    enum Label: Equatable { case text(String), countdown(Date), elapsed(Date) }

    var id: String
    var title: String
    var detail: String?
    var symbol: String
    var color: Color
    /// nil: still running, but nobody knows how far.
    var progress: Double?
    var value: String?
    /// Eiland put "now" there itself, because the countdown ended.
    var saysNow = false
    var until: Date?
    var started = Date()
    /// When it goes by itself. It lasts eight hours at most, unless a command is still running behind it.
    var expires: Date?
    var source: String?
    /// Belongs to a running `eiland run`, a download or a call, which ends it itself.
    var attached = false
    /// For a download: what Finder shows after a click.
    var file: URL?
    /// Counts up, for a call.
    var counts = false
    /// That call is a recording.
    var records = false
    /// An hour or longer, which takes more room beside the notch.
    var isLong = false
    /// For an event with a video call: where the green button goes.
    var call: CallLink?

    /// The app of a call or a recording, whose icon says more than a symbol.
    var app: String? { counts ? source : nil }

    /// In words, for VoiceOver.
    var howFar: String? {
        if let until { return tr("\(countdownText(until.timeIntervalSinceNow)) left", "nog \(countdownText(until.timeIntervalSinceNow))") }
        if counts { return clockText(Date().timeIntervalSince(started)) }
        if let progress { return tr("\(Int(progress * 100)) percent", "\(Int(progress * 100)) procent") }
        return value == nil ? nil : ""
    }

    var label: Label? {
        if let value { return .text(value) }
        if let until { return .countdown(until) }
        return counts ? .elapsed(started) : nil
    }

    /// The widest text the label will show for now, so that it does not move with every second.
    var widestLabel: String? {
        switch label {
        case .text(let text): return text
        case .countdown(let end):
            let left = end.timeIntervalSinceNow
            return left >= 36_000 ? tr("00h 00m", "00u 00m") : left >= 3600 ? tr("0h 00m", "0u 00m") : left >= 600 ? "00:00" : "0:00"
        case .elapsed: return isLong ? "0:00:00" : "00:00"
        case nil: return nil
        }
    }
}

/// How loud or how bright, right after pressing a key for it.
struct Level: Equatable {
    var symbol: String
    /// nil: this device cannot be changed from here.
    var value: Double?
    var off = false
    var isBrightness = false
    /// What it was before the key.
    var before: Double?
}

struct IslandAlert: Equatable, Identifiable {
    /// The state of the Mac itself. Like on iPhone: short, and nothing to press.
    enum Status: Equatable {
        case muted, unmuted, wifiOff, offline, online, hotspot, levelsFailed
        var isSound: Bool { self == .muted || self == .unmuted }
    }

    enum Kind: Equatable {
        case welcome
        /// There is more to choose than in the version before this one. A click opens the page for that.
        case setup
        case power(PowerMonitor.Reading)
        case lowBattery(Int)
        case status(Status)
        case connected(name: String, symbol: String, how: String, battery: Int?)
        case unlocked
        case timerDone(TimeInterval, TimerKind = .plain)
        /// It rang while nobody was there, or could not ring because the Mac slept.
        case timerMissed(TimeInterval, ended: Date, TimerKind = .plain)
        case taskDone(TaskInfo, success: Bool, elapsed: TimeInterval)
        case taskNews(TaskInfo)
        /// It starts in so many minutes.
        case event(AgendaEvent, minutes: Int)
        case downloaded(name: String?, file: URL?)
        case files(FileReport)
        /// macOS shows this too. A click tells how to change that.
        case duplicate(Duplicate)
        case solved(Duplicate)
        case level(Level)
        case song(SongCard)
        /// An eiland:// link with something wrong in it.
        case linkFailed(String)
        case update(UpdateNews)
    }

    let id = UUID()
    var created = Date()
    var kind: Kind

    /// Old news is no news: a charger from a minute ago needs no announcement.
    var isStale: Bool {
        switch kind {
        case .power, .status, .connected, .unlocked, .solved, .linkFailed: Date().timeIntervalSince(created) > 8
        case .level: Date().timeIntervalSince(created) > 2
        case .event(let event, _): event.start <= Date()
        case .song: Date().timeIntervalSince(created) > 5
        case .update(let news): !news.waits && Date().timeIntervalSince(created) > news.seconds
        default: false
        }
    }
    var isTimer: Bool { if case .timerDone = kind { true } else { false } }
    /// Also one that no longer rings.
    var isAboutTimer: Bool { if case .timerMissed = kind { true } else { isTimer } }
    var isLevel: Bool { if case .level = kind { true } else { false } }
    var isSong: Bool { if case .song = kind { true } else { false } }
    var isUpdate: Bool { if case .update = kind { true } else { false } }
    /// Something happened that you would want to know when you come back.
    var waitsForYou: Bool {
        switch kind {
        case .timerMissed, .taskDone, .taskNews, .downloaded, .files, .lowBattery, .event: true
        case .update(let news): news.waits
        default: false
        }
    }
    /// Short and small, or there with every song. No reason to move the icons in the menu bar.
    var sparesIcons: Bool { kind == .unlocked || isLevel || isSong }

    /// After the last key.
    static let levelSeconds = 1.4

    var seconds: Double {
        switch kind {
        case .welcome: 7
        case .power, .status, .unlocked: 2.5
        case .connected, .solved: 3.5
        case .song: 3
        case .duplicate, .event, .setup: 8
        case .level: Self.levelSeconds
        case .lowBattery, .taskDone, .taskNews, .downloaded, .files, .linkFailed: 5
        // Long enough to decide about the next round.
        case .timerMissed(_, _, let kind): kind == .plain ? 8 : 20
        case .timerDone: 60
        case .update(let news): news.seconds
        }
    }

    /// The newest state of the same thing takes the place of the older one.
    func replaces(_ other: IslandAlert) -> Bool {
        switch (kind, other.kind) {
        case (.power, .power): true
        case (.power(let reading), .lowBattery): reading.pluggedIn
        case (.lowBattery, .lowBattery), (.linkFailed, .linkFailed): true
        case (.timerDone, .timerMissed), (.timerMissed, .timerMissed): true
        case (.status(let new), .status(let old)): new.isSound == old.isSound
        case (.taskNews(let new), .taskNews(let old)): new.id == old.id
        case (.event(let new, _), .event(let old, _)): new.id == old.id
        case (.taskDone(let new, _, _), .taskNews(let old)): new.id == old.id
        case (.duplicate(let new), .duplicate(let old)), (.solved(let new), .duplicate(let old)): new == old
        default: false
        }
    }
}

/// What an alert shows: a picture, a small line above a bold one, and on the right how it is.
struct AlertFace {
    struct State { var symbol: String, color: Color }

    var symbol: String
    var color: Color = .white
    var title: String
    var detail: String
    var state: State?
    /// The room for something else on the right.
    var accessory: CGFloat = 0
    /// A longer story may take a second line.
    var wraps = false

    static let good = State(symbol: "checkmark.circle", color: .green)
    static func bad(_ color: Color = .red) -> State { State(symbol: "xmark.circle", color: color) }
    static func careful(_ color: Color = .red) -> State { State(symbol: "exclamationmark.circle", color: color) }

    /// Wider than usual only for a long name, but never wider than the player.
    func size(floating: Bool) -> CGSize {
        let usual = floating ? PanelLayout.alertFloating : PanelLayout.alert
        let details = textWidth(detail, .monospacedDigitSystemFont(ofSize: 13, weight: .regular))
        var taken: CGFloat = 23 + 38 + 12 + 20
        if accessory > 0 { taken += accessory + 12 }
        if state != nil { taken += 48 }
        let words = max(textWidth(title, .systemFont(ofSize: 17, weight: .bold)), wraps ? 0 : details)
        let width = min(PanelLayout.music.width, max(usual.width, taken + words + 2))
        return CGSize(width: width, height: usual.height + (wraps && taken + details > width ? 8 : 0))
    }
}

extension IslandAlert {
    var face: AlertFace? {
        switch kind {
        case .unlocked, .level: return nil
        case .welcome:
            return AlertFace(symbol: "hand.tap.fill", color: .cyan, title: tr("Click the island to open it", "Klik op het eiland om te openen"),
                             detail: tr("Welcome to Eiland", "Welkom bij Eiland"))
        case .setup:
            return AlertFace(symbol: "sparkles", color: .cyan, title: tr("Eiland can do more now", "Eiland kan nu meer"), detail: tr("Click to choose", "Klik om te kiezen"))
        case .power(let reading):
            return AlertFace(symbol: reading.charging ? "bolt.fill" : reading.pluggedIn ? "powerplug.fill" : "bolt.slash.fill",
                             color: reading.pluggedIn ? .green : .white,
                             title: reading.charging ? tr("Charging", "Opladen") : reading.pluggedIn ? tr("Plugged In", "Aangesloten") : tr("On Battery", "Op batterij"),
                             detail: tr("Battery \(reading.level)%", "Batterij \(reading.level)%"), accessory: 39)
        case .lowBattery(let level):
            return AlertFace(symbol: "battery.25percent", color: .red, title: tr("Low Battery", "Batterij bijna leeg"),
                             detail: tr("\(level)% remaining", "Nog \(level)% over"), state: AlertFace.careful())
        case .status(let status):
            return AlertFace(symbol: status.symbol, title: status.news, detail: status.subject, state: status.state)
        case .connected(let name, let symbol, let how, _):
            return AlertFace(symbol: symbol, title: name, detail: how, accessory: 36)
        case .timerDone(let total, let kind):
            // A picture of what comes now, not of what is over.
            return AlertFace(symbol: (kind.next ?? kind).symbol, color: .orange, title: kind.news, detail: kind == .plain ? clockText(total) : kind.over, accessory: 96)
        case .timerMissed(let total, let ended, let kind):
            let time = ended.formatted(date: .omitted, time: .shortened)
            if let next = kind.next {
                return AlertFace(symbol: next.symbol, color: .orange, title: kind.news, detail: tr("Since \(time)", "Sinds \(time)"), accessory: 96)
            }
            return AlertFace(symbol: "timer", color: .orange, title: tr("Timer Done", "Timer klaar"),
                             detail: tr("\(clockText(total)), ended at \(time)", "\(clockText(total)), afgelopen om \(time)"), state: AlertFace.good)
        case .song(let song):
            return AlertFace(symbol: "music.note", title: song.title, detail: song.artist, accessory: SongAlert.extraWidth)
        case .linkFailed(let why):
            return AlertFace(symbol: "link", title: tr("This Link Does Not Work", "Deze link werkt niet"), detail: why, state: AlertFace.careful(.orange), wraps: true)
        case .taskDone(let task, let success, let elapsed):
            return AlertFace(symbol: task.symbol, color: task.color, title: task.title, detail: Self.outcome(success, elapsed),
                             state: success ? AlertFace.good : AlertFace.bad())
        case .taskNews(let task):
            let right = task.widestLabel ?? task.progress.map { _ in "100%" }
            return AlertFace(symbol: task.symbol, color: task.color, title: task.title, detail: task.detail ?? "",
                             accessory: right.map { textWidth($0, .monospacedDigitSystemFont(ofSize: 20, weight: .medium)) + 4 } ?? 0, wraps: true)
        case .event(let event, let minutes):
            return AlertFace(symbol: "calendar", color: Color(event.color), title: event.title,
                             detail: [Self.inMinutes(minutes), event.place].compactMap { $0 }.joined(separator: " · "),
                             accessory: event.call == nil ? 0 : 44, wraps: true)
        case .downloaded(let name, _):
            return AlertFace(symbol: "arrow.down.circle.fill", color: .blue, title: name ?? tr("Your download", "Je download"),
                             detail: tr("Downloaded", "Gedownload"), state: AlertFace.good)
        case .files(let report): return report.face
        case .update(let news): return news.face
        case .duplicate(let duplicate):
            return AlertFace(symbol: duplicate.symbol, title: duplicate.question, detail: tr("Click to see how to change that", "Klik om dat aan te passen"))
        case .solved(let duplicate):
            return AlertFace(symbol: duplicate.symbol, title: tr("Only in the island now", "Nu alleen in het eiland"), detail: duplicate.name, state: AlertFace.good)
        }
    }

    private static func outcome(_ success: Bool, _ elapsed: TimeInterval) -> String {
        if elapsed < 1 { return success ? tr("Done", "Klaar") : tr("Failed", "Mislukt") }
        let time = clockText(elapsed)
        return success ? tr("Done after \(time)", "Klaar na \(time)") : tr("Failed after \(time)", "Mislukt na \(time)")
    }
}

extension TimerKind {
    var symbol: String {
        switch self {
        case .plain: "timer"
        case .focus: "target"
        case .pause: "cup.and.saucer.fill"
        }
    }
    var name: String {
        switch self {
        case .plain: "Timer"
        case .focus: "Focus"
        case .pause: tr("Break", "Pauze")
        }
    }
    /// When it is done.
    var news: String {
        switch self {
        case .plain: tr("Timer Done", "Timer klaar")
        case .focus: tr("Time for a Break", "Tijd voor pauze")
        case .pause: tr("Back to Work", "Weer aan de slag")
        }
    }
    fileprivate var over: String {
        switch self {
        case .plain: ""
        case .focus(let round): tr("Round \(round) of \(Self.rounds) done", "Ronde \(round) van \(Self.rounds) klaar")
        case .pause: tr("Your break is over", "Je pauze is voorbij")
        }
    }
}

extension Duplicate {
    var symbol: String {
        switch self {
        case .music: "music.note"
        case .headphones: "airpods.pro"
        case .levels: "speaker.wave.2.fill"
        }
    }
    var name: String {
        switch self {
        case .music: tr("Music", "Muziek")
        case .headphones: tr("AirPods", "AirPods")
        case .levels: tr("Volume and Brightness", "Volume en helderheid")
        }
    }
    var question: String {
        switch self {
        case .music: tr("Music shows twice", "Muziek staat er dubbel")
        case .headphones: tr("AirPods show twice", "AirPods staan er dubbel")
        case .levels: tr("Volume in the island?", "Volume in het eiland?")
        }
    }
    /// What to do about it, and honestly what that costs.
    var advice: String {
        switch self {
        case .music:
            tr("macOS shows it in the menu bar as well. Turn off “Now Playing” there, at the bottom under Live Activities.",
               "macOS toont het ook in de menubalk. Zet daar “Huidig onderdeel” uit, onderaan bij Live activiteiten.")
        case .headphones:
            tr("To stop the one of macOS, click ⓘ and choose “When Last Connected”. They then no longer switch to this Mac by themselves.",
               "Die van macOS stopt als je bij ⓘ kiest voor “Bij laatste keer verbonden”. Ze wisselen dan niet meer vanzelf naar deze Mac.")
        case .levels:
            tr("Eiland then handles the keys for volume and brightness, so macOS no longer shows its own pop-up.",
               "Eiland regelt dan de toetsen voor volume en helderheid, zodat macOS geen eigen venster meer toont.")
        }
    }
    var action: String { self == .levels ? tr("Turn On", "Zet aan") : tr("Open Settings", "Open instellingen") }
}

extension IslandAlert.Status {
    var title: String {
        switch self {
        case .muted: tr("Silent", "Geluid uit")
        case .unmuted: tr("Sound On", "Geluid aan")
        case .wifiOff: tr("Wi-Fi Off", "Wifi uit")
        case .offline: tr("No Internet", "Geen internet")
        case .online: tr("Back Online", "Weer online")
        case .hotspot: tr("Personal Hotspot", "Persoonlijke hotspot")
        case .levelsFailed: tr("Volume stays with macOS", "Volume blijft bij macOS")
        }
    }
    var symbol: String {
        switch self {
        case .muted: "speaker.slash.fill"
        case .unmuted: "speaker.wave.2.fill"
        case .wifiOff: "wifi.slash"
        case .offline: "wifi.exclamationmark"
        case .online: "wifi"
        case .hotspot: "personalhotspot"
        case .levelsFailed: "speaker.wave.2.fill"
        }
    }
    /// The small line and the bold line of its alert. The title says both at once, for VoiceOver.
    var subject: String {
        switch self {
        case .muted, .unmuted: tr("Sound", "Geluid")
        case .levelsFailed: tr("The keys are not available", "De toetsen zijn niet beschikbaar")
        case .wifiOff: tr("Wi-Fi", "Wifi")
        case .offline, .online, .hotspot: "Internet"
        }
    }
    var news: String {
        switch self {
        case .muted, .wifiOff: tr("Off", "Uit")
        case .unmuted: tr("On", "Aan")
        case .offline: tr("No Connection", "Geen verbinding")
        case .online: tr("Back Online", "Weer online")
        case .hotspot: tr("Personal Hotspot", "Persoonlijke hotspot")
        case .levelsFailed: tr("Stays with macOS", "Blijft bij macOS")
        }
    }
    var state: AlertFace.State {
        switch self {
        case .muted: AlertFace.bad()
        case .wifiOff: AlertFace.bad(.orange)
        case .offline, .levelsFailed: AlertFace.careful(.orange)
        case .unmuted, .online, .hotspot: AlertFace.good
        }
    }
}

func textWidth(_ text: String, _ font: NSFont) -> CGFloat {
    text.isEmpty ? 0 : ceil((text as NSString).size(withAttributes: [.font: font]).width)
}
