import Foundation

/// What macOS shows by itself as well, next to what the island shows. Only the user can switch that off, so the
/// island asks once and points the way.
public enum Duplicate: String, CaseIterable, Sendable {
    /// The song in the menu bar, since macOS 27.3.
    case music
    /// The pop-up when AirPods come to this Mac. Since macOS 27 no app can keep it away.
    case headphones
    /// The pop-up of the keys for volume and brightness. This one Eiland can take care of itself.
    case levels

    /// Whether this macOS has it at all.
    public func exists(on system: OperatingSystemVersion) -> Bool {
        switch self {
        case .music: (system.majorVersion, system.minorVersion) >= (27, 3)
        case .headphones: system.majorVersion >= 27
        case .levels: true
        }
    }

    /// Only these move between devices by themselves, and that is what the pop-up is about.
    public static func popsUp(for name: String) -> Bool {
        ["airpods", "beats"].contains { name.lowercased().contains($0) }
    }
}

/// What the user chose in System Settings > Menu Bar > Live Activities. Eiland only reads it.
public enum LiveActivitySwitches {
    public static let domain = "com.apple.liveactivitiesd", key = "AppAuthorizationRecords", player = "com.apple.MediaRemoteUIService"

    /// nil: macOS has never shown the song, or keeps the choice somewhere else now. Then there is nothing to ask.
    public static func showsPlayer(_ records: Any?) -> Bool? { ((records as? [String: Any])?[player] as? NSNumber)?.boolValue }
}
