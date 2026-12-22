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

    /// Looks for tasks in one recording, also when the automatic search is off.
    func findTasks(in recording: Recording, context: ModelContext) {
        recording.taskStatus = .waiting
        try? context.save()
        Task {
            await run(in: context)
        }
    }
}
