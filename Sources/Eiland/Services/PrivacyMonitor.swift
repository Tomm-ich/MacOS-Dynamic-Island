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
    @ObservationIgnored private var watchedProcesses: Set<AudioObjectID> = []
    @ObservationIgnored private var watchedCameras: Set<CMIOObjectID> = []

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

    private func updateMicrophone() {
        let processes = AudioProperty.system(kAudioHardwarePropertyProcessObjectList).objects()
        watchedProcesses.formIntersection(processes)
        for process in processes where watchedProcesses.insert(process).inserted {
            AudioProperty(process, kAudioProcessPropertyIsRunningInput).listen { [weak self] in
                self?.updateMicrophone()
            }
        }
        let names = processes
            .filter { AudioProperty($0, kAudioProcessPropertyIsRunningInput).uint32() == 1 }
            .compactMap(Self.appName)
        let unique = Array(Set(names)).sorted()
        if unique != microphoneUsers { microphoneUsers = unique }
    }

    /// nil for macOS's own background listeners, such as "Hey Siri".
    private static func appName(_ process: AudioObjectID) -> String? {
        let bundle = AudioProperty(process, kAudioProcessPropertyBundleID).string() ?? ""
        let pid = AudioProperty(process, kAudioProcessPropertyPID).uint32().map { pid_t(bitPattern: $0) }
        // These record on behalf of an app.
        if bundle.contains("avconferenced") { return "FaceTime" }
        if bundle.contains("replayd") { return tr("Screen Recording", "Schermopname") }
        if let pid, let name = NSRunningApplication(processIdentifier: pid)?.localizedName {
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
}
