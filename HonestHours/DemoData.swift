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

    /// `seed` is "onShift", "onBreak" or "offShift" (the Clock designs), "timesheet" (the week in the
    /// Timesheet design) or "nights" (a night worker about to type in tonight's shift).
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
        if seed == "timesheet" || seed == "nights" || seed == "twoJobs" {
            job.defaultStartMinute = 22 * 60
            job.defaultEndMinute = 6 * 60
            job.defaultBreakMinutes = 30
        }
        context.insert(job)

        let today = LocalDate(now, in: london)
        let monday = today.startOfWeek(weekStartsOn: 2)

        func add(_ date: LocalDate, _ start: String, _ end: String, breakMinutes: Int = 30, to owner: Job? = nil) {
            let owner = owner ?? job
            let times = WallClock.shift(
                on: date,
                startMinute: WallClock.parseTime(start) ?? 0,
                endMinute: WallClock.parseTime(end) ?? 0,
                in: london
            )
            let input = ShiftInput(
                jobID: owner.id,
                start: times.start,
                end: times.end,
                timeZoneID: london.identifier,
                unpaidBreakMinutes: breakMinutes
            )
            let shift = Shift()
            context.insert(shift)
            shift.apply(input, job: owner, context: context)
        }

        // Last week: five 8-hour days.
        for offset in 0..<5 {
            add(monday.adding(days: offset - 7), "08:00", "16:30")
        }

        switch seed {
        case "timesheet", "twoJobs":
            // 45:30 paid, with 5:30 of it overtime: £613.26.
            add(monday, "08:00", "17:30")
            add(monday.adding(days: 1), "22:00", "06:00", breakMinutes: 0)
            add(monday.adding(days: 3), "22:00", "06:30")
            add(monday.adding(days: 4), "22:00", "06:30")
            add(monday.adding(days: 5), "20:00", "06:30")
            add(monday.adding(days: 6), "10:00", "12:30", breakMinutes: 0)
        case "nights":
            add(monday, "08:00", "17:30")
        default:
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
        }
        if seed == "twoJobs" {
            // A second job in the same week: 10 hours behind a bar at £11.44, no overtime. £114.40.
            let bar = Job()
            bar.name = "Bar"
            bar.hourlyRate = Decimal(string: "11.44") ?? 0
            bar.currencyCode = "GBP"
            bar.colourHex = JobColour.blue.rawValue
            bar.weekStartsOn = 2
            bar.otRule = OvertimeRule.none.rawValue
            bar.sortIndex = 1
            context.insert(bar)
            add(monday.adding(days: 2), "18:00", "23:00", breakMinutes: 0, to: bar)
            add(monday.adding(days: 6), "17:00", "22:00", breakMinutes: 0, to: bar)
        }
        try? context.save()
    }

    /// The week from the Timesheet design, for Xcode previews.
    static func previewTimesheet() -> TimesheetScreenModel {
        let rules = JobRules(name: "Warehouse", hourlyRate: Decimal(string: "12.71") ?? 0, otRule: .weekly)
        let monday = LocalDate(year: 2026, month: 12, day: 7)
        func shift(_ offset: Int, _ start: String, _ end: String, _ breakMinutes: Int) -> ShiftInput {
            let times = WallClock.shift(
                on: monday.adding(days: offset),
                startMinute: WallClock.parseTime(start) ?? 0,
                endMinute: WallClock.parseTime(end) ?? 0,
                in: london
            )
            return ShiftInput(
                jobID: rules.id,
                start: times.start,
                end: times.end,
                timeZoneID: london.identifier,
                unpaidBreakMinutes: breakMinutes
            )
        }
        return TimesheetScreenModel(TimesheetInput(
            job: JobRecord(rules: rules),
            session: nil,
            shifts: [
                shift(0, "08:00", "17:30", 30),
                shift(1, "22:00", "06:00", 0),
                shift(3, "22:00", "06:30", 30),
                shift(4, "22:00", "06:30", 30),
                shift(5, "20:00", "06:30", 30),
                shift(6, "10:00", "12:30", 0),
            ],
            mode: .week,
            range: DateRange(from: monday, through: monday.adding(days: 6)),
            now: instant(monday.adding(days: 6), "21:40"),
            locale: Locale(identifier: "en_GB")
        ))
    }

    /// The design's warehouse job, for previews of the settings screens.
    static func previewJob() -> JobRecord {
        JobRecord(
            rules: JobRules(name: "Warehouse", hourlyRate: Decimal(string: "12.71") ?? 0, otRule: .weekly),
            defaultBreakMinutes: 30,
            defaultStartMinute: 22 * 60,
            defaultEndMinute: 6 * 60,
            payPeriodKind: .fortnightly,
            payPeriodAnchor: LocalDate(year: 2026, month: 11, day: 30)
        )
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
