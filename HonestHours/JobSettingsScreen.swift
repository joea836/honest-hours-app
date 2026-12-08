import HoursStore
import PayEngine
import ScreenModels
import SwiftData
import SwiftUI

/// One job's settings: pay, overtime and the defaults for new shifts. Every change saves straight away.
struct JobSettingsScreen: View {
    @Environment(\.modelContext) private var context
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss

    let job: Job
    let allJobs: [Job]

    @State private var asking: SettingRow?
    @State private var typed = ""
    @State private var problem: String?
    @State private var editingHours = false
    @State private var confirmingArchive = false
    @State private var saves = 0

    private var today: LocalDate {
        LocalDate(AppClock.now(), in: .current)
    }

    private var canArchive: Bool {
        !job.isArchived && allJobs.contains { !$0.isArchived && $0.id != job.id }
    }

    var body: some View {
        let record = job.record
        let model = JobSettingsModel(JobSettingsInput(job: record, today: today, locale: locale))
        JobSettingsLayout(
            model: model,
            weekStartsOn: record.rules.weekStartsOn,
            colour: JobColour(hex: record.colourHex),
            onColour: { picked in
                change { JobEdit.setColour(picked, of: &$0) }
            },
            canArchive: canArchive,
            onType: { row in
                if case .typed(let prompt) = row.kind {
                    typed = prompt.text
                    asking = row
                }
            },
            onChoose: { setting, option in
                change { JobEdit.choose(option, for: setting, of: &$0, today: today) }
            },
            onDate: { date in
                change { JobEdit.setPeriodStart(date, of: &$0) }
            },
            onUsualHours: { editingHours = true },
            onArchive: { confirmingArchive = true }
        )
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 10) {
                    JobDot(colour: JobColour(hex: record.colourHex))
                    Text(model.title)
                        .font(Theme.display(22))
                        .tracking(2)
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("jobSettingsTitle")
                }
            }
        }
        .toolbarBackground(Theme.ground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .sensoryFeedback(.selection, trigger: saves)
        .alert(prompt?.title ?? "", isPresented: showingPrompt) {
            TextField(asking?.label ?? "", text: $typed)
                .keyboardType(prompt?.isNumber == true ? .numbersAndPunctuation : .default)
                .autocorrectionDisabled()
                .accessibilityIdentifier("settingField")
            Button("Save") {
                if let row = asking { save(typed, into: row.setting) }
                asking = nil
            }
            Button("Cancel", role: .cancel) { asking = nil }
        } message: {
            Text(prompt?.message ?? "")
        }
        .alert("That didn’t work", isPresented: showingProblem) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
        .confirmationDialog("Archive \(job.name)?", isPresented: $confirmingArchive, titleVisibility: .visible) {
            Button("Archive job") { archive() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It leaves the Clock and Timesheet. Its shifts are kept, and you can bring it back from Settings.")
        }
        .sheet(isPresented: $editingHours) {
            UsualHoursSheet(
                start: record.defaultStartMinute,
                end: record.defaultEndMinute
            ) { start, end in
                change { JobEdit.setUsualHours(start: start, end: end, of: &$0) }
            }
        }
    }

    private var prompt: SettingPrompt? {
        if case .typed(let prompt)? = asking?.kind { return prompt }
        return nil
    }

    private var showingPrompt: Binding<Bool> {
        Binding(
            get: { asking != nil },
            set: { if !$0 { asking = nil } }
        )
    }

    private var showingProblem: Binding<Bool> {
        Binding(
            get: { problem != nil },
            set: { if !$0 { problem = nil } }
        )
    }

    // MARK: - Saving

    private func change(_ edit: (inout JobRecord) -> Void) {
        var record = job.record
        edit(&record)
        store(record)
    }

    private func save(_ text: String, into setting: JobSetting) {
        var record = job.record
        if let trouble = JobEdit.type(text, into: setting, of: &record) {
            problem = trouble
        } else {
            store(record)
        }
    }

    private func store(_ record: JobRecord) {
        guard record != job.record else { return }
        do {
            try JobStore.save(record, to: job, context: context)
            saves += 1
        } catch {
            problem = "That change wasn’t saved. Please try again."
        }
    }

    private func archive() {
        do {
            try JobStore.archive(job, among: allJobs, context: context)
            dismiss()
        } catch JobStoreError.clockedIn {
            problem = "You’re clocked in to this job. Clock out first, then archive it."
        } catch JobStoreError.lastOpenJob {
            problem = "This is your only job. Add another before archiving this one."
        } catch {
            problem = "The job wasn’t archived. Please try again."
        }
    }
}

/// The job settings drawn from a ready-made model.
struct JobSettingsLayout: View {
    let model: JobSettingsModel
    /// The job's first day of the week (1 = Sunday), for the calendar.
    var weekStartsOn = 2
    var colour = JobColour.yellow
    var onColour: (JobColour) -> Void = { _ in }
    let canArchive: Bool
    let onType: (SettingRow) -> Void
    let onChoose: (JobSetting, String) -> Void
    let onDate: (LocalDate) -> Void
    let onUsualHours: () -> Void
    let onArchive: () -> Void

    @Environment(\.locale) private var locale

    /// The dot that marks this job wherever its name is shown.
    private var colourRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Colour")
                .font(Theme.body(17))
                .foregroundStyle(Theme.text)
            HStack(spacing: 0) {
                ForEach(JobColour.allCases, id: \.self) { option in
                    Button { onColour(option) } label: {
                        Circle()
                            .fill(option.colour)
                            .overlay { Circle().strokeBorder(Theme.dotEdge, lineWidth: 1) }
                            .frame(width: 26, height: 26)
                            .padding(5)
                            .overlay(
                                Circle().strokeBorder(option == colour ? Theme.text : .clear, lineWidth: 2)
                            )
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(option.name)
                    .accessibilityAddTraits(option == colour ? .isSelected : [])
                    .accessibilityIdentifier("colour-" + String(describing: option))
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.top, 12)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("colourRow")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(model.sections) { section in
                    SettingHeading(title: section.title)
                    SettingCard {
                        ForEach(Array(section.rows.enumerated()), id: \.element.id) { index, row in
                            if index > 0 { SettingDivider() }
                            control(row)
                        }
                    }
                    if section.id == model.sections.first?.id {
                        colourRow
                    }
                    if section.id == "overtime", let note = model.overtimeNote {
                        Text(note)
                            .font(Theme.body(13))
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 8)
                            .accessibilityIdentifier("overtimeNote")
                    }
                }

                Text(model.footnote)
                    .font(Theme.body(13))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 20)

                if canArchive {
                    Button(action: onArchive) {
                        Text("Archive this job")
                            .font(Theme.body(17, .semibold))
                            .foregroundStyle(Theme.text)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .overlay {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(Theme.ring, lineWidth: 1.5)
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .padding(.top, 20)
                    .accessibilityIdentifier("archiveJobButton")
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(Theme.ground.ignoresSafeArea())
    }

    /// Each kind of row opens its own way: a box to type in, a short list, a calendar or the usual hours.
    @ViewBuilder private func control(_ row: SettingRow) -> some View {
        let identifier = "setting-" + row.id
        switch row.kind {
        case .typed:
            Button { onType(row) } label: { face(row) }
                .buttonStyle(PressStyle())
                .accessibilityIdentifier(identifier)

        case .choice(let options):
            Menu {
                ForEach(options) { option in
                    Button { onChoose(row.setting, option.id) } label: {
                        if option.isSelected {
                            Label(option.title, systemImage: "checkmark")
                        } else {
                            Text(option.title)
                        }
                    }
                }
            } label: {
                face(row)
            }
            .accessibilityLabel(row.label)
            .accessibilityValue(row.value)
            .accessibilityIdentifier(identifier)

        case .usualHours:
            Button(action: onUsualHours) { face(row) }
                .buttonStyle(PressStyle())
                .accessibilityIdentifier(identifier)

        case .date(let day):
            PickerButton(
                kind: .day,
                title: row.label,
                valueText: row.value,
                value: Binding(
                    get: { WallClock.instant(on: day, minuteOfDay: 720, in: .current).instant },
                    set: { onDate(LocalDate($0, in: .current)) }
                ),
                calendar: .picker(zone: .current, locale: locale, weekStartsOn: weekStartsOn),
                identifier: identifier
            ) {
                face(row)
            }
        }
    }

    private func face(_ row: SettingRow) -> some View {
        SettingRowFace(label: row.label, value: row.value)
    }
}

/// The times a new shift starts out with for this job.
struct UsualHoursSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    let hadHours: Bool
    let onSave: (Int?, Int?) -> Void

    @State private var start: Int
    @State private var end: Int

    private static let utc = TimeZone(identifier: "UTC")!

    init(start: Int?, end: Int?, onSave: @escaping (Int?, Int?) -> Void) {
        hadHours = start != nil && end != nil
        self.onSave = onSave
        _start = State(initialValue: start ?? 9 * 60)
        _end = State(initialValue: end ?? 17 * 60)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                Text("USUAL HOURS")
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
                    if hadHours {
                        Button("Clear") {
                            onSave(nil, nil)
                            dismiss()
                        }
                        .font(Theme.body(17, .medium))
                        .foregroundStyle(Theme.muted)
                        .frame(minHeight: 44)
                        .accessibilityLabel("Clear usual hours")
                        .accessibilityIdentifier("clearUsualHours")
                    }
                }
            }
            .frame(minHeight: 44)

            Text("New shifts for this job start out with these times. You can change them on any shift.")
                .font(Theme.body(15))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)

            timeRow("Start", minute: $start)
                .padding(.top, 8)
            timeRow("End", minute: $end)

            Text(end <= start ? "Ends the next day" : "Ends the same day")
                .font(Theme.body(15, .semibold))
                .foregroundStyle(end <= start ? Theme.accentInk : Theme.muted)
                .padding(.top, 12)
                .accessibilityIdentifier("usualEndsLine")

            Spacer(minLength: 16)

            Button {
                onSave(start, end)
                dismiss()
            } label: {
                BigButtonLabel(title: "SAVE", height: 72, fontSize: 30, fill: Theme.text, ink: Theme.ground)
            }
            .buttonStyle(PressStyle())
            .accessibilityIdentifier("saveUsualHours")
        }
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .padding(.bottom, 16)
        .background(Theme.ground.ignoresSafeArea())
        .appAppearance()
        .presentationDetents([.height(440)])
        .presentationDragIndicator(.hidden)
    }

    private func timeRow(_ label: String, minute: Binding<Int>) -> some View {
        // Plain minutes of the day, away from any clock change: these are usual times, not one real day.
        let time = Binding<Date>(
            get: { Date(timeIntervalSinceReferenceDate: TimeInterval(minute.wrappedValue * 60)) },
            set: { picked in
                let minutes = Int((picked.timeIntervalSinceReferenceDate / 60).rounded())
                minute.wrappedValue = ((minutes % 1440) + 1440) % 1440
            }
        )
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Self.utc
        let text = TimeText.time(minuteOfDay: minute.wrappedValue, locale: locale)
        return HStack(spacing: 8) {
            Text(label)
                .font(Theme.body(16))
                .foregroundStyle(Theme.muted)
            Spacer(minLength: 8)
            PickerButton(
                kind: .time,
                title: "Usual \(label.lowercased()) time",
                valueText: text,
                value: time,
                calendar: calendar,
                identifier: "usual\(label)Picker"
            ) {
                Text(text)
                    .font(Theme.display(30))
                    .monospacedDigit()
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .frame(minWidth: 76, minHeight: 44, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            Button { nudge(minute, by: -15) } label: { ChipLabel(title: "−15", width: 52) }
                .buttonStyle(PressStyle())
                .accessibilityLabel("\(label) 15 minutes earlier")
                .accessibilityIdentifier("usual\(label)Earlier")
            Button { nudge(minute, by: 15) } label: { ChipLabel(title: "+15", width: 52) }
                .buttonStyle(PressStyle())
                .accessibilityLabel("\(label) 15 minutes later")
                .accessibilityIdentifier("usual\(label)Later")
        }
        .frame(minHeight: 58)
        .overlay(alignment: .bottom) {
            Theme.line.frame(height: 1)
        }
    }

    private func nudge(_ minute: Binding<Int>, by step: Int) {
        minute.wrappedValue = ((minute.wrappedValue + step) % 1440 + 1440) % 1440
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        JobSettingsLayout(
            model: JobSettingsModel(JobSettingsInput(
                job: DemoData.previewJob(),
                today: LocalDate(year: 2026, month: 12, day: 8),
                locale: Locale(identifier: "en_GB")
            )),
            canArchive: true,
            onType: { _ in },
            onChoose: { _, _ in },
            onDate: { _ in },
            onUsualHours: {},
            onArchive: {}
        )
    }
    .preferredColorScheme(.dark)
}
#endif
