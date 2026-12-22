import AppKit
import EilandCore

/// Keeps an eye on the pointer in the menu bar, for `Retreat`. A clock only runs while that has something to wait for.
@MainActor
final class MenuRetreat {
    var onChange: (Bool) -> Void = { _ in }
    /// Replaceable, for the self test.
    lazy var menuIsOpen: () -> Bool = { [weak self] in self.map { !Self.openMenus().isSubset(of: $0.before) } ?? false }
    private let place: () -> Retreat.Place
    private var retreat = Retreat()
    private var timer: Timer?
    /// Windows as high as a menu that were there when the pointer came, so not the menu the user is after.
    private var before: Set<Int> = []
    private var wasElsewhere = true

    init(place: @escaping () -> Retreat.Place) { self.place = place }

    func mouseDown() {
        let place = place()
        if wasElsewhere { before = [] }
        change { $0.pressed(place) }
    }

    func pointerMoved() {
        let place = place()
        // Not at the press itself, because the menu may be open by the time that is heard of here.
        if wasElsewhere, place != .elsewhere, !retreat.isActive { before = Self.openMenus() }
        wasElsewhere = place == .elsewhere
        if retreat.isIdle, wasElsewhere { return }
        change { $0.update(place, menuOpen: menuIsOpen, now: ProcessInfo.processInfo.systemUptime) }
    }

    private func change(_ step: (inout Retreat) -> Void) {
        let was = retreat.isActive
        step(&retreat)
        if retreat.isActive != was { onChange(retreat.isActive) }
        if retreat.isIdle {
            timer?.invalidate()
            timer = nil
        } else if timer == nil {
            // A pointer at rest and a menu that closes do not tell so themselves.
            let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.pointerMoved() } }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
    }

    private static func openMenus() -> Set<Int> {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let level = Int(CGWindowLevelForKey(.popUpMenuWindow))
        return Set(windows.lazy.filter { $0[kCGWindowLayer as String] as? Int == level }.compactMap { $0[kCGWindowNumber as String] as? Int })
    }
}
