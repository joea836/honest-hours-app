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
        return amount.formatted(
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

/// Clock times and dates as text, following the phone's 12 or 24-hour setting.
public enum TimeText {
    /// "07:58" on a 24-hour phone, "7:58 AM" on a 12-hour one.
    public static func time(_ instant: Date, in timeZone: TimeZone, locale: Locale) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.hour, .minute], from: instant)
        let hour = parts.hour ?? 0
        let minute = two(parts.minute ?? 0)
        switch locale.hourCycle {
        case .zeroToTwentyThree, .oneToTwentyFour:
            return two(hour) + ":" + minute
        default:
            let twelve = hour % 12 == 0 ? 12 : hour % 12
            return "\(twelve):" + minute + (hour < 12 ? " AM" : " PM")
        }
    }

    /// "Mon 7 Dec" (or "Mon, Dec 7" for US phones).
    public static func shortDate(_ instant: Date, in timeZone: TimeZone, locale: Locale) -> String {
        var style = Date.FormatStyle().weekday(.abbreviated).day().month(.abbreviated)
        style.timeZone = timeZone
        style.locale = locale
        return instant.formatted(style)
    }

    public static func shortDate(_ date: LocalDate, locale: Locale) -> String {
        shortDate(noon(of: date), in: utc, locale: locale)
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
