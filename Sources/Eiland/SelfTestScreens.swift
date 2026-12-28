#if DEBUG
import AppKit
import EilandCore

/// Part 21 of the self test: screens that come, go and change places, films that fill the screen, and clicks beside the
/// open island. The screens are made up and lie far below the real one, so nothing of it shows on this Mac.
extension SelfTest {
    func screens() async {
        // Without a notch by order, every screen is the same.
        let forced = getenv("EILAND_FLOATING") != nil
        if forced {
            await films()
            return await overRealFilm()
        }
        let before = controller.displays, chosen = model.preferences.screen, panel = controller.panel
        defer { controller.displays = before; model.preferences.screen = chosen; controller.place() }
        model.preferences.screen = nil
        model.alert.map { model.dismiss($0.id) }
        away()

        let laptop = Display(id: "test-laptop", frame: CGRect(x: 0, y: -5000, width: 1512, height: 982), bar: 33, notch: CGSize(width: 185, height: 32))
        var desk = Display(id: "test-desk", frame: CGRect(x: 1512, y: -5400, width: 2560, height: 1440), bar: 30)
        func stands(on display: Display) -> Bool {
            let m = model.metrics, f = panel.frame
            return panel.isVisible && abs(f.midX - display.frame.midX) <= 0.5 && f.maxY == display.frame.maxY && f.size == IslandPanel.size && m == display.metrics()
        }
        /// What macOS does: other screens, and then it says so.
        func now(_ displays: [Display], tells: Bool = true) {
            controller.displays = { displays }
            if tells { controller.screensChanged() }
        }

        now([laptop])
        check(stands(on: laptop) && !model.metrics.floating, "one screen, in the notch")
        await lidOverFilm(laptop, desk)
        now([laptop])
        now([desk, laptop])
        check(stands(on: laptop), "stays in the notch when another screen becomes the main one")
        now([laptop, desk])
        check(stands(on: laptop), "whatever order they come in")
        playMusic()
        model.expand(.activity(IslandModel.musicID))
        now([desk])
        check(stands(on: desk) && model.metrics.floating, "the lid closes: a loose island on the other screen, at once")
        await wait(1)
        await shape("lid-closed-while-open")
        model.collapse()
        now([])
        check(stands(on: desk), "no screen at all for a moment: nothing changes")
        await wait(0.4)
        now([laptop])
        check(stands(on: laptop) && !model.metrics.floating, "the lid opens: back in the notch")
        await wait(1)
        await shape("lid-opened")

        // On the left of the laptop, so with a place below zero, and larger letters, so fewer points.
        desk.frame = CGRect(x: -1707, y: -4700, width: 1707, height: 960)
        model.preferences.screen = desk.id
        now([laptop, desk])
        check(stands(on: desk), "a chosen screen comes first, also on the left with another scale")
        now([laptop])
        check(stands(on: laptop), "without the chosen screen, in the notch")
        now([desk, laptop])
        check(stands(on: desk) && model.preferences.screen == desk.id, "and back when it is connected again")
        model.preferences.screen = nil
        now([laptop, desk])

        // macOS tells too soon. What comes after that, it does not always tell.
        var late = desk
        late.bar = 0
        now([late])
        let low = model.metrics.height
        now([desk], tells: false)
        await wait(1.2)
        check(stands(on: desk) && model.metrics.height > low, "a menu bar that comes later still counts: from \(Int(low)) to \(Int(model.metrics.height)) points")
        now([laptop])
        panel.setFrameOrigin(CGPoint(x: 5000, y: -7000))
        await wait(1.2)
        check(stands(on: laptop), "pushed away by macOS, it comes back to its place")
        now([laptop])
        panel.orderOut(nil)
        await wait(1.2)
        check(stands(on: laptop), "left out after waking up, it comes back into view")

        // At rest again, so that nothing of this moves on in the next part.
        model.music.stop()
        await wait(3)
        await films()
    }

    /// With an app in full screen in front there is more to see: whether macOS really lets the window in. The test never
    /// makes one itself, because that would take the screen away from whoever works there.
    private func overRealFilm() async {
        guard await controller.isOverFilm() else { return print("  --    no app in full screen in front, so nothing to see there") }
        let panel = controller.panel
        controller.isInFront = { panel.isOnActiveSpace }
        controller.filmInFront = { [controller] in await controller.isOverFilm() }
        func shows() -> Bool {
            let all = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
            return panel.isOnActiveSpace && all.contains { $0[kCGWindowNumber as String] as? Int == panel.windowNumber }
        }
        check(!shows(), "a loose island is not over the app that fills the screen")
        for time in ["", ", also the second time"] {
            model.timer.onFinish(300, Date())
            await wait(0.6)
            check(shows(), "a timer that rings really shows over it" + time)
            model.alert.map { model.dismiss($0.id) }
            await wait(1)
            check(!shows(), "and really goes away again" + time)
        }
        controller.viewChanged()
        await wait(0.6)
        check(!panel.isVisible, "another app does not bring it back over the one that fills the screen")
        // From here on as if there were none.
        controller.isInFront = { true }
        controller.filmInFront = { false }
        controller.viewChanged()
        await wait(0.3)
        check(panel.isVisible, "and it is back as soon as nothing fills the screen")
    }

    /// Beside a notch it does not look for films at all. That has to begin as soon as it is a loose island on another screen.
    private func lidOverFilm(_ laptop: Display, _ desk: Display) async {
        let film = controller.film, panel = controller.panel, hides = model.preferences.hidesInFullScreen
        let real = (film.hidesMenuBar, film.front, film.windows, film.mainTop)
        defer { (film.hidesMenuBar, film.front, film.windows, film.mainTop) = real; model.preferences.hidesInFullScreen = hides; film.stop() }
        model.preferences.hidesInFullScreen = false
        film.mainTop = { 982 }
        film.front = { 1 }
        film.hidesMenuBar = { true }
        let whole = CGRect(x: desk.frame.minX, y: 982 - desk.frame.maxY, width: desk.frame.width, height: desk.frame.height)
        film.windows = { [(owner: pid_t(1), frame: whole)] }
        film.start()
        check(!film.isLooking && panel.isVisible, "beside a notch nothing looks for films")
        controller.displays = { [desk] }
        controller.screensChanged()
        check(film.isLooking && film.isThere && !panel.isVisible, "the lid closes, and a film is on the other screen: the loose island makes way at once")
        controller.displays = { [laptop] }
        controller.screensChanged()
        check(!film.isLooking && panel.isVisible, "the lid opens: back in the notch, and it stops looking")
    }

    /// A player that fills the screen without a space of its own.
    private func films() async {
        let film = controller.film, panel = controller.panel, floating = model.metrics.floating
        let real = (film.hidesMenuBar, film.front, film.windows, film.mainTop, model.preferences.hidesInFullScreen)
        defer { (film.hidesMenuBar, film.front, film.windows, film.mainTop, model.preferences.hidesInFullScreen) = real; film.look() }
        guard let screen = controller.display?.frame else { return check(false, "there is a screen") }
        var playing = false, window = CGRect(x: screen.minX, y: 982 - screen.maxY, width: screen.width, height: screen.height)
        let whole = window
        film.mainTop = { 982 }
        film.front = { 1 }
        film.hidesMenuBar = { playing }
        // The Dock always has a window over everything.
        film.windows = { [(owner: pid_t(2), frame: whole), (owner: pid_t(1), frame: window)] }
        model.preferences.hidesInFullScreen = false

        film.look()
        check(panel.isVisible, "a large window with the menu bar in sight is no film")
        playing = true
        film.look()
        check(panel.isVisible == !floating, floating ? "a loose island makes way for a film" : "beside a notch the island stays, unless someone wants that otherwise")
        model.preferences.hidesInFullScreen = true
        await wait(0.2)
        check(!panel.isVisible, "with Hide in Full Screen it goes away")
        move(0, 10)
        check(!model.hovering, "and what is not there does not notice the pointer")
        away()
        model.timer.onFinish(300, Date())
        await wait(0.2)
        check(panel.isVisible, "a timer that rings shows over the film")
        model.alert.map { model.dismiss($0.id) }
        await wait(0.2)
        check(!panel.isVisible, "and goes away again")
        controller.screensChanged()
        await wait(0.8)
        check(!panel.isVisible, "a screen that wakes up does not bring it back over the film")
        window.size.height -= 200
        film.look()
        check(panel.isVisible, "back when the film gets smaller")
        window = whole
        film.look()
        playing = false
        film.look()
        check(panel.isVisible, "and when it is over")
    }

    // MARK: Clicks beside it

    func beside() async {
        model.alert.map { model.dismiss($0.id) }
        playMusic()
        _ = startBuild()
        await wait(0.6)
        model.expand(.activity(IslandModel.musicID))
        await wait(0.6)
        // At the bottom of the player, where the lower page of a build has nothing.
        let spot = CGPoint(x: 0, y: model.geometry.y + model.geometry.height - 12)
        move(spot.x, spot.y)
        model.expand(.activity("task:build"))
        await wait(0.6)
        move(spot.x, spot.y)
        check(!model.geometry.contains(spot) || model.metrics.floating, "the page is smaller now")
        let outside = model.geometry.contains(spot) ? CGPoint(x: model.geometry.maxX - 4, y: spot.y) : spot
        move(outside.x, outside.y)
        guard !model.geometry.contains(outside), model.hovering else { return check(false, "the pointer still counts as on the island") }
        send(.leftMouseDown)
        send(.leftMouseUp)
        check(model.page == nil, "a click where a button was before closes the island")
        away()
        model.expand(.home)
        await wait(0.6)
        move(0, model.geometry.y + model.geometry.height - 4)
        send(.leftMouseDown)
        send(.leftMouseUp)
        check(model.page == .home, "a near miss on the island itself does not")
        model.collapse()
        away()
        model.music.stop()
        _ = command(.stop, "build")
        await wait(0.6)
    }
}
#endif
