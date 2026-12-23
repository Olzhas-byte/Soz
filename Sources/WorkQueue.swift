import Foundation
import SwiftData

/// Runs the two models one after the other: speech to text first, then text to tasks.
/// Both in memory at once is more than an iPhone may allow.
@MainActor
final class WorkQueue: ObservableObject {
    let speech: SpeechEngine
    let tasks: TaskEngine

    private var isRunning = false
    private var runAgain = false

    init(speech: SpeechEngine, tasks: TaskEngine) {
        self.speech = speech
        self.tasks = tasks
    }

    /// Does everything that waits. Safe to call repeatedly.
    func run(in context: ModelContext) async {
        guard !isRunning else {
            runAgain = true
            return
        }
        isRunning = true
        defer { isRunning = false }
        speech.recoverInterrupted(in: context)
        tasks.recoverInterrupted(in: context)

        repeat {
            runAgain = false
            let isFinished = await speech.transcribePending(in: context) { [tasks] recording in
                if tasks.isInstalled, tasks.isAutomatic, !recording.transcript.isEmpty {
                    recording.taskStatus = .waiting
                }
            }
            // Stopped in the background: the list starts the queue again when the app is back.
            // Unless it is back already.
            guard isFinished || runAgain else { return }
            guard isFinished else { continue }

            if tasks.hasWork(in: context), speech.park() {
                let isDone = await tasks.findPending(in: context) { [speech] in speech.hasWork(in: context) }
                speech.unpark()
                guard isDone || runAgain else { return }
                if speech.hasWork(in: context) { runAgain = true }
            }
        } while runAgain
    }

    /// Recordings with text where nobody has looked for tasks yet, or the search did not work out. Newest first.
    static func unsearched(in recordings: [Recording]) -> [Recording] {
        recordings
            .filter { $0.status == .done && ($0.taskStatus == .none || $0.taskStatus == .failed) && !$0.transcript.isEmpty }
            .sorted { $0.createdAt > $1.createdAt }
    }

    /// Looks for tasks in older recordings. With `limit`, only in the newest ones.
    func findTasks(inOlder recordings: [Recording], limit: Int = .max, context: ModelContext) {
        for recording in Self.unsearched(in: recordings).prefix(limit) {
            recording.taskStatus = .waiting
        }
        try? context.save()
        Task {
            await run(in: context)
        }
    }

    /// Looks for tasks in one recording, also when the automatic search is off.
    func findTasks(in recording: Recording, context: ModelContext) {
        recording.taskStatus = .waiting
        try? context.save()
        Task {
            await run(in: context)
        }
    }
}
