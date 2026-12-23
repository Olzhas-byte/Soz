import Foundation

/// Finds the time words in a phrase ("tomorrow at 10", "до пятницы", "ертең") and works out the date.
/// Plain rules instead of the language model: small models lose or mix up times.
/// Foundation only, so the rules are checked on Linux by `scripts/task-rules`.
struct TimeFinder {
    struct Result: Equatable {
        /// The time words as spoken, joined with spaces.
        var words: String
        /// The day, with the clock time when `hasTime`. Nil when the words name no exact day ("in summer").
        var date: Date?
        var hasTime: Bool
    }

    var now: Date
    var calendar: Calendar

    init(now: Date = Date(), calendar: Calendar = .current) {
        self.now = now
        self.calendar = calendar
    }

    func find(in phrase: String) -> Result? {
        // "On Wednesday, no, on Thursday": only what follows the correction counts.
        let corrected = Self.afterCorrection(phrase)
        let pieces = Self.pieces(in: corrected).isEmpty ? Self.pieces(in: phrase) : Self.pieces(in: corrected)
        guard !pieces.isEmpty else { return nil }
        let words = pieces.joined(separator: " ").lowercased()
        let resolved = resolve(words.replacingOccurrences(of: "ё", with: "е"))
        return Result(words: words, date: resolved?.date, hasTime: resolved?.hasTime ?? false)
    }

    /// The phrase without its time words. Unchanged when too little would be left.
    static func removingTime(from phrase: String) -> String {
        let text = phrase as NSString
        var result = phrase
        for match in matches(in: phrase).reversed() {
            result = (result as NSString).replacingCharacters(in: match.range, with: " ")
        }
        guard result != text as String else { return phrase }
        result = result
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+([,.])", with: "$1", options: .regularExpression)
            // What was left of "on Tuesday, or rather on Wednesday".
            .replacingOccurrences(of: "(?:[\\s,]+(?:нет|точнее|вернее|то есть|no|or rather|rather|actually|i mean))+[\\s,.]*$", with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:-–—"))
        return result.split(separator: " ").count >= 2 ? result : phrase
    }

    /// "By Friday" rather than "on Friday".
    static func isDeadline(_ words: String) -> Bool {
        words.range(of: "^(до|к|ко|не позже|by|before|until)\\s|\\sдейін$", options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// "in the evening" and the like, when no clock time was said.
    static func dayPart(_ words: String) -> String? {
        words.range(
            of: "утром|с (самого )?утра|дн[её]м|вечером|ночью|таңертең|кешке|in the (morning|afternoon|evening)|tonight",
            options: [.regularExpression, .caseInsensitive]
        ).map { String(words[$0]) }
    }

    // MARK: - Finding the words

    private static let days = [
        ["понедельник", "дүйсенбі", "monday"], ["вторник", "сейсенбі", "tuesday"], ["сред", "сәрсенбі", "wednesday"],
        ["четверг", "бейсенбі", "thursday"], ["пятниц", "жұма", "friday"], ["суббот", "saturday"], ["воскресен", "жексенбі", "sunday"],
    ]
    private static let months = [
        ["январ", "january"], ["феврал", "february"], ["март", "march"], ["апрел", "april"], ["ма[йяе]", "may"], ["июн", "june"],
        ["июл", "july"], ["август", "august"], ["сентябр", "september"], ["октябр", "october"], ["ноябр", "november"], ["декабр", "december"],
    ]
    private static let numbers: [(stem: String, value: Int)] = [
        ("одиннадцат", 11), ("двенадцат", 12), ("десят", 10), ("девят", 9), ("восем|восьм", 8), ("сем", 7), ("шест", 6),
        ("пят", 5), ("четыр", 4), ("тр[иеё]", 3), ("дв[аеу]", 2), ("час|один|одн", 1),
        ("twelve", 12), ("eleven", 11), ("ten", 10), ("nine", 9), ("eight", 8), ("seven", 7), ("six", 6), ("five", 5),
        ("four", 4), ("three", 3), ("two", 2), ("one|an?", 1),
        ("он бір", 11), ("он екі", 12), ("он", 10), ("тоғыз", 9), ("сегіз", 8), ("жеті", 7), ("алты", 6), ("бес", 5), ("төрт", 4), ("үш", 3), ("екі", 2), ("бір", 1),
    ]
    private static let ordinals: [(stem: String, value: Int)] = [
        ("тридцать перв", 31), ("тридцат", 30), ("двадцать девят", 29), ("двадцать восьм", 28), ("двадцать седьм", 27),
        ("двадцать шест", 26), ("двадцать пят", 25), ("двадцать четв", 24), ("двадцать трет", 23), ("двадцать втор", 22),
        ("двадцать перв", 21), ("двадцат", 20), ("девятнадцат", 19), ("восемнадцат", 18), ("семнадцат", 17), ("шестнадцат", 16),
        ("пятнадцат", 15), ("четырнадцат", 14), ("тринадцат", 13), ("двенадцат", 12), ("одиннадцат", 11), ("десят", 10),
        ("девят", 9), ("восьм", 8), ("седьм", 7), ("шест", 6), ("пят", 5), ("четв", 4), ("трет", 3), ("втор", 2), ("перв", 1),
    ]

    private static let ruDay = "понедельник\\p{L}*|вторник\\p{L}*|сред[аеуы]|четверг\\p{L}*|пятниц\\p{L}*|суббот\\p{L}*|воскресень\\p{L}*|выходны\\p{L}*"
    private static let ruMonth = "январ\\p{L}*|феврал\\p{L}*|март[аеу]?|апрел\\p{L}*|ма[йяе]|июн\\p{L}*|июл\\p{L}*|август\\p{L}*|сентябр\\p{L}*|октябр\\p{L}*|ноябр\\p{L}*|декабр\\p{L}*"
    private static let ruOrdinal = "(?:двадцать\\s+|тридцать\\s+)?\\p{L}+(?:ого|его|ому|ему|ое|ье)"
    private static let ruNumber = "час|два|двух|три|тр[её]х|четыре|четыр[её]х|пять|пяти|шесть|шести|семь|семи|восемь|восьми|девять|девяти|десять|десяти|одиннадцать|одиннадцати|двенадцать|двенадцати"
    private static let ruPart = "утра|дня|вечера|ночи"
    private static let ruPrep = "(?:(?:до|к|ко|в|во|на|по|после|с|со|не позже|около)\\s+)?"
    private static let enDay = "(?:mon|tues|wednes|thurs|fri|satur|sun)day"
    private static let enMonth = "january|february|march|april|may|june|july|august|september|october|november|december"
    private static let enNumber = "one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve"

    private static let expression: NSRegularExpression = {
        let patterns = [
            // Russian
            "(?:до\\s+|к\\s+|на\\s+)?(?:сегодня|завтра|послезавтра)",
            "утром|с\\s+(?:самого\\s+)?утра(?:\\s+пораньше)?|дн[её]м|вечером|ночью|летом|зимой|весной|осенью",
            "кажд\\p{L}+\\s+(?:\(ruDay)|утро|день|вечер|недел\\p{L}*|месяц)",
            "через\\s+(?:\\p{L}+\\s+|\\d+\\s+)?(?:минут\\p{L}*|час(?:а|ов|ик)?|день|дн\\p{L}+|недел\\p{L}*|месяц\\p{L}*|год\\p{L}*|полчаса)",
            "\(ruPrep)(?:следующ|эт|ближайш)\\p{L}+\\s+(?:\(ruDay)|недел\\p{L}*|месяц\\p{L}*|год\\p{L}*)",
            "(?:до|к|в)\\s+кон\\p{L}+\\s+(?:дня|недели|месяца|года)",
            "\(ruPrep)(?:\\d{1,2}|\(ruOrdinal))\\s+(?:числ\\p{L}*|\(ruMonth))",
            "(?:до|к|в|на|с)\\s+(?:\(ruMonth))",
            "\(ruPrep)(?:\(ruDay))",
            "(?:в|до|после|к)\\s+(?:полдень|полудня|полудню|полночь|полуночи|обеда?|обеду)",
            "(?:до|к|в|после|около|с)\\s+\\d{1,2}(?:[:.]\\d{2})?(?:\\s+час(?:а|ов)?)?(?:\\s+(?:\(ruPart)))?",
            // Without "o'clock" a spoken number is a time only at the end, before a comma, a verb or another time word:
            // "at ten to call" but not "to three companies".
            "(?:до|к|в|после|около|с)\\s+(?:\(ruNumber))(?:\\s+час(?:а|ов)?(?:\\s+(?:\(ruPart)))?|\\s+(?:\(ruPart))|(?=\\s*(?:$|[,.;!?]))|(?=\\s+\\p{L}+(?:ть|ти|чь|ться|тись)(?!\\p{L}))|(?=\\s+(?:до|к|в|и|на|завтра|сегодня|напомни(?:те)?)(?!\\p{L})))",
            // English
            "(?:by\\s+|until\\s+|before\\s+)?(?:today|tonight|tomorrow|the day after tomorrow)(?:\\s+(?:morning|afternoon|evening|night))?",
            "in the (?:morning|afternoon|evening)",
            "every\\s+(?:\(enDay)|day|morning|evening|week|month|weekend)",
            "in\\s+(?:an?|\\d+|\(enNumber)|half an)\\s+(?:minutes?|hours?|days?|weeks?|months?)",
            "(?:by\\s+)?(?:the\\s+)?end of (?:the\\s+)?(?:day|week|month|year)",
            "(?:(?:on|by|until|before|after)\\s+)?(?:(?:this|next)\\s+)?(?:\(enDay)|weekend)",
            "(?:(?:this|next)\\s+)(?:week|month|year)",
            "(?:(?:on|by|until|before)\\s+)?(?:the\\s+)?\\d{1,2}(?:st|nd|rd|th)?\\s+(?:of\\s+)?(?:\(enMonth))",
            "(?:(?:on|by|until|before)\\s+)?(?:\(enMonth))\\s+\\d{1,2}(?:st|nd|rd|th)?",
            "(?:at|by|before|until|after)\\s+(?:noon|midnight)",
            "(?:at|by|before|until|after)\\s+(?:\\d{1,2}(?::\\d{2})?|\(enNumber))(?:\\s*(?:am|pm|a\\.m\\.|p\\.m\\.|o'clock))?(?!\\s+(?:minutes?|hours?|days?|weeks?))",
            // Kazakh
            "(?:дүйсенбі|сейсенбі|сәрсенбі|бейсенбі|жұма|сенбі|жексенбі)\\p{L}*(?:\\s+(?:дейін|бұрын))?",
            "ертең|бүгін|бүрсігүні|таңертең|кешке",
            "сағат\\s+(?:\\d{1,2}(?:[:.]\\d{2})?(?:-?[дт][ае])?|он бір\\p{L}*|он екі\\p{L}*|\\p{L}+)",
        ]
        let pattern = "(?<![\\p{L}\\d])(?:" + patterns.joined(separator: "|") + ")(?![\\p{L}\\d])"
        return try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }()

    private static func matches(in phrase: String) -> [NSTextCheckingResult] {
        expression.matches(in: phrase, range: NSRange(phrase.startIndex..., in: phrase))
    }

    private static func pieces(in phrase: String) -> [String] {
        matches(in: phrase).map { (phrase as NSString).substring(with: $0.range) }
    }

    private static let correction = try! NSRegularExpression(
        pattern: "(?<!\\p{L})(?:нет|точнее|вернее|то есть|no|actually|i mean|rather|жоқ)(?!\\p{L})", options: [.caseInsensitive]
    )

    private static func afterCorrection(_ phrase: String) -> String {
        guard let last = correction.matches(in: phrase, range: NSRange(phrase.startIndex..., in: phrase)).last else { return phrase }
        return (phrase as NSString).substring(from: last.range.location + last.range.length)
    }

    // MARK: - Working out the date

    private func resolve(_ words: String) -> (date: Date, hasTime: Bool)? {
        // Repeating tasks have no single date.
        if words.contains("кажд") || words.contains("every ") { return nil }
        let today = calendar.startOfDay(for: now)

        if let shift = offset(in: words) { return shift }

        var day = self.day(in: words, today: today)
        guard let clock = clock(in: words) else {
            if day == nil, let part = Self.dayPart(words) {
                // "In the morning" said when the morning is already going or gone means the next one.
                let hour = calendar.component(.hour, from: now)
                let isGone = Self.match("утр|таңертең|morning", part) != nil ? hour >= 9 : Self.match("дн[её]м|afternoon", part) != nil && hour >= 17
                day = isGone ? calendar.date(byAdding: .day, value: 1, to: today) : today
            }
            return day.map { ($0, false) }
        }
        let base = day ?? today
        guard var date = calendar.date(bySettingHour: clock.hour, minute: clock.minute, second: 0, of: base) else {
            return day.map { ($0, false) }
        }
        if day == nil {
            // "In summer", "next week" with an hour: the hour alone does not make a date.
            if Self.match("летом|зимой|весной|осенью|недел|месяц|год|week|month|year", words) != nil { return nil }
            if date <= now { date = calendar.date(byAdding: .day, value: 1, to: date) ?? date }
        }
        return (date, true)
    }

    /// "In two hours", "через неделю".
    private func offset(in words: String) -> (date: Date, hasTime: Bool)? {
        guard let found = Self.match("(?:через|in)\\s+(?:(\\p{L}+|\\d+|half an)\\s+)?(минут|час|полчаса|день|дн|недел|месяц|год|minute|hour|day|week|month)", words) else { return nil }
        let unit = found[2]
        if unit == "полчаса" || found[1] == "half an" {
            return (now.addingTimeInterval(30 * 60), true)
        }
        let amount = found[1].isEmpty ? 1 : (Int(found[1]) ?? Self.number(found[1]) ?? (found[1].hasPrefix("пар") ? 2 : nil))
        guard let amount else { return nil }
        let today = calendar.startOfDay(for: now)
        func shifted(_ component: Calendar.Component, _ value: Int, from date: Date) -> Date? {
            calendar.date(byAdding: component, value: value, to: date)
        }
        switch unit {
        case "минут", "minute": return shifted(.minute, amount, from: now).map { ($0, true) }
        case "час", "hour": return shifted(.hour, amount, from: now).map { ($0, true) }
        default: break
        }
        let day: Date?
        switch unit {
        case "день", "дн", "day": day = shifted(.day, amount, from: today)
        case "недел", "week": day = shifted(.day, amount * 7, from: today)
        case "месяц", "month": day = shifted(.month, amount, from: today)
        default: day = shifted(.year, amount, from: today)
        }
        guard let day else { return nil }
        if let clock = clock(in: words), let date = calendar.date(bySettingHour: clock.hour, minute: clock.minute, second: 0, of: day) {
            return (date, true)
        }
        return (day, false)
    }

    private func day(in words: String, today: Date) -> Date? {
        func plus(_ days: Int) -> Date? { calendar.date(byAdding: .day, value: days, to: today) }
        // Monday = 0.
        let weekday = (calendar.component(.weekday, from: today) + 5) % 7
        let isNext = Self.match("следующ|next", words) != nil

        if Self.match("послезавтра|day after tomorrow|бүрсігүні", words) != nil { return plus(2) }
        if Self.match("завтра|tomorrow|ертең(?!\\p{L})", words.replacingOccurrences(of: "таңертең", with: "")) != nil { return plus(1) }
        if Self.match("сегодня|today|tonight|бүгін|(?:конц\\p{L}+|end of(?: the)?) (?:дня|day)", words) != nil { return today }

        if let date = calendarDate(in: words, today: today) { return date }

        if Self.match("кон\\p{L}+ недели|end of (the )?week", words) != nil { return plus(6 - weekday) }
        if Self.match("кон\\p{L}+ месяца|end of (the )?month", words) != nil {
            return calendar.dateInterval(of: .month, for: today).flatMap { calendar.date(byAdding: .day, value: -1, to: $0.end) }
        }
        if Self.match("выходны|weekend", words) != nil {
            if isNext { return plus(7 - weekday + 5) }
            return plus(weekday >= 5 ? 0 : 5 - weekday)
        }
        // "Сенбі" is the tail of most Kazakh weekday names, so Saturday is checked as a whole word.
        for (index, stems) in Self.days.enumerated() where Self.match("(?<!\\p{L})(?:" + stems.joined(separator: "|") + (index == 5 ? "|сенбі" : "") + ")", words) != nil {
            if isNext { return plus(7 - weekday + index) }
            let distance = (index - weekday + 7) % 7
            return plus(distance == 0 ? 7 : distance)
        }
        return nil
    }

    /// "5 января", "до двадцатого числа", "December 25th".
    private func calendarDate(in words: String, today: Date) -> Date? {
        var month: Int?
        for (index, stems) in Self.months.enumerated() where Self.match("(?<!\\p{L})(?:" + stems.joined(separator: "|") + ")", words) != nil {
            month = index + 1
            break
        }
        let number: Int
        if month != nil, let found = Self.match("(\\d{1,2})(?:st|nd|rd|th)?\\s+(?:of\\s+)?\\p{L}{3}", words), let value = Int(found[1]), !words.contains("\(value) час") {
            number = value
        } else if month != nil, let found = Self.match("(?:\(Self.enMonth))\\s+(\\d{1,2})", words), let value = Int(found[1]) {
            number = value
        } else if let found = Self.match("(\\d{1,2})\\s+числ", words), let value = Int(found[1]) {
            number = value
        } else if let found = Self.match("(\(Self.ruOrdinal))\\s+(?:числ|\(Self.ruMonth))", words),
                  let value = Self.ordinals.first(where: { Self.match("^(?:\($0.stem))", found[1]) != nil })?.value {
            number = value
        } else {
            return nil
        }

        var parts = calendar.dateComponents([.year, .month], from: today)
        parts.day = number
        if let month { parts.month = month }
        guard (1...31).contains(number), let date = calendar.date(from: parts), calendar.component(.day, from: date) == number else { return nil }
        if date >= today { return date }
        return calendar.date(byAdding: month == nil ? .month : .year, value: 1, to: date)
    }

    private func clock(in words: String) -> (hour: Int, minute: Int)? {
        if Self.match("(?:в|до|к|после) пол(?:д|удн)|noon", words) != nil { return (12, 0) }
        if Self.match("полноч|полуноч|midnight", words) != nil { return (23, 59) }

        var hour: Int
        var minute = 0
        var part = ""
        if let found = Self.match("(?:^|\\s)(?:до|к|в|после|около|с|at|by|before|until|after|сағат)\\s+(\\d{1,2})(?:[:.](\\d{2}))?(?:-?[дт][ае])?(?:\\s*час(?:а|ов)?)?(?:\\s*(\(Self.ruPart)|am|pm|a\\.m|p\\.m))?(?!\\s*(?:числ|st|nd|rd|th|\\d|\(Self.ruMonth)|\(Self.enMonth)))(?![\\p{L}\\d])", words) {
            hour = Int(found[1]) ?? 0
            minute = Int(found[2]) ?? 0
            part = found[3]
        } else if let found = Self.match("(?:^|\\s)(?:до|к|в|после|около|с)\\s+(\(Self.ruNumber))(?!\\p{L})(?:\\s+час(?:а|ов)?)?(?:\\s+(\(Self.ruPart)))?", words)
                    ?? Self.match("(?:^|\\s)(?:at|by|before|until|after)\\s+(\(Self.enNumber))(?!\\p{L})(?:\\s*(am|pm|a\\.m|p\\.m))?", words)
                    ?? Self.match("сағат\\s+(он бір|он екі|\\p{L}+)()", words),
                  let value = Self.number(found[1]) {
            hour = value
            part = found[2]
        } else {
            return nil
        }
        guard hour < 24, minute < 60 else { return nil }

        let isEvening = Self.match("вечером|кешке|evening|tonight|afternoon|днем", words) != nil
        let isMorning = Self.match("утром|утро|с (самого )?утра|таңертең|morning", words) != nil
        switch part {
        case "дня", "вечера", "pm", "p.m":
            if hour < 12 { hour += 12 }
        case "утра", "am", "a.m":
            if hour == 12 { hour = 0 }
        case "ночи":
            if hour == 12 { hour = 0 } else if hour > 8, hour < 12 { hour += 12 }
        default:
            // "At three" without morning or evening means the afternoon.
            if hour < 12, isEvening || (!isMorning && (1...7).contains(hour)) { hour += 12 }
        }
        return (hour, minute)
    }

    private static func number(_ word: String) -> Int? {
        numbers.first { match("^(?:\($0.stem))", word) != nil }?.value
    }

    /// Groups of the first match; missing groups are empty strings.
    private static func match(_ pattern: String, _ text: String) -> [String]? {
        guard let expression = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let found = expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<found.numberOfRanges).map { index in
            let range = found.range(at: index)
            return range.location == NSNotFound ? "" : (text as NSString).substring(with: range)
        }
    }
}
