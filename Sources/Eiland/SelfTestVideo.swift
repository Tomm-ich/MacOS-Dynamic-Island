#if DEBUG
import AppKit
import EilandCore

/// Part 23 of the self test: films, sites and other sound in the island, with players that do not exist, and pictures of
/// every state for part 10. Nothing here looks at what plays on this Mac, or presses pause for real.
extension SelfTest {
    private typealias Player = MusicController.Player

    private func still(_ colors: [NSColor], _ size: CGSize = CGSize(width: 480, height: 270)) -> NSImage {
        NSImage(size: size, flipped: false) { rect in
            NSGradient(colors: colors)!.draw(in: rect, angle: 50)
            NSColor(white: 1, alpha: 0.85).setFill()
            NSBezierPath(ovalIn: CGRect(x: rect.midX - 36, y: rect.midY - 36, width: 72, height: 72)).fill()
            return true
        }
    }

    private func film(_ title: String, _ maker: String, by app: String = Player.tv.rawValue, _ duration: Double = 5025, at position: Double = 1571,
                      playing: Bool = true, picture: NSImage? = nil, denied: Bool = false, kind: MusicController.Track.Kind = .video, can: [Int] = [4, 5, 24]) {
        model.music.simulate(.init(player: Player(rawValue: app), title: title, artist: maker, album: "", duration: duration, kind: kind),
                             playing: playing, position: position, artwork: picture, denied: denied, can: can)
    }

    private func sound(_ app: String, playing: Bool = true, denied: Bool = false, grip: MusicController.Playback.Grip = .works) {
        let player = Player(rawValue: app)
        model.music.simulate(.init(player: player, title: player.name, artist: "", album: "", duration: 0, kind: .sound),
                             playing: playing, position: 0, artwork: nil, denied: denied, grip: grip)
    }

    // MARK: Pictures

    func videoPages() async {
        let long = "An unreasonably long title that goes on and on, far past the edge of any island", safari = "com.apple.Safari"
        func open(_ name: String, _ play: () -> Void, then: () -> Void = {}) async {
            play()
            model.expand(.activity(IslandModel.musicID))
            then()
            await look("video-" + name)
            model.collapse()
        }
        await open("sound") { sound(safari) }
        await open("sound-pressed", { sound(safari) }, then: { sound(safari, playing: false, grip: .waiting) })
        await open("sound-paused", { sound(safari) }, then: { sound(safari, playing: false) })
        await open("sound-no-pause") { sound(safari, grip: .fails) }
        await open("sound-denied") { sound(Player.tv.rawValue, denied: true) }
        await open("tv") { film("The Lighthouse Keeper", "Northern Shores") }
        await open("tv-paused", { film("The Lighthouse Keeper", "Northern Shores") }, then: { film("The Lighthouse Keeper", "Northern Shores", playing: false) })
        await open("tv-poster") { film("The Lighthouse Keeper", "Northern Shores", picture: still([.systemTeal, .systemIndigo], CGSize(width: 200, height: 300))) }
        await open("quicktime") { film("Birthday 2019", "QuickTime Player", by: Player.quickTime.rawValue, 94, at: 31) }
        await open("site") { film("How a Violin Is Made, From Tree to Concert", "The Workshop", by: safari, 1284, at: 402, picture: still([.systemOrange, .systemBrown])) }
        await open("site-long") { film(long, long, by: safari, 3 * 3600 + 725, at: 7200, picture: still([.systemOrange, .systemBrown])) }
        await open("site-live") { film("Harbour Webcam", "Live From the Bay", by: safari, 0, picture: still([.systemBlue, .systemCyan])) }
        await open("site-no-seek") { film("How a Violin Is Made", "The Workshop", by: safari, 1284, at: 402, can: []) }
        await open("site-song") { film("Red Lights", "Maximum Love", by: safari, 205, at: 56, picture: still([.systemPink, .systemPurple]), kind: .song) }

        // Closed: the icon of the app, or the picture of the film, and the bars. And as a circle beside something else.
        func closed(_ name: String) async { await snap("video-closed-" + name, on: [.light, .dark]) }
        sound(safari)
        await closed("sound")
        film("How a Violin Is Made", "The Workshop", by: safari, picture: still([.systemOrange, .systemBrown]))
        await closed("site")
        film("The Lighthouse Keeper", "Northern Shores", playing: false)
        await closed("tv-paused")
        model.timer.start(272)
        model.expand(.activity(IslandModel.timerID))
        model.collapse()
        await closed("circle")
        model.timer.cancel()
        // Out of sight, but still there in the overview.
        film("The Lighthouse Keeper", "Northern Shores")
        model.hide(IslandModel.musicID)
        model.expand(.home)
        await look("video-home")
        model.collapse()
        model.restoreHidden()
        await wait(0.6)

        await smooth("strip-to-film") { model.expand(.activity(IslandModel.musicID)) }
        await smooth("film-to-strip") { model.collapse() }
        sound(safari)
        model.expand(.activity(IslandModel.musicID))
        await wait(0.8)
        await smooth("sound-to-film") { film("How a Violin Is Made", "The Workshop", by: safari, picture: still([.systemOrange, .systemBrown])) }
        await smooth("film-to-sound") { sound(safari) }
        model.collapse()
        model.music.stop()
        await wait(0.5)
    }

    // MARK: Part 23

    private func says(_ state: String, _ title: String, _ maker: String = "", _ duration: Double, _ position: Double) -> ScriptRunner.Result {
        func text(_ text: String) -> ScriptRunner.Value { .init(text: text) }
        return .list([text(state), text(title), text(maker), text(""), .init(number: duration), .init(number: position), text(""), text(""), text(""), text("")])
    }

    func video() async {
        let music = model.music, safari = "com.apple.Safari", tv = Player.tv.rawValue
        model.alert.map { model.dismiss($0.id) }
        music.startOver()
        var pressed: [MediaKeys.Command] = [], said: [String] = [], loud: Set<String> = []
        // The film that TV would play: what it is asked, it does.
        var state = "stopped", place = 0.0, allowed = ScriptRunner.Permission.granted
        music.press = { pressed.append($0) }
        music.isRunning = { _ in true }
        music.permission = { _, _ in allowed }
        music.run = { script in
            let words = script.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            guard !script.contains("return") else {
                return state == "stopped" ? .list([.init(text: state)]) : self.says(state, "The Lighthouse Keeper", "Northern Shores", 5025, place)
            }
            said.append(words.count > 3 ? words[3] : "")
            if words.contains("pause") { state = "paused" } else if words.contains("play") { state = "playing" }
            if let jump = words.first(where: { $0.hasPrefix("set player position to ") }) { place = Double(jump.split(separator: " ").last ?? "") ?? 0 }
            return .item(.init())
        }
        music.sounds.kindOf = { $0 == safari ? .web : $0 == tv ? .film : nil }
        music.sounds.active = { loud.map { SoundProcess(object: 0, pid: 1, app: $0, plays: true, records: false) } }
        func hear(_ apps: Set<String>) { loud = apps; music.sounds.look() }
        music.followVideo(true)
        defer {
            music.followVideo(false)
            music.startOver()
            music.sounds.active = { [] }
        }

        // A site.
        hear([safari, "com.example.game"])
        await wait(0.6)
        check(model.presentation == .idle, "a short sound is not worth showing")
        await wait(1.6)
        check(model.presentation == .compact(IslandModel.musicID) && music.track?.kind == .sound, "a site that goes on playing is")
        check(model.soundApp == safari, "the island knows whose sound it shows")
        await press(0, 10)
        await wait(0.8)
        check(model.page == .activity(IslandModel.musicID), "a click opens it")
        await snap("video-site")
        let left = -model.geometry.width / 4, y = top + 120
        await press(left, y)
        check(pressed == [.pause] && !music.isPlaying && !music.takesPress, "pause goes to macOS, and until it is quiet there is no play: \(pressed)")
        await snap("video-site-pressed", settle: 0.3)
        hear([])
        await wait(0.2)
        check(music.takesPress && !music.isPlaying, "quiet, so now it can go on")
        await wait(2.3)
        check(music.track != nil, "a pause stays in view")
        await press(left, y)
        check(pressed == [.pause, .play] && music.isPlaying, "and play goes on")
        hear([safari])
        await wait(0.2)
        check(music.takesPress, "it can be heard again")
        await wait(1.8)
        music.gripTime = (0.6, 0.6, 0.6)
        await press(left, y)
        await wait(1)
        check(music.isPlaying && !music.hasButton, "when the key went to another app, the button goes away")
        await snap("video-site-other")
        hear([])
        await wait(1)
        check(music.track != nil, "a film that loads stays")
        await wait(1.6)
        check(music.track == nil && model.page == nil, "and after two seconds of silence it is over")

        // TV, with the buttons of a film.
        (state, place) = ("playing", 1571)
        hear([tv])
        await wait(2)
        check(music.track?.title == "The Lighthouse Keeper" && music.track?.kind == .video, "TV tells its title")
        model.expand(.activity(IslandModel.musicID))
        await wait(0.8)
        let row = top + 143
        await press(-73, row)
        check((1555...1570).contains(place) && abs(music.position(at: Date()) - place) < 4, "ten seconds back: \(Int(place))")
        let there = place
        await press(73, row)
        check((9...14).contains(place - there), "ten seconds forward: \(Int(place))")
        await press(0, row)
        check(said.last == "pause" && !music.isPlaying, "and pause")
        await snap("video-tv-paused")

        // Two at once.
        await press(0, row)
        await wait(0.6)
        check(said.last == "play" && music.isPlaying, "and play again")
        model.collapse()
        hear([tv, safari])
        await wait(2)
        check(model.soundApp == safari, "whoever started last shows")
        model.swipe(.left)
        await wait(0.5)
        check(model.stack.hidden == [IslandModel.musicID], "that one can be swiped away")
        hear([tv])
        await wait(2.6)
        check(model.soundApp == tv && model.stack.hidden.isEmpty, "when it stops, the film is back")
        // In view itself, it steps aside.
        model.playerInFront.frontApp = { (tv, 1) }
        model.playerInFront.hasWindow = { _ in true }
        model.playerMoved()
        check(model.stack.primary == nil, "a film steps aside while its own app is in view")
        model.playerInFront.frontApp = { nil }
        model.playerMoved()
        check(model.stack.primary == IslandModel.musicID, "and comes back")

        // Not allowed: then it is an app like any other.
        state = "stopped"
        hear([])
        await wait(2.6)
        (state, allowed) = ("playing", .denied)
        hear([tv])
        await wait(2)
        check(music.track?.kind == .sound && music.controlDenied && music.takesPress, "without permission TV is just an app that plays")
        hear([])
        await wait(2.6)
        check(music.track == nil, "all is quiet")

        await titles()
        videoInTheMenu()
    }

    /// The helper of macOS, for real. It is only asked about an app that does not exist, so it has nothing to tell.
    private func titles() async {
        let every = EveryPlayer(), pretend = ProcessInfo.processInfo.environment["EILAND_PRETEND_PLAYER"]
        var news: [NowPlaying] = []
        every.onNews = { news.append($0) }
        every.follow([pretend ?? "local.eiland.nobody"])
        for _ in 0..<50 where news.isEmpty { await wait(0.1) }
        check(every.isRunning && every.failures == 0, "the helper runs")
        check(news.first.map { $0.app == pretend } == true, "and has nothing to say about someone who is not there: \(news.count)")
        if pretend != nil {
            for new in news { print("       ", new.title ?? "-", new.artist ?? "-", new.length, new.playing ?? false, new.can ?? [], new.picture?.count ?? 0) }
        }
        every.follow([])
        check(!every.isRunning, "without anyone to follow it stops")
        await wait(2.5)
        check(!Self.hasHelper(), "and is really gone")
    }

    private static func hasHelper() -> Bool {
        let list = Process(), out = Pipe()
        list.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        list.arguments = ["-P", "\(getpid())", "osascript"]
        list.standardOutput = out
        try? list.run()
        return !out.fileHandleForReading.readDataToEndOfFile().isEmpty
    }

    private func videoInTheMenu() {
        let name = tr("Titles From Every App", "Titels uit elke app")
        func item() -> NSMenuItem? { controller.menu().items.first { $0.title == "Live Activities" }?.submenu?.items.first { $0.title == name } }
        func choose() { item().map { _ = $0.target?.perform($0.action) } }
        let was = model.preferences.readsEveryPlayer
        defer { model.setReadsEveryPlayer(was); UserDefaults.standard.removeObject(forKey: "everyPlayer") }
        model.setReadsEveryPlayer(false)
        check(item()?.state == .off, "titles from every app are off")
        choose()
        check(model.preferences.readsEveryPlayer && item()?.state == .on, "until someone turns them on")
        model.preferences.toggle(.video)
        check(item()?.isEnabled == false, "without video there is nothing to read")
        model.preferences.toggle(.video)
    }
}
#endif
