import AppKit
import EilandCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = IslandModel(folder: AppDelegate.folder)
    private var controller: IslandController?
    private var server: CommandServer?
    /// The app that was in front before this one.
    private var lastApp: NSRunningApplication?

    func applicationWillFinishLaunching(_ notification: Notification) {
        lastApp = NSWorkspace.shared.frontmostApplication
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { if let app, app != .current { self?.lastApp = app } }
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller = IslandController(model: model)
        #if DEBUG
        if let folder = SelfTest.folder, let controller {
            SelfTest(model: model, controller: controller, folder: folder).run()
            return model.wire()
        }
        #endif
        model.start()
        controller?.watchMenuBar()
        let server = CommandServer { [model] in model.handle($0) }
        do {
            try server.start()
            self.server = server
        } catch {
            NSLog("Eiland: the 'eiland' command does not work now: \(error.localizedDescription)")
        }
        // Someone else takes a turn on this Mac, with the same keyboard.
        for (name, selector) in [(NSWorkspace.sessionDidResignActiveNotification, #selector(locked)), (NSWorkspace.sessionDidBecomeActiveNotification, #selector(back))] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: selector, name: name, object: nil)
        }
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(locked), name: Notification.Name("com.apple.screenIsLocked"), object: nil)
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(unlocked), name: Notification.Name("com.apple.screenIsUnlocked"), object: nil)
    }

    private static var folder: URL {
        #if DEBUG
        // A test must never touch what the user has planned.
        if let folder = SelfTest.ownFolder { return folder }
        #endif
        return SocketPath.folder
    }

    @objc private func locked() { model.screenLocked() }
    @objc private func unlocked() { model.screenUnlocked() }
    /// The lock screen usually comes first. Without one, this is all there is.
    @objc private func back() { model.sessionReturned() }

    /// An eiland:// link, from Shortcuts for example.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls.prefix(5) {
            do {
                let command = try Command(link: url).sanitized(), reply = model.handle(command)
                // What should stop is not there. Then all is as it was asked.
                if !reply.ok, command.verb != .stop { model.linkFailed(reply.error ?? "") }
            } catch { model.linkFailed((error as? OptionError)?.message ?? "") }
        }
        giveBackKeyboard()
    }

    /// macOS brings the app that gets a link to the front. But whoever is typing goes on typing.
    private func giveBackKeyboard() {
        guard NSApp.isActive, let last = lastApp, !last.isTerminated else { return }
        NSApp.yieldActivation(to: last)
        last.activate(from: .current)
    }

    /// Opening the app again in Finder shows the island, because it has no Dock icon or window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Not in the place of the choices, which someone may still be busy with.
        if model.page != .setup { model.expandBriefly() }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.levels.stop()
        model.liveSound.quit()
        model.files.quit()
        model.updater.quit()
        server?.stop()
    }
}

/// Someone opens a new version while the old one still runs. Then the new one is what they want.
enum Takeover {
    /// True when the others were older and are gone now.
    static func from(_ others: [NSRunningApplication]) -> Bool {
        guard let mine = build(Bundle.main), others.allSatisfy({ isOlder($0, than: mine) }) else { return false }
        others.forEach { $0.terminate() }
        for _ in 0..<50 {
            if others.allSatisfy({ kill($0.processIdentifier, 0) != 0 }) { return true }
            usleep(100_000)
        }
        return false
    }

    private static func build(_ bundle: Bundle?) -> Int? { (bundle?.object(forInfoDictionaryKey: "CFBundleVersion") as? String).flatMap(Int.init) }

    private static func isOlder(_ app: NSRunningApplication, than mine: Int) -> Bool {
        guard let url = app.bundleURL else { return false }
        // The new version was put in the place of the one that runs, so both say the same. Then the time tells.
        if url.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL {
            var file = stat()
            guard let program = Bundle.main.executablePath, stat(program, &file) == 0, let launch = app.launchDate else { return false }
            return launch.timeIntervalSince1970 < Double(file.st_ctimespec.tv_sec)
        }
        return build(Bundle(url: url)).map { $0 < mine } ?? false
    }
}

MainActor.assumeIsolated {
    #if DEBUG
    if PretendApp.isIt { PretendApp.run() }
    #endif
    let id = Bundle.main.bundleIdentifier ?? "local.eiland"
    let others = NSRunningApplication.runningApplications(withBundleIdentifier: id)
        .filter { $0.processIdentifier != getpid() }
    #if DEBUG
    let testing = SelfTest.folder != nil
    #else
    let testing = false
    #endif
    // A copy with a folder of its own does not get in the way of the first.
    let separate = ProcessInfo.processInfo.environment["EILAND_FOLDER"] != nil
    guard others.isEmpty || testing || separate || Takeover.from(others) else { exit(0) }
    // Two copies in the same folder would take over each other's plans and commands.
    guard testing || FolderLock.take(SocketPath.folder) else {
        NSLog("Eiland is already running")
        exit(0)
    }
    let delegate = AppDelegate()
    let app = NSApplication.shared
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
