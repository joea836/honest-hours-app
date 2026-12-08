import Foundation
import Testing
@testable import PayEngine

/// Extra checks for the edge cases listed in section 5.3 of the spec.
@Suite("Edge cases") struct EdgeCaseTests {

    @Test("Dates: day numbers, weekdays and month lengths")
    func localDates() {
        #expect(day(1970, 1, 1).dayNumber == 0)
        #expect(mon.weekday == 2)                       // Mon 7 Dec 2026
        #expect(day(2026, 12, 6).weekday == 1)          // Sunday
        #expect(day(2000, 1, 1).weekday == 7)           // Saturday
        #expect(day(2100, 12, 31).weekday == 6)         // Friday
        #expect(day(2028, 2, 1).daysInMonth == 29)
        #expect(day(2100, 2, 1).daysInMonth == 28)
        for n in stride(from: -40_000, through: 60_000, by: 37) {
            #expect(LocalDate(dayNumber: n).dayNumber == n)
        }
        #expect(mon.adding(days: 25) == day(2027, 1, 1))
        #expect(mon.description == "2026-12-07")
    }

    @Test("The clock-change dates in the spec are right")
    func clockChangeDates() {
        func offset(_ zone: TimeZone, _ date: LocalDate, _ minute: Int) -> Int {
            zone.secondsFromGMT(for: WallClock.instant(on: date, minuteOfDay: minute, in: zone).instant)
        }
        // UK: forward 29 Mar 2026 and 28 Mar 2027; back 25 Oct 2026 and 31 Oct 2027.
        for date in [day(2026, 3, 29), day(2027, 3, 28)] {
            #expect(offset(london, date, 0) == 0)
            #expect(offset(london, date, 180) == 3600)
        }
        for date in [day(2026, 10, 25), day(2027, 10, 31)] {
            #expect(offset(london, date, 0) == 3600)
            #expect(offset(london, date, 180) == 0)
        }
        // US: forward 8 Mar 2026 and 14 Mar 2027; back 1 Nov 2026 and 7 Nov 2027.
        for date in [day(2026, 3, 8), day(2027, 3, 14)] {
            #expect(offset(newYork, date, 0) == -5 * 3600)
            #expect(offset(newYork, date, 240) == -4 * 3600)
        }
        for date in [day(2026, 11, 1), day(2027, 11, 7)] {
            #expect(offset(newYork, date, 0) == -4 * 3600)
            #expect(offset(newYork, date, 240) == -5 * 3600)
        }
    }

    @Test("A time that doesn't exist (01:30 on spring-forward night) moves to the next valid time")
    func skippedTime() {
        let resolved = WallClock.instant(on: day(2027, 3, 28), minuteOfDay: 90, in: london)
        #expect(resolved.resolution == .skippedForward)
        // 01:00 UTC is the moment the UK clocks jump from 01:00 to 02:00.
        #expect(resolved.instant == WallClock.instant(on: day(2027, 3, 28), minuteOfDay: 120, in: london).instant)
        #expect(london.secondsFromGMT(for: resolved.instant) == 3600)

        let us = WallClock.instant(on: day(2027, 3, 14), minuteOfDay: 150, in: newYork)
        #expect(us.resolution == .skippedForward)
        #expect(us.instant == WallClock.instant(on: day(2027, 3, 14), minuteOfDay: 180, in: newYork).instant)
    }

    @Test("A time that happens twice (01:30 on fall-back night) defaults to the first, with a way to pick the second")
    func repeatedTime() {
        let first = WallClock.instant(on: day(2026, 10, 25), minuteOfDay: 90, in: london)
        let second = WallClock.instant(on: day(2026, 10, 25), minuteOfDay: 90, in: london, preferSecondOccurrence: true)
        #expect(first.resolution == .repeatedFirst)
        #expect(second.resolution == .repeatedSecond)
        #expect(second.instant.timeIntervalSince(first.instant) == 3600)
        #expect(WallClock.instant(on: mon, minuteOfDay: 90, in: london).resolution == .exact)
    }

    @Test("Typed times: 24-hour, 12-hour and nonsense")
    func parsing() {
        #expect(WallClock.parseTime("17:30") == 1050)
        #expect(WallClock.parseTime("0730") == 450)
        #expect(WallClock.parseTime("5pm") == 1020)
        #expect(WallClock.parseTime("12:30 a.m.") == 30)
        #expect(WallClock.parseTime("11:59 PM") == 1439)
        #expect(WallClock.parseTime("25:00") == nil)
        #expect(WallClock.parseTime("13:00 PM") == nil)
        #expect(WallClock.parseTime("8:75") == nil)
        #expect(WallClock.parseTime("lunch") == nil)
    }

    @Test("An end time at or before the start is refused when given as raw instants")
    func endBeforeStart() {
        let job = JobRules()
        let start = WallClock.instant(on: mon, minuteOfDay: 600, in: london).instant
        let backwards = ShiftInput(jobID: job.id, start: start, end: start.addingTimeInterval(-60), timeZoneID: london.identifier)
        #expect(throws: ShiftValidationError.endNotAfterStart) { try PayEngine.validate(backwards) }
        let empty = ShiftInput(jobID: job.id, start: start, end: start, timeZoneID: london.identifier)
        #expect(throws: ShiftValidationError.endNotAfterStart) { try PayEngine.validate(empty) }
        let nowhere = ShiftInput(jobID: job.id, start: start, end: start.addingTimeInterval(60), timeZoneID: "Mars/Olympus")
        #expect(throws: ShiftValidationError.unknownTimeZone) { try PayEngine.validate(nowhere) }
    }

    @Test("A shift keeps the zone it was worked in, whatever zone the phone is in later")
    func travelling() {
        let job = JobRules(hourlyRate: 20, currencyCode: "USD")
        // 22:00 Sunday in New York is already Monday in London. It must stay a Sunday shift.
        let sunday = mon.adding(days: -1)
        let shift = makeShift(job, sunday, "22:00", "06:00", zone: newYork)
        let result = PayEngine.calculate(jobs: [job], shifts: [shift], range: DateRange(from: sunday, through: sunday))
        #expect(result.jobs.first?.shifts.first?.workday == sunday)
        #expect(result.paidSeconds == 8 * hour)
    }

    @Test("Overtime still applies on top of a bank-holiday multiplier, at the base rate")
    func multiplierWithOvertime() {
        // 10h bank holiday at ×2, daily OT after 8h at 1.5×, £10/h: 8h × £20 + 2h × £15 = £190.
        let job = JobRules(hourlyRate: 10, otRule: .daily)
        let result = PayEngine.calculate(jobs: [job], shifts: [makeShift(job, mon, "08:00", "18:00", multiplier: 2)], range: thisWeek)
        #expect(result.totalPay == D("190.00"))
    }

    @Test("Two shifts in one day share the daily overtime limit")
    func splitShiftDailyOvertime() {
        let job = JobRules(hourlyRate: 20, currencyCode: "USD", otRule: .daily)
        let shifts = [
            makeShift(job, mon, "06:00", "11:00", zone: newYork),
            makeShift(job, mon, "13:00", "18:00", zone: newYork),
        ]
        let result = PayEngine.calculate(jobs: [job], shifts: shifts, range: thisWeek).jobs[0]
        #expect(result.regularSeconds == 8 * hour)
        #expect(result.overtimeSeconds == 2 * hour)
        #expect(result.shifts[0].overtimeSeconds == 0)
        #expect(result.shifts[1].overtimeSeconds == 2 * hour)
        #expect(result.totalPay == D("220.00"))
    }

    @Test("A pay period that cuts a week in half still gets that week's overtime right")
    func periodCutsWeek() {
        // Mon–Fri 9h each (45h), weekly OT after 40h. The 5 overtime hours fall on Friday.
        let job = JobRules(hourlyRate: 20, currencyCode: "USD", otRule: .weekly)
        let shifts = (0..<5).map { makeShift(job, mon.adding(days: $0), "08:00", "17:00", zone: newYork) }
        let fridayOnly = DateRange(from: mon.adding(days: 4), through: mon.adding(days: 4))
        let result = PayEngine.calculate(jobs: [job], shifts: shifts, range: fridayOnly).jobs[0]
        #expect(result.regularSeconds == 4 * hour)
        #expect(result.overtimeSeconds == 5 * hour)
        #expect(result.totalPay == D("230.00"))
    }

    @Test("Shift amounts are flagged as approximate when pennies don't add up exactly")
    func approximateRows() {
        // Three 7-minute shifts at £12.71: each rounds to £1.48 (sum £4.44) but the line is £4.45.
        let job = JobRules(hourlyRate: D("12.71"))
        let shifts = (0..<3).map { makeShift(job, mon.adding(days: $0), "09:00", "09:07") }
        let result = PayEngine.calculate(jobs: [job], shifts: shifts, range: thisWeek).jobs[0]
        #expect(result.shifts.allSatisfy { $0.pay == D("1.48") })
        #expect(result.totalPay == D("4.45"))
        #expect(result.shiftAmountsAreApproximate)
    }

    @Test("Jobs in different currencies are never added together")
    func mixedCurrencies() {
        let uk = JobRules(hourlyRate: 10, currencyCode: "GBP")
        let us = JobRules(hourlyRate: 20, currencyCode: "USD")
        let shifts = [makeShift(uk, mon, "09:00", "17:00"), makeShift(us, mon, "18:00", "20:00")]
        let result = PayEngine.calculate(jobs: [uk, us], shifts: shifts, range: thisWeek)
        #expect(result.totalPay == nil)
        #expect(result.payByCurrency == ["GBP": D("80"), "USD": D("40")])
        #expect(result.paidSeconds == 10 * hour)
    }

    @Test("Pay periods: weekly, fortnightly, four-weekly, monthly and twice-monthly")
    func payPeriods() {
        let anchor = day(2026, 11, 30) // a Monday
        func period(_ date: LocalDate, _ kind: PayPeriodKind, weekStartsOn: Int = 2) -> DateRange {
            PayPeriod.containing(date, kind: kind, anchor: anchor, weekStartsOn: weekStartsOn)
        }
        #expect(period(day(2026, 12, 9), .weekly) == DateRange(from: mon, through: day(2026, 12, 13)))
        #expect(period(day(2026, 12, 9), .weekly, weekStartsOn: 7) == DateRange(from: day(2026, 12, 5), through: day(2026, 12, 11)))
        #expect(period(day(2026, 12, 9), .weekly).dayCount == 7)
        #expect(period(day(2026, 12, 14), .fortnightly) == DateRange(from: day(2026, 12, 14), through: day(2026, 12, 27)))
        #expect(period(day(2026, 11, 29), .fortnightly) == DateRange(from: day(2026, 11, 16), through: day(2026, 11, 29)))
        #expect(period(day(2026, 12, 27), .fourWeekly) == DateRange(from: anchor, through: day(2026, 12, 27)))
        #expect(period(day(2028, 2, 10), .monthly) == DateRange(from: day(2028, 2, 1), through: day(2028, 2, 29)))
        #expect(period(day(2026, 12, 15), .semiMonthly) == DateRange(from: day(2026, 12, 1), through: day(2026, 12, 15)))
        #expect(period(day(2026, 12, 16), .semiMonthly) == DateRange(from: day(2026, 12, 16), through: day(2026, 12, 31)))

        let next = PayPeriod.neighbour(of: period(day(2026, 12, 16), .semiMonthly), forward: true, kind: .semiMonthly, anchor: anchor, weekStartsOn: 2)
        #expect(next == DateRange(from: day(2027, 1, 1), through: day(2027, 1, 15)))
        #expect(PayPeriod.weeksCovering(DateRange(from: day(2026, 12, 1), through: day(2026, 12, 15)), weekStartsOn: 2)
            == DateRange(from: day(2026, 11, 30), through: day(2026, 12, 20)))
    }

    @Test("Clock: a break still running at clock-out is closed, and paid breaks aren't deducted")
    func clockBreaks() throws {
        let job = JobRules(hourlyRate: 10)
        func at(_ text: String) -> Date {
            WallClock.instant(on: mon, minuteOfDay: WallClock.parseTime(text)!, in: london).instant
        }
        var board = ClockBoard()
        #expect(throws: ClockError.notClockedIn) { try board.startBreak(jobID: job.id, at: at("09:00")) }
        try board.clockIn(jobID: job.id, at: at("09:00"), timeZoneID: london.identifier)
        #expect(throws: ClockError.notOnBreak) { try board.endBreak(jobID: job.id, at: at("09:30")) }
        try board.startBreak(jobID: job.id, at: at("10:00"), isPaid: true)
        #expect(throws: ClockError.alreadyOnBreak) { try board.startBreak(jobID: job.id, at: at("10:05")) }
        try board.endBreak(jobID: job.id, at: at("10:15"))
        try board.startBreak(jobID: job.id, at: at("12:30"))
        let shift = try board.clockOut(jobID: job.id, at: at("13:00"))
        let result = PayEngine.calculate(jobs: [job], shifts: [shift], range: thisWeek)
        #expect(HoursFormat.hoursMinutes(result.paidSeconds) == "3:30")
    }

    @Test("Yen has no pennies")
    func zeroDecimalCurrency() {
        let job = JobRules(hourlyRate: 1113, currencyCode: "JPY")
        let result = PayEngine.calculate(jobs: [job], shifts: [makeShift(job, mon, "09:00", "09:07")], range: thisWeek)
        #expect(result.totalPay == D("130")) // 7 × 1113 ÷ 60 = 129.85 → 130
    }
}
