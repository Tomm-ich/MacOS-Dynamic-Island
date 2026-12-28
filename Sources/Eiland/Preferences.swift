import EilandCore
import Foundation
import Observation

/// What the user can switch off, like iOS does per app under "Live Activities".
enum Feature: String, CaseIterable {
    case music, video, calls, downloads, files, power, audio, sound, wifi, internet, privacy, unlock, tasks

    var title: String {
        switch self {
        case .music: tr("Music", "Muziek")
        case .video: tr("Video and Other Sound", "Video en ander geluid")
        case .calls: tr("Calls and Recordings", "Gesprekken en opnames")
        case .downloads: "Downloads"
        case .files: tr("Files You Drop", "Bestanden die je sleept")
        case .power: tr("Battery and Charging", "Batterij en opladen")
        case .audio: tr("AirPods, AirPlay and Bluetooth", "AirPods, AirPlay en bluetooth")
        case .sound: tr("Sound On and Off", "Geluid aan en uit")
        case .wifi: tr("Wi-Fi", "Wifi")
        case .internet: tr("Internet and Hotspot", "Internet en hotspot")
        case .privacy: tr("Microphone and Camera", "Microfoon en camera")
        case .unlock: tr("Unlocking", "Ontgrendelen")
        case .tasks: tr("Your Own Activities", "Eigen activiteiten")
        }
    }
}

enum ExpandMode: String, CaseIterable {
    case click, hold, hover

    var title: String {
        switch self {
        case .hold: tr("Press and Hold (like iPhone)", "Ingedrukt houden (zoals iPhone)")
        case .click: tr("Click", "Klikken")
        case .hover: tr("Hover", "Aanwijzen")
        }
    }
}

/// What a loose island is made of. Beside a notch it is always black, because the notch is.
enum Finish: String, CaseIterable {
    case black, glass

    var title: String { self == .black ? tr("Black", "Zwart") : "Liquid Glass" }

    /// Only macOS 26 and later can make it.
    static var hasGlass: Bool { if #available(macOS 26.0, *) { true } else { false } }

    /// Whoever asks macOS for less transparency or more contrast gets black.
    static func isClear(_ glass: Bool, lessTransparency: Bool, moreContrast: Bool) -> Bool { glass && !lessTransparency && !moreContrast }
}

@MainActor @Observable
final class Preferences {
    private(set) var disabled: Set<Feature>
    var expandMode: ExpandMode { didSet { defaults.set(expandMode.rawValue, forKey: "expandMode") } }
    /// Menu bar icons make room when the island needs it.
    var makesRoom: Bool { didSet { defaults.set(!makesRoom, forKey: "iconsStay") } }
    /// The island takes care of the keys for volume and brightness.
    var takesLevels: Bool { didSet { defaults.set(takesLevels, forKey: "levelKeys") } }
    /// Nothing at all beside the notch while an app fills the screen.
    var hidesInFullScreen: Bool { didSet { defaults.set(hidesInFullScreen, forKey: "hidesInFullScreen") } }
    /// The closed island takes as little room as it can.
    var keepsSmall: Bool { didSet { defaults.set(keepsSmall, forKey: "keepsSmall") } }
    var finish: Finish { didSet { defaults.set(finish.rawValue, forKey: "finish") } }
    /// A short card when another song starts.
    var showsNewSongs: Bool { didSet { defaults.set(showsNewSongs, forKey: "newSongs") } }
    /// Several downloads show one by one, and not only what they are together.
    var listsDownloads: Bool { didSet { defaults.set(listsDownloads, forKey: "listsDownloads") } }
    /// The screen that was chosen in the menu. nil: the one with the notch.
    var screen: String? { didSet { defaults.set(screen, forKey: "screen") } }
    /// The user turned the calendar on. Until then Eiland does not even look whether it may.
    var showsCalendar: Bool { didSet { defaults.set(showsCalendar, forKey: "calendar") } }
    /// The page for the house is in the island, and where that house comes from. Until then nothing looks for it.
    var showsHouse: Bool { didSet { defaults.set(showsHouse, forKey: "showsHouse") } }
    @ObservationIgnored var house: String? { didSet { defaults.set(house, forKey: "house") } }
    @ObservationIgnored var houseFavorites: [String] { didSet { defaults.set(houseFavorites, forKey: "houseFavorites") } }
    /// The bars beside the music move with the sound itself. macOS asks permission for that.
    var followsSound: Bool { didSet { defaults.set(followsSound, forKey: "followsSound") } }
    /// Titles and pictures of what sites play too. Apple has no official way for that, so only for whoever chooses it.
    var readsEveryPlayer: Bool { didSet { defaults.set(readsEveryPlayer, forKey: "everyPlayer") } }
    /// A new version is put in place without asking.
    var updatesItself: Bool { didSet { defaults.set(!updatesItself, forKey: "asksToUpdate") } }
    /// The page with choices was there once, at the first start of this version or a later one.
    var sawSetup: Bool { didSet { defaults.set(sawSetup, forKey: "sawSetup") } }
    /// The keys that open the island.
    var shortcut: Shortcut? { didSet { defaults.set(shortcut?.rawValue, forKey: "shortcut") } }
    /// The keys are out right now. Still true at the start means that the last time was cut short.
    @ObservationIgnored var keysAreOut: Bool { didSet { if keysAreOut != oldValue { defaults.set(keysAreOut, forKey: "keysAreOut") } } }
    /// What the user was already asked about. Once is enough: after that it is in the menu.
    @ObservationIgnored private(set) var asked: Set<Duplicate>
    @ObservationIgnored private let defaults = UserDefaults.standard

    init() {
        // Skips what an older version could switch off and this one no longer has.
        disabled = Set((defaults.stringArray(forKey: "disabledFeatures") ?? []).compactMap(Feature.init))
        makesRoom = !defaults.bool(forKey: "iconsStay")
        takesLevels = defaults.bool(forKey: "levelKeys")
        hidesInFullScreen = defaults.bool(forKey: "hidesInFullScreen")
        keepsSmall = defaults.bool(forKey: "keepsSmall")
        finish = defaults.string(forKey: "finish").flatMap(Finish.init) ?? .black
        showsNewSongs = defaults.bool(forKey: "newSongs")
        listsDownloads = defaults.bool(forKey: "listsDownloads")
        screen = defaults.string(forKey: "screen")
        showsCalendar = defaults.bool(forKey: "calendar")
        showsHouse = defaults.bool(forKey: "showsHouse")
        house = defaults.string(forKey: "house")
        houseFavorites = defaults.stringArray(forKey: "houseFavorites") ?? []
        followsSound = defaults.bool(forKey: "followsSound")
        readsEveryPlayer = defaults.bool(forKey: "everyPlayer")
        updatesItself = !defaults.bool(forKey: "asksToUpdate")
        sawSetup = defaults.bool(forKey: "sawSetup")
        shortcut = defaults.string(forKey: "shortcut").flatMap(Shortcut.init)
        keysAreOut = defaults.bool(forKey: "keysAreOut")
        asked = Set((defaults.stringArray(forKey: "askedAbout") ?? []).compactMap(Duplicate.init))
        expandMode = defaults.string(forKey: "expandMode").flatMap(ExpandMode.init) ?? .click
    }

    func isOn(_ feature: Feature) -> Bool { !disabled.contains(feature) }

    func toggle(_ feature: Feature) {
        disabled.formSymmetricDifference([feature])
        defaults.set(disabled.map(\.rawValue).sorted(), forKey: "disabledFeatures")
    }

    func setAsked(_ duplicate: Duplicate) {
        guard asked.insert(duplicate).inserted else { return }
        defaults.set(asked.map(\.rawValue).sorted(), forKey: "askedAbout")
    }

    #if DEBUG
    func forgetAsked() { asked = [] }
    #endif

    /// True exactly once, on the very first launch.
    func consumeFirstLaunch() -> Bool {
        defer { defaults.set(true, forKey: "welcomed") }
        return !defaults.bool(forKey: "welcomed")
    }
}
