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

                    NavigationLink {
                        TaskSettingsView()
                    } label: {
                        row("Tasks", icon: "chevron.right")
                    }

                    Label("Speech becomes text on this iPhone, and the sound is not sent anywhere. Only sorting into tasks works through AI on a server: it gets the text, if you allow it.", systemImage: "lock.fill")
                        .font(theme.font(.footnote))
                        .foregroundStyle(theme.textSecondary)
                        .factoryCard()

                    if let url = AppContent.config.privacyPolicyURL {
                        Link(destination: url) {
                            row("Privacy Policy", icon: "arrow.up.right")
                        }
                    }
                    NavigationLink {
                        LicensesView()
                    } label: {
                        row("Licenses", icon: "chevron.right")
                    }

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

    private func row(_ title: LocalizedStringKey, icon: String) -> some View {
        HStack {
            Text(title)
                .font(theme.font(.body))
                .foregroundStyle(theme.textPrimary)
            Spacer()
            Image(systemName: icon)
                .foregroundStyle(theme.textSecondary)
        }
        .factoryCard()
    }
}
