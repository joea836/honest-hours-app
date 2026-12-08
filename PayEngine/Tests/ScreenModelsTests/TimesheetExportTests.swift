import Foundation
import Testing
import PayEngine
@testable import ScreenModels

@Suite struct TimesheetExportTests {
    private func export(
        _ week: DesignWeek = DesignWeek(),
        range: DateRange? = nil,
        shifts: [ShiftInput]? = nil,
        sessions: [ClockSession] = [],
        now: Date? = nil,
        locale: Locale = Fix.uk
    ) -> TimesheetExport {
        TimesheetExport(TimesheetExportInput(
            jobs: [week.record],
            shifts: shifts ?? (week.lastWeek + week.thisWeek),
            sessions: sessions,
            range: range ?? week.week,
            now: now ?? Fix.at(week.mon.adding(days: 6), "21:40"),
            locale: locale
        ))
    }

    private func golden(_ name: String) throws -> Data {
        let file = try #require(Bundle.module.url(forResource: name, withExtension: "csv", subdirectory: "Golden"))
        return try Data(contentsOf: file)
    }

    // MARK: - The file, byte for byte

    @Test func theDesignWeekMatchesTheExpectedFileByteForByte() throws {
        let week = DesignWeek()
        var shifts = week.thisWeek
        shifts[1].note = "Covered for Sam, agreed with \"Big Dave\""
        shifts[5].note = "=2+2"
        let made = export(week, shifts: week.lastWeek + shifts).csvData
        // To replace the expected file on purpose: run the tests once with WRITE_GOLDEN=1, then read the file by eye.
        if ProcessInfo.processInfo.environment["WRITE_GOLDEN"] == "1" {
            let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Golden")
            try made.write(to: folder.appendingPathComponent("design-week.csv"))
        }
        let expected = try golden("design-week")
        #expect(made == expected, "The CSV changed. If that is intended, replace Golden/design-week.csv and check it by eye.")
    }

    @Test func theFileStartsWithTheMarkExcelNeedsForThePoundSign() {
        let data = export().csvData
        #expect(Array(data.prefix(3)) == [0xEF, 0xBB, 0xBF])
        #expect(String(decoding: data.dropFirst(3), as: UTF8.self).contains("£12.71"))
    }

    @Test func everyRowHasOneCellPerColumn() {
        let made = export()
        #expect(TimesheetExport.columns.count == 16)
        #expect(made.rows.count == 6)
        #expect(made.rows.allSatisfy { $0.count == 16 })
        #expect(made.totals.allSatisfy { $0.count == 16 })
    }

    // MARK: - It adds up, and matches the screen

    @Test func totalsMatchTheTimesheetScreen() {
        let week = DesignWeek()
        let fortnight = DateRange(from: week.mon.adding(days: -7), through: week.mon.adding(days: 6))
        let odd = DateRange(from: week.mon.adding(days: -3), through: week.mon.adding(days: 4))
        for (mode, range) in [(TimesheetMode.week, week.week), (.payPeriod, fortnight), (.custom, odd)] {
            let screen = week.timesheet(mode: mode, range: range)
            let made = export(week, range: range)
            #expect(made.hoursText == screen.hoursText)
            #expect(made.payText == screen.payText)
            #expect(made.totals.last?[7] == screen.hoursText)
            #expect(made.totals.last?[14] == screen.payText)
        }
    }

    @Test func theDesignWeekTotalsAreTheKnownFigures() {
        let made = export()
        #expect(made.hoursText == "45:30")
        #expect(made.payText == "£613.26")
        let total = made.totals[0]
        #expect(made.totals.count == 1)
        #expect(total[0] == "TOTAL")
        #expect(total[2] == "Warehouse")
        #expect(total[6] == "120")
        #expect(total[8] == "45.50")
        #expect(total[9] == "40:00")
        #expect(total[10] == "5:30")
        #expect(total[11] == "0:00")
    }

    @Test func theShiftRowsAddUpToTheTotal() {
        let made = export()
        func minutes(_ text: String) -> Int {
            let parts = text.split(separator: ":").compactMap { Int($0) }
            return parts.count == 2 ? parts[0] * 60 + parts[1] : 0
        }
        for column in [7, 9, 10] {
            let sum = made.rows.reduce(0) { $0 + minutes($1[column]) }
            #expect(sum == minutes(made.totals[0][column]), "column \(TimesheetExport.columns[column])")
        }
        let breaks = made.rows.reduce(0) { $0 + (Int($1[6]) ?? 0) }
        #expect(breaks == 120)
    }

    @Test func randomWeeksMatchTheScreenToThePenny() {
        var generator = SeededGenerator(seed: 20261208)
        for _ in 0..<300 {
            var week = DesignWeek()
            let pence = Int.random(in: 800...4000, using: &generator)
            week.rules = JobRules(
                name: "Warehouse",
                hourlyRate: Decimal(pence) / 100,
                otRule: [.none, .weekly, .daily, .dailyAndWeekly].randomElement(using: &generator)!
            )
            var shifts: [ShiftInput] = []
            for day in -7..<7 where Bool.random(using: &generator) {
                let start = Int.random(in: 0..<(20 * 4), using: &generator) * 15
                let length = Int.random(in: 8...(14 * 4), using: &generator) * 15
                let resolved = WallClock.shift(
                    on: week.mon.adding(days: day),
                    startMinute: start,
                    endMinute: (start + length) % 1440,
                    in: Fix.london
                )
                shifts.append(ShiftInput(
                    jobID: week.rules.id,
                    start: resolved.start,
                    end: resolved.end,
                    timeZoneID: Fix.london.identifier,
                    unpaidBreakMinutes: [0, 15, 30, 45].randomElement(using: &generator)!
                ))
            }
            let screen = week.timesheet(shifts: shifts)
            let made = export(week, shifts: shifts)
            #expect(made.hoursText == screen.hoursText)
            #expect(made.payText == screen.payText)
            #expect(made.totals.last?[14] == screen.payText)
            #expect(made.rows.count == screen.rows.filter { $0.kind == .shift }.count)
        }
    }

    // MARK: - Rows

    @Test func anOvernightShiftIsFiledUnderTheDayItStarted() {
        let made = export()
        let tuesday = made.rows[1]
        #expect(tuesday[0] == "2026-12-08")
        #expect(tuesday[1] == "Tue")
        #expect(tuesday[2] == "Warehouse")
        #expect(tuesday[3] == "22:00")
        #expect(tuesday[4] == "06:00")
        #expect(tuesday[5] == "Yes")
        #expect(tuesday[7] == "8:00")
        #expect(tuesday[8] == "8.00")
        #expect(tuesday[12] == "£12.71")
        #expect(tuesday[13] == "1")
        #expect(tuesday[14] == "£101.68")
    }

    @Test func overtimeShowsOnTheShiftsThatEarnedIt() {
        let made = export()
        let saturday = made.rows[4]
        #expect(saturday[9] == "7:00")
        #expect(saturday[10] == "3:00")
        #expect(saturday[11] == "")
        #expect(saturday[14] == "£146.17")
        // A day shift with no overtime leaves those cells empty.
        #expect(made.rows[0][10] == "")
    }

    @Test func aShiftWithItsOwnRateShowsThatRate() {
        let week = DesignWeek()
        let sunday = Fix.shift(week.rules, week.mon.adding(days: 6), "10:00", "14:00", rate: Fix.D("19.07"))
        let made = export(week, shifts: [sunday])
        #expect(made.rows[0][12] == "£19.07")
        #expect(made.rows[0][14] == "£76.28")
        #expect(made.payText == "£76.28")
    }

    @Test func aJobWithNoRateExportsHoursOnly() {
        var week = DesignWeek()
        week.rules = JobRules(name: "Volunteering", hourlyRate: 0, otRule: .none)
        let made = export(week, shifts: [Fix.shift(week.rules, week.mon, "09:00", "13:00")])
        #expect(made.rows[0][7] == "4:00")
        #expect(made.rows[0][12] == "")
        #expect(made.rows[0][14] == "")
        #expect(made.payText == nil)
        #expect(made.totals[0][14] == "")
    }

    @Test func aRunningShiftIsCountedUpToNowAndSaysSo() {
        let week = DesignWeek()
        let start = Fix.at(week.mon.adding(days: 6), "18:00")
        let session = ClockSession(shiftID: UUID(), jobID: week.rules.id, start: start, timeZoneID: Fix.london.identifier)
        let made = export(week, shifts: [], sessions: [session])
        #expect(made.rows.count == 1)
        #expect(made.rows[0][3] == "18:00")
        #expect(made.rows[0][4] == "now")
        #expect(made.rows[0][7] == "3:40")
        #expect(made.footnotes.contains("Includes a shift that was still running when this was made."))
        let screen = week.timesheet(shifts: [], session: session)
        #expect(made.hoursText == screen.hoursText)
        #expect(made.payText == screen.payText)
    }

    @Test func anEmptyRangeStillHasATotalRow() {
        let made = export(shifts: [])
        #expect(made.isEmpty)
        #expect(made.rows.isEmpty)
        #expect(made.totals.count == 1)
        #expect(made.totals[0][7] == "0:00")
        #expect(made.hoursText == "0:00")
        #expect(made.payText == "£0.00")
    }

    @Test func americanPhonesGetDollarsAndTwelveHourTimes() {
        var week = DesignWeek()
        week.rules = JobRules(name: "Diner", hourlyRate: Fix.D("15.00"), currencyCode: "USD", otRule: .weekly)
        let made = export(week, shifts: [Fix.shift(week.rules, week.mon, "14:00", "22:30", breakMinutes: 30)], locale: Fix.us)
        #expect(made.rows[0][0] == "2026-12-07")
        #expect(made.rows[0][1] == "Mon")
        #expect(made.rows[0][3] == TimeText.time(minuteOfDay: 14 * 60, locale: Fix.us))
        #expect(made.rows[0][3].contains("2:00"))
        #expect(made.rows[0][14] == "$120.00")
        #expect(made.payText == "$120.00")
    }

    // MARK: - More than one job

    @Test func everyPickedJobIsIncludedWithItsOwnSubtotal() {
        let week = DesignWeek()
        let bar = JobRules(name: "Bar", hourlyRate: Fix.D("11.00"), otRule: .none)
        let made = TimesheetExport(TimesheetExportInput(
            jobs: [week.record, JobRecord(rules: bar)],
            shifts: week.thisWeek + [Fix.shift(bar, week.mon.adding(days: 2), "18:00", "23:00", note: "Quiz night")],
            range: week.week,
            now: Fix.at(week.mon.adding(days: 6), "21:40"),
            locale: Fix.uk
        ))
        #expect(made.rows.count == 7)
        #expect(made.rows.map { $0[2] } == ["Warehouse", "Warehouse", "Bar", "Warehouse", "Warehouse", "Warehouse", "Warehouse"])
        #expect(made.rows[2][15] == "Quiz night")
        #expect(made.totals.map { $0[0] } == ["Subtotal", "Subtotal", "TOTAL"])
        #expect(made.totals.map { $0[2] } == ["Warehouse", "Bar", "All jobs"])
        #expect(made.totals.map { $0[14] } == ["£613.26", "£55.00", "£668.26"])
        #expect(made.totals.map { $0[7] } == ["45:30", "5:00", "50:30"])
        #expect(made.payText == "£668.26")
        #expect(made.fileName == "Timesheet_2-jobs_2026-12-07_to_2026-12-13")
    }

    @Test func jobsInDifferentCurrenciesAreNotAddedTogether() {
        let week = DesignWeek()
        let diner = JobRules(name: "Diner", hourlyRate: Fix.D("15.00"), currencyCode: "USD", otRule: .none)
        let made = TimesheetExport(TimesheetExportInput(
            jobs: [week.record, JobRecord(rules: diner)],
            shifts: week.thisWeek + [Fix.shift(diner, week.mon, "18:00", "22:00")],
            range: week.week,
            now: Fix.at(week.mon.adding(days: 6), "21:40"),
            locale: Fix.uk
        ))
        #expect(made.payText == nil)
        #expect(made.totals.last?[14] == "")
        #expect(made.totals.last?[7] == "49:30")
        #expect(made.footnotes.contains { $0.contains("different currencies") })
    }

    // MARK: - Safe text

    @Test func notesWithCommasQuotesAndLineBreaksStayInOneCell() {
        #expect(TimesheetExport.csvCell("Plain") == "Plain")
        #expect(TimesheetExport.csvCell("Late, cover") == "\"Late, cover\"")
        #expect(TimesheetExport.csvCell("Said \"stay\"") == "\"Said \"\"stay\"\"\"")
        #expect(TimesheetExport.csvCell("Line one\nLine two") == "\"Line one\nLine two\"")
        #expect(TimesheetExport.csvCell("£1,234.50") == "\"£1,234.50\"")
        #expect(TimesheetExport.csvCell("") == "")
    }

    @Test func aNoteThatLooksLikeAFormulaIsNeverRunAsOne() {
        #expect(TimesheetExport.csvCell("=SUM(A1:A9)") == "'=SUM(A1:A9)")
        #expect(TimesheetExport.csvCell("+447700900000") == "'+447700900000")
        #expect(TimesheetExport.csvCell("-covered for Sam") == "'-covered for Sam")
        #expect(TimesheetExport.csvCell("@boss") == "'@boss")
        #expect(TimesheetExport.csvCell("=1+1, then \"x\"") == "\"'=1+1, then \"\"x\"\"\"")
    }

    @Test func theFooterCarriesTheDisclaimer() {
        let made = export()
        #expect(made.footnotes.last == "Estimates of gross pay before tax. Overtime rules depend on your contract and local law.")
        #expect(made.csv.hasSuffix("Estimates of gross pay before tax. Overtime rules depend on your contract and local law.\r\n"))
    }

    @Test func fileNamesAreSafeOnEveryComputer() {
        #expect(export().fileName == "Timesheet_Warehouse_2026-12-07_to_2026-12-13")
        #expect(TimesheetExport.fileSafe("Bar & Grill / nights") == "Bar-Grill-nights")
        #expect(TimesheetExport.fileSafe("Café Zoë") == "Café-Zoë")
        #expect(TimesheetExport.fileSafe("../..") == "Job")
        #expect(TimesheetExport.fileSafe("") == "Job")
    }
}

/// The same "random" numbers every run, so a failure can be repeated.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
