import EilandCore
import Foundation
import Observation

/// What the user can switch off, like iOS does per app under "Live Activities".
enum Feature: String, CaseIterable {
    case music, calls, notes, downloads, power, audio, sound, wifi, internet, privacy, unlock, tasks

    var title: String {
        switch self {
        case .music: tr("Music", "Muziek")
        case .calls: tr("Calls and Recordings", "Gesprekken en opnames")
        case .notes: tr("Notepad", "Kladblok")
        case .downloads: "Downloads"
        case .power: tr("Battery and Charging", "Batterij en opladen")
        case .audio: tr("AirPods, AirPlay and Bluetooth", "AirPods, AirPlay en bluetooth")
        case .sound: tr("Silent", "Geluid uit")
        case .wifi: tr("Wi-Fi Off", "Wifi uit")
        case .internet: tr("No Internet and Hotspot", "Geen internet en hotspot")
        case .privacy: tr("Microphone and Camera", "Microfoon en camera")
        case .unlock: tr("Unlocking", "Ontgrendelen")
        case .tasks: tr("Your Own Activities", "Eigen activiteiten")
        }
    }
}

enum ExpandMode: String, CaseIterable {
    case hold, click, hover

    var title: String {
        switch self {
        case .hold: tr("Press and Hold (like iPhone)", "Ingedrukt houden (zoals iPhone)")
        case .click: tr("Click", "Klikken")
        case .hover: tr("Hover", "Aanwijzen")
        }
    }
}

@MainActor @Observable
final class Preferences {
    private(set) var disabled: Set<Feature>
    var expandMode: ExpandMode { didSet { defaults.set(expandMode.rawValue, forKey: "expandMode") } }
    /// The keyboard shortcut for the notepad.
    var shortcut: Bool { didSet { defaults.set(!shortcut, forKey: "shortcutOff") } }
    /// Menu bar icons make room when the island needs it.
    var makesRoom: Bool { didSet { defaults.set(!makesRoom, forKey: "iconsStay") } }
    @ObservationIgnored private let defaults = UserDefaults.standard

    init() {
        disabled = Set((defaults.stringArray(forKey: "disabledFeatures") ?? []).compactMap(Feature.init))
        shortcut = !defaults.bool(forKey: "shortcutOff")
        makesRoom = !defaults.bool(forKey: "iconsStay")
        expandMode = defaults.string(forKey: "expandMode").flatMap(ExpandMode.init) ?? .hold
    }

    func isOn(_ feature: Feature) -> Bool { !disabled.contains(feature) }

    func toggle(_ feature: Feature) {
        disabled.formSymmetricDifference([feature])
        defaults.set(disabled.map(\.rawValue).sorted(), forKey: "disabledFeatures")
    }

    /// True exactly once, on the very first launch.
    func consumeFirstLaunch() -> Bool {
        defer { defaults.set(true, forKey: "welcomed") }
        return !defaults.bool(forKey: "welcomed")
    }
}
