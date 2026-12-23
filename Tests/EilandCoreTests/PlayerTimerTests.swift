import XCTest
@testable import EilandCore

final class PlayerTimerTests: XCTestCase {
    // MARK: The slider

    func testEveryStopOfTheSliderCanBeReachedAndComesBack() {
        let stops = Array(1...60) + Array(stride(from: 65, through: 180, by: 5))
        for minutes in stops { XCTAssertEqual(TimeScale.minutes(at: TimeScale.place(of: minutes)), minutes) }
        // From left to right nothing is skipped, and it never goes back.
        var seen: [Int] = []
        for step in 0...20_000 {
            let minutes = TimeScale.minutes(at: Double(step) / 20_000)
            if seen.last != minutes { seen.append(minutes) }
        }
        XCTAssertEqual(seen, stops)
    }

    func testTheSliderIsPreciseAtTheStart() {
        // On a slider of 264 points, which is what the overview has room for.
        func points(_ from: Int, _ to: Int) -> Double { (TimeScale.place(of: to) - TimeScale.place(of: from)) * 264 }
        XCTAssertGreaterThan(points(4, 5), 4)
        XCTAssertGreaterThan(points(4, 5), points(44, 45))
        XCTAssertGreaterThan(points(100, 105), 2, "also there every step can be pointed at")
        XCTAssertEqual(TimeScale.place(of: 30), 0.5, accuracy: 0.0001)
    }

    func testBesideTheSliderIsItsEnd() {
        XCTAssertEqual(TimeScale.minutes(at: -3), 1)
        XCTAssertEqual(TimeScale.minutes(at: 7), 180)
        XCTAssertEqual(TimeScale.minutes(at: .nan), 1)
        XCTAssertEqual(TimeScale.place(of: 0), 0)
        XCTAssertEqual(TimeScale.place(of: 999), 1)
    }

    func testVoiceOverGetsThereInAFewSteps() {
        XCTAssertEqual(TimeScale.stop(after: 9, up: true), 10)
        XCTAssertEqual(TimeScale.stop(after: 10, up: true), 15)
        XCTAssertEqual(TimeScale.stop(after: 60, up: true), 75)
        XCTAssertEqual(TimeScale.stop(after: 180, up: true), 180)
        XCTAssertEqual(TimeScale.stop(after: 15, up: false), 10)
        XCTAssertEqual(TimeScale.stop(after: 12, up: false), 10)
        XCTAssertEqual(TimeScale.stop(after: 1, up: false), 1)
    }

    // MARK: Repeat

    func testRepeatGoesRound() {
        XCTAssertEqual(PlayOrder.Repeat.off.next(knowsOne: true), .all)
        XCTAssertEqual(PlayOrder.Repeat.all.next(knowsOne: true), .one)
        XCTAssertEqual(PlayOrder.Repeat.one.next(knowsOne: true), .off)
        XCTAssertEqual(PlayOrder.Repeat.all.next(knowsOne: false), .off)
    }

    // MARK: New songs

    private let start = Date(timeIntervalSince1970: 1_000_000)
    private func song(_ title: String, _ artist: String = "Someone") -> SongNews.Song { .init(title: title, artist: artist) }
    /// With the first song already on.
    private func listening() -> SongNews {
        var news = SongNews()
        XCTAssertEqual(news.heard(song("A"), playing: true, at: start), .quiet, "the first song is no news")
        return news
    }

    func testAnotherSongIsNewsOnce() {
        var news = listening()
        XCTAssertEqual(news.heard(song("A"), playing: true, at: start), .same)
        XCTAssertEqual(news.heard(song("B"), playing: true, at: start), .news)
        XCTAssertEqual(news.heard(song("B"), playing: true, at: start), .same, "players tell everything more than once")
        news.settled()
        XCTAssertEqual(news.heard(song("B"), playing: false, at: start), .same)
        XCTAssertEqual(news.heard(song("B"), playing: true, at: start), .same, "the same song goes on")
        XCTAssertEqual(news.heard(song("A"), playing: true, at: start), .news)
    }

    func testAStoppedPlayerForgetsNothing() {
        var news = listening()
        XCTAssertEqual(news.heard(nil, playing: false, at: start), .same)
        XCTAssertEqual(news.heard(song("A"), playing: true, at: start), .same)
        XCTAssertEqual(news.heard(song("B"), playing: false, at: start), .same, "ready to play is not playing")
        XCTAssertEqual(news.heard(song("B"), playing: true, at: start), .news)
    }

    func testWhoClicksNextInTheIslandKnowsIt() {
        var news = listening()
        news.skipped(at: start)
        XCTAssertEqual(news.heard(song("B"), playing: true, at: start + 0.5), .quiet)
        XCTAssertEqual(news.heard(song("C"), playing: true, at: start + 1), .quiet, "one click can pass by several")
        XCTAssertEqual(news.heard(song("D"), playing: true, at: start + 200), .news, "but the next one comes by itself")
    }

    func testAClickWithoutAnAnswerIsForgotten() {
        var news = listening()
        news.skipped(at: start)
        XCTAssertEqual(news.heard(song("B"), playing: true, at: start + SongNews.answer + 1), .news)
        // Someone set the clock back.
        news.skipped(at: start + 5000)
        XCTAssertEqual(news.heard(song("C"), playing: true, at: start), .news)
    }

    func testOnAndBackAgainIsNoNews() {
        var news = listening()
        XCTAssertEqual(news.heard(song("B"), playing: true, at: start), .news)
        XCTAssertEqual(news.heard(song("A"), playing: true, at: start), .quiet)
    }

    func testAnArtistThatComesLaterIsNotAnotherSong() {
        var news = listening()
        XCTAssertEqual(news.heard(song("B", ""), playing: true, at: start), .news)
        XCTAssertEqual(news.heard(song("B", "Band"), playing: true, at: start), .same)
        XCTAssertEqual(news.heard(song("B", "Other band"), playing: true, at: start), .news)
    }
}
