import SwiftData
import SwiftUI
import UIKit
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
    @Environment(\.dynamicTypeSize) private var typeSize
    @ObservedObject private var request = RecordingRequest.shared
    @StateObject private var recorder = AudioRecorder()
    @State private var path = NavigationPath()
    @State private var search = ""
    @State private var showSettings = false
    @State private var showRecorder = false
    @State private var deleting: Recording?
    /// Kept apart: the question is still on screen when the recording is already gone.
    @State private var deletionText = ""
    @AppStorage("homeSection") private var section = HomeSection.recordings

    enum HomeSection: String {
        case recordings
        case tasks
    }

    private var filtered: [Recording] {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return recordings }
        return recordings.filter { $0.transcript.matches(query) }
    }

    /// With the largest letters the text reaches the red button, so there it gets a place of its own.
    private var layout: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(ZStackLayout(alignment: .bottom))
    }

    var body: some View {
        NavigationStack(path: $path) {
            layout {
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
                    .accessibilityLabel(Text("Settings"))
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .modifier(RecorderAlerts(recorder: recorder))
            // Not a dialog with an arrow: it pointed at the next recording.
            .alert("Delete this recording?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { recording in
                Button("Delete", role: .destructive) { delete(recording) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text(deletionText)
            }
        }
        // On the stack, not the list: all this must also work while a recording is open.
        .task {
            Task {
                await LostRecordings.restore(in: context)
                await queue.run(in: context)
            }
        }
        // The first thing to see after the consent is tasks from what was already said. The consent names the number.
        .onChange(of: tasks.isEnabled) { _, isEnabled in
            if isEnabled {
                queue.findTasks(inOlder: recordings, limit: 5, context: context)
            }
        }
        // Also on return to the app: work that iOS stopped in the background goes on.
        .task(id: [engine.isReady, tasks.isEnabled, scenePhase == .active]) {
            guard scenePhase == .active else { return }
            Task {
                await queue.run(in: context)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: Connection.restored)) { _ in
            guard tasks.hasWork(in: context) else { return }
            Task {
                await queue.run(in: context)
            }
        }
        .modifier(TaskSync())
        .fullScreenCover(isPresented: $showRecorder) {
            RecorderView(recorder: recorder, onStop: finishRecording, onCancel: cancelRecording)
        }
        .task(id: request.isPending && scenePhase == .active) {
            await startRequestedRecording()
        }
    }

    private var list: some View {
        List {
            if !typeSize.isAccessibilitySize { modelCard }
            ForEach(filtered) { recording in
                NavigationLink(value: recording) {
                    RecordingRow(recording: recording)
                }
                .swipeActions(allowsFullSwipe: false) {
                    Button("Delete") {
                        deletionText = name(of: recording) + "\n" + recording.deletionText
                        deleting = recording
                    }
                        .tint(.red)
                }
                .listRowBackground(Color.clear)
                .listRowSeparatorTint(theme.surface)
            }
            // With the largest letters the card takes the whole screen and hides what was just recorded.
            if typeSize.isAccessibilitySize { modelCard }
            if filtered.isEmpty {
                Text("Nothing found")
                    .font(theme.font(.body))
                    .foregroundStyle(theme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            Color.clear
                .frame(height: 96)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    @ViewBuilder
    private var modelCard: some View {
        if SpeechModelCard.isNeeded(engine), search.isEmpty {
            SpeechModelCard()
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
    }

    /// "23 Dec, 02:25 · Tomorrow at ten…"
    private func name(of recording: Recording) -> String {
        let date = recording.createdAt.formatted(date: .abbreviated, time: .shortened)
        let text = recording.transcript
        return text.isEmpty ? date + " · " + recording.duration.clockString : date + " · " + text.prefix(40) + (text.count > 40 ? "…" : "")
    }

    /// Scrolls when the letters are large.
    private var emptyState: some View {
        GeometryReader { screen in
            ScrollView {
                emptyContent
                    .frame(maxWidth: .infinity, minHeight: screen.size.height)
            }
        }
    }

    private var emptyContent: some View {
        VStack(spacing: 12) {
            if SpeechModelCard.isNeeded(engine) {
                SpeechModelCard()
                    .padding(.bottom, 24)
            }
            Image(systemName: "waveform")
                .font(.system(size: 44))
                .foregroundStyle(theme.textSecondary)
            Text("No recordings yet")
                .font(theme.font(.title3, weight: .semibold))
            Text("Tap the red button and start talking.")
                .font(theme.font(.body))
                .foregroundStyle(theme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 96)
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
            // The buttons on the Lock Screen.
            RecordingControls.stop = finishRecording
            RecordingControls.goOn = { [recorder] in await recorder.resumeFromLockScreen() }
        }
    }

    /// A widget, the Action button or Siri asked to record: go to the list and start.
    private func startRequestedRecording() async {
        guard request.isPending, scenePhase == .active else { return }
        guard !showRecorder else {
            request.isPending = false
            return
        }
        if showSettings || !path.isEmpty || request.isSheetOpen || Self.covering != nil {
            showSettings = false
            deleting = nil
            recorder.permissionDenied = false
            recorder.couldNotStart = false
            recorder.wasTooShort = false
            path = NavigationPath()
            // The recorder cannot be presented until the closing screen is gone.
            try? await Task.sleep(for: .milliseconds(700))
            if let covering = Self.covering {
                // The share sheet and the like close only this way.
                covering.dismiss(animated: false)
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
        // Not tied to this task: clearing the request cancels it.
        Task {
            await startRecording()
        }
        request.isPending = false
    }

    /// Whatever lies over the app right now: a question, a sheet, "Share".
    private static var covering: UIViewController? {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController?.presentedViewController }
            .first
    }

    private func finishRecording() {
        showRecorder = false
        RecordingControls.stop = nil
        RecordingControls.goOn = nil
        guard let result = recorder.stop() else { return }
        // Otherwise the new recording could be hidden by an old search.
        search = ""
        let recording = Recording(fileName: result.fileName, duration: result.duration, date: result.date)
        context.insert(recording)
        try? context.save()
        Analytics.shared.track("recording_saved")
        if section == .tasks, !tasks.isEnabled {
            // Without the consent nothing would change here; the recording is on the other side.
            section = .recordings
        }
        Task {
            await AudioStorage.finish(recording, in: context)
            await queue.run(in: context)
        }
    }

    private func cancelRecording() {
        showRecorder = false
        RecordingControls.stop = nil
        RecordingControls.goOn = nil
        recorder.cancel()
    }

    private func delete(_ recording: Recording) {
        try? FileManager.default.removeItem(at: recording.fileURL)
        context.delete(recording)
        try? context.save()
    }
}

/// What to say when a recording did not start or was not kept.
private struct RecorderAlerts: ViewModifier {
    @ObservedObject var recorder: AudioRecorder

    func body(content: Content) -> some View {
        content
            .alert("Microphone access is off", isPresented: $recorder.permissionDenied) {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Turn on the microphone for Soz to record.")
            }
            .alert("Could not start recording", isPresented: $recorder.couldNotStart) {
                Button("OK", role: .cancel) {}
            } message: {
                if recorder.isOutOfSpace {
                    Text("Not enough free space on this iPhone. Free up some space and try again.")
                } else {
                    Text("The microphone may be busy with a call or another app. Try again when it is free.")
                }
            }
            .alert("Too short to save", isPresented: $recorder.wasTooShort) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Tap the red button, speak, then tap Stop.")
            }
    }
}

private struct RecordingRow: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var engine: SpeechEngine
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

            // The old text stays while a new one is being made.
            if !recording.transcript.isEmpty {
                Text(recording.transcript)
                    .font(theme.font(.body))
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(3)
            }
            switch recording.status {
            case .done:
                if recording.transcript.isEmpty {
                    Text("No speech found")
                        .font(theme.font(.body))
                        .foregroundStyle(theme.textSecondary)
                }
            case .transcribing:
                Label(engine.transcribingText, systemImage: "waveform")
                    .font(theme.font(.body))
                    .foregroundStyle(theme.textSecondary)
            case .waiting:
                Label(engine.installedModel == nil ? String(localized: "Waiting for the model") : String(localized: "In the queue"), systemImage: "clock")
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
