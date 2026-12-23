import Foundation
import Network

/// Tells if there is internet, and if it comes through the mobile network or a shared phone.
enum Connection {
    static let restored = Notification.Name("Connection.restored")

    private static let monitor: NWPathMonitor = {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in
            guard path.status == .satisfied else { return }
            DispatchQueue.main.async { NotificationCenter.default.post(name: restored, object: nil) }
        }
        monitor.start(queue: .global(qos: .utility))
        return monitor
    }()

    /// Called at launch: the first answer takes a moment.
    static func watch() {
        _ = monitor
    }

    static var isMobile: Bool {
        monitor.currentPath.isExpensive
    }

    static var isOnline: Bool {
        monitor.currentPath.status == .satisfied
    }
}
