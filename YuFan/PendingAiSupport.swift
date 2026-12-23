import Foundation
import Network

/// Lightweight reachability observer used only to decide whether a text AI request can start
/// now or should be queued. Actual request failures are also checked for URLError.
final class NetworkMonitor {
    static let shared = NetworkMonitor()
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "yufan.network.monitor")
    private let lock = NSLock()
    private var online = false
    var onChange: ((Bool) -> Void)? {
        didSet {
            guard let callback = onChange else { return }
            lock.lock()
            let current = online
            lock.unlock()
            DispatchQueue.main.async { callback(current) }
        }
    }

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self = self else { return }
            let ok = path.status == .satisfied
            self.lock.lock()
            let changed = self.online != ok
            self.online = ok
            self.lock.unlock()
            if changed { DispatchQueue.main.async { self.onChange?(ok) } }
        }
        monitor.start(queue: queue)
    }

    var isOnline: Bool {
        lock.lock(); defer { lock.unlock() }
        return online
    }
}
