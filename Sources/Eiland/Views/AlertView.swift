import EilandCore
import SwiftUI

struct AlertView: View {
    var model: IslandModel
    var alert: IslandAlert
    var geometry: IslandGeometry

    var body: some View {
        if let face = alert.face(notes: model.notes) {
            panel(face)
        } else {
            switch alert.kind {
            case .power(let reading):
                line(reading.charging ? tr("Charging", "Opladen") : reading.pluggedIn ? tr("Plugged In", "Aangesloten") : tr("On Battery", "Op batterij")) {
                    Text("\(reading.level)%").font(.system(size: 12.5, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(reading.pluggedIn ? .green : .white)
                    BatteryGlyph(reading: reading)
                }
            case .status(let status):
                line(status.title) {
                    Image(systemName: status.symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(status.color)
                }
            default:
                HStack(spacing: 0) {
                    UnlockIcon().frame(width: geometry.leading)
                    Color.clear.frame(width: geometry.notchWidth + geometry.trailing)
                }
                .frame(width: geometry.width, height: model.metrics.height)
            }
        }
    }

    /// The small kind: a word on the left, a picture on the right.
    private func line(_ title: String, @ViewBuilder accessory: () -> some View) -> some View {
        HStack {
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
            Spacer()
            HStack(spacing: 5, content: accessory)
        }
        .padding(.horizontal, 20)
        .frame(width: geometry.width, height: geometry.height - geometry.shoulder)
        .padding(.top, geometry.shoulder)
        .accessibilityElement(children: .combine)
    }

    private func panel(_ face: AlertFace) -> some View {
        HStack(spacing: 12) {
            if let symbol = face.symbol {
                Image(systemName: symbol).font(.system(size: 26)).foregroundStyle(face.color).frame(width: 38)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(face.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(face.symbol == nil ? face.color : .white).lineLimit(1)
                if !face.detail.isEmpty {
                    Text(face.detail).font(.system(size: 12)).dimmed(0.6).monospacedDigit()
                        .lineLimit(face.wraps ? 2 : 1).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            accessory
        }
        .padding(.leading, face.symbol == nil ? 24 : 18)
        .padding(.trailing, 20)
        .frame(width: geometry.width, height: geometry.height - geometry.shoulder)
        .padding(.top, geometry.shoulder)
    }

    @ViewBuilder private var accessory: some View {
        switch alert.kind {
        case .lowBattery(let level): BatteryGlyph(reading: .init(level: level, pluggedIn: false, charging: false))
        case .connected(_, _, _, let battery):
            ZStack {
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
        case .taskNews(let task):
            Group {
                if task.label != nil { TaskLabel(task: task) }
                else if let progress = task.progress { Text("\(Int((progress * 100).rounded()))%").foregroundStyle(task.color) }
            }
            .font(.system(size: 20, weight: .medium)).monospacedDigit().lineLimit(1).fixedSize()
        case .noteAdded(let note):
            if let image = model.notes.image(for: note) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: note.kind == .image ? .fill : .fit)
                    .frame(width: 36, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: note.kind == .image ? 8 : 0, style: .continuous))
            }
        case .timerDone(let total):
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
        default: EmptyView()
        }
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
