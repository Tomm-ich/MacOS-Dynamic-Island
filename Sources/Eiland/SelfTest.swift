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

    let model: IslandModel
    let controller: IslandController
    let folder: URL
    var at = CGPoint(x: -400, y: 250)
    var down = false
    var failures = 0
    /// The parts do not depend on each other, so `--selftest <folder> 1` to `4` can run side by side. Only part 1
    /// opens a menu, and macOS shows one menu at a time, so do not run that part twice at once.
    /// 5 only makes pictures of the notepad, 6 is about the menu bar icons and downloads, 7 and 8 about what 2.2 added.
    let part = CommandLine.arguments.compactMap(Int.init).first
    var count = 0

    init(model: IslandModel, controller: IslandController, folder: URL) {
        self.model = model
        self.controller = controller
        self.folder = folder
    }

    func run() {
        controller.pointer = { self.screenPoint(self.at) }
        controller.mouseIsDown = { self.down }
        controller.ignoresOthers = true
        model.muted = true
        // Whoever has Spotify in front must not change the outcome.
        model.playerInFront.frontApp = { nil }
        // Far below the screen, so nobody who works on this Mac is bothered. Only the menu of part 1 shows.
        if ProcessInfo.processInfo.environment["EILAND_SHOW"] == nil {
            controller.panel.setFrameOrigin(CGPoint(x: controller.panel.frame.minX, y: -4000))
        }
        // Room enough for everything; part 6 is about less.
        model.firstIcon = model.metrics.width / 2 + 140
        Task { [self] in
            await wait(0.5)
            if part == nil || part == 1 { await alertsAndPointer() }
            if part == nil || part == 2 { await activities() }
            if part == nil || part == 3 { await tasksAndTimer() }
            if part == nil || part == 4 { await notepad() }
            if part == 5 { await notepadPictures() }
            if part == nil || part == 6 { outline(); await besideTheIcons() }
            if part == nil || part == 7 { await inTheRoomOfARealMac(); await clearSwaps() }
            if part == nil || part == 8 { await callsAndStates(); await yourOwn() }
            if part == nil || part == 9 { await pages() }
            print(failures == 0 ? "SELF TEST PASSED" : "SELF TEST: \(failures) FAILED")
            exit(failures == 0 ? 0 : 1)
        }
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

    func send(_ type: NSEvent.EventType) {
        let panel = controller.panel
        let location = panel.convertPoint(fromScreen: screenPoint(at))
        guard let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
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
        let covered = overIcons(layer)
        check(covered == 0, "icons stay clear: \(name)" + (covered > 0 ? " (\(covered) pixels)" : ""))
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

    /// Looks at every frame of an animation, because on the way from one shape to the next the island must stay off the icons too.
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

    func key(_ characters: String, code: UInt16 = 0) {
        // Someone may just have clicked another window.
        if controller.panel.takesKeyboard { controller.panel.makeKey() }
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [],
                                               timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: controller.panel.windowNumber, context: nil,
                                               characters: characters, charactersIgnoringModifiers: characters,
                                               isARepeat: false, keyCode: code) else { return }
            // Through the app, so the window controller sees it like a real key.
            NSApp.sendEvent(event)
        }
    }

    func pasteboard(_ fill: (NSPasteboard) -> Void) -> NSPasteboard {
        let board = NSPasteboard(name: .init("eiland-test-\(getpid())"))
        board.clearContents()
        fill(board)
        return board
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

        await press(0, 10)
        check(model.page == .home, "a click at rest opens the overview")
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
        await press(model.metrics.width / 2 + 18, 14, hold: 0.5)
        check(model.page == .activity(IslandModel.musicID), "a long press expands the music")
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
        await press(27, row + 13)
        check(model.timer.total == 332, "a minute more works")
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
        let floating = model.metrics.floating, bar = model.metrics.barHeight
        var shapes = 0, wrong = 0
        for width in stride(from: 185.0, through: 470, by: 47) {
            for height in [26.0, 33, 35, 39, 44, 52, 61, 90, 190, 291] {
                for down in floating ? [0.0, 3, 20, 39] : [0, 4, 17, 33, 39] where down <= height {
                    for side in floating ? [60.0, 90, 140, 4000] : [0, 3, 9, 40, 62] {
                        let shape = floating
                            ? IslandShape(top: 0, bottom: 24, bodyCorner: 0, neckLeading: 0, neckTrailing: 0, bodyTop: 0,
                                          bar: bar - down, free: side, floating: true)
                            : IslandShape(top: 6, bottom: 24, bodyCorner: min(24, down), neckLeading: side,
                                          neckTrailing: side * 0.8, bodyTop: down, bar: bar, free: 4000, floating: false)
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
            await film("open with room \(room)") { model.expand(.activity(IslandModel.musicID)) }
            await film("notepad with room \(room)") { model.expand(.notes) }
            await film("close with room \(room)") { model.collapse() }
            await film("alert with room \(room)") { model.audio.onConnected("AirPods", "airpods.pro", false) }
            await film("alert away with room \(room)") { model.alert.map { model.dismiss($0.id) } }
        }
        model.timer.cancel()
        await wait(0.4)

        // Pressed beside the notch, where an open island is not. It must wait for the pointer to come down.
        await press(-model.metrics.width / 2 - 18, 14, hold: 0.5)
        check(model.page == .activity(IslandModel.musicID), "a long press beside the notch expands the music")
        await wait(1)
        check(model.page != nil, "stays open while the pointer is still there")
        await snap("open-beside-icons")
        move(120, 60)
        await wait(0.2)
        move(130, 14)
        check(controller.panel.ignoresMouseEvents, "beside the neck, clicks go to the icons")
        await wait(1)
        check(model.page == nil, "and the island closes")
        model.music.stop()

        // A real published download, as browsers do it, in the folder of the test.
        let folder = DownloadMonitor.folder!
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

        model.demo()
        await wait(1)
        if case .power(let reading) = model.alert?.kind { check(reading.level == model.power.reading?.level ?? 80, "demo starts with charging") } else { check(false, "demo starts with charging") }
        await wait(8.5)
        await snap("demo-download", settle: 0)
        check(model.tasks[IslandModel.downloadsID]?.progress != nil, "demo shows a download")
        await wait(6)
        if case .downloaded = model.alert?.kind { check(true, "demo ends with a finished download") } else { check(false, "demo ends with a finished download") }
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

    /// The notepad for the README. Checks nothing and leaves the keyboard to whoever is using the Mac.
    func notepadPictures() async {
        model.onKeyboard = { _ in }
        let picture = NSImage(size: CGSize(width: 300, height: 200), flipped: false) { rect in
            NSGradient(colors: [.systemIndigo, .systemPink, .systemOrange])!.draw(in: rect, angle: 60)
            return true
        }
        let file = folder.appendingPathComponent("Travel plan.txt")
        try? Data("test".utf8).write(to: file)
        model.notes.add([.link(URL(string: "https://www.apple.com/macbook-pro/")!, title: "MacBook Pro"), .image(picture.tiffRepresentation!),
                         .text("Call back about the bike"), .file(file), .text("Buy milk")])
        model.expand(.notes)
        await snap("notepad")
        model.collapse()
        await wait(0.6)
        down = true
        model.setDrag(nearby: true, onIsland: true)
        await snap("drop")
        down = false
        model.setDrag(nearby: false)
    }

    func notepad() async {
        let notes = model.notes
        notes.clipboard = pasteboard { _ in }
        check(notes.notes.isEmpty, "test starts with a notepad of its own, empty")
        model.toggleNotes()
        await snap("notepad-empty")
        check(model.page == .notes && controller.panel.isKeyWindow, "shortcut opens the notepad and takes the keyboard")
        for letter in "buy milk" { key(String(letter)) }
        await wait(0.1)
        check(notes.draft == "buy milk", "typing ends up in the field: '\(notes.draft)'")
        await snap("notepad-typing", settle: 0.4)
        key("\r", code: 36)
        await wait(0.2)
        check(notes.notes.first?.text == "buy milk" && notes.draft.isEmpty, "Return saves the note")
        check(model.page == nil, "after the shortcut the island closes by itself")
        check(!controller.panel.isKeyWindow, "the keyboard goes back to the other app")
        await snap("notepad-confirmation")
        await wait(2.2)

        down = true
        model.setDrag(nearby: true)
        await snap("drag-nearby")
        model.setDrag(nearby: true, onIsland: true)
        await snap("drag-over")
        down = false
        check(model.presentation == .drop, "island becomes a drop zone during a drag")
        check(controller.dropped(pasteboard { $0.setString("Recipe: 200 g flour\n3 eggs", forType: .string) }), "drop text")
        check(!model.dragNearby && model.alert != nil, "a drop is confirmed")
        check(controller.dropped(pasteboard {
            $0.writeObjects([URL(string: "https://www.apple.com/macbook-pro/")! as NSURL])
            $0.setString("MacBook Pro", forType: .init("public.url-name"))
        }), "drop a link")
        let picture = NSImage(size: CGSize(width: 300, height: 200), flipped: false) { rect in
            NSGradient(colors: [.systemGreen, .systemYellow])!.draw(in: rect, angle: 45)
            return true
        }
        check(controller.dropped(pasteboard { $0.setData(picture.tiffRepresentation, forType: .tiff) }), "drop a picture")
        let file = folder.appendingPathComponent("Report \(getpid()).txt")
        try? Data("test".utf8).write(to: file)
        check(controller.dropped(pasteboard { $0.writeObjects([file as NSURL]) }), "drop a file")
        check(!controller.dropped(pasteboard { $0.setString("  ", forType: .string) }), "dropping nothing adds nothing")
        check(notes.notes.map(\.kind) == [.file, .image, .link, .text, .text], "everything is there, newest first")
        check(notes.location(of: notes.notes[0])?.lastPathComponent == file.lastPathComponent, "file can be found again")
        check(notes.notes[2].title == "MacBook Pro", "link keeps its title")

        model.expand(.notes)
        await snap("notepad-full")
        let y = row + 8 + NotesPage.fieldHeight + 8 + NotesPage.rowHeight * 3.5
        await press(-60, y)
        check(notes.clipboard.string(forType: .string)?.hasPrefix("Recipe") == true, "a click on a note copies it")
        check(model.page == .notes, "copying leaves the notepad open")
        await snap("notepad-copied", settle: 0.35)
        let image = notes.notes[1]
        notes.delete(image)
        await snap("notepad-deleted")
        check(notes.notes.count == 4 && notes.deleted != nil, "delete")
        notes.undoDelete()
        check(notes.notes[1] == image && notes.image(for: image) != nil, "undo, picture included")
        let reloaded = NotesStore(folder: notes.archive.folder)
        check(reloaded.notes.map(\.id) == notes.notes.map(\.id), "everything is still there after a restart")
        notes.edit(notes.notes[3])
        await wait(0.2)
        check(notes.draft.hasPrefix("Recipe"), "editing puts the text in the field")
        key("\u{1b}", code: 53)
        check(notes.editing == nil && model.page == .notes, "Escape first ends the edit")

        // Nothing that was typed may get lost, whatever happens to the island.
        notes.draft = "half typed"
        notes.edit(notes.notes[3])
        notes.draft = "Recipe: 300 g flour"
        model.timer.start(1)
        await wait(1.4)
        check(model.page == .notes && model.ringing != nil, "timer leaves the notepad open while typing")
        await snap("notepad-timer-done")
        model.dismiss(model.ringing!.id)
        model.collapse()
        check(notes.notes[3].text == "Recipe: 300 g flour", "closing keeps an edit")
        check(notes.draft == "half typed" && notes.editing == nil, "a half typed note stays")
        notes.draft = ""
        let lost = NotesStore(folder: folder.appendingPathComponent("broken-\(getpid())"))
        lost.add([.text("old")])
        let place = lost.archive.folder.path
        chmod(place, 0o500)
        check(lost.add([.text("new")]) == nil && lost.failed && lost.notes.count == 1, "a failed save does not count as saved")
        lost.delete(lost.notes[0])
        check(lost.notes.count == 1, "a failed delete leaves the note")
        chmod(place, 0o700)
        check(lost.add([.text("new")]) != nil && !lost.failed, "after that, saving works again")
        model.expand(.notes)
        await wait(0.2)
        key("\u{1b}", code: 53)
        check(model.page == nil, "Escape again closes the notepad")
        check(model.handle({ var c = Command(.note); c.text = "from Terminal"; return c }()).ok, "eiland note")
        check(notes.notes.first?.text == "from Terminal", "text from Terminal comes first")
        await wait(0.4)
    }
}
#endif
