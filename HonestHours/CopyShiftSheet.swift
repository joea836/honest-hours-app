import PayEngine
import ScreenModels
import SwiftUI

/// Copies one shift to other days: tap a shortcut or pick days on the calendar.
struct CopyShiftSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    let request: CopyRequest
    let onCopy: ([LocalDate]) -> Void

    @State private var picked: Set<DateComponents> = []

    private var zone: TimeZone {
        TimeZone(identifier: request.shift.timeZoneID) ?? .current
    }

    private var calendar: Calendar {
        Calendar.picker(zone: zone, locale: locale, weekStartsOn: request.weekStartsOn)
    }

    private var shiftDay: LocalDate {
        LocalDate(request.shift.start, in: zone)
    }

    private func localDay(_ item: DateComponents) -> LocalDate? {
        guard let year = item.year, let month = item.month, let day = item.day else { return nil }
        return LocalDate(year: year, month: month, day: day)
    }

    /// The days picked, each once, in order. The shift's own day is left out: that would be a double entry.
    private var dates: [LocalDate] {
        Set(picked.compactMap { localDay($0) }).subtracting([shiftDay]).sorted()
    }

    /// The same shape of value the calendar uses.
    private func parts(_ date: LocalDate) -> DateComponents {
        let noon = WallClock.instant(on: date, minuteOfDay: 720, in: zone).instant
        return calendar.dateComponents([.calendar, .era, .year, .month, .day], from: noon)
    }

    private struct Shortcut: Identifiable {
        let id: String
        let title: String
        /// Days after the shift's own day.
        let days: [Int]
    }

    private let shortcuts = [
        Shortcut(id: "nextDay", title: "Next day", days: [1]),
        Shortcut(id: "nextFour", title: "Next 4 days", days: [1, 2, 3, 4]),
        Shortcut(id: "weekLater", title: "A week later", days: [7]),
    ]

    private func isOn(_ days: [Int]) -> Bool {
        let chosen = Set(dates)
        return days.allSatisfy { chosen.contains(shiftDay.adding(days: $0)) }
    }

    private func toggle(_ days: [Int]) {
        let wanted = Set(days.map { shiftDay.adding(days: $0) })
        if isOn(days) {
            picked = picked.filter { item in
                guard let itemDay = localDay(item) else { return true }
                return !wanted.contains(itemDay)
            }
        } else {
            let chosen = Set(dates)
            for date in wanted where !chosen.contains(date) {
                picked.insert(parts(date))
            }
        }
    }

    var body: some View {
        let count = dates.count
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                Text("COPY SHIFT")
                    .font(Theme.display(22))
                    .tracking(2)
                    .foregroundStyle(Theme.text)
                    .accessibilityAddTraits(.isHeader)
                HStack {
                    Button("Cancel") { dismiss() }
                        .font(Theme.body(17, .medium))
                        .foregroundStyle(Theme.muted)
                        .frame(minHeight: 44)
                    Spacer()
                }
            }
            .frame(minHeight: 44)

            Text(request.summary)
                .font(Theme.body(16, .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.text)
                .padding(.top, 12)
            Text("Pick the days to copy it to. The times, break and rate are kept.")
                .font(Theme.body(15))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)

            HStack(spacing: 6) {
                ForEach(shortcuts) { shortcut in
                    Button { toggle(shortcut.days) } label: {
                        ChipLabel(title: shortcut.title, isSelected: isOn(shortcut.days))
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityAddTraits(isOn(shortcut.days) ? .isSelected : [])
                    .accessibilityIdentifier("copy-\(shortcut.id)")
                }
            }
            .padding(.top, 16)

            ScrollView {
                MultiDatePicker("Days to copy to", selection: $picked)
                    .environment(\.calendar, calendar)
                    .environment(\.timeZone, zone)
            }
            .scrollIndicators(.hidden)
            .padding(.top, 8)

            Button {
                onCopy(dates)
                dismiss()
            } label: {
                BigButtonLabel(
                    title: count == 0 ? "PICK A DAY" : (count == 1 ? "COPY TO 1 DAY" : "COPY TO \(count) DAYS"),
                    height: 72,
                    fontSize: 30,
                    fill: Theme.text
                )
            }
            .buttonStyle(PressStyle())
            .disabled(count == 0)
            .opacity(count == 0 ? 0.4 : 1)
            .padding(.top, 12)
            .accessibilityIdentifier("copyConfirmButton")
        }
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .padding(.bottom, 16)
        .background(Theme.ground.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
        .presentationDragIndicator(.hidden)
    }
}
