import EilandCore
import Foundation

/// What can go wrong between Eiland and Home Assistant, in words that help.
enum HomeAssistantError: Error, Equatable {
    case refusedKey, closed, late, somethingElse
    case refused(String)

    static func text(_ error: Error) -> String {
        switch error {
        case HomeAssistantError.refusedKey: return tr("Home Assistant does not accept this key.", "Home Assistant accepteert deze sleutel niet.")
        case HomeAssistantError.closed: return tr("The connection was lost.", "De verbinding is weggevallen.")
        case HomeAssistantError.somethingElse: return tr("There is no Home Assistant at this address.", "Op dit adres is geen Home Assistant.")
        case HomeAssistantError.refused(let why): return why
        case HomeAssistantError.late: return tr("Home Assistant takes too long to answer.", "Home Assistant antwoordt niet op tijd.")
        case let error as HouseError: return error.text
        default: break
        }
        switch (error as? URLError)?.code {
        case .timedOut?: return text(HomeAssistantError.late)
        case .cannotFindHost?, .dnsLookupFailed?:
            return tr("This address cannot be found. Are you on the same network?", "Dit adres is niet te vinden. Zit je op hetzelfde netwerk?")
        case .cannotConnectToHost?, .networkConnectionLost?:
            return tr("Home Assistant cannot be reached. Is it on?", "Home Assistant is niet bereikbaar. Staat het aan?")
        // Also what macOS says when an app may not use the local network.
        case .notConnectedToInternet?:
            return tr("No network, or Eiland may not use it. See Privacy & Security, Local Network.", "Geen netwerk, of Eiland mag er niet bij. Zie Privacy en beveiliging, Lokaal netwerk.")
        case .serverCertificateUntrusted?, .serverCertificateHasUnknownRoot?, .serverCertificateHasBadDate?, .serverCertificateNotYetValid?, .secureConnectionFailed?:
            return tr("The certificate of this address is not right.", "Het certificaat van dit adres klopt niet.")
        default: return error.localizedDescription
        }
    }
}

/// One conversation with Home Assistant: questions, the answer that belongs to each, and news.
@MainActor
final class HomeAssistantSocket {
    private let task: URLSessionWebSocketTask
    private var last = 0
    private var waiting: [Int: CheckedContinuation<JSONValue, Error>] = [:]
    private var listeners: [Int: (JSONValue) -> Void] = [:]
    private var untilClosed: [CheckedContinuation<Void, Never>] = []
    private var loops: [Task<Void, Never>] = []
    private(set) var isClosed = false

    init(_ address: URL, session: URLSession) {
        task = session.webSocketTask(with: address)
        // A large house tells more at the start than the usual limit of 1 MB.
        task.maximumMessageSize = 64 << 20
    }

    /// Nothing can be asked before this is done.
    func signIn(_ token: String) async throws {
        task.resume()
        // By itself this kind of connection waits forever.
        var isLate = false
        let alarm = Task { [task] in
            try await Task.sleep(for: .seconds(12))
            isLate = true
            task.cancel()
        }
        defer { alarm.cancel() }
        do {
            var isIn = false
            while !isIn {
                guard let message = try await Self.receive(task) else { continue }
                switch message["type"]?.string {
                case "auth_required": try await task.send(.string(JSONValue.object(["type": "auth", "access_token": .string(token)]).text))
                case "auth_ok": isIn = true
                case "auth_invalid": throw HomeAssistantError.refusedKey
                default: throw HomeAssistantError.somethingElse
                }
            }
        } catch {
            close()
            throw isLate ? HomeAssistantError.late : error
        }
        loops = [Task { [weak self] in await self?.listen() }, Task { [weak self] in await self?.keepAlive() }]
    }

    /// - Parameter news: for a question that goes on giving answers.
    @discardableResult
    func ask(_ type: String, _ fields: [String: JSONValue] = [:], within seconds: Double = 12, news: ((JSONValue) -> Void)? = nil) async throws -> JSONValue {
        guard !isClosed else { throw HomeAssistantError.closed }
        last += 1
        let id = last
        listeners[id] = news
        var message = fields
        message["id"] = .number(Double(id))
        message["type"] = .string(type)
        let text = JSONValue.object(message).text
        let alarm = Task { [weak self] in
            try await Task.sleep(for: .seconds(seconds))
            self?.answer(id, .failure(HomeAssistantError.late))
        }
        defer { alarm.cancel() }
        return try await withCheckedThrowingContinuation { continuation in
            waiting[id] = continuation
            Task { [weak self, task] in
                do { try await task.send(.string(text)) } catch { self?.answer(id, .failure(error)) }
            }
        }
    }

    private func answer(_ id: Int, _ result: Result<JSONValue, Error>) {
        guard let continuation = waiting.removeValue(forKey: id) else { return }
        if case .failure = result { listeners[id] = nil }
        continuation.resume(with: result)
    }

    private func listen() async {
        while !isClosed {
            do {
                guard let message = try await Self.receive(task) else { continue }
                if let several = message.array { several.forEach(hear) } else { hear(message) }
            } catch { close() }
        }
    }

    private func hear(_ message: JSONValue) {
        guard let id = message["id"]?.int else { return }
        switch message["type"]?.string {
        case "result":
            let why = message["error"]?["message"]?.string ?? tr("Home Assistant said no.", "Home Assistant weigerde dit.")
            answer(id, message["success"]?.bool == true ? .success(message["result"] ?? .null) : .failure(HomeAssistantError.refused(why)))
        case "pong": answer(id, .success(.null))
        case "event": if let event = message["event"] { listeners[id]?(event) }
        default: break
        }
    }

    /// Notices that the other side is gone, also when nobody says so.
    private func keepAlive() async {
        while !isClosed {
            try? await Task.sleep(for: .seconds(25), tolerance: .seconds(5))
            if isClosed || Task.isCancelled { return }
            await check(within: 10)
        }
    }

    func check(within seconds: Double) async { do { try await ask("ping", within: seconds) } catch { close() } }

    func close() {
        guard !isClosed else { return }
        isClosed = true
        task.cancel(with: .goingAway, reason: nil)
        loops.forEach { $0.cancel() }
        listeners = [:]
        let (questions, others) = (waiting, untilClosed)
        (waiting, untilClosed) = ([:], [])
        questions.values.forEach { $0.resume(throwing: HomeAssistantError.closed) }
        others.forEach { $0.resume() }
    }

    func waitUntilClosed() async {
        guard !isClosed else { return }
        await withCheckedContinuation { untilClosed.append($0) }
    }

    /// Reads the message away from the main thread, so that a large house does not make the island stutter.
    nonisolated private static func receive(_ task: URLSessionWebSocketTask) async throws -> JSONValue? {
        switch try await task.receive() {
        case .string(let text): JSONValue(data: Data(text.utf8))
        case .data(let data): JSONValue(data: data)
        @unknown default: nil
        }
    }
}
