import AppIntents

/// Makes "Start recording" available to the Shortcuts app, the Action button and Siri without setup.
struct SozShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartRecordingIntent(),
            phrases: [
                "Record in \(.applicationName)",
                "Start recording in \(.applicationName)",
            ],
            shortTitle: "Start recording",
            systemImageName: "mic.fill"
        )
    }
}
