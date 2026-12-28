#if DEBUG
import AppKit
import EilandCore

/// A drag from another app that does not exist. The window gets the same questions as from macOS.
final class PretendDrag: NSObject, NSDraggingInfo {
    let draggingPasteboard = NSPasteboard.withUniqueName()
    weak var window: NSWindow?
    var draggingLocation = CGPoint.zero
    init(_ window: NSWindow, _ things: [NSPasteboardWriting]) {
        self.window = window
        super.init()
        draggingPasteboard.clearContents()
        draggingPasteboard.writeObjects(things)
    }
    deinit { draggingPasteboard.releaseGlobally() }

    var draggingDestinationWindow: NSWindow? { window }
    var draggingSourceOperationMask: NSDragOperation { [.copy, .move, .generic, .link] }
    var draggedImageLocation: CGPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation = NSDraggingFormation.default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any],
                                using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
}

/// Part 10 as well: files that are dragged to the island, and what comes of it.
extension SelfTest {
    func droppedFiles() async {
        let folder = folder.absoluteURL.appendingPathComponent("dropped", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let panel = controller.panel, watch = controller.fileDrag
        guard let view = panel.contentView as? IslandHostingView else { return check(false, "there is a view") }
        var sent: [URL] = [], revealed: [URL] = [], count = 1, types: [String] = [], looked = 0
        model.files.share = { sent = $0; return true }
        model.files.reveal = { revealed = $0 }
        watch.count = { count }
        watch.types = { looked += 1; return types }
        let photo = folder.appendingPathComponent("Holiday.jpg"), other = folder.appendingPathComponent("Beach.heic")
        paint(photo, "public.jpeg", 3600, 2400)
        away()

        /// One step of a drag, as macOS tells it: first to whoever watches from outside, then to the window under the pointer.
        func drag(_ x: CGFloat, _ y: CGFloat, _ info: PretendDrag) -> NSDragOperation? {
            at = CGPoint(x: x, y: y)
            info.draggingLocation = CGPoint(x: panel.frame.width / 2 + x, y: panel.frame.height - y)
            watch.moved()
            return panel.ignoresMouseEvents ? nil : view.draggingUpdated(info)
        }
        func begin(_ things: [NSPasteboardWriting], _ kinds: [String]) -> PretendDrag {
            watch.pressed()
            (count, types, looked, down) = (count + 1, kinds, 0, true)
            return PretendDrag(panel, things)
        }
        func letGo() async { down = false; await wait(0.3) }
        let file = [DragWatch.file, "NSFilenamesPboardType"]

        // What must leave the island alone.
        watch.pressed()
        down = true
        let nothing = PretendDrag(panel, [])
        check(drag(0, 10, nothing) == nil && model.presentation == .idle, "a window that is moved past the island leaves it closed")
        await letGo()
        let text = begin(["Some text" as NSString], ["public.utf8-plain-text"])
        check(drag(0, 10, text) == nil && model.presentation == .idle, "text that is dragged leaves the island closed")
        _ = drag(20, 12, text)
        check(looked == 1, "looks once per drag at what it is")
        await letGo()

        // Closer and closer.
        var info = begin([photo as NSURL], file)
        check(drag(0, 300, info) == nil && looked == 0, "far away nobody looks at what is dragged")
        check(drag(0, 90, info) == nil && model.presentation == .idle, "a file just under the menu bar leaves the island closed")
        check(drag(model.metrics.width / 2 + 35, 20, info) == .copy && model.presentation == .drop, "beside the island is close enough")
        check(model.offer?.actions == [.airDrop, .smaller, .convert(.png)], "three targets for a photo")
        check(!model.hovering, "it is a drag, and not a pointer that rests on the island")
        let g = model.geometry, third = g.width / 3
        for (index, x) in [-third, 0, third].enumerated() {
            check(drag(x, 60, info) == .copy && model.offer?.lit == index, "target \(index + 1) lights up")
        }
        await look("drop-three")
        _ = drag(-third, 60, info)
        await look("drop-three-first")
        check(drag(0, g.y + g.height + 15, info) == [] && model.presentation == .drop && model.offer?.lit == nil, "just past the edge nothing is lit, and it stays open")
        await look("drop-three-none")
        check(drag(0, 260, info) == nil && model.presentation == .idle && panel.ignoresMouseEvents, "further away it closes, and the window lets everything through")
        await wait(0.5)
        // Escape, with the button still down.
        _ = drag(0, 20, info)
        view.draggingExited(info)
        check(model.offer == nil, "Escape closes it")
        await letGo()
        check(panel.ignoresMouseEvents || model.hovering, "and after that the window lets everything through again")
        away()
        await wait(0.4)

        // Two targets, and one.
        info = begin([folder.appendingPathComponent("Letter.wav") as NSURL], file)
        _ = drag(0, 20, info)
        _ = drag(third, 60, info)
        check(model.offer?.actions == [.airDrop, .convert(.m4a)] && model.offer?.lit == 1, "two targets for a sound")
        await look("drop-two")
        await letGo()
        // It first waits whether macOS still tells of a drop.
        // While a game runs, macOS gives everything else its turn later.
        for _ in 0..<30 where model.offer != nil { await wait(0.1) }
        check(model.offer == nil, "letting go without a drop closes it")
        away()
        await wait(0.4)
        info = begin([folder.appendingPathComponent("Report.docx") as NSURL, photo as NSURL], file)
        _ = drag(0, 20, info)
        _ = drag(0, 60, info)
        check(model.offer?.actions == [.airDrop], "only AirDrop for the rest")
        await look("drop-one")

        // AirDrop itself stays closed: the test takes the files.
        check(view.performDragOperation(info), "takes the files")
        await letGo()
        check(sent.map(\.lastPathComponent) == ["Report.docx", "Holiday.jpg"] && model.offer == nil, "gives them to AirDrop and closes")
        away()
        await wait(0.5)

        // Something that is more important.
        model.timer.onFinish(60, Date())
        info = begin([photo as NSURL], file)
        check(drag(0, 20, info) == nil && model.ringing != nil && model.offer == nil, "a ringing timer keeps its buttons")
        await letGo()
        model.alert.map { model.dismiss($0.id) }
        model.menuOpen = true
        info = begin([photo as NSURL], file)
        check(drag(0, 20, info) == nil && model.offer == nil, "nothing opens over a menu")
        model.menuOpen = false
        await letGo()
        model.toggle(.files)
        info = begin([photo as NSURL], file)
        check(drag(0, 20, info) == nil && model.offer == nil, "switched off in the menu, nothing happens")
        model.toggle(.files)
        await letGo()

        // For real, with a photo of the test itself.
        info = begin([photo as NSURL], file)
        _ = drag(0, 20, info)
        _ = drag(0, 60, info)
        // As macOS does it: first the button goes up, and then comes the drop.
        down = false
        await wait(0.1)
        check(view.performDragOperation(info), "takes a photo to make it smaller")
        for _ in 0..<100 where model.alert == nil { await wait(0.1) }
        let new = folder.appendingPathComponent("Holiday (" + tr("smaller", "kleiner") + ").jpg")
        check(FileManager.default.fileExists(atPath: new.path) && FileManager.default.fileExists(atPath: photo.path), "the smaller one is next to the original")
        check(model.alert?.face?.title == "Holiday.jpg", "and the island says so")
        await look("alert-file-smaller")
        model.clickAlert()
        check(revealed.map(\.lastPathComponent) == [new.lastPathComponent], "a click shows it in Finder")
        away()
        await wait(0.5)

        await activity(photo, other)
        await reports(photo)
    }

    /// Without the work itself, so that the pictures show the same every time.
    private func activity(_ photo: URL, _ other: URL) async {
        func now(_ action: FileAction, _ name: String, _ number: Int, _ count: Int, _ progress: Double) {
            model.files.onChange(.init(action: action, name: name, number: number, count: count, progress: progress))
        }
        now(.smaller, "Birthday party.mov", 1, 1, 0.43)
        await snap("10-files-closed")
        model.expand(.activity(IslandModel.filesID))
        await look("files-one")
        now(.convert(.jpeg), other.lastPathComponent, 3, 12, 0.2)
        await look("files-several")
        model.files.onChange(nil)
        check(model.page == nil && !model.stack.contains(IslandModel.filesID), "done, and nothing is left of it")
        away()
        await wait(0.5)
    }

    private func reports(_ photo: URL) async {
        func tell(_ name: String, _ action: FileAction, _ results: [FileReport.Result]) async {
            model.files.onDone(FileReport(action: action, results: results))
            await look("alert-file-" + name)
            model.alert.map { model.dismiss($0.id) }
        }
        let good = FileReport.Result(name: "Holiday.jpg", bytes: 8_400_000, outcome: .made(photo, bytes: 2_100_000))
        await tell("converted", .convert(.jpeg), [good])
        await tell("several", .smaller, [good, good, good])
        await tell("same", .smaller, [.init(name: "Logo.png", bytes: 90_000, outcome: .noSmaller)])
        await tell("failed", .smaller, [.init(name: "Birthday party.mov", bytes: 90_000, outcome: .failed(.diskFull))])
        await tell("failed-long", .smaller, [good, .init(name: "A film with an unreasonably long name that goes on and on.mov", bytes: 90_000, outcome: .failed(.unreadable))])
        await tell("airdrop", .airDrop, [.init(name: "AirDrop", bytes: 0, outcome: .failed(.noAirDrop))])
    }

    private func paint(_ file: URL, _ type: String, _ width: Int, _ height: Int) {
        guard let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
        for i in 0..<4000 {
            c.setFillColor(CGColor(red: .random(in: 0...1), green: .random(in: 0...1), blue: Double(i % 10) / 10, alpha: 1))
            c.fillEllipse(in: CGRect(x: .random(in: 0...Double(width)), y: .random(in: 0...Double(height)), width: 60, height: 40))
        }
        guard let image = c.makeImage(), let to = CGImageDestinationCreateWithURL(file as CFURL, type as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(to, image, [kCGImageDestinationLossyCompressionQuality: 0.98] as CFDictionary)
        CGImageDestinationFinalize(to)
    }
}
#endif
