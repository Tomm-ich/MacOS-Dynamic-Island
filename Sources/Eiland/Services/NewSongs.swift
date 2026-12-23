import AppKit
import EilandCore
import SwiftUI

/// What the island shows for a moment when another song starts.
struct SongCard: Equatable {
    var title: String
    var artist: String
    var cover: NSImage?
    var tint = Color.white
}

/// Waits until it is clear which song it will be, and until its cover is there.
@MainActor
final class NewSongs {
    /// The second time for the same song, only its cover came later.
    var tell: (_ song: SongCard, _ late: Bool) -> Void = { _, _ in }
    /// So long after the last change nobody is skipping any more.
    static let patience = 0.8
    private var news = SongNews()
    private var waiting: Task<Void, Never>?

    func skipped() { news.skipped(at: Date()) }

    func heard(_ music: MusicController) {
        // Not every video that comes by.
        let song = music.track.flatMap { $0.kind == .song ? SongNews.Song(title: $0.title, artist: $0.artist) : nil }
        let decision = news.heard(song, playing: music.isPlaying, at: Date())
        guard decision != .same else { return }
        waiting?.cancel()
        guard decision == .news, let title = music.track?.title else { return }
        waiting = Task { [weak self, weak music] in
            func card() async -> SongCard? { Task.isCancelled ? nil : await Self.card(of: title, music) }
            func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
            await pause(Self.patience)
            guard !Task.isCancelled else { return }
            self?.news.settled()
            // Without permission there is no cover to wait for.
            let hasCovers = music?.controlDenied == false
            for _ in 0..<10 {
                guard hasCovers, let card = await card(), card.cover == nil else { break }
                await pause(0.1)
            }
            guard let first = await card() else { return }
            self?.tell(first, false)
            guard hasCovers, first.cover == nil else { return }
            // A slow one still comes in time.
            for _ in 0..<15 {
                await pause(0.1)
                guard let late = await card() else { return }
                if late.cover != nil { self?.tell(late, true); return }
            }
        }
    }

    /// The music as it is now, as long as it is still this song.
    private static func card(of title: String, _ music: MusicController?) -> SongCard? {
        guard let music, music.isPlaying, let track = music.track, track.title == title else { return nil }
        return SongCard(title: title, artist: track.artist, cover: music.cover, tint: music.cover == nil ? .white : music.tint)
    }
}
