import Foundation
import SwiftData
import UIKit
import FactoryAnalytics
import FactoryCore

/// Owns the task model: download, removal and turning transcripts into tasks.
@MainActor
final class TaskEngine: ObservableObject {
    enum State: Equatable {
        case idle
        case downloading(Double)
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var isInstalled: Bool
    /// Look for tasks in every new recording without asking.
    @Published var isAutomatic: Bool {
        didSet { UserDefaults.standard.set(isAutomatic, forKey: Self.automaticKey) }
    }

    private(set) var isWorking = false
    private let log = FactoryCore.Log(category: "tasks")
    private static let automaticKey = "findTasksAutomatically"
    private static let installedKey = "installedTaskModel"

    init() {
        let defaults = UserDefaults.standard
        isInstalled = defaults.string(forKey: Self.installedKey) == TaskModel.name
            && FileManager.default.fileExists(atPath: TaskModel.location.path)
        isAutomatic = defaults.object(forKey: Self.automaticKey) as? Bool ?? true
    }

    var isDownloading: Bool {
        if case .downloading = state { return true }
        return false
    }

    func install() async {
        guard !isInstalled, !isDownloading else { return }
        state = .downloading(0)
        do {
            try await Self.download { [weak self] fraction in
                Task { @MainActor in
                    guard let self, self.isDownloading else { return }
                    self.state = .downloading(fraction)
                }
            }
            UserDefaults.standard.set(TaskModel.name, forKey: Self.installedKey)
            isInstalled = true
            state = .idle
            Analytics.shared.track("task_model_installed")
        } catch {
            log.error("task model download failed: \(error.localizedDescription)")
            state = .failed(String(localized: "Could not download the model. Check the internet connection and try again."))
        }
    }

    func remove() {
        guard !isWorking else { return }
        try? FileManager.default.removeItem(at: TaskModel.location)
        UserDefaults.standard.removeObject(forKey: Self.installedKey)
        isInstalled = false
        state = .idle
    }

    func hasWork(in context: ModelContext) -> Bool {
        isInstalled && !Self.recordings(.waiting, in: context).isEmpty
    }

    /// Finds tasks in the waiting recordings. Stops early when `shouldPause` says something more urgent came up.
    /// False when iOS stopped the work because the app is in the background.
    func findPending(in context: ModelContext, shouldPause: () -> Bool) async -> Bool {
        guard isInstalled, !isWorking else { return true }
        isWorking = true
        defer { isWorking = false }

        // Left "working" means iOS closed the app in the middle. Not retried by itself: it could close again.
        for recording in Self.recordings(.working, in: context) {
            recording.taskStatus = .failed
        }
        guard hasWork(in: context) else {
            try? context.save()
            return true
        }

        var runner: LlamaRunner?
        while !shouldPause(), let recording = Self.recordings(.waiting, in: context).first {
            recording.taskStatus = .working
            try? context.save()
            let note = recording.transcript
            let date = recording.createdAt
            do {
                let loaded: LlamaRunner
                if let runner {
                    loaded = runner
                } else {
                    loaded = try await Self.load()
                    runner = loaded
                }
                let drafts = try await Self.find(in: note, spokenAt: date, with: loaded)
                guard !recording.isDeleted, recording.modelContext != nil else { continue }
                Self.replaceTasks(of: recording, with: drafts, in: context)
                recording.taskStatus = .done
                Analytics.shared.track("tasks_found")
            } catch {
                log.error("finding tasks failed: \(error.localizedDescription)")
                guard !recording.isDeleted, recording.modelContext != nil else { continue }
                // iOS takes the graphics chip away from apps in the background; try again on return.
                if UIApplication.shared.applicationState != .active {
                    recording.taskStatus = .waiting
                    try? context.save()
                    return false
                }
                recording.taskStatus = .failed
            }
            try? context.save()
        }
        return true
    }

    /// Done and hand-edited tasks stay; the rest give way to the new ones.
    private static func replaceTasks(of recording: Recording, with drafts: [TaskDraft], in context: ModelContext) {
        let kept = recording.tasks.filter { $0.isDone || $0.isEdited }
        for task in recording.tasks where !task.isDone && !task.isEdited {
            context.delete(task)
        }
        let keptTitles = Set(kept.map { $0.title.lowercased() })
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
    func showInstalledForDemo() {
        isInstalled = true
    }
    #endif

    // MARK: - Work off the main actor

    private nonisolated static func download(onProgress: @escaping @Sendable (Double) -> Void) async throws {
        try await TaskModel.download(onProgress: onProgress)
    }

    nonisolated static func load() async throws -> LlamaRunner {
        try LlamaRunner(path: TaskModel.location.path)
    }

    nonisolated static func find(in note: String, spokenAt date: Date, with runner: LlamaRunner) async throws -> [TaskDraft] {
        var drafts: [TaskDraft] = []
        for part in TaskRules.parts(of: note) {
            let answer = try runner.complete(TaskPrompt.shared.text(for: part), grammar: TaskPrompt.grammar)
            for draft in try TaskRules.drafts(from: answer, note: part, now: date)
            where !drafts.contains(where: { $0.title.lowercased() == draft.title.lowercased() }) {
                drafts.append(draft)
            }
        }
        return drafts
    }
}
