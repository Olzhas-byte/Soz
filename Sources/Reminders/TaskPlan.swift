import Foundation

/// When to remind of a task. Foundation only, checked by `scripts/task-rules`.
struct TaskPlan: Sendable {
    var id: String
    var title: String
    /// Time words as spoken: "in the evening" moves the reminder.
    var when: String
    var due: Date?
    var dueHasTime: Bool
    var isAlarm: Bool
    var isDone: Bool

    /// Changes when the calendar event or the alarm has to change.
    var signature: String {
        "\(due?.timeIntervalSince1970 ?? 0)|\(dueHasTime)|\(title)"
    }

    /// Nil when it is too late or there is no date.
    func reminder(minutesBefore: Int, now: Date = Date(), calendar: Calendar = .current) -> Date? {
        guard !isDone, let due else { return nil }
        var date = due
        if dueHasTime {
            let earlier = due.addingTimeInterval(TimeInterval(-60 * minutesBefore))
            if earlier > now { date = earlier }
        } else {
            func at(_ hour: Int) -> Date { calendar.date(bySettingHour: hour, minute: 0, second: 0, of: due) ?? due }
            date = at(TimeFinder.reminderHour(for: when))
            // Said at noon for today: the morning is gone, the evening is not.
            if date <= now { date = at(18) }
        }
        return date > now ? date : nil
    }

    func alarm(now: Date = Date()) -> Date? {
        guard isAlarm, !isDone, dueHasTime, let due, due > now else { return nil }
        return due
    }
}
