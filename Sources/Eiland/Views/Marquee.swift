import AppKit
import SwiftUI

/// One line of white text that glides past when it does not fit, with soft edges. Stands still when it fits,
/// and shortens the text instead when the user asked macOS for less motion.
struct Marquee: View {
    var text: String
    var font: NSFont
    var opacity: Double = 1

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var width: CGFloat = 0

    private var textWidth: CGFloat { ceil((text as NSString).size(withAttributes: [.font: font]).width) }
    private var overflows: Bool { width > 0 && textWidth > width + 1 && !reduceMotion }

    /// Hebrew and Arabic begin on the right.
    static func startsRight(_ text: String) -> Bool {
        let first = text.unicodeScalars.first { scalar in
            switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: true
            default: false
            }
        }
        guard let first else { return false }
        return (0x0590...0x08FF).contains(first.value) || (0xFB1D...0xFDFF).contains(first.value) || (0xFE70...0xFEFC).contains(first.value)
    }

    var body: some View {
        // This line claims the height and as much of the width as there is; the moving copy is drawn over it.
        Text(text).font(Font(font as CTFont)).lineLimit(1).dimmed(opacity)
            .opacity(overflows ? 0 : 1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .overlay {
                if overflows {
                    Gliding(text: text, font: font, textWidth: textWidth,
                            opacity: contrast == .increased ? max(0.85, opacity) : opacity)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
    }
}

/// Core Animation moves the text, so it costs the app no work per frame.
private struct Gliding: NSViewRepresentable {
    var text: String
    var font: NSFont
    var textWidth: CGFloat
    var opacity: Double

    func makeNSView(context: Context) -> LineView { LineView() }
    func updateNSView(_ view: LineView, context: Context) {
        view.show(text, font: font, width: textWidth, color: .white.withAlphaComponent(opacity))
    }

    final class LineView: NSView {
        private let strip = CALayer()
        private let copies = [CALayer(), CALayer()]
        private let fade = CAGradientLayer()
        private var shown: [AnyHashable] = []
        private var line = NSAttributedString()
        private var textWidth: CGFloat = 0

        private let gap: CGFloat = 44
        private let speed: CGFloat = 28
        private let rest: Double = 2.2

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            copies.forEach(strip.addSublayer)
            layer?.addSublayer(strip)
            fade.startPoint = CGPoint(x: 0, y: 0.5)
            fade.endPoint = CGPoint(x: 1, y: 0.5)
            layer?.mask = fade
        }
        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func layout() { super.layout(); arrange() }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); draw() }
        override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); draw() }

        /// As a picture: a CATextLayer draws its letters thinner than the text around it.
        private func draw() {
            guard bounds.height > 0, line.length > 0 else { return }
            let line = line
            let image = NSImage(size: CGSize(width: textWidth + 2, height: bounds.height), flipped: false) { rect in
                line.draw(with: rect, options: .usesLineFragmentOrigin)
                return true
            }
            let scale = window?.backingScaleFactor ?? 2
            for copy in copies {
                copy.contentsScale = scale
                copy.contents = image.layerContents(forContentsScale: scale)
            }
        }

        func show(_ text: String, font: NSFont, width: CGFloat, color: NSColor) {
            let new: [AnyHashable] = [text, font, color]
            guard new != shown else { return }
            shown = new
            textWidth = width
            line = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
            arrange()
        }

        private func arrange() {
            guard bounds.width > 0, textWidth > 0 else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            strip.frame = bounds
            // The first copy shows its beginning, wherever that is, and the second one comes after its end.
            let mirrored = Marquee.startsRight(line.string), side: CGFloat = mirrored ? -1 : 1
            for (i, copy) in copies.enumerated() {
                copy.frame = CGRect(x: (mirrored ? bounds.width - textWidth : 0) + side * CGFloat(i) * (textWidth + gap), y: 0, width: textWidth + 2, height: bounds.height)
            }
            fade.frame = bounds
            fade.startPoint.x = mirrored ? 1 : 0
            fade.endPoint.x = mirrored ? 0 : 1
            fade.locations = [0, NSNumber(value: 10 / bounds.width), NSNumber(value: 1 - 18 / bounds.width), 1]
            let black = CGColor.black, clear = CGColor.clear
            // At rest the first letter is fully visible.
            let still = [black, black, black, clear], moving = [clear, black, black, clear]
            fade.colors = still
            draw()
            CATransaction.commit()

            let distance = textWidth + gap
            let round = rest + distance / speed
            let glide = CAKeyframeAnimation(keyPath: "transform.translation.x")
            glide.values = [0, 0, -distance * side]
            glide.keyTimes = [0, NSNumber(value: rest / round), 1]
            let dim = CAKeyframeAnimation(keyPath: "colors")
            dim.values = [still, still, moving, moving, still]
            dim.keyTimes = [0, rest / round, (rest + 0.3) / round, 1 - 0.3 / round, 1].map { NSNumber(value: $0) }
            for animation in [glide, dim] {
                animation.duration = round
                animation.repeatCount = .infinity
                animation.isRemovedOnCompletion = false
                animation.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            }
            strip.add(glide, forKey: "glide")
            fade.add(dim, forKey: "dim")
        }
    }
}
