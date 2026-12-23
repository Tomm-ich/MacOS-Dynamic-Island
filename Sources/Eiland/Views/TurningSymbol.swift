import EilandCore
import SwiftUI

/// A picture that makes way for another one: it shrinks, and the next one grows from there. The effect that symbols have
/// for this themselves starts again at full size when it is asked for halfway. This one turns back from where it is.
struct TurningSymbol<Face: View>: View {
    var name: String
    @ViewBuilder var face: (String) -> Face
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var row: PictureRow

    init(name: String, @ViewBuilder face: @escaping (String) -> Face) {
        (self.name, self.face) = (name, face)
        _row = State(initialValue: PictureRow(name))
    }

    var body: some View {
        Turn(way: Double(row.place), row: row, face: face)
            .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: row.place)
            .onChange(of: name) { row.turn(to: name) }
    }

    private struct Turn: View, Animatable {
        var way: Double
        var row: PictureRow
        var face: (String) -> Face
        var animatableData: Double { get { way } set { way = newValue } }

        var body: some View {
            let (name, size) = row.face(at: way)
            // Faded where one changes into the other, so that nobody sees that happen.
            face(name).contentTransition(.identity).scaleEffect(0.4 + 0.6 * size).opacity(min(1, size * 2.5))
        }
    }
}
