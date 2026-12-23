import EilandCore
import XCTest
@testable import Eiland

/// The whole way of an update, with small apps, throwaway certificates and a GitHub that only exists here. No test
/// touches the network, the login keychain, or an app that somebody uses.
@MainActor
final class UpdaterTests: XCTestCase {
    private static let ground = Bundle(for: UpdaterTests.self).bundleURL.deletingLastPathComponent().appendingPathComponent("update-tests", isDirectory: true)
    private var folder: URL!, apps: URL!, app: URL!
    private var shop: Workshop!
    private var told: [UpdateNews] = [], opened = 0, shown: [URL] = []
    /// The new versions, which run in here too.
    private var successors: [Updater] = []
    private var served = Data()

    override func setUp() async throws {
        folder = Self.ground.appendingPathComponent(UUID().uuidString, isDirectory: true)
        do { shop = try Workshop(folder: folder, keys: Self.ground.appendingPathComponent("throwaway-certificates")) } catch {
            throw XCTSkip("Updates are NOT tested, because this machine cannot make a certificate: \(error)")
        }
        apps = folder.appendingPathComponent("Apps", isDirectory: true)
        app = try shop.app("3.4", build: 10, in: apps)
        (told, opened, shown) = ([], 0, [])
    }
    override func tearDown() async throws {
        PretendGitHub.replies { _ in .init(error: .notConnectedToInternet) }
        successors = []
        guard let folder else { return }
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.appendingPathComponent("Apps").path)
        try? FileManager.default.removeItem(at: folder)
    }

    /// The one that runs. Opening the new version lets that one run in here too, unless it does not work.
    private func updater(_ version: String = "3.4", build: Int = 10, works: Bool = true) -> Updater {
        let updater = Updater(folder: folder.appendingPathComponent("state"))
        updater.app = app
        (updater.version, updater.build) = (AppVersion(version), build)
        (updater.identifier, updater.certificate) = (PretendApp.identifier, shop.certificate)
        updater.configuration = PretendGitHub.configuration
        updater.isRelease = { true }
        updater.mayRestart = { _ in true }
        (updater.settlesIn, updater.reading, updater.greeting, updater.proof, updater.pause, updater.patience) = (0, 0, 0, 0.1, 0.1, 0.5)
        updater.tell = { [weak self] in self?.told.append($0) }
        updater.show = { [weak self] in self?.shown.append($0) }
        updater.startHelper = { folder in DispatchQueue.global().async { UpdateSwap.watch(folder) { _ in } } }
        updater.open = { [weak self] _ in
            guard let self else { return }
            self.opened += 1
            guard works else { return }
            let next = self.updater(self.stands ?? "", build: 99)
            self.successors.append(next)
            next.start()
        }
        return updater
    }

    private var stands: String? { NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String }
    private var names: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: apps.path)) ?? []).sorted() }

    private func until(_ what: String, _ seconds: Double = 30, _ happened: () -> Bool) async {
        for _ in 0..<Int(seconds / 0.05) where !happened() { try? await Task.sleep(for: .seconds(0.05)) }
        XCTAssertTrue(happened(), what)
    }

    /// Asks as someone does from the menu, and waits for the last word.
    private func ask(_ updater: Updater, _ what: String) async -> UpdateNews? {
        told = []
        updater.ask()
        await until("an answer: " + what) {
            switch told.last { case nil, .looking, .installing: false; default: true }
        }
        // It says so first, and is content with itself a little later.
        if case .done = told.last { await until("the old version is thrown away") { UpdateSwap.read(folder.appendingPathComponent("state")) == nil } }
        return told.last
    }

    private func pack(_ make: (URL) throws -> Void) throws -> Data {
        let place = folder.appendingPathComponent(UUID().uuidString, isDirectory: true), zip = folder.appendingPathComponent(UUID().uuidString + ".zip")
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        try make(place)
        try Workshop.run("/usr/bin/ditto", "-c", "-k", place.path, zip.path)
        return try Data(contentsOf: zip)
    }

    /// A good version, or one with something else in it.
    private func zip(_ version: String = "3.5", build: Int = 11, identifier: String = PretendApp.identifier, more: [String: String] = [:], _ change: (URL) throws -> Void = { _ in }) throws -> Data {
        try pack { try change(self.shop.app(version, build: build, in: $0, identifier: identifier, more: more)) }
    }

    private func serve(_ zip: Data, tag: String = "v3.5", _ change: @escaping (inout [String: Any]) -> Void = { _ in }, reply: PretendGitHub.Reply? = nil) {
        served = zip
        let answer = PretendGitHub.answer(tag, zip, change)
        PretendGitHub.replies { request in request.url == Update.feed ? .init(body: answer) : reply ?? .init(body: zip) }
    }

    // MARK: What should work

    func testAnUpdateFromTheMenu() async throws {
        serve(try zip())
        let updater = updater()
        let last = await ask(updater, "a new version")
        XCTAssertEqual(told, [.looking("3.4"), .installing("3.5"), .done("3.5")])
        XCTAssertEqual(last, .done("3.5"))
        XCTAssertEqual(stands, "3.5")
        XCTAssertEqual(names, ["Eiland.app"], "the old version was thrown away")
        XCTAssertNil(UpdateSwap.read(folder.appendingPathComponent("state")))
        XCTAssertNoThrow(try Workshop.run("/usr/bin/codesign", "--verify", "--strict", "--deep", app.path))
    }

    func testByItselfItWaitsForAQuietMoment() async throws {
        serve(try zip())
        let updater = updater()
        var quiet = false
        updater.mayRestart = { asked in XCTAssertFalse(asked); return quiet }
        await updater.look()
        XCTAssertNotNil(updater.ready)
        for _ in 0..<3 { await updater.install() }
        XCTAssertEqual(stands, "3.4")
        XCTAssertEqual(told, [], "and says nothing about it")
        quiet = true
        updater.settlesIn = 3600
        await updater.install()
        XCTAssertEqual(stands, "3.4", "not in the first minutes either")
        updater.settlesIn = 0
        Task { await updater.install() }
        await until("installed") { told == [.done("3.5")] }
        XCTAssertEqual(stands, "3.5")
    }

    func testUpToDate() async throws {
        for tag in ["v3.4", "v3.3", "v3.4.0"] {
            serve(Data("not even a zip".utf8), tag: tag)
            let answer = await ask(updater(), tag)
            XCTAssertEqual(answer, .upToDate("3.4"), tag)
        }
        for key in ["draft", "prerelease"] {
            let zip = try zip()
            var all = try XCTUnwrap(JSONSerialization.jsonObject(with: PretendGitHub.answer("v3.5", zip)) as? [String: Any])
            all[key] = true
            let body = try JSONSerialization.data(withJSONObject: all)
            PretendGitHub.replies { $0.url == Update.feed ? .init(body: body) : .init(body: zip) }
            let answer = await ask(updater(), key)
            XCTAssertEqual(answer, .upToDate("3.4"), key)
        }
        XCTAssertEqual(stands, "3.4")
    }

    func testWithTheSwitchOffItOnlyTellsAndOnlyOnce() async throws {
        serve(try zip())
        let updater = updater()
        updater.isOn = { false }
        await updater.look()
        await updater.look()
        XCTAssertEqual(told, [.available("3.5")])
        XCTAssertNil(updater.ready, "nothing was fetched")
        // Also not after a restart.
        let again = self.updater()
        again.isOn = { false }
        await again.look()
        XCTAssertEqual(told, [.available("3.5")])
        // A click on it.
        let last = await ask(again, "a click")
        XCTAssertEqual(last, .done("3.5"))
        XCTAssertEqual(stands, "3.5")
    }

    func testSomeoneWhoAsksHearsThatItHasToWait() async throws {
        serve(try zip())
        let updater = updater()
        updater.isOn = { false }
        var busy = true
        updater.mayRestart = { _ in !busy }
        let answer = await ask(updater, "files are being made")
        XCTAssertEqual(answer, .waiting("3.5"))
        XCTAssertEqual(stands, "3.4")
        busy = false
        Task { await updater.install() }
        await until("installed after all, although the switch is off") { told.last == .done("3.5") }
    }

    func testTurningItOffThrowsAwayWhatWaited() async throws {
        serve(try zip())
        let updater = updater()
        var on = true
        updater.isOn = { on }
        updater.mayRestart = { _ in false }
        await updater.look()
        let room = try XCTUnwrap(updater.ready?.room)
        on = false
        updater.turned()
        XCTAssertNil(updater.ready)
        XCTAssertFalse(FileManager.default.fileExists(atPath: room.path))
    }

    func testABuildOfADeveloperAsksNothing() async throws {
        PretendGitHub.replies { _ in XCTFail("no request"); return .init(status: 404) }
        let updater = updater()
        updater.isRelease = { false }
        updater.start()
        await updater.look()
        let answer = await ask(updater, "own build")
        XCTAssertEqual(answer, .ownBuild)
        // The real check: these tests do not carry our certificate.
        XCTAssertFalse(Updater(folder: folder).isRelease())
    }

    func testNothingAboutTheUserGoesOut() async throws {
        let zip = try zip(), answer = PretendGitHub.answer("v3.5", zip), lock = NSLock()
        var requests: [URLRequest] = []
        PretendGitHub.replies { request in
            lock.withLock { requests.append(request) }
            return .init(headers: ["Set-Cookie": "id=1; Domain=github.com"], body: request.url == Update.feed ? answer : zip)
        }
        _ = await ask(updater(), "requests")
        XCTAssertEqual(requests.map(\.url), [Update.feed, PretendGitHub.file])
        for request in requests {
            let headers = request.allHTTPHeaderFields ?? [:]
            XCTAssertEqual(headers["User-Agent"], "Eiland")
            XCTAssertEqual(headers["Accept-Language"], "en")
            XCTAssertNil(headers["Cookie"])
            XCTAssertNil(request.url?.query)
        }
        let settings = Updater.privately(asked: false)
        XCTAssertNil(settings.httpCookieStorage)
        XCTAssertNil(settings.urlCache)
        XCTAssertNil(settings.urlCredentialStorage)
    }

    func testWhereItCannotBeReplaced() async throws {
        serve(try zip())
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: apps.path)
        let updater = updater()
        await updater.look()
        await updater.look()
        XCTAssertEqual(told, [.byHand("3.5")], "once")
        let answer = await ask(updater, "asked")
        XCTAssertEqual(answer, .byHand("3.5"), "and to whoever asks")
        XCTAssertEqual(opened, 0)
    }

    func testADayWithoutAQuietMoment() async throws {
        serve(try zip())
        let updater = updater()
        updater.mayRestart = { $0 }
        await updater.look()
        let room = try XCTUnwrap(updater.ready?.room), hour = 3600.0
        updater.wake()
        XCTAssertEqual(told, [], "the first day nobody has to know")
        updater.ready?.since = Date(timeIntervalSinceNow: -25 * hour)
        for _ in 0..<3 { updater.wake() }
        XCTAssertEqual(told, [.available("3.5")], "and after that once")
        XCTAssertEqual(updater.ready?.room, room, "what was fetched already is still good")
        // By now there may be a newer one.
        serve(try zip("3.6", build: 12), tag: "v3.6")
        updater.ready?.since = Date(timeIntervalSinceNow: -8 * 24 * hour)
        updater.wake()
        await until("a new look") { updater.ready?.release.version == AppVersion("3.6") }
        XCTAssertFalse(FileManager.default.fileExists(atPath: room.path))
        // A click on it.
        let last = await ask(updater, "a click")
        XCTAssertEqual(last, .done("3.6"))
    }

    func testWhatCannotBeReplacedIsNotFetchedEveryDay() async throws {
        struct NoHelper: Error {}
        let good = try zip(), answer = PretendGitHub.answer("v3.5", good), lock = NSLock()
        var fetched = 0
        PretendGitHub.replies { request in
            if request.url != Update.feed { lock.withLock { fetched += 1 } }
            return .init(body: request.url == Update.feed ? answer : good)
        }
        let updater = updater()
        updater.startHelper = { _ in throw NoHelper() }
        for _ in 0..<3 { await updater.look() }
        XCTAssertEqual(fetched, 1)
        XCTAssertEqual(told, [.byHand("3.5")])
        XCTAssertEqual(stands, "3.4")
        XCTAssertEqual(names, ["Eiland.app"])
    }

    // MARK: A new version that does not work

    /// With the numbers of the real thing: a version that stops in its first two minutes can still be undone.
    func testTheOldVersionStandsByForTwoMinutes() async throws {
        let new = try shop.app("3.5", build: 11, in: folder.appendingPathComponent("room")), state = folder.appendingPathComponent("state")
        var swap = UpdateSwap(from: "3.4", to: "3.5", app: app)
        try swap.replace(with: new, in: state) {}
        let next = Updater(folder: state)
        XCTAssertEqual(next.proof, 120)
        next.app = app
        (next.version, next.build, next.greeting) = (AppVersion("3.5"), 11, 0)
        next.tell = { [weak self] in self?.told.append($0) }
        next.start()
        await until("it says that it is there") { told == [.done("3.5")] }
        try? await Task.sleep(for: .seconds(0.5))
        XCTAssertEqual(names.count, 2)
        XCTAssertEqual(UpdateSwap.read(state)?.state, .arrived)
        // Someone who quits it is content with it.
        next.quit()
        XCTAssertEqual(names, ["Eiland.app"])
        XCTAssertEqual(stands, "3.5")
        XCTAssertNil(UpdateSwap.read(state))
    }

    func testWhoeverDidNotAskHearsOfItToo() async throws {
        serve(try zip())
        let updater = updater(works: false)
        await updater.look()
        XCTAssertEqual(opened, 1)
        XCTAssertEqual(stands, "3.4")
        XCTAssertEqual(told, [.byHand("3.5")])
        for _ in 0..<3 { await updater.look() }
        XCTAssertEqual(told, [.byHand("3.5")], "once")
        XCTAssertEqual(opened, 1)
    }

    /// On a busy Mac it comes late, and it can also be gone. A version that does not work must never stay there.
    func testASlowHelperAndNone() async throws {
        for delay in [3.2, nil] {
            told = []
            // It must not remember that this version is bad.
            try? FileManager.default.removeItem(at: folder.appendingPathComponent("state"))
            let updater = updater(works: false)
            updater.startHelper = { folder in
                guard let delay else { return }
                DispatchQueue.global().asyncAfter(deadline: .now() + delay) { UpdateSwap.watch(folder) { _ in } }
            }
            serve(try zip())
            await updater.look()
            XCTAssertEqual(stands, "3.4", "\(delay ?? 0)")
            XCTAssertEqual(names, ["Eiland.app"])
            XCTAssertEqual(told, [.byHand("3.5")])
            XCTAssertNil(UpdateSwap.read(folder.appendingPathComponent("state")))
        }
    }

    /// The old one had to be opened again, because it was gone.
    func testAfterAStartTheOldVersionKnowsWhatHappened() throws {
        let release = Update.Release(version: AppVersion("3.5")!, file: PretendGitHub.file, size: 1, sha256: "")
        for wasTried in [true, false] {
            let state = folder.appendingPathComponent("state-\(wasTried)")
            var swap = UpdateSwap(from: "3.4", to: "3.5", app: app)
            try swap.move(to: .undone, in: state)
            var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(swap)) as? [String: Any])
            json["wasTried"] = wasTried
            try JSONSerialization.data(withJSONObject: json).write(to: state.appendingPathComponent("updating.json"))
            let old = Updater(folder: state)
            old.version = AppVersion("3.4")
            told = []
            old.tell = { [weak self] in self?.told.append($0) }
            old.start()
            XCTAssertEqual(old.memory.avoids(release, now: Date()), wasTried, "one that never got its turn is not to blame")
            XCTAssertEqual(told, wasTried ? [.byHand("3.5")] : [])
            XCTAssertNil(UpdateSwap.read(state))
        }
    }

    /// Something else wrote it, or another version did it in another way. Then it starts again, and still works.
    func testAMemoryThatCannotBeRead() throws {
        for (number, text) in [#"{"failures":2,"bad":["3.5"]}"#, "{", ""].enumerated() {
            let state = folder.appendingPathComponent("memory-\(number)")
            try FileManager.default.createDirectory(at: state, withIntermediateDirectories: true)
            try Data(text.utf8).write(to: state.appendingPathComponent("update.json"))
            XCTAssertEqual(Updater(folder: state).memory, UpdateMemory())
        }
    }

    /// The disk is full, or here: the folder is locked, right after they changed places.
    func testWhenNothingCanBeWrittenDownTheOldOneComesBack() async throws {
        serve(try zip())
        let updater = updater(), state = folder.appendingPathComponent("state")
        updater.startHelper = { folder in
            DispatchQueue.global().async { UpdateSwap.watch(folder) { _ in } }
            usleep(200_000)
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        }
        await updater.look()
        XCTAssertEqual(opened, 0)
        XCTAssertEqual(stands, "3.4")
        XCTAssertEqual(names, ["Eiland.app"])
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: state.path)
    }

    func testWhatWasChangedAtTheLastMomentIsNotOpened() async throws {
        serve(try zip())
        let updater = updater()
        updater.startHelper = { [weak updater] folder in
            // The check is behind us, and they change places after this.
            if let new = updater?.ready?.app { try Data("Another picture".utf8).write(to: new.appendingPathComponent("Contents/Resources/picture.txt")) }
            DispatchQueue.global().async { UpdateSwap.watch(folder) { _ in } }
        }
        await updater.look()
        XCTAssertEqual(opened, 0)
        XCTAssertEqual(stands, "3.4")
        XCTAssertEqual(names, ["Eiland.app"])
    }

    func testTheOldVersionComesBackAndTheNewOneIsBad() async throws {
        serve(try zip())
        let updater = updater(works: false)
        let answer = await ask(updater, "a version that does not start")
        XCTAssertEqual(answer, .byHand("3.5"))
        XCTAssertEqual(opened, 1)
        XCTAssertEqual(stands, "3.4")
        XCTAssertEqual(names, ["Eiland.app"])
        // By itself never again, also not after a restart.
        told = []
        await updater.look()
        await self.updater(works: false).look()
        XCTAssertEqual(told, [])
        XCTAssertEqual(opened, 1)
        // A later one gets its chance.
        serve(try zip("3.6", build: 12), tag: "v3.6")
        let next = await ask(self.updater(), "the version after that")
        XCTAssertEqual(next, .done("3.6"))
    }

    // MARK: Attacks

    /// Where an attack has to end. Otherwise one that stops too early would prove nothing about what comes after that.
    private enum Gate { case way, zip, app }

    /// Nothing may change, whatever comes in.
    private func survives(_ what: String, at gate: Gate, _ expected: UpdateNews = .failed) async {
        let updater = updater()
        let answer = await ask(updater, what)
        let release = Update.Release(version: AppVersion("3.5")!, file: PretendGitHub.file, size: served.count, sha256: Updater.sha256(served))
        XCTAssertEqual(updater.memory.avoids(release, now: Date()), gate != .way, "gate: " + what)
        if gate != .way { XCTAssertEqual(UpdateArchive.isSafe(served), gate == .app, "gate: " + what) }
        XCTAssertEqual(answer, expected, what)
        XCTAssertNil(updater.ready, what)
        XCTAssertEqual(stands, "3.4", what)
        XCTAssertEqual(names, ["Eiland.app"], what)
        XCTAssertEqual(opened, 0, what)
        XCTAssertNil(UpdateSwap.read(folder.appendingPathComponent("state")), what)
        // Each starts with a clean slate.
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("state"))
    }

    func testAFileThatIsNotWhatWasPromised() async throws {
        let good = try zip()
        serve(good, { $0["digest"] = "sha256:" + String(repeating: "0", count: 64) })
        await survives("another checksum", at: .way)
        serve(good, { $0["size"] = good.count - 1 })
        await survives("larger than promised", at: .way)
        serve(good, { $0["size"] = good.count + 1 })
        await survives("smaller than promised", at: .way)
        serve(good, reply: .init(headers: ["Content-Length": "10"], body: good + Data(count: 5_000_000)))
        await survives("much larger than it says itself", at: .way)
        serve(good, reply: .init(body: good, breaksOff: true))
        await survives("half a download", at: .way, .offline)
        serve(good, reply: .init(status: 500, body: good))
        await survives("an error of the server", at: .way)
    }

    func testOtherAddresses() async throws {
        let good = try zip()
        for address in ["http://github.com/Eiland.zip", "https://example.com/Eiland.zip", "file:///tmp/Eiland.zip", "https://github.com.example.com/Eiland.zip"] {
            serve(good) { $0["browser_download_url"] = address }
            await survives(address, at: .way)
        }
        // GitHub itself, or whoever poses as it, sends us somewhere else.
        for address in ["https://example.com/Eiland.zip", "http://objects.githubusercontent.com/Eiland.zip", "http://github.com/Eiland.zip"] {
            let answer = PretendGitHub.answer("v3.5", good), moved = URL(string: address)!
            PretendGitHub.replies { request in
                if request.url == moved { XCTFail("never asks there: \(address)") }
                return request.url == Update.feed ? .init(body: answer) : request.url == moved ? .init(body: good) : .init(moved: moved)
            }
            await survives("the file is at " + address, at: .way)
            PretendGitHub.replies { $0.url == moved ? .init(body: answer) : .init(moved: moved) }
            await survives("the answer is at " + address, at: .way)
        }
    }

    func testTheStorageOfGitHubIsFine() async throws {
        let good = try zip(), answer = PretendGitHub.answer("v3.5", good), storage = URL(string: "https://release-assets.githubusercontent.com/123?sig=abc")!
        PretendGitHub.replies { $0.url == Update.feed ? .init(body: answer) : $0.url == storage ? .init(body: good) : .init(moved: storage) }
        let answered = await ask(updater(), "a redirect")
        XCTAssertEqual(answered, .done("3.5"))
    }

    func testAnswersThatMakeNoSense() async {
        for (what, reply, news) in [("too many requests", .init(status: 403, body: Data("{}".utf8)), .failed), ("not there", .init(status: 404), .failed), ("the page of a hotel", .init(body: Data("<html>".utf8)), .failed),
                                    ("endless", .init(body: Data(count: Update.largestAnswer + 1)), .failed), ("no internet", .init(error: .notConnectedToInternet), .offline)] as [(String, PretendGitHub.Reply, UpdateNews)] {
            PretendGitHub.replies { _ in reply }
            await survives(what, at: .way, news)
        }
        serve(Data(), tag: "newest")
        await survives("a tag that is no version", at: .way)
    }

    func testAnAppThatIsNotOurs() async throws {
        serve(try zip { try self.shop.sign($0, with: self.shop.other) })
        await survives("another certificate", at: .app)
        serve(try zip { try Workshop.run("/usr/bin/codesign", "--force", "--identifier", PretendApp.identifier, "--sign", "-", $0.path) })
        await survives("no certificate", at: .app)
        serve(try zip { try Workshop.run("/usr/bin/codesign", "--remove-signature", $0.path) })
        await survives("no signature", at: .app)
        serve(try zip(identifier: "local.other"))
        await survives("our certificate on another app", at: .app)
        serve(try zip(identifier: "local.other") { try self.shop.sign($0) })
        await survives("our certificate, and another name inside", at: .app)
    }

    func testAnAppThatWasChangedAfterwards() async throws {
        serve(try zip { try Data("Another picture".utf8).write(to: $0.appendingPathComponent("Contents/Resources/picture.txt")) })
        await survives("a file was changed", at: .app)
        serve(try zip { try Data("x".utf8).write(to: $0.appendingPathComponent("Contents/Resources/more.txt")) })
        await survives("a file was added", at: .app)
        serve(try zip { try FileManager.default.removeItem(at: $0.appendingPathComponent("Contents/Resources/picture.txt")) })
        await survives("a file is gone", at: .app)
        serve(try zip { try Data("x".utf8).write(to: $0.appendingPathComponent("more.txt")) })
        await survives("a file beside the contents", at: .app)
        serve(try zip { app in
            let helper = app.appendingPathComponent("Contents/Helpers/eiland")
            try FileManager.default.removeItem(at: helper)
            try FileManager.default.copyItem(at: URL(fileURLWithPath: "/usr/bin/false"), to: helper)
        })
        await survives("another command inside", at: .app)
    }

    func testAnAppThatIsNotTheRightOne() async throws {
        serve(try zip("3.3", build: 9))
        await survives("an old release that says it is new", at: .app)
        serve(try zip("3.5", build: 10))
        await survives("a build that is not newer", at: .app)
        serve(try zip("3.5", build: 11, more: ["LSMinimumSystemVersion": "99.0"]))
        await survives("for a macOS that is not out yet", at: .app)
        serve(try zip("3.6", build: 12))
        await survives("another version than the one that was promised", at: .app)
        #if arch(arm64)
        serve(try zip { app in
            let program = app.appendingPathComponent("Contents/MacOS/Eiland")
            try Workshop.run("/usr/bin/lipo", "/usr/bin/true", "-thin", "x86_64", "-output", program.path)
            try self.shop.sign(app)
        })
        await survives("only for Intel", at: .app)
        #endif
    }

    func testAZipWithSomethingElseInIt() async throws {
        let good = try zip(), files = FileManager.default
        serve(try pack { place in
            _ = try self.shop.app("3.5", build: 11, in: place)
            try files.copyItem(at: place.appendingPathComponent("Eiland.app"), to: place.appendingPathComponent("Other.app"))
        })
        await survives("two apps", at: .zip)
        serve(try pack { place in
            _ = try self.shop.app("3.5", build: 11, in: place)
            try Data("x".utf8).write(to: place.appendingPathComponent("Read me.txt"))
        })
        await survives("something beside it", at: .zip)
        serve(try pack { try files.createSymbolicLink(atPath: $0.appendingPathComponent("Eiland.app").path, withDestinationPath: self.app.path) })
        await survives("a link instead of an app", at: .zip)
        serve(try zip { try files.createSymbolicLink(atPath: $0.appendingPathComponent("Contents/Resources/link").path, withDestinationPath: "/Users") })
        await survives("a link inside", at: .zip)
        serve(Data((0..<20_000).map { _ in UInt8.random(in: 0...255) }))
        await survives("no zip at all", at: .zip)
        serve(good.prefix(good.count / 2))
        await survives("half a zip", at: .zip)
        // The same length, so that the rest of the zip stays right.
        let name = "Eiland.app/Contents/Resources/picture.txt", bad = "../../../../../../eiland-climbed-out-1234"
        XCTAssertEqual(name.utf8.count, bad.utf8.count)
        var climbs = good
        while let range = climbs.range(of: Data(name.utf8)) { climbs.replaceSubrange(range, with: Data(bad.utf8)) }
        XCTAssertNotEqual(climbs, good)
        serve(climbs)
        await survives("a path that climbs out", at: .zip)
    }

    func testAFileThatDidNotPassIsNotFetchedEveryDay() async throws {
        let bad = try zip { try self.shop.sign($0, with: self.shop.other) }, answer = PretendGitHub.answer("v3.5", bad), lock = NSLock()
        var fetched = 0
        PretendGitHub.replies { request in
            if request.url != Update.feed { lock.withLock { fetched += 1 } }
            return .init(body: request.url == Update.feed ? answer : bad)
        }
        let updater = updater()
        for _ in 0..<3 { await updater.look() }
        XCTAssertEqual(fetched, 1)
        XCTAssertEqual(told, [])
        let asked = await ask(updater, "asked")
        XCTAssertEqual(asked, .byHand("3.5"))
    }

    func testSomeoneChangesItWhileItWaits() async throws {
        serve(try zip())
        let updater = updater()
        updater.mayRestart = { _ in false }
        await updater.look()
        let ready = try XCTUnwrap(updater.ready)
        try Data("x".utf8).write(to: ready.app.appendingPathComponent("Contents/Resources/picture.txt"))
        updater.mayRestart = { _ in true }
        await updater.install()
        XCTAssertEqual(stands, "3.4")
        XCTAssertEqual(opened, 0)
        XCTAssertNil(updater.ready)
    }

    func testAVersionThatWasInstalledByHandStays() async throws {
        serve(try zip())
        let updater = updater()
        updater.mayRestart = { _ in false }
        await updater.look()
        try FileManager.default.removeItem(at: app)
        _ = try shop.app("3.6", build: 12, in: apps)
        updater.mayRestart = { _ in true }
        await updater.install()
        XCTAssertEqual(stands, "3.6")
        XCTAssertEqual(opened, 0)
    }

    // MARK: The island

    private func model() -> IslandModel {
        let model = IslandModel(folder: folder.appendingPathComponent("model"))
        model.muted = true
        model.isAway = { true }
        model.awake.hold = { _ in 7 }
        model.awake.letGo = { _ in }
        model.playerInFront.frontApp = { nil }
        model.firstIcon = 400
        model.wire()
        model.updater.show = { [weak self] in self?.shown.append($0) }
        model.updater.isRelease = { false }
        return model
    }

    func testAQuietMoment() throws {
        let model = model()
        XCTAssertTrue(model.mayRestart(asked: false))
        /// - Parameter lost: it would not come back, so whoever asks has to wait as well.
        func not(_ what: String, lost: Bool = false, _ begin: () -> Void, _ end: () -> Void) {
            begin()
            XCTAssertFalse(model.mayRestart(asked: false), what)
            XCTAssertEqual(model.mayRestart(asked: true), !lost, "asked: " + what)
            end()
            XCTAssertTrue(model.mayRestart(asked: false), "after: " + what)
        }
        not("someone is there", { model.isAway = { false } }, { model.isAway = { true } })
        not("the pointer is near", { model.pointerIsNear = { true } }, { model.pointerIsNear = { false } })
        not("the pointer is on it", { model.setHovering(true) }, { model.setHovering(false) })
        not("it is open", { model.expand(.home) }, { model.collapse() })
        not("a timer", { model.timer.start(600) }, { model.timer.cancel() })
        not("a paused timer", { model.timer.start(600); model.timer.togglePause() }, { model.timer.cancel() })
        not("a timer that rings", lost: true, { model.timer.onFinish(300, Date()) }, { model.alert.map { model.dismiss($0.id) } })
        not("news that waits", { model.downloads.onFinish("a.zip", nil) }, { model.alert.map { model.dismiss($0.id) } })
        not("keeping awake", lost: true, { model.awake.start(for: nil) }, { model.awake.stop() })
        not("an open menu", lost: true, { model.menuOpen = true }, { model.menuOpen = false })
        not("a question", lost: true, { model.hasQuestion = { true } }, { model.hasQuestion = { false } })
        not("the microphone", lost: true, { model.privacy.pretend(microphone: ["Zoom"]) }, { model.privacy.pretend(microphone: []) })
        not("the camera", lost: true, { model.privacy.pretend(microphone: [], camera: true) }, { model.privacy.pretend(microphone: []) })
        not("files above it", lost: true, { _ = model.offer([.airDrop]) }, { model.withdrawOffer() })
        not("a download", { model.downloads.onChange([Download(name: "a.zip", received: 1, total: nil)]) }, { model.downloads.onChange([]) })
        var command = Command(.start), stop = Command(.stop)
        (command.id, stop.id) = ("pizza", "pizza")
        not("your own activity", { XCTAssertTrue(model.handle(command).ok) }, { XCTAssertTrue(model.handle(stop).ok) })
        command.at = Date().timeIntervalSince1970 + 60
        not("one that is about to begin", { XCTAssertTrue(model.handle(command).ok) }, { model.callOff("pizza") })
        command.at = Date().timeIntervalSince1970 + 3600
        XCTAssertTrue(model.handle(command).ok)
        XCTAssertTrue(model.mayRestart(asked: false), "one for later is on disk")
        model.callOff("pizza")
    }

    func testItSaysWhyItWaits() {
        let model = model()
        model.updater.tell(.waiting("3.5"))
        XCTAssertEqual(model.alert?.kind, .update(.waiting("3.5")))
        XCTAssertTrue(model.awake.start(for: nil))
        model.updater.tell(.waiting("3.5"))
        XCTAssertEqual(model.alert?.kind, .update(.awake("3.5")), "Keep Awake can be on for days")
        XCTAssertEqual(model.alerts.count, 1)
        model.awake.stop()
    }

    func testBehindTheLockScreen() {
        let model = model()
        model.isAway = { false }
        model.pointerIsNear = { true }
        model.music.simulate(.init(player: .spotify, title: "Song", artist: "Artist", album: "", duration: 200), playing: true, position: 5, artwork: nil)
        XCTAssertFalse(model.mayRestart(asked: false), "someone hears it and looks at it")
        model.screenLocked()
        XCTAssertTrue(model.mayRestart(asked: false))
        model.timer.start(600)
        XCTAssertFalse(model.mayRestart(asked: false))
        model.timer.cancel()
        model.music.stop()
    }

    func testTheAnswerTakesThePlaceOfTheQuestion() throws {
        let model = model()
        model.updater.tell(.looking("3.4"))
        let id = try XCTUnwrap(model.alert).id
        model.updater.tell(.upToDate("3.4"))
        XCTAssertEqual(model.alerts.count, 1)
        XCTAssertEqual(model.alert?.id, id, "the island does not close and open again in between")
        XCTAssertEqual(model.alert?.kind, .update(.upToDate("3.4")))
        XCTAssertFalse(try XCTUnwrap(model.alert).waitsForYou)
        model.updater.tell(.done("3.5"))
        XCTAssertTrue(try XCTUnwrap(model.alert).waitsForYou, "whoever was away hears it when they are back")
        model.clickAlert()
        XCTAssertEqual(shown, [Update.news])
        XCTAssertNil(model.alert)
        // Something to click on, and not only words.
        model.updater.tell(.available("3.5"))
        model.clickAlert()
        XCTAssertEqual(model.alerts.map(\.kind), [.update(.ownBuild)])
        model.clickAlert()
        XCTAssertEqual(shown, [Update.news, Update.page])
    }
}
