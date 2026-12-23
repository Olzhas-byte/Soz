import Foundation

/// Where a task belongs. Raw values are what the server answers with.
enum TaskList: String, CaseIterable, Codable {
    case work, personal, home, shopping, health, finance, study, other
}

/// One task found in a note, before it is saved.
struct TaskDraft: Equatable, Sendable {
    var title: String
    var when: String
    var due: Date?
    var dueHasTime: Bool
    var list: TaskList
    /// The speaker asked for an alarm, not just a reminder.
    var isAlarm = false
}

/// Cutting a note into parts and reading the server's answer. Foundation only, checked by `scripts/task-rules`.
enum TaskRules {
    private struct Answer: Decodable {
        struct Item: Decodable {
            var title: String
            var when: String
            var alarm: Bool?
            var list: String
        }
        var tasks: [Item]
    }

    /// The server takes notes up to 12 000 characters; an hour of speech is longer.
    static func parts(of note: String, limit: Int = 10_000) -> [String] {
        // A sentence ends at a full stop, a question or an exclamation mark followed by a space.
        let sentences = note
            .replacingOccurrences(of: "(?<=[.!?…])\\s+", with: "\n", options: .regularExpression)
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        var parts: [String] = []
        for sentence in sentences {
            for piece in pieces(of: sentence, limit: limit) {
                if let last = parts.last, last.count + piece.count + 1 <= limit {
                    parts[parts.count - 1] = last + " " + piece
                } else {
                    parts.append(piece)
                }
            }
        }
        return parts
    }

    /// A sentence without a single full stop can run for minutes; cut it between words.
    private static func pieces(of sentence: String, limit: Int) -> [String] {
        guard sentence.count > limit else { return [sentence] }
        var pieces: [String] = []
        var current = ""
        for word in sentence.split(separator: " ") {
            if !current.isEmpty, current.count + word.count + 1 > limit {
                pieces.append(current)
                current = ""
            }
            current += current.isEmpty ? String(word) : " " + word
        }
        return current.isEmpty ? pieces : pieces + [current]
    }

    /// Reads the server's JSON. `now` is when the note was spoken: "tomorrow" counts from then.
    static func drafts(from json: Data, now: Date, calendar: Calendar = .current) throws -> [TaskDraft] {
        let finder = TimeFinder(now: now, calendar: calendar)
        var drafts: [TaskDraft] = []
        for item in try JSONDecoder().decode(Answer.self, from: json).tasks {
            let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }
            let when = item.when.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let isAlarm = item.alarm ?? false
            let time = finder.find(in: when, isAlarm: isAlarm)
            let draft = TaskDraft(
                title: title.prefix(1).uppercased() + title.dropFirst(),
                when: when,
                due: time?.date,
                dueHasTime: time?.hasTime ?? false,
                list: TaskList(rawValue: item.list) ?? .other,
                isAlarm: isAlarm
            )
            if !drafts.contains(draft) { drafts.append(draft) }
        }
        return drafts
    }
}
