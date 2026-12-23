import CoreAudio
import EilandCore
import XCTest
@testable import Eiland

/// When Eiland listens for the bars, and when not. With sound that does not exist, so nothing asks for a permission.
@MainActor
final class LiveSoundTests: XCTestCase {
    /// Counts what is asked of it, and hands over what it is told to.
    private final class Source: SoundSource, @unchecked Sendable {
        var heard: [[AudioObjectID]] = [], stops = 0, runs = false, failed = false, isWaiting = false
        private(set) var meter: SoundMeter?

        func start(_ processes: [AudioObjectID], into meter: SoundMeter) { heard.append(processes); (runs, self.meter) = (true, meter) }
        func stop() { stops += 1; runs = false }

        /// A tenth of a second of a tone, or of perfect silence.
        func give(_ loud: Float) {
            let list = AudioBufferList.allocate(maximumBuffers: 1), data = UnsafeMutablePointer<Float>.allocate(capacity: 4800)
            for i in 0..<4800 { data[i] = loud * sin(Float(i) * 0.05) }
            list[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 4800 * 4, mData: data)
            meter?.hear(list.unsafePointer, rate: 48_000, end: SoundMeter.now)
            data.deallocate()
            free(list.unsafeMutablePointer)
        }
    }

    private var folder: URL!
    private var source: Source!
    private var window: NSWindow!
    private var clock = Date(timeIntervalSince1970: 1_000_000)
    private var playing: Set<AudioObjectID> = [7]
    /// Holds on to the answer of macOS until the test wants it.
    private var late: ((@escaping @MainActor () -> Void) -> Void)?
    private var opened: [URL] = []
    private var seen = true, asking = false
    private var device: AudioObjectID = 1, rate = 48_000.0

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("eiland-\(UUID().uuidString)")
        ["followsSound", "disabledFeatures"].forEach(UserDefaults.standard.removeObject)
        source = Source()
        window = NSWindow(contentRect: CGRect(x: 0, y: -5000, width: 60, height: 40), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
    }
    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
        ["followsSound", "disabledFeatures"].forEach(UserDefaults.standard.removeObject)
    }

    private func model() -> IslandModel {
        let model = IslandModel(folder: folder), sound = model.liveSound
        model.muted = true
        model.levels.turn = { _ in 1 }
        model.levels.register = { _ in true }
        model.shortcut.register = { _, _ in nil }
        model.isAway = { false }
        model.playerInFront.frontApp = { nil }
        Duplicate.allCases.forEach(model.preferences.setAsked)
        model.firstIcon = 400
        sound.isPossible = { true }
        sound.makeSource = { [unowned self] in source }
        sound.find = { [unowned self] _, _, tell in
            let found = LiveSound.Found(objects: playing, route: SoundRoute(device: device, rate: rate, latency: 0), asks: asking)
            if let late { late { tell(found) } } else { tell(found) }
        }
        sound.openLink = { [unowned self] in opened.append($0) }
        sound.sees = { [unowned self] _ in seen }
        sound.now = { [unowned self] in clock }
        model.wire()
        return model
    }

    /// The bars, in a window of their own.
    private func bars(_ model: IslandModel, playing: Bool = true) -> Visualizer.BarsView {
        let view = Visualizer.BarsView(large: false)
        window.contentView = view
        view.update(color: .white, playing: playing, still: false, sound: model.liveSound)
        return view
    }

    private func play(_ model: IslandModel, _ playing: Bool = true, by player: MusicController.Player = .music) {
        model.music.simulate(.init(player: player, title: "Song", artist: "Someone", album: "Album", duration: 200), playing: playing, position: 0, artwork: nil, denied: false)
    }

    private func comes(_ what: String, within seconds: Double = 10, _ happened: () -> Bool) async {
        let start = Date()
        while !happened(), Date().timeIntervalSince(start) < seconds { try? await Task.sleep(for: .seconds(0.02)) }
        XCTAssertTrue(happened(), what)
    }

    /// So many seconds go by, with a look every second.
    private func pass(_ seconds: Int, _ sound: LiveSound) {
        for _ in 0..<seconds { clock += 1; sound.look() }
    }

    func testOffNobodyListens() {
        let model = model(), view = bars(model)
        play(model)
        model.liveSound.look()
        XCTAssertEqual(view.mode, .dance)
        XCTAssertFalse(model.preferences.followsSound, "only for whoever asks for it")
        XCTAssertTrue(source.heard.isEmpty)
    }

    func testOnTheBarsFollowAsSoonAsThereIsSound() {
        let model = model(), view = bars(model)
        play(model)
        model.setFollowsSound(true)
        XCTAssertEqual(source.heard, [[7]], "at once, so that macOS asks right away")
        XCTAssertEqual(view.mode, .dance, "until something is heard")
        source.give(0)
        model.liveSound.look()
        XCTAssertEqual(view.mode, .dance, "silence says nothing yet")
        source.give(0.3)
        model.liveSound.look()
        XCTAssertEqual(view.mode, .live)
        model.setFollowsSound(false)
        XCTAssertEqual(view.mode, .dance)
    }

    func testItStopsWhenNobodyCanSeeIt() async {
        let model = model(), view = bars(model), sound = model.liveSound
        play(model)
        model.setFollowsSound(true)
        source.give(0.3)
        sound.look()
        seen = false
        sound.changed(view)
        await comes("out of sight") { !self.source.runs && !sound.isListening }
        seen = true
        sound.changed(view)
        XCTAssertTrue(source.runs)
        window.contentView = nil
        await comes("the bars are gone") { !self.source.runs }
        window.contentView = view
        XCTAssertTrue(source.runs)
        view.update(color: .white, playing: false, still: false, sound: sound)
        XCTAssertEqual(view.mode, .rest)
        await comes("paused") { !self.source.runs }
        view.update(color: .white, playing: true, still: true, sound: sound)
        XCTAssertEqual(view.mode, .still, "no motion for whoever wants none")
        XCTAssertFalse(source.runs)
    }

    func testLockScreenAndSleepStopItAtOnce() {
        let model = model(), view = bars(model), sound = model.liveSound
        play(model)
        model.setFollowsSound(true)
        XCTAssertTrue(source.runs)
        model.screenLocked()
        XCTAssertFalse(source.runs)
        sound.isAway = false
        XCTAssertTrue(source.runs)
        sound.slept(true)
        XCTAssertFalse(source.runs)
        sound.look()
        XCTAssertFalse(source.runs, "not before the Mac is awake")
        XCTAssertEqual(view.mode, .dance)
    }

    /// A browser plays its music and its calls through the same process, so there is no hearing one without the other.
    func testACallIsNeverListenedTo() {
        let web = "com.google.Chrome", model = model(), view = bars(model), music = model.music
        func one(_ object: AudioObjectID, _ app: String, plays: Bool = true, records: Bool = false) -> SoundProcess {
            .init(object: object, pid: 1, app: app, plays: plays, records: records)
        }
        var all = [one(7, web), one(8, "com.spotify.client")]
        model.liveSound.find = { app, _, tell in tell(.init(objects: LiveSound.sounding(app, among: all), route: nil)) }
        music.sounds.kindOf = { _ in .web }
        music.everyPlayer.command = ("/bin/cat", [])
        music.followVideo(true)
        music.readTitles(true)
        model.setFollowsSound(true)
        // A video was paused, and stays in the island. Then a call begins in the same browser, and the video goes on.
        play(model, false, by: .init(rawValue: web))
        all = [one(7, web, records: true), one(8, "com.spotify.client")]
        music.sounds.heard(all)
        music.told(.init(app: web, playing: true, title: "Video"))
        XCTAssertEqual(model.soundApp, web, "the island shows that it plays")
        view.update(color: .white, playing: true, still: false, sound: model.liveSound)
        model.liveSound.look()
        XCTAssertEqual(source.heard, [], "but nobody listens to the call")
        // The microphone can be in another process of the browser. One of somebody else says nothing.
        all = [one(7, web), one(9, web, plays: false, records: true)]
        model.liveSound.look()
        XCTAssertEqual(source.heard, [])
        all = [one(7, web), one(8, "com.spotify.client", records: true)]
        model.liveSound.look()
        XCTAssertEqual(source.heard, [[7]], "after the call it listens again")
        music.followVideo(false)
    }

    func testAnotherProcessOrDeviceMeansStartingAgain() {
        let model = model(), view = bars(model), sound = model.liveSound
        play(model)
        model.setFollowsSound(true)
        sound.look()
        XCTAssertEqual(source.heard.count, 1, "looking again changes nothing")
        playing = [7, 9]
        sound.look()
        XCTAssertEqual(source.heard.last, [7, 9])
        playing = [9]
        sound.look()
        XCTAssertEqual(source.heard.count, 2, "one less is still in it")
        device = 2
        sound.look()
        XCTAssertEqual(source.heard.count, 3)
        rate = 44_100
        sound.look()
        XCTAssertEqual(source.heard.count, 4)
        XCTAssertNotNil(view.mode)
    }

    func testAnotherAppIsNotMeasuredAgainstTheLastOne() async {
        let model = model(), view = bars(model), sound = model.liveSound
        play(model)
        model.setFollowsSound(true)
        let first = source.meter
        source.give(0.3)
        sound.look()
        view.update(color: .white, playing: false, still: false, sound: sound)
        await comes("paused") { !self.source.runs }
        view.update(color: .white, playing: true, still: false, sound: sound)
        XCTAssertTrue(source.runs)
        XCTAssertTrue(source.meter === first, "the same app goes on as it was")
        play(model, by: .spotify)
        sound.look()
        XCTAssertFalse(source.meter === first, "another one starts from nothing")
        XCTAssertEqual(view.mode, .live, "and what macOS allows does not change with it")
    }

    func testRefusedItDancesAndSaysSo() {
        let model = model(), view = bars(model), sound = model.liveSound
        play(model)
        model.setFollowsSound(true)
        model.expand(.activity(IslandModel.musicID))
        let low = model.geometry.height
        asking = true
        pass(30, sound)
        XCTAssertFalse(sound.isRefused, "while macOS asks nothing is refused")
        (asking, source.isWaiting) = (false, true)
        pass(30, sound)
        XCTAssertFalse(sound.isRefused, "nor while it still has to start")
        source.isWaiting = false
        pass(10, sound)
        XCTAssertTrue(sound.isRefused)
        XCTAssertFalse(source.runs)
        XCTAssertEqual(source.heard.count, 2, "tried twice")
        XCTAssertEqual(view.mode, .dance)
        XCTAssertEqual(model.geometry.height, low + 24, "room for the button")
        pass(20, sound)
        XCTAssertEqual(source.heard.count, 2, "and then left alone")
        pass(200, sound)
        XCTAssertEqual(source.heard.count, 3, "except once, for whoever was slow to answer")
        XCTAssertTrue(sound.isRefused)

        sound.openSettings()
        XCTAssertEqual(opened.count, 1)
        XCTAssertTrue(opened[0].absoluteString.hasPrefix("x-apple.systempreferences:com.apple.preference.security?Privacy_"))
        XCTAssertTrue(source.runs, "it may be allowed any moment")
        source.give(0.3)
        sound.look()
        XCTAssertFalse(sound.isRefused)
        XCTAssertEqual(view.mode, .live)
        XCTAssertEqual(model.geometry.height, low)
        for _ in 0..<60 { source.give(0); pass(1, sound) }
        XCTAssertFalse(sound.isRefused, "after that silence is just silence")
        model.setFollowsSound(false)
        XCTAssertFalse(sound.isRefused)
    }

    func testAnAnswerThatComesTooLateIsNotUsed() {
        let model = model(), view = bars(model), sound = model.liveSound
        play(model)
        var waiting: [@MainActor () -> Void] = []
        late = { waiting.append($0) }
        model.setFollowsSound(true)
        sound.look()
        sound.look()
        XCTAssertEqual(waiting.count, 1, "one question at a time")
        XCTAssertTrue(source.heard.isEmpty)
        view.update(color: .white, playing: false, still: false, sound: sound)
        waiting.removeFirst()()
        XCTAssertTrue(source.heard.isEmpty, "paused in the meantime")
        XCTAssertTrue(waiting.isEmpty, "and nothing more to ask")
        view.update(color: .white, playing: true, still: false, sound: sound)
        waiting.removeFirst()()
        XCTAssertEqual(source.heard, [[7]])
    }

    func testNothingFromThisMacIsNoRefusal() {
        let model = model(), view = bars(model)
        play(model)
        playing = []
        model.setFollowsSound(true)
        pass(60, model.liveSound)
        XCTAssertTrue(source.heard.isEmpty, "it plays through a speaker in the room")
        XCTAssertFalse(model.liveSound.isRefused)
        XCTAssertEqual(view.mode, .dance)
    }

    func testWhenMacOSCannotItWaitsAMinute() {
        let model = model(), view = bars(model), sound = model.liveSound
        play(model)
        model.setFollowsSound(true)
        source.failed = true
        sound.look()
        XCTAssertFalse(source.runs)
        pass(30, sound)
        XCTAssertEqual(source.heard.count, 1)
        source.failed = false
        pass(31, sound)
        XCTAssertEqual(source.heard.count, 2)
        XCTAssertFalse(sound.isRefused)
        XCTAssertNotNil(view.mode)
    }

    func testAfterThatMinuteItTriesByItself() async {
        let model = model(), view = bars(model), sound = model.liveSound
        sound.recess = 0.2
        play(model)
        model.setFollowsSound(true)
        source.failed = true
        sound.look()
        XCTAssertFalse(source.runs)
        source.failed = false
        clock += 1
        for _ in 0..<200 where source.heard.count < 2 { try? await Task.sleep(for: .seconds(0.02)) }
        XCTAssertEqual(source.heard.count, 2)
        XCTAssertNotNil(view.mode)
    }

    func testARecordingDoesNotFollowTheMusic() {
        let model = model(), view = Visualizer.BarsView(large: false)
        window.contentView = view
        play(model)
        model.setFollowsSound(true)
        view.update(color: .white, playing: true, still: false)
        model.liveSound.look()
        XCTAssertTrue(source.heard.isEmpty)
        XCTAssertEqual(view.mode, .dance)
    }

    func testHeadphonesThatSayNonsenseDoNotHoldTheBarsBackForever() {
        XCTAssertEqual(SoundRoute(device: 1, rate: 48_000, frames: [9000, 600]).latency, 0.2, accuracy: 0.001)
        XCTAssertLessThanOrEqual(SoundRoute(device: 1, rate: 48_000, frames: [9_000_000]).latency, 2.5)
    }

    func testOnlyTheRealAppEverListens() {
        XCTAssertFalse(SoundTap.isPossible, "a test can never make macOS ask")
    }
}
