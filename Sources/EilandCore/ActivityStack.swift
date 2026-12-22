/// Which Live Activities run, in what order, and which ones the user swiped away.
/// The first visible one fills the island; the others become loose circles beside it.
public struct ActivityStack: Equatable {
    public static let maxVisible = 3

    /// Newest first.
    public private(set) var ids: [String] = []
    /// In the order they were hidden, most recent last.
    public private(set) var hidden: [String] = []
    /// Not needed right now, because the app it belongs to is in front.
    public var aside: Set<String> = []

    public init() {}

    /// Everything that is not out of sight on purpose, also when there is no room for it beside the notch.
    public var reachable: [String] { ids.filter { !hidden.contains($0) && !aside.contains($0) } }
    public var visible: [String] { Array(reachable.prefix(Self.maxVisible)) }
    public var primary: String? { visible.first }
    public var bubbles: [String] { Array(visible.dropFirst()) }

    public func contains(_ id: String) -> Bool { ids.contains(id) }

    /// A new activity takes the front; one that already runs keeps its place.
    public mutating func add(_ id: String) {
        guard !ids.contains(id) else { return }
        ids.insert(id, at: 0)
    }

    /// Puts these in this order, in the places that they already have together.
    public mutating func arrange(_ wanted: [String]) {
        let places = ids.indices.filter { wanted.contains(ids[$0]) }
        for (place, id) in zip(places, wanted.filter(ids.contains)) { ids[place] = id }
    }

    public mutating func remove(_ id: String) {
        ids.removeAll { $0 == id }
        hidden.removeAll { $0 == id }
    }

    public mutating func promote(_ id: String) {
        guard let index = ids.firstIndex(of: id) else { return }
        ids.remove(at: index)
        ids.insert(id, at: 0)
        hidden.removeAll { $0 == id }
    }

    public mutating func hide(_ id: String) {
        guard ids.contains(id), !hidden.contains(id) else { return }
        hidden.append(id)
    }

    /// Brings back what was hidden last, in front.
    @discardableResult
    public mutating func restoreLast() -> String? {
        guard let id = hidden.last else { return nil }
        promote(id)
        return id
    }
}
