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

/// What a large alert shows: a picture, two lines, and something on the right.
struct AlertFace {
    var symbol: String?
    var color: Color = .white
    var title: String
    var detail: String
    /// The room for what stands on the right.
    var accessory: CGFloat = 0
    var height: CGFloat = 64
    /// A longer story may take a second line.
    var wraps = false

    /// Just wide enough for its content, within reason.
    var width: CGFloat { min(340, max(250, taken + max(textWidth(title, .systemFont(ofSize: 14, weight: .semibold)), detailWidth) + 2)) }
    var body: CGFloat { height + (wraps && taken + detailWidth > width ? 15 : 0) }

    private var detailWidth: CGFloat { textWidth(detail, .monospacedDigitSystemFont(ofSize: 12, weight: .regular)) }
    /// Everything but the words: the picture, the margins and what stands on the right.
    private var taken: CGFloat { (symbol == nil ? 24 : 68) + (accessory > 0 ? 24 + accessory : 12) + 20 }
}

extension IslandAlert {
    @MainActor func face(notes: NotesStore) -> AlertFace? {
        switch kind {
        case .power, .status, .unlocked: return nil
        case .welcome:
            return AlertFace(symbol: "hand.tap.fill", color: .cyan, title: tr("Welcome to Eiland", "Welkom bij Eiland"),
                             detail: tr("Press and hold to open", "Houd ingedrukt om te openen"), height: 66)
        case .lowBattery(let level):
            return AlertFace(symbol: "battery.25percent", color: .red, title: tr("Low Battery", "Batterij bijna leeg"),
                             detail: tr("\(level)% remaining", "Nog \(level)% over"), accessory: 26)
        case .connected(let name, let symbol, let how, let battery):
            return AlertFace(symbol: symbol, title: name, detail: how, accessory: battery == nil ? 0 : 34)
        case .timerDone(let total):
            return AlertFace(color: .orange, title: tr("Timer Done", "Timer klaar"), detail: clockText(total), accessory: 92, height: 74)
        case .taskDone(let task, let success, let elapsed):
            return AlertFace(symbol: success ? "checkmark.circle.fill" : "xmark.circle.fill", color: success ? .green : .red,
                             title: task.title, detail: Self.outcome(success, elapsed))
        case .taskNews(let task):
            let right = task.widestLabel ?? task.progress.map { _ in "100%" }
            return AlertFace(symbol: task.symbol, color: task.color, title: task.title, detail: task.detail ?? "",
                             accessory: right.map { textWidth($0, .monospacedDigitSystemFont(ofSize: 20, weight: .medium)) } ?? 0, wraps: true)
        case .downloaded(let name, _):
            return AlertFace(symbol: "arrow.down.circle.fill", color: .blue, title: name ?? tr("Your download", "Je download"),
                             detail: tr("Downloaded", "Gedownload"))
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
    var color: Color {
        switch self {
        case .muted: .red
        case .unmuted: .white
        case .wifiOff, .offline: .orange
        case .online, .hotspot: .green
        }
    }
}

func textWidth(_ text: String, _ font: NSFont) -> CGFloat {
    text.isEmpty ? 0 : ceil((text as NSString).size(withAttributes: [.font: font]).width)
}
