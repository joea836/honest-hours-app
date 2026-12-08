import SwiftUI

/// A date or a time shown in the app's own type. Tapping it opens Apple's calendar or time wheels
/// in a small pop-up beside it.
struct PickerButton<Label: View>: View {
    enum Kind {
        /// A calendar. Picking a day closes it.
        case day
        /// Hour and minute wheels. Tapping outside closes them.
        case time
    }

    let kind: Kind
    /// What VoiceOver calls it: "Date", "Start time".
    let title: String
    /// What it is set to now, as shown: "Tue 8 Dec", "22:00".
    let valueText: String
    @Binding var value: Date
    /// The calendar to draw with: its time zone and first day of the week are used.
    let calendar: Calendar
    let identifier: String
    @ViewBuilder let label: () -> Label

    @State private var isOpen = false

    var body: some View {
        Button { isOpen = true } label: { label() }
            .buttonStyle(PressStyle())
            .accessibilityLabel(title)
            .accessibilityValue(valueText)
            .accessibilityHint(kind == .day ? "Opens a calendar" : "Opens the time wheels")
            .accessibilityIdentifier(identifier)
            .popover(isPresented: $isOpen) {
                picker
                    .labelsHidden()
                    .environment(\.calendar, calendar)
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.colorScheme, .dark)
                    .tint(Theme.accent)
                    .padding(12)
                    .presentationCompactAdaptation(.popover)
                    .presentationBackground(Theme.surface)
            }
    }

    @ViewBuilder private var picker: some View {
        switch kind {
        case .day:
            DatePicker(title, selection: $value, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .frame(width: 320, height: 330)
                .accessibilityIdentifier("calendar")
                .onChange(of: value) { isOpen = false }
        case .time:
            DatePicker(title, selection: $value, displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel)
                .frame(width: 220, height: 180)
                .accessibilityIdentifier("timeWheels")
        }
    }
}
