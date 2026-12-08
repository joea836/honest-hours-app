import ScreenModels
import SwiftUI
import UIKit

/// The two optional reminders. Both are off until switched on here, and the phone is only asked
/// for permission the first time one is turned on.
struct RemindersScreen: View {
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("reminders") private var stored = ""

    @State private var permission = ReminderScheduler.Permission.allowed
    @State private var changes = 0

    private var settings: ReminderSettings {
        ReminderSettings(stored: stored)
    }

    var body: some View {
        RemindersLayout(
            model: RemindersModel(settings, locale: locale),
            settings: settings,
            isBlocked: permission == .denied && settings.needsPermission,
            onStillClockedIn: {
                let turningOn = !settings.stillClockedIn
                afterAsking(if: turningOn) { $0.stillClockedIn = turningOn }
            },
            onHours: { option in
                change { ReminderEdit.setHours(option, in: &$0) }
            },
            onLogHours: {
                let turningOn = !settings.logHours
                afterAsking(if: turningOn) { $0.logHours = turningOn }
            },
            onDay: { weekday in
                change { ReminderEdit.toggleDay(weekday, in: &$0) }
            },
            onTime: { minute in
                change { ReminderEdit.setTime(minuteOfDay: minute, in: &$0) }
            },
            onOpenPhoneSettings: {
                if let link = URL(string: UIApplication.openNotificationSettingsURLString) {
                    UIApplication.shared.open(link)
                }
            }
        )
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("REMINDERS")
                    .font(Theme.display(22))
                    .tracking(2)
                    .foregroundStyle(Theme.text)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("remindersTitle")
            }
        }
        .toolbarBackground(Theme.ground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .sensoryFeedback(.selection, trigger: changes)
        // Checked again on coming back from the phone's Settings.
        .task(id: scenePhase == .active) {
            permission = await ReminderScheduler.permission()
        }
    }

    private func change(_ edit: (inout ReminderSettings) -> Void) {
        var next = settings
        edit(&next)
        guard next != settings else { return }
        stored = next.stored
        changes += 1
    }

    /// Turning a reminder on asks the phone's permission first (once), so that the reminder is
    /// only scheduled after the answer is known. Turning one off never asks.
    private func afterAsking(if turningOn: Bool, _ edit: @escaping (inout ReminderSettings) -> Void) {
        guard turningOn else {
            change(edit)
            return
        }
        Task {
            permission = await ReminderScheduler.permissionAfterAsking()
            change(edit)
        }
    }
}

/// The Reminders screen drawn from a ready-made model.
struct RemindersLayout: View {
    let model: RemindersModel
    let settings: ReminderSettings
    /// The phone has notifications turned off for this app.
    var isBlocked = false
    let onStillClockedIn: () -> Void
    let onHours: (String) -> Void
    let onLogHours: () -> Void
    let onDay: (Int) -> Void
    let onTime: (Int) -> Void
    var onOpenPhoneSettings: () -> Void = {}

    private static let utc = TimeZone(identifier: "UTC")!

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if isBlocked {
                    blockedNote
                        .padding(.top, 12)
                }

                SettingHeading(title: "While you’re clocked in")
                SettingCard {
                    SwitchRow(
                        title: "Still clocked in?",
                        detail: model.stillClockedInText,
                        isOn: settings.stillClockedIn,
                        identifier: "reminder-stillClockedIn",
                        action: onStillClockedIn
                    )
                    if settings.stillClockedIn {
                        SettingDivider()
                        Menu {
                            ForEach(model.hourOptions) { option in
                                Button { onHours(option.id) } label: {
                                    if option.isSelected {
                                        Label(option.title, systemImage: "checkmark")
                                    } else {
                                        Text(option.title)
                                    }
                                }
                            }
                        } label: {
                            SettingRowFace(label: "Remind me", value: model.stillClockedInText)
                        }
                        .accessibilityLabel("Remind me")
                        .accessibilityValue(model.stillClockedInText)
                        .accessibilityIdentifier("reminder-hours")
                    }
                }
                note("One nudge if a shift runs this long, in case you forgot to clock out.")

                SettingHeading(title: "Each week")
                SettingCard {
                    SwitchRow(
                        title: "Log your hours",
                        detail: model.logHoursText,
                        isOn: settings.logHours,
                        identifier: "reminder-logHours",
                        action: onLogHours
                    )
                    if settings.logHours {
                        SettingDivider()
                        HStack(spacing: 6) {
                            ForEach(model.days) { day in
                                dayButton(day)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 12)
                        SettingDivider()
                        timeRow
                    }
                }
                if let hint = model.hint {
                    Text(hint)
                        .font(Theme.body(13, .semibold))
                        .foregroundStyle(Theme.accentInk)
                        .padding(.top, 8)
                        .accessibilityIdentifier("reminderHint")
                }
                note("For when you add your shifts by hand at the end of the week.")

                Text("These are the only two notifications Honest Hours sends. No marketing, ever.")
                    .font(Theme.body(13))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 24)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(Theme.ground.ignoresSafeArea())
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(Theme.body(13))
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 8)
    }

    private var blockedNote: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Notifications are turned off for Honest Hours on this phone, so reminders can’t reach you.")
                .font(Theme.body(15))
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            Button("Open Settings", action: onOpenPhoneSettings)
                .font(Theme.body(16, .semibold))
                .foregroundStyle(Theme.accentInk)
                .frame(minHeight: 44)
                .accessibilityIdentifier("openPhoneSettings")
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityIdentifier("remindersBlocked")
    }

    private func dayButton(_ day: ReminderDay) -> some View {
        Button { onDay(day.id) } label: {
            Text(day.short)
                .font(Theme.body(14, .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(day.isOn ? Theme.ground : Theme.text)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(day.isOn ? Theme.text : Theme.ground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(day.name)
        .accessibilityValue(day.isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
        .accessibilityIdentifier("reminderDay-\(day.id)")
    }

    private var timeRow: some View {
        // Plain minutes of the day: this is a time on the clock, not one real moment.
        let time = Binding<Date>(
            get: { Date(timeIntervalSinceReferenceDate: TimeInterval(settings.logHoursMinute * 60)) },
            set: { picked in
                onTime(Int((picked.timeIntervalSinceReferenceDate / 60).rounded()))
            }
        )
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Self.utc
        return PickerButton(
            kind: .time,
            title: "Reminder time",
            valueText: model.timeText,
            value: time,
            calendar: calendar,
            identifier: "reminderTime"
        ) {
            SettingRowFace(label: "Time", value: model.timeText)
        }
    }
}

/// A row that turns something on or off. The whole row is the button.
struct SwitchRow: View {
    let title: String
    /// What it is set to, in words: "Off", "After 12 hours", "Fridays at 18:00".
    let detail: String
    let isOn: Bool
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(Theme.body(17, .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    Text(detail)
                        .font(Theme.body(14))
                        .monospacedDigit()
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 8)
                SwitchMark(isOn: isOn)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(title)
        .accessibilityValue(spoken)
        .accessibilityAddTraits(.isToggle)
        .accessibilityIdentifier(identifier)
    }

    /// "Off", "On", or "On, Fridays at 18:00".
    private var spoken: String {
        guard isOn else { return "Off" }
        return detail == "Off" ? "On" : "On, " + detail
    }
}

/// The app's own on/off switch: yellow and to the right when on.
struct SwitchMark: View {
    let isOn: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Capsule()
            .fill(isOn ? Theme.accent : Theme.track)
            .frame(width: 52, height: 32)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle()
                    .fill(isOn ? Theme.onAccent : Theme.text)
                    .frame(width: 26, height: 26)
                    .padding(3)
            }
            .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: isOn)
            .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        RemindersLayout(
            model: RemindersModel(
                ReminderSettings(stillClockedIn: true, logHours: true),
                locale: Locale(identifier: "en_GB")
            ),
            settings: ReminderSettings(stillClockedIn: true, logHours: true),
            onStillClockedIn: {},
            onHours: { _ in },
            onLogHours: {},
            onDay: { _ in },
            onTime: { _ in }
        )
    }
    .preferredColorScheme(.dark)
}
#endif
