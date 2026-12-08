import Foundation
import PayEngine

/// Everything the Clock screen shows, worked out from the saved data and the current time.
/// Pure maths and text, no SwiftUI, so every line on the screen can be unit tested.
public struct ClockScreenModel: Hashable, Sendable {
    public enum Status: String, Sendable {
        case offShift
        case onShift
        case onBreak
    }

    public var status: Status
    public var jobName: String
    public var jobColour: JobColour
    /// Today's date: "Mon 7 Dec".
    public var dateText: String
    /// False when the hourly rate is 0: the screen shows hours only, never "£0.00".
    public var showsPay: Bool

    // On shift
    /// "On shift since 07:58" or "On break since 12:10".
    public var statusLine: String
    /// Time since clocking in, or time on the break while on one.
    public var timerMain: String
    public var timerSeconds: String
    public var earnedThisShift: String?
    /// "£12.71 an hour"
    public var rateLine: String?
    /// "30 min break off" or "No break taken"
    public var breakLine: String
    /// Paid time so far this shift: "3:42".
    public var paidThisShift: String

    // This week
    /// "32:15 of 40:00" when weekly overtime is on, otherwise "32:15".
    public var weekHours: String
    /// Just the paid time this week: "32:15".
    public var weekPaidHours: String
    public var weekPay: MoneyParts?
    /// 0…1 towards the weekly overtime point. Nil when the job has no weekly overtime.
    public var weekProgress: Double?
    /// "7:44 until overtime starts" or "5:30 of overtime this week".
    public var overtimeLine: String?

    // Pay period (hidden for weekly pay, where it is the same as the week)
    /// "Pay period ends Sun 13 Dec"
    public var periodLine: String?
    /// "£918.33 so far" or "72:15 so far"
    public var periodTotal: String?

    /// "Last shift Fri 4 Dec: 7:30 paid, £95.33"
    public var lastShiftLine: String?
    /// The same shift without its date, for the "Shift saved" message: "7:30 paid, £95.33"
    public var lastShiftSummary: String?
}

public struct ClockScreenInput: Sendable {
    public var job: JobRecord
    /// The shift that is running now, if any.
    public var session: ClockSession?
    /// Every finished shift of this job.
    public var shifts: [ShiftInput]
    public var now: Date
    /// The phone's time zone. A running shift keeps the zone it started in.
    public var timeZone: TimeZone
    public var locale: Locale
    /// "7:30" or "7.50". The running timer always counts in hours, minutes and seconds.
    public var hoursStyle: HoursStyle

    public init(
        job: JobRecord,
        session: ClockSession?,
        shifts: [ShiftInput],
        now: Date,
        timeZone: TimeZone,
        locale: Locale,
        hoursStyle: HoursStyle = .clock
    ) {
        self.hoursStyle = hoursStyle
        self.job = job
        self.session = session
        self.shifts = shifts
        self.now = now
        self.timeZone = timeZone
        self.locale = locale
    }
}

extension ClockScreenModel {
    public init(_ input: ClockScreenInput) {
        let rules = input.job.rules
        let locale = input.locale
        let code = rules.currencyCode
        func hm(_ seconds: Int) -> String {
            input.hoursStyle.text(seconds, locale: locale)
        }
        let session = input.session
        let zone = session.flatMap { TimeZone(identifier: $0.timeZoneID) } ?? input.timeZone

        func money(_ amount: Decimal) -> String {
            MoneyText.string(amount, currencyCode: code, locale: locale)
        }

        // The running shift, treated as if it ended this second, so the totals include it.
        let running = session.flatMap { try? $0.clockOut(at: input.now) }
        let own = input.shifts.filter { $0.jobID == rules.id }
        let all = own + (running.map { [$0] } ?? [])

        let today = LocalDate(input.now, in: zone)
        let anchorDay = session.map { LocalDate($0.start, in: zone) } ?? today
        let weekStart = anchorDay.startOfWeek(weekStartsOn: rules.weekStartsOn)
        let week = DateRange(from: weekStart, through: weekStart.adding(days: 6))
        // The running shift counts to the second so the clock ticks. Finished shifts count whole minutes.
        let liveIDs = Set(running.map { [$0.id] } ?? [])
        let weekResult = PayEngine.calculate(jobs: [rules], shifts: all, range: week, live: liveIDs)
        let weekJob = weekResult.jobs.first
        let paysMoney = rules.hourlyRate > 0 || all.contains { ($0.rateOverride ?? 0) > 0 }

        jobName = rules.name
        jobColour = JobColour(hex: input.job.colourHex)
        dateText = TimeText.shortDate(input.now, in: zone, locale: locale)
        showsPay = paysMoney

        // On shift
        if let session {
            status = session.isOnBreak ? .onBreak : .onShift
            if let breakStart = session.openBreakStart {
                statusLine = "On break since " + TimeText.time(breakStart, in: zone, locale: locale)
                let timer = TimeText.timer(Int(input.now.timeIntervalSince(breakStart)))
                timerMain = timer.main
                timerSeconds = timer.seconds
            } else {
                statusLine = "On shift since " + TimeText.time(session.start, in: zone, locale: locale)
                let timer = TimeText.timer(session.elapsedSeconds(at: input.now))
                timerMain = timer.main
                timerSeconds = timer.seconds
            }
            let breakSeconds = session.unpaidBreakSeconds(at: input.now)
            breakLine = breakSeconds >= 60 ? TimeText.minutes(breakSeconds) + " break off" : "No break taken"
            paidThisShift = hm(session.paidSeconds(at: input.now))
            let live = weekJob?.shifts.first { $0.shiftID == session.shiftID }
            earnedThisShift = paysMoney ? money(live?.pay ?? 0) : nil
        } else {
            status = .offShift
            statusLine = "Not clocked in"
            timerMain = "00:00"
            timerSeconds = ":00"
            breakLine = ""
            paidThisShift = "0:00"
            earnedThisShift = nil
        }
        rateLine = rules.hourlyRate > 0 ? money(rules.hourlyRate) + " an hour" : nil

        // This week
        let weekPaid = weekResult.paidSeconds
        weekPaidHours = hm(weekPaid)
        let hasWeeklyOvertime = rules.otRule == .weekly || rules.otRule == .dailyAndWeekly
        let overtime = weekResult.overtimeSeconds + weekResult.doubleSeconds
        if hasWeeklyOvertime, rules.weeklyOTAfterMinutes > 0 {
            let limit = rules.weeklyOTAfterMinutes * 60
            weekHours = hm(weekPaid) + " of " + hm(limit)
            weekProgress = min(1, Double(weekResult.regularSeconds) / Double(limit))
            if overtime > 0 {
                overtimeLine = hm(overtime) + " of overtime this week"
            } else {
                let left = max(0, limit - weekResult.regularSeconds)
                overtimeLine = hm(left) + " until overtime starts"
            }
        } else {
            weekHours = hm(weekPaid)
            weekProgress = nil
            overtimeLine = overtime > 0 ? hm(overtime) + " of overtime this week" : nil
        }
        weekPay = paysMoney
            ? MoneyText.parts(weekJob?.totalPay ?? 0, currencyCode: code, locale: locale)
            : nil

        // Pay period
        if input.job.payPeriodKind == .weekly {
            periodLine = nil
            periodTotal = nil
        } else {
            let period = PayPeriod.containing(
                today,
                kind: input.job.payPeriodKind,
                anchor: input.job.payPeriodAnchor,
                weekStartsOn: rules.weekStartsOn
            )
            let periodResult = PayEngine.calculate(jobs: [rules], shifts: all, range: period, live: liveIDs)
            periodLine = "Pay period ends " + TimeText.shortDate(period.through, locale: locale)
            if paysMoney {
                periodTotal = money(periodResult.jobs.first?.totalPay ?? 0) + " so far"
            } else {
                periodTotal = hm(periodResult.paidSeconds) + " so far"
            }
        }

        // Last finished shift
        if let last = own.max(by: { $0.start < $1.start }),
           let lastZone = TimeZone(identifier: last.timeZoneID) {
            let lastDay = LocalDate(last.start, in: lastZone)
            let lastWeekStart = lastDay.startOfWeek(weekStartsOn: rules.weekStartsOn)
            let lastWeek = DateRange(from: lastWeekStart, through: lastWeekStart.adding(days: 6))
            let lastResult = PayEngine.calculate(jobs: [rules], shifts: own, range: lastWeek)
            if let row = lastResult.jobs.first?.shifts.first(where: { $0.shiftID == last.id }) {
                var summary = hm(row.paidSeconds) + " paid"
                if paysMoney { summary += ", " + money(row.pay) }
                lastShiftLine = "Last shift " + TimeText.shortDate(lastDay, locale: locale) + ": " + summary
                lastShiftSummary = summary
            } else {
                lastShiftLine = nil
                lastShiftSummary = nil
            }
        } else {
            lastShiftLine = nil
            lastShiftSummary = nil
        }
    }
}
