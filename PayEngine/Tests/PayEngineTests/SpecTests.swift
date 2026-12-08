import Foundation
import Testing
@testable import PayEngine

/// The 29 test cases from section 8 of the build spec, in order.
@Suite("Spec tests T1–T29") struct SpecTests {

    // MARK: Hours and pay

    @Test("T1: 09:00–17:30, 30 min unpaid break, £12.71/h → 8:00, £101.68")
    func t1() {
        let job = JobRules(hourlyRate: D("12.71"))
        let result = PayEngine.calculate(jobs: [job], shifts: [makeShift(job, mon, "09:00", "17:30", breakMinutes: 30)], range: thisWeek)
        #expect(result.paidSeconds == 8 * hour)
        #expect(HoursFormat.hoursMinutes(result.paidSeconds) == "8:00")
        #expect(HoursFormat.decimalHours(result.paidSeconds) == D("8.00"))
        #expect(result.totalPay == D("101.68"))
    }

    @Test("T2: 08:00–16:20 at £12.71/h → 8:20 (8.33), pay from minutes = £105.92")
    func t2() {
        let job = JobRules(hourlyRate: D("12.71"))
        let result = PayEngine.calculate(jobs: [job], shifts: [makeShift(job, mon, "08:00", "16:20")], range: thisWeek)
        #expect(HoursFormat.hoursMinutes(result.paidSeconds) == "8:20")
        #expect(HoursFormat.decimalHours(result.paidSeconds) == D("8.33"))
        #expect(result.totalPay == D("105.92"))
        #expect(result.totalPay != D("105.87"))
    }

    // MARK: Overnight and clock changes

    @Test("T3: 22:00–06:00 → 8:00, ends next day")
    func t3() {
        let resolved = WallClock.shift(on: mon, startMinute: 22 * 60, endMinute: 6 * 60, in: london)
        #expect(resolved.endsNextDay)
        let job = JobRules()
        let result = PayEngine.calculate(jobs: [job], shifts: [makeShift(job, mon, "22:00", "06:00")], range: thisWeek)
        #expect(result.paidSeconds == 8 * hour)
        #expect(result.jobs[0].shifts[0].endsNextDay)
        #expect(result.jobs[0].shifts[0].workday == mon)
    }

    @Test("T4: London, Sat 27 Mar 2027 22:00 → Sun 06:00, clocks forward → 7:00")
    func t4() {
        let job = JobRules()
        let shift = makeShift(job, day(2027, 3, 27), "22:00", "06:00", zone: london)
        #expect(epochSeconds(shift.end) - epochSeconds(shift.start) == 7 * hour)
    }

    @Test("T5: London, Sat 24 Oct 2026 22:00 → Sun 06:00, clocks back → 9:00")
    func t5() {
        let job = JobRules()
        let shift = makeShift(job, day(2026, 10, 24), "22:00", "06:00", zone: london)
        #expect(epochSeconds(shift.end) - epochSeconds(shift.start) == 9 * hour)
    }

    @Test("T6: New York, Sat 31 Oct 2026 22:00 → Sun 06:00, clocks back → 9:00")
    func t6() {
        let job = JobRules()
        let shift = makeShift(job, day(2026, 10, 31), "22:00", "06:00", zone: newYork)
        #expect(epochSeconds(shift.end) - epochSeconds(shift.start) == 9 * hour)
    }

    @Test("T7: New York, Sat 13 Mar 2027 22:00 → Sun 06:00, clocks forward → 7:00")
    func t7() {
        let job = JobRules()
        let shift = makeShift(job, day(2027, 3, 13), "22:00", "06:00", zone: newYork)
        let result = PayEngine.calculate(jobs: [job], shifts: [shift], range: DateRange(from: day(2027, 3, 8), through: day(2027, 3, 14)))
        #expect(result.paidSeconds == 7 * hour)
    }

    // MARK: Overtime

    @Test("T8: weekly OT after 40h at 1.5×, $20/h, Mon–Fri 9h → $800 + $150 = $950")
    func t8() {
        let job = JobRules(hourlyRate: 20, currencyCode: "USD", otRule: .weekly)
        let shifts = (0..<5).map { makeShift(job, mon.adding(days: $0), "08:00", "17:00", zone: newYork) }
        let result = PayEngine.calculate(jobs: [job], shifts: shifts, range: thisWeek).jobs[0]
        #expect(line(result, .regular)?.seconds == 40 * hour)
        #expect(line(result, .regular)?.amount == D("800.00"))
        #expect(line(result, .overtime)?.seconds == 5 * hour)
        #expect(line(result, .overtime)?.amount == D("150.00"))
        #expect(result.totalPay == D("950.00"))
    }

    @Test("T9: daily + double, OT after 8h, double after 12h, $20/h, one 13h day → $320")
    func t9() {
        let job = JobRules(hourlyRate: 20, currencyCode: "USD", otRule: .dailyDouble)
        let result = PayEngine.calculate(jobs: [job], shifts: [makeShift(job, mon, "06:00", "19:00", zone: newYork)], range: thisWeek).jobs[0]
        #expect(line(result, .regular)?.seconds == 8 * hour)
        #expect(line(result, .regular)?.amount == D("160.00"))
        #expect(line(result, .overtime)?.seconds == 4 * hour)
        #expect(line(result, .overtime)?.amount == D("120.00"))
        #expect(line(result, .double)?.seconds == 1 * hour)
        #expect(line(result, .double)?.amount == D("40.00"))
        #expect(result.totalPay == D("320.00"))
    }

    @Test("T10: daily and weekly, Mon–Fri 10h → daily OT 10h, no extra weekly OT, $1,100")
    func t10() {
        let job = JobRules(hourlyRate: 20, currencyCode: "USD", otRule: .dailyAndWeekly)
        let shifts = (0..<5).map { makeShift(job, mon.adding(days: $0), "07:00", "17:00", zone: newYork) }
        let result = PayEngine.calculate(jobs: [job], shifts: shifts, range: thisWeek).jobs[0]
        #expect(result.regularSeconds == 40 * hour)
        #expect(result.overtimeSeconds == 10 * hour)
        #expect(result.doubleSeconds == 0)
        #expect(line(result, .regular)?.amount == D("800"))
        #expect(line(result, .overtime)?.amount == D("300"))
        #expect(result.totalPay == D("1100.00"))
    }

    @Test("T11: daily and weekly, Mon–Sat 8h → weekly OT 8h on Saturday, $1,040")
    func t11() {
        let job = JobRules(hourlyRate: 20, currencyCode: "USD", otRule: .dailyAndWeekly)
        let shifts = (0..<6).map { makeShift(job, mon.adding(days: $0), "08:00", "16:00", zone: newYork) }
        let result = PayEngine.calculate(jobs: [job], shifts: shifts, range: thisWeek).jobs[0]
        #expect(result.regularSeconds == 40 * hour)
        #expect(result.overtimeSeconds == 8 * hour)
        let saturday = result.shifts.first { $0.workday == mon.adding(days: 5) }
        #expect(saturday?.overtimeSeconds == 8 * hour)
        #expect(result.shifts.filter { $0.workday != mon.adding(days: 5) }.allSatisfy { $0.overtimeSeconds == 0 })
        #expect(result.totalPay == D("1040.00"))
    }

    @Test("T12: multiplier 1.3, OT after 37:30 weekly, £15/h, 40h → £562.50 + £48.75 = £611.25")
    func t12() {
        let job = JobRules(hourlyRate: 15, otRule: .weekly, weeklyOTAfterMinutes: 37 * 60 + 30, otMultiplier: D("1.3"))
        let shifts = (0..<5).map { makeShift(job, mon.adding(days: $0), "09:00", "17:00") }
        let result = PayEngine.calculate(jobs: [job], shifts: shifts, range: thisWeek).jobs[0]
        #expect(line(result, .regular)?.seconds == 37 * hour + 30 * 60)
        #expect(line(result, .regular)?.amount == D("562.50"))
        #expect(line(result, .overtime)?.seconds == 2 * hour + 30 * 60)
        #expect(line(result, .overtime)?.amount == D("48.75"))
        #expect(result.totalPay == D("611.25"))
    }

    @Test("T13: two jobs, OT worked out per job → $860 + $150 = $1,010")
    func t13() {
        let a = JobRules(name: "A", hourlyRate: 20, currencyCode: "USD", otRule: .weekly)
        let b = JobRules(name: "B", hourlyRate: 15, currencyCode: "USD", otRule: .weekly)
        var shifts = (0..<5).map { makeShift(a, mon.adding(days: $0), "08:00", "16:00", zone: newYork) }
        shifts.append(makeShift(a, mon.adding(days: 5), "08:00", "10:00", zone: newYork))
        shifts.append(makeShift(b, mon.adding(days: 5), "11:00", "21:00", zone: newYork))
        let result = PayEngine.calculate(jobs: [a, b], shifts: shifts, range: thisWeek)
        let ra = result.jobs.first { $0.jobID == a.id }!
        let rb = result.jobs.first { $0.jobID == b.id }!
        #expect(ra.totalPay == D("860.00"))
        #expect(ra.overtimeSeconds == 2 * hour)
        #expect(rb.totalPay == D("150.00"))
        #expect(rb.overtimeSeconds == 0)
        #expect(result.totalPay == D("1010.00"))
    }

    // MARK: Rounding clock punches

    @Test("T14: 15 min rounding, in 08:07 out 16:53, 30 min break → 08:00–17:00, 8:30")
    func t14() {
        let job = JobRules(roundingMinutes: 15)
        let result = PayEngine.calculate(jobs: [job], shifts: [makeShift(job, mon, "08:07", "16:53", breakMinutes: 30)], range: thisWeek)
        let shift = result.jobs[0].shifts[0]
        #expect(shift.start == WallClock.instant(on: mon, minuteOfDay: 8 * 60, in: london).instant)
        #expect(shift.end == WallClock.instant(on: mon, minuteOfDay: 17 * 60, in: london).instant)
        #expect(shift.wasRounded)
        #expect(HoursFormat.hoursMinutes(shift.paidSeconds) == "8:30")
        #expect(HoursFormat.decimalHours(shift.paidSeconds) == D("8.50"))
    }

    @Test("T15: 15 min rounding, in 08:08 out 16:52 → 08:15–16:45, 8:30")
    func t15() {
        let job = JobRules(roundingMinutes: 15)
        let result = PayEngine.calculate(jobs: [job], shifts: [makeShift(job, mon, "08:08", "16:52")], range: thisWeek)
        let shift = result.jobs[0].shifts[0]
        #expect(shift.start == WallClock.instant(on: mon, minuteOfDay: 8 * 60 + 15, in: london).instant)
        #expect(shift.end == WallClock.instant(on: mon, minuteOfDay: 16 * 60 + 45, in: london).instant)
        #expect(HoursFormat.hoursMinutes(shift.paidSeconds) == "8:30")
    }

    @Test("T16: 6 min rounding, in 08:03 (tie rounds up) out 16:56, 30 min break → 8:18 (8.30)")
    func t16() {
        let job = JobRules(roundingMinutes: 6)
        let result = PayEngine.calculate(jobs: [job], shifts: [makeShift(job, mon, "08:03", "16:56", breakMinutes: 30)], range: thisWeek)
        let shift = result.jobs[0].shifts[0]
        #expect(shift.start == WallClock.instant(on: mon, minuteOfDay: 8 * 60 + 6, in: london).instant)
        #expect(shift.end == WallClock.instant(on: mon, minuteOfDay: 16 * 60 + 54, in: london).instant)
        #expect(HoursFormat.hoursMinutes(shift.paidSeconds) == "8:18")
        #expect(HoursFormat.decimalHours(shift.paidSeconds) == D("8.30"))
    }

    @Test("T17: 5 min rounding, 08:02 → 08:00 and 08:03 → 08:05")
    func t17() {
        func rounded(_ minute: Int) -> Date {
            PayEngine.roundPunch(WallClock.instant(on: mon, minuteOfDay: minute, in: london).instant, toMinutes: 5, in: london)
        }
        #expect(rounded(8 * 60 + 2) == WallClock.instant(on: mon, minuteOfDay: 8 * 60, in: london).instant)
        #expect(rounded(8 * 60 + 3) == WallClock.instant(on: mon, minuteOfDay: 8 * 60 + 5, in: london).instant)
    }

    // MARK: Things that must be refused

    @Test("T18: a 3h break in a 2h shift is refused")
    func t18() {
        let job = JobRules(hourlyRate: 10)
        let shift = makeShift(job, mon, "09:00", "11:00", breakMinutes: 180)
        #expect(throws: ShiftValidationError.breakLongerThanShift) { try PayEngine.validate(shift) }
        let result = PayEngine.calculate(jobs: [job], shifts: [shift], range: thisWeek)
        #expect(result.jobs.isEmpty)
        #expect(result.invalidShiftIDs == [shift.id])
    }

    @Test("T19: exactly 24h is allowed; longer than 24h is refused")
    func t19() throws {
        let job = JobRules()
        let full = makeShift(job, mon, "07:00", "07:00", endDate: mon.adding(days: 1))
        try PayEngine.validate(full)
        #expect(epochSeconds(full.end) - epochSeconds(full.start) == 24 * hour)
        let tooLong = makeShift(job, mon, "07:00", "07:01", endDate: mon.adding(days: 2))
        #expect(throws: ShiftValidationError.longerThan24Hours) { try PayEngine.validate(tooLong) }
    }

    // MARK: Entry

    @Test("T20: 12:00 AM to 8:30 AM → 00:00–08:30 = 8:30")
    func t20() {
        #expect(WallClock.parseTime("12:00 AM") == 0)
        #expect(WallClock.parseTime("12:00 PM") == 12 * 60)
        #expect(WallClock.parseTime("8:30 AM") == 8 * 60 + 30)
        let job = JobRules()
        let shift = makeShift(job, mon, "12:00 AM", "8:30 AM")
        #expect(HoursFormat.hoursMinutes(epochSeconds(shift.end) - epochSeconds(shift.start)) == "8:30")
    }

    // MARK: Rates

    @Test("T21: rate override £19.07 on an 8h shift → £152.56")
    func t21() {
        let job = JobRules(hourlyRate: D("12.71"))
        let result = PayEngine.calculate(jobs: [job], shifts: [makeShift(job, mon, "09:00", "17:00", rate: D("19.07"))], range: thisWeek)
        #expect(result.totalPay == D("152.56"))
        #expect(result.jobs[0].shifts[0].rate == D("19.07"))
    }

    @Test("T22: bank holiday ×2.0, 8h at £12.71 → £203.36")
    func t22() {
        let job = JobRules(hourlyRate: D("12.71"))
        let result = PayEngine.calculate(jobs: [job], shifts: [makeShift(job, mon, "09:00", "17:00", multiplier: 2)], range: thisWeek)
        #expect(result.totalPay == D("203.36"))
    }

    @Test("T23: zero rate → hours shown, pay hidden")
    func t23() {
        let job = JobRules(hourlyRate: 0)
        let result = PayEngine.calculate(jobs: [job], shifts: [makeShift(job, mon, "09:00", "17:00")], range: thisWeek)
        #expect(result.paidSeconds == 8 * hour)
        #expect(result.jobs[0].showsPay == false)
        #expect(result.totalPay == nil)
        #expect(result.payByCurrency.isEmpty)
    }

    @Test("T24: week starting Sunday → $1,040; week starting Monday → $800")
    func t24() {
        let sunday = mon.adding(days: -1)
        func total(weekStartsOn: Int) -> Decimal? {
            let job = JobRules(hourlyRate: 20, currencyCode: "USD", weekStartsOn: weekStartsOn, otRule: .weekly)
            let shifts = (0..<6).map { makeShift(job, sunday.adding(days: $0), "08:00", "16:00", zone: newYork) }
            let week = PayPeriod.containing(mon, kind: .weekly, anchor: mon, weekStartsOn: weekStartsOn)
            return PayEngine.calculate(jobs: [job], shifts: shifts, range: week).totalPay
        }
        #expect(total(weekStartsOn: 1) == D("1040.00"))
        #expect(total(weekStartsOn: 2) == D("800.00"))
    }

    // MARK: Money rounding

    @Test("T25: 7 min at £12.71 → £1.48")
    func t25() {
        let job = JobRules(hourlyRate: D("12.71"))
        let result = PayEngine.calculate(jobs: [job], shifts: [makeShift(job, mon, "09:00", "09:07")], range: thisWeek)
        #expect(result.totalPay == D("1.48"))
    }

    @Test("T26: the total always equals the sum of the displayed lines (1,000 random weeks)")
    func t26() {
        var rng = SeededRandom(state: 20261207)
        let rules: [OvertimeRule] = [.none, .weekly, .daily, .dailyDouble, .dailyAndWeekly]
        let multipliers = ["1.25", "1.3", "1.5", "1.6", "2"]
        for _ in 0..<1000 {
            let pence = Int.random(in: 800...4500, using: &rng)
            let job = JobRules(
                hourlyRate: Decimal(pence) / 100,
                weekStartsOn: Int.random(in: 1...7, using: &rng),
                otRule: rules.randomElement(using: &rng)!,
                weeklyOTAfterMinutes: [2100, 2250, 2400].randomElement(using: &rng)!,
                otMultiplier: D(multipliers.randomElement(using: &rng)!),
                roundingMinutes: [0, 0, 1, 5, 6, 15].randomElement(using: &rng)!
            )
            var shifts: [ShiftInput] = []
            for offset in -7..<14 where Int.random(in: 0..<10, using: &rng) < 7 {
                let startMinute = Int.random(in: 0..<1440, using: &rng)
                let length = Int.random(in: 30...840, using: &rng)
                let start = WallClock.instant(on: mon.adding(days: offset), minuteOfDay: startMinute, in: london).instant
                shifts.append(ShiftInput(
                    jobID: job.id,
                    start: start,
                    end: start.addingTimeInterval(TimeInterval(length * 60)),
                    timeZoneID: london.identifier,
                    unpaidBreakMinutes: [0, 0, 15, 30, 45, 60].randomElement(using: &rng)!,
                    rateOverride: Int.random(in: 0..<10, using: &rng) == 0 ? D("19.07") : nil,
                    multiplierOverride: Int.random(in: 0..<10, using: &rng) == 0 ? 2 : nil
                ))
            }
            let period = PayEngine.calculate(jobs: [job], shifts: shifts, range: thisWeek)
            for result in period.jobs {
                #expect(result.totalPay == result.lines.reduce(Decimal(0)) { $0 + $1.amount })
                #expect(result.paidSeconds == result.regularSeconds + result.overtimeSeconds + result.doubleSeconds)
                #expect(result.paidSeconds == result.shifts.reduce(0) { $0 + $1.paidSeconds })
                #expect(result.lines.reduce(0) { $0 + $1.seconds } == result.paidSeconds)
                for shift in result.shifts {
                    #expect(shift.paidSeconds == shift.regularSeconds + shift.overtimeSeconds + shift.doubleSeconds)
                    #expect(thisWeek.contains(shift.workday))
                }
                // Penny rounding can move the total by at most half a penny per line.
                let exact = result.shifts.reduce(Decimal(0)) { $0 + $1.exactPay }
                #expect(abs(result.totalPay - exact) <= D("0.015"))
            }
            // The same shifts in a different order must give the same answer.
            #expect(PayEngine.calculate(jobs: [job], shifts: shifts.shuffled(using: &rng), range: thisWeek).totalPay == period.totalPay)
        }
    }

    // MARK: Clock in and out

    @Test("T27: clocked in 23:00, app killed, reopened 07:15 next day, clock out → 8:15")
    func t27() throws {
        let job = JobRules(hourlyRate: D("12.71"))
        var board = ClockBoard()
        let clockIn = WallClock.instant(on: mon, minuteOfDay: 23 * 60, in: london).instant
        try board.clockIn(jobID: job.id, at: clockIn, timeZoneID: london.identifier)

        // "App killed": all that survives is what was written to disk.
        let onDisk = try JSONEncoder().encode(board)
        var reopened = try JSONDecoder().decode(ClockBoard.self, from: onDisk)

        let now = WallClock.instant(on: mon.adding(days: 1), minuteOfDay: 7 * 60 + 15, in: london).instant
        #expect(reopened.session(for: job.id)?.elapsedSeconds(at: now) == 8 * hour + 15 * 60)
        let shift = try reopened.clockOut(jobID: job.id, at: now)
        #expect(reopened.session(for: job.id) == nil)
        let result = PayEngine.calculate(jobs: [job], shifts: [shift], range: thisWeek)
        #expect(HoursFormat.hoursMinutes(result.paidSeconds) == "8:15")
    }

    @Test("T28: two clocked breaks 0:15 + 0:30 in a 09:00–17:00 shift → 7:15 paid")
    func t28() throws {
        let job = JobRules(hourlyRate: 10)
        func at(_ text: String) -> Date {
            WallClock.instant(on: mon, minuteOfDay: WallClock.parseTime(text)!, in: london).instant
        }
        var board = ClockBoard()
        try board.clockIn(jobID: job.id, at: at("09:00"), timeZoneID: london.identifier)
        #expect(throws: ClockError.alreadyClockedIn) {
            try board.clockIn(jobID: job.id, at: at("09:01"), timeZoneID: london.identifier)
        }
        try board.startBreak(jobID: job.id, at: at("11:00"))
        try board.endBreak(jobID: job.id, at: at("11:15"))
        try board.startBreak(jobID: job.id, at: at("13:00"))
        #expect(board.session(for: job.id)?.paidSeconds(at: at("13:10")) == 3 * hour + 45 * 60)
        try board.endBreak(jobID: job.id, at: at("13:30"))
        let shift = try board.clockOut(jobID: job.id, at: at("17:00"))
        #expect(shift.breaks.count == 2)
        let result = PayEngine.calculate(jobs: [job], shifts: [shift], range: thisWeek)
        #expect(HoursFormat.hoursMinutes(result.paidSeconds) == "7:15")
        #expect(result.unpaidBreakSeconds == 45 * 60)
        #expect(result.totalPay == D("72.50"))
    }

    // MARK: Backup

    @Test("T29: backup round-trip keeps every field")
    func t29() throws {
        let job = JobRules(
            name: "Warehouse", hourlyRate: D("12.71"), currencyCode: "GBP", weekStartsOn: 1,
            otRule: .dailyAndWeekly, weeklyOTAfterMinutes: 2250, dailyOTAfterMinutes: 450,
            dailyDoubleAfterMinutes: 700, otMultiplier: D("1.3"), doubleMultiplier: D("1.6"), roundingMinutes: 6
        )
        let record = JobRecord(
            rules: job, colourHex: "#112233", sortIndex: 3, isArchived: true, defaultBreakMinutes: 30,
            defaultStartMinute: 480, defaultEndMinute: 1020, payPeriodKind: .fourWeekly, payPeriodAnchor: day(2026, 11, 30)
        )
        var shift = makeShift(job, mon, "22:00", "06:00", breakMinutes: 45, rate: D("19.07"), multiplier: D("2.0"))
        shift.note = "Covered for Sam, £ and \"quotes\", emoji 🌙"
        shift.breaks = [BreakInput(start: shift.start.addingTimeInterval(3600.25), end: shift.start.addingTimeInterval(4500.75), isPaid: true)]
        var clock = ClockBoard()
        try clock.clockIn(jobID: job.id, at: shift.end.addingTimeInterval(123.456), timeZoneID: "America/New_York")
        try clock.startBreak(jobID: job.id, at: shift.end.addingTimeInterval(500))

        let backup = BackupFile(
            exportedAt: Date(timeIntervalSince1970: 1_796_688_000.5),
            jobs: [record, JobRecord(rules: JobRules(name: "Second job"))],
            shifts: [shift, makeShift(job, mon.adding(days: 1), "09:00", "17:00")],
            clock: clock,
            settings: ["timeFormat": "24h", "display": "decimal"]
        )
        let restored = try BackupFile.decode(backup.encoded())
        #expect(restored == backup)
        #expect(restored.jobs[0].rules.hourlyRate == D("12.71"))
        #expect(restored.shifts[0].rateOverride == D("19.07"))

        // A file from a future version is refused, not crashed on.
        let future = Data(#"{"schema": 2, "jobs": []}"#.utf8)
        #expect(throws: BackupError.unsupportedSchema(2)) { try BackupFile.decode(future) }
        #expect(throws: BackupError.unreadable) { try BackupFile.decode(Data("not a backup".utf8)) }
    }
}
