#if DEBUG
import AppKit
import CoreAudio
import EilandCore

/// The parts of the self test about what 2.2 added. Every demand has a line of its own.
extension SelfTest {
    /// What the window shows, as numbers. Points: x from the middle of the notch, y down from the top edge.
    struct Shot {
        var image: CGImage
        private var data: [UInt8]
        private let width: Int, height: Int, scale: CGFloat

        init?(_ image: CGImage?, points: CGFloat) {
            guard let image else { return nil }
            self.image = image
            (width, height, scale) = (image.width, image.height, CGFloat(image.width) / points)
            data = [UInt8](repeating: 0, count: width * height * 4)
            guard let context = CGContext(data: &data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }

        /// Calls back with red, green, blue and alpha of every pixel in this area.
        func scan(_ area: CGRect, _ see: (Double, Double, Double, Double) -> Void) {
            let x0 = max(0, Int((area.minX * scale).rounded()) + width / 2), x1 = min(width, Int((area.maxX * scale).rounded()) + width / 2)
            let y0 = max(0, Int((area.minY * scale).rounded())), y1 = min(height, Int((area.maxY * scale).rounded()))
            guard x0 < x1, y0 < y1 else { return }
            for y in y0..<y1 {
                for x in x0..<x1 {
                    let i = (y * width + x) * 4
                    see(Double(data[i]) / 255, Double(data[i + 1]) / 255, Double(data[i + 2]) / 255, Double(data[i + 3]) / 255)
                }
            }
        }

        /// How much there is to see that is not black: words and pictures, but not the thin line around it.
        func content(_ area: CGRect, above: Double = 0.55) -> Int {
            var count = 0
            scan(area) { r, g, b, a in if a > 0.9, max(r, g, b) > above { count += 1 } }
            return count
        }

        /// The average brightness of one point, so at 1x, on a menu bar of this brightness.
        func brightness(_ x: CGFloat, _ y: CGFloat, bar: Double) -> Double {
            var sum = 0.0, count = 0.0
            scan(CGRect(x: x - 0.5, y: y - 0.5, width: 1, height: 1)) { r, g, b, a in
                sum += 0.3 * r + 0.59 * g + 0.11 * b + (1 - a) * bar
                count += 1
            }
            return count > 0 ? sum / count : bar
        }
    }

    func shot() -> Shot? { Shot(picture(), points: controller.panel.frame.width) }

    /// Every frame of an animation. With EILAND_FILM set they are also saved, to look at.
    @discardableResult
    func shots(_ name: String, seconds: Double = 0.6, on desk: Desk = .dark, _ action: () -> Void) async -> [Shot] {
        guard let first = shot() else { return [] }
        var all = [(0.0, first)]
        action()
        let start = Date()
        while Date().timeIntervalSince(start) < seconds {
            await wait(0.003)
            if let next = shot() { all.append((Date().timeIntervalSince(start), next)) }
        }
        if ProcessInfo.processInfo.environment["EILAND_FILM"] != nil {
            for (time, shot) in all { save(on(desk, shot.image), String(format: "film-%@-%04d", name, Int(time * 1000))) }
            // Saving held everything up. Let the clocks catch up.
            await wait(1.1)
        }
        return all.map(\.1)
    }

    private var everything: CGRect { CGRect(x: -430, y: 0, width: 860, height: 400) }
    /// The middle part of the strip, without the circles.
    private var stripArea: CGRect {
        let g = model.geometry
        return CGRect(x: g.minX, y: g.y, width: g.width, height: g.height)
    }

    // MARK: 1, 2, 9 and 11: sixty points of room

    func inTheRoomOfARealMac() async {
        model.alert.map { model.dismiss($0.id) }
        let idle = shot()
        var stray = 0
        idle?.scan(everything) { _, _, _, a in if a > 0.02 { stray += 1 } }
        let notch = model.metrics.width * model.metrics.height * 4
        check(CGFloat(stray) <= notch * 1.01, "at rest nothing shows outside the notch: \(stray) of \(Int(notch)) pixels")

        for room in [56, 60] {
            model.firstIcon = model.metrics.width / 2 + CGFloat(room)
            for microphone in [false, true] {
                model.privacy.pretend(microphone: microphone ? ["Test"] : [])
                let how = "room \(room)" + (microphone ? " with the microphone on" : "")
                playMusic()
                await snap("one-\(room)-\(microphone ? "mic" : "still")", settle: 0.6, on: [.light, .dark])
                await film("a second activity, \(how)") { model.timer.start(272) }
                await wait(0.3)
                check(model.bubbles.count == 1 && model.strip.leftBubbles == 0, "two activities show two, the circle on the right: \(how)")
                countThem(2, how)
                await snap("two-\(room)-\(microphone ? "mic" : "still")", settle: 0.2, on: [.light, .dark])
                await film("a third activity, \(how)") { _ = startBuild() }
                await wait(0.3)
                // The small pill of a Mac without a notch leaves more room on the right, sometimes enough for both.
                let fitsRight = model.geometry.maxX + 2 * (IslandGeometry.bubbleSize(model.metrics) + IslandGeometry.bubbleGap) + 8 <= model.firstIcon
                check(model.bubbles.count == 2 && model.strip.leftBubbles == (fitsRight ? 0 : 1), "three activities show three, on the left only what does not fit on the right: \(how)")
                countThem(3, how)
                outlineIsVisible(how)
                await snap("three-\(room)-\(microphone ? "mic" : "still")", settle: 0.2, on: [.light, .dark])
                if room == 60, !microphone {
                    await shots("three-split-and-merge", seconds: 0.5) { _ = command(.stop, "build") }
                    await shots("three-third-arrives", seconds: 0.7) { _ = startBuild() }
                    let circle = model.bubbleRect(1)
                    move(circle.midX, circle.midY)
                    check(model.hovering && (fitsRight || circle.maxX < model.geometry.minX), "the last circle feels the pointer")
                    away()
                }
                await film("the microphone, \(how)") { model.privacy.pretend(microphone: microphone ? [] : ["Test"]) }
                _ = command(.stop, "build")
                model.timer.cancel()
                model.music.stop()
                await wait(0.4)
            }
        }
        model.privacy.pretend(microphone: ["Test"])

        // The privacy dot stays in view, whatever the island does.
        func dot() -> Int {
            let g = model.geometry
            var orange = 0
            shot()?.scan(CGRect(x: -8, y: g.y + g.shoulder, width: 16, height: 14)) { r, g, b, _ in if r > 0.8, g > 0.4, g < 0.75, b < 0.3 { orange += 1 } }
            return orange
        }
        model.expand(.home)
        await snap("dot-open", on: [.light, .dark])
        check(dot() > 60, "the microphone dot shows on an open island: \(dot()) pixels")
        model.collapse()
        model.power.onPlugChange(.init(level: 91, pluggedIn: true, charging: true))
        await snap("dot-alert", on: [.light, .dark])
        check(dot() > 60, "the microphone dot shows on an alert: \(dot()) pixels")
        model.alert.map { model.dismiss($0.id) }
        model.privacy.pretend(microphone: [])
        await wait(0.5)

        // The circle of the timer.
        playMusic()
        model.timer.start(25 * 60)
        startCall()
        for (seconds, name) in [(25 * 60.0, "minutes"), (42.0, "seconds")] {
            model.timer.start(seconds)
            await snap("timer-circle-\(name)", on: [.light, .dark])
            let circle = model.bubbleRect(model.bubbles.firstIndex(of: IslandModel.timerID) ?? 0).insetBy(dx: 6, dy: 6)
            check((shot()?.content(circle) ?? 0) > 40, "the timer circle tells the \(name) left")
        }
        model.timer.togglePause()
        await snap("timer-circle-paused", on: [.light, .dark])
        model.timer.cancel()
        endCall()
        model.music.stop()
        await wait(0.5)
    }

    /// The pictures of the activities, counted in what is really drawn: the island itself and each circle.
    private func countThem(_ wanted: Int, _ how: String) {
        guard let shot = shot() else { return check(false, "a picture: \(how)") }
        let places = [stripArea] + model.bubbles.indices.map(model.bubbleRect)
        let filled = places.filter { shot.content($0) > 25 }.count
        check(filled == wanted, "\(wanted) symbols drawn: \(how)")
        check(places.allSatisfy { $0.maxX <= model.firstIcon }, "all of them before the icons: \(how)")
    }

    private func outlineIsVisible(_ how: String) {
        guard let shot = shot() else { return check(false, "a picture: \(how)") }
        let g = model.geometry, m = model.metrics, dark = 0.05
        var faint = 0, points = 0, glow = 0.0
        /// The brightest of the points around the edge, looking along this direction.
        func look(_ x: CGFloat, _ y: CGFloat, _ dx: CGFloat, _ dy: CGFloat) {
            points += 1
            let brightest = [-1, -0.5, 0, 0.5, 1].map { shot.brightness(x - dx * $0, y - dy * $0, bar: dark) }.max()!
            if brightest < dark + 0.06 { faint += 1 }
            // A point further in there is no line any more, on whatever bar.
            glow = max(glow, shot.brightness(x - dx * 1.5, y - dy * 1.5, bar: 0.93))
        }
        for y in stride(from: 8 + m.topInset, to: g.y + g.height - g.bottomRadius - 1, by: 1) where !m.floating {
            look(g.minX, y, -1, 0)
            look(g.maxX, y, 1, 0)
        }
        for x in stride(from: g.minX + g.bottomRadius, to: g.maxX - g.bottomRadius, by: 1) where m.floating || abs(x) > m.width / 2 + 1 {
            look(x, g.y + g.height, 0, 1)
        }
        for circle in model.bubbles.indices.map(model.bubbleRect) {
            for step in 0..<24 {
                let angle = CGFloat(step) / 24 * 2 * .pi
                look(circle.midX + cos(angle) * circle.width / 2, circle.midY + sin(angle) * circle.width / 2, cos(angle), sin(angle))
            }
        }
        check(faint == 0 && points > 50, "the outline is visible on a dark bar at 1x: \(points - faint) of \(points) points, \(how)")
        check(glow < 0.12, String(format: "and is no more than a line: %.2f, ", glow) + how)
    }

    // MARK: 12: one picture makes way for the next

    func clearSwaps() async {
        /// Somewhere on the way there is a frame with nothing on it, and in between never more than one of the two.
        func swap(_ name: String, in area: CGRect? = nil, _ action: () -> Void) async {
            let film = await shots(name, seconds: 0.7, action)
            guard film.count > 20 else { return check(false, "\(name): only \(film.count) frames") }
            let amounts = film.map { $0.content(area ?? everything) }
            let empty = amounts.min()!, full = min(amounts.first!, amounts.last!)
            check(full > 25 && empty * 20 < full, "the old one is gone before the new one comes: \(name) (\(amounts.first!), \(empty), \(amounts.last!) in \(film.count) frames)")
        }
        model.firstIcon = model.metrics.width / 2 + 60
        playMusic()
        await wait(0.8)
        await swap("music-to-timer") { model.timer.start(272) }
        await swap("timer-to-music") { model.timer.cancel() }
        model.music.stop()
        model.timer.start(272)
        await wait(0.8)
        await swap("time-from-right-to-left") { model.firstIcon = model.metrics.width / 2 + 30 }
        await swap("time-from-left-to-right") { model.firstIcon = model.metrics.width / 2 + 60 }
        await swap("strip-to-alert") { model.audio.onConnected("AirPods Pro", "airpods.pro", false) }
        await swap("alert-to-strip") { model.alert.map { model.dismiss($0.id) } }
        await swap("strip-to-open") { model.expand(.activity(IslandModel.timerID)) }
        let page = CGRect(x: -190, y: row + 2, width: 380, height: 200)
        await swap("page-to-page", in: page) { model.expand(.home) }
        let tabs = CGRect(x: 60, y: top, width: 130, height: IslandModel.tabsHeight)
        let before = shot()?.content(tabs, above: 0.35) ?? 0
        let film = await shots("tabs", seconds: 0.3) { model.expand(.activity(IslandModel.timerID)) }
        check(before > 25 && film.allSatisfy { $0.content(tabs, above: 0.35) * 2 > before }, "the buttons at the top stay while the page changes")
        model.collapse()
        model.timer.cancel()
        await wait(0.5)
    }

    // MARK: 3, 4, 5 and 10: what the Mac itself tells

    private func hear(_ bundle: String, _ input: Bool, _ output: Bool) { model.heard([.init(bundle: bundle, input: input, output: output)]) }
    func startCall() { hear("com.hnc.Discord", true, true) }
    func endCall() {
        model.heard([])
        // Straight past the wait of three seconds.
        model.remove(IslandModel.callID)
    }

    func callsAndStates() async {
        model.alert.map { model.dismiss($0.id) }
        let call = IslandModel.callID
        hear("com.superduper.dictation", true, true)
        hear("com.google.Chrome.helper", true, true)
        hear("net.whatsapp.WhatsApp", true, false)
        check(model.presentation == .idle, "dictation, a browser or a voice message is no call")
        model.firstIcon = model.metrics.width / 2 + 60
        hear("com.hnc.Discord.helper", true, true)
        check(model.presentation == .compact(call), "a call shows at once")
        model.pretend(call, lasts: 134)
        await snap("call", on: [.plain, .light, .dark])
        check((shot()?.content(CGRect(x: model.metrics.width / 2, y: 0, width: 60, height: model.metrics.height)) ?? 0) > 40, "with how long it lasts beside the notch")
        hear("com.hnc.Discord.helper", false, true)
        await wait(3.6)
        check(model.presentation == .compact(call), "muting does not end it")
        model.expand(.activity(call))
        await snap("call-open", on: [.light, .dark])
        check(model.tasks[call]?.attached == true && model.tasks[call]?.source == "com.hnc.Discord", "its page has no hang-up button, and knows the app")
        model.collapse()
        let started = Date()
        model.heard([])
        while model.tasks[call] != nil, Date().timeIntervalSince(started) < 8 { await wait(0.1) }
        check((2.5...5).contains(Date().timeIntervalSince(started)), String(format: "it ends %.1f seconds after the sound stops", Date().timeIntervalSince(started)))
        hear("com.apple.VoiceMemos", true, false)
        check(model.tasks[call]?.color == .red, "a recording is red")
        await snap("recording", on: [.light, .dark])
        endCall()

        // The real thing, with a sound that nobody hears.
        var heard = Date.distantFuture
        let listen = model.privacy.onSound
        model.privacy.onSound = { if $0.contains(where: \.output) { heard = min(heard, Date()) } }
        model.privacy.start()
        await wait(1)
        heard = .distantFuture
        let player = Process()
        player.executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
        player.arguments = ["-v", "0", "/System/Library/Sounds/Submarine.aiff"]
        let begin = Date()
        try? player.run()
        await wait(1.6)
        check(heard.timeIntervalSince(begin) < 1, String(format: "an app that starts to use sound is noticed within a second: %.2f", heard.timeIntervalSince(begin)))
        model.privacy.onSound = listen

        // Silent. The sound of this Mac itself is left alone.
        var alerts: [IslandAlert.Status] = []
        func latest() -> IslandAlert.Status? { if case .status(let status) = model.alert?.kind { status } else { nil } }
        var mute = false, device: AudioObjectID = 900_001
        model.audio.output = { device }
        model.audio.isMuted = { $0 == 900_002 ? !mute : mute }
        model.audio.outputChanged(announce: true)
        check(latest() == nil, "no news at first")
        mute = true
        model.audio.muteChanged(); model.audio.muteChanged()
        latest().map { alerts.append($0) }
        check(alerts == [.muted] && model.alerts.count == 1, "mute tells it once")
        await snap("silent", on: [.light, .dark])
        mute = false
        model.audio.muteChanged(); model.audio.muteChanged()
        check(latest() == .unmuted && model.alerts.count == 1, "sound on takes its place")
        model.alert.map { model.dismiss($0.id) }
        device = 900_002
        model.audio.outputChanged(announce: true)
        check(model.alert == nil, "another speaker with a mute of its own is no news")

        for news in [NetworkWatch.News.offline, .wifiOff] { model.network.onNews(news) }
        check(latest() == .wifiOff && model.alerts.count == 1, "the newest state of the network takes the place of the older")
        await snap("wifi-off", on: [.light, .dark])
        for (news, name) in [(NetworkWatch.News.offline, "no-internet"), (.online, "back-online"), (.hotspot, "hotspot")] {
            model.network.onNews(news)
            await snap(name, settle: 0.6)
        }
        check(model.geometry.width == 250 && model.geometry.height - model.geometry.shoulder == 44, "as small as charging")
        model.alert.map { model.dismiss($0.id) }
        for (feature, news) in [(Feature.wifi, { self.model.network.onNews(.wifiOff) }), (.internet, { self.model.network.onNews(.offline) }), (.sound, { self.model.audio.onMute(true) })] {
            model.toggle(feature)
            news()
            check(model.alert == nil, "\(feature.title) can be turned off")
            model.toggle(feature)
        }
        check(Set([Feature.wifi, .internet, .sound, .calls].map(\.title)).isSubset(of: controller.menu().items.flatMap { $0.submenu?.items ?? [] }.map(\.title)), "with a switch in the menu")

        // Whatever else connects.
        check(AccessoryMonitor.symbol(name: "Magic Keyboard", usage: 6) == "keyboard.fill" && AccessoryMonitor.symbol(name: "Buds", usage: 0x80) == nil, "knows a keyboard from headphones")
        model.accessories.onConnected("Magic Keyboard", "keyboard.fill")
        await snap("keyboard")
        model.alert.map { model.dismiss($0.id) }
        model.audio.onConnected("Living Room", "airplayaudio", true)
        if case .connected(_, _, let how, _) = model.alert?.kind { check(how == "AirPlay", "AirPlay says so") } else { check(false, "AirPlay says so") }
        await snap("airplay")
        model.alert.map { model.dismiss($0.id) }

        // The music leaves the island while you look at the player itself.
        playMusic()
        _ = startBuild()
        await wait(0.6)
        var front = "com.apple.finder", window = true
        model.playerInFront.frontApp = { (front, 1) }
        model.playerInFront.hasWindow = { _ in window }
        model.playerInFront.onChange()
        check(model.stack.visible.count == 2, "another app in front: the music stays")
        front = "com.spotify.client"
        await film("into the player") { model.playerInFront.onChange() }
        check(model.stack.visible == ["task:build"], "the player in front: no music, and the rest stays")
        window = false
        model.playerInFront.onChange()
        check(model.stack.visible.count == 2, "the player without a window: the music stays")
        window = true
        _ = command(.stop, "build")
        model.playerInFront.onChange()
        await wait(0.6)
        check(model.presentation == .idle, "nothing else: the island is at rest")
        front = "com.apple.finder"
        let film = await shots("springs-out", seconds: 0.6) { model.playerInFront.onChange() }
        check(model.presentation == .compact(IslandModel.musicID), "leave the player: the music is back at once")
        let sides = film.map { $0.content(CGRect(x: -200, y: 0, width: 400, height: model.metrics.height)) }
        check(sides.first == 0 && sides.last! > 200, "and grows out of the notch")
        model.playerInFront.frontApp = { nil }
        model.music.stop()
        await wait(0.5)
    }

    // MARK: 6, 7 and 8: your own activities

    func yourOwn() async {
        model.alert.map { model.dismiss($0.id) }
        model.firstIcon = model.metrics.width / 2 + 60
        func right() -> Int { shot()?.content(CGRect(x: model.metrics.floating ? 0 : model.metrics.width / 2, y: 0, width: 60, height: 32)) ?? 0 }
        check(command(.start, "match") { $0.title = "Ajax – PSV"; $0.symbol = "soccerball"; $0.color = "red"; $0.value = "2-1" }.ok, "an activity with a score")
        await snap("score", on: [.plain, .light, .dark])
        check(!model.strip.minimal && right() > 40, "the score is beside the notch")
        check(command(.update, "match") { $0.value = "3-1"; $0.detail = "Brobbey, 67th minute"; $0.alert = true }.ok, "an update that matters")
        check(model.geometry.isPanel, "opens the island")
        await snap("score-alert", on: [.plain, .light, .dark])
        let start = Date()
        while model.alert != nil, Date().timeIntervalSince(start) < 8 { await wait(0.1) }
        check((3.5...5.5).contains(Date().timeIntervalSince(start)), "for about five seconds")
        check(model.presentation == .compact("task:match"), "and then it goes back")
        _ = command(.stop, "match")

        let detail = "Margherita and a salad from the place around the corner, delivered to the back door"
        _ = command(.start, "pizza") { $0.title = "Pizza"; $0.detail = detail; $0.symbol = "bicycle"; $0.color = "orange"; $0.until = Date().timeIntervalSince1970 + 1510 }
        await snap("countdown", on: [.light, .dark])
        check(!model.strip.minimal && right() > 40, "a countdown is beside the notch")
        model.expand(.activity("task:pizza"))
        await snap("countdown-open", on: [.light, .dark])
        check(TaskPage.height(model.tasks["task:pizza"]!) > 85, "a long second line wraps")
        await press(164, row + 25)
        check(model.tasks["task:pizza"] == nil && model.page == nil, "the end button takes it away at once")
        away()
        _ = command(.start, "run-1") { $0.title = "make"; $0.attached = true }
        check(model.tasks["task:run-1"]?.attached == true, "a running command")
        model.expand(.activity("task:run-1"))
        await snap("run-open")
        await press(164, row + 25)
        check(model.tasks["task:run-1"] != nil, "has no end button")
        model.collapse()
        away()
        _ = command(.stop, "run-1")
        _ = command(.start, "soon") { $0.title = "Kick-off"; $0.until = Date().timeIntervalSince1970 + 1.2 }
        await wait(1.6)
        check(model.tasks["task:soon"]?.value == tr("now", "nu") && model.geometry.isPanel, "at the end of a countdown the island says so")
        model.alert.map { model.dismiss($0.id) }
        _ = command(.stop, "soon")

        // Links, and a start on a set time.
        func open(_ text: String) -> Bool {
            guard let link = URL(string: text), let command = try? Command(link: link) else { return false }
            return model.handle(command.sanitized()).ok
        }
        check(open("eiland://start?name=laundry&title=Laundry&icon=washer&value=40%C2%B0"), "a link starts an activity")
        check(model.tasks["task:laundry"]?.value == "40°" && model.tasks["task:laundry"]?.source == nil, "and nothing more than that")
        check(open("eiland://update?name=laundry&progress=50") && open("eiland://stop?name=laundry"), "updates it and stops it")
        check(!open("eiland://note?text=hello") && !open("eiland://demo") && model.notes.notes.isEmpty, "but writes no note")
        check(command(.start, "later") { $0.title = "Later"; $0.at = Date().timeIntervalSince1970 + 1.5 }.ok, "an activity for later")
        check(model.tasks["task:later"] == nil && controller.menu().items.contains { $0.title == tr("Call Off a Planned Activity", "Geplande activiteit afzeggen") }, "waits, and shows in the menu")
        check(Schedule(folder: model.notes.archive.folder).commands.map(\.id) == ["later"], "also after a restart")
        await wait(1.8)
        check(model.tasks["task:later"] != nil && model.schedule.commands.isEmpty, "and starts on time")
        _ = command(.stop, "later")
        _ = command(.start, "never") { $0.at = Date().timeIntervalSince1970 + 60 }
        check(command(.stop, "never").ok && model.schedule.commands.isEmpty, "can be called off")

        // A swipe hides what the pointer is on.
        model.timer.start(272)
        playMusic()
        _ = startBuild()
        await wait(0.6)
        let front = model.stack.primary, circles = model.bubbles
        check(circles.count == 2, "three activities to swipe between")
        let second = model.bubbleRect(1)
        move(second.midX, second.midY)
        swipe(dx: -8, dy: 0)
        check(model.stack.primary == front && model.bubbles == [circles[0]] && model.stack.hidden == [circles[1]], "a swipe on the second circle hides only that one")
        await wait(0.5)
        let first = model.bubbleRect(0)
        move(first.midX, first.midY)
        let hide = controller.menu().items.first { $0.title.contains(model.name(of: circles[0])) }
        check(hide != nil, "the menu offers to hide the circle under the pointer: \(hide?.title ?? "nothing")")
        if let hide, let action = hide.action { NSApp.sendAction(action, to: hide.target, from: hide) }
        check(model.stack.primary == front && model.bubbles.isEmpty, "and does so")
        move(0, 10)
        check(controller.menu().items.first { $0.title.contains(model.name(of: front ?? "")) } != nil, "or the island itself")
        away()
        await snap("one-left")
    }
}
#endif
