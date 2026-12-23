import CoreGraphics
import Foundation

/// The brightness of the screen. There is no public way to change it on a Mac with Apple silicon, so this uses the
/// one that macOS has itself. When that is gone one day, the keys for brightness simply stay with macOS.
@MainActor
final class Backlight {
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias Can = @convention(c) (CGDirectDisplayID) -> Bool
    private static let library = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)

    private static func function<T>(_ name: String, _ type: T.Type) -> T? {
        library.flatMap { dlsym($0, name) }.map { unsafeBitCast($0, to: type) }
    }
    private let get = function("DisplayServicesGetBrightness", Get.self)
    private let set = function("DisplayServicesSetBrightness", Set.self)
    private let can = function("DisplayServicesCanChangeBrightness", Can.self)

    /// The screen of the Mac itself, or else the main one, if it can be changed at all.
    private var display: CGDirectDisplayID? {
        guard let can, get != nil, set != nil else { return nil }
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), count: UInt32 = 0
        guard CGGetActiveDisplayList(16, &ids, &count) == .success else { return nil }
        let active = ids.prefix(Int(count))
        return (active.filter { CGDisplayIsBuiltin($0) != 0 } + [CGMainDisplayID()]).first { can($0) }
    }

    /// Replaceable, because a test must not change the screen of the Mac it runs on.
    var read: () -> Double? = { nil }
    var write: (Double) -> Bool = { _ in false }

    init() {
        read = { [weak self] in self?.measured }
        write = { [weak self] in self?.set(to: $0) ?? false }
    }

    var isAdjustable: Bool { level != nil }
    var level: Double? { read() }
    /// - Returns: false when the screen did not take it.
    func change(to level: Double) -> Bool { write(level) }

    private var measured: Double? {
        guard let display, let get else { return nil }
        var value: Float = 0
        return get(display, &value) == 0 && (0...1).contains(value) ? Double(value) : nil
    }

    private func set(to level: Double) -> Bool {
        guard let display, let set else { return false }
        return set(display, Float(level)) == 0
    }
}
