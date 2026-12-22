import AppKit
import Carbon.HIToolbox
import EilandCore

/// Takes over the keys for volume and brightness, so that macOS has no reason to show its own pop-up. A helper
/// watches this app and gives the keys back when it is gone, also after a crash.
@MainActor
final class LevelKeyboard {
    /// - fine: with Option and Shift, for small steps.
    var onKey: (_ key: LevelKey, _ fine: Bool, _ shift: Bool) -> Void = { _, _, _ in }
    /// Only Option goes to the settings, as macOS has it.
    var onSettings: (LevelKey) -> Void = { _ in }
    /// The keys are about to go out, or have come back.
    var onTurn: (Bool) -> Void = { _ in }
    private(set) var keys: Set<LevelKey> = []
    private var hotKeys: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    private var helper: Process?
    private var repeating: Task<Void, Never>?

    /// Replaceable, because a test must stay away from the keyboard of whoever is working on this Mac.
    var turn: (Set<LevelKey>) -> Int = { Keyboards.turn($0) }
    var register: (LevelKey) -> Bool = { _ in false }
    var startHelper: () -> Process? = {
        let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/eiland")
        let built = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("EilandCLI")
        guard let tool = [bundled, built].compactMap({ $0 }).first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) else { return nil }
        let process = Process()
        process.executableURL = tool
        process.arguments = ["give-back-keys", String(getpid())]
        process.standardInput = FileHandle.nullDevice
        return (try? process.run()) == nil ? nil : process
    }

    private static let signature: OSType = 0x4549_4C44
    private static let modifiers = [0, shiftKey, controlKey, cmdKey, optionKey, optionKey | shiftKey]

    init() { register = { [weak self] in self?.hotKey($0) ?? false } }

    /// - Returns: false when it cannot be done safely. Then the keys stay what they were.
    @discardableResult
    func start(_ wanted: Set<LevelKey>) -> Bool {
        if wanted == keys, !keys.isEmpty { return true }
        stop()
        guard !wanted.isEmpty else { return false }
        listen()
        // First everything that catches the keys, and only then the keys themselves.
        let caught = wanted.filter(register)
        guard !caught.isEmpty, let helper = startHelper() else { stop(); return false }
        self.helper = helper
        helper.terminationHandler = { [weak self] gone in
            Task { @MainActor in
                // Someone ended the helper, and it gave the keys back.
                guard let self, self.helper === gone else { return }
                self.stop()
            }
        }
        onTurn(true)
        guard turn(caught) > 0 else { stop(); return false }
        keys = caught
        return true
    }

    func stop() {
        repeating?.cancel()
        let helper = helper
        self.helper = nil
        if !keys.isEmpty || helper != nil { _ = turn([]); onTurn(false) }
        keys = []
        hotKeys.forEach { UnregisterEventHotKey($0) }
        hotKeys = []
        // The keys are back already. A helper that would do that once more could undo what starts right after this.
        if let helper, helper.isRunning { kill(helper.processIdentifier, SIGKILL) }
    }

    /// A keyboard that connects, or wakes up, starts with the keys it came with.
    func refresh() { if !keys.isEmpty { _ = turn(keys) } }

    // MARK: Catching the keys

    private func hotKey(_ key: LevelKey) -> Bool {
        var plain = false
        for (index, modifier) in Self.modifiers.enumerated() {
            var reference: EventHotKeyRef?
            let id = EventHotKeyID(signature: Self.signature, id: UInt32(key.rawValue * 8 + index))
            // Not every combination is allowed on every macOS. Without modifiers it has to work.
            guard RegisterEventHotKey(key.keyCode, UInt32(modifier), id, GetEventDispatcherTarget(), 0, &reference) == noErr, let reference else { continue }
            hotKeys.append(reference)
            if index == 0 { plain = true }
        }
        return plain
    }

    /// At the dispatcher, before anything else gets to see it, so that it also works while a menu is open.
    private func listen() {
        guard handler == nil else { return }
        let kinds = [kEventHotKeyPressed, kEventHotKeyReleased].map { EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0)) }
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard id.signature == LevelKeyboard.signature else { return OSStatus(eventNotHandledErr) }
            let keyboard = Unmanaged<LevelKeyboard>.fromOpaque(context).takeUnretainedValue()
            let down = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            MainActor.assumeIsolated { keyboard.pressed(Int(id.id), down: down) }
            return noErr
        }, kinds.count, kinds, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    /// A held key goes on by itself, at the pace that is set for the keyboard.
    func pressed(_ id: Int, down: Bool) {
        repeating?.cancel()
        guard down, let key = LevelKey(rawValue: id / 8), Self.modifiers.indices.contains(id % 8) else { return }
        let modifier = Self.modifiers[id % 8]
        if modifier == optionKey { return onSettings(key) }
        let fine = modifier == optionKey | shiftKey, shift = modifier == shiftKey
        onKey(key, fine, shift)
        guard key != .mute else { return }
        repeating = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0.2, NSEvent.keyRepeatDelay)))
            // Never longer than it takes to go all the way, should the release get lost.
            for _ in 0..<(fine ? 64 : 16) {
                guard !Task.isCancelled, let self else { return }
                self.onKey(key, fine, shift)
                try? await Task.sleep(for: .seconds(max(0.05, NSEvent.keyRepeatInterval)))
            }
        }
    }
}
