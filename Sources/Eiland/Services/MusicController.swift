import AppKit
import EilandCore
import ImageIO
import Observation
import SwiftUI

/// Follows what plays. Spotify and Apple Music tell it themselves: a notification on every change, and AppleScript for the
/// artwork, the position and the buttons. TV, QuickTime Player and VLC have AppleScript too. Of every other app it is only
/// known that it plays sound, unless the user turned on titles for those as well.
@MainActor @Observable
final class MusicController {
    /// An app that plays, by its bundle identifier.
    struct Player: RawRepresentable, Hashable, Sendable {
        var rawValue: String
        static let spotify = Player(rawValue: "com.spotify.client"), music = Player(rawValue: "com.apple.Music")
        static let tv = Player(rawValue: "com.apple.TV"), quickTime = Player(rawValue: "com.apple.QuickTimePlayerX"), vlc = Player(rawValue: "org.videolan.vlc")
        static let songs = [spotify, music], films = [tv, quickTime, vlc]

        var isSongs: Bool { Self.songs.contains(self) }
        var isFilms: Bool { Self.films.contains(self) }

        var name: String {
            switch self {
            case .spotify: "Spotify"
            case .music: tr("Music", "Muziek")
            case .tv: "TV"
            default: appName(rawValue)
            }
        }
        /// Posted on every change. TV and QuickTime Player tell nothing, and VLC only that there is something.
        var notification: Notification.Name? {
            switch self {
            case .spotify: Notification.Name("com.spotify.client.PlaybackStateChanged")
            case .music: Notification.Name("com.apple.Music.playerInfo")
            case .vlc: Notification.Name("VLCPlayerStateDidChange")
            default: nil
            }
        }
    }

    struct Track: Equatable, Sendable {
        /// `sound`: all that is known is that this app plays something.
        enum Kind: Sendable { case song, video, sound }

        var player: Player
        var title: String
        var artist: String
        /// For QuickTime Player the name of its window, which tells its films apart.
        var album: String
        var duration: TimeInterval
        var kind = Kind.song
        func isSameSong(as other: Track?) -> Bool {
            player == other?.player && title == other?.title && artist == other?.artist && album == other?.album
        }
    }

    /// Shuffle and repeat, and whether this song is a favorite in Apple Music.
    struct Extras: Equatable { var order = PlayOrder(), favorite: Bool? }

    /// What one player does. Several can play at once, and the island shows one of them.
    @MainActor @Observable
    final class Playback {
        /// Whether the button for pause works, in an app without a script. `waiting`: pressed, and not yet clear whether it helped.
        enum Grip { case works, waiting, fails }

        let player: Player
        fileprivate(set) var track: Track?
        fileprivate(set) var isPlaying = false
        fileprivate(set) var artwork: NSImage?
        /// Whether that is the cover of this very song.
        @ObservationIgnored fileprivate var isPictured = false
        fileprivate(set) var tint = Color.white
        /// The user refused to let this app control the player.
        fileprivate(set) var controlDenied = false
        fileprivate(set) var extras = Extras()
        /// What the player itself said last, for when it refuses something.
        @ObservationIgnored fileprivate var said = Extras()
        /// Changes on their way to the player. Until they are there it still tells how things were.
        @ObservationIgnored fileprivate var underway = 0
        fileprivate var anchor: (position: TimeInterval, date: Date) = (0, .distantPast)
        fileprivate(set) var grip = Grip.works
        @ObservationIgnored fileprivate var gripTask: Task<Void, Never>?
        /// What macOS says about it, for whoever wants titles from every app.
        fileprivate var news: NowPlaying?
        /// Its script has no title to give.
        @ObservationIgnored fileprivate var knowsNothing = false
        @ObservationIgnored fileprivate var misses = 0
        /// Someone looks what it does right now, and what became of that: a player that hangs gets one question at a time.
        @ObservationIgnored fileprivate var isAsked = false
        @ObservationIgnored fileprivate var askAgain = false
        /// macOS still has to ask whether Eiland may control it, but something filled the screen.
        @ObservationIgnored fileprivate var owesQuestion = false
        /// The user swiped it away. Another player still shows.
        @ObservationIgnored var isAway = false

        fileprivate init(_ player: Player) { self.player = player }

        /// Without words from the app itself. Then the keys of macOS have to do.
        var isRemote: Bool { !player.isSongs && (track?.kind == .sound || news != nil) }

        func position(at date: Date) -> TimeInterval {
            let moved = isPlaying ? date.timeIntervalSince(anchor.date) : 0
            return min(max(0, anchor.position + moved), track?.duration ?? 0)
        }
    }

    // MARK: What the island shows

    private(set) var shown = Playback(.music)
    /// Everyone who is busy with something. Whoever started last is at the end.
    @ObservationIgnored private var all: [Playback] = []

    var track: Track? { shown.track }
    var isPlaying: Bool { shown.isPlaying }
    var artwork: NSImage? { shown.artwork }
    /// Only when it belongs to the song that plays now.
    var cover: NSImage? { shown.isPictured ? shown.artwork : nil }
    var tint: Color { shown.tint }
    var controlDenied: Bool { shown.controlDenied }
    var extras: Extras { shown.extras }
    func position(at date: Date) -> TimeInterval { shown.position(at: date) }

    /// Instead of a cover, for everything that is no music.
    var icon: String? { shown.player.isSongs ? nil : shown.player.rawValue }
    /// In words, for the menu and VoiceOver.
    var label: String {
        switch track?.kind {
        case .video: "Video"
        case .sound: shown.player.name
        default: tr("Music", "Muziek")
        }
    }
    var symbol: String {
        switch track?.kind {
        case .video: "play.rectangle.fill"
        case .sound: "speaker.wave.2.fill"
        default: "music.note"
        }
    }
    /// The large button is there, and it does something.
    var hasButton: Bool { shown.isRemote ? shown.grip != .fails : !controlDenied }
    var takesPress: Bool { shown.isRemote ? shown.grip == .works : !controlDenied }
    var canSeek: Bool {
        guard let track, track.duration > 0 else { return false }
        return shown.isRemote ? shown.news?.can?.contains(NowPlaying.seek) == true : !controlDenied
    }
    /// To the song before or after this one.
    func canSkip(_ forward: Bool) -> Bool {
        guard shown.isRemote else { return !controlDenied }
        return shown.news?.can?.contains(forward ? NowPlaying.next : NowPlaying.previous) == true
    }

    @ObservationIgnored var onChange: () -> Void = {}
    /// Someone goes to another song from here.
    @ObservationIgnored var onSkip: () -> Void = {}

    // MARK: Where it comes from

    /// Switched off means off: no listening, no permission dialog, no artwork.
    @ObservationIgnored private var enabled = false
    /// The same for everything that is not Spotify or Apple Music.
    @ObservationIgnored private var followsVideo = false
    @ObservationIgnored private var readsTitles = false
    let sounds = SoundWatch()
    @ObservationIgnored let everyPlayer = EveryPlayer()
    @ObservationIgnored private var playing: [String] = []
    @ObservationIgnored private var sounding: Set<String> = []
    @ObservationIgnored private var lookTask: Task<Void, Never>?
    /// When the key for play was pressed for an app that may be gone by now.
    @ObservationIgnored private var askedToPlay = Date.distantPast
    /// And the key for pause, which macOS may give to another app than the one that shows.
    @ObservationIgnored private var askedToPause = Date.distantPast
    /// Without the disk cache of the shared session: what someone listens to is nobody's business.
    @ObservationIgnored private let session = URLSession(configuration: .ephemeral)

    // Replaceable, because a test must stay away from the real players.
    @ObservationIgnored var permission: (Player, _ ask: Bool) async -> ScriptRunner.Permission
    @ObservationIgnored var run: (String) async -> ScriptRunner.Result
    @ObservationIgnored var press: (MediaKeys.Command) -> Void = { MediaKeys.press($0) }
    /// Something fills the screen, such as a film or a presentation. That is no moment for a question of macOS.
    @ObservationIgnored var isCovered: () -> Bool = { false }
    @ObservationIgnored var isRunning: (Player) -> Bool = { !NSRunningApplication.runningApplications(withBundleIdentifier: $0.rawValue).isEmpty }
    /// How long an app gets to go quiet, to make sound again, or until macOS tells either of the two. Chrome keeps the
    /// sound open for ten seconds after a pause.
    @ObservationIgnored var gripTime: (pause: Double, play: Double, told: Double) = (12, 5, 3)

    /// The self test shows a made-up song and must stay away from the real player.
    @ObservationIgnored private var simulated = false
    /// Whether that made-up player does what it is told.
    @ObservationIgnored var pretendAnswer: (String) -> Bool = { _ in true }
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var videoObservers: [NSObjectProtocol] = []

    init() {
        let scripts = ScriptRunner()
        permission = { await scripts.permission(for: $0.rawValue, ask: $1) }
        run = { await scripts.run($0) }
        sounds.onChange = { [weak self] in self?.heard($0, sounding: $1) }
        everyPlayer.onNews = { [weak self] in self?.told($0) }
    }

    func start() {
        guard !enabled else { return }
        enabled = true
        observers = Player.songs.compactMap(listen)
        observers.append(watchForQuitting())
        // Pick up what is already playing, but only if that needs no permission dialog.
        for player in Player.songs where isRunning(player) {
            Task { if await permission(player, false) == .granted { await refresh(player, adopt: true) } }
        }
    }

    func stop() {
        enabled = false
        observers.forEach(forget)
        observers = []
        // A made-up video goes too.
        all.filter { $0.player.isSongs || simulated }.forEach { leave($0.player) }
        if shown.player.isSongs || simulated { clear() }
    }

    /// Films, sites and everything else that is not Spotify or Apple Music.
    func followVideo(_ on: Bool) {
        guard on != followsVideo else { return }
        followsVideo = on
        guard on else {
            videoObservers.forEach(forget)
            videoObservers = []
            lookTask?.cancel()
            sounds.forget()
            (playing, sounding) = ([], [])
            all.filter { !$0.player.isSongs }.forEach { leave($0.player) }
            return follow()
        }
        videoObservers = Player.films.compactMap(listen) + [watchForQuitting()]
    }

    /// Also the titles that macOS only tells to its own programs.
    func readTitles(_ on: Bool) {
        guard on != readsTitles else { return }
        readsTitles = on
        everyPlayer.forgive()
        follow()
        if !on { told(NowPlaying()) }
    }

    private func listen(to player: Player) -> NSObjectProtocol? {
        player.notification.map { name in
            DistributedNotificationCenter.default().addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let info = note.userInfo ?? [:]
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if player.isSongs { self.received(info, from: player) } else { self.changed(player) }
                }
            }
        }
    }

    private func watchForQuitting() -> NSObjectProtocol {
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated { if let id { self?.leave(Player(rawValue: id)) } }
        }
    }

    private func forget(_ observer: NSObjectProtocol) {
        DistributedNotificationCenter.default().removeObserver(observer)
        NSWorkspace.shared.notificationCenter.removeObserver(observer)
    }

    // MARK: Buttons

    func playPause() {
        let one = shown
        guard !one.isRemote || simulated else { return pressRemote(one) }
        // Answer at once; the player's own notification confirms it.
        let wasPlaying = one.isPlaying
        setPlaying(!wasPlaying, one)
        let command = PlayerScripts.press(play: !wasPlaying, one.player, file: one.track?.album ?? "")
        Task { if await !send(command, to: one) { setPlaying(wasPlaying, one) } }
    }
    func next() { skip(forward: true) }
    func previous() { skip(forward: false) }

    private func skip(forward: Bool) {
        onSkip()
        let one = shown
        if one.isRemote, !simulated { return press(forward ? .next : .previous) }
        Task { await send(forward ? "next track" : "previous track", to: one) }
    }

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
        let one = shown
        guard one.track != nil else { return false }
        edit(&one.extras)
        one.underway += 1
        let done = await send(command, to: one)
        // Right after a change a player may still tell the old story.
        if done, !simulated { try? await Task.sleep(for: .seconds(1)) }
        one.underway -= 1
        // Whoever clicks again meanwhile waits for the last answer.
        guard one.underway == 0 else { return done }
        if !done { one.extras = one.said } else if simulated { one.said = one.extras } else { await refresh(one.player, adopt: false) }
        return done
    }

    private func take(_ new: Extras, _ one: Playback) {
        guard one.underway == 0 else { return }
        one.said = new
        if one.extras != new { one.extras = new }
    }

    private func setPlaying(_ playing: Bool, _ one: Playback) {
        one.anchor = (one.position(at: Date()), Date())
        one.isPlaying = playing
        if one === shown { onChange() }
    }

    func seek(to seconds: TimeInterval) {
        let one = shown
        one.anchor = (seconds, Date())
        if one.isRemote, !simulated { return press(.seek(seconds)) }
        Task { await send(PlayerScripts.seek(to: Int(seconds), one.player, file: one.track?.album ?? ""), to: one) }
    }

    /// Forward or back from where it is now.
    func jump(_ seconds: TimeInterval) {
        guard canSeek, let duration = track?.duration else { return }
        // Not past the end, which would start the next film.
        seek(to: min(max(0, position(at: Date()) + seconds), max(0, duration - 1)))
    }

    func sync() {
        let one = shown
        guard one.track != nil, !one.isRemote || one.controlDenied, !simulated else { return }
        Task {
            // Runs on its own accord, so it must never be the one to bring up a permission dialog.
            let answer = await permission(one.player, false)
            // Also notices when the user has just allowed it in System Settings.
            if one.controlDenied != (answer == .denied) { one.controlDenied = answer == .denied }
            if answer == .granted { await refresh(one.player, adopt: false) }
        }
    }

    func openPlayer() { if !simulated, track != nil { openApp(shown.player.rawValue) } }

    /// False when the player did not get the command.
    @discardableResult
    private func send(_ command: String, to one: Playback) async -> Bool {
        if simulated { return pretendAnswer(command) }
        guard one.track != nil, isRunning(one.player), await allowed(one) else { return false }
        if case .failed = await run(PlayerScripts.script(one.player, command)) { return false }
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            await refresh(one.player, adopt: false)
        }
        return true
    }

    // MARK: The keys of macOS

    /// For an app without a script. Whether it listened shows from its sound, or from what macOS says about it.
    private func pressRemote(_ one: Playback) {
        guard one.grip == .works, one.track != nil else { return }
        let pause = one.isPlaying
        // Play goes to the last player there was. When this app is gone, that would be another one.
        guard pause || isRunning(one.player) else { return leave(one.player) }
        if pause { askedToPause = Date() } else { askedToPlay = Date() }
        one.grip = .waiting
        setPlaying(!pause, one)
        press(pause ? .pause : .play)
        one.gripTask?.cancel()
        one.gripTask = Task { [weak self] in
            guard let time = self?.gripTime else { return }
            try? await Task.sleep(for: .seconds(one.news != nil ? time.told : pause ? time.pause : time.play))
            if !Task.isCancelled { self?.gaveUp(one, pause: pause) }
        }
        checkGrip(one)
    }

    private func checkGrip(_ one: Playback) {
        guard one.grip == .waiting else { return }
        guard one.isPlaying == one.news?.playing ?? sounding.contains(one.player.rawValue) else { return }
        one.gripTask?.cancel()
        one.grip = .works
        // It is really quiet, so now whoever still plays can come back.
        if !one.isPlaying { settle(one) }
    }

    private func gaveUp(_ one: Playback, pause: Bool) {
        guard one.grip == .waiting else { return }
        guard pause else {
            // Nothing to hear after play: there is nothing left to play.
            guard one.news != nil else { return leave(one.player) }
            one.grip = .works
            return setPlaying(false, one)
        }
        // The key went to another app. Until this one starts anew, the button is not there.
        one.grip = .fails
        setPlaying(true, one)
    }

    // MARK: Incoming

    func received(_ info: [AnyHashable: Any], from player: Player) {
        guard enabled else { return }
        let state = (info["Player State"] as? String ?? "").lowercased()
        let playing = state == "playing", known = all.first { $0.player == player }
        // A paused player must not push aside the one that is playing.
        if !playing, known == nil, track != nil { return }
        guard state != "stopped", let title = info["Name"] as? String, !title.isEmpty else { return leave(player) }
        if playing, known?.isPlaying != true, shown.isRemote, shown.grip == .waiting, Date().timeIntervalSince(askedToPlay) < 3 {
            // This was meant for an app that has nothing to play any more. Nobody asked for music.
            askedToPlay = .distantPast
            leave(shown.player)
            Task { if await permission(player, false) == .granted { _ = await run(PlayerScripts.script(player, "pause")) } }
            return
        }
        if !playing, known?.isPlaying == true, shown.isRemote, shown.grip == .waiting, !shown.isPlaying, Date().timeIntervalSince(askedToPause) < 2 {
            // This was meant for what shows. Nobody asked for the music to stop, so it goes on.
            askedToPause = .distantPast
            Task { if await permission(player, false) == .granted { _ = await run(PlayerScripts.script(player, "play")) } else { press(.play) } }
            return
        }
        let one = known ?? Playback(player)
        let milliseconds = (info["Duration"] ?? info["Total Time"]) as? NSNumber
        let new = Track(player: player, title: title,
                        artist: info["Artist"] as? String ?? "", album: info["Album"] as? String ?? "",
                        duration: (milliseconds?.doubleValue ?? 0) / 1000)
        let position = (info["Playback Position"] as? NSNumber)?.doubleValue
        apply(new, playing: playing, position: position ?? (new.isSameSong(as: one.track) ? one.position(at: Date()) : 0), to: one)
        let isCovered = isCovered()
        Task {
            if isCovered, await permission(player, false) == .undecided { return }
            if await allowed(one) { await refresh(player, adopt: false) }
        }
    }

    private func apply(_ new: Track, playing: Bool, position: TimeInterval, to one: Playback) {
        if !new.isSameSong(as: one.track) {
            one.isPictured = false
            // Shuffle and repeat belong to the player, a favorite to the song.
            (one.extras.favorite, one.said.favorite) = (nil, nil)
            // The old cover stays until the new one is here, so that nothing flashes. But not for long.
            if one.track == nil, one !== shown, shown.track != nil, new.kind == .song { (one.artwork, one.tint) = (shown.artwork, shown.tint) }
            if one.track == nil && one.artwork == nil || new.kind == .sound { noArtwork(one) } else {
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(3))
                    if let self, !one.isPictured, new.isSameSong(as: one.track) { self.noArtwork(one) }
                }
            }
        }
        let starts = playing && !one.isPlaying
        if one.track != new { one.track = new }
        if one.isPlaying != playing { one.isPlaying = playing }
        one.anchor = (position, Date())
        if starts || !all.contains(where: { $0 === one }) {
            all.removeAll { $0 === one }
            all.append(one)
        }
        guard one !== shown else { return settle(one) }
        if starts || track == nil { show(one) } else if !playing { all.removeAll { $0 === one } }
    }

    /// The one that is shown was changed. When it stopped playing, whoever still plays comes back.
    private func settle(_ one: Playback) {
        if !one.isPlaying, one.grip != .waiting, let next = all.last(where: \.isPlaying), next !== one { return show(next) }
        if one === shown { onChange() }
    }

    private func show(_ one: Playback) {
        let old = shown
        shown = one
        // Paused and pushed aside is over, as on iPhone. Unless it can still be heard.
        if !old.isPlaying, !sounding.contains(old.player.rawValue) { all.removeAll { $0 === old } }
        onChange()
        // A film was not looked at while it was out of sight.
        if one.player.isFilms, !one.isRemote { changed(one.player) }
        follow()
    }

    /// It has stopped, or its app is gone.
    private func leave(_ player: Player) {
        let gone = all.filter { $0.player == player }
        gone.forEach { $0.gripTask?.cancel() }
        all.removeAll { $0.player == player }
        if shown.player == player { if let next = all.last(where: \.isPlaying) { show(next) } else { clear() } }
        follow()
    }

    /// What was paused is out of sight. Of an app without a script nobody knows whether it can still go on after that.
    func putAway() { if shown.isRemote, !isPlaying, !simulated { leave(shown.player) } }

    #if DEBUG
    /// For a test that gives made-up answers itself, instead of a made-up song.
    func startOver() {
        simulated = true
        stop()
        simulated = false
    }
    /// Takes the made-up notes of a test without listening to the real players.
    func startDeaf() { enabled = true }

    func simulate(_ track: Track, playing: Bool, position: TimeInterval, artwork image: NSImage?, denied: Bool = false,
                  extras new: Extras = Extras(order: PlayOrder(shuffles: false, repeats: .off)), grip: Playback.Grip = .works, can: [Int] = [4, 5, 24]) {
        simulated = true
        let one = shown.player == track.player ? shown : Playback(track.player)
        // Only one at a time here.
        all = [one]
        if shown !== one { shown = one }
        one.controlDenied = denied
        one.grip = grip
        if !track.player.isSongs, !track.player.isFilms, track.kind != .sound {
            one.news = NowPlaying(app: track.player.rawValue, playing: playing, title: track.title)
            one.news?.can = can
        } else { one.news = nil }
        apply(track, playing: playing, position: position, to: one)
        take(new, one)
        one.artwork = image
        one.tint = image?.accent ?? iconTint(one)
        one.isPictured = true
    }
    #endif

    private func noArtwork(_ one: Playback) {
        one.artwork = nil
        one.tint = iconTint(one)
    }

    private func iconTint(_ one: Playback) -> Color {
        guard !one.player.isSongs, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: one.player.rawValue) else { return .white }
        return NSWorkspace.shared.icon(forFile: url.path).accent
    }

    private func clear() {
        // Not the artwork, because the island still shows it while it closes.
        shown.track = nil
        shown.isPlaying = false
        onChange()
    }

    private func allowed(_ one: Playback) async -> Bool {
        let result = await permission(one.player, true)
        if one.controlDenied != (result == .denied) { one.controlDenied = result == .denied }
        return result == .granted
    }

    private func refresh(_ player: Player, adopt: Bool) async {
        guard isRunning(player) else { return }
        let result = await run(PlayerScripts.script(player, PlayerScripts.reading(player)))
        guard player.isSongs ? enabled : followsVideo else { return }
        let known = all.first { $0.player == player }
        guard case .list(let items) = result, items.count == 10, let state = items[0].text, let title = items[1].text, !title.isEmpty else {
            guard player.isFilms, let known else { return }
            // One that is busy for a moment still has its film.
            known.misses += 1
            if known.track?.kind == .sound || known.misses > 2 { nothingKnown(known) }
            return
        }
        let playing = state == "playing"
        if adopt { guard track == nil || playing else { return } } else { guard known != nil else { return } }
        let duration = max(0, items[4].number ?? 0)
        var new = Track(player: player, title: title, artist: items[2].text ?? "",
                        album: items[3].text ?? "", duration: player == .spotify ? duration / 1000 : duration)
        if player.isFilms {
            (new.title, new.kind) = (filmTitle(title), .video)
            if new.artist.isEmpty { new.artist = player.name }
        }
        let one = known ?? Playback(player)
        var position = max(0, items[5].number ?? 0)
        if player.isFilms {
            (one.knowsNothing, one.misses) = (false, 0)
            // Someone looks every second, and VLC counts in whole ones. The bar must not go back and forth.
            let expected = one.position(at: Date())
            if new.isSameSong(as: one.track), abs(position - expected) < 1.5 { position = expected }
            if playing, one.track == new, one.isPlaying { one.anchor = (position, Date()); return await picture(of: new, one, url: nil) }
        }
        apply(new, playing: playing, position: position, to: one)
        // Live radio has nothing to shuffle or to repeat.
        let order = new.duration > 0 ? PlayerScripts.order(shuffled: items[7].text, repeated: items[8].text, player) : PlayOrder()
        take(Extras(order: order, favorite: items[9].text.flatMap(Bool.init)), one)
        await picture(of: new, one, url: items[6].text)
        follow()
    }

    nonisolated private static func thumbnail(_ data: Data) -> CGImage? {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 256] as CFDictionary
        return CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options) }
    }

    private func picture(of wanted: Track, _ one: Playback, url: String?) async {
        guard !one.isPictured else { return }
        var data: Data?
        if wanted.player == .spotify {
            if let url = url.flatMap(URL.init), url.scheme == "https" {
                data = try? await session.data(from: url).0
            }
        } else if wanted.player == .music || wanted.player == .tv {
            let result = await run(PlayerScripts.script(wanted.player, "return data of artwork 1 of current track"))
            if case .item(let value) = result { data = value.data }
        }
        await paint(data, for: wanted, one)
    }

    private func paint(_ data: Data?, for wanted: Track, _ one: Playback) async {
        // Covers can be thousands of pixels wide; the island shows them at 56 points.
        let small = if let data { await Task.detached(operation: { Self.thumbnail(data) }).value } else { nil as CGImage? }
        guard wanted.isSameSong(as: one.track) else { return }
        guard let small else {
            noArtwork(one)
            // The icon will do. Asking again every second would not help.
            if one.player.isFilms { one.isPictured = true }
            return
        }
        let image = NSImage(cgImage: small, size: .zero)
        one.artwork = image
        one.tint = image.accent
        one.isPictured = true
    }

    // MARK: Everything else that makes sound

    /// - Parameter playing: who has done so for long enough to show, the one that began last at the end.
    func heard(_ playing: [String], sounding: Set<String>) {
        guard followsVideo else { return }
        let before = self.playing
        (self.playing, self.sounding) = (playing, sounding)
        // Spotify and Apple Music tell about themselves.
        for app in playing where !before.contains(app) {
            let player = Player(rawValue: app)
            if !player.isSongs { began(player) }
        }
        for app in before where !playing.contains(app) { ended(Player(rawValue: app)) }
        for one in all where !one.player.isSongs {
            checkGrip(one)
            // Paused from here, and going on over there.
            if one.track?.kind == .sound, !one.isPlaying, one.grip == .works, sounding.contains(one.player.rawValue), let track = one.track {
                apply(track, playing: true, position: 0, to: one)
            }
        }
        if playing != before { follow(); keepLooking() }
    }

    private func bare(_ player: Player) -> Track { Track(player: player, title: player.name, artist: "", album: "", duration: 0, kind: .sound) }

    private func began(_ player: Player) {
        let one = all.first { $0.player == player } ?? Playback(player)
        one.gripTask?.cancel()
        (one.grip, one.knowsNothing, one.misses) = (.works, !player.isFilms, 0)
        // What is known of it by now stays, such as the title of a film that was paused.
        apply(one.track ?? bare(player), playing: true, position: one.position(at: Date()), to: one)
        guard player.isFilms else { return }
        meet(one)
    }

    /// Something really plays there, so now it makes sense to ask for permission.
    private func meet(_ one: Playback) {
        let isCovered = isCovered()
        Task {
            if isCovered { one.owesQuestion = await permission(one.player, false) == .undecided }
            if !one.owesQuestion, await allowed(one) { await refresh(one.player, adopt: false) } else { nothingKnown(one) }
        }
    }

    private func ended(_ player: Player) {
        guard let one = all.first(where: { $0.player == player }) else { return }
        guard player.isFilms, !one.isRemote else { return quiet(one) }
        Task { await refresh(player, adopt: false); quiet(one) }
    }

    /// Without sound only a pause stays in view, for as long as music would.
    private func quiet(_ one: Playback) {
        guard !playing.contains(one.player.rawValue), all.contains(where: { $0 === one }) else { return }
        checkGrip(one)
        if one.isPlaying || one.grip == .fails { leave(one.player) }
    }

    /// No title to show: the island tells that this app plays sound, and for whoever wants that macOS tells more.
    private func nothingKnown(_ one: Playback) {
        one.knowsNothing = true
        if one.news == nil, one.track?.kind != .sound, one.track != nil {
            if one.isPlaying { apply(bare(one.player), playing: true, position: 0, to: one) } else { leave(one.player) }
        }
        follow()
    }

    /// VLC says that something changed.
    private func changed(_ player: Player) {
        guard followsVideo, let one = all.first(where: { $0.player == player }), !one.knowsNothing else { return }
        guard !one.isAsked else { return one.askAgain = true }
        one.isAsked = true
        Task {
            if await permission(player, false) == .granted { await refresh(player, adopt: false) }
            one.isAsked = false
            if one.askAgain { one.askAgain = false; changed(player) }
        }
    }

    /// TV and QuickTime Player never tell that someone pauses or jumps, so as long as they can be heard, someone has to look.
    private func keepLooking() {
        lookTask?.cancel()
        guard playing.contains(where: { Player(rawValue: $0).isFilms }) else { return }
        lookTask = Task { [weak self] in
            for second in 1... {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                let player = self.shown.player
                if self.shown.owesQuestion, !self.isCovered() { self.shown.owesQuestion = false; self.meet(self.shown) }
                // VLC tells itself, except when someone jumps to another place.
                if self.playing.contains(player.rawValue), player.isFilms, player.notification == nil || second % 5 == 0 { self.changed(player) }
            }
        }
    }

    // MARK: Titles from every app

    /// Only about apps that show here and that cannot tell it themselves. Without those the helper stops.
    private func follow() {
        guard readsTitles, followsVideo else { return everyPlayer.follow([]) }
        let paused = all.filter { $0.news != nil }.map(\.player.rawValue)
        let silent = playing.filter { app in all.first { $0.player.rawValue == app }?.knowsNothing ?? true }
        everyPlayer.follow(Set((paused + silent).filter { !Player(rawValue: $0).isSongs }))
    }

    func told(_ news: NowPlaying) {
        for one in all where one.news != nil && one.player.rawValue != news.app { lost(one) }
        guard readsTitles, followsVideo, let app = news.app, let title = news.title, !title.isEmpty else { return }
        let player = Player(rawValue: app)
        guard let one = all.first(where: { $0.player == player }) ?? (playing.contains(app) ? Playback(player) : nil) else { return }
        // Those have their own way, also when macOS tells about them by accident.
        guard !player.isSongs, !player.isFilms || one.knowsNothing else { return }
        if let picture = news.picture {
            guard let track = one.track, track.title == title, let data = Data(base64Encoded: picture) else { return }
            Task { await paint(data, for: track, one) }
            return
        }
        if one.news == nil { one.grip = .works }
        one.news = news
        let kind = news.isSong(from: sounds.kind(app)) ? Track.Kind.song : .video
        let new = Track(player: player, title: title, artist: news.artist.flatMap { $0.isEmpty ? nil : $0 } ?? player.name,
                        album: news.album ?? "", duration: news.length, kind: kind)
        // Right after a press it may still tell the old story.
        let playing = one.grip == .waiting ? one.isPlaying : news.playing ?? true
        apply(new, playing: playing, position: news.position(at: Date()), to: one)
        checkGrip(one)
    }

    /// macOS tells about another app now, or nothing at all.
    private func lost(_ one: Playback) {
        one.news = nil
        if one.isPlaying { return apply(bare(one.player), playing: true, position: 0, to: one) }
        // There is nothing left that would go on after play.
        one.grip = .fails
        if !playing.contains(one.player.rawValue) { leave(one.player) }
    }
}

/// Runs AppleScript away from the main thread: the first call waits until the user answers macOS's dialog.
final class ScriptRunner: @unchecked Sendable {
    enum Permission: Sendable { case granted, denied, undecided, notRunning }
    struct Value: Sendable { var text: String?; var number: Double?; var data: Data? }
    enum Result: Sendable { case list([Value]), item(Value), failed(Int) }

    private let queue = DispatchQueue(label: "local.eiland.scripts", qos: .userInitiated)
    /// Apart, because a question that nobody answers must not hold up the other players.
    private let questions = DispatchQueue(label: "local.eiland.permission", qos: .userInitiated, attributes: .concurrent)

    func permission(for bundleID: String, ask: Bool) async -> Permission {
        await perform(on: questions) {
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
        await perform(on: queue) {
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

    private func perform<T: Sendable>(on queue: DispatchQueue, _ work: @escaping @Sendable () -> T) async -> T {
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

/// As Finder names it. Of an app that is not here, the last part of its identifier.
func appName(_ bundleID: String) -> String {
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
        return bundleID.split(separator: ".").last.map(String.init) ?? bundleID
    }
    let name = FileManager.default.displayName(atPath: url.path)
    return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
}

@MainActor func openApp(_ bundleID: String) {
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
}
