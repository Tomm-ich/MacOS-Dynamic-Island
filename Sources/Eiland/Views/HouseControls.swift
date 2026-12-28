import EilandCore
import SwiftUI

/// Everything one accessory can do: the large slider of Apple at the left, and the rest beside it.
struct HouseControls: View {
    var house: HouseControl
    var device: HouseDevice

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            handle.frame(width: 78, height: HousePage.controls)
            VStack(alignment: .leading, spacing: 0) {
                HouseHeader(house: house, height: 40) { title }
                extras.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
        }
        .frame(height: HousePage.controls)
        .padding(.horizontal, HousePage.edge)
    }

    private var title: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(device.name).font(.system(size: 17, weight: .bold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.8)
                if let room = house.house.rooms.first(where: { $0.id == device.room }) { Text(room.name).font(.system(size: 12, weight: .medium)).dimmed(0.68).lineLimit(1) }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 6)
            if let on = device.power, device.level != nil || device.player != nil {
                button("power", on ? tr("Turn Off", "Zet uit") : tr("Turn On", "Zet aan"), isOn: on) { house.ask(.power(!on), of: device) }
            }
            let isFavorite = house.isFavorite(device.id)
            button(isFavorite ? "star.fill" : "star", isFavorite ? tr("Remove from Favorites", "Verwijder uit favorieten") : tr("Add to Favorites", "Voeg toe aan favorieten"),
                   color: isFavorite ? .yellow : .white) { house.toggleFavorite(device.id) }
            button("xmark", tr("Back", "Terug")) { house.show(nil) }
        }
    }

    private func button(_ symbol: String, _ label: String, color: Color = .white, isOn: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 12, weight: .bold)).foregroundStyle(isOn ? .black : color) }
            .buttonStyle(RoundButton(background: .white.opacity(isOn ? 0.95 : 0.16), size: 28))
            .help(label)
            .accessibilityLabel(label)
    }

    // MARK: At the left

    @ViewBuilder private var handle: some View {
        if device.slides, let level = device.level {
            HouseSlider(share: level.share(of: device.shownLevel), marks: level.step >= 10 ? Int(((level.range.upperBound - level.range.lowerBound) / level.step).rounded()) : 0,
                        color: color, symbol: device.symbol, hangs: device.opening != nil) { house.slide(device, to: $0) } end: { house.letGo() }
                .accessibilityElement()
                .accessibilityLabel(name(of: level.role))
                .accessibilityValue(HouseText.percent(device.shownLevel))
                .accessibilityAdjustableAction { house.step(device, up: $0 == .increment) }
        } else if let climate = device.climate, let target = climate.target {
            let range = climate.range
            HouseSlider(share: (target - range.lowerBound) / (range.upperBound - range.lowerBound), marks: 0, color: device.tint.plain,
                        symbol: climate.mode == .cool ? "snowflake" : "flame.fill", hangs: false) { house.slide(device, to: $0) } end: { house.letGo() }
                .accessibilityElement()
                .accessibilityLabel(tr("Temperature", "Temperatuur"))
                .accessibilityValue(HouseText.degrees(target))
                .accessibilityAdjustableAction { house.step(device, up: $0 == .increment) }
        } else if let order = device.toggle {
            HouseSwitch(isOn: device.isActive, color: device.tint.plain, symbol: device.symbol) { house.ask(order, of: device) }
                .accessibilityLabel(device.name)
                .accessibilityValue(device.status)
        } else {
            HouseIcon(device: device, isLit: device.isActive, size: 64).frame(maxHeight: .infinity)
        }
    }

    private var color: Color {
        guard device.kind == .light else { return Color(white: 0.95) }
        return HouseShade.light(device.color).plain
    }

    private func name(of role: HouseLevel.Role) -> String {
        switch role {
        case .brightness: tr("Brightness", "Helderheid")
        case .speed: tr("Speed", "Snelheid")
        case .position: tr("Position", "Stand")
        case .volume: tr("Volume", "Volume")
        case .humidity: tr("Humidity", "Vochtigheid")
        }
    }

    // MARK: At the right

    @ViewBuilder private var extras: some View {
        if let climate = device.climate { HouseThermostat(house: house, device: device, climate: climate) }
        else if let player = device.player { HousePlayerControls(house: house, device: device, player: player) }
        else {
            VStack(alignment: .leading, spacing: 13) {
                Spacer(minLength: 0)
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(device.status).font(.system(size: 30, weight: .semibold)).monospacedDigit().foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
                    if let level = device.level, level.role != .position { Text(name(of: level.role)).font(.system(size: 13, weight: .medium)).dimmed(0.68).lineLimit(1) }
                }
                .accessibilityHidden(true)
                Spacer(minLength: 0)
                if let color = device.color { HouseSwatches(house: house, device: device, color: color) }
                if let fan = device.fan { fanChoices(fan) }
                if device.opening != nil { ways }
            }
        }
    }

    @ViewBuilder private func fanChoices(_ fan: HouseFan) -> some View {
        if !fan.presets.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(fan.presets, id: \.self) { preset in
                        chip(preset.prefix(1).uppercased() + preset.dropFirst(), isOn: fan.preset == preset && device.power != false) { house.ask(.preset(preset), of: device) }
                    }
                }
            }
            .scrollIndicators(.never)
        }
        if fan.swings != nil || fan.isReversed != nil {
            HStack(spacing: 6) {
                if let swings = fan.swings { chip(tr("Oscillate", "Zwenken"), symbol: "arrow.left.and.right", isOn: swings) { house.ask(.swings(!swings), of: device) } }
                if let isReversed = fan.isReversed { chip(tr("Reverse", "Andersom"), symbol: "arrow.trianglehead.counterclockwise", isOn: isReversed) { house.ask(.reversed(!isReversed), of: device) } }
            }
        }
    }

    private func chip(_ title: String, symbol: String? = nil, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol, NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil { Image(systemName: symbol) }
                Text(title).lineLimit(1)
            }
            .font(.system(size: 12, weight: .semibold))
        }
        .buttonStyle(HouseChip(isChosen: isOn))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var ways: some View {
        HStack(spacing: 8) {
            HouseButton(title: tr("Open", "Open"), background: .white.opacity(0.18), size: 36, width: 100) { house.ask(.open(true), of: device) }
            if device.canStop { HouseButton(title: tr("Stop", "Stop"), background: .white.opacity(0.18), size: 36, width: 100) { house.ask(.stop, of: device) } }
            HouseButton(title: tr("Close", "Sluit"), background: .white.opacity(0.18), size: 36, width: 100) { house.ask(.open(false), of: device) }
        }
    }
}

/// The large slider that stands up. It goes where the pointer is.
private struct HouseSlider: View {
    var share: Double
    /// A fan with four speeds has four parts.
    var marks: Int
    var color: Color
    var symbol: String
    /// A curtain hangs, so what fills the slider comes from above.
    var hangs: Bool
    var slide: (Double) -> Void
    var end: () -> Void
    @State private var isHeld = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        GeometryReader { space in
            let height = space.size.height, filled = height * min(1, max(0, hangs ? 1 - share : share))
            ZStack(alignment: hangs ? .top : .bottom) {
                Rectangle().fill(.white.opacity(0.18))
                Rectangle().fill(color).frame(height: filled)
                if marks > 1 {
                    ForEach(1..<marks, id: \.self) { mark in
                        Rectangle().fill(.black.opacity(0.22)).frame(height: 1.5).offset(y: -height * CGFloat(mark) / CGFloat(marks))
                    }
                }
                picture(.white.opacity(0.85))
                // Once more, dark as far as the colour reaches.
                picture(.black.opacity(0.6)).mask(alignment: hangs ? .top : .bottom) { Rectangle().frame(height: filled) }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged {
                    isHeld = true
                    slide(1 - $0.location.y / max(1, height))
                }
                .onEnded { _ in
                    isHeld = false
                    end()
                })
        }
        .clipShape(shape)
        .overlay { ContrastLine(shape: shape) }
        .animation(isHeld ? .easeOut(duration: 0.08) : .easeOut(duration: 0.3), value: share)
        .animation(.easeOut(duration: 0.3), value: color)
    }

    private func picture(_ color: Color) -> some View {
        Symbol(name: symbol, size: 24, weight: .semibold, widest: 34).foregroundStyle(color)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.bottom, 16)
    }
}

/// The large switch for what is only on or off.
private struct HouseSwitch: View {
    var isOn: Bool
    var color: Color
    var symbol: String
    var action: () -> Void

    var body: some View {
        let outer = RoundedRectangle(cornerRadius: 26, style: .continuous)
        Button(action: action) {
            ZStack(alignment: isOn ? .top : .bottom) {
                outer.fill(isOn ? AnyShapeStyle(color) : AnyShapeStyle(.white.opacity(0.18)))
                RoundedRectangle(cornerRadius: 21, style: .continuous).fill(.white.opacity(isOn ? 1 : 0.32))
                    .overlay { Symbol(name: symbol, size: 26, weight: .semibold, widest: 40).foregroundStyle(isOn ? color : .white) }
                    .frame(height: HousePage.controls / 2 - 5)
                    .padding(5)
            }
            .contentShape(outer)
        }
        .buttonStyle(.plain)
        .overlay { ContrastLine(shape: outer) }
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: isOn)
    }
}

/// White in five steps, and eight colours.
private struct HouseSwatches: View {
    var house: HouseControl
    var device: HouseDevice
    var color: HouseColor

    private static let colors: [(hue: Double, name: String)] = [
        (2, tr("Red", "Rood")), (24, tr("Orange", "Oranje")), (48, tr("Yellow", "Geel")), (125, tr("Green", "Groen")), (185, tr("Turquoise", "Turquoise")),
        (228, tr("Blue", "Blauw")), (272, tr("Purple", "Paars")), (325, tr("Pink", "Roze")),
    ]
    private var whites: [Double] {
        let range = color.whites
        return (0..<5).map { (range.lowerBound + (range.upperBound - range.lowerBound) * Double($0) / 4).rounded() }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            if color.hasWhites {
                row(whites.map { white in
                    let isChosen = color.isWhite && device.power != false && whites.min { abs($0 - (color.kelvin ?? 0)) < abs($1 - (color.kelvin ?? 0)) } == white
                    return Swatch(color: HouseShade.white(white).plain, name: tr("White, \(Int(white)) kelvin", "Wit, \(Int(white)) kelvin"), isChosen: isChosen) { house.ask(.kelvin(white), of: device) }
                })
            }
            if color.hasColor {
                row(Self.colors.map { swatch in
                    let apart = abs((color.hue ?? 999) - swatch.hue), isNear = min(apart, abs(360 - apart)) < 11 && (color.saturation ?? 0) > 50
                    return Swatch(color: HouseShade.color(hue: swatch.hue, saturation: 85).plain, name: swatch.name, isChosen: isNear && !color.isWhite && device.power != false) {
                        house.ask(.color(hue: swatch.hue, saturation: 90), of: device)
                    }
                })
            }
        }
    }

    private func row(_ swatches: [Swatch]) -> some View { HStack(spacing: 13) { ForEach(swatches.indices, id: \.self) { swatches[$0] } } }

    private struct Swatch: View {
        var color: Color
        var name: String
        var isChosen: Bool
        var action: () -> Void

        var body: some View {
            Button(action: action) {
                Circle().fill(color).padding(isChosen ? 4 : 0).overlay { Circle().strokeBorder(color, lineWidth: isChosen ? 2 : 0) }.frame(width: 28, height: 28)
            }
            .buttonStyle(RoundButton(size: 28))
            .animation(.easeOut(duration: 0.15), value: isChosen)
            .help(name)
            .accessibilityLabel(name)
            .accessibilityAddTraits(isChosen ? .isSelected : [])
        }
    }
}

private struct HouseThermostat: View {
    var house: HouseControl
    var device: HouseDevice
    var climate: HouseClimate

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Spacer(minLength: 0)
            if climate.isBetween, let low = climate.low, let high = climate.high {
                HStack(spacing: 16) {
                    stepper(low, tr("Lowest temperature", "Laagste temperatuur"), size: 20) { set(min($0, high - climate.step), high) }
                    stepper(high, tr("Highest temperature", "Hoogste temperatuur"), size: 20) { set(low, max($0, low + climate.step)) }
                }
            } else if let target = climate.target {
                stepper(target, tr("Temperature", "Temperatuur"), size: 30) { house.ask(.target($0), of: device) }
            }
            Text(line).font(.system(size: 12, weight: .medium)).dimmed(0.68).lineLimit(1)
            Spacer(minLength: 0)
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(climate.modes, id: \.self) { mode in
                        Button { house.ask(.mode(mode), of: device) } label: { Text(mode.title).font(.system(size: 12, weight: .semibold)).lineLimit(1) }
                            .buttonStyle(HouseChip(isChosen: mode == climate.mode))
                            .accessibilityAddTraits(mode == climate.mode ? .isSelected : [])
                    }
                }
            }
            .scrollIndicators(.never)
        }
    }

    private func set(_ low: Double, _ high: Double) { house.ask(.between(low, high), of: device) }

    private var line: String {
        let now = climate.current.map { tr("Now \(HouseText.degrees($0))", "Nu \(HouseText.degrees($0))") }
        let doing: String? = switch climate.action {
        case .heating: tr("heating", "verwarmt")
        case .cooling: tr("cooling", "koelt")
        case .drying: tr("drying", "droogt")
        default: nil
        }
        return [now, doing].compactMap { $0 }.joined(separator: ", ")
    }

    private func stepper(_ value: Double, _ label: String, size: CGFloat, set: @escaping (Double) -> Void) -> some View {
        HStack(spacing: size / 3) {
            step("minus", tr("Colder", "Kouder")) { set(climate.snapped(value - climate.step)) }
            Text(HouseText.degrees(value)).font(.system(size: size, weight: .semibold)).monospacedDigit().foregroundStyle(.white).lineLimit(1)
                .frame(minWidth: size * 2.5)
                .accessibilityLabel(label).accessibilityValue(HouseText.degrees(value))
            step("plus", tr("Warmer", "Warmer")) { set(climate.snapped(value + climate.step)) }
        }
    }

    private func step(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 14, weight: .bold)).foregroundStyle(.white) }
            .buttonStyle(RoundButton(background: .white.opacity(0.18), size: 34))
            .accessibilityLabel(label)
    }
}

private struct HousePlayerControls: View {
    var house: HouseControl
    var device: HouseDevice
    var player: HousePlayer

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 2) {
                Marquee(text: device.power == false ? device.status : player.title ?? device.status, font: .systemFont(ofSize: 17, weight: .semibold))
                if let artist = player.artist, device.power != false { Marquee(text: artist, font: .systemFont(ofSize: 13), opacity: 0.68) }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            HStack(spacing: 14) {
                if player.canSkip { button("backward.fill", tr("Previous", "Vorige"), 40, .previous) }
                if let isPlaying = player.isPlaying { button(isPlaying ? "pause.fill" : "play.fill", isPlaying ? tr("Pause", "Pauze") : tr("Play", "Speel af"), 48, .playing(!isPlaying)) }
                if player.canSkip { button("forward.fill", tr("Next", "Volgende"), 40, .next) }
            }
        }
    }

    private func button(_ symbol: String, _ label: String, _ size: CGFloat, _ order: HouseOrder) -> some View {
        Button { house.ask(order, of: device) } label: { Image(systemName: symbol).font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(.white) }
            .buttonStyle(RoundButton(background: .white.opacity(0.18), size: size))
            .help(label)
            .accessibilityLabel(label)
    }
}
