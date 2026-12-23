import Foundation
import XCTest
@testable import EilandCore

final class UpdateTests: XCTestCase {
    private func version(_ text: String) throws -> AppVersion { try XCTUnwrap(AppVersion(text), text) }

    // MARK: Versions

    func testVersionsCompareAsNumbers() throws {
        let sorted = ["2", "3.0", "3.3", "3.4", "3.4.1", "3.9", "3.10", "3.10.2", "4"]
        for (i, a) in sorted.enumerated() {
            for (j, b) in sorted.enumerated() { XCTAssertEqual(try version(a) < version(b), i < j, "\(a) and \(b)") }
        }
        XCTAssertEqual(try version("3.4"), try version("3.4.0"))
        XCTAssertEqual(try version("0.0"), try version("0"))
        XCTAssertEqual(AppVersion(tag: "v3.10")?.text, "3.10")
    }

    func testWhatIsNotAVersion() {
        for text in ["", "v", "vv3.4", "beta", "3.", ".4", "3..4", "3.4-beta", "3.4 ", " 3.4", "-3.4", "+3", "3,4", "1.2.3.4.5", "3.1234567", "٣.٤", "3.4\n", "../3.4", "0x3"] {
            XCTAssertNil(AppVersion(tag: text), text)
        }
        XCTAssertNil(AppVersion("v3.4"), "only a tag has that letter")
    }

    // MARK: What GitHub says

    private let sum = String(repeating: "0a", count: 32), address = "https://github.com/Tomm-ich/MacOS-Dynamic-Island/releases/download/v3.5/Eiland.zip"

    private func answer(_ tag: String = "v3.5", draft: Bool = false, prerelease: Bool = false, _ change: (inout [String: Any]) -> Void = { _ in }) throws -> Data {
        var asset: [String: Any] = ["name": "Eiland.zip", "size": 6_000_000, "digest": "sha256:" + sum, "browser_download_url": address]
        change(&asset)
        let other: [String: Any] = ["name": "Eiland.dmg", "size": 7_000_000, "digest": NSNull(), "browser_download_url": address]
        return try JSONSerialization.data(withJSONObject: ["tag_name": tag, "draft": draft, "prerelease": prerelease, "assets": [other, asset], "body": "New"])
    }

    func testAReleaseIsRead() throws {
        let release = try XCTUnwrap(Update.release(in: answer(), newerThan: version("3.4")))
        XCTAssertEqual(release, .init(version: try version("3.5"), file: try XCTUnwrap(URL(string: address)), size: 6_000_000, sha256: sum))
    }

    func testOnlySomethingNewer() throws {
        for (tag, mine) in [("v3.4", "3.4"), ("v3.4.0", "3.4"), ("v3.3", "3.4"), ("v3.9", "3.10"), ("v2.0", "3.4")] {
            XCTAssertNil(try Update.release(in: answer(tag), newerThan: version(mine)), "\(tag) for \(mine)")
        }
        XCTAssertNotNil(try Update.release(in: answer("v3.10"), newerThan: version("3.9")))
        XCTAssertNil(try Update.release(in: answer(draft: true), newerThan: version("3.4")))
        XCTAssertNil(try Update.release(in: answer(prerelease: true), newerThan: version("3.4")))
        // For whoever has the latest, it does not matter what is wrong with the files.
        XCTAssertNil(try Update.release(in: answer("v3.4") { $0["name"] = "Other.zip" }, newerThan: version("3.4")))
    }

    func testAStrangeAnswerIsNoUpdate() throws {
        let mine = try version("3.4")
        var wrong: [(String, Data)] = [("nothing", Data()), ("a page", Data("<html>Sign in to this Wi-Fi</html>".utf8)), ("a list", Data("[]".utf8)), ("too long", Data(count: Update.largestAnswer + 1))]
        for tag in ["latest", "v3.5-beta", "v3.5/../..", ""] { wrong.append((tag, try answer(tag))) }
        for (name, change) in [
            ("no zip", { $0["name"] = "eiland.zip" }), ("empty", { $0["size"] = 0 }), ("below zero", { $0["size"] = -5 }), ("too big", { $0["size"] = Update.largestFile + 1 }),
            ("size in words", { $0["size"] = "large" }), ("no digest", { $0["digest"] = NSNull() }), ("another digest", { $0["digest"] = "md5:" + String(repeating: "0", count: 32) }),
            ("short digest", { $0["digest"] = "sha256:00" }), ("digest with other letters", { $0["digest"] = "sha256:" + String(repeating: "zz", count: 32) }),
            ("http", { $0["browser_download_url"] = "http://github.com/a.zip" }), ("another host", { $0["browser_download_url"] = "https://example.com/Eiland.zip" }),
            ("a file", { $0["browser_download_url"] = "file:///tmp/Eiland.zip" }), ("no address", { $0["browser_download_url"] = "" }),
        ] as [(String, (inout [String: Any]) -> Void)] { wrong.append((name, try answer("v3.5", change))) }
        for (name, data) in wrong { XCTAssertThrowsError(try Update.release(in: data, newerThan: mine), name) }
    }

    func testTwoFilesWithTheSameNameAreOneTooMany() throws {
        let asset: [String: Any] = ["name": "Eiland.zip", "size": 5, "digest": "sha256:" + sum, "browser_download_url": address]
        let data = try JSONSerialization.data(withJSONObject: ["tag_name": "v3.5", "draft": false, "prerelease": false, "assets": [asset, asset]])
        XCTAssertThrowsError(try Update.release(in: data, newerThan: version("3.4")))
    }

    func testOnlyGitHub() throws {
        func allowed(_ text: String, _ redirected: Bool = false) throws -> Bool { Update.isAllowed(try XCTUnwrap(URL(string: text), text), redirected: redirected) }
        for good in [Update.feed.absoluteString, address, "https://GitHub.com/a", "https://github.com:443/a"] { XCTAssertTrue(try allowed(good), good) }
        for bad in ["http://github.com/a", "https://github.com.example.com/a", "https://example.com/github.com", "https://notgithub.com/a", "https://github.com@example.com/a",
                    "https://someone@github.com/a", "https://github.com:8443/a", "https://raw.github.com/a", "ftp://github.com/a", "https://127.0.0.1/a", "github.com/a"] {
            XCTAssertFalse(try allowed(bad), bad)
            XCTAssertFalse(try allowed(bad, true), bad)
        }
        // Where GitHub keeps the files, but only when GitHub itself sends us there.
        XCTAssertTrue(try allowed("https://release-assets.githubusercontent.com/a?b=c", true))
        XCTAssertTrue(try allowed("https://objects.githubusercontent.com/a", true))
        XCTAssertFalse(try allowed("https://release-assets.githubusercontent.com/a"))
        XCTAssertFalse(try allowed("https://evilgithubusercontent.com/a", true))
        XCTAssertFalse(try allowed("http://objects.githubusercontent.com/a", true))
    }

    func testTheCertificateIsOneThatCanBeChecked() {
        XCTAssertEqual(Update.certificate.count, 40)
        XCTAssertTrue(Update.certificate.allSatisfy(\.isHexDigit))
        XCTAssertEqual(Update.rule(), "identifier \"local.eiland\" and certificate leaf = H\"\(Update.certificate)\"")
    }

    // MARK: When to look

    private let start = Date(timeIntervalSince1970: 1_800_000_000), hour = 3600.0

    func testTheFirstLookComesAFewMinutesAfterTheStart() {
        let memory = UpdateMemory()
        for spread in [0, 0.5, 0.999] {
            let wait = memory.next(start: start, now: start, spread: spread).timeIntervalSince(start)
            XCTAssertGreaterThanOrEqual(wait, 4 * 60)
            XCTAssertLessThanOrEqual(wait, 10 * 60)
        }
        XCTAssertNotEqual(memory.next(start: start, now: start, spread: 0.1), memory.next(start: start, now: start, spread: 0.9))
    }

    func testOnceADayAndNotAtEveryStart() {
        var memory = UpdateMemory()
        memory.looked(at: start, well: true)
        for spread in [0, 0.999] {
            // Started again after an hour, and again the next day.
            var next = memory.next(start: start.addingTimeInterval(hour), now: start.addingTimeInterval(hour), spread: spread).timeIntervalSince(start)
            XCTAssertGreaterThanOrEqual(next, 24 * hour)
            XCTAssertLessThanOrEqual(next, 27 * hour)
            let later = start.addingTimeInterval(100 * hour)
            next = memory.next(start: later, now: later, spread: spread).timeIntervalSince(later)
            XCTAssertGreaterThanOrEqual(next, 4 * 60, "also then not at once")
            XCTAssertLessThanOrEqual(next, 10 * 60)
        }
        // Slept through it, but started long ago: now.
        XCTAssertLessThan(memory.next(start: start.addingTimeInterval(-hour), now: start.addingTimeInterval(50 * hour), spread: 0.5), start.addingTimeInterval(50 * hour))
    }

    func testAfterAnErrorItWaitsLongerEveryTime() {
        var memory = UpdateMemory(), waits: [Double] = []
        for _ in 0..<9 {
            memory.looked(at: start, well: false)
            waits.append(memory.next(start: start.addingTimeInterval(-hour), now: start, spread: 0).timeIntervalSince(start) / hour)
        }
        XCTAssertEqual(waits, [1, 2, 4, 8, 16, 24, 24, 24, 24])
        memory.looked(at: start, well: true)
        memory.looked(at: start, well: false)
        XCTAssertEqual(memory.next(start: start.addingTimeInterval(-hour), now: start, spread: 0), start.addingTimeInterval(hour))
    }

    func testAClockThatWasSetBackDoesNotStopIt() {
        var memory = UpdateMemory()
        memory.looked(at: start.addingTimeInterval(365 * 24 * hour), well: true)
        XCTAssertLessThanOrEqual(memory.next(start: start, now: start, spread: 0.999), start.addingTimeInterval(600))
    }

    // MARK: What it remembers

    func testABadVersionGetsThreeChances() throws {
        let bad = try XCTUnwrap(Update.release(in: answer(), newerThan: version("3.4")))
        var better = bad, memory = UpdateMemory()
        better.version = try version("3.5.1")
        XCTAssertFalse(memory.avoids(bad, now: start))
        for chance in 1...3 {
            let now = start.addingTimeInterval(Double(chance) * 8 * 24 * hour)
            memory.isBad(bad.version, now: now)
            // Also after a restart.
            memory = try JSONDecoder().decode(UpdateMemory.self, from: JSONEncoder().encode(memory))
            XCTAssertTrue(memory.avoids(bad, now: now.addingTimeInterval(6 * 24 * hour)))
            XCTAssertEqual(memory.avoids(bad, now: now.addingTimeInterval(8 * 24 * hour)), chance == 3, "it may have been bad luck, but not three times")
        }
        XCTAssertTrue(memory.avoids(bad, now: start.addingTimeInterval(1e8)), "and not years later either")
        XCTAssertFalse(memory.avoids(better, now: start))
    }

    func testAFileThatDidNotPassIsLeftAloneForAWeek() throws {
        let release = try XCTUnwrap(Update.release(in: answer(), newerThan: version("3.4")))
        var other = release, memory = UpdateMemory()
        other.sha256 = String(repeating: "1b", count: 32)
        memory.refuse(release, now: start)
        XCTAssertTrue(memory.avoids(release, now: start.addingTimeInterval(6 * 24 * hour)))
        XCTAssertFalse(memory.avoids(other, now: start), "the same version with a better file")
        XCTAssertFalse(memory.avoids(release, now: start.addingTimeInterval(8 * 24 * hour)))
    }

    func testEveryVersionIsNewsOnce() throws {
        var memory = UpdateMemory()
        XCTAssertTrue(memory.tells(try version("3.5")))
        XCTAssertFalse(memory.tells(try version("3.5")))
        XCTAssertTrue(memory.tells(try version("3.6")))
    }

    // MARK: What is in the zip

    private struct Entry {
        var name: String, data = Data("x".utf8), mode = 0o100644
        /// Another name in front of the file than in the list.
        var lie: String?, isListed = true, size: Int?, flags = 0
    }

    private func zip(_ entries: [Entry], remark: String = "") -> Data {
        var out = Data(), list = Data()
        func put(_ number: Int, _ size: Int, _ data: inout Data) { for i in 0..<size { data.append(UInt8(truncatingIfNeeded: number >> (8 * i))) } }
        for entry in entries {
            let start = out.count, name = Data((entry.lie ?? entry.name).utf8), listed = Data(entry.name.utf8), size = entry.size ?? entry.data.count
            for (number, bytes) in [(0x0403_4B50, 4), (20, 2), (entry.flags, 2), (0, 2), (0, 4), (0, 4), (entry.data.count, 4), (size, 4), (name.count, 2), (0, 2)] { put(number, bytes, &out) }
            out += name + entry.data
            guard entry.isListed else { continue }
            for (number, bytes) in [(0x0201_4B50, 4), (0x031E, 2), (20, 2), (entry.flags, 2), (0, 2), (0, 4), (0, 4), (entry.data.count, 4), (size, 4),
                                    (listed.count, 2), (0, 2), (0, 2), (0, 2), (0, 2), (entry.mode << 16, 4), (start, 4)] { put(number, bytes, &list) }
            list += listed
        }
        let place = out.count, count = entries.filter(\.isListed).count
        out += list
        for (number, bytes) in [(0x0605_4B50, 4), (0, 2), (0, 2), (count, 2), (count, 2), (list.count, 4), (place, 4), (remark.utf8.count, 2)] { put(number, bytes, &out) }
        return out + Data(remark.utf8)
    }

    private let good = [Entry(name: "Eiland.app/", data: Data(), mode: 0o40755), Entry(name: "Eiland.app/Contents/Info.plist"), Entry(name: "Eiland.app/Contents/MacOS/Eiland", mode: 0o100755)]

    func testAnHonestZipIsFine() {
        XCTAssertTrue(UpdateArchive.isSafe(zip(good)))
        XCTAssertTrue(UpdateArchive.isSafe(zip(good + [Entry(name: "Eiland.app/._Contents"), Entry(name: "._Eiland.app")])), "marks of macOS")
        XCTAssertFalse(UpdateArchive.isSafe(zip(good + [Entry(name: "._Eiland.app/x")])))
    }

    func testAZipThatWantsToGoSomewhereElse() {
        for name in ["../evil", "Eiland.app/../evil", "Eiland.app/Contents/../../evil", "/tmp/evil", "Eiland.app//evil", "Eiland.app/./evil", "Eiland.app/..", "Other.app/a", "__MACOSX/a",
                     "Eiland.app.txt", "eiland.app/a", "evil", "Eiland.app\\..\\evil", "Eiland.app/a\0b", ".", "/"] {
            XCTAssertFalse(UpdateArchive.isSafe(zip(good + [Entry(name: name)])), name)
            XCTAssertFalse(UpdateArchive.isSafe(zip([Entry(name: name)] + good)), name)
            // The list looks fine, but what really comes out is something else.
            XCTAssertFalse(UpdateArchive.isSafe(zip(good + [Entry(name: "Eiland.app/a", lie: name)])), "hidden: " + name)
        }
    }

    func testAZipWithSomethingStrangeInIt() {
        XCTAssertFalse(UpdateArchive.isSafe(zip(good + [Entry(name: "Eiland.app/Contents/x", data: Data("/Users".utf8), mode: 0o120777)])), "a link")
        XCTAssertFalse(UpdateArchive.isSafe(zip([Entry(name: "Eiland.app", data: Data("/Applications".utf8), mode: 0o120777)])), "the app itself is a link")
        XCTAssertFalse(UpdateArchive.isSafe(zip(good + [Entry(name: "Eiland.app/pipe", mode: 0o010644)])), "a pipe")
        XCTAssertFalse(UpdateArchive.isSafe(zip(good + [Entry(name: "Eiland.app/x", isListed: false)])), "a file that is not in the list")
        XCTAssertFalse(UpdateArchive.isSafe(zip([Entry(name: "../x", isListed: false)] + good)), "and one before all others")
        XCTAssertFalse(UpdateArchive.isSafe(zip(good + [Entry(name: "Eiland.app/x", size: Update.largestApp + 1)])), "too large once unpacked")
        XCTAssertFalse(UpdateArchive.isSafe(zip(good + [Entry(name: "Eiland.app/x", flags: 1)])), "with a password")
        XCTAssertFalse(UpdateArchive.isSafe(zip(good, remark: "hello")), "something behind it")
        XCTAssertFalse(UpdateArchive.isSafe(zip([])), "nothing in it")
    }

    func testABrokenZipNeverCrashesTheApp() {
        let whole = zip(good)
        for count in 0..<whole.count { XCTAssertFalse(UpdateArchive.isSafe(whole.prefix(count)), "the first \(count) bytes") }
        XCTAssertFalse(UpdateArchive.isSafe(Data(repeating: 0xFF, count: 5000)))
        // Any byte may be wrong. It may still be fine, but it has to give an answer.
        var random = SystemRandomNumberGenerator()
        for _ in 0..<4000 {
            var data = whole
            for _ in 0..<3 { data[Int.random(in: 0..<data.count, using: &random)] = UInt8.random(in: 0...255, using: &random) }
            _ = UpdateArchive.isSafe(data)
        }
    }

    /// The release is made by `ditto`, on this Mac or on one of GitHub.
    func testAZipOfDittoIsFine() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("eiland-zip-\(UUID().uuidString)"), app = folder.appendingPathComponent("Eiland.app/Contents/MacOS")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        try Data((0..<300_000).map { UInt8(truncatingIfNeeded: $0 / 7) }).write(to: app.appendingPathComponent("Eiland"))
        try Data().write(to: app.appendingPathComponent("empty"))
        try Data("hé".utf8).write(to: app.appendingPathComponent("é.txt"))
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", "--keepParent", folder.appendingPathComponent("Eiland.app").path, folder.appendingPathComponent("Eiland.zip").path]
        try ditto.run()
        ditto.waitUntilExit()
        XCTAssertTrue(UpdateArchive.isSafe(try Data(contentsOf: folder.appendingPathComponent("Eiland.zip"))))
    }
}

/// Changing places, with folders that only look like apps.
final class UpdateSwapTests: XCTestCase {
    private var folder: URL!, app: URL!, new: URL!, state: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("eiland-swap-\(UUID().uuidString)", isDirectory: true)
        (app, new, state) = (folder.appendingPathComponent("Apps/Eiland.app"), folder.appendingPathComponent("room/Eiland.app"), folder.appendingPathComponent("state"))
        for (place, text) in [(app!, "old"), (new!, "new")] {
            try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            try Data(text.utf8).write(to: place.appendingPathComponent("which"))
        }
    }
    override func tearDown() {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.appendingPathComponent("Apps").path)
        try? FileManager.default.removeItem(at: folder)
    }

    private var stands: String? { try? String(contentsOf: app.appendingPathComponent("which"), encoding: .utf8) }
    private var names: [String] { (try? FileManager.default.contentsOfDirectory(atPath: app.deletingLastPathComponent().path)) ?? [] }
    private func swap() -> UpdateSwap { UpdateSwap(from: "3.4", to: "3.5", app: app, patience: 1) }

    func testTheNewOneStaysWhenItWorks() throws {
        // What macOS put on the old one when it came from a browser must not end up on the new one.
        XCTAssertEqual(setxattr(app.path, "com.apple.quarantine", "0083;0;Test;", 12, 0, 0), 0)
        var swap = swap(), helped = false
        try swap.replace(with: new, in: state) { helped = true; XCTAssertEqual(self.stands, "old", "the helper comes first") }
        XCTAssertTrue(helped)
        XCTAssertEqual(stands, "new")
        XCTAssertEqual(names.count, 2, "the old one is kept")
        XCTAssertEqual(getxattr(app.path, "com.apple.quarantine", nil, 0, 0, 0), -1)
        XCTAssertEqual(UpdateSwap.read(state), swap)
        try swap.move(to: .arrived, in: state)
        swap.settle(in: state)
        XCTAssertEqual(stands, "new")
        XCTAssertEqual(names, ["Eiland.app"])
        XCTAssertNil(UpdateSwap.read(state))
    }

    /// The helper always comes from the version before, so two versions read and write the same paper. When this test
    /// fails, 3.4 can no longer be updated: every new version would seem not to arrive, and be thrown away.
    func testThePaperOfVersion34StaysAsItIs() throws {
        let paper: [String: Any] = [
            "id": "6F9619FF-8B86-D011-B42D-00CF4FC964FF", "from": "3.4", "to": "3.5", "app": app.absoluteString,
            "backup": app.deletingLastPathComponent().appendingPathComponent(".Eiland-3.4-6F9619FF").absoluteString,
            "old": 4321, "state": "replaced", "began": 788_000_000.5, "wasTried": false, "patience": 20.0,
        ]
        let file = state.appendingPathComponent("updating.json")
        try FileManager.default.createDirectory(at: state, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: paper).write(to: file)
        var swap = try XCTUnwrap(UpdateSwap.read(state), "a new version can read what 3.4 wrote")
        XCTAssertEqual(swap.to, "3.5")
        XCTAssertEqual(swap.state, .replaced)
        try swap.move(to: .arrived, in: state)
        let answer = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        XCTAssertEqual(answer["state"] as? String, "arrived")
        XCTAssertEqual(answer["new"] as? Int, Int(getpid()))
        for (key, value) in paper where key != "state" { XCTAssertEqual(answer[key] as? NSObject, value as? NSObject, "3.4 can read \(key)") }
    }

    func testTheOldOneComesBackWhenNobodyArrives() throws {
        var swap = swap(), opened: [URL] = []
        try swap.replace(with: new, in: state) {}
        XCTAssertTrue(UpdateSwap.watch(state) { opened.append($0) })
        XCTAssertEqual(stands, "old")
        XCTAssertEqual(names, ["Eiland.app"])
        XCTAssertEqual(UpdateSwap.read(state)?.state, .undone)
        XCTAssertEqual(UpdateSwap.read(state)?.wasTried, true)
        XCTAssertEqual(opened, [], "the old one, which is this test, still runs")
    }

    /// The file about it, with something else in it than Eiland would write.
    private func write(_ swap: UpdateSwap, _ change: (inout [String: Any]) -> Void) throws {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(swap)) as? [String: Any])
        change(&json)
        try FileManager.default.createDirectory(at: state, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: json).write(to: state.appendingPathComponent("updating.json"))
    }

    func testAVersionThatNeverGotItsTurnIsNotToBlame() throws {
        // Someone else's process that is gone by now plays the old version, which stopped before anything changed places.
        let gone = Process()
        gone.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        try gone.run()
        gone.waitUntilExit()
        try write(swap()) { $0["old"] = Int(gone.processIdentifier) }
        var opened: [URL] = []
        XCTAssertFalse(UpdateSwap.watch(state) { opened.append($0) })
        XCTAssertEqual(opened, [app], "the old one runs again")
        XCTAssertEqual(stands, "old")
        XCTAssertEqual(UpdateSwap.read(state)?.state, .undone)
        XCTAssertEqual(UpdateSwap.read(state)?.wasTried, false)
    }

    /// The helper comes from the version before. A later one that wants to prove itself for longer must be able to.
    func testAVersionThatRunsGetsItsTime() throws {
        var swap = UpdateSwap(from: "3.4", to: "3.5", app: app, patience: 0.3)
        try swap.replace(with: new, in: state) {}
        try swap.move(to: .arrived, in: state)
        let done = expectation(description: "the helper is done"), state = state!
        DispatchQueue.global().async { XCTAssertFalse(UpdateSwap.watch(state) { _ in XCTFail() }); done.fulfill() }
        usleep(2_000_000)
        XCTAssertEqual(stands, "new")
        XCTAssertEqual(names.count, 2, "and all that time the old one stands by")
        swap.settle(in: state)
        wait(for: [done], timeout: 60)
        XCTAssertEqual(names, ["Eiland.app"])
    }

    func testTheHelperOnlyBringsBackWhatEilandPutThere() throws {
        let strange = folder.appendingPathComponent("room/Eiland.app")
        for place in [strange, folder.appendingPathComponent("Apps/Other"), folder.appendingPathComponent("room/.Eiland-3.4-12345678")] {
            if place != strange { try FileManager.default.copyItem(at: strange, to: place) }
            var failed = swap()
            try failed.move(to: .failed, in: state)
            try write(failed) { $0["backup"] = place.absoluteString }
            XCTAssertFalse(UpdateSwap.watch(state) { _ in })
            XCTAssertEqual(stands, "old", place.path)
        }
    }

    func testTheHelperStopsWhenAllIsWell() throws {
        var swap = UpdateSwap(from: "3.4", to: "3.5", app: app, patience: 600)
        try swap.replace(with: new, in: state) {}
        try swap.move(to: .arrived, in: state)
        let done = expectation(description: "the helper is done"), state = state!
        DispatchQueue.global().async { XCTAssertFalse(UpdateSwap.watch(state) { _ in XCTFail() }); done.fulfill() }
        usleep(300_000)
        swap.settle(in: state)
        wait(for: [done], timeout: 60)
        XCTAssertEqual(stands, "new")
    }

    func testAnUpdateThatCouldNotBeOpenedGoesBackAtOnce() throws {
        var swap = UpdateSwap(from: "3.4", to: "3.5", app: app, patience: 600)
        try swap.replace(with: new, in: state) {}
        try swap.move(to: .failed, in: state)
        XCTAssertTrue(UpdateSwap.watch(state) { _ in })
        XCTAssertEqual(stands, "old")
    }

    func testWithoutAHelperNothingChanges() {
        struct NoHelper: Error {}
        var swap = swap()
        XCTAssertThrowsError(try swap.replace(with: new, in: state) { throw NoHelper() })
        XCTAssertEqual(stands, "old")
        XCTAssertEqual(names, ["Eiland.app"])
    }

    func testAnAppThatIsHalfwayIsPutTogetherAgain() throws {
        // The Mac, or the old version, stopped between taking the one away and putting the other in its place.
        var swap = swap()
        try swap.replace(with: new, in: state) {}
        try FileManager.default.removeItem(at: app)
        XCTAssertTrue(UpdateSwap.watch(state) { _ in })
        XCTAssertEqual(stands, "old")
        XCTAssertEqual(names, ["Eiland.app"])
    }

    func testNothingToWatch() { XCTAssertFalse(UpdateSwap.watch(state) { _ in XCTFail() }) }

    // MARK: Where it stands

    func testWhereItCanBeReplaced() throws {
        XCTAssertTrue(UpdateSwap.canReplace(app))
        let link = folder.appendingPathComponent("Apps/Link.app")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: app)
        XCTAssertFalse(UpdateSwap.canReplace(link), "really somewhere else")
        XCTAssertFalse(UpdateSwap.canReplace(folder.appendingPathComponent("Apps")), "no app")
        XCTAssertFalse(UpdateSwap.canReplace(folder.appendingPathComponent("Apps/None.app")), "not there")
        XCTAssertFalse(UpdateSwap.canReplace(URL(fileURLWithPath: "/System/Applications/Calculator.app")), "of macOS itself")
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.appendingPathComponent("Apps").path)
        XCTAssertFalse(UpdateSwap.canReplace(app), "would take a password")
    }

    func testWhereMacOSWouldAskOrWhereItIsNotReallyInstalled() throws {
        // By the path alone, so that nothing in there is touched.
        for place in ["/Volumes/Eiland/Eiland.app", "/private/var/folders/x/T/AppTranslocation/1234/d/Eiland.app"] { XCTAssertFalse(UpdateSwap.canReplace(URL(fileURLWithPath: place)), place) }
        for name in ["Downloads", "Desktop", "Documents/Apps", "Library/Mobile Documents/a"] {
            let inside = folder.appendingPathComponent(name + "/Eiland.app")
            try FileManager.default.createDirectory(at: inside, withIntermediateDirectories: true)
            XCTAssertTrue(UpdateSwap.canReplace(inside))
            XCTAssertFalse(UpdateSwap.canReplace(inside, home: folder), name)
        }
    }
}
