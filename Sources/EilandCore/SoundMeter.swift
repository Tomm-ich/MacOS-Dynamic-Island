import Accelerate
import CoreAudio
import Foundation
import os

/// Stands between the queue of the sound, which writes, and the screen, which reads. It keeps the levels of the last seconds
/// with the moment they belong to, because headphones play a sound later than the Mac has it. The sound itself is gone
/// as soon as it has been measured.
public final class SoundMeter: @unchecked Sendable {
    /// Enough for a speaker that is two and a half seconds late.
    private static let places = 640
    private static let most = 4096

    /// How far a level runs behind the sound itself, in seconds. At any rate about the same.
    public static let lag = Bands(rate: 48_000).lag

    /// Only for the queue of the sound.
    private var bands: Bands?
    private let mono = UnsafeMutablePointer<Float>.allocate(capacity: SoundMeter.most)
    // For both, so only behind the lock.
    private let lock = os_unfair_lock_t.allocate(capacity: 1)
    private let times = UnsafeMutablePointer<Double>.allocate(capacity: SoundMeter.places)
    private let values = UnsafeMutablePointer<Bands.Levels>.allocate(capacity: SoundMeter.places)
    private var written = 0
    private var heard = false
    private var last = -Double.infinity

    public init() {
        lock.initialize(to: os_unfair_lock())
        times.initialize(repeating: 0, count: Self.places)
        values.initialize(repeating: .zero, count: Self.places)
        mono.initialize(repeating: 0, count: Self.most)
    }

    deinit {
        lock.deallocate()
        times.deallocate()
        values.deallocate()
        mono.deallocate()
    }

    private func locked<T>(_ work: () -> T) -> T {
        os_unfair_lock_lock(lock)
        defer { os_unfair_lock_unlock(lock) }
        return work()
    }

    /// The same clock as Core Animation and Core Audio, in seconds.
    public static var now: Double { Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9 }

    // MARK: The queue of the sound

    /// One block of sound, whichever way macOS lays out its channels.
    /// - Parameter end: when the last sample came in.
    public func hear(_ list: UnsafePointer<AudioBufferList>, rate: Double, end: Double) {
        guard rate >= 8000, rate <= 768_000 else { return }
        // Only with another device.
        if bands?.rate != rate { bands = Bands(rate: rate) }
        guard let bands else { return }
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))
        var frames = Int.max, channels = 0
        for buffer in buffers where buffer.mNumberChannels > 0 && buffer.mData != nil {
            channels += Int(buffer.mNumberChannels)
            frames = min(frames, Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * Int(buffer.mNumberChannels)))
        }
        guard channels > 0, frames > 0 else { return }
        var share = 1 / Float(channels), start = 0, any: Float = 0
        while start < frames {
            let count = min(Self.most, frames - start)
            vDSP_vclr(mono, 1, vDSP_Length(count))
            for buffer in buffers {
                guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                let width = Int(buffer.mNumberChannels)
                for channel in 0..<width {
                    vDSP_vsma(data + start * width + channel, width, &share, mono, 1, mono, 1, vDSP_Length(count))
                }
            }
            var peak: Float = 0
            vDSP_maxmgv(mono, 1, &peak, vDSP_Length(count))
            any = max(any, peak)
            let before = start
            bands.add(mono, count: count) { done, levels in
                write(levels, at: end - Double(frames - before - done) / rate)
            }
            start += count
        }
        locked {
            last = end
            if any > 0 { heard = true }
        }
    }

    private func write(_ levels: Bands.Levels, at time: Double) {
        locked {
            times[written % Self.places] = time
            values[written % Self.places] = levels
            written += 1
        }
    }

    // MARK: The screen

    /// Whether anything but perfect silence ever came in.
    public var heardSound: Bool { locked { heard } }
    /// When the last block came in, or long ago.
    public var lastBlock: Double { locked { last } }

    /// The levels at a moment, or nil when nothing is known about it. When no more sound comes in they sink to nothing.
    public func levels(at time: Double) -> Bands.Levels? {
        locked {
            guard written > 0 else { return nil }
            var place = written - 1
            let oldest = max(0, written - Self.places), newest = times[place % Self.places]
            if time >= newest {
                let left = min(1, max(0, 1 - (time - newest - 0.1) / 0.25))
                return values[place % Self.places] * Float(left)
            }
            while place > oldest, times[place % Self.places] > time { place -= 1 }
            let from = times[place % Self.places], to = times[(place + 1) % Self.places]
            guard from <= time, to > from else { return nil }
            let a = values[place % Self.places], b = values[(place + 1) % Self.places]
            return a + (b - a) * Float((time - from) / (to - from))
        }
    }

    /// Nothing that was there before may show with another app.
    public func clear() { locked { (written, last) = (0, -.infinity) } }
}
