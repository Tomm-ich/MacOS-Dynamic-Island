import AppKit
import CoreAudio
import CoreMediaIO
import EilandCore
import Observation

/// Knows whether the microphone or a camera is on. It only asks macOS for the status and never opens
/// a device itself, so it needs no permission.
@MainActor @Observable
final class PrivacyMonitor {
    /// Names of the apps that are recording sound.
    private(set) var microphoneUsers: [String] = []
    private(set) var cameraInUse = false
    /// Everyone who uses sound, for recognising a call and for what plays. Called on every look.
    @ObservationIgnored var onSound: ([SoundProcess]) -> Void = { _ in }
    /// Whether anyone wants to know. If not, there is no reason to keep looking.
    @ObservationIgnored var isNeeded: () -> Bool = { true }
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var watchedProcesses: Set<AudioObjectID> = []
    @ObservationIgnored private var watchedCameras: Set<CMIOObjectID> = []
    private nonisolated static let background = DispatchQueue(label: "local.eiland.privacy", qos: .userInitiated)
    /// Waiting for the answer of macOS.
    @ObservationIgnored private var isLooking = false
    /// Something changed in the meantime.
    @ObservationIgnored private var again = false

    func start() {
        AudioProperty.system(kAudioHardwarePropertyProcessObjectList).listen { [weak self] in
            self?.updateMicrophone()
        }
        updateMicrophone()
        var devices = Self.cameraAddress(kCMIOHardwarePropertyDevices)
        CMIOObjectAddPropertyListenerBlock(CMIOObjectID(kCMIOObjectSystemObject), &devices, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.updateCameras() }
        }
        updateCameras()
    }

    /// After a change in what the user wants to see.
    func look() { updateMicrophone() }

    private func updateMicrophone() {
        guard !isLooking else { return again = true }
        isLooking = true
        Self.background.async { [weak self] in
            // Without Eiland itself: listening to the sound for the bars counts as recording too, but that is no microphone.
            let processes = SoundProcess.all(), active = SoundProcess.active(processes)
            let names = Set(active.filter(\.records).compactMap(Self.appName)).sorted()
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.use(processes, active, names) } }
        }
    }

    private func use(_ processes: [AudioObjectID], _ active: [SoundProcess], _ names: [String]) {
        isLooking = false
        watchedProcesses.formIntersection(processes)
        for process in processes where watchedProcesses.insert(process).inserted {
            for selector in [kAudioProcessPropertyIsRunning, kAudioProcessPropertyIsRunningInput] {
                AudioProperty(process, selector).listen { [weak self] in self?.updateMicrophone() }
            }
            // It may have begun between the look and this.
            again = true
        }
        // macOS tells when an app starts with sound, but not when one that already plays turns to the microphone.
        // So as long as there is any sound, look every second.
        keepLooking(!active.isEmpty && isNeeded())
        onSound(active)
        if names != microphoneUsers { microphoneUsers = names }
        if again { again = false; updateMicrophone() }
    }

    private func keepLooking(_ on: Bool) {
        guard on != (timer != nil) else { return }
        timer?.invalidate()
        timer = nil
        guard on else { return }
        let new = Timer(timeInterval: 0.8, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.updateMicrophone() } }
        new.tolerance = 0.1
        RunLoop.main.add(new, forMode: .common)
        timer = new
    }

    /// nil for macOS's own background listeners, such as "Hey Siri".
    private nonisolated static func appName(_ process: SoundProcess) -> String? {
        let bundle = process.bundle
        // These record on behalf of an app.
        if bundle.contains("avconferenced") { return "FaceTime" }
        if bundle.contains("replayd") { return tr("Screen Recording", "Schermopname") }
        if let name = NSRunningApplication(processIdentifier: process.pid)?.localizedName {
            return name.replacingOccurrences(of: " Graphics and Media", with: "")
        }
        if bundle.hasPrefix("com.apple.") { return nil }
        // A helper such as com.google.Chrome.helper: name the app it belongs to.
        var parts = bundle.split(separator: ".")
        while parts.count > 1 {
            let id = parts.joined(separator: ".")
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.localizedName {
                return app
            }
            parts.removeLast()
        }
        return tr("An app", "Een app")
    }

    private func updateCameras() {
        let cameras = Self.cameras()
        watchedCameras.formIntersection(cameras)
        for camera in cameras where watchedCameras.insert(camera).inserted {
            var address = Self.cameraAddress(kCMIODevicePropertyDeviceIsRunningSomewhere)
            CMIOObjectAddPropertyListenerBlock(camera, &address, .main) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.updateCameras() }
            }
        }
        let running = cameras.contains(where: Self.isRunning)
        if running != cameraInUse { cameraInUse = running }
    }

    private static func cameraAddress(_ selector: Int) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(selector),
                                  mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                  mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
    }

    private static func cameras() -> [CMIOObjectID] {
        var address = cameraAddress(kCMIOHardwarePropertyDevices)
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var size: UInt32 = 0, used: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        guard CMIOObjectGetPropertyData(system, &address, 0, nil, size, &used, &ids) == noErr else { return [] }
        return Array(ids.prefix(Int(used) / MemoryLayout<CMIOObjectID>.size))
    }

    private static func isRunning(_ camera: CMIOObjectID) -> Bool {
        var address = cameraAddress(kCMIODevicePropertyDeviceIsRunningSomewhere)
        var value: UInt32 = 0, used: UInt32 = 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        return CMIOObjectGetPropertyData(camera, &address, 0, nil, size, &used, &value) == noErr && value != 0
    }

    #if DEBUG
    /// For the self test, which cannot turn on a microphone.
    func pretend(microphone: [String], camera: Bool = false) { (microphoneUsers, cameraInUse) = (microphone, camera) }
    #endif
}
