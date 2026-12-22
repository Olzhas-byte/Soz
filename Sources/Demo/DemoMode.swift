#if DEBUG
import SwiftData
import SwiftUI

/// Sample data and fixed screens for store screenshots and automated checks.
/// Debug builds only. Launch with `-demo list | detail | tasks | recorder | setup | settings | widget`.
enum DemoMode {
    static var screen: String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-demo"), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    private static var isRussian: Bool {
        Locale.preferredLanguages.first?.hasPrefix("ru") == true
    }

    private static var samples: [(minutesAgo: Double, duration: TimeInterval, text: String)] {
        if isRussian {
            return [
                (12, 47, "Идея для презентации: начать с истории клиента, потом показать цифры за квартал и закончить планом на весну. Слайдов не больше десяти, и на каждом одна мысль."),
                (95, 23, "Купить по дороге домой: хлеб, молоко, кофе в зёрнах и что-нибудь к чаю. И не забыть забрать посылку до восьми."),
                (60 * 22, 134, "Заметки со встречи. Договорились запустить пилот в феврале, Айгерим готовит смету к пятнице, Тимур отвечает за договор. Следующий созвон во вторник в одиннадцать."),
                (60 * 27, 18, "Напомнить себе позвонить маме в воскресенье и спросить про билеты на март."),
                (60 * 50, 76, "Мысль перед сном: людям не нужен ещё один список дел, им нужно, чтобы кто-то помнил за них. Записать, что из этого можно сделать."),
            ]
        }
        return [
            (12, 47, "Idea for the talk: open with a customer story, then show the quarter in numbers and close with the plan for spring. Ten slides at most, one thought on each."),
            (95, 23, "Pick up on the way home: bread, milk, coffee beans and something sweet. And collect the parcel before eight."),
            (60 * 22, 134, "Meeting notes. We agreed to start the pilot in February, Anna prepares the budget by Friday, Tom owns the contract. Next call on Tuesday at eleven."),
            (60 * 27, 18, "Remind myself to call mom on Sunday and ask about the tickets for March."),
            (60 * 50, 76, "Late thought: people do not need one more to-do list, they need someone to remember for them. Write down what could be built from this."),
        ]
    }

    private static func draft(_ russian: String, _ english: String, _ list: TaskList, when: String = "", day: Int? = nil, hour: Int? = nil) -> TaskDraft {
        let calendar = Calendar.current
        var due = day.flatMap { calendar.date(byAdding: .day, value: $0, to: calendar.startOfDay(for: Date())) }
        if let hour, let start = due { due = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: start) }
        return TaskDraft(title: isRussian ? russian : english, when: when, due: due, dueHasTime: hour != nil, list: list)
    }

    private static var meetingTasks: [TaskDraft] {
        [
            draft("Подготовить смету", "Prepare the budget", .work, when: "by", day: 3),
            draft("Созвон с командой", "Call with the team", .work, day: 5, hour: 11),
        ]
    }

    private static var errandTasks: [TaskDraft] {
        [
            draft("Купить хлеб, молоко и кофе", "Buy bread, milk and coffee", .shopping),
            draft("Забрать посылку", "Collect the parcel", .personal, when: "до by", day: 0, hour: 20),
            draft("Позвонить маме", "Call mom", .personal, day: 1),
        ]
    }

    @MainActor
    static func makeContainer() -> ModelContainer {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try! ModelContainer(for: Recording.self, TaskItem.self, configurations: configuration)
        for sample in samples {
            let recording = Recording(fileName: "demo.m4a", duration: sample.duration)
            recording.createdAt = Date().addingTimeInterval(-sample.minutesAgo * 60)
            recording.transcript = sample.text
            recording.status = .done
            container.mainContext.insert(recording)
            if sample.minutesAgo == 60 * 22 {
                recording.taskStatus = .done
                for (position, draft) in meetingTasks.enumerated() {
                    container.mainContext.insert(TaskItem(draft: draft, position: position, recording: recording))
                }
            }
            if sample.minutesAgo == 95 {
                recording.taskStatus = .done
                for (position, draft) in errandTasks.enumerated() {
                    container.mainContext.insert(TaskItem(draft: draft, position: position, recording: recording))
                }
            }
        }
        try? container.mainContext.save()
        return container
    }
}

/// `-demo selftest -audio <path> -lang <code>`: runs GigaAM on a file and prints one SELFTEST line.
struct SelfTestView: View {
    var body: some View {
        Text(verbatim: "Self-test")
            .task {
                let defaults = UserDefaults.standard
                let audio = URL(fileURLWithPath: defaults.string(forKey: "audio") ?? "")
                do {
                    let report = try await SpeechEngine.selfTest(audio: audio, language: defaults.string(forKey: "lang"))
                    print("SELFTEST OK \(report)")
                } catch {
                    print("SELFTEST FAIL \(error)")
                }
                fflush(stdout)
                exit(0)
            }
    }
}

struct DemoRootView: View {
    let screen: String

    @Query(sort: \Recording.createdAt, order: .reverse) private var recordings: [Recording]
    @StateObject private var recorder = AudioRecorder()
    @EnvironmentObject private var tasks: TaskEngine

    var body: some View {
        switch screen {
        case "settings":
            SettingsView()
        case "widget":
            RecordWidgetView()
                .padding(16)
                .frame(width: 170, height: 170)
                .background(RecordWidgetView.background, in: RoundedRectangle(cornerRadius: 28))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(white: 0.35))
        case "selftest":
            SelfTestView()
        case "tasktest":
            TaskSelfTestView()
        case "tasks":
            RecordingsListView()
                .onAppear {
                    tasks.showInstalledForDemo()
                    UserDefaults.standard.set("tasks", forKey: "homeSection")
                }
        case "detail":
            NavigationStack {
                if recordings.count > 2 {
                    RecordingDetailView(recording: recordings[2])
                }
            }
            .onAppear { tasks.showInstalledForDemo() }
        case "recorder":
            RecorderView(recorder: recorder, onStop: {}, onCancel: {})
                .onAppear { recorder.showDemo() }
        case "setup":
            NavigationStack {
                LanguageSetupView(isFirstRun: true) {}
            }
        default:
            RecordingsListView()
                .onAppear { UserDefaults.standard.set("recordings", forKey: "homeSection") }
        }
    }
}

extension AudioRecorder {
    /// A frozen recording screen: fixed time and a plausible waveform.
    func showDemo() {
        let shape: [Float] = (0..<48).map { index in
            let wave = abs(sin(Float(index) * 0.55)) * 0.6 + abs(sin(Float(index) * 0.17)) * 0.4
            return min(1, 0.08 + wave * 0.85)
        }
        setDemo(elapsed: 38, levels: shape)
    }
}
#endif
