import Foundation
import Testing
import PayEngine
@testable import ScreenModels

@Suite struct TimesheetPrintoutTests {
    private func input(_ week: DesignWeek = DesignWeek(), shifts: [ShiftInput]? = nil, locale: Locale = Fix.uk) -> TimesheetExportInput {
        TimesheetExportInput(
            jobs: [week.record],
            shifts: shifts ?? (week.lastWeek + week.thisWeek),
            range: week.week,
            now: Fix.at(week.mon.adding(days: 6), "21:40"),
            locale: locale
        )
    }

    @Test func theDesignWeekReadsRightOnPaper() {
        let week = DesignWeek()
        var shifts = week.thisWeek
        shifts[1].note = "Covered for Sam"
        let page = TimesheetPrintout(input(week, shifts: week.lastWeek + shifts))

        #expect(page.title == "Timesheet")
        #expect(page.jobLine == "Warehouse")
        #expect(page.datesLine == "Mon 7 Dec 2026 to Sun 13 Dec 2026")
        #expect(page.hoursText == "45:30")
        #expect(page.payText == "£613.26")
        #expect(page.columns.map(\.title) == ["Date", "Start", "End", "Unpaid break", "Paid hours", "Overtime", "Pay"])
        #expect(page.rows.count == 6)
        #expect(page.rows[0].cells == ["Mon 7 Dec", "08:00", "17:30", "30 min", "9:00", "", "£114.39"])
        #expect(page.rows[1].cells == ["Tue 8 Dec", "22:00", "06:00 +1 day", "", "8:00", "", "£101.68"])
        #expect(page.rows[1].note == "Covered for Sam")
        #expect(page.rows[4].cells == ["Sat 12 Dec", "20:00", "06:30 +1 day", "30 min", "10:00", "3:00", "£146.17"])
        #expect(page.totals == [["Total", "", "", "120 min", "45:30", "5:30", "£613.26"]])
        #expect(page.footnotes.last == TimesheetExport.disclaimer)
        #expect(page.fileName == "Timesheet_Warehouse_2026-12-07_to_2026-12-13")
    }

    @Test func everyRowHasOneCellPerColumn() {
        let page = TimesheetPrintout(input())
        #expect(page.rows.allSatisfy { $0.cells.count == page.columns.count })
        #expect(page.totals.allSatisfy { $0.count == page.columns.count })
    }

    @Test func itSaysTheSameAsTheSpreadsheetFile() {
        let made = input()
        let table = TimesheetExport(made)
        let page = TimesheetPrintout(made)
        #expect(page.hoursText == table.hoursText)
        #expect(page.payText == table.payText)
        #expect(page.rows.map { $0.cells.last } == table.rows.map { $0[14] })
        #expect(page.rows.map { $0.cells[4] } == table.rows.map { $0[7] })
    }

    @Test func aJobWithNoRateLeavesThePayColumnOut() {
        var week = DesignWeek()
        week.rules.hourlyRate = 0
        let page = TimesheetPrintout(input(week))
        #expect(page.payText == nil)
        #expect(!page.columns.map(\.title).contains("Pay"))
        #expect(page.rows.allSatisfy { $0.cells.count == page.columns.count })
    }

    @Test func twoJobsGetAJobColumnAndSubtotals() {
        let week = DesignWeek()
        let bar = JobRules(name: "Bar", hourlyRate: Fix.D("11.00"), otRule: .none)
        let barRecord = JobRecord(
            rules: bar, defaultBreakMinutes: 0, defaultStartMinute: nil, defaultEndMinute: nil,
            payPeriodKind: .weekly, payPeriodAnchor: week.mon
        )
        let page = TimesheetPrintout(TimesheetExportInput(
            jobs: [week.record, barRecord],
            shifts: week.thisWeek + [Fix.shift(bar, week.mon.adding(days: 2), "18:00", "23:00")],
            range: week.week,
            now: Fix.at(week.mon.adding(days: 6), "21:40"),
            locale: Fix.uk
        ))
        #expect(page.jobLine == "Warehouse and Bar")
        #expect(page.columns.map(\.title).contains("Job"))
        #expect(page.rows.count == 7)
        #expect(page.rows[2].cells[0] == "Wed 9 Dec")
        #expect(page.rows[2].cells[1] == "Bar")
        #expect(page.totals.count == 3)
        #expect(page.totals[0][0] == "Subtotal")
        #expect(page.totals[0][1] == "Warehouse")
        #expect(page.totals[2][0] == "Total")
        #expect(page.totals.allSatisfy { $0.count == page.columns.count })
    }

    @Test func americanPhonesGetLetterPaperAndEveryoneElseA4() {
        #expect(TimesheetPrintout.Paper(locale: Fix.us) == .letter)
        #expect(TimesheetPrintout.Paper(locale: Fix.uk) == .a4)
        #expect(TimesheetPrintout.Paper(locale: Locale(identifier: "en_CA")) == .letter)
        #expect(TimesheetPrintout.Paper(locale: Locale(identifier: "en_AU")) == .a4)
        #expect(TimesheetPrintout(input(locale: Fix.us)).paper == .letter)
    }
}
