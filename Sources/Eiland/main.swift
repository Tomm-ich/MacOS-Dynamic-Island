import AppKit
import EilandCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = IslandModel(notesFolder: AppDelegate.notesFolder)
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
        controller?.updateShortcut()
        NSApp.servicesProvider = self
        let server = CommandServer { [model] in model.handle($0) }
        do {
            try server.start()
            self.server = server
        } catch {
            NSLog("Eiland: the 'eiland' command does not work now: \(error.localizedDescription)")
        }
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(locked), name: Notification.Name("com.apple.screenIsLocked"), object: nil)
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(unlocked), name: Notification.Name("com.apple.screenIsUnlocked"), object: nil)
    }

    /// "Add to Notepad" in the Services menu of other apps.
    @objc func addToNotes(_ pasteboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        guard model.preferences.isOn(.notes) else { error.pointee = tr("The notepad is turned off in Eiland's menu", "Het kladblok staat uit in het menu van Eiland") as NSString; return }
        if !model.addNotes(NotesStore.read(pasteboard)), !model.notes.failed { error.pointee = tr("The notepad cannot use this", "Hier kan het kladblok niets mee") as NSString }
    }

    private static var notesFolder: URL {
        #if DEBUG
        // A test must never touch the user's own notes.
        if let folder = SelfTest.folder {
            return folder.appendingPathComponent("notes-\(getpid())", isDirectory: true)
        }
        #endif
        return SocketPath.folder
    }

    /// Never on screen, but without it ⌘C, ⌘V, ⌘X, ⌘A and ⌘Z do nothing in the notepad.
    static func editMenu() -> NSMenu {
        let edit = NSMenu(title: tr("Edit", "Wijzig"))
        for (title, action, key) in [(tr("Undo", "Herstel"), Selector(("undo:")), "z"), (tr("Redo", "Opnieuw"), Selector(("redo:")), "Z"),
                                     (tr("Cut", "Knip"), #selector(NSText.cut(_:)), "x"), (tr("Copy", "Kopieer"), #selector(NSText.copy(_:)), "c"),
                                     (tr("Paste", "Plak"), #selector(NSText.paste(_:)), "v"),
                                     (tr("Select All", "Selecteer alles"), #selector(NSText.selectAll(_:)), "a")] {
            edit.addItem(NSMenuItem(title: title, action: action, keyEquivalent: key))
        }
        let item = NSMenuItem()
        item.submenu = edit
        let main = NSMenu()
        main.addItem(NSMenuItem())
        main.addItem(item)
        return main
    }

    @objc private func locked() { model.screenLocked() }
    @objc private func unlocked() { model.screenUnlocked() }

    /// An eiland:// link, from Shortcuts for example.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls.prefix(5) {
            do {
                let reply = model.handle(try Command(link: url).sanitized())
                if !reply.ok { NSLog("Eiland: \(reply.error ?? "that link did not work")") }
            } catch { NSLog("Eiland: \((error as? OptionError)?.message ?? "that link did not work")") }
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
        model.expandBriefly()
        return false
    }

    /// Mail or Photos may still be writing a file that was just dropped here.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.notes.expected > 0 else { return .terminateNow }
        Task {
            for _ in 0..<50 where model.notes.expected > 0 { try? await Task.sleep(for: .seconds(0.2)) }
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        server?.stop()
        model.notes.finish()
    }
}

MainActor.assumeIsolated {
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
    guard others.isEmpty || testing || separate else { exit(0) }
    // Two copies with the same notes would overwrite each other's.
    guard testing || FolderLock.take(SocketPath.folder) else {
        NSLog("Eiland is already running")
        exit(0)
    }
    let delegate = AppDelegate()
    let app = NSApplication.shared
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.mainMenu = AppDelegate.editMenu()
    withExtendedLifetime(delegate) { app.run() }
}
