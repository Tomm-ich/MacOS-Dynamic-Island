import AppKit
import CoreAudio
import Darwin

/// A process that macOS keeps a sound object for, and the app that it works for: a browser leaves its sound to helpers.
struct SoundProcess: Equatable, Sendable {
    var object: AudioObjectID
    var pid: pid_t
    /// The app as the user knows it, such as com.apple.Safari.
    var app: String
    /// The process itself, such as com.apple.WebKit.GPU.
    var bundle = ""
    var plays: Bool
    var records: Bool

    static func all() -> [AudioObjectID] { AudioProperty.system(kAudioHardwarePropertyProcessObjectList).objects() }

    /// Everyone who plays or records at this moment, except Eiland itself. macOS takes about 10 ms for the answer. On the
    /// main thread that would cost the island a frame every time.
    static func active(_ processes: [AudioObjectID] = all()) -> [SoundProcess] {
        processes.compactMap { object in
            let plays = AudioProperty(object, kAudioProcessPropertyIsRunningOutput).uint32() == 1
            let records = AudioProperty(object, kAudioProcessPropertyIsRunningInput).uint32() == 1
            guard plays || records, let pid = AudioProperty(object, kAudioProcessPropertyPID).uint32().map({ pid_t(bitPattern: $0) }), pid != getpid() else { return nil }
            let own = AudioProperty(object, kAudioProcessPropertyBundleID).string() ?? ""
            return SoundProcess(object: object, pid: pid, app: owner(of: pid) ?? own, bundle: own, plays: plays, records: records)
        }
    }

    /// Whoever macOS holds responsible for a process, as it does for permissions. Without an answer, the app that
    /// the program is stored in.
    static func owner(of pid: pid_t) -> String? {
        if let responsible, let app = bundle(responsible(pid)) { return app }
        if let app = bundle(pid) { return app }
        var path = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &path, UInt32(path.count)) > 0 else { return nil }
        let parts = String(cString: path).components(separatedBy: ".app/")
        return parts.count > 1 ? Bundle(path: parts[0] + ".app")?.bundleIdentifier : nil
    }

    private static func bundle(_ pid: pid_t) -> String? { pid > 0 ? NSRunningApplication(processIdentifier: pid)?.bundleIdentifier : nil }

    private typealias Responsible = @convention(c) (pid_t) -> pid_t
    private static let responsible = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        .map { unsafeBitCast($0, to: Responsible.self) }
}
