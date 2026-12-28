#if DEBUG
import AppKit
import EilandCore

/// Part 10 of the self test: a picture of every page and every alert, with short and with very long texts. Checks
/// that nothing is drawn behind the camera or up against the edge of the island, also while a long text moves.
extension SelfTest {
    func pages() async {
        let long = "An unreasonably long title that goes on and on, far past the edge of any island"
        let hour = 3600.0, now = Date().timeIntervalSince1970
        // Otherwise black would hide what this part looks for.
        model.looksBehindCamera = true
        defer { model.looksBehindCamera = false }
        model.alert.map { model.dismiss($0.id) }
        // Made up, or the pictures would show the charger and the headphones of whoever runs this.
        model.power.pretend(.init(level: 80, pluggedIn: false, charging: false))

        // The overview.
        func overview(_ name: String) async {
            model.expand(.home)
            await look("home-" + name)
            model.collapse()
        }
        // Not the name of someone's own headphones in a picture.
        model.audio.pretend(output: "MacBook Pro Speakers", symbol: "speaker.wave.2.fill", battery: nil)
        await overview("plain")
        model.audio.pretend(output: "AirPods Pro of someone with a long name", battery: 84)
        await overview("headphones")
        model.privacy.pretend(microphone: ["Zoom"], camera: true)
        await overview("microphone")
        model.privacy.pretend(microphone: [])
        model.awake.start(for: 2 * hour)
        await overview("awake")
        model.awake.stop()
        model.timer.start(272)
        await overview("more-time")
        model.timer.cancel()
        song("Red Lights", "Maximum Love", 205, playing: false)
        await overview("paused-music")
        song(long, long, 205, playing: false)
        await overview("paused-long")

        // The player.
        func player(_ name: String, _ title: String, _ artist: String, _ duration: Double, at position: Double = 56, playing: Bool = true, cover: Bool = true, denied: Bool = false) async {
            song(title, artist, duration, at: position, playing: true, cover: cover, denied: denied)
            model.expand(.activity(IslandModel.musicID))
            if !playing { song(title, artist, duration, at: position, playing: false, cover: cover, denied: denied) }
            await look("music-" + name)
            model.collapse()
        }
        await player("short", "Red Lights", "Maximum Love", 205)
        await player("paused", "Red Lights", "Maximum Love", 205, playing: false, cover: false)
        await player("long", long, long, 3 * hour + 725, at: 2 * hour)
        await player("radio", "NPO Radio 2", "Live", 0)
        await player("denied", long, "Maximum Love", 754, denied: true)
        model.music.stop()

        // The timer.
        for (name, seconds) in [("short", 581.0), ("minutes", 1500), ("hour", 2 * hour + 90), ("longest", 23 * hour + 90)] {
            model.timer.start(seconds)
            model.expand(.activity(IslandModel.timerID))
            if name == "minutes" { model.timer.togglePause() }
            await look("timer-" + name)
        }
        for (name, kind) in [("focus", TimerKind.focus(round: 1)), ("break", .pause(after: 4))] {
            model.timer.start(kind.length ?? 0, kind)
            model.expand(.activity(IslandModel.timerID))
            await look("timer-" + name)
            model.collapse()
            await snap("10-timer-\(name)-closed")
        }
        model.timer.cancel()

        // Calls and recordings.
        for (name, app, lasts) in [("facetime", "com.apple.FaceTime", 252.0), ("discord", "com.hnc.Discord", 2 * hour + 130), ("recording", "com.apple.VoiceMemos", 9)] {
            model.heard([.init(bundle: app, input: true, output: name != "recording")])
            model.pretend(IslandModel.callID, lasts: lasts)
            model.expand(.activity(IslandModel.callID))
            await look("call-" + name)
            endCall()
            // Until then it could be the same call.
            await wait(3.2)
            model.heard([])
        }

        // Your own activities, and a running command.
        func activity(_ name: String, _ edit: (inout Command) -> Void) async {
            _ = command(.start, name, edit)
            model.expand(.activity("task:" + name))
            await look("task-" + name)
            _ = command(.stop, name)
        }
        await activity("title") { $0.title = "Laundry"; $0.symbol = "washer.fill"; $0.color = "purple" }
        await activity("score") { $0.title = "Ajax – PSV"; $0.detail = "Goal, 67th minute"; $0.symbol = "soccerball"; $0.color = "red"; $0.value = "2-1" }
        await activity("both") { $0.title = "Ajax – PSV"; $0.detail = "Second half"; $0.symbol = "soccerball"; $0.color = "red"; $0.value = "2-1"; $0.until = now + 1300 }
        await activity("countdown") { $0.title = "Pizza"; $0.detail = "Margherita and a salad from the place around the corner, delivered to the back door"; $0.symbol = "bicycle"; $0.color = "orange"; $0.until = now + 1510 }
        await activity("bar") { $0.title = "Firmware"; $0.detail = "Compiling"; $0.symbol = "hammer.fill"; $0.progress = 0.43 }
        await activity("everything") { $0.title = long; $0.detail = long; $0.symbol = "star.fill"; $0.color = "yellow"; $0.value = "Gate B12 now"; $0.until = now + 5 * hour; $0.progress = 1 }
        await activity("command") { $0.title = "make release"; $0.attached = true; $0.source = "com.apple.Terminal" }
        await activity("bare") { $0.title = long; $0.attached = true; $0.color = "white"; $0.progress = 0 }

        // The alerts.
        func news(_ name: String, _ tell: () -> Void) async {
            tell()
            await look("alert-" + name)
            model.alert.map { model.dismiss($0.id) }
        }
        model.audio.isMuted = { _ in false }
        await news("welcome") { model.pretendWelcome() }
        await news("charging") { model.power.onPlugChange(.init(level: 91, pluggedIn: true, charging: true)) }
        await news("on-battery") { model.power.onPlugChange(.init(level: 100, pluggedIn: false, charging: false)) }
        await news("low-battery") { model.power.onLow(10) }
        await news("headphones") { model.audio.onConnected("AirPods Pro", "airpods.pro", false) }
        await news("headphones-name") { model.accessories.onConnected("AirPods Pro of someone", "airpods.pro") }
        await news("headphones-long") { model.accessories.onConnected(long, "headphones") }
        await news("silent") { model.audio.onMute(true) }
        await news("offline") { model.network.onNews(.offline) }
        await news("hotspot") { model.network.onNews(.hotspot) }
        await news("downloaded") { model.downloads.onFinish("Annual report 2026 (final version 3).pdf", nil) }
        await news("timer") { model.timer.start(1500); model.timer.cancel(); model.timer.onFinish(1500, Date()) }
        await news("timer-focus") { model.timer.start(1500, .focus(round: 2)); model.timer.cancel(); model.timer.onFinish(1500, Date()) }
        await news("timer-break") { model.timer.start(300, .pause(after: 2)); model.timer.cancel(); model.timer.onFinish(300, Date()) }
        await news("timer-missed") { model.timer.onFinish(23 * hour + 90, Date(timeIntervalSinceNow: -7 * hour)) }
        await news("timer-missed-break") { model.timer.start(300, .pause(after: 2)); model.timer.cancel(); model.timer.onFinish(300, Date(timeIntervalSinceNow: -900)) }
        await news("link") { model.linkFailed(tr("unknown option colour", "onbekende optie colour")) }
        await news("link-long") { model.linkFailed(long) }
        await news("done") { _ = startBuild(); _ = command(.stop, "build") { $0.outcome = .success } }
        await news("failed") { _ = startBuild(); _ = command(.stop, "build") { $0.outcome = .failure } }
        await news("update") { _ = command(.start, "match") { $0.title = "Ajax – PSV"; $0.detail = "Goal, 67th minute"; $0.symbol = "soccerball"; $0.color = "red"; $0.value = "3-1"; $0.alert = true } }
        _ = command(.stop, "match")
        await calendarPages()
        await setupPictures()
        await news("update-long") { _ = command(.start, "match") { $0.title = long; $0.detail = long; $0.symbol = "soccerball"; $0.color = "red"; $0.value = "3-1"; $0.alert = true } }
        _ = command(.stop, "match")
        await droppedFiles()
        await updateAlerts()
    }

    private func song(_ title: String, _ artist: String, _ duration: Double, at position: Double = 56, playing: Bool, cover: Bool = true, denied: Bool = false) {
        let picture = NSImage(size: CGSize(width: 200, height: 200), flipped: false) { rect in
            NSGradient(colors: [.systemIndigo, .systemPurple, .systemOrange])!.draw(in: rect, angle: 60)
            return true
        }
        model.music.simulate(.init(player: .spotify, title: title, artist: artist, album: "", duration: duration), playing: playing,
                             position: position, artwork: cover ? picture : nil, denied: denied)
    }

    /// Saves the picture and looks for anything that is where nothing should be.
    func look(_ name: String) async {
        await wait(0.8)
        let g = model.geometry, m = model.metrics
        guard g.isPanel, let shot = shot() else { return check(false, "\(name) is open") }
        if let whole = on(.plain, shot.image) {
            let middle = CGFloat(whole.width) / 2, half = max(420, g.width + 40)
            save(whole.cropping(to: CGRect(x: middle - half, y: 0, width: 2 * half, height: max(460, 2 * g.height + 120))), "10-" + name)
        }
        await shape(name)
        if !m.floating {
            // Everything that shows up in this time, of a text that moves too.
            var behind = 0
            for _ in 0..<(name.contains("long") ? 10 : 1) {
                behind = max(behind, self.shot()?.content(CGRect(x: -m.width / 2, y: 0, width: m.width, height: m.height), above: 0.02) ?? 1)
                if name.contains("long") { await wait(0.3) }
            }
            check(behind == 0, "nothing behind the camera: \(name)")
        }
        // As close to the edge as a page comes, which is the bar at the bottom.
        let island = CGRect(x: g.minX, y: g.y, width: g.width, height: g.height), edge: CGFloat = 9
        // Except of what scrolls: that fades away there.
        let scrolls = model.page == .house && HousePage.content(model.house) == .tiles && HousePage.height(of: model.house.list) > HousePage.most
        let rim = [CGRect(x: island.minX + 1, y: island.minY + 12, width: edge, height: island.height - 40),
                   CGRect(x: island.maxX - 1 - edge, y: island.minY + 12, width: edge, height: island.height - 40),
                   CGRect(x: island.minX + 40, y: island.maxY - 1 - (scrolls ? 4 : edge), width: island.width - 80, height: scrolls ? 4 : edge)]
        check(rim.allSatisfy { shot.content($0, above: 0.2) == 0 }, "nothing against the edge: \(name)")
    }
}
#endif
