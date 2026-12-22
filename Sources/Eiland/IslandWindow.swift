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

    /// Only the notepad needs the keyboard. The app the user works in stays in front all the while.
    var takesKeyboard = false
    override var canBecomeKey: Bool { takesKeyboard }
    override var canBecomeMain: Bool { false }
    // Otherwise macOS pushes the window down, below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Invisible. Takes the keyboard over from the island and then disappears, which hands it back to the app
/// in front. Hiding the island itself for that would make it flicker.
private final class RelayPanel: NSPanel {
    init() {
        super.init(contentRect: CGRect(x: 0, y: 0, width: 1, height: 1),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        alphaValue = 0
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
    }
    override var canBecomeKey: Bool { true }
}

final class IslandHostingView: NSHostingView<IslandView> {
    var makeMenu: () -> NSMenu? = { nil }
    var onDrag: (CGPoint) -> Bool = { _ in false }
    var onDragEnd: () -> Void = {}
    var onDrop: (NSPasteboard) -> Bool = { _ in false }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        // A note that is dragged out must not land back on the notepad.
        guard sender.draggingSource == nil, let window,
              onDrag(window.convertPoint(toScreen: sender.draggingLocation)) else { return [] }
        return sender.draggingSourceOperationMask.contains(.copy) ? .copy : .generic
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { onDragEnd() }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool { onDrop(sender.draggingPasteboard) }
    override func concludeDragOperation(_ sender: NSDraggingInfo?) { onDragEnd() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// For a right click, a two-finger click and Control-click alike.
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
    private var dragCount = NSPasteboard(name: .drag).changeCount
    private(set) lazy var hotKey = HotKey { [weak self] in self?.model.toggleNotes() }
    private var shortcutTaken = false
    private let relay = RelayPanel()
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
        view.registerForDraggedTypes(NotesStore.types)
        view.onDrag = { [weak self] in self?.dragged(to: $0) ?? false }
        view.onDragEnd = { [weak self] in self?.model.setDrag(nearby: false) }
        view.onDrop = { [weak self] in self?.dropped($0) ?? false }
        panel.contentView = view
        menuBarRoom.screen = { Self.screen }
        menuBarRoom.isNeeded = { [weak model] in model.map { $0.presentation != .idle || $0.showsPrivacyDot } ?? false }
        menuBarRoom.onChange = { [weak model] in if model?.firstIcon != $0 { model?.firstIcon = $0 } }
        menuBarRoom.need = { [weak model] in model?.iconNeed }
        menuRetreat.onChange = { [weak model] in model?.retreated = $0 }
        place()
        panel.orderFrontRegardless()
        NotificationCenter.default.addObserver(self, selector: #selector(place),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        watchPointer()
        watchKeyboard()
        model.mouseIsDown = { [weak self] in self?.mouseIsDown() ?? false }
        model.onPreferences = { [weak self] in self?.updateShortcut() }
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

    // MARK: Keyboard

    private func watchKeyboard() {
        model.onKeyboard = { [weak self] in self?.setKeyboard($0) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handles(event) == true } ? nil : event
        }) { monitors.append(monitor) }
        NotificationCenter.default.addObserver(self, selector: #selector(lostKeyboard),
                                               name: NSWindow.didResignKeyNotification, object: panel)
    }

    private func setKeyboard(_ on: Bool) {
        guard on != panel.takesKeyboard else { return }
        panel.takesKeyboard = on
        if on {
            panel.makeKey()
        } else if panel.isKeyWindow {
            relay.makeKeyAndOrderFront(nil)
            relay.orderOut(nil)
        }
    }

    /// The user went to another app with the keyboard.
    @objc private func lostKeyboard() {
        if panel.takesKeyboard, !model.menuOpen, !ignoresOthers { model.collapse() }
    }

    private func handles(_ event: NSEvent) -> Bool {
        guard panel.isKeyWindow else { return false }
        // Escape and Return first belong to an input method that is still composing.
        if let editor = panel.firstResponder as? NSTextView, editor.hasMarkedText() { return false }
        if event.keyCode == 53 { model.escape(); return true }
        guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
              event.charactersIgnoringModifiers == "v" else { return false }
        // Text goes into the field as usual; pictures and files become a note right away.
        let content = NotesStore.read(.general)
        let isText = content.allSatisfy { if case .text = $0 { true } else if case .link = $0 { true } else { false } }
        return isText ? false : model.addNotes(content)
    }

    func updateShortcut() {
        if model.preferences.shortcut, model.preferences.isOn(.notes) {
            shortcutTaken = !hotKey.enable()
        } else {
            hotKey.disable()
            shortcutTaken = false
        }
    }

    // MARK: Dragging

    /// Looks only at whether something is being dragged, never at what, until it is dropped here.
    private func trackDrag() {
        guard NSPasteboard(name: .drag).changeCount != dragCount else { return }
        let point = islandPoint
        // Opens on approach and closes a little further away, so it does not flutter at the border.
        let reach = model.dragNearby ? CGSize(width: 300, height: 190) : CGSize(width: 210, height: 90)
        let near = abs(point.x) < reach.width && point.y < reach.height && point.y > -10
        guard near || model.dragNearby else { return }
        model.setDrag(nearby: near, onIsland: near && model.geometry.contains(point))
        trackPointer()
    }

    private func dragged(to screenPoint: CGPoint) -> Bool {
        let point = CGPoint(x: screenPoint.x - panel.frame.midX, y: panel.frame.maxY - screenPoint.y)
        let inside = model.geometry.contains(point)
        model.setDrag(nearby: true, onIsland: inside)
        return inside && model.dragNearby
    }

    func dropped(_ pasteboard: NSPasteboard) -> Bool {
        model.setDrag(nearby: false)
        let content = NotesStore.read(pasteboard)
        if !content.isEmpty { return model.addNotes(content) }
        return model.notes.receivePromises(pasteboard) { [model] in model.confirm($0) }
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
            model.metrics = NotchMetrics(width: 74, height: min(bar - 4, 26), floating: true, topInset: 3, barHeight: bar)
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
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: moves, handler: { [weak self] event in
            let dragging = event.type == .leftMouseDragged
            MainActor.assumeIsolated { if dragging, self?.ignoresOthers == false { self?.trackDrag() } else { self?.trackPointer() } }
        }) { monitors.append(monitor) }
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.ignoresOthers else { return }
                self.dragCount = NSPasteboard(name: .drag).changeCount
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
        let takesEvents = inside || model.dragNearby
        if panel.ignoresMouseEvents == takesEvents { panel.ignoresMouseEvents = !takesEvents }
        model.setHovering(inside)
        menuRetreat.pointerMoved()
        if takesEvents, pointerTimer == nil {
            // Over our own window the global monitor stays silent, so look for ourselves until the pointer leaves.
            let timer = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.pointerTick() }
            }
            RunLoop.main.add(timer, forMode: .common)
            pointerTimer = timer
        }
    }

    private func pointerTick() {
        if !mouseIsDown() {
            model.releaseStalePress()
            // Let go outside the island, or cancelled with Escape.
            if model.dragNearby { model.setDrag(nearby: false) }
        }
        trackPointer()
        if !model.hovering, !model.dragNearby {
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
        if g.contains(point) { model.openedFrom = nil; return true }
        // Just opened by pressing beside the notch: give the pointer time to come down to the island.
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
        if model.preferences.isOn(.notes) {
            let item = ActionItem(tr("Notepad", "Kladblok")) { [model] in model.expand(.notes) }
            if model.preferences.shortcut, !shortcutTaken {
                item.keyEquivalent = "k"
                item.keyEquivalentModifierMask = [.control, .option]
            }
            menu.addItem(item)
        }
        menu.addItem(submenu(tr("New Timer", "Nieuwe timer"), timers))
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
        if model.preferences.isOn(.notes) {
            let title = shortcutTaken
                ? tr("Shortcut \(HotKey.label) (used by another app)", "Sneltoets \(HotKey.label) (bezet door een andere app)")
                : tr("Shortcut \(HotKey.label) for Notepad", "Sneltoets \(HotKey.label) voor kladblok")
            menu.addItem(ActionItem(title, on: model.preferences.shortcut && !shortcutTaken) { [weak self, model] in
                model.preferences.shortcut.toggle()
                self?.updateShortcut()
            })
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
