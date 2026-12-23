import EilandCore
import XCTest
@testable import Eiland

/// Films, sites and other sound, with players and answers that are made up.
@MainActor
final class VideoTests: XCTestCase {
    private typealias Player = MusicController.Player
    private var folder: URL!
    private static let keys = ["disabledFeatures", "newSongs", "everyPlayer"]
    private let safari = "com.apple.Safari", podcasts = "com.apple.podcasts"

    /// What the pretended Mac does.
    private var pressed: [MediaKeys.Command] = []
    private var scripts: [String] = []
    private var answers: [Player: ScriptRunner.Result] = [:]
    private var permission: [Player: ScriptRunner.Permission] = [:]
    private var questions: [Player] = []
    private var running: Set<String> = []

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("eiland-\(UUID().uuidString)")
        Self.keys.forEach(UserDefaults.standard.removeObject)
        running = [safari, podcasts, Player.tv.rawValue, Player.vlc.rawValue, Player.quickTime.rawValue, Player.spotify.rawValue]
    }
    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
        Self.keys.forEach(UserDefaults.standard.removeObject)
    }

    private func model() -> IslandModel {
        let model = IslandModel(folder: folder), music = model.music
        model.muted = true
        model.levels.turn = { _ in 1 }
        model.levels.register = { _ in true }
        model.shortcut.register = { _, _ in nil }
        model.isAway = { false }
        model.playerInFront.frontApp = { nil }
        Duplicate.allCases.forEach(model.preferences.setAsked)
        model.firstIcon = 400
        music.press = { [unowned self] in pressed.append($0) }
        music.isRunning = { [unowned self] in running.contains($0.rawValue) }
        music.permission = { [unowned self] player, ask in
            if ask { questions.append(player) }
            return permission[player] ?? .granted
        }
        music.run = { [unowned self] script in
            guard script.contains("return") else { scripts.append(script); return .item(.init()) }
            return Player.films.first { script.contains($0.rawValue) }.flatMap { answers[$0] } ?? .failed(-1)
        }
        music.sounds.active = { _ in [] }
        music.sounds.kindOf = { $0 == "com.apple.podcasts" ? .podcast : .web }
        // Says nothing of use until its pipe closes: the tests answer for it.
        music.everyPlayer.command = ("/bin/cat", [])
        model.wire()
        // What really plays on this Mac has nothing to do with it.
        model.privacy.onSound = { _ in }
        music.followVideo(true)
        return model
    }

    private func film(_ state: String, _ title: String, _ maker: String = "", _ duration: Double = 600, _ position: Double = 0) -> ScriptRunner.Result {
        func text(_ text: String) -> ScriptRunner.Value { .init(text: text) }
        return .list([text(state), text(title), text(maker), text(title), .init(number: duration), .init(number: position), text(""), text(""), text(""), text("")])
    }

    private func comes(_ what: String, within seconds: Double = 10, _ happened: () -> Bool) async {
        let start = Date()
        while !happened(), Date().timeIntervalSince(start) < seconds { try? await Task.sleep(for: .seconds(0.02)) }
        XCTAssertTrue(happened(), what)
    }
    private func pass(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    /// They play, and can all be heard.
    private func hear(_ apps: [String], on model: IslandModel) { model.music.heard(apps, sounding: Set(apps)) }

    private func spotify(_ title: String, playing: Bool = true, on model: IslandModel) {
        model.music.received(["Player State": playing ? "Playing" : "Paused", "Name": title, "Artist": "Someone", "Duration": 200_000 as NSNumber], from: .spotify)
    }

    private func withSpotify() -> IslandModel {
        let model = model()
        model.music.startDeaf()
        return model
    }

    // MARK: Any app

    func testASiteShowsItsAppAndNothingMadeUp() {
        let model = model()
        hear([safari], on: model)
        XCTAssertEqual(model.stack.primary, IslandModel.musicID)
        XCTAssertEqual(model.music.track?.kind, .sound)
        XCTAssertEqual(model.music.track?.duration, 0)
        XCTAssertEqual(model.music.icon, safari)
        XCTAssertEqual(model.soundApp, safari)
        XCTAssertEqual(model.name(of: IslandModel.musicID), model.music.track?.title)
        XCTAssertFalse(model.music.canSeek)
        XCTAssertTrue(questions.isEmpty, "that needs no permission")
        hear([], on: model)
        XCTAssertNil(model.music.track)
        XCTAssertNil(model.soundApp)
        XCTAssertFalse(model.stack.contains(IslandModel.musicID))
    }

    func testPauseIsCheckedAndOnlyThenThereIsPlay() async {
        let model = model(), music = model.music
        hear([safari], on: model)
        music.playPause()
        XCTAssertEqual(pressed, [.pause])
        XCTAssertFalse(music.isPlaying, "answers at once")
        XCTAssertFalse(music.takesPress, "but offers no play yet")
        music.playPause()
        XCTAssertEqual(pressed, [.pause])
        // Quiet, but not yet gone.
        music.heard([safari], sounding: [])
        XCTAssertTrue(music.takesPress)
        hear([], on: model)
        XCTAssertNotNil(music.track, "what was paused here stays in view")
        music.playPause()
        XCTAssertEqual(pressed, [.pause, .play])
        XCTAssertTrue(music.isPlaying)
        music.heard([], sounding: [safari])
        XCTAssertTrue(music.takesPress)
    }

    func testAPauseThatDidNotHelpTakesTheButtonAway() async {
        let model = model(), music = model.music
        music.gripTime = (0.1, 0.1, 0.1)
        hear([safari], on: model)
        music.playPause()
        await comes("the button goes") { !music.hasButton }
        XCTAssertTrue(music.isPlaying, "it still plays")
        hear([], on: model)
        XCTAssertNil(music.track)
        hear([safari], on: model)
        XCTAssertTrue(music.hasButton, "it starts anew")
    }

    func testGoingOnOverThereIsPlaying() {
        let model = model(), music = model.music
        hear([safari], on: model)
        music.playPause()
        music.heard([safari], sounding: [])
        XCTAssertFalse(music.isPlaying)
        hear([safari], on: model)
        XCTAssertTrue(music.isPlaying)
    }

    /// Music plays, and a site begins that is no player for macOS. So the key for pause goes to the music.
    func testMusicThatStoppedByAccidentGoesOn() async {
        for answer in [ScriptRunner.Permission.granted, .denied] {
            let model = withSpotify(), music = model.music
            permission[.spotify] = answer
            music.gripTime = (0.3, 0.3, 0.3)
            (pressed, scripts) = ([], [])
            spotify("A", on: model)
            hear([safari], on: model)
            XCTAssertEqual(music.track?.player.rawValue, safari)
            music.playPause()
            spotify("A", playing: false, on: model)
            if answer == .granted {
                await comes("the music goes on") { self.scripts.contains { $0.contains(Player.spotify.rawValue) && $0.contains("play") } }
                XCTAssertEqual(pressed, [.pause])
            } else {
                await comes("without permission with the key") { self.pressed == [.pause, .play] }
                XCTAssertEqual(scripts, [])
            }
            await comes("the button that does not help goes") { !music.hasButton }
            spotify("A", on: model)
            // Whoever pauses the music later on means the music.
            (pressed, scripts) = ([], [])
            hear([], on: model)
            XCTAssertEqual(music.track?.player, .spotify)
            XCTAssertTrue(music.isPlaying)
            spotify("A", playing: false, on: model)
            XCTAssertFalse(music.isPlaying)
            await pass(0.1)
            XCTAssertEqual(pressed, [])
            XCTAssertEqual(scripts, [])
            music.stop()
        }
    }

    func testPlayNeverStartsAnotherApp() async {
        let model = withSpotify(), music = model.music
        music.gripTime = (5, 5, 5)
        hear([safari], on: model)
        music.playPause()
        hear([], on: model)
        // The browser was quit.
        running.remove(safari)
        music.playPause()
        XCTAssertEqual(pressed, [.pause])
        XCTAssertNil(music.track)

        // The site was closed, and macOS gives play to whoever played before that.
        running.insert(safari)
        hear([safari], on: model)
        music.playPause()
        hear([], on: model)
        music.playPause()
        XCTAssertEqual(pressed, [.pause, .pause, .play])
        spotify("Not asked for", on: model)
        XCTAssertNil(music.track)
        await comes("it is stopped at once") { self.scripts.contains { $0.contains(Player.spotify.rawValue) && $0.contains("pause") } }
        // Whoever starts it for real gets it.
        spotify("Asked for", on: model)
        XCTAssertEqual(music.track?.title, "Asked for")
        music.stop()
    }

    func testNothingToHearAfterPlayIsTheEnd() async {
        let model = model(), music = model.music
        music.gripTime = (5, 0.1, 0.1)
        hear([safari], on: model)
        music.playPause()
        hear([], on: model)
        music.playPause()
        await comes("it goes away") { music.track == nil }
    }

    func testSwitchedOff() {
        let model = model()
        hear([safari], on: model)
        model.toggle(.video)
        XCTAssertNil(model.music.track)
        XCTAssertFalse(model.stack.contains(IslandModel.musicID))
        hear([safari], on: model)
        XCTAssertNil(model.music.track)
        model.toggle(.video)
        hear([safari], on: model)
        XCTAssertNotNil(model.music.track)
    }

    // MARK: Several at once

    func testWhoStartedLastShowsAndTheOthersComeBack() {
        let model = withSpotify(), music = model.music
        spotify("A", on: model)
        hear([safari], on: model)
        XCTAssertEqual(model.soundApp, safari)
        // The next song in the background is no start.
        spotify("B", on: model)
        XCTAssertEqual(model.soundApp, safari)
        hear([safari, podcasts], on: model)
        XCTAssertEqual(model.soundApp, podcasts)
        hear([safari], on: model)
        XCTAssertEqual(model.soundApp, safari)
        hear([], on: model)
        XCTAssertEqual(music.track?.title, "B")
        music.stop()
    }

    func testAPausedSongPushesNothingAway() {
        let model = withSpotify(), music = model.music
        hear([safari], on: model)
        spotify("A", playing: false, on: model)
        XCTAssertEqual(model.soundApp, safari)
        spotify("A", on: model)
        XCTAssertEqual(model.soundApp, Player.spotify.rawValue)
        spotify("A", playing: false, on: model)
        XCTAssertEqual(model.soundApp, safari, "the site still plays")
        hear([], on: model)
        XCTAssertNil(music.track, "a song that was paused before does not come back")
        // And a site that is paused does not stand in front of a song.
        spotify("B", on: model)
        hear([safari], on: model)
        music.playPause()
        XCTAssertEqual(music.track?.player.rawValue, safari, "not before it is really quiet")
        music.heard([safari], sounding: [])
        XCTAssertEqual(music.track?.title, "B")
        music.stop()
    }

    func testWhatWasSwipedAwayStaysAwayButAnotherPlayerShows() {
        let model = withSpotify()
        spotify("A", on: model)
        model.hide(IslandModel.musicID)
        XCTAssertNil(model.stack.primary)
        hear([safari], on: model)
        XCTAssertEqual(model.stack.primary, IslandModel.musicID)
        hear([], on: model)
        XCTAssertEqual(model.soundApp, Player.spotify.rawValue)
        XCTAssertNil(model.stack.primary)
        XCTAssertEqual(model.stack.hidden, [IslandModel.musicID])
        model.music.stop()
    }

    // MARK: TV, QuickTime Player and VLC

    func testAFilmGetsItsTitleAndItsButtons() async {
        let model = model(), music = model.music
        answers[.tv] = film("playing", "The Lighthouse", "Northern Shores", 600, 100)
        hear([Player.tv.rawValue], on: model)
        await comes("the title") { music.track?.title == "The Lighthouse" }
        XCTAssertEqual(questions, [.tv], "asked once it really plays")
        XCTAssertEqual(music.track?.kind, .video)
        XCTAssertTrue(music.canSeek)
        XCTAssertEqual(music.position(at: Date()), 100, accuracy: 5)
        music.jump(-10)
        await comes("ten seconds back") { self.scripts.contains { $0.contains("set player position to 9") } }
        music.jump(-500)
        await comes("not before the beginning") { self.scripts.contains { $0.contains("set player position to 0") } }
        music.jump(5000)
        await comes("nor past the end") { self.scripts.contains { $0.contains("set player position to 599") } }
        answers[.tv] = film("paused", "The Lighthouse", "Northern Shores", 600, 90)
        music.playPause()
        await comes("pause") { self.scripts.last?.contains("pause") == true }
        XCTAssertTrue(pressed.isEmpty, "its own script, not the keys of macOS")
        // Silent, because it was paused.
        hear([], on: model)
        await pass(0.2)
        XCTAssertEqual(music.track?.title, "The Lighthouse")
        XCTAssertFalse(music.isPlaying)
        answers[.tv] = film("playing", "The Lighthouse", "Northern Shores", 600, 90)
        hear([Player.tv.rawValue], on: model)
        XCTAssertTrue(music.isPlaying)
        XCTAssertEqual(music.track?.title, "The Lighthouse")
        // Stopped, and nothing left to show.
        answers[.tv] = .list([.init(text: "stopped")])
        hear([], on: model)
        await comes("gone") { music.track == nil }
    }

    func testTheNameOfAFileIsNoTitle() async {
        let model = model(), music = model.music
        answers[.quickTime] = film("playing", "Birthday 2019.mov")
        hear([Player.quickTime.rawValue], on: model)
        await comes("the title") { music.track?.title == "Birthday 2019" }
        XCTAssertEqual(music.track?.artist, Player.quickTime.name)
        music.playPause()
        await comes("that very film") { self.scripts.last?.contains("name of d is \"Birthday 2019.mov\"") == true }
    }

    /// A film mostly fills the screen, and so does a presentation.
    func testNoQuestionOverAFilm() async {
        let model = model(), music = model.music
        var covered = true
        model.setup.isCovered = { covered }
        permission[.tv] = .undecided
        answers[.tv] = film("playing", "Paddington")
        hear([Player.tv.rawValue], on: model)
        await pass(1.3)
        XCTAssertEqual(questions, [])
        XCTAssertEqual(music.track?.kind, .sound, "the app shows")
        XCTAssertFalse(music.controlDenied)
        covered = false
        await comes("now it asks") { self.questions == [.tv] }
        await pass(1.3)
        XCTAssertEqual(questions, [.tv], "once")
        music.stop()
        hear([], on: model)
        // Someone said yes before: then there is nothing to ask.
        covered = true
        (permission[.tv], questions) = (.granted, [])
        hear([Player.tv.rawValue], on: model)
        await comes("the title") { music.track?.title == "Paddington" }
        hear([], on: model)
    }

    func testNoQuestionAboutASongOverAFilm() async {
        let model = withSpotify()
        var covered = true
        model.setup.isCovered = { covered }
        permission[.spotify] = .undecided
        spotify("A", on: model)
        await pass(0.2)
        XCTAssertEqual(questions, [])
        XCTAssertEqual(model.music.track?.title, "A", "it tells its title without")
        covered = false
        spotify("B", on: model)
        await comes("now it asks") { self.questions == [.spotify] }
        model.music.stop()
    }

    /// A player that hangs does not get a second question on top of the first.
    func testOneLookAtATime() async {
        let model = model()
        var now = 0, most = 0, all = 0
        model.music.run = { _ in
            (now, all) = (now + 1, all + 1)
            most = max(most, now)
            try? await Task.sleep(for: .seconds(1.6))
            now -= 1
            return .failed(-1712)
        }
        model.music.isRunning = { _ in true }
        hear([Player.quickTime.rawValue], on: model)
        await pass(5)
        XCTAssertGreaterThan(all, 1)
        XCTAssertLessThanOrEqual(most, 2, "the first look and one of every second")
        hear([], on: model)
    }

    func testWithoutPermissionAFilmIsJustSound() async {
        let model = model(), music = model.music
        permission[.vlc] = .denied
        hear([Player.vlc.rawValue], on: model)
        await comes("the answer") { music.controlDenied }
        XCTAssertEqual(music.track?.kind, .sound)
        XCTAssertTrue(music.takesPress)
        music.playPause()
        XCTAssertEqual(pressed, [.pause])
        XCTAssertTrue(scripts.isEmpty)
    }

    func testAFilmThatCannotBeReadIsJustSound() async {
        let model = model(), music = model.music
        hear([Player.tv.rawValue], on: model)
        await pass(0.3)
        XCTAssertEqual(music.track?.kind, .sound, "a film that is streamed has no track")
        XCTAssertEqual(music.track?.title, "TV")
        hear([], on: model)
        await comes("gone") { music.track == nil }
    }

    // MARK: Scripts

    func testTheScriptsForFilms() {
        for player in Player.films {
            let script = PlayerScripts.script(player, PlayerScripts.reading(player))
            if player != .vlc { XCTAssertTrue(script.hasPrefix("if application id \"\(player.rawValue)\" is running then"), "never starts a player") }
            XCTAssertTrue(script.contains("with timeout of 3 seconds"))
            XCTAssertTrue(script.contains("\"stopped\""))
        }
        XCTAssertEqual(PlayerScripts.press(play: false, .vlc), "if «property AAPL» is true then «event VLC#VLC1»", "there play is also pause")
        XCTAssertEqual(PlayerScripts.press(play: true, .vlc), "if «property AAPL» is false then «event VLC#VLC1»")
        XCTAssertEqual(PlayerScripts.press(play: false, .spotify), "pause")
        XCTAssertEqual(PlayerScripts.seek(to: 12, .music), "set player position to 12")
        XCTAssertEqual(PlayerScripts.seek(to: 12, .vlc), "set «property AACT» to 12")
        XCTAssertTrue(PlayerScripts.seek(to: 12, .quickTime, file: "A").contains("set current time of f to 12"))
        XCTAssertEqual(PlayerScripts.quoted("a \"b\" \\ c"), "\"a \\\"b\\\" \\\\ c\"", "a title must never become part of the script")
    }

    /// Words of VLC, or its name in the wrong place, and making the script already opens VLC.
    func testAScriptForVLCNeedsNoWordsFromVLC() {
        for body in [PlayerScripts.reading(.vlc), PlayerScripts.press(play: true, .vlc), PlayerScripts.seek(to: 12, .vlc)] {
            let script = PlayerScripts.script(.vlc, body)
            XCTAssertTrue(script.hasPrefix("set player to \"org.videolan.vlc\"\nif application id player is running then"))
            XCTAssertFalse(script.contains("application id \""))
            for word in ["current item", "current time", "then play"] { XCTAssertFalse(script.contains(word), word) }
        }
    }

    // MARK: Titles from every app

    private func news(_ title: String, playing: Bool = true, app: String = "com.apple.Safari", can: [Int] = [0, 1, 24]) -> NowPlaying {
        var new = NowPlaying(app: app, playing: playing, title: title, artist: "Someone", duration: 600)
        (new.elapsed, new.at, new.can) = (30, Date().timeIntervalSince1970, can)
        return new
    }

    func testNobodyIsAskedUnlessSomeoneWantsIt() {
        let model = model(), music = model.music
        hear([safari], on: model)
        XCTAssertTrue(music.everyPlayer.apps.isEmpty)
        music.told(news("A video"))
        XCTAssertEqual(music.track?.kind, .sound)
        model.setReadsEveryPlayer(true)
        XCTAssertEqual(music.everyPlayer.apps, [safari])
        hear([], on: model)
        XCTAssertTrue(music.everyPlayer.apps.isEmpty, "nothing to describe, so no helper")
        model.setReadsEveryPlayer(false)
    }

    func testATitleFromMacOS() {
        let model = model(), music = model.music
        model.setReadsEveryPlayer(true)
        hear([safari], on: model)
        music.told(news("A video"))
        XCTAssertEqual(music.track?.title, "A video")
        XCTAssertEqual(music.track?.kind, .video)
        XCTAssertEqual(music.position(at: Date()), 30, accuracy: 5)
        XCTAssertTrue(music.canSeek)
        music.jump(10)
        guard case .seek(let place)? = pressed.last else { return XCTFail("seeks") }
        XCTAssertEqual(place, 40, accuracy: 5)
        music.playPause()
        XCTAssertEqual(pressed.last, .pause)
        // It still says the old thing for a moment.
        music.told(news("A video"))
        XCTAssertFalse(music.isPlaying)
        XCTAssertFalse(music.takesPress)
        music.told(news("A video", playing: false))
        XCTAssertTrue(music.takesPress)
        hear([], on: model)
        XCTAssertEqual(music.track?.title, "A video")
        XCTAssertEqual(music.everyPlayer.apps, [safari], "what is paused can still go on")
        music.playPause()
        XCTAssertEqual(pressed.last, .play)
        music.told(news("A video"))
        XCTAssertTrue(music.isPlaying && music.takesPress)
        hear([safari], on: model)
        music.told(news("A webcam", can: [0, 1]))
        XCTAssertFalse(music.canSeek)
        // Nothing more to tell: back to what can be seen without.
        music.told(NowPlaying())
        XCTAssertEqual(music.track?.kind, .sound)
        XCTAssertTrue(music.isPlaying)
        music.told(news("A video"))
        model.setReadsEveryPlayer(false)
        XCTAssertEqual(music.track?.kind, .sound)
    }

    func testAPictureBelongsToItsTitle() async throws {
        let model = model(), music = model.music
        model.setReadsEveryPlayer(true)
        hear([safari], on: model)
        music.told(news("A video"))
        let image = NSImage(size: CGSize(width: 8, height: 8), flipped: false) { NSColor.red.setFill(); $0.fill(); return true }
        let data = try XCTUnwrap(image.tiffRepresentation).base64EncodedString()
        func picture(_ title: String) -> NowPlaying { var new = NowPlaying(app: safari, title: title); new.picture = data; return new }
        music.told(picture("Another video"))
        await pass(0.2)
        XCTAssertNil(music.artwork)
        music.told(picture("A video"))
        await comes("the picture") { music.artwork != nil }
        XCTAssertEqual(music.track?.title, "A video")
        model.setReadsEveryPlayer(false)
    }

    func testSpotifyAndFilmsKeepTheirOwnWay() async {
        let model = withSpotify(), music = model.music
        model.setReadsEveryPlayer(true)
        spotify("A", on: model)
        music.told(news("Something else", app: Player.spotify.rawValue))
        XCTAssertEqual(music.track?.title, "A")
        answers[.vlc] = film("playing", "Film.mkv")
        hear([Player.vlc.rawValue], on: model)
        await comes("its own title") { music.track?.title == "Film" }
        XCTAssertTrue(music.everyPlayer.apps.isEmpty)
        music.told(news("Something else", app: Player.vlc.rawValue))
        XCTAssertEqual(music.track?.title, "Film")
        model.setReadsEveryPlayer(false)
        music.stop()
    }

    func testAVideoIsNoNewSong() async {
        let model = model(), music = model.music
        model.preferences.showsNewSongs = true
        model.setReadsEveryPlayer(true)
        hear([safari], on: model)
        for title in ["One", "Two", "Three"] { music.told(news(title)) }
        await pass(NewSongs.patience + 0.6)
        XCTAssertNil(model.alert)
        model.setReadsEveryPlayer(false)
    }

    func testAHelperThatFailsIsLeftAlone() async {
        let every = EveryPlayer()
        every.command = ("/usr/bin/false", [])
        var said = 0
        every.onNews = { XCTAssertNil($0.app); said += 1 }
        every.follow(["a"])
        await comes("it gives up", within: 20) { every.failures == EveryPlayer.patience }
        await pass(1.5)
        XCTAssertFalse(every.isRunning)
        XCTAssertEqual(said, EveryPlayer.patience)
        every.follow([])
        every.command = ("/no/such/program", [])
        every.forgive()
        every.follow(["a"])
        XCTAssertFalse(every.isRunning)
    }

    /// The switch does not say that it is on when nothing will come of it.
    func testTheSwitchForTitlesIsHonest() async {
        let model = model()
        model.toggle(.video)
        model.choose(.titles, true)
        XCTAssertTrue(model.preferences.isOn(.video), "without video there is no place for a title")
        XCTAssertTrue(model.isOn(.titles))
        model.toggle(.video)
        XCTAssertFalse(model.isOn(.titles))
        model.toggle(.video)
        XCTAssertTrue(model.isOn(.titles), "the choice stays")
        model.music.everyPlayer.command = ("/usr/bin/false", [])
        hear([safari], on: model)
        await comes("it gives up", within: 20) { model.music.everyPlayer.gaveUp }
        XCTAssertFalse(model.isOn(.titles))
        XCTAssertTrue(model.hasFailed(.titles))
        // A new chance.
        model.music.everyPlayer.command = ("/bin/cat", [])
        model.choose(.titles, true)
        XCTAssertTrue(model.isOn(.titles))
        XCTAssertTrue(model.music.everyPlayer.isRunning)
        XCTAssertFalse(model.hasFailed(.titles))
        model.choose(.titles, false)
        hear([], on: model)
    }

    func testAHelperThatAnswers() async {
        let every = EveryPlayer()
        // Says what it was asked, about an app that nobody asked for as well, and stops when its pipe closes.
        every.command = ("/bin/sh", ["-c", #"while read -r apps; do echo '{"app":"a","title":"T"}'; echo '{"app":"b","title":"X"}'; echo rubbish; done"#])
        var said: [NowPlaying] = []
        every.onNews = { said.append($0) }
        every.follow(["a"])
        await comes("an answer") { !said.isEmpty }
        every.follow(["a", "c"])
        await comes("asked again") { said.count == 2 }
        XCTAssertEqual(Set(said.map(\.title)), ["T"])
        every.follow([])
        XCTAssertFalse(every.isRunning)
        XCTAssertEqual(every.failures, 0)
    }

    // MARK: Who makes the sound

    func testWhoRecordsIsLeftOut() async {
        let watch = SoundWatch()
        var now: [SoundProcess] = [], shown: [String] = []
        func one(_ app: String, plays: Bool = true, records: Bool = false) -> SoundProcess { .init(object: 0, pid: 1, app: app, plays: plays, records: records) }
        watch.active = { _ in now }
        watch.kindOf = { $0 == "game" ? nil : .web }
        watch.onChange = { playing, _ in shown = playing }
        now = [one("site"), one("game"), one("caller"), one("caller", plays: false, records: true), one("")]
        watch.look()
        XCTAssertEqual(shown, [])
        // Nobody has to look: it comes back by itself when it is time.
        await comes("the site") { shown == ["site"] }
        now = [one("site"), one("site", plays: false, records: true)]
        watch.look()
        await comes("a call in the browser") { shown == [] }
        watch.forget()
    }
}
