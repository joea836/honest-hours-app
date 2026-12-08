import Foundation
import PayEngine

/// The three ways the Timesheet can be cut.
public enum TimesheetMode: String, Sendable, CaseIterable {
    case week
    case payPeriod
    case custom
}

/// Which dates the Timesheet shows, and how the arrows move them.
public enum TimesheetRange {
    /// The week or pay period that holds a date. For a custom range, that date's calendar month.
    public static func containing(_ day: LocalDate, mode: TimesheetMode, job: JobRecord) -> DateRange {
        switch mode {
        case .week:
            let start = day.startOfWeek(weekStartsOn: job.rules.weekStartsOn)
            return DateRange(from: start, through: start.adding(days: 6))
        case .payPeriod:
            return PayPeriod.containing(
                day,
                kind: job.payPeriodKind,
                anchor: job.payPeriodAnchor,
                weekStartsOn: job.rules.weekStartsOn
            )
        case .custom:
            return DateRange(
                from: LocalDate(year: day.year, month: day.month, day: 1),
                through: LocalDate(year: day.year, month: day.month, day: day.daysInMonth)
            )
        }
    }

    /// The range before or after the one on screen.
    public static func step(_ range: DateRange, mode: TimesheetMode, forward: Bool, job: JobRecord) -> DateRange {
        switch mode {
        case .week:
            let start = range.from.adding(days: forward ? 7 : -7)
            return DateRange(from: start, through: start.adding(days: 6))
        case .payPeriod:
            return PayPeriod.neighbour(
                of: range,
                forward: forward,
                kind: job.payPeriodKind,
                anchor: job.payPeriodAnchor,
                weekStartsOn: job.rules.weekStartsOn
            )
        case .custom:
            let days = max(1, range.dayCount) * (forward ? 1 : -1)
            return DateRange(from: range.from.adding(days: days), through: range.through.adding(days: days))
        }
    }
}

/// One line of the "how the pay is made up" card.
public struct TimesheetLine: Hashable, Sendable {
    /// "Regular 40:00 × £12.71"
    public var label: String
    /// "£508.40". Nil for lines with no money (unpaid breaks, or a job with no rate).
    public var amount: String?
}

/// One row of the list: a shift, the shift that is running now, or a day with no work.
public struct TimesheetRow: Hashable, Sendable, Identifiable {
    public enum Kind: String, Sendable {
        case shift
        case running
        case dayOff
    }

    public var id: String
    public var kind: Kind
    public var shiftID: UUID?
    public var date: LocalDate
    /// "Mon 7 Dec"
    public var dateText: String
    /// "OT 3:00" when part of the shift is overtime.
    public var overtimeBadge: String?
    /// Paid time, "9:00". For a day off, "Day off".
    public var paidText: String
    /// "08:00 to 17:30, 30 min break" or "22:00 to 06:00 (+1 day)".
    public var detailText: String
    public var isOvernight: Bool
    public var payText: String?
    public var noteText: String?
}

/// Everything the Timesheet screen shows for one job and one range of dates.
public struct TimesheetScreenModel: Hashable, Sendable {
    /// "Week of Mon 7 Dec" or "30 Nov to 13 Dec".
    public var title: String
    /// The first and last day, with the year: "1 Dec 2026". Shown on the two date buttons of a custom range.
    public var fromText: String
    public var throughText: String
    /// Total paid time: "45:30".
    public var hoursText: String
    /// "£613.26". Nil when the job has no rate: the screen shows hours only.
    public var payText: String?
    public var lines: [TimesheetLine]
    public var rows: [TimesheetRow]
    /// Shown when shift amounts are marked "≈".
    public var roundingNote: String?
    /// True when there is no shift at all in the range.
    public var isEmpty: Bool
}

public struct TimesheetInput: Sendable {
    public var job: JobRecord
    /// The shift that is running now, if any. It is counted up to this minute, like on the Clock screen.
    public var session: ClockSession?
    /// Every finished shift of this job, not just the ones in the range: weekly overtime needs whole weeks.
    public var shifts: [ShiftInput]
    public var mode: TimesheetMode
    public var range: DateRange
    public var now: Date
    public var locale: Locale
    public var hoursStyle: HoursStyle

    public init(
        job: JobRecord,
        session: ClockSession?,
        shifts: [ShiftInput],
        mode: TimesheetMode,
        range: DateRange,
        now: Date,
        locale: Locale,
        hoursStyle: HoursStyle = .clock
    ) {
        self.hoursStyle = hoursStyle
        self.job = job
        self.session = session
        self.shifts = shifts
        self.mode = mode
        self.range = range
        self.now = now
        self.locale = locale
    }
}

extension TimesheetScreenModel {
    /// Days off are listed for ranges up to this long. Longer ranges list only the days worked.
    static let longestRangeWithDaysOff = 31

    public init(_ input: TimesheetInput) {
        let rules = input.job.rules
        let locale = input.locale
        let range = input.range

        func money(_ amount: Decimal) -> String {
            MoneyText.string(amount, currencyCode: rules.currencyCode, locale: locale)
        }
        func hm(_ seconds: Int) -> String {
            input.hoursStyle.text(seconds, locale: locale)
        }

        let running = input.session.flatMap { try? $0.clockOut(at: input.now) }
        let own = input.shifts.filter { $0.jobID == rules.id }
        let all = own + (running.map { [$0] } ?? [])
        let result = PayEngine.calculate(jobs: [rules], shifts: all, range: range, live: Set(running.map { [$0.id] } ?? []))
        let job = result.jobs.first
        let paysMoney = rules.hourlyRate > 0 || all.contains { ($0.rateOverride ?? 0) > 0 }
        let notes = Dictionary(own.map { ($0.id, $0.note) }, uniquingKeysWith: { first, _ in first })

        // Title
        switch input.mode {
        case .week:
            title = "Week of " + TimeText.shortDate(range.from, locale: locale)
        case .payPeriod, .custom:
            title = TimeText.dayMonth(range.from, locale: locale) + " to " + TimeText.dayMonth(range.through, locale: locale)
        }

        fromText = TimeText.dayMonthYear(range.from, locale: locale)
        throughText = TimeText.dayMonthYear(range.through, locale: locale)

        // Totals
        hoursText = hm(result.paidSeconds)
        payText = paysMoney ? money(job?.totalPay ?? 0) : nil

        // How the pay is made up. Every line can be checked with a calculator.
        var made: [TimesheetLine] = []
        if let job {
            let rates = Set(job.shifts.map(\.rate))
            let oneRate = rates.count == 1 ? rates.first : nil
            let plainRegular = job.shifts.allSatisfy { $0.baseMultiplier == 1 }
            let hasOvertime = job.overtimeSeconds + job.doubleSeconds > 0
            for line in job.lines {
                var label: String
                var multiplier: Decimal?
                switch line.category {
                case .regular:
                    label = "Regular " + hm(line.seconds)
                    multiplier = plainRegular ? 1 : nil
                case .overtime:
                    label = "Overtime " + hm(line.seconds)
                    multiplier = rules.otMultiplier
                case .double:
                    label = "Double time " + hm(line.seconds)
                    multiplier = rules.doubleMultiplier
                }
                if paysMoney, let rate = oneRate, rate > 0, let multiplier {
                    label += " × " + money(rate)
                    if multiplier != 1 {
                        label += " × " + multiplier.formatted(.number.locale(locale))
                    }
                }
                if paysMoney {
                    made.append(TimesheetLine(label: label, amount: money(line.amount)))
                } else if hasOvertime {
                    made.append(TimesheetLine(label: label, amount: nil))
                }
            }
            if job.unpaidBreakSeconds >= 60 {
                made.append(TimesheetLine(label: "Unpaid breaks " + hm(job.unpaidBreakSeconds), amount: nil))
            }
        }
        lines = made

        // Rows
        let approximate = job?.shiftAmountsAreApproximate ?? false
        var shiftRows: [TimesheetRow] = (job?.shifts ?? []).map { shift in
            let zone = all.first { $0.id == shift.shiftID }
                .flatMap { TimeZone(identifier: $0.timeZoneID) } ?? TimeZone(identifier: "UTC")!
            let isRunning = shift.shiftID == input.session?.shiftID
            var detail = TimeText.time(shift.start, in: zone, locale: locale) + " to "
                + (isRunning ? "now" : TimeText.time(shift.end, in: zone, locale: locale))
            if shift.endsNextDay { detail += " (+1 day)" }
            if shift.unpaidBreakSeconds >= 60 {
                detail += ", " + TimeText.minutes(shift.unpaidBreakSeconds) + " break"
            }
            let extra = shift.overtimeSeconds + shift.doubleSeconds
            let note = notes[shift.shiftID] ?? ""
            return TimesheetRow(
                id: shift.shiftID.uuidString,
                kind: isRunning ? .running : .shift,
                shiftID: shift.shiftID,
                date: shift.workday,
                dateText: TimeText.shortDate(shift.workday, locale: locale),
                overtimeBadge: extra >= 60 ? "OT " + hm(extra) : nil,
                paidText: hm(shift.paidSeconds),
                detailText: detail,
                isOvernight: shift.endsNextDay,
                payText: paysMoney ? (approximate ? "≈ " : "") + money(shift.pay) : nil,
                noteText: note.isEmpty ? nil : note
            )
        }

        // A shift clocked in this very second has no length yet, so the pay maths skips it. Still list it.
        if let session = input.session, !shiftRows.contains(where: { $0.shiftID == session.shiftID }),
           let zone = TimeZone(identifier: session.timeZoneID) {
            let day = LocalDate(session.start, in: zone)
            if range.contains(day) {
                shiftRows.append(TimesheetRow(
                    id: session.shiftID.uuidString,
                    kind: .running,
                    shiftID: session.shiftID,
                    date: day,
                    dateText: TimeText.shortDate(day, locale: locale),
                    overtimeBadge: nil,
                    paidText: "0:00",
                    detailText: TimeText.time(session.start, in: zone, locale: locale) + " to now",
                    isOvernight: false,
                    payText: paysMoney ? money(0) : nil,
                    noteText: nil
                ))
            }
        }

        isEmpty = shiftRows.isEmpty
        roundingNote = approximate && paysMoney
            ? "≈ Each shift is rounded on its own. The total is the exact figure."
            : nil

        if range.dayCount <= Self.longestRangeWithDaysOff {
            var listed: [TimesheetRow] = []
            var day = range.from
            while day <= range.through {
                let worked = shiftRows.filter { $0.date == day }
                if worked.isEmpty {
                    listed.append(TimesheetRow(
                        id: "off-\(day)",
                        kind: .dayOff,
                        shiftID: nil,
                        date: day,
                        dateText: TimeText.shortDate(day, locale: locale),
                        overtimeBadge: nil,
                        paidText: "Day off",
                        detailText: "",
                        isOvernight: false,
                        payText: nil,
                        noteText: nil
                    ))
                } else {
                    listed.append(contentsOf: worked)
                }
                day = day.adding(days: 1)
            }
            rows = listed
        } else {
            rows = shiftRows
        }
    }
}
