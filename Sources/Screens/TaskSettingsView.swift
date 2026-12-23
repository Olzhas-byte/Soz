import SwiftUI
import FactoryDesign

struct TaskSettingsView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var engine: TaskEngine
    @State private var confirmRemoval = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: theme.spacing) {
                if engine.isInstalled {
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

                    Label(String(localized: "Model is installed:") + " " + TaskModel.sizeText, systemImage: "checkmark.seal.fill")
                        .font(theme.font(.footnote))
                        .foregroundStyle(theme.textSecondary)

                    Button("Delete the model") {
                        confirmRemoval = true
                    }
                    .buttonStyle(.factorySecondary)
                    .disabled(engine.isWorking)
                    if engine.isWorking {
                        Text("Looking for tasks…")
                            .font(theme.font(.footnote))
                            .foregroundStyle(theme.textSecondary)
                    }
                } else {
                    TaskModelCard()
                }
                Text("The model can make mistakes. Check important tasks.")
                    .font(theme.font(.footnote))
                    .foregroundStyle(theme.textSecondary)
            }
            .padding(24)
        }
        .factoryScreen()
        .navigationTitle("Tasks")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Delete the model? Your tasks will stay.", isPresented: $confirmRemoval, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                engine.remove()
            }
        }
    }
}
