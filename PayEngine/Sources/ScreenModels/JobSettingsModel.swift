import Foundation
import PayEngine

/// Every setting a job has, by name. Used as the row's id on screen and in tests.
public enum JobSetting: String, Sendable, CaseIterable {
    case name
    case rate
    case currency
    case paid
    case periodStart
    case weekStarts
    case overtime
    case dailyAfter
    case weeklyAfter
    case doubleAfter
    case overtimeRate
    case doubleRate
    case usualHours
    case usualBreak
    case rounding
}

/// One thing to pick from a short list.
public struct SettingOption: Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var isSelected: Bool
}

/// What the box says when a setting is typed in.
public struct SettingPrompt: Hashable, Sendable {
    public var title: String
    public var message: String
    /// What the box starts with.
    public var text: String
    /// True for numbers (rates, hours), false for words (the job's name).
    public var isNumber: Bool
}

/// One row of the job settings screen.
public struct SettingRow: Hashable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable {
        /// Tapping asks for a typed value.
        case typed(SettingPrompt)
        /// Tapping offers a short list.
        case choice([SettingOption])
        /// Tapping opens the usual start and end times.
        case usualHours
        /// Tapping opens a calendar, starting on this day.
        case date(LocalDate)
    }

    public var setting: JobSetting
    public var label: String
    public var value: String
    public var kind: Kind

    public var id: String { setting.rawValue }
}

/// A titled group of rows: "Pay", "Overtime", "Shifts".
public struct SettingSection: Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var rows: [SettingRow]
}

public struct JobSettingsInput: Sendable {
    public var job: JobRecord
    public var today: LocalDate
    public var locale: Locale

    public init(job: JobRecord, today: LocalDate, locale: Locale) {
        self.job = job
        self.today = today
        self.locale = locale
    }
}

/// Everything the job settings screen shows.
public struct JobSettingsModel: Hashable, Sendable {
    /// "WAREHOUSE"
    public var title: String
    public var sections: [SettingSection]
    /// Shown under the overtime rows when overtime is on.
    public var overtimeNote: String?
    public var footnote: String

    public func row(_ setting: JobSetting) -> SettingRow? {
        sections.flatMap(\.rows).first { $0.setting == setting }
    }
}

extension JobSettingsModel {
    public static let breakChoices = [0, 15, 20, 30, 45, 60]
    public static let roundingChoices = [0, 1, 5, 6, 15]

    public init(_ input: JobSettingsInput) {
        let job = input.job
        let rules = job.rules
        let locale = input.locale

        func money(_ amount: Decimal) -> String {
            MoneyText.string(amount, currencyCode: rules.currencyCode, locale: locale)
        }
        func hours(_ minutes: Int) -> String {
            HoursFormat.hoursMinutes(minutes * 60)
        }
        func times(_ multiplier: Decimal) -> String {
            let text = "×" + SettingText.number(multiplier, locale: locale)
            return rules.hourlyRate > 0 ? text + " = " + money(rules.hourlyRate * multiplier) : text
        }
        func typed(
            _ setting: JobSetting,
            _ label: String,
            _ value: String,
            title: String,
            message: String,
            text: String,
            isNumber: Bool = true
        ) -> SettingRow {
            SettingRow(
                setting: setting,
                label: label,
                value: value,
                kind: .typed(SettingPrompt(title: title, message: message, text: text, isNumber: isNumber))
            )
        }
        func choice(_ setting: JobSetting, _ label: String, _ options: [SettingOption]) -> SettingRow {
            SettingRow(
                setting: setting,
                label: label,
                value: options.first(where: \.isSelected)?.title ?? "",
                kind: .choice(options)
            )
        }

        title = rules.name.uppercased(with: locale)

        // Job
        let nameRow = typed(
            .name, "Name", rules.name,
            title: "Job name",
            message: "What you call this job.",
            text: rules.name,
            isNumber: false
        )

        // Pay
        var pay: [SettingRow] = [
            typed(
                .rate, "Hourly rate", rules.hourlyRate > 0 ? money(rules.hourlyRate) : "Not set",
                title: "Hourly rate",
                message: "Your pay for one hour, before tax. Leave it empty to track hours only.",
                text: rules.hourlyRate > 0 ? SettingText.number(rules.hourlyRate, locale: locale) : ""
            ),
            choice(
                .currency, "Currency",
                CurrencyChoice.options(current: rules.currencyCode, phone: locale.currency?.identifier).map { item in
                    SettingOption(id: item.code, title: item.title, isSelected: item.code == rules.currencyCode.uppercased())
                }
            ),
            choice(.paid, "Paid", PayPeriodKind.allCases.map { kind in
                SettingOption(id: kind.rawValue, title: SettingText.paid(kind), isSelected: kind == job.payPeriodKind)
            }),
        ]
        if job.payPeriodKind == .fortnightly || job.payPeriodKind == .fourWeekly {
            let current = PayPeriod.containing(
                input.today,
                kind: job.payPeriodKind,
                anchor: job.payPeriodAnchor,
                weekStartsOn: rules.weekStartsOn
            )
            pay.append(SettingRow(
                setting: .periodStart,
                label: "This pay period started",
                value: TimeText.shortDate(current.from, locale: locale),
                kind: .date(current.from)
            ))
        }
        pay.append(choice(.weekStarts, "Week starts", SettingText.weekdays(locale: locale).map { day in
            SettingOption(id: String(day.number), title: day.name, isSelected: day.number == rules.weekStartsOn)
        }))

        // Overtime
        var overtime: [SettingRow] = [
            choice(.overtime, "Overtime", OvertimeRule.allCases.map { rule in
                SettingOption(id: rule.rawValue, title: SettingText.overtime(rule), isSelected: rule == rules.otRule)
            }),
        ]
        let daily = rules.otRule == .daily || rules.otRule == .dailyDouble || rules.otRule == .dailyAndWeekly
        let weekly = rules.otRule == .weekly || rules.otRule == .dailyAndWeekly
        if daily {
            overtime.append(typed(
                .dailyAfter, "Starts after", hours(rules.dailyOTAfterMinutes) + " a day",
                title: "Overtime starts after",
                message: "Hours in one day before overtime starts. Type 8 or 7:30.",
                text: SettingText.hours(rules.dailyOTAfterMinutes)
            ))
        }
        if weekly {
            overtime.append(typed(
                .weeklyAfter, daily ? "Also after" : "Starts after", hours(rules.weeklyOTAfterMinutes) + " a week",
                title: "Overtime starts after",
                message: "Hours in one week before overtime starts. Type 40 or 37:30.",
                text: SettingText.hours(rules.weeklyOTAfterMinutes)
            ))
        }
        if rules.otRule == .dailyDouble {
            overtime.append(typed(
                .doubleAfter, "Double time after", hours(rules.dailyDoubleAfterMinutes) + " a day",
                title: "Double time starts after",
                message: "Hours in one day before double time starts. Type 12 or 11:30.",
                text: SettingText.hours(rules.dailyDoubleAfterMinutes)
            ))
        }
        if rules.otRule != .none {
            overtime.append(typed(
                .overtimeRate, "Overtime rate", times(rules.otMultiplier),
                title: "Overtime rate",
                message: "How many times your normal rate. Time and a half is 1.5.",
                text: SettingText.number(rules.otMultiplier, locale: locale)
            ))
        }
        if rules.otRule == .dailyDouble {
            overtime.append(typed(
                .doubleRate, "Double time rate", times(rules.doubleMultiplier),
                title: "Double time rate",
                message: "How many times your normal rate. Double time is 2.",
                text: SettingText.number(rules.doubleMultiplier, locale: locale)
            ))
        }

        // Shifts
        let usual: String
        if let start = job.defaultStartMinute, let end = job.defaultEndMinute {
            usual = TimeText.time(minuteOfDay: start, locale: locale) + " to " + TimeText.time(minuteOfDay: end, locale: locale)
        } else {
            usual = "Not set"
        }
        var breaks = Self.breakChoices
        if !breaks.contains(job.defaultBreakMinutes) {
            breaks = (breaks + [job.defaultBreakMinutes]).sorted()
        }
        let shifts: [SettingRow] = [
            SettingRow(setting: .usualHours, label: "Usual hours", value: usual, kind: .usualHours),
            choice(.usualBreak, "Usual unpaid break", breaks.map { minutes in
                SettingOption(
                    id: String(minutes),
                    title: minutes == 0 ? "None" : TimeText.minutes(minutes * 60),
                    isSelected: minutes == job.defaultBreakMinutes
                )
            }),
            choice(.rounding, "Round clock times", Self.roundingChoices.map { minutes in
                SettingOption(
                    id: String(minutes),
                    title: SettingText.rounding(minutes),
                    isSelected: minutes == rules.roundingMinutes
                )
            }),
        ]

        sections = [
            SettingSection(id: "job", title: "Job", rows: [nameRow]),
            SettingSection(id: "pay", title: "Pay", rows: pay),
            SettingSection(id: "overtime", title: "Overtime", rows: overtime),
            SettingSection(id: "shifts", title: "Shifts", rows: shifts),
        ]
        overtimeNote = rules.otRule == .none
            ? nil
            : "Overtime is worked out for each job on its own. A shift that runs into a new week counts in the week it started."
        footnote = "Pay shown is an estimate before tax. Overtime rules depend on your contract and local law."
    }
}

/// The words used for settings, and reading what the user typed.
public enum SettingText {
    /// "Every 2 weeks"
    public static func paid(_ kind: PayPeriodKind) -> String {
        switch kind {
        case .weekly: "Every week"
        case .fortnightly: "Every 2 weeks"
        case .fourWeekly: "Every 4 weeks"
        case .monthly: "Every month"
        case .semiMonthly: "Twice a month"
        }
    }

    public static func overtime(_ rule: OvertimeRule) -> String {
        switch rule {
        case .none: "Off"
        case .weekly: "Weekly"
        case .daily: "Daily"
        case .dailyDouble: "Daily, then double time"
        case .dailyAndWeekly: "Daily and weekly"
        }
    }

    public static func rounding(_ minutes: Int) -> String {
        switch minutes {
        case 0: "Off"
        case 1: "Nearest minute"
        default: "Nearest \(minutes) min"
        }
    }

    /// The seven days in the order this phone's region lists them, with the number saved for each
    /// (1 = Sunday … 7 = Saturday).
    public static func weekdays(locale: Locale) -> [(number: Int, name: String)] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        let names = calendar.standaloneWeekdaySymbols
        let first = min(7, max(1, calendar.firstWeekday))
        return (0..<7).map { offset in
            let number = (first - 1 + offset) % 7 + 1
            return (number, names.indices.contains(number - 1) ? names[number - 1] : "Day \(number)")
        }
    }

    /// A plain number the way this phone writes it: "1.5", or "1,5" in France. No grouping.
    public static func number(_ value: Decimal, locale: Locale) -> String {
        let plain = NSDecimalNumber(decimal: value).description(withLocale: Locale(identifier: "en_US_POSIX"))
        let separator = locale.decimalSeparator ?? "."
        return separator == "." ? plain : plain.replacingOccurrences(of: ".", with: separator)
    }

    /// Minutes as something easy to type again: 2400 is "40", 2250 is "37:30".
    public static func hours(_ minutes: Int) -> String {
        minutes % 60 == 0 ? "\(minutes / 60)" : HoursFormat.hoursMinutes(minutes * 60)
    }

    /// "40", "37.5", "37,5" or "37:30" as minutes. Nil if it is not a length of time.
    public static func parseHours(_ typed: String) -> Int? {
        let text = typed.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        if text.contains(":") {
            let parts = text.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count == 2, parts[1].count == 2,
                  parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } }),
                  let hours = Int(parts[0]), let minutes = Int(parts[1]), minutes < 60, hours < 1000 else {
                return nil
            }
            return hours * 60 + minutes
        }
        guard let value = parseNumber(text), value < 1000 else { return nil }
        let minutes = Money.round(value * 60, scale: 0)
        return NSDecimalNumber(decimal: minutes).intValue
    }

    /// "1.5", "1,5" or "x1.5" as a number. Nil if it is not one, or is below zero.
    public static func parseNumber(_ typed: String) -> Decimal? {
        var text = typed
            .trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: ",", with: ".")
        if let first = text.first, first == "x" || first == "X" || first == "×" {
            text.removeFirst()
        }
        let dots = text.filter { $0 == "." }.count
        guard !text.isEmpty, dots <= 1, text != ".",
              text.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }) else {
            return nil
        }
        return Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
    }
}

/// Changes to a job's settings. Each one either makes the change or says, in plain words, why not.
public enum JobEdit {
    /// Uses what the user typed for a setting. Returns the problem to show, or nil when it was saved.
    public static func type(_ typed: String, into setting: JobSetting, of job: inout JobRecord) -> String? {
        switch setting {
        case .name:
            let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return "Give the job a name." }
            guard name.count <= 40 else { return "Keep the name to 40 letters or fewer." }
            job.rules.name = name

        case .rate:
            let text = typed.trimmingCharacters(in: .whitespaces)
            if text.isEmpty || SettingText.parseNumber(text) == 0 {
                job.rules.hourlyRate = 0
                return nil
            }
            guard let rate = RateText.parse(text) else { return "Type the rate as a number, like 12.71." }
            job.rules.hourlyRate = rate

        case .weeklyAfter:
            guard let minutes = SettingText.parseHours(typed), minutes >= 1, minutes <= 168 * 60 else {
                return "Type the hours in a week, like 40 or 37:30."
            }
            job.rules.weeklyOTAfterMinutes = minutes

        case .dailyAfter:
            guard let minutes = SettingText.parseHours(typed), minutes >= 1, minutes < 24 * 60 else {
                return "Type the hours in a day, like 8 or 7:30."
            }
            job.rules.dailyOTAfterMinutes = minutes
            // Double time always starts later than overtime.
            if job.rules.dailyDoubleAfterMinutes <= minutes {
                job.rules.dailyDoubleAfterMinutes = min(24 * 60, minutes + 240)
            }

        case .doubleAfter:
            guard let minutes = SettingText.parseHours(typed), minutes <= 24 * 60 else {
                return "Type the hours in a day, like 12 or 11:30."
            }
            guard minutes > job.rules.dailyOTAfterMinutes else {
                let overtime = HoursFormat.hoursMinutes(job.rules.dailyOTAfterMinutes * 60)
                return "Double time has to start after overtime does (\(overtime) a day)."
            }
            job.rules.dailyDoubleAfterMinutes = minutes

        case .overtimeRate, .doubleRate:
            guard let multiplier = SettingText.parseNumber(typed), multiplier >= 1, multiplier <= 10 else {
                return "Type a number from 1 to 10, like 1.5."
            }
            if setting == .overtimeRate {
                job.rules.otMultiplier = multiplier
            } else {
                job.rules.doubleMultiplier = multiplier
            }

        case .currency, .paid, .periodStart, .weekStarts, .overtime, .usualHours, .usualBreak, .rounding:
            return "This setting is picked from a list."
        }
        return nil
    }

    /// Uses the option picked from a list. Unknown options change nothing.
    public static func choose(_ option: String, for setting: JobSetting, of job: inout JobRecord, today: LocalDate) {
        switch setting {
        case .paid:
            guard let kind = PayPeriodKind(rawValue: option), kind != job.payPeriodKind else { return }
            job.payPeriodKind = kind
            // A new two- or four-week cycle starts with the week we are in, until the user says otherwise.
            if kind == .fortnightly || kind == .fourWeekly {
                job.payPeriodAnchor = today.startOfWeek(weekStartsOn: job.rules.weekStartsOn)
            }
        case .currency:
            // Only the sign changes. Rates and saved hours stay exactly as they were typed.
            guard CurrencyChoice.isCode(option) else { return }
            job.rules.currencyCode = option.uppercased()
        case .weekStarts:
            guard let day = Int(option), (1...7).contains(day) else { return }
            job.rules.weekStartsOn = day
        case .overtime:
            guard let rule = OvertimeRule(rawValue: option) else { return }
            job.rules.otRule = rule
            if rule == .dailyDouble, job.rules.dailyDoubleAfterMinutes <= job.rules.dailyOTAfterMinutes {
                job.rules.dailyDoubleAfterMinutes = min(24 * 60, job.rules.dailyOTAfterMinutes + 240)
            }
        case .usualBreak:
            guard let minutes = Int(option), (0...600).contains(minutes) else { return }
            job.defaultBreakMinutes = minutes
        case .rounding:
            guard let minutes = Int(option), JobSettingsModel.roundingChoices.contains(minutes) else { return }
            job.rules.roundingMinutes = minutes
        case .name, .rate, .periodStart, .weeklyAfter, .dailyAfter, .doubleAfter, .overtimeRate, .doubleRate, .usualHours:
            return
        }
    }

    /// Sets the usual start and end (minutes of the day), or clears both with nil.
    public static func setUsualHours(start: Int?, end: Int?, of job: inout JobRecord) {
        if let start, let end {
            job.defaultStartMinute = ((start % 1440) + 1440) % 1440
            job.defaultEndMinute = ((end % 1440) + 1440) % 1440
        } else {
            job.defaultStartMinute = nil
            job.defaultEndMinute = nil
        }
    }

    /// Says which day a two- or four-week pay period started on. Every other period follows from it.
    public static func setColour(_ colour: JobColour, of job: inout JobRecord) {
        job.colourHex = colour.hex
    }

    public static func setPeriodStart(_ date: LocalDate, of job: inout JobRecord) {
        job.payPeriodAnchor = date
    }
}

/// One job in the Settings list.
public struct JobListRow: Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    /// "£12.71 an hour, paid every 2 weeks"
    public var summary: String
    public var colour: JobColour
}

/// The jobs part of the Settings screen.
public struct SettingsScreenModel: Hashable, Sendable {
    public var jobs: [JobListRow]
    public var archived: [JobListRow]
    /// The last open job cannot be archived: the app always needs one to clock in to.
    public var canArchive: Bool

    public init(jobs all: [JobRecord], locale: Locale) {
        func row(_ job: JobRecord) -> JobListRow {
            let rate = job.rules.hourlyRate > 0
                ? MoneyText.string(job.rules.hourlyRate, currencyCode: job.rules.currencyCode, locale: locale) + " an hour"
                : "Hours only"
            let paid = SettingText.paid(job.payPeriodKind)
            return JobListRow(
                id: job.rules.id,
                name: job.rules.name,
                summary: rate + ", paid " + paid.prefix(1).lowercased() + paid.dropFirst(),
                colour: JobColour(hex: job.colourHex)
            )
        }
        let sorted = all.sorted { ($0.sortIndex, $0.rules.name) < ($1.sortIndex, $1.rules.name) }
        jobs = sorted.filter { !$0.isArchived }.map(row)
        archived = sorted.filter(\.isArchived).map(row)
        canArchive = jobs.count > 1
    }

    /// A name for a new job that is not already taken: "New job", "New job 2".
    public static func newJobName(existing: [String]) -> String {
        let taken = Set(existing.map { $0.lowercased() })
        if !taken.contains("new job") { return "New job" }
        var number = 2
        while taken.contains("new job \(number)") { number += 1 }
        return "New job \(number)"
    }
}
