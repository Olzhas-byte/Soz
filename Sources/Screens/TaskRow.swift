import SwiftData
import SwiftUI
import FactoryAnalytics
import FactoryDesign

/// One task: tick it off, move it to another list with the icon, tap the text to edit.
struct TaskRow: View {
    @Environment(\.theme) private var theme
    @Environment(\.modelContext) private var context

    let task: TaskItem
    let onEdit: () -> Void

    @EnvironmentObject private var reminders: TaskReminders

    private var hasAlarm: Bool {
        reminders.enabled.contains(.alarms) && task.plan.alarm() != nil
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Button {
                task.isDone.toggle()
                try? context.save()
                Analytics.shared.track("task_toggled")
            } label: {
                Image(systemName: task.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(task.isDone ? theme.accent : theme.textSecondary)
                    .padding(12)
                    .contentShape(Rectangle())
            }
            // Easy to hit with a thumb, at the same place on the screen.
            .padding(-12)
            .accessibilityLabel(Text(task.isDone ? String(localized: "Mark as not done") : String(localized: "Mark as done")))

            Button(action: onEdit) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(task.title)
                        .font(theme.font(.body))
                        .strikethrough(task.isDone)
                        .foregroundStyle(task.isDone ? theme.textSecondary : theme.textPrimary)
                        .multilineTextAlignment(.leading)
                    if let time = task.timeText {
                        // The clock stands for an alarm that is really set.
                        (hasAlarm ? Text(Image(systemName: "alarm")) + Text(verbatim: " " + time) : Text(time))
                            .font(theme.font(.footnote))
                            .foregroundStyle(task.isOverdue ? theme.accent : theme.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }

            Menu {
                Picker("List", selection: Binding(
                    get: { task.list },
                    set: { list in
                        task.list = list
                        task.isEdited = true
                        try? context.save()
                    }
                )) {
                    ForEach(TaskList.allCases, id: \.self) { list in
                        Label(list.title, systemImage: list.icon).tag(list)
                    }
                }
            } label: {
                Image(systemName: task.list.icon)
                    .foregroundStyle(theme.textSecondary)
                    .frame(width: 32, height: 24)
                    .padding(10)
                    .contentShape(Rectangle())
            }
            .padding(-10)
            .accessibilityLabel(Text("List") + Text(verbatim: ": " + task.list.title))
        }
        // Several buttons in one list row work separately only with an explicit style.
        .buttonStyle(.plain)
        .padding(.vertical, 6)
    }
}

/// Everything about a task that can be changed.
struct TaskEditView: View {
    @Environment(\.theme) private var theme
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var engine: TaskEngine
    @EnvironmentObject private var reminders: TaskReminders
    @ObservedObject private var request = RecordingRequest.shared

    let task: TaskItem

    @State private var title = ""
    @State private var list = TaskList.other
    @State private var hasDay = false
    @State private var hasTime = false
    @State private var due = Date()
    @State private var isAlarm = false
    @State private var isDenied = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Task", text: $title, axis: .vertical)
                    Picker("List", selection: $list) {
                        ForEach(TaskList.allCases, id: \.self) { list in
                            Label(list.title, systemImage: list.icon).tag(list)
                        }
                    }
                }
                Section {
                    Toggle("Date", isOn: $hasDay.animation())
                    if hasDay {
                        DatePicker("Day", selection: $due, displayedComponents: .date)
                        Toggle("Time", isOn: $hasTime.animation())
                        if hasTime {
                            DatePicker("Time", selection: $due, displayedComponents: .hourAndMinute)
                            if TaskReminders.hasAlarms {
                                Toggle("Alarm", isOn: Binding(get: { isAlarm }, set: setAlarm))
                                    .modifier(PermissionAlert(isPresented: $isDenied))
                            }
                        }
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        if !task.when.isEmpty {
                            Text(String(localized: "You said:") + " " + task.when)
                        }
                        if hasDay, !reminders.enabled.contains(.notifications) {
                            Text("Reminders are off. Turn them on in Settings, Tasks.")
                        }
                    }
                }
                Section {
                    Button("Delete task", role: .destructive) { delete() }
                }
            }
            .scrollContentBackground(.hidden)
            .factoryScreen()
            .tint(theme.accent)
            .navigationTitle("Task")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .interactiveDismissDisabled(isChanged)
        // The widget or the Action button asks for the recorder: keep the changes and make room.
        .onChange(of: request.isPending) { _, isPending in
            guard isPending else { return }
            if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { dismiss() } else { save() }
        }
        .onDisappear {
            request.isSheetOpen = false
            engine.openTask = nil
        }
        .onAppear {
            request.isSheetOpen = true
            engine.openTask = task.persistentModelID
            title = task.title
            list = task.list
            hasDay = task.due != nil
            hasTime = task.dueHasTime
            due = task.due ?? Date()
            isAlarm = task.isAlarm && (!TaskReminders.hasAlarms || reminders.enabled.contains(.alarms))
        }
    }

    /// The first alarm asks for the permission.
    private func setAlarm(_ isOn: Bool) {
        guard isOn else {
            isAlarm = false
            return
        }
        Task {
            isAlarm = await reminders.set(.alarms, on: true)
            isDenied = !isAlarm
        }
    }

    private var isChanged: Bool {
        title != task.title || list != task.list || hasDay != (task.due != nil)
            || (hasDay && (due != task.due || hasTime != task.dueHasTime || isAlarm != task.isAlarm))
    }

    /// After the screen has closed: until then it still shows the task.
    private func delete() {
        let task = self.task
        let context = self.context
        dismiss()
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            context.delete(task)
            try? context.save()
        }
    }

    private func save() {
        let newDue = hasDay ? (hasTime ? due : Calendar.current.startOfDay(for: due)) : nil
        if newDue != task.due || hasTime != task.dueHasTime {
            task.due = newDue
            task.dueHasTime = hasDay && hasTime
            // The spoken words no longer describe the date.
            task.when = ""
        }
        task.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        task.list = list
        task.isAlarm = isAlarm && hasDay && hasTime
        task.isEdited = true
        try? context.save()
        dismiss()
    }
}
