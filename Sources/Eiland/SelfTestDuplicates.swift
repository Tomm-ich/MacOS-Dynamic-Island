#if DEBUG
import AppKit
import EilandCore

/// Part 13 of the self test: what macOS shows as well. Never opens System Settings, and never reads how this Mac is set up.
extension SelfTest {
    func duplicates() async {
        let watch = model.duplicates, preferences = model.preferences
        let kept = UserDefaults.standard.stringArray(forKey: "askedAbout")
        defer { UserDefaults.standard.set(kept, forKey: "askedAbout") }
        var shown: Bool? = true, opened: [String] = []
        watch.system = .init(majorVersion: 27, minorVersion: 3, patchVersion: 0)
        watch.showsPlayer = { shown }
        watch.openSettings = { opened.append($0.absoluteString) }
        func asks(_ duplicate: Duplicate) -> Bool { model.alert?.kind == .duplicate(duplicate) }
        func quiet() async { model.collapse(); while let alert = model.alert { model.dismiss(alert.id) }; away(); await wait(0.5) }

        // Nothing to ask when macOS keeps quiet, or never showed it.
        for state in [false, nil] as [Bool?] {
            preferences.forgetAsked()
            shown = state
            model.offer(.music, after: 0.1)
            await wait(0.4)
            check(model.alert == nil, "no question when the switch is \(state.map { $0 ? "on" : "off" } ?? "unknown")")
        }
        watch.system = .init(majorVersion: 26, minorVersion: 4, patchVersion: 0)
        shown = true
        model.offer(.music, after: 0.1)
        model.offer(.headphones, after: 0.1)
        await wait(0.4)
        check(model.alert == nil, "no question on a macOS that does not show it")
        watch.system = .init(majorVersion: 27, minorVersion: 3, patchVersion: 0)

        // Music: asks, explains, opens the right page, and notices that it is off.
        model.offer(.music, after: 0.1)
        await wait(0.5)
        check(asks(.music), "asks about the song in the menu bar")
        await snap("asks-music")
        await press(0, row + 20)
        check(model.page == .duplicate(.music), "a click explains it")
        await snap("advice-music", on: [.light, .dark])
        await press(90, adviceButtons)
        check(opened == ["x-apple.systempreferences:com.apple.ControlCenter-Settings.extension"], "the blue button opens the page with the switch")
        check(model.page == nil, "and the island closes")
        away()
        await wait(1.2)
        check(model.alert == nil, "says nothing as long as the switch is on")
        shown = false
        await wait(1.4)
        check(model.alert?.kind == .solved(.music), "says so when the switch goes off")
        await snap("solved")
        await quiet()
        shown = true
        // Two questions at once do not get in each other's way.
        preferences.forgetAsked()
        model.offer(.headphones, after: 0.1)
        model.offer(.music, after: 0.2)
        await wait(0.5)
        check(model.alerts.map(\.kind) == [.duplicate(.headphones), .duplicate(.music)], "both questions come")
        while let alert = model.alert { model.dismiss(alert.id) }
        preferences.forgetAsked()
        model.settle(.music)
        opened = []
        await quiet()
        model.offer(.music, after: 0.1)
        await wait(0.4)
        check(model.alert == nil, "asks only once")

        shown = false
        await wait(1.2)
        await quiet()
        shown = true
        preferences.forgetAsked()
        // AirPods: after their own alert, and never for other headphones.
        opened = []
        model.audio.onConnected("Living room", "headphones", false)
        await wait(1.4)
        check(model.alerts.count == 1, "no question about a speaker")
        await quiet()
        model.audio.onConnected("AirPods Pro", "airpods.pro", false)
        await wait(1.4)
        check(model.alerts.count == 2 && !asks(.headphones), "the AirPods themselves come first")
        model.alert.map { model.dismiss($0.id) }
        await wait(0.4)
        check(asks(.headphones), "then the question about their pop-up")
        await snap("asks-headphones")
        await press(0, row + 20)
        await snap("advice-headphones", on: [.light, .dark])
        await press(-90, adviceButtons)
        check(model.page == nil && opened.isEmpty, "the grey button leaves it as it is")
        await quiet()
        model.settle(.headphones)
        check(opened == ["x-apple.systempreferences:com.apple.BluetoothSettings"], "the way to the AirPods is right")

        // In the menu, with a check mark for what is only in the island.
        func item(_ duplicate: Duplicate) -> NSMenuItem? {
            controller.menu().items.first { $0.title == tr("Only in the Island", "Alleen in het eiland") }?.submenu?.items.first { $0.title.hasPrefix(duplicate.name) }
        }
        check(item(.music)?.state == .off && item(.headphones)?.state == .off, "the menu shows what macOS shows as well")
        shown = false
        check(item(.music)?.state == .on, "with a check mark when it no longer does")
        watch.system = .init(majorVersion: 15, minorVersion: 0, patchVersion: 0)
        check(item(.music) == nil && item(.headphones) == nil, "and nothing on an older macOS")
        await quiet()
    }

    func levels() async {
        let keyboard = model.levels, audio = model.audio, device: UInt32 = 4_000_000_001
        let kept = UserDefaults.standard.object(forKey: "levelKeys"), asked = UserDefaults.standard.stringArray(forKey: "askedAbout")
        defer { UserDefaults.standard.set(kept, forKey: "levelKeys"); UserDefaults.standard.removeObject(forKey: "keysAreOut"); UserDefaults.standard.set(asked, forKey: "askedAbout") }
        // A keyboard, a helper and speakers that do not exist.
        var turned: [Set<LevelKey>] = [], helpers: [Process] = [], volume: Double? = 0.5, muted: Bool? = false
        keyboard.turn = { turned.append($0); return $0.isEmpty ? 0 : 2 }
        keyboard.startHelper = {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sleep")
            process.arguments = ["120"]
            try? process.run()
            helpers.append(process)
            return process
        }
        audio.output = { device }
        audio.readVolume = { _ in volume }
        audio.writeVolume = { volume = $1; return true }
        audio.isMuted = { _ in muted }
        audio.writeMute = { muted = $1; return true }
        audio.isWireless = { _ in false }
        audio.outputChanged(announce: false)
        func shown() -> Level? { if case .level(let level) = model.alert?.kind { level } else { nil } }
        func tap(_ key: LevelKey, _ modifier: Int = 0) { keyboard.pressed(key.rawValue * 8 + modifier, down: true); keyboard.pressed(key.rawValue * 8 + modifier, down: false) }

        // Turning it on: only with someone who will give the keys back.
        let works = keyboard.startHelper
        keyboard.startHelper = { nil }
        model.setLevels(true)
        check(keyboard.keys.isEmpty && !model.preferences.takesLevels && !turned.contains { !$0.isEmpty }, "without a helper the keys stay with macOS")
        check(model.alert?.kind == .status(.levelsFailed), "and the island says so")
        await snap("levels-failed")
        model.alert.map { model.dismiss($0.id) }
        keyboard.startHelper = works
        model.expand(.duplicate(.levels))
        await wait(0.6)
        await snap("advice-levels", on: [.light, .dark])
        await press(90, adviceButtons)
        check(keyboard.keys.isSuperset(of: LevelKey.volume) && model.preferences.takesLevels, "the blue button turns it on")
        check(turned.last?.isSuperset(of: LevelKey.volume) == true && helpers.count == 1 && helpers[0].isRunning, "with a helper that is ready")
        check(model.alert?.kind == .solved(.levels), "and the island says so too")
        away()
        model.alert.map { model.dismiss($0.id) }
        await wait(0.5)

        // The keys.
        tap(.volumeUp)
        check(volume == 0.5625 && shown()?.value == 0.5625, "one step louder: \(volume ?? -1)")
        let first = model.alert?.id
        await snap("volume", settle: 0.85, on: [.light, .dark])
        tap(.volumeDown)
        tap(.volumeDown)
        check(volume == 0.4375 && model.alert?.id == first && model.alerts.count == 1, "the same bar goes down again")
        tap(.volumeUp, 5)
        check(volume == 0.453125, "a small step with Option and Shift: \(volume ?? -1)")
        tap(.mute)
        check(muted == true && shown()?.off == true, "silent")
        audio.muteChanged()
        check(model.alerts.count == 1, "without a second alert about it")
        await snap("volume-silent", settle: 0.85)
        tap(.volumeUp)
        check(muted == false && volume == 0.5 && shown()?.off == false, "louder also turns the sound on again: \(volume ?? -1)")
        await wait(2)
        check(model.alert == nil, "gone soon after the last key")

        // Held down: goes on, and stops when you let go.
        volume = 0.25
        keyboard.pressed(LevelKey.volumeUp.rawValue * 8, down: true)
        await wait(NSEvent.keyRepeatDelay + 0.7)
        keyboard.pressed(LevelKey.volumeUp.rawValue * 8, down: false)
        let there = volume ?? 0
        await wait(0.6)
        let held = volume ?? 0
        check(there > 0.4 && held - there < 0.11 && held * 16 == (held * 16).rounded(), "a held key goes on until you let go, up to a whole step: \(held)")

        // Something without a volume or a mute of its own.
        muted = nil
        tap(.mute)
        check(volume == 0 && shown()?.off == true, "no mute: all the way down")
        tap(.mute)
        check(volume == held && shown()?.off == false, "and back to where it was")
        volume = nil
        tap(.volumeUp)
        check(shown() != nil && shown()?.value == nil, "a screen with its own volume says so")
        await snap("volume-none", settle: 0.85)
        (volume, muted) = (0.5, false)

        // On another device the old level means nothing.
        (volume, muted) = (0.9, nil)
        tap(.mute)
        let other: UInt32 = 4_000_000_002
        audio.output = { other }
        volume = 0.25
        tap(.volumeDown)
        check(volume == 0.1875, "after a change of device it goes on from there: \(volume ?? -1)")
        (volume, muted) = (0.5, false)

        // Not over what is open, and the timer goes first. The sound itself does change.
        model.expand(.home)
        tap(.volumeUp)
        check(model.page == .home && volume == 0.5625, "an open island stays open")
        model.collapse()
        await wait(0.4)
        check(model.alert == nil, "and nothing comes after it")

        // Other news waits, and comes back.
        model.accessories.onConnected("Keyboard", "keyboard.fill")
        await wait(0.3)
        tap(.volumeDown)
        check(shown() != nil && model.alerts.count == 2, "the volume goes before other news")
        await wait(2)
        check(shown() == nil && model.alerts.count == 1, "which then comes back")
        model.alert.map { model.dismiss($0.id) }

        // The keys go back for the lock screen, for another user, and when it is turned off.
        model.screenLocked()
        check(keyboard.keys.isEmpty && turned.last == [], "behind the lock screen macOS has its keys")
        model.screenUnlocked()
        check(!keyboard.keys.isEmpty && turned.last?.isEmpty == false, "and after unlocking the island has them again")
        await wait(0.3)
        check(helpers.filter(\.isRunning).count == 1, "always one helper")
        helpers.last?.terminate()
        await wait(0.5)
        check(keyboard.keys.isEmpty && turned.last == [], "a helper that disappears takes the keys along")
        // No keyboard for a while, such as a wireless one that sleeps.
        let turning = keyboard.turn
        keyboard.turn = { turned.append($0); return 0 }
        model.screenLocked()
        model.screenUnlocked()
        check(keyboard.keys.isEmpty && model.preferences.takesLevels && !model.preferences.keysAreOut, "without a keyboard the choice stays")
        keyboard.turn = turning
        model.accessories.onAnything()
        await wait(0.6)
        check(!keyboard.keys.isEmpty && model.preferences.keysAreOut, "and it begins when there is one")
        model.setLevels(false)
        check(!model.preferences.keysAreOut, "knows that the keys are back")
        check(keyboard.keys.isEmpty && turned.last == [] && !model.preferences.takesLevels, "turned off, macOS has its keys")
        await wait(0.3)
        check(!helpers.contains(where: \.isRunning), "and no helper stays behind")
        while let alert = model.alert { model.dismiss(alert.id) }
    }

    /// The middle of the two buttons.
    private var adviceButtons: CGFloat { row + 74 + 14 + 18 }
}
#endif
