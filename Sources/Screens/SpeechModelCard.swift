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
        return engine.installedModel == nil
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
                    onCancel: engine.canCancelDownload ? { engine.cancelDownload() } : nil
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
                } else {
                    Text("You can record now. The text will appear when the model is downloaded.")
                        .font(theme.font(.footnote))
                        .foregroundStyle(theme.textSecondary)
                }
                Button {
                    Analytics.shared.track("model_download_started", properties: ["model": engine.requiredModel.rawValue])
                    Task { await engine.install() }
                } label: {
                    // Already on the phone: only starting it did not work.
                    Text(engine.isRequiredModelDownloaded
                        ? String(localized: "Try again")
                        : String(localized: "Download") + " · " + engine.requiredModel.sizeText)
                }
                .buttonStyle(.factoryPrimary)
                .disabled(engine.languages.isEmpty)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .factoryCard()
    }

    private var title: LocalizedStringKey {
        switch engine.state {
        case .downloading, .loading: return "Getting the speech model"
        case .idle, .failed: return "Turn recordings into text"
        }
    }
}
