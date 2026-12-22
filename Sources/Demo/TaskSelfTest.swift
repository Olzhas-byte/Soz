#if DEBUG
import SwiftData
import SwiftUI

/// The recordings table as version 1.0 wrote it.
enum VersionOne {
    @Model
    final class Recording {
        var createdAt: Date
        var duration: TimeInterval
        var fileName: String
        var transcript: String
        var statusRaw: String

        init(transcript: String) {
            self.createdAt = Date()
            self.duration = 5
            self.fileName = "old.m4a"
            self.transcript = transcript
            self.statusRaw = "done"
        }
    }
}

/// `-demo tasktest`: opens a version 1.0 database, then downloads the task model and
/// splits a few notes with the app's own code. Prints TASKTEST lines for the CI log.
struct TaskSelfTestView: View {
    private static let notes = [
        "Завтра в 10 утра позвонить Тимуру, а ещё купить молоко и до пятницы сдать отчёт.",
        "Сегодня такая хорошая погода, я прогулялся по парку и наконец-то выспался.",
        "Встреча с Айгерим переносится на среду, нет, подожди, на четверг в 3 часа.",
        "Отправить договор Ерлану, оплатить интернет до двадцатого числа и забрать посылку с почты до восьми.",
        "Встретиться с юристом во вторник, точнее в среду, в два часа дня.",
        "Ертең Тимурға позвонить ету керек, и ещё молоко купить.",
        "Call Tim tomorrow at ten, buy milk and send the report by Friday.",
    ]

    var body: some View {
        Text(verbatim: "Task self-test")
            .task {
                do {
                    try checkMigration()
                    try await TaskModel.download { _ in }
                    let start = Date()
                    let runner = try await TaskEngine.load()
                    print(String(format: "TASKTEST loaded in %.1fs", Date().timeIntervalSince(start)))
                    for note in Self.notes {
                        let start = Date()
                        let drafts = try await TaskEngine.find(in: note, spokenAt: Date(), with: runner)
                        let lines = drafts.map { "[\($0.title) | \($0.when) | \($0.due?.formatted() ?? "-") | \($0.list.rawValue)]" }
                        print(String(format: "TASKTEST %.1fs ", Date().timeIntervalSince(start)) + note + " => " + lines.joined(separator: " "))
                    }
                    print(String(format: "TASKTEST OK memory=%.0fMB", SpeechEngine.memoryMegabytes()))
                } catch {
                    print("TASKTEST FAIL \(error)")
                }
                fflush(stdout)
                exit(0)
            }
    }

    @MainActor
    private func checkMigration() throws {
        struct Broken: Error {}
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".store")
        do {
            let old = try ModelContainer(for: VersionOne.Recording.self, configurations: ModelConfiguration(url: url))
            old.mainContext.insert(VersionOne.Recording(transcript: "old note"))
            try old.mainContext.save()
        }
        let new = try ModelContainer(for: Recording.self, TaskItem.self, configurations: ModelConfiguration(url: url))
        let recordings = try new.mainContext.fetch(FetchDescriptor<Recording>())
        guard let recording = recordings.first, recordings.count == 1, recording.transcript == "old note",
              recording.taskStatus == .none, recording.tasks.isEmpty else { throw Broken() }
        let draft = TaskDraft(title: "Test", when: "", due: nil, dueHasTime: false, list: .home)
        new.mainContext.insert(TaskItem(draft: draft, position: 0, recording: recording))
        try new.mainContext.save()
        guard recording.tasks.count == 1 else { throw Broken() }
        new.mainContext.delete(recording)
        try new.mainContext.save()
        guard try new.mainContext.fetchCount(FetchDescriptor<TaskItem>()) == 1 else { throw Broken() }
        print("TASKTEST migration OK")
    }
}
#endif
