import AppKit
import CoreWLAN
import EilandCore
import Network

/// Notices that Wi-Fi goes off, that the internet is gone, and that it goes through a phone. It never asks which
/// network it is, so it needs no permission.
@MainActor
final class NetworkMonitor {
    var onNews: (NetworkWatch.News) -> Void = { _ in }
    private var watch = NetworkWatch()
    private var path: NWPathMonitor?
    private let wifi = WiFiPower()
    private var checking: Task<Void, Never>?
    private var observers: [Any] = []

    func start() {
        guard path == nil else { return }
        let center = NSWorkspace.shared.notificationCenter
        observers = [
            center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.change { $0.fellAsleep(Date()); return nil } }
            },
            center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.change { $0.woke(Date()); return nil } }
            },
        ]
        wifi.onChange = { [weak self] on in self?.change { $0.wifi(on: on, now: Date()) } }
        wifi.start()
        let path = NWPathMonitor()
        path.pathUpdateHandler = { [weak self] new in
            let online = new.status == .satisfied, shared = new.isExpensive
            MainActor.assumeIsolated { self?.change { $0.path(online: online, shared: shared, now: Date()) } }
        }
        path.start(queue: .main)
        self.path = path
    }

    private func change(_ edit: (inout NetworkWatch) -> NetworkWatch.News?) {
        if let news = edit(&watch) { onNews(news) }
        checking?.cancel()
        guard let next = watch.next, next < .distantFuture else { return }
        checking = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, next.timeIntervalSinceNow) + 0.05))
            guard !Task.isCancelled else { return }
            self?.change { $0.check(Date()) }
        }
    }
}

/// CoreWLAN tells it on a thread of its own.
private final class WiFiPower: NSObject, CWEventDelegate, @unchecked Sendable {
    @MainActor var onChange: (Bool) -> Void = { _ in }

    @MainActor func start() {
        // A Mac without Wi-Fi has nothing to tell.
        guard let on = CWWiFiClient.shared().interface()?.powerOn() else { return }
        onChange(on)
        CWWiFiClient.shared().delegate = self
        try? CWWiFiClient.shared().startMonitoringEvent(with: .powerDidChange)
    }

    func powerStateDidChangeForWiFiInterface(withName interfaceName: String) {
        DispatchQueue.main.async {
            guard let on = CWWiFiClient.shared().interface(withName: interfaceName)?.powerOn() else { return }
            MainActor.assumeIsolated { self.onChange(on) }
        }
    }
}
