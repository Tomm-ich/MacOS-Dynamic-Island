#if DEBUG
import AppKit
import EilandCore

/// Part 26 of the self test: the page with choices, with settings and a keyboard that are made up. When it comes, when it
/// stays away, what every switch does, and what closes it.
extension SelfTest {
    func setup() async {
        await withOwnChoices {
            await setupPictures()
            await switches()
            await whatClosesSetup()
            await setupWithTheKeyboard()
            await whenSetupComes()
            await setupOfGlass()
        }
    }

    /// Belongs to part 10, beside the pictures of all pages.
    func setupPictures() async {
        await withOwnChoices {
            for choice in SetupChoice.allCases {
                let width = textWidth(choice.line, SetupPage.lineFont)
                check(width <= SetupPage.lineWidth - 2, "the explanation fits on its line: \(choice.line) (\(Int(width)) of \(Int(SetupPage.lineWidth)))")
            }
            model.tellSetup()
            await look("alert-setup")
            model.alert.map { model.dismiss($0.id) }
            model.expand(.setup)
            await look("setup")
            for desk in [Desk.light, .dark] { save(on(desk, picture()), "10-setup-\(desk)") }
            model.setup.turnedOn = [.sound]
            model.preferences.takesLevels = true
            await look("setup-failed")
            model.preferences.takesLevels = false
            model.collapse()
        }
    }

    /// Whatever happens in here, the settings are the same afterwards.
    func withOwnChoices(_ run: () async -> Void) async {
        let keys = ["followsSound", "everyPlayer", "asksToUpdate", "levelKeys", "keysAreOut", "sawSetup", "askedAbout"], defaults = UserDefaults.standard
        let kept = keys.map { defaults.object(forKey: $0) }, preferences = model.preferences, setup = model.setup, keyboard = model.levels
        let before = (preferences.followsSound, preferences.readsEveryPlayer, preferences.updatesItself, preferences.takesLevels, preferences.sawSetup)
        let (covered, asks, helper) = (setup.isCovered, setup.macOSAsks, keyboard.startHelper)
        (preferences.followsSound, preferences.readsEveryPlayer, preferences.updatesItself, preferences.takesLevels) = (false, false, true, false)
        (setup.isCovered, setup.macOSAsks) = ({ false }, { false })
        keyboard.startHelper = {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sleep")
            process.arguments = ["120"]
            return (try? process.run()) == nil ? nil : process
        }
        await run()
        keyboard.stop()
        (setup.isCovered, setup.macOSAsks, keyboard.startHelper) = (covered, asks, helper)
        (preferences.followsSound, preferences.readsEveryPlayer, preferences.updatesItself, preferences.takesLevels, preferences.sawSetup) = before
        for (key, value) in zip(keys, kept) { defaults.set(value, forKey: key) }
    }

    private func open() async {
        while let alert = model.alert { model.dismiss(alert.id) }
        away()
        model.collapse()
        await wait(0.5)
        model.expand(.setup)
        await wait(0.7)
    }

    /// The middle of a switch, and of the button.
    private func place(_ choice: SetupChoice) -> CGPoint {
        let index = CGFloat(SetupChoice.allCases.firstIndex(of: choice) ?? 0)
        return CGPoint(x: model.geometry.width / 2 - SetupPage.edge - IslandSwitch.size.width / 2, y: row + SetupPage.rowHeight * (index + 0.5))
    }
    private var donePlace: CGPoint { CGPoint(x: model.geometry.width / 2 - SetupPage.edge - 42, y: row + SetupPage.rowHeight * 4 + 12 + 15) }

    /// How much of a switch is green.
    private func green(_ choice: SetupChoice, in picture: Shot? = nil) -> Int {
        let p = place(choice), size = IslandSwitch.size
        var count = 0
        (picture ?? shot())?.scan(CGRect(x: p.x - size.width / 2, y: p.y - size.height / 2, width: size.width, height: size.height)) { r, g, b, _ in
            if g > 0.6, r < 0.4, b < 0.55 { count += 1 }
        }
        return count
    }

    // MARK: The switches

    private func switches() async {
        await open()
        check(model.page == .setup && model.preferences.sawSetup, "the page is open, and that counts as seen")
        for choice in SetupChoice.allCases {
            let was = model.isOn(choice), p = place(choice)
            check((green(choice) > 200) == was, "\(choice) shows that it is \(was ? "on" : "off")")
            await press(p.x, p.y)
            await wait(0.6)
            check(model.isOn(choice) == !was && (green(choice) > 200) == !was, "a click turns \(choice) \(was ? "off" : "on")")
            if choice == .updates {
                // Held for a moment, the knob is a little longer.
                move(p.x, p.y)
                down = true
                send(.leftMouseDown)
                await snap("setup-pressed", settle: 0.3)
                // Let go somewhere else, and nothing happens.
                move(p.x, p.y + 60)
                send(.leftMouseUp)
                down = false
                await wait(0.3)
                check(model.isOn(choice) == !was, "letting go beside the switch changes nothing")
            }
            // The name is as good as the switch.
            await press(-100, p.y - 7)
            await wait(0.6)
            check(model.isOn(choice) == was && (green(choice) > 200) == was, "and one on its name turns it back")
        }
        check(model.alerts.isEmpty, "the switch for the volume does not leave an alert behind")
        let helper = model.levels.startHelper, levels = place(.levels)
        model.levels.startHelper = { nil }
        await press(levels.x, levels.y)
        await wait(0.6)
        check(!model.isOn(.levels) && model.hasFailed(.levels) && green(.levels) < 200, "without the keys, the switch goes back and the page says so")
        model.levels.startHelper = helper
        await press(levels.x, levels.y)
        await wait(0.3)
        check(model.isOn(.levels) && !model.hasFailed(.levels), "and later it works after all")
        model.choose(.levels, false)

        // Something else changes it, such as an answer of macOS or the menu.
        await wait(0.6)
        await glides("on", .sound) { model.preferences.followsSound = true }
        await glides("off", .sound) { model.preferences.followsSound = false }
        away()
        model.collapse()
    }

    /// The knob goes to the other side in one move, seen in every frame.
    private func glides(_ name: String, _ choice: SetupChoice, _ change: () -> Void) async {
        var film = [picture()]
        change()
        let start = Date(), points = controller.panel.frame.width
        while Date().timeIntervalSince(start) < 0.7 {
            await wait(0.004)
            film.append(picture())
        }
        // Afterwards, because counting takes longer than a frame.
        let seen = film.map { green(choice, in: Shot($0, points: points)) }
        if ProcessInfo.processInfo.environment["EILAND_FILM"] != nil {
            for (index, image) in film.enumerated() { save(on(.light, image), String(format: "film-switch-%@-%03d", name, index)) }
        }
        guard let first = seen.first, let last = seen.last else { return }
        let between = seen.filter { $0 > min(first, last) + 20 && $0 < max(first, last) - 20 }, up = last > first
        let back = zip(seen, seen.dropFirst()).map { up ? $0 - $1 : $1 - $0 }.max() ?? 0
        check(abs(last - first) > 200 && between.count > 2 && back < 60, "the switch glides \(name): \(between.count) frames on the way, \(back) back")
    }

    // MARK: What closes it

    private func whatClosesSetup() async {
        await open()
        let sound = place(.sound), done = donePlace
        move(0, row + 30)
        await wait(0.2)
        away()
        await wait(1.2)
        check(model.page == .setup, "stays when the pointer leaves, unlike the other pages")
        model.clickedBeside()
        check(model.page == nil, "a click somewhere else closes it")

        await open()
        await press(sound.x, sound.y)
        away()
        await wait(1)
        model.clickedBeside()
        await wait(0.3)
        check(model.page == .setup, "but not after turning something on, because that click may be the answer to macOS")
        await press(sound.x, sound.y)
        away()
        model.clickedBeside()
        check(model.page == nil, "with everything as it was, a click closes it again")
        await open()
        model.setup.macOSAsks = { true }
        model.clickedBeside()
        check(model.page == .setup, "nor while macOS asks something else")
        model.setup.macOSAsks = { false }

        model.choose(.titles, true)
        await press(done.x, done.y)
        check(model.page == nil && model.isOn(.titles), "the button closes it, and the choice stays")
        model.choose(.titles, false)
        await open()
        move(0, row + 60)
        swipe(dx: 0.5, dy: -8)
        check(model.page == nil, "swiping up closes it")

        await open()
        model.timer.onFinish(60, Date())
        await wait(0.3)
        check(model.page == nil && model.ringing != nil, "a timer that rings goes first")
        model.ringing.map { model.dismiss($0.id) }

        // A film begins, or nobody shows any interest.
        let (pace, patience) = (model.setup.pace, model.setup.patience)
        model.setup.pace = 0.05
        await open()
        model.setup.isCovered = { true }
        await comes("a film closes it", within: 2) { self.model.page == nil }
        model.setup.isCovered = { false }
        await open()
        model.heard([.init(bundle: "com.apple.FaceTime", input: true, output: true)])
        await comes("and so does a call", within: 2) { self.model.page == nil }
        endCall()
        model.heard([])
        model.remove(IslandModel.callID)
        model.setup.patience = 0.6
        model.expand(.setup)
        await comes("without anyone near it, it goes after a while", within: 4) { self.model.page == nil }
        model.setup.patience = 1.5
        model.expand(.setup)
        move(0, row + 60)
        await wait(2.2)
        check(model.page == .setup, "but not under the pointer")
        (model.setup.pace, model.setup.patience) = (pace, patience)
        away()
        model.collapse()

        // From the menu, with the pointer far away by the time it closes.
        let titles = controller.menu().items.map(\.title), name = tr("Set Up…", "Instellen…")
        check(titles.firstIndex(of: name).map { $0 >= titles.count - 6 } == true, "it is in the menu, near the bottom")
        model.expand(.home)
        move(0, row + 20)
        await wait(0.3)
        model.menuOpen = true
        away()
        await wait(0.8)
        let item = controller.menu().items.first { $0.title == name }
        if let item, let action = item.action { NSApp.sendAction(action, to: item.target, from: item) }
        model.menuOpen = false
        await wait(1.5)
        check(model.page == .setup, "and opens it from there, to stay")
        await smooth("setup-close") { model.collapse() }
        await smooth("setup-open") { model.expand(.setup) }
        await smooth("setup-to-overview") { model.expand(.home) }
        await smooth("overview-to-setup") { model.expand(.setup) }
        model.collapse()
    }

    /// Waits for it, but a busy Mac may take longer.
    private func comes(_ what: String, within seconds: Double, _ happened: () -> Bool) async {
        let start = Date()
        while !happened(), Date().timeIntervalSince(start) < seconds { await wait(0.02) }
        check(happened(), what)
    }

    // MARK: With the keyboard

    private func setupWithTheKeyboard() async {
        let keys = model.shortcut, since = keys.sinceAnyKey
        var typed = Date.distantPast
        keys.sinceAnyKey = { Date().timeIntervalSince(typed) }
        defer { keys.sinceAnyKey = since }
        func tap(_ key: ShortcutKeys.Key) { typed = Date(); keys.touched(key, down: true); keys.touched(key, down: false) }

        await open()
        check(model.setup.stop == nil, "without the keyboard nothing is marked")
        tap(.open)
        check(model.page == .setup && model.setup.stop == .choice(.sound), "the shortcut begins at the first switch")
        await look("setup-keyboard")
        tap(.press)
        check(model.isOn(.sound), "space turns it on")
        tap(.press)
        check(!model.isOn(.sound), "and off")
        tap(.down); tap(.right); tap(.tab)
        check(model.setup.stop == .choice(.updates), "down, right and Tab go to the next")
        tap(.up); tap(.left)
        check(model.setup.stop == .choice(.titles), "up and left go back")
        tap(.back); tap(.up)
        check(model.setup.stop == .done, "before the first comes the button")
        await snap("setup-keyboard-done")
        tap(.press)
        check(model.page == nil && model.setup.stop == nil, "which closes the page")

        // Someone answers macOS with the keyboard.
        await open()
        tap(.open)
        tap(.press)
        typed = Date(timeIntervalSinceNow: 0.5)
        await wait(1)
        check(model.page == .setup && model.setup.stop == nil, "typing elsewhere gives the keys back, and the page stays after a choice")
        model.choose(.sound, false)
        tap(.open)
        check(model.setup.stop == .choice(.sound), "the shortcut takes them again")
        tap(.close)
        check(model.page == nil, "Escape closes it")
    }

    // MARK: When it comes

    private func whenSetupComes() async {
        let setup = model.setup, (pace, rest) = (setup.pace, setup.rest)
        (setup.pace, setup.rest) = (0.05, (0.3, 0.3))
        defer { (setup.pace, setup.rest) = (pace, rest) }
        func start(isNew: Bool) async {
            while let alert = model.alert { model.dismiss(alert.id) }
            away()
            model.collapse()
            await wait(0.2)
            model.preferences.sawSetup = false
            model.planSetup(isNew: isNew)
        }
        /// Not as long as this goes on, and then it does come.
        func waits(for what: String, _ begin: () -> Void, _ end: () -> Void) async {
            begin()
            await start(isNew: true)
            begin()
            await wait(0.9)
            check(model.page != .setup && !model.preferences.sawSetup, "does not come during \(what)")
            end()
            await comes("but it does after \(what)", within: 4) { model.page == .setup }
        }

        await start(isNew: true)
        model.pretendWelcome()
        await wait(0.8)
        check(model.page == nil && model.alert?.kind == .welcome, "the welcome comes first")
        await press(0, row + 20)
        check(model.page == .setup, "a click on the welcome opens the page")
        await start(isNew: true)
        model.pretendWelcome()
        await wait(0.3)
        model.alert.map { model.dismiss($0.id) }
        await comes("without a click it opens by itself", within: 4) { model.page == .setup }
        model.clickedBeside()
        check(model.page == .setup, "a click that was on its way does not close it at once")
        model.collapse()
        model.planSetup(isNew: true)
        await wait(0.9)
        check(model.page == nil, "and never comes twice")

        var here = true, asks = false, covered = false
        model.isAway = { !here }
        setup.macOSAsks = { asks }
        setup.isCovered = { covered }
        await waits(for: "an absence", { here = false }, { here = true })
        await waits(for: "a question of macOS", { asks = true }, { asks = false })
        await waits(for: "a film", { covered = true }, { covered = false })
        await waits(for: "a call", { model.heard([.init(bundle: "com.apple.FaceTime", input: true, output: true)]) }, { endCall(); model.heard([]); model.remove(IslandModel.callID) })
        await waits(for: "a call in the browser", { model.privacy.pretend(microphone: ["Test"]) }, { model.privacy.pretend(microphone: []) })
        await waits(for: "another page", { if model.page == nil { model.expand(.home) } }, { model.collapse() })
        await waits(for: "a timer that rings", { if model.ringing == nil { model.timer.onFinish(60, Date()) } }, { model.ringing.map { model.dismiss($0.id) } })
        await waits(for: "a round of focus", { model.timer.start(1500, .focus(round: 1)) }, { model.timer.cancel() })
        await waits(for: "the lock screen", { model.screenLocked() }, { model.screenUnlocked(); model.alert.map { model.dismiss($0.id) } })

        // Someone who had an older version.
        await start(isNew: false)
        await comes("after an update there is an alert", within: 4) { model.alert?.kind == .setup }
        check(model.page == nil && model.preferences.sawSetup, "and not the page itself")
        await press(0, row + 20)
        check(model.page == .setup, "a click on it opens the page")
        await start(isNew: false)
        await comes("the alert is there", within: 4) { model.alert?.kind == .setup }
        swipe(dx: 0.5, dy: -8)
        model.planSetup(isNew: false)
        await wait(0.9)
        check(model.alert == nil && model.page == nil, "swiped away, it never comes again")
        model.isAway = { false }
    }

    // MARK: On glass

    private func setupOfGlass() async {
        guard model.metrics.floating, Finish.hasGlass else { return }
        let stages = [Behind.paper, .night, .photo].map(stage), white = stage(.white)
        defer { (stages + [white]).forEach { $0.orderOut(nil) }; model.preferences.finish = .black }
        await open()
        model.choose(.sound, true)
        model.preferences.finish = .glass
        await wait(0.9)
        let parts = stages.compactMap { picture(on: $0) }.compactMap { whole in
            whole.cropping(to: CGRect(x: CGFloat(whole.width) / 2 - 420, y: 0, width: 840, height: 490))
        }
        check(parts.count == 3, "a picture on every background")
        save(row(parts), "26-setup-glass")
        await readable("the page with choices", on: white)
        model.choose(.sound, false)
        model.collapse()
    }
}
#endif
