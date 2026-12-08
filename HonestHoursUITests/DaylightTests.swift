import XCTest

/// The daylight look: chosen in Settings, and every main screen drawn in it.
final class DaylightTests: AppTestCase {
    /// Starts the app already set to its daylight look.
    private let daylight = ["-appearance", "light"]

    @MainActor
    func testChoosingTheDaylightLook() {
        continueAfterFailure = false
        let app = launch(["-demoSeed", "nights", "-demoNow", "2026-12-08T21:40:00Z"])
        XCTAssertTrue(app.buttons["clockInButton"].waitForExistence(timeout: 30))
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(appears(app, "settingsTitle"))
        XCTAssertTrue(reads(app, "setting-appearance", "Dark"), "The app starts in its night look")

        app.descendants(matching: .any).matching(identifier: "setting-appearance").firstMatch.tap()
        let light = app.buttons["Light"]
        XCTAssertTrue(light.waitForExistence(timeout: 10), "The list of looks should open")
        light.tap()
        XCTAssertTrue(reads(app, "setting-appearance", "Light"))
        snap("27-daylight-settings")

        app.tabBars.buttons["Clock"].tap()
        XCTAssertTrue(app.buttons["clockInButton"].waitForExistence(timeout: 10))
        snap("28-daylight-off-shift")

        // A sheet opened afterwards is in daylight too.
        app.buttons["addShiftButton"].tap()
        XCTAssertTrue(shows(app, "editorTitle", containing: "NEW SHIFT"))
        snap("29-daylight-new-shift")
    }

    @MainActor
    func testDaylightScreens() {
        continueAfterFailure = true

        var app = launch(["-demoSeed", "onShift", "-demoNow", "2026-12-11T12:10:07Z"] + daylight)
        XCTAssertTrue(app.buttons["clockOutButton"].waitForExistence(timeout: 30))
        XCTAssertTrue(status(app, beginsWith: "ON SHIFT SINCE 07:58"))
        snap("30-daylight-on-shift")

        app = launch(["-demoSeed", "onBreak", "-demoNow", "2026-12-11T12:10:07Z"] + daylight)
        XCTAssertTrue(app.buttons["clockOutButton"].waitForExistence(timeout: 30))
        snap("31-daylight-on-break")

        app = launch(["-demoSeed", "timesheet", "-demoNow", "2026-12-13T21:40:00Z"] + daylight)
        XCTAssertTrue(app.buttons["clockInButton"].waitForExistence(timeout: 30))
        app.tabBars.buttons["Timesheet"].tap()
        XCTAssertTrue(shows(app, "timesheetPay", containing: "£613.26"))
        snap("32-daylight-timesheet")

        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(appears(app, "settingsTitle"))
        app.buttons["jobRow"].firstMatch.tap()
        XCTAssertTrue(appears(app, "jobSettingsTitle"))
        snap("33-daylight-job-settings")
    }
}
