import AppKit
import EilandCore

/// Knows what macOS shows twice, opens the place where that can be switched off, and notices when it has been.
@MainActor
final class DuplicateWatch {
    var onSolved: (Duplicate) -> Void = { _ in }
    private var watching: Task<Void, Never>?
    /// Replaceable, because a test must not depend on how this Mac is set up, nor open System Settings.
    var system = ProcessInfo.processInfo.operatingSystemVersion
    var showsPlayer: () -> Bool? = {
        let domain = LiveActivitySwitches.domain as CFString
        CFPreferencesAppSynchronize(domain)
        return LiveActivitySwitches.showsPlayer(CFPreferencesCopyAppValue(LiveActivitySwitches.key as CFString, domain))
    }
    var levelsAreOurs: () -> Bool = { false }
    var openSettings: (URL) -> Void = { NSWorkspace.shared.open($0) }

    /// nil when nobody but the user can tell.
    func isShown(_ duplicate: Duplicate) -> Bool? {
        guard duplicate.exists(on: system) else { return false }
        switch duplicate {
        case .music: return showsPlayer()
        case .headphones: return nil
        case .levels: return !levelsAreOurs()
        }
    }

    /// Straight to the page with the switch, and then look for a while whether it goes off.
    func open(_ duplicate: Duplicate, every pause: Double = 1) {
        let page = duplicate == .music ? "com.apple.ControlCenter-Settings.extension" : "com.apple.BluetoothSettings"
        if let url = URL(string: "x-apple.systempreferences:" + page) { openSettings(url) }
        watching?.cancel()
        guard isShown(duplicate) == true else { return }
        watching = Task { [weak self] in
            for _ in 0..<180 {
                try? await Task.sleep(for: .seconds(pause))
                guard !Task.isCancelled, let self else { return }
                if self.isShown(duplicate) == false { return self.onSolved(duplicate) }
            }
        }
    }
}
