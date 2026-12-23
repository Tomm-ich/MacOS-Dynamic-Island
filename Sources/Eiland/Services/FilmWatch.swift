import AppKit
import EilandCore

/// Some players and most games fill the screen with an ordinary window, without a space of their own. The rules of macOS
/// for full screen say nothing about those, so a loose island would lie over the film. The app in front then has the menu
/// bar taken away, and one of its windows lies over all of the screen. Knowing that needs no permission.
@MainActor
final class FilmWatch {
    typealias Window = (owner: pid_t, frame: CGRect)
    var onChange: () -> Void = {}
    /// The screen of the island, or nil when it may stay in sight anyway.
    var display: () -> Display? = { nil }
    private(set) var isThere = false
    private var timer: Timer?
    private var runs = false

    // Replaceable, because a test must not fill the screen of the Mac it runs on.
    var hidesMenuBar: () -> Bool = {
        let now = NSApp.currentSystemPresentationOptions
        return !now.contains(.fullScreen) && !now.isDisjoint(with: [.hideMenuBar, .autoHideMenuBar])
    }
    var front: () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier }
    var windows: () -> [Window] = FilmWatch.windowsOnScreen
    var mainTop: () -> CGFloat = { NSScreen.screens.first?.frame.maxY ?? 0 }

    var isLooking: Bool { timer != nil }

    func start() {
        runs = true
        look()
    }

    func stop() {
        runs = false
        look()
    }

    /// macOS does not say so when it happens. A look takes a seventh of a millisecond, and beside a notch there is mostly
    /// nothing to look for.
    private func keepLooking(_ on: Bool) {
        guard on != (timer != nil) else { return }
        guard on else { timer?.invalidate(); return timer = nil }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        timer.tolerance = 0.4
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func look() {
        keepLooking(runs && display() != nil)
        let there = covers()
        guard there != isThere else { return }
        isThere = there
        onChange()
    }

    private func covers() -> Bool { covers(display()) }

    /// Whether something fills this screen now, also where the island may stay in sight.
    func covers(_ display: Display?) -> Bool {
        guard let display, hidesMenuBar(), let front = front(), front != getpid() else { return false }
        let top = mainTop()
        return windows().contains { $0.owner == front && display.isCovered(by: $0.frame, mainTop: top) }
    }

    /// Only whose they are and how large, not what is in them.
    private static func windowsOnScreen() -> [Window] {
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return all.compactMap { window in
            guard let owner = window[kCGWindowOwnerPID as String] as? pid_t, window[kCGWindowAlpha as String] as? Double ?? 1 > 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return (owner, frame)
        }
    }
}
