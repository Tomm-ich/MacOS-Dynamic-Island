#if DEBUG
import EilandCore
import Foundation

/// Part 9: the island makes way for the menus, and asks the icons for room. It does not touch the icons of this Mac;
/// `scripts/probe-icons.sh` does that.
extension SelfTest {
    func besideTheMenus() async {
        model.alert.map { model.dismiss($0.id) }
        away()
        var menu = false
        controller.menuRetreat.menuIsOpen = { menu }
        let y = model.metrics.barHeight / 2, notch = model.metrics.width / 2
        var left: CGFloat { model.bubbles.indices.map { model.bubbleRect($0).minX }.reduce(model.geometry.minX, min) }
        var shows: Bool { if case .compact = model.presentation { true } else { false } }

        func start(_ id: String) {
            var command = Command(.start)
            command.id = id
            command.title = id
            _ = model.handle(command)
        }

        // A bare notch has no icons near it. A loose pill is always there, and wants no more than itself.
        let least = model.metrics.floating ? IconNeed(right: notch + 8, left: notch + 8) : nil
        check(model.iconNeed == least, "icons stay where they are while nothing shows")
        model.screenUnlocked()
        check(model.alert?.kind == .unlocked && model.iconNeed == least, "also when the Mac is unlocked")
        model.alert.map { model.dismiss($0.id) }
        let pill = CGRect(x: -notch, y: 0, width: notch * 2, height: model.metrics.barHeight), before = shot()?.covered(pill) ?? 0
        move(-notch - 40, y)
        await wait(0.5)
        // A loose pill may stand on a menu, also when it shows nothing.
        let floating = model.metrics.floating
        check(model.retreated == floating && model.isGone == floating, floating ? "a bare pill goes away for a menu" : "nothing to make way for while nothing shows")
        await wait(0.3)
        if floating {
            move(0, y)
            check(controller.panel.ignoresMouseEvents, "and what is under it can be clicked")
            let after = shot()?.covered(pill)
            check(before > 5000 && after == 0, "nothing of it is left: \(before) and then \(after ?? -1)")
        }
        away()
        await wait(0.8)
        check(!model.isGone && !model.retreated && shot()?.covered(pill) == before, "and it comes back")

        start("one")
        await wait(0.1)
        let one = model.iconNeed
        check(one.map { $0.right > notch + 38 && !$0.coversButton } == true, "one activity asks for one side")
        start("two")
        await wait(0.1)
        let two = model.iconNeed
        check((two?.right ?? 0) > (one?.right ?? 0) + 20, "a circle asks for more")
        check(shows && model.bubbles.count == 1, "both show")

        move(left - 40, y)
        await wait(0.15)
        check(!model.retreated, "not for a pointer that passes by")
        await wait(0.3)
        check(model.retreated && model.presentation == .idle && model.bubbles.isEmpty, "makes way for a pointer at rest beside it")
        check(model.iconNeed == two, "the icons do not notice")
        save(picture(), "retreated")
        away()
        await wait(0.3)
        check(model.retreated, "waits a moment")
        await wait(0.5)
        check(shows && model.bubbles.count == 1, "and comes back")

        move(left - 200, y)
        await wait(0.5)
        check(!model.retreated, "not for a pointer further away")
        controller.menuRetreat.mouseDown()
        check(model.retreated, "but at once for a press there")
        menu = true
        away()
        await wait(1)
        check(model.retreated, "stays away while a menu is open")
        menu = false
        await wait(0.8)
        check(!model.retreated && shows, "comes back when the menu is closed")

        move(left - 60, y)
        await wait(0.1)
        move(left + 10, y)
        await wait(0.6)
        check(!model.retreated && model.hovering, "never for a pointer on the island itself")
        controller.menuRetreat.mouseDown()
        check(!model.retreated, "nor for a press on it")

        model.expand(.home)
        await wait(0.1)
        check(model.iconNeed?.coversButton == true && model.iconNeed!.right > (one?.right ?? 0), "an open island asks for room over its whole width")
        move(-notch - 300, y)
        await wait(0.4)
        check(!model.retreated, "an open island does not retreat")
        model.collapse()
        model.preferences.makesRoom.toggle()
        check((model.iconNeed == nil) != model.preferences.makesRoom, "the switch in the menu works")
        model.preferences.makesRoom.toggle()
        away()
        for id in ["one", "two"] { model.remove("task:" + id) }
        await wait(0.3)
        check(model.iconNeed == least, "and the icons may come back")
    }
}
#endif
