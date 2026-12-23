import CoreGraphics
import Foundation

/// A kind of file that Eiland can do something with. Told from the name alone: as long as a file only hangs above the
/// island, nothing is opened, and macOS has nothing to ask permission for.
public enum FileKind: String, CaseIterable, Sendable {
    case jpeg, heic, png, tiff, webp, avif, mov, mp4, m4v, wav, aiff, caf, flac, m4a, other

    public init(name: String) {
        switch (name as NSString).pathExtension.lowercased() {
        case "jpg", "jpeg", "jpe": self = .jpeg
        case "heic", "heif", "hif": self = .heic
        case "png": self = .png
        case "tif", "tiff": self = .tiff
        case "webp": self = .webp
        case "avif": self = .avif
        case "mov", "qt": self = .mov
        case "mp4": self = .mp4
        case "m4v": self = .m4v
        case "wav", "wave": self = .wav
        case "aif", "aiff", "aifc": self = .aiff
        case "caf": self = .caf
        case "flac": self = .flac
        case "m4a": self = .m4a
        default: self = .other
        }
    }

    /// A folder can have any name.
    public init(_ file: URL) { self = file.hasDirectoryPath ? .other : FileKind(name: file.lastPathComponent) }

    public var isPicture: Bool { [.jpeg, .heic, .png, .tiff, .webp, .avif].contains(self) }
    public var isFilm: Bool { [.mov, .mp4, .m4v].contains(self) }
    public var isSound: Bool { [.wav, .aiff, .caf, .flac, .m4a].contains(self) }
    public var canShrink: Bool { isPicture || isFilm }

    /// The one kind that is worth changing it into.
    public var becomes: FileKind? {
        switch self {
        case .heic, .png, .tiff, .webp, .avif: .jpeg
        case .jpeg: .png
        case .mov, .m4v: .mp4
        case .wav, .aiff, .caf, .flac: .m4a
        case .mp4, .m4a, .other: nil
        }
    }

    /// As people write it, and what stands behind the dot.
    public var name: String { rawValue.uppercased() }
    public var suffix: String { self == .jpeg ? "jpg" : self == .tiff ? "tif" : rawValue }
}

/// What the island offers to do with files that someone drops on it.
public enum FileAction: Hashable, Sendable {
    case airDrop, smaller, convert(FileKind)

    /// Only what works for all of them.
    public static func offered(for kinds: [FileKind]) -> [FileAction] {
        guard !kinds.isEmpty else { return [] }
        var actions: [FileAction] = [.airDrop]
        if kinds.allSatisfy(\.canShrink) { actions.append(.smaller) }
        if let one = kinds[0].becomes, kinds.allSatisfy({ $0.becomes == one }) { actions.append(.convert(one)) }
        return actions
    }

    public var title: String {
        switch self {
        case .airDrop: "AirDrop"
        case .smaller: tr("Make Smaller", "Maak kleiner")
        case .convert(let kind): tr("To \(kind.name)", "Naar \(kind.name)")
        }
    }

    /// While it is busy.
    public var doing: String {
        switch self {
        case .airDrop: "AirDrop"
        case .smaller: tr("Making smaller", "Kleiner maken")
        case .convert(let kind): tr("Converting to \(kind.name)", "Omzetten naar \(kind.name)")
        }
    }
}

public enum FileRules {
    /// Sharp on any screen, and a quarter of what the camera of a phone makes.
    public static let longestSide = 2560
    /// A few percent is no reason for a second file that looks a little worse.
    public static func isWorthIt(_ new: Int64, was old: Int64) -> Bool { new <= old - old / 20 }

    /// "Holiday (smaller).jpg", or with a number behind it when that name is taken.
    /// - Parameter suffix: what stands behind the dot of the result.
    public static func name(for original: String, _ action: FileAction, suffix: String, isTaken: (String) -> Bool) -> String {
        var stem = (original as NSString).deletingPathExtension
        if action == .smaller {
            // Not "Holiday (smaller) (smaller)".
            let mark = tr(" (smaller)", " (kleiner)")
            let old = NSRegularExpression.escapedPattern(for: mark) + "( [0-9]+)?$"
            if let old = stem.range(of: old, options: .regularExpression), old.lowerBound > stem.startIndex { stem.removeSubrange(old) }
            stem = shortened(stem, for: mark + suffix) + mark
        } else {
            stem = shortened(stem, for: suffix)
        }
        return free(stem, suffix, isTaken)
    }

    /// The same name, or with the first number that is free.
    public static func free(_ stem: String, _ suffix: String, _ isTaken: (String) -> Bool) -> String {
        let end = suffix.isEmpty ? "" : "." + suffix
        if !isTaken(stem + end) { return stem + end }
        for number in 2..<10_000 where !isTaken("\(stem) \(number)\(end)") { return "\(stem) \(number)\(end)" }
        return "\(UUID().uuidString)\(end)"
    }

    /// A Mac takes names of 255 bytes. Leaves room for a number too.
    private static func shortened(_ stem: String, for rest: String) -> String {
        var stem = stem
        while stem.utf8.count + rest.utf8.count > 248 { stem.removeLast() }
        return stem
    }
}

/// Why it did not work, for whoever dropped the file.
public enum FileFailure: Error, Equatable, Sendable {
    case gone, unreadable, severalPages, locked, diskFull, notSaved, noAirDrop

    public var words: String {
        switch self {
        case .gone: tr("The file is no longer there", "Het bestand is er niet meer")
        case .unreadable: tr("Cannot be opened", "Kan niet worden geopend")
        case .severalPages: tr("Has several pages or moves", "Heeft meer pagina’s of beweegt")
        case .locked: tr("Is protected", "Is beveiligd")
        case .diskFull: tr("Not enough room on the disk", "Te weinig ruimte op de schijf")
        case .notSaved: tr("Could not be saved", "Kon niet worden bewaard")
        case .noAirDrop: tr("Not available right now", "Nu niet beschikbaar")
        }
    }
}

/// How it went, in the words of the alert.
public struct FileReport: Equatable, Sendable {
    public enum Outcome: Equatable, Sendable { case made(URL, bytes: Int64), noSmaller, failed(FileFailure) }
    public struct Result: Equatable, Sendable {
        public var name: String
        public var bytes: Int64
        public var outcome: Outcome
        public init(name: String, bytes: Int64, outcome: Outcome) { (self.name, self.bytes, self.outcome) = (name, bytes, outcome) }
    }
    public enum Mood { case good, unchanged, bad }

    public var action: FileAction
    public var results: [Result]
    public init(action: FileAction, results: [Result]) { (self.action, self.results) = (action, results) }

    /// What there is to see in Finder.
    public var made: [URL] { results.compactMap { if case .made(let file, _) = $0.outcome { file } else { nil } } }

    public var mood: Mood {
        if made.count == results.count { return .good }
        return results.contains { if case .failed = $0.outcome { true } else { false } } ? .bad : .unchanged
    }

    public var title: String {
        guard results.count == 1, let only = results.first else {
            let all = results.count
            return made.isEmpty || made.count == all ? tr("\(all) Files", "\(all) bestanden") : tr("\(made.count) of \(all) Files", "\(made.count) van \(all) bestanden")
        }
        // Something else came out of it, so it has another name. Made smaller, it is still the same picture.
        if case .convert = action, let file = made.first { return file.lastPathComponent }
        return only.name
    }

    public var detail: String {
        // What went wrong matters more than what went right.
        for result in results {
            guard case .failed(let why) = result.outcome else { continue }
            // The name last, because that is what may be cut off.
            return results.count == 1 ? why.words : "\(why.words): \(result.name)"
        }
        if made.isEmpty { return tr("Already as small as it gets", "Kan niet kleiner") }
        if made.count < results.count { return tr("The rest is already small", "De rest is al klein genoeg") }
        guard action == .smaller else {
            if case .convert(let kind) = action { return tr("Converted to \(kind.name)", "Omgezet naar \(kind.name)") }
            return ""
        }
        let new = results.reduce(Int64(0)) { if case .made(_, let bytes) = $1.outcome { $0 + bytes } else { $0 } }
        let old = results.reduce(Int64(0)) { $0 + $1.bytes }
        // The same word in both languages.
        return "\(Self.size(new)), was \(Self.size(old))"
    }

    private static func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
}

/// Finds out whether files are being dragged. Another app says nothing about that, but it puts what it drags on the drag
/// pasteboard. Whoever moves a window or selects text puts nothing there. Looks once per drag, and only at the kinds.
public struct DragWatch {
    public static let file = "public.file-url"
    private var count: Int
    private var carriesFiles: Bool?

    public init(count: Int) { self.count = count }

    /// The button goes down. What is on the pasteboard now is from a drag before this one.
    public mutating func pressed(count: Int) { (self.count, carriesFiles) = (count, nil) }

    public mutating func isDraggingFiles(count new: () -> Int, types: () -> [String]) -> Bool {
        if let carriesFiles { return carriesFiles }
        guard new() != count else { return false }
        // The other app may still be filling it.
        let types = types()
        guard !types.isEmpty else { return false }
        carriesFiles = types.contains(Self.file)
        return carriesFiles == true
    }
}

/// Where a file counts as being above the island. Points as in `IslandGeometry`.
public enum DropZone {
    /// - Parameters:
    ///   - closed: the island as it is now. It is small, so aiming beside or just below it counts too.
    ///   - page: the island as it will be. Whoever makes it open is then above it.
    public static func opens(_ p: CGPoint, closed g: IslandGeometry, page: IslandGeometry, barHeight: CGFloat) -> Bool {
        let left = max(page.minX, g.minX - 50), right = min(page.maxX, g.maxX + 50)
        return p.x >= left && p.x <= right && p.y >= -2 && p.y <= max(barHeight, g.y + g.height) + 14
    }

    /// Closes a little further away than it opened, so that it does not flutter at the edge.
    public static func stays(_ p: CGPoint, page g: IslandGeometry) -> Bool {
        p.x >= g.minX - 24 && p.x <= g.maxX + 24 && p.y >= -2 && p.y <= g.y + g.height + 24
    }

    /// Every target has its own part of the whole island, from edge to edge, so there is nothing to miss.
    public static func target(at p: CGPoint, of count: Int, page g: IslandGeometry) -> Int? {
        guard count > 0, p.x >= g.minX, p.x <= g.maxX, p.y >= -2, p.y <= g.y + g.height + 2 else { return nil }
        return min(count - 1, Int((p.x - g.minX) / g.width * CGFloat(count)))
    }
}
