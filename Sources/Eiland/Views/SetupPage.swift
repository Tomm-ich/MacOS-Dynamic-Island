import EilandCore
import SwiftUI

/// The few choices that matter, at the first start and later from the menu.
struct SetupPage: View {
    var model: IslandModel

    static let rowHeight: CGFloat = 38, edge: CGFloat = 22, picture: CGFloat = 24, gap: CGFloat = 12
    static let lineFont = NSFont.systemFont(ofSize: 11)
    /// Between the picture in front of a choice and the switch behind it.
    static let lineWidth = PanelLayout.setup.width - 2 * edge - picture - 2 * gap - IslandSwitch.size.width

    var body: some View {
        VStack(spacing: 0) {
            ForEach(SetupChoice.allCases, id: \.self) { choice in
                ChoiceRow(choice: choice, isOn: model.isOn(choice), failed: model.hasFailed(choice), hasKeyboard: model.setup.stop == .choice(choice)) { model.choose(choice, $0) }
            }
            HStack(spacing: 12) {
                Text(tr("Right-click the island to change this later.", "Klik rechts op het eiland om dit te wijzigen."))
                    .font(.system(size: 11)).dimmed(0.63).lineLimit(1)
                Spacer(minLength: 0)
                done
            }
            .padding(.top, 12)
        }
        .padding(.horizontal, Self.edge)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("Set up Eiland", "Eiland instellen"))
    }

    private var done: some View {
        Button { model.collapse() } label: {
            Text(tr("Done", "Klaar")).font(.system(size: 13, weight: .semibold)).foregroundStyle(.black)
        }
        .buttonStyle(RoundButton(background: .white, size: 30, width: 84))
        .overlay {
            // Around it, because the button itself is as light as it can be.
            Capsule(style: .circular).stroke(.white, lineWidth: 2).padding(-3).opacity(model.setup.stop == .done ? 1 : 0)
        }
        .animation(.easeOut(duration: 0.12), value: model.setup.stop)
    }
}

/// One choice. All of it is the button, not only the switch.
private struct ChoiceRow: View {
    var choice: SetupChoice
    var isOn: Bool
    var failed: Bool
    var hasKeyboard: Bool
    var turn: (Bool) -> Void

    var body: some View {
        Button { turn(!isOn) } label: {
            HStack(spacing: SetupPage.gap) {
                Symbol(name: choice.symbol, size: 17, weight: .medium, widest: SetupPage.picture).foregroundStyle(.white).frame(width: SetupPage.picture)
                VStack(alignment: .leading, spacing: 1) {
                    Text(choice.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    explanation.font(Font(SetupPage.lineFont as CTFont))
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(SwitchRow(isOn: isOn, hasKeyboard: hasKeyboard))
        .help(choice.story)
        // To VoiceOver it is the switch that it looks like.
        .accessibilityRepresentation {
            Toggle(choice.title, isOn: Binding(get: { isOn }, set: turn)).toggleStyle(.switch)
                .accessibilityHint(failed ? SetupChoice.failed : choice.story)
        }
    }

    @ViewBuilder private var explanation: some View {
        if failed { Text(SetupChoice.failed).foregroundStyle(.orange) } else { Text(choice.line).dimmed(0.63) }
    }
}

private struct SwitchRow: ButtonStyle {
    var isOn: Bool
    var hasKeyboard: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: SetupPage.gap) {
            configuration.label
            IslandSwitch(isOn: isOn, isPressed: configuration.isPressed)
        }
        .frame(height: SetupPage.rowHeight)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(hasKeyboard ? 0.17 : 0)).padding(.horizontal, -10)
        }
        .animation(.easeOut(duration: 0.12), value: hasKeyboard)
        .contentShape(Rectangle())
    }
}

/// The switch of iOS. The one of macOS would be grey here, because the island never has the keyboard.
struct IslandSwitch: View {
    var isOn: Bool
    /// The knob gets a little longer under the finger, towards the side it can go to.
    var isPressed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    static let size = CGSize(width: 46, height: 22)
    static let inset: CGFloat = 2, knob: CGFloat = 27

    var body: some View {
        let knob = Self.knob + (isPressed ? 4 : 0)
        ZStack(alignment: .leading) {
            Capsule(style: .circular).fill(.white.opacity(contrast == .increased ? 0.45 : 0.28))
            Capsule(style: .circular).fill(.green).opacity(isOn ? 1 : 0)
            Capsule(style: .circular).fill(.white)
                .shadow(color: .black.opacity(0.25), radius: 1.5, y: 0.5)
                .frame(width: knob, height: Self.size.height - 2 * Self.inset)
                .offset(x: isOn ? Self.size.width - Self.inset - knob : Self.inset)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.3, dampingFraction: 0.86), value: isOn)
        .animation(.easeOut(duration: 0.15), value: isPressed)
        .accessibilityHidden(true)
    }
}
