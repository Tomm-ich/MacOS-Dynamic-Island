import AppKit
import CoreAudio
import EilandCore

/// Where the sound for the bars comes from. The real one makes macOS ask for permission, and a test makes it up.
protocol SoundSource: AnyObject {
    /// Hears these processes from now on, instead of the ones before.
    func start(_ processes: [AudioObjectID], into meter: SoundMeter)
    func stop()
    /// macOS has not come back yet from starting, perhaps because of its question. Until then silence says nothing.
    var isWaiting: Bool { get }
    /// macOS does not want to, for another reason than a missing permission.
    var failed: Bool { get }
    /// Waits until it has really stopped, but not for long.
    func finish()
}

extension SoundSource {
    var isWaiting: Bool { false }
    var failed: Bool { false }
    func finish() {}
}

/// Hears what one app plays, through the official way of macOS for that. The app and the speakers notice nothing of it.
///
/// Nothing is recorded, stored or sent. Every block of samples becomes six numbers for the height of the bars, and is gone
/// before the next one comes. It hears only the processes it is given, and there is no microphone in it: the private device
/// below holds the tap and nothing else, so not the speakers either, which on a headset come with a microphone.
final class SoundTap: SoundSource, @unchecked Sendable {
    /// Setting up can take macOS a moment, and it may wait for an answer to its question. The island must not stand still for that.
    private let control = DispatchQueue(label: "local.eiland.tap", qos: .userInitiated)
    private let queue = DispatchQueue(label: "local.eiland.sound", qos: .userInteractive)
    // Only on `control`.
    private var tap = AudioObjectID(kAudioObjectUnknown), device = AudioObjectID(kAudioObjectUnknown)
    private var proc: AudioDeviceIOProcID?
    private let lock = NSLock()
    private var broken = false, waiting = 0

    var isWaiting: Bool { lock.withLock { waiting > 0 } }
    var failed: Bool { lock.withLock { broken } }

    /// Only the real app. Without the sentence for its question macOS never asks, and a bare debug build has none.
    /// The app that Xcode runs tests with does have one.
    static var isPossible: Bool {
        Bundle.main.bundleIdentifier == "local.eiland" && Bundle.main.object(forInfoDictionaryKey: "NSAudioCaptureUsageDescription") != nil
    }

    @MainActor init() {
        #if DEBUG
        precondition(SelfTest.folder == nil && NSClassFromString("XCTestCase") == nil, "A test must never listen to somebody's Mac")
        #endif
    }

    deinit { close() }

    func start(_ processes: [AudioObjectID], into meter: SoundMeter) {
        lock.withLock { (broken, waiting) = (false, waiting + 1) }
        control.async { [self] in
            close()
            let works = open(processes, meter)
            if !works { close() }
            lock.withLock { (broken, waiting) = (!works, waiting - 1) }
        }
    }

    func stop() { control.async { [self] in close() } }

    func finish() {
        let done = DispatchSemaphore(value: 0)
        control.async { done.signal() }
        _ = done.wait(timeout: .now() + 0.5)
    }

    private func open(_ processes: [AudioObjectID], _ meter: SoundMeter) -> Bool {
        guard !processes.isEmpty else { return false }
        let wish = CATapDescription(monoMixdownOfProcesses: processes)
        wish.name = "Eiland"
        wish.isPrivate = true
        wish.muteBehavior = .unmuted
        guard AudioHardwareCreateProcessTap(wish, &tap) == noErr else { return false }
        // A tap can only be heard as part of a device. This one exists for Eiland alone.
        let parts: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Eiland",
            kAudioAggregateDeviceUIDKey: "local.eiland.tap." + wish.uuid.uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            // Otherwise the start waits for the first sound of the app, and stopping would have to wait for that as well.
            kAudioAggregateDeviceTapAutoStartKey: false,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: wish.uuid.uuidString, kAudioSubTapDriftCompensationKey: true] as [String: Any]],
        ]
        guard AudioHardwareCreateAggregateDevice(parts as CFDictionary, &device) == noErr else { return false }
        guard let format = AudioProperty(tap, kAudioTapPropertyFormat).format(), format.mSampleRate > 0,
              format.mFormatFlags & kAudioFormatFlagIsFloat != 0, format.mBitsPerChannel == 32 else { return false }
        let rate = format.mSampleRate
        let made = AudioDeviceCreateIOProcIDWithBlock(&proc, device, queue) { now, input, _, _, _ in
            let known = now.pointee.mFlags.contains(.hostTimeValid)
            meter.hear(input, rate: rate, end: known ? Double(AudioConvertHostTimeToNanos(now.pointee.mHostTime)) / 1e9 : SoundMeter.now)
        }
        guard made == noErr, proc != nil else { return false }
        return AudioDeviceStart(device, proc) == noErr
    }

    /// In the opposite order, or macOS keeps parts of it around.
    private func close() {
        if let proc {
            AudioDeviceStop(device, proc)
            AudioDeviceDestroyIOProcID(device, proc)
        }
        if device != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(device) }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        (proc, device, tap) = (nil, AudioObjectID(kAudioObjectUnknown), AudioObjectID(kAudioObjectUnknown))
    }

    /// The question of macOS is still on the screen, so silence says nothing yet. This only looks whose windows there are.
    static func isAsking() -> Bool {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let owners = Set(windows.compactMap { $0[kCGWindowOwnerPID as String] as? pid_t })
        return owners.contains { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier == "com.apple.UserNotificationCenter" }
    }
}

/// Where the sound of an app comes out, and how long that takes. Wireless headphones play it a good deal later than the Mac has it.
struct SoundRoute: Equatable {
    var device: AudioObjectID
    var rate: Double
    var latency: TimeInterval

    init(device: AudioObjectID, rate: Double, latency: TimeInterval) { (self.device, self.rate, self.latency) = (device, rate, latency) }

    init?(of process: AudioObjectID) {
        let own = AudioProperty(process, kAudioProcessPropertyDevices, scope: kAudioObjectPropertyScopeOutput).objects()
        let usual = AudioProperty.system(kAudioHardwarePropertyDefaultOutputDevice).uint32()
        guard let device = usual.flatMap({ own.isEmpty || own.contains($0) ? $0 : nil }) ?? own.first else { return nil }
        func frames(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> UInt32 {
            AudioProperty(object, selector, scope: scope).uint32() ?? 0
        }
        let output = kAudioObjectPropertyScopeOutput
        let stream = AudioProperty(device, kAudioDevicePropertyStreams, scope: output).objects().first
        self.init(device: device, rate: AudioProperty(device, kAudioDevicePropertyNominalSampleRate).double() ?? 48_000,
                  frames: [frames(device, kAudioDevicePropertyLatency, output), frames(device, kAudioDevicePropertySafetyOffset, output),
                           stream.map { frames($0, kAudioStreamPropertyLatency, kAudioObjectPropertyScopeGlobal) } ?? 0])
    }

    init(device: AudioObjectID, rate: Double, frames: [UInt32]) {
        let total = frames.reduce(0) { $0 + Double($1) }
        // A speaker that says something impossible is not believed.
        self.init(device: device, rate: rate, latency: rate > 0 ? min(2.5, total / rate) : 0)
    }
}

extension AudioProperty {
    func double() -> Double? {
        var address = address, value = 0.0, size = UInt32(MemoryLayout<Double>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    func format() -> AudioStreamBasicDescription? {
        var address = address, value = AudioStreamBasicDescription(), size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }
}
