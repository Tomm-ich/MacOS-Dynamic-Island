// Draws the app icon: the island above a sunset, in every size an .icns needs.
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func draw(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(pixels) / 1024
    let plate = CGRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let shape = NSBezierPath(roundedRect: plate, xRadius: 185 * s, yRadius: 185 * s)
    NSGradient(colors: [NSColor(srgbRed: 0.10, green: 0.12, blue: 0.38, alpha: 1),
                        NSColor(srgbRed: 0.55, green: 0.24, blue: 0.62, alpha: 1),
                        NSColor(srgbRed: 1.00, green: 0.55, blue: 0.35, alpha: 1)])!.draw(in: shape, angle: -90)
    let pill = CGRect(x: 232 * s, y: 560 * s, width: 430 * s, height: 150 * s)
    let drop = CGRect(x: 690 * s, y: 560 * s, width: 150 * s, height: 150 * s)
    NSColor.black.setFill()
    NSBezierPath(roundedRect: pill, xRadius: 75 * s, yRadius: 75 * s).fill()
    NSBezierPath(ovalIn: drop).fill()
    let heights: [CGFloat] = [34, 62, 46, 74, 40]
    NSColor(srgbRed: 0.35, green: 0.95, blue: 0.60, alpha: 1).setFill()
    for (i, h) in heights.enumerated() {
        let bar = CGRect(x: (516 + CGFloat(i) * 22) * s, y: (635 - h / 2) * s, width: 12 * s, height: h * s)
        NSBezierPath(roundedRect: bar, xRadius: 6 * s, yRadius: 6 * s).fill()
    }
    NSColor.white.setFill()
    NSBezierPath(roundedRect: CGRect(x: 268 * s, y: 597 * s, width: 76 * s, height: 76 * s), xRadius: 20 * s, yRadius: 20 * s).fill()
    let ring = NSBezierPath()
    ring.appendArc(withCenter: CGPoint(x: drop.midX, y: drop.midY), radius: 42 * s, startAngle: 90, endAngle: -160, clockwise: true)
    ring.lineWidth = 14 * s
    ring.lineCapStyle = .round
    NSColor.orange.setStroke()
    ring.stroke()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: folder.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: folder.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
