import Foundation

/// How well words can be read on what is behind them, as WCAG counts it: from 1 to 21. For words it takes 4.5.
public enum Contrast {
    public typealias RGB = (red: Double, green: Double, blue: Double)

    /// - Parameter color: in sRGB, from 0 to 1.
    public static func luminance(_ color: RGB) -> Double {
        func linear(_ x: Double) -> Double { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(color.red) + 0.7152 * linear(color.green) + 0.0722 * linear(color.blue)
    }

    public static func ratio(_ a: RGB, _ b: RGB) -> Double {
        let a = luminance(a), b = luminance(b)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// What is left of a color that is partly see-through.
    public static func mix(_ color: RGB, _ opacity: Double, over other: RGB) -> RGB {
        func mix(_ a: Double, _ b: Double) -> Double { a * opacity + b * (1 - opacity) }
        return (mix(color.red, other.red), mix(color.green, other.green), mix(color.blue, other.blue))
    }
}
