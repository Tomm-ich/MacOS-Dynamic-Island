import AppKit
import EilandCore
import Observation

/// The house in the island. Does nothing at all until the user chooses where it comes from.
@MainActor @Observable
final class HouseControl {
    enum Kind: String, CaseIterable { case assistant, shortcuts, demo }
    /// A door that would open. That takes a second click, on a button that says so.
    struct Question: Equatable {
        var device: HouseDevice
        var order: HouseOrder
        var text: String { order == .locked(false) ? tr("Unlock \(device.name)?", "\(device.name) van het slot?") : tr("Open \(device.name)?", "\(device.name) openen?") }
        var yes: String { order == .locked(false) ? tr("Unlock", "Van slot") : tr("Open", "Open") }
    }

    private(set) var kind: Kind?
    /// What shows: the last that was heard, with what was asked on top.
    private(set) var house = House() { didSet { arrange() } }
    /// The tiles, in their sections.
    private(set) var list = HouseList(House(), tab: .all, favorites: [])
    private(set) var state = HouseState.connecting
    /// Scenes and shortcuts that run, and those that were just done.
    private(set) var running: Set<String> = []
    private(set) var done: Set<String> = []
    /// Something that went wrong. Takes the place of the rooms for a moment.
    private(set) var news: String?
    private(set) var question: Question?
    /// The browser is open to sign in.
    private(set) var isSigningIn = false
    private(set) var favorites: [String] { didSet { arrange() } }
    private(set) var tab = HouseTab.all { didSet { arrange() } }
    /// The accessory whose controls show.
    private(set) var opened: String?
    /// The tile under the pointer, for the menu.
    @ObservationIgnored var pointed: String?
    /// The accessory of which someone holds a slider. Until they let go the island stays open.
    private(set) var sliding: String?
    /// This press was a slide, so it is no click on the tile where it began.
    @ObservationIgnored private(set) var tookPress = false
    /// There are more rooms than fit, so two fingers scroll there.
    @ObservationIgnored var roomsScroll = false

    /// A tick under the finger, at the ends of a slider and at every step of one with a few of them.
    @ObservationIgnored var onTick: () -> Void = {}
    /// Asks for the address of Home Assistant. The island itself never has the keyboard.
    @ObservationIgnored var askAddress: () -> Void = {}

    // Replaceable, because a test must not touch the keychain, the browser, the network or the shortcuts of the user.
    @ObservationIgnored var keys: KeyStore
    @ObservationIgnored var openPage: (URL) -> Void = { NSWorkspace.shared.open($0) }
    @ObservationIgnored var makeShortcuts: () -> HouseSource = { ShortcutsSource() }
    @ObservationIgnored var session = HomeAssistantAccess.makeSession()
    /// After it was closed the connection stays for a while, because whoever turns one lamp off often turns off another.
    @ObservationIgnored var linger = 180.0

    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored private var source: HouseSource?
    @ObservationIgnored private var latest = House()
    @ObservationIgnored private var waiting = HouseWaiting()
    /// How bright a lamp was before it went off. Not every lamp remembers.
    @ObservationIgnored private var brightness: [String: Double] = [:]
    @ObservationIgnored private var queue: [String: (order: HouseOrder, ticket: Int, device: String)] = [:]
    @ObservationIgnored private var busy: Set<String> = []
    @ObservationIgnored private var isOpen = false
    @ObservationIgnored private var held: (id: String, share: Double)?
    @ObservationIgnored private var lost = 0
    @ObservationIgnored private var settling: Task<Void, Never>?
    @ObservationIgnored private var leaving: Task<Void, Never>?
    @ObservationIgnored private var telling: Task<Void, Never>?
    @ObservationIgnored private var signing: Task<Void, Never>?

    init(preferences: Preferences, keys: KeyStore) {
        (self.preferences, self.keys) = (preferences, keys)
        kind = preferences.house.flatMap(Kind.init)
        favorites = preferences.houseFavorites
    }

    // MARK: Where it comes from

    /// Its page is in the island.
    var isOn: Bool { preferences.showsHouse }
    /// Nothing to show yet, or nothing to show at all.
    var isEmpty: Bool { house.devices.isEmpty && house.scenes.isEmpty }
    var openedDevice: HouseDevice? { opened.flatMap { id in house.devices.first { $0.id == id } } }

    func turnOn() { preferences.showsHouse = true }

    /// Out of the island. Home Assistant hears that Eiland no longer comes, and the key is thrown away.
    func turnOff() {
        signOut()
        use(nil)
        preferences.showsHouse = false
    }

    /// nil: choose again.
    func use(_ new: Kind?) {
        cancelSignIn()
        source?.stop()
        (source, latest, house, state) = (nil, House(), House(), .connecting)
        (waiting, brightness, queue, busy) = (HouseWaiting(), [:], [:], [])
        (running, done, news, question, opened, tab) = ([], [], nil, nil, nil, .all)
        letGo()
        kind = new
        preferences.house = new?.rawValue
        if isOpen { begin() }
    }

    /// The page shows.
    func open() {
        leaving?.cancel()
        isOpen = true
        // What just went wrong stays: signing in happens in the browser, and the island opens to say how that went.
        (opened, question) = (nil, nil)
        begin()
    }

    /// The page is gone.
    func close() {
        guard isOpen else { return }
        isOpen = false
        (question, pointed) = (nil, nil)
        letGo()
        leaveSoon()
    }

    private func leaveSoon() {
        leaving?.cancel()
        leaving = Task { [weak self, linger] in
            try? await Task.sleep(for: .seconds(linger), tolerance: .seconds(linger / 10))
            guard !Task.isCancelled, let self, !self.isOpen else { return }
            self.source?.stop()
        }
    }

    private func begin() {
        if let source { return source.start() }
        guard let kind else { return }
        switch kind {
        case .demo: listen(to: DemoHouse())
        case .shortcuts: listen(to: makeShortcuts())
        case .assistant:
            let keys = keys
            Task { [weak self] in
                // macOS may ask the user about it, and the island must not stand still in the meantime.
                let data = await Task.detached { keys.load() }.value
                guard let self, self.kind == .assistant, self.source == nil else { return }
                guard let key = data.flatMap({ try? JSONDecoder().decode(HomeAssistantKey.self, from: $0) }) else { return self.state = .problem(.signedOut) }
                self.listen(to: HomeAssistantSource(key: key, session: self.session))
            }
        }
    }

    /// Whatever an old source still says no longer counts.
    func listen(to new: HouseSource) {
        source?.stop()
        source = new
        new.onHouse = { [weak self, weak new] house in
            guard let self, let new, new === self.source else { return }
            self.latest = house
            self.compose()
        }
        new.onState = { [weak self, weak new] state in
            guard let self, let new, new === self.source else { return }
            self.state = state
        }
        new.start()
    }

    /// Once more, after something was changed.
    func retry() {
        guard let source else { return begin() }
        source.stop()
        state = .connecting
        source.start()
    }

    // MARK: Signing in

    /// Whoever was signed in before does not have to do that again.
    func pickAssistant() {
        guard kind != .assistant else { return askAddress() }
        let keys = keys
        Task { [weak self] in
            let hasKey = await Task.detached { keys.load() != nil }.value
            guard let self else { return }
            guard hasKey else { return self.askAddress() }
            self.use(.assistant)
            self.onSignedIn()
        }
    }

    /// - Returns: what is wrong with this address, if anything.
    func signIn(at text: String) -> String? {
        switch HomeAssistantAddress.parse(text) {
        case .failure(let problem): return problem.text
        case .success(let address): signIn(at: address)
        }
        return nil
    }

    private func signIn(at address: URL) {
        cancelSignIn()
        news = nil
        isSigningIn = true
        let login = HomeAssistantLogin(), keys = keys
        signing = Task { [weak self, session, openPage] in
            do {
                let key = try await login.run(address, session: session, open: openPage)
                guard !Task.isCancelled, let self else { return }
                let data = (try? JSONEncoder().encode(key)) ?? Data()
                let isKept = await Task.detached {
                    // The one before this is of no use any more, also not to someone else.
                    let old = keys.load().flatMap { try? JSONDecoder().decode(HomeAssistantKey.self, from: $0) }
                    let isKept = keys.save(data)
                    if let old { Task { await HomeAssistantAccess(address: old.address, session: session).signOut(old) } }
                    return isKept
                }.value
                guard !Task.isCancelled else { return }
                self.isSigningIn = false
                self.use(.assistant)
                self.listen(to: HomeAssistantSource(key: key, session: self.session))
                if !isKept { self.tell(tr("The key could not be kept. After a restart you sign in again.", "De sleutel kon niet worden bewaard. Na een herstart log je opnieuw in.")) }
                self.onSignedIn()
                // Something else may be in the island right now.
                if !self.isOpen { self.leaveSoon() }
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.isSigningIn = false
                self.tell(HomeAssistantError.text(error))
                self.onSignedIn()
            }
        }
    }

    /// The browser is in front now, so the island opens to show how it went.
    @ObservationIgnored var onSignedIn: () -> Void = {}

    func cancelSignIn() {
        signing?.cancel()
        signing = nil
        isSigningIn = false
    }

    func signOut() {
        let keys = keys, session = session
        Task.detached {
            let key = keys.load().flatMap { try? JSONDecoder().decode(HomeAssistantKey.self, from: $0) }
            keys.remove()
            if let key { await HomeAssistantAccess(address: key.address, session: session).signOut(key) }
        }
        if kind == .assistant { use(nil) }
    }

    // MARK: What shows

    private func compose() {
        for device in latest.devices {
            if let level = device.level, level.zeroIsOff, device.power == true, level.value > 0 { brightness[device.id] = level.value }
        }
        waiting.settle(with: latest.devices)
        var new = latest
        for place in new.devices.indices {
            let id = new.devices[place].id
            if let level = new.devices[place].level, level.zeroIsOff, level.value <= 0, let before = brightness[id] { new.devices[place].level?.value = before }
            new.devices[place] = waiting.over(new.devices[place])
        }
        if new != house { house = new }
        if let opened, !house.devices.contains(where: { $0.id == opened }) { self.opened = nil }
        guard !waiting.isEmpty, settling == nil else { return }
        settling = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.5))
            self?.settling = nil
            self?.compose()
        }
    }

    /// In orange above the tiles, and spoken by VoiceOver.
    func tell(_ text: String) {
        news = text
        AccessibilityNotification.Announcement(text).post()
        telling?.cancel()
        telling = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(4, Double(text.count) * 0.08)))
            if !Task.isCancelled { self?.news = nil }
        }
    }

    func show(_ device: HouseDevice?) {
        (opened, question) = (device?.id, nil)
        letGo()
    }

    func choose(_ new: HouseTab) { (tab, question) = (new, nil) }
    private func arrange() { list = HouseList(house, tab: tab, favorites: favorites) }

    func isFavorite(_ id: String) -> Bool { favorites.contains(id) }
    func toggleFavorite(_ id: String) {
        if let place = favorites.firstIndex(of: id) { favorites.remove(at: place) } else { favorites.append(id) }
        preferences.houseFavorites = favorites
    }

    // MARK: Orders

    /// A click on the picture of a tile.
    func press(_ device: HouseDevice) {
        if device.kind == .shortcut { return run(device.id) }
        if let order = device.toggle { ask(order, of: device) } else if device.hasControls { show(device) }
        else if !device.isReachable { tell(tr("\(device.name) does not respond.", "\(device.name) reageert niet.")) }
    }

    func ask(_ order: HouseOrder, of device: HouseDevice) {
        guard device.isReachable else { return tell(tr("\(device.name) does not respond.", "\(device.name) reageert niet.")) }
        if device.asksFirst(order) {
            question = Question(device: device, order: order)
            AccessibilityNotification.Announcement(question?.text ?? "").post()
        } else {
            question = nil
            send(order, to: device.id)
        }
    }

    func answer(_ yes: Bool) {
        if yes, let question { send(question.order, to: question.device.id) }
        question = nil
    }

    private func send(_ order: HouseOrder, to device: String) {
        guard source != nil else { return }
        let ticket = waiting.begin(order, for: device), lane = device + " " + order.slot
        compose()
        // A slider gives many values. Only the newest still has to go.
        queue[lane] = (order, ticket, device)
        guard busy.insert(lane).inserted else { return }
        Task { [weak self] in await self?.empty(lane) }
    }

    private func empty(_ lane: String) async {
        let source = source
        while let next = queue.removeValue(forKey: lane) {
            var failure: Error?
            do { try await source?.send(next.order, to: next.device) } catch { failure = error }
            // In the meantime another house may have been chosen.
            guard let source, source === self.source else { return }
            if let failure {
                if waiting.failed(next.ticket, next.order, for: next.device) { tell(HomeAssistantError.text(failure)) }
            } else { waiting.arrived(next.ticket, next.order, for: next.device) }
            compose()
            try? await Task.sleep(for: .seconds(0.08))
            guard source === self.source else { return }
        }
        busy.remove(lane)
    }

    /// A scene or a shortcut.
    func run(_ id: String) {
        guard let source, running.insert(id).inserted else { return }
        done.remove(id)
        Task { [weak self] in
            var failure: Error?
            do { try await source.run(id) } catch { failure = error }
            guard let self, source === self.source else { return }
            self.running.remove(id)
            if let failure { return self.tell(HomeAssistantError.text(failure)) }
            self.done.insert(id)
            try? await Task.sleep(for: .seconds(1.2))
            if source === self.source { self.done.remove(id) }
        }
    }

    // MARK: Sliders

    /// The mouse went down on a tile, or moved since then. Sideways the whole tile is a slider.
    func pull(_ device: HouseDevice, by move: CGSize, width: CGFloat) {
        if held?.id != device.id {
            held = (device.id, device.level?.share(of: device.shownLevel) ?? 0)
            tookPress = false
        }
        guard let held, device.slides else { return }
        if sliding == nil {
            guard abs(move.width) >= 6, abs(move.width) > abs(move.height) else { return }
            tookPress = true
        }
        slide(device, to: held.share + move.width / max(1, width))
    }

    /// - Parameter share: from 0 at one end of the slider to 1 at the other.
    func slide(_ device: HouseDevice, to share: Double) {
        sliding = device.id
        if let level = device.level {
            let value = level.snapped(level.value(at: share))
            guard value != device.shownLevel else { return }
            if level.step >= 10 || value == level.range.lowerBound || value == level.range.upperBound { onTick() }
            send(.level(value), to: device.id)
        } else if let climate = device.climate {
            let range = climate.range, value = climate.snapped(range.lowerBound + min(1, max(0, share)) * (range.upperBound - range.lowerBound))
            guard climate.target != nil, value != climate.target else { return }
            send(.target(value), to: device.id)
        }
    }

    /// Without a mouse: a tenth up or down, or one step of the few there are.
    func step(_ device: HouseDevice, up: Bool) {
        if let level = device.level {
            let by = max(level.step, (level.range.upperBound - level.range.lowerBound) / 10)
            send(.level(level.snapped(device.shownLevel + (up ? by : -by))), to: device.id)
        } else if let climate = device.climate, let target = climate.target {
            send(.target(climate.snapped(target + (up ? climate.step : -climate.step))), to: device.id)
        }
    }

    func openShortcuts() { openApp("com.apple.shortcuts") }

    func letGo() { (held, sliding, lost) = (nil, nil, 0) }

    /// The release can get lost, for example when the page goes away halfway. Called again and again while the pointer is here.
    func watch(mouseIsDown: Bool) {
        lost = (held != nil || sliding != nil) && !mouseIsDown ? lost + 1 : 0
        if lost > 3 { letGo() }
    }
}
