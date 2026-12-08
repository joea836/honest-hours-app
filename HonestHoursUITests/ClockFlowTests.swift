import XCTest

/// Drives the real app on an iPhone simulator, and saves a screenshot of each state.
final class ClockFlowTests: XCTestCase {
    @MainActor
    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "YES", "-AppleLanguages", "(en-GB)", "-AppleLocale", "en_GB"] + extra
        app.launch()
        return app
    }

    /// Keeps a screenshot in the test results, and in SHOTS_DIR when the build server sets it.
    @MainActor
    private func snap(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let folder = ProcessInfo.processInfo.environment["SHOTS_DIR"] {
            let file = URL(fileURLWithPath: folder).appendingPathComponent(name + ".png")
            try? shot.pngRepresentation.write(to: file)
        }
    }

    @MainActor
    private func status(_ app: XCUIApplication, beginsWith text: String) -> Bool {
        let match = NSPredicate(format: "identifier == 'statusLine' AND label BEGINSWITH %@", text)
        return app.staticTexts.matching(match).firstMatch.waitForExistence(timeout: 10)
    }

    @MainActor
    func testFirstRunThenClockInBreakAndOut() {
        continueAfterFailure = false
        let app = launch()

        // First run: one question.
        let rate = app.textFields["rateField"]
        XCTAssertTrue(rate.waitForExistence(timeout: 30), "The first-run screen should ask for the hourly rate")
        XCTAssertFalse(app.buttons["startButton"].isEnabled, "START stays off until a rate is typed")
        snap("1-first-run")
        rate.tap()
        rate.typeText("12.71")
        XCTAssertTrue(app.buttons["startButton"].isEnabled)
        app.buttons["startButton"].tap()

        // Straight to the Clock screen, not clocked in.
        let clockIn = app.buttons["clockInButton"]
        XCTAssertTrue(clockIn.waitForExistence(timeout: 10), "After START the Clock screen should show CLOCK IN")
        XCTAssertTrue(status(app, beginsWith: "EARNED THIS WEEK"))
        snap("2-ready-to-clock-in")

        // Clock in.
        clockIn.tap()
        let clockOut = app.buttons["clockOutButton"]
        XCTAssertTrue(clockOut.waitForExistence(timeout: 10))
        XCTAssertTrue(status(app, beginsWith: "ON SHIFT SINCE"))
        XCTAssertFalse(clockIn.exists, "You can't clock in twice")

        // Break and back.
        app.buttons["breakButton"].tap()
        XCTAssertTrue(status(app, beginsWith: "ON BREAK SINCE"))
        app.buttons["breakButton"].tap()
        XCTAssertTrue(status(app, beginsWith: "ON SHIFT SINCE"))

        // Clock out: back to the start, with the shift saved.
        clockOut.tap()
        XCTAssertTrue(clockIn.waitForExistence(timeout: 10))
        let last = app.staticTexts["lastShiftLine"]
        XCTAssertTrue(last.waitForExistence(timeout: 10), "The finished shift should be listed as the last shift")
        XCTAssertTrue(last.label.hasPrefix("Last shift"))
        snap("3-after-clock-out")
    }

    @MainActor
    func testSkippingTheRateTracksHoursOnly() {
        continueAfterFailure = false
        let app = launch()
        let skip = app.buttons["skipButton"]
        XCTAssertTrue(skip.waitForExistence(timeout: 30))
        skip.tap()
        XCTAssertTrue(app.buttons["clockInButton"].waitForExistence(timeout: 10))
        XCTAssertTrue(status(app, beginsWith: "HOURS THIS WEEK"), "With no rate the app shows hours, never £0.00")
    }

    /// The example week from the designs, for comparing the real app against them.
    @MainActor
    func testDesignScreens() {
        continueAfterFailure = true

        var app = launch(["-demoSeed", "onShift", "-demoNow", "2026-12-11T12:10:07Z"])
        XCTAssertTrue(app.buttons["clockOutButton"].waitForExistence(timeout: 30))
        XCTAssertTrue(status(app, beginsWith: "ON SHIFT SINCE 07:58"))
        snap("4-design-on-shift")

        app = launch(["-demoSeed", "onBreak", "-demoNow", "2026-12-11T12:10:07Z"])
        XCTAssertTrue(app.buttons["clockOutButton"].waitForExistence(timeout: 30))
        XCTAssertTrue(status(app, beginsWith: "ON BREAK SINCE 12:04"))
        snap("5-design-on-break")

        app = launch(["-demoSeed", "offShift", "-demoNow", "2026-12-11T21:40:00Z"])
        XCTAssertTrue(app.buttons["clockInButton"].waitForExistence(timeout: 30))
        XCTAssertTrue(status(app, beginsWith: "EARNED THIS WEEK"))
        snap("6-design-off-shift")
    }
}
