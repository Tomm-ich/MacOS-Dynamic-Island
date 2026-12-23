import Foundation

/// Pictures that make way for each other, such as play and pause. They stand in a row, and a change is a step along it. Back
/// to the one before is a step back, so that whoever clicks quickly goes to and fro between two of them.
public struct PictureRow: Equatable, Sendable {
    public private(set) var names: [String]
    public private(set) var place = 0

    public init(_ name: String) { names = [name] }

    public mutating func turn(to name: String) {
        guard name != names[place] else { return }
        if place > 0, names[place - 1] == name { place -= 1 } else {
            names = names.prefix(place + 1) + [name]
            place += 1
        }
    }

    /// Which one shows on the way, and how large: 1 at its own place, and nothing halfway to the next.
    public func face(at way: Double) -> (name: String, size: Double) {
        (names[min(names.count - 1, max(0, Int(way.rounded())))], abs(cos(.pi * way)))
    }
}
