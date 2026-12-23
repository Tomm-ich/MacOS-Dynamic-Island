import AVFoundation
import EilandCore
import ImageIO
import UniformTypeIdentifiers

/// Makes a smaller or another version of one file, with what macOS has for that. Writes only in the folder it is given,
/// and never touches the original.
enum FileMaker {
    /// - Returns: the new file, whose suffix says what it became. Nil when it would not get smaller.
    static func make(_ file: URL, _ action: FileAction, in folder: URL, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> URL? {
        guard FileManager.default.fileExists(atPath: file.path) else { throw FileFailure.gone }
        let kind = FileKind(file)
        do {
            let new: URL?
            switch action {
            case .smaller where kind.isPicture: new = try smallerPicture(file, kind, folder)
            case .smaller where kind.isFilm:
                new = try await film(file, [AVAssetExportPresetHEVC1920x1080, AVAssetExportPreset1920x1080], as: kind == .mov ? .mov : .mp4, folder, atMost: size(file), progress)
            case .convert(let wanted) where wanted.isPicture:
                new = try write(picture(file), as: wanted, quality: 0.9, folder)
            // What is inside usually stays as it is, and only gets another wrapping.
            case .convert(.mp4): new = try await film(file, [AVAssetExportPresetPassthrough, AVAssetExportPresetHighestQuality], as: .mp4, folder, progress)
            case .convert(.m4a): new = try await film(file, [AVAssetExportPresetAppleM4A], as: .m4a, folder, progress)
            default: throw FileFailure.unreadable
            }
            try Task.checkCancellation()
            guard let new, action != .smaller || FileRules.isWorthIt(size(new), was: size(file)) else { return nil }
            return new
        } catch { throw failure(error) }
    }

    static func size(_ file: URL) -> Int64 {
        var info = stat()
        return stat(file.path, &info) == 0 ? Int64(info.st_size) : 0
    }

    /// In our own words, except when it was called off.
    static func failure(_ error: Error) -> Error {
        if error is FileFailure || error is CancellationError { return error }
        var next: NSError? = error as NSError
        while let error = next {
            switch (error.domain, error.code) {
            case (NSPOSIXErrorDomain, Int(ENOSPC)), (NSPOSIXErrorDomain, Int(EDQUOT)), (NSCocoaErrorDomain, NSFileWriteOutOfSpaceError),
                 (AVFoundationErrorDomain, AVError.Code.diskFull.rawValue): return FileFailure.diskFull
            case (AVFoundationErrorDomain, AVError.Code.contentIsProtected.rawValue), (AVFoundationErrorDomain, AVError.Code.contentIsNotAuthorized.rawValue): return FileFailure.locked
            case (NSCocoaErrorDomain, NSFileNoSuchFileError), (NSCocoaErrorDomain, NSFileReadNoSuchFileError): return FileFailure.gone
            default: next = error.userInfo[NSUnderlyingErrorKey] as? NSError
            }
        }
        return FileFailure.unreadable
    }

    // MARK: Pictures

    private struct Picture {
        var image: CGImage
        var about: [CFString: Any]
    }

    /// Upright, however the camera was held.
    private static func picture(_ file: URL, longest: Int? = nil) throws -> Picture {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary), CGImageSourceGetCount(source) > 0 else { throw FileFailure.unreadable }
        // Only the first would be left of an animation or a scan. A photo from an iPhone has more than one inside as well,
        // but there it is clear which is meant.
        let type = CGImageSourceGetType(source) as String? ?? ""
        if CGImageSourceGetCount(source) > 1, !["public.heic", "public.heif", "public.jpeg", "public.avif"].contains(type) { throw FileFailure.severalPages }
        let index = CGImageSourceGetPrimaryImageIndex(source)
        let about = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] ?? [:]
        guard let width = about[kCGImagePropertyPixelWidth] as? Int, let height = about[kCGImagePropertyPixelHeight] as? Int else { throw FileFailure.unreadable }
        let whole = max(width, height), turned = (about[kCGImagePropertyOrientation] as? Int ?? 1) != 1
        let image: CGImage?
        if turned || whole > longest ?? whole {
            image = CGImageSourceCreateThumbnailAtIndex(source, index, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: min(whole, longest ?? whole), kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        } else {
            image = CGImageSourceCreateImageAtIndex(source, index, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        }
        guard let image else { throw FileFailure.unreadable }
        return Picture(image: image, about: harmless(about))
    }

    /// The day and the camera may stay. Where it was made may not, and neither may anything else that apps wrote into it.
    private static func harmless(_ about: [CFString: Any]) -> [CFString: Any] {
        func only(_ keys: [CFString], of name: CFString) -> [CFString: Any]? {
            guard let all = about[name] as? [CFString: Any] else { return nil }
            let kept = all.filter { keys.contains($0.key) }
            return kept.isEmpty ? nil : kept
        }
        var kept: [CFString: Any] = [:]
        kept[kCGImagePropertyExifDictionary] = only([
            kCGImagePropertyExifDateTimeOriginal, kCGImagePropertyExifDateTimeDigitized, kCGImagePropertyExifOffsetTimeOriginal, kCGImagePropertyExifOffsetTimeDigitized,
            kCGImagePropertyExifFNumber, kCGImagePropertyExifExposureTime, kCGImagePropertyExifISOSpeedRatings, kCGImagePropertyExifFocalLength, kCGImagePropertyExifLensModel],
            of: kCGImagePropertyExifDictionary)
        kept[kCGImagePropertyTIFFDictionary] = only([kCGImagePropertyTIFFMake, kCGImagePropertyTIFFModel, kCGImagePropertyTIFFDateTime], of: kCGImagePropertyTIFFDictionary)
        for key in [kCGImagePropertyDPIWidth, kCGImagePropertyDPIHeight] { kept[key] = about[key] }
        return kept
    }

    private static func smallerPicture(_ file: URL, _ kind: FileKind, _ folder: URL) throws -> URL {
        let picture = try picture(file, longest: FileRules.longestSide)
        // Only PNG keeps what is see-through and works everywhere.
        if kind != .jpeg, kind != .heic, !isOpaque(picture.image) { return try write(picture, as: .png, quality: 1, folder) }
        switch kind {
        // An older Mac cannot write HEIC.
        case .heic: return try (try? write(picture, as: .heic, quality: 0.7, folder)) ?? write(picture, as: .jpeg, quality: 0.75, folder)
        case .png:
            // Fine for a screenshot, which stays sharp that way. For a photo PNG is the wrong kind.
            let png = try write(picture, as: .png, quality: 1, folder)
            if size(png) * 5 <= size(file) * 3 { return png }
            let jpeg = try write(picture, as: .jpeg, quality: 0.8, folder)
            return size(jpeg) < size(png) ? jpeg : png
        default: return try write(picture, as: .jpeg, quality: 0.75, folder)
        }
    }

    private static func write(_ picture: Picture, as kind: FileKind, quality: Double, _ folder: URL) throws -> URL {
        let type: UTType = kind == .jpeg ? .jpeg : kind == .heic ? .heic : .png
        let file = folder.appendingPathComponent("picture." + kind.suffix)
        var image = picture.image
        let model = image.colorSpace?.model
        // JPEG has no see-through, and would make it black. Colours for print do not fit in a PNG.
        if (kind == .jpeg && !isOpaque(image)) || (model != .rgb && model != .monochrome) { image = try flat(image, onWhite: kind == .jpeg) }
        guard let destination = CGImageDestinationCreateWithURL(file as CFURL, type.identifier as CFString, 1, nil) else { throw FileFailure.unreadable }
        var about = picture.about
        about[kCGImageDestinationLossyCompressionQuality] = quality
        CGImageDestinationAddImage(destination, image, about as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw hasRoom(folder) ? FileFailure.unreadable : FileFailure.diskFull }
        return file
    }

    /// Many a picture could be see-through, but is not.
    private static func isOpaque(_ image: CGImage) -> Bool {
        if [.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo) { return true }
        var alpha = [UInt8](repeating: 0, count: image.width * image.height)
        guard let context = CGContext(data: &alpha, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return alpha.allSatisfy { $0 == 255 }
    }

    private static func flat(_ image: CGImage, onWhite: Bool) throws -> CGImage {
        let own = image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil }
        let info: CGImageAlphaInfo = onWhite ? .noneSkipLast : .premultipliedLast
        guard let space = own ?? CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info.rawValue) else { throw FileFailure.unreadable }
        let all = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        if onWhite { context.setFillColor(CGColor(gray: 1, alpha: 1)); context.fill(all) }
        context.draw(image, in: all)
        guard let new = context.makeImage() else { throw FileFailure.unreadable }
        return new
    }

    private static func hasRoom(_ folder: URL) -> Bool {
        let room = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity
        return (room ?? .max) > 20_000_000
    }

    // MARK: Films and sound

    /// Tries these ways in turn, because not every Mac and not every film can do all of them.
    /// - Parameter atMost: a new film that gets larger than this is of no use, so it stops there.
    private static func film(_ file: URL, _ presets: [String], as type: AVFileType, _ folder: URL, atMost: Int64? = nil,
                             _ progress: @escaping @Sendable (Double) -> Void) async throws -> URL? {
        let asset = AVURLAsset(url: file)
        if try await asset.load(.hasProtectedContent) { throw FileFailure.locked }
        let about = type == .m4a ? try await withoutPlace(asset) : try await harmless(asset)
        let suffix = type == .mov ? "mov" : type == .mp4 ? "mp4" : "m4a"
        var last: Error = FileFailure.unreadable
        for preset in presets {
            try Task.checkCancellation()
            guard await AVAssetExportSession.compatibility(ofExportPreset: preset, with: asset, outputFileType: type),
                  let session = AVAssetExportSession(asset: asset, presetName: preset) else { continue }
            let new = folder.appendingPathComponent("film." + suffix)
            try? FileManager.default.removeItem(at: new)
            session.outputURL = new
            session.outputFileType = type
            session.shouldOptimizeForNetworkUse = true
            if let about {
                session.metadata = about
                // A place can also be in the track itself, or in one of its own. This takes it out there.
                session.metadataItemFilter = .forSharing()
            }
            await run(session, new, atMost: atMost, progress)
            try Task.checkCancellation()
            if session.status == .completed { return new }
            // Larger than it was already.
            if session.status == .cancelled { return nil }
            last = failure(session.error ?? FileFailure.unreadable)
            // Another way does not make more room.
            if last as? FileFailure == .diskFull || last as? FileFailure == .locked { break }
        }
        throw last
    }

    private static func run(_ session: AVAssetExportSession, _ file: URL, atMost: Int64?, _ progress: @escaping @Sendable (Double) -> Void) async {
        nonisolated(unsafe) let session = session
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await session.export() }
            group.addTask {
                while [.unknown, .waiting, .exporting].contains(session.status) {
                    if Task.isCancelled || size(file) > atMost ?? .max {
                        // More than once if need be: before it has really begun, nobody listens.
                        session.cancelExport()
                        usleep(20_000)
                    } else {
                        progress(Double(session.progress))
                        try? await Task.sleep(for: .seconds(0.1))
                    }
                }
            }
        }
    }

    /// The same for a film. What macOS itself calls fit for sharing still says where an MP4 was made.
    private static func harmless(_ asset: AVAsset) async throws -> [AVMetadataItem] {
        let may: [AVMetadataKey] = [.commonKeyTitle, .commonKeyArtist, .commonKeyAlbumName, .commonKeyArtwork, .commonKeyCreationDate, .commonKeyMake, .commonKeyModel]
        return try await asset.load(.metadata).filter { $0.commonKey.map(may.contains) == true }
    }

    /// A song has more that is worth keeping, so there only the place goes. nil when it has none, and all may stay.
    private static func withoutPlace(_ asset: AVAsset) async throws -> [AVMetadataItem]? {
        let all = try await asset.load(.metadata)
        let kept = all.filter { item in
            let name = item.identifier?.rawValue.lowercased() ?? ""
            return item.commonKey != .commonKeyLocation && !["loci", "xyz", "location"].contains { name.contains($0) }
        }
        return kept.count == all.count ? nil : kept
    }
}
