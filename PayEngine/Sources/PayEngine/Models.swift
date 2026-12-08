import Foundation

public enum OvertimeRule: String, Codable, Sendable, CaseIterable {
    case none
    case weekly
    case daily
    case dailyDouble
    case dailyAndWeekly
}

public enum PayPeriodKind: String, Codable, Sendable, CaseIterable {
    case weekly
    case fortnightly
    case fourWeekly
    case monthly
    case semiMonthly
}

/// The pay rules of one job. Each job is treated as a separate employer.
public struct JobRules: Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var hourlyRate: Decimal
    public var currencyCode: String
    /// Calendar weekday the work week starts on: 1 = Sunday … 7 = Saturday.
    public var weekStartsOn: Int
    public var otRule: OvertimeRule
    public var weeklyOTAfterMinutes: Int
    public var dailyOTAfterMinutes: Int
    public var dailyDoubleAfterMinutes: Int
    public var otMultiplier: Decimal
    public var doubleMultiplier: Decimal
    /// Round each clock punch to this many minutes: 0 (off), 1, 5, 6 or 15.
    public var roundingMinutes: Int

    public init(
        id: UUID = UUID(),
        name: String = "My job",
        hourlyRate: Decimal = 0,
        currencyCode: String = "GBP",
        weekStartsOn: Int = 2,
        otRule: OvertimeRule = .none,
        weeklyOTAfterMinutes: Int = 2400,
        dailyOTAfterMinutes: Int = 480,
        dailyDoubleAfterMinutes: Int = 720,
        otMultiplier: Decimal = Decimal(string: "1.5")!,
        doubleMultiplier: Decimal = 2,
        roundingMinutes: Int = 0
    ) {
        self.id = id
        self.name = name
        self.hourlyRate = hourlyRate
        self.currencyCode = currencyCode
        self.weekStartsOn = weekStartsOn
        self.otRule = otRule
        self.weeklyOTAfterMinutes = weeklyOTAfterMinutes
        self.dailyOTAfterMinutes = dailyOTAfterMinutes
        self.dailyDoubleAfterMinutes = dailyDoubleAfterMinutes
        self.otMultiplier = otMultiplier
        self.doubleMultiplier = doubleMultiplier
        self.roundingMinutes = roundingMinutes
    }
}

/// A break taken during a clocked shift.
public struct BreakInput: Hashable, Codable, Sendable {
    public var start: Date
    public var end: Date
    public var isPaid: Bool

    public init(start: Date, end: Date, isPaid: Bool = false) {
        self.start = start
        self.end = end
        self.isPaid = isPaid
    }

    public var seconds: Int {
        max(0, epochSeconds(end) - epochSeconds(start))
    }
}

/// One finished shift, as the engine sees it.
public struct ShiftInput: Hashable, Sendable {
    public var id: UUID
    public var jobID: UUID
    /// Exact moments in time, so clock changes and travel can't corrupt them.
    public var start: Date
    public var end: Date
    /// The zone the shift was worked in. Its date and week are worked out in this zone.
    public var timeZoneID: String
    /// Unpaid break typed in by hand, in minutes.
    public var unpaidBreakMinutes: Int
    /// Breaks recorded with the Start break / End break buttons.
    public var breaks: [BreakInput]
    public var rateOverride: Decimal?
    /// For example 2.0 for a bank holiday. Replaces the normal ×1 for this shift's regular hours.
    public var multiplierOverride: Decimal?
    public var note: String

    public init(
        id: UUID = UUID(),
        jobID: UUID,
        start: Date,
        end: Date,
        timeZoneID: String,
        unpaidBreakMinutes: Int = 0,
        breaks: [BreakInput] = [],
        rateOverride: Decimal? = nil,
        multiplierOverride: Decimal? = nil,
        note: String = ""
    ) {
        self.id = id
        self.jobID = jobID
        self.start = start
        self.end = end
        self.timeZoneID = timeZoneID
        self.unpaidBreakMinutes = unpaidBreakMinutes
        self.breaks = breaks
        self.rateOverride = rateOverride
        self.multiplierOverride = multiplierOverride
        self.note = note
    }
}

public enum ShiftValidationError: Error, Equatable, Sendable {
    case unknownTimeZone
    case endNotAfterStart
    case longerThan24Hours
    case breakLongerThanShift
    case negativeBreak
}

// MARK: - Saving to a file
// Money is written as text ("12.71"), never as a floating-point number, so it can't drift.

func decimalText(_ value: Decimal) -> String {
    NSDecimalNumber(decimal: value).description(withLocale: Locale(identifier: "en_US_POSIX"))
}

struct BadDecimal: Error {}

func decimal(fromText text: String) throws -> Decimal {
    guard let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) else { throw BadDecimal() }
    return value
}

extension JobRules: Codable {
    enum CodingKeys: String, CodingKey {
        case id, name, hourlyRate, currencyCode, weekStartsOn, otRule, weeklyOTAfterMinutes
        case dailyOTAfterMinutes, dailyDoubleAfterMinutes, otMultiplier, doubleMultiplier, roundingMinutes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        hourlyRate = try decimal(fromText: c.decode(String.self, forKey: .hourlyRate))
        currencyCode = try c.decode(String.self, forKey: .currencyCode)
        weekStartsOn = try c.decode(Int.self, forKey: .weekStartsOn)
        otRule = try c.decode(OvertimeRule.self, forKey: .otRule)
        weeklyOTAfterMinutes = try c.decode(Int.self, forKey: .weeklyOTAfterMinutes)
        dailyOTAfterMinutes = try c.decode(Int.self, forKey: .dailyOTAfterMinutes)
        dailyDoubleAfterMinutes = try c.decode(Int.self, forKey: .dailyDoubleAfterMinutes)
        otMultiplier = try decimal(fromText: c.decode(String.self, forKey: .otMultiplier))
        doubleMultiplier = try decimal(fromText: c.decode(String.self, forKey: .doubleMultiplier))
        roundingMinutes = try c.decode(Int.self, forKey: .roundingMinutes)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(decimalText(hourlyRate), forKey: .hourlyRate)
        try c.encode(currencyCode, forKey: .currencyCode)
        try c.encode(weekStartsOn, forKey: .weekStartsOn)
        try c.encode(otRule, forKey: .otRule)
        try c.encode(weeklyOTAfterMinutes, forKey: .weeklyOTAfterMinutes)
        try c.encode(dailyOTAfterMinutes, forKey: .dailyOTAfterMinutes)
        try c.encode(dailyDoubleAfterMinutes, forKey: .dailyDoubleAfterMinutes)
        try c.encode(decimalText(otMultiplier), forKey: .otMultiplier)
        try c.encode(decimalText(doubleMultiplier), forKey: .doubleMultiplier)
        try c.encode(roundingMinutes, forKey: .roundingMinutes)
    }
}

extension ShiftInput: Codable {
    enum CodingKeys: String, CodingKey {
        case id, jobID, start, end, timeZoneID, unpaidBreakMinutes, breaks, rateOverride, multiplierOverride, note
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        jobID = try c.decode(UUID.self, forKey: .jobID)
        start = try c.decode(Date.self, forKey: .start)
        end = try c.decode(Date.self, forKey: .end)
        timeZoneID = try c.decode(String.self, forKey: .timeZoneID)
        unpaidBreakMinutes = try c.decode(Int.self, forKey: .unpaidBreakMinutes)
        breaks = try c.decode([BreakInput].self, forKey: .breaks)
        rateOverride = try c.decodeIfPresent(String.self, forKey: .rateOverride).map(decimal(fromText:))
        multiplierOverride = try c.decodeIfPresent(String.self, forKey: .multiplierOverride).map(decimal(fromText:))
        note = try c.decode(String.self, forKey: .note)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(jobID, forKey: .jobID)
        try c.encode(start, forKey: .start)
        try c.encode(end, forKey: .end)
        try c.encode(timeZoneID, forKey: .timeZoneID)
        try c.encode(unpaidBreakMinutes, forKey: .unpaidBreakMinutes)
        try c.encode(breaks, forKey: .breaks)
        try c.encodeIfPresent(rateOverride.map(decimalText), forKey: .rateOverride)
        try c.encodeIfPresent(multiplierOverride.map(decimalText), forKey: .multiplierOverride)
        try c.encode(note, forKey: .note)
    }
}
