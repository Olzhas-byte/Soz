import SwiftData
import SwiftUI
import UIKit
import FactoryAnalytics
import FactoryDesign

struct RecordingDetailView: View {
    @Environment(\.theme) private var theme
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var engine: SpeechEngine

    let recording: Recording

    @StateObject private var player = AudioPlayer()
    @State private var confirmDelete = false
    @State private var didCopy = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: theme.spacing) {
                playerCard
                transcriptBlock
            }
            .padding(24)
        }
        .factoryScreen()
        .navigationTitle(recording.createdAt.formatted(date: .abbreviated, time: .shortened))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if !recording.transcript.isEmpty {
                        ShareLink(item: recording.transcript) {
                            Label("Share text", systemImage: "text.quote")
                        }
                    }
                    ShareLink(item: recording.fileURL) {
                        Label("Share audio", systemImage: "waveform")
                    }
                    Button {
                        retranscribe()
                    } label: {
                        Label("Transcribe again", systemImage: "arrow.clockwise")
                    }
                    .disabled(recording.status == .transcribing)
                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .confirmationDialog("Delete this recording?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                delete()
            }
        }
        .onAppear {
            player.load(recording.fileURL)
        }
        .onDisappear {
            player.stop()
        }
    }

    private var playerCard: some View {
        VStack(spacing: 8) {
            HStack(spacing: 16) {
                Button {
                    player.toggle()
                } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title2)
                        .foregroundStyle(theme.onAccent)
                        .frame(width: 48, height: 48)
                        .background(theme.accent, in: Circle())
                }
                .accessibilityLabel(Text(player.isPlaying ? String(localized: "Pause") : String(localized: "Play")))

                Slider(
                    value: Binding(
                        get: { player.currentTime },
                        set: { player.seek(to: $0) }
                    ),
                    in: 0...max(player.duration, 0.1)
                )
            }
            HStack {
                Text(player.currentTime.clockString)
                Spacer()
                Text(recording.duration.clockString)
            }
            .font(theme.font(.caption))
            .monospacedDigit()
            .foregroundStyle(theme.textSecondary)
        }
        .factoryCard()
    }

    @ViewBuilder
    private var transcriptBlock: some View {
        switch recording.status {
        case .done:
            if recording.transcript.isEmpty {
                Text("No speech found")
                    .font(theme.font(.body))
                    .foregroundStyle(theme.textSecondary)
            } else {
                Text(recording.transcript)
                    .font(theme.font(.body))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    UIPasteboard.general.string = recording.transcript
                    didCopy = true
                    Analytics.shared.track("transcript_copied")
                } label: {
                    Label(didCopy ? String(localized: "Copied") : String(localized: "Copy text"), systemImage: didCopy ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.factorySecondary)
            }
        case .transcribing:
            HStack(spacing: 12) {
                ProgressView()
                Text("Transcribing…")
                    .foregroundStyle(theme.textSecondary)
            }
            .font(theme.font(.body))
        case .waiting:
            Text(engine.isReady ? String(localized: "In the queue") : String(localized: "The text will appear when the speech model is downloaded."))
                .font(theme.font(.body))
                .foregroundStyle(theme.textSecondary)
        case .failed:
            Text("Could not transcribe")
                .font(theme.font(.body))
                .foregroundStyle(theme.accent)
            Button("Transcribe again") {
                retranscribe()
            }
            .buttonStyle(.factorySecondary)
        }
    }

    private func retranscribe() {
        recording.status = .waiting
        try? context.save()
        Task {
            await engine.transcribePending(in: context)
        }
    }

    private func delete() {
        player.stop()
        try? FileManager.default.removeItem(at: recording.fileURL)
        context.delete(recording)
        try? context.save()
        dismiss()
    }
}
