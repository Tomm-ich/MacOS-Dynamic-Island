import EilandCore
import Foundation
import Network

/// With this Eiland gets in. It comes from Home Assistant itself, after someone signed in there.
struct HomeAssistantKey: Codable, Equatable, Sendable {
    var address: URL
    /// As whom Eiland signed in. Home Assistant wants to hear the same name every time.
    var client: String
    var refresh: String
}

/// The part of Home Assistant that hands out keys.
struct HomeAssistantAccess: Sendable {
    struct Token: Sendable {
        var access: String
        var refresh: String?
        var expires: Date
    }

    var address: URL
    var session: URLSession

    /// Keeps nothing on this Mac: no cookies, and no answers.
    static func makeSession() -> URLSession {
        let settings = URLSessionConfiguration.ephemeral
        settings.timeoutIntervalForRequest = 12
        settings.waitsForConnectivity = false
        return URLSession(configuration: settings)
    }

    /// Whether Home Assistant is really there, and at which address. It may send us on to the same one with a certificate.
    func check() async throws -> URL {
        var request = URLRequest(url: address.appending(path: "manifest.json"))
        request.timeoutInterval = 8
        let (data, response) = try await session.data(for: request)
        guard let name = JSONValue(data: data)?["name"]?.string, name.localizedCaseInsensitiveContains("Home Assistant") else { throw HomeAssistantError.somethingElse }
        guard let end = response.url, end.host() == address.host(), end.scheme == "https", address.scheme == "http",
              case .success(let safe) = HomeAssistantAddress.parse(end.absoluteString) else { return address }
        return safe
    }

    func page(client: String, state: String) -> URL? {
        var parts = URLComponents(url: address.appending(path: "auth/authorize"), resolvingAgainstBaseURL: false)
        parts?.queryItems = [URLQueryItem(name: "response_type", value: "code"), URLQueryItem(name: "client_id", value: client),
                             URLQueryItem(name: "redirect_uri", value: client), URLQueryItem(name: "state", value: state)]
        return parts?.url
    }

    func token(code: String, client: String) async throws -> Token { try await token(["grant_type": "authorization_code", "code": code, "client_id": client]) }
    func token(_ key: HomeAssistantKey) async throws -> Token { try await token(["grant_type": "refresh_token", "refresh_token": key.refresh, "client_id": key.client]) }

    /// Whoever signs out here is signed out there too.
    func signOut(_ key: HomeAssistantKey) async { _ = try? await post("auth/revoke", ["token": key.refresh]) }

    private func token(_ form: [String: String]) async throws -> Token {
        let (data, status) = try await post("auth/token", form)
        guard status == 200, let answer = JSONValue(data: data), let access = answer["access_token"]?.string else {
            if [400, 401, 403].contains(status) { throw HomeAssistantError.refusedKey }
            throw HomeAssistantError.refused(tr("Home Assistant answered with error \(status).", "Home Assistant antwoordde met fout \(status)."))
        }
        return Token(access: access, refresh: answer["refresh_token"]?.string, expires: Date(timeIntervalSinceNow: answer["expires_in"]?.number ?? 1800))
    }

    private func post(_ path: String, _ form: [String: String]) async throws -> (Data, Int) {
        var request = URLRequest(url: address.appending(path: path))
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        let fields = form.map { $0.key + "=" + ($0.value.addingPercentEncoding(withAllowedCharacters: safe) ?? "") }
        request.httpBody = Data(fields.joined(separator: "&").utf8)
        let (data, response) = try await session.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}

/// Signing in happens in the browser of the user, on the page of Home Assistant itself. Eiland never sees a password. When it
/// is done, the browser comes back to a door on this Mac that only this Mac can reach.
@MainActor
final class HomeAssistantLogin {
    private var listener: NWListener?
    private var coming: CheckedContinuation<String, Error>?
    private var state = ""
    private var alarm: Task<Void, Never>?

    /// - Parameter open: shows the page in the browser.
    func run(_ address: URL, session: URLSession, patience: Double = 600, open: @escaping (URL) -> Void) async throws -> HomeAssistantKey {
        let access = HomeAssistantAccess(address: try await HomeAssistantAccess(address: address, session: session).check(), session: session)
        try Task.checkCancellation()
        let door = try await openDoor(), client = "http://127.0.0.1:\(door)/"
        defer { close() }
        state = UUID().uuidString
        guard let page = access.page(client: client, state: state) else { throw HomeAssistantError.somethingElse }
        let code = try await code(from: page, patience: patience, open: open)
        guard let refresh = try await access.token(code: code, client: client).refresh else { throw HomeAssistantError.refusedKey }
        return HomeAssistantKey(address: access.address, client: client, refresh: refresh)
    }

    /// Waits until the browser is back.
    private func code(from page: URL, patience: Double, open: @escaping (URL) -> Void) async throws -> String {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
                guard !Task.isCancelled else { return continuation.resume(throwing: CancellationError()) }
                coming = continuation
                alarm = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(patience))
                    if !Task.isCancelled { self?.finish(.failure(HomeAssistantError.late)) }
                }
                open(page)
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.finish(.failure(CancellationError())) }
        }
    }

    private func finish(_ result: Result<String, Error>) {
        alarm?.cancel()
        coming?.resume(with: result)
        coming = nil
    }

    private func close() {
        alarm?.cancel()
        listener?.cancel()
        listener = nil
    }

    /// Returns the number of the door.
    private func openDoor() async throws -> UInt16 {
        let settings = NWParameters.tcp
        settings.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: settings)
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in MainActor.assumeIsolated { self?.greet(connection) } }
        return try await withCheckedThrowingContinuation { continuation in
            var waiting: CheckedContinuation<UInt16, Error>? = continuation
            listener.stateUpdateHandler = { [weak listener] state in
                MainActor.assumeIsolated {
                    switch state {
                    case .ready: waiting?.resume(returning: listener?.port?.rawValue ?? 0)
                    case .failed(let error): waiting?.resume(throwing: error)
                    case .cancelled: waiting?.resume(throwing: CancellationError())
                    default: return
                    }
                    waiting = nil
                }
            }
            listener.start(queue: .main)
        }
    }

    private func greet(_ connection: NWConnection) {
        connection.start(queue: .main)
        read(connection, Data())
    }

    private func read(_ connection: NWConnection, _ before: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, isDone, error in
            MainActor.assumeIsolated {
                let all = before + (data ?? Data())
                guard let self, error == nil, all.count < 16384 else { return connection.cancel() }
                guard let end = all.firstRange(of: Data("\r\n".utf8)) else { return isDone ? connection.cancel() : self.read(connection, all) }
                self.answer(connection, String(decoding: all[..<end.lowerBound], as: UTF8.self))
            }
        }
    }

    /// Only for a browser that comes back with the word that was given to it.
    private func answer(_ connection: NWConnection, _ line: String) {
        let words = line.split(separator: " ")
        let items = words.count > 1 && words[0] == "GET" ? URLComponents(string: String(words[1]))?.queryItems ?? [] : []
        func item(_ name: String) -> String? { items.first { $0.name == name }?.value }
        let code = item("state") == state ? item("code") : nil
        let text = code == nil ? tr("Nothing to see here.", "Hier is niets te zien.") : tr("Eiland is connected. You can close this tab.", "Eiland is verbonden. Je kunt dit tabblad sluiten.")
        let page = """
        <!DOCTYPE html><html lang="\(tr("en", "nl"))"><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Eiland</title>\
        <style>body{margin:0;min-height:100vh;display:grid;place-items:center;background:#000;color:#f5f5f7;font:600 21px -apple-system,system-ui,sans-serif;text-align:center}\
        p{padding:18px 32px;border-radius:999px;background:#1c1c1e;margin:24px}</style><p>\(text)</p></html>
        """
        let head = "HTTP/1.1 \(code == nil ? "404 Not Found" : "200 OK")\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(page.utf8.count)\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\n"
        connection.send(content: Data((head + page).utf8), contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
            MainActor.assumeIsolated {
                connection.cancel()
                if let code { self.finish(.success(code)) }
            }
        })
    }
}

/// Looks for Home Assistant in the user's own network, so that nobody has to know its address.
@MainActor
final class HomeAssistantFinder {
    struct Found: Equatable { var name: String, address: URL }
    var onFound: (Found) -> Void = { _ in }
    private var browser: NWBrowser?

    func start() {
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_home-assistant._tcp", domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in MainActor.assumeIsolated { results.forEach { self?.read($0) } } }
        browser.start(queue: .main)
        self.browser = browser
    }

    func stop() {
        browser?.cancel()
        browser = nil
    }

    private func read(_ result: NWBrowser.Result) {
        guard case .service(let service, _, _, _) = result.endpoint, case .bonjour(let record) = result.metadata else { return }
        Self.found(service, record.dictionary).map(onFound)
    }

    /// Its address at home comes first. Not every Home Assistant tells it.
    nonisolated static func found(_ service: String, _ fields: [String: String]) -> Found? {
        for key in ["internal_url", "base_url"] {
            if let text = fields[key], !text.isEmpty, case .success(let address) = HomeAssistantAddress.parse(text) {
                return Found(name: fields["location_name"] ?? service, address: address)
            }
        }
        return nil
    }
}
