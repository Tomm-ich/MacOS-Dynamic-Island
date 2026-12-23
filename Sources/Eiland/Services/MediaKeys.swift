import EilandCore
import Foundation

/// What the keys for play and pause do: macOS passes it on to the app that it sees as the player. There is no public way
/// to send that, so this uses the one that macOS has itself, which works without permission. It cannot be aimed at one app,
/// so whoever uses this has to look afterwards whether the right one listened.
enum MediaKeys {
    enum Command: Equatable, Sendable {
        case play, pause, next, previous
        case seek(TimeInterval)
    }

    private typealias Send = @convention(c) (UInt32, CFDictionary?) -> Bool
    private typealias Seek = @convention(c) (Double) -> Void
    nonisolated(unsafe) private static let library = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY)

    private static func function<T>(_ name: String, _ type: T.Type) -> T? {
        library.flatMap { dlsym($0, name) }.map { unsafeBitCast($0, to: type) }
    }

    /// Without a player, the key for play would start Music.
    private static let options = ["kMRMediaRemoteOptionDisableImplicitAppLaunchBehaviors": true] as CFDictionary

    /// - Returns: false when this macOS has no such thing any more.
    @discardableResult
    static func press(_ command: Command) -> Bool {
        if case .seek(let seconds) = command {
            guard let seek = function("MRMediaRemoteSetElapsedTime", Seek.self) else { return false }
            seek(seconds)
            return true
        }
        guard let send = function("MRMediaRemoteSendCommand", Send.self) else { return false }
        let number: UInt32 = switch command {
        case .play: 0
        case .next: UInt32(NowPlaying.next)
        case .previous: UInt32(NowPlaying.previous)
        default: 1
        }
        return send(number, options)
    }
}
