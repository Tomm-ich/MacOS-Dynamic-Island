import AppKit
import EilandCore
import ImageIO
import Observation
import SwiftUI

/// Follows Spotify and Apple Music through what both apps offer officially: a notification on every
/// change, and AppleScript for the artwork, the position and the buttons.
@MainActor @Observable
final class MusicController {
    enum Player: String, CaseIterable, Sendable {
        case spotify = "com.spotify.client"
        case music = "com.apple.Music"

        var name: String { self == .spotify ? "Spotify" : tr("Music", "Muziek") }
        var notification: Notification.Name {
            Notification.Name(self == .spotify ? "com.spotify.client.PlaybackStateChanged" : "com.apple.Music.playerInfo")
        }
        var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: rawValue).isEmpty }
    }

    struct Track: Equatable, Sendable {
        var player: Player
        var title: String
        var artist: String
        var album: String
        var duration: TimeInterval
        func isSameSong(as other: Track?) -> Bool {
            player == other?.player && title == other?.title && artist == other?.artist && album == other?.album
        }
    }

    private(set) var track: Track?
    private(set) var isPlaying = false
    private(set) var artwork: NSImage?
    /// Whether that is the cover of this very song.
    @ObservationIgnored private var isPictured = false
    /// Only when it belongs to the song that plays now.
    var cover: NSImage? { isPictured ? artwork : nil }
    private(set) var tint = Color.white
    /// The user refused to let this app control the player.
    private(set) var controlDenied = false
    /// Shuffle and repeat, and whether this song is a favorite in Apple Music.
    struct Extras: Equatable { var order = PlayOrder(), favorite: Bool? }
    private(set) var extras = Extras()
    /// What the player itself said last, for when it refuses something.
    @ObservationIgnored private var said = Extras()
    /// Changes on their way to the player. Until they are there it still tells how things were.
    @ObservationIgnored private var underway = 0
    private var anchor: (position: TimeInterval, date: Date) = (0, .distantPast)

    @ObservationIgnored var onChange: () -> Void = {}
    /// Someone goes to another song from here.
    @ObservationIgnored var onSkip: () -> Void = {}
    /// Switched off means off: no listening, no permission dialog, no artwork.
    @ObservationIgnored private var enabled = false
    /// Without the disk cache of the shared session: what someone listens to is nobody's business.
    @ObservationIgnored private let session = URLSession(configuration: .ephemeral)
    @ObservationIgnored private let scripts = ScriptRunner()
    /// The self test shows a made-up song and must stay away from the real player.
    @ObservationIgnored private var simulated = false
    /// Whether that made-up player does what it is told.
    @ObservationIgnored var pretendAnswer: (String) -> Bool = { _ in true }
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    func start() {
        guard !enabled else { return }
        enabled = true
        for player in Player.allCases {
            observers.append(DistributedNotificationCenter.default().addObserver(
                forName: player.notification, object: nil, queue: .main
            ) { [weak self] note in
                let info = note.userInfo ?? [:]
                MainActor.assumeIsolated { self?.received(info, from: player) }
            })
        }
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let id = app?.bundleIdentifier
            MainActor.assumeIsolated {
                if let self, id == self.track?.player.rawValue { self.clear() }
            }
        })
        // Pick up what is already playing, but only if that needs no permission dialog.
        for player in Player.allCases where player.isRunning {
            Task {
                if await scripts.permission(for: player.rawValue, ask: false) == .granted {
                    await refresh(player, adopt: true)
                }
            }
        }
    }

    func stop() {
        enabled = false
        observers.forEach {
            DistributedNotificationCenter.default().removeObserver($0)
            NSWorkspace.shared.notificationCenter.removeObserver($0)
        }
        observers = []
        clear()
    }

    func position(at date: Date) -> TimeInterval {
        let moved = isPlaying ? date.timeIntervalSince(anchor.date) : 0
        return min(max(0, anchor.position + moved), track?.duration ?? 0)
    }

    // MARK: Buttons

    func playPause() {
        // Answer at once; the player's own notification confirms it.
        let wasPlaying = isPlaying
        setPlaying(!wasPlaying)
        Task { if await !send(wasPlaying ? "pause" : "play") { setPlaying(wasPlaying) } }
    }
    func next() { onSkip(); Task { await send("next track") } }
    func previous() { onSkip(); Task { await send("previous track") } }

    func toggleShuffle() {
        guard let player = track?.player, let on = extras.order.shuffles else { return }
        Task { await change(PlayerScripts.shuffle(!on, player)) { $0.order.shuffles = !on } }
    }

    func nextRepeat() {
        guard let player = track?.player, let next = extras.order.repeats?.next(knowsOne: player == .music) else { return }
        Task { await change(PlayerScripts.repeats(next, player)) { $0.order.repeats = next } }
    }

    /// False when it did not work. The menu may have been open for so long that another song plays by now.
    func setFavorite(_ on: Bool, for song: Track) async -> Bool {
        guard song.player == .music, song.isSameSong(as: track) else { return false }
        return await change(PlayerScripts.favorite(on)) { $0.favorite = on }
    }

    /// Shows at once what was asked, and what the player made of it as soon as that is known.
    @discardableResult
    private func change(_ command: String, _ edit: (inout Extras) -> Void) async -> Bool {
        guard let player = track?.player else { return false }
        edit(&extras)
        underway += 1
        let done = await send(command)
        // Right after a change a player may still tell the old story.
        if done, !simulated { try? await Task.sleep(for: .seconds(1)) }
        underway -= 1
        // Whoever clicks again meanwhile waits for the last answer.
        guard underway == 0 else { return done }
        if !done { extras = said } else if simulated { said = extras } else { await refresh(player, adopt: false) }
        return done
    }

    private func take(_ new: Extras) {
        guard underway == 0 else { return }
        said = new
        if extras != new { extras = new }
    }

    private func setPlaying(_ playing: Bool) {
        anchor = (position(at: Date()), Date())
        isPlaying = playing
        onChange()
    }

    func seek(to seconds: TimeInterval) {
        anchor = (seconds, Date())
        Task { await send("set player position to \(Int(seconds))") }
    }

    func sync() {
        guard let player = track?.player, !simulated else { return }
        Task {
            // Runs on its own accord, so it must never be the one to bring up a permission dialog.
            let permission = await scripts.permission(for: player.rawValue, ask: false)
            // Also notices when the user has just allowed it in System Settings.
            controlDenied = permission == .denied
            if permission == .granted { await refresh(player, adopt: false) }
        }
    }

    func openPlayer() { if !simulated, let id = track?.player.rawValue { openApp(id) } }

    /// False when the player did not get the command.
    @discardableResult
    private func send(_ command: String) async -> Bool {
        if simulated { return pretendAnswer(command) }
        guard let player = track?.player, player.isRunning, await allowed(player) else { return false }
        if case .failed = await scripts.run(PlayerScripts.script(player, command)) { return false }
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            await refresh(player, adopt: false)
        }
        return true
    }

    // MARK: Incoming

    private func received(_ info: [AnyHashable: Any], from player: Player) {
        guard enabled else { return }
        let state = (info["Player State"] as? String ?? "").lowercased()
        let playing = state == "playing"
        // A paused player must not push aside the one that is playing.
        if !playing, let current = track?.player, current != player { return }
        guard state != "stopped", let title = info["Name"] as? String, !title.isEmpty else {
            if track?.player == player { clear() }
            return
        }
        let milliseconds = (info["Duration"] ?? info["Total Time"]) as? NSNumber
        let new = Track(player: player, title: title,
                        artist: info["Artist"] as? String ?? "", album: info["Album"] as? String ?? "",
                        duration: (milliseconds?.doubleValue ?? 0) / 1000)
        let position = (info["Playback Position"] as? NSNumber)?.doubleValue
        apply(new, playing: playing, position: position ?? (new.isSameSong(as: track) ? self.position(at: Date()) : 0))
        Task { if await allowed(player) { await refresh(player, adopt: false) } }
    }

    private func apply(_ new: Track, playing: Bool, position: TimeInterval) {
        if !new.isSameSong(as: track) {
            isPictured = false
            // Shuffle and repeat belong to the player, a favorite to the song.
            if new.player != track?.player { (extras, said) = (Extras(), Extras()) } else { (extras.favorite, said.favorite) = (nil, nil) }
            // The old cover stays until the new one is here, so that nothing flashes. But not for long.
            if track == nil { noArtwork() } else {
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(3))
                    if let self, !self.isPictured, new.isSameSong(as: self.track) { self.noArtwork() }
                }
            }
        }
        if track != new { track = new }
        if isPlaying != playing { isPlaying = playing }
        anchor = (position, Date())
        onChange()
    }

    #if DEBUG
    func simulate(_ track: Track, playing: Bool, position: TimeInterval, artwork image: NSImage?, denied: Bool = false,
                  extras new: Extras = Extras(order: PlayOrder(shuffles: false, repeats: .off))) {
        simulated = true
        controlDenied = denied
        apply(track, playing: playing, position: position)
        take(new)
        artwork = image
        tint = image?.accent ?? .white
        isPictured = true
    }
    #endif

    private func noArtwork() {
        artwork = nil
        tint = .white
    }

    private func clear() {
        // Not the artwork, because the island still shows it while it closes.
        track = nil
        isPlaying = false
        onChange()
    }

    private func allowed(_ player: Player) async -> Bool {
        let result = await scripts.permission(for: player.rawValue, ask: true)
        controlDenied = result == .denied
        return result == .granted
    }

    private func refresh(_ player: Player, adopt: Bool) async {
        guard player.isRunning else { return }
        let result = await scripts.run(PlayerScripts.script(player, PlayerScripts.reading(player)))
        guard enabled, case .list(let items) = result, items.count == 10, let state = items[0].text else { return }
        let playing = state == "playing"
        if adopt { guard track == nil || playing else { return } } else { guard track?.player == player else { return } }
        let duration = items[4].number ?? 0
        let new = Track(player: player, title: items[1].text ?? "", artist: items[2].text ?? "",
                        album: items[3].text ?? "", duration: player == .spotify ? duration / 1000 : duration)
        guard !new.title.isEmpty else { return }
        apply(new, playing: playing, position: items[5].number ?? 0)
        // Live radio has nothing to shuffle or to repeat.
        let order = new.duration > 0 ? PlayerScripts.order(shuffled: items[7].text, repeated: items[8].text, player) : PlayOrder()
        take(Extras(order: order, favorite: items[9].text.flatMap(Bool.init)))
        if !isPictured { await loadArtwork(for: new, url: items[6].text) }
    }

    nonisolated private static func thumbnail(_ data: Data) -> CGImage? {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 256] as CFDictionary
        return CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options) }
    }

    private func loadArtwork(for wanted: Track, url: String?) async {
        var data: Data?
        if wanted.player == .spotify {
            if let url = url.flatMap(URL.init), url.scheme == "https" {
                data = try? await session.data(from: url).0
            }
        } else {
            let result = await scripts.run(PlayerScripts.script(wanted.player, "return data of artwork 1 of current track"))
            if case .item(let value) = result { data = value.data }
        }
        // Covers can be thousands of pixels wide; the island shows them at 56 points.
        let small = if let data { await Task.detached(operation: { Self.thumbnail(data) }).value } else { nil as CGImage? }
        guard wanted.isSameSong(as: track) else { return }
        guard let small else { return noArtwork() }
        let image = NSImage(cgImage: small, size: .zero)
        artwork = image
        tint = image.accent
        isPictured = true
    }
}

/// Runs AppleScript away from the main thread: the first call waits until the user answers macOS's dialog.
final class ScriptRunner: @unchecked Sendable {
    enum Permission: Sendable { case granted, denied, undecided, notRunning }
    struct Value: Sendable { var text: String?; var number: Double?; var data: Data? }
    enum Result: Sendable { case list([Value]), item(Value), failed(Int) }

    private let queue = DispatchQueue(label: "local.eiland.scripts", qos: .userInitiated)

    func permission(for bundleID: String, ask: Bool) async -> Permission {
        await perform {
            let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
            switch AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, ask) {
            case noErr: return .granted
            case OSStatus(errAEEventNotPermitted): return .denied
            case OSStatus(procNotFound): return .notRunning
            default: return .undecided
            }
        }
    }

    func run(_ source: String) async -> Result {
        await perform {
            var error: NSDictionary?
            guard let output = NSAppleScript(source: source)?.executeAndReturnError(&error), error == nil else {
                return .failed(error?[NSAppleScript.errorNumber] as? Int ?? -1)
            }
            guard output.descriptorType == typeAEList else { return .item(Self.value(output)) }
            return .list((0..<output.numberOfItems).compactMap { output.atIndex($0 + 1) }.map(Self.value))
        }
    }

    private static func value(_ d: NSAppleEventDescriptor) -> Value {
        let numeric = d.descriptorType != typeUnicodeText && d.descriptorType != typeUTF8Text
        return Value(text: d.stringValue, number: numeric ? d.doubleValue : nil, data: d.data)
    }

    private func perform<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: work()) }
        }
    }
}

extension NSImage {
    /// The liveliest colour in the image, bright enough to read on black.
    var accent: Color {
        let side = 12
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let image = cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return .white }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        var best = (hue: CGFloat(0), saturation: CGFloat(0), score: CGFloat(0))
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let color = NSColor(srgbRed: CGFloat(pixels[i]) / 255, green: CGFloat(pixels[i + 1]) / 255,
                                blue: CGFloat(pixels[i + 2]) / 255, alpha: 1)
            let score = color.saturationComponent * color.brightnessComponent
            if score > best.score { best = (color.hueComponent, color.saturationComponent, score) }
        }
        guard best.score > 0.12 else { return .white }
        return Color(hue: best.hue, saturation: min(best.saturation, 0.7), brightness: 1)
    }
}

@MainActor func openApp(_ bundleID: String) {
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
}
