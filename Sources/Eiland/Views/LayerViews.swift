import AppKit
import SwiftUI

/// Dancing bars next to the music. Core Animation runs them, so they cost the app no work per frame.
struct Visualizer: NSViewRepresentable {
    var color: Color
    var playing: Bool
    /// For the open player.
    var large = false

    func makeNSView(context: Context) -> BarsView { BarsView(large: large) }
    func updateNSView(_ view: BarsView, context: Context) {
        view.update(color: NSColor(color), playing: playing, still: context.environment.accessibilityReduceMotion)
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: BarsView, context: Context) -> CGSize? { nsView.size }

    final class BarsView: NSView {
        let size: CGSize
        private let bars = (0..<6).map { _ in CALayer() }
        private var state: [Bool] = []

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
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func update(color: NSColor, playing: Bool, still: Bool) {
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.4)
            bars.forEach { $0.backgroundColor = color.cgColor }
            CATransaction.commit()
            guard state != [playing, still] else { return }
            state = [playing, still]
            // The height itself and not a scale, which would flatten the round ends.
            let key = "bounds.size.height", dot = bars[0].bounds.width
            for (i, bar) in bars.enumerated() {
                let height = bar.presentation()?.bounds.height
                let peak = [0.4, 0.7, 1, 0.62, 0.86, 0.42][i] * size.height
                bar.removeAllAnimations()
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                // Paused, a row of dots.
                bar.bounds.size.height = playing && still ? peak : dot
                CATransaction.commit()
                guard playing, !still else {
                    // Sink to rest from wherever the bar is.
                    let settle = CABasicAnimation(keyPath: key)
                    settle.fromValue = height
                    settle.duration = 0.25
                    settle.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    bar.add(settle, forKey: "settle")
                    continue
                }
                let dance = CAKeyframeAnimation(keyPath: key)
                var values = (0..<9).map { _ in max(dot, Double.random(in: 0.25...1) * peak) }
                values.append(values[0])
                dance.values = values
                dance.calculationMode = .cubic
                dance.duration = 2.1 + Double(i) * 0.23
                dance.repeatCount = .infinity
                dance.isRemovedOnCompletion = false
                // Smooth enough for bars this small, and it lets a 120 Hz screen slow down.
                dance.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 30, preferred: 24)
                bar.add(dance, forKey: "dance")
            }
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
