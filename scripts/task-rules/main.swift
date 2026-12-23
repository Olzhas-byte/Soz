// Checks the time and task rules without a Mac:
// swiftc Sources/Tasks/TimeFinder.swift Sources/Tasks/TaskDraft.swift scripts/task-rules/main.swift -o /tmp/rules && /tmp/rules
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
func time(_ phrase: String) -> String {
    guard let found = finder.find(in: phrase) else { return "-" }
    guard let date = found.date else { return found.words + " | -" }
    format.dateFormat = found.hasTime ? "MM-dd HH:mm" : "MM-dd"
    return found.words + " | " + format.string(from: date)
}

let phrases: [(String, String)] = [
    ("Завтра в 10 утра позвонить Тимуру", "завтра в 10 утра | 12-23 10:00"),
    ("до пятницы сдать отчёт", "до пятницы | 12-25"),
    ("вечером выключить обогреватель", "вечером | 12-22"),
    ("записаться к стоматологу на следующей неделе", "на следующей неделе | -"),
    ("Встреча переносится на среду, нет, подожди, на четверг в 3 часа", "на четверг в 3 часа | 12-24 15:00"),
    ("оплатить интернет до двадцатого числа", "до двадцатого числа | 01-20"),
    ("забрать посылку с почты до восьми", "до восьми | 12-23 08:00"),
    ("отвезти машину в субботу утром", "в субботу утром | 12-26"),
    ("Через неделю заканчивается страховка", "через неделю | 12-29"),
    ("проверить домашку каждый вечер", "каждый вечер | -"),
    ("закрыть кредит до конца месяца", "до конца месяца | 12-31"),
    ("гостиницу в Астане на 5 января", "на 5 января | 01-05"),
    ("папе про таблетки в 8 вечера", "в 8 вечера | 12-22 20:00"),
    ("Летом сделать ремонт", "летом | -"),
    ("во вторник в 14:00 созвон", "во вторник в 14:00 | 12-29 14:00"),
    ("В понедельник в 9 планёрка", "в понедельник в 9 | 12-28 09:00"),
    ("тренеру сегодня до шести вечера", "сегодня до шести вечера | 12-22 18:00"),
    ("Послезавтра в 11 забрать документы", "послезавтра в 11 | 12-24 11:00"),
    ("Через два часа вытащить бельё", "через два часа | 12-22 14:00"),
    ("через полчаса выйти", "через полчаса | 12-22 12:30"),
    ("отправить его в три компании к концу недели", "к концу недели | 12-27"),
    ("на следующих выходных поменять резину", "на следующих выходных | 01-02"),
    ("лучше до 25 декабря", "до 25 декабря | 12-25"),
    ("подать заявление в феврале", "в феврале | -"),
    ("Встретиться во вторник, точнее в среду, в два часа дня", "в среду в два часа дня | 12-23 14:00"),
    ("завтра в десять позвонить Тимуру", "завтра в десять | 12-23 10:00"),
    ("в следующую пятницу концерт", "в следующую пятницу | 01-01"),
    ("двадцать пятого декабря купить ёлку", "двадцать пятого декабря | 12-25"),
    ("Сходить в 3 магазина", "в 3 | 12-22 15:00"), // Known limit: digits always read as a time.
    ("Поговорить со Светой о среде обитания", "среде | 12-23"), // Known limit.
    ("Купить хлеб и молоко", "-"),
    ("С утра напомнить зайти в ателье", "с утра | 12-23"),
    ("завтра с утра в 8 пробежка", "завтра с утра в 8 | 12-23 08:00"),
    ("в субботу с самого утра на рынок", "в субботу с самого утра | 12-26"),
    ("днём позвонить в банк", "днём | 12-22"),
    ("Завтра в одиннадцать напомни позвонить мастеру", "завтра в одиннадцать | 12-23 11:00"),
    ("Подготовиться к семинару", "-"),
    ("Позвонить в пять утра завтра", "в пять утра завтра | 12-23 05:00"),
    ("Сдать до полудня", "до полудня | 12-23 12:00"),
    // Kazakh
    ("Ертең сағат онда дәрігерге бару керек", "ертең сағат онда | 12-23 10:00"),
    ("Жұмаға дейін отчёт тапсыру керек", "жұмаға дейін | 12-25"),
    ("кешке нан сатып алу керек", "кешке | 12-22"),
    ("Сенбіде базарға бару", "сенбіде | 12-26"),
    ("Сәрсенбіде жиналыс", "сәрсенбіде | 12-23"),
    ("Таңертең жүгіру", "таңертең | 12-23"),
    // English
    ("Call Tim tomorrow at 10", "tomorrow at 10 | 12-23 10:00"),
    ("send the report by Friday", "by friday | 12-25"),
    ("pick up the kids at 5", "at 5 | 12-22 17:00"),
    ("dentist next Monday at 9:30 am", "next monday at 9:30 am | 12-28 09:30"),
    ("in two hours take out the laundry", "in two hours | 12-22 14:00"),
    ("pay rent on January 5th", "on january 5th | 01-05"),
    ("water the plants every morning", "every morning | -"),
    ("finish slides by the end of the week", "by the end of the week | 12-27"),
    ("take the pills tonight", "tonight | 12-22"),
    ("I may go to the gym", "-"),
]
for (phrase, expected) in phrases { check(phrase, time(phrase), expected) }

let titles: [(String, String)] = [
    ("Позвонить маме в воскресенье", "Позвонить маме"),
    ("Забронировать гостиницу в Астане на 5 января", "Забронировать гостиницу в Астане"),
    ("Летом отдыхать", "Летом отдыхать"),
    ("Полить цветы", "Полить цветы"),
    ("Встретиться с юристом во вторник, точнее в среду, в два часа дня", "Встретиться с юристом"),
    ("Send the report by Friday", "Send the report"),
]
for (title, expected) in titles { check("title " + title, TimeFinder.removingTime(from: title), expected) }

let note = "Завтра в 10 утра позвонить Тимуру, а ещё купить молоко."
let answer = #"{"tasks":[{"source":"Завтра в 10 утра позвонить Тимуру","title":"позвонить Тимуру завтра","list":"work"},{"source":"а ещё купить молоко","title":"Купить молоко","list":"shopping"},{"source":"x","title":"Купить молоко","list":"nope"}"#
do {
    let drafts = try TaskRules.drafts(from: answer, note: note, now: now, calendar: calendar)
    check("drafts", drafts.map { "\($0.title)/\($0.when)/\($0.list.rawValue)" }.joined(separator: "; "), "Позвонить Тимуру/завтра в 10 утра/work; Купить молоко//shopping")
} catch { check("drafts", "\(error)", "no error") }
check("empty", "\((try? TaskRules.drafts(from: #"{"tasks":[]}"#, note: note, now: now, calendar: calendar))?.count ?? -1)", "0")

func draft(_ source: String, _ title: String, _ list: String, note: String) -> String {
    let answer = "{\"tasks\":[{\"source\":\"\(source)\",\"title\":\"\(title)\",\"list\":\"\(list)\"}]}"
    let drafts = (try? TaskRules.drafts(from: answer, note: note, now: now, calendar: calendar)) ?? []
    return drafts.map { "\($0.title)/\($0.list.rawValue)" }.joined()
}
check("invented title", draft("Call Tim tomorrow at ten", "Забрать Сашу", "work", note: "Call Tim tomorrow at ten."), "Call Tim/work")
check("invented task", draft("Забрать Сашу", "Забрать Сашу", "work", note: "Call Tim tomorrow."), "")
let lists: [(String, TaskList, TaskList)] = [
    ("Записаться к стоматологу", .personal, .health), ("Оплатить интернет", .personal, .finance),
    ("Отправить договор Ерлану", .personal, .work), ("Договориться о встрече с мамой", .personal, .personal),
    ("Купить лекарства", .health, .shopping), ("Полить цветы", .personal, .home), ("Позвонить маме", .personal, .personal),
    ("Buy milk", .home, .shopping), ("Pay the electricity bill", .shopping, .finance), ("Дәрігерге бару", .personal, .health),
]
for (title, model, expected) in lists { check("list " + title, TaskRules.list(for: title, model: model).rawValue, expected.rawValue) }
for (note, expected) in [("Купить молоко", "ru"), ("Ертең нан сатып алу", "kk"), ("Call Tim", "en"), ("Созвон в Zoom с командой", "ru")] {
    check("language " + note, TaskRules.language(of: note), expected)
}

// What the model answered on the owner's phone, and the like. Each task: source, title, list.
func tasks(_ note: String, _ items: [[String]]) -> String {
    let answer = try! String(data: JSONSerialization.data(withJSONObject: ["tasks": items.map { ["source": $0[0], "title": $0[1], "list": $0[2]] }]), encoding: .utf8)!
    let drafts = (try? TaskRules.drafts(from: answer, note: note, now: now, calendar: calendar)) ?? []
    return drafts.map { "\($0.title)/\($0.when)/\($0.list.rawValue)" }.joined(separator: "; ")
}
let trousers = "С утра напомнить зайти в ателье, забрать брюки."
let errands: [(String, [[String]], String)] = [
    (trousers, [["С утра напомнить зайти в ателье", "Записаться в ателье", "personal"], ["забрать брюки", "Забрать брюки", "shopping"]], "Зайти в ателье, забрать брюки/с утра/personal"),
    (trousers, [[trousers, "Записаться в ателье", "personal"], [trousers, "Забрать брюки", "shopping"]], "Зайти в ателье, забрать брюки/с утра/personal"),
    (trousers, [["С утра напомнить зайти в ателье", "Записаться в ателье", "personal"]], "Зайти в ателье/с утра/personal"),
    ("Заехать в аптеку и купить витамины, позвонить маме.", [["Заехать в аптеку", "Заехать в аптеку", "health"], ["купить витамины", "Купить витамины", "shopping"], ["позвонить маме", "Позвонить маме", "personal"]], "Заехать в аптеку и купить витамины//shopping; Позвонить маме//personal"),
    ("Сходить в магазин, купить хлеб, молоко и сыр.", [["Сходить в магазин", "Сходить в магазин", "shopping"], ["купить хлеб, молоко и сыр", "Купить хлеб, молоко и сыр", "shopping"]], "Сходить в магазин, купить хлеб, молоко и сыр//shopping"),
    // These stay apart.
    ("Заехать в банк, забрать детей из садика.", [["Заехать в банк", "Заехать в банк", "finance"], ["забрать детей из садика", "Забрать детей из садика", "personal"]], "Заехать в банк//finance; Забрать детей из садика//personal"),
    ("Сходить в банк, позвонить маме.", [["Сходить в банк", "Сходить в банк", "finance"], ["позвонить маме", "Позвонить маме", "personal"]], "Сходить в банк//finance; Позвонить маме//personal"),
    ("Завтра зайти в банк, забрать брюки в пятницу.", [["Завтра зайти в банк", "Зайти в банк", "finance"], ["забрать брюки в пятницу", "Забрать брюки", "personal"]], "Зайти в банк/завтра/finance; Забрать брюки/в пятницу/personal"),
    ("Купить молоко, зайти в аптеку купить витамины.", [["Купить молоко, зайти в аптеку купить витамины.", "Купить молоко", "shopping"], ["зайти в аптеку купить витамины", "Зайти в аптеку", "health"], ["купить витамины", "Купить витамины", "shopping"]], "Купить молоко//shopping; Зайти в аптеку купить витамины//shopping"),
    ("Сходить в зал потренироваться и купить молоко.", [["Сходить в зал потренироваться", "Сходить в зал", "health"], ["купить молоко", "Купить молоко", "shopping"]], "Сходить в зал//health; Купить молоко//shopping"),
    ("Stop by the bakery and pick up the cake tomorrow.", [["Stop by the bakery", "Stop by the bakery", "personal"], ["pick up the cake tomorrow", "Pick up the cake", "shopping"]], "Stop by the bakery and pick up the cake/tomorrow/personal"),
    // The lead is not a part of the thing to do, except when it is.
    ("Напомни мне выключить обогреватель.", [["Напомни мне выключить обогреватель", "Напомни мне выключить обогреватель", "home"]], "Выключить обогреватель//home"),
    ("Напомнить папе про таблетки.", [["Напомнить папе про таблетки", "Напомнить папе про таблетки", "health"]], "Напомнить папе про таблетки//health"),
    // The words are the speaker's, only their order is not.
    ("Надо записаться к стоматологу на следующей неделе и заодно сдать анализы.", [["На следующей неделе записаться к стоматологу", "Записаться к стоматологу", "personal"]], "Записаться к стоматологу/на следующей неделе/health"),
    ("Надо машину на мойку отвезти в субботу утром и масло поменять.", [["В субботу утром машину на мойку отвезти", "Овезить машину на мойку", "personal"]], "Машину на мойку отвезти/в субботу утром/personal"),
    ("Маме позвонить в воскресенье, Данияру скинуть пятьдесят тысяч до среды.", [["Данияру скинуть пятьдесят тысяч до среды", "Скинуть пятьдесят тысяч до среды", "personal"]], "Данияру скинуть пятьдесят тысяч/до среды/personal"),
    ("Осталось забронировать гостиницу.", [["Осталось забронировать гостиницу", "Забронировать гостиницу", "personal"]], "Забронировать гостиницу//personal"),
    ("Созвон с командой был в десять. Вчера надо было позвонить Диане.", [["Созвон с командой был в десять", "Созвон с командой", "work"], ["Вчера надо было позвонить Диане", "Позвонить Диане", "personal"]], "Позвонить Диане//personal"),
    ("Нужны лампочки.", [["Нужны лампочки", "Купить лампочки", "shopping"]], "Купить лампочки//shopping"),
]
for (note, items, expected) in errands { check("errand " + note, tasks(note, items), expected) }

let long = String(repeating: "Надо сделать одно дело и потом другое. ", count: 40)
let parts = TaskRules.parts(of: long)
check("parts", "\(parts.allSatisfy { $0.count <= 400 }) \(parts.joined(separator: " ") == long.trimmingCharacters(in: .whitespaces))", "true true")
let endless = String(repeating: "слово ", count: 200).trimmingCharacters(in: .whitespaces)
check("endless", "\(TaskRules.parts(of: endless).allSatisfy { $0.count <= 400 }) \(TaskRules.parts(of: endless).joined(separator: " ") == endless)", "true true")

print(failures == 0 ? "All \(phrases.count + titles.count + lists.count + errands.count + 10) checks passed" : "\(failures) checks failed")
exit(failures == 0 ? 0 : 1)
