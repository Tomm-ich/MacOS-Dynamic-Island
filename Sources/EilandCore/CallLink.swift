import Foundation

/// The link to a video call in an event. Anyone can send you an invitation, and this gets a big green button, so only
/// the real sites count, and only the pages there that lead to a call.
public struct CallLink: Equatable {
    public enum Service: String, CaseIterable {
        case zoom = "Zoom", meet = "Google Meet", teams = "Microsoft Teams", webex = "Webex", faceTime = "FaceTime"
        case whereby = "Whereby", jitsi = "Jitsi", around = "Around"

        /// These, and what is really underneath them: acme.zoom.us, but not zoom.us.evil.com.
        var hosts: [String] {
            switch self {
            case .zoom: ["zoom.us", "zoomgov.com"]
            case .meet: ["meet.google.com"]
            case .teams: ["teams.microsoft.com", "teams.live.com", "teams.cloud.microsoft", "teams.microsoft.us"]
            case .webex: ["webex.com"]
            case .faceTime: ["facetime.apple.com"]
            case .whereby: ["whereby.com"]
            case .jitsi: ["meet.jit.si"]
            case .around: ["around.co"]
            }
        }

        /// Of its own app, with the same address behind it as on the web.
        var schemes: [String] {
            switch self {
            case .zoom: ["zoommtg", "zoomus"]
            case .teams: ["msteams"]
            case .jitsi: ["jitsi-meet", "org.jitsi.meet"]
            default: []
            }
        }

        /// An invitation also has links to phone numbers, options and help.
        func isCall(_ path: [String], app: Bool) -> Bool {
            let first = path.first ?? "", second = path.dropFirst().first ?? ""
            switch self {
            case .zoom: return app ? path == ["join"] : ["j", "my", "w", "s", "wc"].contains(first) && !second.isEmpty
            case .meet: return first == "lookup" ? !second.isEmpty : first.range(of: "^[a-z]{3}-?[a-z]{4}-?[a-z]{3}$", options: .regularExpression) != nil
            case .teams: return first == "meet" ? !second.isEmpty : first == "l" && second == "meetup-join" && path.count > 2
            case .webex:
                if first == "webappng" { return path.contains("meeting") }
                return path.last == "j.php" || (["meet", "join", "wbxmjs"].contains(first) && !second.isEmpty)
            case .faceTime: return first == "join"
            case .whereby: return path.count == 1 && !["information", "user", "org", "blog", "login", "signup", "pricing"].contains(first)
            case .jitsi: return !first.isEmpty && first != "static"
            case .around: return first == "r" && !second.isEmpty
            }
        }
    }

    public var url: URL
    public var service: Service

    /// nil for anything that is not certainly a call.
    public init?(_ text: String) {
        if let url = Self.faceTime(text) { (self.url, service) = (url, .faceTime); return }
        // A name or another port in front of the address is how a link pretends to go somewhere else.
        guard let parts = URLComponents(string: text, encodingInvalidCharacters: false), let scheme = parts.scheme?.lowercased(),
              parts.user == nil, parts.password == nil, parts.port == nil || parts.port == 443, let url = parts.url else { return nil }
        let host = parts.encodedHost?.lowercased() ?? "", path = parts.path.split(separator: "/").map(String.init)
        // A step back would lead to another page than the one that is checked here.
        guard !path.contains(".."), !path.contains(".") else { return nil }
        for service in Service.allCases {
            let app = service.schemes.contains(scheme)
            guard app || scheme == "https" else { continue }
            let known = service.hosts.contains { host == $0 || host.hasSuffix("." + $0) }
            // Teams itself also writes msteams:/l/meetup-join without a host.
            guard known || (service == .teams && app && host.isEmpty), service.isCall(path, app: app) else { continue }
            (self.url, self.service) = (url, service)
            return
        }
        return nil
    }

    /// facetime:someone@example.com, or a number.
    private static func faceTime(_ text: String) -> URL? {
        let form = "^facetime(-audio)?:(//)?(\\+?[0-9-]{5,}|[^\\s/@?#:]+@[a-z0-9.-]+)$"
        guard text.range(of: form, options: [.regularExpression, .caseInsensitive]) != nil else { return nil }
        return URL(string: text)
    }

    // MARK: Finding it

    /// In the link of an event first, then in its place, then in its notes.
    public static func find(url: URL? = nil, place: String? = nil, notes: String? = nil) -> CallLink? {
        for text in [url?.absoluteString, place, notes] {
            if let text, let link = first(in: text) { return link }
        }
        return nil
    }

    /// Whole links, so that a link inside another one never counts by itself. Many people leave out the https://.
    private static let anyLink: NSRegularExpression? = {
        let schemes = (["https", "facetime", "facetime-audio"] + Service.allCases.flatMap(\.schemes)).map(NSRegularExpression.escapedPattern)
        let hosts = Service.allCases.flatMap(\.hosts).map(NSRegularExpression.escapedPattern)
        let rest = "[^\\s<>\"'\\\\\\[\\]{}|^`]+"
        let whole = "(?<![\\w+.-])(?:" + schemes.joined(separator: "|") + "):" + rest
        let bare = "(?<![\\w@./:%=&?#\\\\-])(?:[a-z0-9-]+\\.)*(?:" + hosts.joined(separator: "|") + ")/" + rest
        return try? NSRegularExpression(pattern: whole + "|" + bare, options: .caseInsensitive)
    }()

    private static func first(in text: String) -> CallLink? {
        // Some notes are web pages. And a very long story is no invitation.
        let text = String(text.prefix(50_000)).replacingOccurrences(of: "&amp;", with: "&")
        let found = anyLink?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []
        for match in found {
            guard let range = Range(match.range, in: text) else { continue }
            var link = String(text[range])
            while let last = link.last, ".,;:!?)*_".contains(last) { link.removeLast() }
            if link.range(of: "^[a-z0-9.-]+/", options: [.regularExpression, .caseInsensitive]) != nil { link = "https://" + link }
            if let call = CallLink(unwrapped(link)) { return call }
        }
        return nil
    }

    /// Outlook and Google Calendar put a link of their own around every link. What is inside has to pass the same test.
    private static func unwrapped(_ link: String) -> String {
        guard let parts = URLComponents(string: link), parts.scheme?.lowercased() == "https", parts.user == nil, let host = parts.encodedHost?.lowercased() else { return link }
        let names: [String]
        if host == "www.google.com", parts.path == "/url" { names = ["q", "url"] }
        else if host.hasSuffix(".safelinks.protection.outlook.com") { names = ["url"] }
        else { return link }
        return parts.queryItems?.first { names.contains($0.name) }?.value ?? link
    }

    /// Where it is, as people say it: the first line of an address, and never a link.
    public static func place(_ location: String?, call: CallLink?) -> String? {
        let lines = (location ?? "").components(separatedBy: CharacterSet.newlines.union(CharacterSet(charactersIn: ";")))
        let words = lines.map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty && !$0.contains("://") && first(in: $0) == nil }
        return words ?? call?.service.rawValue
    }
}
