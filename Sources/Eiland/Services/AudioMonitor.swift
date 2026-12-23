import AudioToolbox
import CoreAudio
import EilandCore
import Foundation
import Observation

/// Notices when AirPods or another wireless device connects, when sound moves to it, and when the sound goes off.
@MainActor @Observable
final class AudioMonitor {
    private(set) var outputName = ""
    /// Of the headphones in use, as it was when the island was last opened.
    private(set) var outputBattery: Int?
    private(set) var outputSymbol = "speaker.wave.2.fill"
    @ObservationIgnored var onConnected: (_ name: String, _ symbol: String, _ airPlay: Bool) -> Void = { _, _, _ in }
    @ObservationIgnored var onMute: (Bool) -> Void = { _ in }
    @ObservationIgnored private var current: AudioObjectID = 0
    @ObservationIgnored private var muted: Bool?
    @ObservationIgnored var output: () -> AudioObjectID? = { AudioProperty.system(kAudioHardwarePropertyDefaultOutputDevice).uint32() }
    /// The volume went up or down, whoever did it.
    @ObservationIgnored var onVolume: () -> Void = {}
    @ObservationIgnored private var watchedForMute: Set<AudioObjectID> = []
    /// What to go back to on a device without a mute of its own.
    @ObservationIgnored private var beforeMute: Double?
    /// Replaceable, because a test must not turn off the sound of the Mac it runs on. nil: cannot be muted.
    @ObservationIgnored var isMuted: (AudioObjectID) -> Bool? = {
        AudioProperty($0, kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput).uint32().map { $0 == 1 }
    }
    @ObservationIgnored private var connected: Set<AudioObjectID> = []
    @ObservationIgnored private var announced: [String: Date] = [:]
    /// Replaceable, because a test cannot conjure up a real Bluetooth device.
    @ObservationIgnored var isWireless: (AudioObjectID) -> Bool = {
        let transport = AudioProperty($0, kAudioDevicePropertyTransportType).uint32()
        return transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
    }

    func start() {
        connected = wirelessOutputs()
        outputChanged(announce: false)
        // Connecting does not always move the sound: whoever is in a call may want to keep the speakers.
        AudioProperty.system(kAudioHardwarePropertyDevices).listen { [weak self] in self?.devicesChanged() }
        AudioProperty.system(kAudioHardwarePropertyDefaultOutputDevice).listen { [weak self] in self?.outputChanged(announce: true) }
    }

    /// AirPods show up twice, as headphones and as a microphone. Only the first counts.
    private func wirelessOutputs() -> Set<AudioObjectID> {
        Set(AudioProperty.system(kAudioHardwarePropertyDevices).objects().filter {
            isWireless($0) && !AudioProperty($0, kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeOutput).objects().isEmpty
        })
    }

    private func devicesChanged() {
        let now = wirelessOutputs()
        let new = now.subtracting(connected)
        connected = now
        new.forEach(announce)
    }

    func outputChanged(announce tell: Bool) {
        guard let device = output(), device != current else { return }
        current = device
        beforeMute = nil
        outputName = Self.name(device)
        outputBattery = nil
        outputSymbol = symbol(device)
        // Another device has its own mute. That is no news about the sound.
        muted = isMuted(device)
        if watchedForMute.insert(device).inserted {
            AudioProperty(device, kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput).listen { [weak self] in self?.muteChanged() }
            Self.volume(device).listen { [weak self] in self?.onVolume() }
        }
        if tell, isWireless(device) || Self.isAirPlay(device) { announce(device) }
    }

    func muteChanged() {
        guard let now = isMuted(current), now != muted else { return }
        let before = muted
        muted = now
        if before != nil { onMute(now) }
    }

    // MARK: Changing the volume

    /// Left and right together, as the menu bar has it.
    private static func volume(_ device: AudioObjectID) -> AudioProperty {
        AudioProperty(device, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: kAudioObjectPropertyScopeOutput)
    }

    /// Replaceable, because a test must not change the sound of the Mac it runs on.
    @ObservationIgnored var readVolume: (AudioObjectID) -> Double? = { device in
        AudioMonitor.volume(device).isSettable ? AudioMonitor.volume(device).float().map(Double.init) : nil
    }
    @ObservationIgnored var writeVolume: (AudioObjectID, Double) -> Bool = { AudioMonitor.volume($0).set(Float($1)) }
    @ObservationIgnored var writeMute: (AudioObjectID, Bool) -> Bool = {
        AudioProperty($0, kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput).set(UInt32($1 ? 1 : 0))
    }

    var isAdjustable: Bool { readVolume(current) != nil }

    /// While a key is held. Sound that has moved to another device in the meantime must not get the level of this one.
    func glide(to level: Double) -> Bool { output() == current && writeVolume(current, level) }

    /// How it is at this level, where a held key brought it.
    func level(at value: Double) -> Level { face(value, muted: value == 0 || (isMuted(current) ?? (beforeMute != nil))) }

    /// Speakers say how loud with their waves. Headphones are easier to recognize as themselves.
    private func face(_ level: Double?, muted: Bool, before: Double? = nil) -> Level {
        Level(symbol: muted ? "speaker.slash.fill" : isWireless(current) ? outputSymbol : "speaker.wave.3.fill", value: level, off: muted, before: before)
    }

    /// Does what the key says, and tells how it is after that. Without a level the device cannot be changed from here.
    /// - Parameter known: where this device is, or will be in a moment. Right after a change it may still tell something else.
    func press(_ key: LevelKey, fine: Bool, from known: Double? = nil) -> Level {
        var known = known
        // Sound can move to another device at any moment.
        if output() != current { outputChanged(announce: false); known = nil }
        let device = current, silent = isMuted(device) ?? (beforeMute != nil)
        guard let level = known ?? readVolume(device) else {
            guard key == .mute, isMuted(device) != nil else { return face(nil, muted: silent) }
            return face(nil, muted: mute(device, !silent) ? !silent : silent)
        }
        // Someone turned it up in another way in the meantime.
        if level > 0 { beforeMute = nil }
        if key == .mute {
            guard isMuted(device) != nil, mute(device, !silent) else {
                // No mute of its own, so all the way down and back.
                let back = beforeMute
                beforeMute = back == nil ? level : nil
                _ = writeVolume(device, back ?? 0)
                return face(back ?? level, muted: back == nil)
            }
            return face(level, muted: !silent)
        }
        let start = beforeMute ?? level, next = LevelStep.next(start, up: key == .volumeUp, fine: fine)
        beforeMute = nil
        _ = writeVolume(device, next)
        // Louder means that you want to hear it.
        if key == .volumeUp, silent, isMuted(device) != nil { _ = mute(device, false) }
        return face(next, muted: next == 0 || (silent && key == .volumeDown && isMuted(device) != nil), before: start)
    }

    private func mute(_ device: AudioObjectID, _ on: Bool) -> Bool {
        let before = muted
        // Told already, by the key itself.
        muted = on
        if writeMute(device, on) { return true }
        muted = before
        return false
    }

    private static func isAirPlay(_ device: AudioObjectID) -> Bool {
        AudioProperty(device, kAudioDevicePropertyTransportType).uint32() == kAudioDeviceTransportTypeAirPlay
    }

    private func announce(_ device: AudioObjectID) {
        let name = Self.name(device)
        // Connecting and becoming the output happen seconds apart; that is one event to the user.
        if let last = announced[name], Date().timeIntervalSince(last) < 10 { return }
        announced[name] = Date()
        onConnected(name, symbol(device), Self.isAirPlay(device))
    }

    private static func name(_ device: AudioObjectID) -> String { AudioProperty(device, kAudioObjectPropertyName).string() ?? "Audio" }

    private func symbol(_ device: AudioObjectID) -> String {
        Self.symbol(name: Self.name(device), transport: AudioProperty(device, kAudioDevicePropertyTransportType).uint32(),
                    bluetooth: isWireless(device))
    }

    static func symbol(name: String, transport: UInt32?, bluetooth: Bool) -> String {
        let lower = name.lowercased()
        if lower.contains("airpods max") { return "airpods.max" }
        if lower.contains("airpods pro") { return "airpods.pro" }
        if lower.contains("airpods") { return "airpods" }
        if lower.contains("beats") { return "beats.headphones" }
        if bluetooth { return lower.contains("speaker") || lower.contains("boom") ? "hifispeaker.fill" : "headphones" }
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn: return "laptopcomputer"
        case kAudioDeviceTransportTypeAirPlay: return "airplayaudio"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "display"
        default: return "speaker.wave.2.fill"
        }
    }

    /// Battery of a connected Bluetooth device, or nil when it does not report one.
    nonisolated static func bluetoothBattery(of name: String) async -> Int? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: readBattery(of: name))
            }
        }
    }

    /// For the open island only. Asking takes macOS a moment, so nobody should wait for it, or ask all the time.
    func readOutputBattery() async {
        let name = outputName
        guard readsBattery else { return }
        guard isWireless(current) else { outputBattery = nil; return }
        let level = await Self.bluetoothBattery(of: name)
        if name == outputName { outputBattery = level }
    }

    #if DEBUG
    func pretend(output name: String, symbol: String = "airpods.pro", battery: Int?) { (outputName, outputSymbol, outputBattery, readsBattery) = (name, symbol, battery, false) }
    @ObservationIgnored private var readsBattery = true
    #else
    private let readsBattery = true
    #endif

    nonisolated private static func readBattery(of name: String) -> Int? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPBluetoothDataType", "-json"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return parseBattery(data, name: name)
    }

    nonisolated static func parseBattery(_ data: Data, name: String) -> Int? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sections = root["SPBluetoothDataType"] as? [[String: Any]] else { return nil }
        for case let device as [String: Any] in sections.flatMap({ $0["device_connected"] as? [Any] ?? [] }) {
            guard let info = device[name] as? [String: Any] else { continue }
            // The case is left out: what counts is how long the buds last.
            let levels = ["device_batteryLevelLeft", "device_batteryLevelRight", "device_batteryLevelMain"]
                .compactMap { info[$0] as? String }
                .compactMap { Int($0.filter(\.isNumber)) }
            return levels.min()
        }
        return nil
    }
}
