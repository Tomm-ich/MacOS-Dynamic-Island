import EilandCore
import XCTest
@testable import Eiland

/// The player and the timer of 3.3, with a player that does not exist.
@MainActor
final class PlayerTests: XCTestCase {
    private var folder: URL!
    private static let keys = ["timerEnd", "timerPaused", "timerTotal", "timerKind", "disabledFeatures", "newSongs"]

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("eiland-\(UUID().uuidString)")
        Self.keys.forEach(UserDefaults.standard.removeObject)
    }
    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
        Self.keys.forEach(UserDefaults.standard.removeObject)
    }

    private func model() -> IslandModel {
        let model = IslandModel(folder: folder)
        model.muted = true
        model.levels.turn = { _ in 1 }
        model.levels.register = { _ in true }
        model.shortcut.register = { _, _ in nil }
        model.isAway = { false }
        model.playerInFront.frontApp = { nil }
        // Asked and answered, so that it does not come up here.
        Duplicate.allCases.forEach(model.preferences.setAsked)
        model.firstIcon = 400
        model.wire()
        return model
    }

    private let cover = NSImage(size: CGSize(width: 4, height: 4), flipped: false) { NSColor.red.setFill(); $0.fill(); return true }

    private func play(_ title: String, on model: IslandModel, by player: MusicController.Player = .music, playing: Bool = true, order: PlayOrder = .init(shuffles: false, repeats: .off), denied: Bool = false) {
        model.music.simulate(.init(player: player, title: title, artist: "Someone", album: "Album", duration: 200), playing: playing, position: 0,
                             artwork: cover, denied: denied, extras: .init(order: order))
    }

    /// A busy machine takes its time, so this waits until it is so.
    private func comes(_ what: String, within seconds: Double = 10, _ happened: () -> Bool) async {
        let start = Date()
        while !happened(), Date().timeIntervalSince(start) < seconds { try? await Task.sleep(for: .seconds(0.02)) }
        XCTAssertTrue(happened(), what)
    }

    private func pass(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    // MARK: What is said to the players

    func testTheReadingAsksEverythingAtOnce() {
        let spotify = PlayerScripts.script(.spotify, PlayerScripts.reading(.spotify)), music = PlayerScripts.script(.music, PlayerScripts.reading(.music))
        for script in [spotify, music] {
            XCTAssertTrue(script.hasPrefix("if application id \"com."), "never starts a player")
            XCTAssertEqual(script.components(separatedBy: "\n").filter { $0.trimmingCharacters(in: .whitespaces) == "try" }.count,
                           script.components(separatedBy: "end try").count - 1)
            XCTAssertTrue(script.contains("shuffled, repeated, liked}"))
        }
        XCTAssertTrue(spotify.contains("if shuffling enabled then set {shuffled, repeated} to {shuffling, repeating}"))
        XCTAssertFalse(spotify.contains("pLov"), "Spotify knows no favorites")
        XCTAssertTrue(music.contains("set shuffled to shuffle enabled") && music.contains("song repeat") && music.contains("«property pLov» of t"))
        XCTAssertFalse(music.contains("favorited") || music.contains("loved"), "one of these two words stops the whole script on some Macs")
    }

    func testEveryPlayerHasItsOwnWords() {
        XCTAssertEqual(PlayerScripts.shuffle(true, .spotify), "set shuffling to true")
        XCTAssertEqual(PlayerScripts.shuffle(false, .music), "set shuffle enabled to false")
        XCTAssertEqual(PlayerScripts.repeats(.all, .spotify), "set repeating to true")
        XCTAssertEqual(PlayerScripts.repeats(.off, .spotify), "set repeating to false")
        XCTAssertEqual(PlayerScripts.repeats(.one, .music), "set song repeat to one")
        XCTAssertEqual(PlayerScripts.favorite(true), "set «property pLov» of current track to true")
    }

    func testWhatThePlayersAnswer() {
        XCTAssertEqual(PlayerScripts.order(shuffled: "true", repeated: "one", .music), PlayOrder(shuffles: true, repeats: .one))
        XCTAssertEqual(PlayerScripts.order(shuffled: "false", repeated: "true", .spotify), PlayOrder(shuffles: false, repeats: .all))
        XCTAssertEqual(PlayerScripts.order(shuffled: "", repeated: "", .spotify), PlayOrder(), "not allowed now")
        XCTAssertEqual(PlayerScripts.order(shuffled: "missing value", repeated: nil, .music), PlayOrder())
    }

    // MARK: Shuffle and repeat

    func testAClickAnswersAtOnce() async {
        let model = model()
        var said: [String] = []
        model.music.pretendAnswer = { said.append($0); return true }
        play("A", on: model)
        model.music.toggleShuffle()
        model.music.nextRepeat()
        // Before the player has heard of it.
        await comes("shows what was asked") { model.music.extras.order == PlayOrder(shuffles: true, repeats: .all) }
        model.music.nextRepeat()
        await comes("one song") { model.music.extras.order.repeats == .one }
        await comes("everything was sent") { said.count == 3 }
        XCTAssertEqual(Set(said), ["set shuffle enabled to true", "set song repeat to all", "set song repeat to one"])
        XCTAssertEqual(model.music.extras.order, PlayOrder(shuffles: true, repeats: .one))
        XCTAssertTrue(model.music.isPlaying)
    }

    func testSpotifyRepeatsOnOrOff() async {
        let model = model()
        play("A", on: model, by: .spotify)
        model.music.nextRepeat()
        await comes("on") { model.music.extras.order.repeats == .all }
        model.music.nextRepeat()
        await comes("off") { model.music.extras.order.repeats == .off }
    }

    func testItGoesBackWhenThePlayerRefuses() async {
        let model = model()
        var asked = 0
        model.music.pretendAnswer = { _ in asked += 1; return false }
        play("A", on: model, order: .init(shuffles: true, repeats: .one))
        model.music.toggleShuffle()
        model.music.nextRepeat()
        await comes("both were asked") { asked == 2 }
        await comes("back to how it was") { model.music.extras.order == PlayOrder(shuffles: true, repeats: .one) }
    }

    func testWhatIsNotAllowedDoesNothing() async {
        let model = model()
        var asked = 0
        model.music.pretendAnswer = { _ in asked += 1; return true }
        play("A", on: model, by: .spotify, order: .init())
        model.music.toggleShuffle()
        model.music.nextRepeat()
        await pass(0.1)
        XCTAssertEqual(asked, 0)
        XCTAssertEqual(model.music.extras.order, PlayOrder())
    }

    // MARK: Favorites

    func testAFavoriteBelongsToItsSong() async throws {
        let model = model()
        var said: [String] = []
        model.music.pretendAnswer = { said.append($0); return true }
        play("A", on: model)
        let song = try XCTUnwrap(model.music.track)
        let first = await model.music.setFavorite(true, for: song)
        XCTAssertTrue(first)
        XCTAssertEqual(model.music.extras.favorite, true)
        play("B", on: model)
        XCTAssertNil(model.music.extras.favorite)
        // The menu was open while the song changed.
        let late = await model.music.setFavorite(true, for: song)
        XCTAssertFalse(late)
        XCTAssertEqual(said, ["set «property pLov» of current track to true"])
    }

    func testARefusedFavoriteIsNone() async throws {
        let model = model()
        model.music.pretendAnswer = { _ in false }
        play("A", on: model)
        let done = await model.music.setFavorite(true, for: try XCTUnwrap(model.music.track))
        XCTAssertFalse(done)
        XCTAssertNil(model.music.extras.favorite)
        play("A", on: model, by: .spotify)
        let spotify = await model.music.setFavorite(true, for: try XCTUnwrap(model.music.track))
        XCTAssertFalse(spotify, "Spotify has no way to do this")
    }

    // MARK: New songs

    private func shownSong(_ model: IslandModel) -> String? { if case .song(let song)? = model.alert?.kind { song.title } else { nil } }

    func testNewSongsStayQuietUntilSomeoneWantsThem() async {
        let model = model()
        XCTAssertFalse(model.preferences.showsNewSongs)
        play("A", on: model)
        play("B", on: model)
        await pass(NewSongs.patience + 0.6)
        XCTAssertNil(model.alert)
    }

    func testQuickSkippingShowsOnlyTheLastOne() async {
        let model = model()
        model.preferences.showsNewSongs = true
        for title in ["A", "B", "C", "D"] { play(title, on: model) }
        await comes("the last one") { model.alert != nil }
        XCTAssertEqual(shownSong(model), "D")
        XCTAssertEqual(model.alerts.count, 1)
        guard case .song(let card)? = model.alert?.kind else { return XCTFail() }
        XCTAssertEqual(card.cover, cover)
        XCTAssertEqual(card.artist, "Someone")
        // The next one takes its place in the same card.
        let id = model.alert?.id
        play("E", on: model)
        await comes("goes on to the next") { self.shownSong(model) != "D" }
        if model.alert != nil { XCTAssertEqual(model.alert?.id, id) }
        await comes("and goes by itself") { model.alert == nil }
    }

    func testAClickInTheIslandIsNoNews() async {
        let model = model()
        model.preferences.showsNewSongs = true
        play("A", on: model)
        model.music.next()
        play("B", on: model)
        await pass(NewSongs.patience + 0.6)
        XCTAssertNil(model.alert)
    }

    func testNotOverAnOpenIslandOrThePlayerItself() async {
        let model = model()
        model.preferences.showsNewSongs = true
        play("A", on: model)
        model.expand(.activity(IslandModel.musicID))
        play("B", on: model)
        await pass(NewSongs.patience + 0.6)
        XCTAssertTrue(model.alerts.isEmpty)
        model.collapse()
        model.playerInFront.frontApp = { (MusicController.Player.music.rawValue, 1) }
        model.playerInFront.hasWindow = { _ in true }
        play("C", on: model)
        await pass(NewSongs.patience + 0.6)
        XCTAssertTrue(model.alerts.isEmpty)
    }

    func testALateCoverBelongsToTheCardThatIsThere() {
        let model = model()
        model.preferences.showsNewSongs = true
        play("A", on: model)
        model.newSongs.tell(SongCard(title: "A", artist: "Someone"), false)
        let id = model.alert?.id, created = model.alert?.created
        model.newSongs.tell(SongCard(title: "A", artist: "Someone", cover: cover), true)
        XCTAssertEqual(model.alert?.kind, .song(SongCard(title: "A", artist: "Someone", cover: cover)))
        XCTAssertEqual(model.alert?.id, id)
        XCTAssertEqual(model.alert?.created, created, "it does not stay longer for that")
        model.dismiss(model.alert!.id)
        model.newSongs.tell(SongCard(title: "A", artist: "Someone", cover: cover), true)
        XCTAssertNil(model.alert, "what was swiped away stays away")
    }

    func testAClickOnTheCardOpensThePlayer() {
        let model = model()
        model.preferences.showsNewSongs = true
        play("A", on: model)
        model.newSongs.tell(SongCard(title: "A", artist: "Someone"), false)
        XCTAssertTrue(model.alert?.sparesIcons == true, "the icons would go back and forth with every song")
        model.clickAlert()
        XCTAssertEqual(model.page, .activity(IslandModel.musicID))
        XCTAssertNil(model.alert)
        model.collapse()
    }

    // MARK: Slide to a time

    private let width: CGFloat = 316, inside: ClosedRange<CGFloat> = -30...94
    private func drag(_ model: IslandModel, to x: CGFloat, _ y: CGFloat = 26) {
        model.slide.moved(from: CGPoint(x: 40, y: 26), to: CGPoint(x: x, y: y), width: width, inside: inside)
    }
    private func x(_ minutes: Int) -> CGFloat { 26 + 264 * TimeScale.place(of: minutes) }

    func testOnlySidewaysIsASlide() {
        let model = model()
        model.expand(.home)
        drag(model, to: 40)
        drag(model, to: 44)
        XCTAssertFalse(model.slide.isDragging, "a hand is never quite still")
        XCTAssertFalse(model.slide.tookPress)
        drag(model, to: 47, 60)
        XCTAssertFalse(model.slide.isDragging, "downwards it stays a press on the button")
        model.slideEnded()
        XCTAssertFalse(model.timer.isActive)
        model.collapse()
    }

    func testLettingGoStartsTheTimerOrAddsToIt() {
        let model = model()
        model.expand(.home)
        drag(model, to: 40)
        drag(model, to: x(12))
        XCTAssertTrue(model.slide.isShown && model.slide.tookPress)
        XCTAssertEqual(model.slide.minutes, 12)
        model.slideEnded()
        XCTAssertFalse(model.slide.isDragging)
        XCTAssertEqual(model.timer.total, 720)
        XCTAssertEqual(model.page, .activity(IslandModel.timerID))
        model.expand(.home)
        drag(model, to: 40)
        drag(model, to: x(90))
        model.slideEnded()
        XCTAssertEqual(model.timer.total, 720 + 5400)
        model.timer.cancel()
        model.collapse()
    }

    func testOutsideAndBack() {
        let model = model()
        model.expand(.home)
        drag(model, to: 40)
        drag(model, to: x(20))
        drag(model, to: x(25), 140)
        XCTAssertEqual(model.slide.phase, .outside)
        drag(model, to: x(25))
        XCTAssertEqual(model.slide.phase, .sliding)
        drag(model, to: x(25), -60)
        model.slideEnded()
        XCTAssertFalse(model.timer.isActive)
        XCTAssertFalse(model.slide.isDragging)
        model.collapse()
    }

    func testEscapeIsBorrowedForTheDragOnly() {
        let model = model()
        var taken: [ShortcutKeys.Key] = [], given = 0
        model.shortcut.register = { key, _ in taken.append(key); return OpaquePointer(bitPattern: 8) }
        model.shortcut.unregister = { _ in given += 1 }
        model.expand(.home)
        drag(model, to: 40)
        XCTAssertEqual(taken, [])
        drag(model, to: x(20))
        XCTAssertEqual(taken, [.close])
        model.shortcut.touched(.close, down: true)
        XCTAssertFalse(model.slide.isShown)
        XCTAssertEqual(model.page, .home, "Escape is about the slider, not about the island")
        drag(model, to: x(30))
        XCTAssertFalse(model.slide.isShown, "called off is called off")
        model.slideEnded()
        XCTAssertEqual(given, 1)
        XCTAssertFalse(model.timer.isActive)
        // Opened with the keyboard, the key is there already and stays there.
        model.shortcut.takeOver(true)
        taken = []
        drag(model, to: 40)
        drag(model, to: x(20))
        model.slide.callOff()
        model.slideEnded()
        XCTAssertEqual(taken, [])
        XCTAssertEqual(given, 1)
        model.shortcut.takeOver(false)
        model.collapse()
    }

    func testNothingTakesTheSliderAway() {
        let model = model()
        model.timer.start(300)
        model.expand(.home)
        drag(model, to: 40)
        drag(model, to: x(20))
        model.timer.onFinish(300, Date())
        XCTAssertEqual(model.page, .home)
        XCTAssertNotNil(model.ringing)
        model.shortcut.touched(.right, down: true)
        XCTAssertEqual(model.page, .home)
        model.slide.callOff()
        model.slideEnded()
        XCTAssertNil(model.page, "now there is room for the button that stops it")
        // But behind the lock screen nobody is sliding.
        model.dismiss(model.alert!.id)
        model.expand(.home)
        drag(model, to: 40)
        drag(model, to: x(20))
        model.screenLocked()
        XCTAssertFalse(model.slide.isDragging)
        XCTAssertNil(model.page)
        model.timer.cancel()
    }

    func testAReleaseThatGotLostEndsIt() {
        let slide = TimeSlide()
        slide.moved(from: .zero, to: .zero, width: width, inside: inside)
        slide.moved(from: .zero, to: CGPoint(x: 90, y: 0), width: width, inside: inside)
        for _ in 0..<10 { slide.watch(mouseIsDown: true) }
        XCTAssertTrue(slide.isDragging)
        for _ in 0..<4 { slide.watch(mouseIsDown: false) }
        XCTAssertFalse(slide.isDragging)
        XCTAssertNil(slide.release())
        // And the next press is a press.
        slide.moved(from: .zero, to: .zero, width: width, inside: inside)
        XCTAssertFalse(slide.tookPress)
    }
}
