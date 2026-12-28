import EilandCore
import Foundation

/// The house as Home Assistant knows it. Connected only while someone looks at it, and a little longer.
@MainActor
final class HomeAssistantSource: HouseSource {
    var onHouse: (House) -> Void = { _ in }
    var onState: (HouseState) -> Void = { _ in }

    private let key: HomeAssistantKey
    private let session: URLSession
    private var token: HomeAssistantAccess.Token?
    private var socket: HomeAssistantSocket?
    private var home = HomeAssistant()
    private var state = HouseState.connecting { didSet { if state != oldValue { onState(state) }; tellWaiting() } }
    private var untilReady: [UUID: CheckedContinuation<Bool, Never>] = [:]
    private var loop: Task<Void, Never>?
    private var pause: Task<Void, Never>?
    private var reading: Task<Void, Never>?
    private var isTelling = false

    /// How long an order waits for the connection to be there.
    var patience = 8.0

    init(key: HomeAssistantKey, session: URLSession = HomeAssistantAccess.makeSession()) { (self.key, self.session) = (key, session) }

    func start() {
        guard loop == nil else {
            // While the Mac slept, the connection may have gone without a word. Or it waits before it tries again.
            if let socket, !socket.isClosed { Task { await socket.check(within: 4) } } else { pause?.cancel() }
            return
        }
        state = .connecting
        loop = Task { [weak self] in await self?.keepConnected() }
    }

    func stop() {
        for task in [loop, pause, reading] { task?.cancel() }
        socket?.close()
        (loop, pause, reading, socket) = (nil, nil, nil, nil)
        state = .connecting
    }

    // MARK: The connection

    private func keepConnected() async {
        var failures = 0, refusals = 0
        while !Task.isCancelled {
            do {
                let token = try await freshToken()
                guard !Task.isCancelled, let address = HomeAssistantAddress.webSocket(key.address) else { return }
                let socket = HomeAssistantSocket(address, session: session)
                self.socket = socket
                try await socket.signIn(token)
                try await read(socket)
                if Task.isCancelled { return }
                (failures, refusals) = (0, 0)
                state = .ready
                await socket.waitUntilClosed()
                if Task.isCancelled { return }
                state = .connecting
            } catch {
                if Task.isCancelled { return }
                socket?.close()
                // Once with a new token. More often is not wise: Home Assistant may shut out whoever keeps trying.
                if case HomeAssistantError.refusedKey = error {
                    refusals += 1
                    if token == nil || refusals > 1 {
                        state = .problem(.signedOut)
                        loop = nil
                        return
                    }
                }
                token = nil
                failures += 1
                if refusals == 0 { state = .problem(.unreachable(HomeAssistantError.text(error))) }
            }
            let seconds = min(30, pow(2, Double(max(0, failures - 1))))
            let pause = Task { _ = try? await Task.sleep(for: .seconds(seconds)) }
            self.pause = pause
            await pause.value
        }
    }

    private func freshToken() async throws -> String {
        if let token, token.expires.timeIntervalSinceNow > 60 { return token.access }
        token = nil
        let new = try await HomeAssistantAccess(address: key.address, session: session).token(key)
        token = new
        return new.access
    }

    // MARK: What there is

    private func read(_ socket: HomeAssistantSocket) async throws {
        for kind in ["area_registry_updated", "device_registry_updated", "entity_registry_updated"] {
            do {
                try await socket.ask("subscribe_events", ["event_type": .string(kind)]) { [weak self, weak socket] _ in
                    if let self, let socket { self.readRoomsSoon(socket) }
                }
                // Not everyone in the house may hear this. Then a new name shows the next time.
            } catch HomeAssistantError.refused {}
        }
        try await readRooms(socket)
        home.entities = [:]
        // The first news is everything there is, and that may be a lot.
        var first: CheckedContinuation<Void, Never>?
        var isHere = false
        try await socket.ask("subscribe_entities", within: 20) { [weak self] event in
            guard let self else { return }
            let matters = self.home.hear(event)
            if !isHere {
                isHere = true
                self.tell()
                first?.resume()
                first = nil
            } else if matters { self.tellSoon() }
        }
        guard !isHere, !socket.isClosed else { return }
        let alarm = Task {
            try? await Task.sleep(for: .seconds(10))
            first?.resume()
            first = nil
        }
        await withCheckedContinuation { first = $0 }
        alarm.cancel()
        if !isHere { throw HomeAssistantError.late }
    }

    /// Someone who renames a room causes a whole series of these.
    private func readRoomsSoon(_ socket: HomeAssistantSocket) {
        reading?.cancel()
        reading = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.5))
            guard !Task.isCancelled else { return }
            try? await self?.readRooms(socket)
            self?.tell()
        }
    }

    private func readRooms(_ socket: HomeAssistantSocket) async throws {
        let areas = try await socket.ask("config/area_registry/list", within: 20)
        let devices = try await socket.ask("config/device_registry/list", within: 20)
        let entries = try await socket.ask("config/entity_registry/list_for_display", within: 20)
        home.read(areas: areas, devices: devices, entries: entries)
    }

    private func tell() { onHouse(home.house) }

    /// Many things may change at once, such as with a scene.
    private func tellSoon() {
        guard !isTelling else { return }
        isTelling = true
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.04))
            self?.isTelling = false
            self?.tell()
        }
    }

    // MARK: Orders

    func send(_ order: HouseOrder, to device: String) async throws {
        let socket = try await ready()
        guard let entity = home.entities[device] else { throw HouseError(text: tr("This is no longer in Home Assistant.", "Dit staat niet meer in Home Assistant.")) }
        if case .locked = order, HomeAssistant.needsCode(entity) {
            throw HouseError(text: tr("\(entity.name) asks for a code. Use Home Assistant itself.", "\(entity.name) vraagt een code. Gebruik Home Assistant zelf."))
        }
        guard let call = HomeAssistant.call(order, for: entity) else { throw HouseError(text: tr("\(entity.name) cannot do this.", "\(entity.name) kan dit niet.")) }
        try await make(call, on: device, socket)
    }

    func run(_ id: String) async throws {
        try await make(HomeCall(String(id.prefix { $0 != "." }), "turn_on"), on: id, try await ready())
    }

    private func make(_ call: HomeCall, on entity: String, _ socket: HomeAssistantSocket) async throws {
        do {
            try await socket.ask("call_service", ["domain": .string(call.domain), "service": .string(call.service),
                                                  "service_data": .object(call.data), "target": ["entity_id": .string(entity)]])
        } catch { throw HouseError(text: (home.entities[entity]?.name ?? entity) + ": " + HomeAssistantError.text(error)) }
    }

    /// Whoever clicks right after opening does not have to wait and click again.
    private func ready() async throws -> HomeAssistantSocket {
        if state == .connecting {
            let id = UUID(), alarm = Task { [weak self, patience] in
                try? await Task.sleep(for: .seconds(patience))
                self?.untilReady.removeValue(forKey: id)?.resume(returning: false)
            }
            _ = await withCheckedContinuation { untilReady[id] = $0 }
            alarm.cancel()
        }
        guard state == .ready, let socket, !socket.isClosed else { throw HouseError(text: tr("No connection with Home Assistant.", "Geen verbinding met Home Assistant.")) }
        return socket
    }

    private func tellWaiting() {
        guard state != .connecting else { return }
        let all = untilReady
        untilReady = [:]
        all.values.forEach { $0.resume(returning: state == .ready) }
    }
}
