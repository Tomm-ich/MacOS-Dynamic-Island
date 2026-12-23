import EilandCore
import SwiftUI

struct AlertView: View {
    var model: IslandModel
    var alert: IslandAlert
    var geometry: IslandGeometry

    var body: some View {
        if case .song(let song) = alert.kind {
            SongAlert(model: model, song: song, geometry: geometry)
        } else if let face = alert.face {
            panel(face)
        } else if case .level(let level) = alert.kind {
            LevelView(level: level).padding(.top, model.metrics.floating ? 0 : model.metrics.height - 2)
                .padding(.bottom, model.metrics.floating ? 0 : 4)
                .frame(width: geometry.width, height: geometry.height)
        } else {
            HStack(spacing: 0) {
                // Without a notch and with little room there are no sides, only the lock.
                UnlockIcon().frame(width: geometry.leading > 0 ? geometry.leading : geometry.width)
                Spacer(minLength: 0)
            }
            .frame(width: geometry.width, height: model.metrics.height)
        }
    }

    /// A picture, a small line above a bold one, and on the right how it is.
    private func panel(_ face: AlertFace) -> some View {
        let floating = model.metrics.floating, top = PanelLayout.rowTop(floating: floating) - (floating ? 2 : 1)
        return HStack(spacing: 12) {
            Symbol(name: face.symbol, size: 29, weight: .medium, widest: 38).foregroundStyle(face.color).frame(width: 38).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                if !face.detail.isEmpty {
                    Text(face.detail).font(.system(size: 13)).dimmed(0.63).monospacedDigit()
                        .lineLimit(face.wraps ? 2 : 1).fixedSize(horizontal: false, vertical: true)
                }
                Marquee(text: face.title, font: .systemFont(ofSize: 17, weight: .bold))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { model.clickAlert() }
            accessory
            if let state = face.state {
                Image(systemName: state.symbol).font(.system(size: 27, weight: .semibold)).foregroundStyle(state.color)
                    .frame(width: 36).accessibilityHidden(true)
            }
        }
        .frame(height: face.size(floating: floating).height - top - (floating ? 12 : 11))
        .padding(.leading, 23)
        .padding(.trailing, 20)
        .padding(.top, top)
        .frame(width: geometry.width, height: geometry.height, alignment: .top)
    }

    @ViewBuilder private var accessory: some View {
        switch alert.kind {
        case .power(let reading): BatteryGlyph(reading: reading).scaleEffect(1.35).frame(width: 35).padding(.trailing, 4)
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
            .font(.system(size: 20, weight: .medium)).monospacedDigit().oneLine((alert.face?.accessory ?? 0) - 4)
        case .event(let event, _):
            if let call = event.call { JoinButton(call: call, title: event.title, size: 44) { model.join(call, of: event.id) } }
        // An ordinary timer from a while ago only has something to tell.
        case .timerDone(let total, let kind),
             .timerMissed(let total, _, let kind) where kind.next != nil:
            HStack(spacing: 8) {
                // Again, or on to what comes after it.
                Button { model.timer.start(kind.next?.length ?? total, kind.next ?? .plain) } label: {
                    Image(systemName: kind == .plain ? "arrow.clockwise" : "play.fill").font(.system(size: 18, weight: .semibold)).foregroundStyle(.orange)
                }
                .buttonStyle(RoundButton(background: .orange.opacity(0.25), size: 44))
                .accessibilityLabel(kind.next.map { tr("Start \($0.name)", "Start \($0.name)") } ?? tr("Again", "Opnieuw"))
                Button { model.dismiss(alert.id) } label: {
                    Image(systemName: "xmark").font(.system(size: 18, weight: .medium)).foregroundStyle(.white)
                }
                .buttonStyle(RoundButton(background: .white.opacity(0.25), size: 44))
                .accessibilityLabel("Stop")
            }
        default: EmptyView()
        }
    }
}

/// How loud or how bright: the only thing that matters while a key is down.
private struct LevelView: View {
    var level: Level

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: level.symbol, variableValue: level.value ?? 1)
                .font(.system(size: 17, weight: .medium)).foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 28)
            if let value = level.value {
                GeometryReader { space in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(.white.opacity(0.28))
                        Rectangle().fill(.white.opacity(level.off ? 0.45 : 1)).frame(width: space.size.width * value)
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 7)
                .animation(.easeOut(duration: 0.12), value: level)
            } else {
                Text(tr("Not adjustable from here", "Hier niet te regelen")).font(.system(size: 13, weight: .medium)).dimmed(0.63)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.leading, 22)
        .padding(.trailing, 28)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(level.isBrightness ? tr("Brightness", "Helderheid") : tr("Volume", "Volume"))
        .accessibilityValue(level.off ? tr("Silent", "Geluid uit") : level.value.map { "\(Int(($0 * 100).rounded()))%" } ?? "")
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
