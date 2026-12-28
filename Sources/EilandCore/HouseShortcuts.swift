import Foundation

/// Apple Home lets only apps from the App Store in. Shortcuts may, so a folder with shortcuts becomes a row of tiles.
public enum HouseShortcuts {
    public struct Item: Equatable, Sendable {
        public var id: String
        public var name: String
        public init(id: String, name: String) { (self.id, self.name) = (id, name) }
    }

    /// The name of the folder. A house may have any name, but this app has only one.
    public static let folder = "Eiland"

    /// One on every line, with its number at the end between brackets. The name can have brackets too.
    public static func list(_ output: String) -> [Item] {
        output.split(whereSeparator: \.isNewline).compactMap { line in
            guard line.last == ")", let open = line.lastIndex(of: "(") else { return nil }
            let id = String(line[line.index(after: open)...].dropLast()), name = line[..<open].trimmingCharacters(in: .whitespaces)
            return UUID(uuidString: id) == nil || name.isEmpty ? nil : Item(id: id, name: name)
        }
    }

    /// Asked for a folder that does not exist, macOS lists every shortcut there is. So the folder has to be there first.
    public static func folder(in output: String) -> Item? {
        list(output).first { $0.name.compare(folder, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
    }

    /// What a shortcut says when it is done.
    public enum Answer: Equatable, Sendable { case on, off, text(String), nothing }

    public static func answer(_ output: String) -> Answer {
        let text = output.trimmingCharacters(in: .whitespacesAndNewlines)
        switch text.lowercased() {
        case "": return .nothing
        case "on", "aan", "yes", "ja", "true", "1": return .on
        case "off", "uit", "no", "nee", "false", "0": return .off
        default:
            // A whole page of words does not fit on a tile, and says nothing about an accessory.
            guard text.count <= 40, !text.contains(where: \.isNewline) else { return .nothing }
            return .text(text)
        }
    }
}
