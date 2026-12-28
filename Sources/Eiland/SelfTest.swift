#if DEBUG
import AppKit
import CoreAudio
import EilandCore

/// Debug builds only: `Eiland --selftest <folder>` plays through every state with real mouse events sent to
/// its own window, checks the outcome and saves what the window shows. The real mouse stays untouched, and the
/// window stays out of sight unless EILAND_SHOW is set.
@MainActor
final class SelfTest {
    static var folder: URL? {
        let arguments = CommandLine.arguments
        guard let i = arguments.firstIndex(of: "--selftest"), i + 1 < arguments.count else { return nil }
        return URL(fileURLWithPath: arguments[i + 1])
    }
    /// Where the app itself keeps things during a test.
    static var ownFolder: URL? { folder?.appendingPathComponent("eiland-\(getpid())", isDirectory: true) }

    let model: IslandModel
    let controller: IslandController
    let folder: URL
    var at = CGPoint(x: -400, y: 250)
    var down = false
    var failures = 0
    /// The parts do not depend on each other, so `--selftest <folder> 1`, `2` and so on can run side by side. Only
    /// part 1 opens a menu, and macOS shows one menu at a time, so do not run that part twice at once.
    /// 6 is about the menu bar icons and downloads, 7 and 8 about what 2.2 added. 4 and 5 were about the notepad.
    /// 9 is about the menus, 10 pictures every page, 11 and 12 measure the shape, the dots and the round buttons of 3.0,
    /// 13 is about what macOS shows as well, 20 about how small the island is and what it is made of,
    /// 21 about screens that come and go, 22 about bars that follow the sound, 23 about video and other sound,
    /// 24 about motion while keys and clicks keep coming, 25 about updates, 26 about the page with choices,
    /// 27 about several downloads at once, and 28 about the house.
    static let parts = [1, 2, 3, 6, 7, 8, 9, 10, 11, 12, 13, 20, 21, 22, 23, 24, 25, 26, 27, 28]
    /// Without a number they all run, one after another.
    let part = CommandLine.arguments.compactMap(Int.init).first
    var count = 0

    init(model: IslandModel, controller: IslandController, folder: URL) {
        self.model = model
        self.controller = controller
        self.folder = folder
    }

    func run() {
        // Also when it is cut short, everything up to there is told.
        setvbuf(stdout, nil, _IOLBF, 0)
        if let part, !Self.parts.contains(part) {
            let why = part == 4 || part == 5 ? "Part \(part) tested the notepad, which Eiland no longer has." : "There is no part \(part)."
            print("\(why) Choose from \(Self.parts.map(String.init).joined(separator: ", ")), or give no number for all of them.")
            exit(2)
        }
        controller.pointer = { self.screenPoint(self.at) }
        controller.mouseIsDown = { self.down }
        controller.ignoresOthers = true
        model.muted = true
        // The keyboard belongs to whoever is working on this Mac.
        model.levels.turn = { _ in 1 }
        model.levels.register = { _ in true }
        model.shortcut.register = { _, _ in nil }
        // Nor should it matter whether that someone is there, and their Mac may go to sleep.
        model.isAway = { false }
        model.awake.hold = { _ in 1 }
        model.awake.letGo = { _ in }
        // Nor what is in their calendar.
        model.agenda.makeSource = { PretendCalendar() }
        model.agenda.openLink = { _ in }
        model.agenda.openCalendar = {}
        // Nor their house: no key, no browser, no shortcuts, and no question on the screen.
        model.house.keys = .memory()
        model.house.turnOff()
        model.house.openPage = { _ in }
        model.house.makeShortcuts = { PretendHouse(House(), .problem(.noFolder)) }
        model.house.askAddress = {}
        // No questions about how this Mac is set up.
        model.duplicates.system = .init(majorVersion: 14, minorVersion: 4, patchVersion: 0)
        // Whoever has Spotify in front must not change the outcome.
        model.playerInFront.frontApp = { nil }
        // Nor what plays in their browser, and nothing here may pause that.
        model.music.sounds.active = { _ in [] }
        model.music.press = { _ in }
        // Nor does a film they watch.
        controller.film.hidesMenuBar = { false }
        controller.isInFront = { true }
        controller.filmInFront = { false }
        // Far below the screen, so nobody who works on this Mac is bothered. Only the menu of part 1 shows.
        if ProcessInfo.processInfo.environment["EILAND_SHOW"] == nil, var display = controller.display {
            display.frame.origin.y = -4000 + IslandPanel.size.height - display.frame.height
            controller.displays = { [display] }
            controller.place()
        }
        // Room enough for everything; part 6 is about less.
        model.firstIcon = model.metrics.width / 2 + 140
        // Nor does what an earlier test left behind, or another one that runs right now.
        let chosen = UserDefaults.standard.object(forKey: "expandMode") != nil, mode = model.preferences.expandMode
        model.preferences.disabled.forEach(model.preferences.toggle)
        model.preferences.makesRoom = true
        (model.preferences.keepsSmall, model.preferences.finish) = (false, .black)
        opens(by: .click)
        Task { [self] in
            await wait(0.5)
            if !chosen { check(mode == .click, "a click opens the island, unless someone chose otherwise") }
            if part == nil || part == 1 { await alertsAndPointer() }
            if part == nil || part == 2 { await activities(); await shuffleAndRepeat() }
            if part == nil || part == 3 { await tasksAndTimer(); await slideToATime() }
            if part == nil || part == 6 { outline(); await besideTheIcons() }
            if part == nil || part == 7 { await inTheRoomOfARealMac(); await clearSwaps() }
            if part == nil || part == 8 { await callsAndStates(); await yourOwn() }
            if part == nil || part == 9 { await besideTheMenus() }
            if part == nil || part == 10 { await pages(); await playerExtras(); await videoPages(); await levelPictures(); await smallPictures(); await soundHint() }
            if part == nil || part == 11 { await shapeOnTheWay() }
            if part == nil || part == 12 { await asDrawn(); await dots(); await roundButtons(); await clicks() }
            if part == nil || part == 13 { await duplicates(); await levels() }
            if part == nil || part == 20 { inTheMenu(); await small(); await glass() }
            if part == nil || part == 21 { await screens(); await beside() }
            if part == nil || part == 22 { await followsSound() }
            if part == nil || part == 23 { await video() }
            if part == nil || part == 24 {
                // The keys, and everything else. One half alone with EILAND_HALF.
                let half = ProcessInfo.processInfo.environment["EILAND_HALF"]
                if half != "2" { await motion() }
                if half != "1" { await repeats() }
            }
            if part == nil || part == 25 { await updates() }
            if part == nil || part == 26 { await setup() }
            if part == nil || part == 27 { await severalDownloads() }
            if part == nil || part == 28 { await theHouse() }
            print(failures == 0 ? "SELF TEST PASSED" : "SELF TEST: \(failures) FAILED")
            exit(failures == 0 ? 0 : 1)
        }
    }

    /// Every part says which it needs, whatever the default is. Not kept, so that the next test sees the default.
    func opens(by mode: ExpandMode) {
        model.preferences.expandMode = mode
        UserDefaults.standard.removeObject(forKey: "expandMode")
    }

    // Points: x from the middle of the notch, y down from the top edge.
    func screenPoint(_ p: CGPoint) -> CGPoint {
        CGPoint(x: controller.panel.frame.midX + p.x, y: controller.panel.frame.maxY - p.y)
    }
    func move(_ x: CGFloat, _ y: CGFloat) {
        at = CGPoint(x: x, y: y)
        controller.trackPointer()
    }
    /// The top edge of an open island.
    var top: CGFloat { model.metrics.floating ? 6 : 0 }
    /// Where the one row of a low page starts.
    var row: CGFloat { top + PanelLayout.rowTop(floating: model.metrics.floating) }
    func away() { move(-400, 250) }
    func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    func send(_ type: NSEvent.EventType, flags: NSEvent.ModifierFlags = []) {
        let panel = controller.panel
        let location = panel.convertPoint(fromScreen: screenPoint(at))
        guard let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: flags,
                                             timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: panel.windowNumber, context: nil, eventNumber: 0,
                                             clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) else { return }
        panel.sendEvent(event)
    }
    func press(_ x: CGFloat, _ y: CGFloat, hold: Double = 0.06) async {
        move(x, y)
        await wait(0.15)
        check(!controller.panel.ignoresMouseEvents, "window takes clicks at (\(Int(x)), \(Int(y)))")
        down = true
        send(.leftMouseDown)
        await wait(hold)
        send(.leftMouseUp)
        down = false
        await wait(0.1)
    }

    /// A two-finger swipe in small steps, in the direction of the fingers.
    func swipe(dx: CGFloat, dy: CGFloat, natural: Bool = true) {
        for step in 0..<10 {
            let sign: CGFloat = natural ? 1 : -1
            controller.followSwipe(dx: dx * sign, dy: dy * sign, began: step == 0, natural: natural)
        }
    }

    func check(_ ok: Bool, _ what: String) {
        print(ok ? "  ok   " : "  FAIL ", what)
        if !ok { failures += 1 }
    }

    /// Our own window as macOS draws it, which needs no permission. Drawing the layers by hand misses small things.
    func picture() -> CGImage? {
        typealias Take = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let take = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        let only = CGWindowListOption.optionIncludingWindow.rawValue, bare = CGWindowImageOption.boundsIgnoreFraming.rawValue
        return unsafeBitCast(take, to: Take.self)(.null, only, UInt32(controller.panel.windowNumber), bare)?.takeRetainedValue()
    }

    /// What the island is pictured on: the menu bar, and the desktop under it.
    enum Desk { case plain, light, dark
        var bar: NSColor { switch self { case .plain: NSColor(srgbRed: 0.4, green: 0.9, blue: 0.93, alpha: 1); case .light: NSColor(white: 0.93, alpha: 1); case .dark: NSColor(white: 0.05, alpha: 1) } }
        var below: NSColor { switch self { case .plain: .systemTeal; case .light: NSColor(white: 0.98, alpha: 1); case .dark: NSColor(white: 0.11, alpha: 1) } }
        var icons: NSColor { self == .dark ? NSColor(white: 1, alpha: 0.75) : NSColor(white: 0, alpha: 0.6) }
    }

    func snap(_ name: String, settle: Double = 0.9, on desks: [Desk] = [.plain]) async {
        await wait(settle)
        guard let layer = controller.panel.contentView?.layer else { return }
        // Only an open island may lie over them.
        if !model.geometry.isPanel {
            let covered = overIcons(layer)
            check(covered == 0, "icons stay clear: \(name)" + (covered > 0 ? " (\(covered) pixels)" : ""))
        }
        await shape(name)
        count += 1
        for desk in desks {
            save(on(desk, picture()), desks.count > 1 ? "\(part ?? 0)-\(count)-\(name)-\(desk)" : "\(part ?? 0)-\(count)-\(name)")
        }
    }

    func save(_ image: CGImage?, _ name: String) {
        guard let image, let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return }
        try? png.write(to: folder.appendingPathComponent(name + ".png"))
    }

    /// The picture on a stand-in for the desktop and the menu bar with the icons of other apps.
    func on(_ desk: Desk, _ window: CGImage?) -> CGImage? {
        guard let layer = controller.panel.contentView?.layer else { return nil }
        let size = layer.bounds.size, scale: CGFloat = 2
        guard let context = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: scale, y: scale)
        context.setFillColor(desk.below.cgColor)
        context.fill(CGRect(origin: .zero, size: size))
        context.setFillColor(desk.bar.cgColor)
        let bar = model.metrics.barHeight
        context.fill(CGRect(x: 0, y: size.height - bar, width: size.width, height: bar))
        context.setFillColor(desk.icons.cgColor)
        for x in stride(from: size.width / 2 + model.firstIcon + 9, to: size.width - 18, by: 36) {
            context.fillEllipse(in: CGRect(x: x, y: size.height - bar / 2 - 8, width: 16, height: 16))
        }
        if let window {
            context.draw(window, in: CGRect(origin: .zero, size: size))
        } else {
            if layer.contentsAreFlipped() {
                context.translateBy(x: 0, y: size.height)
                context.scaleBy(x: 1, y: -1)
            }
            (layer.presentation() ?? layer).render(in: context)
        }
        return context.makeImage()
    }

    /// Looks at every frame between two closed states, because on the way from one to the next the island must stay off the icons too.
    func film(_ name: String, seconds: Double = 0.6, _ action: () -> Void) async {
        guard let layer = controller.panel.contentView?.layer else { return }
        action()
        let start = Date()
        var frames = 0, worst = 0
        while Date().timeIntervalSince(start) < seconds {
            await wait(0.008)
            worst = max(worst, overIcons(layer))
            frames += 1
        }
        check(worst == 0 && frames > 8, "icons stay clear while moving: \(name), \(frames) frames" + (worst > 0 ? " (\(worst) pixels)" : ""))
    }

    /// Nothing of the island may lie over or under the icons, however it looks. Returns the number of pixels that do.
    func overIcons(_ layer: CALayer) -> Int {
        let bar = model.metrics.barHeight, start = layer.bounds.width / 2 + model.firstIcon
        guard start < layer.bounds.width else { return 0 }
        let width = Int(layer.bounds.width - start), height = Int(bar)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0 }
        if layer.contentsAreFlipped() {
            context.translateBy(x: 0, y: bar)
            context.scaleBy(x: 1, y: -1)
            context.translateBy(x: -start, y: 0)
        } else {
            context.translateBy(x: -start, y: bar - layer.bounds.height)
        }
        (layer.presentation() ?? layer).render(in: context)
        return stride(from: 3, to: pixels.count, by: 4).filter { pixels[$0] > 12 }.count
    }

    func command(_ verb: Command.Verb, _ id: String, _ edit: (inout Command) -> Void = { _ in }) -> Reply {
        var c = Command(verb)
        c.id = id
        edit(&c)
        return model.handle(c)
    }

    func alertsAndPointer() async {
        // These only read, so the overview can show the real battery and audio device.
        model.power.start()
        model.audio.start()
        model.privacy.start()
        away()
        check(model.presentation == .idle, "starts at rest")
        check(controller.panel.ignoresMouseEvents, "clicks beside the island go to other apps")
        await snap("idle")
        move(0, 10)
        check(model.hovering, "notices the pointer")
        await snap("hover")

        for mode in [ExpandMode.hold, .click] {
            opens(by: mode)
            model.collapse()
            await wait(0.6)
            await press(0, 10)
            check(model.page == .home, "a click at rest opens the overview, also when set to \(mode)")
        }
        await snap("overview")
        for attempt in 1...4 {
            // A key or a click by whoever is at the Mac closes the menu, and with it the island. Then try again.
            if attempt > 1 { await wait(1); if model.page == nil { await press(0, 10) } }
            move(0, top + 15)
            // From the run loop, like a real event: a menu opened inside a task would block all other tasks.
            RunLoop.main.perform { MainActor.assumeIsolated { self.send(.rightMouseDown) } }
            await wait(0.4)
            away()
            await wait(1)
            if model.menuOpen { break }
        }
        check(controller.openMenu?.items.contains { $0.title == tr("Quit Eiland", "Stop Eiland") } == true, "right click opens the menu")
        check(model.menuOpen && model.page == .home, "stays open as long as the menu is open")
        controller.openMenu?.cancelTracking()
        await wait(1)
        check(model.page == nil, "closes when the pointer leaves")
        for attempt in 1...4 {
            if attempt > 1 { await wait(1) }
            move(0, 10)
            await wait(0.2)
            RunLoop.main.perform { MainActor.assumeIsolated { self.send(.leftMouseDown, flags: .control) } }
            await wait(0.5)
            if model.menuOpen { break }
        }
        check(model.menuOpen && model.page == nil && model.pressed == nil, "Control-click opens the menu too, and nothing else")
        controller.openMenu?.cancelTracking()
        away()
        await wait(0.5)
        await optionsButton()
        typealias Power = PowerMonitor
        let battery = Power.Reading(level: 21, pluggedIn: false, charging: false)
        check(Power.event(from: battery, to: .init(level: 21, pluggedIn: true, charging: false)) == .plug, "notices the charger")
        check(Power.event(from: battery, to: .init(level: 20, pluggedIn: false, charging: false)) == .low, "notices a low battery")
        check(Power.event(from: battery, to: .init(level: 19, pluggedIn: false, charging: true)) == .low, "one warning per level")
        check(Power.event(from: .init(level: 80, pluggedIn: true, charging: true), to: .init(level: 81, pluggedIn: true, charging: true)) == nil, "charging on is no news")
        model.power.onPlugChange(.init(level: 91, pluggedIn: true, charging: false))
        await snap("plugged-in")
        model.power.onChargingChange(.init(level: 91, pluggedIn: true, charging: true))
        await snap("charging", settle: 0.4)
        await wait(3)
        check(model.presentation == .idle, "alert goes away by itself")

        model.audio.onConnected("AirPods Pro", "airpods.pro", false)
        await snap("airpods")
        await wait(3.5)
        model.screenUnlocked()
        await snap("unlocked")
    }

    func playMusic() {
        let cover = NSImage(size: CGSize(width: 200, height: 200), flipped: false) { rect in
            NSGradient(colors: [.systemPink, .systemOrange, .systemPurple])!.draw(in: rect, angle: 60)
            return true
        }
        model.music.simulate(.init(player: .spotify, title: "A test song with a rather long title", artist: "Test Artist",
                                   album: "Album", duration: 214), playing: true, position: 63, artwork: cover)
    }

    func startBuild() -> Reply {
        command(.start, "build") {
            $0.title = "Building firmware"
            $0.detail = "Compiling"
            $0.symbol = "hammer.fill"
            $0.progress = 0.43
        }
    }

    func activities() async {
        model.alert.map { model.dismiss($0.id) }
        playMusic()
        await snap("music-compact")
        check(model.presentation == .compact(IslandModel.musicID), "music appears in the island")
        for mode in [ExpandMode.click, .hold] {
            opens(by: mode)
            await press(model.metrics.width / 2 + 18, 14, hold: 0.5)
            check(model.page == .activity(IslandModel.musicID), "a long press expands the music, also when set to \(mode)")
            model.collapse()
            await wait(0.6)
        }
        opens(by: .click)
        await press(model.metrics.width / 2 + 18, 14)
        check(model.page == .activity(IslandModel.musicID), "a click expands the music")
        model.collapse()
        await wait(0.6)
        opens(by: .hold)
        await press(model.metrics.width / 2 + 18, 14)
        check(model.page == nil, "set to holding, a click goes to the player itself instead")
        opens(by: .click)
        await press(model.metrics.width / 2 + 18, 14)
        await snap("music-open")
        await press(0, top + 143)
        check(!model.music.isPlaying, "pause button of the music works")
        check(model.page != nil, "pressing a button does not also open the player")
        await press(100, top + 109)
        check(model.music.position(at: Date()) > 150, "time bar jumps to the chosen place")
        check(model.page != nil, "time bar does not also open the player")
        await press(0, top + 143)
        check(model.music.isPlaying, "play works")
        move(0, 150)
        await wait(0.8)
        check(model.page != nil, "stays open under the pointer")
        swipe(dx: 0.5, dy: -8)
        check(model.page == nil, "swiping up closes")
        swipe(dx: -8, dy: 0.5)
        check(model.presentation == .idle && model.music.isPlaying, "swiping aside hides the music, which plays on")
        await press(0, 10)
        check(model.page == .activity(IslandModel.musicID), "a click then still opens the player, not the overview")
        model.collapse()
        model.restoreHidden()
        away()

        model.timer.start(272)
        await snap("timer-and-music")
        check(model.presentation == .compact(IslandModel.timerID) && model.bubbles == [IslandModel.musicID],
              "second activity: pill plus circle")
        check(startBuild().ok, "activity from Terminal starts")
        await snap("three-activities")
        check(model.bubbles.count == 2, "three activities at once")
        move(-145, 14)
        await wait(0.1)
        check(!model.hovering, "beside the island at rest, clicks go to the menu bar")
        let r = model.geometry.bubbleRect(1, metrics: model.metrics)
        await press(r.midX, r.midY, hold: 0.5)
        check(model.page == .activity(IslandModel.musicID), "a long press on a circle opens that activity")
        model.expand(.activity(IslandModel.timerID))
        await snap("timer-open")
        await press(-128, row + 24)
        check(model.timer.isPaused, "pause button of the timer works")
        await press(-128, row + 24)
        check(!model.timer.isPaused, "resume works")
        let more = controller.menu().items.first { $0.title == "Timer" }?.submenu?.items.first { $0.title == tr("Add 1 Minute", "1 minuut erbij") }
        if let more, let action = more.action { NSApp.sendAction(action, to: more.target, from: more) }
        check(model.timer.total == 332, "a minute more works, from the menu")
        model.expand(.activity("task:build"))
        await snap("task-open")
        model.collapse()
        away()
        await wait(0.5)

        await snap("back-to-compact")
    }

    func tasksAndTimer() async {
        playMusic()
        model.timer.start(60)
        _ = startBuild()
        swipe(dx: -8, dy: 0.5)
        check(model.stack.visible.count == 2, "a swipe hides the front activity, exactly one per swipe")
        swipe(dx: 0.5, dy: 8, natural: false)
        check(model.page != nil, "swiping down expands, also without natural scrolling")
        model.collapse()
        model.restoreHidden()
        check(model.stack.visible.count == 3, "hidden activity comes back")
        var reply = command(.stop, "build") { $0.outcome = .success }
        check(reply.ok, "activity stops")
        await snap("task-done")
        await wait(5)
        reply = command(.update, "build")
        check(!reply.ok, "updating a stopped activity gives an error")

        model.timer.start(1.2)
        await wait(1.6)
        if case .timerDone = model.alert?.kind { check(true, "timer goes off") } else { check(false, "timer goes off") }
        await snap("timer-done")
        await press(model.geometry.width / 2 - 42, row + 22)
        check(model.alert == nil, "stop button ends the alarm")
        check(!model.timer.isActive, "timer has ended")
        away()
        await snap("back-to-music")
    }

    /// The island on its way from any size to any other: always one piece, without a line on the inside.
    func outline() {
        var shapes = 0, wrong = 0
        for width in stride(from: 185.0, through: 470, by: 47) {
            for height in [18.0, 24, 26, 33, 35, 39, 44, 52, 61, 90, 190, 291] {
                for top in [0.0, 3, 6, 10, 12] {
                    for corner in [9.0, 12, 24, 36, 44, 50] {
                        let shape = IslandShape(top: top, corner: corner, floating: model.metrics.floating)
                        shapes += 1
                        let path = shape.path(in: CGRect(x: 0, y: 0, width: width, height: height)).cgPath
                        if !Self.isOnePiece(path) { wrong += 1 }
                    }
                }
            }
        }
        check(wrong == 0, "the outline is one piece in \(shapes) shapes" + (wrong > 0 ? " (\(wrong) are not)" : ""))
    }

    /// Whether the path has one outline, with the island on only one side of it.
    private static func isOnePiece(_ path: CGPath) -> Bool {
        var at = CGPoint.zero, first = CGPoint.zero, outlines = 0, clean = true
        func line(to end: CGPoint) {
            let length = hypot(end.x - at.x, end.y - at.y)
            if length > 0.35 {
                let across = CGPoint(x: -(end.y - at.y) / length * 0.12, y: (end.x - at.x) / length * 0.12)
                for part in [0.25, 0.5, 0.75] {
                    let p = CGPoint(x: at.x + (end.x - at.x) * part, y: at.y + (end.y - at.y) * part)
                    if path.contains(CGPoint(x: p.x + across.x, y: p.y + across.y)),
                       path.contains(CGPoint(x: p.x - across.x, y: p.y - across.y)) { clean = false }
                }
            }
            at = end
        }
        path.applyWithBlock { element in
            let points = element.pointee.points
            switch element.pointee.type {
            case .moveToPoint: at = points[0]; first = at; outlines += 1
            case .addLineToPoint: line(to: points[0])
            case .addQuadCurveToPoint: at = points[1]
            case .addCurveToPoint: at = points[2]
            case .closeSubpath: line(to: first)
            @unknown default: break
            }
        }
        return clean && outlines == 1
    }

    func besideTheIcons() async {
        model.alert.map { model.dismiss($0.id) }
        playMusic()
        // From a menu bar that is full to one that is hidden.
        for room in [0, 30, 44, 60, 90, 130, CGFloat.infinity] {
            let name = room == .infinity ? "none" : "\(Int(room))"
            model.firstIcon = model.metrics.width / 2 + room
            model.timer.cancel()
            await snap("room-\(name)-music", settle: 0.6)
            model.timer.start(272)
            _ = startBuild()
            await snap("room-\(name)-three", settle: 0.6)
            move(0, 10)
            await snap("room-\(name)-hover", settle: 0.4)
            away()
            _ = command(.stop, "build")
        }
        check(model.strip.bubbles == 1 && !model.strip.minimal, "with room enough everything fits")
        if model.metrics.floating {
            // The menu bar of most Macs without a notch.
            let metrics = model.metrics
            model.metrics = NotchMetrics(width: 74, height: 20, floating: true, topInset: 3, barHeight: 24)
            model.firstIcon = model.metrics.width / 2 + 130
            model.timer.start(272)
            await snap("low-bar", settle: 0.6)
            model.firstIcon = model.metrics.width / 2 + 40
            await snap("low-bar-minimal", settle: 0.6)
            model.timer.cancel()
            model.metrics = metrics
        }
        for room in [0, 30, 60] {
            model.firstIcon = model.metrics.width / 2 + CGFloat(room)
            await wait(0.5)
            await smooth("room-\(room)-open") { model.expand(.activity(IslandModel.musicID)) }
            await smooth("room-\(room)-overview") { model.expand(.home) }
            await smooth("room-\(room)-close") { model.collapse() }
            await smooth("room-\(room)-alert") { model.audio.onConnected("AirPods", "airpods.pro", false) }
            await smooth("room-\(room)-alert-away") { model.alert.map { model.dismiss($0.id) } }
        }
        model.timer.cancel()
        await wait(0.4)

        // Pressed beside the notch, or on the end of the loose pill.
        await press(model.metrics.floating ? model.geometry.minX + 12 : -model.metrics.width / 2 - 18, 14, hold: 0.5)
        check(model.page == .activity(IslandModel.musicID), "a long press beside the notch expands the music")
        await wait(1)
        check(model.page != nil, "stays open while the pointer is still there")
        await snap("open-over-icons")
        // Over the first icon, but that is under the island now.
        let open = model.geometry
        move(open.maxX - 20, 14)
        check(open.maxX - 20 > model.firstIcon && !controller.panel.ignoresMouseEvents, "clicks on the open island are for the island, also over the icons")
        await wait(1)
        check(model.page != nil, "and it stays open there")
        move(open.maxX + 5, 14)
        check(controller.panel.ignoresMouseEvents, "right beside it they go to the icons")
        await wait(1.2)
        check(model.page == nil, "and the island closes")
        await snap("closed-beside-icons")
        model.music.stop()

        // A real published download, as browsers do it. In a folder of this test alone, because every copy of the app
        // that watches the same folder would show it.
        let folder = Self.ownFolder!.appendingPathComponent("downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        setenv("EILAND_DOWNLOADS", folder.path, 1)
        check(DownloadMonitor.folder?.path == folder.path, "a download folder of its own")
        model.downloads.start()
        for (name, shown) in [("Report.pdf", "Report.pdf"), ("Photos.zip.crdownload", "Photos.zip"), ("Unconfirmed 866618.crdownload", "Download")] {
            let done = await download(folder.appendingPathComponent(name), size: 4_000_000, cancel: false)
            check(done.title == shown, "download shows its name: \(done.title ?? "nothing")")
            check(done.progress.map { $0 > 0.2 && $0 < 0.9 } == true, "download shows its progress: \(done.progress ?? -1)")
            if case .downloaded(let title, _) = model.alert?.kind { check((title ?? "Download") == shown, "tells that \(shown) is there") } else { check(false, "tells that it is there") }
            await snap("downloaded", settle: 0.6)
            model.alert.map { model.dismiss($0.id) }
        }
        _ = await download(folder.appendingPathComponent("Film.mp4"), size: 4_000_000, cancel: true)
        check(model.alert == nil && model.tasks.isEmpty, "a cancelled download disappears quietly")
        let endless = await download(folder.appendingPathComponent("Stream.bin"), size: -1, cancel: false)
        check(endless.title == "Stream.bin" && endless.progress == nil, "unknown size: spins without a percentage")
        model.alert.map { model.dismiss($0.id) }

        // Headphones: a private device that only this process sees plays their part.
        var connected: [String] = []
        model.audio.onConnected = { name, _, _ in connected.append(name) }
        var fake: AudioObjectID = 0
        model.audio.isWireless = { AudioProperty($0, kAudioObjectPropertyName).string() == "Test AirPods" }
        model.audio.start()
        let output = AudioProperty.system(kAudioHardwarePropertyDefaultOutputDevice).uint32()
        let uid = output.flatMap { AudioProperty($0, kAudioDevicePropertyDeviceUID).string() } ?? ""
        let made = AudioHardwareCreateAggregateDevice([
            kAudioAggregateDeviceNameKey: "Test AirPods", kAudioAggregateDeviceUIDKey: "eiland-test-\(getpid())",
            kAudioAggregateDeviceIsPrivateKey: 1, kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: uid]],
        ] as CFDictionary, &fake)
        await wait(1)
        check(made == noErr && connected == ["Test AirPods"], "headphones that connect are noticed, once: \(connected)")
        AudioHardwareDestroyAggregateDevice(fake)
        await wait(0.3)

        // Each step has to come after the one before, but on a busy Mac it may take longer.
        func comes(_ what: String, within seconds: Double, _ happened: () -> Bool) async {
            let start = Date()
            while !happened(), Date().timeIntervalSince(start) < seconds { await wait(0.02) }
            check(happened(), what)
        }
        model.demo()
        await comes("demo starts with charging", within: 2) { if case .power(let reading) = model.alert?.kind { reading.level == model.power.reading?.level ?? 80 } else { false } }
        await comes("then come the headphones", within: 8) { if case .connected = model.alert?.kind { true } else { false } }
        await comes("demo shows a download", within: 10) { model.alert == nil && model.tasks[IslandModel.downloadsID]?.progress.map { $0 > 0.2 && $0 < 0.8 } == true }
        await snap("demo-download", settle: 0)
        await comes("demo ends with a finished download", within: 15) { if case .downloaded = model.alert?.kind { model.tasks.isEmpty } else { false } }
    }

    /// Publishes progress the way a browser does and tells what the island showed halfway.
    func download(_ file: URL, size: Int64, cancel: Bool) async -> (title: String?, progress: Double?) {
        let progress = Progress(parent: nil, userInfo: [.fileOperationKindKey: Progress.FileOperationKind.downloading, .fileURLKey: file])
        progress.kind = .file
        progress.totalUnitCount = size
        progress.publish()
        for step in 1...6 {
            await wait(0.2)
            progress.completedUnitCount = abs(size) / 10 * Int64(step)
        }
        await wait(0.4)
        let task = model.tasks[IslandModel.downloadsID]
        if task != nil, file.lastPathComponent == "Report.pdf" { model.expand(.activity(IslandModel.downloadsID)); await snap("download-open"); model.collapse() }
        if cancel { progress.cancel() } else {
            if size < 0 { progress.totalUnitCount = 6 }
            progress.completedUnitCount = progress.totalUnitCount
        }
        await wait(0.1)
        progress.unpublish()
        await wait(0.5)
        return (task?.title, task?.progress)
    }
}
#endif
