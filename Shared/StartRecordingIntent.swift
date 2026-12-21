import AppIntents

/// Opens the app and starts recording. iOS allows the microphone only to an app
/// that is on screen, so the recording cannot start in the background.
struct StartRecordingIntent: AppIntent {
    static var title: LocalizedStringResource = "Start recording"
    static var description = IntentDescription("Opens Soz and starts recording right away.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        RecordingRequest.shared.isPending = true
        return .result()
    }
}
