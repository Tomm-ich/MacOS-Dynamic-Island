import AppKit
import EilandCore
import ImageIO
import Observation
import UniformTypeIdentifiers

/// The notepad: takes in text, links, pictures and files, and gives them back.
@MainActor @Observable
final class NotesStore {
    enum Incoming: Sendable {
        case text(String)
        case link(URL, title: String?)
        case image(Data)
        case file(URL)
        /// A copy an app made for us, already in our own folder.
        case ownFile(URL)
    }

    private(set) var notes: [Note] = []
    var draft = "" { didSet { if draft != oldValue { saveSoon() } } }
    /// The note that is being changed in the text field.
    private(set) var editing: UUID?
    private(set) var copied: UUID?
    private(set) var deleted: (note: Note, index: Int)?
    /// Saving went wrong; shown on the page until it works again.
    private(set) var failed = false
    /// Files that other apps are still writing for us.
    @ObservationIgnored private(set) var expected = 0

    @ObservationIgnored let archive: NoteArchive
    @ObservationIgnored var clipboard = NSPasteboard.general
    @ObservationIgnored private var thumbnails: [String: NSImage] = [:]
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var copiedTask: Task<Void, Never>?
    @ObservationIgnored private var undoTask: Task<Void, Never>?
    @ObservationIgnored private let promises = OperationQueue()
    /// What was being typed when the user started to change an older note.
    @ObservationIgnored private var setAside = ""
    /// What is on disk. nil as long as the file there cannot be read; then nothing may be written over it.
    @ObservationIgnored private var saved: NoteArchive.Contents?

    init(folder: URL) {
        archive = NoteArchive(folder: folder)
        saved = try? archive.load()
        notes = saved?.notes ?? []
        draft = saved?.draft ?? ""
        failed = saved == nil
    }

    // MARK: Add

    /// The note that was added, or nil when there was nothing useful in it.
    @discardableResult
    func add(_ incoming: [Incoming]) -> Note? {
        let new = incoming.compactMap(make)
        guard !new.isEmpty else { return nil }
        guard save(new + notes) else {
            new.forEach(archive.removeFiles)
            return nil
        }
        return new.first
    }

    /// Takes what is in the text field, as a new note or as the changed version of an old one.
    func commitDraft() -> Note? {
        guard var note = Note(typed: draft) else { return nil }
        var list = notes
        if let index = notes.firstIndex(where: { $0.id == editing }) {
            list[index].kind = note.kind
            list[index].text = note.text
            list[index].title = nil
            note = list[index]
        } else {
            list.insert(note, at: 0)
        }
        // If it does not reach the disk, the text stays where it was typed.
        guard save(list, draft: setAside) else { return nil }
        stopEditing()
        return note
    }

    func edit(_ note: Note) {
        guard note.kind == .text || note.kind == .link, editing != note.id else { return }
        settleEditing()
        guard editing == nil else { return }
        setAside = draft
        editing = note.id
        draft = note.text
    }

    /// Escape: the note stays as it was.
    func cancelEditing() { if editing != nil { stopEditing() } }

    /// Closing the island in the middle of a change keeps the change.
    func settleEditing() {
        guard editing != nil else { return }
        if Note(typed: draft) == nil { stopEditing() } else { _ = commitDraft() }
    }

    private func stopEditing() {
        editing = nil
        draft = setAside
        setAside = ""
    }

    private func make(_ item: Incoming) -> Note? {
        switch item {
        case .text(let text):
            return Note(typed: text)
        case .link(let url, let title):
            guard let web = Note(typed: url.absoluteString) else { return nil }
            let clean = title?.trimmingCharacters(in: .whitespacesAndNewlines)
            return Note(kind: web.kind, text: web.text, title: clean == web.text || clean?.isEmpty != false ? nil : clean)
        case .image(let data):
            guard let png = Self.png(data) else { return nil }
            guard let name = try? archive.write(png, extension: "png") else { failed = true; return nil }
            return Note(kind: .image, text: "", attachment: name, thumbnail: thumbnail(of: archive.url(name)))
        case .file(let url):
            // macOS clears these away by itself, so a reminder of the place would soon lead nowhere.
            if Self.isTemporary(url), let folder = try? archive.newFolder() {
                let copy = folder.appendingPathComponent(url.lastPathComponent)
                if (try? FileManager.default.copyItem(at: url, to: copy)) != nil { return make(.ownFile(copy)) }
                try? FileManager.default.removeItem(at: folder)
            }
            return Note(kind: Self.isImage(url) ? .image : .file, text: url.lastPathComponent, title: url.lastPathComponent,
                        thumbnail: Self.isImage(url) ? thumbnail(of: url) : nil, bookmark: try? url.bookmarkData())
        case .ownFile(let url):
            return Note(kind: Self.isImage(url) ? .image : .file, text: url.lastPathComponent, title: url.lastPathComponent,
                        attachment: archive.name(of: url), thumbnail: Self.isImage(url) ? thumbnail(of: url) : nil)
        }
    }

    private static func isImage(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) ?? false
    }

    /// For example a fresh screenshot, dragged from the corner of the screen.
    private static func isTemporary(_ url: URL) -> Bool {
        let path = url.resolvingSymlinksInPath().path
        return path.hasPrefix("/tmp/") || path.hasPrefix("/private/tmp/")
            || ["/var/folders/", "/Library/Caches/", "/Data/tmp/"].contains(where: path.contains)
    }

    private static func png(_ data: Data) -> Data? {
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return data }
        return NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:])
    }

    private func thumbnail(of url: URL) -> String? {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: 160] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options),
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return nil }
        return try? archive.write(data, extension: "png")
    }

    // MARK: Read what was dropped or pasted

    static let types: [NSPasteboard.PasteboardType] =
        [.fileURL, .URL, .string, .png, .tiff] + NSFilePromiseReceiver.readableDraggedTypes.map { .init($0) }

    static func read(_ pasteboard: NSPasteboard) -> [Incoming] {
        let files = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if !files.isEmpty { return files.map(Incoming.file) }
        // Copied from Word or Excel, text comes with a picture of itself.
        let kinds = pasteboard.types ?? []
        if kinds.contains(.html) || kinds.contains(.rtf), !kinds.contains(.URL),
           let text = pasteboard.string(forType: .string), !text.isEmpty { return [.text(text)] }
        // Dragging a picture out of a web page offers both the picture and its address: the picture is what was meant.
        if let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff) { return [.image(data)] }
        let links = (pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL] ?? [])
            .filter { Note.webAddress($0.absoluteString) != nil }
        if !links.isEmpty {
            let title = links.count == 1 ? pasteboard.string(forType: .init("public.url-name")) : nil
            return links.map { .link($0, title: title) }
        }
        return pasteboard.string(forType: .string).map { [.text($0)] } ?? []
    }

    /// Mail, Photos and browsers promise a file and only write it once we ask.
    func receivePromises(_ pasteboard: NSPasteboard, done: @escaping @MainActor (Note?) -> Void) -> Bool {
        let receivers = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver] ?? []
        guard !receivers.isEmpty else { return false }
        for receiver in receivers {
            guard let folder = try? archive.newFolder() else { failed = true; return false }
            receiver.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: promises) { url, error in
                let arrived = error == nil
                Task { @MainActor in
                    self.expected = max(0, self.expected - 1)
                    let note = arrived ? self.add([.ownFile(url)]) : nil
                    if !arrived { self.failed = true; rmdir(folder.path) }
                    done(note)
                }
            }
            expected += max(1, receiver.fileNames.count)
        }
        return true
    }

    /// For the system's own paste button, which hands over the clipboard without a permission dialog.
    static func read(_ providers: [NSItemProvider]) async -> [Incoming] {
        var found: [Incoming] = []
        for provider in providers {
            let has = { (type: UTType) in provider.hasItemConformingToTypeIdentifier(type.identifier) }
            if has(.utf8PlainText), has(.html) || has(.rtf), !has(.url),
               let data = await load(provider, .utf8PlainText), let text = String(data: data, encoding: .utf8) {
                found.append(.text(text))
            } else if has(.fileURL),
               let data = await load(provider, .fileURL), let url = URL(dataRepresentation: data, relativeTo: nil) {
                found.append(.file(url))
            } else if has(.image), let data = await load(provider, .image) {
                found.append(.image(data))
            } else if has(.url),
                      let data = await load(provider, .url), let url = URL(dataRepresentation: data, relativeTo: nil) {
                found.append(.link(url, title: provider.suggestedName))
            } else if let data = await load(provider, .utf8PlainText), let text = String(data: data, encoding: .utf8) {
                found.append(.text(text))
            }
        }
        return found
    }

    nonisolated private static func load(_ provider: NSItemProvider, _ type: UTType) async -> Data? {
        await withCheckedContinuation { continuation in
            _ = provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
                continuation.resume(returning: data)
            }
        }
    }

    // MARK: Use

    func location(of note: Note) -> URL? {
        if let name = note.attachment { return archive.url(name) }
        guard let bookmark = note.bookmark else { return nil }
        var stale = false
        return try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting], relativeTo: nil,
                        bookmarkDataIsStale: &stale)
    }

    func image(for note: Note) -> NSImage? {
        guard let name = note.thumbnail else {
            return note.kind == .file ? location(of: note).map { NSWorkspace.shared.icon(forFile: $0.path) } : nil
        }
        if let image = thumbnails[name] { return image }
        let image = NSImage(contentsOf: archive.url(name))
        thumbnails[name] = image
        return image
    }

    func copy(_ note: Note) {
        let pasteboard = clipboard
        // The file may be gone. Then leave what is on the clipboard alone.
        let file = location(of: note)
        if note.kind == .image || note.kind == .file {
            guard let file, FileManager.default.fileExists(atPath: file.path) else { return NSSound.beep() }
        }
        pasteboard.clearContents()
        switch note.kind {
        case .text:
            pasteboard.setString(note.text, forType: .string)
        case .link:
            if let url = URL(string: note.text) { pasteboard.writeObjects([url as NSURL]) }
            pasteboard.setString(note.text, forType: .string)
        case .image, .file:
            guard let url = file else { return }
            pasteboard.writeObjects([url as NSURL])
            if note.kind == .image, note.attachment != nil, let data = try? Data(contentsOf: url) {
                let type = UTType(filenameExtension: url.pathExtension)?.identifier
                pasteboard.setData(data, forType: type.map { .init($0) } ?? .png)
            }
        }
        copied = note.id
        copiedTask?.cancel()
        copiedTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.4))
            if !Task.isCancelled { self?.copied = nil }
        }
    }

    /// For dragging a note out of the island into another app.
    func provider(for note: Note) -> NSItemProvider {
        switch note.kind {
        case .text: NSItemProvider(object: note.text as NSString)
        case .link: URL(string: note.text).map { NSItemProvider(object: $0 as NSURL) } ?? NSItemProvider(object: note.text as NSString)
        case .image, .file: location(of: note).flatMap { NSItemProvider(contentsOf: $0) } ?? NSItemProvider(object: note.text as NSString)
        }
    }

    func open(_ note: Note) {
        let url = note.kind == .link ? Note.webAddress(note.text) : location(of: note)
        if let url { NSWorkspace.shared.open(url) } else { NSSound.beep() }
    }

    func delete(_ note: Note) {
        guard let index = notes.firstIndex(where: { $0.id == note.id }) else { return }
        if editing == note.id { cancelEditing() }
        var list = notes
        list.remove(at: index)
        guard save(list) else { return }
        forgetDeleted()
        deleted = (note, index)
        undoTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { self?.forgetDeleted() }
        }
    }

    func undoDelete() {
        guard let (note, index) = deleted else { return }
        var list = notes
        list.insert(note, at: min(index, list.count))
        guard save(list) else { return }
        undoTask?.cancel()
        deleted = nil
    }

    /// Only now do the files of a deleted note go too.
    private func forgetDeleted() {
        undoTask?.cancel()
        guard let note = deleted?.note else { return }
        deleted = nil
        archive.removeFiles(of: note)
    }

    // MARK: Save

    /// Called when the app quits, so the last typed words and a deleted file are settled.
    func finish() {
        settleEditing()
        forgetDeleted()
        // Only when there is something new to write.
        if saved != contents(notes, nil) { save(notes) }
    }

    private func saveSoon() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.8))
            if !Task.isCancelled, let self { self.save(self.notes) }
        }
    }

    /// A half-changed note is not a draft: after a restart it would show up as a new one.
    private func contents(_ list: [Note], _ draft: String?) -> NoteArchive.Contents {
        .init(notes: list, draft: draft ?? (editing == nil ? self.draft : setAside))
    }

    /// The list on screen changes only when the one on disk does. So what you see is what is safe.
    @discardableResult
    private func save(_ list: [Note], draft: String? = nil) -> Bool {
        saveTask?.cancel()
        var list = list
        if saved == nil {
            // The file could not be read at first. Perhaps now it can; its notes then come after the new ones.
            guard let old = try? archive.load() else { failed = true; return false }
            saved = old
            list += old.notes
        }
        let new = contents(list, draft)
        do { try archive.save(new) } catch { failed = true; return false }
        saved = new
        notes = list
        failed = false
        return true
    }
}
