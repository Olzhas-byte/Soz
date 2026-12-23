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
        if let known = listWords.first(where: { matches($0.1, title) })?.0 { return known }
        // What is already the speaker's own is picked up, not bought.
        if model == .shopping, matches("забрать|отдать|вернуть|отнести|pick up|drop off|return(?!\\p{L})", title) { return .personal }
        return model
    }

    /// Whether a word of the text begins like this.
    private static func matches(_ words: String, _ text: String) -> Bool {
        text.range(of: "(?<!\\p{L})(?:\(words))", options: [.regularExpression, .caseInsensitive]) != nil
    }

    // MARK: - Going somewhere to do something

    /// "Зайти в ателье, забрать брюки": two verbs, but one thing to do.
    private struct Errand {
        /// From the verb of going to the end.
        var text: String
        /// With what was said just before, usually the time: "с утра напомнить зайти…".
        var clause: String
        var going: String
        var purpose: String
    }

    private static let errand: NSRegularExpression = {
        let word = "(?<!\\p{L})"
        let infinitive = "\\p{L}+(?:ть|ти|чь|ться|тись)(?!\\p{L})"
        let go = "(?:зайти|заехать|заскочить|забежать|сходить|съездить|сбегать|пойти|поехать|подъехать|зайду|заеду|схожу|съезжу)"
        let place = "(?:в|во|на|к|ко|до)\\s+\\p{L}+(?:\\s+(?!\(infinitive))\\p{L}+)?"
        let filler = "(?:(?!\(infinitive))[^,.;!?]){0,30}?"
        let act = "(?:забрать|взять|купить|отдать|сдать|получить|подписать|вернуть|отнести|оставить|заказать|снять|померить|примерить|оплатить|поменять|починить|узнать|заберу|возьму|куплю|отдам)"
        let end = "(?=\\s*(?:[,.;!?]|$)|\\s+(?:и|а|потом|затем|ещё|еще)\\s)"
        // "Купить хлеб, молоко и сыр" goes on with single words.
        let more = "(?:(?:\\s*,\\s*|\\s+и\\s+)(?!\(infinitive))\\p{L}{3,}\(end))*"
        let russian = "\(word)((?:\(place)\\s+\(go)|\(go)\\s+\(filler)\(place))\(filler))(?:\\s*,\\s*|\\s+)(?:(?:и|чтобы|там)\\s+)*(\(act)\\s+[^,.;!?]+?\(end)\(more))"
        let english = "\(word)((?:go to|stop by|drop by|swing by|run to|head to|stop at)\\s+[^,.;!?]{2,40}?)(?:\\s*,\\s*|\\s+)(?:(?:and|to)\\s+)*((?:pick up|grab|buy|get|drop off|return|collect)\\s+[^,.;!?]+?(?=\\s*(?:[,.;!?]|$)|\\s+and\\s))"
        return try! NSRegularExpression(pattern: "\(russian)|\(english)", options: [.caseInsensitive])
    }()

    private static func errands(in note: String) -> [Errand] {
        let text = note as NSString
        return errand.matches(in: note, range: NSRange(location: 0, length: text.length)).compactMap { match in
            func group(_ index: Int) -> String? {
                let range = match.range(at: index)
                return range.location == NSNotFound ? nil : text.substring(with: range)
            }
            guard let going = group(1) ?? group(3), let purpose = group(2) ?? group(4) else { return nil }
            // Another place or another time of its own: "заехать в банк, забрать детей из садика".
            let rest = TimeFinder.removingTime(from: purpose)
            if matches("(?:из|в|во|на|к|ко|с|со|from|at|to)\\s", rest) { return nil }
            let before = text.substring(to: match.range.location)
            let start = before.range(of: "(?:[,.;!?]|(?<!\\p{L})(?:и|а|and)(?!\\p{L}))(?!.*(?:[,.;!?]|(?<!\\p{L})(?:и|а|and)(?!\\p{L})))", options: [.regularExpression, .caseInsensitive])
            let lead = start.map { String(before[$0.upperBound...]) } ?? before
            let finder = TimeFinder()
            if rest != purpose, finder.find(in: lead + going) != nil { return nil }
            let whole = text.substring(with: match.range)
            return Errand(text: whole, clause: (lead + whole).trimmingCharacters(in: .whitespaces), going: going, purpose: purpose)
        }
    }

    /// Whether the task is a part of this errand and of nothing else in the note.
    private static func belongs(_ item: Answer.Item, to errand: Errand, in note: String) -> Bool {
        let title = stems(item.title), own = stems(errand.clause)
        let others = stems(note.replacingOccurrences(of: errand.clause, with: " ")).subtracting(own)
        guard !title.isDisjoint(with: own), title.isDisjoint(with: others) else { return false }
        let source = plain(item.source)
        guard !source.isEmpty, plain(note).contains(source) else { return true }
        return plain(errand.clause).contains(source) || source.contains(plain(errand.going)) || source.contains(plain(errand.purpose))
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
        let errands = errands(in: note)
        let items = try decode(json).tasks
        let places = items.map { item in errands.firstIndex { belongs(item, to: $0, in: note) } }
        var merged = Set<Int>()
        var seen = Set<String>()
        return items.enumerated().compactMap { index, found in
            var item = found
            if let place = places[index], places.filter({ $0 == place }).count > 1 {
                guard merged.insert(place).inserted else { return nil }
                item.source = errands[place].clause
                item.title = errands[place].text
            }
            let raw = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { return nil }
            // A quote that is not in the note was made up; then only the title can be trusted.
            let isQuote = isSaid(item.source, in: note)
            if isQuote, isOver(item.source) { return nil }
            let time = (isQuote ? finder.find(in: item.source) : nil) ?? finder.find(in: raw)
            let isOwnWords = sharesWords(raw, with: note)
            guard isOwnWords || isQuote else { return nil }
            // A word the speaker never said was invented or translated ("записаться" for "зайти"): use the quote.
            let quote = withoutLead(TimeFinder.removingTime(from: item.source))
            let isShort = quote.split(separator: " ").count <= 12
            let usesQuote = isQuote && (!isOwnWords || (isShort && (hasInventedWords(raw, note: note) || losesName(raw, quote: quote, note: note))))
            var title = usesQuote ? quote : withoutLead(TimeFinder.removingTime(from: raw))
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

    /// "И ещё надо", "напомни мне" in front of the thing itself. "Напомнить папе про таблетки" is the thing itself.
    static func withoutLead(_ text: String) -> String {
        let infinitive = "\\p{L}+(?:ть|ти|чь|ться|тись)(?!\\p{L})"
        let lead = "^(?:(?:и|а|но|ну|так|короче|значит|слушай|э+|ещё|еще|заодно|потом|также|надо|нужно|мне|and|also|then|so|i need to|i have to|need to|have to|remind me to|remember to|don't forget to|напомни(?:ть|те)?(?=(?:\\s+мне)?\\s+(?:не\\s+)?\(infinitive))|не забы(?:ть|дь)(?=\\s+\(infinitive)))[\\s,]+)+(?=\\p{L})"
        return text.replacingOccurrences(of: lead, with: "", options: [.regularExpression, .caseInsensitive])
    }

    /// The beginnings of words, since endings change: "отчёт" and "отчёта".
    private static func stems(_ text: String, length: Int = 4, from shortest: Int = 3) -> Set<String> {
        Set(text.lowercased().replacingOccurrences(of: "ё", with: "е")
            .split { !$0.isLetter && !$0.isNumber }.filter { $0.count >= shortest }.map { String($0.prefix(length)) })
    }

    private static func sharesWords(_ title: String, with note: String) -> Bool {
        let words = stems(title)
        return words.isEmpty || !words.isDisjoint(with: stems(note))
    }

    /// The model may change the order of the words, but not the words.
    private static func isSaid(_ source: String, in note: String) -> Bool {
        func words(_ text: String) -> Set<String> {
            Set(text.lowercased().replacingOccurrences(of: "ё", with: "е").split { !$0.isLetter && !$0.isNumber }.map(String.init))
        }
        guard !plain(source).isEmpty else { return false }
        return plain(note).contains(plain(source)) || words(source).isSubset(of: words(note))
    }

    /// "Созвон был в десять", "вчера отправил смету": told, not planned. "Надо было позвонить" may still be planned.
    private static func isOver(_ source: String) -> Bool {
        // "Десять" only looks like a verb.
        matches("(?:был[аои]?|вчера|позавчера)(?!\\p{L})", source)
            && !matches("(?!(?:пять|шесть|девять|десять|\\p{L}+дцать|почти|пути)(?!\\p{L}))\\p{L}+(?:ть|ти|чь|ться|тись)(?!\\p{L})", source)
    }

    /// "Данияру скинуть пятьдесят тысяч" without Данияр is a useless task.
    private static func losesName(_ title: String, quote: String, note: String) -> Bool {
        let known = stems(title)
        return quote.split { !$0.isLetter }.contains { word in
            guard word.count >= 3, word.first?.isUppercase == true, stems(String(word)).isDisjoint(with: known) else { return false }
            // The first word of a sentence has a capital letter anyway.
            return note.range(of: "(?:^|[.!?…]\\s*)\(word)", options: .regularExpression) == nil
        }
    }

    /// "Buy" is a fair guess for "we are out of milk", the rest is not.
    private static func hasInventedWords(_ title: String, note: String) -> Bool {
        !stems(title, length: 3, from: 4).subtracting(["куп"]).isSubset(of: stems(note, length: 3, from: 3))
    }

    private static func plain(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}
