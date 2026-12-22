#if DEBUG
import Accelerate
import AppKit
import EilandCore

/// One picture of the window, measured: which pixels are the island, and where its edges are. In pixels, from the top
/// left corner of the picture. The shadow is never this dense, so whatever is denser belongs to the island.
struct Black {
    /// A loose circle, on its way out of the island or back.
    struct Disc {
        var x: CGFloat, y: CGFloat, radius: CGFloat

        /// Where it begins and ends in this row.
        func chord(_ row: Int) -> ClosedRange<CGFloat>? {
            let up = CGFloat(row) + 0.5 - y
            guard abs(up) < radius else { return nil }
            let half = (radius * radius - up * up).squareRoot()
            return x - half...x + half
        }
    }
    typealias Piece = [(row: Int, run: Range<Int>)]

    let width: Int, height: Int
    /// Pixels per point.
    let scale: CGFloat
    /// One byte per pixel, 1 where it is so. The system looks through those far faster than a debug build can.
    private let opacity: [UInt8], brightness: [UInt8]
    private let solid: [UInt8], thin: [UInt8], visible: [UInt8], dense: [UInt8], light: [UInt8], bright: [UInt8]
    /// The largest piece, row by row. A circle that touches it lies beside it in `beside`.
    private var body: [Range<Int>?]
    private var beside: Piece = []
    /// All the other pieces.
    private(set) var loose: [Piece] = []
    private(set) var top = 0, bottom = 0

    init?(_ image: CGImage?, points: CGFloat) {
        guard let image else { return nil }
        let width = image.width, height = image.height
        func plane(_ space: CGColorSpace?, _ info: CGImageAlphaInfo) -> [UInt8] {
            var plane = [UInt8](repeating: 0, count: width * height)
            CGContext(data: &plane, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: space ?? CGColorSpaceCreateDeviceGray(),
                      bitmapInfo: info.rawValue)?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return plane
        }
        func marked(_ plane: [UInt8], _ which: (Int) -> Bool) -> [UInt8] {
            var from = vImage_Buffer(), to = vImage_Buffer()
            var plane = plane, result = plane
            let table = (0..<256).map { which($0) ? UInt8(1) : 0 }
            plane.withUnsafeMutableBytes { a in
                result.withUnsafeMutableBytes { b in
                    from = vImage_Buffer(data: a.baseAddress, height: UInt(height), width: UInt(width), rowBytes: width)
                    to = vImage_Buffer(data: b.baseAddress, height: UInt(height), width: UInt(width), rowBytes: width)
                    vImageTableLookUp_Planar8(&from, &to, table, 0)
                }
            }
            return result
        }
        let opacity = plane(nil, .alphaOnly), brightness = plane(CGColorSpace(name: CGColorSpace.genericGrayGamma2_2), .none)
        (self.width, self.height, scale) = (width, height, CGFloat(width) / points)
        (self.opacity, self.brightness) = (opacity, brightness)
        solid = marked(opacity) { $0 >= 153 }
        thin = marked(opacity) { $0 < 250 }
        visible = marked(opacity) { $0 > 3 }
        dense = marked(opacity) { $0 > 95 }
        light = marked(brightness) { $0 > 3 }
        bright = marked(brightness) { $0 > 64 }
        body = Array(repeating: nil, count: height)

        var pieces: [Piece] = [], above: [(run: Range<Int>, piece: Int)] = []
        for row in 0..<height {
            var here: [(run: Range<Int>, piece: Int)] = [], x = 0
            while let start = first(1, solid, row, x..<width) {
                let end = first(0, solid, row, start..<width) ?? width, run = start..<end
                x = end
                let touching = Set(above.filter { $0.run.overlaps(run) }.map(\.piece)).sorted()
                let piece = touching.first ?? pieces.count
                if touching.isEmpty { pieces.append([]) }
                for other in touching.dropFirst() {
                    pieces[piece] += pieces[other]
                    pieces[other] = []
                    above = above.map { ($0.run, $0.piece == other ? piece : $0.piece) }
                    here = here.map { ($0.run, $0.piece == other ? piece : $0.piece) }
                }
                pieces[piece].append((row, run))
                here.append((run, piece))
            }
            above = here
        }
        func size(_ piece: Piece) -> Int { piece.reduce(0) { $0 + $1.run.count } }
        pieces.removeAll(where: \.isEmpty)
        guard let main = pieces.indices.max(by: { size(pieces[$0]) < size(pieces[$1]) }) else { return nil }
        top = height
        for (row, run) in pieces.remove(at: main) {
            top = min(top, row)
            bottom = max(bottom, row + 1)
            guard let other = body[row] else { body[row] = run; continue }
            beside.append((row, other.count < run.count ? other : run))
            if other.count < run.count { body[row] = run }
        }
        loose = pieces
    }

    /// The first pixel in this part of a row that is marked, or not marked.
    private func first(_ mark: Int32, _ plane: [UInt8], _ row: Int, _ part: Range<Int>) -> Int? {
        let part = part.clamped(to: 0..<width)
        guard !part.isEmpty else { return nil }
        return plane.withUnsafeBytes { all in
            let start = all.baseAddress! + row * width
            return memchr(start + part.lowerBound, mark, part.count).map { UnsafeRawPointer($0) - start }
        }
    }

    // MARK: Edges

    /// The outer edge of the body in every row, for the left mirrored, so that further out is always more. Nil where
    /// a circle sticks out.
    private func edge(_ side: Int, _ discs: [Disc]) -> [Int?] {
        (top..<bottom).map { row in
            guard let run = body[row] else { return nil }
            let at = CGFloat(side < 0 ? run.lowerBound : run.upperBound)
            for disc in discs { if let chord = disc.chord(row), abs((side < 0 ? chord.lowerBound : chord.upperBound) - at) < 4 { return nil } }
            return side < 0 ? -run.lowerBound : run.upperBound
        }
    }

    /// How far the body reaches, in points from the middle of the window. Without the small curves at the top, and
    /// only when no circle is in front of it.
    func reach(_ side: Int, floating: Bool, _ discs: [Disc] = []) -> CGFloat? {
        let edge = edge(side, discs), rows = floating ? edge.count / 4..<edge.count * 3 / 4 : Int(12 * scale)..<Int(18 * scale)
        guard !rows.isEmpty, rows.upperBound <= edge.count, !edge[rows].contains(nil) else { return nil }
        return (CGFloat(edge[rows].compactMap { $0 }.max()! * side) - CGFloat(width) / 2) / scale
    }

    /// How wide it is in the very first row.
    var topEdge: ClosedRange<CGFloat> {
        let run = body[top]!, middle = CGFloat(width) / 2
        return (CGFloat(run.lowerBound) - middle) / scale...(CGFloat(run.upperBound) - middle) / scale
    }

    /// The radius of the corners at the bottom, in points.
    var corner: CGFloat {
        let left = edge(-1, []).map { CGFloat($0!) }, most = left[left.count / 2]
        var before: CGFloat = 0
        for (up, x) in left.reversed().enumerated() {
            // Halfway along the curve a circle is this much nearer to the corner than its middle is.
            let over = CGFloat(up) + 0.5 - (most - x)
            if over >= 0 { return (CGFloat(up) + 0.5 - (up == 0 ? 0 : over / (over - before))) / 0.2929 / scale }
            before = over
        }
        return 0
    }

    // MARK: Rules

    /// What is wrong with the shape, or nil: it has to be one piece, without holes, seams, steps or anything beside it.
    /// - Parameters:
    ///   - notch: how wide and high the camera housing is, where nothing may ever show. Nil for a loose island.
    ///   - shadow: whether there may be one.
    ///   - moving: on its way. On a busy Mac the round corners can then be a frame ahead of the rest, where only the
    ///     housing itself is.
    func fault(notch: CGSize?, discs: [Disc] = [], shadow: Bool, moving: Bool = false) -> String? {
        let middle = CGFloat(width) / 2
        func at(_ x: Int, _ row: Int) -> String { String(format: "at (%.1f, %.1f)", (CGFloat(x) - middle) / scale, CGFloat(row) / scale) }
        func inDisc(_ row: Int, _ run: Range<Int>) -> Bool {
            discs.contains { disc in
                [-1, 0, 1].contains { disc.chord(row + $0).map { CGFloat(run.lowerBound) > $0.lowerBound - 3 && CGFloat(run.upperBound) < $0.upperBound + 3 } == true }
            }
        }

        // One piece. In its first and last row the soft edge may just fall apart.
        for (row, run) in loose.joined() where !inDisc(row, run) { return "something loose " + at(run.lowerBound, row) }
        for (row, run) in beside where row > top && row < bottom - 1 && !inDisc(row, run) { return "a gap in the black " + at(run.lowerBound, row) }

        // No seams: everything well inside is really black, also where two shapes would meet.
        for row in top..<bottom {
            let rows = [max(notch == nil ? 0 : top, row - 3), row, min(height - 1, row + 3)].map { body[$0] }
            guard !rows.contains(nil) else { continue }
            var x = rows.map { $0!.lowerBound }.max()! + 3
            let end = rows.map { $0!.upperBound }.min()! - 3
            while x < end, let odd = first(1, thin, row, x..<end) {
                // Where a circle melts into it the two soft edges meet.
                guard discs.contains(where: { abs(hypot(CGFloat(odd) - $0.x, CGFloat(row) - $0.y) - $0.radius) < 4 }) else { return "a seam " + at(odd, row) }
                x = odd + 1
            }
        }

        // No steps: the outline only ever bends one way, except in the small curves at the top.
        let left = edge(-1, discs), right = edge(1, discs)
        let flares = notch == nil ? 0 : Int(11 * scale)
        for (side, edge) in [(-1, left), (1, right)] {
            for reach in [4, 10, 24] where edge.count > flares + 2 * reach + 4 {
                for row in flares + reach + 2..<edge.count - reach - 2 {
                    guard let above = edge[row - reach], let x = edge[row], let below = edge[row + reach] else { continue }
                    if CGFloat(x) < CGFloat(above + below) / 2 - 1.6 { return "a step " + at(side * x, top + row) }
                }
            }
            if notch != nil {
                var least = Int.max
                for (row, x) in edge.enumerated() {
                    guard let x else { continue }
                    if x - 1 > least { return "wider below than above " + at(side * x, top + row) }
                    least = min(least, x)
                }
            }
        }

        // The same on both sides, and without a notch also above and below.
        func difference(_ a: [Int?], _ b: [Int?]) -> Int? {
            guard let farA = a.compactMap({ $0 }).max(), let farB = b.compactMap({ $0 }).max() else { return nil }
            for row in 2..<max(2, a.count - 2) {
                guard let x = a[row] else { continue }
                let near = (row - 1...row + 1).compactMap { b[$0].map { $0 - farB } }
                if near.count == 3, x - farA < near.min()! - 2 || x - farA > near.max()! + 2 { return row }
            }
            return nil
        }
        if notch == nil {
            for (side, edge) in [(-1, left), (1, right)] {
                if let row = difference(edge, edge.reversed()) { return "not as round above as below " + at(side * edge[row]!, top + row) }
            }
        }
        // Not with a circle in the way, nor while one side has yet to leave the camera housing, where it needs no curve.
        let housing = (notch?.width ?? 0) / 2 * scale + 1
        let bothOut = !moving || notch == nil || [(left, middle), (right, -middle)].allSatisfy { edge, zero in
            edge.compactMap { $0 }.max().map { CGFloat($0) + zero > housing } ?? false
        }
        if bothOut, !left.contains(nil), !right.contains(nil), let row = difference(left, right) { return "left and right differ " + at(right[row]!, top + row) }

        // From the very top of the screen, and black where the camera is.
        if let notch {
            if top != 0 { return "a gap above it" }
            for row in 0..<Int(notch.height * scale) {
                // Not in the round corners at the bottom. In the last rows they reach the furthest.
                let round: CGFloat = moving ? 24 : 15, down = CGFloat(row) / scale - (notch.height - round)
                let inset = down >= round - 3 ? round : down > 0 ? round - (round * round - down * down).squareRoot() : 0
                let half = (notch.width / 2 - inset) * scale - 1, part = Int(middle - half)..<Int(middle + half)
                if let x = first(1, thin, row, part) { return "the notch is not black " + at(x, row) }
                if let x = first(1, light, row, part) { return "something in front of the camera " + at(x, row) }
            }
        }

        // Around it nothing but a shadow.
        for row in 0..<height where first(1, visible, row, 0..<width) != nil {
            let near = (max(0, row - 2)...min(height - 1, row + 2)).compactMap { body[$0] }
            let from = near.map(\.lowerBound).min().map { max(0, $0 - 3) } ?? width, to = near.map(\.upperBound).max().map { min(width, $0 + 3) } ?? width
            let below = CGFloat(row) < CGFloat(bottom) + 42 * scale
            for part in [0..<from, to..<width] {
                var x = part.lowerBound
                while let odd = [shadow && below ? dense : visible, light].compactMap({ first(1, $0, row, x..<part.upperBound) }).min() {
                    // A circle, with its soft edge and what is on it.
                    guard discs.contains(where: { hypot(CGFloat(odd) - $0.x, CGFloat(row) - $0.y) < $0.radius + 4 }) else { return "something beside it " + at(odd, row) }
                    x = odd + 1
                }
            }
        }
        return nil
    }

    /// Whether the picture on this circle shows, as far as it sticks out of a body that ends here. A quarter of its
    /// brightness is still as good as nothing.
    func shows(on disc: Disc, beyond edge: CGFloat, side: CGFloat) -> Bool {
        (Int(disc.y - disc.radius)...Int(disc.y + disc.radius)).contains { row in
            guard let chord = disc.chord(row) else { return false }
            let from = side > 0 ? max(chord.lowerBound, edge) : chord.lowerBound, to = side > 0 ? chord.upperBound : min(chord.upperBound, edge)
            return from + 1 < to && first(1, bright, row, Int(from)..<Int(to)) != nil
        }
    }

    /// Nothing changed since the frame before.
    func isSame(_ other: Black?) -> Bool {
        other.map { memcmp($0.opacity, opacity, opacity.count) == 0 && memcmp($0.brightness, brightness, brightness.count) == 0 } ?? false
    }
}

/// The rules for the shape of the island, at rest and on its way.
extension SelfTest {
    /// Where the camera is, for the rules of `Black`.
    var housing: CGSize? { model.metrics.floating ? nil : CGSize(width: model.metrics.width, height: model.metrics.height) }

    private func disc(_ r: CGRect, _ black: Black) -> Black.Disc {
        .init(x: r.midX * black.scale + CGFloat(black.width) / 2, y: r.midY * black.scale, radius: r.width / 2 * black.scale)
    }

    // MARK: At rest

    /// The middle of every round button of the open island, by the numbers of the design.
    var toolPlaces: [CGPoint] {
        let count = model.tools.count + 1, g = model.geometry
        return (0..<count).map { i in
            g.floating ? CGPoint(x: (CGFloat(i) - CGFloat(count - 1) / 2) * 38, y: g.y + g.height + 8 + 15)
                : CGPoint(x: g.maxX - 10 - 12 - CGFloat(count - 1 - i) * 26, y: 5 + 12)
        }
    }

    /// As drawn in the design, in numbers of its own: what the app says about itself does not count here.
    func design(width: CGFloat, height: CGFloat) -> IslandGeometry {
        let m = model.metrics
        var g = IslandGeometry.idle(m)
        (g.leading, g.trailing) = ((width - m.width) / 2, (width - m.width) / 2)
        (g.y, g.height, g.isPanel) = (m.floating ? 6 : 0, height, true)
        (g.topRadius, g.bottomRadius) = m.floating ? (0, min(44, height / 2)) : (10, min(42, 26 + height * 0.1))
        return g
    }

    /// The island at rest has exactly the size and corners it should have, and nothing around it but the shadow of an open one.
    private func measured(_ g: IslandGeometry) -> String? {
        guard let black = Black(picture(), points: controller.panel.frame.width) else { return "no picture" }
        var circles = model.bubbles.indices.map(model.bubbleRect)
        if g.floating, model.page != nil, model.hovering { circles += toolPlaces.map { CGRect(x: $0.x - 15, y: $0.y - 15, width: 30, height: 30) } }
        if let fault = black.fault(notch: housing, discs: circles.map { disc($0, black) }, shadow: g.isPanel) { return fault }
        if black.loose.count != circles.count { return "\(black.loose.count) circles instead of \(circles.count)" }
        func off(_ a: CGFloat, _ b: CGFloat, _ most: CGFloat = 0.6) -> Bool { abs(a - b) > most }
        let left = black.reach(-1, floating: g.floating) ?? 0, right = black.reach(1, floating: g.floating) ?? 0
        let top = CGFloat(black.top) / black.scale, bottom = CGFloat(black.bottom) / black.scale
        if off(left, g.minX) || off(right, g.maxX) || off(top, g.y) || off(bottom, g.y + g.height) {
            return String(format: "from (%.1f, %.1f) to (%.1f, %.1f) instead of (%.1f, %.1f) to (%.1f, %.1f)", left, top, right, bottom, g.minX, g.y, g.maxX, g.y + g.height)
        }
        if off(black.corner, g.bottomRadius, 1.5) { return String(format: "corners of %.1f instead of %.1f", black.corner, g.bottomRadius) }
        if !g.floating,
           // The very tip of the curve is too thin to count.
           off(black.topEdge.lowerBound, g.minX - g.topRadius * 0.75, 1.1) || off(black.topEdge.upperBound, g.maxX + g.topRadius * 0.75, 1.1) {
            return "at the top from \(black.topEdge.lowerBound) to \(black.topEdge.upperBound)"
        }
        return nil
    }

    /// Waits until the last bit of the motion is over, which takes longer on a busy Mac. Then the shape has to be right.
    func shape(_ name: String, _ wanted: IslandGeometry? = nil) async {
        var fault = measured(wanted ?? model.geometry)
        let start = Date()
        while fault != nil, Date().timeIntervalSince(start) < 1.5 {
            await wait(0.15)
            fault = measured(wanted ?? model.geometry)
        }
        check(fault == nil, (model.geometry.isPanel ? "the open island has its size and corners: " : "the closed island is black and nothing else: ") + name + (fault.map { " (\($0))" } ?? ""))
        if fault != nil { save(on(.light, picture()), "fault-" + name) }
        noLine(name)
    }

    /// No line of light around the island, on whatever menu bar and screen, unless macOS is asked for more contrast.
    /// And no shadow around a closed one.
    private func noLine(_ name: String) {
        // Glass has one, and that is what makes it glass.
        guard !model.isGlass else { return }
        guard let shot = shot() else { return check(false, "a picture: \(name)") }
        let g = model.geometry, m = model.metrics
        var points = 0, lines = 0, shadows = 0
        /// Looks from outside to inside, across the edge.
        func look(_ x: CGFloat, _ y: CGFloat, _ dx: CGFloat, _ dy: CGFloat) {
            points += 1
            var line = false
            for bar in [0.05, 0.93] {
                // Half a point is a pixel on a Retina screen, a whole one on any other.
                for size in [0.5, 1] {
                    for out in stride(from: -1.5, through: 2, by: 0.5) {
                        let seen = shot.brightness(x + dx * out, y + dy * out, bar: bar, size: size)
                        if seen > bar + 0.012 || (out < -1 && seen > 0.012) { line = true }
                        if out > 1, !g.isPanel, abs(seen - bar) > 0.012 { shadows += 1 }
                    }
                }
            }
            if line { lines += 1 }
        }
        let bend = g.bottomRadius * 1.25
        for y in stride(from: g.y + (m.floating ? bend : 12), to: g.y + g.height - bend, by: 1) {
            look(g.minX, y, -1, 0)
            look(g.maxX, y, 1, 0)
        }
        for x in stride(from: g.minX + bend, to: g.maxX - bend, by: 1) {
            look(x, g.y + g.height, 0, 1)
            if m.floating { look(x, g.y, 0, -1) }
        }
        // The round ends of a loose pill, and the circles.
        var round = model.bubbles.indices.map { (model.bubbleRect($0), 0..<24) }
        if m.floating, !g.isPanel {
            let end = CGSize(width: g.height, height: g.height)
            round += [(CGRect(origin: CGPoint(x: g.minX, y: g.y), size: end), 7..<18), (CGRect(origin: CGPoint(x: g.maxX - g.height, y: g.y), size: end), -5..<6)]
        }
        for (circle, steps) in round {
            for step in steps {
                let angle = CGFloat(step) / 24 * 2 * .pi
                look(circle.midX + cos(angle) * circle.width / 2, circle.midY + sin(angle) * circle.width / 2, cos(angle), sin(angle))
            }
        }
        if NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast {
            return check(lines > points * 9 / 10, "with more contrast the outline is visible: \(lines) of \(points) points, \(name)")
        }
        check(lines == 0 && shadows == 0 && points > 20, "no line of light around it: \(name)" + (lines + shadows > 0 ? " (\(lines) of \(points) points light, \(shadows) with a shadow)" : ""))
    }

    // MARK: On its way

    struct Moment { var time: Double, image: CGImage }

    private func record(seconds: Double, _ action: () -> Void) async -> [Moment] {
        var all: [Moment] = []
        if let image = picture() { all.append(Moment(time: 0, image: image)) }
        action()
        let start = Date()
        while Date().timeIntervalSince(start) < seconds {
            await wait(0.004)
            let time = Date().timeIntervalSince(start)
            if let image = picture() { all.append(Moment(time: time, image: image)) }
        }
        return all
    }

    /// Looks at every frame on the way from one state to another. The black is always one shape, its edges go straight
    /// to where they belong and in step with each other, and once it is closed nothing is left over the icons.
    /// - Parameter detour: what happens halfway. Then the edges turn back, and only the shape counts.
    func smooth(_ name: String, seconds: Double = 0.8, detour: (() -> Void)? = nil, _ action: () -> Void) async {
        typealias State = (g: IslandGeometry, circles: [String: CGRect])
        // A circle that changes sides is another one there.
        func state() -> State { (model.geometry, Dictionary(uniqueKeysWithValues: model.bubbles.enumerated().map { ($1 + ($0 < model.strip.bubbles ? "" : " left"), model.bubbleRect($0)) })) }
        let from = state()
        var film: [Moment] = []
        if let detour {
            film = await record(seconds: 0.12, action)
            film += await record(seconds: seconds, detour).map { Moment(time: $0.time + 0.12, image: $0.image) }
        } else { film = await record(seconds: seconds, action) }
        let to = state(), floating = model.metrics.floating
        if ProcessInfo.processInfo.environment["EILAND_FILM"] != nil {
            for moment in film { save(on(.light, moment.image), String(format: "film-%@-%04d", name, Int(moment.time * 1000))) }
        }

        /// Where the circles are when the island is this far on its way. They grow and shrink around the middle of the window.
        func discs(_ f: CGFloat, _ black: Black) -> [(disc: Black.Disc, side: CGFloat)] {
            Set(from.circles.keys).union(to.circles.keys).map { id in
                if let a = from.circles[id], let b = to.circles[id] {
                    return (disc(CGRect(x: a.minX + (b.minX - a.minX) * f, y: b.minY, width: b.width, height: b.height), black), b.midX > to.g.centerOffset ? 1 : -1)
                }
                let (r, g, gone) = from.circles[id].map { ($0, from.g, f) } ?? (to.circles[id]!, to.g, 1 - f)
                let side: CGFloat = r.midX > g.centerOffset ? 1 : -1, away = -side * (r.width + 14), size = 1 - 0.3 * gone
                let middle = CGPoint(x: r.midX * size + away * gone, y: r.height / 2 + r.minY * size + (floating ? 3 : 0) * gone)
                return (disc(CGRect(x: middle.x - r.width / 2 * size, y: middle.y - r.width / 2 * size, width: r.width * size, height: r.width * size), black), side)
            }
        }

        let low = (from: from.g.y + from.g.height, to: to.g.y + to.g.height), circles = !from.circles.isEmpty || !to.circles.isEmpty
        var frames: [(time: Double, left: CGFloat?, right: CGFloat?, bottom: CGFloat)] = []
        var fault: String?, early: String?, last: Black?, progress: CGFloat = 0
        for moment in film {
            guard let black = Black(moment.image, points: controller.panel.frame.width), !black.isSame(last) else { continue }
            last = black
            let bottom = CGFloat(black.bottom) / black.scale
            // How far it is shows in how low it hangs. When that stays the same, look for the place where the circles fit.
            let grows = abs(low.to - low.from) > 8
            var guesses = [grows ? (bottom - low.from) / (low.to - low.from) : progress]
            // Written out, because an older compiler gives up on this in one expression.
            if circles, !grows {
                for step in 1...55 {
                    let away = CGFloat(step) * 0.02
                    for guess in [progress + away, progress - away] where guess >= -0.05 && guess <= 1.05 { guesses.append(guess) }
                }
            }
            var found: String?
            for guess in guesses {
                let problem = black.fault(notch: housing, discs: circles ? discs(guess, black).map(\.disc) : [], shadow: from.g.isPanel || to.g.isPanel || detour != nil, moving: true)
                if found == nil || problem == nil { found = problem }
                if problem == nil { progress = guess; break }
            }
            if let found, fault == nil {
                fault = String(format: "after %.3f s: ", moment.time) + found
                save(on(.light, moment.image), "fault-" + name)
                if circles { break }
            }
            let around = circles ? discs(progress, black) : []
            for (circle, side) in around where early == nil {
                // As long as part of it is under the island, nobody may see half a picture.
                let end = side > 0 ? from.g.maxX + (to.g.maxX - from.g.maxX) * progress : from.g.minX + (to.g.minX - from.g.minX) * progress
                let edge = end * black.scale + CGFloat(black.width) / 2, gap = (circle.x - edge) * side - circle.radius
                if gap < -circle.radius / 2, black.shows(on: circle, beyond: edge + side * 2, side: side) {
                    early = String(format: "after %.3f s", moment.time)
                    save(on(.light, moment.image), "early-" + name)
                }
            }
            frames.append((moment.time, black.reach(-1, floating: floating, around.map(\.disc)), black.reach(1, floating: floating, around.map(\.disc)), bottom))
        }
        check(fault == nil && frames.count >= 12, "one smooth shape in every frame: \(name), \(frames.count) frames" + (fault.map { " (\($0))" } ?? ""))
        if circles, fault == nil { check(early == nil, "no circle shows half a picture: \(name)" + (early.map { " (\($0))" } ?? "")) }
        if detour == nil, fault == nil {
            // An opening island springs a little past its size, by as much as its damping of 0.76 allows. A closing one hardly does.
            let past = to.g.isPanel ? 0.035 : 0.01
            var wrong = [("left", frames.map(\.left), from.g.minX, to.g.minX), ("right", frames.map(\.right), from.g.maxX, to.g.maxX), ("bottom", frames.map(\.bottom), low.from, low.to)]
                .compactMap { name, seen, from, to in Self.detour(seen, from, to, past: past).map { name + $0 } }
            // One body: its edges are always equally far on their way.
            for frame in frames {
                let parts = [(frame.left, from.g.minX, to.g.minX), (frame.right, from.g.maxX, to.g.maxX), (frame.bottom, low.from, low.to)]
                    .compactMap { at, from, to in at.flatMap { abs(to - from) > 20 ? (f: ($0 - from) / (to - from), slack: 0.8 / abs(to - from)) : nil } }
                guard let first = parts.min(by: { $0.f < $1.f }), let last = parts.max(by: { $0.f < $1.f }), last.f - first.f > first.slack + last.slack + 0.005 else { continue }
                wrong.append(String(format: "out of step after %.3f s: %.2f and %.2f", frame.time, first.f, last.f))
                break
            }
            check(wrong.isEmpty, "its edges go straight to their place: \(name)" + (wrong.isEmpty ? "" : " (\(wrong.joined(separator: ", ")))"))
        }
        await shape(name)
        if !to.g.isPanel, let layer = controller.panel.contentView?.layer {
            let left = overIcons(layer)
            check(left == 0, "icons are clear again: \(name)" + (left > 0 ? " (\(left) pixels)" : ""))
        }
    }

    /// Whether an edge jumps back on its way, other than the spring itself does at the end.
    private static func detour(_ seen: [CGFloat?], _ from: CGFloat, _ to: CGFloat, past: CGFloat) -> String? {
        let sign: CGFloat = to < from ? -1 : 1, way = abs(to - from)
        var most: CGFloat = 0, arrived = way < 1
        for case let x? in seen {
            let at = (x - from) * sign
            if at > way + way * past + 0.6 { return String(format: " goes %.1f too far", at - way) }
            if arrived { if at < way - way * past - 0.6 { return String(format: " falls back %.1f", way - at) } } else if at < most - 0.6 { return String(format: " jumps back %.1f", most - at) }
            most = max(most, at)
            arrived = arrived || at >= way - 0.6
        }
        return arrived ? nil : String(format: " stops %.1f short", way - most)
    }

    // MARK: Part 11

    func shapeOnTheWay() async {
        let long = "An unreasonably long title that goes on and on, far past the edge of any island"
        let headphones = { self.model.audio.onConnected("AirPods Pro", "airpods.pro", false) }, noAlert = { self.model.alert.map { self.model.dismiss($0.id) }; return }
        noAlert()
        model.timer.cancel()
        model.music.stop()
        away()
        await wait(0.8)
        await smooth("rest-to-overview") { model.expand(.home) }
        await smooth("overview-to-rest") { model.collapse() }
        await smooth("rest-to-alert", headphones)
        await smooth("alert-to-rest", noAlert)
        playMusic()
        await wait(0.8)
        await smooth("strip-to-player") { model.expand(.activity(IslandModel.musicID)) }
        await smooth("player-to-overview") { model.expand(.home) }
        await smooth("overview-to-player") { model.expand(.activity(IslandModel.musicID)) }
        await smooth("player-to-strip") { model.collapse() }
        await smooth("strip-to-alert", headphones)
        await smooth("alert-to-player") { model.expand(.activity(IslandModel.musicID)) }
        await smooth("opened-and-closed-at-once", detour: { self.model.expand(.home) }) { model.collapse() }
        await smooth("closed-and-opened-at-once", detour: { self.model.expand(.activity(IslandModel.musicID)) }) { model.collapse() }
        model.collapse()
        await wait(0.6)
        await smooth("alert-taken-away-at-once", detour: noAlert, headphones)
        model.music.stop()

        // With texts that do not fit anywhere.
        _ = command(.start, "long") { $0.title = long; $0.detail = long; $0.symbol = "star.fill"; $0.value = "Gate B12 now"; $0.progress = 0.4 }
        await wait(0.8)
        await smooth("strip-to-long") { model.expand(.activity("task:long")) }
        await smooth("long-to-strip") { model.collapse() }
        await smooth("strip-to-long-alert") { _ = command(.update, "long") { $0.alert = true } }
        await smooth("long-alert-to-strip", noAlert)
        _ = command(.stop, "long")

        // Three activities, so with circles, first with room for all of them and then beside the icons.
        playMusic()
        model.timer.start(272)
        _ = startBuild()
        for room in [140, 60] {
            model.firstIcon = model.metrics.width / 2 + CGFloat(room)
            await wait(0.8)
            await smooth("three-to-page-\(room)") { model.expand(.activity("task:build")) }
            await smooth("page-to-three-\(room)") { model.collapse() }
            await smooth("three-to-alert-\(room)", headphones)
            await smooth("alert-to-three-\(room)", noAlert)
        }
        // With the microphone on there is one more thing that has to go somewhere.
        model.privacy.pretend(microphone: ["Test"])
        await wait(0.8)
        await smooth("microphone-to-page") { model.expand(.activity("task:build")) }
        await smooth("page-to-microphone") { model.collapse() }
        model.privacy.pretend(microphone: [])
        _ = command(.stop, "build")
        noAlert()
        model.timer.cancel()
        model.music.stop()
    }
}
#endif
