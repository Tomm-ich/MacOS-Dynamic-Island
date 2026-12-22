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

    /// The app of a call or a recording, whose icon says more than a symbol.
    var app: String? { counts ? source : nil }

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

struct IslandAlert: Equatable, Identifiable {
    /// The state of the Mac itself. Like on iPhone: short, and nothing to press.
    enum Status: Equatable {
        case muted, unmuted, wifiOff, offline, online, hotspot
        var isSound: Bool { self == .muted || self == .unmuted }
    }

    enum Kind: Equatable {
        case welcome
        case power(PowerMonitor.Reading)
        case lowBattery(Int)
        case status(Status)
        case connected(name: String, symbol: String, how: String, battery: Int?)
        case unlocked
        case timerDone(TimeInterval)
        case taskDone(TaskInfo, success: Bool, elapsed: TimeInterval)
        case taskNews(TaskInfo)
        case downloaded(name: String?, file: URL?)
        case noteAdded(Note)
    }

    let id = UUID()
    let created = Date()
    var kind: Kind

    /// Old news is no news: a charger from a minute ago needs no announcement.
    var isStale: Bool {
        switch kind {
        case .power, .status, .connected, .unlocked, .noteAdded, .taskNews: Date().timeIntervalSince(created) > 8
        // Still worth knowing when the island was open for a while.
        case .downloaded: Date().timeIntervalSince(created) > 120
        default: false
        }
    }
    var isTimer: Bool { if case .timerDone = kind { true } else { false } }

    var seconds: Double {
        switch kind {
        case .welcome: 7
        case .power, .status, .unlocked, .noteAdded: 2.5
        case .connected: 3.5
        case .lowBattery, .taskDone, .taskNews, .downloaded: 5
        case .timerDone: 60
        }
    }

    /// The newest state of the same thing takes the place of the older one.
    func replaces(_ other: IslandAlert) -> Bool {
        switch (kind, other.kind) {
        case (.power, .power), (.noteAdded, .noteAdded): true
        case (.power(let reading), .lowBattery): reading.pluggedIn
        case (.status(let new), .status(let old)): new.isSound == old.isSound
        case (.taskNews(let new), .taskNews(let old)): new.id == old.id
        case (.taskDone(let new, _, _), .taskNews(let old)): new.id == old.id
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
    @MainActor func face(notes: NotesStore) -> AlertFace? {
        switch kind {
        case .unlocked: return nil
        case .welcome:
            return AlertFace(symbol: "hand.tap.fill", color: .cyan, title: tr("Press and hold to open", "Houd ingedrukt om te openen"),
                             detail: tr("Welcome to Eiland", "Welkom bij Eiland"))
        case .power(let reading):
            return AlertFace(symbol: reading.charging ? "bolt.fill" : reading.pluggedIn ? "powerplug.fill" : "bolt.slash.fill",
                             color: reading.pluggedIn ? .green : .white,
                             title: reading.charging ? tr("Charging", "Opladen") : reading.pluggedIn ? tr("Plugged In", "Aangesloten") : tr("On Battery", "Op batterij"),
                             detail: tr("Battery \(reading.level)%", "Batterij \(reading.level)%"), accessory: 35)
        case .lowBattery(let level):
            return AlertFace(symbol: "battery.25percent", color: .red, title: tr("Low Battery", "Batterij bijna leeg"),
                             detail: tr("\(level)% remaining", "Nog \(level)% over"), state: AlertFace.careful())
        case .status(let status):
            return AlertFace(symbol: status.symbol, title: status.news, detail: status.subject, state: status.state)
        case .connected(let name, let symbol, let how, _):
            return AlertFace(symbol: symbol, title: name, detail: how, accessory: 36)
        case .timerDone(let total):
            return AlertFace(symbol: "timer", color: .orange, title: tr("Timer Done", "Timer klaar"), detail: clockText(total), accessory: 96)
        case .taskDone(let task, let success, let elapsed):
            return AlertFace(symbol: task.symbol, color: task.color, title: task.title, detail: Self.outcome(success, elapsed),
                             state: success ? AlertFace.good : AlertFace.bad())
        case .taskNews(let task):
            let right = task.widestLabel ?? task.progress.map { _ in "100%" }
            return AlertFace(symbol: task.symbol, color: task.color, title: task.title, detail: task.detail ?? "",
                             accessory: right.map { textWidth($0, .monospacedDigitSystemFont(ofSize: 20, weight: .medium)) + 4 } ?? 0, wraps: true)
        case .downloaded(let name, _):
            return AlertFace(symbol: "arrow.down.circle.fill", color: .blue, title: name ?? tr("Your download", "Je download"),
                             detail: tr("Downloaded", "Gedownload"), state: AlertFace.good)
        case .noteAdded(let note):
            return AlertFace(symbol: "note.text", color: .yellow, title: tr("Added to Notepad", "Op je kladblok"), detail: note.headline,
                             accessory: notes.image(for: note) == nil ? 0 : 36)
        }
    }

    private static func outcome(_ success: Bool, _ elapsed: TimeInterval) -> String {
        if elapsed < 1 { return success ? tr("Done", "Klaar") : tr("Failed", "Mislukt") }
        let time = clockText(elapsed)
        return success ? tr("Done after \(time)", "Klaar na \(time)") : tr("Failed after \(time)", "Mislukt na \(time)")
    }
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
        }
    }
    /// The small line and the bold line of its alert. The title says both at once, for VoiceOver.
    var subject: String {
        switch self {
        case .muted, .unmuted: tr("Sound", "Geluid")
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
        }
    }
    var state: AlertFace.State {
        switch self {
        case .muted: AlertFace.bad()
        case .wifiOff: AlertFace.bad(.orange)
        case .offline: AlertFace.careful(.orange)
        case .unmuted, .online, .hotspot: AlertFace.good
        }
    }
}

func textWidth(_ text: String, _ font: NSFont) -> CGFloat {
    text.isEmpty ? 0 : ceil((text as NSString).size(withAttributes: [.font: font]).width)
}
