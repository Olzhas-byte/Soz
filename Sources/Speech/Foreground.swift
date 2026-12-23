import UIKit

/// iOS takes the graphics chip away from apps in the background. The engines notice it late: the piece in work
/// may come out as nonsense without an error, and an engine that has failed once fails ever after.
/// So a piece during which the app was left is thrown away together with its engine.
@MainActor
enum Foreground {
    struct Left: Error {}

    /// How many times the app went to the background.
    private(set) static var departures = 0
    private static var observer: NSObjectProtocol?

    static func watch() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { departures += 1 }
        }
    }

    static var isNow: Bool {
        UIApplication.shared.applicationState != .background
    }

    /// Throws if the app has been in the background since `departures` was read.
    static func check(since departures: Int) throws {
        guard isNow, departures == Self.departures else { throw Left() }
    }
}
