import XCTest

/// The Timesheet and the shift form: typing in a night shift, copying, deleting with undo, editing.
final class TimesheetFlowTests: AppTestCase {
    /// A night worker on Tue 8 Dec 2026, with Monday's day shift already saved.
    private let tuesdayEvening = ["-demoSeed", "nights", "-demoNow", "2026-12-08T21:40:00Z"]

    @MainActor
    private func openTimesheet(_ app: XCUIApplication) {
        app.tabBars.buttons["Timesheet"].tap()
        XCTAssertTrue(appears(app, "timesheetTitle"), "The Timesheet should open")
    }

    @MainActor
    private func row(_ app: XCUIApplication, _ day: String) -> XCUIElement {
        let match = NSPredicate(format: "identifier == 'shiftRow' AND label CONTAINS %@", day)
        return app.buttons.matching(match).firstMatch
    }

    @MainActor
    private func shiftRowCount(_ app: XCUIApplication) -> Int {
        app.buttons.matching(identifier: "shiftRow").count
    }

    @MainActor
    func testAddingAnOvernightShift() {
        continueAfterFailure = false
        let app = launch(tuesdayEvening)

        let add = app.buttons["addShiftButton"]
        XCTAssertTrue(add.waitForExistence(timeout: 30), "The Clock screen should offer to add a shift by hand")
        add.tap()

        // The form opens with the job's usual night shift already filled in.
        XCTAssertTrue(shows(app, "editorTitle", containing: "NEW SHIFT"))
        XCTAssertTrue(shows(app, "endsLine", containing: "Ends Wed 9 Dec (+1 day)"), "An end before the start means the next day")
        XCTAssertTrue(shows(app, "resultPay", containing: "£95.33"), "7:30 paid at £12.71")
        XCTAssertTrue(shows(app, "resultHours", containing: "8:00 worked"))
        snap("7-design-new-shift")

        // The result follows the buttons straight away.
        app.buttons["endLater"].tap()
        XCTAssertTrue(shows(app, "resultPay", containing: "£98.50"), "7:45 paid at £12.71")
        app.buttons["endEarlier"].tap()
        XCTAssertTrue(shows(app, "resultPay", containing: "£95.33"))

        app.buttons["saveShiftButton"].tap()
        XCTAssertTrue(shows(app, "lastShiftLine", containing: "7:30 paid, £95.33"), "The Clock screen should show the saved shift")

        openTimesheet(app)
        XCTAssertTrue(row(app, "22:00 to 06:00 (+1 day)").waitForExistence(timeout: 10), "The night shift is listed under the day it started")
        XCTAssertTrue(row(app, "Tue 8 Dec").label.contains("22:00 to 06:00 (+1 day)"))
        XCTAssertEqual(shiftRowCount(app), 2, "Saving once makes exactly one shift")
        XCTAssertTrue(shows(app, "timesheetHours", containing: "16:30"))
        XCTAssertTrue(shows(app, "timesheetPay", containing: "£209.72"))
        snap("8-timesheet-after-adding")
    }

    @MainActor
    func testCopyingDeletingUndoingAndEditing() {
        continueAfterFailure = false
        let app = launch(tuesdayEvening)
        XCTAssertTrue(app.buttons["clockInButton"].waitForExistence(timeout: 30))
        openTimesheet(app)
        XCTAssertTrue(shows(app, "timesheetHours", containing: "9:00"))
        XCTAssertEqual(shiftRowCount(app), 1)

        // Copy Monday's shift to the next four days.
        let monday = row(app, "Mon 7 Dec")
        XCTAssertTrue(monday.waitForExistence(timeout: 10))
        monday.swipeLeft()
        let duplicate = app.buttons["Duplicate"]
        XCTAssertTrue(duplicate.waitForExistence(timeout: 10), "Swiping a shift should offer Duplicate")
        duplicate.tap()
        let nextFour = app.buttons["copy-nextFour"]
        XCTAssertTrue(nextFour.waitForExistence(timeout: 10))
        nextFour.tap()
        snap("9-copy-a-shift")
        let confirm = app.buttons["copyConfirmButton"]
        XCTAssertEqual(confirm.label, "COPY TO 4 DAYS")
        confirm.tap()

        XCTAssertTrue(shows(app, "timesheetHours", containing: "45:00"), "Five 9-hour days")
        XCTAssertEqual(shiftRowCount(app), 5, "Copying to 4 days makes exactly 4 more shifts")
        // 40 h at £12.71 plus 5 h of overtime at 1.5 times.
        XCTAssertTrue(shows(app, "timesheetPay", containing: "£603.73"))
        XCTAssertTrue(shows(app, "undoMessage", containing: "Copied to 4 days"))
        snap("10-after-copying")

        // Delete Friday, then take it back.
        let friday = row(app, "Fri 11 Dec")
        friday.swipeLeft()
        let delete = app.buttons["Delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 10))
        delete.tap()
        XCTAssertTrue(shows(app, "timesheetHours", containing: "36:00"))
        XCTAssertTrue(shows(app, "undoMessage", containing: "Shift deleted"))
        app.buttons["undoButton"].tap()
        XCTAssertTrue(shows(app, "timesheetHours", containing: "45:00"), "Undo should bring the shift back")
        XCTAssertEqual(shiftRowCount(app), 5)

        // Change Monday's break from 30 to 45 minutes.
        row(app, "Mon 7 Dec").tap()
        XCTAssertTrue(shows(app, "editorTitle", containing: "EDIT SHIFT"))
        app.buttons["break-45"].tap()
        XCTAssertTrue(shows(app, "resultHours", containing: "8:45 paid"))
        app.buttons["saveShiftButton"].tap()
        XCTAssertTrue(shows(app, "timesheetHours", containing: "44:45"))
        XCTAssertEqual(shiftRowCount(app), 5, "Editing must not make a second copy")
    }

    /// The export button offers a PDF and a spreadsheet file.
    @MainActor
    func testExportOffersPDFAndSpreadsheet() {
        let app = launch(["-demoSeed", "timesheet", "-demoNow", "2026-12-13T21:40:00Z"])
        XCTAssertTrue(app.buttons["clockInButton"].waitForExistence(timeout: 30))
        openTimesheet(app)
        let export = app.descendants(matching: .any).matching(identifier: "exportButton").firstMatch
        XCTAssertTrue(export.waitForExistence(timeout: 10))
        export.tap()
        XCTAssertTrue(app.buttons["PDF"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Spreadsheet (CSV)"].exists)
        snap("22-export-choices")
    }

    /// The PDF itself, for checking the printout by eye.
    @MainActor
    func testThePDFPrintout() {
        let app = launch(["-demoSeed", "timesheet", "-demoNow", "2026-12-13T21:40:00Z", "-previewPDF", "YES"])
        XCTAssertTrue(app.buttons["clockInButton"].waitForExistence(timeout: 30))
        openTimesheet(app)
        let preview = app.descendants(matching: .any).matching(identifier: "pdfPreview").firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 15))
        snap("23-pdf-printout")
    }

    /// The week from the Timesheet design, for comparing the real app against it.
    @MainActor
    func testDesignTimesheet() {
        continueAfterFailure = true
        let app = launch(["-demoSeed", "timesheet", "-demoNow", "2026-12-13T21:40:00Z"])
        XCTAssertTrue(app.buttons["clockInButton"].waitForExistence(timeout: 30))
        openTimesheet(app)

        XCTAssertTrue(shows(app, "timesheetTitle", containing: "Week of Mon 7 Dec"))
        XCTAssertTrue(shows(app, "timesheetHours", containing: "45:30"))
        XCTAssertTrue(shows(app, "timesheetPay", containing: "£613.26"))
        XCTAssertTrue(shows(app, "timesheetLine", containing: "Overtime 5:30"))
        XCTAssertTrue(app.buttons["dayOffRow"].firstMatch.label.contains("Wed 9 Dec"))
        // Six shifts in the week. A small phone shows the last ones only after scrolling.
        let days = ["Mon 7 Dec", "Tue 8 Dec", "Thu 10 Dec", "Fri 11 Dec", "Sat 12 Dec", "Sun 13 Dec"]
        var scrolled = false
        for day in days where !row(app, day).exists {
            app.swipeUp()
            scrolled = true
            XCTAssertTrue(row(app, day).waitForExistence(timeout: 5), "\(day) should be on the Timesheet")
        }
        if scrolled {
            snap("11b-design-timesheet-scrolled")
            app.swipeDown()
        } else {
            XCTAssertEqual(shiftRowCount(app), 6)
        }
        let export = app.descendants(matching: .any).matching(identifier: "exportButton").firstMatch
        XCTAssertTrue(export.waitForExistence(timeout: 10), "A week with shifts can be exported")
        XCTAssertTrue(export.isEnabled)
        snap("11-design-timesheet")

        app.buttons["mode-payPeriod"].tap()
        XCTAssertTrue(shows(app, "timesheetTitle", containing: "30 Nov to 13 Dec"))
        XCTAssertTrue(shows(app, "timesheetPay", containing: "£1,121.66"))
        snap("12-pay-period")

        app.buttons["previousRange"].tap()
        XCTAssertTrue(shows(app, "timesheetTitle", containing: "16 Nov to 29 Nov"))
        XCTAssertTrue(shows(app, "timesheetHours", containing: "0:00"))

        app.buttons["mode-custom"].tap()
        XCTAssertTrue(shows(app, "timesheetTitle", containing: "1 Dec to 31 Dec"))
        snap("13-custom-dates")

        app.buttons["mode-week"].tap()
        XCTAssertTrue(shows(app, "timesheetTitle", containing: "Week of Mon 7 Dec"))

        // The two date buttons of a custom range open Apple's calendar.
        app.buttons["mode-custom"].tap()
        let from = app.buttons["customFrom"]
        XCTAssertTrue(from.waitForExistence(timeout: 10))
        from.tap()
        XCTAssertTrue(appears(app, "calendar"), "Tapping From should open the calendar")
    }

    /// Two jobs in one week: all jobs added together, overtime worked out per job, and one job on its own.
    @MainActor
    func testAllJobsAddedTogether() {
        continueAfterFailure = false
        let app = launch(["-demoSeed", "twoJobs", "-demoNow", "2026-12-13T21:40:00Z"])
        XCTAssertTrue(app.buttons["clockInButton"].waitForExistence(timeout: 30))
        openTimesheet(app)

        XCTAssertTrue(app.buttons["job-all"].waitForExistence(timeout: 10), "With two jobs there is a choice of job")
        XCTAssertTrue(app.buttons["job-all"].isSelected, "All jobs is shown first")
        XCTAssertTrue(shows(app, "timesheetHours", containing: "55:30"))
        XCTAssertTrue(shows(app, "timesheetPay", containing: "£727.66"), "£613.26 + £114.40")
        XCTAssertTrue(shows(app, "timesheetLine", containing: "Warehouse 45:30"))
        XCTAssertTrue(shows(app, "timesheetLine", containing: "Bar 10:00"))
        snap("38-all-jobs")

        // One job on its own: back to the warehouse week.
        app.buttons["job-Bar"].tap()
        XCTAssertTrue(shows(app, "timesheetPay", containing: "£114.40"))
        XCTAssertTrue(shows(app, "timesheetHours", containing: "10:00"))
        snap("39-one-job")

        // Adding a shift from All jobs asks which job it is for.
        app.buttons["job-all"].tap()
        XCTAssertTrue(shows(app, "timesheetPay", containing: "£727.66"))
        app.buttons["timesheetAddButton"].tap()
        // The job button above the list is also called Bar, so look only at the question's buttons.
        let answer = NSPredicate(format: "label == 'Bar' AND identifier != 'job-Bar'")
        let bar = app.buttons.matching(answer).firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 10), "The app should ask which job the shift is for")
        snap("40-which-job")
        bar.tap()
        XCTAssertTrue(shows(app, "editorTitle", containing: "NEW SHIFT"))
    }

    /// Tapping the date in the shift form opens Apple's calendar, and the day picked there is used.
    @MainActor
    func testPickingADateOnTheCalendar() {
        continueAfterFailure = true
        let app = launch(tuesdayEvening)
        let add = app.buttons["addShiftButton"]
        XCTAssertTrue(add.waitForExistence(timeout: 30))
        add.tap()
        XCTAssertTrue(shows(app, "endsLine", containing: "Ends Wed 9 Dec (+1 day)"))

        let date = app.buttons["datePicker"]
        XCTAssertTrue(date.waitForExistence(timeout: 10))
        date.tap()
        XCTAssertTrue(appears(app, "calendar"), "Tapping the date should open the calendar")
        snap("14-picking-a-date")

        // Pick Thursday 10 December. The calendar closes and the form follows.
        let thursday = app.buttons.matching(NSPredicate(
            format: "label MATCHES %@ OR label MATCHES %@ OR label == '10'",
            "(.*[^0-9])?10 December.*", ".*December 10([^0-9].*)?"
        )).firstMatch
        guard thursday.waitForExistence(timeout: 5) else {
            XCTFail("The calendar's days were not found by name")
            return
        }
        thursday.tap()
        XCTAssertTrue(shows(app, "endsLine", containing: "Ends Fri 11 Dec (+1 day)"), "The form should move to the day picked")
        snap("15-after-picking-a-date")
    }
}
