import XCTest

/// The Settings tab: changing a job's pay rules, adding a job and archiving it.
final class SettingsFlowTests: AppTestCase {
    /// A night worker on Tue 8 Dec 2026, with Monday's 9-hour day shift already saved.
    private let tuesdayEvening = ["-demoSeed", "nights", "-demoNow", "2026-12-08T21:40:00Z"]

    @MainActor
    private func openSettings(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["clockInButton"].waitForExistence(timeout: 30))
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(appears(app, "settingsTitle"), "The Settings tab should open")
    }

    @MainActor
    private func control(_ app: XCUIApplication, _ setting: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "setting-" + setting).firstMatch
    }

    @MainActor
    func testChangingAJobsPayRules() {
        continueAfterFailure = false
        let app = launch(tuesdayEvening)
        openSettings(app)
        XCTAssertTrue(reads(app, "jobRow", "£12.71 an hour, paid every 2 weeks"))
        snap("16-settings")

        app.buttons["jobRow"].firstMatch.tap()
        XCTAssertTrue(shows(app, "jobSettingsTitle", containing: "WAREHOUSE"))
        XCTAssertTrue(reads(app, "setting-rate", "£12.71"))
        XCTAssertTrue(reads(app, "setting-paid", "Every 2 weeks"))
        XCTAssertTrue(reads(app, "setting-periodStart", "Mon 30 Nov"))
        XCTAssertTrue(reads(app, "setting-weeklyAfter", "40:00 a week"))
        XCTAssertTrue(reads(app, "setting-overtimeRate", "×1.5 = £19.07"))
        snap("17-job-settings")

        // Type a new hourly rate. Everything that depends on it follows.
        control(app, "rate").tap()
        answer(app, with: "13.50")
        XCTAssertTrue(reads(app, "setting-rate", "£13.50"))
        XCTAssertTrue(reads(app, "setting-overtimeRate", "×1.5 = £20.25"))

        // A rate that is not a number is refused, in plain words.
        control(app, "rate").tap()
        answer(app, with: "lots")
        let refusal = app.alerts["That didn’t work"]
        XCTAssertTrue(refusal.waitForExistence(timeout: 10), "A bad rate should be explained")
        refusal.buttons["OK"].tap()
        XCTAssertTrue(reads(app, "setting-rate", "£13.50"), "A bad entry changes nothing")

        // Overtime after 37:30 a week.
        control(app, "weeklyAfter").tap()
        answer(app, with: "37:30")
        XCTAssertTrue(reads(app, "setting-weeklyAfter", "37:30 a week"))

        // Pick from a list: turn overtime off, and its rows go.
        control(app, "overtime").tap()
        let off = app.buttons["Off"]
        XCTAssertTrue(off.waitForExistence(timeout: 10), "The overtime list should open")
        off.tap()
        XCTAssertTrue(reads(app, "setting-overtime", "Off"))
        XCTAssertFalse(control(app, "weeklyAfter").exists, "No overtime, so nothing to set for it")
        snap("18-job-settings-changed")

        // The Timesheet uses the new rate: Monday's 9 hours at £13.50.
        app.navigationBars.buttons["Settings"].tap()
        XCTAssertTrue(reads(app, "jobRow", "£13.50 an hour"))
        app.tabBars.buttons["Timesheet"].tap()
        XCTAssertTrue(shows(app, "timesheetPay", containing: "£121.50"))
    }

    /// A job can be paid in dollars, euros and more. Changing it swaps the sign everywhere.
    @MainActor
    func testChangingTheCurrency() {
        continueAfterFailure = false
        let app = launch(tuesdayEvening)
        openSettings(app)
        app.buttons["jobRow"].firstMatch.tap()
        XCTAssertTrue(reads(app, "setting-currency", "Pounds (£)"))

        control(app, "currency").tap()
        let dollars = app.buttons["US dollars ($)"]
        XCTAssertTrue(dollars.waitForExistence(timeout: 10), "The list of currencies should open")
        snap("35-currency-list")
        dollars.tap()
        XCTAssertTrue(reads(app, "setting-currency", "US dollars ($)"))
        XCTAssertTrue(reads(app, "setting-rate", "$12.71"), "The rate keeps its number and takes the new sign")
        snap("36-job-in-dollars")

        app.tabBars.buttons["Timesheet"].tap()
        XCTAssertTrue(shows(app, "timesheetPay", containing: "$114.39"))
    }

    @MainActor
    func testShowingHoursAsDecimals() {
        continueAfterFailure = false
        let app = launch(tuesdayEvening)
        openSettings(app)
        control(app, "hoursStyle").tap()
        let decimal = app.buttons["Decimal hours (7.50)"]
        XCTAssertTrue(decimal.waitForExistence(timeout: 10), "The list of ways to show hours should open")
        decimal.tap()
        XCTAssertTrue(reads(app, "setting-hoursStyle", "Decimal hours"))

        // Monday's 9 hours now read 9.00, and the pay is unchanged.
        app.tabBars.buttons["Timesheet"].tap()
        XCTAssertTrue(shows(app, "timesheetHours", containing: "9.00"))
        XCTAssertTrue(shows(app, "timesheetPay", containing: "£114.39"))
    }

    @MainActor
    func testUsualHoursFillInANewShift() {
        continueAfterFailure = false
        let app = launch(tuesdayEvening)
        openSettings(app)
        app.buttons["jobRow"].firstMatch.tap()
        XCTAssertTrue(reads(app, "setting-usualHours", "22:00 to 06:00"))

        control(app, "usualHours").tap()
        let later = app.buttons["usualStartLater"]
        XCTAssertTrue(later.waitForExistence(timeout: 10), "The usual hours should open")
        later.tap()
        later.tap()
        XCTAssertTrue(shows(app, "usualEndsLine", containing: "Ends the next day"))
        snap("19-usual-hours")
        app.buttons["saveUsualHours"].tap()
        XCTAssertTrue(reads(app, "setting-usualHours", "22:30 to 06:00"))

        // A new shift now starts out at 22:30.
        app.tabBars.buttons["Clock"].tap()
        app.buttons["addShiftButton"].tap()
        XCTAssertTrue(shows(app, "resultHours", containing: "7:30 worked"), "22:30 to 06:00 is seven and a half hours")
    }

    @MainActor
    func testAddingAndArchivingAJob() {
        continueAfterFailure = false
        let app = launch(tuesdayEvening)
        openSettings(app)

        app.buttons["addJobButton"].tap()
        XCTAssertTrue(shows(app, "jobSettingsTitle", containing: "NEW JOB"), "A new job opens straight away")
        XCTAssertTrue(reads(app, "setting-rate", "Not set"))
        control(app, "name").tap()
        answer(app, with: "Bar")
        XCTAssertTrue(shows(app, "jobSettingsTitle", containing: "BAR"))

        let archive = app.buttons["archiveJobButton"]
        XCTAssertTrue(archive.waitForExistence(timeout: 10), "With two jobs, one can be archived")
        if !archive.isHittable { app.swipeUp() }
        archive.tap()
        let confirm = app.buttons["Archive job"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()

        // Back on the list: one open job, and the archived one can be brought back.
        XCTAssertTrue(appears(app, "settingsTitle"))
        XCTAssertEqual(app.buttons.matching(identifier: "jobRow").count, 1)
        let restore = app.buttons["restoreJobButton"]
        XCTAssertTrue(restore.waitForExistence(timeout: 10), "Archived jobs are listed with a way back")
        snap("20-archived-job")
        restore.tap()
        XCTAssertTrue(reads(app, "jobRow", "Bar"))
        XCTAssertEqual(app.buttons.matching(identifier: "jobRow").count, 2)
    }

    /// A job's colour dot can be changed, and the choice is kept.
    @MainActor
    func testChoosingAJobColour() {
        let app = launch(tuesdayEvening)
        openSettings(app)
        app.buttons["jobRow"].firstMatch.tap()
        XCTAssertTrue(shows(app, "jobSettingsTitle", containing: "WAREHOUSE"))
        let yellow = app.buttons["colour-yellow"]
        let blue = app.buttons["colour-blue"]
        XCTAssertTrue(yellow.waitForExistence(timeout: 10))
        XCTAssertTrue(yellow.isSelected, "The example job starts out yellow")
        blue.tap()
        XCTAssertTrue(blue.isSelected)
        XCTAssertFalse(yellow.isSelected)
        snap("25-job-colour")
    }

    /// The Backup screen says what is on the phone and offers to save it or put a file back.
    @MainActor
    func testBackupScreen() {
        let app = launch(tuesdayEvening)
        openSettings(app)
        control(app, "backup").tap()
        XCTAssertTrue(appears(app, "backupTitle"))
        XCTAssertTrue(appears(app, "backupContents"))
        let contents = app.descendants(matching: .any).matching(identifier: "backupContents").firstMatch
        XCTAssertTrue(contents.label.hasPrefix("1 job and "), "Got: \(contents.label)")
        XCTAssertTrue(appears(app, "saveBackupButton"))
        XCTAssertTrue(appears(app, "restoreBackupButton"))
        snap("24-backup")
    }

    @MainActor
    func testTurningOnReminders() {
        continueAfterFailure = false
        let app = launch(tuesdayEvening)
        openSettings(app)
        XCTAssertTrue(reads(app, "setting-reminders", "Off"), "Reminders start switched off")

        control(app, "reminders").tap()
        XCTAssertTrue(appears(app, "remindersTitle"))
        let stillClockedIn = app.descendants(matching: .any).matching(identifier: "reminder-stillClockedIn").firstMatch
        let logHours = app.descendants(matching: .any).matching(identifier: "reminder-logHours").firstMatch
        XCTAssertTrue(reads(app, "reminder-stillClockedIn", "Off"))
        XCTAssertFalse(appears(app, "reminder-hours", timeout: 1), "The choices stay hidden until it is on")

        // "Still clocked in?" comes on at 12 hours, and the wait can be changed.
        stillClockedIn.tap()
        XCTAssertTrue(reads(app, "reminder-stillClockedIn", "After 12 hours"))
        app.descendants(matching: .any).matching(identifier: "reminder-hours").firstMatch.tap()
        let ten = app.buttons["After 10 hours"]
        XCTAssertTrue(ten.waitForExistence(timeout: 10), "The list of waits should open")
        ten.tap()
        XCTAssertTrue(reads(app, "reminder-stillClockedIn", "After 10 hours"))

        // "Log your hours" comes on for Fridays at 18:00. Add Mondays.
        logHours.tap()
        XCTAssertTrue(reads(app, "reminder-logHours", "Fridays at 18:00"))
        app.descendants(matching: .any).matching(identifier: "reminderDay-2").firstMatch.tap()
        XCTAssertTrue(reads(app, "reminder-logHours", "Mon and Fri at 18:00"))
        snap("21-reminders")

        // With no day picked there is nothing to remind, and the screen says so.
        app.descendants(matching: .any).matching(identifier: "reminderDay-2").firstMatch.tap()
        app.descendants(matching: .any).matching(identifier: "reminderDay-6").firstMatch.tap()
        XCTAssertTrue(appears(app, "reminderHint"), "It should ask for at least one day")
        app.descendants(matching: .any).matching(identifier: "reminderDay-6").firstMatch.tap()
        XCTAssertTrue(reads(app, "reminder-logHours", "Fridays at 18:00"))

        // Back on Settings, the row counts what is on.
        app.navigationBars.buttons["Settings"].tap()
        XCTAssertTrue(reads(app, "setting-reminders", "2 on"))
    }
}
