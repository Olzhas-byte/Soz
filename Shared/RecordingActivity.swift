import ActivityKit
import AppIntents
import Foundation

/// The recording on the Lock Screen and in the Dynamic Island.
struct RecordingActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        enum Phase: String, Codable {
            case recording
            /// A call or another app has the microphone.
            case paused
            /// "Go on" was tapped, but iOS did not give the microphone back.
            case stillBusy
            case noSpace
        }

        var phase: Phase
        /// How much is recorded, and since when the clock would have been running without pauses.
        var elapsed: TimeInterval
        var start: Date
    }

    /// Removes what a closed app has left behind.
    static func endAll() async {
        for activity in Activity<RecordingActivity>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}

/// What the buttons on the Lock Screen do. The app fills it in while it records; the buttons run inside the app.
@MainActor
enum RecordingControls {
    static var stop: (() -> Void)?
    static var goOn: (() async -> Void)?
}

struct StopRecordingIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Stop recording"
    static var isDiscoverable: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        RecordingControls.stop?()
        await RecordingActivity.endAll()
        return .result()
    }
}

struct GoOnRecordingIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Go on recording"
    static var isDiscoverable: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        await goOnRecording()
        return .result()
    }
}

/// From iOS 18 on, the system is told that this button turns on the microphone.
@available(iOS 18.0, *)
struct GoOnRecordingAudioIntent: AudioRecordingIntent, LiveActivityIntent {
    static var title: LocalizedStringResource = "Go on recording"
    static var isDiscoverable: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        await goOnRecording()
        return .result()
    }
}

@MainActor
private func goOnRecording() async {
    if let goOn = RecordingControls.goOn {
        await goOn()
    } else {
        // The app was closed in the meantime; what was recorded comes back when it opens.
        await RecordingActivity.endAll()
    }
}
