import EilandCore
import SwiftUI

extension IslandModel {
    /// The other pages that get a round button on the open island. With the options that makes three at most.
    var tools: [Page] {
        let others = pages.filter { $0 != page }
        guard others.count > 2, let page, let here = pages.firstIndex(of: page) else { return others }
        // More than there is room for. Then the next two, so that whoever keeps clicking comes past all of them.
        return (1...2).map { pages[(here + $0) % pages.count] }
    }
}

/// The round buttons of an open island: beside the notch, or loose underneath it when there is no notch. They show
/// only under the pointer, so that otherwise there is nothing but the activity itself.
struct Tools: View {
    var model: IslandModel
    var openMenu: () -> Void
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl

    private var loose: Bool { model.metrics.floating }

    var body: some View {
        // Whoever has no use for a pointer always gets them.
        let shown = model.hovering || voiceOver || switchControl
        HStack(spacing: loose ? IslandGeometry.looseToolGap : 2) {
            // By their place, so that on another page a button only gets another picture.
            ForEach(Array(model.tools.enumerated()), id: \.offset) { _, page in
                button(symbol(page), label(page)) { model.expand(page) }.transition(.opacity)
            }
            button("ellipsis", tr("Options", "Opties"), action: openMenu)
        }
        // Moves as one row along with the island.
        .geometryGroup()
        .opacity(shown ? 1 : 0)
        .allowsHitTesting(model.takesClicks)
        .animation(.easeOut(duration: 0.2), value: shown)
    }

    private func button(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack { Image(systemName: symbol).id(symbol).transition(Swap.fade()) }
                .font(.system(size: 12, weight: .semibold)).dimmed(loose ? 1 : 0.78)
        }
        .buttonStyle(RoundButton(background: loose ? .black : .clear, size: loose ? IslandGeometry.looseToolSize : PanelLayout.toolSize, glass: loose && model.isGlass))
        .overlay { if loose { ContrastLine(shape: Circle()) } }
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAction(named: tr("Close", "Sluit")) { model.collapse() }
    }

    private func symbol(_ page: IslandModel.Page) -> String {
        switch page {
        case .activity(IslandModel.musicID): model.music.symbol
        case .activity(IslandModel.timerID): "timer"
        case .activity(let id): model.tasks[id]?.symbol ?? "terminal.fill"
        case .calendar: "calendar"
        case .house: "house.fill"
        default: "square.grid.2x2.fill"
        }
    }

    private func label(_ page: IslandModel.Page) -> String {
        switch page {
        case .activity(let id): model.name(of: id)
        case .calendar: tr("Calendar", "Agenda")
        case .house: tr("Home", "Woning")
        default: tr("Overview", "Overzicht")
        }
    }
}
