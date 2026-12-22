import AppKit
import IOKit
import IOKit.hid

/// Notices a Bluetooth keyboard, mouse, trackpad or game controller that connects. It only sees that there is a
/// device, never what is typed on it, so it needs no permission.
@MainActor
final class AccessoryMonitor {
    var onConnected: (_ name: String, _ symbol: String) -> Void = { _, _ in }
    /// Any input device at all, also what is no news.
    var onAnything: () -> Void = {}
    private var port: IONotificationPortRef?
    private var iterator: io_iterator_t = 0
    /// After waking, everything connects again by itself. Nobody needs to hear that.
    private var quietUntil = Date.distantPast
    private var observer: Any?
    /// One keyboard shows up as several devices.
    private var announced: [String: Date] = [:]

    func start() {
        guard port == nil, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        self.port = port
        IONotificationPortSetDispatchQueue(port, .main)
        observer = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.quietUntil = Date().addingTimeInterval(20) }
        }
        let me = Unmanaged.passUnretained(self).toOpaque()
        IOServiceAddMatchingNotification(port, kIOFirstMatchNotification, IOServiceMatching(kIOHIDDeviceKey), { context, iterator in
            let monitor = Unmanaged<AccessoryMonitor>.fromOpaque(context!).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.arrived(iterator, tell: true) }
        }, me, &iterator)
        // What was connected already. Reading it also arms the notification.
        arrived(iterator, tell: false)
    }

    private func arrived(_ iterator: io_iterator_t, tell: Bool) {
        if tell { onAnything() }
        while case let device = IOIteratorNext(iterator), device != 0 {
            defer { IOObjectRelease(device) }
            func read(_ key: String) -> Any? { IORegistryEntryCreateCFProperty(device, key as CFString, nil, 0)?.takeRetainedValue() }
            guard tell, Date() >= quietUntil, let transport = read(kIOHIDTransportKey) as? String, transport.hasPrefix("Bluetooth"),
                  let name = read(kIOHIDProductKey) as? String, read(kIOHIDPrimaryUsagePageKey) as? Int == kHIDPage_GenericDesktop,
                  let symbol = Self.symbol(name: name, usage: read(kIOHIDPrimaryUsageKey) as? Int ?? 0) else { continue }
            if let last = announced[name], Date().timeIntervalSince(last) < 10 { continue }
            announced[name] = Date()
            onConnected(name, symbol)
        }
    }

    /// nil for anything else that calls itself an input device, such as the buttons on headphones.
    static func symbol(name: String, usage: Int) -> String? {
        switch usage {
        case kHIDUsage_GD_Keyboard, kHIDUsage_GD_Keypad: "keyboard.fill"
        case kHIDUsage_GD_Mouse, kHIDUsage_GD_Pointer: name.lowercased().contains("trackpad") ? "rectangle.and.hand.point.up.left.fill" : "computermouse.fill"
        case kHIDUsage_GD_GamePad, kHIDUsage_GD_Joystick, kHIDUsage_GD_MultiAxisController: "gamecontroller.fill"
        default: nil
        }
    }
}
