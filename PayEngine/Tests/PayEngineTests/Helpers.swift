import Foundation
@testable import PayEngine

let london = TimeZone(identifier: "Europe/London")!
let newYork = TimeZone(identifier: "America/New_York")!

/// Exact decimal from text, so tests never go through floating point.
func D(_ text: String) -> Decimal { Decimal(string: text)! }

func day(_ year: Int, _ month: Int, _ day: Int) -> LocalDate {
    LocalDate(year: year, month: month, day: day)
}

/// Builds a shift the way the shift editor will: a date plus typed start and end times.
func makeShift(
    _ job: JobRules,
    _ date: LocalDate,
    _ start: String,
    _ end: String,
    breakMinutes: Int = 0,
    zone: TimeZone = london,
    endDate: LocalDate? = nil,
    rate: Decimal? = nil,
    multiplier: Decimal? = nil
) -> ShiftInput {
    let resolved = WallClock.shift(
        on: date,
        startMinute: WallClock.parseTime(start)!,
        endMinute: WallClock.parseTime(end)!,
        endDate: endDate,
        in: zone
    )
    return ShiftInput(
        jobID: job.id,
        start: resolved.start,
        end: resolved.end,
        timeZoneID: zone.identifier,
        unpaidBreakMinutes: breakMinutes,
        rateOverride: rate,
        multiplierOverride: multiplier
    )
}

/// The Monday-to-Sunday week of Mon 7 Dec 2026, used by most tests.
let mon = day(2026, 12, 7)
let thisWeek = DateRange(from: mon, through: mon.adding(days: 6))

func line(_ result: JobPeriodResult, _ category: PayCategory) -> PayLine? {
    result.lines.first { $0.category == category }
}

let hour = 3600

/// A small repeatable random number generator, so the property test gives the same weeks every run.
struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
