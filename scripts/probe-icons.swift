import AppKit
import EilandCore

// Shows on this Mac how menu bar icons make room, with the real code of the app and without the app itself:
//   swift build && scripts/probe-icons.sh [seconds per step]
// All distances are from the right edge of the notch, or from the middle of a screen without one.

@MainActor
final class Probe {
    let room = MenuBarRoom()
    let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens[0]
    var need: IconNeed?
    let start = Date()
    var notch: CGFloat { (screen.auxiliaryTopRightArea?.minX ?? screen.frame.midX) - screen.frame.midX }

    func say(_ text: String) { print(String(format: "%5.2f s  ", Date().timeIntervalSince(start)) + text); fflush(stdout) }

    func want(_ name: String, _ need: IconNeed?, for seconds: Double) async {
        self.need = need
        say(name)
        room.needChanged()
        try? await Task.sleep(for: .seconds(seconds))
    }

    func run(_ seconds: Double) async {
        room.screen = { [screen] in screen }
        room.need = { [weak self] in self?.need }
        room.onChange = { [weak self] in guard let self else { return }; self.say(String(format: "         free: %.1f pt", $0 - self.notch)) }
        say("at rest")
        room.start()
        try? await Task.sleep(for: .seconds(0.6))
        // A notch hides what does not fit beside it. Beside a loose island the room has to go on to its left end.
        func need(_ right: CGFloat, open: Bool = false) -> IconNeed {
            IconNeed(right: right, left: notch > 0 ? -notch : right, coversButton: open)
        }
        await want("one side, 46 pt", need(notch + 46), for: seconds)
        await want("open, 372 pt wide", need(190, open: true), for: seconds)
        await want("one side and a circle, 81 pt", need(notch + 81), for: seconds)
        await want("nothing", nil, for: 2.2)
        await want("one side and a circle again", need(notch + 81), for: seconds)
        await want("nothing", nil, for: 2.2)
        say("done")
        exit(0)
    }
}

MainActor.assumeIsolated {
    NSApplication.shared.setActivationPolicy(.accessory)
    let probe = Probe()
    // Whatever happens, no icon stays away for long.
    Thread.detachNewThread { Thread.sleep(forTimeInterval: 30); _exit(1) }
    let seconds = CommandLine.arguments.dropFirst().first.flatMap(Double.init) ?? 1
    Task { await probe.run(seconds) }
    withExtendedLifetime(probe) { NSApplication.shared.run() }
}
