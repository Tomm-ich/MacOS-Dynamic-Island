#if DEBUG
import AppKit
import CoreAudio
import EilandCore

/// Sound that does not exist, handed over in blocks as macOS does it. For a test, which must never listen to somebody's Mac.
final class PretendSound: SoundSource, @unchecked Sendable {
    enum Kind { case kick, song, silence }
    private let queue = DispatchQueue(label: "local.eiland.pretend", qos: .userInteractive)
    private let lock = NSLock()
    private var timer: DispatchSourceTimer?
    private var kind = Kind.song
    private var runs = false
    private var begun = 0, ended = 0
    private var beats: [Double] = []
    /// Made up beforehand, so that it takes next to nothing while the test measures.
    private let song: [Float], kick: [Float]
    let rate = 48_000.0, frames = 512

    var plays: Kind { get { lock.withLock { kind } } set { lock.withLock { kind = newValue } } }
    var isRunning: Bool { lock.withLock { runs } }
    /// How often it was started and stopped.
    var starts: Int { lock.withLock { begun } }
    var stops: Int { lock.withLock { ended } }
    /// When every beat of the drum was there.
    var drum: [Double] { lock.withLock { beats } }

    init() {
        var seed: UInt64 = 42
        song = (0..<4 * 48_000).map { Self.wave(Double($0) / 48_000, alone: false, &seed) }
        kick = (0..<24_000).map { Self.wave(Double($0) / 48_000, alone: true, &seed) }
    }

    func start(_ processes: [AudioObjectID], into meter: SoundMeter) {
        lock.withLock { (runs, begun) = (true, begun + 1) }
        queue.async { [self] in
            timer?.cancel()
            let new = DispatchSource.makeTimerSource(queue: queue), step = Double(frames) / rate, from = SoundMeter.now
            let data = UnsafeMutablePointer<Float>.allocate(capacity: frames * 2), list = AudioBufferList.allocate(maximumBuffers: 1)
            list[0] = AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(frames * 8), mData: data)
            var done = 0
            new.schedule(deadline: .now() + step, repeating: step, leeway: .milliseconds(1))
            new.setEventHandler { [self] in
                // A busy Mac skips a turn now and then, and then there is more to catch up with.
                while Double(done + 1) * step <= SoundMeter.now - from {
                    let kind = plays, sound = kind == .kick ? kick : song, first = done * frames
                    for i in 0..<frames {
                        if kind == .kick, (first + i) % kick.count == 0 { lock.withLock { beats.append(from + Double(first + i) / rate) } }
                        let value = kind == .silence ? 0 : sound[(first + i) % sound.count]
                        (data[2 * i], data[2 * i + 1]) = (value, value)
                    }
                    done += 1
                    meter.hear(list.unsafePointer, rate: rate, end: from + Double(done) * step)
                }
            }
            new.setCancelHandler { data.deallocate(); free(list.unsafeMutablePointer) }
            new.resume()
            timer = new
        }
    }

    func stop() {
        lock.withLock { (runs, ended) = (false, ended + 1) }
        queue.async { [self] in timer?.cancel(); timer = nil }
    }

    /// A drum at 120 beats per minute, and around it a bass, a voice and a high hat.
    private static func wave(_ t: Double, alone: Bool, _ seed: inout UInt64) -> Float {
        func tone(_ turns: Double) -> Double { sin(2 * .pi * turns) }
        let beat = t.truncatingRemainder(dividingBy: 0.5)
        let kick = tone(50 * beat + 1.8 * (1 - exp(-beat / 0.03))) * exp(-beat / 0.1) * 0.8
        if alone { return Float(kick) }
        seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
        let noise = Double(seed % 20001) / 10000 - 1, hat = noise * exp(-t.truncatingRemainder(dividingBy: 0.25) / 0.03) * 0.15
        let root = [220, 174.6, 261.6, 196][Int(t) % 4]
        var voice = 0.0
        for part in 1...6 { voice += tone(root * 1.5 * Double(part) * t) / Double(part) }
        voice *= (0.5 + 0.5 * tone(3.1 * t)) * 0.12
        return Float(tanh((kick + hat + tone(root / 4 * t) * 0.3 + voice) * 1.2) * 0.8)
    }
}

/// Part 22 of the self test: the bars beside the music follow the sound. What plays is made up, and nothing is listened to.
extension SelfTest {
    private typealias Bars = Visualizer.BarsView

    /// The bars that are in the window now. While one page makes way for another there are two.
    private var shownBars: [Bars] {
        func all(_ view: NSView) -> [Bars] { (view as? Bars).map { [$0] } ?? view.subviews.flatMap(all) }
        return controller.panel.contentView.map(all) ?? []
    }

    /// Waits for something that may take longer on a busy Mac, and tells how long it took.
    @discardableResult
    private func comes(_ what: String, within seconds: Double, _ happened: () -> Bool) async -> Double {
        let start = SoundMeter.now
        while !happened(), SoundMeter.now - start < seconds { await wait(0.01) }
        let took = SoundMeter.now - start
        check(happened(), what + " (\(Int(took * 1000)) ms)")
        return took
    }

    /// Every frame of these bars for a while: the moment, and the heights.
    private func frames(_ seconds: Double, of view: Bars?) async -> [(time: Double, heights: [CGFloat])] {
        var all: [(Double, [CGFloat])] = []
        view?.onFrame = { all.append(($0, $1)) }
        await wait(seconds)
        view?.onFrame = { _, _ in }
        return all
    }

    func followsSound() async {
        let sound = model.liveSound, pretend = PretendSound()
        var opened: [URL] = [], plays = true, latency = 0.0166
        sound.isPossible = { true }
        sound.makeSource = { pretend }
        // As late with its answer as macOS itself.
        sound.find = { _, _, tell in
            let found = LiveSound.Found(objects: plays ? [1] : [], route: SoundRoute(device: 1, rate: 48_000, latency: latency))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.012) { MainActor.assumeIsolated { tell(found) } }
        }
        sound.savesPower = { false }
        sound.openLink = { opened.append($0) }
        // What the speakers of a MacBook say of themselves is 17 ms. Below the screen a window never counts as visible, and no frames come by.
        sound.sees = { $0.isVisible }
        let makeLink = Bars.makeLink
        Bars.makeLink = { view, target, selector in NSScreen.main?.displayLink(target: target, selector: selector) ?? makeLink(view, target, selector) }
        defer {
            model.setFollowsSound(false)
            UserDefaults.standard.removeObject(forKey: "followsSound")
            Bars.makeLink = makeLink
        }
        model.alert.map { model.dismiss($0.id) }
        model.setFollowsSound(false)
        away()

        // Off: as it always was.
        playMusic()
        await wait(1)
        check(shownBars.count == 1 && shownBars.first?.mode == .dance, "off: the bars dance")
        check(pretend.starts == 0, "off: nothing listens")
        let item = controller.menu().items.first { $0.title == tr("Bars Follow the Sound", "Balkjes volgen het geluid") }
        check(item?.state == .off, "there is an item for it in the menu")

        // On.
        pretend.plays = .kick
        if let item, let action = item.action { NSApp.sendAction(action, to: item.target, from: item) }
        check(model.preferences.followsSound, "which turns it on")
        await comes("on: they follow the sound", within: 3) { shownBars.first?.mode == .live }
        await wait(1)
        await beats(pretend, "closed")
        await strip("closed-kick")
        pretend.plays = .song
        await wait(2)
        await strip("closed-song")
        await everyFrame("closed", shownBars.first)

        // The open player and the card of a new song.
        model.expand(.activity(IslandModel.musicID))
        await wait(1)
        check(shownBars.count == 1 && shownBars.first?.mode == .live && pretend.starts == 1, "the open player goes on with the same sound")
        await everyFrame("open", shownBars.first)
        await strip("open-song")
        await look("sound-open")
        pretend.plays = .kick
        await wait(1)
        await beats(pretend, "open")
        pretend.plays = .song
        model.collapse()
        await wait(1)

        // Late headphones.
        latency = 0.25
        pretend.plays = .kick
        await wait(1.5)
        check(pretend.starts == 1, "another delay is no reason to start again")
        await beats(pretend, "headphones", late: latency)
        latency = 0.0166

        // Pause, play, silence.
        model.music.playPause()
        await wait(0.4)
        check(shownBars.first?.mode == .rest, "paused: a row of dots")
        await snap("paused", settle: 0.3)
        await comes("paused: nobody listens any more", within: 1) { !pretend.isRunning && !sound.isListening }
        var modes: [Bars.Mode?] = []
        model.music.playPause()
        for _ in 0..<40 { await wait(0.01); modes.append(shownBars.first?.mode) }
        check(modes.last == .live && !modes.contains(.dance), "plays again: at once with the sound, without a dance first")
        pretend.plays = .silence
        await wait(1)
        check(shownBars.first?.mode == .live && heights().allSatisfy { $0 < 2.4 }, "silence in a song: dots")
        await wait(Hearing.patience + 2)
        check(shownBars.first?.mode == .live && !sound.isRefused, "a long silence is not a refusal")
        pretend.plays = .song

        // The player plays somewhere else, and comes back.
        plays = false
        await comes("no sound from this Mac: they dance", within: 3) { shownBars.first?.mode == .dance }
        await comes("and nobody listens", within: 1.5) { !pretend.isRunning }
        plays = true
        await comes("sound again: they follow it", within: 3) { shownBars.first?.mode == .live }

        // Out of sight.
        model.hide(IslandModel.musicID)
        await comes("swiped away: nobody listens", within: 1) { !pretend.isRunning }
        model.restoreHidden()
        await comes("back in sight: they follow it", within: 2) { shownBars.first?.mode == .live }
        await comes("and hear it", within: 1) { pretend.isRunning }
        let stops = pretend.stops
        model.screenLocked()
        check(!pretend.isRunning && pretend.stops == stops + 1, "the lock screen: it stops at once")
        model.sessionReturned()
        sound.isAway = false
        await comes("unlocked: they follow it again", within: 2) { shownBars.first?.mode == .live }
        sound.slept(true)
        check(!pretend.isRunning, "asleep: it stops at once")
        sound.slept(false)
        await comes("awake: they follow it again", within: 3) { shownBars.first?.mode == .live }
        controller.panel.orderOut(nil)
        sound.look()
        await comes("the island is away for a film: nobody listens", within: 1) { !pretend.isRunning }
        controller.panel.orderFrontRegardless()
        sound.look()
        await comes("and back", within: 2) { shownBars.first?.mode == .live }

        await effort(pretend)

        // From the sound to the dance: no jump there either.
        await turnedOff()
        await refused(pretend) { opened }
        model.music.stop()
    }

    /// For part 10: the player, for whoever wants the bars to follow the sound while macOS does not allow it.
    func soundHint() async {
        model.setFollowsSound(true)
        model.liveSound.pretendRefused()
        playMusic()
        model.expand(.activity(IslandModel.musicID))
        await look("music-hint")
        check(model.liveSound.isRefused, "the player says that Eiland may not hear the sound")
        model.collapse()
        model.setFollowsSound(false)
        model.liveSound.forget()
        UserDefaults.standard.removeObject(forKey: "followsSound")
        model.music.stop()
    }

    private func heights() -> [CGFloat] { shownBars.first?.layer?.sublayers?.map { ($0.presentation() ?? $0).bounds.height } ?? [] }

    /// How soon a beat of the drum shows in the tallest bar.
    private func beats(_ pretend: PretendSound, _ name: String, late: Double = 0.0166) async {
        guard let view = shownBars.first else { return check(false, "bars: \(name)") }
        let all = await frames(4.2, of: view), first = all.first?.time ?? 0, last = all.last?.time ?? 0
        let drum = pretend.drum.map { $0 + late }.filter { $0 > first + 0.1 && $0 < last - 0.35 }
        var delays: [Double] = [], tops = 0
        for beat in drum {
            // With headphones the bar can be a hair early, because it knows what is coming.
            guard let before = all.last(where: { $0.time <= beat - 0.04 })?.heights[2] else { continue }
            let from: Double = beat - 0.04, over = before + view.size.height * 0.12
            if let seen = all.first(where: { $0.time > from && $0.heights[2] > over }) { delays.append(seen.time - beat) }
            if all.contains(where: { $0.time > beat && $0.time < beat + 0.2 && $0.heights[2] > view.size.height * 0.6 }) { tops += 1 }
        }
        let worst = Int((delays.max() ?? 9) * 1000), usual = Int((delays.sorted().dropFirst(delays.count / 2).first ?? 9) * 1000)
        check(drum.count >= 6 && delays.count == drum.count && tops == drum.count, "\(name): the bar rises on every beat, \(tops) of \(drum.count)")
        // One frame of a busy Mac may come late, so what counts is how it usually goes.
        check(usual <= 50 && usual >= -20, "\(name): a beat shows \(usual) ms after you hear it, at most \(worst) ms")
    }

    /// Heights that belong to the sound, and never jump. Then the same from pictures of the window.
    private func everyFrame(_ name: String, _ view: Bars?) async {
        guard let view else { return check(false, "bars: \(name)") }
        let all = await frames(3, of: view), full = view.size.height
        var jump: CGFloat = 0, wrong: CGFloat = 0
        for (a, b) in zip(all, all.dropFirst()) where b.time - a.time < 0.025 {
            for i in a.heights.indices { jump = max(jump, abs(a.heights[i] - b.heights[i])) }
        }
        let gaps = zip(all, all.dropFirst()).map { $1.time - $0.time }.sorted(), usual = (gaps.isEmpty ? 0 : gaps[gaps.count / 2]) * 1000
        for (time, heights) in all.suffix(60) {
            // While the frame was made the newest level was a little older than the frame itself.
            let near = stride(from: 0.0, to: 0.04, by: 0.004).compactMap { model.liveSound.levels(at: time - $0) }
            for i in heights.indices {
                let dot = view.layer?.sublayers?[i].bounds.width ?? 0
                let most = full * Bands.peaks[i] - dot, band = Bands.order[i]
                let right: [CGFloat] = near.map { dot + most * CGFloat($0[band]) }
                wrong = max(wrong, (right.min() ?? 0) - heights[i], heights[i] - (right.max() ?? 0))
            }
        }
        check(all.count > 90, "\(name): \(all.count) frames in 3 seconds, usually \(Int(usual.rounded())) ms apart")
        check(wrong < 0.5, "\(name): the heights are those of the sound (\(String(format: "%.1f", wrong)) points off at most)")
        check(jump > 0.5 && jump < full * 0.55, "\(name): no bar jumps, at most \(String(format: "%.1f", jump)) of \(Int(full)) points in a frame")
        let moved = (0..<Bands.count).map { i -> CGFloat in
            let heights = all.map { $0.heights[i] }
            return (heights.max() ?? 0) - (heights.min() ?? 0)
        }
        check(moved.allSatisfy { $0 > full * 0.12 }, "\(name): every bar has something to do")
    }

    /// Where the bars are in the window. Points: x from the middle of the notch, y down from the top edge.
    private func area(of view: Bars) -> CGRect {
        guard let window = view.window else { return .zero }
        let place = view.convert(view.bounds, to: nil)
        return CGRect(x: place.minX - window.frame.width / 2, y: window.frame.height - place.maxY, width: place.width, height: place.height)
    }

    /// A row of pictures, to look at, and a check that what is drawn is what the bars say.
    private func strip(_ name: String) async {
        guard let view = shownBars.first else { return check(false, "bars: \(name)") }
        let place = area(of: view).insetBy(dx: -10, dy: -5), scale: CGFloat = 6, columns = 12, rows = 2
        let cell = CGSize(width: place.width * scale + 12, height: place.height * scale + 12)
        guard let sheet = CGContext(data: nil, width: Int(cell.width) * columns, height: Int(cell.height) * rows, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        sheet.setFillColor(NSColor(white: 0.25, alpha: 1).cgColor)
        sheet.fill(CGRect(x: 0, y: 0, width: sheet.width, height: sheet.height))
        sheet.interpolationQuality = .none
        var worst: CGFloat = 0
        for i in 0..<columns * rows {
            await wait(0.03)
            let before = heights()
            guard let shot = shot() else { continue }
            let after = heights(), k = CGFloat(shot.image.width) / controller.panel.frame.width
            for (bar, layer) in (view.layer?.sublayers ?? []).enumerated() where before.count == after.count {
                // Through the middle of the bar, as many pixels as it is tall.
                var lit = 0.0, brightest = 0.0
                let x = area(of: view).minX + layer.position.x
                shot.scan(CGRect(x: x - 0.25, y: place.minY, width: 0.5, height: place.height)) { r, g, b, _ in brightest = max(brightest, r, g, b) }
                shot.scan(CGRect(x: x - 0.25, y: place.minY, width: 0.5, height: place.height)) { r, g, b, _ in lit += max(r, g, b) / max(brightest, 0.01) }
                let tall = CGFloat(lit) / k / max(1, (0.5 * k).rounded())
                worst = max(worst, min(before[bar], after[bar]) - tall, tall - max(before[bar], after[bar]))
            }
            let crop = CGRect(x: (place.minX + controller.panel.frame.width / 2) * k, y: place.minY * k, width: place.width * k, height: place.height * k)
            guard let part = shot.image.cropping(to: crop) else { continue }
            sheet.draw(part, in: CGRect(x: CGFloat(i % columns) * cell.width + 6, y: CGFloat(rows - 1 - i / columns) * cell.height + 6, width: place.width * scale, height: place.height * scale))
        }
        save(sheet.makeImage(), "22-" + name)
        // The picture shows the frame before or after, so a little less or more than either.
        check(worst < view.size.height * 0.45, "\(name): the window shows the same heights (\(String(format: "%.1f", worst)) points off at most)")
    }

    /// Turned off while it plays.
    private func turnedOff() async {
        guard let view = shownBars.first else { return check(false, "bars before turning it off") }
        var last = heights(), jump: CGFloat = 0
        model.setFollowsSound(false)
        let start = SoundMeter.now
        while SoundMeter.now - start < 0.7 {
            await wait(0.006)
            let now = heights()
            for (a, b) in zip(last, now) { jump = max(jump, abs(a - b)) }
            last = now
        }
        check(view.mode == .dance && !model.liveSound.isListening, "turned off: they dance, and nobody listens")
        check(jump < view.size.height * 0.45, "turned off: from the one to the other without a jump (\(String(format: "%.1f", jump)) points)")
        model.setFollowsSound(true)
        await wait(0.6)
    }

    // MARK: Not allowed

    private func refused(_ pretend: PretendSound, _ opened: () -> [URL]) async {
        let sound = model.liveSound, starts = pretend.starts
        sound.forget()
        pretend.plays = .silence
        model.expand(.activity(IslandModel.musicID))
        await wait(0.8)
        let low = model.geometry.height
        await comes("refused: silence while the player plays says so", within: 14) { sound.isRefused }
        check(pretend.starts == starts + 2, "refused: tried twice")
        await wait(1)
        check(shownBars.first?.mode == .dance && !pretend.isRunning, "refused: the bars dance as always, and nobody listens")
        check(model.geometry.height == low + 24, "refused: there is room for a line about it")
        await look("sound-refused")
        await press(0, top + 178)
        check(opened().last?.absoluteString.contains("Privacy_") == true, "a click on it opens System Settings: \(opened().last?.absoluteString ?? "nothing")")
        pretend.plays = .song
        await comes("allowed there: they follow the sound by themselves", within: 6) { shownBars.first?.mode == .live }
        await wait(0.8)
        check(!sound.isRefused && model.geometry.height == low, "and the line is gone")
        model.collapse()
        away()
        await wait(0.6)
    }

    // MARK: What it costs

    private struct Effort { var time = 0.0, cycles = 0.0, energy = 0.0 }

    /// All that this app has done until now. A Mac with little to do slows down, and then the same work takes more time,
    /// so the number of cycles says more than the time does.
    private func spent() -> Effort {
        var info = rusage_info_v6(), usage = rusage()
        _ = withUnsafeMutablePointer(to: &info) { info in
            info.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V6, $0) }
        }
        getrusage(RUSAGE_SELF, &usage)
        let seconds = usage.ru_utime.tv_sec + usage.ru_stime.tv_sec, rest = usage.ru_utime.tv_usec + usage.ru_stime.tv_usec
        return Effort(time: Double(seconds) + Double(rest) / 1e6, cycles: Double(info.ri_cycles), energy: Double(info.ri_energy_nj))
    }

    private func effort(_ pretend: PretendSound) async {
        /// Second by second, and then the middle one: something else that happens to come by does not count.
        func measure(_ name: String) async {
            await wait(0.6)
            var all: [Effort] = []
            for _ in 0..<5 {
                let start = spent(), from = SoundMeter.now
                await wait(1)
                let end = spent(), seconds = SoundMeter.now - from
                all.append(Effort(time: (end.time - start.time) / seconds, cycles: (end.cycles - start.cycles) / seconds, energy: (end.energy - start.energy) / seconds))
            }
            func middle(_ part: KeyPath<Effort, Double>) -> Double { all.map { $0[keyPath: part] }.sorted()[2] }
            print(String(format: "  %@: %.2f%% of a core, %.1f million cycles and %.2f mW", name, middle(\.time) * 100, middle(\.cycles) / 1e6, middle(\.energy) / 1e6))
        }
        await measure("with the sound")
        model.liveSound.savesPower = { true }
        shownBars.forEach { $0.soundChanged() }
        await measure("in Low Power Mode")
        let few = await frames(2, of: shownBars.first).count
        model.liveSound.savesPower = { false }
        model.setFollowsSound(false)
        await measure("dancing")
        let own = SoundMeter()
        pretend.start([1], into: own)
        await measure("dancing, while the sound is measured for nobody")
        pretend.stop()
        model.setFollowsSound(true)
        await wait(1)
        check((25..<90).contains(few), "Low Power Mode: \(few) frames in 2 seconds")
    }
}
#endif
