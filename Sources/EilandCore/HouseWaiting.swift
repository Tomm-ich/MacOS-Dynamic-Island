import Foundation

/// What was asked, and is not confirmed by the accessory yet.
///
/// Without this a slider would jump back: for a moment the accessory still tells its old value. So what was asked lies on top
/// of that, until the accessory confirms it, the order fails, or it takes too long.
public struct HouseWaiting: Sendable {
    private struct Entry: Sendable {
        var order: HouseOrder
        var ticket: Int
        /// nil as long as the order is on its way.
        var expires: Date?
    }

    public static let patience: TimeInterval = 4, patienceWhileMoving: TimeInterval = 90
    private var entries: [String: [String: Entry]] = [:]
    private var last = 0

    public init() {}
    public var isEmpty: Bool { entries.isEmpty }

    public mutating func begin(_ order: HouseOrder, for device: String) -> Int {
        last += 1
        if !order.isPassing { entries[device, default: [:]][order.slot] = Entry(order: order, ticket: last) }
        // Where it was on its way to no longer matters.
        if order == .stop { entries[device]?[order.slot] = nil }
        tidy(device)
        return last
    }

    /// The order has arrived. Now the accessory has a little time to say so.
    public mutating func arrived(_ ticket: Int, _ order: HouseOrder, for device: String, now: Date = Date()) {
        guard entries[device]?[order.slot]?.ticket == ticket else { return }
        entries[device]?[order.slot]?.expires = now.addingTimeInterval(Self.patience)
    }

    /// True when nothing newer was asked in the meantime, so that this is news.
    public mutating func failed(_ ticket: Int, _ order: HouseOrder, for device: String) -> Bool {
        guard entries[device]?[order.slot]?.ticket == ticket else { return order.isPassing }
        entries[device]?[order.slot] = nil
        tidy(device)
        return true
    }

    /// Leaves out what is confirmed, and what took too long.
    public mutating func settle(with devices: [HouseDevice], now: Date = Date()) {
        guard !entries.isEmpty else { return }
        let known = Dictionary(devices.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for (id, slots) in entries {
            guard let device = known[id] else { entries[id] = nil; continue }
            for (slot, entry) in slots {
                guard let expires = entry.expires else { continue }
                let isMoving = device.opening?.isMoving == true && now < expires.addingTimeInterval(Self.patienceWhileMoving)
                if device.reflects(entry.order) || (now >= expires && !isMoving) { entries[id]?[slot] = nil }
            }
            tidy(id)
        }
    }

    /// The accessory as it will be.
    public func over(_ device: HouseDevice) -> HouseDevice {
        guard let slots = entries[device.id] else { return device }
        var result = device
        for entry in slots.values.sorted(by: { $0.ticket < $1.ticket }) { result.apply(entry.order) }
        // A blind on its way may keep saying so, also when it is known where it will end.
        let asksWay = slots.values.contains { if case .open = $0.order { true } else { false } }
        if device.opening?.isMoving == true, !asksWay { result.opening = device.opening }
        return result
    }

    private mutating func tidy(_ device: String) { if entries[device]?.isEmpty == true { entries[device] = nil } }
}
