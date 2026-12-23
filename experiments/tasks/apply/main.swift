// Runs the app's own rules over the model's answers: one {"note","answer"} per line in, one list of tasks out.
import Foundation

var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(secondsFromGMT: 5 * 3600)!
calendar.firstWeekday = 2
// Tuesday, 22 December 2026, 12:00.
let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 12))!
let format = DateFormatter()
format.calendar = calendar
format.timeZone = calendar.timeZone
format.dateFormat = "MM-dd HH:mm"
struct Input: Decodable { var note: String; var answer: String }
struct Output: Encodable { var title: String; var when: String; var list: String; var due: String? }
while let line = readLine() {
    let input = try JSONDecoder().decode(Input.self, from: Data(line.utf8))
    let drafts = (try? TaskRules.drafts(from: input.answer, note: input.note, now: now, calendar: calendar)) ?? []
    let output = drafts.map { Output(title: $0.title, when: $0.when, list: $0.list.rawValue, due: $0.due.map(format.string)) }
    print(String(data: try JSONEncoder().encode(output), encoding: .utf8)!)
}
