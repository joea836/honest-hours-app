import Foundation
import Testing
import PayEngine
@testable import ScreenModels

@Suite struct TimesheetScreenModelTests {
    @Test func theDesignWeekAddsUp() {
        let m = DesignWeek().timesheet()
        #expect(m.title == "Week of Mon 7 Dec")
        #expect(m.hoursText == "45:30")
        #expect(m.payText == "£613.26")
        #expect(m.isEmpty == false)
        #expect(m.roundingNote == nil)
        // 40 h × £12.71 = £508.40. 5.5 h × £12.71 × 1.5 = £104.8575 → £104.86. Together £613.26.
        #expect(m.lines == [
            TimesheetLine(label: "Regular 40:00 × £12.71", amount: "£508.40"),
            TimesheetLine(label: "Overtime 5:30 × £12.71 × 1.5", amount: "£104.86"),
            TimesheetLine(label: "Unpaid breaks 2:00", amount: nil),
        ])
    }

    @Test func everyDayOfTheWeekIsListed() {
        let m = DesignWeek().timesheet()
        #expect(m.rows.count == 7)
        #expect(m.rows.map(\.dateText) == ["Mon 7 Dec", "Tue 8 Dec", "Wed 9 Dec", "Thu 10 Dec", "Fri 11 Dec", "Sat 12 Dec", "Sun 13 Dec"])

        let mon = m.rows[0]
        #expect(mon.kind == .shift)
        #expect(mon.paidText == "9:00")
        #expect(mon.detailText == "08:00 to 17:30, 30 min break")
        #expect(mon.payText == "£114.39")
        #expect(mon.isOvernight == false)
        #expect(mon.overtimeBadge == nil)

        let tue = m.rows[1]
        #expect(tue.detailText == "22:00 to 06:00 (+1 day)")
        #expect(tue.isOvernight)
        #expect(tue.paidText == "8:00")
        #expect(tue.payText == "£101.68")

        let wed = m.rows[2]
        #expect(wed.kind == .dayOff)
        #expect(wed.paidText == "Day off")
        #expect(wed.shiftID == nil)

        let sat = m.rows[5]
        #expect(sat.detailText == "20:00 to 06:30 (+1 day), 30 min break")
        #expect(sat.overtimeBadge == "OT 3:00")
        #expect(sat.paidText == "10:00")
        // 7 h regular + 3 h overtime = £88.97 + £57.195 = £146.165 → £146.17
        #expect(sat.payText == "£146.17")

        let sun = m.rows[6]
        #expect(sun.detailText == "10:00 to 12:30")
        #expect(sun.overtimeBadge == "OT 2:30")
        #expect(sun.payText == "£47.66")
    }

    @Test func payPeriodCoversBothWeeks() {
        let w = DesignWeek()
        let period = TimesheetRange.containing(w.mon.adding(days: 1), mode: .payPeriod, job: w.record)
        #expect(period == DateRange(from: Fix.day(2026, 11, 30), through: Fix.day(2026, 12, 13)))
        let m = w.timesheet(mode: .payPeriod, range: period)
        #expect(m.title == "30 Nov to 13 Dec")
        #expect(m.hoursText == "85:30")
        // Regular 80 h = £1,016.80, overtime £104.86.
        #expect(m.payText == "£1,121.66")
        #expect(m.lines.first == TimesheetLine(label: "Regular 80:00 × £12.71", amount: "£1,016.80"))
        #expect(m.rows.count == 14)
    }

    @Test func arrowsMoveByOneWeekOrOnePeriod() {
        let w = DesignWeek()
        let nextWeek = TimesheetRange.step(w.week, mode: .week, forward: true, job: w.record)
        #expect(nextWeek == DateRange(from: Fix.day(2026, 12, 14), through: Fix.day(2026, 12, 20)))
        let lastWeek = TimesheetRange.step(w.week, mode: .week, forward: false, job: w.record)
        #expect(lastWeek.from == Fix.day(2026, 11, 30))

        let period = TimesheetRange.containing(w.mon, mode: .payPeriod, job: w.record)
        let next = TimesheetRange.step(period, mode: .payPeriod, forward: true, job: w.record)
        #expect(next == DateRange(from: Fix.day(2026, 12, 14), through: Fix.day(2026, 12, 27)))
        let before = TimesheetRange.step(period, mode: .payPeriod, forward: false, job: w.record)
        #expect(before == DateRange(from: Fix.day(2026, 11, 16), through: Fix.day(2026, 11, 29)))
    }

    @Test func customRangeStartsAsTheMonthAndStepsByItsLength() {
        let w = DesignWeek()
        let month = TimesheetRange.containing(w.mon, mode: .custom, job: w.record)
        #expect(month == DateRange(from: Fix.day(2026, 12, 1), through: Fix.day(2026, 12, 31)))
        let tenDays = DateRange(from: Fix.day(2026, 12, 1), through: Fix.day(2026, 12, 10))
        let next = TimesheetRange.step(tenDays, mode: .custom, forward: true, job: w.record)
        #expect(next == DateRange(from: Fix.day(2026, 12, 11), through: Fix.day(2026, 12, 20)))
    }

    @Test func aMonthListsDaysOffButALongRangeListsOnlyWorkedDays() {
        let w = DesignWeek()
        let december = DateRange(from: Fix.day(2026, 12, 1), through: Fix.day(2026, 12, 31))
        let month = w.timesheet(mode: .custom, range: december)
        #expect(month.title == "1 Dec to 31 Dec")
        #expect(month.fromText == "1 Dec 2026")
        #expect(month.throughText == "31 Dec 2026")
        // Tue 1 to Fri 4 Dec from last week, plus this week's six shifts.
        #expect(month.rows.filter { $0.kind == .shift }.count == 10)
        #expect(month.rows.count == 31)

        let autumn = DateRange(from: Fix.day(2026, 10, 1), through: Fix.day(2026, 12, 31))
        let long = w.timesheet(mode: .custom, range: autumn)
        #expect(long.rows.count == 11)
        #expect(long.rows.allSatisfy { $0.kind == .shift })
        #expect(long.hoursText == "85:30")
    }

    @Test func anEmptyWeekStillListsSevenDays() {
        let w = DesignWeek()
        let later = DateRange(from: Fix.day(2027, 1, 4), through: Fix.day(2027, 1, 10))
        let m = w.timesheet(range: later)
        #expect(m.isEmpty)
        #expect(m.rows.count == 7)
        #expect(m.rows.allSatisfy { $0.kind == .dayOff })
        #expect(m.hoursText == "0:00")
        #expect(m.payText == "£0.00")
        #expect(m.lines.isEmpty)
    }

    @Test func withNoRateItShowsHoursOnly() {
        var w = DesignWeek()
        w.rules.hourlyRate = 0
        let m = w.timesheet()
        #expect(m.payText == nil)
        #expect(m.rows.allSatisfy { $0.payText == nil })
        #expect(m.lines == [
            TimesheetLine(label: "Regular 40:00", amount: nil),
            TimesheetLine(label: "Overtime 5:30", amount: nil),
            TimesheetLine(label: "Unpaid breaks 2:00", amount: nil),
        ])

        w.rules.otRule = .none
        let plain = w.timesheet()
        #expect(plain.lines == [TimesheetLine(label: "Unpaid breaks 2:00", amount: nil)])
    }

    @Test func mixedRatesDropTheRateFromTheLine() {
        let w = DesignWeek()
        var shifts = w.thisWeek
        shifts[0].rateOverride = Fix.D("15.00")
        let m = w.timesheet(shifts: shifts)
        #expect(m.lines.first?.label == "Regular 40:00")
        #expect(m.lines.first?.amount != nil)
    }

    @Test func pennyRoundingIsMarkedNotHidden() {
        var w = DesignWeek()
        w.rules.hourlyRate = 10
        w.rules.otRule = .none
        // Three 20-minute shifts at £10: each is £3.333… → £3.33, but the hour together is £10.00.
        let shifts = [
            Fix.shift(w.rules, w.mon, "08:00", "08:20"),
            Fix.shift(w.rules, w.mon.adding(days: 1), "08:00", "08:20"),
            Fix.shift(w.rules, w.mon.adding(days: 2), "08:00", "08:20"),
        ]
        let m = w.timesheet(shifts: shifts)
        #expect(m.payText == "£10.00")
        #expect(m.rows[0].payText == "≈ £3.33")
        #expect(m.roundingNote != nil)
    }

    @Test func theRunningShiftCountsUpToNow() {
        let w = DesignWeek()
        let monday = Fix.day(2026, 12, 14)
        var session = ClockSession(jobID: w.rules.id, start: Fix.at(monday, "07:58"), timeZoneID: Fix.london.identifier)
        try! session.startBreak(at: Fix.at(monday, "10:00"))
        try! session.endBreak(at: Fix.at(monday, "10:30"))
        let m = w.timesheet(
            range: DateRange(from: monday, through: monday.adding(days: 6)),
            session: session,
            now: Fix.at(monday, "12:10", seconds: 9)
        )
        #expect(m.hoursText == "3:42")
        #expect(m.rows[0].kind == .running)
        #expect(m.rows[0].detailText == "07:58 to now, 30 min break")
        #expect(m.rows[0].payText == "£47.06")
        #expect(m.isEmpty == false)
    }

    @Test func aShiftClockedInThisSecondIsStillListed() {
        let w = DesignWeek()
        let monday = Fix.day(2026, 12, 14)
        let start = Fix.at(monday, "07:58")
        let session = ClockSession(jobID: w.rules.id, start: start, timeZoneID: Fix.london.identifier)
        let m = w.timesheet(range: DateRange(from: monday, through: monday.adding(days: 6)), session: session, now: start)
        #expect(m.rows[0].kind == .running)
        #expect(m.rows[0].paidText == "0:00")
        #expect(m.rows[0].detailText == "07:58 to now")
    }

    @Test func notesComeThrough() {
        let w = DesignWeek()
        var shifts = w.thisWeek
        shifts[0].note = "Covered for Sam"
        let m = w.timesheet(shifts: shifts)
        #expect(m.rows[0].noteText == "Covered for Sam")
        #expect(m.rows[1].noteText == nil)
    }

    @Test func americanPhonesGetTwelveHourTimesAndDollars() {
        var w = DesignWeek()
        w.rules.currencyCode = "USD"
        let m = w.timesheet(locale: Fix.us)
        #expect(m.payText == "$613.26")
        #expect(m.rows[0].detailText == "8:00 AM to 5:30 PM, 30 min break")
        #expect(m.rows[1].detailText == "10:00 PM to 6:00 AM (+1 day)")
        #expect(m.title.hasPrefix("Week of Mon"))
    }

    @Test func decimalHoursShowTheSameWeekInHundredths() {
        let w = DesignWeek()
        let m = TimesheetScreenModel(TimesheetInput(
            job: w.record,
            session: nil,
            shifts: w.lastWeek + w.thisWeek,
            mode: .week,
            range: w.week,
            now: Fix.at(w.mon.adding(days: 6), "21:40"),
            locale: Fix.uk,
            hoursStyle: .decimal
        ))
        #expect(m.hoursText == "45.50")
        #expect(m.payText == "£613.26", "The pay is worked out from minutes, whichever way hours are shown")
        #expect(m.lines.map(\.label).contains("Overtime 5.50 × £12.71 × 1.5"))
        #expect(m.rows.first { $0.kind == .shift }?.paidText == "9.00")

        // 8 h 20 min is 8.33, never 8.20.
        #expect(HoursStyle.decimal.text(30_000, locale: Fix.uk) == "8.33")
        #expect(HoursStyle.clock.text(30_000, locale: Fix.uk) == "8:20")
        #expect(HoursStyle.decimal.text(30_000, locale: Locale(identifier: "fr_FR")) == "8,33")
        #expect(HoursStyle.clock.title(locale: Fix.uk) == "Hours and minutes (7:30)")
        #expect(HoursStyle.decimal.title(locale: Fix.uk) == "Decimal hours (7.50)")
    }
}
