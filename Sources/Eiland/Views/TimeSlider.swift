import EilandCore
import SwiftUI

extension View {
    /// Drag sideways over this row, and it turns into a slider for the timer.
    func slidesToATime(_ model: IslandModel) -> some View { modifier(SlidesToATime(model: model)) }

    /// Gone before the words of the slider come in, and back when those are gone: never two things on top of each other.
    func givesWay(to slide: TimeSlide) -> some View {
        opacity(slide.isShown ? 0 : 1)
            .animation(slide.isShown ? .easeOut(duration: Swap.out) : .easeOut(duration: 0.24).delay(Swap.out), value: slide.isShown)
    }
}

private struct SlidesToATime: ViewModifier {
    var model: IslandModel
    @State private var width: CGFloat = 0
    /// What VoiceOver has set the slider to.
    @State private var spoken = 10

    func body(content: Content) -> some View {
        let slide = model.slide
        content
            .givesWay(to: slide)
            .allowsHitTesting(!slide.isShown)
            .overlay {
                if slide.isShown {
                    TimeSlider(slide: slide, more: model.timer.isActive, glass: model.isGlass, words: false).transition(Swap.fade(after: 0))
                    TimeSlider(slide: slide, more: model.timer.isActive, glass: model.isGlass, words: true).transition(Swap.fade(after: Swap.out))
                }
            }
            .contentShape(Rectangle())
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            // Beside the buttons and not instead of them, so that a click stays a click.
            .simultaneousGesture(DragGesture(minimumDistance: 0)
                .onChanged { slide.moved(from: $0.startLocation, to: $0.location, width: width, inside: inside) }
                .onEnded { _ in model.slideEnded() })
            .overlay { forVoiceOver }
    }

    /// The top and the bottom of the island, seen from this row. Against the top of the screen there is no way out of an
    /// island that hangs from it, so there the last bit counts as outside.
    private var inside: ClosedRange<CGFloat> {
        let floating = model.metrics.floating, row = PanelLayout.rowTop(floating: floating) + 4
        return (floating ? -row : 12 - row)...(floating ? PanelLayout.homeFloating : PanelLayout.home).height - row
    }

    private var forVoiceOver: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityRepresentation { Slider(value: .constant(TimeScale.place(of: spoken))) }
            .accessibilityLabel(model.timer.isActive ? tr("Time to add", "Extra tijd") : tr("Length of the timer", "Duur van de timer"))
            .accessibilityValue(TimeSlider.spoken(spoken))
            .accessibilityAdjustableAction { spoken = TimeScale.stop(after: spoken, up: $0 == .increment) }
            .accessibilityAction { model.pickTime(spoken) }
            .accessibilityAction(named: model.timer.isActive ? tr("Add to the timer", "Bij de timer") : tr("Start the timer", "Start de timer")) { model.pickTime(spoken) }
    }
}

/// The time under the pointer: orange up to there, and as round as the buttons it comes from.
private struct TimeSlider: View {
    var slide: TimeSlide
    /// A timer runs already, and gets this on top.
    var more: Bool
    var glass: Bool
    /// The words, or else the bar underneath.
    var words: Bool

    static func spoken(_ minutes: Int) -> String {
        let (hours, rest) = (minutes / 60, minutes % 60)
        let words = [hours > 0 ? tr("\(hours) hour\(hours == 1 ? "" : "s")", "\(hours) uur") : nil,
                     rest > 0 ? tr("\(rest) minute\(rest == 1 ? "" : "s")", "\(rest) \(rest == 1 ? "minuut" : "minuten")") : nil]
        return words.compactMap { $0 }.joined(separator: " ")
    }

    var body: some View {
        let on = slide.phase == .sliding
        GeometryReader { space in
            let size = 2 * TimeSlide.radius, filled = size + (space.size.width - size) * slide.place
            ZStack(alignment: .leading) {
                if words {
                    time(on ? .orange : .white.opacity(0.78))
                    // Once more, in black as far as the orange reaches.
                    time(on ? .black : .white.opacity(0.78)).mask(alignment: .leading) { Capsule(style: .circular).frame(width: filled) }
                } else {
                    Capsule(style: .circular).fill(.white.opacity(glass ? 0.13 : 0.175))
                    Capsule(style: .circular).fill(on ? .orange : Color(white: 0.3)).frame(width: filled)
                }
            }
        }
        .animation(.easeOut(duration: 0.12), value: on)
        .accessibilityHidden(true)
    }

    private func time(_ color: Color) -> some View {
        let (hours, rest) = (slide.minutes / 60, slide.minutes % 60)
        return HStack(alignment: .firstTextBaseline, spacing: 3) {
            if more { Text("+") }
            // An hour is what the button calls 60 minutes.
            if slide.minutes > 60 {
                Text("\(hours)")
                unit(tr("h", "u"))
                if rest > 0 { Text("\(rest)").monospacedDigit().padding(.leading, 4); unit("min") }
            } else {
                // Every digit equally wide, or the words would shiver along with the pointer.
                Text("\(slide.minutes)").monospacedDigit()
                unit("min")
            }
        }
        .font(.system(size: 28, weight: .semibold))
        .foregroundStyle(color)
        .contentTransition(.identity)
        .lineLimit(1).fixedSize()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func unit(_ text: String) -> some View { Text(text).font(.system(size: 15, weight: .semibold)) }
}

/// Under the slider, in the place of what the overview says there: what letting go does.
struct SlideHint: View {
    var model: IslandModel

    var body: some View {
        let slide = model.slide
        ZStack {
            if slide.isShown {
                Text(slide.phase == .outside ? tr("Release to cancel", "Laat los om te annuleren")
                    : model.timer.isActive ? tr("Release to add", "Laat los om toe te voegen") : tr("Release to start", "Laat los om te starten"))
                    .transition(Swap.fade(after: Swap.out))
            }
        }
        .accessibilityHidden(true)
    }
}
