#if DEBUG
import AppKit
import EilandCore
import QuartzCore

/// Takes a picture of a part of our own window at every frame of the screen. On a thread of its own, so that looking does
/// not slow down what it looks at.
final class FrameCamera: NSObject, @unchecked Sendable {
    /// One that took too long may show a later moment than the one it is for.
    struct Shot { var time: Double, image: CGImage, isInTime = true }
    private let take: () -> CGImage?
    private let lock = NSLock()
    private var shots: [Shot] = []
    private var link: CADisplayLink?
    private var isDone = false

    /// - Parameter area: in points from the top left corner of the window.
    @MainActor init(_ panel: NSWindow, area: CGRect) {
        typealias Take = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        let function = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage").map { unsafeBitCast($0, to: Take.self) }
        let number = UInt32(panel.windowNumber), width = panel.frame.width
        take = {
            // Of a window out of sight macOS only gives all of it. Kept is only this part, or the memory would be full in seconds.
            guard let all = function?(.null, CGWindowListOption.optionIncludingWindow.rawValue, number, CGWindowImageOption.boundsIgnoreFraming.rawValue)?.takeRetainedValue() else { return nil }
            let scale = CGFloat(all.width) / width
            guard let part = all.cropping(to: area.applying(.init(scaleX: scale, y: scale))),
                  let context = CGContext(data: nil, width: part.width, height: part.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.draw(part, in: CGRect(x: 0, y: 0, width: part.width, height: part.height))
            return context.makeImage()
        }
        super.init()
        link = (panel.screen ?? NSScreen.main)?.displayLink(target: self, selector: #selector(tick))
        let thread = Thread { [self] in
            link?.add(to: .current, forMode: .common)
            while !isDone { RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05)) }
            link?.invalidate()
        }
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard let image = take() else { return }
        let shot = Shot(time: link.timestamp, image: image, isInTime: CACurrentMediaTime() < link.targetTimestamp + 0.0015)
        lock.withLock { shots.append(shot) }
    }

    func stop() -> [Shot] {
        isDone = true
        return lock.withLock { shots }
    }
}

/// What the bar for volume and brightness did, frame by frame. In points, from where the bar begins.
struct BarFilm {
    struct Frame {
        var time: Double
        /// How far the white reaches. Nil while the bar is not really there.
        var front: Double?
        /// Both ends of the bar itself.
        var start = 0.0, end = 0.0
        /// How much of the picture beside it shows.
        var icon = 0.0
        /// How many pixels of everything else changed since the frame before.
        var others = 0
    }
    var name: String
    var frames: [Frame] = []
    var shots: [FrameCamera.Shot]
    /// When the keys went down.
    var presses: [Double]
    /// How many pictures do not count, because the camera was too slow for them.
    var skipped = 0
    /// The first picture shows the bar of before.
    var began: Double { presses.first ?? 0 }

    static let size = CGSize(width: 300, height: 76)
    /// How bright the bar is, where it is not white.
    static let track = 71.0, off = 154.0
    /// The bar runs from 62 points after the left edge to 28 before the right one.
    static let left = 16 + 62.0, right = 16 + 268 - 28.0

    /// - Parameter middle: of the bar, in points from the top.
    init(_ name: String, _ shots: [FrameCamera.Shot], middle: CGFloat, presses: [Double]) {
        let all = shots.count, shots = shots.filter(\.isInTime)
        (self.name, self.shots, self.presses, skipped) = (name, shots, presses, all - shots.count)
        var before: [UInt8] = []
        for shot in shots {
            let width = shot.image.width, height = shot.image.height, scale = Double(width) / Double(Self.size.width)
            var pixels = [UInt8](repeating: 0, count: width * height)
            CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                      bitmapInfo: CGImageAlphaInfo.none.rawValue)?.draw(shot.image, in: CGRect(x: 0, y: 0, width: width, height: height))
            let row = Int(Double(middle) * scale) * width, area = Int((Self.left - 8) * scale)..<Int((Self.right + 10) * scale)
            var frame = Frame(time: shot.time - (presses.first ?? 0))
            let line = area.map { Double(pixels[row + $0]) }, white = line.max() ?? 0
            // White, or grey while the sound is off. Anything else is a bar that comes in or goes out.
            let dark = line.contains { abs($0 - Self.track) < 4 }, full = abs(white - 255) < 4 || abs(white - Self.off) < 4
            if full || abs(white - Self.track) < 4, let first = line.firstIndex(where: { $0 > 20 }), let last = line.lastIndex(where: { $0 > 20 }), last - first > 200 {
                let left: Double = Double(first) + 1 - min(1, line[first] / line[first + 1])
                let right: Double = Double(last) + min(1, line[last] / line[last - 1])
                (frame.start, frame.end) = (left / scale - 8, right / scale - 8)
                var covered: Double = Double(first) + 1
                for value in line[(first + 1)..<last] { covered += max(0, value - Self.track) / (white - Self.track) }
                frame.front = !full ? frame.start : dark ? covered / scale - 8 : frame.end
            }
            let center = Double(middle), across: Range<Int> = Int(30 * scale)..<Int(70 * scale)
            let down: Range<Int> = Int((center - 12) * scale)..<Int((center + 12) * scale)
            let icon = (x: across, y: down)
            var sum = 0.0
            for y in icon.y { for x in icon.x { sum += Double(pixels[y * width + x]) } }
            frame.icon = sum / 255 / scale / scale
            if before.count == pixels.count {
                let bar = Int((Double(middle) - 7) * scale)..<Int((Double(middle) + 7) * scale)
                for y in 0..<height {
                    if icon.y.contains(y) || bar.contains(y) { continue }
                    for x in 0..<width where abs(Int(pixels[y * width + x]) - Int(before[y * width + x])) > 6 { frame.others += 1 }
                }
            }
            before = pixels
            frames.append(frame)
        }
    }

    /// The frames that show the same as the one before, halfway a movement: the Mac was too late with its picture.
    private var missed: Set<Int> {
        // In small steps, as in the rest of this file: the compiler of an older Xcode gives up on long sums.
        let front: [Double] = frames.map { $0.front ?? -1 }
        var missed: Set<Int> = []
        for i in front.indices where i >= 2 && i + 1 < front.count {
            let before: Double = abs(front[i - 1] - front[i - 2]), after: Double = abs(front[i + 1] - front[i])
            if front[i] == front[i - 1], before > 0.2, after > 0.2 { missed.insert(i) }
        }
        return missed
    }
    var late: Int { missed.count }

    /// Points per second, between every two pictures of this stretch. Not exact is one between two pictures with a gap,
    /// where the camera missed some, or whose time is off: that says how fast it went on the whole, and nothing about a
    /// jolt. Does the bar itself freeze, then there are pictures of it that stand still, and those are exact.
    func speeds(_ part: ClosedRange<Double>) -> [(time: Double, speed: Double, isExact: Bool)] {
        // With names of their own: the compiler of an older Xcode does not take `frames = frames.map { frames[$0] }`.
        let late: Set<Int> = missed
        var seen: [Frame] = [], speeds: [(time: Double, speed: Double, isExact: Bool)] = []
        let gaps: [Double] = zip(frames, frames.dropFirst()).map { $1.time - $0.time }.sorted()
        let usual: Double = gaps.isEmpty ? 0 : gaps[gaps.count / 2]
        for i in frames.indices where !late.contains(i) { seen.append(frames[i]) }
        for (a, b) in zip(seen, seen.dropFirst()) {
            guard part.contains(b.time), let from = a.front, let to = b.front, b.time > a.time else { continue }
            let gap: Double = b.time - a.time, isExact = abs(gap - usual) < usual * 0.1
            speeds.append((time: b.time, speed: (to - from) / gap, isExact: isExact))
        }
        return speeds
    }

    /// Where it comes to rest.
    var rest: Double { frames.last?.front ?? -1 }
    /// Whether it rests on one of so many whole steps.
    func isOnAStep(_ steps: Double) -> Bool {
        let step = rest / (Self.right - Self.left) * steps
        return abs(step - step.rounded()) < 0.02 * steps / 16
    }
    /// How far the end gives way at most, above or below zero.
    var give: Double {
        let end: Double = frames.map { $0.end }.max() ?? 0, start: Double = frames.map { $0.start }.min() ?? 0
        return max(end - (Self.right - Self.left), -start)
    }
    /// How often it does so.
    var gives: Int {
        let width: Double = Self.right - Self.left
        let out: [Bool] = frames.map { frame in frame.end - width > 2 || -frame.start > 2 }
        return zip(out, out.dropFirst()).filter { !$0 && $1 }.count
    }

    /// The largest change of speed from one frame to the next.
    func jerk(_ part: ClosedRange<Double>) -> Double {
        let all = speeds(part)
        return zip(all, all.dropFirst()).filter { $0.isExact && $1.isExact }.map { abs($1.speed - $0.speed) }.max() ?? 0
    }
    /// How much of this stretch can be judged frame by frame.
    func exact(_ part: ClosedRange<Double>) -> Double {
        let all = speeds(part)
        return all.isEmpty ? 0 : Double(all.filter { $0.isExact }.count) / Double(all.count)
    }

    /// How often it stands still, between the first and the last movement of this stretch.
    func stops(_ part: ClosedRange<Double>) -> Int {
        let all = speeds(part).map { abs($0.speed) }, moves = all.filter { $0 > 2 }.sorted()
        guard let first = all.firstIndex(where: { $0 > 2 }), let last = all.lastIndex(where: { $0 > 2 }), !moves.isEmpty else { return 0 }
        let slow = moves[moves.count / 2] / 10
        var count = 0, still = 0
        for speed in all[first...last] {
            still = speed < slow ? still + 1 : 0
            if still == 2 { count += 1 }
        }
        return count
    }

    /// From the key to the first change that can be seen.
    var delay: Double? {
        guard let at = frames.lastIndex(where: { $0.time <= 0 && $0.front != nil }), let rest = frames[at].front else { return nil }
        for frame in frames[at...] {
            if let front = frame.front, abs(front - rest) > 0.15 { return frame.time }
        }
        return nil
    }

    var text: String {
        frames.map { frame in
            let front = frame.front.map { String(format: "%.2f", $0) } ?? "-"
            return String(format: "%.1f\t", frame.time * 1000) + front + String(format: "\t%.1f\t%.1f\t%.1f\t%d", frame.start, frame.end, frame.icon, frame.others)
        }.joined(separator: "\n")
    }

    /// The bar over time: every frame is one line of three pixels, from the top down.
    func lines(middle: CGFloat) -> CGImage? {
        guard let first = shots.first?.image else { return nil }
        let scale = CGFloat(first.width) / Self.size.width, high = 3
        guard let context = CGContext(data: nil, width: first.width, height: shots.count * high, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        for (index, shot) in shots.enumerated() {
            guard let line = shot.image.cropping(to: CGRect(x: 0, y: middle * scale, width: CGFloat(first.width), height: 1)) else { continue }
            context.draw(line, in: CGRect(x: 0, y: (shots.count - 1 - index) * high, width: first.width, height: high))
        }
        return context.makeImage()
    }
}

/// Part 24 of the self test: motion that is asked for again before it is over. Every frame counts.
extension SelfTest {
    /// Where the bar is, in points from the top of the window.
    private var barMiddle: CGFloat { model.metrics.floating ? 6 + PanelLayout.levelFloating.height / 2 : (model.metrics.height - 2 + PanelLayout.level.height - 4) / 2 }

    /// Pictures of some moments below each other, so that one look tells how it went.
    func strip(_ name: String, _ all: [FrameCamera.Shot], every step: Int = 3, columns: Int = 4) {
        let shots = all.indices.filter { $0 % step == 0 }.map { all[$0] }
        guard let first = shots.first?.image else { return }
        let rows = (shots.count + columns - 1) / columns, width = first.width + 8, height = first.height + 8
        guard let context = CGContext(data: nil, width: width * columns, height: height * rows, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        context.setFillColor(NSColor(srgbRed: 0.55, green: 0.75, blue: 0.85, alpha: 1).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width * columns, height: height * rows))
        for (index, shot) in shots.enumerated() {
            context.draw(shot.image, in: CGRect(x: index % columns * width + 4, y: (rows - 1 - index / columns) * height + 4, width: first.width, height: first.height))
        }
        save(context.makeImage(), name)
    }

    /// Belongs to part 10: every face of the bar for volume and brightness.
    func levelPictures() async {
        while let alert = model.alert { model.dismiss(alert.id) }
        let audio = model.audio, level = model.backlight.read, write = model.backlight.write
        var volume: Double? = 0.5, muted: Bool? = false
        audio.output = { 4_000_000_001 }
        audio.readVolume = { _ in volume }
        audio.writeVolume = { volume = $1; return true }
        audio.isMuted = { _ in muted }
        audio.writeMute = { muted = $1; return true }
        audio.isWireless = { _ in false }
        audio.outputChanged(announce: false)
        (model.backlight.read, model.backlight.write) = ({ 0.75 }, { _ in true })
        for (name, key, start) in [("volume", LevelKey.volumeUp, 0.5), ("volume-low", .volumeDown, 0.125), ("volume-full", .volumeUp, 1), ("volume-off", .volumeDown, 0.0625), ("volume-silent", .mute, 0.5),
                                   ("brightness", .brightnessUp, 0.5), ("volume-none", .volumeUp, nil)] as [(String, LevelKey, Double?)] {
            (volume, muted) = (start, false)
            model.changeLevel(key, fine: false, shift: false)
            check(model.alert?.isLevel == true, "a key shows its bar: \(name)")
            await look(name)
            while let alert = model.alert { model.dismiss(alert.id) }
            await wait(0.5)
        }
        (model.backlight.read, model.backlight.write) = (level, write)
    }

    func motion() async {
        let audio = model.audio, keyboard = model.levels, screen = model.backlight
        var volume: Double? = 0.2, muted: Bool? = false, light = 0.5, writes = 0
        audio.output = { 4_000_000_001 }
        audio.readVolume = { _ in volume }
        audio.writeVolume = { volume = $1; writes += 1; return true }
        audio.isMuted = { _ in muted }
        audio.writeMute = { muted = $1; return true }
        audio.isWireless = { _ in false }
        audio.outputChanged(announce: false)
        screen.read = { light }
        screen.write = { light = $0; writes += 1; return true }
        let delay = NSEvent.keyRepeatDelay
        var presses: [Double] = []
        func down(_ key: LevelKey, _ modifier: Int = 0) { presses.append(CACurrentMediaTime()); keyboard.pressed(key.rawValue * 8 + modifier, down: true) }
        func up(_ key: LevelKey, _ modifier: Int = 0) { keyboard.pressed(key.rawValue * 8 + modifier, down: false) }
        func tap(_ key: LevelKey, _ modifier: Int = 0, times: Int = 1, every pause: Double = 0.11) async {
            for _ in 0..<times { down(key, modifier); await wait(0.05); up(key, modifier); await wait(pause - 0.05) }
        }
        let area = CGRect(x: (controller.panel.frame.width - BarFilm.size.width) / 2, y: 0, width: BarFilm.size.width, height: BarFilm.size.height)
        /// - Parameter shown: whether the bar is there already, at this level.
        func film(_ name: String, from level: Double, shown: Bool = true, _ action: () async -> Void) async -> BarFilm {
            (volume, muted) = (level, false)
            if shown {
                // Opened by a step down and up again.
                await tap(level > 0.5 ? .volumeDown : .volumeUp)
                await tap(level > 0.5 ? .volumeUp : .volumeDown)
                await wait(0.75)
            }
            presses = []
            writes = 0
            let camera = FrameCamera(controller.panel, area: area)
            await wait(0.12)
            await action()
            await wait(0.5)
            let film = BarFilm(name, camera.stop(), middle: barMiddle, presses: presses)
            save(film.lines(middle: barMiddle), "24-lines-" + name)
            try? film.text.write(to: folder.appendingPathComponent("24-" + name + ".txt"), atomically: true, encoding: .utf8)
            return film
        }
        func say(_ film: BarFilm, _ part: ClosedRange<Double>) {
            print(String(format: "        %@: %d frames and %d skipped, moves after %.0f ms, most change of speed %.0f pt/s, %d stops, %d late, %d writes",
                         film.name, film.frames.count, film.skipped, (film.delay ?? -1) * 1000, film.jerk(part), film.stops(part), film.late, writes))
        }
        model.alert.map { model.dismiss($0.id) }
        away()

        let start = delay * 0.6 + 0.2, step = (BarFilm.right - BarFilm.left) / 16
        /// One liquid motion, and nothing else that moves.
        func liquid(_ film: BarFilm, _ part: ClosedRange<Double>, most: Double = 75) {
            let jerk = film.jerk(part), others = film.frames.map(\.others).max() ?? 0
            check(jerk < most, String(format: "no jolts, %@: at most %.0f pt/s from one frame to the next", film.name, jerk))
            check(film.late < 6, "hardly any frame comes late: \(film.late)")
            check(film.exact(part) > 0.5, String(format: "and the camera saw enough of it to tell: %.0f%%", film.exact(part) * 100))
            check(others == 0, "and nothing else moves: \(film.name)" + (others > 0 ? " (\(others) pixels)" : ""))
        }
        func even(_ film: BarFilm, until end: Double) {
            let speeds = film.speeds(start...end).filter { $0.isExact }.map { abs($0.speed) }.sorted(), usual = speeds.isEmpty ? 0 : speeds[speeds.count / 2]
            let wanted = keyboard.speed * (BarFilm.right - BarFilm.left)
            check(film.stops(start...end) == 0 && abs(usual - wanted) < wanted / 20 && (speeds.first ?? 0) > usual * 0.8 && (speeds.last ?? 0) < usual * 1.2,
                  String(format: "a held key goes on evenly, %@: %.0f...%.0f pt/s", film.name, speeds.first ?? 0, speeds.last ?? 0))
        }
        /// How much the picture beside the bar changes at most in a sixtieth of a second, and how much light it has. On a
        /// busy Mac the camera misses frames, and what happened in between is no jump.
        func picture(_ film: BarFilm) -> (step: Double, light: Double) {
            let steps = zip(film.frames, film.frames.dropFirst()).map { abs($1.icon - $0.icon) / max(1, ($1.time - $0.time) * 60) }
            return (steps.max() ?? 0, film.frames.map(\.icon).max() ?? 0)
        }
        func rests(_ film: BarFilm, at place: Double) { check(abs(film.rest - place) < 0.3, String(format: "%@ ends where it should: %.1f", film.name, film.rest)) }

        var one = await film("single", from: 0.5) { await tap(.volumeUp) }
        say(one, 0...0.5)
        liquid(one, 0...0.5)
        rests(one, at: 9 * step)
        check((one.delay ?? 1) < 0.04 && writes == 1 && volume == 0.5625, "one press is one step, and starts at once")
        one = await film("five", from: 0.3125) { await tap(.volumeUp, times: 5) }
        say(one, 0...1)
        liquid(one, 0...1)
        rests(one, at: 10 * step)
        one = await film("held-up", from: 0.1875) { down(.volumeUp); await wait(delay + 1.35); up(.volumeUp) }
        say(one, 0...delay + 1.6)
        say(one, start...delay + 0.6)
        liquid(one, 0...delay + 1.6)
        even(one, until: delay + 0.6)
        rests(one, at: 16 * step)
        check(volume == 1 && writes < 75, "all the way, in \(writes) steps")
        check(picture(one).step < 8, String(format: "the waves beside it fade in one after another: at most %.1f of %.0f from one frame to the next", picture(one).step, picture(one).light))
        one = await film("held-down", from: 0.875) { down(.volumeDown); await wait(delay + 1.4); up(.volumeDown) }
        say(one, start...delay + 0.6)
        liquid(one, 0...delay + 1.6)
        even(one, until: delay + 0.6)
        rests(one, at: 0)
        one = await film("held-part", from: 0.25) { down(.volumeUp); await wait(delay + 0.37); up(.volumeUp) }
        say(one, 0...delay + 1)
        liquid(one, 0...delay + 1)
        let landed: Double = one.rest / step, heard: Double = volume.map { Double($0) * 16 } ?? -9
        check(one.isOnAStep(16) && abs(heard - landed) < 0.05, String(format: "it lands softly on a whole step: %.2f", one.rest / step))
        one = await film("turns", from: 0.5) { for _ in 0..<3 { await tap(.volumeUp, every: 0.09); await tap(.volumeDown, every: 0.09) } }
        say(one, 0...1)
        liquid(one, 0...1, most: 110)
        rests(one, at: 8 * step)
        one = await film("fine", from: 0.5) { await tap(.volumeUp, 5, times: 5); down(.volumeUp, 5); await wait(delay + 0.8); up(.volumeUp, 5) }
        say(one, 0...2.5)
        liquid(one, 0...2.5)
        check(one.isOnAStep(64), String(format: "with Option and Shift on a quarter of a step: %.2f", one.rest / step * 4))
        one = await film("mute", from: 0.625) { await tap(.mute); await wait(0.35); await tap(.mute); await wait(0.35) }
        strip("24-mute", one.shots.filter { $0.time - one.began > -0.02 && $0.time - one.began < 0.95 }, every: 4)
        check((one.frames.map(\.others).max() ?? 0) == 0 && one.frames.allSatisfy { $0.front.map { abs($0 - 10 * step) < 0.3 } ?? true }, "the bar stays where it is without sound")
        one = await film("mute-fast", from: 0.625) { await tap(.mute, times: 6, every: 0.12) }
        strip("24-mute-fast", one.shots.filter { $0.time - one.began > -0.02 && $0.time - one.began < 1 }, every: 4)
        check(picture(one).step < picture(one).light * 0.55, String(format: "the picture beside it turns without jumping: at most %.0f of %.0f", picture(one).step, picture(one).light))
        light = 0.25
        one = await film("to-brightness", from: 0.75) { await tap(.brightnessUp); await wait(0.4); down(.brightnessUp); await wait(delay + 0.5); up(.brightnessUp) }
        say(one, 0...2)
        liquid(one, 0...2, most: 260)
        strip("24-to-brightness", one.shots.filter { $0.time - one.began > -0.02 && $0.time - one.began < 0.6 })
        check(one.isOnAStep(16) && volume == 0.75, "from volume to brightness in one go, and the volume stays")
        for (name, level, key) in [("at-the-top", 1.0, LevelKey.volumeUp), ("at-the-bottom", 0, .volumeDown)] {
            one = await film(name, from: level) { await tap(key, times: 3, every: 0.3) }
            say(one, 0...1)
            strip("24-" + name, one.shots.filter { $0.time - one.began > -0.02 && $0.time - one.began < 0.3 }, every: 2)
            let last = one.frames.last, start: Double = last?.start ?? 99, end: Double = (last?.end ?? 99) - 16 * step
            check(one.gives == 3 && one.give >= 3 && one.give <= 7 && abs(start) < 0.3 && abs(end) < 0.3,
                  String(format: "%@ it gives way once for every press: %d times, %.1f points", name, one.gives, one.give))
        }
        one = await film("held-at-the-top", from: 1) { down(.volumeUp); await wait(delay + 0.8); up(.volumeUp) }
        check(one.gives == 1 && volume == 1, "and only once for one that is held: \(one.gives)")
        // For whoever asked for less motion.
        let calm = model.levelMotion.isCalm
        model.levelMotion.isCalm = { true }
        one = await film("calm", from: 0.875) { await tap(.volumeUp, times: 4, every: 0.25) }
        say(one, 0...1.2)
        rests(one, at: 16 * step)
        check(one.give < 0.3 && one.speeds(0.13...0.24).allSatisfy { abs($0.speed) < 5 }, String(format: "with less motion it is there in a moment, and nothing gives way: %.1f", one.give))
        model.levelMotion.isCalm = calm
        await wait(1.5)
        check(model.alert == nil, "gone soon after the last key")
        one = await film("while-closing", from: 0.5, shown: false) {
            await tap(.volumeUp)
            while model.alert != nil { await wait(0.004) }
            await wait(0.07)
            await tap(.volumeUp)
        }
        strip("24-while-closing", one.shots.filter { $0.time - one.presses[1] > -0.12 && $0.time - one.presses[1] < 0.42 })
        let again = one.presses[1] - one.began, dark = one.frames.filter { $0.time > again && $0.front == nil }.map { $0.time - again }.max() ?? 0
        check(dark < 0.25, String(format: "a key while it closes brings the bar back within %.0f ms", dark * 1000))
        await wait(1.6)
        model.audio.onConnected("AirPods Pro", "airpods.pro", false)
        await wait(0.8)
        one = await film("over-an-alert", from: 0.5, shown: false) { await tap(.volumeUp); await wait(0.1); await tap(.volumeUp) }
        strip("24-over-an-alert", one.shots.filter { $0.time - one.presses[0] > -0.02 && $0.time - one.presses[0] < 0.5 })
        rests(one, at: 10 * step)
        await wait(1.6)
        while let alert = model.alert { model.dismiss(alert.id) }
        // An open page stays what it is.
        model.expand(.home)
        await wait(0.9)
        one = await film("behind-a-page", from: 0.5, shown: false) { await tap(.volumeUp); down(.volumeUp); await wait(delay + 0.3); up(.volumeUp) }
        check(model.page == .home && model.alert == nil && (one.frames.map(\.others).max() ?? 0) == 0 && (volume ?? 0) > 0.6, "an open page stays as it is, and the sound changes")
        model.collapse()
        await wait(0.6)
    }
}
#endif
