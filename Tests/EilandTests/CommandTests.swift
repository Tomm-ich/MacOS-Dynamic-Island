import EilandCore
import XCTest
@testable import Eiland

/// The real `eiland` command, talking to the real server of the app.
@MainActor
final class CommandTests: XCTestCase {
    private var folder: URL!
    private var model: IslandModel!
    private var server: CommandServer?

    override func setUp() async throws {
        // Short, because the path of a socket may not be longer than 104 characters.
        folder = URL(fileURLWithPath: "/tmp/eiland-\(getpid())-\(Int.random(in: 0..<10_000))", isDirectory: true)
        setenv("EILAND_FOLDER", folder.path, 1)
        setenv("EILAND_LANGUAGE", "en", 1)
        UserDefaults.standard.removeObject(forKey: "disabledFeatures")
    }
    override func tearDown() async throws {
        server?.stop()
        unsetenv("EILAND_FOLDER")
        try? FileManager.default.removeItem(at: folder)
    }

    private func open() throws {
        model = IslandModel(folder: folder)
        model.muted = true
        model.isAway = { false }
        model.firstIcon = 400
        model.wire()
        model.restoreForTest()
        let model = model!
        server = CommandServer { model.handle($0) }
        try server?.start()
    }

    private func command(_ arguments: String...) -> Process {
        let process = Process()
        process.executableURL = Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appendingPathComponent("EilandCLI")
        process.arguments = arguments
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        return process
    }

    /// Runs it while the app keeps going, as in real life.
    private func result(_ process: Process) async throws -> (code: Int32, out: String, error: String) {
        if !process.isRunning { try process.run() }
        while process.isRunning { try await Task.sleep(for: .seconds(0.02)) }
        func text(_ pipe: Any?) -> String {
            String(decoding: (pipe as? Pipe)?.fileHandleForReading.readDataToEndOfFile() ?? Data(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return (process.terminationStatus, text(process.standardOutput), text(process.standardError))
    }

    private func until(_ seconds: Double = 8, _ true: () -> Bool) async throws -> Bool {
        for _ in 0..<Int(seconds / 0.05) {
            if `true`() { return true }
            try await Task.sleep(for: .seconds(0.05))
        }
        return false
    }

    func testAnActivityFromBeginningToEnd() async throws {
        try open()
        var r = try await result(command("start", "pizza", "--title", "Pizza", "--until", "20m"))
        XCTAssertEqual(r.code, 0, r.error)
        XCTAssertEqual(try XCTUnwrap(model.tasks["task:pizza"]?.until).timeIntervalSinceNow, 1200, accuracy: 5)
        r = try await result(command("status"))
        XCTAssertTrue(r.out.hasPrefix("pizza: Pizza, "), r.out)
        r = try await result(command("update", "pizza", "--text", "On its way"))
        XCTAssertEqual(r.code, 0)
        XCTAssertEqual(model.tasks["task:pizza"]?.detail, "On its way")
        r = try await result(command("stop", "pizza", "--done"))
        XCTAssertEqual(r.code, 0)
        XCTAssertNil(model.tasks["task:pizza"])
        r = try await result(command("timer", "focus"))
        XCTAssertEqual(r.code, 0)
        XCTAssertEqual(model.timer.kind, .focus(round: 1))
        model.timer.cancel()
    }

    func testEveryKindOfFailureHasItsOwnCode() async throws {
        var r = try await result(command("start", "pizza"))
        XCTAssertEqual(r.code, 1, "Eiland is not open")
        r = try await result(command("start", "pizza", "--if-running"))
        XCTAssertEqual(r.code, 0)
        r = try await result(command("start", "pizza", "--colour", "red", "--if-running"))
        XCTAssertEqual(r.code, 2, "a mistake stays a mistake")
        r = try await result(command("timer", "soon"))
        XCTAssertEqual(r.code, 2)
        r = try await result(command("bake"))
        XCTAssertEqual(r.code, 2)
        r = try await result(command("update", "--help"))
        XCTAssertEqual(r.code, 0)
        XCTAssertTrue(r.out.contains("--progress"))
        r = try await result(command("run", "--if-running", "/usr/bin/true"))
        XCTAssertEqual(r.code, 0, "there it goes without saying")
        XCTAssertNoThrow(try Command(link: URL(string: "eiland://stop?name=pizza&if-running")!))
        try open()
        r = try await result(command("update", "pizza", "--progress", "40"))
        XCTAssertEqual(r.code, 1, "no such activity")
        r = try await result(command("update", "pizza", "--progress", "40", "--if-running"))
        XCTAssertEqual(r.code, 0)
    }

    func testACommandCanTellHowFarItIs() async throws {
        try open()
        let cli = try XCTUnwrap(command().executableURL?.path)
        let run = command("run", "--title", "Backup", "--", "/bin/sh", "-c", "\"$0\" update --progress 40 && sleep 1; exit 3", cli)
        try run.run()
        let moved = try await until { self.model.tasks.values.contains { $0.title == "Backup" && $0.progress == 0.4 } }
        XCTAssertTrue(moved)
        let r = try await result(run)
        XCTAssertEqual(r.code, 3, "it ends the way its command did")
        guard case .taskDone(_, false, _)? = model.alerts.last?.kind else { return XCTFail("\(model.alerts.map(\.kind))") }
    }

    func testAFollowedCommandComesBackAfterARestart() async throws {
        try open()
        let run = command("run", "--title", "Build", "--", "/bin/sleep", "5")
        try run.run()
        var there = try await until { self.model.tasks.values.contains { $0.title == "Build" } }
        XCTAssertTrue(there)
        let started = try XCTUnwrap(model.tasks.values.first?.started)
        // The app goes away, together with its connections, and opens again.
        let old = model!
        server?.stop()
        server = nil
        try open()
        XCTAssertFalse(old === model)
        there = try await until { self.model.tasks.values.contains { $0.title == "Build" } }
        XCTAssertTrue(there, "it finds the app again by itself")
        XCTAssertEqual(try XCTUnwrap(model.tasks.values.first?.started).timeIntervalSince(started), 0, accuracy: 0.5, "and it knows since when")
        let r = try await result(run)
        XCTAssertEqual(r.code, 0, r.error)
        let gone = try await until { self.model.tasks.isEmpty }
        XCTAssertTrue(gone)
    }

    func testAFollowedCommandShowsWhenTheAppOpensLater() async throws {
        let run = command("run", "--title", "Render", "--", "/bin/sleep", "5")
        try run.run()
        try await Task.sleep(for: .seconds(0.5))
        try open()
        let there = try await until { self.model.tasks.values.contains { $0.title == "Render" } }
        XCTAssertTrue(there)
        let r = try await result(run)
        XCTAssertEqual(r.code, 0)
        XCTAssertTrue(r.error.contains("runs anyway"))
    }
}
