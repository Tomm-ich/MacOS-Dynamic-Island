#if DEBUG
import AppKit
import EilandCore

/// Debug builds only: `Eiland --selftest <folder>` plays through every state with real mouse events sent to
/// its own window, checks the outcome and saves what the window shows. The real mouse stays untouched.
@MainActor
final class SelfTest {
    static var folder: URL? {
        let arguments = CommandLine.arguments
        guard let i = arguments.firstIndex(of: "--selftest"), i + 1 < arguments.count else { return nil }
        return URL(fileURLWithPath: arguments[i + 1])
    }

    private let model: IslandModel
    private let controller: IslandController
    private let folder: URL
    private var at = CGPoint(x: -400, y: 250)
    private var down = false
    private var failures = 0
    /// The parts do not depend on each other, so `--selftest <folder> 1` to `4` can run side by side.
    /// 5 only makes pictures of the notepad.
    private let part = CommandLine.arguments.last.flatMap(Int.init)
    private var count = 0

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
        Task { [self] in
            await wait(0.5)
            if part == nil || part == 1 { await alertsAndPointer() }
            if part == nil || part == 2 { await activities() }
            if part == nil || part == 3 { await tasksAndTimer() }
            if part == nil || part == 4 { await notepad() }
            if part == 5 { await notepadPictures() }
            print(failures == 0 ? "SELF TEST PASSED" : "SELF TEST: \(failures) FAILED")
            exit(failures == 0 ? 0 : 1)
        }
    }

    // Points: x from the middle of the notch, y down from the top edge.
    private func screenPoint(_ p: CGPoint) -> CGPoint {
        CGPoint(x: controller.panel.frame.midX + p.x, y: controller.panel.frame.maxY - p.y)
    }
    private func move(_ x: CGFloat, _ y: CGFloat) {
        at = CGPoint(x: x, y: y)
        controller.trackPointer()
    }
    /// Height of the round buttons in an open island.
    private var buttons: CGFloat { model.metrics.topInset + model.metrics.height + 34 }
    private func away() { move(-400, 250) }
    private func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    private func send(_ type: NSEvent.EventType) {
        let panel = controller.panel
        let location = panel.convertPoint(fromScreen: screenPoint(at))
        guard let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
                                             timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: panel.windowNumber, context: nil, eventNumber: 0,
                                             clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) else { return }
        panel.sendEvent(event)
    }
    private func press(_ x: CGFloat, _ y: CGFloat, hold: Double = 0.06) async {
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
    private func swipe(dx: CGFloat, dy: CGFloat, natural: Bool = true) {
        for step in 0..<10 {
            let sign: CGFloat = natural ? 1 : -1
            controller.followSwipe(dx: dx * sign, dy: dy * sign, began: step == 0, natural: natural)
        }
    }

    private func check(_ ok: Bool, _ what: String) {
        print(ok ? "  ok   " : "  FAIL ", what)
        if !ok { failures += 1 }
    }

    private func snap(_ name: String, settle: Double = 0.9) async {
        await wait(settle)
        guard let layer = controller.panel.contentView?.layer else { return }
        // The presentation layer is what is on screen right now, animations included.
        let size = layer.bounds.size, scale: CGFloat = 2
        guard let context = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        context.scaleBy(x: scale, y: scale)
        // A stand-in for the desktop and the menu bar, because the black island is invisible on black.
        context.setFillColor(NSColor.systemTeal.cgColor)
        context.fill(CGRect(origin: .zero, size: size))
        context.setFillColor(NSColor(white: 1, alpha: 0.4).cgColor)
        context.fill(CGRect(x: 0, y: size.height - 32, width: size.width, height: 32))
        if layer.contentsAreFlipped() {
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
        }
        (layer.presentation() ?? layer).render(in: context)
        count += 1
        guard let image = context.makeImage(),
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return }
        try? png.write(to: folder.appendingPathComponent("\(part ?? 0)-\(count)-\(name).png"))
    }

    private func key(_ characters: String, code: UInt16 = 0) {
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

    private func pasteboard(_ fill: (NSPasteboard) -> Void) -> NSPasteboard {
        let board = NSPasteboard(name: .init("eiland-test-\(getpid())"))
        board.clearContents()
        fill(board)
        return board
    }

    private func command(_ verb: Command.Verb, _ id: String, _ edit: (inout Command) -> Void = { _ in }) -> Reply {
        var c = Command(verb)
        c.id = id
        edit(&c)
        return model.handle(c)
    }

    private func alertsAndPointer() async {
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
        // From the run loop, like a real event: a menu opened inside a task would block all other tasks.
        RunLoop.main.perform { MainActor.assumeIsolated { self.send(.rightMouseDown) } }
        await wait(0.4)
        check(controller.openMenu?.items.contains { $0.title == tr("Quit Eiland", "Stop Eiland") } == true, "right click opens the menu")
        away()
        await wait(1)
        check(model.page == .home, "stays open as long as the menu is open")
        controller.openMenu?.cancelTracking()
        await wait(1)
        check(model.page == nil, "closes when the pointer leaves")
        model.power.onPlugChange(.init(level: 91, pluggedIn: true, charging: true))
        await snap("charging")
        await wait(3)
        check(model.presentation == .idle, "alert goes away by itself")

        model.audio.onBluetoothConnected("AirPods Pro", "airpods.pro")
        await snap("airpods")
        await wait(3.5)
        model.screenUnlocked()
        await snap("unlocked")
    }

    private func playMusic() {
        let cover = NSImage(size: CGSize(width: 200, height: 200), flipped: false) { rect in
            NSGradient(colors: [.systemPink, .systemOrange, .systemPurple])!.draw(in: rect, angle: 60)
            return true
        }
        model.music.simulate(.init(player: .spotify, title: "A test song with a rather long title", artist: "Test Artist",
                                   album: "Album", duration: 214), playing: true, position: 63, artwork: cover)
    }

    private func startBuild() -> Reply {
        command(.start, "build") {
            $0.title = "Building firmware"
            $0.detail = "Compiling"
            $0.symbol = "hammer.fill"
            $0.progress = 0.43
        }
    }

    private func activities() async {
        playMusic()
        await snap("music-compact")
        check(model.presentation == .compact(IslandModel.musicID), "music appears in the island")
        await press(model.metrics.width / 2 + 18, 14, hold: 0.5)
        check(model.page == .activity(IslandModel.musicID), "a long press expands the music")
        await snap("music-open")
        let row = model.metrics.topInset + model.metrics.height
        await press(0, row + 122)
        check(!model.music.isPlaying, "pause button of the music works")
        check(model.page != nil, "pressing a button does not also open the player")
        await press(100, row + 88)
        check(model.music.position(at: Date()) > 150, "time bar jumps to the chosen place")
        check(model.page != nil, "time bar does not also open the player")
        await press(0, row + 122)
        check(model.music.isPlaying, "play works")
        move(0, 170)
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
        let r = model.geometry.bubbleRect(1, metrics: model.metrics)
        await press(r.midX, r.midY, hold: 0.5)
        check(model.page == .activity(IslandModel.musicID), "a long press on a circle opens that activity")
        model.expand(.activity(IslandModel.timerID))
        await snap("timer-open")
        await press(-150, buttons)
        check(model.timer.isPaused, "pause button of the timer works")
        await press(-150, buttons)
        check(!model.timer.isPaused, "resume works")
        model.expand(.activity("task:build"))
        await snap("task-open")
        model.collapse()
        away()
        await wait(0.5)

        await snap("back-to-compact")
    }

    private func tasksAndTimer() async {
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
        await press(139, buttons)
        check(model.alert == nil, "stop button ends the alarm")
        check(!model.timer.isActive, "timer has ended")
        away()
        await snap("back-to-music")
    }

    /// The notepad for the README. Checks nothing and leaves the keyboard to whoever is using the Mac.
    private func notepadPictures() async {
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

    private func notepad() async {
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
        let y = model.metrics.topInset + model.metrics.height + 8 + NotesPage.fieldHeight + 8 + NotesPage.rowHeight * 3.5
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
