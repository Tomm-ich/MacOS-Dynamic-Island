import EilandCore
import SwiftUI

struct AlertView: View {
    var model: IslandModel
    var alert: IslandAlert
    var geometry: IslandGeometry

    var body: some View {
        switch alert.kind {
        case .power(let reading):
            HStack {
                Text(reading.charging ? tr("Charging", "Opladen") : reading.pluggedIn ? tr("Plugged In", "Aangesloten") : tr("On Battery", "Op batterij"))
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                Spacer()
                HStack(spacing: 5) {
                    Text("\(reading.level)%").font(.system(size: 12.5, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(reading.pluggedIn ? .green : .white)
                    BatteryGlyph(reading: reading)
                }
            }
            .padding(.horizontal, 20)
            .frame(width: geometry.width, height: geometry.height - geometry.shoulder)
            .padding(.top, geometry.shoulder)
            .accessibilityElement(children: .combine)
        case .unlocked:
            strip { UnlockIcon() } trailing: { EmptyView() }
        case .lowBattery(let level):
            panel(symbol: "battery.25percent", color: .red, title: tr("Low Battery", "Batterij bijna leeg"), detail: tr("\(level)% remaining", "Nog \(level)% over")) {
                BatteryGlyph(reading: .init(level: level, pluggedIn: false, charging: false))
            }
        case .audio(let name, let symbol, let battery):
            panel(symbol: symbol, color: .white, title: name, detail: tr("Connected", "Verbonden")) {
                if let battery {
                    ZStack {
                        Ring(fraction: Double(battery) / 100, color: battery <= 20 ? .red : .green, size: 34, lineWidth: 3)
                        Text("\(battery)").font(.system(size: 12, weight: .semibold)).monospacedDigit()
                    }
                    .transition(.scale.combined(with: .opacity))
                    .accessibilityLabel(tr("Battery \(battery) percent", "Batterij \(battery) procent"))
                }
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.7), value: battery)
        case .taskDone(let task, let success, let elapsed):
            panel(symbol: success ? "checkmark.circle.fill" : "xmark.circle.fill", color: success ? .green : .red,
                  title: task.title, detail: outcome(success, elapsed)) { EmptyView() }
        case .downloaded(let name, _):
            panel(symbol: "arrow.down.circle.fill", color: .blue, title: name ?? tr("Your download", "Je download"),
                  detail: tr("Downloaded", "Gedownload")) { EmptyView() }
        case .noteAdded(let note):
            panel(symbol: "note.text", color: .yellow, title: tr("Added to Notepad", "Op je kladblok"), detail: note.headline) {
                if let image = model.notes.image(for: note) {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: note.kind == .image ? .fill : .fit)
                        .frame(width: 36, height: 36)
                        .clipShape(RoundedRectangle(cornerRadius: note.kind == .image ? 8 : 0, style: .continuous))
                }
            }
        case .welcome:
            panel(symbol: "hand.tap.fill", color: .cyan, title: tr("Welcome to Eiland", "Welkom bij Eiland"),
                  detail: tr("Press and hold to open", "Houd ingedrukt om te openen")) { EmptyView() }
        case .timerDone(let total):
            panel(symbol: nil, color: .orange, title: tr("Timer Done", "Timer klaar"), detail: clockText(total)) {
                HStack(spacing: 8) {
                    Button { model.timer.start(total) } label: {
                        Image(systemName: "arrow.clockwise").font(.system(size: 16, weight: .semibold)).foregroundStyle(.orange)
                    }
                    .buttonStyle(RoundButton(background: .orange.opacity(0.25), size: 42))
                    .accessibilityLabel(tr("Again", "Opnieuw"))
                    Button { model.dismiss(alert.id) } label: {
                        Image(systemName: "xmark").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                    }
                    .buttonStyle(RoundButton(background: Color(white: 0.25), size: 42))
                    .accessibilityLabel("Stop")
                }
            }
        }
    }

    private func outcome(_ success: Bool, _ elapsed: TimeInterval) -> String {
        if elapsed < 1 { return success ? tr("Done", "Klaar") : tr("Failed", "Mislukt") }
        let time = clockText(elapsed)
        return success ? tr("Done after \(time)", "Klaar na \(time)") : tr("Failed after \(time)", "Mislukt na \(time)")
    }

    private func strip(@ViewBuilder leading: () -> some View, @ViewBuilder trailing: () -> some View) -> some View {
        HStack(spacing: 0) {
            leading().frame(width: geometry.leading)
            Color.clear.frame(width: geometry.notchWidth)
            trailing().frame(width: geometry.trailing)
        }
        .frame(height: model.metrics.height)
        .accessibilityElement(children: .combine)
    }

    private func panel(symbol: String?, color: Color, title: String, detail: String,
                       @ViewBuilder accessory: () -> some View) -> some View {
        HStack(spacing: 12) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 26)).foregroundStyle(color).frame(width: 38)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(symbol == nil ? color : .white)
                Text(detail).font(.system(size: 12)).dimmed(0.6).monospacedDigit()
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            accessory()
        }
        .padding(.leading, symbol == nil ? 24 : 18)
        .padding(.trailing, 20)
        .frame(width: geometry.width, height: geometry.height - geometry.shoulder)
        .padding(.top, geometry.shoulder)
    }
}

private struct UnlockIcon: View {
    @State private var open = false

    var body: some View {
        Image(systemName: open ? "lock.open.fill" : "lock.fill")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .contentTransition(.symbolEffect(.replace))
            .accessibilityLabel(tr("Unlocked", "Ontgrendeld"))
            .task {
                try? await Task.sleep(for: .seconds(0.45))
                withAnimation { open = true }
            }
    }
}
