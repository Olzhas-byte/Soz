import Foundation

/// Where a task belongs. Raw values are what the model answers with.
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
}

/// Everything around the model that needs no model: cutting a note into parts,
/// reading the answer and cleaning up what it says. Foundation only, checked by `scripts/task-rules`.
enum TaskRules {
    private struct Answer: Decodable {
        struct Item: Decodable {
            var source: String
            var title: String
            var list: String
        }
        var tasks: [Item]
    }

    /// Which prompt fits the note: ru, kk or en.
    static func language(of note: String) -> String {
        let letters = note.lowercased().unicodeScalars
        if letters.contains(where: { "әғқңөұүһі".unicodeScalars.contains($0) }) { return "kk" }
        let latin = letters.filter { ("a"..."z").contains($0) }.count
        let cyrillic = letters.filter { ("а"..."я").contains($0) }.count
        return latin > cyrillic ? "en" : "ru"
    }

    /// Words that settle the list better than a small model does. First match wins.
    private static let listWords: [(TaskList, String)] = [
        (.shopping, "купи|куплю|покуп|buy(?!\\p{L})|сатып ал"),
        (.health, "врач|доктор|стоматолог|анализ|таблет|витамин|лекарств|поликлиник|больниц|doctor|dentist|pills|vitamin|medicine|дәрігер"),
        (.study, "урок|домашк|домашн\\p{L}+ задани|экзамен|семинар|курсов|лекци|реферат|homework|exam(?!\\p{L})|lecture"),
        (.finance, "оплат|заплат|кредит|налог|pay(?!\\p{L})|bills?(?!\\p{L})|tax"),
        (.work, "клиент|отч[её]т|смет[аыуе]|договор(?!и)|созвон|совещан|план[её]рк|презентаци|макет|коллег|client|report|meeting|presentation|жиналыс"),
        (.home, "цветы|бель[ёе]|кран(?!\\p{L})|обогревател|мусор|посуд|пропылесос|постира|laundry|plants|trash"),
    ]

    static func list(for title: String, model: TaskList) -> TaskList {
        listWords.first { _, words in
            title.range(of: "(?<!\\p{L})(?:\(words))", options: [.regularExpression, .caseInsensitive]) != nil
        }?.0 ?? model
    }

    /// Long notes go to the model in parts: a small model loses track of long text.
    static func parts(of note: String, limit: Int = 400) -> [String] {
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

    /// Turns the model's JSON into drafts. `now` is when the note was spoken: "tomorrow" counts from then.
    static func drafts(from json: String, note: String, now: Date, calendar: Calendar = .current) throws -> [TaskDraft] {
        let finder = TimeFinder(now: now, calendar: calendar)
        var seen = Set<String>()
        return try decode(json).tasks.compactMap { item in
            let raw = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { return nil }
            // A quote that is not in the note was made up; then only the title can be trusted.
            let isQuote = !item.source.isEmpty && plain(note).contains(plain(item.source))
            let time = (isQuote ? finder.find(in: item.source) : nil) ?? finder.find(in: raw)
            // A title without a single word from the note was invented or translated: use the speaker's words.
            let isOwnWords = sharesWords(raw, with: note)
            guard isOwnWords || isQuote else { return nil }
            var title = TimeFinder.removingTime(from: isOwnWords ? raw : item.source)
            title = title.prefix(1).uppercased() + title.dropFirst()
            guard seen.insert(plain(title)).inserted else { return nil }
            return TaskDraft(
                title: title,
                when: time?.words ?? "",
                due: time?.date,
                dueHasTime: time?.hasTime ?? false,
                list: list(for: title, model: TaskList(rawValue: item.list) ?? .other)
            )
        }
    }

    /// An answer cut off by the length limit still holds complete tasks before the cut.
    private static func decode(_ json: String) throws -> Answer {
        let decoder = JSONDecoder()
        do {
            return try decoder.decode(Answer.self, from: Data(json.utf8))
        } catch {
            guard let end = json.lastIndex(of: "}") else { throw error }
            return try decoder.decode(Answer.self, from: Data((json[...end] + "]}").utf8))
        }
    }

    /// Compares the beginnings of words, since endings change: "отчёт" and "отчёта".
    private static func sharesWords(_ title: String, with note: String) -> Bool {
        func stems(_ text: String) -> Set<String> {
            Set(text.lowercased().split { !$0.isLetter && !$0.isNumber }.filter { $0.count >= 3 }.map { String($0.prefix(4)) })
        }
        let words = stems(title)
        return words.isEmpty || !words.isDisjoint(with: stems(note))
    }

    private static func plain(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}
