import Foundation
import PayEngine
import Testing
@testable import ScreenModels

@Suite struct JobSettingsModelTests {
    private let today = Fix.day(2026, 12, 8)

    private func model(_ job: JobRecord, locale: Locale = Fix.uk) -> JobSettingsModel {
        JobSettingsModel(JobSettingsInput(job: job, today: today, locale: locale))
    }

    private func value(_ job: JobRecord, _ setting: JobSetting, locale: Locale = Fix.uk) -> String? {
        model(job, locale: locale).row(setting)?.value
    }

    @Test func theDesignJobReadsAsDrawn() {
        let job = DesignWeek().record
        let m = model(job)
        #expect(m.title == "WAREHOUSE")
        #expect(m.sections.map(\.title) == ["Job", "Pay", "Overtime", "Shifts"])
        #expect(m.row(.rate)?.value == "£12.71")
        #expect(m.row(.paid)?.value == "Every 2 weeks")
        #expect(m.row(.periodStart)?.value == "Mon 30 Nov")
        #expect(m.row(.weekStarts)?.value == "Monday")
        #expect(m.row(.overtime)?.value == "Weekly")
        #expect(m.row(.weeklyAfter)?.label == "Starts after")
        #expect(m.row(.weeklyAfter)?.value == "40:00 a week")
        #expect(m.row(.overtimeRate)?.value == "×1.5 = £19.07")
        #expect(m.row(.usualHours)?.value == "22:00 to 06:00")
        #expect(m.row(.usualBreak)?.value == "30 min")
        #expect(m.row(.rounding)?.value == "Off")
        #expect(m.overtimeNote != nil)
        #expect(m.footnote.contains("estimate before tax"))
    }

    @Test func aPlainNewJobShowsOnlyWhatApplies() {
        let job = JobRecord(rules: JobRules(name: "My job"))
        let m = model(job)
        #expect(m.row(.rate)?.value == "Not set")
        #expect(m.row(.paid)?.value == "Every week")
        #expect(m.row(.periodStart) == nil, "Weekly pay needs no start day")
        #expect(m.row(.overtime)?.value == "Off")
        #expect(m.row(.weeklyAfter) == nil)
        #expect(m.row(.dailyAfter) == nil)
        #expect(m.row(.overtimeRate) == nil)
        #expect(m.row(.usualHours)?.value == "Not set")
        #expect(m.row(.usualBreak)?.value == "None")
        #expect(m.overtimeNote == nil)
    }

    @Test func eachOvertimeRuleShowsItsOwnRows() {
        var job = DesignWeek().record
        job.rules.otRule = .dailyDouble
        var m = model(job)
        #expect(m.row(.dailyAfter)?.value == "8:00 a day")
        #expect(m.row(.doubleAfter)?.value == "12:00 a day")
        #expect(m.row(.doubleRate)?.value == "×2 = £25.42")
        #expect(m.row(.weeklyAfter) == nil)

        job.rules.otRule = .dailyAndWeekly
        m = model(job)
        #expect(m.row(.dailyAfter)?.label == "Starts after")
        #expect(m.row(.weeklyAfter)?.label == "Also after")
        #expect(m.row(.doubleAfter) == nil)

        // No rate: the multiplier still shows, without a made-up amount.
        job.rules.hourlyRate = 0
        #expect(model(job).row(.overtimeRate)?.value == "×1.5")
    }

    @Test func americanPhonesListSundayFirstAndUseDollars() {
        var job = JobRecord(rules: JobRules(name: "Diner", hourlyRate: 20, currencyCode: "USD", weekStartsOn: 1))
        job.defaultStartMinute = 22 * 60
        job.defaultEndMinute = 6 * 60
        let m = model(job, locale: Fix.us)
        #expect(m.row(.rate)?.value == "$20.00")
        #expect(m.row(.weekStarts)?.value == "Sunday")
        #expect(m.row(.usualHours)?.value == "10:00 PM to 6:00 AM")
        guard case .choice(let days)? = m.row(.weekStarts)?.kind else {
            Issue.record("Week starts should be a list")
            return
        }
        #expect(days.map(\.title).first == "Sunday")
        #expect(days.count == 7)

        guard case .choice(let ukDays)? = model(job).row(.weekStarts)?.kind else { return }
        #expect(ukDays.map(\.title).first == "Monday")
        #expect(ukDays.first?.id == "2")
    }

    @Test func typingARateOrClearingIt() {
        var job = DesignWeek().record
        #expect(JobEdit.type("13,05", into: .rate, of: &job) == nil)
        #expect(job.rules.hourlyRate == Fix.D("13.05"))
        #expect(JobEdit.type("abc", into: .rate, of: &job) != nil)
        #expect(job.rules.hourlyRate == Fix.D("13.05"), "A bad entry changes nothing")
        #expect(JobEdit.type("", into: .rate, of: &job) == nil)
        #expect(job.rules.hourlyRate == 0, "An empty rate means hours only")
        #expect(JobEdit.type("0", into: .rate, of: &job) == nil)
        #expect(job.rules.hourlyRate == 0)
    }

    @Test func typingANameTrimsItAndRefusesEmpty() {
        var job = DesignWeek().record
        #expect(JobEdit.type("  Night bar  ", into: .name, of: &job) == nil)
        #expect(job.rules.name == "Night bar")
        #expect(JobEdit.type("   ", into: .name, of: &job) == "Give the job a name.")
        #expect(job.rules.name == "Night bar")
    }

    @Test func overtimeHoursCanBeTypedThreeWays() {
        #expect(SettingText.parseHours("40") == 2400)
        #expect(SettingText.parseHours("37.5") == 2250)
        #expect(SettingText.parseHours("37,5") == 2250)
        #expect(SettingText.parseHours("37:30") == 2250)
        #expect(SettingText.parseHours("37:75") == nil)
        #expect(SettingText.parseHours("37:5") == nil)
        #expect(SettingText.parseHours("-4") == nil)
        #expect(SettingText.parseHours("") == nil)
        #expect(SettingText.hours(2400) == "40")
        #expect(SettingText.hours(2250) == "37:30")

        var job = DesignWeek().record
        #expect(JobEdit.type("37:30", into: .weeklyAfter, of: &job) == nil)
        #expect(job.rules.weeklyOTAfterMinutes == 2250)
        #expect(JobEdit.type("0", into: .weeklyAfter, of: &job) != nil)
        #expect(JobEdit.type("200", into: .weeklyAfter, of: &job) != nil, "A week has 168 hours")
        #expect(job.rules.weeklyOTAfterMinutes == 2250)
    }

    @Test func doubleTimeAlwaysStartsAfterOvertime() {
        var job = DesignWeek().record
        JobEdit.choose("dailyDouble", for: .overtime, of: &job, today: today)
        #expect(job.rules.otRule == .dailyDouble)
        #expect(JobEdit.type("8", into: .doubleAfter, of: &job) == "Double time has to start after overtime does (8:00 a day).")
        #expect(job.rules.dailyDoubleAfterMinutes == 720)
        #expect(JobEdit.type("10", into: .doubleAfter, of: &job) == nil)
        #expect(job.rules.dailyDoubleAfterMinutes == 600)
        // Moving overtime past double time pushes double time on.
        #expect(JobEdit.type("11", into: .dailyAfter, of: &job) == nil)
        #expect(job.rules.dailyOTAfterMinutes == 660)
        #expect(job.rules.dailyDoubleAfterMinutes == 900)
        #expect(JobEdit.type("24", into: .dailyAfter, of: &job) != nil)
    }

    @Test func overtimeRatesTakeOneToTen() {
        var job = DesignWeek().record
        #expect(JobEdit.type("1,3", into: .overtimeRate, of: &job) == nil)
        #expect(job.rules.otMultiplier == Fix.D("1.3"))
        #expect(JobEdit.type("x1.6", into: .overtimeRate, of: &job) == nil)
        #expect(job.rules.otMultiplier == Fix.D("1.6"))
        #expect(JobEdit.type("0.5", into: .overtimeRate, of: &job) != nil)
        #expect(JobEdit.type("11", into: .doubleRate, of: &job) != nil)
        #expect(JobEdit.type("2.5", into: .doubleRate, of: &job) == nil)
        #expect(job.rules.doubleMultiplier == Fix.D("2.5"))
        #expect(model(job).row(.overtimeRate)?.value == "×1.6 = £20.34")
    }

    @Test func switchingToTwoWeeklyPayStartsThePeriodThisWeek() {
        var job = JobRecord(rules: JobRules(name: "My job"))
        JobEdit.choose("fortnightly", for: .paid, of: &job, today: today)
        #expect(job.payPeriodKind == .fortnightly)
        #expect(job.payPeriodAnchor == Fix.day(2026, 12, 7), "Tue 8 Dec is in the week of Mon 7 Dec")
        #expect(value(job, .periodStart) == "Mon 7 Dec")

        // The user says the period really started a week earlier.
        JobEdit.setPeriodStart(Fix.day(2026, 11, 30), of: &job)
        #expect(value(job, .periodStart) == "Mon 30 Nov")

        // Picking the same answer again keeps the start day.
        JobEdit.choose("fortnightly", for: .paid, of: &job, today: today)
        #expect(job.payPeriodAnchor == Fix.day(2026, 11, 30))

        JobEdit.choose("monthly", for: .paid, of: &job, today: today)
        #expect(model(job).row(.periodStart) == nil)
    }

    @Test func theCurrencyCanBeChangedAndOnlyTheSignChanges() {
        var job = DesignWeek().record
        #expect(value(job, .currency) == "Pounds (£)")
        guard case .choice(let options)? = model(job).row(.currency)?.kind else {
            Issue.record("Currency should be picked from a list")
            return
        }
        #expect(options.first?.id == "GBP", "A UK phone lists pounds first")
        #expect(options.map(\.id).contains("USD"))
        #expect(options.map(\.id).contains("EUR"))
        #expect(Set(options.map(\.id)).count == options.count, "No currency is listed twice")

        JobEdit.choose("USD", for: .currency, of: &job, today: today)
        #expect(job.rules.currencyCode == "USD")
        #expect(job.rules.hourlyRate == Decimal(string: "12.71"), "The rate is not converted")
        #expect(value(job, .currency) == "US dollars ($)")
        #expect(value(job, .rate, locale: Fix.us) == "$12.71")

        JobEdit.choose("pounds", for: .currency, of: &job, today: today)
        #expect(job.rules.currencyCode == "USD", "Nonsense is ignored")
    }

    @Test func anUnusualCurrencyStaysOnTheList() {
        var job = DesignWeek().record
        job.rules.currencyCode = "THB"
        guard case .choice(let options)? = model(job).row(.currency)?.kind else { return }
        #expect(options.contains { $0.id == "THB" && $0.isSelected })
        #expect(CurrencyChoice.option("thb").symbol == "THB")
        #expect(CurrencyChoice.option("USD").symbol == "$")
        #expect(CurrencyChoice.options(current: "GBP", phone: "USD").first?.code == "USD")
    }

    @Test func listChoicesAreSavedAndNonsenseIsIgnored() {
        var job = DesignWeek().record
        JobEdit.choose("1", for: .weekStarts, of: &job, today: today)
        #expect(job.rules.weekStartsOn == 1)
        JobEdit.choose("9", for: .weekStarts, of: &job, today: today)
        #expect(job.rules.weekStartsOn == 1)
        JobEdit.choose("45", for: .usualBreak, of: &job, today: today)
        #expect(job.defaultBreakMinutes == 45)
        JobEdit.choose("15", for: .rounding, of: &job, today: today)
        #expect(job.rules.roundingMinutes == 15)
        #expect(value(job, .rounding) == "Nearest 15 min")
        JobEdit.choose("7", for: .rounding, of: &job, today: today)
        #expect(job.rules.roundingMinutes == 15)
        JobEdit.choose("bogus", for: .overtime, of: &job, today: today)
        #expect(job.rules.otRule == .weekly)
    }

    @Test func anUnusualBreakStillShowsInTheList() {
        var job = DesignWeek().record
        job.defaultBreakMinutes = 40
        guard case .choice(let options)? = model(job).row(.usualBreak)?.kind else {
            Issue.record("Usual break should be a list")
            return
        }
        #expect(options.map(\.title) == ["None", "15 min", "20 min", "30 min", "40 min", "45 min", "1 h"])
        #expect(options.first(where: \.isSelected)?.title == "40 min")
    }

    @Test func usualHoursCanBeSetAndCleared() {
        var job = JobRecord(rules: JobRules(name: "My job"))
        JobEdit.setUsualHours(start: 9 * 60, end: 17 * 60, of: &job)
        #expect(value(job, .usualHours) == "09:00 to 17:00")
        JobEdit.setUsualHours(start: nil, end: nil, of: &job)
        #expect(value(job, .usualHours) == "Not set")
    }

    @Test func theSettingsListShowsOpenJobsThenArchivedOnes() {
        var warehouse = DesignWeek().record
        warehouse.sortIndex = 1
        var bar = JobRecord(rules: JobRules(name: "Bar"), sortIndex: 0)
        var old = JobRecord(rules: JobRules(name: "Old job", hourlyRate: 10), sortIndex: 2, isArchived: true)
        let m = SettingsScreenModel(jobs: [warehouse, old, bar], locale: Fix.uk)
        #expect(m.jobs.map(\.name) == ["Bar", "Warehouse"])
        #expect(m.jobs.map(\.summary) == ["Hours only, paid every week", "£12.71 an hour, paid every 2 weeks"])
        #expect(m.archived.map(\.name) == ["Old job"])
        #expect(m.canArchive)

        bar.isArchived = true
        old.isArchived = true
        #expect(!SettingsScreenModel(jobs: [warehouse, old, bar], locale: Fix.uk).canArchive, "The last open job stays")

        #expect(SettingsScreenModel.newJobName(existing: ["Warehouse"]) == "New job")
        #expect(SettingsScreenModel.newJobName(existing: ["New job", "new job 2"]) == "New job 3")
    }
}
