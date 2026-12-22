import AppKit
import IOKit.pwr_mgt

/// Whether someone is there to see an alert. Needs no permission: macOS only tells how long ago the last input was.
enum Presence {
    static let pause: TimeInterval = 60

    static var isAway: Bool {
        guard sinceInput > pause else { return false }
        return !isWatching(holders, front: NSWorkspace.shared.frontmostApplication?.processIdentifier) {
            NSRunningApplication(processIdentifier: $0) != nil
        }
    }

    private static var sinceInput: TimeInterval {
        guard let anything = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anything)
    }

    /// A film, a call or a presentation keeps the screen on, and then there probably is someone in front of it. A small
    /// app that does nothing else but keep the screen on says nothing about that, and neither does Eiland itself.
    static func isWatching(_ holders: [(pid: pid_t, name: String)], front: pid_t?, isApp: (pid_t) -> Bool) -> Bool {
        // A browser leaves it to a helper, which is not an app of its own.
        holders.contains { $0.pid == front || (!isApp($0.pid) && $0.name != "caffeinate" && $0.name != "powerd") }
    }

    /// Who keeps the screen on right now.
    private static var holders: [(pid: pid_t, name: String)] {
        var status: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&status) == kIOReturnSuccess, let all = status?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return [] }
        return all.compactMap { pid, assertions in
            let some = assertions.first {
                let type = $0[kIOPMAssertionTypeKey] as? String ?? ""
                return type == kIOPMAssertPreventUserIdleDisplaySleep as String || type == kIOPMAssertionTypeNoDisplaySleep as String
            }
            guard let some, pid.int32Value != getpid() else { return nil }
            return (pid.int32Value, some["Process Name"] as? String ?? "")
        }
    }
}
