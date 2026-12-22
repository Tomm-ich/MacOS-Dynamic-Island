import CoreGraphics
import EilandCore

// Names that the old pages and the self test still use. This file goes as soon as they do not.
extension IslandGeometry {
    /// Between the menu bar and an open island.
    static let gap: CGFloat = 6
    /// Where the content of an open island starts.
    var shoulder: CGFloat { isPanel && !floating ? 28 : 0 }
}

extension IslandModel {
    static let tabsHeight: CGFloat = 36
}

extension AlertFace {
    var extraHeight: CGFloat { max(0, body - 64) }
}

extension TaskPage {
    static func extraHeight(_ task: TaskInfo) -> CGFloat { height(task) - 74 }
}
