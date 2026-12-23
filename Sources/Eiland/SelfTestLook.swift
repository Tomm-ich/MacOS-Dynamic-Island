#if DEBUG
import AppKit
import EilandCore

/// Part 20 of the self test: an island that keeps itself small, and one of Liquid Glass. The window server makes glass
/// from what is behind the window, so for that a window of our own with a picture stands under the island, out of sight
/// like the island itself. Only our own windows are in the pictures, which needs no permission.
extension SelfTest {
    /// What is behind the glass.
    enum Behind { case white, paper, night, photo }

    final class Stage: NSView {
        let behind: Behind
        init(_ behind: Behind, size: CGSize) { self.behind = behind; super.init(frame: CGRect(origin: .zero, size: size)) }
        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func draw(_ dirty: NSRect) {
            guard behind != .photo else {
                NSGradient(colors: [.systemPink, .systemOrange, .systemYellow, .systemTeal, .systemBlue])?.draw(in: bounds, angle: 35)
                for i in 0..<16 {
                    NSColor(white: 1, alpha: 0.8).setFill()
                    NSBezierPath(ovalIn: CGRect(x: 60 + i * 211 % 740, y: i * 97 % 380, width: 54, height: 54)).fill()
                }
                return
            }
            // A window full of words, right up to the top.
            (behind == .night ? NSColor(white: 0.09, alpha: 1) : .white).setFill()
            bounds.fill()
            guard behind != .white else { return }
            let words = String(repeating: "Lorem ipsum dolor sit amet, consectetur adipiscing elit. ", count: 4) as NSString
            for line in 0..<24 {
                words.draw(at: CGPoint(x: -CGFloat(line * 37 % 90), y: CGFloat(line) * 17),
                           withAttributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: behind == .paper ? NSColor.black : NSColor.white])
            }
        }
    }

    func stage(_ behind: Behind) -> NSWindow {
        let frame = controller.panel.frame
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        window.contentView = Stage(behind, size: frame.size)
        window.order(.below, relativeTo: controller.panel.windowNumber)
        window.setFrame(frame, display: true)
        return window
    }

    /// The island on top of the stage, as macOS puts them together.
    func picture(on stage: NSWindow) -> CGImage? {
        typealias Take = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
        guard let take = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImageFromArray") else { return nil }
        var numbers = [controller.panel, stage].map { UnsafeRawPointer(bitPattern: UInt($0.windowNumber)) }
        guard let windows = CFArrayCreate(nil, &numbers, numbers.count, nil) else { return nil }
        return unsafeBitCast(take, to: Take.self)(.null, windows, CGWindowImageOption.boundsIgnoreFraming.rawValue)?.takeRetainedValue()
    }

    // MARK: The menu

    /// Made, but not opened.
    func inTheMenu() {
        func item(_ title: String) -> NSMenuItem? { controller.menu().items.first { $0.title == title } }
        func choose(_ item: NSMenuItem?) { item.map { _ = $0.target?.perform($0.action) } }
        let small = tr("Keep It Small", "Klein houden"), look = tr("Look", "Uiterlijk")
        check(item(small)?.state == .off, "Keep It Small is in the menu, and off")
        choose(item(small))
        check(model.preferences.keepsSmall && item(small)?.state == .on, "choosing it switches it on")
        choose(item(small))
        check(!model.preferences.keepsSmall, "and off again")
        let access = NSWorkspace.shared
        guard model.metrics.floating, Finish.hasGlass, !access.accessibilityDisplayShouldReduceTransparency, !access.accessibilityDisplayShouldIncreaseContrast else {
            return check(item(look) == nil, "no choice of looks where it would stay black")
        }
        let looks = item(look)?.submenu?.items ?? []
        check(looks.map(\.title) == Finish.allCases.map(\.title) && looks.map(\.state) == [.on, .off], "two looks to choose from, and black to begin with")
        choose(looks.last)
        check(model.isGlass && item(look)?.submenu?.items.map(\.state) == [.off, .on], "choosing glass makes it glass")
        choose(looks.first)
        check(!model.isGlass, "and black again")
    }

    /// For part 10, beside the pictures of all pages.
    func smallPictures() async {
        model.alert.map { model.dismiss($0.id) }
        model.collapse()
        model.preferences.keepsSmall = true
        await snap("small-closed-rest")
        playMusic()
        await snap("small-closed-music")
        model.timer.start(272)
        _ = startBuild()
        await snap("small-closed-three")
        model.timer.cancel()
        model.music.stop()
        _ = command(.stop, "build")
        model.preferences.keepsSmall = false
        await wait(0.6)
    }

    // MARK: Glass

    func glass() async {
        guard model.metrics.floating, Finish.hasGlass else {
            model.preferences.finish = .glass
            check(!model.isGlass, "beside a notch the island stays black")
            return model.preferences.finish = .black
        }
        model.alert.map { model.dismiss($0.id) }
        away()
        let stages = [Behind.paper, .night, .photo].map(stage), white = stage(.white)
        defer { (stages + [white]).forEach { $0.orderOut(nil) }; model.preferences.finish = .black }

        /// One picture for every background, side by side.
        func look(_ name: String, settle: Double = 0.9) async {
            await wait(settle)
            var parts: [CGImage] = []
            for stage in stages {
                guard let whole = picture(on: stage) else { return check(false, "a picture of glass: \(name)") }
                let middle = CGFloat(whole.width) / 2
                whole.cropping(to: CGRect(x: middle - 400, y: 0, width: 800, height: model.geometry.isPanel ? 480 : 90)).map { parts.append($0) }
            }
            count += 1
            save(row(parts), "20-\(count)-glass-\(name)")
        }

        model.preferences.finish = .glass
        await look("idle")
        playMusic()
        await look("music")
        model.timer.start(272)
        _ = startBuild()
        await look("three")
        model.expand(.activity(IslandModel.musicID))
        await look("player")
        move(0, 100)
        await look("player-buttons")
        model.expand(.activity(IslandModel.timerID))
        await look("timer")
        model.expand(.activity("task:build"))
        await look("task")
        model.expand(.home)
        await look("home")
        down = true
        model.slide.moved(from: .init(x: 40, y: 26), to: .init(x: 130, y: 26), width: 290, inside: -20...60)
        await look("slider")
        model.slide.end()
        down = false
        away()
        model.collapse()
        check(model.offer([.airDrop, .smaller, .convert(.png)]), "files can hang above the glass")
        model.light(1)
        await look("drop")
        model.withdrawOffer()
        model.audio.onConnected("AirPods Pro", "airpods.pro", false)
        await look("alert")
        model.alert.map { model.dismiss($0.id) }
        model.expand(.home)
        await readable("the overview", on: white)
        model.expand(.activity("task:build"))
        await readable("an activity", on: white)
        model.collapse()
        // Closed, with a build that stands still. The digits of a timer differ between two pictures.
        model.timer.cancel()
        model.music.stop()
        await readable("the closed island", on: white)
        _ = command(.stop, "build")

        // It keeps to the same rules as the black one, in every frame, and gives way to a menu.
        if ProcessInfo.processInfo.environment["EILAND_FILM"] == nil { await shapeOnTheWay() }
        await wait(0.6)
        check(shot()?.covered(CGRect(x: -60, y: 0, width: 120, height: 30)) ?? 0 > 5000, "the bare pill of glass shows")
        model.retreated = true
        await wait(0.5)
        check(model.isGone && shot()?.covered(CGRect(x: -200, y: 0, width: 400, height: 60)) == 0, "and nothing of it is left when it makes way")
        model.retreated = false
    }

    /// Every word on the glass has a contrast of 4.5:1 or more, also with a white window behind it, which is the worst there is.
    private func readable(_ name: String, on white: NSWindow) async {
        model.preferences.finish = .black
        await wait(0.9)
        let points = controller.panel.frame.width, g = model.geometry
        let plain = Shot(picture(), points: points)
        model.preferences.finish = .glass
        await wait(0.6)
        guard let plain, let glass = Shot(picture(on: white), points: points) else { return check(false, "a picture of glass: \(name)") }
        // Where the black island is black, so without what is on it. Not at the very edge, where the light is.
        var lightest: Contrast.RGB = (0, 0, 0), place = CGPoint.zero, spots = 0
        for y in stride(from: g.y + 3, to: g.y + g.height - 3, by: 1) {
            for x in stride(from: g.minX + g.bottomRadius, to: g.maxX - g.bottomRadius, by: 1) {
                let around = CGRect(x: x - 1, y: y - 1, width: 2, height: 2), spot = CGRect(x: x, y: y, width: 0.5, height: 0.5)
                var black = true
                plain.scan(around) { r, g, b, a in if a < 0.99 || max(r, g, b) > 0.004 { black = false } }
                guard black else { continue }
                spots += 1
                glass.scan(spot) { r, g, b, _ in if Contrast.luminance((r, g, b)) > Contrast.luminance(lightest) { (lightest, place) = ((r, g, b), CGPoint(x: x, y: y)) } }
            }
        }
        let words: [(String, NSColor, Double)] = [("white", .white, 1), ("dimmed white", .white, 0.63), ("orange", .systemOrange, 1), ("red", .systemRed, 1),
                                                  ("purple", .systemPurple, 1), ("blue", .systemBlue, 1), ("cyan", .systemCyan, 1), ("green", .systemGreen, 1),
                                                  ("yellow", .systemYellow, 1), ("pink", .systemPink, 1)]
        var worst = (name: "", ratio: 21.0)
        NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance {
            for (name, color, opacity) in words {
                guard let c = color.usingColorSpace(.sRGB) else { continue }
                let shown = Contrast.mix((c.redComponent, c.greenComponent, c.blueComponent), opacity, over: lightest)
                let ratio = Contrast.ratio(shown, lightest)
                if ratio < worst.ratio { worst = (name, ratio) }
            }
        }
        let how = String(format: "%.1f:1 for %@, on %.0f %.0f %.0f at (%.0f, %.0f), %d spots", worst.ratio, worst.name,
                         lightest.red * 255, lightest.green * 255, lightest.blue * 255, place.x, place.y, spots)
        check(spots > 200 && worst.ratio >= 4.5 && lightest.green > 0.05, "every word can be read over a white window, \(name): \(how)")
    }

    // MARK: Small

    func small() async {
        let floating = model.metrics.floating
        model.alert.map { model.dismiss($0.id) }
        away()
        model.firstIcon = model.metrics.width / 2 + 220
        model.preferences.keepsSmall = false
        playMusic()
        model.timer.start(272)
        _ = startBuild()
        await wait(0.8)
        let wide = model.geometry.width, before = model.iconNeed?.right ?? 0
        check(model.bubbles.count == 2 && !model.strip.minimal, "with room enough all three show in full")
        model.preferences.keepsSmall = true
        check(model.strip.minimal && model.bubbles.count == 1, "small shows a picture and one circle, however much room there is")
        check(model.geometry.width < wide - 30, "and is narrower: \(Int(model.geometry.width)) instead of \(Int(wide)) points")
        check((model.iconNeed?.right ?? 0) < before - 30, "the icons make less room: up to \(Int(model.iconNeed?.right ?? 0)) instead of \(Int(before))")
        await snap("small-three", on: [.light, .dark])
        await smooth("small-to-page") { model.expand(.activity("task:build")) }
        check(model.geometry.width > 300, "it opens as wide as ever")
        await smooth("page-to-small") { model.collapse() }
        await smooth("small-to-alert") { model.audio.onConnected("AirPods Pro", "airpods.pro", false) }
        check(model.geometry.width > 300, "and so do the alerts")
        await smooth("alert-to-small") { model.alert.map { model.dismiss($0.id) } }
        _ = command(.stop, "build")
        await snap("small-two", on: [.light, .dark])
        move(0, 10)
        await snap("small-pointed", settle: 0.5, on: [.light, .dark])
        away()
        model.music.stop()
        await snap("small-timer", on: [.light, .dark])
        model.timer.cancel()
        playMusic()
        await snap("small-music", on: [.light, .dark])
        check(floating || model.iconNeed == nil, "beside a notch one activity needs nothing from the icons")
        model.privacy.pretend(microphone: ["Test"])
        await snap("small-microphone", on: [.light, .dark])
        model.privacy.pretend(microphone: [])
        model.screenUnlocked()
        await snap("small-unlocked", on: [.light, .dark])
        model.alert.map { model.dismiss($0.id) }
        model.music.stop()
        await snap("small-rest", on: [.light, .dark])
        model.privacy.pretend(microphone: ["Test"])
        await snap("small-rest-microphone", on: [.light, .dark])
        model.privacy.pretend(microphone: [])
        await wait(0.8)
        await smooth("small-rest-to-overview") { model.expand(.home) }
        await smooth("overview-to-small-rest") { model.collapse() }
        model.preferences.keepsSmall = false
        await wait(0.6)
    }

    /// Pictures side by side.
    func row(_ parts: [CGImage]) -> CGImage? {
        let width = parts.reduce(0) { $0 + $1.width + 12 }, height = parts.map(\.height).max() ?? 0
        guard width > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        var x = 0
        for part in parts {
            context.draw(part, in: CGRect(x: x, y: height - part.height, width: part.width, height: part.height))
            x += part.width + 12
        }
        return context.makeImage()
    }
}
#endif
