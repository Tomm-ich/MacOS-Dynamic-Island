import EilandCore
import SwiftUI

/// Files that hang above the island, and what can be done with them.
struct FileOffer: Equatable {
    var actions: [FileAction]
    /// The one under the pointer.
    var lit: Int?
    /// Let go. The island stays as it is for a moment, because something small is done before anyone could read how far it is.
    var isDropped = false

    var action: FileAction? { lit.flatMap { actions.indices.contains($0) ? actions[$0] : nil } }
}

/// Large targets side by side. The one under the pointer lights up.
struct FileDropPage: View {
    var offer: FileOffer
    var floating: Bool
    /// On glass a grey would lie on top of it like a sticker.
    var glass = false

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Array(offer.actions.enumerated()), id: \.offset) { index, action in
                Target(action: action, lit: offer.lit == index, faded: offer.isDropped && offer.lit != index, glass: glass)
            }
        }
        .frame(height: PanelLayout.dropTarget)
        .padding(.horizontal, PanelLayout.dropEdge)
        .padding(.top, floating ? PanelLayout.dropEdge : PanelLayout.rowTop(floating: false))
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private struct Target: View {
        var action: FileAction
        var lit: Bool
        var faded: Bool
        var glass: Bool

        var body: some View {
            VStack(spacing: 7) {
                picture.frame(height: 28)
                Text(action.title).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(lit ? .black : .white)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.white.opacity(lit ? 1 : glass ? 0.13 : 0.175), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .opacity(faded ? 0.35 : 1)
            .animation(.easeOut(duration: 0.12), value: lit)
            .animation(.easeOut(duration: 0.12), value: faded)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(action.title)
            .accessibilityAddTraits(lit ? .isSelected : [])
        }

        @ViewBuilder private var picture: some View {
            if action == .airDrop { AirDropMark().frame(width: 29, height: 29) } else {
                Image(systemName: action.symbol).font(.system(size: 23, weight: .medium))
            }
        }
    }
}

/// Apple has no symbol for AirDrop that others may use, so these are the same waves, drawn here.
struct AirDropMark: View {
    var body: some View {
        GeometryReader { space in
            let size = min(space.size.width, space.size.height)
            ZStack {
                Circle().frame(width: size * 0.17, height: size * 0.17)
                ForEach([0.42, 0.68, 0.94], id: \.self) { part in
                    // Open at the bottom.
                    Circle().trim(from: 0.1, to: 0.9).rotation(.degrees(90))
                        .stroke(style: StrokeStyle(lineWidth: size * 0.07, lineCap: .round))
                        .frame(width: size * part, height: size * part)
                }
            }
            .frame(width: space.size.width, height: space.size.height)
        }
    }
}

extension FileAction {
    var symbol: String {
        switch self {
        case .airDrop: "dot.radiowaves.left.and.right"
        case .smaller: "arrow.down.right.and.arrow.up.left"
        case .convert: "arrow.triangle.2.circlepath"
        }
    }
}

extension FileReport {
    var face: AlertFace {
        let state = switch mood {
        case .good: AlertFace.good
        case .unchanged: AlertFace.State(symbol: "equal.circle", color: .white)
        case .bad: AlertFace.careful(.orange)
        }
        return AlertFace(symbol: action.symbol, color: .purple, title: title, detail: detail, state: state, wraps: true)
    }
}

extension TaskInfo {
    /// Files that were dropped, all of them as one activity.
    @MainActor init(_ now: FileWork.Summary, started: Date) {
        self.init(id: IslandModel.filesID, title: now.count > 1 ? tr("File \(now.number) of \(now.count)", "Bestand \(now.number) van \(now.count)") : now.name,
                  detail: now.action.doing, symbol: now.action.symbol, color: .purple, progress: now.progress, started: started)
    }
}
