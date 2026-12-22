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

    override func setUp() {
        continueAfterFailure = true
    }

    // MARK: - Newcomers

    /// Presses the first big button everywhere.
    func testImpatient() {
        start("impatient")
        shot("first-launch")
        tap("Скачать")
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
        tapFirst(beginning: "Скачать")
        sleep(2)
        shot("tasks-downloading")
        let task = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'смету'")).firstMatch
        _ = task.waitForExistence(timeout: 420)
        shot("tasks-after-download")
        tap("Записи")
        openFirstRecording()
        shot("detail")
        tapFirst(beginning: "Найти задачи")
        sleep(25)
        shot("detail-tasks")
        app.swipeUp()
        shot("detail-tasks-bottom")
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
        tap("Скачать")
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
        tap("Скачать")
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
        if button("Скачать").exists {
            shot("download-failed")
            tap("Скачать")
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
        if !button("Скачать").exists { tapFirst(beginning: "Русский") }
        button("Скачать").doubleTap()
        taps += 2
        sleep(2)
        shot("download-double-tap")
        tap("Пропустить")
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
        network("grant")
        sleep(4)
        app.launch()
        sleep(3)
        shot("relaunched-while-model-missing")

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
        if button("Скачать").exists { tap("Скачать") }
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
        shot("deleted")
        let search = app.searchFields.firstMatch
        if search.exists {
            search.tap()
            search.typeText("zzzz")
            sleep(1)
            shot("search-nothing")
        }
    }

    // MARK: - Steps

    private func start(_ name: String) {
        persona = name
        app.launchArguments = ["-AppleLanguages", "(ru)", "-AppleLocale", "ru_RU", "-voice", ProcessInfo.processInfo.environment["VOICE"] ?? ""]
        app.launch()
        sleep(3)
    }

    private func button(_ label: String) -> XCUIElement {
        app.buttons[label].firstMatch
    }

    private func tap(_ label: String) {
        press(button(label), label)
    }

    private func tapFirst(beginning label: String) {
        press(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@ AND elementType IN {9, 39, 75}", label)).firstMatch, label)
    }

    private func press(_ element: XCUIElement, _ name: String) {
        guard element.waitForExistence(timeout: 5) else {
            shot("missing-\(name)")
            note("MISSING \(name)")
            return
        }
        taps += 1
        note("TAP \(taps) \(name)")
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
        guard alert.waitForExistence(timeout: 3) else { return }
        shot("microphone-question", of: XCUIScreen.main)
        let labels = allow ? ["Allow", "Разрешить", "OK"] : ["Don’t Allow", "Don't Allow", "Запретить", "Не разрешать"]
        taps += 1
        for label in labels where alert.buttons[label].exists {
            alert.buttons[label].tap()
            return
        }
        alert.buttons.element(boundBy: allow ? alert.buttons.count - 1 : 0).tap()
    }

    private func waitForModel() {
        let began = Date()
        XCTAssertTrue(button("Записать").waitForExistence(timeout: 600), "no home screen")
        note("MODEL READY in \(Int(Date().timeIntervalSince(began)))s")
    }

    private func waitForText() {
        let began = Date()
        let text = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'Тимур'")).firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 420), "no text")
        note("TEXT in \(Int(Date().timeIntervalSince(began)))s")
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
        let gear = app.navigationBars.buttons.element(boundBy: app.navigationBars.buttons.count - 1)
        note("GEAR label=\(gear.label)")
        gear.tap()
        sleep(1)
    }

    private func back() {
        taps += 1
        app.navigationBars.buttons.firstMatch.tap()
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
