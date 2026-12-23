import AppKit
import CryptoKit
import EilandCore
import Security

/// Looks for a new version of Eiland once a day, and puts it in place at a moment when nobody notices.
///
/// Only a release does that: an app that carries our own certificate. A build that a developer made, unsigned or signed
/// with something else, stays as it is. Otherwise it would throw away the work of whoever is changing Eiland, and put
/// an app with other permissions in its place.
@MainActor
final class Updater {
    /// What there is to tell. Without a question only what matters, and once for each version.
    var tell: (UpdateNews) -> Void = { _ in }
    /// The switch in the menu.
    var isOn: () -> Bool = { true }
    /// Whether Eiland may start again right now. When someone asked for the update, only what would get lost counts.
    var mayRestart: (_ asked: Bool) -> Bool = { _ in false }

    // Everything of this Mac and of GitHub, which a test replaces.
    var app = Bundle.main.bundleURL
    var version = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String).flatMap(AppVersion.init(_:))
    var build = (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String).flatMap(Int.init) ?? .max
    var identifier = Update.identifier
    var certificate = Update.certificate
    var configuration = Updater.privately
    lazy var isRelease: () -> Bool = { [weak self] in self.map { Self.carries($0.rule) } ?? false }
    lazy var startHelper: (_ folder: URL) throws -> Void = { [app] in
        try UpdateSwap.startHelper(app.appendingPathComponent("Contents/Helpers/eiland"), for: $0)
    }
    var open: (URL) async throws -> Void = Updater.openQuietly
    /// Opens a page in the browser.
    var show: (URL) -> Void = { NSWorkspace.shared.open($0) }
    /// Not before the app has been there for a while. Someone may have opened it to do something with it.
    var settlesIn: TimeInterval = 5 * 60
    /// The new version has to run this long before the old one is thrown away. After that nobody can bring it back, and
    /// something that goes wrong mostly does so in the first minutes. The helper of the version before waits ten minutes.
    var proof: TimeInterval = 120
    /// It tells sooner that it is there.
    var greeting: TimeInterval = 4
    /// Long enough to read the question before the answer takes its place.
    var reading: TimeInterval = 0.9
    /// How often it looks for a quiet moment.
    var pause: TimeInterval = 15
    var patience: TimeInterval = 20

    /// A new version that passed every check and waits for its moment.
    struct Ready {
        var release: Update.Release
        var app: URL
        /// The temporary folder that it is in.
        var room: URL
        /// Someone asked for this one, whatever the switch says.
        var isWanted = false
        var since = Date()
    }

    private let folder: URL
    private(set) var memory: UpdateMemory { didSet { if memory != oldValue { save() } } }
    var ready: Ready?
    private var began = Date()
    private let spread = Double.random(in: 0..<1)
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var isBusy = false
    /// Someone waits for an answer.
    private var asked = false
    private var arrived: UpdateSwap?

    private var rule: String { Update.rule(identifier: identifier, certificate: certificate) }
    private var memoryFile: URL { folder.appendingPathComponent("update.json") }

    init(folder: URL) {
        self.folder = folder
        let saved = try? Data(contentsOf: folder.appendingPathComponent("update.json"))
        memory = saved.flatMap { try? JSONDecoder().decode(UpdateMemory.self, from: $0) } ?? UpdateMemory()
    }

    private func save() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? JSONEncoder().encode(memory).write(to: memoryFile, options: .atomic)
    }

    // MARK: When

    func start() {
        began = Date()
        comeToLife()
        guard isRelease() else { return }
        // A Timer does not count the time that the Mac sleeps, and the clock may have been changed.
        observers = [
            NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.plan(after: 60) }
            },
            NotificationCenter.default.addObserver(forName: .NSSystemClockDidChange, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.plan() }
            },
        ]
        plan()
    }

    /// - Parameter wait: right after waking up there is no network yet.
    private func plan(after wait: TimeInterval = 0) {
        timer?.invalidate()
        guard !observers.isEmpty, !isBusy else { return }
        let now = Date()
        let look = max(memory.next(start: began, now: now, spread: spread), now.addingTimeInterval(wait))
        let timer = Timer(fire: ready == nil ? look : now.addingTimeInterval(pause), interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.wake() }
        }
        timer.tolerance = ready == nil ? 60 : pause / 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func wake() {
        if let ready {
            let waits = -ready.since.timeIntervalSinceNow, day = 24 * 3600.0
            // No quiet moment in a whole day, for example because an activity always shows. Then someone can choose one.
            if waits > day, memory.tells(ready.release.version) { tell(.available(ready.release.version.text)) }
            // By then there may be a newer one, and macOS cleans up temporary folders.
            if waits > 7 * day { drop() }
        }
        Task { await ready == nil ? look() : install() }
    }

    /// The switch was turned.
    func turned() {
        if isOn() { Task { await look() } } else if !asked, !isBusy { drop(); plan() }
    }

    /// From the menu, or with a click on the news that there is a new version.
    func ask() {
        guard let version, isRelease() else { return tell(.ownBuild) }
        asked = true
        tell(ready.map { .installing($0.release.version.text) } ?? .looking(version.text))
        // Otherwise the answer comes from what is under way already.
        guard !isBusy else { return }
        Task { await ready == nil ? look() : install() }
    }

    // MARK: Looking

    func look() async {
        guard let version, !isBusy, ready == nil, isRelease() else { return }
        isBusy = true
        let start = ContinuousClock.now
        var news: UpdateNews?
        do {
            news = try await find(version)
            memory.looked(at: Date(), well: true)
        } catch {
            memory.looked(at: Date(), well: false)
            news = Self.isOffline(error) ? .offline : .failed
            if !asked { news = nil }
        }
        isBusy = false
        guard ready == nil else { return await install() }
        if asked {
            try? await Task.sleep(until: start + .seconds(reading), clock: .continuous)
            asked = false
        }
        if let news { tell(news) }
        plan()
    }

    /// Returns what there is to tell. After this a new version may be ready.
    private func find(_ mine: AppVersion) async throws -> UpdateNews? {
        let answer = try await Fetch.get(Update.feed, limit: Update.largestAnswer, configuration(asked))
        guard let release = try Update.release(in: answer, newerThan: mine) else { return asked ? .upToDate(mine.text) : nil }
        let name = release.version.text
        // It did not start on this Mac, or did not pass. Only a person can decide to try that again.
        if memory.avoids(release, now: Date()) { return asked ? .byHand(name) : nil }
        guard UpdateSwap.canReplace(app) else { return isNews(release) ? .byHand(name) : nil }
        guard asked || isOn() else { return isNews(release) ? .available(name) : nil }
        if asked { tell(.installing(name)) }
        do {
            let zip = try await Fetch.get(release.file, limit: release.size, configuration(asked))
            ready = try await Task.detached { [app, build, rule, identifier] in
                try Self.unpack(zip, release, for: app, build: build, rule: rule, identifier: identifier)
            }.value
            ready?.isWanted = asked
        } catch Update.Problem.refused {
            memory.refuse(release, now: Date())
            throw Update.Problem.refused
        }
        return nil
    }

    private func isNews(_ release: Update.Release) -> Bool { memory.tells(release.version) || asked }

    private static func isOffline(_ error: Error) -> Bool {
        let codes: [URLError.Code] = [.notConnectedToInternet, .cannotFindHost, .dnsLookupFailed, .networkConnectionLost, .dataNotAllowed]
        return (error as? URLError).map { codes.contains($0.code) } ?? false
    }

    /// GitHub learns that some Eiland asks, and not which version, whose or in what language. Nothing is kept.
    nonisolated static func privately(asked: Bool) -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpAdditionalHeaders = ["User-Agent": "Eiland", "Accept-Language": "en"]
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 15 * 60
        // Whoever turned on Low Data Mode gets it when they ask.
        configuration.allowsConstrainedNetworkAccess = asked
        return configuration
    }

    // MARK: Checking

    nonisolated static func sha256(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    /// Unpacks it in a temporary folder on the disk of the app, so that it only has to change places later on.
    nonisolated static func unpack(_ zip: Data, _ release: Update.Release, for app: URL, build: Int, rule: String, identifier: String) throws -> Ready {
        guard zip.count == release.size, sha256(zip) == release.sha256 else { throw Update.Problem.failed }
        guard UpdateArchive.isSafe(zip) else { throw Update.Problem.refused }
        let files = FileManager.default
        let room = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        do {
            let packed = room.appendingPathComponent("Eiland.zip"), place = room.appendingPathComponent("new", isDirectory: true)
            try zip.write(to: packed)
            try files.createDirectory(at: place, withIntermediateDirectories: false)
            let ditto = Process()
            ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            ditto.arguments = ["-x", "-k", packed.path, place.path]
            ditto.standardError = FileHandle.nullDevice
            try ditto.run()
            let limit = DispatchWorkItem { ditto.terminate() }
            DispatchQueue.global().asyncAfter(deadline: .now() + 60, execute: limit)
            ditto.waitUntilExit()
            limit.cancel()
            guard ditto.terminationStatus == 0 else { throw Update.Problem.refused }
            try files.removeItem(at: packed)
            guard try files.contentsOfDirectory(atPath: place.path) == ["Eiland.app"] else { throw Update.Problem.refused }
            let new = place.appendingPathComponent("Eiland.app", isDirectory: true)
            try check(new, release, build: build, rule: rule, identifier: identifier)
            return Ready(release: release, app: new, room: room)
        } catch {
            try? files.removeItem(at: room)
            throw error
        }
    }

    /// Whether this really is the version that was promised, made by us and fit for this Mac.
    nonisolated static func check(_ app: URL, _ release: Update.Release, build: Int, rule: String, identifier: String) throws {
        var file = stat()
        guard lstat(app.path, &file) == 0, file.st_mode & S_IFMT == S_IFDIR else { throw Update.Problem.refused }
        // First the signature. It covers every file in the app, so after that the rest can be believed.
        var code: SecStaticCode?, wanted: SecRequirement?
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate | kSecCSRestrictSymlinks)
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(rule as CFString, [], &wanted) == errSecSuccess, let wanted,
              SecStaticCodeCheckValidity(code, flags, wanted) == errSecSuccess else { throw Update.Problem.refused }
        let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        func text(_ key: String) -> String? { info?[key] as? String }
        // An old release, or one with another name on it, is signed just as well.
        guard text("CFBundleIdentifier") == identifier, text("CFBundleShortVersionString") == release.version.text,
              let number = text("CFBundleVersion").flatMap(Int.init), number > build else { throw Update.Problem.refused }
        let system = ProcessInfo.processInfo.operatingSystemVersion
        guard let needs = text("LSMinimumSystemVersion").flatMap(AppVersion.init(_:)),
              let has = AppVersion("\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)"), needs <= has else { throw Update.Problem.refused }
        guard Bundle(url: app)?.executableArchitectures?.contains(NSNumber(value: chip)) == true else { throw Update.Problem.refused }
    }

    private nonisolated static var chip: Int {
        #if arch(arm64)
        NSBundleExecutableArchitectureARM64
        #else
        NSBundleExecutableArchitectureX86_64
        #endif
    }

    /// Whether this running app is one of ours.
    private static func carries(_ rule: String) -> Bool {
        var me: SecCode?, wanted: SecRequirement?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me, SecRequirementCreateWithString(rule as CFString, [], &wanted) == errSecSuccess else { return false }
        return SecCodeCheckValidity(me, [], wanted) == errSecSuccess
    }

    // MARK: Installing

    private func drop() {
        if let ready { try? FileManager.default.removeItem(at: ready.room) }
        ready = nil
    }

    func install() async {
        guard let ready, let version, !isBusy else { return }
        let name = ready.release.version.text
        // The switch was turned off in the meantime.
        guard ready.isWanted || asked || isOn() else { drop(); return plan() }
        guard mayInstall else {
            if asked { self.ready?.isWanted = true; asked = false; tell(.waiting(name)) }
            return plan()
        }
        isBusy = true
        // This one may be new itself, and then the version before it still stands by. That ends here.
        settle()
        // It may have waited for hours, so look again at what is about to run.
        let isGood = await passes(ready.app, ready.release)
        // Someone may also have put another version there by hand.
        guard isGood, UpdateSwap.canReplace(app), Self.build(of: app) == build else {
            drop()
            memory.looked(at: Date(), well: false)
            return over(asked ? .failed : nil)
        }
        // That took a moment, and in that moment someone may have come back.
        guard mayInstall else { isBusy = false; return plan() }
        var swap = UpdateSwap(from: version.text, to: name, app: app, patience: patience)
        do { try swap.replace(with: ready.app, in: folder) { try startHelper(folder) } } catch {
            // Mostly nothing changed. But when only the file about it could not be written, the helper is about to put it back.
            _ = Self.build(of: app) == build ? await undone(within: 1) : await back(within: patience + 5)
            UpdateSwap.forget(folder)
            drop()
            // The same will happen tomorrow, and it is a waste to fetch it for that every day.
            memory.refuse(ready.release, now: Date())
            return over(isNews(ready.release) ? .byHand(name) : nil)
        }
        drop()
        // Once more where it stands now, because that is what gets opened.
        do { if await passes(app, ready.release) { try await open(app) } else { throw Update.Problem.refused } } catch { try? swap.move(to: .failed, in: folder) }
        // Now the new version ends this one. Whoever is still here after that has the old version back.
        let last = await back(within: patience * 5)
        let wasTried = last?.wasTried != false
        if wasTried { memory.isBad(ready.release.version, now: Date()) }
        UpdateSwap.forget(folder)
        over(wasTried || asked ? .byHand(name) : nil)
    }

    private func passes(_ app: URL, _ release: Update.Release) async -> Bool {
        await Task.detached { [build, rule, identifier] in
            (try? Self.check(app, release, build: build, rule: rule, identifier: identifier)) != nil
        }.value
    }

    private static func build(of app: URL) -> Int? {
        (NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?["CFBundleVersion"] as? String).flatMap(Int.init)
    }

    private var mayInstall: Bool { mayRestart(asked) && (asked || -began.timeIntervalSinceNow >= settlesIn) }

    private func over(_ news: UpdateNews?) {
        (isBusy, asked) = (false, false)
        if let news { tell(news) }
        plan()
    }

    /// Waits until the old version stands there again. On a busy Mac the helper can be a lot slower than expected, and
    /// without its file it stops. So that must not go before this is over, or a version that does not work stays.
    private func back(within seconds: TimeInterval) async -> UpdateSwap? {
        if let last = await undone(within: seconds) { return last }
        guard Self.build(of: app) != build, var swap = UpdateSwap.read(folder), swap.state != .arrived else { return nil }
        // Nobody heard from the new version, so there is nothing left to wait for.
        try? swap.move(to: .failed, in: folder)
        if let last = await undone(within: patience * 5) { return last }
        // Then the helper itself is gone.
        await Task.detached { [folder] in _ = UpdateSwap.watch(folder) { _ in } }.value
        return UpdateSwap.read(folder)
    }

    /// What the helper wrote down when it put the old version back.
    private func undone(within seconds: TimeInterval) async -> UpdateSwap? {
        for _ in 0..<Int(seconds * 5) {
            if let swap = UpdateSwap.read(folder), swap.state == .undone { return swap }
            try? await Task.sleep(for: .seconds(0.2))
        }
        return nil
    }

    /// Not in front of whatever someone is doing.
    nonisolated private static func openQuietly(_ app: URL) async throws {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        // Otherwise macOS sees that this one runs and does nothing.
        configuration.createsNewApplicationInstance = true
        try await NSWorkspace.shared.openApplication(at: app, configuration: configuration)
    }

    // MARK: Right after it

    /// This may be the new version, or the old one that had to come back.
    private func comeToLife() {
        guard var swap = UpdateSwap.read(folder) else { return }
        guard swap.to == version?.text, swap.state != .undone else {
            if swap.state == .undone {
                UpdateSwap.forget(folder)
                guard swap.wasTried, let bad = AppVersion(swap.to) else { return }
                memory.isBad(bad, now: Date())
                tell(.byHand(swap.to))
            // Left behind when the Mac itself stopped halfway. Until then the helper is still at work.
            } else if -swap.began.timeIntervalSinceNow > 15 * 60 { UpdateSwap.forget(folder) }
            return
        }
        guard swap.state != .settled, (try? swap.move(to: .arrived, in: folder)) != nil else { return swap.settle(in: folder) }
        arrived = swap
        Task { [weak self, greeting, proof] in
            try? await Task.sleep(for: .seconds(greeting))
            self?.tell(.done(swap.to))
            try? await Task.sleep(for: .seconds(proof - greeting))
            // Unless a newer one took over already.
            if self?.arrived?.id == swap.id { self?.settle() }
        }
    }

    private func settle() {
        arrived?.settle(in: folder)
        arrived = nil
    }

    /// Someone quits, and that is no crash.
    func quit() {
        settle()
        if !isBusy { drop() }
    }
}

/// One answer from GitHub, and never more of it than was agreed.
private final class Fetch: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let limit: Int
    private var data = Data(), problem: Error?, done: CheckedContinuation<Data, Error>?

    private init(limit: Int) { self.limit = limit }

    static func get(_ url: URL, limit: Int, _ configuration: URLSessionConfiguration) async throws -> Data {
        guard Update.isAllowed(url) else { throw Update.Problem.failed }
        let fetch = Fetch(limit: limit), session = URLSession(configuration: configuration, delegate: fetch, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        return try await withCheckedThrowingContinuation { done in
            fetch.done = done
            session.dataTask(with: url).resume()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        let isAllowed = request.url.map { Update.isAllowed($0, redirected: true) } ?? false
        completionHandler(isAllowed ? request : nil)
        // Nothing that comes after this is of any use.
        if !isAllowed { problem = Update.Problem.failed; task.cancel() }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let isGood = problem == nil && (response as? HTTPURLResponse)?.statusCode == 200 && response.expectedContentLength <= Int64(limit)
        if !isGood { problem = Update.Problem.failed }
        completionHandler(isGood ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive new: Data) {
        // Also when it promised to be shorter.
        guard data.count + new.count <= limit else { problem = Update.Problem.failed; return dataTask.cancel() }
        data.append(new)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error = problem ?? error { done?.resume(throwing: error) } else { done?.resume(returning: data) }
        done = nil
    }
}
