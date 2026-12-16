import XCTest

/// The Home Screen and Lock Screen widgets, the live shift and the Control Centre switch,
/// drawn inside the app on a test page. Their buttons run the same actions as the real ones and Siri.
final class WidgetTests: AppTestCase {
    @MainActor
    func testClockingInAndOutFromTheWidget() {
        let app = launch(["-demoSeed", "offShift", "-demoNow", "2026-12-11T21:40:00Z", "-previewWidget", "YES"])
        let clockIn = app.buttons["widget-clock-in"]
        XCTAssertTrue(clockIn.waitForExistence(timeout: 30), "Off shift, the widget offers Clock in")
        XCTAssertTrue(reads(app, "widget-time", ":"), "Off shift, the widget shows the week's hours")
        XCTAssertTrue(app.buttons["medium-clock-in"].exists, "The wide widget offers Clock in too")
        XCTAssertTrue(app.buttons["lock-clock-in"].exists, "The Lock Screen button offers Clock in")
        XCTAssertFalse(app.buttons["medium-start-break"].exists, "No break button before clocking in")
        snap("41-widget-off-shift")

        clockIn.tap()
        let clockOut = app.buttons["widget-clock-out"]
        XCTAssertTrue(clockOut.waitForExistence(timeout: 10), "After Clock in, the widget offers Clock out")
        XCTAssertFalse(clockIn.exists)
        XCTAssertTrue(app.buttons["medium-start-break"].exists, "On shift, the wide widget offers a break")
        XCTAssertTrue(app.buttons["lock-clock-out"].exists, "On shift, the Lock Screen button clocks out")
        sleep(2)
        snap("42-widget-on-shift")

        app.buttons["medium-start-break"].tap()
        XCTAssertTrue(app.buttons["medium-end-break"].waitForExistence(timeout: 10), "A break can be started from the widget")
        XCTAssertTrue(app.buttons["widget-end-break"].exists, "The small widget offers End break too")
        sleep(2)
        snap("44-widget-break-from-widget")

        app.buttons["widget-end-break"].tap()
        XCTAssertTrue(app.buttons["medium-start-break"].waitForExistence(timeout: 10), "The break can be ended from the widget")

        app.buttons["lock-clock-out"].tap()
        XCTAssertTrue(clockIn.waitForExistence(timeout: 10), "After Clock out, the widget offers Clock in again")
    }

    @MainActor
    func testTheWidgetDuringABreak() {
        let app = launch(["-demoSeed", "onBreak", "-demoNow", "2026-12-11T12:10:07Z", "-previewWidget", "YES"])
        XCTAssertTrue(app.buttons["widget-clock-out"].waitForExistence(timeout: 30), "On a break, the widget offers Clock out")
        XCTAssertTrue(app.buttons["medium-end-break"].exists, "On a break, the wide widget offers End break")
        snap("43-widget-on-break")
    }

    @MainActor
    func testTheLiveShiftAndControlCentre() {
        let app = launch(["-demoSeed", "onShift", "-demoNow", "2026-12-11T12:10:07Z", "-previewWidget", "YES", "-widgetPage", "live"])
        XCTAssertTrue(app.buttons["live-start-break"].waitForExistence(timeout: 30), "On shift, the live shift offers a break")
        XCTAssertTrue(app.buttons["live-clock-out"].exists, "On shift, the live shift offers Clock out")
        XCTAssertTrue(app.buttons["control-on"].exists, "The Control Centre switch shows on shift")
        sleep(2)
        snap("45-live-shift-on-shift")

        app.buttons["live-start-break"].tap()
        XCTAssertTrue(app.buttons["live-end-break"].waitForExistence(timeout: 10), "A break can be started from the live shift")
        sleep(2)
        snap("46-live-shift-on-break")

        app.buttons["control-on"].tap()
        XCTAssertTrue(app.buttons["control-off"].waitForExistence(timeout: 10), "The Control Centre switch clocks out")
        XCTAssertFalse(app.buttons["live-clock-out"].exists, "After clocking out the live shift goes")
        snap("47-control-centre-off")
    }
}
