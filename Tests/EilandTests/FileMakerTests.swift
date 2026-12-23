import AVFoundation
import EilandCore
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import Eiland

/// Small files of every kind, made here and nowhere else.
enum Sample {
    static func image(_ width: Int, _ height: Int, busy: Bool = true, clear: Bool = false, space: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!) -> CGImage {
        let cmyk = space.model == .cmyk
        let info = cmyk ? CGImageAlphaInfo.none.rawValue : (clear ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue
        let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info)!
        if !clear { c.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: width, height: height)) }
        var random = SystemRandomNumberGenerator()
        for _ in 0..<(busy ? 3000 : 1) {
            c.setFillColor(CGColor(red: .random(in: 0...1, using: &random), green: .random(in: 0...1, using: &random), blue: 0.5, alpha: 0.7))
            c.fillEllipse(in: CGRect(x: .random(in: 0...Double(width)), y: .random(in: 0...Double(height)), width: 30, height: 20))
        }
        // The top left corner is red, so that a test can see which way is up.
        c.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        c.fill(CGRect(x: 0, y: Double(height) * 0.75, width: Double(width) * 0.25, height: Double(height) * 0.25))
        return c.makeImage()!
    }

    @discardableResult
    static func picture(_ file: URL, _ type: UTType, _ images: [CGImage], orientation: Int = 1) -> Bool {
        guard let d = CGImageDestinationCreateWithURL(file as CFURL, type.identifier as CFString, images.count, nil) else { return false }
        let gps: [CFString: Any] = [kCGImagePropertyGPSLatitude: 52.3702, kCGImagePropertyGPSLatitudeRef: "N", kCGImagePropertyGPSLongitude: 4.8952, kCGImagePropertyGPSLongitudeRef: "E"]
        let exif: [CFString: Any] = [kCGImagePropertyExifDateTimeOriginal: "2026:07:01 12:00:00", kCGImagePropertyExifUserComment: "At home"]
        let iptc: [CFString: Any] = [kCGImagePropertyIPTCCity: "Amsterdam"]
        let about: [CFString: Any] = [kCGImagePropertyOrientation: orientation, kCGImagePropertyGPSDictionary: gps, kCGImagePropertyExifDictionary: exif,
                                      kCGImagePropertyIPTCDictionary: iptc, kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "iPhone 16"], kCGImageDestinationLossyCompressionQuality: 0.95]
        images.forEach { CGImageDestinationAddImage(d, $0, about as CFDictionary) }
        return CGImageDestinationFinalize(d)
    }

    /// Where a film can say where it was made.
    enum Place: CaseIterable { case film, onlyThat, phone, track, timed }

    static func film(_ file: URL, _ width: Int, _ height: Int, frames: Int = 20, turned: Bool = false, rate: Int = 20_000_000, place where_: Place = .film) async throws {
        let writer = try AVAssetWriter(outputURL: file, fileType: file.pathExtension == "mov" ? .mov : .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height, AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: rate]])
        if turned { input.transform = CGAffineTransform(rotationAngle: .pi / 2) }
        // The second is the way an Android phone does it.
        let about: AVMetadataIdentifier = where_ == .phone ? .quickTimeUserDataLocationISO6709 : .quickTimeMetadataLocationISO6709
        let place = AVMutableMetadataItem(), day = AVMutableMetadataItem()
        (place.identifier, place.dataType, place.value) = (about, kCMMetadataBaseDataType_UTF8 as String, "+52.3702+004.8952/" as NSString)
        (day.identifier, day.dataType, day.value) = (.quickTimeMetadataCreationDate, kCMMetadataBaseDataType_UTF8 as String, "2026-07-01T12:00:00+0200" as NSString)
        writer.metadata = where_ == .film ? [place, day] : [.onlyThat, .phone].contains(where_) ? [place] : [day]
        if where_ == .track { input.metadata = [place] }
        let pixels: [String: Any] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: pixels)
        writer.add(input)
        var along: AVAssetWriterInputMetadataAdaptor?
        if where_ == .timed {
            let kind = [kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier: AVMetadataIdentifier.quickTimeMetadataLocationISO6709.rawValue,
                        kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType: kCMMetadataBaseDataType_UTF8 as String] as CFDictionary
            var format: CMFormatDescription?
            CMMetadataFormatDescriptionCreateWithMetadataSpecifications(allocator: nil, metadataType: kCMMetadataFormatType_Boxed, metadataSpecifications: [kind] as CFArray, formatDescriptionOut: &format)
            let input = AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint: format)
            along = AVAssetWriterInputMetadataAdaptor(assetWriterInput: input)
            writer.add(input)
        }
        guard writer.startWriting() else { throw XCTSkip("this Mac cannot make a film: \(String(describing: writer.error))") }
        writer.startSession(atSourceTime: .zero)
        if let along {
            along.append(AVTimedMetadataGroup(items: [place], timeRange: CMTimeRange(start: .zero, duration: CMTime(value: CMTimeValue(frames), timescale: 30))))
            along.assetWriterInput.markAsFinished()
        }
        for frame in 0..<frames {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(4)) }
            var buffer: CVPixelBuffer?
            guard let pool = adaptor.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == 0, let buffer else { throw XCTSkip("no room for a frame") }
            CVPixelBufferLockBaseAddress(buffer, [])
            // Noise in a part of it, because a film that never changes takes no room at all.
            let size = CVPixelBufferGetDataSize(buffer)
            memset(CVPixelBufferGetBaseAddress(buffer)!, 90, size)
            arc4random_buf(CVPixelBufferGetBaseAddress(buffer)!, size / 4)
            CVPixelBufferUnlockBaseAddress(buffer, [])
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 30))
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw XCTSkip("this Mac cannot make a film: \(String(describing: writer.error))") }
    }

    /// A second of nothing, by someone, from a record.
    static func tagged(_ file: URL, place: Bool) async throws {
        func item(_ id: AVMetadataIdentifier, _ text: String) -> AVMetadataItem {
            let item = AVMutableMetadataItem()
            (item.identifier, item.dataType, item.value) = (id, kCMMetadataBaseDataType_UTF8 as String, text as NSString)
            return item
        }
        let writer = try AVAssetWriter(outputURL: file, fileType: .m4a)
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1])
        writer.metadata = [item(.iTunesMetadataSongName, "My Song"), item(.iTunesMetadataArtist, "Paper Harbour"), item(.iTunesMetadataAlbum, "Record")]
        if place { writer.metadata.append(item(.quickTimeUserDataLocationISO6709, "+52.3702+004.8952/")) }
        writer.add(input)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 44_100, channels: 1, interleaved: true)), count = 44_100
        var block: CMBlockBuffer?, sound: CMSampleBuffer?
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: count * 2, blockAllocator: nil, customBlockSource: nil,
                                           offsetToData: 0, dataLength: count * 2, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
        let bytes = try XCTUnwrap(block)
        CMBlockBufferFillDataBytes(with: 0, blockBuffer: bytes, offsetIntoDestination: 0, dataLength: count * 2)
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: bytes, formatDescription: format.formatDescription, sampleCount: count,
                                                             presentationTimeStamp: .zero, packetDescriptions: nil, sampleBufferOut: &sound)
        XCTAssertTrue(input.append(try XCTUnwrap(sound)))
        input.markAsFinished()
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)
    }

    static func sound(_ file: URL, seconds: Double = 1, rate: Double = 44_100, bits: Int = 16) throws {
        let kind = FileKind(file)
        let settings: [String: Any] = [AVFormatIDKey: kind == .flac ? kAudioFormatFLAC : kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2,
                                       AVLinearPCMBitDepthKey: bits, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: kind == .aiff]
        let audio = try AVAudioFile(forWriting: file, settings: settings)
        let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: AVAudioFrameCount(rate * seconds))!
        buffer.frameLength = buffer.frameCapacity
        for channel in 0..<2 { for i in 0..<Int(buffer.frameLength) { buffer.floatChannelData![channel][i] = 0.3 * sin(Float(i) * 0.06) } }
        try audio.write(from: buffer)
    }

}

final class FileMakerTests: XCTestCase {
    private var folder: URL!
    private var out: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("eiland-files-\(UUID().uuidString)")
        out = folder.appendingPathComponent("out")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func file(_ name: String) -> URL { folder.appendingPathComponent(name) }
    private func about(_ file: URL) -> [CFString: Any] {
        CGImageSourceCreateWithURL(file as CFURL, nil).flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) } as? [CFString: Any] ?? [:]
    }
    private func size(_ file: URL) -> [Int] { [about(file)[kCGImagePropertyPixelWidth] as? Int ?? 0, about(file)[kCGImagePropertyPixelHeight] as? Int ?? 0] }
    private func type(_ file: URL) -> String { CGImageSourceCreateWithURL(file as CFURL, nil).flatMap(CGImageSourceGetType) as String? ?? "" }
    /// The colour at a place, with y down from the top.
    private func color(_ file: URL, _ x: Double, _ y: Double) -> [Int] {
        let image = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(file as CFURL, nil)!, 0, nil)!
        var pixel = [UInt8](repeating: 0, count: 4)
        let c = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.draw(image, in: CGRect(x: -x * Double(image.width), y: -(1 - y) * Double(image.height), width: Double(image.width), height: Double(image.height)))
        return pixel.map(Int.init)
    }
    private func isRed(_ c: [Int]) -> Bool { c[0] > 200 && c[1] < 60 && c[2] < 60 }
    private func fails(_ file: URL, _ action: FileAction, _ why: FileFailure, line: UInt = #line) async {
        do {
            let new = try await FileMaker.make(file, action, in: out)
            XCTFail("made \(String(describing: new))", line: line)
        } catch { XCTAssertEqual(error as? FileFailure, why, line: line) }
    }

    // MARK: Pictures

    func testAPhotoGetsSmallerAndStaysUpright() async throws {
        let photo = file("photo.jpg")
        // As a phone keeps it when it was held upright: lying down, with a note to turn it.
        Sample.picture(photo, .jpeg, [Sample.image(4000, 3000)], orientation: 6)
        let made = try await FileMaker.make(photo, .smaller, in: out), new = try XCTUnwrap(made)
        XCTAssertEqual(type(new), "public.jpeg")
        XCTAssertEqual(new.pathExtension, "jpg")
        XCTAssertEqual(size(new), [1920, 2560])
        XCTAssertEqual(about(new)[kCGImagePropertyOrientation] as? Int ?? 1, 1)
        XCTAssertLessThan(FileMaker.size(new), FileMaker.size(photo))
        // Turned a quarter clockwise, the top left corner is at the top right.
        XCTAssertTrue(isRed(color(new, 0.95, 0.05)), "\(color(new, 0.95, 0.05))")
        XCTAssertFalse(isRed(color(new, 0.05, 0.05)))
    }

    func testWhereItWasMadeIsGone() async throws {
        for (name, kind, action) in [("a.jpg", UTType.jpeg, FileAction.smaller), ("b.jpg", .jpeg, .convert(.png)), ("c.png", .png, .convert(.jpeg)), ("d.tiff", .tiff, .smaller), ("e.heic", .heic, .smaller)] {
            guard Sample.picture(file(name), kind, [Sample.image(3000, 1500)]) else { continue }
            if kind == .jpeg { XCTAssertNotNil(about(file(name))[kCGImagePropertyGPSDictionary], "or this test tests nothing") }
            let made = try await FileMaker.make(file(name), action, in: out), new = try XCTUnwrap(made, name)
            let all = about(new), words = "\(all)" + (String(data: try Data(contentsOf: new), encoding: .isoLatin1) ?? "")
            XCTAssertNil(all[kCGImagePropertyGPSDictionary], name)
            for secret in ["Amsterdam", "At home", "Latitude"] { XCTAssertFalse(words.contains(secret), "\(secret) in \(name)") }
        }
        let made = try await FileMaker.make(file("a.jpg"), .smaller, in: out)
        let exif = about(try XCTUnwrap(made))[kCGImagePropertyExifDictionary] as? [CFString: Any]
        XCTAssertEqual(exif?[kCGImagePropertyExifDateTimeOriginal] as? String, "2026:07:01 12:00:00", "the day may stay")
    }

    func testOnceSmallItIsLeftAlone() async throws {
        Sample.picture(file("small.jpg"), .jpeg, [Sample.image(800, 600)])
        let made = try await FileMaker.make(file("small.jpg"), .smaller, in: out), new = try XCTUnwrap(made)
        XCTAssertEqual(size(new), [800, 600], "never larger than it was, in pixels either")
        try FileManager.default.moveItem(at: new, to: file("again.jpg"))
        let again = try await FileMaker.make(file("again.jpg"), .smaller, in: out)
        XCTAssertNil(again)
    }

    func testTheKindStaysWhereThatMakesSense() async throws {
        Sample.picture(file("photo.png"), .png, [Sample.image(3000, 2000)])
        var made = try await FileMaker.make(file("photo.png"), .smaller, in: out)
        XCTAssertTrue(["jpg", "png"].contains(try XCTUnwrap(made).pathExtension))
        // See-through stays see-through.
        Sample.picture(file("logo.png"), .png, [Sample.image(5120, 2560, clear: true)])
        made = try await FileMaker.make(file("logo.png"), .smaller, in: out)
        var new = try XCTUnwrap(made)
        XCTAssertEqual(type(new), "public.png")
        XCTAssertEqual(about(new)[kCGImagePropertyHasAlpha] as? Bool, true)
        if Sample.picture(file("photo.heic"), .heic, [Sample.image(3000, 2000)]) {
            made = try await FileMaker.make(file("photo.heic"), .smaller, in: out)
            new = try XCTUnwrap(made)
            XCTAssertEqual(type(new), "public.heic")
            XCTAssertEqual(size(new)[0], 2560)
            XCTAssertEqual(Double(size(new)[1]), 1706.7, accuracy: 1)
        }
        Sample.picture(file("scan.tiff"), .tiff, [Sample.image(1000, 700)])
        made = try await FileMaker.make(file("scan.tiff"), .smaller, in: out)
        XCTAssertEqual(type(try XCTUnwrap(made)), "public.jpeg")
    }

    func testConvertingPictures() async throws {
        var sources = ["a.png": UTType.png, "b.tiff": .tiff]
        if Sample.picture(file("c.heic"), .heic, [Sample.image(3200, 1600)], orientation: 6) { sources["c.heic"] = .heic }
        for (name, kind) in sources {
            if kind != .heic { Sample.picture(file(name), kind, [Sample.image(3200, 1600)]) }
            let made = try await FileMaker.make(file(name), .convert(.jpeg), in: out), new = try XCTUnwrap(made)
            XCTAssertEqual(type(new), "public.jpeg", name)
            XCTAssertEqual(size(new), kind == .heic ? [1600, 3200] : [3200, 1600], "every pixel is still there: \(name)")
        }
        Sample.picture(file("d.jpg"), .jpeg, [Sample.image(640, 480)], orientation: 3)
        let made = try await FileMaker.make(file("d.jpg"), .convert(.png), in: out), new = try XCTUnwrap(made)
        XCTAssertEqual(type(new), "public.png")
        XCTAssertEqual(size(new), [640, 480])
        XCTAssertTrue(isRed(color(new, 0.95, 0.95)), "upside down")
    }

    func testSeeThroughBecomesWhiteAndNotBlack() async throws {
        Sample.picture(file("logo.png"), .png, [Sample.image(400, 400, busy: false, clear: true)])
        let made = try await FileMaker.make(file("logo.png"), .convert(.jpeg), in: out)
        let corner = color(try XCTUnwrap(made), 0.98, 0.02)
        XCTAssertTrue(corner.allSatisfy { $0 > 245 }, "\(corner)")
    }

    func testColoursForPrint() async throws {
        XCTAssertTrue(Sample.picture(file("print.jpg"), .jpeg, [Sample.image(600, 400, busy: false, space: CGColorSpaceCreateDeviceCMYK())]))
        let made = try await FileMaker.make(file("print.jpg"), .convert(.png), in: out), new = try XCTUnwrap(made)
        XCTAssertEqual(about(new)[kCGImagePropertyColorModel] as? String, kCGImagePropertyColorModelRGB as String)
        let red = color(new, 0.05, 0.05)
        XCTAssertTrue(red[0] > 180 && red[1] < 90, "\(red)")
    }

    func testWhatCannotBeDone() async throws {
        Sample.picture(file("pages.tiff"), .tiff, [Sample.image(100, 100), Sample.image(100, 100)])
        await fails(file("pages.tiff"), .convert(.jpeg), .severalPages)
        try Data("this is no picture".utf8).write(to: file("fake.jpg"))
        await fails(file("fake.jpg"), .smaller, .unreadable)
        await fails(file("nothing.jpg"), .smaller, .gone)
        try Data("this is no film".utf8).write(to: file("fake.mov"))
        await fails(file("fake.mov"), .smaller, .unreadable)
        await fails(file("fake.mov"), .convert(.mp4), .unreadable)
        try Data("this is no sound".utf8).write(to: file("fake.wav"))
        await fails(file("fake.wav"), .convert(.m4a), .unreadable)
    }

    // MARK: Films and sound

    private struct Film { var size: CGSize, codec: String, words: String }
    private func film(_ file: URL) async throws -> Film {
        let asset = AVURLAsset(url: file), tracks = try await asset.loadTracks(withMediaType: .video), track = try XCTUnwrap(tracks.first)
        let (size, turn, formats) = try await track.load(.naturalSize, .preferredTransform, .formatDescriptions)
        let shown = CGRect(origin: .zero, size: size).applying(turn).size, code = CMFormatDescriptionGetMediaSubType(formats[0])
        var words = ""
        for item in try await asset.load(.metadata) { words += "\(item.identifier?.rawValue ?? "") \((try? await item.load(.stringValue)) ?? "") " }
        return Film(size: shown, codec: String([24, 16, 8, 0].map { Character(UnicodeScalar(UInt8(code >> $0 & 255))) }), words: words)
    }

    func testAFilmGetsSmaller() async throws {
        try await Sample.film(file("lying.mov"), 2560, 1440)
        try await Sample.film(file("standing.mp4"), 2560, 1440, turned: true)
        for (name, wanted) in [("lying.mov", CGSize(width: 1920, height: 1080)), ("standing.mp4", CGSize(width: 1080, height: 1920))] {
            let seen = Seen()
            let made = try await FileMaker.make(file(name), .smaller, in: out) { seen.add($0) }, new = try XCTUnwrap(made)
            let film = try await film(new)
            XCTAssertEqual(film.size, wanted, name)
            XCTAssertTrue(["hvc1", "avc1"].contains(film.codec), film.codec)
            XCTAssertEqual(new.pathExtension, (name as NSString).pathExtension)
            XCTAssertFalse(film.words.contains("52.37"), film.words)
            XCTAssertTrue(seen.all.allSatisfy { (0...1).contains($0) })
        }
    }

    /// In letters anywhere in the file, or as macOS itself reads it.
    private func tells(_ file: URL) async throws -> Bool {
        if try Data(contentsOf: file).range(of: Data("52.3702".utf8)) != nil { return true }
        let asset = AVURLAsset(url: file)
        var items = try await asset.load(.metadata)
        for track in try await asset.load(.tracks) { items += try await track.load(.metadata) }
        for item in items { if let words = try? await item.load(.stringValue), words.contains("52.37") { return true } }
        return false
    }

    func testWhereAFilmWasMadeIsGone() async throws {
        for (index, place) in Sample.Place.allCases.enumerated() {
            let film = file("place-\(index).mov"), phone = file("place-\(index).mp4")
            try await Sample.film(film, 2560, 1440, place: place)
            let known = try await tells(film)
            XCTAssertTrue(known, "\(place): the original does say it")
            var jobs: [(URL, FileAction)] = [(film, .smaller), (film, .convert(.mp4))]
            if place == .phone { try FileManager.default.copyItem(at: film, to: phone) }
            // Here it is not even in letters.
            if place == .onlyThat { try await Sample.film(phone, 2560, 1440, place: place) }
            if [.phone, .onlyThat].contains(place) {
                let known = try await tells(phone)
                XCTAssertTrue(known, "\(place): the original does say it")
                jobs.append((phone, .smaller))
            }
            for (film, action) in jobs {
                let folder = out.appendingPathComponent(UUID().uuidString)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let made = try await FileMaker.make(film, action, in: folder), new = try XCTUnwrap(made)
                let known = try await tells(new)
                XCTAssertFalse(known, "\(place), \(film.pathExtension), \(action)")
            }
        }
    }

    func testAFilmThatWouldGrowStops() async throws {
        try await Sample.film(file("tiny.mp4"), 320, 180, rate: 20_000)
        let new = try await FileMaker.make(file("tiny.mp4"), .smaller, in: out)
        XCTAssertNil(new)
    }

    func testAFilmGetsAnotherWrapping() async throws {
        try await Sample.film(file("clip.mov"), 640, 360)
        let made = try await FileMaker.make(file("clip.mov"), .convert(.mp4), in: out), new = try XCTUnwrap(made), film = try await film(new)
        XCTAssertEqual(new.pathExtension, "mp4")
        XCTAssertEqual(film.size, CGSize(width: 640, height: 360))
        XCTAssertEqual(film.codec, "avc1", "nothing was squeezed again")
        XCTAssertEqual(try FileHandle(forReadingFrom: new).read(upToCount: 12)?.suffix(8).prefix(4), Data("ftyp".utf8))
        XCTAssertFalse(film.words.contains("52.37"), film.words)
    }

    func testSoundBecomesM4A() async throws {
        for (name, rate, bits) in [("a.wav", 44_100.0, 16), ("b.aiff", 48_000, 24), ("c.caf", 96_000, 24), ("d.flac", 44_100, 16)] {
            try Sample.sound(file(name), rate: rate, bits: bits)
            let made = try await FileMaker.make(file(name), .convert(.m4a), in: out), new = try XCTUnwrap(made, name)
            let audio = try AVAudioFile(forReading: new)
            XCTAssertEqual(audio.fileFormat.streamDescription.pointee.mFormatID, kAudioFormatMPEG4AAC, name)
            XCTAssertEqual(Double(audio.length) / audio.processingFormat.sampleRate, 1, accuracy: 0.1, name)
        }
    }

    /// The name of a song stays, and where it was recorded does not.
    func testWhereSoundWasMadeIsGone() async throws {
        let source = file("tagged.m4a"), plain = file("plain.m4a")
        try await Sample.tagged(source, place: true)
        try await Sample.tagged(plain, place: false)
        let known = try await tells(source)
        XCTAssertTrue(known, "the original does say it")
        for file in [source, plain] {
            let folder = out.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let made = try await FileMaker.make(file, .convert(.m4a), in: folder), new = try XCTUnwrap(made), known = try await tells(new)
            XCTAssertFalse(known)
            var words: [String] = []
            for item in try await AVURLAsset(url: new).load(.commonMetadata) { if let text = try? await item.load(.stringValue) { words.append(text) } }
            XCTAssertEqual(Set(words), ["My Song", "Paper Harbour", "Record"])
        }
    }

}

/// What a closure on another thread told.
final class Seen: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Double] = []
    func add(_ value: Double) { lock.withLock { values.append(value) } }
    var all: [Double] { lock.withLock { values } }
}
