import AppKit
import EilandCore
import Observation

/// The few choices that matter, in the order of the page. The menu calls them the same.
enum SetupChoice: CaseIterable {
    case sound, titles, levels, updates

    var symbol: String {
        switch self {
        case .sound: "waveform"
        case .titles: "play.rectangle.fill"
        case .levels: "speaker.wave.2.fill"
        case .updates: "arrow.down.circle.fill"
        }
    }
    var title: String {
        switch self {
        case .sound: tr("Bars Follow the Sound", "Balkjes volgen het geluid")
        case .titles: tr("Titles From Every App", "Titels uit elke app")
        case .levels: Duplicate.levels.name
        case .updates: tr("Update Automatically", "Werk automatisch bij")
        }
    }
    /// What it is and what it costs, on one line.
    var line: String {
        switch self {
        case .sound: tr("macOS asks first. Nothing is recorded or stored.", "macOS vraagt het eerst. Er wordt niets bewaard.")
        case .titles: tr("YouTube and Netflix too, but Apple may block it.", "Ook YouTube en Netflix. Apple kan dit blokkeren.")
        case .levels: tr("In the island, instead of the pop-up of macOS.", "Alleen in het eiland, zonder venster van macOS.")
        case .updates: tr("New versions from GitHub, without asking.", "Nieuwe versies van GitHub, zonder te vragen.")
        }
    }
    /// The whole story, for VoiceOver and for whoever lets the pointer rest on it.
    var story: String {
        switch self {
        case .sound:
            tr("The bars beside the music move with the sound itself. macOS asks permission for that. The sound is not recorded or stored.",
               "De balkjes naast de muziek bewegen mee met het geluid zelf. macOS vraagt daar toestemming voor. Het geluid wordt niet opgenomen of bewaard.")
        case .titles:
            tr("Shows the title and picture of YouTube, Netflix and other apps as well. Apple has no official way for this, so it can stop working after an update of macOS.",
               "Toont ook titel en plaatje van YouTube, Netflix en andere apps. Apple heeft hier geen officiële weg voor, dus het kan stoppen na een update van macOS.")
        case .levels:
            tr("The keys for volume and brightness show only in the island, instead of the pop-up of macOS.",
               "De toetsen voor volume en helderheid zie je alleen in het eiland, in plaats van het venster van macOS.")
        case .updates:
            tr("New versions come from GitHub and are put in place without asking.", "Nieuwe versies komen van GitHub en worden zonder vragen op hun plaats gezet.")
        }
    }
    static var failed: String { tr("This could not be turned on.", "Dit kon niet worden aangezet.") }
}

/// The page with those choices: where the keyboard is on it, and when it comes and goes by itself.
@MainActor @Observable
final class Setup {
    enum Stop: Equatable { case choice(SetupChoice), done }
    static let stops = SetupChoice.allCases.map(Stop.choice) + [.done]

    /// Where the keyboard is. nil: nobody uses it here.
    fileprivate(set) var stop: Stop?
    /// What was turned on here since the page opened.
    var turnedOn: Set<SetupChoice> = []
    @ObservationIgnored fileprivate var isOpen = false
    @ObservationIgnored fileprivate var cameByItself = Date.distantPast
    @ObservationIgnored fileprivate var coming: Task<Void, Never>?
    @ObservationIgnored fileprivate var staying: Task<Void, Never>?

    // Replaceable, because a test has less patience and must not depend on what is on the screen of this Mac.
    /// Something fills the screen, or the island is out of sight.
    @ObservationIgnored var isCovered: () -> Bool = { false }
    @ObservationIgnored var macOSAsks: () -> Bool = Setup.asks
    /// How often it looks, and how long it has to be quiet before this comes.
    @ObservationIgnored var pace = 1.0
    @ObservationIgnored var rest = (new: 2.0, updated: 10.0)
    /// After this long without anyone near it, the page goes.
    @ObservationIgnored var patience = 120.0
    /// Whoever was about to click somewhere when the page came by itself did not mean the page.
    static let surprise: TimeInterval = 1.5

    /// A question of macOS is on the screen, such as whether an app may use something. Only the names of the owners of
    /// the windows are read, which needs no permission.
    private static func asks() -> Bool {
        let askers: Set<String> = ["UserNotificationCenter", "SecurityAgent", "universalAccessAuthWarn", "CoreServicesUIAgent"]
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.contains { ($0[kCGWindowOwnerName as String] as? String).map(askers.contains) == true }
    }
}

extension IslandModel {
    // MARK: The choices

    func isOn(_ choice: SetupChoice) -> Bool {
        switch choice {
        case .sound: preferences.followsSound
        case .titles: preferences.readsEveryPlayer && preferences.isOn(.video) && !music.everyPlayer.gaveUp
        case .levels: preferences.takesLevels
        case .updates: preferences.updatesItself
        }
    }

    func choose(_ choice: SetupChoice, _ on: Bool) {
        if on { setup.turnedOn.insert(choice) } else { setup.turnedOn.remove(choice) }
        switch choice {
        case .sound: setFollowsSound(on)
        case .titles: setReadsEveryPlayer(on)
        case .levels:
            setLevels(on)
            // The switch says how it went, so there is no need for an alert about it when the page closes.
            for alert in alerts where alert.kind == .solved(.levels) || alert.kind == .status(.levelsFailed) { dismiss(alert.id) }
        case .updates: setUpdatesItself(on)
        }
    }

    /// Turned on here, but it went off again: there is no permission, or the keys are taken.
    func hasFailed(_ choice: SetupChoice) -> Bool { setup.turnedOn.contains(choice) && !isOn(choice) }

    // MARK: When the page comes

    /// Once: after the welcome the page itself, and for someone who had an older version an alert that opens it.
    func planSetup(isNew: Bool) {
        guard !preferences.sawSetup else { return }
        let setup = setup
        var moment = QuietMoment(seconds: isNew ? setup.rest.new : setup.rest.updated)
        setup.coming?.cancel()
        setup.coming = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(setup.pace), tolerance: .seconds(setup.pace / 2))
                // In the meantime someone may have found it in the menu.
                guard !Task.isCancelled, let self, !self.preferences.sawSetup else { return }
                guard moment.isHere(quiet: self.isQuiet, now: Date()) else { continue }
                guard isNew else { return self.tellSetup() }
                setup.cameByItself = Date()
                return self.expand(.setup)
            }
        }
    }

    /// Someone is at the Mac, and not busy with anything that this would be in the way of.
    var isQuiet: Bool {
        guard page == nil, alerts.isEmpty, offer == nil, !locked, !menuOpen, !hovering, !retreated, !mouseIsDown() else { return false }
        // A call in a browser has no name here, but it does use the microphone.
        guard tasks[Self.callID] == nil, privacy.microphoneUsers.isEmpty, !privacy.cameraInUse else { return false }
        if timer.isActive, case .focus = timer.kind { return false }
        return !isAway() && !setup.isCovered() && !setup.macOSAsks()
    }

    // MARK: When it goes

    /// Another page is open, or none.
    func setupTurned() {
        takeSetupKeys()
        guard setup.isOpen != (page == .setup) else { return }
        setup.isOpen = page == .setup
        setup.turnedOn = []
        setup.staying?.cancel()
        guard setup.isOpen else { return }
        preferences.sawSetup = true
        // The same question once more, as an alert, would be one too many.
        preferences.setAsked(.levels)
        for alert in alerts where alert.kind == .setup { dismiss(alert.id) }
        AccessibilityNotification.Announcement(tr("Set up Eiland", "Eiland instellen")).post()
        stay()
    }

    /// The other pages close when the pointer leaves. This one is there to read, and the pointer may be on its way to a
    /// question of macOS. So it stays until someone closes it, clicks somewhere else, or has no interest in it.
    private func stay() {
        let setup = setup, wasCovered = setup.isCovered(), wasCalling = tasks[Self.callID] != nil
        var alone = QuietMoment(seconds: setup.patience)
        setup.staying = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(setup.pace), tolerance: .seconds(setup.pace / 2))
                guard !Task.isCancelled, let self, self.page == .setup else { return }
                // A film or a call that begins now has nothing to do with it.
                if !wasCovered && setup.isCovered() || !wasCalling && self.tasks[Self.callID] != nil { return self.collapse() }
                let used = self.hovering || self.menuOpen || self.byKeyboard || NSWorkspace.shared.isVoiceOverEnabled || self.isAway() || setup.macOSAsks()
                if alone.isHere(quiet: !used, now: Date()) { return self.collapse() }
            }
        }
    }

    /// Whoever turned something on may have to answer macOS first, with clicks and keys that are not for the island.
    var holdsSetup: Bool { page == .setup && (!setup.turnedOn.isEmpty || setup.macOSAsks()) }

    /// Someone clicked beside the open island.
    func clickedBeside() {
        guard page == .setup else { return collapse() }
        // The keys go back to whatever they clicked on.
        byKeyboard = false
        if !holdsSetup, Date().timeIntervalSince(setup.cameByItself) > Setup.surprise { collapse() }
    }

    // MARK: With the keyboard

    /// Up, down and Tab are only taken while the keyboard is on this page.
    func takeSetupKeys() {
        let on = byKeyboard && page == .setup
        shortcut.takeSteps(on)
        if on != (setup.stop != nil) { setup.stop = on ? Setup.stops.first : nil }
    }

    /// To the next switch, and after the button back to the first.
    func stepSetup(_ by: Int) {
        guard let stop = setup.stop, let index = Setup.stops.firstIndex(of: stop) else { return }
        setup.stop = Setup.stops[(index + by + Setup.stops.count) % Setup.stops.count]
    }

    func pressSetup() {
        switch setup.stop {
        case .choice(let choice): choose(choice, !isOn(choice))
        case .done: collapse()
        case nil: break
        }
    }

    /// For VoiceOver, which does not follow the keys of the shortcut by itself.
    var setupSpoken: String {
        guard case .choice(let choice) = setup.stop else { return setup.stop == .done ? tr("Done", "Klaar") : tr("Set up Eiland", "Eiland instellen") }
        if hasFailed(choice) { return choice.title + ". " + SetupChoice.failed }
        return choice.title + ", " + (isOn(choice) ? tr("on", "aan") : tr("off", "uit")) + ". " + choice.story
    }
}
