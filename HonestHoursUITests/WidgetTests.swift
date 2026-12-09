import XCTest

/// The Home Screen and Lock Screen widgets, drawn inside the app on a test page.
/// Their button runs the same Clock in and Clock out actions as the real widget and Siri.
final class WidgetTests: AppTestCase {
    @MainActor
    func testClockingInAndOutFromTheWidget() {
        let app = launch(["-demoSeed", "offShift", "-demoNow", "2026-12-11T21:40:00Z", "-previewWidget", "YES"])
        let clockIn = app.buttons["widget-clock-in"]
        XCTAssertTrue(clockIn.waitForExistence(timeout: 30), "Off shift, the widget offers Clock in")
        XCTAssertTrue(reads(app, "widget-time", ":"), "Off shift, the widget shows the week's hours")
        snap("41-widget-off-shift")

        clockIn.tap()
        let clockOut = app.buttons["widget-clock-out"]
        XCTAssertTrue(clockOut.waitForExistence(timeout: 10), "After Clock in, the widget offers Clock out")
        XCTAssertFalse(clockIn.exists)
        sleep(2)
        snap("42-widget-on-shift")

        clockOut.tap()
        XCTAssertTrue(clockIn.waitForExistence(timeout: 10), "After Clock out, the widget offers Clock in again")
    }

    @MainActor
    func testTheWidgetDuringABreak() {
        let app = launch(["-demoSeed", "onBreak", "-demoNow", "2026-12-11T12:10:07Z", "-previewWidget", "YES"])
        XCTAssertTrue(app.buttons["widget-clock-out"].waitForExistence(timeout: 30), "On a break, the widget offers Clock out")
        snap("43-widget-on-break")
    }
}
