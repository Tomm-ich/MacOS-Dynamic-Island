import CoreAudio
import Foundation
import Observation

/// Notices when sound moves to AirPods or another Bluetooth device.
@MainActor @Observable
final class AudioMonitor {
    private(set) var outputName = ""
    private(set) var outputSymbol = "speaker.wave.2.fill"
    @ObservationIgnored var onBluetoothConnected: (_ name: String, _ symbol: String) -> Void = { _, _ in }
    @ObservationIgnored private var current: AudioObjectID = 0

    func start() {
        update(announce: false)
        AudioProperty.system(kAudioHardwarePropertyDefaultOutputDevice).listen { [weak self] in
            self?.update(announce: true)
        }
    }

    private func update(announce: Bool) {
        guard let device = AudioProperty.system(kAudioHardwarePropertyDefaultOutputDevice).uint32(),
              device != current else { return }
        current = device
        let name = AudioProperty(device, kAudioObjectPropertyName).string() ?? "Audio"
        let transport = AudioProperty(device, kAudioDevicePropertyTransportType).uint32()
        let bluetooth = transport == kAudioDeviceTransportTypeBluetooth
            || transport == kAudioDeviceTransportTypeBluetoothLE
        outputName = name
        outputSymbol = Self.symbol(name: name, transport: transport, bluetooth: bluetooth)
        if announce, bluetooth { onBluetoothConnected(name, outputSymbol) }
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
