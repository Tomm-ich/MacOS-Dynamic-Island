import AppKit
import EilandCore
import SwiftUI

/// Bars next to the music. They dance, and Core Animation runs that, so it costs the app no work per frame. For whoever
/// turned that on they follow the sound itself.
struct Visualizer: NSViewRepresentable {
    var color: Color
    var playing: Bool
    /// For the open player.
    var large = false
    /// Not beside a recording: only the sound of the app in the island is known.
    var follows = true

    func makeNSView(context: Context) -> BarsView { BarsView(large: large) }
    func updateNSView(_ view: BarsView, context: Context) {
        view.update(color: NSColor(color), playing: playing, still: context.environment.accessibilityReduceMotion,
                    sound: follows ? context.environment[LiveSound.self] : nil)
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: BarsView, context: Context) -> CGSize? { nsView.size }

    final class BarsView: NSView {
        /// Still: at their full height, for whoever wants no motion.
        enum Mode { case rest, still, dance, live }

        let size: CGSize
        private let bars = (0..<Bands.count).map { _ in CALayer() }
        private(set) var mode: Mode?
        private var playing = false, still = false
        private weak var sound: LiveSound?
        private var link: CADisplayLink?
        /// Where the bars stood when the sound took over, and when that was.
        private var before: [CGFloat] = [], since: Double?
        private var occlusion: NSObjectProtocol?
        /// Replaceable: the window of the self test is not on a screen, and there no frames come by.
        static var makeLink: (NSView, Any, Selector) -> CADisplayLink = { $0.displayLink(target: $1, selector: $2) }
        #if DEBUG
        var onFrame: (Double, [CGFloat]) -> Void = { _, _ in }
        #endif

        init(large: Bool) {
            let width: CGFloat = large ? 2.8 : 2.2, step: CGFloat = large ? 5.4 : 4.2
            size = CGSize(width: step * 5 + width, height: large ? 26 : 16)
            super.init(frame: CGRect(origin: .zero, size: size))
            wantsLayer = true
            for (i, bar) in bars.enumerated() {
                bar.bounds = CGRect(x: 0, y: 0, width: width, height: width)
                bar.cornerRadius = width / 2
                layer?.addSublayer(bar)
                bar.position = CGPoint(x: CGFloat(i) * step + width / 2, y: size.height / 2)
            }
        }
        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
        deinit { occlusion.map(NotificationCenter.default.removeObserver) }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func update(color: NSColor, playing: Bool, still: Bool, sound: LiveSound? = nil) {
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.4)
            bars.forEach { $0.backgroundColor = color.cgColor }
            CATransaction.commit()
            guard mode == nil || self.playing != playing || self.still != still || self.sound !== sound else { return }
            let last = self.sound
            (self.playing, self.still, self.sound) = (playing, still, sound)
            if last !== sound { last?.changed(self) }
            sound?.changed(self)
            choose()
        }

        // MARK: Which way they move

        /// There is someone to see them move.
        var wantsSound: Bool {
            guard playing, !still, let sound, let window else { return false }
            return sound.sees(window)
        }

        func soundChanged() {
            choose()
            link?.preferredFrameRateRange = pace
        }

        private func choose() {
            let new: Mode = !playing ? .rest : still ? .still : sound?.isLive == true && window != nil ? .live : .dance
            guard new != mode else { return }
            let last = mode
            mode = new
            link?.invalidate()
            link = nil
            switch new {
            case .live: listen()
            case .dance: dance(gently: last == .live)
            case .rest, .still: settle(at: new == .still)
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            occlusion.map(NotificationCenter.default.removeObserver)
            occlusion = window.map { window in
                NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self.map { $0.sound?.changed($0) } }
                }
            }
            sound?.changed(self)
            if mode != nil { choose() }
        }

        // MARK: Moving

        // The height itself and not a scale, which would flatten the round ends.
        private static let key = "bounds.size.height"
        private var dot: CGFloat { bars[0].bounds.width }

        private func place(_ heights: [CGFloat]) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            // Less than a tenth of a point nobody sees.
            for (bar, height) in zip(bars, heights) where abs(bar.bounds.height - height) > 0.1 { bar.bounds.size.height = height }
            CATransaction.commit()
        }

        /// Sink to rest from wherever the bars are. Paused, a row of dots.
        private func settle(at top: Bool) {
            for (i, bar) in bars.enumerated() {
                let height = bar.presentation()?.bounds.height
                bar.removeAllAnimations()
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                bar.bounds.size.height = top ? Self.dancing[i] * size.height : dot
                CATransaction.commit()
                bar.add(Self.move(from: height, seconds: 0.25), forKey: "settle")
            }
        }

        private static func move(from: CGFloat?, to: CGFloat? = nil, seconds: Double) -> CABasicAnimation {
            let move = CABasicAnimation(keyPath: key)
            (move.fromValue, move.toValue) = (from, to)
            move.duration = seconds
            move.timingFunction = CAMediaTimingFunction(name: .easeOut)
            return move
        }

        private static let dancing: [CGFloat] = [0.4, 0.7, 1, 0.62, 0.86, 0.42]

        /// - Parameter gently: from where the sound left the bars, instead of at once.
        private func dance(gently: Bool) {
            let pause = gently ? 0.35 : 0
            for (i, bar) in bars.enumerated() {
                let height = bar.presentation()?.bounds.height, peak = Self.dancing[i] * size.height
                bar.removeAllAnimations()
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                bar.bounds.size.height = dot
                CATransaction.commit()
                let dance = CAKeyframeAnimation(keyPath: Self.key)
                var values = (0..<9).map { _ in max(dot, Double.random(in: 0.25...1) * peak) }
                values.append(values[0])
                dance.values = values
                dance.calculationMode = .cubic
                dance.duration = 2.1 + Double(i) * 0.23
                dance.repeatCount = .infinity
                dance.isRemovedOnCompletion = false
                // Smooth enough for bars this small, and it lets a 120 Hz screen slow down.
                dance.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 30, preferred: 24)
                if gently {
                    dance.beginTime = bar.convertTime(CACurrentMediaTime(), from: nil) + pause
                    let lead = Self.move(from: height, to: values[0], seconds: pause)
                    // Until the dance itself has begun, so that no frame falls in between.
                    lead.fillMode = .forwards
                    lead.isRemovedOnCompletion = false
                    bar.add(lead, forKey: "lead")
                }
                bar.add(dance, forKey: "dance")
            }
        }

        // MARK: Following the sound

        private var pace: CAFrameRateRange {
            sound?.savesPower() == true ? CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30) : CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        }

        private func listen() {
            before = bars.map { $0.presentation()?.bounds.height ?? $0.bounds.height }
            since = nil
            place(before)
            bars.forEach { $0.removeAllAnimations() }
            let new = Self.makeLink(self, Frames(self), #selector(Frames.step))
            new.preferredFrameRateRange = pace
            new.add(to: .main, forMode: .common)
            link = new
        }

        /// The link holds on to whoever it calls, and that must not be the view.
        private final class Frames: NSObject {
            weak var view: BarsView?
            init(_ view: BarsView) { self.view = view }
            @objc func step(_ link: CADisplayLink) {
                MainActor.assumeIsolated { if let view { view.follow(at: link.targetTimestamp) } else { link.invalidate() } }
            }
        }

        private func follow(at time: Double) {
            guard mode == .live, let sound else { return }
            let start = since ?? time, part = min(1, max(0, (time - start) / 0.35)), ease = part * part * (3 - 2 * part)
            since = start
            let levels = sound.levels(at: time) ?? .zero, dot = dot
            let heights = bars.indices.map { i -> CGFloat in
                let height = dot + (size.height * Bands.peaks[i] - dot) * CGFloat(levels[Bands.order[i]])
                return before[i] + (height - before[i]) * ease
            }
            place(heights)
            #if DEBUG
            onFrame(time, bars.map(\.bounds.height))
            #endif
        }
    }
}

/// Turning ring for work without a known end.
struct Spinner: NSViewRepresentable {
    var color: Color
    var size: CGFloat
    var lineWidth: CGFloat = 2.5

    func makeNSView(context: Context) -> RingView { RingView(size: size, lineWidth: lineWidth) }
    func updateNSView(_ view: RingView, context: Context) { view.ring.strokeColor = NSColor(color).cgColor }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: RingView, context: Context) -> CGSize? {
        CGSize(width: size, height: size)
    }

    final class RingView: NSView {
        let ring = CAShapeLayer()

        init(size: CGFloat, lineWidth: CGFloat) {
            super.init(frame: CGRect(x: 0, y: 0, width: size, height: size))
            wantsLayer = true
            ring.frame = bounds
            ring.path = CGPath(ellipseIn: bounds.insetBy(dx: lineWidth / 2, dy: lineWidth / 2), transform: nil)
            ring.fillColor = nil
            ring.lineWidth = lineWidth
            ring.lineCap = .round
            ring.strokeEnd = 0.7
            let turn = CABasicAnimation(keyPath: "transform.rotation.z")
            turn.fromValue = 0
            turn.toValue = -2 * Double.pi
            turn.duration = 1
            turn.repeatCount = .infinity
            turn.isRemovedOnCompletion = false
            // It may turn for as long as a command runs, so it does not need every frame of a 120 Hz screen.
            turn.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 60, preferred: 30)
            ring.add(turn, forKey: "turn")
            layer?.addSublayer(ring)
        }
        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); sharpen() }
        override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); sharpen() }
        private func sharpen() { ring.contentsScale = window?.backingScaleFactor ?? 2 }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
