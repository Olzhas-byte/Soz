// Shows what the app makes of the server's answers: apply answers.json
import Foundation

var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(secondsFromGMT: 5 * 3600)!
calendar.firstWeekday = 2
// Tuesday, 22 December 2026, 12:00.
let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 12))!
let format = DateFormatter()
format.calendar = calendar
format.timeZone = calendar.timeZone
let notes = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))) as! [[String: Any]]
for note in notes {
    let drafts = try TaskRules.drafts(from: JSONSerialization.data(withJSONObject: note), now: now, calendar: calendar)
    print(note["note"]!)
    for draft in drafts {
        format.dateFormat = draft.dueHasTime ? "MM-dd HH:mm" : "MM-dd"
        print("    \(draft.title) | \(draft.when) | \(draft.due.map(format.string) ?? "-") | \(draft.list.rawValue)\(draft.isAlarm ? " | ALARM" : "")")
    }
}
