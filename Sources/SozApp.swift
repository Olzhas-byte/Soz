import SwiftData
import SwiftUI
import FactoryAnalytics
import FactoryDesign

@main
struct SozApp: App {
    @StateObject private var engine = SpeechEngine()
    private let container: ModelContainer

    init() {
        Analytics.shared.add(ConsoleAnalyticsProvider())
        #if DEBUG
        if DemoMode.screen != nil {
            container = DemoMode.makeContainer()
            return
        }
        #endif
        container = try! ModelContainer(for: Recording.self)
    }

    var body: some Scene {
        WindowGroup {
            content
                .environmentObject(engine)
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
