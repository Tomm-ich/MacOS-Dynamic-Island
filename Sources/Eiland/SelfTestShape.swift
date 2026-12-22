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
    private let solid: [UInt8], thin: [UInt8], visible: [UInt8], dense: [UInt8], light: [UInt8]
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
        solid = marked(opacity) { $0 >= 153 }
        thin = marked(opacity) { $0 < 250 }
        visible = marked(opacity) { $0 > 3 }
        dense = marked(opacity) { $0 > 95 }
        light = marked(brightness) { $0 > 3 }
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
        let edge = edge(side, discs), from = floating ? edge.count / 4 : Int(12 * scale), to = floating ? edge.count * 3 / 4 : Int(18 * scale)
        guard from < to, to <= edge.count, !edge[from..<to].contains(nil) else { return nil }
        let most = edge[from..<to].compactMap { $0 }.max()!
        return (CGFloat(most) * CGFloat(side) - CGFloat(width) / 2) / scale
    }

    /// The radius of a corner at the bottom, in points. Both sides, because they are the same anyway.
    var corner: CGFloat {
        let left = edge(-1, []).map { $0! }, most = left[left.count / 2]
        let inset = left.reversed().enumerated().first { most - $0.element <= $0.offset }?.offset ?? 0
        // Halfway along the curve a circle is this much nearer to the corner than its middle.
        return CGFloat(inset) / 0.2929 / scale
    }

    // MARK: Rules

    /// What is wrong with the shape, or nil: it has to be one piece, without holes, seams, steps or anything beside it.
    /// - Parameters:
    ///   - notch: how wide and high the camera housing is, where nothing may ever show.
    ///   - shadow: whether there may be one.
    func fault(notch: CGSize?, discs: [Disc], shadow: Bool) -> String? {
        let middle = CGFloat(width) / 2
        func at(_ x: Int, _ row: Int) -> String { String(format: "at (%.1f, %.1f)", (CGFloat(x) - middle) / scale, CGFloat(row) / scale) }
        func inDisc(_ row: Int, _ run: Range<Int>) -> Bool {
            discs.contains { disc in
                [-1, 0, 1].contains { disc.chord(row + $0).map { CGFloat(run.lowerBound) > $0.lowerBound - 3 && CGFloat(run.upperBound) < $0.upperBound + 3 } == true }
            }
        }

        // One piece.
        for (row, run) in loose.joined() where !inDisc(row, run) { return "something loose " + at(run.lowerBound, row) }
        for (row, run) in beside where row > top && row < bottom - 1 && !inDisc(row, run) { return "a gap in the black " + at(run.lowerBound, row) }

        // No seams: everything well inside is really black, also where two shapes would meet.
        for row in top..<bottom {
            let rows = [max(top, row - 3), row, min(height - 1, row + 3)].map { body[$0] }
            guard !rows.contains(nil), notch != nil || row >= top + 3 else { continue }
            let from = rows.map { $0!.lowerBound }.max()! + 3, to = rows.map { $0!.upperBound }.min()! - 3
            if from < to, let x = first(1, thin, row, from..<to) { return "a seam " + at(x, row) }
        }

        // No steps: the outline only ever bends one way, except in the small curves at the top.
        let left = edge(-1, discs), right = edge(1, discs)
        let flares = notch == nil ? 0 : Int(11 * scale)
        for (side, edge) in [(-1, left), (1, right)] {
            for reach in [4, 10, 24] where edge.count > flares + 2 * reach + 4 {
                for row in flares + reach + 2..<edge.count - reach - 2 {
                    guard let a = edge[row - reach], let b = edge[row], let c = edge[row + reach] else { continue }
                    if CGFloat(b) < CGFloat(a + c) / 2 - 1.6 { return "a step " + at(side * b, top + row) }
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
        func same(_ a: [Int?], _ b: [Int?]) -> Int? {
            let farA = a.compactMap { $0 }.sorted().dropFirst(a.count / 4).last, farB = b.compactMap { $0 }.sorted().dropFirst(b.count / 4).last
            guard let farA, let farB else { return nil }
            for row in 2..<max(2, a.count - 2) {
                guard let x = a[row] else { continue }
                let near = (row - 1...row + 1).compactMap { b[$0].map { $0 - farB } }
                if near.count == 3, x - farA < near.min()! - 2 || x - farA > near.max()! + 2 { return row }
            }
            return nil
        }
        if notch == nil {
            for (side, edge) in [(-1, left), (1, right)] {
                if let row = same(edge, edge.reversed()) { return "not as round above as below " + at(side * (edge[row] ?? 0), top + row) }
            }
        }
        // Compared where both are free of circles.
        if !left.contains(nil), !right.contains(nil), let row = same(left, right) { return "left and right differ " + at(right[row] ?? 0, top + row) }

        // From the very top of the screen, and black where the camera is.
        if let notch {
            if top != 0 { return "a gap above it" }
            for row in 0..<Int(notch.height * scale) {
                let down = CGFloat(row) / scale - (notch.height - 15), inset = down > 0 ? 15 - (225 - down * down).squareRoot() : 0
                let half = (notch.width / 2 - inset) * scale - 1
                let part = Int(middle - half)..<Int(middle + half)
                if let x = first(1, thin, row, part) ?? first(1, light, row, part) { return "the notch shows " + at(x, row) }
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
                    // The soft edge of a circle.
                    guard discs.contains(where: { hypot(CGFloat(odd) - $0.x, CGFloat(row) - $0.y) < $0.radius + 4 }) else { return "something beside it " + at(odd, row) }
                    x = odd + 1
                }
            }
        }
        return nil
    }
}

/// Part 11: how the island looks on its way from one state to the next, frame by frame.
extension SelfTest {
    struct Moment { var time: Double, image: CGImage }

    func record(seconds: Double, _ action: () -> Void) async -> [Moment] {
        var all: [Moment] = []
        if let image = picture() { all.append(Moment(time: 0, image: image)) }
        action()
        let start = Date()
        while Date().timeIntervalSince(start) < seconds {
            await wait(0.003)
            let time = Date().timeIntervalSince(start)
            if let image = picture() { all.append(Moment(time: time, image: image)) }
        }
        return all
    }

    func smooth(_ name: String, seconds: Double = 0.9, _ action: () -> Void) async {
        let m = model.metrics
        func state() -> (g: IslandGeometry, circles: [CGRect]) { (model.geometry, model.bubbles.indices.map(model.bubbleRect)) }
        let from = state()
        let film = await record(seconds: seconds, action)
        let to = state()
        let closed = from.g.isPanel ? to : from, open = from.g.isPanel ? from.g : to.g
        let t0 = Date()
        var lines: [String] = [], bad = 0
        for moment in film {
            guard let black = Black(moment.image, points: controller.panel.frame.width) else { continue }
            let bottom = CGFloat(black.bottom) / black.scale, low = closed.g.y + closed.g.height
            let f = closed.circles.isEmpty ? 0 : (bottom - low) / (open.y + open.height - low)
            let discs = closed.circles.map { r in
                let away = (r.midX > closed.g.centerOffset ? -1 : 1) * (r.width + 14), size = 1 - 0.3 * f
                return Black.Disc(x: (r.midX * size + away * f) * black.scale + CGFloat(black.width) / 2,
                                  y: (r.height / 2 + r.minY * size + (m.floating ? 3 : 0) * f) * black.scale, radius: r.width / 2 * size * black.scale)
            }
            let fault = black.fault(notch: m.floating ? nil : CGSize(width: m.width, height: m.height), discs: discs, shadow: true)
            if ProcessInfo.processInfo.environment["EILAND_FILM"] != nil { save(on(.light, moment.image), String(format: "film-%@-%04d", name, Int(moment.time * 1000))) }
            if fault != nil { bad += 1; if bad == 1 { save(on(.light, moment.image), "fault-\(name)") } }
            let l = black.reach(-1, floating: m.floating, discs), r = black.reach(1, floating: m.floating, discs)
            let boxes = black.loose.map { p in String(format: "[%.1f-%.1f %.1f-%.1f]", (CGFloat(p.map(\.run.lowerBound).min()!) - CGFloat(black.width)/2)/2, (CGFloat(p.map(\.run.upperBound).max()!) - CGFloat(black.width)/2)/2, CGFloat(p[0].row)/2, CGFloat(p.last!.row+1)/2) }.joined() + " expected " + discs.map { String(format: "%.1f-%.1f %.1f-%.1f", ($0.x-$0.radius-CGFloat(black.width)/2)/2, ($0.x+$0.radius-CGFloat(black.width)/2)/2, ($0.y-$0.radius)/2, ($0.y+$0.radius)/2) }.joined(separator: ", ")
            lines.append(String(format: "%.3f  %7.2f %7.2f  %6.2f %6.2f  ", moment.time, l ?? 999, r ?? 999, CGFloat(black.top) / black.scale, bottom) + (fault ?? "") + (discs.isEmpty ? "" : boxes))
        }
        print("---- \(name): \(film.count) frames, \(bad) bad, \(Date().timeIntervalSince(t0)) s")
        lines.forEach { print($0) }
    }

    func shapeOnTheWay() async {
        model.alert.map { model.dismiss($0.id) }
        away()
        await wait(0.5)
        await smooth("rest-to-overview") { model.expand(.home) }
        await smooth("overview-to-rest") { model.collapse() }
        playMusic()
        await wait(0.8)
        await smooth("strip-to-player") { model.expand(.activity(IslandModel.musicID)) }
        await smooth("player-to-overview") { model.expand(.home) }
        await smooth("overview-to-player") { model.expand(.activity(IslandModel.musicID)) }
        await smooth("player-to-strip") { model.collapse() }
        await smooth("strip-to-alert") { model.audio.onConnected("AirPods Pro", "airpods.pro", false) }
        await smooth("alert-to-strip") { model.alert.map { model.dismiss($0.id) } }
        model.timer.start(272)
        _ = startBuild()
        await wait(0.8)
        await smooth("three-to-player") { model.expand(.activity(IslandModel.musicID)) }
        await smooth("player-to-three") { model.collapse() }
        await smooth("three-to-alert") { model.audio.onConnected("AirPods Pro", "airpods.pro", false) }
        await smooth("alert-to-three") { model.alert.map { model.dismiss($0.id) } }
        model.privacy.pretend(microphone: ["Test"])
        await wait(0.8)
        await smooth("mic-to-player") { model.expand(.activity(IslandModel.musicID)) }
        await smooth("mic-to-three") { model.collapse() }
    }
}
#endif
