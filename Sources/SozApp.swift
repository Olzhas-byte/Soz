import SwiftData
import SwiftUI
import FactoryAnalytics
import FactoryDesign

@main
struct SozApp: App {
    @StateObject private var engine = SpeechEngine()

    init() {
        Analytics.shared.add(ConsoleAnalyticsProvider())
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(engine)
                .theme(AppContent.theme)
                .preferredColorScheme(.dark)
        }
        .modelContainer(for: Recording.self)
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
