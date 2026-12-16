import Foundation
import Testing
import PayEngine
@testable import ScreenModels

private let london = TimeZone(identifier: "Europe/London")!
private let uk = Locale(identifier: "en_GB")
private let us = Locale(identifier: "en_US")

private func D(_ text: String) -> Decimal { Decimal(string: text)! }

private func at(_ date: LocalDate, _ time: String, seconds: Int = 0) -> Date {
    WallClock.instant(on: date, minuteOfDay: WallClock.parseTime(time)!, in: london).instant
        .addingTimeInterval(TimeInterval(seconds))
}

private func shift(_ job: JobRules, _ date: LocalDate, _ start: String, _ end: String, breakMinutes: Int = 0) -> ShiftInput {
    let resolved = WallClock.shift(
        on: date,
        startMinute: WallClock.parseTime(start)!,
        endMinute: WallClock.parseTime(end)!,
        in: london
    )
    return ShiftInput(
        jobID: job.id,
        start: resolved.start,
        end: resolved.end,
        timeZoneID: london.identifier,
        unpaidBreakMinutes: breakMinutes
    )
}

/// The week used in the designs: a warehouse job at £12.71, overtime after 40 hours,
/// paid every two weeks, with it now being Fri 11 Dec 2026 at 12:10:09.
private struct Warehouse {
    let rules = JobRules(name: "Warehouse", hourlyRate: D("12.71"), otRule: .weekly)
    let mon = LocalDate(year: 2026, month: 12, day: 7)
    var fri: LocalDate { mon.adding(days: 4) }
    var now: Date { at(fri, "12:10", seconds: 9) }

    var record: JobRecord {
        JobRecord(rules: rules, payPeriodKind: .fortnightly, payPeriodAnchor: LocalDate(year: 2026, month: 11, day: 30))
    }

    /// Last week: five 8-hour days. This week: Mon to Thu, 28:33 paid.
    var finished: [ShiftInput] {
        let lastWeek = (0..<5).map { shift(rules, mon.adding(days: $0 - 7), "08:00", "16:30", breakMinutes: 30) }
        let thisWeek = [
            shift(rules, mon, "08:00", "15:35", breakMinutes: 30),
            shift(rules, mon.adding(days: 1), "08:00", "15:35", breakMinutes: 30),
            shift(rules, mon.adding(days: 2), "08:00", "15:35", breakMinutes: 30),
            shift(rules, mon.adding(days: 3), "08:00", "15:48", breakMinutes: 30),
        ]
        return lastWeek + thisWeek
    }

    /// Clocked in at 07:58 today, with a 30 minute break from 10:00.
    var session: ClockSession {
        var session = ClockSession(jobID: rules.id, start: at(fri, "07:58"), timeZoneID: london.identifier)
        try! session.startBreak(at: at(fri, "10:00"))
        try! session.endBreak(at: at(fri, "10:30"))
        return session
    }

    func model(session: ClockSession?, now: Date? = nil, locale: Locale = uk) -> ClockScreenModel {
        ClockScreenModel(ClockScreenInput(
            job: record,
            session: session,
            shifts: finished,
            now: now ?? self.now,
            timeZone: london,
            locale: locale
        ))
    }
}

@Suite struct ClockScreenModelTests {
    @Test func onShiftShowsTimerAndLivePay() {
        let w = Warehouse()
        let m = w.model(session: w.session)
        #expect(m.status == .onShift)
        #expect(m.jobName == "Warehouse")
        #expect(m.statusLine == "On shift since 07:58")
        #expect(m.timerMain == "04:12")
        #expect(m.timerSeconds == ":09")
        #expect(m.breakLine == "30 min break off")
        #expect(m.paidThisShift == "3:42")
        // 3 h 42 min 9 s paid = 13,329 s × £12.71 ÷ 3600 = £47.0588…
        #expect(m.earnedThisShift == "£47.06")
        #expect(m.rateLine == "£12.71 an hour")
    }

    @Test func weekIncludesTheRunningShift() {
        let w = Warehouse()
        let m = w.model(session: w.session)
        // 28:33 finished + 3:42:09 running = 32:15:09
        #expect(m.weekHours == "32:15 of 40:00")
        #expect(m.overtimeLine == "7:44 until overtime starts")
        // 116,109 s × £12.71 ÷ 3600 = £409.929…
        #expect(m.weekPay == MoneyParts(whole: "£409", fraction: ".93"))
        let progress = try! #require(m.weekProgress)
        #expect(abs(progress - 116_109.0 / 144_000.0) < 0.0001)
    }

    @Test func payPeriodAddsLastWeek() {
        let w = Warehouse()
        let m = w.model(session: w.session)
        // Last week 40 h = £508.40, plus this week's £409.93.
        #expect(m.periodTotal == "£918.33 so far")
        #expect(m.periodLine?.hasPrefix("Pay period ends ") == true)
        #expect(m.periodLine?.contains("13") == true)
    }

    @Test func offShiftShowsWeekAndLastShift() {
        let w = Warehouse()
        let m = w.model(session: nil)
        #expect(m.status == .offShift)
        #expect(m.earnedThisShift == nil)
        #expect(m.weekHours == "28:33 of 40:00")
        // 28:33 = 102,780 s × £12.71 ÷ 3600 = £362.87
        #expect(m.weekPay?.joined == "£362.87")
        // Thu 10 Dec, 08:00 to 15:48 less 30 min = 7:18 = £92.78
        let last = try! #require(m.lastShiftLine)
        #expect(last.hasSuffix(": " + (m.lastShiftSummary ?? "?")), "The saved message says the same as the last-shift line")
        #expect(last.hasPrefix("Last shift "))
        #expect(last.hasSuffix(": 7:18 paid, £92.78"))
    }

    @Test func onBreakShowsBreakTimer() {
        let w = Warehouse()
        var session = w.session
        try! session.startBreak(at: at(w.fri, "12:05"))
        let m = w.model(session: session)
        #expect(m.status == .onBreak)
        #expect(m.statusLine == "On break since 12:05")
        #expect(m.timerMain == "00:05")
        #expect(m.timerSeconds == ":09")
        // 30 min earlier plus 5 min 9 s now.
        #expect(m.breakLine == "35 min break off")
        // Pay stops while on an unpaid break: 4:12:09 − 35:09 = 3:37:00 = £45.97
        #expect(m.earnedThisShift == "£45.97")
    }

    @Test func zeroRateHidesPayEverywhere() {
        var rules = JobRules(name: "My job")
        rules.hourlyRate = 0
        let mon = LocalDate(year: 2026, month: 12, day: 7)
        let done = shift(rules, mon, "09:00", "17:00", breakMinutes: 60)
        let session = ClockSession(jobID: rules.id, start: at(mon.adding(days: 1), "09:00"), timeZoneID: london.identifier)
        let m = ClockScreenModel(ClockScreenInput(
            job: JobRecord(rules: rules),
            session: session,
            shifts: [done],
            now: at(mon.adding(days: 1), "10:30"),
            timeZone: london,
            locale: uk
        ))
        #expect(m.showsPay == false)
        #expect(m.earnedThisShift == nil)
        #expect(m.rateLine == nil)
        #expect(m.weekPay == nil)
        #expect(m.weekHours == "8:30")
        #expect(m.weekProgress == nil)
        #expect(m.overtimeLine == nil)
        #expect(m.periodLine == nil)
        #expect(m.lastShiftLine?.hasSuffix(": 7:00 paid") == true)
    }

    @Test func overtimeLineOncePastFortyHours() {
        let rules = JobRules(name: "Warehouse", hourlyRate: D("12.71"), otRule: .weekly)
        let mon = LocalDate(year: 2026, month: 12, day: 7)
        let shifts = (0..<5).map { shift(rules, mon.adding(days: $0), "08:00", "17:30", breakMinutes: 30) }
        let m = ClockScreenModel(ClockScreenInput(
            job: JobRecord(rules: rules),
            session: nil,
            shifts: shifts,
            now: at(mon.adding(days: 5), "10:00"),
            timeZone: london,
            locale: uk
        ))
        #expect(m.weekHours == "45:00 of 40:00")
        #expect(m.weekProgress == 1)
        #expect(m.overtimeLine == "5:00 of overtime this week")
        // 40 h × 12.71 = 508.40, 5 h × 12.71 × 1.5 = 95.325 → 95.33
        #expect(m.weekPay?.joined == "£603.73")
    }

    @Test func firstSecondOfAShiftIsZeroNotAnError() {
        let w = Warehouse()
        let start = at(w.fri, "07:58")
        let session = ClockSession(jobID: w.rules.id, start: start, timeZoneID: london.identifier)
        let m = w.model(session: session, now: start)
        #expect(m.timerMain == "00:00")
        #expect(m.earnedThisShift == "£0.00")
        #expect(m.breakLine == "No break taken")
        #expect(m.weekHours == "28:33 of 40:00")
    }

    @Test func dollarsAndTwelveHourClockForUSPhones() {
        var rules = JobRules(name: "Store", hourlyRate: D("15"), currencyCode: "USD", weekStartsOn: 1)
        rules.otRule = .weekly
        let newYork = TimeZone(identifier: "America/New_York")!
        let day = LocalDate(year: 2026, month: 12, day: 8)
        let start = WallClock.instant(on: day, minuteOfDay: 14 * 60 + 5, in: newYork).instant
        let session = ClockSession(jobID: rules.id, start: start, timeZoneID: newYork.identifier)
        let m = ClockScreenModel(ClockScreenInput(
            job: JobRecord(rules: rules),
            session: session,
            shifts: [],
            now: start.addingTimeInterval(2 * 3600),
            timeZone: london,
            locale: us
        ))
        // The shift keeps New York time even though the phone is now on London time.
        #expect(m.statusLine.hasPrefix("On shift since 2:05"))
        #expect(m.statusLine.hasSuffix("PM"))
        #expect(m.earnedThisShift == "$30.00")
        #expect(m.rateLine == "$15.00 an hour")
    }
}

@Suite struct FormatterTests {
    @Test func moneySplitsAtTheDecimalPoint() {
        #expect(MoneyText.parts(D("1234.5"), currencyCode: "GBP", locale: uk) == MoneyParts(whole: "£1,234", fraction: ".50"))
        #expect(MoneyText.parts(D("409.9"), currencyCode: "USD", locale: us) == MoneyParts(whole: "$409", fraction: ".90"))
        #expect(MoneyText.parts(D("1500"), currencyCode: "JPY", locale: us).fraction == "")
    }

    @Test func timerAndMinutes() {
        #expect(TimeText.timer(15_129).main == "04:12")
        #expect(TimeText.timer(15_129).seconds == ":09")
        #expect(TimeText.timer(-5).main == "00:00")
        #expect(TimeText.minutes(1800) == "30 min")
        #expect(TimeText.minutes(3900) == "1 h 5 min")
        #expect(TimeText.minutes(7200) == "2 h")
    }

    @Test func shortDateNamesTheRightDay() {
        let text = TimeText.shortDate(LocalDate(year: 2026, month: 12, day: 7), locale: uk)
        #expect(text.contains("Mon"))
        #expect(text.contains("7"))
        #expect(text.contains("Dec"))
    }
}

@Suite struct ClockWidgetModelTests {
    @Test func onShiftWidgetCountsFromClockIn() {
        let w = Warehouse()
        let session = w.session
        let widget = ClockWidgetModel(clock: w.model(session: session), jobID: w.rules.id, session: session)
        #expect(widget.status == .onShift)
        #expect(widget.isClockedIn)
        #expect(widget.timerStart == at(w.fri, "07:58"))
        #expect(widget.statusWord == "On shift")
        #expect(widget.sinceLine == "Since 07:58")
        #expect(widget.weekHours == "32:15")
        #expect(widget.weekPay == "£409.93")
        #expect(widget.buttonTitle == "Clock out")
        #expect(widget.breakButtonTitle == "Break")
        #expect(widget.detailLine.hasPrefix("Since 07:58 · "))
        #expect(widget.spokenSummary == "Warehouse. On shift since 07:58. 32:15 this week, £409.93.")
    }

    @Test func onBreakWidgetCountsFromTheBreak() {
        let w = Warehouse()
        var session = w.session
        try! session.startBreak(at: at(w.fri, "12:05"))
        let widget = ClockWidgetModel(clock: w.model(session: session), jobID: w.rules.id, session: session)
        #expect(widget.status == .onBreak)
        #expect(widget.timerStart == at(w.fri, "12:05"))
        #expect(widget.sinceLine == "Since 12:05")
        #expect(widget.buttonTitle == "Clock out")
        #expect(widget.isOnBreak)
        #expect(widget.breakButtonTitle == "End break")
        #expect(widget.detailLine == "Break since 12:05")
    }

    @Test func offShiftWidgetShowsTheWeek() {
        let w = Warehouse()
        let widget = ClockWidgetModel(clock: w.model(session: nil), jobID: w.rules.id, session: nil)
        #expect(widget.status == .offShift)
        #expect(!widget.isClockedIn)
        #expect(widget.timerStart == nil)
        #expect(widget.sinceLine == "Not clocked in")
        #expect(widget.weekHours == "28:33")
        #expect(widget.weekPay == "£362.87")
        #expect(widget.buttonTitle == "Clock in")
        #expect(widget.breakButtonTitle == nil)
    }

    @Test func siriRepliesInPlainWords() {
        let w = Warehouse()
        let off = w.model(session: nil)
        let on = w.model(session: w.session)
        #expect(ShortcutReply.hoursThisWeek([on]) == "You've worked 32:15 this week, £409.93 before tax.")
        #expect(ShortcutReply.clockedIn(on) == "Clocked in at Warehouse at 07:58.")
        #expect(ShortcutReply.alreadyIn(on) == "You're already clocked in at Warehouse, since 07:58.")
        #expect(ShortcutReply.clockedOut(off) == "Clocked out of Warehouse. 7:18 paid, £92.78.")
        #expect(ShortcutReply.hoursThisWeek([]).contains("set up a job"))
        var onBreak = w.session
        try! onBreak.startBreak(at: at(w.fri, "12:05"))
        #expect(ShortcutReply.breakStarted(w.model(session: onBreak)) == "Break started at 12:05.")
        #expect(ShortcutReply.breakEnded(on) == "Break over. Back on shift at Warehouse.")
        var bar = off
        bar.jobName = "Bar"
        bar.weekPay = nil
        #expect(ShortcutReply.hoursThisWeek([on, bar]) == "This week. Warehouse: 32:15, £409.93. Bar: 28:33.")
    }
}
