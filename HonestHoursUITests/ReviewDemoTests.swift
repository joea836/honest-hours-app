import XCTest

/// A slow walk through the app for Apple's reviewers, filmed by the "Review demo" workflow.
/// Skipped in normal test runs.
final class ReviewDemoTests: AppTestCase {
    @MainActor
    func testReviewDemoWalkthrough() throws {
        guard ProcessInfo.processInfo.environment["RECORD_DEMO"] == "1" else {
            throw XCTSkip("Only runs when the demo is being filmed")
        }
        continueAfterFailure = false
        func pause(_ seconds: Double) { Thread.sleep(forTimeInterval: seconds) }

        pause(2) // the Home Screen, before the app opens
        let app = launch()

        // First run: type an hourly rate and start.
        let rate = app.textFields["rateField"]
        XCTAssertTrue(rate.waitForExistence(timeout: 30))
        pause(3)
        rate.tap()
        pause(1)
        for ch in "12.71" { rate.typeText(String(ch)); pause(0.3) }
        pause(2)
        app.buttons["startButton"].tap()

        // Clock in, take a break, come back, clock out.
        let clockIn = app.buttons["clockInButton"]
        XCTAssertTrue(clockIn.waitForExistence(timeout: 10))
        pause(3)
        clockIn.tap()
        let clockOut = app.buttons["clockOutButton"]
        XCTAssertTrue(clockOut.waitForExistence(timeout: 10))
        pause(6) // the shift clock running
        app.buttons["breakButton"].tap()
        pause(4)
        app.buttons["breakButton"].tap()
        pause(4)
        clockOut.tap()
        XCTAssertTrue(clockIn.waitForExistence(timeout: 10))
        pause(5) // "Shift saved" and the last shift line

        // The week's hours and pay.
        app.tabBars.buttons["Timesheet"].tap()
        pause(6)

        // Settings: pay rate, overtime, currency, look.
        app.tabBars.buttons["Settings"].tap()
        pause(4)
        app.swipeUp()
        pause(3)
        app.swipeDown()
        pause(2)

        // Back to the clock.
        app.tabBars.buttons.element(boundBy: 0).tap()
        pause(3)
    }
}
