#if DEBUG
import AppKit
import EilandCore

/// What 3.3 added to the player and the timer: pictures for part 10, and in part 3 the slider under real mouse events.
extension SelfTest {
    private var cover: NSImage {
        NSImage(size: CGSize(width: 200, height: 200), flipped: false) { rect in
            NSGradient(colors: [.systemIndigo, .systemPurple, .systemOrange])!.draw(in: rect, angle: 60)
            return true
        }
    }

    private func play(_ title: String, _ artist: String, by player: MusicController.Player = .music, cover image: NSImage? = nil, order: PlayOrder, denied: Bool = false) {
        let track = MusicController.Track(player: player, title: title, artist: artist, album: "", duration: 205)
        let extras = MusicController.Extras(order: order)
        model.music.simulate(track, playing: true, position: 56, artwork: image, denied: denied, extras: extras)
    }

    // MARK: Pictures

    func playerExtras() async {
        let orders: [(String, PlayOrder)] = [("off", .init(shuffles: false, repeats: .off)), ("shuffle", .init(shuffles: true, repeats: .off)),
                                             ("all", .init(shuffles: true, repeats: .all)), ("one", .init(shuffles: false, repeats: .one)), ("not-allowed", .init())]
        for (name, order) in orders {
            play("Red Lights", "Maximum Love", cover: cover, order: order)
            model.expand(.activity(IslandModel.musicID))
            await look("order-" + name)
        }
        play("Red Lights", "Maximum Love", order: .init(shuffles: true, repeats: .one), denied: true)
        await look("order-denied")
        model.collapse()

        model.preferences.showsNewSongs = true
        for (name, title, artist, image) in [("short", "Red Lights", "Maximum Love", cover), ("usual", "Last Light on the Bay", "The Quiet Harbour", cover),
                                             ("long", "An unreasonably long title that goes on and on, far past the edge", "And an artist with a name that does not fit either, not even nearly", cover),
                                             ("bare", "Untitled", "", nil)] as [(String, String, String, NSImage?)] {
            model.newSongs.tell(SongCard(title: title, artist: artist, cover: image, tint: image?.accent ?? .white), false)
            check(model.alert?.isSong == true, "another song is news: \(name)")
            await look("song-" + name)
            model.alert.map { model.dismiss($0.id) }
        }
        // Out of the strip, on to the next song and back again.
        play("Red Lights", "Maximum Love", cover: cover, order: .init())
        await wait(0.8)
        let next = NSImage(size: CGSize(width: 200, height: 200), flipped: false) { rect in
            NSGradient(colors: [.systemTeal, .systemGreen])!.draw(in: rect, angle: 20)
            return true
        }
        await smooth("strip-to-song") { model.newSongs.tell(SongCard(title: "Red Lights", artist: "Maximum Love", cover: cover, tint: cover.accent), false) }
        await smooth("song-to-song") { model.newSongs.tell(SongCard(title: "The Longest Way Home in the Rain", artist: "The Quiet Harbour", cover: next, tint: next.accent), false) }
        await smooth("song-to-strip") { model.alert.map { model.dismiss($0.id) }; return }
        model.preferences.showsNewSongs = false
        UserDefaults.standard.removeObject(forKey: "newSongs")
        model.music.stop()

        for (name, minutes) in [("1", 1), ("12", 12), ("45", 45), ("90", 90), ("180", 180)] {
            model.expand(.home)
            await wait(0.6)
            await slide(from: 1, to: minutes)
            await look("slide-" + name)
            if minutes == 90 { drag(slideX(90), row + 130); await look("slide-outside"); drag(slideX(90), slideY) }
            escape()
            await frames("slide-\(name)-back")
            await wait(0.3)
            letGo()
            check(model.page == .home && !model.timer.isActive, "Escape calls it off: \(name)")
        }
        model.timer.start(272)
        model.expand(.home)
        await wait(0.6)
        await slide(from: 1, to: 20)
        await look("slide-add")
        escape()
        letGo()
        model.timer.cancel()
        model.collapse()
        away()
    }

    // MARK: Part 2

    func shuffleAndRepeat() async {
        model.timer.cancel()
        _ = command(.stop, "build")
        play("Red Lights", "Maximum Love", cover: cover, order: .init(shuffles: false, repeats: .off))
        model.expand(.activity(IslandModel.musicID))
        await wait(0.8)
        let left = -model.geometry.width / 2 + 33, y = top + 143
        await press(left, y)
        check(model.music.extras.order == .init(shuffles: true, repeats: .off) && model.music.isPlaying, "the button on the far left shuffles")
        for mode in [PlayOrder.Repeat.all, .one, .off] {
            await press(-left, y)
            check(model.music.extras.order.repeats == mode, "the one on the far right repeats: \(mode)")
        }
        model.music.pretendAnswer = { _ in false }
        await press(left, y)
        await wait(0.2)
        check(model.music.extras.order.shuffles == true, "and goes back when the player refuses")
        model.music.pretendAnswer = { _ in true }
        play("Red Lights", "Maximum Love", by: .spotify, order: .init())
        await press(left, y)
        await press(-left, y)
        check(model.music.extras.order == .init() && model.page != nil, "what a player does not allow does nothing")

        // The favorite is in the menu, only for Apple Music.
        let add = tr("Add to Favorites", "Voeg toe aan favorieten"), remove = tr("Remove from Favorites", "Verwijder uit favorieten")
        func item() -> NSMenuItem? { controller.menu().items.first { [add, remove].contains($0.title) } }
        check(item() == nil, "no favorites for Spotify")
        play("Red Lights", "Maximum Love", order: .init(shuffles: false, repeats: .off))
        for wanted in [remove, add] {
            if let item = item(), let action = item.action { NSApp.sendAction(action, to: item.target, from: item) }
            await wait(0.2)
            check(item()?.title == wanted && item()?.isEnabled == true, wanted == remove ? "a favorite can be taken off again" : "and put back on")
        }
        model.collapse()
        model.music.stop()
        away()
        await wait(0.5)
        check(item() == nil, "no favorites without music")
    }

    /// With EILAND_FILM, how the row turns into the slider and back.
    private func frames(_ name: String) async {
        guard ProcessInfo.processInfo.environment["EILAND_FILM"] != nil else { return }
        for i in 10..<28 { save(on(.dark, picture()), "film-\(name)-\(i)"); await wait(0.008) }
    }

    // MARK: Hands

    /// Where the pointer is for so many minutes, by the numbers of the design: 316 points wide, with round ends of 26.
    private func slideX(_ minutes: Int) -> CGFloat {
        let width = model.geometry.width - 44
        return -width / 2 + 26 + (width - 52) * TimeScale.place(of: minutes)
    }
    private var slideY: CGFloat { row + 4 + 26 }

    private func drag(_ x: CGFloat, _ y: CGFloat) {
        move(x, y)
        send(.leftMouseDragged)
    }
    private func letGo() {
        send(.leftMouseUp)
        down = false
    }
    /// As the key itself would do it, without taking it from whoever works on this Mac.
    private func escape() {
        model.shortcut.touched(.close, down: true)
        model.shortcut.touched(.close, down: false)
    }

    /// Presses a button of the row and goes sideways, without letting go.
    private func slide(from start: Int, to end: Int) async {
        let from = slideX(start), to = slideX(end) + (start == end ? 12 : 0)
        move(from, slideY)
        await wait(0.1)
        down = true
        send(.leftMouseDown)
        await wait(0.05)
        for step in 1...6 {
            if step == 2 { await frames("slide-\(end)") }
            drag(from + (to - from) * CGFloat(step) / 6, slideY)
            await wait(0.02)
        }
        // One minute is where it began, so go there and back.
        if start == end { drag(from, slideY) }
        await wait(0.1)
    }

    // MARK: Part 3

    /// The slider as VoiceOver finds it: what it is, what it is called, what it says and what it can do. Asked the way
    /// VoiceOver itself does it, which an app may always ask of itself.
    /// - Parameter action: what to do with it after that. Not pressing, because then the app would wait for itself.
    private func spokenSlider(then action: String? = nil) async -> String? {
        let app = getpid()
        return await Task.detached {
            func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
                var value: CFTypeRef?
                return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
            }
            func find(_ element: AXUIElement, _ depth: Int) -> String? {
                let words = [kAXRoleAttribute, kAXDescriptionAttribute, kAXValueDescriptionAttribute].compactMap { value(element, $0) as? String }
                if words.first == kAXSliderRole {
                    var names: CFArray?
                    AXUIElementCopyActionNames(element, &names)
                    if let action { AXUIElementPerformAction(element, action as CFString) }
                    let actions = ((names as? [String]) ?? []).map { $0.components(separatedBy: "\n")[0] }
                    return (words + actions).joined(separator: ", ")
                }
                guard depth < 30, let children = value(element, kAXChildrenAttribute) as? [AXUIElement] else { return nil }
                for child in children { if let found = find(child, depth + 1) { return found } }
                return nil
            }
            guard let windows = value(AXUIElementCreateApplication(app), kAXWindowsAttribute) as? [AXUIElement] else { return nil }
            for window in windows { if let found = find(window, 0) { return found } }
            return nil
        }.value
    }

    func slideToATime() async {
        model.alert.map { model.dismiss($0.id) }
        model.timer.cancel()
        model.collapse()
        func open() async { model.collapse(); await wait(0.5); model.expand(.home); await wait(0.7) }

        // Behind a film or a game a loose island is really gone, also for VoiceOver. Here that would be the user's own.
        let film = controller.film, panel = controller.panel, display = film.display, stays = model.metrics.floating
        if stays {
            controller.isInFront = { panel.isOnActiveSpace }
            film.display = { nil }
            film.look()
            controller.comeAlong()
        }
        defer { if stays { film.display = display; film.look(); controller.stayBehind(); controller.isInFront = { true } } }
        await open()
        // The first question only wakes it up.
        _ = await spokenSlider()
        await wait(0.5)
        let before = await spokenSlider(then: kAXIncrementAction) ?? "", start = tr("Start the timer", "Start de timer")
        await wait(0.3)
        let after = await spokenSlider() ?? ""
        check(before.contains(tr("10 minutes", "10 minuten")) && before.contains(start) && after.contains(tr("15 minutes", "15 minuten")),
              "VoiceOver finds the slider, moves it and can start it: \(after)")
        await press(slideX(30), slideY)
        check(model.timer.total == 600 && model.page == .activity(IslandModel.timerID), "a click in the row of times still is a click: \(model.timer.total)")
        model.timer.cancel()

        await open()
        await slide(from: 2, to: 12)
        check(model.slide.isShown && model.slide.minutes == 12, "sideways it becomes a slider that follows the pointer: \(model.slide.minutes)")
        letGo()
        await wait(0.2)
        check(model.timer.total == 720 && model.page == .activity(IslandModel.timerID), "letting go starts that timer, and no button: \(model.timer.total)")

        await open()
        await slide(from: 2, to: 90)
        letGo()
        await wait(0.2)
        check(model.timer.total == 720 + 5400, "or adds to the one that runs: \(model.timer.total)")
        model.timer.cancel()

        // Out of the island and back.
        await open()
        await slide(from: 2, to: 45)
        let low = model.geometry.y + model.geometry.height
        for y in stride(from: slideY, through: low + 60, by: 12) { drag(slideX(45), y); await wait(0.03) }
        await wait(1.2)
        check(model.page == .home && model.hovering && !controller.panel.ignoresMouseEvents, "the island stays open for as long as the slider is held")
        check(model.slide.phase == .outside, "below the island it says that nothing will happen")
        swipe(dx: -8, dy: 0)
        check(model.page == .home, "and two fingers do not swipe it away")
        check(controller.panel.contentView?.menu(for: NSEvent()) == nil, "nor does a second click open the menu")
        letGo()
        await wait(0.2)
        check(!model.timer.isActive, "letting go there starts nothing")
        await wait(1.2)
        check(model.page == nil, "and then the island closes as usual")

        // Past the end of the row is still the most.
        await open()
        await slide(from: 60, to: 180)
        drag(model.geometry.maxX + 80, slideY)
        await wait(0.1)
        check(model.slide.minutes == 180 && model.slide.phase == .sliding, "beside the island it stays at three hours")
        escape()
        await wait(0.2)
        check(!model.slide.isShown && model.page == .home, "Escape brings the buttons back")
        drag(slideX(25), slideY)
        letGo()
        await wait(0.3)
        check(!model.timer.isActive && !model.slide.isDragging && model.page == .home, "and then letting go does nothing, not even on a button")
        await press(slideX(30), slideY)
        check(model.timer.total == 600, "the next click works again")
        model.timer.cancel()

        // It rings while someone is choosing more time.
        await open()
        model.timer.start(1)
        await slide(from: 2, to: 30)
        await wait(1.5)
        check(model.ringing != nil && model.page == .home && model.slide.isShown, "a timer that rings does not take the slider away")
        escape()
        letGo()
        await wait(0.3)
        check(model.page == nil && model.alert?.isTimer == true, "but afterwards its button is there at once")
        model.alert.map { model.dismiss($0.id) }

        // The mouse was let go where nobody could see it.
        await open()
        await slide(from: 2, to: 30)
        down = false
        await wait(0.8)
        check(!model.slide.isDragging && !model.timer.isActive, "a release that got lost does not keep the island open")
        send(.leftMouseUp)
        model.collapse()
        away()
        await wait(0.5)
    }
}
#endif
