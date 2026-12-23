import Foundation

/// What a new version of Eiland has to look like. Nothing here touches the network or the disk.
///
/// What makes an update safe is the signature: only whoever has our certificate can make an app that passes. All the
/// rest, such as the address, the size and the checksum, is there to stop early and to leave no strange files behind.
public enum Update {
    /// The certificate that every release since 3.4 is signed with, by its SHA-1. That is no secret, the key is.
    /// `scripts/make-certificate.sh` made it. Another number here locks out every Eiland that knows this one.
    public static let certificate = "3D686EB110B21DC7088FFB7304E1E818ED368F89"
    public static let identifier = "local.eiland"
    public static let feed = URL(string: "https://api.github.com/repos/Tomm-ich/MacOS-Dynamic-Island/releases/latest")!
    /// Where someone gets it by hand.
    public static let page = URL(string: "https://github.com/Tomm-ich/MacOS-Dynamic-Island/releases/latest")!
    public static let news = URL(string: "https://tomm-ich.github.io/MacOS-Dynamic-Island/whats-new.html")!
    static let file = "Eiland.zip"
    /// In bytes. Far more than Eiland needs, and too little to fill a disk.
    public static let largestAnswer = 2_000_000, largestFile = 80_000_000, largestApp = 400_000_000

    /// In the language that macOS has for this.
    public static func rule(identifier: String = identifier, certificate: String = certificate) -> String {
        "identifier \"\(identifier)\" and certificate leaf = H\"\(certificate)\""
    }

    public enum Problem: Error, Equatable {
        /// This time it did not work. Another time it may.
        case failed
        /// The file is what GitHub says it is, and still not an Eiland for this Mac. It will not be one tomorrow either.
        case refused
    }

    /// Only https, and only GitHub. A download moves on to the storage of GitHub, which has a name of its own.
    public static func isAllowed(_ url: URL, redirected: Bool = false) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil, url.port ?? 443 == 443,
              let host = url.host?.lowercased() else { return false }
        return host == "github.com" || host == "api.github.com" || (redirected && host.hasSuffix(".githubusercontent.com"))
    }

    public struct Release: Equatable, Sendable {
        public var version: AppVersion
        public var file: URL
        public var size: Int
        public var sha256: String

        public init(version: AppVersion, file: URL, size: Int, sha256: String) {
            (self.version, self.file, self.size, self.sha256) = (version, file, size, sha256)
        }
    }

    private struct Answer: Decodable {
        struct Asset: Decodable { var name: String, size: Int, digest: String?, browser_download_url: String }
        var tag_name: String, draft: Bool, prerelease: Bool, assets: [Asset]
    }

    /// Reads what GitHub says about the latest release. nil when that is nothing new.
    public static func release(in answer: Data, newerThan mine: AppVersion) throws -> Release? {
        guard answer.count <= largestAnswer, let latest = try? JSONDecoder().decode(Answer.self, from: answer) else { throw Problem.failed }
        if latest.draft || latest.prerelease { return nil }
        guard let version = AppVersion(tag: latest.tag_name) else { throw Problem.failed }
        guard version > mine else { return nil }
        let files = latest.assets.filter { $0.name == file }
        guard files.count == 1, let one = files.first, (1...largestFile).contains(one.size),
              let url = URL(string: one.browser_download_url), isAllowed(url),
              let digest = one.digest?.lowercased(), digest.hasPrefix("sha256:") else { throw Problem.failed }
        let sha256 = String(digest.dropFirst(7))
        guard sha256.utf8.count == 64, sha256.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { throw Problem.failed }
        return Release(version: version, file: url, size: one.size, sha256: sha256)
    }
}

/// Such as 3.4 or 14.4.1. Compared as numbers, so 3.10 comes after 3.9.
public struct AppVersion: Comparable, Sendable {
    /// As it was written.
    public let text: String
    private let parts: [Int]

    public init?(_ text: String) {
        let words = text.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...4).contains(words.count) else { return nil }
        var parts: [Int] = []
        for word in words {
            guard (1...6).contains(word.utf8.count), word.utf8.allSatisfy({ (48...57).contains($0) }), let number = Int(word) else { return nil }
            parts.append(number)
        }
        // 3.4.0 is 3.4.
        while parts.count > 1, parts.last == 0 { parts.removeLast() }
        (self.text, self.parts) = (text, parts)
    }

    /// Our tags are a "v" with the version behind it.
    public init?(tag: String) { self.init(tag.hasPrefix("v") ? String(tag.dropFirst()) : tag) }

    public static func == (a: Self, b: Self) -> Bool { a.parts == b.parts }
    public static func < (a: Self, b: Self) -> Bool { a.parts.lexicographicallyPrecedes(b.parts) }
}

/// What Eiland remembers between one look and the next. Nothing about the user, and it stays on this Mac.
public struct UpdateMemory: Codable, Equatable {
    /// The last look, whether it worked or not.
    public private(set) var looked: Date?
    private var failures = 0
    /// When these did not work on this Mac, so that the old version came back. That can be bad luck, so they get another
    /// chance after a week, and three in all.
    private var bad: [String: [Date]] = [:]
    /// The checksum of a file that did not pass. The same file gets another chance later, because macOS may be newer by then.
    private var refused: String?
    private var refusedAt: Date?
    /// The last version that someone heard about. Once is enough.
    private var told: String?

    public init() {}

    /// When to look again. The spread, from 0 to 1, keeps all the Macs in the world from asking at the same moment.
    public func next(start: Date, now: Date, spread: Double) -> Date {
        // Not at once: right after logging in there is enough to do.
        let first = start.addingTimeInterval((4 + 6 * spread) * 60)
        // In the future means that someone set the clock back.
        guard let looked, looked <= now else { return first }
        let hours: Double = failures == 0 ? 24 : min(24, pow(2, Double(min(failures, 6) - 1)))
        return max(first, looked.addingTimeInterval(hours * 3600 * (1 + spread / 8)))
    }

    public mutating func looked(at now: Date, well: Bool) {
        looked = now
        failures = well ? 0 : failures + 1
    }

    public mutating func isBad(_ version: AppVersion, now: Date) { bad[version.text, default: []].append(now) }

    public mutating func refuse(_ release: Update.Release, now: Date) { (refused, refusedAt) = (release.sha256, now) }

    public func avoids(_ release: Update.Release, now: Date) -> Bool {
        let week = 7 * 24 * 3600.0, tries = bad.first { AppVersion($0.key) == release.version }?.value ?? []
        if let last = tries.last { return tries.count > 2 || abs(now.timeIntervalSince(last)) < week }
        guard refused == release.sha256, let refusedAt else { return false }
        return abs(now.timeIntervalSince(refusedAt)) < week
    }

    /// True the first time for each version.
    public mutating func tells(_ version: AppVersion) -> Bool {
        guard told != version.text else { return false }
        told = version.text
        return true
    }
}

/// Looks through the list of a zip before anything is unpacked: one app and nothing beside it, no way out of the
/// folder, no links, and not too large. A zip names every file twice, once in front of the file and once at the end.
/// `ditto` goes by the first and most other tools by the second, so both have to say the same.
public enum UpdateArchive {
    private static let most = 5000

    public static func isSafe(_ zip: Data, app: String = "Eiland.app", largest: Int = Update.largestApp) -> Bool {
        zip.withUnsafeBytes { Reader(bytes: $0).isSafe(app: Array(app.utf8), largest: largest) }
    }

    private struct Reader {
        var bytes: UnsafeRawBufferPointer

        /// -1 when that is past the end, which is never a right answer.
        func number(_ at: Int, _ size: Int) -> Int {
            guard at >= 0, size >= 0, at <= bytes.count - size else { return -1 }
            return (0..<size).reduce(0) { $0 | Int(bytes[at + $1]) << (8 * $1) }
        }

        func text(_ at: Int, _ size: Int) -> [UInt8]? {
            guard at >= 0, size > 0, at <= bytes.count - size else { return nil }
            return Array(bytes[at..<(at + size)])
        }

        func isSafe(app: [UInt8], largest: Int) -> Bool {
            // The end, without a remark behind it.
            let end = bytes.count - 22
            guard number(end, 4) == 0x0605_4B50, number(end + 4, 4) == 0, number(end + 20, 2) == 0 else { return false }
            let count = number(end + 10, 2), list = number(end + 16, 4)
            guard (1...UpdateArchive.most).contains(count), number(end + 8, 2) == count, list + number(end + 12, 4) == end else { return false }
            var at = list, total = 0, files: [(start: Int, end: Int, loose: Bool)] = []
            for _ in 0..<count {
                guard number(at, 4) == 0x0201_4B50 else { return false }
                let flags = number(at + 8, 2), method = number(at + 10, 2), packed = number(at + 20, 4), size = number(at + 24, 4)
                let length = number(at + 28, 2), mode = number(at + 38, 4) >> 16, start = number(at + 42, 4)
                guard let name = text(at + 46, length), Self.isInside(name, app), flags & 1 == 0, method == 0 || method == 8 else { return false }
                // Only files and folders. Eiland has no links in it.
                guard [0, 0x4000, 0x8000].contains(mode & 0xF000) else { return false }
                total += size
                guard total <= largest else { return false }
                // The same file once more, in front of its contents.
                guard start >= 0, number(start, 4) == 0x0403_4B50, number(start + 8, 2) == method, text(start + 30, number(start + 26, 2)) == name else { return false }
                let loose = number(start + 6, 2) & 8 != 0
                guard loose || (number(start + 18, 4) == packed && number(start + 22, 4) == size) else { return false }
                files.append((start, start + 30 + length + number(start + 28, 2) + packed, loose))
                at += 46 + length + number(at + 30, 2) + number(at + 32, 2)
            }
            guard at == end else { return false }
            // One behind the other, with nothing hidden in between. After some of them come 16 bytes with their size.
            var place = 0
            for file in files.sorted(by: { $0.start < $1.start }) {
                guard place == file.start else { return false }
                place = file.end
                if file.loose { place += number(place, 4) == 0x0807_4B50 ? 16 : 12 }
            }
            return place == list
        }

        private static func isInside(_ name: [UInt8], _ app: [UInt8]) -> Bool {
            // The marks that macOS puts on the folder of the app. `ditto` keeps those beside it, and puts them back.
            if name == Array("._".utf8) + app { return true }
            var parts = name.split(separator: UInt8(ascii: "/"), omittingEmptySubsequences: false)
            // A folder ends with a slash.
            if parts.count > 1, parts.last?.isEmpty == true { parts.removeLast() }
            guard parts.first.map(Array.init) == app, !name.contains(0), !name.contains(UInt8(ascii: "\\")) else { return false }
            return parts.allSatisfy { !$0.isEmpty && Array($0) != Array(".".utf8) && Array($0) != Array("..".utf8) }
        }
    }
}
