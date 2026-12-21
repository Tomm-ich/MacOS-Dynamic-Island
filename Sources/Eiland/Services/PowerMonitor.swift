import Foundation
import IOKit.ps
import Observation

@MainActor @Observable
final class PowerMonitor {
    struct Reading: Equatable {
        var level: Int
        var pluggedIn: Bool
        var charging: Bool
    }

    /// nil on a Mac without a battery.
    private(set) var reading: Reading?
    @ObservationIgnored var onPlugChange: (Reading) -> Void = { _ in }
    @ObservationIgnored var onLow: (Int) -> Void = { _ in }
    @ObservationIgnored private var source: CFRunLoopSource?

    func start() {
        reading = Self.read()
        let context = Unmanaged.passUnretained(self).toOpaque()
        source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.update() }
        }, context)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
    }

    private func update() {
        guard let new = Self.read(), new != reading else { return }
        let old = reading
        reading = new
        guard let old else { return }
        if old.pluggedIn != new.pluggedIn {
            // macOS needs a moment before it reports whether it is really charging.
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(1))
                guard let self, let now = Self.read(), now.pluggedIn == new.pluggedIn else { return }
                self.reading = now
                self.onPlugChange(now)
            }
        } else if !new.pluggedIn, let mark = [10, 20].first(where: { new.level <= $0 && old.level > $0 }) {
            onLow(min(mark, new.level))
        }
    }

    private static func read() -> Reading? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for item in list {
            guard let d = IOPSGetPowerSourceDescription(info, item)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = d[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = d[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }
            return Reading(level: Int((Double(current) / Double(maximum) * 100).rounded()),
                           pluggedIn: d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
                           charging: d[kIOPSIsChargingKey] as? Bool ?? false)
        }
        return nil
    }
}
