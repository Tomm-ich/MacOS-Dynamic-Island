import CoreGraphics

/// The size of the open island, from the top edge of the black to the bottom. With a notch that includes the strip
/// beside the notch, because the island hangs from the top of the screen.
enum PanelLayout {
    static let music = CGSize(width: 372, height: 184), musicFloating = CGSize(width: 372, height: 190)
    static let timer = CGSize(width: 344, height: 98), timerFloating = CGSize(width: 344, height: 76)
    static let task = CGSize(width: 356, height: 98), taskFloating = CGSize(width: 356, height: 76)
    static let home = CGSize(width: 360, height: 136), homeFloating = CGSize(width: 360, height: 116)
    static let advice = CGSize(width: 372, height: 184), adviceFloating = CGSize(width: 372, height: 160)
    static let calendar = CGSize(width: 408, height: 225), calendarFloating = CGSize(width: 408, height: 205)
    static let setup = CGSize(width: 408, height: 245), setupFloating = CGSize(width: 408, height: 222)
    static let house: CGFloat = 480
    static let level = CGSize(width: 268, height: 68), levelFloating = CGSize(width: 268, height: 46)
    static let alert = CGSize(width: 330, height: 92), alertFloating = CGSize(width: 310, height: 68)
    /// Files that are being dragged. The corners of the targets follow that of the island.
    static let drop = CGSize(width: 372, height: 132), dropFloating = CGSize(width: 372, height: 104)
    static let dropTarget: CGFloat = 80, dropEdge: CGFloat = 12
    /// Where the one row of a low panel starts: below the notch, or in the middle of the loose island.
    static func rowTop(floating: Bool) -> CGFloat { floating ? 14 : 38 }
    /// Room for the round buttons beside the notch.
    static let toolSize: CGFloat = 24
    static func toolsWidth(_ count: Int) -> CGFloat { CGFloat(count) * (toolSize + 2) - 2 + 10 }
}
