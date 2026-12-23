import EilandCore
import IOKit.pwr_mgt
import XCTest
@testable import Eiland

/// The app without its window: what it shows, and when.
@MainActor
final class ModelTests: XCTestCase {
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("eiland-\(UUID().uuidString)")
        for key in ["timerEnd", "timerPaused", "timerTotal", "timerKind", "disabledFeatures", "shortcut", "screen", "keepsSmall", "finish", "listsDownloads"] { UserDefaults.standard.removeObject(forKey: key) }
    }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    private func model(floating: Bool = false) -> IslandModel {
        let model = IslandModel(folder: folder)
        model.muted = true
        model.levels.turn = { _ in 1 }
        model.levels.register = { _ in true }
        model.shortcut.register = { _, _ in nil }
        model.isAway = { false }
        model.awake.hold = { _ in 7 }
        model.awake.letGo = { _ in }
        model.playerInFront.frontApp = { nil }
        if floating { model.metrics = NotchMetrics(width: 100, height: 24, floating: true, topInset: 3) }
        model.firstIcon = 400
        model.wire()
        return model
    }

    private func start(_ id: String, _ change: (inout Command) -> Void = { _ in }) -> Command {
        var c = Command(.start)
        (c.id, c.title) = (id, id.capitalized)
        change(&c)
        return c
    }

    // MARK: Look

    func testSmallTakesLessRoomAndOpensAsWideAsEver() {
        for floating in [false, true] {
            let model = model(floating: floating)
            model.privacy.pretend(microphone: [])
            for id in ["one", "two", "three"] { XCTAssertTrue(model.handle(start(id)).ok) }
            let wide = model.geometry.width, need = model.iconNeed
            XCTAssertEqual(model.bubbles.count, 2)
            model.preferences.keepsSmall = true
            XCTAssertEqual(model.bubbles.count, 1)
            XCTAssertTrue(model.strip.minimal)
            XCTAssertLessThan(model.geometry.width, wide - 30)
            XCTAssertLessThan(model.iconNeed?.right ?? .infinity, (need?.right ?? 0) - 30)
            // What it asks of the icons is enough to show it like that.
            let end = (model.bubbles.indices.map { model.bubbleRect($0).maxX } + [model.geometry.maxX]).max() ?? 0
            XCTAssertLessThanOrEqual(end, model.iconNeed?.right ?? 0)
            model.expand(.home)
            let open = model.geometry
            model.collapse()
            model.preferences.keepsSmall = false
            model.expand(.home)
            XCTAssertEqual(model.geometry, open)
            model.collapse()
            for id in ["one", "two", "three"] { model.remove("task:" + id) }
        }
    }

    func testSmallAsksNothingOfTheIconsForOneActivityBesideANotch() {
        let model = model()
        model.preferences.keepsSmall = true
        XCTAssertNil(model.iconNeed)
        XCTAssertTrue(model.handle(start("one")).ok)
        XCTAssertNil(model.iconNeed, "its picture stands on the left")
        XCTAssertTrue(model.handle(start("two")).ok)
        XCTAssertNotNil(model.iconNeed)
        model.preferences.keepsSmall = false
        // A loose pill is always there, but then a small one.
        let loose = self.model(floating: true)
        XCTAssertEqual(loose.geometry.width, 100)
        XCTAssertEqual(loose.iconNeed, IconNeed(right: 58, left: 58))
        loose.preferences.keepsSmall = true
        XCTAssertEqual(loose.geometry.width, 38)
        XCTAssertEqual(loose.iconNeed, IconNeed(right: 27, left: 27))
        loose.preferences.keepsSmall = false
    }

    func testLessTransparencyOrMoreContrastMeansBlack() {
        XCTAssertTrue(Finish.isClear(true, lessTransparency: false, moreContrast: false))
        XCTAssertFalse(Finish.isClear(true, lessTransparency: true, moreContrast: false))
        XCTAssertFalse(Finish.isClear(true, lessTransparency: false, moreContrast: true))
        XCTAssertFalse(Finish.isClear(false, lessTransparency: false, moreContrast: false))
    }

    func testGlassIsOnlyForALooseIsland() {
        let model = model(floating: true)
        XCTAssertFalse(model.isGlass, "black, until someone chooses otherwise")
        model.preferences.finish = .glass
        XCTAssertEqual(model.isGlass, Finish.hasGlass)
        model.metrics = NotchMetrics(width: 185, height: 32, floating: false)
        XCTAssertFalse(model.isGlass)
        XCTAssertEqual(Preferences().finish, .glass, "remembered for when it applies again")
        model.preferences.finish = .black
    }

    // MARK: Timer

    func testATimerThatEndedDuringSleepIsToldWithoutNoise() {
        let model = model()
        model.timer.onFinish(300, Date(timeIntervalSinceNow: -36_000))
        XCTAssertNil(model.ringing)
        guard case .timerMissed(300, _, .plain)? = model.alert?.kind else { return XCTFail("\(String(describing: model.alert))") }
        XCTAssertEqual(model.alert?.face?.title, tr("Timer Done", "Timer klaar"))
    }

    func testATimerOnTimeRings() {
        let model = model()
        model.timer.onFinish(300, Date())
        XCTAssertNotNil(model.ringing)
    }

    func testMoreTimeInsteadOfStartingOver() {
        let model = model()
        model.timer.start(3600)
        model.timer.add(300)
        XCTAssertEqual(model.timer.remaining(at: Date()), 3900, accuracy: 1)
        XCTAssertEqual(model.timer.total, 3900)
        model.timer.togglePause()
        model.timer.add(60)
        XCTAssertEqual(model.timer.remaining(at: Date()), 3960, accuracy: 1)
        model.timer.add(48 * 3600)
        XCTAssertEqual(model.timer.remaining(at: Date()), 24 * 3600, accuracy: 1)
        model.timer.cancel()
        model.timer.add(60)
        XCTAssertFalse(model.timer.isActive)
    }

    func testSettingTheClockDoesNotChangeATimer() {
        let timer = Countdown()
        timer.start(300)
        timer.clockChanged(to: Date(timeIntervalSinceNow: 3600))
        guard case .running(let end) = timer.state else { return XCTFail() }
        XCTAssertEqual(end.timeIntervalSinceNow, 3900, accuracy: 1, "an hour later on the clock, so the end is too")
        timer.clockChanged(to: Date(timeIntervalSinceNow: 3600))
        guard case .running(let same) = timer.state else { return XCTFail() }
        XCTAssertEqual(same.timeIntervalSince(end), 0, accuracy: 0.6, "and only once")
        timer.cancel()
    }

    func testRoundsOfFocus() {
        let model = model()
        var focus = Command(.timer)
        XCTAssertTrue(focus.setTimer("focus"))
        XCTAssertTrue(model.handle(focus).ok)
        XCTAssertEqual(model.timer.kind, .focus(round: 1))
        XCTAssertEqual(model.name(of: IslandModel.timerID), "Focus")
        // As after a restart in the middle.
        let restored = Countdown()
        restored.restore()
        XCTAssertEqual(restored.kind, .focus(round: 1))
        restored.cancel()
        model.timer.onFinish(1500, Date())
        XCTAssertEqual(model.alert?.kind, .timerDone(1500, .focus(round: 1)))
        XCTAssertEqual(model.alert?.face?.title, tr("Time for a Break", "Tijd voor pauze"))
        // An ordinary timer after that is an ordinary timer.
        model.timer.start(60)
        XCTAssertEqual(model.timer.kind, .plain)
        XCTAssertNil(model.alert)
        model.timer.cancel()
    }

    // MARK: Keep awake

    func testKeepAwakeEndsOnItsOwn() async throws {
        let awake = KeepAwake()
        var held: [IOPMAssertionID] = [], asked: [TimeInterval?] = []
        awake.hold = { asked.append($0); held.append(UInt32(asked.count)); return UInt32(asked.count) }
        awake.letGo = { id in held.removeAll { $0 == id } }
        XCTAssertTrue(awake.start(for: nil))
        XCTAssertNil(awake.until)
        XCTAssertTrue(awake.start(for: 0.2))
        XCTAssertEqual(held, [2], "never two at once")
        XCTAssertEqual(asked, [nil, 0.2])
        try await Task.sleep(for: .seconds(0.5))
        XCTAssertFalse(awake.isOn)
        XCTAssertEqual(held, [])
        awake.hold = { _ in nil }
        XCTAssertFalse(awake.start(for: 60))
        XCTAssertFalse(awake.isOn, "never says so when macOS did not want to")
    }

    func testALowBatteryLetsTheMacSleep() {
        let model = model()
        XCTAssertTrue(model.awake.start(for: nil))
        model.power.onLow(20)
        XCTAssertFalse(model.awake.isOn)
    }

    // MARK: Is anyone there?

    func testAFilmMeansThatSomeoneIsWatching() {
        let apps: Set<pid_t> = [1, 2]
        func watching(_ holders: [(pid: pid_t, name: String)], front: pid_t?) -> Bool { Presence.isWatching(holders, front: front) { apps.contains($0) } }
        XCTAssertTrue(watching([(1, "TV")], front: 1))
        XCTAssertFalse(watching([(2, "Keeps Awake")], front: 1), "a small app that keeps the screen on says nothing")
        XCTAssertTrue(watching([(3, "com.apple.WebKit.GPU")], front: 1), "the helper of a browser")
        XCTAssertFalse(watching([(4, "caffeinate"), (5, "powerd")], front: 1))
        XCTAssertFalse(watching([], front: 1))
    }

    // MARK: Keyboard

    func testTheKeysGoBackToWhoeverTypes() {
        let keys = ShortcutKeys()
        // A moment and not a number of seconds, because a busy machine sleeps longer than it was told to.
        var pressed = Date(timeIntervalSinceNow: -100)
        keys.sinceAnyKey = { Date().timeIntervalSince(pressed) }
        pressed = Date()
        keys.touched(.open, down: true)
        XCTAssertFalse(keys.isTypingElsewhere, "still holding the key that opened it")
        keys.touched(.open, down: false)
        XCTAssertFalse(keys.isTypingElsewhere)
        Thread.sleep(forTimeInterval: 0.15)
        XCTAssertFalse(keys.isTypingElsewhere)
        pressed = Date()
        XCTAssertTrue(keys.isTypingElsewhere)
    }

    func testTheKeysWalkThroughEverything() {
        let model = model()
        var taken: [ShortcutKeys.Key] = []
        model.shortcut.register = { key, _ in taken.append(key); return nil }
        model.shortcut.sinceAnyKey = { 100 }
        for id in ["build", "pizza"] { XCTAssertTrue(model.handle(start(id)).ok) }
        model.shortcut.touched(.open, down: true)
        XCTAssertEqual(model.page, .activity("task:pizza"))
        XCTAssertEqual(Set(taken), [.left, .right, .press, .close])
        model.shortcut.touched(.right, down: true)
        XCTAssertEqual(model.page, .activity("task:build"))
        model.shortcut.touched(.open, down: true)
        XCTAssertEqual(model.page, .home)
        model.shortcut.touched(.right, down: true)
        XCTAssertEqual(model.page, .activity("task:pizza"))
        model.shortcut.touched(.left, down: true)
        XCTAssertEqual(model.page, .home)
        model.shortcut.touched(.close, down: true)
        XCTAssertNil(model.page)
    }

    func testTheKeysAlsoGoBackWithThePointerOnTheIsland() async throws {
        let model = model()
        var held = 0
        model.shortcut.takesOver = { held += $0 ? 1 : -1 }
        var since: TimeInterval = 100
        model.shortcut.sinceAnyKey = { since }
        XCTAssertTrue(model.handle(start("build")).ok)
        model.shortcut.touched(.open, down: true)
        model.shortcut.touched(.open, down: false)
        XCTAssertEqual(held, 1)
        // The pointer rests on it, which the window says again and again.
        for _ in 0..<4 { model.setHovering(true); try await Task.sleep(for: .seconds(0.08)) }
        XCTAssertEqual(held, 1)
        since = 0
        for _ in 0..<5 { model.setHovering(true); try await Task.sleep(for: .seconds(0.08)) }
        XCTAssertEqual(held, 0, "a space is a space again")
        XCTAssertNotNil(model.page, "the pointer keeps it open")
        // Nor in the menu of Eiland itself.
        since = 100
        model.shortcut.touched(.right, down: true)
        XCTAssertEqual(held, 1)
        model.menuOpen = true
        XCTAssertEqual(held, 0)
        // The pointer goes into the menu, and an arrow key walks through it.
        model.setHovering(false)
        since = 0
        try await Task.sleep(for: .seconds(0.9))
        XCTAssertNotNil(model.page, "never closes underneath its own menu")
        model.menuOpen = false
        model.collapse()
    }

    func testAKeyThatMacOSKeepsDoesNotKeepTheOthers() {
        let keys = ShortcutKeys()
        var asked: [ShortcutKeys.Key] = [], given = 0
        let reference = OpaquePointer(bitPattern: 8)!
        keys.register = { key, _ in asked.append(key); return key == .close ? nil : reference }
        keys.unregister = { _ in given += 1 }
        keys.takeOver(true)
        XCTAssertEqual(asked.count, 4)
        keys.takeOver(false)
        XCTAssertEqual(given, 3)
    }

    // MARK: More than three

    func testEveryActivityCanBeReached() {
        let model = model()
        model.timer.start(600)
        for id in ["music", "build", "pizza", "match"] { XCTAssertTrue(model.handle(start(id)).ok) }
        XCTAssertEqual(model.stack.visible.count, 3)
        model.expand(.activity("task:match"))
        // Clicking the first round button again and again.
        var seen: Set<IslandModel.Page> = []
        for _ in 0..<6 {
            XCTAssertEqual(model.tools.count, 2)
            XCTAssertFalse(model.tools.contains(model.page!))
            seen.insert(model.page!)
            model.expand(model.tools[0])
        }
        XCTAssertEqual(seen.count, 6)
        XCTAssertTrue(seen.contains(.activity(IslandModel.timerID)) && seen.contains(.home))
        model.timer.cancel()
    }

    func testWithTwoActivitiesTheButtonsStayTheOtherOneAndTheOverview() {
        let model = model()
        for id in ["build", "pizza"] { XCTAssertTrue(model.handle(start(id)).ok) }
        model.expand(.activity("task:build"))
        XCTAssertEqual(model.tools, [.activity("task:pizza"), .home])
    }

    // MARK: Restart

    func testYourOwnActivitiesGoOnAfterARestart() throws {
        let first = model(), end = Date(timeIntervalSinceNow: 1200)
        XCTAssertTrue(first.handle(start("pizza") { $0.until = end.timeIntervalSince1970; $0.alert = true }).ok)
        XCTAssertTrue(first.handle(start("backup") { $0.progress = 0.2 }).ok)
        XCTAssertTrue(first.handle(start("gone")).ok)
        XCTAssertTrue(first.handle(start("build") { $0.attached = true }).ok)
        var news = Command(.update)
        (news.id, news.progress) = ("backup", 0.6)
        XCTAssertTrue(first.handle(news).ok)
        var stop = Command(.stop)
        stop.id = "gone"
        XCTAssertTrue(first.handle(stop).ok)

        let second = model()
        second.restoreForTest()
        XCTAssertEqual(second.stack.ids, ["task:backup", "task:pizza"])
        XCTAssertEqual(second.tasks["task:backup"]?.progress, 0.6)
        XCTAssertEqual(try XCTUnwrap(second.tasks["task:pizza"]?.until).timeIntervalSince(end), 0, accuracy: 0.01)
        XCTAssertNil(second.alert, "that is not new any more")
        XCTAssertNil(second.tasks["task:build"], "a command that is followed tells its own story")
    }

    func testWhatIsOverDoesNotComeBack() {
        let first = model(), now = Date().timeIntervalSince1970
        for (id, since, until) in [("old", now - 9 * 3600, 0), ("late", now - 7200, now - 3600), ("just", now - 7200, now - 60)] {
            var kept = start(id) { $0.since = since; $0.until = until > 0 ? now + 100 : nil }
            XCTAssertTrue(first.handle(kept).ok)
            // As it would be on disk after so much time.
            kept.until = until
            first.keepForTest(kept)
        }
        let second = model()
        second.restoreForTest()
        XCTAssertEqual(second.stack.ids, ["task:just"])
        XCTAssertEqual(second.tasks["task:just"]?.value, tr("now", "nu"))
        XCTAssertNil(second.tasks["task:just"]?.until)
    }

    func testAPlannedActivityCanChangeAndARunningOneCannotMove() {
        let model = model(), later = Date(timeIntervalSinceNow: 7200).timeIntervalSince1970
        XCTAssertTrue(model.handle(start("match") { $0.at = later }).ok)
        var news = Command(.update)
        (news.id, news.title, news.at) = ("match", "Ajax", later + 600)
        XCTAssertTrue(model.handle(news).ok)
        XCTAssertEqual(model.schedule.commands.first?.title, "Ajax")
        XCTAssertEqual(model.schedule.next?.timeIntervalSince1970, later + 600)
        XCTAssertTrue(model.handle(start("pizza")).ok)
        news.id = "pizza"
        XCTAssertFalse(model.handle(news).ok)
        model.callOff("match")
    }

    func testStatusTellsWhatRunsAndWhatComes() {
        let model = model()
        XCTAssertEqual(model.handle(Command(.status)).text, tr("Nothing in the island right now", "Er staat nu niets in het eiland"))
        model.timer.start(300)
        XCTAssertTrue(model.handle(start("backup") { $0.progress = 0.4; $0.detail = "Part 2" }).ok)
        XCTAssertTrue(model.handle(start("match") { $0.at = Date(timeIntervalSinceNow: 7200).timeIntervalSince1970 }).ok)
        let lines = model.handle(Command(.status)).text?.components(separatedBy: "\n") ?? []
        XCTAssertEqual(lines.count, 3)
        XCTAssertEqual(lines.first, "timer: 5:00")
        XCTAssertEqual(lines.dropFirst().first, "backup: Backup, Part 2, 40%")
        XCTAssertTrue(lines.last?.hasPrefix("match: ") == true)
        model.timer.cancel()
        model.callOff("match")
    }

    // MARK: Alerts

    func testTheLatestLowBatteryIsTheOnlyOne() {
        let model = model()
        model.power.onLow(20)
        model.power.onLow(10)
        XCTAssertEqual(model.alerts.map(\.kind), [.lowBattery(10)])
    }

    func testAnAlertWaitsForSomeoneToSeeIt() async throws {
        let model = model()
        model.isAway = { true }
        model.linkFailed("no wait")
        XCTAssertFalse(try XCTUnwrap(model.alert).waitsForYou, "what you just did yourself needs no waiting")
        model.dismiss(try XCTUnwrap(model.alert).id)
        model.downloads.onFinish("film.mov", nil)
        XCTAssertTrue(try XCTUnwrap(model.alert).waitsForYou)
        XCTAssertFalse(try XCTUnwrap(model.alert).isStale)
    }

    func testSeveralDownloadsFoldOut() throws {
        for floating in [false, true] {
            let model = model(floating: floating)
            var shown: [URL] = []
            model.reveal = { shown.append($0) }
            model.preferences.listsDownloads = false
            let film = URL(fileURLWithPath: "/nowhere/Film.mp4.crdownload")
            var list = [Download(name: "Film.mp4", file: film, received: 1_000_000, total: 4_000_000), Download(name: "Song.m4a", received: 1_000_000, total: 1_000_000)]
            model.downloads.onChange(list)
            let task = try XCTUnwrap(model.tasks[IslandModel.downloadsID])
            XCTAssertEqual(task.title, "2 downloads")
            XCTAssertEqual(task.progress, 0.4)
            model.expand(.activity(IslandModel.downloadsID))
            let closed = model.geometry
            model.preferences.listsDownloads = true
            XCTAssertTrue(model.showsEachDownload)
            XCTAssertEqual(model.geometry.height, closed.height + DownloadList.height(2))
            XCTAssertEqual(model.geometry.width, closed.width)
            // More than there is room for does not make it higher and higher.
            for number in 3...12 { list.append(Download(name: "\(number).zip", received: 0, total: 100)) }
            model.downloads.onChange(list)
            XCTAssertEqual(model.geometry.height, closed.height + DownloadList.height(12))
            XCTAssertEqual(DownloadList.height(12), DownloadList.height(6))
            XCTAssertLessThan(model.geometry.y + model.geometry.height + (floating ? 50 : 40), IslandPanel.size.height, "and it fits in the window, with the shadow or the round buttons")
            model.show(list[0])
            XCTAssertEqual(shown, [film])
            XCTAssertNil(model.page)
            // One download has a page of its own, also for whoever had the list open.
            model.downloads.onChange([list[0]])
            XCTAssertFalse(model.showsEachDownload)
            XCTAssertEqual(model.tasks[IslandModel.downloadsID]?.title, "Film.mp4")
            XCTAssertEqual(model.tasks[IslandModel.downloadsID]?.file, film)
            model.downloads.onChange([])
            XCTAssertNil(model.tasks[IslandModel.downloadsID])
            XCTAssertTrue(model.downloading.isEmpty)
            // It remembers, for the next time.
            XCTAssertTrue(self.model(floating: floating).preferences.listsDownloads)
            // Switched off nothing shows.
            model.toggle(.downloads)
            model.downloads.onChange(list)
            XCTAssertNil(model.tasks[IslandModel.downloadsID])
            model.toggle(.downloads)
        }
    }

    func testAWrongLinkSaysSo() {
        let model = model()
        do { _ = try Command(link: URL(string: "eiland://start?name=a&colour=red")!); XCTFail() } catch {
            model.linkFailed((error as? OptionError)?.message ?? "")
        }
        XCTAssertTrue(model.alert?.face?.detail.contains("colour") == true)
    }

    func testWhatMattersIsStillThereAfterALongTime() async throws {
        let model = model()
        model.isAway = { true }
        for name in ["one.zip", "two.zip", "three.zip"] { model.downloads.onFinish(name, nil) }
        XCTAssertTrue(model.handle(start("pizza") { $0.alert = true }).ok)
        // A lot of small news while nobody is there.
        model.network.onNews(.offline)
        model.network.onNews(.online)
        model.power.onPlugChange(.init(level: 50, pluggedIn: true, charging: true))
        XCTAssertEqual(model.alerts.filter(\.waitsForYou).count, 4)
        XCTAssertFalse(model.alerts.contains { if case .taskNews = $0.kind { var old = $0; old.created = .distantPast; return old.isStale } else { return false } })
    }

    func testNewsThatWaitsStaysTrue() {
        let model = model()
        model.isAway = { true }
        XCTAssertTrue(model.handle(start("match") { $0.value = "0-0" }).ok)
        var news = Command(.update)
        (news.id, news.value, news.alert) = ("match", "1-0", true)
        XCTAssertTrue(model.handle(news).ok)
        (news.value, news.alert) = ("1-1", nil)
        XCTAssertTrue(model.handle(news).ok)
        guard case .taskNews(let task)? = model.alert?.kind else { return XCTFail("\(String(describing: model.alert))") }
        XCTAssertEqual(task.value, "1-1")
    }

    func testAMissedRoundCanStillGoOn() throws {
        let model = model()
        model.timer.start(300, .pause(after: 1))
        model.timer.cancel()
        model.timer.onFinish(300, Date(timeIntervalSinceNow: -900))
        XCTAssertEqual(model.alert?.face?.title, tr("Back to Work", "Weer aan de slag"))
        guard case .timerMissed(_, _, let kind)? = model.alert?.kind else { return XCTFail() }
        XCTAssertEqual(kind.next, .focus(round: 2))
        model.timer.start(1500, .focus(round: 2))
        XCTAssertNil(model.alert, "it went on, so that is no news any more")
        model.timer.cancel()
        XCTAssertNil(model.timer.upNext, "stopped on purpose")
    }

    func testTheMenuKnowsWhatComesNext() async throws {
        let timer = Countdown()
        timer.start(0.1, .focus(round: 4))
        XCTAssertNil(timer.upNext)
        try await Task.sleep(for: .seconds(0.4))
        XCTAssertFalse(timer.isActive)
        XCTAssertEqual(timer.upNext, .pause(after: 4))
    }

    func testACountdownThatTakesLongerCountsAgain() {
        let model = model()
        XCTAssertTrue(model.handle(start("pizza") { $0.until = Date().timeIntervalSince1970 + 60 }).ok)
        model.passDeadlines(asIf: Date(timeIntervalSinceNow: 61))
        XCTAssertEqual(model.tasks["task:pizza"]?.label, .text(tr("now", "nu")))
        var news = Command(.update)
        (news.id, news.until) = ("pizza", Date().timeIntervalSince1970 + 600)
        XCTAssertTrue(model.handle(news).ok)
        guard case .countdown? = model.tasks["task:pizza"]?.label else { return XCTFail("\(String(describing: model.tasks["task:pizza"]?.label))") }
        // What someone wrote there themselves stays.
        news.value = "Gate 12"
        XCTAssertTrue(model.handle(news).ok)
        news.value = nil
        XCTAssertTrue(model.handle(news).ok)
        XCTAssertEqual(model.tasks["task:pizza"]?.label, .text("Gate 12"))
    }

    // MARK: Without a notch

    func testTheBarePillIsNotInTheWayOfMenus() {
        let model = model(floating: true)
        XCTAssertFalse(model.isGone)
        model.retreated = true
        XCTAssertTrue(model.isGone)
        model.power.onLow(10)
        XCTAssertFalse(model.isGone, "an alert is worth it")
        XCTAssertTrue(model.isUrgent)
        model.metrics.floating = false
        model.dismiss(model.alert!.id)
        XCTAssertFalse(model.isGone, "a notch cannot go anywhere")
    }

    // MARK: VoiceOver and other scripts

    func testVoiceOverHearsTheTime() {
        XCTAssertEqual(TaskInfo(id: "a", title: "Pizza", symbol: "bicycle", color: .orange, until: Date(timeIntervalSinceNow: 599.5)).howFar, tr("10:00 left", "nog 10:00"))
        XCTAssertEqual(TaskInfo(id: "a", title: "FaceTime", symbol: "phone", color: .green, started: Date(timeIntervalSinceNow: -75.5), counts: true).howFar, "1:15")
        XCTAssertNil(TaskInfo(id: "a", title: "Build", symbol: "hammer", color: .cyan).howFar)
    }

    func testWhereATextBegins() {
        XCTAssertFalse(Marquee.startsRight("Last Light on the Bay"))
        XCTAssertTrue(Marquee.startsRight("ירושלים של זהב"))
        XCTAssertTrue(Marquee.startsRight("01. انت عمري"))
        XCTAssertFalse(Marquee.startsRight("2026"))
    }
}
