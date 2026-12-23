import Foundation

/// "Start recording as soon as the app is on screen": set by the widget link,
/// the Control Center button, the Action button and Siri; consumed by the list screen.
@MainActor
final class RecordingRequest: ObservableObject {
    static let shared = RecordingRequest()
    static let url = URL(string: "soz://record")!

    @Published var isPending = false
    /// A sheet that closes by itself on a request; the recorder has to wait for that.
    var isSheetOpen = false

    private init() {}

    func handle(_ url: URL) {
        if url.scheme == Self.url.scheme, url.host() == Self.url.host() {
            isPending = true
        }
    }
}
