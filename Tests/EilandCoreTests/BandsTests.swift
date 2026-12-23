import CoreAudio
import XCTest
@testable import EilandCore

/// The bars beside the music, with sound that was made up.
final class BandsTests: XCTestCase {
    /// The same noise every time.
    private struct Noise { var seed: UInt64 = 42
        mutating func next() -> Double { seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17; return Double(seed % 20001) / 10000 - 1 }
    }

    private func sound(_ seconds: Double, rate: Double = 48_000, _ wave: (Double) -> Double) -> [Float] {
        (0..<Int(seconds * rate)).map { Float(wave(Double($0) / rate)) }
    }
    private func tone(_ frequency: Double, _ t: Double) -> Double { sin(2 * .pi * frequency * t) }
    /// A kick drum on every half second, which is 120 beats per minute.
    private func kick(_ t: Double) -> Double {
        let beat = t.truncatingRemainder(dividingBy: 0.5)
        let slide: Double = 1 - exp(-beat / 0.03), fade: Double = exp(-beat / 0.1)
        return tone(1, 50 * beat + 1.8 * slide) * fade * 0.8
    }
    /// A drum, a bass, some chords and a high hat.
    private func song(_ seconds: Double, rate: Double = 48_000) -> [Float] {
        var noise = Noise()
        return sound(seconds, rate: rate) { t in
            // In small steps, or the compiler of an older Xcode gives up on it.
            let stroke: Double = t.truncatingRemainder(dividingBy: 0.25)
            let hat: Double = noise.next() * exp(-stroke / 0.03) * 0.15
            let roots: [Double] = [220, 174.6, 261.6, 196]
            let root: Double = roots[Int(t) % 4]
            var chord: Double = 0
            for part in 1...8 {
                let number = Double(part)
                chord += self.tone(root * 1.5 * number, t) / number
            }
            let swell: Double = 0.5 + 0.5 * self.tone(3.1, t)
            let voice: Double = swell * chord * 0.1, bass: Double = self.tone(root / 4, t) * 0.3
            let all: Double = self.kick(t) + hat + bass + voice
            return tanh(all * 1.2) * 0.8
        }
    }

    /// The levels, with the second at which each was known.
    private func levels(_ samples: [Float], rate: Double = 48_000, block: Int = 512) -> [(time: Double, levels: Bands.Levels)] {
        let bands = Bands(rate: rate)
        var all: [(Double, Bands.Levels)] = []
        samples.withUnsafeBufferPointer { all_ in
            for start in stride(from: 0, to: samples.count, by: block) {
                bands.add(all_.baseAddress! + start, count: min(block, samples.count - start)) { all.append((Double(start + $0) / rate, $1)) }
            }
        }
        return all
    }

    private func spread(_ values: [Float]) -> Float {
        let mean = values.reduce(0, +) / Float(values.count)
        let squares: [Float] = values.map { ($0 - mean) * ($0 - mean) }
        return (squares.reduce(0, +) / Float(values.count)).squareRoot()
    }

    // MARK: From sound to levels

    func testEveryToneMovesItsOwnBar() {
        for rate in [44_100.0, 48_000, 96_000] {
            for band in 0..<Bands.count {
                let middle = (Bands.edges[band] * Bands.edges[band + 1]).squareRoot()
                let end = levels(sound(2, rate: rate) { self.tone(middle, $0) * 0.3 }, rate: rate).last!.levels
                XCTAssertGreaterThan(end[band], 0.3, "\(middle) Hz at \(rate)")
                for other in 0..<Bands.count where other != band { XCTAssertLessThan(end[other], 0.1, "\(middle) Hz at \(rate) in band \(other)") }
            }
        }
    }

    func testEveryBarShowsAnotherBand() {
        XCTAssertEqual(Bands.order.sorted(), Array(0..<Bands.count))
        XCTAssertEqual(Bands.peaks.count, Bands.count)
        XCTAssertEqual(Bands.peaks.max(), 1)
        XCTAssertEqual(Bands.order[Bands.peaks.firstIndex(of: 1)!], 0, "the beat is in the tallest bar")
    }

    func testABeatShowsWithinAMoment() {
        for rate in [44_100.0, 48_000, 96_000] {
            let all = levels(sound(8, rate: rate, kick), rate: rate)
            var worst = 0.0
            for beat in 4..<15 {
                let start = Double(beat) / 2
                let before = all.last { $0.time <= start }!.levels[0]
                let seen = all.first { $0.time > start && $0.levels[0] > before + 0.2 }
                XCTAssertNotNil(seen, "beat \(beat) at \(rate)")
                worst = max(worst, (seen?.time ?? 99) - start)
                let top = all.filter { $0.time > start && $0.time < start + 0.2 }.map { $0.levels[0] }.max() ?? 0
                XCTAssertGreaterThan(top, 0.6, "beat \(beat) at \(rate)")
                XCTAssertLessThan(all.last { $0.time <= start + 0.49 }!.levels[0], top - 0.35, "it falls again before the next one")
            }
            print("a beat shows after at most \(Int((worst * 1000).rounded())) ms at \(Int(rate)) Hz")
            // On top of this comes at most one frame of the screen.
            XCTAssertLessThan(worst, 0.034)
        }
    }

    func testSilenceStaysSilence() {
        XCTAssertTrue(levels(sound(3) { _ in 0 }).allSatisfy { $0.levels == .zero })
        var noise = Noise()
        let hiss = levels(sound(3) { _ in noise.next() * 0.0001 })
        XCTAssertLessThan(hiss.map { $0.levels.max() }.max()!, 0.02, "the noise of a recording at rest is silence too")
        let end = levels(song(4) + sound(1.5) { _ in 0 }).last!.levels
        XCTAssertEqual(end, .zero)
    }

    func testASoftSongMovesAsMuchAsALoudOne() {
        let song = song(10), loud = levels(song), soft = levels(song.map { $0 * 0.03 }), softest = levels(song.map { $0 * 0.006 })
        for band in 0..<Bands.count {
            let worst = zip(loud, soft).dropFirst(100).map { abs($0.levels[band] - $1.levels[band]) }.max() ?? 1
            XCTAssertLessThan(worst, 0.05, "30 decibels softer looks the same, band \(band)")
            let much = spread(loud.dropFirst(500).map { $0.levels[band] }), less = spread(softest.dropFirst(500).map { $0.levels[band] })
            XCTAssertGreaterThan(less, much * 0.6, "and one that can hardly be heard still moves, band \(band)")
        }
        for band in 0..<Bands.count {
            let half = loud.dropFirst(loud.count / 2).map { $0.levels[band] }
            XCTAssertGreaterThan(spread(half), 0.08, "band \(band) has something to do")
            XCTAssertLessThan(half.reduce(0, +) / Float(half.count), 0.8, "and does not stay at the top")
        }
        // Too loud for the speakers is no reason to stand still either.
        let hard = levels(song.map { max(-1, min(1, $0 * 8)) }).dropFirst(500).map { $0.levels[0] }
        XCTAssertGreaterThan(spread(hard), 0.04)
    }

    func testSpeechMovesInTheMiddleAndRestsInBetween() {
        var noise = Noise(), low = 0.0, lower = 0.0
        // Four syllables a second, then a second of nothing.
        let talk = levels(sound(9) { t in
            low += (noise.next() - low) * 0.2
            lower += (low - lower) * 0.03
            return t.truncatingRemainder(dividingBy: 3) < 2 ? (low - lower) * pow(max(0, self.tone(2, t)), 2) : 0
        })
        let voice = talk.filter { $0.time > 3 && $0.time < 5 }.map { $0.levels[2] }
        XCTAssertGreaterThan(voice.max()! - voice.min()!, 0.4)
        XCTAssertLessThan(talk.last { $0.time < 5.95 }!.levels.max(), 0.05)
    }

    func testBarsNeverJump() {
        for samples in [song(8), sound(8, kick), sound(2) { _ in 0 } + song(2) + sound(1) { _ in 0 }] {
            let meter = SoundMeter()
            var frames: [Bands.Levels] = []
            feed(meter, samples) { now in if Int(now * 60) > frames.count { frames.append(meter.levels(at: now) ?? .zero) } }
            for (a, b) in zip(frames, frames.dropFirst()) {
                for band in 0..<Bands.count {
                    XCTAssertLessThan(b[band] - a[band], 0.55, "up in one frame")
                    XCTAssertLessThan(a[band] - b[band], 0.2, "down in one frame")
                }
            }
        }
    }

    func testSoundThatIsNoSoundDoesNoHarm() {
        var bad = song(3)
        bad[48_000] = .nan
        bad[50_000] = .infinity
        let all = levels(bad)
        for (_, level) in all { for band in 0..<Bands.count { XCTAssertTrue(level[band] >= 0 && level[band] <= 1) } }
        XCTAssertGreaterThan(all.last!.levels.max(), 0.2)
    }

    func testAnyRateAndAnyBlock() {
        for rate in [8_000.0, 16_000, 24_000, 88_200, 192_000, 384_000] {
            let all = levels(song(2, rate: rate), rate: rate, block: 777)
            XCTAssertGreaterThan(all.map { $0.levels.max() }.max()!, 0.4, "\(rate)")
            XCTAssertTrue(all.allSatisfy { $0.levels.min() >= 0 && $0.levels.max() <= 1 })
        }
        let song = song(2), whole = levels(song, block: 512).map(\.levels)
        for block in [1, 160, 1024, 5000] { XCTAssertEqual(levels(song, block: block).map(\.levels), whole) }
    }

    // MARK: From macOS to the screen

    /// Hands over sound as macOS does it, block after block, on a clock that begins at zero.
    private func feed(_ meter: SoundMeter, _ samples: [Float], rate: Double = 48_000, channels: Int = 1, together: Bool = true, from: Double = 0, _ after: (Double) -> Void = { _ in }) {
        for start in stride(from: 0, to: samples.count - 511, by: 512) {
            let block = samples[start..<start + 512]
            let buffers = AudioBufferList.allocate(maximumBuffers: together ? 1 : channels)
            var rooms: [UnsafeMutablePointer<Float>] = []
            for i in buffers.indices {
                let wide = together ? channels : 1, room = UnsafeMutablePointer<Float>.allocate(capacity: 512 * wide)
                for (frame, sample) in block.enumerated() { for channel in 0..<wide { room[frame * wide + channel] = sample } }
                buffers[i] = AudioBuffer(mNumberChannels: UInt32(wide), mDataByteSize: UInt32(512 * wide * 4), mData: room)
                rooms.append(room)
            }
            let end = from + Double(start + 512) / rate
            meter.hear(buffers.unsafePointer, rate: rate, end: end)
            rooms.forEach { $0.deallocate() }
            free(buffers.unsafeMutablePointer)
            after(end)
        }
    }

    func testEveryLayoutSaysTheSame() {
        let song = song(3), one = SoundMeter()
        feed(one, song)
        let end = Double(song.count / 512 * 512) / 48_000
        for (channels, together) in [(2, true), (2, false), (6, true), (6, false)] {
            let meter = SoundMeter()
            feed(meter, song, channels: channels, together: together)
            for back in stride(from: 0.0, to: 1, by: 0.05) {
                let a = one.levels(at: end - back)!, b = meter.levels(at: end - back)!
                for band in 0..<Bands.count { XCTAssertEqual(a[band], b[band], accuracy: 0.01, "\(channels) channels, \(together)") }
            }
        }
    }

    func testBrokenBlocksDoNoHarm() {
        let meter = SoundMeter(), buffers = AudioBufferList.allocate(maximumBuffers: 2)
        defer { free(buffers.unsafeMutablePointer) }
        buffers[0] = AudioBuffer(mNumberChannels: 0, mDataByteSize: 0, mData: nil)
        buffers[1] = AudioBuffer(mNumberChannels: 2, mDataByteSize: 4096, mData: nil)
        meter.hear(buffers.unsafePointer, rate: 48_000, end: 1)
        meter.hear(buffers.unsafePointer, rate: 0, end: 1)
        meter.hear(buffers.unsafePointer, rate: .nan, end: 1)
        XCTAssertNil(meter.levels(at: 1))
        XCTAssertFalse(meter.heardSound)
    }

    func testTheMeterRemembersWhatHeadphonesStillHaveToPlay() {
        let meter = SoundMeter()
        XCTAssertNil(meter.levels(at: 5))
        feed(meter, sound(3) { _ in 0 }, from: 10)
        XCTAssertFalse(meter.heardSound, "perfect silence is not sound")
        XCTAssertEqual(meter.lastBlock, 13, accuracy: 0.02)
        feed(meter, sound(2, kick), from: 13)
        XCTAssertTrue(meter.heardSound)
        XCTAssertNil(meter.levels(at: 1), "from before it listened")
        XCTAssertEqual(meter.levels(at: 12.9), .zero, "two seconds ago there was still silence")
        XCTAssertGreaterThan(meter.levels(at: 13.1)![0], 0.3, "and then came the beat")
        // Nothing more comes in.
        let last = meter.levels(at: 14.99)!, fading = meter.levels(at: 15.2)!
        XCTAssertLessThan(fading[0], max(last[0], 0.001))
        XCTAssertEqual(meter.levels(at: 16), .zero)
        meter.clear()
        XCTAssertNil(meter.levels(at: 14))
        XCTAssertTrue(meter.heardSound, "that it may listen does not change with another app")
    }

    // MARK: Permission

    private let start = Date(timeIntervalSince1970: 0)

    func testSilenceWhileAnAppPlaysMeansNotAllowed() {
        var hearing = Hearing(), advice: [Int: Hearing.Advice] = [:]
        for second in 0..<12 where hearing.verdict != .refused {
            let next = hearing.look(sound: false, plays: true, now: start + Double(second))
            if next != .goOn { advice[second] = next }
        }
        XCTAssertEqual(advice, [4: .startAgain, 8: .giveUp], "once more with a new tap, and then it is clear")
        XCTAssertFalse(hearing.mayTry(now: start + 7 + Hearing.soon))
        XCTAssertTrue(hearing.mayTry(now: start + 8 + Hearing.soon), "whoever was slow to answer does not wait long")
        for second in 40..<45 { _ = hearing.look(sound: false, plays: true, now: start + Double(second)) }
        XCTAssertFalse(hearing.mayTry(now: start + 200), "a no stays a no")
        XCTAssertTrue(hearing.mayTry(now: start + 45 + Hearing.pause))
        hearing.tryAgain()
        XCTAssertTrue(hearing.mayTry(now: start + 100))
        XCTAssertEqual(hearing.verdict, .refused, "until the opposite is clear")
        _ = hearing.look(sound: true, plays: true, now: start + 101)
        XCTAssertEqual(hearing.verdict, .heard)
    }

    func testSilenceMeansNothingWhileMacOSAsksOrOnceThereWasSound() {
        var hearing = Hearing()
        for second in 0..<60 { XCTAssertEqual(hearing.look(sound: false, plays: false, now: start + Double(second)), .goOn) }
        XCTAssertEqual(hearing.verdict, .unsure, "the question is still on the screen")
        _ = hearing.look(sound: true, plays: true, now: start + 60)
        for second in 61..<200 { XCTAssertEqual(hearing.look(sound: false, plays: true, now: start + Double(second)), .goOn) }
        XCTAssertEqual(hearing.verdict, .heard, "a quiet passage is not a refusal")
    }

    func testTimeThatNobodyListenedDoesNotCount() {
        var hearing = Hearing()
        _ = hearing.look(sound: false, plays: true, now: start)
        XCTAssertEqual(hearing.look(sound: false, plays: true, now: start + 3600), .goOn, "the Mac was asleep")
        hearing.rest()
        XCTAssertEqual(hearing.look(sound: false, plays: true, now: start + 7200), .goOn)
        XCTAssertEqual(hearing.verdict, .unsure)
    }
}
