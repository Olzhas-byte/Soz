import SwiftData
import SwiftUI
import FactoryAnalytics
import FactoryDesign

struct RecordingsListView: View {
    @Environment(\.theme) private var theme
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var engine: SpeechEngine
    @EnvironmentObject private var tasks: TaskEngine
    @EnvironmentObject private var queue: WorkQueue
    @Query(sort: \Recording.createdAt, order: .reverse) private var recordings: [Recording]

    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var request = RecordingRequest.shared
    @StateObject private var recorder = AudioRecorder()
    @State private var path = NavigationPath()
    @State private var search = ""
    @State private var showSettings = false
    @State private var showRecorder = false
    @AppStorage("homeSection") private var section = HomeSection.recordings

    enum HomeSection: String {
        case recordings
        case tasks
    }

    private var filtered: [Recording] {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return recordings }
        return recordings.filter { $0.transcript.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack(alignment: .bottom) {
                if section == .tasks {
                    TasksListView(search: search)
                } else if recordings.isEmpty {
                    emptyState
                } else {
                    list
                }
                recordButton
            }
            .factoryScreen()
            .navigationTitle("Soz")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Recording.self) { recording in
                RecordingDetailView(recording: recording)
            }
            .searchable(text: $search, prompt: Text("Search in text"))
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Section", selection: $section) {
                        Text("Recordings").tag(HomeSection.recordings)
                        Text("Tasks").tag(HomeSection.tasks)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 220)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .alert("Microphone access is off", isPresented: $recorder.permissionDenied) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Allow the microphone for Soz in the Settings app to record.")
            }
            // Also on return to the app: work that iOS stopped in the background goes on.
            .task(id: [engine.isReady, tasks.isInstalled, scenePhase == .active]) {
                guard scenePhase == .active else { return }
                Task {
                    await queue.run(in: context)
                }
            }
        }
        // On the stack, not the list: these must also work while a recording is open.
        .fullScreenCover(isPresented: $showRecorder) {
            RecorderView(recorder: recorder, onStop: finishRecording, onCancel: cancelRecording)
        }
        .task(id: request.isPending && scenePhase == .active) {
            await startRequestedRecording()
        }
    }

    private var list: some View {
        List {
            ForEach(filtered) { recording in
                NavigationLink(value: recording) {
                    RecordingRow(recording: recording)
                }
                .listRowBackground(Color.clear)
                .listRowSeparatorTint(theme.surface)
            }
            .onDelete { offsets in
                let items = offsets.map { filtered[$0] }
                for recording in items {
                    delete(recording)
                }
            }
            Color.clear
                .frame(height: 96)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "waveform")
                .font(.system(size: 56))
                .foregroundStyle(theme.textSecondary)
            Text("No recordings yet")
                .font(theme.font(.title3, weight: .semibold))
            Text("Tap the red button and start talking.")
                .font(theme.font(.body))
                .foregroundStyle(theme.textSecondary)
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var recordButton: some View {
        Button {
            Task {
                await startRecording()
            }
        } label: {
            Image(systemName: "mic.fill")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(theme.onAccent)
                .frame(width: 76, height: 76)
                .background(theme.accent, in: Circle())
                .shadow(color: theme.accent.opacity(0.4), radius: 14, y: 6)
        }
        .accessibilityLabel(Text("Record"))
        .padding(.bottom, 20)
    }

    private func startRecording() async {
        guard !showRecorder else { return }
        if await recorder.start() {
            Analytics.shared.track("recording_started")
            showRecorder = true
        }
    }

    /// A widget, the Action button or Siri asked to record: go to the list and start.
    private func startRequestedRecording() async {
        guard request.isPending, scenePhase == .active else { return }
        if showSettings || !path.isEmpty {
            showSettings = false
            path = NavigationPath()
            // The recorder cannot be presented until the closing screen is gone.
            try? await Task.sleep(for: .milliseconds(700))
        }
        // Not tied to this task: clearing the request cancels it.
        Task {
            await startRecording()
        }
        request.isPending = false
    }

    private func finishRecording() {
        showRecorder = false
        guard let result = recorder.stop() else { return }
        let recording = Recording(fileName: result.fileName, duration: result.duration)
        context.insert(recording)
        try? context.save()
        Analytics.shared.track("recording_saved")
        Task {
            await queue.run(in: context)
        }
    }

    private func cancelRecording() {
        showRecorder = false
        recorder.cancel()
    }

    private func delete(_ recording: Recording) {
        try? FileManager.default.removeItem(at: recording.fileURL)
        context.delete(recording)
        try? context.save()
    }
}

private struct RecordingRow: View {
    @Environment(\.theme) private var theme
    let recording: Recording

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(recording.createdAt.formatted(date: .abbreviated, time: .shortened))
                Spacer()
                Text(recording.duration.clockString)
                    .monospacedDigit()
            }
            .font(theme.font(.footnote))
            .foregroundStyle(theme.textSecondary)

            switch recording.status {
            case .done:
                Text(recording.transcript.isEmpty ? String(localized: "No speech found") : recording.transcript)
                    .font(theme.font(.body))
                    .foregroundStyle(recording.transcript.isEmpty ? theme.textSecondary : theme.textPrimary)
                    .lineLimit(3)
            case .transcribing:
                Label("Transcribing…", systemImage: "waveform")
                    .font(theme.font(.body))
                    .foregroundStyle(theme.textSecondary)
            case .waiting:
                Label("Waiting for the model", systemImage: "clock")
                    .font(theme.font(.body))
                    .foregroundStyle(theme.textSecondary)
            case .failed:
                Label("Could not transcribe", systemImage: "exclamationmark.triangle")
                    .font(theme.font(.body))
                    .foregroundStyle(theme.accent)
            }
        }
        .padding(.vertical, 6)
    }
}
