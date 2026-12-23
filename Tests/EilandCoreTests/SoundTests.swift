import XCTest
@testable import EilandCore

final class SoundTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 0)
    private func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }

    // MARK: Who counts

    func testWhichAppsCount() {
        let browsers: Set = ["com.apple.Safari", "org.mozilla.firefox", "com.google.Chrome"]
        func kind(_ app: String, _ category: String? = nil) -> SoundKind? { SoundKind.of(app, category: category.map { "public.app-category." + $0 }, browsers: browsers) }
        XCTAssertEqual(kind("org.mozilla.firefox", "productivity"), .web)
        XCTAssertEqual(kind("com.google.Chrome.app.abcdef"), .web, "a site that was made into an app")
        XCTAssertEqual(kind("org.mozilla.firefoxfake"), nil)
        XCTAssertEqual(kind("com.apple.TV", "video"), .film)
        XCTAssertEqual(kind("com.example.player", "entertainment"), .film)
        XCTAssertEqual(kind("com.example.songs", "music"), .music)
        XCTAssertEqual(kind("com.apple.podcasts"), .podcast)
        XCTAssertEqual(kind("com.apple.QuickTimePlayerX", "video"), .film, "that it can also record does not matter here")
        for (app, category) in [("com.hnc.Discord", "music"), ("us.zoom.xos", "video"), ("com.apple.FaceTime", "video")] { XCTAssertNil(kind(app, category), "a call: \(app)") }
        for category in ["games", "action-games", "utilities", "social-networking", nil] { XCTAssertNil(kind("com.example.other", category)) }
        XCTAssertNil(kind("systemsoundserverd"))
    }

    // MARK: When they show

    func testAShortSoundIsNothing() {
        var tracker = SoundTracker()
        XCTAssertEqual(tracker.update(["a"], now: at(0)), at(1.5))
        XCTAssertEqual(tracker.playing, [])
        XCTAssertEqual(tracker.sounding, ["a"])
        XCTAssertNil(tracker.update([], now: at(1)))
        // And the next one starts counting again.
        XCTAssertEqual(tracker.update(["a"], now: at(1.2)), at(2.7))
        tracker.update(["a"], now: at(2.6))
        XCTAssertEqual(tracker.playing, [])
        XCTAssertNil(tracker.update(["a"], now: at(2.7)))
        XCTAssertEqual(tracker.playing, ["a"])
    }

    func testAPauseWhileLoadingIsNoEnd() {
        var tracker = SoundTracker()
        tracker.update(["a"], now: at(0))
        tracker.update(["a"], now: at(1.5))
        XCTAssertEqual(tracker.update([], now: at(10)), at(12))
        XCTAssertEqual(tracker.playing, ["a"])
        XCTAssertEqual(tracker.sounding, [])
        XCTAssertNil(tracker.update(["a"], now: at(11.9)))
        XCTAssertEqual(tracker.update([], now: at(20)), at(22), "counts from the last time")
        tracker.update([], now: at(22))
        XCTAssertEqual(tracker.playing, [])
        // Back again takes the full time.
        tracker.update(["a"], now: at(22.1))
        XCTAssertEqual(tracker.playing, [])
        tracker.update(["a"], now: at(23.6))
        XCTAssertEqual(tracker.playing, ["a"])
    }

    func testWhoBeganLastComesLast() {
        var tracker = SoundTracker()
        tracker.update(["b"], now: at(0))
        tracker.update(["a", "b"], now: at(1))
        tracker.update(["a", "b"], now: at(5))
        XCTAssertEqual(tracker.playing, ["b", "a"])
        tracker.update(["b", "a", "c"], now: at(6))
        tracker.update(["a", "c"], now: at(7.5))
        XCTAssertEqual(tracker.playing, ["b", "a", "c"])
        tracker.update(["a", "c"], now: at(9.5))
        XCTAssertEqual(tracker.playing, ["a", "c"])
    }

    // MARK: What macOS says

    private func news(_ json: String) -> NowPlaying? { NowPlaying(line: Data(json.utf8)) }

    func testALineFromTheHelper() throws {
        let one = try XCTUnwrap(news(#"{"app":"com.apple.Safari","playing":true,"title":"A film","duration":600,"elapsed":60,"rate":1,"at":1000,"can":[0,1,24]}"#))
        XCTAssertEqual(one.app, "com.apple.Safari")
        XCTAssertEqual(one.length, 600)
        XCTAssertEqual(one.position(at: Date(timeIntervalSince1970: 1010)), 70)
        XCTAssertEqual(one.position(at: Date(timeIntervalSince1970: 990)), 60, "clocks can differ a little")
        XCTAssertEqual(one.position(at: Date(timeIntervalSince1970: 9000)), 600)
        XCTAssertEqual(one.can?.contains(NowPlaying.seek), true)
        XCTAssertEqual(news("{}"), NowPlaying())
        XCTAssertNil(news("execution error"))
        XCTAssertNil(news(#"{"app":3}"#))
    }

    func testPausedAndFastAndWithoutAnEnd() {
        XCTAssertEqual(news(#"{"playing":false,"elapsed":60,"rate":1,"at":1000,"duration":600}"#)?.position(at: Date(timeIntervalSince1970: 1010)), 60)
        XCTAssertEqual(news(#"{"playing":true,"elapsed":60,"rate":1.5,"at":1000,"duration":600}"#)?.position(at: Date(timeIntervalSince1970: 1010)), 75)
        // Some keep saying 0 for a moment after they started.
        XCTAssertEqual(news(#"{"playing":true,"elapsed":60,"rate":0,"at":1000,"duration":600}"#)?.position(at: Date(timeIntervalSince1970: 1010)), 70)
        for endless in ["null", "0", "-1", "4294967295"] { XCTAssertEqual(news(#"{"duration":\#(endless)}"#)?.length, 0) }
        XCTAssertEqual(news("{}")?.position(at: Date()), 0)
    }

    func testAVideoIsNoSong() {
        let plain = NowPlaying(title: "A"), video = news(#"{"title":"A","type":"kMRMediaRemoteNowPlayingInfoTypeVideo","album":"B"}"#), song = news(#"{"title":"A","album":"B"}"#)
        XCTAssertFalse(plain.isSong(from: .web))
        XCTAssertTrue(plain.isSong(from: .music))
        XCTAssertEqual(video?.isSong(from: .music), false)
        XCTAssertEqual(song?.isSong(from: .web), true, "only music has an album")
        XCTAssertEqual(song?.isSong(from: .podcast), false)
        XCTAssertEqual(song?.isSong(from: nil), false)
    }

    func testALongLine() {
        var short = LineBuffer(), long = LineBuffer(limit: 1 << 20)
        let line = Data(repeating: 65, count: 200_000)
        XCTAssertNil(short.append(line))
        XCTAssertEqual(long.append(line)?.count, 0)
        XCTAssertEqual(long.append(Data([10, 66]))?.map(\.count), [200_000])
        XCTAssertEqual(long.append(Data([10])), [Data([66])])
    }

    func testTheTitleOfAFile() {
        XCTAssertEqual(filmTitle("Birthday 2019.mov"), "Birthday 2019")
        XCTAssertEqual(filmTitle("Holiday.part 2.MP4"), "Holiday.part 2")
        XCTAssertEqual(filmTitle("Mr. Nobody"), "Mr. Nobody")
        XCTAssertEqual(filmTitle("Vol. 2"), "Vol. 2")
        XCTAssertEqual(filmTitle(".mov"), ".mov")
    }
}
