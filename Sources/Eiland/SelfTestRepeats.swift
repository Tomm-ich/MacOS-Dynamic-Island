#if DEBUG
import AppKit
import EilandCore

/// Also part 24 of the self test: everything else that someone can do again before it is over. Filmed at every frame,
/// and measured in the pictures themselves.
@MainActor
struct Reel {
    var name: String
    var shots: [FrameCamera.Shot]
    /// Where the picture begins, in points from the top left corner of the window, and how much of the window it is.
    var area: CGRect
    /// When something was done.
    var actions: [Double]
    private var pictures: [[UInt8]] = []
    private var width = 0
    private var scale: CGFloat = 2

    init(_ name: String, _ shots: [FrameCamera.Shot], area: CGRect, actions: [Double]) {
        (self.name, self.shots, self.area, self.actions) = (name, shots, area, actions)
        guard let first = shots.first?.image else { return }
        (width, scale) = (first.width, CGFloat(first.width) / area.width)
        pictures = shots.map { shot in
            var pixels = [UInt8](repeating: 0, count: shot.image.width * shot.image.height * 4)
            CGContext(data: &pixels, width: shot.image.width, height: shot.image.height, bitsPerComponent: 8, bytesPerRow: shot.image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.draw(shot.image, in: CGRect(x: 0, y: 0, width: shot.image.width, height: shot.image.height))
            return pixels
        }
    }

    var times: [Double] { shots.map { $0.time - (actions.first ?? 0) } }

    /// How far the black reaches from a point inside it, in points. Along a row to the left or the right, or down.
    func reach(from x: CGFloat, _ y: CGFloat, _ dx: Int, _ dy: Int) -> [Double] {
        let column = Int((x - area.minX) * scale), row = Int((y - area.minY) * scale)
        return pictures.map { pixels in
            func alpha(_ step: Int) -> Double {
                let (x, y) = (column + dx * step, row + dy * step)
                guard x >= 0, x < width, y >= 0, (y * width + x) * 4 < pixels.count else { return 0 }
                return Double(pixels[(y * width + x) * 4 + 3])
            }
            var step = 0
            while step < 2000, alpha(step) > 250 { step += 1 }
            // The last pixel is partly black. Behind it comes the shadow.
            let behind = alpha(step + 1)
            return (Double(step) + max(0, min(1, (alpha(step) - behind) / max(1, 255 - behind)))) / Double(scale)
        }
    }

    /// How much light there is in this part, between 0 and 1. In points of the window.
    func light(_ part: CGRect) -> [Double] {
        let columns = Int((part.minX - area.minX) * scale)..<Int((part.maxX - area.minX) * scale), rows = Int((part.minY - area.minY) * scale)..<Int((part.maxY - area.minY) * scale)
        return pictures.map { pixels in
            var sum = 0
            for y in rows { for x in columns { let at = (y * width + x) * 4; sum += Int(pixels[at]) + Int(pixels[at + 1]) + Int(pixels[at + 2]) } }
            return Double(sum) / Double(max(1, rows.count * columns.count * 765))
        }
    }

    /// The largest jump: how far something is from where it would be if it had gone on like it did.
    func jump(_ places: [Double]) -> (size: Double, time: Double) {
        var worst = (0.0, 0.0)
        let times = times
        // On a busy Mac the same picture comes twice. The next one makes up for that.
        let new = places.indices.filter { $0 == 0 || abs(places[$0] - places[$0 - 1]) > 0.0001 }
        for (a, (b, c)) in zip(new, zip(new.dropFirst(), new.dropFirst(2))) where times[c] - times[a] < 0.06 {
            let went = (places[b] - places[a]) / (times[b] - times[a])
            let off = abs(places[c] - places[b] - went * (times[c] - times[b]))
            if off > worst.0 { worst = (off, times[c]) }
        }
        return worst
    }

    func step(_ places: [Double]) -> Double { zip(places, places.dropFirst()).map { abs($1 - $0) }.max() ?? 0 }

    /// For how many pictures it stood still at most, between the first and the last time that something was done.
    func still(_ places: [Double]) -> Int {
        let times = times, end = (actions.last ?? 0) - (actions.first ?? 0)
        var most = 0, now = 0
        for i in places.indices.dropFirst() where times[i] > 0.1 && times[i] < end {
            now = abs(places[i] - places[i - 1]) < 0.0001 ? now + 1 : 0
            most = max(most, now)
        }
        return most
    }

    func table(_ columns: [(String, [Double])]) -> String {
        let times = times
        return (["ms\t" + columns.map(\.0).joined(separator: "\t")] + times.indices.map { row in
            String(format: "%.1f", times[row] * 1000) + columns.map { String(format: "\t%.3f", $0.1[row]) }.joined()
        }).joined(separator: "\n")
    }
}

extension SelfTest {
    private var middle: CGFloat { controller.panel.frame.width / 2 }

    private func reel(_ name: String, width: CGFloat = 440, height: CGFloat = 200, after: Double = 0.7, _ action: (_ mark: () -> Void) async -> Void) async -> Reel {
        let area = CGRect(x: middle - width / 2, y: 0, width: width, height: height), camera = FrameCamera(controller.panel, area: area)
        var actions: [Double] = []
        await wait(0.1)
        await action { actions.append(CACurrentMediaTime()) }
        await wait(after)
        return Reel(name, camera.stop(), area: area, actions: actions)
    }

    /// Smaller pictures with the time under them.
    private func sheet(_ reel: Reel, from start: Double = -0.02, to end: Double, every step: Int, columns: Int = 6, size: CGFloat = 0.5, crop: CGRect? = nil) {
        let times = reel.times, chosen = reel.shots.indices.filter { times[$0] >= start && times[$0] <= end }.enumerated().filter { $0.offset % step == 0 }.map(\.element)
        guard let first = reel.shots.first?.image else { return }
        let scale = CGFloat(first.width) / reel.area.width, cut = (crop ?? reel.area).offsetBy(dx: -reel.area.minX, dy: 0).applying(.init(scaleX: scale, y: scale))
        let width = Int(cut.width * size), height = Int(cut.height * size), rows = (chosen.count + columns - 1) / columns
        guard rows > 0, let context = CGContext(data: nil, width: (width + 6) * columns, height: (height + 22) * rows, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        context.setFillColor(NSColor(srgbRed: 0.55, green: 0.75, blue: 0.85, alpha: 1).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        for (index, shot) in chosen.enumerated() {
            let x = index % columns * (width + 6) + 3, y = (rows - 1 - index / columns) * (height + 22) + 20
            if let part = reel.shots[shot].image.cropping(to: cut) { context.draw(part, in: CGRect(x: x, y: y, width: width, height: height)) }
            ("\(Int(times[shot] * 1000)) ms" as NSString).draw(at: CGPoint(x: x + 4, y: y - 18), withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.black])
        }
        NSGraphicsContext.restoreGraphicsState()
        save(context.makeImage(), "24-" + reel.name)
    }

    private func note(_ reel: Reel, _ columns: [(String, [Double])]) {
        try? reel.table(columns).write(to: folder.appendingPathComponent("24-" + reel.name + ".txt"), atomically: true, encoding: .utf8)
        let words = columns.map { name, places in
            let jump = reel.jump(places)
            return String(format: "%@ %.2f...%.2f, step %.2f, jump %.2f at %.0f ms", name, places.min() ?? 0, places.max() ?? 0, reel.step(places), jump.size, jump.time * 1000)
        }
        print("        \(reel.name): \(reel.shots.count) frames; " + words.joined(separator: "; "))
    }

    private func cover(_ index: Int) -> NSImage {
        let colors: [NSColor] = [.systemRed, .systemBlue, .systemGreen, .systemYellow, .systemPurple, .systemOrange]
        return NSImage(size: CGSize(width: 200, height: 200), flipped: false) { rect in
            colors[index % colors.count].setFill()
            rect.fill()
            return true
        }
    }

    private func song(_ index: Int, playing: Bool = true) {
        let titles = ["Red Lights", "Blue Hour", "Green Fields", "Yellow Cab", "Purple Rainfall", "Orange Sky"]
        model.music.simulate(.init(player: .music, title: titles[index % titles.count], artist: "Artist number \(index + 1)", album: "", duration: 205), playing: playing, position: 56, artwork: cover(index))
    }

    private func headphones(_ name: String) { model.audio.onConnected(name, "airpods.pro", false) }

    /// It moves, and is never somewhere else all at once.
    private func flows(_ reel: Reel, within part: Double = 0.25) {
        let worst = edges(reel).map { name, places in (name, reel.step(places), (places.max() ?? 0) - (places.min() ?? 0)) }
        check(worst.allSatisfy { $0.1 <= $0.2 * part + 0.6 }, "turns around without a jump: \(reel.name), " + worst.map { String(format: "%@ %.1f of %.0f", $0.0, $0.1, $0.2) }.joined(separator: ", "))
    }

    private func edges(_ reel: Reel) -> [(String, [Double])] {
        let y: CGFloat = model.metrics.floating ? 20 : 16
        return [("left", reel.reach(from: middle, y, -1, 0)), ("right", reel.reach(from: middle, y, 1, 0)), ("bottom", reel.reach(from: middle, y, 0, 1))]
    }

    func repeats() async {
        while let alert = model.alert { model.dismiss(alert.id) }
        model.timer.cancel()
        model.music.stop()
        away()
        // Another song would come and tell about itself.
        model.preferences.showsNewSongs = false
        defer { UserDefaults.standard.removeObject(forKey: "newSongs") }
        await wait(0.8)
        let top = top, row = row

        // Open and closed again, faster than it moves.
        var film = await reel("open-close") { mark in
            for _ in 0..<4 { mark(); model.expand(.home); await wait(0.15); mark(); model.collapse(); await wait(0.15) }
        }
        note(film, edges(film))
        flows(film)
        sheet(film, to: 1.6, every: 6)

        // The pointer goes on and off.
        song(0)
        await wait(0.8)
        film = await reel("hover", height: 60) { mark in
            for _ in 0..<5 { mark(); move(0, 14); await wait(0.09); mark(); away(); await wait(0.09) }
        }
        note(film, edges(film))
        flows(film, within: 0.4)
        sheet(film, to: 1, every: 5)

        // The next song, five times.
        model.expand(.activity(IslandModel.musicID))
        await wait(0.9)
        let picture = CGRect(x: middle - 186 + 24 + 8, y: top + 24 + 8, width: 46, height: 46), words = CGRect(x: middle - 186 + 100, y: top + 38, width: 150, height: 44)
        film = await reel("next-song") { mark in for index in 1...5 { mark(); song(index); await wait(0.18) } }
        note(film, [("cover", film.light(picture)), ("words", film.light(words))])
        sheet(film, to: 1.3, every: 4, crop: CGRect(x: middle - 186, y: 0, width: 372, height: 100))
        check(film.step(film.light(picture)) < 0.09, String(format: "one cover fades into the next without a flash: %.3f", film.step(film.light(picture))))
        check((film.light(words).min() ?? 0) > 0.06, "and there is always a title")

        // Play and pause.
        let play = CGRect(x: middle - 24, y: top + 119, width: 48, height: 48)
        film = await reel("play-pause") { mark in for _ in 0..<6 { mark(); model.music.playPause(); await wait(0.13) } }
        note(film, [("button", film.light(play))] + edges(film).suffix(1))
        check(film.step(film.light(play)) < 0.16, String(format: "play and pause turn into each other without a jump: %.3f", film.step(film.light(play))))
        sheet(film, to: 1.3, every: 4, crop: CGRect(x: middle - 80, y: top + 105, width: 160, height: 76))

        // The buttons themselves, with the mouse.
        move(0, top + 143)
        await wait(0.3)
        film = await reel("button") { mark in
            for _ in 0..<4 { mark(); down = true; send(.leftMouseDown); await wait(0.05); send(.leftMouseUp); down = false; await wait(0.08) }
        }
        note(film, [("button", film.light(play))])
        sheet(film, to: 0.9, every: 3, crop: CGRect(x: middle - 80, y: top + 105, width: 160, height: 76))

        // Through the song: take the bar somewhere, let go, and again.
        let bar = top + 24 + 62 + 16 + 7.5, line = CGRect(x: middle - 120, y: bar - 1, width: 240, height: 2)
        film = await reel("seek") { mark in
            for (from, to) in [(-60.0, 60.0), (40, -80), (-70, 90)] {
                move(from, bar); mark(); down = true; send(.leftMouseDown)
                for step in 1...12 { await wait(0.012); move(from + (to - from) * Double(step) / 12, bar); send(.leftMouseDragged) }
                mark(); send(.leftMouseUp); down = false
                await wait(0.12)
            }
        }
        let far = film.light(line).map { $0 * 240 }
        note(film, [("bar", far)])
        check(abs((far.max() ?? 0) - (far.last ?? 0)) < 1.5, String(format: "the bar for the song stays where it was let go: %.1f and %.1f", far.max() ?? 0, far.last ?? 0))
        sheet(film, to: 1.2, every: 4, crop: CGRect(x: middle - 186, y: top + 95, width: 372, height: 30))
        away()
        model.collapse()
        model.music.stop()
        await wait(0.8)

        // More minutes, over and over, and the slider.
        model.timer.start(300)
        model.expand(.home)
        await wait(0.9)
        film = await reel("minutes") { mark in for _ in 0..<5 { mark(); model.pickTime(5); await wait(0.12) } }
        note(film, edges(film))
        flows(film)
        check(model.timer.total == 300 + 5 * 300, "every press adds its minutes: \(model.timer.total)")
        sheet(film, to: 1, every: 5)
        model.collapse()
        await wait(0.6)
        model.expand(.home)
        await wait(0.8)
        let slider = CGRect(x: middle - 158, y: row + 8, width: 316, height: 3)
        film = await reel("slider") { mark in
            move(-120, row + 30); mark(); down = true; send(.leftMouseDown)
            for step in 1...60 { await wait(0.008); move(-120 + 90 * (1 - cos(Double(step) / 6)), row + 30); send(.leftMouseDragged) }
            mark(); model.slide.callOff(); await wait(0.1); send(.leftMouseUp); down = false
        }
        note(film, [("orange", film.light(slider).map { $0 * 316 })] + edges(film).suffix(1))
        sheet(film, to: 1.3, every: 5)
        away()
        model.timer.cancel()
        model.collapse()
        await wait(0.8)

        // A ring and a bar that hear twenty times a second how far it is.
        _ = command(.start, "copy") { $0.title = "Copying"; $0.symbol = "doc.fill"; $0.progress = 0 }
        await wait(0.8)
        let g = model.geometry, ring = CGRect(x: middle + g.maxX - 34, y: g.y + 4, width: 30, height: g.height - 8)
        film = await reel("ring", height: 60) { mark in for step in 1...40 { mark(); _ = command(.update, "copy") { $0.progress = Double(step) / 40 }; await wait(0.05) } }
        note(film, [("ring", film.light(ring).map { $0 * 100 })])
        check(film.still(film.light(ring)) < 5, "a ring that hears twenty times a second how far it is never stops: \(film.still(film.light(ring))) pictures")
        sheet(film, to: 2.2, every: 8, crop: CGRect(x: middle - 160, y: 0, width: 320, height: 46))
        _ = command(.update, "copy") { $0.progress = 0 }
        model.expand(.activity("task:copy"))
        await wait(0.9)
        let progress = CGRect(x: middle - 150, y: row + 48 + 12 + 2, width: 300, height: 2)
        film = await reel("progress") { mark in for step in 1...40 { mark(); _ = command(.update, "copy") { $0.progress = Double(step) / 40 }; await wait(0.05) } }
        note(film, [("bar", film.light(progress).map { $0 * 300 })] + edges(film).suffix(1))
        check(film.still(film.light(progress)) < 5, "nor does the bar: \(film.still(film.light(progress))) pictures")
        sheet(film, to: 2.2, every: 10, crop: CGRect(x: middle - 180, y: 0, width: 360, height: 130))
        model.collapse()
        _ = command(.stop, "copy")
        await wait(0.8)

        // Circles that come and go.
        song(0)
        model.timer.start(272)
        await wait(0.9)
        film = await reel("circles", height: 50) { mark in
            for _ in 0..<4 { mark(); _ = startBuild(); await wait(0.14); mark(); _ = command(.stop, "build"); await wait(0.14) }
        }
        note(film, edges(film).suffix(2))
        sheet(film, to: 1.5, every: 5, columns: 5)
        model.timer.cancel()
        model.music.stop()
        await wait(0.8)

        // Months, one after the other.
        await model.agenda.turnOn()
        model.expand(.calendar)
        await wait(0.9)
        let days = CGRect(x: middle - 204 + 20, y: row + 44, width: 175, height: 130)
        for pause in [0.13, 0.22] {
            film = await reel("months-\(Int(pause * 1000))", height: 230, after: 0.8) { mark in for _ in 0..<6 { mark(); model.agenda.move(by: 1); await wait(pause) } }
            let shown = film.light(days).map { $0 * 100 }, times = film.times
            note(film, [("days", shown)] + edges(film).suffix(1))
            let least = zip(times, shown).filter { $0.0 > 0.4 }.map(\.1).min() ?? 0
            check(least > 3, String(format: "whoever keeps turning the months sees them, every %.2f s: %.1f of %.1f", pause, least, shown.last ?? 0))
            sheet(film, to: 6 * pause + 0.35, every: 5, columns: 6, crop: CGRect(x: middle - 204, y: 0, width: 408, height: 230))
        }
        model.collapse()
        model.agenda.turnOff()
        await wait(0.8)

        // One alert in the place of another: the charger in and out, and the next one in the row.
        let news = CGRect(x: middle - 150, y: row, width: 300, height: 44)
        for pause in [0.13, 0.3] {
            headphones("AirPods Pro")
            headphones("Speaker")
            await wait(0.8)
            film = await reel("alerts-\(Int(pause * 1000))", height: 110) { mark in
                for name in ["Living Room", "Kitchen", "Garden", "Attic"] { headphones(name); mark(); model.alert.map { model.dismiss($0.id) }; await wait(pause) }
            }
            note(film, [("words", film.light(news).map { $0 * 100 })] + edges(film).suffix(1))
            let height = film.reach(from: middle, model.metrics.floating ? 20 : 16, 0, 1)
            check((height.max() ?? 0) - (height.min() ?? 0) < 0.6 && (film.light(news).last ?? 0) > 0.03, "the island stays as it is while one alert takes the place of another")
            sheet(film, to: 4 * pause + 0.4, every: 6)
            while let alert = model.alert { model.dismiss(alert.id) }
            await wait(0.8)
        }
        away()
    }
}
#endif
