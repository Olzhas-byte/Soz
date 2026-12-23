import SwiftData
import SwiftUI
import FactoryDesign

/// All tasks grouped by list, finished ones at the bottom.
struct TasksListView: View {
    @Environment(\.theme) private var theme
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var engine: TaskEngine
    @EnvironmentObject private var queue: WorkQueue
    @EnvironmentObject private var speech: SpeechEngine
    @Query(sort: \TaskItem.createdAt, order: .reverse) private var tasks: [TaskItem]
    @Query(filter: #Predicate<Recording> { $0.taskStatusRaw == "waiting" || $0.taskStatusRaw == "working" || $0.statusRaw == "transcribing" || $0.statusRaw == "waiting" })
    private var unfinished: [Recording]
    @Query(filter: #Predicate<Recording> { ($0.taskStatusRaw == "none" || $0.taskStatusRaw == "failed") && $0.statusRaw == "done" })
    private var older: [Recording]
    @Query(sort: \Recording.createdAt, order: .reverse) private var recordings: [Recording]

    let search: String

    @State private var editing: TaskItem?
    @State private var showDone = false

    /// Without the speech model a new recording waits for a tap, not for its turn.
    private var inProgress: [Recording] {
        unfinished.filter { $0.status != .waiting || speech.installedModel != nil }
    }

    private var filtered: [TaskItem] {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return tasks }
        return tasks.filter { $0.title.matches(query) }
    }

    /// Soonest first, tasks without a date after them.
    private func open(in list: TaskList) -> [TaskItem] {
        filtered
            .filter { !$0.isDone && $0.list == list }
            .sorted { first, second in
                switch (first.due, second.due) {
                case let (a?, b?) where a != b: return a < b
                case (_?, nil): return true
                case (nil, _?): return false
                default:
                    return first.createdAt == second.createdAt ? first.position < second.position : first.createdAt > second.createdAt
                }
            }
    }

    /// The list with the nearest task comes first.
    private var lists: [TaskList] {
        let nearest = Dictionary(uniqueKeysWithValues: TaskList.allCases.map { ($0, open(in: $0).first?.due ?? .distantFuture) })
        return TaskList.allCases.enumerated()
            .sorted { first, second in
                let a = nearest[first.element]!, b = nearest[second.element]!
                return a == b ? first.offset < second.offset : a < b
            }
            .map(\.element)
    }

    /// Why the newest recording gave no tasks.
    @ViewBuilder
    private var lastResult: some View {
        if engine.isInstalled, search.isEmpty, let last = recordings.first, last.tasks.isEmpty {
            if last.taskStatus == .done || (last.status == .done && last.transcript.isEmpty) {
                Text("No tasks in the last recording.")
                    .font(theme.font(.footnote))
                    .foregroundStyle(theme.textSecondary)
            } else if last.status == .failed {
                Text("The last recording could not be transcribed.")
                    .font(theme.font(.footnote))
                    .foregroundStyle(theme.accent)
            } else if last.taskStatus == .failed {
                Button {
                    queue.findTasks(in: last, context: context)
                } label: {
                    Text("Could not find tasks in the last recording. Tap to try again.")
                        .font(theme.font(.footnote))
                        .foregroundStyle(theme.accent)
                }
            } else if last.status == .waiting, speech.installedModel == nil {
                SpeechModelCard()
            }
        }
    }

    var body: some View {
        Group {
            if tasks.isEmpty, inProgress.isEmpty || !engine.isInstalled {
                empty
            } else {
                list
            }
        }
        .sheet(item: $editing) { task in
            TaskEditView(task: task)
        }
    }

    private var list: some View {
        List {
            if !engine.isInstalled {
                TaskModelCard()
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if engine.isInstalled, !inProgress.isEmpty {
                HStack(spacing: 12) {
                    ProgressView()
                    Text(engine.workingText)
                        .foregroundStyle(theme.textSecondary)
                }
                .font(theme.font(.body))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            lastResult
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            if filtered.contains(where: { !$0.isDone && $0.due != nil }) {
                Text("Soz shows the date but does not send reminders yet.")
                    .font(theme.font(.footnote))
                    .foregroundStyle(theme.textSecondary)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if filtered.isEmpty, !search.isEmpty {
                Text("Nothing found")
                    .font(theme.font(.body))
                    .foregroundStyle(theme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            ForEach(lists, id: \.self) { list in
                let items = open(in: list)
                if !items.isEmpty {
                    Section {
                        rows(items)
                    } header: {
                        Label(list.title, systemImage: list.icon)
                            .font(theme.font(.subheadline, weight: .semibold))
                            .foregroundStyle(theme.textSecondary)
                    }
                }
            }
            let done = filtered.filter(\.isDone)
            if !done.isEmpty {
                Section {
                    if showDone {
                        rows(done)
                    }
                } header: {
                    Button {
                        withAnimation { showDone.toggle() }
                    } label: {
                        HStack {
                            Text(String(localized: "Done") + " · \(done.count)")
                            Spacer()
                            Image(systemName: showDone ? "chevron.up" : "chevron.down")
                        }
                        .font(theme.font(.subheadline, weight: .semibold))
                        .foregroundStyle(theme.textSecondary)
                    }
                }
            }
            olderButton
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            Color.clear
                .frame(height: 96)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private func rows(_ items: [TaskItem]) -> some View {
        ForEach(items) { task in
            TaskRow(task: task) { editing = task }
                .listRowBackground(Color.clear)
                .listRowSeparatorTint(theme.surface)
        }
        .onDelete { offsets in
            for task in offsets.map({ items[$0] }) {
                context.delete(task)
            }
            try? context.save()
        }
    }

    @ViewBuilder
    private var olderButton: some View {
        let count = WorkQueue.unsearched(in: older).count
        if engine.isInstalled, count > 0 {
            Button {
                queue.findTasks(inOlder: older, context: context)
            } label: {
                Text(String(localized: "Look in older recordings") + " · \(count)")
            }
            .buttonStyle(.factorySecondary)
        }
    }

    private var empty: some View {
        ScrollView {
            VStack(spacing: 12) {
                Image(systemName: "checklist")
                    .font(.system(size: 44))
                    .foregroundStyle(theme.textSecondary)
                Text("No tasks yet")
                    .font(theme.font(.title3, weight: .semibold))
                Text(!engine.isInstalled && speech.installedModel != nil && !WorkQueue.unsearched(in: older).isEmpty
                    ? "Download the model below, and Soz will find the tasks in what you have already said."
                    : "Say what you have to do, for example: “Tomorrow at ten call Tim and buy milk.”")
                    .font(theme.font(.body))
                    .foregroundStyle(theme.textSecondary)
                    .multilineTextAlignment(.center)
                lastResult
                if speech.installedModel == nil {
                    // Tasks come from text, so the speech model goes first.
                    if !(recordings.first?.status == .waiting && engine.isInstalled) { SpeechModelCard() }
                } else if !engine.isInstalled {
                    TaskModelCard()
                        .padding(.top, 12)
                }
                olderButton
                    .padding(.top, 12)
            }
            .padding(24)
            // The record button lies over the bottom of the screen.
            .padding(.bottom, 96)
        }
    }
}

/// What the task model is, its size and the download button.
struct TaskModelCard: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var engine: TaskEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Turn speech into tasks")
                .font(theme.font(.headline))
            Text("A second model reads the text and picks out what to do, when and for which list. It works on this iPhone, without the internet.")
                .font(theme.font(.footnote))
                .foregroundStyle(theme.textSecondary)
            if case .downloading(let progress) = engine.state {
                DownloadStatusView(fraction: progress, bytes: TaskModel.bytes, onCancel: { engine.cancelDownload() })
            } else {
                if case .failed(let message) = engine.state {
                    Text(message)
                        .font(theme.font(.footnote))
                        .foregroundStyle(theme.accent)
                }
                DownloadButton(title: engine.downloadText, size: TaskModel.sizeText) {
                    Task { await engine.install() }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .factoryCard()
    }
}
