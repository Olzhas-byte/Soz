import Foundation

/// Works out the date from time words ("tomorrow at 10", "до пятницы", "ертең") that the server quotes from a note.
/// Plain rules instead of the language model: models are not reliable with calendars.
/// Foundation only, so the rules are checked on Linux by `scripts/task-rules`.
struct TimeFinder {
    struct Result: Equatable {
        /// The day, with the clock time when `hasTime`.
        var date: Date
        var hasTime: Bool
    }

    var now: Date
    var calendar: Calendar

    init(now: Date = Date(), calendar: Calendar = .current) {
        self.now = now
        self.calendar = calendar
    }

    /// Nil when the words name no exact day ("in summer") or repeat. An alarm "at six" is for the morning.
    func find(in words: String, isAlarm: Bool = false) -> Result? {
        let text = words.lowercased().replacingOccurrences(of: "ё", with: "е")
        // "On Wednesday, no, on Thursday": only what follows the correction counts.
        return resolve(Self.afterCorrection(text), isAlarm: isAlarm) ?? resolve(text, isAlarm: isAlarm)
    }

    /// "By Friday" rather than "on Friday".
    static func isDeadline(_ words: String) -> Bool {
        words.range(of: "^(до|к|ко|не позже|by|before|until)\\s|\\sдейін$", options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// "in the evening" and the like, when no clock time was said.
    static func dayPart(_ words: String) -> String? {
        words.range(
            of: "утром|с (самого )?утра|дн[её]м|после обеда|в обед|после работы|вечером|ночью|таңертең|кешке|in the (morning|afternoon|evening)|after (lunch|work)|tonight",
            options: [.regularExpression, .caseInsensitive]
        ).map { String(words[$0]) }
    }

    /// When to remind of something that has a day but no hour.
    static func reminderHour(for words: String) -> Int {
        guard let part = dayPart(words.lowercased()) else { return 9 }
        if match("дн[её]м|обед|afternoon|lunch", part) != nil { return 14 }
        if match("вечером|работы|кешке|evening|work|tonight", part) != nil { return 18 }
        return match("ночью", part) != nil ? 21 : 9
    }

    // MARK: - Words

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

    private static let ruMonth = "январ\\p{L}*|феврал\\p{L}*|март[аеу]?|апрел\\p{L}*|ма[йяе]|июн\\p{L}*|июл\\p{L}*|август\\p{L}*|сентябр\\p{L}*|октябр\\p{L}*|ноябр\\p{L}*|декабр\\p{L}*"
    private static let ruOrdinal = "(?:двадцать\\s+|тридцать\\s+)?\\p{L}+(?:ого|его|ому|ему|ое|ье)"
    private static let ruNumber = "час|два|двух|три|тр[её]х|четыре|четыр[её]х|пять|пяти|шесть|шести|семь|семи|восемь|восьми|девять|девяти|десять|десяти|одиннадцать|одиннадцати|двенадцать|двенадцати"
    private static let ruPart = "утра|дня|вечера|ночи"
    private static let enMonth = "january|february|march|april|may|june|july|august|september|october|november|december"
    private static let enNumber = "one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve"

    private static let minuteWords: [(String, Int)] = [
        ("пятьдесят пять", 55), ("пятьдесят", 50), ("сорок пять", 45), ("сорок", 40), ("тридцать пять", 35), ("тридцать", 30),
        ("двадцать пять", 25), ("двадцать", 20), ("пятнадцать", 15), ("десять", 10), ("forty-five", 45), ("forty five", 45),
        ("thirty", 30), ("fifteen", 15),
    ]
    private static let minuteWord = minuteWords.map(\.0).joined(separator: "|")

    private static let correction = try! NSRegularExpression(
        pattern: "(?<!\\p{L})(?:нет|точнее|вернее|то есть|no|actually|i mean|rather|жоқ)(?!\\p{L})", options: [.caseInsensitive]
    )

    private static func afterCorrection(_ phrase: String) -> String {
        guard let last = correction.matches(in: phrase, range: NSRange(phrase.startIndex..., in: phrase)).last else { return phrase }
        return (phrase as NSString).substring(from: last.range.location + last.range.length)
    }

    // MARK: - Working out the date

    private func resolve(_ words: String, isAlarm: Bool) -> Result? {
        // Repeating tasks have no single date.
        if words.contains("кажд") || words.contains("every ") { return nil }
        let today = calendar.startOfDay(for: now)

        if let shift = offset(in: words, isAlarm: isAlarm) { return shift }

        var day = self.day(in: words, today: today)
        guard let clock = clock(in: words, isAlarm: isAlarm) else {
            if day == nil, let part = Self.dayPart(words) {
                // "In the morning" said when the morning is already going or gone means the next one.
                let hour = calendar.component(.hour, from: now)
                let isGone = Self.match("утр|таңертең|morning", part) != nil ? hour >= 9 : Self.match("днем|обед|afternoon|lunch", part) != nil && hour >= 17
                day = isGone ? calendar.date(byAdding: .day, value: 1, to: today) : today
            }
            return day.map { Result(date: $0, hasTime: false) }
        }
        let base = day ?? today
        guard var date = calendar.date(bySettingHour: clock.hour, minute: clock.minute, second: 0, of: base) else {
            return day.map { Result(date: $0, hasTime: false) }
        }
        if day == nil {
            // "In summer", "next week" with an hour: the hour alone does not make a date.
            if Self.match("летом|зимой|весной|осенью|недел|месяц|год|week|month|year", words) != nil { return nil }
            if date <= now { date = calendar.date(byAdding: .day, value: 1, to: date) ?? date }
        }
        return Result(date: date, hasTime: true)
    }

    /// "In two hours", "через неделю".
    private func offset(in words: String, isAlarm: Bool) -> Result? {
        guard let found = Self.match("(?:через|in)\\s+(?:(\\p{L}+|\\d+|half an)\\s+)?(минут|час|полчаса|день|дн|недел|месяц|год|minute|hour|day|week|month)", words) else { return nil }
        let unit = found[2]
        if unit == "полчаса" || found[1] == "half an" {
            return Result(date: now.addingTimeInterval(30 * 60), hasTime: true)
        }
        let amount = found[1].isEmpty ? 1 : (Int(found[1]) ?? Self.number(found[1]) ?? (found[1].hasPrefix("пар") ? 2 : nil))
        guard let amount else { return nil }
        let today = calendar.startOfDay(for: now)
        func shifted(_ component: Calendar.Component, _ value: Int, from date: Date) -> Date? {
            calendar.date(byAdding: component, value: value, to: date)
        }
        switch unit {
        case "минут", "minute": return shifted(.minute, amount, from: now).map { Result(date: $0, hasTime: true) }
        case "час", "hour": return shifted(.hour, amount, from: now).map { Result(date: $0, hasTime: true) }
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
        if let clock = clock(in: words, isAlarm: isAlarm), let date = calendar.date(bySettingHour: clock.hour, minute: clock.minute, second: 0, of: day) {
            return Result(date: date, hasTime: true)
        }
        return Result(date: day, hasTime: false)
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

    private func clock(in words: String, isAlarm: Bool) -> (hour: Int, minute: Int)? {
        if Self.match("(?:в|до|к|после) пол(?:д|удн)|noon(?!\\p{L})", words) != nil, Self.match("afternoon", words) == nil { return (12, 0) }
        if Self.match("полноч|полуноч|midnight", words) != nil { return (23, 59) }

        var hour: Int
        var minute = 0
        var part = ""
        let notADate = "(?!\\s*(?:числ|st|nd|rd|th|\\d|недел|месяц|минут|\(Self.ruMonth)|\(Self.enMonth)))(?![\\p{L}\\d])"
        if let found = Self.match("(?:^|\\s)(?:до|к|в|на|после|около|с|at|by|before|until|after|for|сағат)\\s+(\\d{1,2})(?:[:.](\\d{2}))?(?:-?[дт][ае])?(?:\\s*час(?:а|ов)?)?(?:\\s*(\(Self.ruPart)|am|pm|a\\.m|p\\.m))?" + notADate, words)
            ?? Self.match("(?<![\\d.:])(\\d{1,2})(?::(\\d{2}))?\\s*(\(Self.ruPart)|am|pm|a\\.m|p\\.m)(?!\\p{L})", words)
            ?? Self.match("(?<![\\d.:])(\\d{1,2}):(\\d{2})()(?!\\d)", words) {
            hour = Int(found[1]) ?? 0
            minute = Int(found[2]) ?? 0
            part = found[3]
        } else if let found = Self.match("(?<!\\p{L})пол(?:овин\\p{L}*\\s+)?((?:перв|втор|трет|четв|пят|шест|седьм|восьм|девят|десят|одиннадцат|двенадцат)\\p{L}*)(?:\\s+(\(Self.ruPart)))?", words),
                  let next = Self.ordinals.first(where: { Self.match("^(?:\($0.stem))", found[1]) != nil })?.value {
            // "Полседьмого" is half an hour before seven.
            hour = next == 1 ? 12 : next - 1
            minute = 30
            part = found[2]
        } else if let found = Self.match("без\\s+(пяти|десяти|пятнадцати|четверти|двадцати)\\s+(?:минут\\s+)?(\(Self.ruNumber))(?!\\p{L})(?:\\s+(\(Self.ruPart)))?", words),
                  let next = Self.number(found[2]) {
            hour = next == 1 ? 12 : next - 1
            minute = 60 - (["пяти": 5, "десяти": 10, "двадцати": 20][found[1]] ?? 15)
            part = found[3]
        } else if let found = Self.match("(?:^|\\s)(?:до|к|в|на|после|около|с)\\s+(\(Self.ruNumber))(?!\\p{L})(?:\\s+час(?:а|ов)?)?(?:\\s+(\(Self.minuteWord))(?!\\p{L})(?:\\s+минут)?)?(?:\\s+(\(Self.ruPart)))?(?!\\s+(?:недел|месяц|минут))", words)
                    ?? Self.match("(?:^|\\s)(?:at|by|before|until|after|for)\\s+(\(Self.enNumber))(?!\\p{L})(?:\\s+(\(Self.minuteWord))(?!\\p{L}))?(?:\\s*(am|pm|a\\.m|p\\.m))?(?!\\s+(?:minute|hour|day|week|month))", words)
                    ?? Self.match("сағат\\s+(он бір|он екі|\\p{L}+)()()", words),
                  let value = Self.number(found[1]) {
            hour = value
            minute = Self.minuteWords.first { $0.0 == found[2] }?.1 ?? 0
            part = found[3]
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
            if hour < 12, isEvening || (!isMorning && !isAlarm && (1...7).contains(hour)) { hour += 12 }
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
