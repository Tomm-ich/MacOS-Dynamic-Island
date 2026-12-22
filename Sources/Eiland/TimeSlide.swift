import AppKit
import EilandCore
import Observation

/// A press on the times in the overview that goes sideways, and so becomes a slider. Letting go starts the timer.
@MainActor @Observable
final class TimeSlide {
    enum Phase { case off, sliding
        /// Above or below the island. Letting go there does nothing.
        case outside
        /// Escape was pressed. The button of the mouse is still down.
        case calledOff
    }

    private(set) var phase = Phase.off
    /// Of the pointer, between 0 and 1.
    private(set) var place = 0.0
    var minutes: Int { TimeScale.minutes(at: place) }

    /// Until the button of the mouse is let go. All that time the island stays as it is.
    var isDragging: Bool { phase != .off }
    var isShown: Bool { phase == .sliding || phase == .outside }

    /// This press was a slide, so it is no click on the button where it began.
    @ObservationIgnored private(set) var tookPress = false
    @ObservationIgnored private var pressed = false
    @ObservationIgnored private var lost = 0
    /// Hears when a slide begins and ends.
    @ObservationIgnored var onTurn: (Bool) -> Void = { _ in }

    /// How round the end of the slider is. The pointer is in the middle of that.
    static let radius: CGFloat = 26

    /// - Parameters:
    ///   - start: where the button of the mouse went down, and `point` where the pointer is now. Both from the top left of the row.
    ///   - inside: from the top of the island to the bottom, on that same row.
    func moved(from start: CGPoint, to point: CGPoint, width: CGFloat, inside: ClosedRange<CGFloat>) {
        if !pressed { (pressed, tookPress) = (true, false) }
        let isInside = inside.contains(point.y)
        if phase == .off {
            let (across, down) = (abs(point.x - start.x), abs(point.y - start.y))
            guard !tookPress, isInside, across >= 6, across > down else { return }
            tookPress = true
            follow(point.x, width)
            phase = .sliding
            return onTurn(true)
        }
        guard isShown else { return }
        let before = minutes
        follow(point.x, width)
        let next: Phase = isInside ? .sliding : .outside
        if phase != next { phase = next }
        // A tick at every five minutes, and at every half hour further on.
        let mark = before >= 60 && minutes >= 60 ? 30 : 5
        if isInside, before / mark != minutes / mark { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
    }

    private func follow(_ x: CGFloat, _ width: CGFloat) {
        place = min(1, max(0, (x - Self.radius) / max(1, width - 2 * Self.radius)))
    }

    /// The button of the mouse is up. The minutes that were chosen, or nil when nothing should happen.
    func release() -> Int? {
        let chosen = phase == .sliding ? minutes : nil
        end()
        return chosen
    }

    /// Back to the buttons. Nothing happens any more, also not when the mouse lets go.
    func callOff() {
        guard isShown else { return }
        phase = .calledOff
    }

    /// The release can get lost, for example when the page goes away halfway. Called again and again while the pointer is here.
    func watch(mouseIsDown: Bool) {
        lost = pressed && !mouseIsDown ? lost + 1 : 0
        if lost > 3 { end() }
    }

    /// Nobody will let go any more, for example because something else took over.
    func end() {
        pressed = false
        guard isDragging else { return }
        phase = .off
        onTurn(false)
        // The button hears of the same release. After that a press is a press again, also one of VoiceOver.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.2))
            if self?.pressed == false { self?.tookPress = false }
        }
    }
}

extension IslandModel {
    /// A timer that runs gets more time. Starting over by a click on the wrong place would lose it.
    func pickTime(_ minutes: Int) {
        if timer.isActive { timer.add(Double(minutes) * 60) } else { timer.start(Double(minutes) * 60) }
        expand(.activity(Self.timerID))
    }

    /// The button of the mouse was let go.
    func slideEnded() { if let minutes = slide.release() { pickTime(minutes) } }
}
