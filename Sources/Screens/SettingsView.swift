import SwiftUI
import FactoryCore
import FactoryDesign

struct SettingsView: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var engine: SpeechEngine

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: theme.spacing) {
                    NavigationLink {
                        LanguageSetupView(isFirstRun: false, onDone: {})
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Languages and model")
                                    .font(theme.font(.body))
                                    .foregroundStyle(theme.textPrimary)
                                Text(engine.languagesSummary)
                                    .font(theme.font(.footnote))
                                    .foregroundStyle(theme.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(theme.textSecondary)
                        }
                        .factoryCard()
                    }

                    Label("Recordings and text stay on this iPhone. Nothing is sent anywhere.", systemImage: "lock.fill")
                        .font(theme.font(.footnote))
                        .foregroundStyle(theme.textSecondary)
                        .factoryCard()

                    Text(String(localized: "Version") + " " + AppConfig.versionString)
                        .font(theme.font(.footnote))
                        .foregroundStyle(theme.textSecondary)
                        .frame(maxWidth: .infinity)
                }
                .padding(24)
            }
            .factoryScreen()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
