#if DEBUG
import Foundation
import HoursStore
import PayEngine
import ScreenModels
import SwiftData

/// The example week from the designs: a warehouse job at £12.71 an hour, overtime after 40 hours.
/// Only in test builds, for screenshots and previews. Never in the App Store build.
enum DemoData {
    private static let london = TimeZone(identifier: "Europe/London")!

    private static func instant(_ date: LocalDate, _ time: String) -> Date {
        WallClock.instant(on: date, minuteOfDay: WallClock.parseTime(time) ?? 0, in: london).instant
    }

    /// `seed` is "onShift", "onBreak" or "offShift".
    static func seed(_ seed: String, now: Date, into context: ModelContext) {
        let job = Job()
        job.name = "Warehouse"
        job.hourlyRate = Decimal(string: "12.71") ?? 0
        job.currencyCode = "GBP"
        job.colourHex = "#E8FF3A"
        job.weekStartsOn = 2
        job.otRule = OvertimeRule.weekly.rawValue
        job.payPeriodKind = PayPeriodKind.fortnightly.rawValue
        job.payPeriodAnchor = LocalDate(year: 2026, month: 11, day: 30)
        context.insert(job)

        let today = LocalDate(now, in: london)
        let monday = today.startOfWeek(weekStartsOn: 2)

        func add(_ date: LocalDate, _ start: String, _ end: String) {
            let input = ShiftInput(
                jobID: job.id,
                start: instant(date, start),
                end: instant(date, end),
                timeZoneID: london.identifier,
                unpaidBreakMinutes: 30
            )
            let shift = Shift()
            context.insert(shift)
            shift.apply(input, job: job, context: context)
        }

        // Last week: five 8-hour days.
        for offset in 0..<5 {
            add(monday.adding(days: offset - 7), "08:00", "16:30")
        }
        // This week, up to yesterday.
        let ends = ["15:35", "15:35", "15:35", "15:48", "15:30", "15:30", "15:30"]
        var day = monday
        var index = 0
        while day < today, index < ends.count {
            add(day, "08:00", ends[index])
            day = day.adding(days: 1)
            index += 1
        }

        if seed == "onShift" || seed == "onBreak" {
            try? TimeClock.clockIn(job: job, at: instant(today, "07:58"), timeZoneID: london.identifier, context: context)
            try? TimeClock.startBreak(job: job, at: instant(today, "10:00"), context: context)
            try? TimeClock.endBreak(job: job, at: instant(today, "10:30"), context: context)
            if seed == "onBreak" {
                try? TimeClock.startBreak(job: job, at: now.addingTimeInterval(-309), context: context)
            }
        } else {
            add(today, "07:58", "15:30")
        }
        try? context.save()
    }

    /// A ready-made Clock screen for Xcode previews, with no saved data needed.
    static func previewModel(seed: String) -> ClockScreenModel {
        let rules = JobRules(name: "Warehouse", hourlyRate: Decimal(string: "12.71") ?? 0, otRule: .weekly)
        let today = LocalDate(year: 2026, month: 12, day: 11)
        var session: ClockSession?
        if seed != "offShift" {
            var running = ClockSession(jobID: rules.id, start: instant(today, "07:58"), timeZoneID: london.identifier)
            try? running.startBreak(at: instant(today, "10:00"))
            try? running.endBreak(at: instant(today, "10:30"))
            if seed == "onBreak" {
                try? running.startBreak(at: instant(today, "12:05"))
            }
            session = running
        }
        return ClockScreenModel(ClockScreenInput(
            job: JobRecord(rules: rules),
            session: session,
            shifts: [],
            now: instant(today, "12:10").addingTimeInterval(9),
            timeZone: london,
            locale: Locale(identifier: "en_GB")
        ))
    }
}
#endif
