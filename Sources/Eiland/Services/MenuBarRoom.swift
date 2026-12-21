import AppKit

/// Finds out how much room there is between the notch and the first menu bar icon.
///
/// macOS does not tell where the icons of other apps are. But it puts a new icon right beside the last one, so an
/// invisible icon of our own, there for a twentieth of a second, shows where the row begins. No permission needed.
@MainActor
final class MenuBarRoom {
    /// Room to the right of the middle of the screen.
    var onChange: (CGFloat) -> Void = { _ in }
    /// There is no point in looking while nothing sticks out of the notch.
    var isNeeded: () -> Bool = { true }
    var screen: () -> NSScreen? = { NSScreen.screens.first }
    private var last: CGFloat = 0
    private var observers: [Any] = []
    private var waiting: Task<Void, Never>?
    /// Something may have changed while there was no reason to look.
    private var stale = false
    private var started = false

    func start() {
        started = true
        measure(after: 0)
        // Every app that comes or goes may bring or take an icon.
        observers.append(NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.changed(after: 1.5) } }
        })
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didWakeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.changed(after: 0.6) }
            })
        }
        // Icons also grow and shrink by themselves, such as one with the weather.
        let timer = Timer(timeInterval: 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isNeeded(), self.last > 48 else { return }
                self.measure(after: 0)
            }
        }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
    }

    /// In a full menu bar even a short look makes the last icon blink, so there it waits until it is needed.
    private func changed(after seconds: Double) {
        if isNeeded() || last > 48 { measure(after: seconds) } else { stale = true }
    }

    /// The island begins or stops showing something.
    func needChanged() {
        if stale, isNeeded() { measure(after: 0) }
    }

    /// Several reasons shortly after each other need only one look.
    func measure(after seconds: Double) {
        guard started else { return }
        stale = false
        let previous = waiting
        previous?.cancel()
        waiting = Task { [weak self] in
            // Never two icons at once: they would push each other aside.
            await previous?.value
            if seconds > 0 { try? await Task.sleep(for: .seconds(seconds)) }
            guard !Task.isCancelled, let self, let room = await self.look(), !Task.isCancelled else { return }
            self.last = room
            self.onChange(room)
        }
    }

    private func look() async -> CGFloat? {
        guard let screen = screen() else { return nil }
        // A hidden menu bar slides back in, icons and all, as soon as the pointer comes near. Keep what was measured.
        guard Self.menuBarIsVisible(on: screen) else { return nil }
        let item = NSStatusBar.system.statusItem(withLength: 0)
        defer { NSStatusBar.system.removeStatusItem(item) }
        var before = CGRect.null
        for _ in 0..<40 {
            guard (try? await Task.sleep(for: .seconds(0.012))) != nil else { return nil }
            // At first it stands in the left corner of the screen, until macOS gives it its place.
            guard let window = item.button?.window, let its = window.screen ?? NSScreen.main,
                  window.frame.minX > its.frame.midX else { continue }
            guard window.frame == before else { before = window.frame; continue }
            // In a full menu bar macOS does not show the new icon, but still puts it against the first visible one.
            // The row of icons is equally wide on every screen, and starts at the right.
            return max(0, screen.frame.width / 2 - (its.frame.maxX - window.frame.maxX))
        }
        return nil
    }

    /// Not in full screen, and not when it hides by itself.
    private static func menuBarIsVisible(on screen: NSScreen) -> Bool {
        guard let main = NSScreen.screens.first,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return true }
        let top = main.frame.maxY - screen.frame.maxY
        return windows.contains { window in
            guard window[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.mainMenuWindow)),
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds) else { return false }
            return abs(rect.minY - top) < 2 && rect.minX < screen.frame.midX && rect.maxX > screen.frame.midX
        }
    }
}
