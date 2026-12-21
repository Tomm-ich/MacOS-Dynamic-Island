import CoreAudio
import Foundation
import Observation

/// Notices when AirPods or another wireless device connects, when sound moves to it, and when the sound goes off.
@MainActor @Observable
final class AudioMonitor {
    private(set) var outputName = ""
    private(set) var outputSymbol = "speaker.wave.2.fill"
    @ObservationIgnored var onConnected: (_ name: String, _ symbol: String, _ airPlay: Bool) -> Void = { _, _, _ in }
    @ObservationIgnored var onMute: (Bool) -> Void = { _ in }
    @ObservationIgnored private var current: AudioObjectID = 0
    @ObservationIgnored private var muted: Bool?
    @ObservationIgnored var output: () -> AudioObjectID? = { AudioProperty.system(kAudioHardwarePropertyDefaultOutputDevice).uint32() }
    @ObservationIgnored private var watchedForMute: Set<AudioObjectID> = []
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
        outputName = Self.name(device)
        outputSymbol = symbol(device)
        // Another device has its own mute. That is no news about the sound.
        muted = isMuted(device)
        if watchedForMute.insert(device).inserted {
            AudioProperty(device, kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput).listen { [weak self] in self?.muteChanged() }
        }
        if tell, isWireless(device) || Self.isAirPlay(device) { announce(device) }
    }

    func muteChanged() {
        guard let now = isMuted(current), now != muted else { return }
        let before = muted
        muted = now
        if before != nil { onMute(now) }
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
