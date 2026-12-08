import Foundation

/// A calendar date with no time and no time zone ("Mon 7 Dec 2026").
/// Stored as plain year/month/day so it never shifts when the phone changes zone.
public struct LocalDate: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public var year: Int
    public var month: Int
    public var day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// Days since 1 Jan 1970 (can be negative). Used for ordering and date arithmetic.
    public var dayNumber: Int {
        let y = month <= 2 ? year - 1 : year
        let era = floorDiv(y, 400)
        let yoe = y - era * 400
        let mp = (month + 9) % 12
        let doy = (153 * mp + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    public init(dayNumber: Int) {
        let z = dayNumber + 719_468
        let era = floorDiv(z, 146_097)
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        let y = yoe + era * 400 + (m <= 2 ? 1 : 0)
        self.init(year: y, month: m, day: d)
    }

    /// The local calendar date of an instant in a given time zone.
    public init(_ instant: Date, in timeZone: TimeZone) {
        let local = epochSeconds(instant) + timeZone.secondsFromGMT(for: instant)
        self.init(dayNumber: floorDiv(local, 86_400))
    }

    /// Calendar weekday: 1 = Sunday … 7 = Saturday.
    public var weekday: Int {
        floorMod(dayNumber + 4, 7) + 1
    }

    public func adding(days: Int) -> LocalDate {
        LocalDate(dayNumber: dayNumber + days)
    }

    /// First day of the work week containing this date. `weekStartsOn`: 1 = Sunday … 7 = Saturday.
    public func startOfWeek(weekStartsOn: Int) -> LocalDate {
        adding(days: -floorMod(weekday - weekStartsOn, 7))
    }

    public var daysInMonth: Int {
        let next = month == 12 ? LocalDate(year: year + 1, month: 1, day: 1) : LocalDate(year: year, month: month + 1, day: 1)
        return next.dayNumber - LocalDate(year: year, month: month, day: 1).dayNumber
    }

    public static func < (lhs: LocalDate, rhs: LocalDate) -> Bool {
        lhs.dayNumber < rhs.dayNumber
    }

    public var description: String {
        let y = String(year)
        let m = month < 10 ? "0\(month)" : "\(month)"
        let d = day < 10 ? "0\(day)" : "\(day)"
        return "\(y)-\(m)-\(d)"
    }
}

/// An inclusive range of calendar dates.
public struct DateRange: Hashable, Codable, Sendable {
    public var from: LocalDate
    public var through: LocalDate

    public init(from: LocalDate, through: LocalDate) {
        self.from = from
        self.through = through
    }

    public func contains(_ date: LocalDate) -> Bool {
        date >= from && date <= through
    }

    public var dayCount: Int {
        through.dayNumber - from.dayNumber + 1
    }
}

// MARK: - Small integer helpers (Swift's / and % truncate towards zero; these floor).

func floorDiv(_ a: Int, _ b: Int) -> Int {
    let q = a / b
    return (a % b != 0 && (a < 0) != (b < 0)) ? q - 1 : q
}

func floorMod(_ a: Int, _ b: Int) -> Int {
    a - floorDiv(a, b) * b
}

/// Whole seconds since 1970 for an instant.
func epochSeconds(_ date: Date) -> Int {
    Int(date.timeIntervalSince1970.rounded(.down))
}

func dateFromEpoch(_ seconds: Int) -> Date {
    Date(timeIntervalSince1970: TimeInterval(seconds))
}
