import Foundation

public enum PayCategory: String, Codable, Sendable, CaseIterable {
    case regular
    case overtime
    case double
}

/// The worked-out result for one shift.
public struct ShiftResult: Hashable, Sendable {
    public var shiftID: UUID
    public var jobID: UUID
    /// The calendar date the shift belongs to (the local date it started).
    public var workday: LocalDate
    /// Start and end after punch rounding (the same as typed when rounding is off).
    public var start: Date
    public var end: Date
    public var wasRounded: Bool
    public var endsNextDay: Bool
    public var workedSeconds: Int
    public var unpaidBreakSeconds: Int
    public var paidSeconds: Int
    public var regularSeconds: Int
    public var overtimeSeconds: Int
    public var doubleSeconds: Int
    /// The hourly rate used for this shift (its own override, or the job's rate).
    public var rate: Decimal
    /// The multiplier used for this shift's regular hours (1 unless overridden).
    public var baseMultiplier: Decimal
    /// Pay before rounding to pennies or cents.
    public var exactPay: Decimal
    /// Pay rounded once, half-up, to the currency's smallest unit.
    public var pay: Decimal
}

/// One line of a pay summary, for example "Overtime 5:00 = $150.00".
public struct PayLine: Hashable, Sendable {
    public var jobID: UUID
    public var category: PayCategory
    public var seconds: Int
    public var amount: Decimal
}

public struct JobPeriodResult: Hashable, Sendable {
    public var jobID: UUID
    public var currencyCode: String
    public var shifts: [ShiftResult]
    public var lines: [PayLine]
    public var regularSeconds: Int
    public var overtimeSeconds: Int
    public var doubleSeconds: Int
    public var unpaidBreakSeconds: Int
    public var paidSeconds: Int
    /// Always equal to the sum of `lines`, so a timesheet adds up to the penny.
    public var totalPay: Decimal
    /// False when no rate has been set: show hours only, never "£0.00".
    public var showsPay: Bool
    /// True when the per-shift amounts don't add up exactly to `totalPay` because of penny rounding.
    /// The screen then marks shift amounts with "≈".
    public var shiftAmountsAreApproximate: Bool
}

public struct PeriodResult: Hashable, Sendable {
    public var range: DateRange
    public var jobs: [JobPeriodResult]
    /// Shifts that broke a rule (for example a break longer than the shift) and were left out.
    public var invalidShiftIDs: [UUID]
    public var paidSeconds: Int
    public var regularSeconds: Int
    public var overtimeSeconds: Int
    public var doubleSeconds: Int
    public var unpaidBreakSeconds: Int
    /// Total pay per currency. Jobs in different currencies are never added together.
    public var payByCurrency: [String: Decimal]

    /// The total when every job uses the same currency; nil if currencies are mixed or no pay is shown.
    public var totalPay: Decimal? {
        payByCurrency.count == 1 ? payByCurrency.values.first : nil
    }
}

public enum PayEngine {

    // MARK: - One shift

    /// Checks a shift can be saved. Throws the first problem found.
    public static func validate(_ shift: ShiftInput, roundingMinutes: Int = 0) throws {
        _ = try measure(shift, roundingMinutes: roundingMinutes)
    }

    struct Measured {
        var start: Date
        var end: Date
        var wasRounded: Bool
        var workday: LocalDate
        var endsNextDay: Bool
        var workedSeconds: Int
        var unpaidBreakSeconds: Int
        var paidSeconds: Int
    }

    /// A finished shift counts whole minutes: from the minute it started to the minute it ended,
    /// exactly as those times are shown. That way every row of a timesheet adds up to its total.
    /// A shift that is still running (`isLive`) counts to the second, so the clock can tick.
    static func measure(_ shift: ShiftInput, roundingMinutes: Int, isLive: Bool = false) throws -> Measured {
        guard let zone = TimeZone(identifier: shift.timeZoneID) else { throw ShiftValidationError.unknownTimeZone }
        guard shift.unpaidBreakMinutes >= 0 else { throw ShiftValidationError.negativeBreak }

        let punchedStart = isLive ? shift.start : wholeMinute(shift.start)
        let punchedEnd = isLive ? shift.end : wholeMinute(shift.end)
        let start = roundPunch(punchedStart, toMinutes: roundingMinutes, in: zone)
        let end = roundPunch(punchedEnd, toMinutes: roundingMinutes, in: zone)
        let worked = epochSeconds(end) - epochSeconds(start)
        // The times as given must run forwards. A shift under a minute long (or one that rounding
        // shrinks to nothing) is kept, with no time on it, so it can always be seen and removed.
        guard epochSeconds(shift.end) > epochSeconds(shift.start), worked >= 0 else {
            throw ShiftValidationError.endNotAfterStart
        }
        guard worked <= 86_400 else { throw ShiftValidationError.longerThan24Hours }

        let clockedUnpaid = shift.breaks.filter { !$0.isPaid }.reduce(0) { total, taken in
            guard !isLive else { return total + taken.seconds }
            return total + max(0, epochSeconds(wholeMinute(taken.end)) - epochSeconds(wholeMinute(taken.start)))
        }
        let unpaid = shift.unpaidBreakMinutes * 60 + clockedUnpaid
        guard unpaid <= worked else { throw ShiftValidationError.breakLongerThanShift }

        let workday = LocalDate(start, in: zone)
        return Measured(
            start: start,
            end: end,
            wasRounded: start != punchedStart || end != punchedEnd,
            workday: workday,
            endsNextDay: LocalDate(end, in: zone) > workday,
            workedSeconds: worked,
            unpaidBreakSeconds: unpaid,
            paidSeconds: worked - unpaid
        )
    }

    /// The start of the minute an instant falls in: 08:07:40 → 08:07:00.
    static func wholeMinute(_ instant: Date) -> Date {
        let seconds = epochSeconds(instant)
        let floored = floorDiv(seconds, 60) * 60
        if floored == seconds, instant.timeIntervalSince1970 == TimeInterval(seconds) {
            return instant
        }
        return dateFromEpoch(floored)
    }

    /// Rounds a clock punch to the nearest N minutes on the local wall clock. Exact halves round up.
    public static func roundPunch(_ instant: Date, toMinutes minutes: Int, in zone: TimeZone) -> Date {
        guard minutes > 0 else { return instant }
        let step = minutes * 60
        let offset = zone.secondsFromGMT(for: instant)
        let local = epochSeconds(instant) + offset
        let below = floorDiv(local, step) * step
        let remainder = local - below
        let rounded = remainder * 2 >= step ? below + step : below
        if rounded == local, instant.timeIntervalSince1970 == TimeInterval(epochSeconds(instant)) {
            return instant
        }
        return dateFromEpoch(rounded - offset)
    }

    // MARK: - A period

    /// Works out hours and pay for every job over a range of dates.
    ///
    /// Pass every shift you have for the weeks the range touches, not just the shifts inside the
    /// range: weekly overtime needs the whole work week to be right. Only shifts whose workday is
    /// inside the range are included in the result.
    ///
    /// `live` names the shifts that are still running. They are counted to the second; every
    /// other shift counts whole minutes.
    public static func calculate(
        jobs: [JobRules],
        shifts: [ShiftInput],
        range: DateRange,
        live: Set<UUID> = []
    ) -> PeriodResult {
        var invalid: [UUID] = []
        var jobResults: [JobPeriodResult] = []

        for job in jobs {
            let own = shifts.filter { $0.jobID == job.id }
            guard !own.isEmpty else { continue }
            let classified = classify(own, job: job, live: live, invalid: &invalid)
            let inRange = classified.filter { range.contains($0.workday) }
            guard !inRange.isEmpty else { continue }
            jobResults.append(summarise(inRange, job: job))
        }

        let knownJobs = Set(jobs.map(\.id))
        invalid.append(contentsOf: shifts.filter { !knownJobs.contains($0.jobID) }.map(\.id))

        var payByCurrency: [String: Decimal] = [:]
        for result in jobResults where result.showsPay {
            payByCurrency[result.currencyCode, default: 0] += result.totalPay
        }
        return PeriodResult(
            range: range,
            jobs: jobResults,
            invalidShiftIDs: invalid,
            paidSeconds: jobResults.reduce(0) { $0 + $1.paidSeconds },
            regularSeconds: jobResults.reduce(0) { $0 + $1.regularSeconds },
            overtimeSeconds: jobResults.reduce(0) { $0 + $1.overtimeSeconds },
            doubleSeconds: jobResults.reduce(0) { $0 + $1.doubleSeconds },
            unpaidBreakSeconds: jobResults.reduce(0) { $0 + $1.unpaidBreakSeconds },
            payByCurrency: payByCurrency
        )
    }

    /// Splits each shift of one job into regular, overtime and double time, and prices it.
    static func classify(
        _ shifts: [ShiftInput],
        job: JobRules,
        live: Set<UUID> = [],
        invalid: inout [UUID]
    ) -> [ShiftResult] {
        struct Working {
            var input: ShiftInput
            var m: Measured
            var regular = 0
            var overtime = 0
            var double = 0
        }

        var items: [Working] = []
        for shift in shifts {
            do {
                let m = try measure(shift, roundingMinutes: job.roundingMinutes, isLive: live.contains(shift.id))
                items.append(Working(input: shift, m: m, regular: m.paidSeconds))
            } catch {
                invalid.append(shift.id)
            }
        }
        // Time order, with the id as a tie-break so results never depend on the order shifts arrive in.
        items.sort { ($0.m.start, $0.input.id.uuidString) < ($1.m.start, $1.input.id.uuidString) }

        // Daily overtime: per workday, hours beyond the daily limit become overtime (and, for the
        // daily + double rule only, hours beyond the second limit become double time).
        let usesDaily = job.otRule == .daily || job.otRule == .dailyDouble || job.otRule == .dailyAndWeekly
        if usesDaily {
            let otAfter = job.dailyOTAfterMinutes * 60
            let doubleAfter = job.otRule == .dailyDouble ? max(otAfter, job.dailyDoubleAfterMinutes * 60) : Int.max
            var paidSoFar: [LocalDate: Int] = [:]
            for i in items.indices {
                let before = paidSoFar[items[i].m.workday, default: 0]
                let after = before + items[i].m.paidSeconds
                let regular = max(0, min(after, otAfter) - before)
                let double = doubleAfter == Int.max ? 0 : max(0, after - max(before, doubleAfter))
                items[i].regular = regular
                items[i].double = double
                items[i].overtime = items[i].m.paidSeconds - regular - double
                paidSoFar[items[i].m.workday] = after
            }
        }

        // Weekly overtime: walk each work week in time order adding up REGULAR hours only.
        // Once past the weekly limit, further regular hours become overtime. Because daily
        // overtime hours are not counted again here, nothing is ever counted twice.
        let usesWeekly = job.otRule == .weekly || job.otRule == .dailyAndWeekly
        if usesWeekly {
            let limit = job.weeklyOTAfterMinutes * 60
            var regularSoFar: [LocalDate: Int] = [:]
            for i in items.indices {
                let week = items[i].m.workday.startOfWeek(weekStartsOn: job.weekStartsOn)
                let before = regularSoFar[week, default: 0]
                let allowed = max(0, limit - before)
                let stays = min(items[i].regular, allowed)
                let moved = items[i].regular - stays
                regularSoFar[week] = before + items[i].regular
                items[i].regular = stays
                items[i].overtime += moved
            }
        }

        let scale = Money.minorUnits(for: job.currencyCode)
        return items.map { item in
            let rate = item.input.rateOverride ?? job.hourlyRate
            let base = item.input.multiplierOverride ?? 1
            let exact = Money.pay(seconds: item.regular, rate: rate, multiplier: base)
                + Money.pay(seconds: item.overtime, rate: rate, multiplier: job.otMultiplier)
                + Money.pay(seconds: item.double, rate: rate, multiplier: job.doubleMultiplier)
            return ShiftResult(
                shiftID: item.input.id,
                jobID: job.id,
                workday: item.m.workday,
                start: item.m.start,
                end: item.m.end,
                wasRounded: item.m.wasRounded,
                endsNextDay: item.m.endsNextDay,
                workedSeconds: item.m.workedSeconds,
                unpaidBreakSeconds: item.m.unpaidBreakSeconds,
                paidSeconds: item.m.paidSeconds,
                regularSeconds: item.regular,
                overtimeSeconds: item.overtime,
                doubleSeconds: item.double,
                rate: rate,
                baseMultiplier: base,
                exactPay: exact,
                pay: Money.round(exact, scale: scale)
            )
        }
    }

    static func summarise(_ shifts: [ShiftResult], job: JobRules) -> JobPeriodResult {
        let scale = Money.minorUnits(for: job.currencyCode)
        var seconds: [PayCategory: Int] = [:]
        var exact: [PayCategory: Decimal] = [:]
        for s in shifts {
            seconds[.regular, default: 0] += s.regularSeconds
            seconds[.overtime, default: 0] += s.overtimeSeconds
            seconds[.double, default: 0] += s.doubleSeconds
            exact[.regular, default: 0] += Money.pay(seconds: s.regularSeconds, rate: s.rate, multiplier: s.baseMultiplier)
            exact[.overtime, default: 0] += Money.pay(seconds: s.overtimeSeconds, rate: s.rate, multiplier: job.otMultiplier)
            exact[.double, default: 0] += Money.pay(seconds: s.doubleSeconds, rate: s.rate, multiplier: job.doubleMultiplier)
        }
        // Each line is rounded once. The total is the sum of the rounded lines.
        var lines: [PayLine] = []
        for category in PayCategory.allCases {
            let secs = seconds[category, default: 0]
            if secs == 0 && category != .regular { continue }
            lines.append(PayLine(
                jobID: job.id,
                category: category,
                seconds: secs,
                amount: Money.round(exact[category, default: 0], scale: scale)
            ))
        }
        let total = lines.reduce(Decimal(0)) { $0 + $1.amount }
        let shiftSum = shifts.reduce(Decimal(0)) { $0 + $1.pay }
        let showsPay = job.hourlyRate != 0 || shifts.contains { $0.rate != 0 }
        return JobPeriodResult(
            jobID: job.id,
            currencyCode: job.currencyCode,
            shifts: shifts,
            lines: lines,
            regularSeconds: seconds[.regular, default: 0],
            overtimeSeconds: seconds[.overtime, default: 0],
            doubleSeconds: seconds[.double, default: 0],
            unpaidBreakSeconds: shifts.reduce(0) { $0 + $1.unpaidBreakSeconds },
            paidSeconds: shifts.reduce(0) { $0 + $1.paidSeconds },
            totalPay: total,
            showsPay: showsPay,
            shiftAmountsAreApproximate: shiftSum != total
        )
    }
}

/// Money maths. Always `Decimal`, never floating point.
public enum Money {
    /// seconds × rate ÷ 3600 × multiplier (the same as minutes × rate ÷ 60 × multiplier).
    public static func pay(seconds: Int, rate: Decimal, multiplier: Decimal = 1) -> Decimal {
        guard seconds != 0 else { return 0 }
        return Decimal(seconds) * rate * multiplier / 3600
    }

    /// Rounds half-up (away from zero) to a number of decimal places.
    public static func round(_ value: Decimal, scale: Int) -> Decimal {
        var input = value
        var output = Decimal()
        NSDecimalRound(&output, &input, scale, .plain)
        return output
    }

    /// Decimal places in a currency's smallest unit: 2 for pounds and dollars, 0 for yen.
    public static func minorUnits(for currencyCode: String) -> Int {
        switch currencyCode.uppercased() {
        case "JPY", "KRW", "VND", "CLP", "ISK", "PYG", "UGX", "XAF", "XOF", "XPF", "RWF", "KMF", "GNF", "DJF", "VUV":
            return 0
        case "BHD", "KWD", "OMR", "JOD", "TND", "IQD", "LYD":
            return 3
        default:
            return 2
        }
    }
}

/// Turning seconds into the two ways hours are shown.
public enum HoursFormat {
    /// "8:20" (whole minutes, seconds dropped).
    public static func hoursMinutes(_ seconds: Int) -> String {
        let minutes = seconds / 60
        let m = minutes % 60
        return "\(minutes / 60):" + (m < 10 ? "0\(m)" : "\(m)")
    }

    /// Decimal hours to 2 places, half-up: 8 h 20 min → 8.33.
    public static func decimalHours(_ seconds: Int) -> Decimal {
        Money.round(Decimal(seconds) / 3600, scale: 2)
    }
}
