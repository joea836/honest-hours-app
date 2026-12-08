import Foundation
import PayEngine

/// The two optional reminders. Both are off until the user turns them on.
public struct ReminderSettings: Hashable, Codable, Sendable {
    /// "Still clocked in?" after this many hours on one shift.
    public var stillClockedIn: Bool
    public var stillClockedInAfterHours: Int
    /// "Log your hours" on chosen days at a set time.
    public var logHours: Bool
    /// Calendar weekdays, 1 = Sunday … 7 = Saturday.
    public var logHoursWeekdays: Set<Int>
    /// Minutes after midnight, on the phone's own clock.
    public var logHoursMinute: Int

    public static let hourChoices = [8, 10, 12, 14, 16]

    public init(
        stillClockedIn: Bool = false,
        stillClockedInAfterHours: Int = 12,
        logHours: Bool = false,
        logHoursWeekdays: Set<Int> = [6],
        logHoursMinute: Int = 18 * 60
    ) {
        self.stillClockedIn = stillClockedIn
        self.stillClockedInAfterHours = stillClockedInAfterHours
        self.logHours = logHours
        self.logHoursWeekdays = logHoursWeekdays
        self.logHoursMinute = logHoursMinute
    }

    /// True when at least one reminder is on, so the phone's permission is needed.
    public var needsPermission: Bool {
        stillClockedIn || (logHours && !logHoursWeekdays.isEmpty)
    }

    /// The settings as one line of text, for saving on the phone and in the backup file.
    public var stored: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(self) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// Reads saved settings. Anything unreadable or out of range falls back to the safe default: off.
    public init(stored: String) {
        guard let data = stored.data(using: .utf8),
              var saved = try? JSONDecoder().decode(ReminderSettings.self, from: data) else {
            self.init()
            return
        }
        saved.stillClockedInAfterHours = min(24, max(1, saved.stillClockedInAfterHours))
        saved.logHoursWeekdays = saved.logHoursWeekdays.filter { (1...7).contains($0) }
        saved.logHoursMinute = min(1439, max(0, saved.logHoursMinute))
        self = saved
    }
}

/// One notification the phone should have waiting.
public struct PlannedReminder: Hashable, Sendable, Identifiable {
    public enum Trigger: Hashable, Sendable {
        /// Once, at this moment.
        case at(Date)
        /// Every week on this weekday (1 = Sunday) at this minute of the day, on the phone's clock.
        case weekly(weekday: Int, minuteOfDay: Int)
    }

    public var id: String
    public var title: String
    public var body: String
    public var trigger: Trigger
}

/// A shift that is running, with the name of its job.
public struct RunningShift: Hashable, Sendable {
    public var jobName: String
    public var session: ClockSession

    public init(jobName: String, session: ClockSession) {
        self.jobName = jobName
        self.session = session
    }
}

public enum ReminderPlan {
    /// Every id this app ever schedules starts with one of these, so old ones can be cleared safely.
    public static let stillClockedInPrefix = "stillClockedIn-"
    public static let logHoursPrefix = "logHours-"

    /// Everything that should be waiting right now. The app replaces whatever is scheduled with
    /// this list, so turning a reminder off, clocking out or changing a time all just work.
    public static func plan(
        settings: ReminderSettings,
        running: [RunningShift],
        now: Date,
        locale: Locale
    ) -> [PlannedReminder] {
        var planned: [PlannedReminder] = []

        if settings.stillClockedIn {
            for shift in running.sorted(by: { $0.session.start < $1.session.start }) {
                let due = shift.session.start.addingTimeInterval(TimeInterval(settings.stillClockedInAfterHours * 3600))
                // One that is already due has either been shown or was missed. Never fire late.
                guard due > now else { continue }
                let zone = TimeZone(identifier: shift.session.timeZoneID) ?? TimeZone(identifier: "UTC")!
                let since = TimeText.time(shift.session.start, in: zone, locale: locale)
                planned.append(PlannedReminder(
                    id: stillClockedInPrefix + shift.session.shiftID.uuidString,
                    title: "Still clocked in?",
                    body: "You clocked in to \(shift.jobName) at \(since), "
                        + "\(settings.stillClockedInAfterHours) hours ago. Clock out if you’ve finished.",
                    trigger: .at(due)
                ))
            }
        }

        if settings.logHours {
            for weekday in settings.logHoursWeekdays.sorted() where (1...7).contains(weekday) {
                planned.append(PlannedReminder(
                    id: logHoursPrefix + String(weekday),
                    title: "Log your hours",
                    body: "Add this week’s shifts while you remember them.",
                    trigger: .weekly(weekday: weekday, minuteOfDay: settings.logHoursMinute)
                ))
            }
        }
        return planned
    }
}

/// One day that can be switched on or off for the "log your hours" reminder.
public struct ReminderDay: Hashable, Sendable, Identifiable {
    /// 1 = Sunday … 7 = Saturday.
    public var id: Int
    /// "Mon"
    public var short: String
    /// "Monday"
    public var name: String
    public var isOn: Bool
}

/// What the Reminders screen shows.
public struct RemindersModel: Hashable, Sendable {
    /// "Off" or "After 12 hours". Also the value shown on the Settings row.
    public var stillClockedInText: String
    public var hourOptions: [SettingOption]
    /// "Off", "Fridays at 18:00", "Mon, Wed and Fri at 18:00", "Every day at 18:00".
    public var logHoursText: String
    public var days: [ReminderDay]
    public var timeText: String
    /// One line for the Settings list: "Off", "1 on" or "2 on".
    public var summary: String
    /// Shown when "log your hours" is on but no day is picked.
    public var hint: String?

    public init(_ settings: ReminderSettings, locale: Locale) {
        stillClockedInText = settings.stillClockedIn ? "After \(settings.stillClockedInAfterHours) hours" : "Off"
        var hours = ReminderSettings.hourChoices
        if !hours.contains(settings.stillClockedInAfterHours) {
            hours = (hours + [settings.stillClockedInAfterHours]).sorted()
        }
        hourOptions = hours.map {
            SettingOption(id: String($0), title: "After \($0) hours", isSelected: $0 == settings.stillClockedInAfterHours)
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        let shortNames = calendar.shortStandaloneWeekdaySymbols
        let order = SettingText.weekdays(locale: locale)
        days = order.map { day in
            ReminderDay(
                id: day.number,
                short: shortNames.indices.contains(day.number - 1) ? shortNames[day.number - 1] : day.name,
                name: day.name,
                isOn: settings.logHoursWeekdays.contains(day.number)
            )
        }
        timeText = TimeText.time(minuteOfDay: settings.logHoursMinute, locale: locale)

        let chosen = days.filter(\.isOn)
        let weekdaysOnly = Set(chosen.map(\.id)) == [2, 3, 4, 5, 6]
        let which: String
        switch chosen.count {
        case 0: which = ""
        case 7: which = "Every day"
        case 1: which = chosen[0].name + "s"
        case _ where weekdaysOnly: which = "Weekdays"
        default:
            let names = chosen.map(\.short)
            which = names.dropLast().joined(separator: ", ") + " and " + (names.last ?? "")
        }
        let logOn = settings.logHours && !chosen.isEmpty
        logHoursText = logOn ? which + " at " + timeText : "Off"
        hint = settings.logHours && chosen.isEmpty ? "Pick at least one day." : nil

        let count = (settings.stillClockedIn ? 1 : 0) + (logOn ? 1 : 0)
        summary = count == 0 ? "Off" : "\(count) on"
    }
}

/// Changes to the reminder settings.
public enum ReminderEdit {
    public static func toggleDay(_ weekday: Int, in settings: inout ReminderSettings) {
        guard (1...7).contains(weekday) else { return }
        if settings.logHoursWeekdays.contains(weekday) {
            settings.logHoursWeekdays.remove(weekday)
        } else {
            settings.logHoursWeekdays.insert(weekday)
        }
    }

    public static func setHours(_ option: String, in settings: inout ReminderSettings) {
        guard let hours = Int(option), (1...24).contains(hours) else { return }
        settings.stillClockedInAfterHours = hours
    }

    public static func setTime(minuteOfDay: Int, in settings: inout ReminderSettings) {
        settings.logHoursMinute = ((minuteOfDay % 1440) + 1440) % 1440
    }
}
