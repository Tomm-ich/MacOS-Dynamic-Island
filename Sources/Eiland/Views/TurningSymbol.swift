import SwiftUI

/// A picture that makes way for another one: it shrinks, and the next one grows from there. The effect that symbols have
/// for this themselves starts again at full size when it is asked for halfway. This one turns back from where it is.
struct TurningSymbol<Face: View>: View {
    var name: String
    @ViewBuilder var face: (String) -> Face
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The pictures in a row, and which one it is. The one before this is where it came from.
    @State private var row: [String]
    @State private var place = 0

    init(name: String, @ViewBuilder face: @escaping (String) -> Face) {
        (self.name, self.face) = (name, face)
        _row = State(initialValue: [name])
    }

    var body: some View {
        Turn(place: Double(place), row: row, face: face)
            .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: place)
            .onChange(of: name) {
                if place > 0, row[place - 1] == name { place -= 1 } else {
                    row = row.prefix(place + 1) + [name]
                    place += 1
                }
            }
    }

    private struct Turn: View, Animatable {
        var place: Double
        var row: [String]
        var face: (String) -> Face
        var animatableData: Double { get { place } set { place = newValue } }

        var body: some View {
            // Large at every whole number, and nearly gone halfway.
            let size = abs(cos(.pi * place)), index = min(row.count - 1, max(0, Int(place.rounded())))
            face(row[index]).contentTransition(.identity)
                .scaleEffect(0.4 + 0.6 * size).opacity(min(1, size * 2.5))
        }
    }
}
