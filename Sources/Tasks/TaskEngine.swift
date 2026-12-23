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

    @Published private(set) var isWorking = false
    /// How much of a long note is read, 0...1. Nil for a short one.
    @Published private(set) var progress: Double?
    /// The task on the edit screen: a new search must not delete it under the person's hands.
    var openTask: PersistentIdentifier?
    /// What was found in long notes before the search was interrupted.
    private var parts: [PersistentIdentifier: Part] = [:]
    private let log = FactoryCore.Log(category: "tasks")
    private static let automaticKey = "findTasksAutomatically"
    private static let installedKey = "installedTaskModel"
    private static let interruptedKey = "interruptedTaskSearches"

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

    /// "Looking for tasks… 40%"
    var workingText: String {
        String(localized: "Looking for tasks…") + (progress.map { " \(Int($0 * 100))%" } ?? "")
    }

    /// "Download · 533 MB", or what is left to do.
    var downloadText: String {
        let megabytes = ModelDownloader.received(TaskModel.file) / 1_000_000
        if megabytes >= 5 { return String(localized: "Continue the download") + " · \(megabytes) / " + TaskModel.sizeText }
        return String(localized: "Download") + " · " + TaskModel.sizeText
    }

    func install() async {
        guard !isInstalled, !isDownloading else { return }
        state = .downloading(Double(ModelDownloader.received(TaskModel.file)) / Double(TaskModel.bytes))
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
            log.error("task model download failed: \((error as NSError).domain) \((error as NSError).code) \(error.localizedDescription)")
            state = error is CancellationError ? .idle : .failed(ModelDownloader.message(for: error))
        }
    }

    func cancelDownload() {
        ModelDownloader.tasks.cancel()
    }

    /// Picks up a download that went on, or stopped, while the app was closed.
    func continueDownload() async {
        guard ModelDownloader.tasks.isUnfinished
            || (!isInstalled && ModelDownloader.isComplete(TaskModel.file)) else { return }
        await install()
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

    /// Left "working" means that the app was closed in the middle. Tried once more by itself: the second time
    /// it may be this note that closes the app.
    func recoverInterrupted(in context: ModelContext) {
        guard !isWorking else { return }
        let stuck = Self.recordings(.working, in: context)
        guard !stuck.isEmpty else { return }
        let defaults = UserDefaults.standard
        let earlier = defaults.stringArray(forKey: Self.interruptedKey) ?? []
        for recording in stuck {
            recording.taskStatus = earlier.contains(recording.fileName) ? .failed : .waiting
        }
        defaults.set(stuck.map(\.fileName).filter { !earlier.contains($0) }, forKey: Self.interruptedKey)
        try? context.save()
    }

    /// Finds tasks in the waiting recordings. Stops early when `shouldPause` says something more urgent came up.
    /// False when iOS stopped the work because the app is in the background.
    func findPending(in context: ModelContext, shouldPause: () -> Bool) async -> Bool {
        guard isInstalled, !isWorking else { return true }
        isWorking = true
        defer {
            isWorking = false
            progress = nil
            UIApplication.shared.isIdleTimerDisabled = false
        }

        var runner: LlamaRunner?
        while !shouldPause(), let recording = Self.recordings(.waiting, in: context).first {
            if !Foreground.isNow { return false }
            let departures = Foreground.departures
            recording.taskStatus = .working
            try? context.save()
            let note = recording.transcript
            let date = recording.createdAt
            let id = recording.persistentModelID
            do {
                let loaded: LlamaRunner
                if let runner {
                    loaded = runner
                } else {
                    loaded = try await Self.load()
                    runner = loaded
                }
                let start = parts[id].flatMap { $0.note == note ? $0 : nil } ?? Part(note: note)
                let total = TaskRules.parts(of: note).count
                let isLong = total > 5
                progress = isLong ? Double(start.count) / Double(total) : nil
                UIApplication.shared.isIdleTimerDisabled = isLong
                let drafts = try await Self.find(in: note, spokenAt: date, with: loaded, after: start) { part in
                    try Foreground.check(since: departures)
                    if isLong { self.progress = Double(part.count) / Double(total) }
                    guard !recording.isDeleted, recording.modelContext != nil else { return false }
                    self.parts[id] = part
                    return !shouldPause()
                }
                parts[id] = nil
                guard !recording.isDeleted, recording.modelContext != nil else { continue }
                replaceTasks(of: recording, with: drafts, in: context)
                recording.taskStatus = .done
                UserDefaults.standard.removeObject(forKey: Self.interruptedKey)
                Analytics.shared.track("tasks_found")
            } catch is Interrupted {
                guard !recording.isDeleted, recording.modelContext != nil else {
                    parts[id] = nil
                    continue
                }
                // Something new was said. It goes first, then this one goes on from the same place.
                recording.taskStatus = .waiting
                try? context.save()
                break
            } catch {
                log.error("finding tasks failed: \(error.localizedDescription)")
                guard !recording.isDeleted, recording.modelContext != nil else {
                    parts[id] = nil
                    continue
                }
                // An engine that has failed once may fail ever after.
                runner = nil
                // iOS takes the graphics chip away from apps in the background; try again on return.
                if UIApplication.shared.applicationState != .active {
                    recording.taskStatus = .waiting
                    try? context.save()
                    return false
                }
                if error is Foreground.Left {
                    // Already back.
                    recording.taskStatus = .waiting
                } else {
                    parts[id] = nil
                    recording.taskStatus = .failed
                }
            }
            try? context.save()
        }
        return true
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

    /// What is already found in one note.
    struct Part: Sendable {
        let note: String
        var drafts: [TaskDraft] = []
        /// How many pieces of the note are read.
        var count = 0
    }

    private struct Interrupted: Error {}

    /// Reads the note piece by piece. `onPart` answers whether to go on, or throws if the piece cannot be trusted.
    nonisolated static func find(
        in note: String,
        spokenAt date: Date,
        with runner: LlamaRunner,
        after start: Part? = nil,
        onPart: @MainActor (Part) throws -> Bool = { _ in true }
    ) async throws -> [TaskDraft] {
        var found = start ?? Part(note: note)
        let pieces = TaskRules.parts(of: note)
        var unreadable: Error?
        for piece in pieces.dropFirst(found.count) {
            let answer = try runner.complete(TaskPrompt.text(for: piece), grammar: TaskPrompt.grammar)
            do {
                for draft in try TaskRules.drafts(from: answer, note: piece, now: date)
                where !found.drafts.contains(where: { $0.title.lowercased() == draft.title.lowercased() }) {
                    found.drafts.append(draft)
                }
            } catch {
                // One bad answer must not cost the tasks from the rest of the note.
                unreadable = error
            }
            found.count += 1
            let goesOn = try await onPart(found)
            if !goesOn, found.count < pieces.count { throw Interrupted() }
        }
        if found.drafts.isEmpty, let unreadable { throw unreadable }
        return found.drafts
    }
}
