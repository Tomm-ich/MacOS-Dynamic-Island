#if DEBUG
import AppKit
import EilandCore

/// Part 25 of the self test: every alert about updates, and small apps in a folder of the test that really replace
/// themselves, start again, and come back when the new one does not work. Nothing goes over the network.
extension SelfTest {
    func updates() async {
        await updateAlerts()
        await updateMenu()
        await replaceItself()
    }

    /// Part 10 takes these pictures too.
    func updateAlerts() async {
        let updater = model.updater
        var opened: [URL] = []
        updater.show = { opened.append($0) }
        updater.isRelease = { false }
        defer { model.alert.map { model.dismiss($0.id) } }
        let answers: [(String, UpdateNews)] = [("looking", .looking("3.4")), ("up-to-date", .upToDate("3.4")), ("offline", .offline), ("failed", .failed), ("own-build", .ownBuild)]
        let steps: [(String, UpdateNews)] = [("installing", .installing("3.5")), ("waiting", .waiting("3.5")), ("awake", .awake("3.5")), ("available", .available("3.5")), ("by-hand", .byHand("3.10")), ("done", .done("3.5"))]
        for (name, news) in answers + steps {
            updater.tell(news)
            check(model.alerts.filter(\.isUpdate).count == 1 && model.alert?.kind == .update(news), "one alert about updates: \(name)")
            await look("update-" + name)
            let page: URL? = switch news { case .done: Update.news; case .byHand, .ownBuild: Update.page; default: nil }
            opened = []
            model.clickAlert()
            check(opened == [page].compactMap { $0 }, "a click opens " + (page?.lastPathComponent ?? "nothing") + ": \(name)")
            // The answer to a click on a new version, in a build of our own.
            if case .available = news { check(model.alert?.kind == .update(.ownBuild), "a click on a new version does something") }
            model.alert.map { model.dismiss($0.id) }
        }
    }

    private func updateMenu() async {
        let version = tr("Check for Updates…", "Zoek naar updates…"), auto = tr("Update Automatically", "Werk automatisch bij")
        func about() -> [NSMenuItem] { controller.menu().items.first { $0.title.hasPrefix("Eiland") }?.submenu?.items ?? [] }
        let before = model.preferences.updatesItself
        defer { model.preferences.updatesItself = before }
        model.preferences.updatesItself = true
        check(about().contains { $0.title == version } && about().first { $0.title == auto }?.state == .on, "the menu can look for updates, and tells that it does so by itself")
        if let item = about().first(where: { $0.title == auto }), let action = item.action { NSApp.sendAction(action, to: item.target, from: item) }
        check(!model.preferences.updatesItself && about().first { $0.title == auto }?.state == .off, "and that can be turned off")
        if let item = about().first(where: { $0.title == version }), let action = item.action { NSApp.sendAction(action, to: item.target, from: item) }
        check(model.alert?.kind == .update(.ownBuild), "a build of a developer says why it does not update")
        model.alert.map { model.dismiss($0.id) }
    }

    private func replaceItself() async {
        let place = folder.appendingPathComponent("update-\(getpid())", isDirectory: true)
        guard let program = Bundle.main.executableURL, let shop = try? Workshop(folder: place, keys: folder.appendingPathComponent("throwaway-certificates")) else {
            return check(false, "a throwaway certificate for the small apps")
        }
        let tool = program.deletingLastPathComponent().appendingPathComponent("EilandCLI")
        let apps = place.appendingPathComponent("Apps", isDirectory: true), app = apps.appendingPathComponent("Eiland.app"), state = place.appendingPathComponent("state", isDirectory: true)
        func make(_ version: String, _ build: Int, _ behaviour: String, in where_: URL) throws -> URL {
            try shop.app(version, build: build, in: where_, program: program, helper: tool, more: ["EilandFolder": state.path, "EilandFeed": place.path, "EilandCertificate": shop.certificate, "EilandBehaviour": behaviour])
        }
        func told(_ line: String, within seconds: Double) async -> Bool {
            for _ in 0..<Int(seconds * 5) {
                if PretendApp.log(state).contains(line) { return true }
                await wait(0.2)
            }
            return false
        }
        func running() -> [NSRunningApplication] { NSRunningApplication.runningApplications(withBundleIdentifier: PretendApp.identifier) }
        func offer(_ version: String, _ build: Int, _ behaviour: String) {
            do { try shop.publish(make(version, build, behaviour, in: place.appendingPathComponent("made-" + version)), as: version) } catch { check(false, "makes version \(version): \(error)") }
        }
        /// What stands there now, and that nothing is left behind once it is content with itself.
        func stands(_ version: String) async -> Bool {
            for _ in 0..<30 where UpdateSwap.read(state) != nil { await wait(0.2) }
            let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
            let names = (try? FileManager.default.contentsOfDirectory(atPath: apps.path)) ?? []
            return info?["CFBundleShortVersionString"] as? String == version && names == ["Eiland.app"] && UpdateSwap.read(state) == nil
        }
        guard running().isEmpty else { return check(false, "no other test like this one runs") }
        defer { running().forEach { $0.terminate() } }

        do {
            _ = try make("3.4", 10, "good", in: apps)
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false
            try await NSWorkspace.shared.openApplication(at: app, configuration: configuration)
        } catch { return check(false, "opens the first version: \(error)") }
        let front = NSWorkspace.shared.frontmostApplication
        check(await told("3.4 runs", within: 10), "the old version runs, and sees that it is a release")
        offer("3.5", 11, "good")
        check(await told("3.5 done 3.5", within: 20), "3.5 took its place, runs, and says so")
        check(PretendApp.log(state).contains("3.4 quits"), "the old version quit in an orderly way")
        check(await stands("3.5") && running().count == 1, "only the new version is left")

        offer("3.6", 12, "dies")
        check(await told("3.6 starts", within: 20), "3.6 starts, and stops right away")
        check(await told("3.5 avoids 3.6", within: 25), "3.5 is back and leaves 3.6 alone")
        check(await stands("3.5") && running().count == 1, "nothing is left of 3.6")
        let starts = PretendApp.log(state).filter { $0 == "3.6 starts" }.count

        offer("3.7", 13, "dies later")
        check(await told("3.7 runs", within: 20), "3.7 takes over, and stops after that")
        check(await told("3.5 is back", within: 25), "with nobody left, 3.5 is opened again")
        check(await told("3.5 avoids 3.7", within: 10), "and it knows which one is bad")
        check(await stands("3.5") && running().count == 1, "nothing is left of 3.7 either")

        offer("3.8", 14, "hangs")
        check(await told("3.8 starts", within: 20), "3.8 starts, and does nothing")
        check(await told("3.5 avoids 3.8", within: 30), "3.5 stays")
        check(await stands("3.5") && running().count == 1, "and 3.8 was stopped")

        offer("3.10", 15, "good")
        check(await told("3.10 done 3.10", within: 25), "a later version that works goes on from there")
        check(await stands("3.10") && running().count == 1, "and only that one is left")
        check(PretendApp.log(state).filter { $0 == "3.6 starts" }.count == starts, "a bad version got one chance")
        check(NSWorkspace.shared.frontmostApplication?.bundleIdentifier != PretendApp.identifier, "none of them came to the front (it is \(front?.localizedName ?? "nothing"))")
        print("       " + PretendApp.log(state).joined(separator: "\n       "))
    }
}

/// Makes apps that do nothing, and signs them with certificates that nobody else has. For tests.
final class Workshop {
    let folder: URL
    /// Its SHA-1, like the one of ours in `Update`.
    let certificate: String, other: String
    private let keys: URL
    private static let password = "throwaway"

    struct Failed: Error { var what: String }

    @discardableResult
    static func run(_ tool: String, _ arguments: String...) throws -> String {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        (process.standardOutput, process.standardError) = (pipe, pipe)
        try process.run()
        let said = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failed(what: "\(tool) \(arguments.first ?? ""): \(said)") }
        return said
    }

    /// - Parameter keys: where the certificates are kept, so that they are made only once.
    init(folder: URL, keys: URL) throws {
        (self.folder, self.keys) = (folder, keys)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        (certificate, other) = (try Self.certificate("good", in: keys), try Self.certificate("other", in: keys))
        // An older macOS, as on GitHub, only finds a certificate in a keychain that is on the list. That Mac is thrown
        // away after this, so nobody's list changes.
        if ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] != nil {
            let chains = ["good", "other"].map { keys.appendingPathComponent($0 + "/test.keychain-db").path }
            try Self.run("/usr/bin/security", "list-keychains", "-d", "user", "-s", chains[0], chains[1], "login.keychain-db")
        }
    }

    /// In a keychain of its own that no list knows about, so that nothing of whoever runs this is touched.
    private static func certificate(_ name: String, in keys: URL) throws -> String {
        let place = keys.appendingPathComponent(name, isDirectory: true), chain = place.appendingPathComponent("test.keychain-db").path
        let key = place.appendingPathComponent("key.pem").path, pem = place.appendingPathComponent("certificate.pem").path, both = place.appendingPathComponent("both.p12").path
        if !FileManager.default.fileExists(atPath: chain) {
            try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            let request = place.appendingPathComponent("request.conf")
            try """
            [req]
            distinguished_name = name
            x509_extensions = use
            prompt = no
            [name]
            CN = Eiland test \(name)
            [use]
            basicConstraints = critical, CA:false
            keyUsage = critical, digitalSignature
            extendedKeyUsage = critical, codeSigning
            """.write(to: request, atomically: true, encoding: .utf8)
            try run("/usr/bin/openssl", "req", "-x509", "-newkey", "rsa:2048", "-sha256", "-nodes", "-days", "3650", "-config", request.path, "-keyout", key, "-out", pem)
            try run("/usr/bin/openssl", "pkcs12", "-export", "-inkey", key, "-in", pem, "-out", both, "-passout", "pass:" + password, "-name", "Eiland test")
            try run("/usr/bin/security", "create-keychain", "-p", password, chain)
            try run("/usr/bin/security", "unlock-keychain", "-p", password, chain)
            try run("/usr/bin/security", "import", both, "-k", chain, "-P", password, "-T", "/usr/bin/codesign")
            try run("/usr/bin/security", "set-key-partition-list", "-S", "apple-tool:,apple:", "-s", "-k", password, chain)
        }
        let print = try run("/usr/bin/openssl", "x509", "-in", pem, "-noout", "-fingerprint", "-sha1")
        guard let hash = print.split(separator: "=").last?.filter(\.isHexDigit), hash.count == 40 else { throw Failed(what: print) }
        return String(hash)
    }

    /// Signs everything in it, from the inside out.
    func sign(_ app: URL, with certificate: String? = nil, as identifier: String = PretendApp.identifier) throws {
        let certificate = certificate ?? self.certificate
        let chain = keys.appendingPathComponent((certificate == other ? "other" : "good") + "/test.keychain-db").path
        try Self.run("/usr/bin/security", "unlock-keychain", "-p", Self.password, chain)
        let helper = app.appendingPathComponent("Contents/Helpers/eiland").path
        if FileManager.default.fileExists(atPath: helper) { try Self.run("/usr/bin/codesign", "--force", "--keychain", chain, "--sign", certificate, helper) }
        try Self.run("/usr/bin/codesign", "--force", "--keychain", chain, "--identifier", identifier, "--sign", certificate, app.path)
    }

    /// - Parameter more: goes into Info.plist, over what is there already.
    func app(_ version: String, build: Int, in place: URL, program: URL = URL(fileURLWithPath: "/usr/bin/true"), helper: URL = URL(fileURLWithPath: "/usr/bin/true"),
             identifier: String = PretendApp.identifier, more: [String: String] = [:]) throws -> URL {
        let files = FileManager.default, app = place.appendingPathComponent("Eiland.app", isDirectory: true), inside = app.appendingPathComponent("Contents", isDirectory: true)
        for name in ["MacOS", "Helpers", "Resources"] { try files.createDirectory(at: inside.appendingPathComponent(name), withIntermediateDirectories: true) }
        try files.copyItem(at: program, to: inside.appendingPathComponent("MacOS/Eiland"))
        try files.copyItem(at: helper, to: inside.appendingPathComponent("Helpers/eiland"))
        try Data("A picture".utf8).write(to: inside.appendingPathComponent("Resources/picture.txt"))
        var info: [String: Any] = ["CFBundleIdentifier": identifier, "CFBundleName": "Eiland Test", "CFBundleExecutable": "Eiland", "CFBundlePackageType": "APPL", "LSUIElement": true,
                                   "CFBundleShortVersionString": version, "CFBundleVersion": String(build), "LSMinimumSystemVersion": "14.4"]
        info.merge(more) { $1 }
        try (info as NSDictionary).write(to: inside.appendingPathComponent("Info.plist"))
        try sign(app, as: identifier)
        return app
    }

    static func pack(_ app: URL, to zip: URL) throws { try run("/usr/bin/ditto", "-c", "-k", "--keepParent", app.path, zip.path) }

    /// What the server of GitHub would tell about it, in the folder where `PretendGitHub` looks.
    func publish(_ app: URL, as version: String) throws {
        let zip = app.deletingLastPathComponent().appendingPathComponent("Eiland.zip")
        try Self.pack(app, to: zip)
        let data = try Data(contentsOf: zip)
        try data.write(to: folder.appendingPathComponent("Eiland.zip"), options: .atomic)
        try PretendGitHub.answer("v" + version, data).write(to: folder.appendingPathComponent("latest.json"), options: .atomic)
    }
}

/// Answers in the place of GitHub, before anything reaches the network.
final class PretendGitHub: URLProtocol {
    struct Reply { var status = 200, headers: [String: String] = [:], body = Data(), moved: URL?, breaksOff = false, error: URLError.Code? }
    static let file = URL(string: "https://github.com/Tomm-ich/MacOS-Dynamic-Island/releases/download/v3.5/Eiland.zip")!
    private static let lock = NSLock()
    private static var reply: (URLRequest) -> Reply = { _ in Reply(error: .notConnectedToInternet) }

    static func replies(_ new: @escaping (URLRequest) -> Reply) { lock.withLock { reply = new } }

    /// Every request ends up here, whatever it is for.
    static func configuration(_ asked: Bool) -> URLSessionConfiguration {
        let configuration = Updater.privately(asked: asked)
        configuration.protocolClasses = [PretendGitHub.self]
        return configuration
    }

    static func answer(_ tag: String, _ zip: Data, _ change: (inout [String: Any]) -> Void = { _ in }) -> Data {
        var asset: [String: Any] = ["name": "Eiland.zip", "size": zip.count, "digest": "sha256:" + Updater.sha256(zip), "browser_download_url": file.absoluteString]
        change(&asset)
        let dmg: [String: Any] = ["name": "Eiland.dmg", "size": 5, "digest": NSNull(), "browser_download_url": file.absoluteString]
        let all: [String: Any] = ["tag_name": tag, "draft": false, "prerelease": false, "html_url": "https://github.com", "body": "…", "assets": [dmg, asset]]
        return (try? JSONSerialization.data(withJSONObject: all)) ?? Data()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let reply = Self.lock.withLock { Self.reply }(request)
        guard let client, let url = request.url else { return }
        if let error = reply.error { return client.urlProtocol(self, didFailWithError: URLError(error)) }
        let headers = reply.headers.merging(["Content-Length": String(reply.body.count)]) { old, _ in old }
        guard let response = HTTPURLResponse(url: url, statusCode: reply.moved == nil ? reply.status : 302, httpVersion: "HTTP/1.1", headerFields: headers) else { return }
        if let moved = reply.moved {
            client.urlProtocol(self, wasRedirectedTo: URLRequest(url: moved), redirectResponse: response)
            return
        }
        client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client.urlProtocol(self, didLoad: reply.breaksOff ? reply.body.prefix(reply.body.count / 2) : reply.body)
        if reply.breaksOff { client.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost)) } else { client.urlProtocolDidFinishLoading(self) }
    }
}

/// A small app without an island. It runs the real updater and writes down what happens, or it does not work on purpose.
@MainActor
final class PretendApp: NSObject, NSApplicationDelegate {
    nonisolated static let identifier = "local.eiland.pretend"
    /// This program plays that part when it is in the bundle of such an app, and never does anything else there.
    static var isIt: Bool { Bundle.main.bundleIdentifier == identifier }

    nonisolated static func log(_ folder: URL) -> [String] {
        ((try? String(contentsOf: folder.appendingPathComponent("log.txt"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }

    private static func text(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "" }
    private let folder = URL(fileURLWithPath: text("EilandFolder"), isDirectory: true), feed = URL(fileURLWithPath: text("EilandFeed"), isDirectory: true)
    private let version = text("CFBundleShortVersionString"), behaviour = text("EilandBehaviour")
    private lazy var updater = Updater(folder: folder)

    private func write(_ line: String) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let fd = Darwin.open(folder.appendingPathComponent("log.txt").path, O_WRONLY | O_CREAT | O_APPEND, 0o600)
        let bytes = Array("\(version) \(line)\n".utf8)
        _ = Darwin.write(fd, bytes, bytes.count)
        close(fd)
    }

    static func run() -> Never {
        let me = PretendApp()
        me.write("starts")
        // No crash report on the screen of whoever runs this, but gone all the same.
        if me.behaviour == "dies" { _exit(3) }
        while me.behaviour == "hangs" { sleep(1) }
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: identifier).filter { $0.processIdentifier != getpid() }
        guard others.isEmpty || Takeover.from(others) else { me.write("steps aside"); exit(0) }
        let app = NSApplication.shared
        app.delegate = me
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(me) { app.run() }
        exit(0)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let zip = feed.appendingPathComponent("Eiland.zip"), latest = feed.appendingPathComponent("latest.json")
        PretendGitHub.replies { request in
            guard let body = try? Data(contentsOf: request.url == Update.feed ? latest : zip) else { return .init(status: 404) }
            return .init(body: body)
        }
        let wasUndone = UpdateSwap.read(folder)?.state == .undone
        updater.identifier = Self.identifier
        updater.certificate = Self.text("EilandCertificate")
        updater.configuration = PretendGitHub.configuration
        updater.mayRestart = { _ in true }
        (updater.settlesIn, updater.greeting, updater.proof, updater.pause, updater.patience) = (0, 1, 2, 0.5, 4)
        updater.tell = { [weak self] in if case .done(let version) = $0 { self?.write("done \(version)") } }
        updater.start()
        if wasUndone { write("is back") }
        write(updater.isRelease() ? "runs" : "runs, but is no release")
        if behaviour == "dies later" { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { _exit(3) } }
        Task {
            var avoided: Set<String> = []
            while true {
                try? await Task.sleep(for: .seconds(0.7))
                await updater.look()
                guard let mine = updater.version, let answer = try? Data(contentsOf: latest), let release = try? Update.release(in: answer, newerThan: mine),
                      updater.memory.avoids(release, now: Date()), avoided.insert(release.version.text).inserted else { continue }
                write("avoids \(release.version.text)")
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        updater.quit()
        write("quits")
    }
}
#endif
