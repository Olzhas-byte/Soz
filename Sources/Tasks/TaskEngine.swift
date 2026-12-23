import Foundation
import SwiftData
import UIKit
import FactoryAnalytics
import FactoryCore

/// Turns transcripts into tasks with the help of the server. Off until the person allows sending the text there.
@MainActor
final class TaskEngine: ObservableObject {
    /// The person has read where the text goes and agreed.
    @Published private(set) var isEnabled: Bool {
        didSet { UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey) }
    }
    /// Look for tasks in every new recording without asking.
    @Published var isAutomatic: Bool {
        didSet { UserDefaults.standard.set(isAutomatic, forKey: Self.automaticKey) }
    }
    /// Why the waiting recordings cannot be read right now.
    @Published private(set) var problem: TaskServer.Problem?

    /// The task on the edit screen: a new search must not delete it under the person's hands.
    var openTask: PersistentIdentifier?
    private var isWorking = false
    private let log = FactoryCore.Log(category: "tasks")
    private static let automaticKey = "findTasksAutomatically"
    private static let enabledKey = "allowedTaskServer"

    init() {
        let defaults = UserDefaults.standard
        isEnabled = defaults.bool(forKey: Self.enabledKey)
        isAutomatic = defaults.object(forKey: Self.automaticKey) as? Bool ?? true
        Self.removeOldModel()
    }

    /// Version 1.1 (7) kept a model of 533 MB on the phone.
    private static func removeOldModel() {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TaskModel", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        UserDefaults.standard.removeObject(forKey: "installedTaskModel")
        UserDefaults.standard.removeObject(forKey: "interruptedTaskSearches")
    }

    func turnOn() {
        isEnabled = true
        isAutomatic = true
        Analytics.shared.track("tasks_turned_on")
    }

    /// Nothing is sent after this, also not what was already waiting.
    func turnOff(in context: ModelContext) {
        isEnabled = false
        problem = nil
        for recording in Self.recordings(.waiting, in: context) {
            recording.taskStatus = .none
        }
        try? context.save()
    }

    func hasWork(in context: ModelContext) -> Bool {
        isEnabled && !Self.recordings(.waiting, in: context).isEmpty
    }

    /// Left "working" means that the app was closed in the middle.
    func recoverInterrupted(in context: ModelContext) {
        guard !isWorking else { return }
        for recording in Self.recordings(.working, in: context) {
            recording.taskStatus = isEnabled ? .waiting : .none
        }
        try? context.save()
    }

    /// Finds tasks in the waiting recordings. Stops early when `shouldPause` says something more urgent came up.
    func findPending(in context: ModelContext, shouldPause: () -> Bool) async {
        guard isEnabled, !isWorking else { return }
        isWorking = true
        // A few more seconds to get the answer when the phone is put away right after talking.
        let extraTime = UIApplication.shared.beginBackgroundTask(withName: "tasks")
        defer {
            isWorking = false
            UIApplication.shared.endBackgroundTask(extraTime)
        }

        while isEnabled, !shouldPause(), let recording = Self.recordings(.waiting, in: context).first {
            recording.taskStatus = .working
            try? context.save()
            let found: Result<[TaskDraft], Error>
            do {
                found = .success(try await TaskServer.find(in: recording.transcript, spokenAt: recording.createdAt))
            } catch {
                found = .failure(error)
            }
            guard !recording.isDeleted, recording.modelContext != nil else { continue }

            switch found {
            case _ where !isEnabled:
                recording.taskStatus = .none
            case .success(let drafts):
                problem = nil
                replaceTasks(of: recording, with: drafts, in: context)
                recording.taskStatus = .done
                Analytics.shared.track("tasks_found")
            case .failure(let error):
                log.error("finding tasks failed: \(error.localizedDescription)")
                if let error = error as? TaskServer.Problem, error != .unreadable {
                    // Tried again when the internet is back, the app is opened or the person asks.
                    recording.taskStatus = .waiting
                    try? context.save()
                    problem = error
                    return
                }
                problem = nil
                recording.taskStatus = .failed
            }
            try? context.save()
        }
    }

    /// Done and hand-edited tasks stay; the rest give way to the new ones.
    private func replaceTasks(of recording: Recording, with drafts: [TaskDraft], in context: ModelContext) {
        func isKept(_ task: TaskItem) -> Bool {
            task.isDone || task.isEdited || task.persistentModelID == openTask
        }
        let old = recording.tasks
        let keptTitles = Set(old.filter(isKept).flatMap { [$0.title.lowercased(), $0.foundTitle.lowercased()] })
        for task in old where !isKept(task) {
            context.delete(task)
        }
        for (position, draft) in drafts.enumerated() where !keptTitles.contains(draft.title.lowercased()) {
            context.insert(TaskItem(draft: draft, position: position, recording: recording))
        }
    }

    private static func recordings(_ status: TaskSearchStatus, in context: ModelContext) -> [Recording] {
        let raw = status.rawValue
        let descriptor = FetchDescriptor<Recording>(
            predicate: #Predicate { $0.taskStatusRaw == raw },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    #if DEBUG
    func showEnabledForDemo() {
        isEnabled = true
    }
    #endif
}
