import AppKit
import Carbon.HIToolbox

/// ⌃⌥K from any app. Carbon is old, but it is the one way that needs no Accessibility permission.
@MainActor
final class HotKey {
    static let label = "⌃⌥K"
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: @MainActor () -> Void

    init(action: @escaping @MainActor () -> Void) { self.action = action }

    /// False when another app already owns the combination.
    @discardableResult
    func enable() -> Bool {
        guard key == nil else { return true }
        if handler == nil {
            var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
                guard let context else { return noErr }
                let hotKey = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
                MainActor.assumeIsolated { hotKey.action() }
                return noErr
            }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }
        return RegisterEventHotKey(UInt32(kVK_ANSI_K), UInt32(controlKey | optionKey),
                                   EventHotKeyID(signature: 0x45_49_4C_44, id: 1), GetApplicationEventTarget(), 0, &key) == noErr
    }

    func disable() {
        if let key { UnregisterEventHotKey(key) }
        key = nil
    }
}
