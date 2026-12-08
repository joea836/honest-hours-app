// The saved data (SwiftData). Only builds on Apple platforms; the pay maths lives in PayEngine.
//
// iCloud-ready rules, so sync can be added later without a data migration:
// every property has a default or is optional, nothing is marked unique,
// and every relationship is optional with an inverse.
#if canImport(SwiftData)
import Foundation
import SwiftData
import PayEngine

@Model
public final class Job {
    public var id: UUID = UUID()
    public var name: String = "My job"
    public var colourHex: String = "#2E9E5B"
    public var sortIndex: Int = 0
    public var isArchived: Bool = false
    /// Money is stored as text ("12.71") so it can never pick up floating-point error.
    public var hourlyRateText: String = "0"
    public var currencyCode: String = "GBP"
    public var defaultBreakMinutes: Int = 0
    public var defaultStartMinute: Int? = nil
    public var defaultEndMinute: Int? = nil
    public var payPeriodKind: String = "weekly"
    public var payPeriodAnchorYear: Int = 2026
    public var payPeriodAnchorMonth: Int = 1
    public var payPeriodAnchorDay: Int = 5
    public var weekStartsOn: Int = 2
    public var otRule: String = "none"
    public var weeklyOTAfterMinutes: Int = 2400
    public var dailyOTAfterMinutes: Int = 480
    public var dailyDoubleAfterMinutes: Int = 720
    public var otMultiplierText: String = "1.5"
    public var doubleMultiplierText: String = "2"
    public var roundingMinutes: Int = 0
    @Relationship(deleteRule: .cascade, inverse: \Shift.job) public var shifts: [Shift]? = []

    public init() {}
}

@Model
public final class Shift {
    public var id: UUID = UUID()
    public var job: Job? = nil
    public var start: Date = Date.now
    /// Nil while the shift is still running (clocked in).
    public var end: Date? = nil
    public var timeZoneID: String = TimeZone.current.identifier
    public var unpaidBreakMinutes: Int = 0
    @Relationship(deleteRule: .cascade, inverse: \BreakSegment.shift) public var breaks: [BreakSegment]? = []
    public var rateOverrideText: String? = nil
    public var multiplierOverrideText: String? = nil
    public var note: String = ""
    /// "manual" or "clock".
    public var source: String = "manual"
    public var createdAt: Date = Date.now
    public var updatedAt: Date = Date.now

    public init() {}
}

@Model
public final class BreakSegment {
    public var id: UUID = UUID()
    public var shift: Shift? = nil
    public var start: Date = Date.now
    public var end: Date? = nil
    public var isPaid: Bool = false

    public init() {}
}

// MARK: - Saved data → engine inputs

private let posix = Locale(identifier: "en_US_POSIX")

private func decimal(_ text: String?) -> Decimal? {
    guard let text else { return nil }
    return Decimal(string: text, locale: posix)
}

private func text(_ value: Decimal) -> String {
    NSDecimalNumber(decimal: value).description(withLocale: posix)
}

extension Job {
    public var hourlyRate: Decimal {
        get { decimal(hourlyRateText) ?? 0 }
        set { hourlyRateText = text(newValue) }
    }

    public var otMultiplier: Decimal {
        get { decimal(otMultiplierText) ?? Decimal(string: "1.5")! }
        set { otMultiplierText = text(newValue) }
    }

    public var doubleMultiplier: Decimal {
        get { decimal(doubleMultiplierText) ?? 2 }
        set { doubleMultiplierText = text(newValue) }
    }

    public var payPeriodAnchor: LocalDate {
        get { LocalDate(year: payPeriodAnchorYear, month: payPeriodAnchorMonth, day: payPeriodAnchorDay) }
        set {
            payPeriodAnchorYear = newValue.year
            payPeriodAnchorMonth = newValue.month
            payPeriodAnchorDay = newValue.day
        }
    }

    /// The job's pay rules in the form the engine takes.
    public var rules: JobRules {
        JobRules(
            id: id,
            name: name,
            hourlyRate: hourlyRate,
            currencyCode: currencyCode,
            weekStartsOn: weekStartsOn,
            otRule: OvertimeRule(rawValue: otRule) ?? .none,
            weeklyOTAfterMinutes: weeklyOTAfterMinutes,
            dailyOTAfterMinutes: dailyOTAfterMinutes,
            dailyDoubleAfterMinutes: dailyDoubleAfterMinutes,
            otMultiplier: otMultiplier,
            doubleMultiplier: doubleMultiplier,
            roundingMinutes: roundingMinutes
        )
    }

    public var record: JobRecord {
        JobRecord(
            rules: rules,
            colourHex: colourHex,
            sortIndex: sortIndex,
            isArchived: isArchived,
            defaultBreakMinutes: defaultBreakMinutes,
            defaultStartMinute: defaultStartMinute,
            defaultEndMinute: defaultEndMinute,
            payPeriodKind: PayPeriodKind(rawValue: payPeriodKind) ?? .weekly,
            payPeriodAnchor: payPeriodAnchor
        )
    }

    /// Copies a record (for example from a backup file) onto this job.
    public func apply(_ record: JobRecord) {
        id = record.rules.id
        name = record.rules.name
        hourlyRate = record.rules.hourlyRate
        currencyCode = record.rules.currencyCode
        weekStartsOn = record.rules.weekStartsOn
        otRule = record.rules.otRule.rawValue
        weeklyOTAfterMinutes = record.rules.weeklyOTAfterMinutes
        dailyOTAfterMinutes = record.rules.dailyOTAfterMinutes
        dailyDoubleAfterMinutes = record.rules.dailyDoubleAfterMinutes
        otMultiplier = record.rules.otMultiplier
        doubleMultiplier = record.rules.doubleMultiplier
        roundingMinutes = record.rules.roundingMinutes
        colourHex = record.colourHex
        sortIndex = record.sortIndex
        isArchived = record.isArchived
        defaultBreakMinutes = record.defaultBreakMinutes
        defaultStartMinute = record.defaultStartMinute
        defaultEndMinute = record.defaultEndMinute
        payPeriodKind = record.payPeriodKind.rawValue
        payPeriodAnchor = record.payPeriodAnchor
    }
}

extension Shift {
    public var rateOverride: Decimal? {
        get { decimal(rateOverrideText) }
        set { rateOverrideText = newValue.map(text) }
    }

    public var multiplierOverride: Decimal? {
        get { decimal(multiplierOverrideText) }
        set { multiplierOverrideText = newValue.map(text) }
    }

    /// The shift in the form the engine takes. Nil while it is still running or has no job.
    public var engineInput: ShiftInput? {
        guard let end, let job else { return nil }
        let finishedBreaks: [BreakInput] = (breaks ?? []).compactMap { segment in
            guard let segmentEnd = segment.end else { return nil }
            return BreakInput(start: segment.start, end: segmentEnd, isPaid: segment.isPaid)
        }
        return ShiftInput(
            id: id,
            jobID: job.id,
            start: start,
            end: end,
            timeZoneID: timeZoneID,
            unpaidBreakMinutes: unpaidBreakMinutes,
            breaks: finishedBreaks.sorted { $0.start < $1.start },
            rateOverride: rateOverride,
            multiplierOverride: multiplierOverride,
            note: note
        )
    }

    /// Copies an engine shift (for example from a backup file or a clock-out) onto this shift.
    public func apply(_ input: ShiftInput, job: Job, context: ModelContext) {
        id = input.id
        self.job = job
        start = input.start
        end = input.end
        timeZoneID = input.timeZoneID
        unpaidBreakMinutes = input.unpaidBreakMinutes
        rateOverride = input.rateOverride
        multiplierOverride = input.multiplierOverride
        note = input.note
        updatedAt = Date.now
        for old in breaks ?? [] { context.delete(old) }
        var fresh: [BreakSegment] = []
        for item in input.breaks {
            let segment = BreakSegment()
            segment.start = item.start
            segment.end = item.end
            segment.isPaid = item.isPaid
            segment.shift = self
            context.insert(segment)
            fresh.append(segment)
        }
        breaks = fresh
    }
}
#endif
