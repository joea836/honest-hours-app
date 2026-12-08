import Foundation
import PayEngine
@testable import ScreenModels

/// Shared helpers for the Timesheet and shift form tests.
enum Fix {
    static let london = TimeZone(identifier: "Europe/London")!
    static let uk = Locale(identifier: "en_GB")
    static let us = Locale(identifier: "en_US")

    static func D(_ text: String) -> Decimal { Decimal(string: text)! }

    static func day(_ year: Int, _ month: Int, _ day: Int) -> LocalDate {
        LocalDate(year: year, month: month, day: day)
    }

    static func at(_ date: LocalDate, _ time: String, seconds: Int = 0) -> Date {
        WallClock.instant(on: date, minuteOfDay: WallClock.parseTime(time)!, in: london).instant
            .addingTimeInterval(TimeInterval(seconds))
    }

    static func shift(
        _ job: JobRules,
        _ date: LocalDate,
        _ start: String,
        _ end: String,
        breakMinutes: Int = 0,
        rate: Decimal? = nil,
        note: String = ""
    ) -> ShiftInput {
        let resolved = WallClock.shift(
            on: date,
            startMinute: WallClock.parseTime(start)!,
            endMinute: WallClock.parseTime(end)!,
            in: london
        )
        return ShiftInput(
            jobID: job.id,
            start: resolved.start,
            end: resolved.end,
            timeZoneID: london.identifier,
            unpaidBreakMinutes: breakMinutes,
            rateOverride: rate,
            note: note
        )
    }
}

/// The week drawn in the Timesheet design: a warehouse job at £12.71, overtime after 40 hours,
/// paid every two weeks from Mon 30 Nov 2026, with night shifts later in the week.
struct DesignWeek {
    var rules = JobRules(name: "Warehouse", hourlyRate: Fix.D("12.71"), otRule: .weekly)
    let mon = Fix.day(2026, 12, 7)

    var record: JobRecord {
        JobRecord(
            rules: rules,
            defaultBreakMinutes: 30,
            defaultStartMinute: 22 * 60,
            defaultEndMinute: 6 * 60,
            payPeriodKind: .fortnightly,
            payPeriodAnchor: Fix.day(2026, 11, 30)
        )
    }

    var week: DateRange { DateRange(from: mon, through: mon.adding(days: 6)) }

    /// 45:30 paid: Mon 9:00, Tue 8:00, Thu 8:00, Fri 8:00, Sat 10:00, Sun 2:30.
    var thisWeek: [ShiftInput] {
        [
            Fix.shift(rules, mon, "08:00", "17:30", breakMinutes: 30),
            Fix.shift(rules, mon.adding(days: 1), "22:00", "06:00"),
            Fix.shift(rules, mon.adding(days: 3), "22:00", "06:30", breakMinutes: 30),
            Fix.shift(rules, mon.adding(days: 4), "22:00", "06:30", breakMinutes: 30),
            Fix.shift(rules, mon.adding(days: 5), "20:00", "06:30", breakMinutes: 30),
            Fix.shift(rules, mon.adding(days: 6), "10:00", "12:30"),
        ]
    }

    /// Five 8-hour days the week before.
    var lastWeek: [ShiftInput] {
        (0..<5).map { Fix.shift(rules, mon.adding(days: $0 - 7), "08:00", "16:30", breakMinutes: 30) }
    }

    func timesheet(
        mode: TimesheetMode = .week,
        range: DateRange? = nil,
        shifts: [ShiftInput]? = nil,
        session: ClockSession? = nil,
        now: Date? = nil,
        locale: Locale = Fix.uk
    ) -> TimesheetScreenModel {
        TimesheetScreenModel(TimesheetInput(
            job: record,
            session: session,
            shifts: shifts ?? (lastWeek + thisWeek),
            mode: mode,
            range: range ?? week,
            now: now ?? Fix.at(mon.adding(days: 6), "21:40"),
            locale: locale
        ))
    }
}
