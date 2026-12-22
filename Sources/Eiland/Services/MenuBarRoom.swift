import AppKit
import EilandCore

/// Finds out how much room there is between the notch and the first menu bar icon, and makes more when the island
/// needs it.
///
/// macOS does not tell where the icons of other apps are. But it puts a new icon right beside the last one, so an
/// invisible icon of our own, there for a twentieth of a second, shows where the row begins. No permission needed.
@MainActor
final class MenuBarRoom {
    /// Room to the right of the middle of the screen.
    var onChange: (CGFloat) -> Void = { _ in }
    /// There is no point in looking while nothing sticks out of the notch.
    var isNeeded: () -> Bool = { true }
    /// What the icons have to make room for, or nil when they can stay where they are.
    var need: () -> IconNeed? = { nil }
    var screen: () -> NSScreen? = { NSScreen.screens.first }
    private var last: CGFloat = 0
    /// The same without a spacer, or nil when it has yet to be measured.
    private var atRest: CGFloat?
    /// The screen it was measured on.
    private var measured: CGRect?
    private let spacer = IconSpacer()
    /// The place of the spacer that was right for this much room.
    private var known: [CGFloat: CGFloat] = [:]
    private var asked: IconNeed?
    /// Making room did not work, and will not until the icons change.
    private var hopeless: IconNeed?
    private var failures = 0
    private var observers: [Any] = []
    private var waiting: Task<Void, Never>?
    private var busy = false
    /// Something may have changed while there was no reason to look.
    private var stale = true
    private var started = false

    func start() {
        started = true
        spacer.onMove = { [weak self] in self?.spacerMoved() }
        asked = need()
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
                guard let self, self.isNeeded(), self.isRoomy, self.spacer.position == nil else { return }
                self.stale = true
                self.update(after: 0)
            }
        }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
    }

    /// Room enough for one more icon, so that a short look goes unnoticed. In a full menu bar it makes the last icon
    /// blink, so there it waits until it is needed.
    private var isRoomy: Bool {
        guard let screen = screen() else { return false }
        return last - notch(of: screen) > 60
    }

    /// From the middle of the screen to the right side of the notch.
    private func notch(of screen: NSScreen) -> CGFloat { (screen.auxiliaryTopRightArea?.minX ?? screen.frame.midX) - screen.frame.midX }

    private func changed(after seconds: Double) {
        stale = true
        // A spacer notices by itself that the icons move.
        if spacer.position == nil, isNeeded() || isRoomy { update(after: seconds) }
    }

    /// The island begins or stops showing something, or needs another width.
    func needChanged() {
        let new = need()
        guard new != asked else {
            if stale, spacer.position == nil, isNeeded() { update(after: 0) }
            return
        }
        asked = new
        // More room comes at once. Less can wait: the island often needs it back a moment later, and icons that go
        // back and forth are worse than icons that stay away a little longer.
        if spacer.position == nil { return update(after: 0.05) }
        guard let new, !fitsAtRest(new) else { return update(after: 1.5) }
        update(after: isEnough(new) ? 10 : 0.05)
    }

    /// Looks again. If the screen is another one or has another size, nothing of before counts.
    func measure(after seconds: Double) {
        stale = true
        if screen()?.frame != measured {
            atRest = nil
            // On another screen the icons may be much closer. Until that is known, stay clear of where they can be.
            if measured != nil, last > Self.careful { tell(Self.careful) }
        }
        update(after: seconds)
    }

    /// Several reasons shortly after each other need only one look.
    private func update(after seconds: Double) {
        guard started else { return }
        let previous = waiting
        previous?.cancel()
        waiting = Task { [weak self] in
            // Never two icons at once: they would push each other aside.
            await previous?.value
            if seconds > 0 { try? await Task.sleep(for: .seconds(seconds)) }
            guard !Task.isCancelled, let self else { return }
            self.busy = true
            await self.work()
            self.busy = false
        }
    }

    private func work() async {
        guard let need = need() else {
            guard spacer.position != nil else { if stale { await lookAgain() }; return }
            return await release()
        }
        if spacer.position != nil, atRest == nil || fitsAtRest(need) { await release() }
        if spacer.position == nil {
            // When it is short anyway, the spacer itself tells how much room there is.
            if stale, atRest == nil || isEnough(need) || hopeless == need { await lookAgain() }
            guard atRest != nil, !isEnough(need), hopeless != need else { return }
        }
        guard let screen = screen(), Self.menuBarIsVisible(on: screen) else { return }
        await makeRoom(need, on: screen)
    }

    private func lookAgain() async {
        guard let room = await look() else { return }
        stale = false
        if room != atRest { known = [:]; hopeless = nil; failures = 0 }
        atRest = room
        measured = screen()?.frame
        tell(room)
    }

    private func tell(_ room: CGFloat) {
        last = room
        onChange(room)
    }

    // MARK: Making room

    /// From macOS 27 on there is a « beside the icons when some are hidden. Before, they were just gone.
    private static let hasButton = ProcessInfo.processInfo.isOperatingSystemAtLeast(.init(majorVersion: 27, minorVersion: 0, patchVersion: 0))

    /// Only a notch makes macOS hide icons. Beside a loose pill they just move over to the other side of it.
    private func button(_ need: IconNeed) -> CGFloat { Self.hasButton && need.left < 0 ? SpacerSearch.button : 0 }

    /// All icons may be back in their own place.
    private func fitsAtRest(_ need: IconNeed) -> Bool { (atRest ?? 0) >= need.right }

    private func isEnough(_ need: IconNeed) -> Bool {
        last + (need.coversButton && spacer.position != nil ? button(need) : 0) >= need.right
    }

    private func makeRoom(_ need: IconNeed, on screen: NSScreen) async {
        let half = screen.frame.width / 2, far = half + need.left, button = button(need)
        let target = half - need.right + (need.coversButton ? button : 0)
        var start = known[target] ?? SpacerSearch.start(target: target, offset: Self.hasButton ? button + 90 : 20)
        if let position = spacer.position {
            if isEnough(need) {
                // Less will do. Only if that brings an icon back, which needs some room, and not for an open island,
                // which closes again soon.
                guard start > position, !need.coversButton, last - need.right > 24 else { return }
                tell(min(last, need.right))
            } else {
                start = min(start, position)
            }
        }
        var search = SpacerSearch(target: target, decent: need.left < 0 ? far - 46 : 0, start: start)
        var reach: CGFloat
        repeat {
            if spacer.position != search.position { spacer.place(at: search.position, width: far - target + button + 60) }
            guard let found = await settled(far: far, button: button, on: screen) else {
                // Other icons moved at the same time. That passes, so it is worth another try.
                await release()
                failures += 1
                if failures < 3 { update(after: 2) } else { hopeless = need }
                return
            }
            reach = found
        } while search.moves(after: reach)
        // Nothing gained, for example because all that is left are icons of macOS itself.
        if reach > target, half - reach <= atRest ?? 0 {
            await release()
            return hopeless = need
        }
        failures = 0
        known[target] = search.position
        tell(half - reach)
    }

    private func release() async {
        // First the island, then the icons.
        tell(min(last, atRest ?? last))
        stale = true
        spacer.remove()
        await lookAgain()
    }

    /// How far the icons come now, « included.
    private func settled(far: CGFloat, button: CGFloat, on screen: NSScreen) async -> CGFloat? {
        guard await spacer.settle(), var end = spacer.end else { return nil }
        if end.distance + spacer.width < far {
            // Too narrow to fill what is left, so there would be icons on the other side of it.
            spacer.widen(to: far - end.distance + 8)
            guard await spacer.settle(), let wider = spacer.end else { return nil }
            end = wider
        }
        return reach(end, button: button, on: screen)
    }

    /// The row of icons is equally wide on every screen, but beside a notch some are hidden, and then there is a «.
    private func reach(_ end: IconSpacer.End, button: CGFloat, on screen: NSScreen) -> CGFloat {
        end.distance + (end.screen != screen && end.isVisible ? button : 0)
    }

    private func spacerMoved() {
        guard !busy, let asked, let screen = screen(), let end = spacer.end else { return }
        let room = screen.frame.width / 2 - reach(end, button: button(asked), on: screen)
        guard room != last else { return }
        // At once, because an icon may be coming closer.
        tell(room)
        if !isEnough(asked) { update(after: 0.3) }
    }

    // MARK: Looking

    private func look() async -> CGFloat? {
        guard let screen = screen() else { return nil }
        // A hidden menu bar slides back in, icons and all, as soon as the pointer comes near. Keep what was measured.
        guard Self.menuBarIsVisible(on: screen) else { return nil }
        let item = NSStatusBar.system.statusItem(withLength: 0)
        defer { NSStatusBar.system.removeStatusItem(item) }
        var before: CGFloat?
        for _ in 0..<40 {
            await IconSpacer.moment()
            guard let end = IconSpacer.end(of: item)?.distance else { continue }
            guard end == before else { before = end; continue }
            // The row of icons is equally wide on every screen, and starts at the right.
            guard Self.hasButton, screen.auxiliaryTopRightArea != nil, await isLeftOut(item) else { return max(0, screen.frame.width / 2 - end) }
            // Too full for one more, so macOS hid ours, maybe with a real icon to make place for its «. Then this
            // is not where the icons end without ours. They never come closer to the notch than this.
            return max(0, min(screen.frame.width / 2 - end, notch(of: screen) + Self.closest))
        }
        return nil
    }

    /// What `IslandModel.firstIcon` begins with as well.
    private static let careful: CGFloat = 140
    /// Measured on macOS 27.3: an icon that would come closer to the notch than this is hidden.
    private static let closest: CGFloat = 28

    /// Becoming visible takes macOS a moment longer than getting a place.
    private func isLeftOut(_ item: NSStatusItem) async -> Bool {
        for _ in 0..<8 {
            if IconSpacer.end(of: item)?.isVisible == true { return false }
            await IconSpacer.moment()
        }
        return true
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
