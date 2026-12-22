/// On which screen the island stands.
public enum ScreenChoice {
    public struct Screen: Equatable {
        public var id: String
        public var hasNotch: Bool
        public init(id: String, hasNotch: Bool) { self.id = id; self.hasNotch = hasNotch }
    }

    /// The one that was chosen, as long as it is connected. Else the notch, and without one the screen that macOS calls
    /// the main one, which comes first.
    public static func index(in screens: [Screen], chosen: String?) -> Int? {
        if let chosen, let index = screens.firstIndex(where: { $0.id == chosen }) { return index }
        return screens.firstIndex(where: \.hasNotch) ?? (screens.isEmpty ? nil : 0)
    }
}
