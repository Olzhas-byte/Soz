import Foundation
import SwiftData

/// A task found in a recording. Outlives the recording it came from.
@Model
final class TaskItem {
    var title: String
    /// Time words as spoken, shown when they name no exact day.
    var when: String
    var due: Date?
    var dueHasTime: Bool
    var listRaw: String
    var isDone: Bool
    /// Changed by hand, so finding tasks again must not replace it.
    var isEdited: Bool
    var createdAt: Date
    var position: Int
    /// As it was found, so that a renamed task is not found a second time.
    /// The default value opens databases of earlier versions.
    var foundTitle: String = ""
    /// Ties the task to its reminder, alarm and calendar event. Tasks of earlier versions get it from `TaskSync`.
    var uid: String = ""
    var isAlarm: Bool = false
    var recording: Recording?

    init(draft: TaskDraft, position: Int, recording: Recording) {
        self.title = draft.title
        self.when = draft.when
        self.due = draft.due
        self.dueHasTime = draft.dueHasTime
        self.listRaw = draft.list.rawValue
        self.isDone = false
        self.isEdited = false
        self.createdAt = recording.createdAt
        self.position = position
        self.foundTitle = draft.title
        self.uid = UUID().uuidString
        self.isAlarm = draft.isAlarm
        self.recording = recording
    }

    var list: TaskList {
        get { TaskList(rawValue: listRaw) ?? .other }
        set { listRaw = newValue.rawValue }
    }

    var plan: TaskPlan {
        TaskPlan(id: uid, title: title, when: when, due: due, dueHasTime: dueHasTime, isAlarm: isAlarm, isDone: isDone)
    }

    var isOverdue: Bool {
        guard !isDone, let due else { return false }
        return dueHasTime ? due < Date() : due < Calendar.current.startOfDay(for: Date())
    }

    /// "Tomorrow, 10:00", "by 25 Dec" or the words themselves with the day they were said.
    var timeText: String? {
        guard let due else {
            guard !when.isEmpty else { return nil }
            let isRepeating = when.contains("кажд") || when.contains("every")
            return isRepeating ? when : when + " · " + createdAt.formatted(.dateTime.day().month(.abbreviated))
        }
        let calendar = Calendar.current
        var text: String
        if calendar.isDateInToday(due) {
            text = String(localized: "Today")
        } else if calendar.isDateInTomorrow(due) {
            text = String(localized: "Tomorrow")
        } else if calendar.isDateInYesterday(due) {
            text = String(localized: "Yesterday")
        } else {
            text = due.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        }
        if dueHasTime {
            text += ", " + due.formatted(date: .omitted, time: .shortened)
        } else if let part = TimeFinder.dayPart(when) {
            text += ", " + part
        }
        return TimeFinder.isDeadline(when) ? String(localized: "Due:") + " " + text : text
    }
}

/// Where a recording is on the way to its tasks.
enum TaskSearchStatus: String {
    case none
    case waiting
    case working
    case done
    case failed
}

extension TaskList {
    var title: String {
        switch self {
        case .work: return String(localized: "Work")
        case .personal: return String(localized: "Personal")
        case .home: return String(localized: "Home")
        case .shopping: return String(localized: "Shopping")
        case .health: return String(localized: "Health")
        case .finance: return String(localized: "Money")
        case .study: return String(localized: "Study")
        case .other: return String(localized: "Other")
        }
    }

    var icon: String {
        switch self {
        case .work: return "briefcase"
        case .personal: return "person"
        case .home: return "house"
        case .shopping: return "cart"
        case .health: return "heart"
        case .finance: return "creditcard"
        case .study: return "book"
        case .other: return "tray"
        }
    }
}
