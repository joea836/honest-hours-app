import Foundation
import Testing
@testable import PayEngine

/// A finished shift counts whole minutes, so the rows of a timesheet always add up to its total.
/// A shift that is still running counts to the second, so the clock can tick.
@Suite("Whole minutes") struct WholeMinuteTests {
    private func instant(_ date: LocalDate, _ time: String, seconds: Int = 0) -> Date {
        WallClock.instant(on: date, minuteOfDay: WallClock.parseTime(time)!, in: london).instant
            .addingTimeInterval(TimeInterval(seconds))
    }

    private func clocked(
        _ job: JobRules, _ date: LocalDate,
        _ start: String, _ startSeconds: Int,
        _ end: String, _ endSeconds: Int,
        breaks: [BreakInput] = []
    ) -> ShiftInput {
        ShiftInput(
            jobID: job.id,
            start: instant(date, start, seconds: startSeconds),
            end: instant(date, end, seconds: endSeconds),
            timeZoneID: london.identifier,
            breaks: breaks
        )
    }

    private var week: DateRange { DateRange(from: mon, through: mon.adding(days: 6)) }

    @Test("A shift runs from the minute it started to the minute it ended")
    func secondsAreDropped() throws {
        let job = JobRules(hourlyRate: D("12.71"))
        // Shown as 08:00 to 16:00 on the timesheet, so it is 8:00.
        let shift = clocked(job, mon, "08:00", 40, "16:00", 20)
        let result = PayEngine.calculate(jobs: [job], shifts: [shift], range: week)
        let row = try #require(result.jobs.first?.shifts.first)
        #expect(row.paidSeconds == 8 * 3600)
        #expect(row.start == instant(mon, "08:00"))
        #expect(row.end == instant(mon, "16:00"))
        #expect(row.wasRounded == false, "Dropping seconds is not the job's rounding rule")
        #expect(row.pay == D("101.68"))
    }

    @Test("Two shifts of 8 h 00 min 40 s read 8:00 and 8:00, and total 16:00")
    func rowsAddUpToTheTotal() throws {
        let job = JobRules(hourlyRate: D("12.71"))
        let shifts = [
            clocked(job, mon, "08:00", 0, "16:00", 40),
            clocked(job, mon.adding(days: 1), "08:00", 10, "16:00", 50),
        ]
        let result = PayEngine.calculate(jobs: [job], shifts: shifts, range: week)
        let rows = try #require(result.jobs.first?.shifts)
        #expect(rows.map { HoursFormat.hoursMinutes($0.paidSeconds) } == ["8:00", "8:00"])
        #expect(HoursFormat.hoursMinutes(result.paidSeconds) == "16:00")
    }

    @Test("Clocked breaks count whole minutes too")
    func breaksAreWholeMinutes() throws {
        let job = JobRules()
        let pause = BreakInput(start: instant(mon, "10:00", seconds: 5), end: instant(mon, "10:30", seconds: 50))
        let shift = clocked(job, mon, "08:00", 23, "16:30", 41, breaks: [pause])
        let result = PayEngine.calculate(jobs: [job], shifts: [shift], range: week)
        let row = try #require(result.jobs.first?.shifts.first)
        #expect(row.unpaidBreakSeconds == 30 * 60)
        #expect(row.paidSeconds == 8 * 3600)
    }

    @Test("A shift under a minute long is kept, with no time on it")
    func aBlinkIsStillListed() throws {
        let job = JobRules(hourlyRate: D("12.71"))
        let blink = clocked(job, mon, "08:00", 5, "08:00", 40)
        #expect(throws: Never.self) { try PayEngine.validate(blink) }
        let result = PayEngine.calculate(jobs: [job], shifts: [blink], range: week)
        #expect(result.invalidShiftIDs.isEmpty)
        let row = try #require(result.jobs.first?.shifts.first)
        #expect(row.paidSeconds == 0)
        #expect(row.pay == 0)
    }

    @Test("Rounding rules work from the minute shown: 08:07:40 is 08:07, which rounds to 08:00")
    func roundingUsesTheMinuteShown() throws {
        let job = JobRules(roundingMinutes: 15)
        let shift = clocked(job, mon, "08:07", 40, "16:53", 10)
        let result = PayEngine.calculate(jobs: [job], shifts: [shift], range: week)
        let row = try #require(result.jobs.first?.shifts.first)
        #expect(row.start == instant(mon, "08:00"))
        #expect(row.end == instant(mon, "17:00"))
        #expect(row.wasRounded)
        #expect(row.paidSeconds == 9 * 3600)
    }

    @Test("A shift that rounding shrinks to nothing is kept, not hidden")
    func roundedAwayIsStillListed() throws {
        let job = JobRules(roundingMinutes: 15)
        let short = clocked(job, mon, "10:01", 0, "10:06", 0)
        let result = PayEngine.calculate(jobs: [job], shifts: [short], range: week)
        #expect(result.invalidShiftIDs.isEmpty)
        #expect(result.jobs.first?.shifts.first?.paidSeconds == 0)
    }

    @Test("A running shift still counts to the second")
    func liveShiftsTick() throws {
        let job = JobRules(hourlyRate: D("36"))
        let running = clocked(job, mon, "08:00", 40, "08:10", 50)
        let live = PayEngine.calculate(jobs: [job], shifts: [running], range: week, live: [running.id])
        #expect(live.paidSeconds == 610)
        // 610 s at £36 an hour is a penny a second: £6.10.
        #expect(live.jobs.first?.totalPay == D("6.10"))
        // Once it is finished it settles on whole minutes: 08:00 to 08:10.
        let finished = PayEngine.calculate(jobs: [job], shifts: [running], range: week)
        #expect(finished.paidSeconds == 600)
        #expect(finished.jobs.first?.totalPay == D("6.00"))
    }

    @Test("1,000 random weeks of clocked shifts: every column of rows adds up to its total, to the minute")
    func randomClockedWeeksAddUp() {
        var rng = SystemRandomNumberGenerator()
        for _ in 0..<1000 {
            let job = JobRules(
                hourlyRate: Decimal(Int.random(in: 800...4000, using: &rng)) / 100,
                otRule: OvertimeRule.allCases.randomElement(using: &rng)!,
                roundingMinutes: [0, 0, 0, 1, 5, 6, 15].randomElement(using: &rng)!
            )
            var shifts: [ShiftInput] = []
            for offset in 0..<7 where Bool.random(using: &rng) {
                let start = instant(mon.adding(days: offset), "00:00", seconds: Int.random(in: 0..<(14 * 3600), using: &rng))
                let length = Int.random(in: 1...(12 * 3600), using: &rng)
                var breaks: [BreakInput] = []
                if length > 3600, Bool.random(using: &rng) {
                    let began = start.addingTimeInterval(TimeInterval(Int.random(in: 60..<1800, using: &rng)))
                    breaks.append(BreakInput(start: began, end: began.addingTimeInterval(TimeInterval(Int.random(in: 1..<1800, using: &rng)))))
                }
                shifts.append(ShiftInput(
                    jobID: job.id,
                    start: start,
                    end: start.addingTimeInterval(TimeInterval(length)),
                    timeZoneID: london.identifier,
                    breaks: breaks
                ))
            }
            let result = PayEngine.calculate(jobs: [job], shifts: shifts, range: week)
            #expect(result.invalidShiftIDs.isEmpty)
            guard let totals = result.jobs.first else { continue }
            #expect(totals.shifts.allSatisfy { $0.paidSeconds % 60 == 0 && $0.unpaidBreakSeconds % 60 == 0 })
            #expect(totals.shifts.allSatisfy { $0.regularSeconds % 60 == 0 && $0.overtimeSeconds % 60 == 0 && $0.doubleSeconds % 60 == 0 })
            func minutes(_ pick: (ShiftResult) -> Int) -> Int {
                totals.shifts.reduce(0) { $0 + pick($1) / 60 }
            }
            #expect(minutes(\.paidSeconds) == totals.paidSeconds / 60)
            #expect(minutes(\.regularSeconds) == totals.regularSeconds / 60)
            #expect(minutes(\.overtimeSeconds) == totals.overtimeSeconds / 60)
            #expect(minutes(\.doubleSeconds) == totals.doubleSeconds / 60)
            #expect(minutes(\.unpaidBreakSeconds) == totals.unpaidBreakSeconds / 60)
        }
    }
}
