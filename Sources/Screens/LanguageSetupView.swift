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

    @State private var confirmRemoval = false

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

                statusBlock

                if isFirstRun, !engine.isReady {
                    Button {
                        onDone()
                    } label: {
                        Text(engine.isBusy ? "Continue, the download will go on" : "Skip for now")
                            .font(theme.font(.footnote))
                            .foregroundStyle(theme.textSecondary)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    Text(String(localized: "Finding tasks in recordings needs one more model. You can download it later:") + " " + TaskModel.sizeText)
                        .font(theme.font(.footnote))
                        .foregroundStyle(theme.textSecondary)
                }
            }
            .padding(24)
        }
        .factoryScreen()
        .confirmationDialog("Delete the model? Recordings and text will stay, but new recordings will have no text.", isPresented: $confirmRemoval, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { engine.remove() }
        }
        // Also when the download was picked up after the app had been closed.
        .onChange(of: engine.isReady) { _, isReady in
            if isReady, isFirstRun { onDone() }
        }
        .navigationTitle(isFirstRun ? "" : String(localized: "Languages"))
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var statusBlock: some View {
        let model = engine.requiredModel

        switch engine.state {
        case .downloading(let progress):
            DownloadStatusView(
                fraction: progress,
                bytes: Int64(model.megabytes) * 1_000_000,
                onCancel: engine.canCancelDownload ? { engine.cancelDownload() } : nil
            )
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
                } else {
                    Button("Delete the model") { confirmRemoval = true }
                        .buttonStyle(.factorySecondary)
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
                Button {
                    Analytics.shared.track("model_download_started", properties: ["model": model.rawValue])
                    Task { await engine.install() }
                } label: {
                    // Names the languages: it is easy to miss that only one of them is marked.
                    Text(String(localized: "Download for:") + " " + engine.languageNames)
                }
                .buttonStyle(.factoryPrimary)
            }
        }
    }
}
