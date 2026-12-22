import Foundation
import IOKit.hid
import IOKit.hidsystem

/// The keys for volume and brightness. macOS shows a pop-up of its own as soon as it gets one of them, so while the
/// island takes care of them, they turn into function keys that nobody has.
public enum LevelKey: Int, CaseIterable, Sendable {
    case mute, volumeDown, volumeUp, brightnessDown, brightnessUp

    public static let volume: Set<LevelKey> = [.mute, .volumeDown, .volumeUp]
    public static let brightness: Set<LevelKey> = [.brightnessDown, .brightnessUp]

    /// What keyboards send: page and usage in one number. The built-in keyboard has its own for brightness, on page
    /// 0xFF, as `FnFunctionUsageMap` in ioreg tells. Apple's loose keyboards use page 0xFF01.
    public var usages: [Int] {
        switch self {
        case .mute: [0xC_0000_00E2]
        case .volumeDown: [0xC_0000_00EA]
        case .volumeUp: [0xC_0000_00E9]
        case .brightnessDown: [0xFF_0000_0005, 0xFF01_0000_0021, 0xC_0000_0070]
        case .brightnessUp: [0xFF_0000_0004, 0xFF01_0000_0020, 0xC_0000_006F]
        }
    }

    /// F16 up to and including F20.
    public var standIn: Int { 0x7_0000_006B + rawValue }
    /// The same keys, as the rest of macOS numbers them.
    public var keyCode: UInt32 { [106, 64, 79, 80, 90][rawValue] }
}

/// Which key does the work of which other one. macOS keeps such a list for every keyboard, until it restarts.
public enum KeyMap {
    public typealias Pair = [String: Int]
    static let source = "HIDKeyboardModifierMappingSrc", target = "HIDKeyboardModifierMappingDst"

    /// What this app added, however it got there.
    static func isOurs(_ pair: Pair) -> Bool {
        LevelKey.allCases.contains { $0.usages.contains(pair[source] ?? 0) && $0.standIn == pair[target] }
    }

    /// The list with only these keys of ours in it. What someone set up for themselves stays, also for the same key.
    public static func with(_ keys: Set<LevelKey>, in list: [Pair]) -> [Pair] {
        let theirs = list.filter { !isOurs($0) }, taken = Set(theirs.compactMap { $0[source] })
        let ours = LevelKey.allCases.filter(keys.contains).flatMap { key in
            key.usages.filter { !taken.contains($0) }.map { [source: $0, target: key.standIn] }
        }
        return theirs + ours
    }
}

/// Changes those lists, on every keyboard there is. That needs no permission: it says nothing about what is typed.
public enum Keyboards {
    private static let name = "UserKeyMapping" as CFString

    /// - Returns: how many keyboards have it now.
    @discardableResult
    public static func turn(_ keys: Set<LevelKey>) -> Int {
        let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
        var count = 0
        for service in IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] ?? [] {
            guard IOHIDServiceClientConformsTo(service, UInt32(kHIDPage_GenericDesktop), UInt32(kHIDUsage_GD_Keyboard)) != 0
                || IOHIDServiceClientConformsTo(service, UInt32(kHIDPage_Consumer), UInt32(kHIDUsage_Csmr_ConsumerControl)) != 0 else { continue }
            let now = list(service), wanted = KeyMap.with(keys, in: now)
            if now == wanted || IOHIDServiceClientSetProperty(service, name, wanted as CFArray) { count += keys.isEmpty ? 0 : 1 }
        }
        return count
    }

    /// Whether any keyboard still has a key of ours.
    public static var isTurned: Bool {
        let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
        return (IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] ?? []).contains { list($0).contains(where: KeyMap.isOurs) }
    }

    private static func list(_ service: IOHIDServiceClient) -> [KeyMap.Pair] {
        IOHIDServiceClientCopyProperty(service, name) as? [KeyMap.Pair] ?? []
    }

    /// For the helper: waits until the app is gone, however that happens, and then gives the keys back.
    public static func giveBack(after process: pid_t) -> Never {
        let queue = kqueue()
        func watch(_ id: Int, _ filter: Int32, _ note: UInt32 = 0) -> Bool {
            var wanted = Darwin.kevent(ident: UInt(id), filter: Int16(filter), flags: UInt16(EV_ADD), fflags: note, data: 0, udata: nil)
            return kevent(queue, &wanted, 1, nil, 0, nil) == 0
        }
        // Logging out ends the helper too. It still has time for this one thing.
        for number in [SIGTERM, SIGINT, SIGHUP] {
            signal(number, SIG_IGN)
            _ = watch(Int(number), EVFILT_SIGNAL)
        }
        // This fails when the app is already gone. Then there is nothing to wait for.
        if watch(Int(process), EVFILT_PROC, NOTE_EXIT) {
            var event = Darwin.kevent()
            while kevent(queue, nil, 0, &event, 1, nil) == -1, errno == EINTR {}
        }
        turn([])
        exit(0)
    }
}

/// Steps of a sixteenth, as macOS does it, and with Option and Shift a quarter of that.
public enum LevelStep {
    public static func next(_ level: Double, up: Bool, fine: Bool = false) -> Double {
        let steps: Double = fine ? 64 : 16
        // From somewhere in between, to the next whole step in that direction. A device that knows only so many levels
        // never tells exactly where it is, and must not get stuck on that.
        let place = level * steps, nearest = place.rounded()
        let from = abs(place - nearest) < 0.3 ? nearest : up ? place.rounded(.down) : place.rounded(.up)
        return min(1, max(0, (from + (up ? 1 : -1)) / steps))
    }
}
