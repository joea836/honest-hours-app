import Foundation
import PayEngine

/// A sum of money split for display: the big part ("£409") and the small part (".90").
public struct MoneyParts: Hashable, Sendable {
    public var whole: String
    public var fraction: String

    public init(whole: String, fraction: String) {
        self.whole = whole
        self.fraction = fraction
    }

    public var joined: String { whole + fraction }
}

/// Money as text, in the user's own format (the £ or $ in the right place).
public enum MoneyText {
    public static func string(_ amount: Decimal, currencyCode: String, locale: Locale) -> String {
        let places = Money.minorUnits(for: currencyCode)
        // Round half-up first, the way pay is rounded everywhere else. Left to itself the
        // formatter rounds halves to the even digit, so £19.065 would read £19.06.
        return Money.round(amount, scale: places).formatted(
            .currency(code: currencyCode)
                .precision(.fractionLength(places))
                .locale(locale)
        )
    }

    /// Splits at the decimal point so the pence can be drawn smaller.
    public static func parts(_ amount: Decimal, currencyCode: String, locale: Locale) -> MoneyParts {
        let text = string(amount, currencyCode: currencyCode, locale: locale)
        let separator = locale.decimalSeparator ?? "."
        guard Money.minorUnits(for: currencyCode) > 0,
              let range = text.range(of: separator, options: .backwards) else {
            return MoneyParts(whole: text, fraction: "")
        }
        return MoneyParts(whole: String(text[..<range.lowerBound]), fraction: String(text[range.lowerBound...]))
    }
}

/// How a length of time is written: "7:30" (hours and minutes) or "7.50" (decimal hours).
public enum HoursStyle: String, Sendable, CaseIterable {
    case clock
    case decimal

    /// "8:20", or "8.33" in decimal hours (two places, rounded half-up).
    public func text(_ seconds: Int, locale: Locale) -> String {
        switch self {
        case .clock:
            return HoursFormat.hoursMinutes(seconds)
        case .decimal:
            return HoursFormat.decimalHours(seconds).formatted(
                .number.precision(.fractionLength(2)).grouping(.never).locale(locale)
            )
        }
    }

    /// The name shown in Settings, with an example.
    public func title(locale: Locale) -> String {
        switch self {
        case .clock: "Hours and minutes (" + text(27_000, locale: locale) + ")"
        case .decimal: "Decimal hours (" + text(27_000, locale: locale) + ")"
        }
    }
}

/// Clock times and dates as text, following the phone's 12 or 24-hour setting.
public enum TimeText {
    /// "07:58" on a 24-hour phone, "7:58 AM" on a 12-hour one.
    public static func time(_ instant: Date, in timeZone: TimeZone, locale: Locale) -> String {
        time(minuteOfDay: minuteOfDay(instant, in: timeZone), locale: locale)
    }

    /// The same, from a minute of the day (1320 is "22:00" or "10:00 PM").
    public static func time(minuteOfDay: Int, locale: Locale) -> String {
        let hour = (minuteOfDay / 60) % 24
        let minute = two(minuteOfDay % 60)
        switch locale.hourCycle {
        case .zeroToTwentyThree, .oneToTwentyFour:
            return two(hour) + ":" + minute
        default:
            let twelve = hour % 12 == 0 ? 12 : hour % 12
            return "\(twelve):" + minute + (hour < 12 ? " AM" : " PM")
        }
    }

    /// Minutes since midnight on the local clock (seconds dropped).
    public static func minuteOfDay(_ instant: Date, in timeZone: TimeZone) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.hour, .minute], from: instant)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    /// "Mon 7 Dec" (or "Mon Dec 7" for US phones). Built from two parts so it reads the same on every system.
    public static func shortDate(_ instant: Date, in timeZone: TimeZone, locale: Locale) -> String {
        var weekday = Date.FormatStyle().weekday(.abbreviated)
        weekday.timeZone = timeZone
        weekday.locale = locale
        var dayMonth = Date.FormatStyle().day().month(.abbreviated)
        dayMonth.timeZone = timeZone
        dayMonth.locale = locale
        return instant.formatted(weekday) + " " + instant.formatted(dayMonth)
    }

    public static func shortDate(_ date: LocalDate, locale: Locale) -> String {
        shortDate(noon(of: date), in: utc, locale: locale)
    }

    /// "Mon"
    public static func weekday(_ date: LocalDate, locale: Locale) -> String {
        var style = Date.FormatStyle().weekday(.abbreviated)
        style.timeZone = utc
        style.locale = locale
        return noon(of: date).formatted(style)
    }

    /// "7 Dec" (or "Dec 7" for US phones).
    public static func dayMonth(_ date: LocalDate, locale: Locale) -> String {
        var style = Date.FormatStyle().day().month(.abbreviated)
        style.timeZone = utc
        style.locale = locale
        return noon(of: date).formatted(style)
    }

    /// "7 Dec 2026" (or "Dec 7, 2026" for US phones).
    public static func dayMonthYear(_ date: LocalDate, locale: Locale) -> String {
        var style = Date.FormatStyle().day().month(.abbreviated).year()
        style.timeZone = utc
        style.locale = locale
        return noon(of: date).formatted(style)
    }

    /// "04:12" and ":09" for a running timer.
    public static func timer(_ seconds: Int) -> (main: String, seconds: String) {
        let total = max(0, seconds)
        return (two(total / 3600) + ":" + two((total % 3600) / 60), ":" + two(total % 60))
    }

    /// "30 min" or "1 h 5 min".
    public static func minutes(_ seconds: Int) -> String {
        let minutes = max(0, seconds) / 60
        if minutes < 60 { return "\(minutes) min" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(rest) min"
    }

    private static let utc = TimeZone(identifier: "UTC")!

    private static func noon(of date: LocalDate) -> Date {
        Date(timeIntervalSince1970: TimeInterval(date.dayNumber * 86_400 + 43_200))
    }

    private static func two(_ value: Int) -> String {
        value < 10 ? "0\(value)" : "\(value)"
    }
}

/// Reading an hourly rate the user typed.
public enum RateText {
    /// "12.71" or "12,71" as a number. Nil if it is empty, not a number, zero or absurdly large.
    public static func parse(_ typed: String) -> Decimal? {
        let text = typed
            .trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: ",", with: ".")
        let dots = text.filter { $0 == "." }.count
        guard !text.isEmpty, dots <= 1, text.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }) else {
            return nil
        }
        guard let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")),
              value > 0, value < 100_000 else {
            return nil
        }
        return value
    }
}
