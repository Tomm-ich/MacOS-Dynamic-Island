import AppKit
import EilandCore

/// An empty item of our own between the menu bar icons. It is too wide for what is left beside the notch, so macOS
/// hides it together with every icon on its left, and that room is free. Take it away, and they are all back in their
/// own order. It goes with the app, also when that crashes.
@MainActor
final class IconSpacer {
    typealias End = (distance: CGFloat, screen: NSScreen, isVisible: Bool)
    private(set) var position: CGFloat?
    /// The icons beside it moved, or the menu bar in use is now the one on another screen.
    var onMove: () -> Void = {}
    private var item: NSStatusItem?
    private var observer: Any?
    private static let key = "NSStatusItem Preferred Position "

    init() {
        // What a crash may have left behind.
        for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix(Self.key + "room-") {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    var width: CGFloat { item?.button?.window?.frame.width ?? 0 }

    /// - Parameter position: from the right edge of the screen, as macOS counts it.
    func place(at position: CGFloat, width: CGFloat) {
        let old = item
        // macOS remembers where an item stood by its name, and that wins from a new wish. So every place has its own.
        let name = "room-\(Int(position))"
        UserDefaults.standard.set(Double(position), forKey: Self.key + name)
        let new = NSStatusBar.system.statusItem(withLength: width)
        new.autosaveName = name
        new.behavior = []
        if let button = new.button {
            button.isEnabled = false
            (button.cell as? NSButtonCell)?.highlightsBy = []
            button.setAccessibilityElement(false)
            button.setAccessibilityHidden(true)
        }
        item = new
        self.position = position
        observer.map(NotificationCenter.default.removeObserver)
        observer = NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: new.button?.window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onMove() }
        }
        // Only now, so that the icons do not come back for a moment in between.
        if let old { take(old) }
    }

    func widen(to width: CGFloat) { item?.length = width }

    func remove() {
        observer.map(NotificationCenter.default.removeObserver)
        observer = nil
        item.map(take)
        item = nil
        position = nil
    }

    private func take(_ item: NSStatusItem) {
        let name = item.autosaveName
        NSStatusBar.system.removeStatusItem(item)
        if let name { UserDefaults.standard.removeObject(forKey: Self.key + name) }
    }

    /// Where the icons on its right end, from the right edge of the screen, and on which screen that was seen.
    /// With hidden icons that includes the « of macOS, because hidden items are put on the left of it.
    var end: End? { item.flatMap(Self.end) }

    static func end(of item: NSStatusItem) -> End? {
        // At first it stands in the left corner of the screen, without a height, until macOS gives it its place.
        guard let window = item.button?.window, let screen = window.screen,
              window.frame.height > 0, window.frame.minX > screen.frame.minX else { return nil }
        return (screen.frame.maxX - window.frame.maxX, screen, window.occlusionState.contains(.visible))
    }

    /// Long enough for macOS to move an icon. Not a `Task.sleep`, which ends at once in a task that was cancelled:
    /// moving icons is never left half done.
    static func moment() async {
        await withCheckedContinuation { done in DispatchQueue.main.asyncAfter(deadline: .now() + 0.012) { done.resume() } }
    }

    /// Waits until it has its place.
    func settle() async -> Bool {
        var before: CGFloat?, same = 0
        for _ in 0..<40 {
            await Self.moment()
            let now = end?.distance
            same = now != nil && now == before ? same + 1 : 0
            before = now
            if same == 6 { return true }
        }
        return false
    }
}
