import EilandCore
import Foundation
import Observation

/// Only for whoever turned it on: titles and pictures of what any app or site plays. Since 2025 macOS tells that to its own
/// programs only, so a program of macOS asks: `osascript`, with the little script below. It says nothing about apps that
/// were not asked for, writes nothing down, and runs only while there is something to tell. When it fails, or when macOS
/// closes this way too, nothing happens: the island then shows what it can see without.
@MainActor @Observable
final class EveryPlayer {
    /// Nothing in it: none of these apps is what plays now.
    @ObservationIgnored var onNews: (NowPlaying) -> Void = { _ in }
    /// Replaceable, for a test.
    @ObservationIgnored var command: (program: String, arguments: [String]) = ("/usr/bin/osascript", ["-l", "JavaScript", "-e", EveryPlayer.script])

    @ObservationIgnored private(set) var apps: Set<String> = []
    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var input: FileHandle?
    /// After so many failures in a row it is clear that it does not work here.
    private(set) var failures = 0
    static let patience = 3
    @ObservationIgnored private var began = Date()
    var isRunning: Bool { process != nil }
    var gaveUp: Bool { failures >= Self.patience }

    /// Tells about these apps from now on. Without any, the helper stops.
    func follow(_ new: Set<String>) {
        guard new != apps else { return }
        apps = new
        if new.isEmpty { return stop() }
        if process == nil { start() } else { ask() }
    }

    /// Turned off and on again is a new chance.
    func forgive() { failures = 0 }

    private func start() {
        guard !gaveUp, !apps.isEmpty else { return }
        let new = Process(), asking = Pipe(), telling = Pipe()
        new.executableURL = URL(fileURLWithPath: command.program)
        new.arguments = command.arguments
        (new.standardInput, new.standardOutput, new.standardError) = (asking, telling, FileHandle.nullDevice)
        // A helper that is gone must not take Eiland along.
        _ = fcntl(asking.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        let lines = Lines()
        telling.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { handle.readabilityHandler = nil; return }
            let news = lines.add(data).compactMap(NowPlaying.init(line:))
            guard !news.isEmpty else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.heard(news, from: new) } }
        }
        new.terminationHandler = { [weak self] ended in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.ended(ended) } }
        }
        do { try new.run() } catch { failures = Self.patience; return }
        (process, input, began) = (new, asking.fileHandleForWriting, Date())
        ask()
    }

    private func ask() {
        guard let input, let list = try? JSONEncoder().encode(apps.sorted()) else { return }
        try? input.write(contentsOf: list + [10])
    }

    private func heard(_ news: [NowPlaying], from helper: Process) {
        guard helper === process else { return }
        for new in news where new.app.map(apps.contains) != false { onNews(new) }
    }

    /// It should have gone on.
    private func ended(_ helper: Process) {
        guard helper === process else { return }
        (process, input) = (nil, nil)
        failures = Date().timeIntervalSince(began) > 60 ? 1 : failures + 1
        onNews(NowPlaying())
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if let self, self.process == nil { self.start() }
        }
    }

    private func stop() {
        let old = process
        (process, apps) = (nil, [])
        // The helper stops when its pipe closes, and that also happens when Eiland itself is cut short.
        try? input?.close()
        input = nil
        guard let old else { return }
        Task {
            try? await Task.sleep(for: .seconds(2))
            if old.isRunning { old.terminate() }
        }
    }

    /// Only used by the one handler that reads.
    private final class Lines: @unchecked Sendable {
        /// A picture is one long line.
        private var buffer = LineBuffer(limit: 32 << 20)
        func add(_ data: Data) -> [Data] {
            if let lines = buffer.append(data) { return lines }
            buffer = LineBuffer(limit: 32 << 20)
            return []
        }
    }

    /// Reads a line with the apps to tell about, and writes a line whenever something changes. It sleeps in between.
    static let script = #"""
        ObjC.import('Foundation')
        function run() {
            $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework').load
            const request = $.NSClassFromString('MRNowPlayingRequest')
            if (!request || request.isNil()) return
            const input = $.NSFileHandle.fileHandleWithStandardInput, output = $.NSFileHandle.fileHandleWithStandardOutput
            const center = $.NSNotificationCenter.defaultCenter, prefix = 'kMRMediaRemoteNowPlaying'
            let apps = [], told = '', shown = '', going = true, keeper = null
            function tell(what) { output.writeData($(what + '\n').dataUsingEncoding($.NSUTF8StringEncoding)) }
            // The picture comes later than the title, and only to someone who waits for it.
            function pictureOf(title) {
                try {
                    const queue = keeper.response.playbackQueue, all = queue.isNil() ? [] : queue.contentItems
                    for (let i = 0; i < all.count; i++) {
                        const item = all.objectAtIndex(i), art = item.artwork
                        if (ObjC.unwrap(item.metadata.title) === title && !art.isNil() && !art.imageData.isNil()) return art.imageData
                    }
                } catch (e) {}
                return null
            }
            function look() {
                let now = {}, picture = null
                const path = request.localNowPlayingPlayerPath
                if (!path.isNil()) {
                    // What a browser plays may belong to a part of it.
                    const names = [path.client.parentApplicationBundleIdentifier, path.client.bundleIdentifier].map(x => ObjC.unwrap(x))
                    const app = names.find(x => apps.includes(x)), item = app ? request.localNowPlayingItem : $()
                    if (!item.isNil()) {
                        const info = item.nowPlayingInfo, raw = x => info.valueForKey(prefix + 'Info' + x)
                        const get = x => { const v = raw(x); return v.isNil() ? undefined : ObjC.unwrap(v) }
                        const at = raw('Timestamp'), all = request.localSupportedCommands, can = []
                        for (let i = 0; !all.isNil() && i < all.count; i++) {
                            const one = all.objectAtIndex(i)
                            if (one.isEnabled) can.push(Number(one.command))
                        }
                        now = { app, playing: !!request.localIsPlaying, title: get('Title'), artist: get('Artist'), album: get('Album'),
                                duration: get('Duration'), elapsed: get('ElapsedTime'), rate: get('PlaybackRate'), type: get('MediaType'),
                                at: at.isNil() ? undefined : at.timeIntervalSince1970, can: can.sort((a, b) => a - b) }
                        const data = raw('ArtworkData').isNil() ? pictureOf(now.title) : raw('ArtworkData')
                        if (data) picture = { name: [app, now.title, get('ArtworkIdentifier'), data.length].join(), data }
                    }
                }
                const text = JSON.stringify(now)
                if (text !== told) { told = text; tell(text) }
                if (picture && picture.name !== shown) {
                    shown = picture.name
                    tell(JSON.stringify({ app: now.app, title: now.title, picture: picture.data.base64EncodedStringWithOptions(0).js }))
                }
            }
            const later = { types: ['void', ['id', 'id']], implementation: look }
            ObjC.registerSubclass({ name: 'EilandEars', methods: {
                'changed:': { types: ['void', ['id']], implementation: look },
                'controller:didLoadResponse:': later, 'controller:didUpdateResponse:': later, 'controller:didLoadArtworkForContentItems:': later,
                'asked:': { types: ['void', ['id']], implementation: () => {
                    const data = input.availableData
                    if (data.length == 0) { going = false; return }
                    const lines = $.NSString.alloc.initWithDataEncoding(data, $.NSUTF8StringEncoding).js.trim().split('\n')
                    apps = JSON.parse(lines[lines.length - 1])
                    told = shown = ''
                    input.waitForDataInBackgroundAndNotify
                    look()
                } }
            } })
            const ears = $.EilandEars.alloc.init
            for (const what of ['Info', 'Application', 'ApplicationIsPlaying']) {
                center.addObserverSelectorNameObject(ears, 'changed:', prefix + what + 'DidChangeNotification', $())
            }
            center.addObserverSelectorNameObject(ears, 'asked:', 'NSFileHandleDataAvailableNotification', input)
            ObjC.bindFunction('MRMediaRemoteRegisterForNowPlayingNotifications', ['void', ['id']])
            $.MRMediaRemoteRegisterForNowPlayingNotifications($.NSOperationQueue.mainQueue.underlyingQueue)
            try {
                const queue = $.NSClassFromString('MRPlaybackQueueRequest').defaultPlaybackQueueRequest
                queue.setArtworkWidth(256)
                queue.setArtworkHeight(256)
                const wish = $.NSClassFromString('MRNowPlayingControllerConfiguration').alloc
                    .initWithDestination($.NSClassFromString('MRDestination').localDestination)
                wish.setRequestPlaybackQueue(true)
                wish.setPlaybackQueueRequest(queue)
                keeper = $.NSClassFromString('MRNowPlayingController').alloc.initWithConfiguration(wish)
                keeper.setDelegate(ears)
                keeper.beginLoadingUpdates
            } catch (e) { keeper = null }
            input.waitForDataInBackgroundAndNotify
            while (going && ears) {
                const waited = $.NSRunLoop.currentRunLoop.runModeBeforeDate($.NSDefaultRunLoopMode, $.NSDate.dateWithTimeIntervalSinceNow(60))
                if (!waited) $.NSThread.sleepForTimeInterval(0.5)
            }
        }
        """#
}
