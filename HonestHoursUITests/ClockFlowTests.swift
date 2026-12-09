import XCTest

/// First run and the Clock screen: clocking in, breaks and clocking out.
final class ClockFlowTests: AppTestCase {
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

        // Clock out by mistake, and take it back: the shift carries on.
        clockOut.tap()
        XCTAssertTrue(clockIn.waitForExistence(timeout: 10))
        let saved = app.staticTexts["undoMessage"]
        XCTAssertTrue(saved.waitForExistence(timeout: 10), "Clocking out should say the shift was saved")
        XCTAssertTrue(saved.label.hasPrefix("Shift saved"), "Got: \(saved.label)")
        snap("26-shift-saved")
        app.buttons["undoButton"].tap()
        XCTAssertTrue(clockOut.waitForExistence(timeout: 10), "Undo puts the shift back on the clock")
        XCTAssertTrue(status(app, beginsWith: "ON SHIFT SINCE"))
        XCTAssertFalse(saved.exists)

        // Clock out for real: back to the start, with the shift saved.
        clockOut.tap()
        XCTAssertTrue(clockIn.waitForExistence(timeout: 10))
        let last = app.staticTexts["lastShiftLine"]
        XCTAssertTrue(last.waitForExistence(timeout: 10), "The finished shift should be listed as the last shift")
        XCTAssertTrue(last.label.hasPrefix("Last shift"))
        snap("3-after-clock-out")
    }

    /// The currency can be picked on the very first screen.
    @MainActor
    func testPickingACurrencyOnFirstRun() {
        continueAfterFailure = false
        let app = launch()
        let rate = app.textFields["rateField"]
        XCTAssertTrue(rate.waitForExistence(timeout: 30))
        XCTAssertTrue(reads(app, "currencyButton", "Pounds (£)"), "A UK phone starts in pounds")

        app.descendants(matching: .any).matching(identifier: "currencyButton").firstMatch.tap()
        let euros = app.buttons["Euros (€)"]
        XCTAssertTrue(euros.waitForExistence(timeout: 10), "The list of currencies should open")
        euros.tap()
        XCTAssertTrue(reads(app, "currencyButton", "Euros (€)"))
        snap("37-first-run-euros")

        rate.tap()
        rate.typeText("15")
        app.buttons["startButton"].tap()
        XCTAssertTrue(app.buttons["clockInButton"].waitForExistence(timeout: 10))
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(reads(app, "jobRow", "€15.00 an hour"))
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
