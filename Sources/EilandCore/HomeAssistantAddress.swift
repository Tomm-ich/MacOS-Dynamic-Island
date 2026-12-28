import Foundation

/// Makes an address of what someone types, and sees to it that nobody can read along with how they sign in.
public enum HomeAssistantAddress {
    public enum Problem: Error, Equatable {
        case empty, invalid, insecure

        public var text: String {
            switch self {
            case .empty: tr("Type the address of your Home Assistant.", "Typ het adres van je Home Assistant.")
            case .invalid: tr("This is not an address. Try homeassistant.local or 192.168.1.20.", "Dit is geen adres. Probeer homeassistant.local of 192.168.1.20.")
            case .insecure: tr("Outside your own network the address has to begin with https://, or others could read along.",
                               "Buiten je eigen netwerk moet het adres met https:// beginnen, anders kunnen anderen meelezen.")
            }
        }
    }

    public static func parse(_ text: String) -> Result<URL, Problem> {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .failure(.empty) }
        let says = text.contains("://")
        guard var parts = URLComponents(string: says ? text : "http://" + text), let host = parts.host?.lowercased(), !host.isEmpty, !host.contains(" "),
              let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme) else { return .failure(.invalid) }
        let atHome = isAtHome(host)
        parts.scheme = says ? scheme : atHome ? "http" : "https"
        if !says, atHome, parts.port == nil { parts.port = 8123 }
        if parts.scheme == "http", !atHome { return .failure(.insecure) }
        (parts.host, parts.user, parts.password, parts.path, parts.query, parts.fragment) = (host, nil, nil, "", nil, nil)
        return parts.url.map { .success($0) } ?? .failure(.invalid)
    }

    /// In the user's own network, where it is normal that there is no certificate.
    public static func isAtHome(_ host: String) -> Bool {
        let host = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if host.contains(":") { return host == "::1" || ["fe80:", "fc", "fd"].contains { host.hasPrefix($0) } }
        let numbers = host.split(separator: ".", omittingEmptySubsequences: false).map { UInt8($0) }
        if numbers.count == 4, let a = numbers[0], let b = numbers[1], numbers[2] != nil, numbers[3] != nil {
            switch (a, b) {
            case (10, _), (127, _), (192, 168), (169, 254), (172, 16...31): return true
            default: return false
            }
        }
        if !host.contains(".") { return true }
        return host.hasSuffix(".local") || namesAtHome.contains { host.hasSuffix("." + $0) }
    }

    /// Names that routers give out, and that of Tailscale, which has a lock of its own on everything. macOS allows what is not
    /// secure only for the ones that are in the Info.plist too.
    public static let namesAtHome = ["lan", "home", "internal", "home.arpa", "localdomain", "fritz.box", "ts.net"]

    public static func webSocket(_ address: URL) -> URL? {
        var parts = URLComponents(url: address, resolvingAgainstBaseURL: false)
        parts?.scheme = address.scheme == "https" ? "wss" : "ws"
        parts?.path = "/api/websocket"
        return parts?.url
    }
}
