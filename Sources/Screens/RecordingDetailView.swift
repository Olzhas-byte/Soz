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
    @EnvironmentObject private var tasks: TaskEngine
    @EnvironmentObject private var queue: WorkQueue

    let recording: Recording

    @StateObject private var player = AudioPlayer()
    @State private var confirmDelete = false
    @State private var confirmRetranscribe = false
    @State private var didCopy = false
    @State private var editing: TaskItem?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: theme.spacing) {
                playerCard
                transcriptBlock
                if recording.status == .done, !recording.transcript.isEmpty {
                    tasksBlock
                }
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
                        if recording.transcript.isEmpty { retranscribe() } else { confirmRetranscribe = true }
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
        } message: {
            Text(recording.deletionText)
        }
        .alert("Transcribe again?", isPresented: $confirmRetranscribe) {
            Button("Transcribe again") { retranscribe() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The new text will replace this one.")
        }
        .sheet(item: $editing) { task in
            TaskEditView(task: task)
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
        statusBlock
        // The old text stays while a new one is being made.
        if !recording.transcript.isEmpty {
            Text(recording.transcript)
                .font(theme.font(.body))
                .foregroundStyle(recording.status == .done ? theme.textPrimary : theme.textSecondary)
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
    }

    @ViewBuilder
    private var statusBlock: some View {
        switch recording.status {
        case .done:
            if recording.transcript.isEmpty {
                Text("No speech found")
                    .font(theme.font(.body))
                    .foregroundStyle(theme.textSecondary)
            }
        case .transcribing:
            HStack(spacing: 12) {
                ProgressView()
                Text(engine.transcribingText)
                    .foregroundStyle(theme.textSecondary)
            }
            .font(theme.font(.body))
        case .waiting:
            if SpeechModelCard.isNeeded(engine) {
                SpeechModelCard()
            } else {
                Text(engine.isReady ? String(localized: "In the queue") : String(localized: "Starting the speech model…"))
                    .font(theme.font(.body))
                    .foregroundStyle(theme.textSecondary)
            }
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

    @ViewBuilder
    private var tasksBlock: some View {
        let found = recording.tasks.sorted { $0.position < $1.position }

        if !found.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Tasks")
                    .font(theme.font(.headline))
                ForEach(found) { task in
                    TaskRow(task: task) { editing = task }
                }
            }
            .factoryCard()
        }

        if !tasks.isInstalled {
            TaskModelCard()
        } else {
            switch recording.taskStatus {
            case .waiting, .working:
                HStack(spacing: 12) {
                    ProgressView()
                    Text(tasks.workingText)
                        .foregroundStyle(theme.textSecondary)
                }
                .font(theme.font(.body))
            case .none, .done, .failed:
                if recording.taskStatus == .failed {
                    Text("Could not find tasks. Try again.")
                        .font(theme.font(.footnote))
                        .foregroundStyle(theme.accent)
                } else if recording.taskStatus == .done, found.isEmpty {
                    Text("No tasks in this recording.")
                        .font(theme.font(.footnote))
                        .foregroundStyle(theme.textSecondary)
                }
                Button(recording.taskStatus == .done ? String(localized: "Find tasks again") : String(localized: "Find tasks")) {
                    queue.findTasks(in: recording, context: context)
                }
                .buttonStyle(.factorySecondary)
            }
        }
    }

    private func retranscribe() {
        // After a failure goes on from where it stopped.
        if recording.status != .failed { engine.forgetPart(of: recording) }
        recording.status = .waiting
        try? context.save()
        Task {
            await queue.run(in: context)
        }
    }

    private func delete() {
        player.stop()
        let recording = self.recording
        let context = self.context
        dismiss()
        // After the screen has closed: until then it still shows the recording.
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            try? FileManager.default.removeItem(at: recording.fileURL)
            context.delete(recording)
            try? context.save()
        }
    }
}
