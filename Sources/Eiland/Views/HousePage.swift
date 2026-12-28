import EilandCore
import SwiftUI

extension EventColor {
    /// Exactly this colour, also when it is dark.
    var plain: Color { Color(red: red, green: green, blue: blue) }
}

extension HouseControl.Kind {
    var title: String {
        switch self {
        case .assistant: "Home Assistant"
        case .shortcuts: tr("Apple Home, With Shortcuts", "Apple Woning, met Opdrachten")
        case .demo: tr("Demo Home", "Demohuis")
        }
    }
    var line: String {
        switch self {
        case .assistant: tr("Everything in it, with sliders and rooms", "Alles wat erin zit, met schuiven en kamers")
        case .shortcuts: tr("Your own shortcuts as buttons, for lamps and scenes", "Je eigen opdrachten als knoppen, voor lampen en scènes")
        case .demo: tr("Look around first, without connecting anything", "Eerst rondkijken, zonder iets te verbinden")
        }
    }
    var symbol: String {
        switch self {
        case .assistant: "house.and.flag.fill"
        case .shortcuts: "homekit"
        case .demo: "sparkles"
        }
    }
    var tint: Color {
        switch self {
        case .assistant: Color(red: 0.1, green: 0.65, blue: 0.95)
        case .shortcuts: .orange
        case .demo: Color(red: 0.55, green: 0.45, blue: 0.95)
        }
    }
}

/// The house, in the way of the Home app of Apple: a tile for every accessory, white while it is on.
struct HousePage: View {
    var model: IslandModel
    private var house: HouseControl { model.house }

    /// What there is to show.
    enum Content: Equatable { case choice, signingIn, loading, nothing, problem(HouseState.Problem), tiles, controls(String) }

    static let edge: CGFloat = 16, header: CGFloat = 30, gap: CGFloat = 8, bottom: CGFloat = 16, tile: CGFloat = 52
    static let title: CGFloat = 25, between: CGFloat = 13, inside = PanelLayout.house - 2 * edge
    static let column = (inside - 2 * gap) / 3
    /// Scenes and two rows. The top of what comes next says that there is more.
    static let most: CGFloat = 208, controls: CGFloat = 178

    static func content(_ house: HouseControl) -> Content {
        if house.isSigningIn { return .signingIn }
        guard house.kind != nil else { return .choice }
        if let device = house.openedDevice { return .controls(device.id) }
        if !house.isEmpty { return .tiles }
        switch house.state {
        case .connecting: return .loading
        case .ready: return .nothing
        case .problem(let problem): return .problem(problem)
        }
    }

    static func height(of list: HouseList) -> CGFloat {
        list.sections.reduce(-between) { sum, section in
            let rows = CGFloat((section.count + HouseList.columns - 1) / HouseList.columns)
            return sum + between + (section.title == nil ? 0 : title) + rows * tile + (rows - 1) * gap
        }
    }

    static func size(_ house: HouseControl, floating: Bool) -> CGSize {
        let height: CGFloat = switch content(house) {
        case .choice: header + gap + 3 * tile + 2 * gap
        case .tiles: header + gap + max(tile, min(most, height(of: house.list)))
        case .controls: controls
        case .problem(.noFolder), .problem(.emptyFolder): HouseSteps.height
        case .signingIn, .loading, .nothing, .problem: HouseMessage.height
        }
        return CGSize(width: PanelLayout.house, height: PanelLayout.rowTop(floating: floating) + height + bottom)
    }

    /// Whether these two fingers scroll here, so that the island stays open on this page.
    static func takes(across: CGFloat, down: CGFloat, at y: CGFloat, _ model: IslandModel) -> Bool {
        let house = model.house, isAcross = abs(across) > abs(down)
        switch content(house) {
        case .controls:
            guard isAcross else { return false }
            // Back to the tiles, as everywhere on an iPhone.
            if across > 0, house.openedDevice?.fan?.presets.isEmpty ?? true { house.show(nil) }
            return true
        case .tiles:
            let isHeader = y < PanelLayout.rowTop(floating: model.metrics.floating) + header + gap / 2
            return isAcross ? isHeader && house.roomsScroll : !isHeader && height(of: house.list) > most
        default: return false
        }
    }

    var body: some View {
        let content = Self.content(house)
        ZStack(alignment: .top) {
            Group {
                switch content {
                case .choice: HouseChoice(house: house)
                case .tiles: HouseTiles(house: house)
                case .controls: if let device = house.openedDevice { HouseControls(house: house, device: device) }
                case .problem(.noFolder), .problem(.emptyFolder): HouseSteps(house: house, hasFolder: content == .problem(.emptyFolder))
                case .signingIn, .loading, .nothing, .problem: HouseMessage(house: house, content: content)
                }
            }
            .id(content).transition(Swap.fade())
        }
        .animation(.easeOut(duration: 0.24), value: content)
        .frame(maxWidth: .infinity, alignment: .top)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("Home", "Woning"))
    }
}

extension HousePage.Content: Hashable {
    func hash(into hasher: inout Hasher) {
        if case .controls(let id) = self { hasher.combine(id) }
    }
}

// MARK: - Tiles

private struct HouseTiles: View {
    var house: HouseControl

    var body: some View {
        VStack(spacing: 0) {
            HouseHeader(house: house) { HouseRooms(house: house) }.padding(.horizontal, HousePage.edge)
            ZStack {
                HouseGrid(house: house).id(house.tab).transition(Swap.fade())
            }
            .animation(.easeOut(duration: 0.2), value: house.tab)
        }
    }
}

/// The line above the tiles. A question or something that went wrong takes its place.
struct HouseHeader<Usual: View>: View {
    var house: HouseControl
    var height = HousePage.header
    @ViewBuilder var usual: Usual

    var body: some View {
        ZStack {
            if let question = house.question {
                HStack(spacing: 8) {
                    Text(question.text).font(.system(size: 14, weight: .bold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.75)
                    Spacer(minLength: 0)
                    HouseButton(title: tr("Cancel", "Annuleer"), background: .white.opacity(0.2)) { house.answer(false) }
                    HouseButton(title: question.yes, color: .black, background: .white) { house.answer(true) }
                }
                .transition(Swap.fade())
            } else if let news = house.news {
                HStack(spacing: 7) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(news).lineLimit(2).minimumScaleFactor(0.85)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(.orange)
                .accessibilityElement(children: .combine)
                .transition(Swap.fade())
            } else { usual.transition(Swap.fade()) }
        }
        .frame(height: height)
        .animation(.easeOut(duration: 0.2), value: house.question)
        .animation(.easeOut(duration: 0.2), value: house.news)
    }
}

struct HouseButton: View {
    var title: String
    var color = Color.white
    var background: Color
    var size: CGFloat = 28
    var width: CGFloat?
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: size > 30 ? 13 : 12, weight: .semibold)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 8)
        }
        .buttonStyle(RoundButton(background: background, size: size, width: width ?? 88))
    }
}

private struct HouseRooms: View {
    var house: HouseControl
    @State private var content: CGFloat = 0
    @State private var room: CGFloat = HousePage.inside

    var body: some View {
        HStack(spacing: 8) {
            if house.list.tabs.count == 1 {
                // One word to choose from is no choice.
                Text(tr("Home", "Woning")).font(.system(size: 15, weight: .bold)).foregroundStyle(.white).padding(.leading, 4).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
            }
            if case .problem(let problem) = house.state {
                Button { house.retry() } label: { Image(systemName: "wifi.exclamationmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(.orange) }
                    .buttonStyle(RoundButton(background: .orange.opacity(0.2), size: 28))
                    .help(HouseMessage.words(problem).story)
                    .accessibilityLabel(tr("No connection. Try again", "Geen verbinding. Probeer opnieuw"))
            }
            if house.list.tabs.count > 1 { rooms }
        }
        .onChange(of: overflows, initial: true) { house.roomsScroll = overflows }
    }

    private var rooms: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: 6) { ForEach(house.list.tabs, id: \.self) { chip($0) } }
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { content = $0 }
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .onChange(of: house.tab) { withAnimation(.easeOut(duration: 0.25)) { reader.scrollTo(house.tab) } }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { room = $0 }
        // The last one fades away, which says that there are more.
        .mask { HStack(spacing: 0) { Rectangle(); LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: overflows ? 22 : 0) } }
    }

    private var overflows: Bool { house.list.tabs.count > 1 && content > room + 1 }

    private func chip(_ tab: HouseTab) -> some View {
        let isChosen = house.tab == tab || (tab == .all && !house.list.tabs.contains(house.tab))
        return Button { house.choose(tab) } label: { Text(name(tab)).font(.system(size: 12, weight: .semibold)).lineLimit(1) }
            .buttonStyle(HouseChip(isChosen: isChosen))
            .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func name(_ tab: HouseTab) -> String {
        switch tab {
        case .all: tr("Home", "Woning")
        case .scenes: tr("Scenes", "Scènes")
        case .room(let id): house.house.rooms.first { $0.id == id }?.name ?? ""
        }
    }
}

struct HouseChip: ButtonStyle {
    var isChosen: Bool
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, isChosen: isChosen) }

    private struct Face: View {
        var configuration: Configuration
        var isChosen: Bool
        @State private var hovering = false

        var body: some View {
            configuration.label
                .foregroundStyle(isChosen ? .black : .white)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(Capsule(style: .circular).fill(.white.opacity(isChosen ? 0.96 : hovering ? 0.24 : 0.14)))
                .contentShape(Capsule(style: .circular))
                .scaleEffect(configuration.isPressed ? 0.94 : 1)
                .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.15), value: isChosen)
                .animation(.easeOut(duration: 0.12), value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

private struct HouseGrid: View {
    var house: HouseControl
    private static let columns = Array(repeating: GridItem(.fixed(HousePage.column), spacing: HousePage.gap), count: HouseList.columns)

    var body: some View {
        let list = house.list, content = HousePage.height(of: list), shown = min(HousePage.most, content)
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: HousePage.between) {
                ForEach(list.sections) { section in
                    VStack(alignment: .leading, spacing: 0) {
                        if let title = section.title {
                            Text(title).font(.system(size: 13, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                                .frame(height: HousePage.title, alignment: .top).padding(.leading, 2)
                                .accessibilityAddTraits(.isHeader)
                        }
                        LazyVGrid(columns: Self.columns, alignment: .leading, spacing: HousePage.gap) {
                            ForEach(section.scenes) { SceneTile(house: house, scene: $0) }
                            ForEach(section.devices) { DeviceTile(house: house, device: $0) }
                        }
                    }
                }
            }
            .padding(EdgeInsets(top: HousePage.gap, leading: HousePage.edge, bottom: HousePage.bottom, trailing: HousePage.edge))
        }
        .scrollIndicators(.never)
        // Nothing to scroll, nothing to pull at.
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: HousePage.gap + shown + HousePage.bottom)
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: HousePage.gap)
                Rectangle()
                // Gone just before the edge, or it would look cut off.
                LinearGradient(stops: [.init(color: .black, location: 0), .init(color: content > shown ? .clear : .black, location: 0.6)], startPoint: .top, endPoint: .bottom)
                    .frame(height: HousePage.bottom)
            }
        }
    }
}

/// Dark while it is off and white while it is on. Everything is there twice, so that in between the words turn black
/// exactly as far as the white reaches.
private struct TileFace<Words: View>: View {
    var isLit: Bool
    /// How far the white reaches, from 0 to 1.
    var reach = 1.0
    var isPressed: Bool
    var hovering: Bool
    @ViewBuilder var words: (Bool) -> Words

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        ZStack(alignment: .leading) {
            Rectangle().fill(.white.opacity(hovering ? 0.2 : 0.14))
            words(false)
            ZStack(alignment: .leading) {
                Rectangle().fill(Color(white: hovering ? 1 : 0.95))
                words(true)
            }
            .mask(alignment: .leading) { Rectangle().frame(width: HousePage.column * min(1, max(0, reach))) }
            .opacity(isLit ? 1 : 0)
        }
        .frame(width: HousePage.column, height: HousePage.tile)
        .clipShape(shape)
        .overlay { ContrastLine(shape: shape) }
        .contentShape(shape)
        .scaleEffect(isPressed ? 0.95 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: isPressed)
        .animation(.easeOut(duration: 0.2), value: isLit)
        .animation(.easeOut(duration: 0.12), value: reach)
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// Tells the tile that it is pressed. What there is to see is underneath.
private struct TilePress: ButtonStyle {
    @Binding var isPressed: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(Rectangle()).onChange(of: configuration.isPressed) { isPressed = configuration.isPressed }
    }
}

/// The picture in its circle.
struct HouseIcon: View {
    @Environment(\.accessibilityReduceMotion) private var still
    var device: HouseDevice
    var isLit: Bool
    var isRunning = false
    var isDone = false
    var size: CGFloat = 34

    var body: some View {
        ZStack {
            Circle().fill(isLit ? AnyShapeStyle(device.tint.plain.gradient) : AnyShapeStyle(.white.opacity(0.17)))
            if isRunning {
                Spinner(color: .white, size: size * 0.5)
            } else if isDone {
                Image(systemName: "checkmark").font(.system(size: size * 0.42, weight: .bold))
            } else if let now = device.climate?.current, device.isReachable {
                Text(HouseText.degrees(now, digits: 0)).font(.system(size: size * 0.4, weight: .bold)).monospacedDigit().padding(.leading, size * 0.08)
            } else {
                let name = device.isReachable ? device.symbol : "exclamationmark"
                Symbol(name: name, size: size * 0.46, weight: .semibold, widest: size * 0.66).turning(device.kind == .fan && device.isActive && !still)
            }
        }
        .foregroundStyle(.white)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private extension View {
    /// A fan that is on turns, where macOS can do that.
    @ViewBuilder func turning(_ turns: Bool) -> some View {
        if #available(macOS 15, *) { symbolEffect(.rotate, options: .repeat(.continuous), isActive: turns) } else { self }
    }
}

/// The picture at the left and two lines beside it.
private struct TileWords<Icon: View>: View {
    var name: String
    var status: String
    var isLit: Bool
    var isProblem = false
    @ViewBuilder var icon: Icon

    var body: some View {
        HStack(spacing: 8) {
            icon
            VStack(alignment: .leading, spacing: 0) {
                Text(name).font(.system(size: 12, weight: .semibold)).foregroundStyle(isLit ? .black : .white)
                    .lineLimit(status.isEmpty && name.contains(" ") ? 2 : 1).minimumScaleFactor(0.85)
                if !status.isEmpty {
                    let color: Color = isProblem ? Color(red: 1, green: 0.62, blue: 0.5) : isLit ? .black.opacity(0.62) : .white.opacity(0.68)
                    Text(status).font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.85)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, 9).padding(.trailing, 8)
        .frame(width: HousePage.column, height: HousePage.tile)
    }
}

struct DeviceTile: View {
    var house: HouseControl
    var device: HouseDevice
    @State private var isPressed = false
    @State private var hovering = false

    var body: some View {
        let slides = house.sliding == device.id, isRunning = house.running.contains(device.id), isDone = house.done.contains(device.id)
        let share = device.level.map { $0.share(of: device.shownLevel) } ?? 1
        TileFace(isLit: device.isActive || slides, reach: slides ? share : 1, isPressed: isPressed && !slides, hovering: hovering) { isLit in
            TileWords(name: device.name, status: device.status, isLit: isLit, isProblem: !device.isReachable) {
                HouseIcon(device: device, isLit: isLit, isRunning: isRunning, isDone: isDone)
            }
        }
        .overlay {
            // On its picture it goes on or off. Beside that are the rest of its controls, if it has any.
            HStack(spacing: 0) {
                Button { if !house.tookPress { house.press(device) } } label: { Color.clear }.frame(width: 47)
                Button { if !house.tookPress { more() } } label: { Color.clear }
            }
            .buttonStyle(TilePress(isPressed: $isPressed))
        }
        // Beside the buttons and not instead of them, so that a click stays a click.
        .simultaneousGesture(DragGesture(minimumDistance: 0)
            .onChanged { house.pull(device, by: $0.translation, width: HousePage.column) }
            .onEnded { _ in house.letGo() })
        .onHover { inside in
            hovering = inside
            if inside { house.pointed = device.id } else if house.pointed == device.id { house.pointed = nil }
        }
        .help(help)
        .modifier(TileVoice(house: house, device: device))
    }

    private func more() { if device.hasControls { house.show(device) } else { house.press(device) } }

    private var help: String {
        let place = house.house.rooms.first { $0.id == device.room }?.name
        return [device.name, place, device.status].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// To VoiceOver a tile is one button, with its slider built in.
private struct TileVoice: ViewModifier {
    var house: HouseControl
    var device: HouseDevice

    func body(content: Content) -> some View {
        let tile = content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(device.name)
            .accessibilityValue(device.status)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { house.press(device) }
            .accessibilityActions {
                if device.hasControls { Button(tr("Show Controls", "Toon bediening")) { house.show(device) } }
                Button(house.isFavorite(device.id) ? tr("Remove from Favorites", "Verwijder uit favorieten") : tr("Add to Favorites", "Voeg toe aan favorieten")) { house.toggleFavorite(device.id) }
            }
        if device.slides { tile.accessibilityAdjustableAction { house.step(device, up: $0 == .increment) } } else { tile }
    }
}

private struct SceneTile: View {
    var house: HouseControl
    var scene: HouseScene
    @State private var isPressed = false
    @State private var hovering = false

    var body: some View {
        let isRunning = house.running.contains(scene.id), isDone = house.done.contains(scene.id)
        Button { house.run(scene.id) } label: {
            TileFace(isLit: isRunning || isDone, isPressed: isPressed, hovering: hovering) { isLit in
                TileWords(name: scene.name, status: "", isLit: isLit) {
                    ZStack {
                        Circle().fill(isLit ? AnyShapeStyle(Color.orange.gradient) : AnyShapeStyle(.white.opacity(0.17)))
                        Symbol(name: isDone ? "checkmark" : scene.symbol, size: 15.5, weight: .semibold, widest: 23).foregroundStyle(.white)
                    }
                    .frame(width: 34, height: 34)
                }
            }
        }
        .buttonStyle(TilePress(isPressed: $isPressed))
        .onHover { hovering = $0 }
        .help(scene.name)
        .accessibilityLabel(scene.name)
        .accessibilityHint(tr("Starts this scene", "Start deze scène"))
    }
}

// MARK: - Without a house

/// Where does the house come from?
private struct HouseChoice: View {
    var house: HouseControl

    var body: some View {
        VStack(spacing: 0) {
            HouseHeader(house: house) {
                Text(tr("Your home in the island", "Je huis in het eiland")).font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 4)
            }
            VStack(spacing: HousePage.gap) {
                ForEach(HouseControl.Kind.allCases, id: \.self) { kind in
                    Button { if kind == .assistant { house.pickAssistant() } else { house.use(kind) } } label: { row(kind) }.buttonStyle(HouseRow())
                }
            }
            .padding(.top, HousePage.gap)
        }
        .padding(.horizontal, HousePage.edge)
    }

    private func row(_ kind: HouseControl.Kind) -> some View {
        HStack(spacing: 11) {
            Circle().fill(kind.tint.gradient).overlay { Symbol(name: kind.symbol, size: 15.5, weight: .semibold, widest: 23).foregroundStyle(.white) }.frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 0) {
                Text(kind.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                Text(kind.line).font(.system(size: 11, weight: .medium)).dimmed(0.68)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).dimmed(0.5)
        }
        .padding(.leading, 9).padding(.trailing, 14)
        .accessibilityElement(children: .combine)
    }
}

private struct HouseRow: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

    private struct Face: View {
        var configuration: Configuration
        @State private var hovering = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
            configuration.label
                .frame(maxWidth: .infinity).frame(height: HousePage.tile)
                .background(shape.fill(.white.opacity(hovering ? 0.2 : 0.14)))
                .overlay { ContrastLine(shape: shape) }
                .contentShape(shape)
                .scaleEffect(configuration.isPressed ? 0.98 : 1)
                .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.12), value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

/// One thing to know, and what to do about it.
private struct HouseMessage: View {
    var house: HouseControl
    var content: HousePage.Content
    static let height: CGFloat = 106

    static func words(_ problem: HouseState.Problem) -> (title: String, story: String) {
        switch problem {
        case .signedOut: (tr("Sign In Again", "Log opnieuw in"), tr("Home Assistant no longer knows Eiland.", "Home Assistant kent Eiland niet meer."))
        case .unreachable(let why): (tr("No Connection", "Geen verbinding"), why)
        case .noFolder, .emptyFolder: ("", "")
        }
    }

    var body: some View {
        let words = words
        VStack(spacing: 0) {
            HStack(alignment: content == .loading ? .center : .top, spacing: 13) {
                if isBusy { Spinner(color: .orange, size: 26, lineWidth: 3).frame(width: 34, height: 34) } else {
                    Image(systemName: "house.fill").font(.system(size: 15.5, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 34, height: 34).background(Circle().fill(Color.orange.gradient))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(words.title).font(.system(size: 15, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                    // What just went wrong comes first.
                    Text(house.news ?? words.story).font(.system(size: 12, weight: .medium)).foregroundStyle(house.news == nil ? .white.opacity(0.75) : .orange).lineLimit(2).minimumScaleFactor(0.9).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
            }
            .frame(height: content == .loading ? HouseMessage.height : 58, alignment: content == .loading ? .leading : .top)
            .padding(.top, content == .loading ? 0 : 2)
            if content != .loading {
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    buttons
                }
            }
        }
        .frame(height: Self.height)
        .padding(.horizontal, HousePage.edge + 4)
    }

    private var isBusy: Bool { content == .loading || content == .signingIn }

    private var words: (title: String, story: String) {
        switch content {
        case .signingIn: (tr("Sign In in Your Browser", "Log in in je browser"), tr("The page of your Home Assistant is open there. Eiland continues by itself.", "Daar staat de pagina van je Home Assistant open. Eiland gaat vanzelf verder."))
        case .problem(let problem): Self.words(problem)
        case .nothing: (tr("Nothing Here Yet", "Nog niets te zien"), tr("There are no accessories that Eiland can show.", "Er zijn geen accessoires die Eiland kan tonen."))
        default: (tr("One Moment…", "Momentje…"), tr("Looking up your home.", "Je huis wordt opgehaald."))
        }
    }

    @ViewBuilder private var buttons: some View {
        switch content {
        case .signingIn: HouseButton(title: tr("Cancel", "Annuleer"), background: .white.opacity(0.2), size: 32, width: 110) { house.cancelSignIn() }
        case .problem(.signedOut):
            HouseButton(title: tr("Something Else", "Iets anders"), background: .white.opacity(0.2), size: 32, width: 120) { house.use(nil) }
            HouseButton(title: tr("Sign In…", "Log in…"), color: .black, background: .white, size: 32, width: 110) { house.askAddress() }
        case .loading: EmptyView()
        default:
            HouseButton(title: tr("Something Else", "Iets anders"), background: .white.opacity(0.2), size: 32, width: 120) { house.use(nil) }
            HouseButton(title: tr("Try Again", "Probeer opnieuw"), color: .black, background: .white, size: 32, width: 130) { house.retry() }
        }
    }
}

/// How shortcuts become tiles. Once it is done, this never shows again.
private struct HouseSteps: View {
    var house: HouseControl
    var hasFolder: Bool
    static let height: CGFloat = 168

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(hasFolder ? tr("The Folder Is Still Empty", "De map is nog leeg") : tr("Make Your Own Tiles", "Maak je eigen tegels"))
                .font(.system(size: 15, weight: .bold)).foregroundStyle(.white).frame(height: 24, alignment: .top)
            VStack(alignment: .leading, spacing: 5) {
                step(1, tr("In Shortcuts, make a folder with the name Eiland.", "Maak in Opdrachten een map met de naam Eiland."), isDone: hasFolder)
                step(2, tr("Put a shortcut in it with the action “Toggle Accessory or Scene” and pick a lamp.",
                           "Zet daarin een opdracht met de taak ‘Schakel accessoire of scène in of uit’ en kies een lamp."), isDone: false)
                step(3, tr("Come back here. Every shortcut is a tile.", "Kom hier terug. Elke opdracht is een tegel."), isDone: false)
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                HouseButton(title: tr("Something Else", "Iets anders"), background: .white.opacity(0.2), size: 32, width: 120) { house.use(nil) }
                HouseButton(title: tr("Open Shortcuts", "Open Opdrachten"), color: .black, background: .white, size: 32, width: 140) { house.openShortcuts() }
            }
        }
        .frame(height: Self.height)
        .padding(.horizontal, HousePage.edge + 4)
    }

    private func step(_ number: Int, _ text: String, isDone: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Image(systemName: isDone ? "checkmark.circle.fill" : "\(number).circle.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(isDone ? .green : .orange)
                .accessibilityLabel(isDone ? tr("Done", "Klaar") : "\(number)")
            Text(text).font(.system(size: 12, weight: .medium)).dimmed(isDone ? 0.5 : 0.85).lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
