import Foundation
import PayEngine
import Testing
@testable import ScreenModels

@Suite struct RemindersTests {
    private let tuesday = Fix.day(2026, 12, 8)

    private func running(_ name: String = "Warehouse", start: String = "22:00") -> RunningShift {
        let rules = JobRules(name: name)
        return RunningShift(
            jobName: name,
            session: ClockSession(jobID: rules.id, start: Fix.at(tuesday, start), timeZoneID: Fix.london.identifier)
        )
    }

    @Test func nothingIsPlannedUntilAReminderIsTurnedOn() {
        let plan = ReminderPlan.plan(
            settings: ReminderSettings(),
            running: [running()],
            now: Fix.at(tuesday, "22:05"),
            locale: Fix.uk
        )
        #expect(plan.isEmpty)
        #expect(!ReminderSettings().needsPermission)
    }

    @Test func stillClockedInFiresOnceTwelveHoursAfterClockingIn() {
        let shift = running()
        let plan = ReminderPlan.plan(
            settings: ReminderSettings(stillClockedIn: true),
            running: [shift],
            now: Fix.at(tuesday, "22:05"),
            locale: Fix.uk
        )
        #expect(plan.count == 1)
        #expect(plan[0].id == "stillClockedIn-" + shift.session.shiftID.uuidString)
        #expect(plan[0].title == "Still clocked in?")
        #expect(plan[0].body == "You clocked in to Warehouse at 22:00, 12 hours ago. Clock out if you’ve finished.")
        #expect(plan[0].trigger == .at(Fix.at(tuesday.adding(days: 1), "10:00")))
    }

    @Test func aReminderThatIsAlreadyDueIsNotSentLate() {
        let plan = ReminderPlan.plan(
            settings: ReminderSettings(stillClockedIn: true, stillClockedInAfterHours: 8),
            running: [running(start: "08:00")],
            now: Fix.at(tuesday, "16:00"),
            locale: Fix.uk
        )
        #expect(plan.isEmpty)
    }

    @Test func noShiftRunningMeansNoStillClockedInReminder() {
        let plan = ReminderPlan.plan(
            settings: ReminderSettings(stillClockedIn: true),
            running: [],
            now: Fix.at(tuesday, "22:05"),
            locale: Fix.uk
        )
        #expect(plan.isEmpty)
    }

    @Test func twelveHoursIsCountedInRealTimeAcrossAClockChange() {
        // Clocks go back on Sun 25 Oct 2026: 12 real hours after 22:00 is 09:00, not 10:00.
        let saturday = Fix.day(2026, 10, 24)
        let rules = JobRules(name: "Warehouse")
        let shift = RunningShift(
            jobName: "Warehouse",
            session: ClockSession(jobID: rules.id, start: Fix.at(saturday, "22:00"), timeZoneID: Fix.london.identifier)
        )
        let plan = ReminderPlan.plan(
            settings: ReminderSettings(stillClockedIn: true),
            running: [shift],
            now: Fix.at(saturday, "22:01"),
            locale: Fix.uk
        )
        #expect(plan.first?.trigger == .at(Fix.at(saturday.adding(days: 1), "09:00")))
    }

    @Test func logYourHoursRepeatsOnEachChosenDay() {
        var settings = ReminderSettings(logHours: true, logHoursWeekdays: [6, 2], logHoursMinute: 17 * 60 + 30)
        var plan = ReminderPlan.plan(settings: settings, running: [], now: Fix.at(tuesday, "09:00"), locale: Fix.uk)
        #expect(plan.map(\.id) == ["logHours-2", "logHours-6"])
        #expect(plan.map(\.trigger) == [
            .weekly(weekday: 2, minuteOfDay: 1050),
            .weekly(weekday: 6, minuteOfDay: 1050),
        ])
        #expect(plan[0].title == "Log your hours")
        #expect(settings.needsPermission)

        settings.logHoursWeekdays = []
        plan = ReminderPlan.plan(settings: settings, running: [], now: Fix.at(tuesday, "09:00"), locale: Fix.uk)
        #expect(plan.isEmpty)
        #expect(!settings.needsPermission, "On but with no day picked asks for nothing")
    }

    @Test func theScreenSaysWhatIsOnInPlainWords() {
        var settings = ReminderSettings()
        var m = RemindersModel(settings, locale: Fix.uk)
        #expect(m.stillClockedInText == "Off")
        #expect(m.logHoursText == "Off")
        #expect(m.summary == "Off")
        #expect(m.days.map(\.short) == ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"])
        #expect(m.days.filter(\.isOn).map(\.name) == ["Friday"])
        #expect(m.hourOptions.map(\.title) == ["After 8 hours", "After 10 hours", "After 12 hours", "After 14 hours", "After 16 hours"])
        #expect(m.hourOptions.first(where: \.isSelected)?.id == "12")

        settings.stillClockedIn = true
        settings.logHours = true
        m = RemindersModel(settings, locale: Fix.uk)
        #expect(m.stillClockedInText == "After 12 hours")
        #expect(m.logHoursText == "Fridays at 18:00")
        #expect(m.summary == "2 on")

        ReminderEdit.toggleDay(2, in: &settings)
        ReminderEdit.toggleDay(4, in: &settings)
        #expect(RemindersModel(settings, locale: Fix.uk).logHoursText == "Mon, Wed and Fri at 18:00")
        ReminderEdit.toggleDay(3, in: &settings)
        ReminderEdit.toggleDay(5, in: &settings)
        #expect(RemindersModel(settings, locale: Fix.uk).logHoursText == "Weekdays at 18:00")
        ReminderEdit.toggleDay(1, in: &settings)
        ReminderEdit.toggleDay(7, in: &settings)
        #expect(RemindersModel(settings, locale: Fix.uk).logHoursText == "Every day at 18:00")

        settings.logHoursWeekdays = []
        m = RemindersModel(settings, locale: Fix.uk)
        #expect(m.logHoursText == "Off")
        #expect(m.hint == "Pick at least one day.")
        #expect(m.summary == "1 on")
    }

    @Test func americanPhonesListSundayFirstWithTwelveHourTimes() {
        var settings = ReminderSettings(logHours: true)
        ReminderEdit.setTime(minuteOfDay: 17 * 60 + 30, in: &settings)
        let m = RemindersModel(settings, locale: Fix.us)
        #expect(m.days.first?.short == "Sun")
        #expect(m.logHoursText == "Fridays at 5:30 PM")
    }

    @Test func settingsSurviveBeingSavedAndBadDataFallsBackToOff() {
        var settings = ReminderSettings(stillClockedIn: true, stillClockedInAfterHours: 10, logHours: true, logHoursWeekdays: [2, 6])
        ReminderEdit.setHours("14", in: &settings)
        ReminderEdit.setHours("99", in: &settings)
        #expect(settings.stillClockedInAfterHours == 14)
        #expect(ReminderSettings(stored: settings.stored) == settings)
        #expect(ReminderSettings(stored: "") == ReminderSettings())
        #expect(ReminderSettings(stored: "not json") == ReminderSettings())
        let odd = #"{"logHours":true,"logHoursMinute":5000,"logHoursWeekdays":[0,3,9],"stillClockedIn":true,"stillClockedInAfterHours":400}"#
        let read = ReminderSettings(stored: odd)
        #expect(read.stillClockedInAfterHours == 24)
        #expect(read.logHoursWeekdays == [3])
        #expect(read.logHoursMinute == 1439)
    }
}
