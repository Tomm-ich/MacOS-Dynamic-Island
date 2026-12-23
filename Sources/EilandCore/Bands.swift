import Accelerate
import Foundation

/// How loud sound is from deep to high, in six steps, for the bars beside the music. Samples go in and numbers come out:
/// nothing here is kept, saved or sent. After `init` it asks for no memory any more, because it runs between two blocks of sound.
public final class Bands {
    public static let count = 6
    /// Six values of 0 to 1. The last two places are not used; like this it needs no memory of its own.
    public typealias Levels = SIMD8<Float>

    /// The band of every bar, from left to right: the beat in the middle, voices around it, and what hisses at the ends.
    public static let order = [4, 2, 0, 1, 3, 5]
    /// How tall each bar can get, as on an iPhone: the tallest in the middle.
    public static let peaks: [Double] = [0.5, 0.8, 1, 0.92, 0.76, 0.5]

    /// From deep to high, in Hz. Each band is as wide as the ear hears it, with a little more room for the beat.
    static let edges: [Double] = [45, 130, 300, 720, 1750, 4200, 10_000]
    /// Music has ever less in it towards the high end, in decibels.
    private static let tilt: Levels = [0, 1, 4, 7, 11, 15, 0, 0]
    /// A band this far below the loudest one still counts in full, and at the second it is not there at all, in decibels.
    private static let near: Float = 16, far: Float = 34
    /// Most music is loud all the time. Then a small difference has to show, but not the noise in one steady tone.
    private static let calm: Float = 2
    /// The loudest is never taken to be softer than this, in decibels.
    private static let floor: Float = -58
    /// The noise of a recording at rest is silence too. From the second on, a band counts in full, in decibels.
    private static let nothing: Float = -86, something: Float = -74

    /// A bar rises in this many seconds, more or less. Any faster and it seems to jump.
    private static let quick = 0.028

    public let rate: Double
    /// How many samples until the next look.
    public let hop: Int
    /// How far a level runs behind the sound itself, in seconds: when a bar begins to rise for it.
    public let lag: Double
    public private(set) var levels = Levels()

    private let size: Int
    private let setup: FFTSetup
    private let log2size: vDSP_Length
    private let ring, window, work, real, imaginary, power: UnsafeMutablePointer<Float>
    private let bins: [Range<Int>]
    private let scale, attack, release, learn, forget, follow: Float
    private var write = 0, waiting = 0
    /// The loudest of every band lately. Against that, a soft song counts as much as a loud one.
    private var peaks = Levels(repeating: -200)
    /// What every band has been like for some seconds, and how much it moves. The bars show what stands out from that.
    private var usual = Levels(), spread = Levels()
    private var looks: Float = 0

    public init(rate: Double) {
        self.rate = rate
        // About 43 ms of sound at any rate: long enough for a bass, short enough for a beat.
        var power2 = 10
        while pow(2, Double(power2)) < rate * 0.032 { power2 += 1 }
        let size = 1 << power2
        (self.size, log2size, hop) = (size, vDSP_Length(power2), size / 8)
        setup = vDSP_create_fftsetup(log2size, FFTRadix(kFFTRadix2))!
        func room(_ count: Int) -> UnsafeMutablePointer<Float> {
            let new = UnsafeMutablePointer<Float>.allocate(capacity: count)
            new.initialize(repeating: 0, count: count)
            return new
        }
        (ring, window, work) = (room(size), room(size), room(size))
        (real, imaginary, power) = (room(size / 2), room(size / 2), room(size / 2))
        // Rises slowly and falls fast, so what is new counts for more than what was. That makes a beat show sooner.
        let top = size * 3 / 4
        var sum: Float = 0, squares: Float = 0
        for i in 0..<size {
            let part = i < top ? Double(i) / Double(top) : Double(size - i) / Double(size - top)
            window[i] = Float(pow(sin(part * .pi / 2), 2))
            sum += window[i]
            squares += window[i] * window[i]
        }
        lag = Double(size - top) / rate + Self.quick / 2
        // A tone at full strength is 0 decibels, in whichever band. The transform itself doubles everything.
        scale = 1 / (sum * sum) / (Float(size) * squares / (sum * sum))
        let width = rate / Double(size)
        bins = (0..<Self.count).map { band in
            let from = max(1, Int((Self.edges[band] / width).rounded())), to = Int((Self.edges[band + 1] / width).rounded())
            // Sound for calls stops at 4,000 or 8,000 Hz. Then there is nothing above that.
            return min(from, size / 2 - 1)..<min(max(to, from + 1), size / 2)
        }
        let step = Double(hop) / rate
        func share(_ seconds: Double) -> Float { Float(1 - exp(-step / seconds)) }
        (attack, release) = (share(Self.quick), share(0.15))
        (learn, forget, follow) = (share(0.3), Float(2.5 * step), share(2.5))
    }

    deinit {
        vDSP_destroy_fftsetup(setup)
        [ring, window, work, real, imaginary, power].forEach { $0.deallocate() }
    }

    /// Takes in one channel of sound, and tells after every look how many of these samples it has had.
    public func add(_ samples: UnsafePointer<Float>, count: Int, each: (_ done: Int, Levels) -> Void) {
        var done = 0
        while done < count {
            let part = min(count - done, hop - waiting, size - write)
            (ring + write).update(from: samples + done, count: part)
            write = (write + part) % size
            waiting += part
            done += part
            guard waiting == hop else { continue }
            waiting = 0
            look()
            each(done, levels)
        }
    }

    private func look() {
        // The oldest sample comes first.
        let tail = size - write
        vDSP_vmul(ring + write, 1, window, 1, work, 1, vDSP_Length(tail))
        if write > 0 { vDSP_vmul(ring, 1, window + tail, 1, work + tail, 1, vDSP_Length(write)) }
        var split = DSPSplitComplex(realp: real, imagp: imaginary)
        work.withMemoryRebound(to: DSPComplex.self, capacity: size / 2) { vDSP_ctoz($0, 2, &split, 1, vDSP_Length(size / 2)) }
        vDSP_fft_zrip(setup, &split, 1, log2size, FFTDirection(kFFTDirection_Forward))
        vDSP_zvmags(&split, 1, power, 1, vDSP_Length(size / 2))

        var sums = Levels()
        for band in 0..<Self.count {
            var sum: Float = 0
            vDSP_sve(power + bins[band].lowerBound, 1, &sum, vDSP_Length(bins[band].count))
            // One sample that is not a number must not stay around for good.
            sums[band] = sum.isFinite ? sum * scale : 0
        }
        var loud = Levels()
        for band in 0..<Self.count {
            // A strong bass spills over into the band beside it. So little next to so much nobody hears anyway.
            let beside = (band > 0 ? sums[band - 1] : 0) + (band + 1 < Self.count ? sums[band + 1] : 0)
            loud[band] = 10 * log10(max(sums[band] - beside * 0.008, 1e-20)) + Self.tilt[band]
        }
        var top = Self.floor
        for band in 0..<Self.count {
            let more = loud[band] - peaks[band]
            peaks[band] = more > 0 ? peaks[band] + (peaks[band] < -150 ? more : more * learn) : max(loud[band], peaks[band] - forget)
            top = max(top, peaks[band])
        }
        // Quick to learn in the beginning.
        looks += 1
        let follow = max(follow, 1 / looks)
        for band in 0..<Self.count {
            let now = max(loud[band], top - Self.far), more = now - usual[band]
            usual[band] += more * follow
            spread[band] += (abs(now - usual[band]) - spread[band]) * follow
            let much = more / max(spread[band], Self.calm)
            let beside = min(1, max(0, (loud[band] - top + Self.far) / (Self.far - Self.near)))
            let audible = min(1, max(0, (loud[band] - Self.tilt[band] - Self.nothing) / (Self.something - Self.nothing)))
            let height = beside * audible / (1 + exp(0.2 - 1.3 * much))
            levels[band] += (height - levels[band]) * (height > levels[band] ? attack : release)
        }
        // Close to nothing is nothing.
        for band in 0..<Self.count where levels[band] < 0.002 { levels[band] = 0 }
    }
}
