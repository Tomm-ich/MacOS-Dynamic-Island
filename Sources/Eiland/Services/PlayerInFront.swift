import AppKit

/// Knows whether the music player is what the user is looking at. Then the island leaves the music out, as on
/// iPhone, and brings it back as soon as they turn to something else.
@MainActor
final class PlayerInFront {
    var onChange: () -> Void = {}
    /// Replaceable, because the self test must not switch apps on the Mac it runs on.
    var frontApp: () -> (bundle: String, pid: pid_t)? = {
        NSWorkspace.shared.frontmostApplication.flatMap { app in app.bundleIdentifier.map { ($0, app.processIdentifier) } }
    }
    var hasWindow: (pid_t) -> Bool = PlayerInFront.windowOnScreen
    private var observer: Any?
    private var timer: Timer?

    func start() {
        guard observer == nil else { return }
        observer = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onChange() }
        }
    }

    func stop() {
        observer.map(NSWorkspace.shared.notificationCenter.removeObserver)
        observer = nil
        watch(false)
    }

    func shows(_ player: String?) -> Bool {
        guard let player, let front = frontApp(), front.bundle == player else { watch(false); return false }
        // Its window can close or open while it stays in front, and nobody tells.
        watch(observer != nil)
        return hasWindow(front.pid)
    }

    private func watch(_ on: Bool) {
        guard on != (timer != nil) else { return }
        timer?.invalidate()
        timer = nil
        guard on else { return }
        let new = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.onChange() } }
        new.tolerance = 0.1
        RunLoop.main.add(new, forMode: .common)
        timer = new
    }

    /// Only whose window it is and how large, which needs no permission. Not what is in it.
    static func windowOnScreen(_ pid: pid_t) -> Bool {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.contains { window in
            guard window[kCGWindowOwnerPID as String] as? pid_t == pid, window[kCGWindowLayer as String] as? Int == 0,
                  window[kCGWindowAlpha as String] as? Double ?? 1 > 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary, let rect = CGRect(dictionaryRepresentation: bounds) else { return false }
            return rect.width > 60 && rect.height > 60
        }
    }
}
