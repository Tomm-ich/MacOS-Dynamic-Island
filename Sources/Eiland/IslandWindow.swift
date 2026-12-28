import AppKit
import EilandCore
import ServiceManagement
import SwiftUI

/// A transparent window over the menu bar. It only takes clicks while the pointer is on the island.
final class IslandPanel: NSPanel {
    static let size = CGSize(width: 860, height: 400)
    var onPress: () -> Void = {}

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
        guard asksForMenu, let view = contentView, let menu = view.menu(for: event) else {
            if event.type == .leftMouseDown { onPress() }
            return super.sendEvent(event)
        }
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }
}

final class IslandHostingView: NSHostingView<IslandView> {
    var makeMenu: () -> NSMenu? = { nil }

    /// Files that are dragged here from another app.
    var drag: FileDrag?
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingSource == nil, drag?.isOver(sender) == true else { return [] }
        return sender.draggingSourceOperationMask.contains(.copy) ? .copy : .generic
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { drag?.left() }
    override func draggingEnded(_ sender: NSDraggingInfo) { drag?.left() }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool { drag?.drop() ?? false }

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
    private var lastHouse: IslandGeometry?
    private(set) weak var openMenu: NSMenu?
    /// The screens there are. Made up in the self test.
    var displays: () -> [Display] = { NSScreen.screens.map(\.display) }
    /// The one the island stands on.
    private(set) var display: Display?
    private var settling: Task<Void, Never>?
    let film = FilmWatch()
    /// Whether the window is in the space in front. In the self test it always is, whatever fills the screen of the user.
    var isInFront: () -> Bool = { true }
    /// Whether an app in full screen is in front. The self test says no.
    var filmInFront: () async -> Bool = { false }
    private let menuBarRoom = MenuBarRoom()
    private(set) lazy var menuRetreat = MenuRetreat { [weak self] in self?.placeInMenuBar ?? .elsewhere }
    private(set) lazy var fileDrag = FileDrag(model: model, panel: panel) { [weak self] in self?.islandPoint ?? .zero }
    private var swipe = (dx: CGFloat(0), dy: CGFloat(0), done: false)
    private var swipedCircle: String?

    init(model: IslandModel) {
        self.model = model
        super.init()
        isInFront = { [panel] in panel.isOnActiveSpace }
        filmInFront = { [weak self] in await self?.isOverFilm() ?? false }
        let view = IslandHostingView(rootView: IslandView(model: model) { [weak self] in self?.showMenu() })
        view.sizingOptions = []
        // A second click halfway a drag asks for nothing.
        view.makeMenu = { [weak self] in self?.model.slide.isDragging == true || self?.model.house.sliding != nil ? nil : self?.menu() }
        // From the run loop: a question inside a task would keep everything else waiting, also what looks for Home Assistant.
        model.house.askAddress = { [weak self] in RunLoop.main.perform { MainActor.assumeIsolated { self?.askAddress() } } }
        view.registerForDraggedTypes([.fileURL])
        view.drag = fileDrag
        fileDrag.isDown = { [weak self] in self?.mouseIsDown() ?? false }
        fileDrag.onEnd = { [weak self] in self?.trackPointer() }
        panel.contentView = view
        menuBarRoom.screen = { [weak self] in self?.screen }
        menuBarRoom.isNeeded = { [weak model] in model.map { $0.presentation != .idle || $0.showsPrivacyDot } ?? false }
        menuBarRoom.onChange = { [weak model] in if model?.firstIcon != $0 { model?.firstIcon = $0 } }
        // On a second menu bar the same icons have room enough, and what pushes them aside would be a hole in between.
        menuBarRoom.need = { [weak model] in
            // Always asked for, or a change would go unnoticed once the second screen is gone.
            let need = model?.iconNeed
            return NSScreen.screensHaveSeparateSpaces && NSScreen.screens.count > 1 ? nil : need
        }
        menuRetreat.onChange = { [weak model] in model?.retreated = $0 }
        film.display = { [weak self] in self.flatMap { $0.staysOutOfFilms ? $0.display : nil } }
        film.onChange = { [weak self] in self?.show() }
        panel.onPress = { [weak self] in self?.pressed() }
        place()
        panel.orderFrontRegardless()
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        // After a night's sleep macOS does not always say that the screens are back in their place. Nor does it when
        // someone else used this Mac in the meantime.
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(screensChanged), name: name, object: nil)
        }
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(viewChanged), name: name, object: nil)
        }
        watchPointer()
        watchUrgency()
        model.mouseIsDown = { [weak self] in self?.mouseIsDown() ?? false }
        model.setup.isCovered = { [weak self] in
            guard let self, self.panel.isVisible else { return true }
            return NSApp.currentSystemPresentationOptions.contains(.fullScreen) || self.film.covers(self.display)
        }
        model.pointerIsNear = { [weak self] in self.map { abs($0.islandPoint.x) < 240 && (-2...120).contains($0.islandPoint.y) } ?? false }
        model.levelMotion.screen = { [weak self] in self?.screen ?? NSScreen.main }
    }

    /// Not in the self test, which decides for itself how much room there is.
    func watchMenuBar() {
        film.start()
        menuBarRoom.start()
        watchNeed()
    }

    private func watchNeed() {
        withObservationTracking { _ = menuBarRoom.isNeeded(); _ = menuBarRoom.need() } onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.menuBarRoom.needChanged(); self?.watchNeed() } }
        }
    }

    // MARK: Position

    private var screen: NSScreen? {
        ScreenChoice.pick(from: displays(), chosen: model.preferences.screen).flatMap { chosen in NSScreen.screens.first { $0.id == chosen.id } }
    }

    /// - Parameter again: only to be sure. The menu bar icons are left alone when all is as it was.
    func place(again: Bool = false) {
        // For a moment there may be no screen at all. Then it stays as it is, and macOS tells when there is one.
        guard let new = ScreenChoice.pick(from: displays(), chosen: model.preferences.screen) else { return }
        let metrics = new.metrics(floating: ProcessInfo.processInfo.environment["EILAND_FLOATING"] != nil)
        let frame = new.place(for: IslandPanel.size), changed = new != display || panel.frame != frame
        display = new
        if model.metrics != metrics { model.metrics = metrics }
        // Here it may have to make way for a film, and where it was it did not, or the other way round.
        film.look()
        followFullScreen()
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        guard changed || !again else { return }
        // A second menu bar decides whether icons can make room at all.
        menuBarRoom.needChanged()
        menuBarRoom.measure(after: 1)
    }

    /// Screens came, went or woke up. macOS tells before everything is in its place: an external screen takes a moment, its
    /// menu bar comes after that, and windows of a screen that is gone are pushed around. So this looks a few times more.
    @objc func screensChanged() {
        place()
        settling?.cancel()
        settling = Task { [weak self] in
            for pause in [0.6, 1.4, 1] {
                try? await Task.sleep(for: .seconds(pause))
                guard !Task.isCancelled else { return }
                // By the last time the icons are back in the menu bar too.
                self?.place(again: pause != 1)
                self?.show()
            }
        }
    }

    /// Another space or another app. macOS once in a while forgets a window that belongs in every space.
    @objc func viewChanged() {
        film.look()
        if isAway || !isInFront() { show() } else if mayLinger { followFullScreen(again: true) }
    }

    /// Puts the window in front, or away while a film without a space of its own lies over the screen.
    private func show() {
        guard staysOutOfFilms, !model.isUrgent else { return comeAlong() }
        if film.isThere { return panel.orderOut(nil) }
        if isAway { return comeBack() }
        // From a space in full screen macOS itself keeps it away. Asking for it there would put it over the film after all.
        if !NSApp.currentSystemPresentationOptions.contains(.fullScreen) { panel.orderFrontRegardless() }
    }

    /// Except when it is urgent.
    private var staysOutOfFilms: Bool { model.metrics.floating || model.preferences.hidesInFullScreen }

    /// In full screen the notch sits in a black bar anyway, unless someone wants nothing at all there. A loose pill would
    /// lie over the film, so it always stays away. Except for a timer that rings: that needs a button to stop it.
    /// - Parameter again: also when the rules are as they were.
    private func followFullScreen(again: Bool = false) {
        if model.isUrgent || !staysOutOfFilms {
            if panel.collectionBehavior != Self.everywhere || (film.isThere && !panel.isVisible) { comeAlong() }
        } else {
            if film.isThere, panel.isVisible { show() }
            if again || panel.collectionBehavior != Self.notOverFilms { stayBehind() }
        }
    }

    private static let everywhere: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
    private static let notOverFilms: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
    /// It once came into a space in full screen by the back door. macOS does not always forget that.
    private var mayLinger = false
    /// Taken out of such a space again, until there is another one in front.
    private var isAway = false
    private var moving: Task<Void, Never>?
    /// So long it takes before macOS knows where a window is. That was 5 to 20 milliseconds.
    private static let settled = Duration.milliseconds(50)

    /// Also into the space of an app in full screen. A window that had to stay out of there before is not let in when that
    /// changes, however often it asks. Only one that moves to the space in front is, and from there it may go everywhere.
    func comeAlong() {
        moving?.cancel()
        isAway = false
        panel.collectionBehavior = Self.everywhere
        panel.orderFrontRegardless()
        moving = Task { [weak self] in
            try? await Task.sleep(for: Self.settled)
            guard !Task.isCancelled, let self, !self.isInFront() else { return }
            self.mayLinger = true
            self.panel.collectionBehavior = [.moveToActiveSpace, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            self.panel.orderFrontRegardless()
            try? await Task.sleep(for: Self.settled)
            guard !Task.isCancelled else { return }
            self.panel.collectionBehavior = Self.everywhere
            self.panel.orderFrontRegardless()
        }
    }

    /// Out of there again. What came in that way has to be taken away first, or it stays over the film. Anywhere else that
    /// would only be a flicker, so this looks first.
    func stayBehind() {
        moving?.cancel()
        guard mayLinger else {
            panel.collectionBehavior = Self.notOverFilms
            if panel.isVisible { panel.orderFrontRegardless() }
            return
        }
        moving = Task { [weak self] in
            guard let self else { return }
            let isOver = await self.filmInFront()
            // In the meantime there may be something urgent again.
            guard !Task.isCancelled, self.staysOutOfFilms, !self.model.isUrgent else { return }
            if isOver {
                self.isAway = true
                self.panel.orderOut(nil)
            }
            guard self.panel.collectionBehavior != Self.notOverFilms else { return }
            self.panel.collectionBehavior = Self.notOverFilms
            if self.panel.isVisible { self.panel.orderFrontRegardless() }
        }
    }

    /// As soon as there is no film in front any more.
    private func comeBack() {
        moving?.cancel()
        moving = Task { [weak self] in
            guard let self, await !self.filmInFront(), !Task.isCancelled else { return }
            self.isAway = false
            self.show()
        }
    }

    /// Whether the space in front belongs to an app in full screen. A game does not always say so, but a new window that
    /// has to stay out of there knows.
    func isOverFilm() async -> Bool {
        let probe = NSPanel(contentRect: CGRect(x: panel.frame.midX, y: panel.frame.maxY - 1, width: 1, height: 1), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        probe.isReleasedWhenClosed = false
        probe.hidesOnDeactivate = false
        probe.ignoresMouseEvents = true
        probe.backgroundColor = .clear
        probe.collectionBehavior = Self.notOverFilms
        probe.orderFrontRegardless()
        defer { probe.orderOut(nil) }
        // On a busy Mac macOS takes its time to say so. Until then the window seems to be in front.
        for _ in 0..<8 {
            try? await Task.sleep(for: Self.settled)
            if !probe.isOnActiveSpace { return true }
        }
        return false
    }

    private func watchUrgency() {
        withObservationTracking { _ = model.isUrgent; _ = model.preferences.hidesInFullScreen } onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.film.look(); self?.followFullScreen(); self?.watchUrgency() } }
        }
    }

    // MARK: Pointer

    private func watchPointer() {
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.trackPointer() }
        }) { monitors.append(monitor) }
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.ignoresOthers else { return }
                self.fileDrag.pressed()
                if self.model.page != nil, !self.model.menuOpen { self.model.clickedBeside() }
                self.menuRetreat.mouseDown()
            }
        }) { monitors.append(monitor) }
        // Something is being dragged, which may be files.
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged, handler: { [weak self] _ in
            MainActor.assumeIsolated { if self?.ignoresOthers == false { self?.fileDrag.moved() } }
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
        // The window is open for files now, and a drag is not a pointer that rests on the island.
        if fileDrag.isNear { return }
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
        model.slide.watch(mouseIsDown: mouseIsDown())
        model.house.watch(mouseIsDown: mouseIsDown())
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

    /// Someone presses while the pointer counts as on the island. Where a button or a circle was before the island got
    /// another shape, there is nothing now, so that is a click beside it.
    private func pressed() {
        guard model.page != nil, model.takesClicks, !model.menuOpen, !model.geometry.contains(islandPoint) else { return }
        model.clickedBeside()
    }

    private var pointerIsOnIsland: Bool {
        let point = islandPoint, m = model.metrics, g = model.geometry
        if model.isGone || !panel.isVisible { return false }
        // Whoever holds the slider holds the island.
        if model.slide.isDragging || model.house.sliding != nil { return true }
        // From the tiles to one accessory the page of the house gets lower, underneath the pointer that chose it.
        if model.page == .house, let last = lastHouse, last != g, last.contains(point) { model.leftBehind = last }
        lastHouse = model.page == .house ? g : nil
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
        guard model.stack.primary != nil || model.metrics.floating, model.page == nil, model.alert == nil, !model.menuOpen else { return .elsewhere }
        let point = islandPoint
        guard (-2...model.metrics.barHeight).contains(point.y), abs(point.x) <= (display?.frame.width ?? 0) / 2 else { return .elsewhere }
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
        if model.slide.isDragging || model.house.sliding != nil { swipe.done = true; return }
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
        // On the page of the house the same two fingers scroll.
        if model.page == .house, swipedCircle == nil, HousePage.takes(across: swipe.dx, down: swipe.dy, at: islandPoint.y, model) { return }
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
        tileItems.forEach(menu.addItem)
        menu.autoenablesItems = false

        menu.addItem(submenu(model.timer.isActive ? "Timer" : tr("New Timer", "Nieuwe timer"), timerMenu()))
        menu.addItem(submenu(model.awake.isOn ? model.awake.text : tr("Keep Awake", "Wakker houden"), awakeMenu()))
        favorite.map(menu.addItem)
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
        // Not Apple's official way, so not for everyone, and only of use for what is above it.
        let titles = ActionItem(tr("Titles From Every App", "Titels uit elke app"), on: model.isOn(.titles)) { [model] in
            model.setReadsEveryPlayer(!model.isOn(.titles))
        }
        titles.isEnabled = model.preferences.isOn(.video)
        titles.toolTip = tr("Also shows the title and the picture of a video in your browser. Apple has no official way for this, so it can stop working after an update of macOS.",
                            "Toont ook de titel en het plaatje van een video in je browser. Apple heeft hier geen officiële weg voor, dus na een update van macOS kan het stoppen.")
        features.addItem(.separator())
        features.addItem(titles)
        menu.addItem(submenu("Live Activities", features))
        menu.addItem(ActionItem(tr("Calendar", "Agenda"), on: model.agenda.isOn) { [model] in model.toggleCalendar() })
        menu.addItem(houseItem)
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
        menu.addItem(ActionItem(tr("Show New Songs", "Toon nieuwe nummers"), on: model.preferences.showsNewSongs) { [model] in
            model.preferences.showsNewSongs.toggle()
        })
        menu.addItem(ActionItem(tr("Bars Follow the Sound", "Balkjes volgen het geluid"), on: model.preferences.followsSound) { [model] in
            model.setFollowsSound(!model.preferences.followsSound)
        })
        menu.addItem(ActionItem(tr("Keep It Small", "Klein houden"), on: model.preferences.keepsSmall) { [model] in
            model.preferences.keepsSmall.toggle()
        })
        // Not where it would stay black anyway.
        let access = NSWorkspace.shared, less = access.accessibilityDisplayShouldReduceTransparency, more = access.accessibilityDisplayShouldIncreaseContrast
        if Finish.isClear(model.metrics.floating && Finish.hasGlass, lessTransparency: less, moreContrast: more) {
            let looks = NSMenu()
            for finish in Finish.allCases {
                looks.addItem(ActionItem(finish.title, on: model.preferences.finish == finish) { [model] in model.preferences.finish = finish })
            }
            menu.addItem(submenu(tr("Look", "Uiterlijk"), looks))
        }
        // The loose pill always stays away there.
        if !model.metrics.floating {
            menu.addItem(ActionItem(tr("Hide in Full Screen", "Verberg in volledig scherm"), on: model.preferences.hidesInFullScreen) { [model] in
                model.preferences.hidesInFullScreen.toggle()
            })
        }
        if NSScreen.screens.count > 1 { menu.addItem(submenu(tr("Show On", "Toon op"), screenMenu())) }
        let keys = NSMenu()
        keys.addItem(ActionItem(tr("None", "Geen"), on: model.preferences.shortcut == nil) { [model] in model.setShortcut(nil) })
        for shortcut in Shortcut.allCases {
            keys.addItem(ActionItem(shortcut.title, on: model.preferences.shortcut == shortcut) { [model] in if !model.setShortcut(shortcut) { NSSound.beep() } })
        }
        menu.addItem(submenu(tr("Open With the Keyboard", "Openen met het toetsenbord"), keys))
        menu.addItem(ActionItem(tr("Open at Login", "Start bij inloggen"), on: SMAppService.mainApp.status == .enabled) { Self.toggleLogin() })
        menu.addItem(ActionItem(tr("Set Up…", "Instellen…")) { [model] in model.expand(.setup) })
        menu.addItem(ActionItem(tr("Show Demo", "Demo tonen")) { [model] in model.collapse(); model.demo() })
        menu.addItem(.separator())
        menu.addItem(submenu("Eiland" + (Self.version.map { " " + $0 } ?? ""), aboutMenu()))
        menu.addItem(ActionItem(tr("Quit Eiland", "Stop Eiland")) { NSApp.terminate(nil) })

        return menu
    }

    /// For the song of Apple Music that is in the island. Spotify has no way to do this.
    private var favorite: NSMenuItem? {
        let music = model.music
        guard let song = music.track, song.player == .music,
              model.stack.visible.contains(IslandModel.musicID) || model.page == .activity(IslandModel.musicID) else { return nil }
        let isOne = music.extras.favorite == true
        let item = ActionItem(isOne ? tr("Remove from Favorites", "Verwijder uit favorieten") : tr("Add to Favorites", "Voeg toe aan favorieten")) {
            Task { if !(await music.setFavorite(!isOne, for: song)) { NSSound.beep() } }
        }
        item.isEnabled = !music.controlDenied
        return item
    }

    private func timerMenu() -> NSMenu {
        let menu = NSMenu(), timer = model.timer
        let name = { (minutes: Int) in tr("\(minutes) Minute\(minutes == 1 ? "" : "s")", "\(minutes) \(minutes == 1 ? "minuut" : "minuten")") }
        guard timer.isActive else {
            if let next = timer.upNext, let length = next.length {
                let title = switch next {
                case .focus(let round): tr("Focus, Round \(round)", "Focus, ronde \(round)")
                default: tr("Break, ", "Pauze, ") + name(Int(length / 60))
                }
                menu.addItem(ActionItem(title) { timer.start(length, next) })
            }
            menu.addItem(ActionItem(tr("Focus, With Breaks", "Focus, met pauzes")) { timer.start(TimerKind.focus(round: 1).length ?? 0, .focus(round: 1)) })
            menu.addItem(.separator())
            for minutes in [1, 3, 5, 10, 15, 20, 25, 30, 45, 60, 90] {
                menu.addItem(ActionItem(name(minutes)) { timer.start(Double(minutes) * 60) })
            }
            menu.addItem(.separator())
            menu.addItem(ActionItem(tr("Other…", "Anders…")) { [weak self] in self?.askDuration() })
            return menu
        }
        menu.addItem(ActionItem(timer.isPaused ? tr("Resume", "Ga verder") : tr("Pause", "Pauzeer")) { timer.togglePause() })
        menu.addItem(ActionItem(tr("Stop", "Stop")) { timer.cancel() })
        menu.addItem(.separator())
        for minutes in [1, 5, 10, 15] {
            menu.addItem(ActionItem(tr("Add ", "") + name(minutes) + tr("", " erbij")) { timer.add(Double(minutes) * 60) })
        }
        return menu
    }

    private func awakeMenu() -> NSMenu {
        let menu = NSMenu(), awake = model.awake
        if awake.isOn {
            menu.addItem(ActionItem(tr("Turn Off", "Zet uit")) { awake.stop() })
            menu.addItem(.separator())
        }
        for (title, hours) in [(tr("30 Minutes", "30 minuten"), 0.5), (tr("1 Hour", "1 uur"), 1), (tr("2 Hours", "2 uur"), 2), (tr("5 Hours", "5 uur"), 5)] {
            menu.addItem(ActionItem(title) { if !awake.start(for: hours * 3600) { NSSound.beep() } })
        }
        menu.addItem(ActionItem(tr("Until I Turn It Off", "Tot ik het uitzet")) { if !awake.start(for: nil) { NSSound.beep() } })
        return menu
    }

    /// Only here Eiland needs the keyboard, because someone asked for it. The app they came from gets it back.
    private func askDuration() {
        let last = NSWorkspace.shared.frontmostApplication
        let field = NSTextField(frame: CGRect(x: 0, y: 0, width: 228, height: 24))
        field.placeholderString = "40"
        let alert = NSAlert()
        alert.messageText = tr("How long?", "Hoe lang?")
        alert.informativeText = tr("Minutes, or for example 1:30:00, 90s or 1h15.", "Minuten, of bijvoorbeeld 1:30:00, 90s of 1u15.")
        alert.accessoryView = field
        alert.addButton(withTitle: tr("Start", "Start"))
        alert.addButton(withTitle: tr("Cancel", "Annuleer"))
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        while alert.runModal() == .alertFirstButtonReturn {
            if let seconds = parseDuration(field.stringValue) { model.timer.start(seconds); break }
            NSSound.beep()
            alert.informativeText = tr("“\(field.stringValue)” is not a time. Try 40, 1:30:00, 90s or 1h15.", "“\(field.stringValue)” is geen tijd. Probeer 40, 1:30:00, 90s of 1u15.")
        }
        if let last, last != .current, !last.isTerminated {
            NSApp.yieldActivation(to: last)
            last.activate(from: .current)
        }
    }

    /// Off, it is a single click. On, it holds where the house comes from.
    private var houseItem: NSMenuItem {
        let house = model.house, title = tr("Home", "Woning")
        guard house.isOn else { return ActionItem(title) { [model] in model.toggleHouse() } }
        let menu = NSMenu()
        menu.addItem(ActionItem("Home Assistant…", on: house.kind == .assistant) { house.pickAssistant() })
        for kind in [HouseControl.Kind.shortcuts, .demo] {
            menu.addItem(ActionItem(kind.title, on: house.kind == kind) { [model] in
                house.use(kind)
                model.expandBriefly(.house)
            })
        }
        menu.addItem(.separator())
        if house.kind == .assistant { menu.addItem(ActionItem(tr("Sign Out of Home Assistant", "Log uit bij Home Assistant")) { house.signOut() }) }
        menu.addItem(ActionItem(tr("Turn Off", "Zet uit")) { [model] in model.toggleHouse() })
        let item = submenu(title, menu)
        item.state = .on
        return item
    }

    /// What can be done with the tile under the pointer.
    private var tileItems: [NSMenuItem] {
        let house = model.house
        guard model.page == .house, let id = house.opened ?? house.pointed, let device = house.house.devices.first(where: { $0.id == id }) else { return [] }
        var items: [NSMenuItem] = []
        if house.opened == nil, device.hasControls { items.append(ActionItem(tr("Show Controls", "Toon bediening")) { house.show(device) }) }
        items.append(ActionItem(house.isFavorite(id) ? tr("Remove from Favorites", "Verwijder uit favorieten") : tr("Add to Favorites", "Voeg toe aan favorieten")) { house.toggleFavorite(id) })
        return items + [.separator()]
    }

    /// Nobody sees this one, but without it Command-V does nothing.
    private static var editMenu: NSMenu {
        let menu = NSMenu(), edit = NSMenu(), item = NSMenuItem()
        for (title, action, key) in [("Cut", #selector(NSText.cut), "x"), ("Copy", #selector(NSText.copy(_:)), "c"), ("Paste", #selector(NSText.paste), "v"), ("Select All", #selector(NSText.selectAll), "a")] {
            edit.addItem(withTitle: title, action: action, keyEquivalent: key)
        }
        item.submenu = edit
        menu.addItem(item)
        return menu
    }

    /// Where Home Assistant is. The ones in this network are in the list by themselves.
    private func askAddress() {
        let last = NSWorkspace.shared.frontmostApplication, house = model.house
        model.collapse()
        let field = NSComboBox(frame: CGRect(x: 0, y: 0, width: 260, height: 26))
        field.placeholderString = "homeassistant.local"
        field.completes = true
        let alert = NSAlert(), finder = HomeAssistantFinder()
        alert.messageText = tr("Where is your Home Assistant?", "Waar staat je Home Assistant?")
        let story = tr("Its address, as you type it in your browser. After that you sign in there. Eiland never sees your password.",
                       "Het adres, zoals je het in je browser typt. Daarna log je daar in. Eiland ziet je wachtwoord nooit.")
        alert.informativeText = story
        alert.accessoryView = field
        alert.addButton(withTitle: tr("Continue", "Ga verder"))
        alert.addButton(withTitle: tr("Cancel", "Annuleer"))
        alert.window.initialFirstResponder = field
        finder.onFound = { found in
            let text = found.address.absoluteString
            guard field.indexOfItem(withObjectValue: text) == NSNotFound else { return }
            field.addItem(withObjectValue: text)
            if field.stringValue.isEmpty { field.stringValue = text }
        }
        finder.start()
        if NSApp.mainMenu == nil { NSApp.mainMenu = Self.editMenu }
        NSApp.activate(ignoringOtherApps: true)
        var isGoing = false
        while !isGoing, alert.runModal() == .alertFirstButtonReturn {
            if let problem = house.signIn(at: field.stringValue) {
                NSSound.beep()
                alert.informativeText = problem
            } else { isGoing = true }
        }
        finder.stop()
        if isGoing { model.expandBriefly(.house) }
        // Signing in brings the browser to the front by itself.
        if let last, last != .current, !last.isTerminated {
            NSApp.yieldActivation(to: last)
            last.activate(from: .current)
        }
    }

    private func screenMenu() -> NSMenu {
        let menu = NSMenu(), chosen = model.preferences.screen, ids = NSScreen.screens.map(\.id)
        let show = { [weak self] (id: String?) in
            self?.model.preferences.screen = id
            self?.place()
        }
        // One that was chosen but is not connected now is remembered, and until then this is what happens.
        menu.addItem(ActionItem(tr("Automatic", "Automatisch"), on: chosen == nil || !ids.contains(chosen ?? "")) { show(nil) })
        menu.addItem(.separator())
        for screen in NSScreen.screens { menu.addItem(ActionItem(screen.localizedName, on: chosen == screen.id) { show(screen.id) }) }
        return menu
    }

    /// Nil for a build without a bundle around it.
    private static var version: String? { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String }

    private func aboutMenu() -> NSMenu {
        let menu = NSMenu(), home = "https://github.com/Tomm-ich/MacOS-Dynamic-Island"
        for (title, page) in [(tr("Guide", "Handleiding"), home + "/blob/main/docs/GUIDE.md"), (tr("What's New", "Wat er nieuw is"), Update.news.absoluteString),
                              (tr("Report a Problem", "Meld een probleem"), home + "/issues/new?template=problem.yml")] {
            menu.addItem(ActionItem(title + "…") { URL(string: page).map { _ = NSWorkspace.shared.open($0) } })
        }
        menu.addItem(.separator())
        // The answer comes in the island, so an open page must not cover it.
        menu.addItem(ActionItem(tr("Check for Updates…", "Zoek naar updates…")) { [model] in model.collapse(); model.updater.ask() })
        menu.addItem(ActionItem(tr("Update Automatically", "Werk automatisch bij"), on: model.preferences.updatesItself) { [model] in
            model.setUpdatesItself(!model.preferences.updatesItself)
        })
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

private extension NSScreen {
    var display: Display {
        var notch: CGSize?
        if safeAreaInsets.top > 0, let left = auxiliaryTopLeftArea, let right = auxiliaryTopRightArea {
            notch = CGSize(width: right.minX - left.maxX, height: safeAreaInsets.top)
        }
        return Display(id: id, frame: frame, bar: frame.maxY - visibleFrame.maxY, notch: notch)
    }

    /// Stays the same when a screen is connected again, which its number does not.
    var id: String {
        let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue() else { return "\(number)" }
        return CFUUIDCreateString(nil, uuid) as String
    }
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
