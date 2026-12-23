import Network

/// Tells if the internet comes through the mobile network or a shared phone.
enum Connection {
    private static let monitor: NWPathMonitor = {
        let monitor = NWPathMonitor()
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
}
