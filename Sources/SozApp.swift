import SwiftData
import SwiftUI
import FactoryAnalytics
import FactoryDesign

@main
struct SozApp: App {
    @StateObject private var engine: SpeechEngine
    @StateObject private var tasks: TaskEngine
    @StateObject private var queue: WorkQueue
    @StateObject private var reminders = TaskReminders()
    private let container: ModelContainer

    init() {
        LostRecordings.markLaunch()
        Task { await RecordingActivity.endAll() }
        let engine = SpeechEngine()
        let tasks = TaskEngine()
        _engine = StateObject(wrappedValue: engine)
        _tasks = StateObject(wrappedValue: tasks)
        _queue = StateObject(wrappedValue: WorkQueue(speech: engine, tasks: tasks))
        Analytics.shared.add(ConsoleAnalyticsProvider())
        #if DEBUG
        if DemoMode.screen != nil {
            container = DemoMode.makeContainer()
            return
        }
        #endif
        container = Storage.open()
    }

    var body: some Scene {
        WindowGroup {
            content
                .environmentObject(engine)
                .environmentObject(tasks)
                .environmentObject(queue)
                .environmentObject(reminders)
                .theme(AppContent.theme)
                .preferredColorScheme(.dark)
                .onOpenURL { RecordingRequest.shared.handle($0) }
        }
        .modelContainer(container)
    }

    @ViewBuilder
    private var content: some View {
        #if DEBUG
        if let screen = DemoMode.screen {
            DemoRootView(screen: screen)
        } else {
            RootView()
        }
        #else
        RootView()
        #endif
    }
}

enum Storage {
    /// The database did not open: this run works with an empty one in memory. The sound files stay on disk.
    private(set) static var isTemporary = false

    static func open() -> ModelContainer {
        do {
            return try ModelContainer(for: Recording.self, TaskItem.self)
        } catch {
            isTemporary = true
            let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
            return try! ModelContainer(for: Recording.self, TaskItem.self, configurations: configuration)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var engine: SpeechEngine
    @AppStorage("didFinishSetup") private var didFinishSetup = false
    @State private var showStorageProblem = Storage.isTemporary

    var body: some View {
        Group {
            if didFinishSetup {
                RecordingsListView()
            } else {
                NavigationStack {
                    LanguageSetupView(isFirstRun: true) {
                        // A widget tap from before the setup must not start a surprise recording.
                        RecordingRequest.shared.isPending = false
                        didFinishSetup = true
                    }
                }
            }
        }
        .alert("Could not open your recordings", isPresented: $showStorageProblem) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("They are still on this iPhone. Free up some space and open Soz again.")
        }
        .task {
            await engine.prepare()
            await engine.continueDownload()
        }
    }
}
