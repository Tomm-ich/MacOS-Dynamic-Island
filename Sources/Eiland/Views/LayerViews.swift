import AppKit
import SwiftUI

/// Dancing bars next to the music. Core Animation runs them, so they cost the app no work per frame.
struct Visualizer: NSViewRepresentable {
    var color: Color
    var playing: Bool

    func makeNSView(context: Context) -> BarsView { BarsView() }
    func updateNSView(_ view: BarsView, context: Context) {
        view.update(color: NSColor(color), playing: playing, still: context.environment.accessibilityReduceMotion)
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: BarsView, context: Context) -> CGSize? {
        CGSize(width: 18, height: 16)
    }

    final class BarsView: NSView {
        private let bars = (0..<5).map { _ in CALayer() }
        private var state: [Bool] = []

        init() {
            super.init(frame: CGRect(x: 0, y: 0, width: 18, height: 16))
            wantsLayer = true
            for (i, bar) in bars.enumerated() {
                bar.frame = CGRect(x: CGFloat(i) * 3.8, y: 0, width: 2.4, height: 16)
                bar.cornerRadius = 1.2
                layer?.addSublayer(bar)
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
            for (i, bar) in bars.enumerated() {
                let height = bar.presentation()?.value(forKeyPath: "transform.scale.y")
                bar.removeAllAnimations()
                let rest = playing && still ? [0.4, 0.8, 0.55, 0.9, 0.45][i] : 0.18
                bar.setValue(rest, forKeyPath: "transform.scale.y")
                guard playing, !still else {
                    // Sink to rest from wherever the bar is.
                    let settle = CABasicAnimation(keyPath: "transform.scale.y")
                    settle.fromValue = height
                    settle.duration = 0.25
                    settle.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    bar.add(settle, forKey: "settle")
                    continue
                }
                let dance = CAKeyframeAnimation(keyPath: "transform.scale.y")
                let peak = [0.6, 0.95, 0.75, 1.0, 0.55][i]
                var values = (0..<9).map { _ in Double.random(in: 0.2...1) * peak }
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
