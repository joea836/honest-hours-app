import Foundation

/// Turns what the user typed ("Mon 7 Dec, 22:00") into an exact instant, and handles
/// the two awkward nights a year when the clocks change.
public enum WallClock {

    public enum Resolution: String, Codable, Sendable {
        /// A normal time that happens exactly once.
        case exact
        /// The time doesn't exist (clocks went forward). We used the next valid time.
        case skippedForward
        /// The time happens twice (clocks went back). We used the first one.
        case repeatedFirst
        /// The time happens twice (clocks went back). We used the second one.
        case repeatedSecond
    }

    public struct Resolved: Hashable, Sendable {
        public var instant: Date
        public var resolution: Resolution
    }

    /// - Parameters:
    ///   - minuteOfDay: 0…1439 (00:00 is 0, 12:00 noon is 720).
    ///   - preferSecondOccurrence: on fall-back night, pick the second 01:30 instead of the first.
    public static func instant(
        on date: LocalDate,
        minuteOfDay: Int,
        in timeZone: TimeZone,
        preferSecondOccurrence: Bool = false
    ) -> Resolved {
        let wall = date.dayNumber * 86_400 + minuteOfDay * 60
        let offsetBefore = timeZone.secondsFromGMT(for: dateFromEpoch(wall - 86_400))
        let offsetAfter = timeZone.secondsFromGMT(for: dateFromEpoch(wall + 86_400))

        var candidates: [Int] = []
        for offset in Set([offsetBefore, offsetAfter]) {
            let t = wall - offset
            if timeZone.secondsFromGMT(for: dateFromEpoch(t)) == offset {
                candidates.append(t)
            }
        }
        candidates.sort()

        if candidates.count >= 2 {
            return preferSecondOccurrence
                ? Resolved(instant: dateFromEpoch(candidates[1]), resolution: .repeatedSecond)
                : Resolved(instant: dateFromEpoch(candidates[0]), resolution: .repeatedFirst)
        }
        if let only = candidates.first {
            return Resolved(instant: dateFromEpoch(only), resolution: .exact)
        }

        // The time falls in the gap. Find the moment the clocks changed: that is the next valid time.
        var low = wall - max(offsetBefore, offsetAfter)   // before the change
        var high = wall - min(offsetBefore, offsetAfter)  // after the change
        let offsetAtLow = timeZone.secondsFromGMT(for: dateFromEpoch(low))
        while high - low > 1 {
            let mid = low + (high - low) / 2
            if timeZone.secondsFromGMT(for: dateFromEpoch(mid)) == offsetAtLow {
                low = mid
            } else {
                high = mid
            }
        }
        return Resolved(instant: dateFromEpoch(high), resolution: .skippedForward)
    }

    public struct ResolvedShift: Hashable, Sendable {
        public var start: Date
        public var end: Date
        /// True when the shift finishes on the day after it starts. The editor shows "(+1 day)".
        public var endsNextDay: Bool
        public var startResolution: Resolution
        public var endResolution: Resolution
    }

    /// Builds a shift from a date plus start and end times. If the end time is the same as
    /// or earlier than the start time, the shift ends the next day (an overnight shift).
    /// Pass `endDate` when the user has picked the end date themselves.
    public static func shift(
        on date: LocalDate,
        startMinute: Int,
        endMinute: Int,
        endDate: LocalDate? = nil,
        in timeZone: TimeZone,
        preferSecondStart: Bool = false,
        preferSecondEnd: Bool = false
    ) -> ResolvedShift {
        let finishDate = endDate ?? (endMinute <= startMinute ? date.adding(days: 1) : date)
        let start = instant(on: date, minuteOfDay: startMinute, in: timeZone, preferSecondOccurrence: preferSecondStart)
        let end = instant(on: finishDate, minuteOfDay: endMinute, in: timeZone, preferSecondOccurrence: preferSecondEnd)
        return ResolvedShift(
            start: start.instant,
            end: end.instant,
            endsNextDay: finishDate > date,
            startResolution: start.resolution,
            endResolution: end.resolution
        )
    }

    /// Reads a typed time. Accepts 24-hour ("17:30", "0730") and 12-hour ("8:30 AM", "12:00 am", "5pm").
    /// Returns the minute of the day, or nil if it isn't a time.
    /// 12:00 AM is midnight (0) and 12:00 PM is noon (720).
    public static func parseTime(_ text: String) -> Int? {
        var s = text.trimmingCharacters(in: .whitespaces).lowercased()
        s = s.replacingOccurrences(of: ".", with: "")
        var meridiem: String?
        for suffix in ["am", "pm"] where s.hasSuffix(suffix) {
            meridiem = suffix
            s = String(s.dropLast(2)).trimmingCharacters(in: .whitespaces)
        }
        var hour: Int
        var minute: Int
        if s.contains(":") {
            let parts = s.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return nil }
            hour = h
            minute = m
        } else if s.count >= 3, s.count <= 4, let value = Int(s) {
            hour = value / 100
            minute = value % 100
        } else if let h = Int(s) {
            hour = h
            minute = 0
        } else {
            return nil
        }
        guard minute >= 0, minute < 60 else { return nil }
        if let meridiem {
            guard hour >= 1, hour <= 12 else { return nil }
            if hour == 12 { hour = 0 }
            if meridiem == "pm" { hour += 12 }
        }
        guard hour >= 0, hour < 24 else { return nil }
        return hour * 60 + minute
    }
}
