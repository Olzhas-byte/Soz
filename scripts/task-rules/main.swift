// Checks the time and task rules without a Mac:
// swiftc Sources/Tasks/TimeFinder.swift Sources/Tasks/TaskDraft.swift Sources/Reminders/TaskPlan.swift scripts/task-rules/main.swift -o /tmp/rules && /tmp/rules
import Foundation

var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(secondsFromGMT: 5 * 3600)!
calendar.firstWeekday = 2
// Tuesday, 22 December 2026, 12:00.
let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 12))!
let finder = TimeFinder(now: now, calendar: calendar)
let format = DateFormatter()
format.calendar = calendar
format.timeZone = calendar.timeZone
format.locale = Locale(identifier: "en_US_POSIX")

var failures = 0
func check(_ name: String, _ got: String, _ expected: String) {
    guard got != expected else { return }
    failures += 1
    print("FAIL \(name)\n  got      \(got)\n  expected \(expected)")
}
func time(_ words: String, isAlarm: Bool = false) -> String {
    guard let found = finder.find(in: words, isAlarm: isAlarm) else { return "-" }
    format.dateFormat = found.hasTime ? "MM-dd HH:mm" : "MM-dd"
    return format.string(from: found.date)
}

// The time words as the server quotes them.
let phrases: [(String, String)] = [
    ("завтра в 10 утра", "12-23 10:00"),
    ("до пятницы", "12-25"),
    ("вечером", "12-22"),
    ("на следующей неделе", "-"),
    ("на четверг в 3 часа", "12-24 15:00"),
    ("до двадцатого числа", "01-20"),
    ("до восьми", "12-23 08:00"),
    ("в субботу утром", "12-26"),
    ("через неделю", "12-29"),
    ("каждый вечер", "-"),
    ("до конца месяца", "12-31"),
    ("на 5 января", "01-05"),
    ("в 8 вечера", "12-22 20:00"),
    ("летом", "-"),
    ("во вторник в 14:00", "12-29 14:00"),
    ("в понедельник в 9", "12-28 09:00"),
    ("сегодня до шести вечера", "12-22 18:00"),
    ("послезавтра в 11", "12-24 11:00"),
    ("через два часа", "12-22 14:00"),
    ("через полчаса", "12-22 12:30"),
    ("к концу недели", "12-27"),
    ("на следующих выходных", "01-02"),
    ("до 25 декабря", "12-25"),
    ("в феврале", "-"),
    ("в среду в два часа дня", "12-23 14:00"),
    ("завтра в десять", "12-23 10:00"),
    ("в следующую пятницу", "01-01"),
    ("двадцать пятого декабря", "12-25"),
    ("в 3", "12-22 15:00"),
    ("с утра", "12-23"),
    ("завтра с утра в 8", "12-23 08:00"),
    ("в субботу с самого утра", "12-26"),
    ("днём", "12-22"),
    ("завтра в одиннадцать", "12-23 11:00"),
    ("в пять утра завтра", "12-23 05:00"),
    ("до полудня", "12-23 12:00"),
    ("ертең сағат онда", "12-23 10:00"),
    ("жұмаға дейін", "12-25"),
    ("кешке", "12-22"),
    ("сенбіде", "12-26"),
    ("сәрсенбіде", "12-23"),
    ("таңертең", "12-23"),
    ("tomorrow at 10", "12-23 10:00"),
    ("by friday", "12-25"),
    ("at 5", "12-22 17:00"),
    ("next monday at 9:30 am", "12-28 09:30"),
    ("in two hours", "12-22 14:00"),
    ("on january 5th", "01-05"),
    ("every morning", "-"),
    ("by the end of the week", "12-27"),
    ("tonight", "12-22"),
    ("полседьмого утра", "12-23 06:30"),
    ("в половине восьмого вечера", "12-22 19:30"),
    ("завтра в шесть тридцать", "12-23 18:30"),
    ("без пятнадцати семь вечера", "12-22 18:45"),
    ("к десяти сорок пять", "12-23 10:45"),
    ("завтра в 10:30", "12-23 10:30"),
    ("в 19.45", "12-22 19:45"),
    ("на среду, нет, подожди, на четверг в 3 часа", "12-24 15:00"),
    ("во вторник, точнее в среду, в два часа дня", "12-23 14:00"),
    ("tomorrow at seven thirty am", "12-23 07:30"),
    ("after lunch", "12-22"),
    ("в обед", "12-22"),
    ("после обеда", "12-22"),
    ("в выходные", "12-26"),
    ("сегодня", "12-22"),
    ("завтра", "12-23"),
    ("", "-"),
]
for (words, expected) in phrases { check(words, time(words), expected) }
for (words, expected) in [("на семь утра", "12-23 07:00"), ("в шесть тридцать", "12-23 06:30"), ("завтра в шесть", "12-23 06:00"), ("at 6", "12-23 06:00"), ("в 8 вечера", "12-22 20:00")] {
    check("alarm " + words, time(words, isAlarm: true), expected)
}

func drafts(_ json: String) -> String {
    guard let drafts = try? TaskRules.drafts(from: Data(json.utf8), now: now, calendar: calendar) else { return "error" }
    return drafts.map { "\($0.title)/\($0.when)/\($0.list.rawValue)\($0.isAlarm ? "/alarm" : "")" }.joined(separator: "; ")
}
check("drafts", drafts(#"{"tasks":[{"title":"позвонить Тимуру","when":"Завтра в 10 утра","alarm":false,"list":"work"},{"title":" ","when":"","alarm":false,"list":"work"},{"title":"Купить молоко","when":"","list":"nope"},{"title":"Проснуться","when":"в 7","alarm":true,"list":"personal"}]}"#), "Позвонить Тимуру/завтра в 10 утра/work; Купить молоко//other; Проснуться/в 7/personal/alarm")
check("empty", drafts(#"{"tasks":[]}"#), "")
check("nonsense", drafts(#"{"error":"x"}"#), "error")

// Reminders: `now` is Tuesday noon.
func plan(day: Int, hour: Int? = nil, when: String = "", isAlarm: Bool = false, isDone: Bool = false) -> TaskPlan {
    let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: day))!
    let due = hour.map { calendar.date(bySettingHour: $0, minute: 0, second: 0, of: start)! } ?? start
    return TaskPlan(id: "", title: "", when: when, due: due, dueHasTime: hour != nil, isAlarm: isAlarm, isDone: isDone)
}
func reminder(_ plan: TaskPlan, before: Int = 0) -> String {
    format.dateFormat = "MM-dd HH:mm"
    return plan.reminder(minutesBefore: before, now: now, calendar: calendar).map(format.string) ?? "-"
}
let reminders: [(String, String, String)] = [
    ("on time", reminder(plan(day: 23, hour: 10)), "12-23 10:00"),
    ("earlier", reminder(plan(day: 23, hour: 10), before: 30), "12-23 09:30"),
    ("too late for earlier", reminder(plan(day: 22, hour: 13), before: 60), "12-22 13:00"),
    ("morning of the day", reminder(plan(day: 25, when: "до пятницы")), "12-25 09:00"),
    ("evening", reminder(plan(day: 22, when: "вечером")), "12-22 18:00"),
    ("today", reminder(plan(day: 22, when: "сегодня")), "12-22 18:00"),
    ("past", reminder(plan(day: 21, hour: 10)), "-"),
    ("yesterday", reminder(plan(day: 21)), "-"),
    ("done", reminder(plan(day: 23, hour: 10, isDone: true)), "-"),
    ("alarm", plan(day: 23, hour: 7, isAlarm: true).alarm(now: now).map(format.string) ?? "-", "12-23 07:00"),
    ("alarm without an hour", plan(day: 23, isAlarm: true).alarm(now: now).map(format.string) ?? "-", "-"),
]
for (name, got, expected) in reminders { check("reminder " + name, got, expected) }

let long = String(repeating: "Надо сделать одно дело и потом другое. ", count: 700)
let parts = TaskRules.parts(of: long)
check("parts", "\(parts.allSatisfy { $0.count <= 10_000 }) \(parts.joined(separator: " ") == long.trimmingCharacters(in: .whitespaces))", "true true")
let endless = String(repeating: "слово ", count: 5000).trimmingCharacters(in: .whitespaces)
check("endless", "\(TaskRules.parts(of: endless).allSatisfy { $0.count <= 10_000 }) \(TaskRules.parts(of: endless).joined(separator: " ") == endless)", "true true")

print(failures == 0 ? "All \(phrases.count + reminders.count + 10) checks passed" : "\(failures) checks failed")
exit(failures == 0 ? 0 : 1)
