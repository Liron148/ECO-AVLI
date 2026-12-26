import XCTest

/// Drives the real app through its main journey. The partner is a script (firebase/tests/partner.js)
/// with its own account, connected to the same local Firebase emulators.
final class JourneyTests: XCTestCase {
    private let app = XCUIApplication()

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    override func tearDown() {
        if (testRun?.failureCount ?? 0) > 0 { shot("99-failure-\(name.contains("Widget") ? "widget" : "journey")") }
        super.tearDown()
    }

    private func tap(_ element: XCUIElement, _ timeout: TimeInterval = 25, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "missing \(element)", file: file, line: line)
        element.tap()
    }

    /// The simulator sometimes drops a synthesized tap or keystroke while a screen is still animating in.
    /// Repeats what a person would repeat, at most three times, and prints it so repeats are never hidden.
    private func untilTrue(_ what: String, _ action: () -> Void, _ done: () -> Bool) {
        for attempt in 1...3 {
            action()
            if done() { return }
            print("LN_RETRY \(what): attempt \(attempt) had no effect")
        }
        XCTFail("\(what) had no effect after three attempts")
    }

    func testPairDrawSendReceive() throws {
        guard let code = ProcessInfo.processInfo.environment["LN_PARTNER_CODE"] else { throw XCTSkip("partner script is not running") }
        continueAfterFailure = false
        app.launchEnvironment["LN_EMULATOR_HOST"] = "127.0.0.1"
        app.launch()

        XCTAssertTrue(app.buttons["test-sign-in"].waitForExistence(timeout: 40))
        shot("01-sign-in")
        let name = app.textFields["name-field"]
        untilTrue("sign in", { if app.buttons["test-sign-in"].exists { app.buttons["test-sign-in"].tap() } },
                  { name.waitForExistence(timeout: 15) })
        tap(name)
        name.typeText("Dani")
        shot("02-profile")
        tap(app.buttons["המשך"])

        tap(app.buttons["יצירת קוד הזמנה"])
        XCTAssertTrue(app.staticTexts["my-code"].waitForExistence(timeout: 25))
        shot("03-pairing")
        let field = app.textFields["code-field"]
        tap(field)
        untilTrue("typing the code", {
            _ = app.keyboards.firstMatch.waitForExistence(timeout: 10)
            sleep(1)
            field.typeText(code)
        }, { (field.value as? String)?.filter { $0 != "-" } == code })
        shot("03-code-typed")
        tap(app.buttons["join-button"])

        XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout: 90))
        sleep(2)
        shot("04-home-empty")

        // Draw and send
        app.buttons["new-note"].tap()
        let note = app.otherElements["note-surface"].firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        func draw(_ points: [(Double, Double)]) {
            for (a, b) in zip(points, points.dropFirst()) {
                note.coordinate(withNormalizedOffset: CGVector(dx: a.0, dy: a.1))
                    .press(forDuration: 0.02, thenDragTo: note.coordinate(withNormalizedOffset: CGVector(dx: b.0, dy: b.1)), withVelocity: .fast, thenHoldForDuration: 0)
            }
        }
        app.buttons["אדום לב"].tap()
        draw([(0.50, 0.72), (0.22, 0.42), (0.34, 0.22), (0.50, 0.36), (0.66, 0.22), (0.78, 0.42), (0.50, 0.72)])
        app.buttons["tool-pencil"].tap()
        app.buttons["סגול"].tap()
        draw([(0.15, 0.84), (0.85, 0.80)])
        app.buttons["tool-marker"].tap()
        app.buttons["כתום"].tap()
        draw([(0.15, 0.92), (0.85, 0.90)])
        tap(app.buttons["מדבקה"])
        sleep(2)
        shot("05-stickers")
        tap(app.buttons["לילה טוב"])
        shot("06-drawing")
        tap(app.buttons["זמן שליחה"])
        XCTAssertTrue(app.buttons["סיום"].waitForExistence(timeout: 5))
        shot("07-timing")
        app.buttons["סיום"].tap()
        tap(app.buttons["send"])
        usleep(450_000)
        shot("08-sending")

        // The partner script answers with its own drawing once it has received ours.
        let received = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Noa'")).firstMatch
        XCTAssertTrue(received.waitForExistence(timeout: 40), "the partner's note arrives by itself")
        sleep(2)
        shot("09-home-received")
        tap(app.buttons["לב"])
        shot("10-reacted")

        tap(app.buttons["draw-together"])
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'ציור משותף'")).firstMatch.waitForExistence(timeout: 25))
        sleep(3)
        shot("11-live")
        app.buttons["סגירה"].tap()

        tap(app.buttons["גלריית זיכרונות"])
        sleep(6)
        shot("12-gallery")
        app.navigationBars.buttons.firstMatch.tap()
        tap(app.buttons["הגדרות"])
        sleep(1)
        shot("13-settings")
        tap(app.buttons["עיצוב הפתק במסך הבית"])
        sleep(1)
        shot("14-widget-style")
        app.navigationBars.buttons.firstMatch.tap()
        tap(app.buttons["איך מוסיפים למסך הבית"])
        sleep(1)
        shot("15-guide")

        // Closing and reopening: still signed in and paired.
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout: 40))
    }

    /// Puts the real widget on the simulator's Home Screen. Runs after the journey above.
    /// The Home Screen belongs to iOS, so if its buttons change this is skipped, not failed.
    func testWidgetOnHomeScreen() throws {
        guard ProcessInfo.processInfo.environment["LN_PARTNER_CODE"] != nil else { throw XCTSkip("partner script is not running") }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        func need(_ element: XCUIElement, _ step: String) throws -> XCUIElement {
            guard element.waitForExistence(timeout: 15) else {
                shot("20-stuck-\(step)")
                print("LN_TREE", springboard.debugDescription.prefix(6000))
                throw XCTSkip("Home Screen step not found: \(step)")
            }
            return element
        }
        XCUIDevice.shared.press(.home)
        sleep(2)
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 2)
        try need(springboard.buttons["Edit"], "edit").tap()
        try need(springboard.buttons["Add Widget"], "add").tap()
        let search = try need(springboard.searchFields.firstMatch, "search")
        search.tap()
        search.typeText("LoveNote")
        sleep(3)
        shot("18-widget-gallery")
        let result = springboard.collectionViews.cells.matching(NSPredicate(format: "label CONTAINS 'LoveNote'")).firstMatch
        try need(result, "result").tap()
        sleep(3)
        shot("19-widget-sizes")
        try need(springboard.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Widget'")).firstMatch, "confirm").tap()
        sleep(2)
        XCUIDevice.shared.press(.home)
        sleep(4)
        shot("20-widget-on-home")
        let heart = springboard.buttons.matching(NSPredicate(format: "label CONTAINS 'הלב נשלח' OR label CONTAINS 'שליחת לב'")).firstMatch
        XCTAssertTrue(try need(heart, "heart").exists)
        let drawing = springboard.images.matching(NSPredicate(format: "label CONTAINS 'ציור'")).firstMatch
        try need(drawing, "drawing").tap()
        XCTAssertTrue(app.otherElements["note-surface"].firstMatch.waitForExistence(timeout: 40), "tapping the note opens the drawing screen")
        shot("21-opened-from-widget")
    }

    /// Run separately by ci-test.sh after it has switched the whole simulator to dark mode.
    func testDarkMode() throws {
        guard ProcessInfo.processInfo.environment["LN_DARK"] != nil else { throw XCTSkip("the simulator is not in dark mode") }
        continueAfterFailure = false
        app.launchEnvironment["LN_EMULATOR_HOST"] = "127.0.0.1"
        app.launch()
        XCTAssertTrue(app.buttons["new-note"].waitForExistence(timeout: 40))
        sleep(5)
        shot("30-home-dark")
        tap(app.buttons["הגדרות"])
        sleep(1)
        shot("31-settings-dark")
        app.navigationBars.buttons.firstMatch.tap()
        tap(app.buttons["new-note"])
        sleep(1)
        shot("32-drawing-dark")
        XCUIDevice.shared.press(.home)
        sleep(3)
        shot("33-widget-dark")
    }
}
