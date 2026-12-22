#if DEBUG
import AppKit
import EilandCore

/// Part 12: the dots for the camera and the microphone, the round buttons, and which clicks are for the island.
extension SelfTest {
    private static func orange(_ r: Double, _ g: Double, _ b: Double) -> Bool { r > 0.8 && g > 0.4 && g < 0.75 && b < 0.3 }
    private static func green(_ r: Double, _ g: Double, _ b: Double) -> Bool { g > 0.6 && r < 0.55 && b < 0.6 }

    private var floating: Bool { model.metrics.floating }

    private func quiet() async {
        model.alert.map { model.dismiss($0.id) }
        model.collapse()
        ["build", "one"].forEach { _ = command(.stop, $0) }
        model.timer.cancel()
        model.music.stop()
        model.alerts.forEach { model.dismiss($0.id) }
        model.privacy.pretend(microphone: [])
        model.firstIcon = model.metrics.width / 2 + 140
        away()
        await wait(0.9)
    }

    // MARK: The dots

    /// A dot of this size stands exactly here, whole, and with nothing against it.
    private func dot(_ what: String, _ fits: (Double, Double, Double) -> Bool, x: CGFloat, y: CGFloat, size: CGFloat) {
        guard let shot = shot() else { return check(false, "a picture: \(what)") }
        let seen = shot.spot(CGRect(x: x - 7, y: y - 7, width: 14, height: 14), fits), whole = size * size * .pi
        check(abs(seen.x - x) < 1 && abs(seen.y - y) < 1 && abs(CGFloat(seen.pixels) - whole) < whole * 0.2,
              String(format: "%@: at (%.1f, %.1f), %d of %.0f pixels", what, seen.x, seen.y, seen.pixels, whole))
    }

    /// How many green pixels there are down to here.
    private func greens(to y: CGFloat = 400) -> Int {
        var count = 0
        shot()?.scan(CGRect(x: -430, y: 0, width: 860, height: y)) { r, g, b, a in if a > 0.5, Self.green(r, g, b) { count += 1 } }
        return count
    }

    func dots() async {
        await quiet()
        // The camera. Beside a notch the Mac has a light of its own.
        model.privacy.pretend(microphone: [], camera: true)
        await wait(0.6)
        if floating {
            let g = model.geometry
            dot("a green dot for the camera, on the right in the bare pill", Self.green, x: g.maxX - 12.5, y: 15, size: 7)
        } else {
            check(greens() == 0 && model.geometry == .idle(model.metrics), "no green dot beside the notch, which stays \(Int(model.metrics.width)) wide")
        }
        await snap("camera-rest", on: [.light, .dark])
        playMusic()
        await snap("camera-music", on: [.light, .dark])
        if floating { dot("a green dot at the end of the pill", Self.green, x: model.geometry.maxX - 12.5, y: 15, size: 7) } else { check(greens() == 0, "no green dot beside the music") }
        model.expand(.activity(IslandModel.musicID))
        await snap("camera-player", on: [.light, .dark])
        if floating { dot("a green dot on the open island", Self.green, x: 0, y: 13, size: 6) } else { check(greens() == 0, "no green dot on the open island") }
        model.expand(.home)
        await snap("camera-overview", on: [.light, .dark])
        // Lower down the overview says in words that the camera is on.
        if !floating { check(greens(to: 34) == 0, "no green dot above the overview") }
        model.collapse()
        model.audio.onMute(true)
        await snap("camera-alert", on: [.light, .dark])
        if floating { dot("a green dot on an alert", Self.green, x: 0, y: 13, size: 6) } else { check(greens() == 0, "no green dot on an alert") }

        // The microphone, everywhere.
        await quiet()
        model.privacy.pretend(microphone: ["Test"])
        for camera in floating ? [false] : [false, true] {
            model.privacy.pretend(microphone: ["Test"], camera: camera)
            let how = camera ? ", with the camera on too" : ""
            await snap("microphone-rest\(camera ? "-camera" : "")", settle: 0.7, on: [.light, .dark])
            if !floating {
                // It has a side of its own, wherever in there, as long as the camera housing does not cover it.
                let g = model.geometry, side = shot()?.spot(CGRect(x: g.notchWidth / 2, y: 6, width: 20, height: 20), Self.orange)
                check((side?.pixels ?? 0) > 130 && g.maxX - g.notchWidth / 2 == 12, "the whole orange dot shows beside the bare notch\(how): \(side?.pixels ?? 0) of 154 pixels")
                check(greens() == 0, "and no green one\(how)")
            } else { dot("an orange dot in the bare pill", Self.orange, x: model.geometry.maxX - 12.5, y: 15, size: 7) }
        }
        _ = command(.start, "one") { $0.title = "One"; $0.symbol = "star.fill"; $0.color = "blue" }
        await snap("microphone-strip", on: [.light, .dark])
        dot("an orange dot at the end of the strip", Self.orange, x: model.geometry.maxX - (floating ? 12.5 : 10.5), y: floating ? 15 : 16, size: 7)
        model.firstIcon = model.metrics.width / 2 + 24
        await snap("microphone-little-room", on: [.light, .dark])
        if !floating {
            let half = model.metrics.width / 2, sides = [CGRect(x: -half - 60, y: 6, width: 60, height: 20), CGRect(x: half, y: 6, width: 24, height: 20)]
            let seen = sides.map { shot()?.spot($0, Self.orange).pixels ?? 0 }.reduce(0, +)
            check(seen > 130, "the whole orange dot shows with little room: \(seen) of 154 pixels")
        }
        model.firstIcon = model.metrics.width / 2 + 140
        let place = floating ? CGPoint(x: 0, y: 13) : CGPoint(x: -102.5, y: 16)
        model.expand(.activity("task:one"))
        await snap("microphone-page", on: [.light, .dark])
        dot("an orange dot on the open island", Self.orange, x: place.x, y: place.y, size: 6)
        model.collapse()
        model.audio.onMute(true)
        await snap("microphone-alert", on: [.light, .dark])
        dot("an orange dot on an alert", Self.orange, x: place.x, y: place.y, size: 6)
    }

    // MARK: The design

    /// Every kind of page and the alert, with the numbers of the drawing.
    func asDrawn() async {
        await quiet()
        func compare(_ name: String, _ hanging: CGSize, _ loose: CGSize) async {
            await wait(0.7)
            let size = floating ? loose : hanging
            await shape("\(name) as drawn", design(width: size.width, height: size.height))
        }
        model.expand(.home)
        await compare("overview", CGSize(width: 360, height: 136), CGSize(width: 360, height: 116))
        playMusic()
        model.expand(.activity(IslandModel.musicID))
        await compare("player", CGSize(width: 372, height: 184), CGSize(width: 372, height: 190))
        model.music.stop()
        model.timer.start(272)
        model.expand(.activity(IslandModel.timerID))
        await compare("timer", CGSize(width: 344, height: 98), CGSize(width: 344, height: 76))
        model.timer.cancel()
        _ = command(.start, "one") { $0.title = "One"; $0.symbol = "star.fill" }
        model.expand(.activity("task:one"))
        await compare("activity", CGSize(width: 356, height: 98), CGSize(width: 356, height: 76))
        model.collapse()
        model.audio.onMute(true)
        await compare("alert", CGSize(width: 330, height: 92), CGSize(width: 310, height: 68))
    }

    // MARK: The round buttons

    /// How many of them show.
    private var buttonsInSight: Int {
        guard let shot = shot() else { return 0 }
        return toolPlaces.filter { shot.content(CGRect(x: $0.x - 9, y: $0.y - 9, width: 18, height: 18), above: 0.4) > 12 }.count
    }

    func roundButtons() async {
        await quiet()
        opens(by: .click)
        playMusic()
        model.timer.start(272)
        _ = startBuild()
        model.expand(.activity(IslandModel.musicID))
        await snap("buttons-without-pointer")
        check(model.tools.count == 2 && buttonsInSight == 0, "no round buttons without the pointer: \(buttonsInSight)")
        move(0, top + 60)
        await snap("buttons", on: [.light, .dark])
        check(toolPlaces.count == 3 && buttonsInSight == 3, "with it there are three: \(buttonsInSight)")

        // The pages after this one, and whoever keeps clicking comes past all of them.
        for i in 0..<2 {
            guard model.tools.count == 2, !model.tools.contains(.activity(IslandModel.musicID)) || i > 0 else { check(false, "another page on button \(i + 1)"); continue }
            let next = model.tools[i]
            await press(toolPlaces[i].x, toolPlaces[i].y)
            check(model.page == next, "button \(i + 1) opens another page: \(next)")
            await snap("button-\(i + 1)")
        }
        model.expand(.activity(IslandModel.musicID))
        var seen: Set<IslandModel.Page> = []
        for _ in 0..<4 {
            move(0, top + 60)
            await wait(0.6)
            await press(toolPlaces[0].x, toolPlaces[0].y)
            model.page.map { _ = seen.insert($0) }
        }
        check(seen.count == 4 && seen.contains(.home), "the first button leads past all three activities and the overview: \(seen.count)")
        _ = command(.stop, "build")
        model.expand(.activity(IslandModel.musicID))
        move(0, top + 60)
        await wait(0.8)
        check(model.tools.last == .home && buttonsInSight == 3, "with one other activity there is room for the overview")
        await press(toolPlaces[1].x, toolPlaces[1].y)
        check(model.page == .home, "its button opens the overview")
        await snap("button-overview", on: [.light, .dark])

        // Out of sight again, also while something else keeps the island open.
        down = true
        away()
        await wait(0.5)
        check(model.page != nil && buttonsInSight == 0, "they go when the pointer goes")
        down = false
        await wait(1.2)
        check(model.page == nil, "and so does the island")

        // On the way from the island to its loose buttons.
        if floating {
            model.expand(.activity(IslandModel.musicID))
            await wait(0.6)
            let bottom = model.geometry.y + model.geometry.height
            var open = true
            for y in stride(from: bottom - 10, through: bottom + 36, by: 3) {
                move(0, y)
                await wait(0.09)
                open = open && model.hovering && !controller.panel.ignoresMouseEvents
            }
            check(open && model.page != nil, "the way to the loose buttons belongs to the island")
            move(0, bottom + 4)
            await wait(1.2)
            check(model.page != nil && buttonsInSight == 3, "also for who takes a rest in between")
            move(toolPlaces[2].x + 40, bottom + 23)
            await wait(1.2)
            check(model.page == nil, "but not beside them")
        }
        await quiet()
    }

    /// Opens a menu on the screen for a moment, so this belongs to part 1.
    func optionsButton() async {
        for attempt in 1...4 {
            if attempt > 1 { away(); model.collapse(); await wait(1) }
            model.expand(.home)
            move(0, top + 60)
            await wait(0.7)
            guard let options = toolPlaces.last else { break }
            move(options.x, options.y)
            await wait(0.2)
            down = true
            send(.leftMouseDown)
            // From the run loop, because the menu stops everything else until it closes.
            RunLoop.main.perform { MainActor.assumeIsolated { self.send(.leftMouseUp) } }
            await wait(0.35)
            down = false
            if model.menuOpen { break }
        }
        check(model.menuOpen && controller.openMenu?.items.last?.title == tr("Quit Eiland", "Stop Eiland"), "the round button with the dots opens the menu")
        controller.openMenu?.cancelTracking()
        away()
        await wait(1.3)
        check(!model.menuOpen && model.page == nil, "and then everything closes")
    }

    // MARK: Which clicks are for the island

    private var takesClicks: Bool { !controller.panel.ignoresMouseEvents }

    func clicks() async {
        await quiet()
        let notch = model.metrics.width / 2

        // Closed: the island itself and nothing beside it.
        playMusic()
        await wait(0.8)
        var g = model.geometry
        var outside = true
        for x in [g.minX - 9, g.maxX + 9, g.minX - 60, g.maxX + 60] {
            move(x, 14)
            await wait(0.05)
            outside = outside && !takesClicks && !model.hovering
        }
        check(outside, "closed: beside the island the clicks are for the menu bar")
        move(g.maxX - 5, 14)
        check(takesClicks, "and on it for the island")

        // Under the pointer a loose island grows on all sides. What is on it stays where it was.
        away()
        await wait(0.6)
        let area = CGRect(x: g.minX, y: 0, width: 32, height: 36), before = shot()?.spot(area) { max($0, $1, $2) > 0.3 }
        move(g.minX + 20, 14)
        var grown = g
        (grown.leading, grown.trailing, grown.height, grown.bottomRadius) = (g.leading + 5, g.trailing + 5, g.height + 4, g.bottomRadius + 2)
        if floating { grown.y -= 2 }
        await wait(0.5)
        await shape("under the pointer", grown)
        let after = shot()?.spot(area) { max($0, $1, $2) > 0.3 }
        check(before.map { b in after.map { abs($0.y - b.y) < 0.6 && b.pixels > 200 } ?? false } == true, "its picture stays at the same height: \(before?.y ?? 0) and \(after?.y ?? 0)")

        // The second half of a double click must not press what just got there: here the button to go back.
        var tried = false
        for _ in 0..<6 where !tried {
            model.collapse()
            away()
            await wait(0.8)
            if !model.music.isPlaying { model.music.playPause() }
            let start = Date()
            model.expand(.activity(IslandModel.musicID))
            move(0, top + 143)
            await wait(0.12)
            down = true
            send(.leftMouseDown)
            await wait(0.04)
            send(.leftMouseUp)
            down = false
            // On a busy Mac this may have taken too long to say anything.
            tried = Date().timeIntervalSince(start) < 0.33
            await wait(0.2)
            if tried { check(model.music.isPlaying && model.page != nil, "a click right after opening presses nothing") }
        }
        check(tried, "clicked soon enough after opening")
        await wait(0.4)
        await press(0, top + 143)
        check(!model.music.isPlaying, "a moment later the same click works")
        model.music.playPause()

        // Open: everything on it, also in the menu bar beside the notch, and nothing beside it.
        g = model.geometry
        model.expand(.home)
        await wait(0.7)
        g = model.geometry
        for x in [-notch - 24, notch + 10] {
            move(x, 14)
            await wait(0.1)
            check(takesClicks && model.hovering, "open: beside the notch the clicks are for the island, at \(Int(x))")
        }
        await press(-notch - 24, 14)
        check(model.page == .home && model.alert == nil, "and there they do nothing")
        outside = true
        for p in [CGPoint(x: g.minX - 4, y: 14), CGPoint(x: g.maxX + 4, y: 14), CGPoint(x: g.maxX + 4, y: 80), CGPoint(x: 0, y: g.y + g.height + (floating ? 50 : 5))] {
            move(0, 20)
            await wait(0.05)
            move(p.x, p.y)
            await wait(0.05)
            outside = outside && !takesClicks && !model.hovering
        }
        check(outside, "right beside it they are for what lies below")
        await wait(1.2)
        check(model.page == nil, "and then it closes")

        // To a smaller page: the pointer is now below the island, but has not gone anywhere.
        func toOverview() async -> CGFloat {
            model.expand(.activity(IslandModel.musicID))
            await wait(0.6)
            let low = top + 180
            move(0, low)
            await wait(0.1)
            swipe(dx: -8, dy: 0)
            check(model.page == .home && low > model.geometry.y + model.geometry.height + (floating ? 46 : 3), "a swipe goes to the smaller overview")
            return low
        }
        var low = await toOverview()
        await wait(1.2)
        check(model.page == .home && takesClicks, "it stays open while the pointer is where the larger page was")
        move(60, low - 6)
        await wait(1)
        check(model.page == .home, "also when it moves there")
        // Past where its buttons were.
        move(0, low + 70)
        await wait(1.2)
        check(model.page == nil, "until the pointer leaves that")
        low = await toOverview()
        move(0, top + 60)
        await wait(0.2)
        move(0, low)
        await wait(1.2)
        check(model.page == nil, "or has been on the overview itself")

        // Against the top edge of the screen.
        model.music.stop()
        away()
        await wait(0.8)
        await press(0, 0.5)
        check(model.page == .home, "a click against the top of the screen is for the island")
        model.collapse()
        await quiet()
    }
}
#endif
