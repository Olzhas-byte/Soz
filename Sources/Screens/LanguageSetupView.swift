import SwiftUI
import FactoryAnalytics
import FactoryDesign

/// Language checkboxes, the size of the model they need, and the download button.
/// Shown on first launch and from Settings.
struct LanguageSetupView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var engine: SpeechEngine

    let isFirstRun: Bool
    let onDone: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: theme.spacing) {
                if isFirstRun {
                    Text("Which languages do you speak?")
                        .font(theme.titleFont)
                    Text("Soz turns your recordings into text right on this iPhone. Pick languages and download the speech model once.")
                        .font(theme.font(.body))
                        .foregroundStyle(theme.textSecondary)
                }

                VStack(spacing: 0) {
                    ForEach(SpeechLanguage.allCases) { language in
                        Button {
                            engine.toggle(language)
                        } label: {
                            HStack {
                                Text(language.title)
                                    .font(theme.font(.body))
                                    .foregroundStyle(theme.textPrimary)
                                Spacer()
                                Image(systemName: engine.languages.contains(language) ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(engine.languages.contains(language) ? theme.accent : theme.textSecondary)
                            }
                            .padding(.vertical, 12)
                        }
                        .disabled(engine.isBusy)
                    }
                }
                .factoryCard()

                if engine.canChooseEngine {
                    Toggle(isOn: Binding(get: { engine.preferWhisper }, set: { engine.setPreferWhisper($0) })) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Use Whisper instead of GigaAM")
                                .font(theme.font(.body))
                                .foregroundStyle(theme.textPrimary)
                            Text("For comparing the two models. GigaAM is usually more accurate.")
                                .font(theme.font(.footnote))
                                .foregroundStyle(theme.textSecondary)
                        }
                    }
                    .tint(theme.accent)
                    .disabled(engine.isBusy)
                    .factoryCard()
                }

                statusBlock

                if isFirstRun, !engine.isReady {
                    Button("Skip for now") {
                        onDone()
                    }
                    .font(theme.font(.footnote))
                    .foregroundStyle(theme.textSecondary)
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(24)
        }
        .factoryScreen()
        .navigationTitle(isFirstRun ? "" : String(localized: "Languages"))
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var statusBlock: some View {
        let model = engine.requiredModel

        switch engine.state {
        case .downloading(let progress):
            VStack(alignment: .leading, spacing: 8) {
                ProgressView(value: progress)
                Text(String(localized: "Downloading…") + " \(Int(progress * 100))%")
                    .font(theme.font(.footnote))
                    .foregroundStyle(theme.textSecondary)
            }
        case .loading:
            HStack(spacing: 12) {
                ProgressView()
                Text("Preparing the model. The first time takes a minute or two.")
                    .font(theme.font(.footnote))
                    .foregroundStyle(theme.textSecondary)
            }
        default:
            if engine.languages.isEmpty {
                Text("Pick at least one language.")
                    .font(theme.font(.footnote))
                    .foregroundStyle(theme.textSecondary)
            } else if engine.installedModel == model, engine.isReady {
                Label(String(localized: "Model is installed:") + " " + model.sizeText, systemImage: "checkmark.seal.fill")
                    .font(theme.font(.footnote))
                    .foregroundStyle(theme.textSecondary)
                if isFirstRun {
                    Button("Continue") { onDone() }
                        .buttonStyle(.factoryPrimary)
                }
            } else {
                Text(String(localized: "Will download:") + " " + model.sizeText)
                    .font(theme.font(.headline))
                Text(model.note)
                    .font(theme.font(.footnote))
                    .foregroundStyle(theme.textSecondary)
                if case .failed(let message) = engine.state {
                    Text(message)
                        .font(theme.font(.footnote))
                        .foregroundStyle(theme.accent)
                }
                Button("Download") {
                    Analytics.shared.track("model_download_started", properties: ["model": model.rawValue])
                    Task {
                        await engine.install()
                        if engine.isReady, isFirstRun {
                            onDone()
                        }
                    }
                }
                .buttonStyle(.factoryPrimary)
            }
        }
    }
}
