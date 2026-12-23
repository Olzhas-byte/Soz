import SwiftUI
import FactoryAnalytics
import FactoryDesign

/// On the home screen until the speech model is there: without it recordings stay without text.
struct SpeechModelCard: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var engine: SpeechEngine

    /// Not while the installed model is just starting.
    static func isNeeded(_ engine: SpeechEngine) -> Bool {
        if case .downloading = engine.state { return true }
        if case .failed = engine.state { return true }
        return engine.installedModel == nil || engine.needsBetterModel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(theme.font(.headline))
            switch engine.state {
            case .downloading(let fraction):
                DownloadStatusView(
                    fraction: fraction,
                    bytes: Int64(engine.requiredModel.megabytes) * 1_000_000,
                    onCancel: { engine.cancelDownload() }
                )
            case .loading:
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Preparing the model. The first time takes a minute or two.")
                        .font(theme.font(.footnote))
                        .foregroundStyle(theme.textSecondary)
                }
            case .idle, .failed:
                if case .failed(let message) = engine.state {
                    Text(message)
                        .font(theme.font(.footnote))
                        .foregroundStyle(theme.accent)
                } else if engine.needsBetterModel {
                    Text("The model on this iPhone knows only English. For the languages you picked, download another one.")
                        .font(theme.font(.footnote))
                        .foregroundStyle(theme.textSecondary)
                } else {
                    Text("You can record now. The text will appear when the model is downloaded.")
                        .font(theme.font(.footnote))
                        .foregroundStyle(theme.textSecondary)
                }
                if engine.languages.isEmpty {
                    NavigationLink {
                        LanguageSetupView(isFirstRun: false, onDone: {})
                    } label: {
                        Text("Pick languages")
                    }
                    .buttonStyle(.factoryPrimary)
                } else if engine.isRequiredModelDownloaded {
                    // Already on the phone: only starting it did not work.
                    Button("Try again") { install() }
                        .buttonStyle(.factoryPrimary)
                } else {
                    DownloadButton(title: engine.downloadText, size: engine.requiredModel.sizeText, action: install)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .factoryCard()
    }

    private func install() {
        Analytics.shared.track("model_download_started", properties: ["model": engine.requiredModel.rawValue])
        Task { await engine.install() }
    }

    private var title: LocalizedStringKey {
        switch engine.state {
        case .downloading, .loading: return "Getting the speech model"
        case .idle, .failed: return "Turn recordings into text"
        }
    }
}
