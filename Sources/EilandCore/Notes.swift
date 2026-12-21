import Foundation

/// One thing on the notepad.
public struct Note: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case text, link, image, file }

    public var id: UUID
    public var kind: Kind
    /// The text itself, the address of a link, or the name of a file.
    public var text: String
    /// Title of a link, if the source gave one.
    public var title: String?
    /// File in the notepad's own folder: a dropped picture, or something an app handed over as a copy.
    public var attachment: String?
    /// Small preview in the notepad's own folder.
    public var thumbnail: String?
    /// Finds a dropped file again after it was moved or renamed.
    public var bookmark: Data?
    public var created: Date

    public init(kind: Kind, text: String, title: String? = nil, attachment: String? = nil,
                thumbnail: String? = nil, bookmark: Data? = nil, created: Date = Date()) {
        id = UUID()
        self.kind = kind
        self.text = text
        self.title = title
        self.attachment = attachment
        self.thumbnail = thumbnail
        self.bookmark = bookmark
        self.created = created
    }

    /// Text becomes a link when it is nothing but a web address. nil when there is nothing in it.
    public init?(typed raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        self.init(kind: Self.webAddress(text) == nil ? .text : .link, text: text)
    }

    public static func webAddress(_ text: String) -> URL? {
        guard !text.contains(where: \.isWhitespace), let url = URL(string: text),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host(), !host.isEmpty else { return nil }
        return url
    }

    /// First line in the list.
    public var headline: String {
        switch kind {
        case .text: text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        case .link: title ?? Self.webAddress(text)?.host()?.replacingOccurrences(of: "www.", with: "") ?? text
        case .image: title ?? tr("Picture", "Afbeelding")
        case .file: text
        }
    }
}

/// The notepad on disk: one JSON file plus a folder with pictures.
public struct NoteArchive: Sendable {
    public let folder: URL
    public var attachments: URL { folder.appendingPathComponent("Attachments", isDirectory: true) }
    private var file: URL { folder.appendingPathComponent("notes.json") }

    public struct Contents: Codable, Equatable, Sendable {
        public var notes: [Note] = []
        /// What was being typed when the island closed.
        public var draft = ""
        public init(notes: [Note] = [], draft: String = "") {
            self.notes = notes
            self.draft = draft
        }
    }

    public init(folder: URL) { self.folder = folder }

    /// A damaged file is set aside instead of overwritten. Throws when there is a file that cannot be read or
    /// set aside: saving would then destroy it.
    public func load() throws -> Contents {
        let data: Data
        do { data = try Data(contentsOf: file) } catch CocoaError.fileReadNoSuchFile { return Contents() }
        if let contents = try? JSONDecoder().decode(Contents.self, from: data) {
            removeLeftovers(besides: contents.notes)
            return contents
        }
        let stamp = Int(Date().timeIntervalSince1970)
        try FileManager.default.moveItem(at: file, to: folder.appendingPathComponent("\(Self.damaged)\(stamp).json"))
        return Contents()
    }

    private static let damaged = "notes-damaged-"

    /// Files of notes that were deleted just before the app was killed.
    private func removeLeftovers(besides notes: [Note]) {
        let manager = FileManager.default
        // A damaged list may still refer to them.
        guard let names = try? manager.contentsOfDirectory(atPath: folder.path), !names.contains(where: { $0.hasPrefix(Self.damaged) }),
              let found = try? manager.contentsOfDirectory(atPath: attachments.path) else { return }
        let used = Set(notes.flatMap { [$0.attachment, $0.thumbnail] }.compactMap { $0?.split(separator: "/").first.map(String.init) })
        for name in found where !used.contains(name) { try? manager.removeItem(at: attachments.appendingPathComponent(name)) }
    }

    public func save(_ contents: Contents) throws {
        try prepare()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(contents).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    /// Creates the folder, readable by this user only.
    public func prepare() throws {
        try FileManager.default.createDirectory(at: attachments, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
    }

    /// `name` is a file, or a file in a folder of its own. Never leads outside the notepad's folder.
    public func url(_ name: String) -> URL {
        name.split(separator: "/").filter { $0 != ".." && $0 != "." }.suffix(2)
            .reduce(attachments) { $0.appendingPathComponent(String($1)) }
    }

    /// A folder for files that keep their own name, so that a second image.png does not replace the first.
    public func newFolder() throws -> URL {
        let folder = attachments.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return folder
    }

    /// How a note refers to a file in such a folder.
    public func name(of file: URL) -> String { file.pathComponents.suffix(2).joined(separator: "/") }

    public func write(_ data: Data, extension suffix: String) throws -> String {
        try prepare()
        let name = UUID().uuidString + "." + suffix
        try data.write(to: url(name), options: .atomic)
        return name
    }

    public func removeFiles(of note: Note) {
        for name in [note.attachment, note.thumbnail].compactMap({ $0 }) {
            try? FileManager.default.removeItem(at: url(name))
            // Its folder goes too once that is empty; rmdir refuses otherwise.
            if name.contains("/") { rmdir(url(name).deletingLastPathComponent().path) }
        }
    }
}
