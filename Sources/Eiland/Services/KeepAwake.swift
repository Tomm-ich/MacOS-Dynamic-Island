import EilandCore
import Foundation
import IOKit.pwr_mgt
import Observation

/// Keeps the Mac and its screen from going to sleep by themselves, for as long as someone chose. Ends together with the app.
@MainActor @Observable
final class KeepAwake {
    private(set) var isOn = false
    /// nil: until someone turns it off.
    private(set) var until: Date?
    @ObservationIgnored private var assertion: IOPMAssertionID?
    @ObservationIgnored private var timer: Timer?

    /// Replaceable, because a test must not keep the Mac of someone else awake.
    @ObservationIgnored var hold: (TimeInterval?) -> IOPMAssertionID? = { seconds in
        var id = IOPMAssertionID(0)
        var properties: [String: Any] = [kIOPMAssertionTypeKey: kIOPMAssertPreventUserIdleDisplaySleep, kIOPMAssertionNameKey: "Eiland: Keep Awake",
                                         kIOPMAssertionLevelKey: kIOPMAssertionLevelOn]
        // Should Eiland get stuck, macOS itself still ends it in time.
        if let seconds { properties[kIOPMAssertionTimeoutKey] = seconds }
        return IOPMAssertionCreateWithProperties(properties as CFDictionary, &id) == kIOReturnSuccess ? id : nil
    }
    @ObservationIgnored var letGo: (IOPMAssertionID) -> Void = { IOPMAssertionRelease($0) }

    @discardableResult
    func start(for seconds: TimeInterval?) -> Bool {
        stop()
        assertion = hold(seconds)
        guard assertion != nil else { return false }
        (isOn, until) = (true, seconds.map { Date(timeIntervalSinceNow: $0) })
        if let until {
            let timer = Timer(fire: until, interval: 0, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.stop() } }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
        return true
    }

    func stop() {
        timer?.invalidate()
        if let assertion { letGo(assertion) }
        (assertion, timer, until, isOn) = (nil, nil, nil, false)
    }

    var text: String {
        guard let until else { return tr("Kept awake", "Blijft wakker") }
        let time = until.formatted(date: .omitted, time: .shortened)
        return tr("Awake until \(time)", "Wakker tot \(time)")
    }
}
