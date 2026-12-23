import AppKit
import Carbon.HIToolbox
import EilandCore

/// Keys that open the island, for whoever would rather not reach for the pointer. Off until someone chooses one.
enum Shortcut: String, CaseIterable {
    case controlOption, controlOptionCommand, optionCommand

    var title: String {
        switch self {
        case .controlOption: "⌃⌥E"
        case .controlOptionCommand: "⌃⌥⌘E"
        case .optionCommand: "⌥⌘E"
        }
    }
    fileprivate var modifiers: Int {
        switch self {
        case .controlOption: controlKey | optionKey
        case .controlOptionCommand: controlKey | optionKey | cmdKey
        case .optionCommand: optionKey | cmdKey
        }
    }
}

/// Catches those keys without any permission. The keys that work in the open island are only taken while it was opened
/// this way: the app in which someone types keeps everything else, and gets these back as soon as the island closes.
@MainActor
final class ShortcutKeys {
    enum Key: UInt32, CaseIterable {
        case open = 1, left, right, press, close
        /// Only on the page with choices.
        case up, down, tab, back
        fileprivate var code: Int {
            switch self {
            case .open: kVK_ANSI_E
            case .left: kVK_LeftArrow
            case .right: kVK_RightArrow
            case .press: kVK_Space
            case .close: kVK_Escape
            case .up: kVK_UpArrow
            case .down: kVK_DownArrow
            case .tab, .back: kVK_Tab
            }
        }
    }

    var onKey: (Key) -> Void = { _ in }
    /// When one of our own keys was last touched. nil while one is down.
    private var lastTouch: Date? = .distantPast
    /// Replaceable, for a test. macOS tells when a key was last pressed, not which one.
    var sinceAnyKey: () -> TimeInterval = { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) }

    /// Someone went on with typing. Then a space is a space again, and not the button of the island.
    var isTypingElsewhere: Bool {
        guard let lastTouch else { return false }
        return Date(timeIntervalSinceNow: -sinceAnyKey()).timeIntervalSince(lastTouch) > 0.05
    }

    func touched(_ key: Key, down: Bool) {
        lastTouch = down ? nil : Date()
        if down { onKey(key) }
    }
    private var keys: [Key: EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?
    /// Escape is only here for something that is being dragged.
    private var borrowsEscape = false
    private static let signature: OSType = 0x4549_4C53

    /// Replaceable, because a test must stay away from the keyboard of whoever is working on this Mac.
    var register: (Key, Int) -> EventHotKeyRef? = { key, modifiers in
        var reference: EventHotKeyRef?
        let id = EventHotKeyID(signature: ShortcutKeys.signature, id: key.rawValue)
        return RegisterEventHotKey(UInt32(key.code), UInt32(modifiers), id, GetEventDispatcherTarget(), 0, &reference) == noErr ? reference : nil
    }

    var unregister: (EventHotKeyRef) -> Void = { UnregisterEventHotKey($0) }
    /// Hears when the keys of the open island are taken and given back.
    var takesOver: (Bool) -> Void = { _ in }

    /// False when macOS does not want to give the keys away.
    @discardableResult
    func listen(for shortcut: Shortcut?) -> Bool {
        release([.open])
        guard let shortcut else { return true }
        install()
        keys[.open] = register(.open, shortcut.modifiers)
        return keys[.open] != nil
    }

    func takeOver(_ on: Bool) {
        takesOver(on)
        // The release of a key that is given back never comes.
        if !on { lastTouch = Date() }
        let inside: [Key] = [.left, .right, .press, .close]
        // Always all of them, also when macOS did not want to give one away.
        release(inside)
        borrowsEscape = false
        guard on else { return }
        for key in inside { keys[key] = register(key, 0) }
    }

    /// The keys that walk through the choices on a page, on top of the others.
    func takeSteps(_ on: Bool) {
        let steps: [Key] = [.up, .down, .tab, .back]
        guard on != steps.contains(where: { keys[$0] != nil }) else { return }
        release(steps)
        if on { for key in steps { keys[key] = register(key, key == .back ? shiftKey : 0) } } else { lastTouch = Date() }
    }

    /// Escape alone, for as long as a drag takes. Not when it is taken already.
    func takeEscape(_ on: Bool) {
        if on, keys[.close] == nil {
            install()
            borrowsEscape = true
            keys[.close] = register(.close, 0)
        } else if !on, borrowsEscape {
            borrowsEscape = false
            lastTouch = Date()
            release([.close])
        }
    }

    private func release(_ some: [Key]) {
        for key in some { if let reference = keys.removeValue(forKey: key) { unregister(reference) } }
    }

    private func install() {
        guard handler == nil else { return }
        let kinds = [kEventHotKeyPressed, kEventHotKeyReleased].map { EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0)) }
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            // The keys for volume and brightness come by here as well.
            guard id.signature == ShortcutKeys.signature, let key = Key(rawValue: id.id) else { return OSStatus(eventNotHandledErr) }
            let me = Unmanaged<ShortcutKeys>.fromOpaque(context).takeUnretainedValue()
            let down = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            MainActor.assumeIsolated { me.touched(key, down: down) }
            return noErr
        }, kinds.count, kinds, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
}
