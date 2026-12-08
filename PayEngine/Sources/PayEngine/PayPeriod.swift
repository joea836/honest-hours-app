import Foundation

public enum PayPeriod {
    /// The pay period that contains a date.
    /// - Parameters:
    ///   - anchor: the first day of any known period. Used by fortnightly and four-weekly pay.
    ///   - weekStartsOn: 1 = Sunday … 7 = Saturday. Used by weekly pay.
    public static func containing(
        _ date: LocalDate,
        kind: PayPeriodKind,
        anchor: LocalDate,
        weekStartsOn: Int
    ) -> DateRange {
        switch kind {
        case .weekly:
            let start = date.startOfWeek(weekStartsOn: weekStartsOn)
            return DateRange(from: start, through: start.adding(days: 6))
        case .fortnightly:
            return cycle(date, anchor: anchor, length: 14)
        case .fourWeekly:
            return cycle(date, anchor: anchor, length: 28)
        case .monthly:
            return DateRange(
                from: LocalDate(year: date.year, month: date.month, day: 1),
                through: LocalDate(year: date.year, month: date.month, day: date.daysInMonth)
            )
        case .semiMonthly:
            if date.day <= 15 {
                return DateRange(
                    from: LocalDate(year: date.year, month: date.month, day: 1),
                    through: LocalDate(year: date.year, month: date.month, day: 15)
                )
            }
            return DateRange(
                from: LocalDate(year: date.year, month: date.month, day: 16),
                through: LocalDate(year: date.year, month: date.month, day: date.daysInMonth)
            )
        }
    }

    /// The period just before or after a given one.
    public static func neighbour(
        of range: DateRange,
        forward: Bool,
        kind: PayPeriodKind,
        anchor: LocalDate,
        weekStartsOn: Int
    ) -> DateRange {
        let probe = forward ? range.through.adding(days: 1) : range.from.adding(days: -1)
        return containing(probe, kind: kind, anchor: anchor, weekStartsOn: weekStartsOn)
    }

    /// The range of dates the engine needs shifts for, so weekly overtime is right at the edges:
    /// the period widened out to whole work weeks.
    public static func weeksCovering(_ range: DateRange, weekStartsOn: Int) -> DateRange {
        DateRange(
            from: range.from.startOfWeek(weekStartsOn: weekStartsOn),
            through: range.through.startOfWeek(weekStartsOn: weekStartsOn).adding(days: 6)
        )
    }

    private static func cycle(_ date: LocalDate, anchor: LocalDate, length: Int) -> DateRange {
        let index = floorDiv(date.dayNumber - anchor.dayNumber, length)
        let start = anchor.adding(days: index * length)
        return DateRange(from: start, through: start.adding(days: length - 1))
    }
}
