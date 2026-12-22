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
            HStack(spacing: 0) {
                UnlockIcon().frame(width: geometry.leading)
                Color.clear.frame(width: geometry.notchWidth + geometry.trailing)
            }
            .frame(width: geometry.width, height: model.metrics.height)
        }
    }

    /// A picture, a small line above a bold one, and on the right how it is.
    private func panel(_ face: AlertFace) -> some View {
        let floating = model.metrics.floating, top = PanelLayout.rowTop(floating: floating) - (floating ? 2 : 1)
        return HStack(spacing: 12) {
            Symbol(name: face.symbol, size: 29, weight: .medium, widest: 38).foregroundStyle(face.color).frame(width: 38)
            VStack(alignment: .leading, spacing: 1) {
                if !face.detail.isEmpty {
                    Text(face.detail).font(.system(size: 13)).dimmed(0.63).monospacedDigit()
                        .lineLimit(face.wraps ? 2 : 1).fixedSize(horizontal: false, vertical: true)
                }
                Marquee(text: face.title, font: .systemFont(ofSize: 17, weight: .bold))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            accessory
            if let state = face.state {
                Image(systemName: state.symbol).font(.system(size: 27, weight: .semibold)).foregroundStyle(state.color)
                    .frame(width: 36).accessibilityHidden(true)
            }
        }
        .frame(height: geometry.height - top - (floating ? 12 : 11))
        .padding(.leading, 23)
        .padding(.trailing, 20)
        .padding(.top, top)
        .frame(width: geometry.width, height: geometry.height, alignment: .top)
    }

    @ViewBuilder private var accessory: some View {
        switch alert.kind {
        case .power(let reading): BatteryGlyph(reading: reading).scaleEffect(1.35).frame(width: 35)
        case .connected(_, _, _, let battery):
            ZStack {
                if let battery {
                    ZStack {
                        Ring(fraction: Double(battery) / 100, color: battery <= 20 ? .red : .green, size: 36, lineWidth: 3)
                        Text("\(battery)").font(.system(size: 13, weight: .semibold)).monospacedDigit()
                    }
                    .transition(.scale.combined(with: .opacity))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(tr("Battery \(battery) percent", "Batterij \(battery) procent"))
                } else {
                    Image(systemName: "checkmark.circle").font(.system(size: 27, weight: .semibold)).foregroundStyle(.green)
                        .transition(.scale.combined(with: .opacity))
                        .accessibilityHidden(true)
                }
            }
            .frame(width: 36)
            .animation(.spring(response: 0.4, dampingFraction: 0.7), value: battery)
        case .taskNews(let task):
            Group {
                if task.label != nil { TaskLabel(task: task) }
                else if let progress = task.progress { Text("\(Int((progress * 100).rounded()))%").foregroundStyle(task.color) }
            }
            .font(.system(size: 20, weight: .medium)).monospacedDigit().lineLimit(1).fixedSize().padding(.trailing, 4)
        case .noteAdded(let note):
            if let image = model.notes.image(for: note) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: note.kind == .image ? .fill : .fit)
                    .frame(width: 36, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: note.kind == .image ? 8 : 0, style: .continuous))
            }
        case .timerDone(let total):
            HStack(spacing: 8) {
                Button { model.timer.start(total) } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 18, weight: .semibold)).foregroundStyle(.orange)
                }
                .buttonStyle(RoundButton(background: .orange.opacity(0.25), size: 44))
                .accessibilityLabel(tr("Again", "Opnieuw"))
                Button { model.dismiss(alert.id) } label: {
                    Image(systemName: "xmark").font(.system(size: 18, weight: .medium)).foregroundStyle(.white)
                }
                .buttonStyle(RoundButton(background: Color(white: 0.25), size: 44))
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
