import Foundation
import PayEngine
import Testing
@testable import ScreenModels

/// "All jobs" on the Timesheet: each job's overtime on its own, then plain sums.
@Suite struct CombinedTimesheetTests {
    let mon = Fix.day(2026, 12, 7)
    var week: DateRange { DateRange(from: mon, through: mon.adding(days: 6)) }

    private func job(_ name: String, _ rate: String, currency: String = "USD", colour: JobColour = .yellow, order: Int) -> JobRecord {
        JobRecord(
            rules: JobRules(name: name, hourlyRate: Fix.D(rate), currencyCode: currency, otRule: .weekly),
            colourHex: colour.rawValue,
            sortIndex: order
        )
    }

    private func model(_ jobs: [JobRecord], _ shifts: [ShiftInput], locale: Locale = Fix.us) -> TimesheetScreenModel {
        TimesheetScreenModel(combined: CombinedTimesheetInput(
            jobs: jobs,
            sessions: [],
            shifts: shifts,
            mode: .week,
            range: week,
            now: Fix.at(mon.adding(days: 7), "12:00"),
            locale: locale
        ))
    }

    /// Spec test T13: Job A 42 hours at $20, Job B 10 hours at $15, overtime after 40 hours per job.
    @Test func overtimeIsPerJobAndTotalsAreSums() {
        let a = job("Warehouse", "20", order: 0)
        let b = job("Bar", "15", colour: .blue, order: 1)
        var shifts: [ShiftInput] = []
        for offset in 0..<5 {
            shifts.append(Fix.shift(a.rules, mon.adding(days: offset), "08:00", "16:24")) // 8:24 x 5 = 42:00
        }
        shifts.append(Fix.shift(b.rules, mon.adding(days: 5), "10:00", "20:00")) // 10:00

        let m = model([a, b], shifts)
        #expect(m.hoursText == "52:00")
        #expect(m.payText == "$1,010.00", "A: $800 + 2h x $30 = $860; B: $150")
        #expect(m.payTotal == Fix.D("1010"))
        #expect(m.lines.map(\.label) == ["Warehouse 42:00", "Bar 10:00"])
        #expect(m.lines.map(\.amount) == ["$860.00", "$150.00"])
        #expect(m.jobsNote == "Overtime is worked out per job.")
        #expect(!m.isEmpty)
    }

    @Test func rowsSayWhoseShiftItIsAndKeepTheDayInOrder() {
        let a = job("Warehouse", "20", order: 0)
        let b = job("Bar", "15", colour: .blue, order: 1)
        // On Tuesday the bar shift is first, even though the warehouse is listed first in Settings.
        let shifts = [
            Fix.shift(a.rules, mon.adding(days: 1), "14:00", "18:00"),
            Fix.shift(b.rules, mon.adding(days: 1), "08:00", "12:00"),
        ]
        let m = model([a, b], shifts)
        let worked = m.rows.filter { $0.kind == .shift }
        #expect(worked.map(\.jobName) == ["Bar", "Warehouse"])
        #expect(worked.map(\.jobColour) == [.blue, .yellow])
        #expect(m.rows.count == 8, "Six days off and two shifts on Tuesday")
        #expect(m.rows.filter { $0.kind == .dayOff }.count == 6)
        #expect(m.jobsNote == "Overtime is worked out per job.")
    }

    @Test func oneJobWithWorkNeedsNoNote() {
        let a = job("Warehouse", "20", order: 0)
        let b = job("Bar", "15", order: 1)
        let m = model([a, b], [Fix.shift(a.rules, mon, "09:00", "17:00")])
        #expect(m.lines.map(\.label) == ["Warehouse 8:00"], "A job with no work this week is left out")
        #expect(m.payText == "$160.00")
        #expect(m.jobsNote == nil)
    }

    @Test func differentCurrenciesAreNeverAddedTogether() {
        let a = job("Warehouse", "12", currency: "GBP", order: 0)
        let b = job("Remote", "20", currency: "USD", order: 1)
        let shifts = [
            Fix.shift(a.rules, mon, "09:00", "17:00"),
            Fix.shift(b.rules, mon.adding(days: 1), "09:00", "13:00"),
        ]
        let m = model([a, b], shifts, locale: Fix.uk)
        #expect(m.payText == nil)
        #expect(m.payTotal == nil)
        #expect(m.hoursText == "12:00", "Hours still add up")
        #expect(m.lines.map(\.amount) == ["£96.00", "US$80.00"])
        #expect(m.jobsNote == "Overtime is worked out per job. Jobs paid in different currencies are not added together.")
    }

    @Test func anEmptyWeekIsSevenDaysOff() {
        let m = model([job("Warehouse", "20", order: 0), job("Bar", "15", order: 1)], [])
        #expect(m.isEmpty)
        #expect(m.rows.count == 7)
        #expect(m.lines.isEmpty)
        #expect(m.hoursText == "0:00")
        #expect(m.payText == "$0.00")
    }
}
