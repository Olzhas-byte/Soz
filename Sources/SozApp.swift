import SwiftData
import SwiftUI
import FactoryAnalytics
import FactoryDesign

@main
struct SozApp: App {
    @StateObject private var engine: SpeechEngine
    @StateObject private var tasks: TaskEngine
    @StateObject private var queue: WorkQueue
    private let container: ModelContainer

    init() {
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
        container = try! ModelContainer(for: Recording.self, TaskItem.self)
    }

    var body: some Scene {
        WindowGroup {
            content
                .environmentObject(engine)
                .environmentObject(tasks)
                .environmentObject(queue)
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

struct RootView: View {
    @EnvironmentObject private var engine: SpeechEngine
    @AppStorage("didFinishSetup") private var didFinishSetup = false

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
        .task {
            await engine.prepare()
        }
    }
}
