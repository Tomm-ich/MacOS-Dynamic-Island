import AppKit
import EilandCore
import ServiceManagement
import SwiftUI

/// A transparent window over the menu bar. It only takes clicks while the pointer is on the island.
final class IslandPanel: NSPanel {
    static let size = CGSize(width: 860, height: 400)

    init() {
        super.init(contentRect: CGRect(origin: .zero, size: Self.size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        acceptsMouseMovedEvents = true
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
        animationBehavior = .none
        title = "Eiland"
    }

    // The keyboard stays with the app the user works in.
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    // Otherwise macOS pushes the window down, below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    /// A right click, a two-finger click and Control-click open the menu. The window does this itself, because in an app
    /// built with the SDK of macOS 26, as GitHub does, the SwiftUI view keeps a right click and never asks for the menu.
    override func sendEvent(_ event: NSEvent) {
        let asksForMenu = event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
        guard asksForMenu, let view = contentView, let menu = view.menu(for: event) else { return super.sendEvent(event) }
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }
}

final class IslandHostingView: NSHostingView<IslandView> {
    var makeMenu: () -> NSMenu? = { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func menu(for event: NSEvent) -> NSMenu? { makeMenu() }
}

@MainActor
final class IslandController: NSObject, NSMenuDelegate {
    private let model: IslandModel
    let panel = IslandPanel()
    /// Replaceable, so the self test can point without moving the real mouse.
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }
    /// Someone may be using the Mac while the self test runs; their clicks must not decide its outcome.
    var ignoresOthers = false
    var mouseIsDown: () -> Bool = { NSEvent.pressedMouseButtons != 0 }
    private var monitors: [Any] = []
    private var pointerTimer: Timer?
    private(set) weak var openMenu: NSMenu?
    private let menuBarRoom = MenuBarRoom()
    private(set) lazy var menuRetreat = MenuRetreat { [weak self] in self?.placeInMenuBar ?? .elsewhere }
    private var swipe = (dx: CGFloat(0), dy: CGFloat(0), done: false)
    private var swipedCircle: String?

    init(model: IslandModel) {
        self.model = model
        super.init()
        let view = IslandHostingView(rootView: IslandView(model: model) { [weak self] in self?.showMenu() })
        view.sizingOptions = []
        view.makeMenu = { [weak self] in self?.menu() }
        panel.contentView = view
        menuBarRoom.screen = { Self.screen }
        menuBarRoom.isNeeded = { [weak model] in model.map { $0.presentation != .idle || $0.showsPrivacyDot } ?? false }
        menuBarRoom.onChange = { [weak model] in if model?.firstIcon != $0 { model?.firstIcon = $0 } }
        // On a second menu bar the same icons have room enough, and what pushes them aside would be a hole in between.
        menuBarRoom.need = { [weak model] in
            NSScreen.screensHaveSeparateSpaces && NSScreen.screens.count > 1 ? nil : model?.iconNeed
        }
        menuRetreat.onChange = { [weak model] in model?.retreated = $0 }
        place()
        panel.orderFrontRegardless()
        NotificationCenter.default.addObserver(self, selector: #selector(place),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        watchPointer()
        model.mouseIsDown = { [weak self] in self?.mouseIsDown() ?? false }
    }

    /// Not in the self test, which decides for itself how much room there is.
    func watchMenuBar() {
        menuBarRoom.start()
        watchNeed()
    }

    private func watchNeed() {
        withObservationTracking { _ = menuBarRoom.isNeeded(); _ = menuBarRoom.need() } onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.menuBarRoom.needChanged(); self?.watchNeed() } }
        }
    }

    // MARK: Position

    private static var screen: NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 && $0.auxiliaryTopLeftArea != nil } ?? NSScreen.screens.first
    }

    @objc private func place() {
        guard let screen = Self.screen else { return }
        let forced = ProcessInfo.processInfo.environment["EILAND_FLOATING"] != nil
        if !forced, screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            model.metrics = NotchMetrics(width: right.minX - left.maxX, height: screen.safeAreaInsets.top, floating: false,
                                         barHeight: max(screen.safeAreaInsets.top, screen.frame.maxY - screen.visibleFrame.maxY))
        } else {
            let bar = max(24, screen.frame.maxY - screen.visibleFrame.maxY)
            model.metrics = NotchMetrics(width: 100, height: min(bar - 6, 24), floating: true, topInset: 3, barHeight: bar)
        }
        // In full screen the notch sits in a black bar anyway; a loose pill would lie over the film.
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle,
                                    model.metrics.floating ? .fullScreenNone : .fullScreenAuxiliary]
        let size = IslandPanel.size
        panel.setFrame(CGRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                              width: size.width, height: size.height), display: true)
        menuBarRoom.measure(after: 1)
    }

    // MARK: Pointer

    private func watchPointer() {
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.trackPointer() }
        }) { monitors.append(monitor) }
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.ignoresOthers else { return }
                if self.model.page != nil, !self.model.menuOpen { self.model.collapse() }
                self.menuRetreat.mouseDown()
            }
        }) { monitors.append(monitor) }
        // Over our own window, so that it lets go of the pointer the moment it leaves the island.
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.trackPointer() }
            return event
        }) { monitors.append(monitor) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.scrolled(event) }
            return event
        }) { monitors.append(monitor) }
    }

    func trackPointer() {
        let inside = pointerIsOnIsland
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }
        model.setHovering(inside, on: inside ? model.bubble(at: islandPoint) : nil)
        menuRetreat.pointerMoved()
        if inside, pointerTimer == nil {
            // Over our own window the global monitor stays silent, so look for ourselves until the pointer leaves.
            let timer = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.pointerTick() }
            }
            RunLoop.main.add(timer, forMode: .common)
            pointerTimer = timer
        }
    }

    private func pointerTick() {
        if !mouseIsDown() { model.releaseStalePress() }
        trackPointer()
        if !model.hovering {
            model.openedFrom = nil
            pointerTimer?.invalidate()
            pointerTimer = nil
        }
    }

    /// The pointer, with x from the middle of the notch and y down from the top edge.
    private var islandPoint: CGPoint {
        let mouse = pointer()
        return CGPoint(x: mouse.x - panel.frame.midX, y: panel.frame.maxY - mouse.y)
    }

    private var pointerIsOnIsland: Bool {
        let point = islandPoint, m = model.metrics, g = model.geometry
        if g.contains(point) {
            (model.openedFrom, model.leftBehind) = (nil, nil)
            return true
        }
        // On a button of the page before this one: stay open until the pointer moves away.
        if model.page != nil, let before = model.leftBehind {
            if before.contains(point) { return true }
            model.leftBehind = nil
        }
        // Just opened by pressing a circle beside the island: give the pointer time to come to the open island.
        if model.page != nil, let from = model.openedFrom, from.contains(point.x), (-2...m.barHeight).contains(point.y) { return true }
        return model.bubble(at: point) != nil
    }

    /// Where the pointer is, as far as it matters to a closed island that shows something.
    private var placeInMenuBar: Retreat.Place {
        guard model.stack.primary != nil, model.page == nil, model.alert == nil, !model.menuOpen else { return .elsewhere }
        let point = islandPoint
        guard (-2...model.metrics.barHeight).contains(point.y), abs(point.x) <= (Self.screen?.frame.width ?? 0) / 2 else { return .elsewhere }
        if pointerIsOnIsland { return .island }
        let left = model.bubbles.indices.map { model.bubbleRect($0).minX }.reduce(model.geometry.minX, min)
        return .menuBar(near: (left - Retreat.reach...left).contains(point.x), x: point.x)
    }

    private func scrolled(_ event: NSEvent) {
        guard event.window === panel, event.hasPreciseScrollingDeltas, event.momentumPhase.isEmpty else { return }
        followSwipe(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY,
                    began: event.phase == .began || event.phase == .mayBegin,
                    natural: event.isDirectionInvertedFromDevice)
    }

    func followSwipe(dx: CGFloat, dy: CGFloat, began: Bool, natural: Bool) {
        if began {
            swipe = (0, 0, false)
            // What the fingers started on, even when it moves away underneath the pointer.
            swipedCircle = model.bubble(at: islandPoint)
        }
        guard !swipe.done else { return }
        // Follow the fingers, whatever the scroll direction setting is.
        swipe.dx += natural ? dx : -dx
        swipe.dy += natural ? dy : -dy
        guard max(abs(swipe.dx), abs(swipe.dy)) > 28 else { return }
        // One action per swipe, however far the fingers travel.
        swipe.done = true
        if abs(swipe.dx) > abs(swipe.dy) {
            model.swipe(swipe.dx > 0 ? .right : .left, on: swipedCircle)
        } else {
            model.swipe(swipe.dy > 0 ? .down : .up, on: swipedCircle)
        }
    }

    // MARK: Menu

    private func showMenu() {
        guard let view = panel.contentView else { return }
        let point = view.convert(panel.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        menu().popUp(positioning: nil, at: point, in: view)
    }

    func menu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false

        let timers = NSMenu()
        for minutes in [1, 3, 5, 10, 15, 25, 45, 60] {
            timers.addItem(ActionItem(tr("\(minutes) Minute\(minutes == 1 ? "" : "s")", "\(minutes) \(minutes == 1 ? "minuut" : "minuten")")) { [model] in
                model.timer.start(Double(minutes) * 60)
            })
        }
        menu.addItem(submenu(tr("New Timer", "Nieuwe timer"), timers))
        if model.timer.isActive {
            menu.addItem(ActionItem(tr("Add a Minute to the Timer", "Minuut bij de timer")) { [model] in model.timer.addMinute() })
        }
        // For whoever has a mouse, and so cannot swipe.
        if let id = pointedActivity {
            let name = model.name(of: id)
            menu.addItem(ActionItem(tr("Hide “\(name.prefix(30))”", "Verberg “\(name.prefix(30))”")) { [model] in model.hide(id) })
        }
        if !model.stack.hidden.isEmpty {
            menu.addItem(ActionItem(tr("Bring Back Hidden Activity", "Verborgen activiteit terughalen")) { [model] in model.restoreHidden() })
        }
        if !model.schedule.commands.isEmpty {
            let plans = NSMenu()
            for command in model.schedule.commands {
                guard let id = command.id, let at = command.at else { continue }
                let when = Date(timeIntervalSince1970: at).formatted(.dateTime.weekday().day().month().hour().minute())
                plans.addItem(ActionItem("\((command.title ?? id).prefix(30)) (\(when))") { [model] in model.callOff(id) })
            }
            menu.addItem(submenu(tr("Call Off a Planned Activity", "Geplande activiteit afzeggen"), plans))
        }
        menu.addItem(.separator())

        let modes = NSMenu()
        for mode in ExpandMode.allCases {
            modes.addItem(ActionItem(mode.title, on: model.preferences.expandMode == mode) { [model] in
                model.preferences.expandMode = mode
            })
        }
        menu.addItem(submenu(tr("Expand By", "Openklappen"), modes))
        let features = NSMenu()
        for feature in Feature.allCases {
            features.addItem(ActionItem(feature.title, on: model.preferences.isOn(feature)) { [model] in
                model.toggle(feature)
            })
        }
        menu.addItem(submenu("Live Activities", features))
        let twice = Duplicate.allCases.filter { $0.exists(on: model.duplicates.system) }
        if !twice.isEmpty {
            let only = NSMenu()
            for duplicate in twice {
                // A check mark says that macOS no longer shows it.
                guard duplicate != .levels else {
                    only.addItem(ActionItem(duplicate.name, on: model.preferences.takesLevels) { [model] in model.setLevels(!model.preferences.takesLevels) })
                    continue
                }
                only.addItem(ActionItem(duplicate.name + "…", on: model.duplicates.isShown(duplicate) == false) { [model] in model.expand(.duplicate(duplicate)) })
            }
            menu.addItem(submenu(tr("Only in the Island", "Alleen in het eiland"), only))
        }
        menu.addItem(ActionItem(tr("Icons Make Room", "Icoontjes maken ruimte"), on: model.preferences.makesRoom) { [model] in
            model.preferences.makesRoom.toggle()
        })
        menu.addItem(ActionItem(tr("Open at Login", "Start bij inloggen"), on: SMAppService.mainApp.status == .enabled) { Self.toggleLogin() })
        menu.addItem(ActionItem(tr("Show Demo", "Demo tonen")) { [model] in model.collapse(); model.demo() })
        menu.addItem(.separator())
        menu.addItem(ActionItem(tr("Quit Eiland", "Stop Eiland")) { NSApp.terminate(nil) })

        return menu
    }

    /// The activity under the pointer, or the one whose page is open.
    private var pointedActivity: String? {
        if case .activity(let id) = model.page { return model.stack.visible.contains(id) ? id : nil }
        guard case .compact(let id) = model.presentation else { return nil }
        return model.bubble(at: islandPoint) ?? id
    }

    private func submenu(_ title: String, _ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    private static func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
                if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    func menuWillOpen(_ menu: NSMenu) { model.menuOpen = true; openMenu = menu }
    func menuDidClose(_ menu: NSMenu) { model.menuOpen = false }
}

private final class ActionItem: NSMenuItem {
    private let run: @MainActor () -> Void

    init(_ title: String, on: Bool = false, run: @escaping @MainActor () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
        state = on ? .on : .off
    }
    @available(*, unavailable) required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { MainActor.assumeIsolated { run() } }
}
