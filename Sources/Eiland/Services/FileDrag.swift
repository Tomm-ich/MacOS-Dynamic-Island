import AppKit
import EilandCore

/// Follows files that are dragged towards the island. The window lets the mouse through, and during a drag from another
/// app no movement arrives there either. So this watches from outside, and has the window take the drag once it is close.
@MainActor
final class FileDrag {
    private let model: IslandModel
    private weak var panel: NSPanel?
    private let pointer: () -> CGPoint
    /// Replaceable, for the self test.
    var isDown: () -> Bool = { false }
    var count: () -> Int = { NSPasteboard(name: .drag).changeCount }
    var types: () -> [String] = { NSPasteboard(name: .drag).types?.map(\.rawValue) ?? [] }
    /// The pointer is the island's own again.
    var onEnd: () -> Void = {}

    private lazy var watch = DragWatch(count: count())
    /// Read only when they are really above the island, and gone as soon as they are not.
    private var files: [URL] = []
    private var timer: Timer?
    /// So many looks ago the button of the mouse went up.
    private var released = 0
    /// Close enough for the window to take them.
    private(set) var isNear = false

    /// - Parameter pointer: x from the middle of the notch, y down from the top edge.
    init(model: IslandModel, panel: NSPanel, pointer: @escaping () -> CGPoint) { (self.model, self.panel, self.pointer) = (model, panel, pointer) }

    func pressed() { watch.pressed(count: count()) }

    /// For every movement with the button down, anywhere on the Mac. So it stops at once when that is not up here.
    func moved() {
        let point = pointer()
        guard isNear || (-2...120).contains(point.y) else { return }
        guard isDown() || !isNear else {
            // macOS tells only after this that the files were dropped. Without waiting for it they would be gone by then.
            released += 1
            if model.offer?.lit == nil || released > 6 { end() }
            return
        }
        released = 0
        var near = panel?.isVisible == true && model.takesFiles && reaches(point)
        // Only up here does it matter what it is.
        if near { near = watch.isDraggingFiles(count: count, types: types) }
        if near { begin() } else if isNear { end() }
    }

    private func reaches(_ point: CGPoint) -> Bool {
        if model.offer != nil { return DropZone.stays(point, page: model.geometry) }
        let page = model.dropGeometry, bar = model.metrics.barHeight
        return DropZone.opens(point, closed: model.geometry, page: page, barHeight: bar)
    }

    private func begin() {
        guard !isNear else { return }
        isNear = true
        model.setHovering(false)
        panel?.ignoresMouseEvents = false
        // Letting go somewhere else, or Escape, is something nobody tells.
        let timer = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.moved() } }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func end() {
        timer?.invalidate()
        (timer, files, isNear) = (nil, [], false)
        model.withdrawOffer()
        onEnd()
    }

    // MARK: What the window tells

    /// - Returns: whether letting go here does something.
    func isOver(_ info: NSDraggingInfo) -> Bool {
        guard let panel, model.takesFiles else { return false }
        let point = CGPoint(x: info.draggingLocation.x - panel.frame.width / 2, y: panel.frame.height - info.draggingLocation.y)
        guard reaches(point) else { return false }
        if files.isEmpty { files = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [] }
        guard !files.isEmpty, model.offer(FileAction.offered(for: files.map { FileKind($0) })) else { return false }
        begin()
        model.light(DropZone.target(at: point, of: model.offer?.actions.count ?? 0, page: model.geometry))
        return model.offer?.lit != nil
    }

    /// Also when it is called off with Escape.
    func left() {
        files = []
        model.withdrawOffer()
    }

    func drop() -> Bool {
        let done = model.drop(files)
        end()
        return done
    }
}
