import HoursStore
import PayEngine
import ScreenModels
import SwiftData
import SwiftUI

/// The form for typing in a shift you worked, or changing one. The result at the bottom updates as you go.
struct ShiftEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.locale) private var locale
    @AppStorage("hoursStyle") private var hoursStyleName = HoursStyle.clock.rawValue

    let job: Job
    @State var draft: ShiftDraft
    /// Set when editing a saved shift. Deleting is handled by the screen underneath, which offers Undo.
    var onDelete: (() -> Void)?

    @State private var askingRate = false
    @State private var typedRate = ""
    @State private var problem: String?
    @State private var saves = 0
    @FocusState private var noteFocused: Bool

    private static let utc = TimeZone(identifier: "UTC")!

    private var zone: TimeZone {
        TimeZone(identifier: draft.timeZoneID) ?? .current
    }

    private var currentModel: ShiftEditorModel {
        ShiftEditorModel(ShiftEditorInput(
            draft: draft,
            job: job.record,
            otherShifts: job.finishedShifts,
            locale: locale,
            hoursStyle: HoursStyle(rawValue: hoursStyleName) ?? .clock
        ))
    }

    var body: some View {
        let model = currentModel
        VStack(spacing: 0) {
            header(model)
            ScrollView {
                VStack(spacing: 0) {
                    jobRow(model)
                    dateRow(model)
                    timeRow("Start", text: model.startText, minute: \.startMinute, nudge: { draft.nudgeStart(by: $0) })
                    timeRow("End", text: model.endText, minute: \.endMinute, nudge: { draft.nudgeEnd(by: $0) })
                    endsLine(model)
                    clockChangeNotes(model)
                    breakRow(model)
                    rateRow(model)
                    noteRow
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollIndicators(.hidden)
            .padding(.top, 8)

            if let warning = model.warning, model.problem == nil {
                Text(warning)
                    .font(Theme.body(14, .medium))
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 10)
                    .accessibilityIdentifier("editorWarning")
            }
            result(model)
                .padding(.top, 12)
            Button(action: { save(model) }) {
                BigButtonLabel(title: "SAVE SHIFT", height: 72, fontSize: 30, fill: Theme.text)
            }
            .buttonStyle(PressStyle())
            .disabled(!model.canSave)
            .opacity(model.canSave ? 1 : 0.4)
            .padding(.top, 12)
            .accessibilityIdentifier("saveShiftButton")
        }
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .padding(.bottom, 16)
        .background(Theme.ground.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
        .presentationDragIndicator(.hidden)
        .sensoryFeedback(.success, trigger: saves)
        .alert("Rate for this shift", isPresented: $askingRate) {
            TextField("Hourly rate", text: $typedRate)
                .keyboardType(.decimalPad)
            Button("Use this rate") {
                if let rate = RateText.parse(typedRate) {
                    draft.rateOverride = rate
                } else {
                    problem = "That isn’t a rate we can use. Type a number like 12.71."
                }
            }
            if draft.rateOverride != nil {
                Button("Go back to the job rate") { draft.rateOverride = nil }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Only this shift changes. The job keeps its usual rate.")
        }
        .alert("That didn’t work", isPresented: showingProblem) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
    }

    private var showingProblem: Binding<Bool> {
        Binding(
            get: { problem != nil },
            set: { if !$0 { problem = nil } }
        )
    }

    private func save(_ model: ShiftEditorModel) {
        guard let shift = model.shiftToSave else { return }
        do {
            try ShiftStore.save(shift, job: job, at: AppClock.now(), context: context)
            saves += 1
            dismiss()
        } catch {
            problem = "The shift wasn’t saved. Nothing was lost. Please try again."
        }
    }

    // MARK: - Top row

    private func header(_ model: ShiftEditorModel) -> some View {
        ZStack {
            Text(model.title.uppercased())
                .font(Theme.display(22))
                .tracking(2)
                .foregroundStyle(Theme.text)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("editorTitle")
            HStack {
                Button("Cancel") { dismiss() }
                    .font(Theme.body(17, .medium))
                    .foregroundStyle(Theme.muted)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("cancelButton")
                Spacer()
                if let onDelete {
                    Button("Delete") {
                        onDelete()
                        dismiss()
                    }
                    .font(Theme.body(17, .medium))
                    .foregroundStyle(Theme.muted)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("deleteShiftButton")
                }
            }
        }
        .frame(minHeight: 44)
    }

    // MARK: - Rows

    private func row<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .font(Theme.body(16))
                .foregroundStyle(Theme.muted)
            Spacer(minLength: 8)
            content()
        }
        .frame(minHeight: 58)
        .overlay(alignment: .bottom) {
            Theme.line.frame(height: 1)
        }
    }

    private func jobRow(_ model: ShiftEditorModel) -> some View {
        row("Job") {
            HStack(spacing: 8) {
                Circle()
                    .fill(Theme.accent)
                    .frame(width: 10, height: 10)
                Text(model.jobName)
                    .font(Theme.body(17, .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func dateRow(_ model: ShiftEditorModel) -> some View {
        let calendar = Calendar.picker(zone: zone, locale: locale, weekStartsOn: job.weekStartsOn)
        let day = Binding<Date>(
            get: { WallClock.instant(on: draft.date, minuteOfDay: 720, in: zone).instant },
            set: { draft.date = LocalDate($0, in: zone) }
        )
        return row("Date") {
            PickerButton(
                kind: .day,
                title: "Date",
                valueText: model.dateText,
                value: day,
                calendar: calendar,
                identifier: "datePicker"
            ) {
                Text(model.dateText)
                    .font(Theme.body(17, .semibold))
                    .foregroundStyle(Theme.text)
                    .frame(minWidth: 96, minHeight: 44, alignment: .trailing)
                    .contentShape(Rectangle())
            }
        }
    }

    private func timeRow(
        _ label: String,
        text: String,
        minute: WritableKeyPath<ShiftDraft, Int>,
        nudge: @escaping (Int) -> Void
    ) -> some View {
        // The picker works in plain minutes of the day, away from any clock change. The real
        // moment is worked out from the date when the shift is saved.
        let time = Binding<Date>(
            get: { Date(timeIntervalSinceReferenceDate: TimeInterval(draft[keyPath: minute] * 60)) },
            set: { picked in
                let minutes = Int((picked.timeIntervalSinceReferenceDate / 60).rounded())
                draft[keyPath: minute] = ((minutes % 1440) + 1440) % 1440
            }
        )
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Self.utc
        return row(label) {
            HStack(spacing: 8) {
                PickerButton(
                    kind: .time,
                    title: "\(label) time",
                    valueText: text,
                    value: time,
                    calendar: calendar,
                    identifier: "\(label.lowercased())Picker"
                ) {
                    Text(text)
                        .font(Theme.display(30))
                        .monospacedDigit()
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .frame(minWidth: 76, minHeight: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                Button { nudge(-15) } label: { ChipLabel(title: "−15", width: 52) }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel("\(label) 15 minutes earlier")
                    .accessibilityIdentifier("\(label.lowercased())Earlier")
                Button { nudge(15) } label: { ChipLabel(title: "+15", width: 52) }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel("\(label) 15 minutes later")
                    .accessibilityIdentifier("\(label.lowercased())Later")
            }
        }
    }

    private func endsLine(_ model: ShiftEditorModel) -> some View {
        HStack(spacing: 8) {
            if model.isOvernight {
                Image(systemName: "moon")
                    .font(.system(size: 14, weight: .semibold))
                    .accessibilityHidden(true)
            }
            Text(model.endsLine)
                .accessibilityIdentifier("endsLine")
            Spacer(minLength: 0)
        }
        .font(Theme.body(15, .semibold))
        .foregroundStyle(model.isOvernight ? Theme.accent : Theme.muted)
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) {
            Theme.line.frame(height: 1)
        }
    }

    @ViewBuilder private func clockChangeNotes(_ model: ShiftEditorModel) -> some View {
        if !model.notices.isEmpty || model.secondStartLabel != nil || model.secondEndLabel != nil {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(model.notices, id: \.self) { notice in
                    Text(notice)
                        .font(Theme.body(15))
                        .foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let label = model.secondStartLabel {
                    Toggle(label, isOn: $draft.useSecondStart)
                        .font(Theme.body(16, .medium))
                        .foregroundStyle(Theme.text)
                        .frame(minHeight: 44)
                }
                if let label = model.secondEndLabel {
                    Toggle(label, isOn: $draft.useSecondEnd)
                        .font(Theme.body(16, .medium))
                        .foregroundStyle(Theme.text)
                        .frame(minHeight: 44)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 10)
            .overlay(alignment: .bottom) {
                Theme.line.frame(height: 1)
            }
        }
    }

    private func breakRow(_ model: ShiftEditorModel) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Unpaid break, in minutes")
                .font(Theme.body(16))
                .foregroundStyle(Theme.muted)
            HStack(spacing: 6) {
                ForEach(model.breakChoices) { choice in
                    Button { draft.breakMinutes = choice.minutes } label: {
                        ChipLabel(title: choice.label, isSelected: choice.isSelected)
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(choice.spoken)
                    .accessibilityAddTraits(choice.isSelected ? .isSelected : [])
                    .accessibilityIdentifier("break-\(choice.minutes)")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) {
            Theme.line.frame(height: 1)
        }
    }

    private func rateRow(_ model: ShiftEditorModel) -> some View {
        row("Rate") {
            Button {
                typedRate = ""
                askingRate = true
            } label: {
                HStack(spacing: 8) {
                    Text(model.rateText)
                        .font(Theme.body(17, .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.text)
                    Text(model.rateNote)
                        .font(Theme.body(14))
                        .foregroundStyle(model.hasOwnRate ? Theme.accent : Theme.muted)
                }
                .lineLimit(1)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityHint("Sets a different rate for this shift only")
            .accessibilityIdentifier("rateButton")
        }
    }

    private var noteRow: some View {
        row("Note") {
            TextField(
                "",
                text: $draft.note,
                prompt: Text("Add a note").foregroundColor(Theme.muted),
                axis: .vertical
            )
            .font(Theme.body(16))
            .foregroundStyle(Theme.text)
            .multilineTextAlignment(.trailing)
            .lineLimit(1...3)
            .focused($noteFocused)
            .submitLabel(.done)
            .padding(.vertical, 12)
            .accessibilityLabel("Note")
            .accessibilityIdentifier("noteField")
        }
    }

    // MARK: - Live result

    private func result(_ model: ShiftEditorModel) -> some View {
        HStack(alignment: .center, spacing: 12) {
            if let problem = model.problem {
                Text(problem)
                    .font(Theme.body(16, .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("editorProblem")
                Spacer(minLength: 0)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.workedText)
                    Text(model.payText == nil ? "Paid time" : model.paidText)
                    if let overtime = model.overtimeText {
                        Text(overtime)
                            .font(Theme.body(13, .medium))
                    }
                }
                .font(Theme.body(15, .semibold))
                .monospacedDigit()
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("resultHours")
                Spacer(minLength: 8)
                Text(model.payText ?? model.paidHours)
                    .font(Theme.display(52))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .accessibilityIdentifier("resultPay")
            }
        }
        .foregroundStyle(model.problem == nil ? Theme.ground : Theme.text)
        .padding(.vertical, 14)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, minHeight: 80, alignment: .leading)
        .background(
            model.problem == nil ? Theme.accent : Theme.surface,
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
    }
}
