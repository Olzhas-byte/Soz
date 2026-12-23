import SwiftData
import SwiftUI
import FactoryDesign

struct TaskSettingsView: View {
    @Environment(\.theme) private var theme
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var engine: TaskEngine
    @EnvironmentObject private var reminders: TaskReminders

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: theme.spacing) {
                if engine.isEnabled {
                    Toggle(isOn: $engine.isAutomatic) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Find tasks in new recordings")
                                .font(theme.font(.body))
                            Text("When this is off, use “Find tasks” inside a recording.")
                                .font(theme.font(.footnote))
                                .foregroundStyle(theme.textSecondary)
                        }
                    }
                    .tint(theme.accent)
                    .factoryCard()
                } else {
                    TaskConsentCard()
                }

                VStack(alignment: .leading, spacing: 20) {
                    ReminderToggle(kind: .notifications, title: "Reminders", text: "A notification when a task is due. If only the day is known, it comes in the morning.")
                    if reminders.enabled.contains(.notifications) {
                        Picker("Tasks with an hour", selection: $reminders.minutesBefore) {
                            Text("On time").tag(0)
                            Text("10 minutes before").tag(10)
                            Text("30 minutes before").tag(30)
                            Text("An hour before").tag(60)
                        }
                        .font(theme.font(.body))
                        .tint(theme.accent)
                    }
                    if TaskReminders.hasAlarms {
                        ReminderToggle(kind: .alarms, title: "Alarm", text: "Say “wake me up at seven”, and Soz sets an alarm. It rings in silent mode too.")
                    }
                    ReminderToggle(kind: .calendar, title: "Calendar", text: "Tasks with a date appear in your calendar and move when you change them. Soz touches only its own events.")
                }
                .factoryCard()

                if engine.isEnabled {
                    Text("Tasks are found by AI: the text of the recording is sent to a server. AI can make mistakes, so check important tasks.")
                        .font(theme.font(.footnote))
                        .foregroundStyle(theme.textSecondary)
                    Button("Stop sending text") {
                        engine.turnOff(in: context)
                    }
                    .buttonStyle(.factorySecondary)
                }
            }
            .padding(24)
        }
        .factoryScreen()
        .navigationTitle("Tasks")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Says that the text goes to a server and to an AI service, and asks to allow it.
struct TaskConsentCard: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var engine: TaskEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Sorting into tasks")
                .font(theme.font(.headline))
            Text("AI reads the text of a recording and picks out what to do, when and for which list.")
                .font(theme.font(.footnote))
                .foregroundStyle(theme.textSecondary)
            Text("For this the text is sent over the internet to the Soz server and on to Claude, an AI service by Anthropic. The sound stays on this iPhone. Soz will read the 5 latest recordings and every new one.")
                .font(theme.font(.footnote))
                .foregroundStyle(theme.textPrimary)
            if let url = AppContent.config.privacyPolicyURL {
                Link("Privacy Policy", destination: url)
                    .font(theme.font(.footnote))
                    .tint(theme.accent)
            }
            Button("Allow and turn on") { engine.turnOn() }
                .buttonStyle(.factoryPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .factoryCard()
    }
}
