import Foundation

/// One of the words above the tiles.
public enum HouseTab: Hashable, Sendable { case all, scenes, room(String) }

/// Which tiles show, and in what order.
public struct HouseList: Equatable, Sendable {
    public struct Section: Equatable, Identifiable, Sendable {
        public var id: String
        /// nil when it is clear what this is.
        public var title: String?
        public var scenes: [HouseScene] = []
        public var devices: [HouseDevice] = []
        public var count: Int { scenes.count + devices.count }
    }

    /// As many scenes as fit beside each other. For more there is a word of its own.
    public static let columns = 3

    public var tabs: [HouseTab]
    public var sections: [Section]

    public init(_ house: House, tab: HouseTab, favorites: [String]) {
        let used = Set(house.devices.compactMap(\.room)), rooms = house.rooms.filter { used.contains($0.id) }
        tabs = [.all] + (house.scenes.count > Self.columns ? [.scenes] : []) + (rooms.count > 1 ? rooms.map { .room($0.id) } : [])
        sections = []
        switch tabs.contains(tab) ? tab : .all {
        case .scenes: sections = [Section(id: "scenes", scenes: house.scenes)]
        case .room(let id): sections = [Section(id: id, devices: house.devices.filter { $0.room == id })]
        case .all:
            if !house.scenes.isEmpty { sections.append(Section(id: "scenes", scenes: Array(house.scenes.prefix(Self.columns)))) }
            let known = Dictionary(house.devices.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let first = favorites.compactMap { known[$0] }, isFirst = Set(first.map(\.id))
            if !first.isEmpty { sections.append(Section(id: "favorites", title: tr("Favorites", "Favorieten"), devices: Self.named(first, in: rooms))) }
            for room in rooms {
                // Sensors have nothing to press, so they stay in their own room.
                let devices = house.devices.filter { $0.room == room.id && !isFirst.contains($0.id) && (rooms.count == 1 || !$0.isSensor) }
                if !devices.isEmpty { sections.append(Section(id: room.id, title: rooms.count > 1 ? room.name : nil, devices: devices)) }
            }
            let loose = house.devices.filter { $0.room == nil && !isFirst.contains($0.id) }
            if !loose.isEmpty { sections.append(Section(id: "loose", devices: loose)) }
        }
    }

    /// Outside its room "Lamp" alone may be any of them.
    private static func named(_ devices: [HouseDevice], in rooms: [HouseRoom]) -> [HouseDevice] {
        let twice = Dictionary(grouping: devices, by: \.name).filter { $0.value.count > 1 }
        return devices.map { device in
            guard twice[device.name] != nil, let room = rooms.first(where: { $0.id == device.room }) else { return device }
            var device = device
            device.name = room.name + " " + device.name
            return device
        }
    }
}
