import Foundation
import Testing
import PayEngine
@testable import ScreenModels

@Suite struct ShiftEditorModelTests {
    private func editor(
        _ draft: ShiftDraft,
        _ w: DesignWeek = DesignWeek(),
        others: [ShiftInput] = [],
        locale: Locale = Fix.uk
    ) -> ShiftEditorModel {
        ShiftEditorModel(ShiftEditorInput(draft: draft, job: w.record, otherShifts: others, locale: locale))
    }

    @Test func aNewShiftOpensWithTheJobsUsualTimes() {
        let w = DesignWeek()
        let draft = ShiftDraft.new(job: w.record, date: Fix.day(2026, 12, 8), timeZoneID: Fix.london.identifier)
        let m = editor(draft, w)
        #expect(m.title == "New shift")
        #expect(m.jobName == "Warehouse")
        #expect(m.dateText == "Tue 8 Dec")
        #expect(m.startText == "22:00")
        #expect(m.endText == "06:00")
        #expect(m.isOvernight)
        #expect(m.endsLine == "Ends Wed 9 Dec (+1 day)")
        #expect(m.breakChoices.map(\.label) == ["None", "15", "20", "30", "45", "60"])
        #expect(m.breakChoices.filter(\.isSelected).map(\.minutes) == [30])
        #expect(m.rateText == "£12.71 an hour")
        #expect(m.rateNote == "job rate")
        #expect(m.workedText == "8:00 worked")
        #expect(m.paidText == "7:30 paid")
        // 7.5 h × £12.71 = £95.325 → £95.33
        #expect(m.payText == "£95.33")
        #expect(m.canSave)
        #expect(m.warning == nil)
        #expect(m.notices.isEmpty)
        let saved = try! #require(m.shiftToSave)
        #expect(saved.start == Fix.at(Fix.day(2026, 12, 8), "22:00"))
        #expect(saved.end == Fix.at(Fix.day(2026, 12, 9), "06:00"))
        #expect(saved.unpaidBreakMinutes == 30)
    }

    @Test func withNoUsualTimesItStartsInTheMorning() {
        let job = JobRecord(rules: JobRules(name: "Cafe"))
        let draft = ShiftDraft.new(job: job, date: Fix.day(2026, 12, 8), timeZoneID: Fix.london.identifier)
        #expect(draft.startMinute == 540)
        #expect(draft.endMinute == 1020)
        #expect(draft.breakMinutes == 0)
        let m = ShiftEditorModel(ShiftEditorInput(draft: draft, job: job, otherShifts: [], locale: Fix.us))
        #expect(m.startText == "9:00 AM")
        #expect(m.endText == "5:00 PM")
        #expect(m.endsLine == "Ends the same day")
        #expect(m.rateText == "No rate set")
        #expect(m.payText == nil)
        #expect(m.paidText == "8:00 paid")
    }

    @Test func theFifteenMinuteButtonsWrapRoundMidnight() {
        let w = DesignWeek()
        var draft = ShiftDraft.new(job: w.record, date: Fix.day(2026, 12, 8), timeZoneID: Fix.london.identifier)
        draft.nudgeEnd(by: 15)
        #expect(editor(draft, w).endText == "06:15")
        #expect(editor(draft, w).paidText == "7:45 paid")
        draft.startMinute = 0
        draft.nudgeStart(by: -15)
        #expect(draft.startMinute == 23 * 60 + 45)
        draft.nudgeStart(by: 15)
        #expect(draft.startMinute == 0)
        #expect(editor(draft, w).isOvernight == false)
    }

    @Test func aBreakLongerThanTheShiftCannotBeSaved() {
        let w = DesignWeek()
        var draft = ShiftDraft.new(job: w.record, date: Fix.day(2026, 12, 8), timeZoneID: Fix.london.identifier)
        draft.startMinute = 9 * 60
        draft.endMinute = 9 * 60 + 30
        draft.breakMinutes = 45
        let m = editor(draft, w)
        #expect(m.problem == "The break is longer than the shift.")
        #expect(m.canSave == false)
        #expect(m.shiftToSave == nil)
        #expect(m.paidText == "0:00 paid")
    }

    @Test func theSameStartAndEndIsATwentyFourHourShift() {
        let w = DesignWeek()
        var draft = ShiftDraft.new(job: w.record, date: Fix.day(2026, 12, 8), timeZoneID: Fix.london.identifier)
        draft.startMinute = 8 * 60
        draft.endMinute = 8 * 60
        draft.breakMinutes = 0
        let m = editor(draft, w)
        #expect(m.isOvernight)
        #expect(m.workedText == "24:00 worked")
        #expect(m.canSave)
    }

    @Test func theLiveResultKnowsAboutOvertimeThisWeek() {
        let w = DesignWeek()
        // Mon to Fri already hold 40 hours. A Saturday shift is all overtime.
        let week = (0..<5).map { Fix.shift(w.rules, w.mon.adding(days: $0), "08:00", "16:30", breakMinutes: 30) }
        var draft = ShiftDraft.new(job: w.record, date: w.mon.adding(days: 5), timeZoneID: Fix.london.identifier)
        draft.startMinute = 8 * 60
        draft.endMinute = 12 * 60
        draft.breakMinutes = 0
        let m = editor(draft, w, others: week)
        #expect(m.overtimeText == "Includes 4:00 of overtime")
        // 4 h × £12.71 × 1.5 = £76.26
        #expect(m.payText == "£76.26")
        #expect(m.warning == nil)
    }

    @Test func enteringTheSameShiftTwiceGetsAWarning() {
        let w = DesignWeek()
        let existing = Fix.shift(w.rules, w.mon, "08:00", "17:30", breakMinutes: 30)
        var draft = ShiftDraft.new(job: w.record, date: w.mon, timeZoneID: Fix.london.identifier)
        draft.startMinute = 17 * 60
        draft.endMinute = 20 * 60
        let m = editor(draft, w, others: [existing])
        #expect(m.warning == "This overlaps the shift you already have on Mon 7 Dec, 08:00 to 17:30.")
        #expect(m.canSave)

        draft.startMinute = 17 * 60 + 30
        #expect(editor(draft, w, others: [existing]).warning == nil)
    }

    @Test func editingKeepsWhatWasNotTouched() {
        let w = DesignWeek()
        let day = Fix.day(2026, 12, 11)
        let clocked = ShiftInput(
            jobID: w.rules.id,
            start: Fix.at(day, "07:58", seconds: 23),
            end: Fix.at(day, "15:30", seconds: 41),
            timeZoneID: Fix.london.identifier,
            breaks: [BreakInput(start: Fix.at(day, "10:00", seconds: 5), end: Fix.at(day, "10:30", seconds: 10))],
            multiplierOverride: 2,
            note: "Bank holiday"
        )
        var draft = ShiftDraft(editing: clocked)
        #expect(draft.isNew == false)
        #expect(draft.startMinute == 7 * 60 + 58)
        #expect(draft.endMinute == 15 * 60 + 30)
        #expect(draft.breakMinutes == 30)
        #expect(draft.build().shift == clocked)

        let m = editor(draft, w, others: [clocked])
        #expect(m.title == "Edit shift")
        #expect(m.warning == nil, "A shift never overlaps itself")

        // Moving the end keeps the clocked start, to the second, and the clocked break.
        draft.nudgeEnd(by: 15)
        let moved = draft.build().shift
        #expect(moved.id == clocked.id)
        #expect(moved.start == clocked.start)
        #expect(moved.end == Fix.at(day, "15:45"))
        #expect(moved.breaks == clocked.breaks)
        #expect(moved.multiplierOverride == 2)

        // Moving it back gives the clocked end again, seconds included.
        draft.nudgeEnd(by: -15)
        #expect(draft.build().shift == clocked)

        // Retyping the break replaces the clocked one.
        draft.breakMinutes = 45
        let rebroken = draft.build().shift
        #expect(rebroken.unpaidBreakMinutes == 45)
        #expect(rebroken.breaks.isEmpty)
    }

    @Test func aShiftOnlySecondsLongIsNotStretchedToADay() {
        let w = DesignWeek()
        let day = Fix.day(2026, 12, 11)
        let blink = ShiftInput(
            jobID: w.rules.id,
            start: Fix.at(day, "08:00", seconds: 5),
            end: Fix.at(day, "08:00", seconds: 40),
            timeZoneID: Fix.london.identifier
        )
        #expect(ShiftDraft(editing: blink).build().shift == blink)
    }

    @Test func aRateForOneShiftIsLabelled() {
        let w = DesignWeek()
        var draft = ShiftDraft.new(job: w.record, date: Fix.day(2026, 12, 8), timeZoneID: Fix.london.identifier)
        draft.rateOverride = Fix.D("20")
        let m = editor(draft, w)
        #expect(m.rateText == "£20.00 an hour")
        #expect(m.rateNote == "this shift only")
        #expect(m.hasOwnRate)
        #expect(m.payText == "£150.00")
    }

    @Test func anOddBreakLengthGetsItsOwnButton() {
        let w = DesignWeek()
        var draft = ShiftDraft.new(job: w.record, date: Fix.day(2026, 12, 8), timeZoneID: Fix.london.identifier)
        draft.breakMinutes = 40
        let m = editor(draft, w)
        #expect(m.breakChoices.map(\.minutes) == [0, 15, 20, 30, 40, 45, 60])
        #expect(m.breakChoices.first { $0.isSelected }?.minutes == 40)
    }

    @Test func theNightTheClocksGoForward() {
        let w = DesignWeek()
        // 29 Mar 2026: 01:00 jumps to 02:00 in London.
        var draft = ShiftDraft.new(job: w.record, date: Fix.day(2026, 3, 29), timeZoneID: Fix.london.identifier)
        draft.startMinute = 90
        draft.endMinute = 6 * 60
        draft.breakMinutes = 0
        let m = editor(draft, w)
        #expect(m.notices == ["The clocks went forward that night, so 01:30 didn’t happen. 02:00 is used instead."])
        #expect(m.workedText == "4:00 worked")
        #expect(m.secondStartLabel == nil)
    }

    @Test func theNightTheClocksGoBack() {
        let w = DesignWeek()
        // 25 Oct 2026: 02:00 goes back to 01:00 in London, so 01:30 happens twice.
        var draft = ShiftDraft.new(job: w.record, date: Fix.day(2026, 10, 25), timeZoneID: Fix.london.identifier)
        draft.startMinute = 90
        draft.endMinute = 6 * 60
        draft.breakMinutes = 0
        let first = editor(draft, w)
        #expect(first.secondStartLabel == "Use the second 01:30")
        #expect(first.notices == ["The clocks went back that night, so 01:30 happened twice."])
        #expect(first.workedText == "5:30 worked")
        draft.useSecondStart = true
        #expect(editor(draft, w).workedText == "4:30 worked")

        // A whole night shift across the change is an hour longer, with nothing to choose.
        var night = ShiftDraft.new(job: w.record, date: Fix.day(2026, 10, 24), timeZoneID: Fix.london.identifier)
        night.breakMinutes = 0
        let whole = editor(night, w)
        #expect(whole.workedText == "9:00 worked")
        #expect(whole.notices.isEmpty)
    }

    @Test func copyingToFiveDatesMakesExactlyFiveShifts() {
        let w = DesignWeek()
        let night = Fix.shift(w.rules, w.mon, "22:00", "06:30", breakMinutes: 30, rate: Fix.D("14"), note: "Stock take")
        let dates = (1...5).map { w.mon.adding(days: $0) }
        let copies = ShiftCopy.copy(night, to: dates)
        #expect(copies.count == 5)
        #expect(Set(copies.map(\.id)).count == 5)
        #expect(!copies.map(\.id).contains(night.id))
        for (copy, date) in zip(copies, dates) {
            #expect(copy.start == Fix.at(date, "22:00"))
            #expect(copy.end == Fix.at(date.adding(days: 1), "06:30"))
            #expect(copy.unpaidBreakMinutes == 30)
            #expect(copy.rateOverride == Fix.D("14"))
            #expect(copy.note == "")
        }
    }

    @Test func copyingAClockedShiftTurnsItsBreakIntoMinutes() {
        let w = DesignWeek()
        let day = Fix.day(2026, 12, 11)
        let clocked = ShiftInput(
            jobID: w.rules.id,
            start: Fix.at(day, "07:58", seconds: 23),
            end: Fix.at(day, "15:30", seconds: 41),
            timeZoneID: Fix.london.identifier,
            breaks: [BreakInput(start: Fix.at(day, "10:00"), end: Fix.at(day, "10:30", seconds: 10))]
        )
        let copy = ShiftCopy.copy(clocked, to: [day.adding(days: 3)])[0]
        #expect(copy.start == Fix.at(day.adding(days: 3), "07:58"))
        #expect(copy.end == Fix.at(day.adding(days: 3), "15:30"))
        #expect(copy.unpaidBreakMinutes == 30)
        #expect(copy.breaks.isEmpty)
    }

    @Test func copyingAWeekTwiceDoesNotDoubleIt() {
        let w = DesignWeek()
        let all = w.lastWeek + w.thisWeek
        let copies = ShiftCopy.copyWeek(startingOn: w.mon, shifts: all, jobID: w.rules.id)
        #expect(copies.count == 6)
        #expect(copies.first?.start == Fix.at(w.mon.adding(days: 7), "08:00"))
        #expect(copies.last?.end == Fix.at(w.mon.adding(days: 13), "12:30"))
        let again = ShiftCopy.copyWeek(startingOn: w.mon, shifts: all + copies, jobID: w.rules.id)
        #expect(again.isEmpty)
    }

    @Test func typedRatesAreReadCarefully() {
        #expect(RateText.parse("12.71") == Fix.D("12.71"))
        #expect(RateText.parse(" 12,71 ") == Fix.D("12.71"))
        #expect(RateText.parse("") == nil)
        #expect(RateText.parse("0") == nil)
        #expect(RateText.parse("1.2.3") == nil)
        #expect(RateText.parse("abc") == nil)
        #expect(RateText.parse("100000") == nil)
    }

    @Test func clockTimesFromMinutes() {
        #expect(TimeText.time(minuteOfDay: 0, locale: Fix.uk) == "00:00")
        #expect(TimeText.time(minuteOfDay: 1320, locale: Fix.uk) == "22:00")
        #expect(TimeText.time(minuteOfDay: 0, locale: Fix.us) == "12:00 AM")
        #expect(TimeText.time(minuteOfDay: 720, locale: Fix.us) == "12:00 PM")
        #expect(TimeText.time(minuteOfDay: 1320, locale: Fix.us) == "10:00 PM")
        #expect(TimeText.dayMonth(Fix.day(2026, 12, 7), locale: Fix.uk) == "7 Dec")
        #expect(TimeText.dayMonthYear(Fix.day(2026, 12, 7), locale: Fix.uk) == "7 Dec 2026")
        #expect(TimeText.dayMonthYear(Fix.day(2026, 12, 7), locale: Fix.us) == "Dec 7, 2026")
    }
}
