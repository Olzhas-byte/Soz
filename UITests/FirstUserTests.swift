import XCTest

/// Walks through the app like four different newcomers and photographs every step.
/// Real app, real models; only the voice comes from a file (`-voice`), since a build machine has no microphone.
/// Started by `scripts/first-users.sh`.
final class FirstUserTests: XCTestCase {
    private let app = XCUIApplication()
    private let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private var persona = ""
    private var shots = 0
    private var taps = 0
    private var asked = false

    override func setUp() {
        continueAfterFailure = true
    }

    // MARK: - Newcomers

    /// Presses the first big button everywhere.
    func testImpatient() {
        start("impatient")
        shot("first-launch")
        tapFirst(beginning: "Скачать")
        sleep(2)
        shot("downloading")
        waitForModel()
        shot("home")
        record(seconds: 5, name: "recording")
        shot("just-stopped")
        waitForText()
        shot("text-in-list")
        note("FIRST SUCCESS after \(taps) taps")

        tap("Задачи")
        sleep(1)
        shot("tasks-tab")
        tap("Разрешить и включить")
        waitForTask()
        shot("tasks-tab-filled")
        tap("Напоминать о задачах")
        allowNotifications()
        shot("reminders-on")
        openSettings()
        tap("Задачи")
        sleep(1)
        shot("task-settings")
        back()
        tap("Готово")
        sleep(1)
        tap("Записи")
        openFirstRecording()
        shot("detail-tasks")
        back()
        tap("Задачи")
        sleep(1)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] 'Отправить договор'")).firstMatch.tap()
        sleep(1)
        shot("task-edit")
    }

    /// Reads everything before downloading anything.
    func testSkeptic() {
        start("skeptic")
        shot("first-launch")
        app.swipeUp()
        shot("first-launch-scrolled")
        tap("Пропустить")
        sleep(1)
        shot("home-without-model")
        tap("Задачи")
        sleep(1)
        shot("tasks-without-model")
        tap("Записи")
        openSettings()
        shot("settings")
        tapFirst(beginning: "Политика")
        sleep(8)
        shot("privacy-page", of: XCUIScreen.main)
        app.activate()
        sleep(1)
        tap("Лицензии")
        sleep(1)
        shot("licenses")
        back()
        tap("Задачи")
        sleep(1)
        shot("settings-tasks")
        back()
        tapFirst(beginning: "Языки и модель")
        sleep(1)
        shot("settings-languages")
        tapFirst(beginning: "Скачать")
        sleep(3)
        shot("settings-downloading")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Модель установлена'")).firstMatch.waitForExistence(timeout: 600))
        shot("settings-installed")
        back()
        tap("Готово")
        sleep(1)
        record(seconds: 5, name: "recording")
        waitForText()
        shot("text-in-list")
        note("FIRST SUCCESS after \(taps) taps")
    }

    /// The narrowest iPhone, 375 points, on a slow connection that also breaks.
    func testSmallPhoneSlowNetwork() {
        network("3g")
        start("smallphone")
        shot("first-launch")
        tapFirst(beginning: "Скачать")
        sleep(5)
        shot("download-5s")
        sleep(40)
        shot("download-45s")
        XCUIDevice.shared.press(.home)
        sleep(10)
        app.activate()
        sleep(2)
        shot("download-after-leaving")
        network("off")
        sleep(90)
        shot("download-connection-lost")
        network("on")
        sleep(5)
        if download.exists {
            shot("download-failed")
            tapFirst(beginning: "Скачать")
        }
        waitForModel()
        shot("home")
        record(seconds: 5, name: "recording")
        waitForText()
        shot("text-in-list")
        note("FIRST SUCCESS after \(taps) taps")
        openFirstRecording()
        shot("detail")
        back()
        tap("Задачи")
        sleep(1)
        shot("tasks-tab")
        openSettings()
        shot("settings")
    }

    /// Does everything in the wrong order, twice.
    func testBreaker() {
        start("breaker")
        // No language at all.
        for language in ["Русский", "English", "Қазақша"] where app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", language)).firstMatch.exists {
            shot("languages-before-\(language)")
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", language)).firstMatch.tap()
        }
        shot("languages-toggled")
        tapFirst(beginning: "Русский")
        shot("russian-toggled")
        if !download.exists { tapFirst(beginning: "Русский") }
        download.doubleTap()
        taps += 2
        sleep(2)
        shot("download-double-tap")
        tapFirst(beginning: app.buttons["Пропустить"].exists ? "Пропустить" : "Записывать")
        sleep(1)
        shot("skipped-while-downloading")

        // Says no to the microphone.
        tap("Записать")
        answer(allow: false)
        sleep(1)
        shot("microphone-denied")
        if app.alerts.buttons.firstMatch.exists { app.alerts.buttons.firstMatch.tap() }
        tap("Записать")
        sleep(1)
        shot("microphone-denied-again")
        if app.alerts.buttons.firstMatch.exists { app.alerts.buttons.firstMatch.tap() }
        // Then thinks again and starts over.
        app.terminate()
        app.resetAuthorizationStatus(for: .microphone)
        app.launch()
        sleep(3)
        shot("relaunched-while-model-missing")
        tap("Записать")
        answer(allow: true)
        sleep(2)
        tap("Отменить")
        sleep(1)

        // Records before the model is there, with double taps.
        button("Записать").doubleTap()
        taps += 2
        sleep(4)
        shot("recording-double-tap")
        button("Стоп").doubleTap()
        taps += 2
        sleep(2)
        shot("stopped-double-tap")
        openFirstRecording()
        shot("detail-without-model")
        back()

        // Cancels, leaves in the middle, makes a very short one.
        tap("Записать")
        sleep(6)
        tap("Отменить")
        sleep(1)
        shot("cancelled")
        tap("Записать")
        sleep(2)
        XCUIDevice.shared.press(.home)
        sleep(4)
        app.activate()
        sleep(1)
        shot("recording-after-leaving")
        tap("Стоп")
        sleep(1)
        shot("after-leaving-stopped")

        openSettings()
        tapFirst(beginning: "Языки и модель")
        sleep(1)
        shot("languages-after-relaunch")
        if download.exists { tapFirst(beginning: "Скачать") }
        back()
        tap("Готово")
        waitForText()
        shot("text-in-list")
        note("FIRST SUCCESS after \(taps) taps")

        // Deletes by a swipe, searches for nothing.
        app.cells.firstMatch.swipeLeft()
        sleep(1)
        shot("swipe-delete")
        if button("Удалить").exists { tap("Удалить") }
        sleep(1)
        shot("delete-question")
        if button("Удалить").exists { tap("Удалить") }
        sleep(1)
        shot("deleted")

        // The app is closed in the middle of a recording.
        let before = app.cells.count
        tap("Записать")
        sleep(4)
        app.terminate()
        app.launch()
        sleep(6)
        shot("closed-while-recording")
        note("RECORDINGS before \(before), after being closed while recording \(app.cells.count)")
        let search = app.searchFields.firstMatch
        if search.exists {
            search.tap()
            search.typeText("zzzz")
            sleep(1)
            shot("search-nothing")
        }
    }

    /// A meeting: longer than one piece the app reads at a time.
    func testLong() {
        start("long")
        tapFirst(beginning: "Скачать")
        stopAndContinue()
        waitForModel()
        record(seconds: 4, name: "recording")
        sleep(30)
        shot("transcribing")
        let began = Date()
        let busy = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Расшифровка'")).firstMatch
        for minute in 0..<18 where busy.exists {
            sleep(60)
            if minute < 4 { shot("transcribing-\(minute + 1)-min") }
        }
        note("LONG TEXT in \(Int(Date().timeIntervalSince(began)) + 30)s")
        openFirstRecording()
        shot("detail")
        let text = app.staticTexts.allElementsBoundByIndex.map(\.label).max { $0.count < $1.count } ?? ""
        note("LONG TEXT \(text.count) characters: \(text)")
        XCTAssertTrue(text.contains("Дыня") || text.contains("дыня"), "the end of the recording is missing")
    }

    /// A phone with less than 6 GB of memory gets another model.
    func testSmallMemory() {
        start("smallmemory", extra: ["-smallMemory", "YES"])
        shot("first-launch")
        tapFirst(beginning: "Скачать")
        stopAndContinue()
        sleep(2)
        XCUIDevice.shared.press(.home)
        sleep(8)
        app.activate()
        sleep(1)
        shot("download-after-leaving")
        waitForModel()
        shot("home")
        record(seconds: 5, name: "recording")
        waitForText()
        shot("text-in-list")
        note("FIRST SUCCESS after \(taps) taps")
        // Without the internet, as promised.
        network("off")
        app.terminate()
        app.launch()
        sleep(5)
        record(seconds: 5, name: "recording-offline")
        let texts = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'Тимур'"))
        for _ in 0..<60 where texts.count < 2 { sleep(5) }
        shot("offline")
        XCTAssertEqual(texts.count, 2, "no text without the internet")
        network("on")
    }

    /// A call comes while the phone is locked: everything from the Lock Screen.
    func testLockScreen() {
        start("lockscreen", extra: ["-interrupt", "12"])
        tap("Пропустить")
        sleep(1)
        tap("Записать")
        answer(allow: true)
        sleep(2)
        shot("recording")
        XCUIDevice.shared.press(.home)
        sleep(1)
        shot("dynamic-island", of: XCUIScreen.main)
        app.activate()
        sleep(12)
        shot("paused-in-app")
        // Not left open under the Lock Screen: coming to the front goes on by itself.
        XCUIDevice.shared.press(.home)
        sleep(2)
        lock()
        lock()
        shot("locked-paused", of: XCUIScreen.main)
        pressOnLockScreen("Продолжить")
        let goOn = system.buttons["Продолжить"].firstMatch
        // The simulator took 10 s to run the button; the app itself goes on at once.
        if !goOn.waitForNonExistence(timeout: 30) {
            // The first tap may only light the screen up.
            note("STILL PAUSED after the first tap")
            shot("locked-still-paused", of: XCUIScreen.main)
            pressOnLockScreen("Продолжить")
        }
        XCTAssertTrue(goOn.waitForNonExistence(timeout: 12), "still paused after Go on")
        shot("locked-recording", of: XCUIScreen.main)
        sleep(4)
        pressOnLockScreen("Остановить")
        sleep(3)
        shot("locked-stopped", of: XCUIScreen.main)
        XCTAssertTrue(system.buttons["Остановить"].firstMatch.waitForNonExistence(timeout: 20), "the banner stays after Stop")
        shot("locked-stopped-later", of: XCUIScreen.main)
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        sleep(3)
        shot("saved")
        XCTAssertGreaterThanOrEqual(app.cells.count, 1, "nothing saved from the Lock Screen")
    }

    /// Needs the largest letters iOS has.
    func testLargeText() {
        start("largetext", extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        shot("first-launch")
        app.swipeUp()
        shot("first-launch-scrolled")
        tap("Пропустить")
        sleep(1)
        shot("home")
        record(seconds: 4, name: "recording")
        shot("list")
        tap("Задачи")
        sleep(1)
        shot("tasks-tab")
        openSettings()
        shot("settings")
        tapFirst(beginning: "Языки и модель")
        sleep(1)
        shot("settings-languages")
    }

    // MARK: - Steps

    /// The side button: locks the phone, and pressed again lights the screen up.
    private func lock() {
        XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
        sleep(2)
    }

    private func pressOnLockScreen(_ label: String) {
        let button = system.buttons[label].firstMatch
        guard button.waitForExistence(timeout: 10) else {
            XCTFail("no \(label) on the Lock Screen")
            return note("MISSING on the Lock Screen: \(label)\n\(system.debugDescription.prefix(6000))")
        }
        taps += 1
        note("TAP \(taps) \(label) on the Lock Screen")
        button.tap()
    }

    private func start(_ name: String, extra: [String] = []) {
        persona = name
        app.launchArguments = ["-AppleLanguages", "(ru)", "-AppleLocale", "ru_RU", "-voice", ProcessInfo.processInfo.environment["VOICE"] ?? ""] + extra
        app.launch()
        sleep(3)
    }

    private func stopAndContinue() {
        sleep(3)
        tap("Остановить загрузку")
        sleep(2)
        shot("download-stopped")
        tapFirst(beginning: "Продолжить загрузку")
        sleep(1)
        shot("download-continued")
    }

    private func button(_ label: String) -> XCUIElement {
        app.buttons[label].firstMatch
    }

    private var download: XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Скачать'")).firstMatch
    }

    private func tap(_ label: String) {
        press(app.buttons.matching(NSPredicate(format: "label == %@", label)), label)
    }

    private func tapFirst(beginning label: String) {
        press(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@ AND elementType IN {9, 39, 75}", label)), label)
    }

    /// A screen under a sheet has buttons with the same names, so the one that can be tapped wins.
    private func press(_ query: XCUIElementQuery, _ name: String) {
        guard query.firstMatch.waitForExistence(timeout: 5) else {
            shot("missing-\(name)")
            note("MISSING \(name)")
            return
        }
        taps += 1
        note("TAP \(taps) \(name)")
        // Large letters push things off the screen; a person would scroll.
        for _ in 0..<8 where !query.allElementsBoundByIndex.contains(where: \.isHittable) { app.swipeUp(velocity: .slow) }
        let element = query.allElementsBoundByIndex.last { $0.isHittable } ?? query.firstMatch
        if element.isHittable {
            element.tap()
        } else {
            shot("unreachable-\(name)")
            note("NOT HITTABLE \(name)")
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
    }

    private func record(seconds: UInt32, name: String) {
        tap("Записать")
        answer(allow: true)
        sleep(seconds)
        shot(name)
        tap("Стоп")
        sleep(1)
    }

    /// The system question about the microphone, when there is one.
    private func answer(allow: Bool) {
        let alert = system.alerts.firstMatch
        guard alert.waitForExistence(timeout: asked ? 1 : 60) else { return }
        asked = true
        sleep(1)
        shot("microphone-question", of: XCUIScreen.main)
        let labels = allow ? ["Allow", "Разрешить", "OK"] : ["Don’t Allow", "Don't Allow", "Запретить", "Не разрешать"]
        taps += 1
        for label in labels where alert.buttons[label].exists {
            alert.buttons[label].tap()
            return
        }
        alert.buttons.element(boundBy: allow ? alert.buttons.count - 1 : 0).tap()
    }

    private func allowNotifications() {
        let alert = system.alerts.firstMatch
        guard alert.waitForExistence(timeout: 10) else { return note("NO NOTIFICATION QUESTION") }
        shot("notification-question", of: XCUIScreen.main)
        taps += 1
        alert.buttons.element(boundBy: alert.buttons.count - 1).tap()
        sleep(2)
    }

    private func waitForModel() {
        let began = Date()
        let failure = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Не удалось скачать'")).firstMatch
        for _ in 0..<120 where !button("Записать").exists && !failure.exists { sleep(5) }
        XCTAssertTrue(button("Записать").exists, "no home screen")
        note("MODEL READY in \(Int(Date().timeIntervalSince(began)))s")
    }

    private func waitForText() {
        let began = Date()
        // The processor is busy with the model; asking for the screen at once may time out.
        sleep(8)
        let text = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'Тимур'")).firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 420), "no text")
        note("TEXT in \(Int(Date().timeIntervalSince(began)))s")
    }

    private func waitForTask() {
        let began = Date()
        let task = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] 'Подготовить смету'")).firstMatch
        XCTAssertTrue(task.waitForExistence(timeout: 60), "no tasks")
        note("TASKS in \(Int(Date().timeIntervalSince(began)))s")
    }

    private func openFirstRecording() {
        let cell = app.cells.firstMatch
        guard cell.waitForExistence(timeout: 5) else { return note("NO RECORDING") }
        taps += 1
        cell.tap()
        sleep(1)
    }

    private func openSettings() {
        taps += 1
        let gear = app.navigationBars.buttons.matching(NSPredicate(format: "NOT (label IN {'Записи', 'Задачи'})")).firstMatch
        note("GEAR reads as \(gear.label)")
        gear.tap()
        sleep(1)
    }

    private func back() {
        taps += 1
        let buttons = app.navigationBars.buttons.matching(NSPredicate(format: "identifier == 'BackButton' OR label IN {'Назад', 'Back', 'Настройки', 'Soz'}"))
        (buttons.allElementsBoundByIndex.last { $0.isHittable } ?? buttons.firstMatch).tap()
        sleep(1)
    }

    /// Asks `scripts/first-users.sh` to change the network or a permission.
    private func network(_ command: String) {
        guard let path = ProcessInfo.processInfo.environment["CONTROL"] else { return }
        try? command.write(toFile: path, atomically: true, encoding: .utf8)
        sleep(3)
    }

    private func shot(_ name: String, of screen: XCUIScreen = .main) {
        shots += 1
        guard let folder = ProcessInfo.processInfo.environment["SHOTS"] else { return }
        let file = String(format: "%@-%02d-%@.png", persona, shots, name.replacingOccurrences(of: " ", with: "-"))
        try? screen.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent(file))
        note("SHOT \(file)")
    }

    private func note(_ text: String) {
        guard let folder = ProcessInfo.processInfo.environment["SHOTS"] else { return }
        let url = URL(fileURLWithPath: folder).appendingPathComponent("log.txt")
        let line = "\(persona) \(text)\n"
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else {
            try? Data(line.utf8).write(to: url)
        }
    }
}
