import HoursStore
import PayEngine
import ScreenModels
import SwiftData
import SwiftUI

/// The week, pay period or any range of dates: totals that add up, and every shift underneath.
struct TimesheetScreen: View {
    @Environment(\.modelContext) private var context
    @Environment(\.locale) private var locale
    @AppStorage("hoursStyle") private var hoursStyleName = HoursStyle.clock.rawValue
    @Query(sort: \Job.sortIndex) private var jobs: [Job]
    @AppStorage("selectedJobID") private var selectedJobID = ""
    @AppStorage("timesheetMode") private var modeName = TimesheetMode.week.rawValue
    /// Nil means "the week or period that has today in it".
    @State private var chosenRange: DateRange?
    @State private var editing: ShiftDraft?
    @State private var copying: CopyRequest?
    @State private var undo: UndoOffer?
    @State private var problem: String?
    @State private var changes = 0

    private var openJobs: [Job] {
        jobs.filter { !$0.isArchived }
    }

    private var job: Job? {
        openJobs.first { $0.id.uuidString == selectedJobID } ?? openJobs.first
    }

    private var mode: TimesheetMode {
        TimesheetMode(rawValue: modeName) ?? .week
    }

    private var today: LocalDate {
        LocalDate(AppClock.now(), in: .current)
    }

    var body: some View {
        Group {
            if let job {
                if job.runningShift != nil {
                    // A running shift counts up to this minute, like on the Clock screen.
                    TimelineView(.periodic(from: .now, by: 30)) { timeline in
                        layout(job, now: AppClock.now(timeline.date))
                    }
                } else {
                    layout(job, now: AppClock.now())
                }
            } else {
                Theme.ground.ignoresSafeArea()
            }
        }
        .sheet(item: $editing) { draft in
            if let job {
                ShiftEditorSheet(
                    job: job,
                    draft: draft,
                    onDelete: draft.isNew ? nil : { delete([draft.id], from: job) }
                )
            }
        }
        .sheet(item: $copying) { request in
            if let job {
                CopyShiftSheet(request: request) { dates in
                    copy(request.shift, to: dates, in: job)
                }
            }
        }
        .sensoryFeedback(.success, trigger: changes)
        .alert("That didn’t work", isPresented: showingProblem) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
        .task(id: undo?.id) {
            // The offer to undo goes away by itself.
            guard undo != nil else { return }
            try? await Task.sleep(for: .seconds(AppLaunch.usesTemporaryStore ? 30 : 8))
            if !Task.isCancelled { undo = nil }
        }
    }

    private var showingProblem: Binding<Bool> {
        Binding(
            get: { problem != nil },
            set: { if !$0 { problem = nil } }
        )
    }

    private func shownRange(for job: Job) -> DateRange {
        chosenRange ?? TimesheetRange.containing(today, mode: mode, job: job.record)
    }

    private func layout(_ job: Job, now: Date) -> some View {
        let range = shownRange(for: job)
        let model = TimesheetScreenModel(TimesheetInput(
            job: job.record,
            session: job.runningShift?.clockSession,
            shifts: job.finishedShifts,
            mode: mode,
            range: range,
            now: now,
            locale: locale,
            hoursStyle: HoursStyle(rawValue: hoursStyleName) ?? .clock
        ))
        let file = TimesheetFile(input: TimesheetExportInput(
            jobs: [job.record],
            shifts: job.finishedShifts,
            sessions: job.runningShift?.clockSession.map { [$0] } ?? [],
            range: range,
            now: now,
            locale: locale
        ))
        return TimesheetLayout(
            model: model,
            mode: mode,
            weekStartsOn: job.weekStartsOn,
            file: file,
            from: dayBinding(\.from, job: job),
            through: dayBinding(\.through, job: job),
            undo: undo,
            onStep: { forward in
                chosenRange = TimesheetRange.step(range, mode: mode, forward: forward, job: job.record)
            },
            onMode: { picked in
                modeName = picked.rawValue
                chosenRange = nil
            },
            onAdd: { date in
                let day = date ?? (range.contains(today) ? today : range.from)
                editing = ShiftDraft.new(job: job.record, date: day, timeZoneID: TimeZone.current.identifier)
            },
            onEdit: { id in
                if let shift = job.finishedShifts.first(where: { $0.id == id }) {
                    editing = ShiftDraft(editing: shift)
                }
            },
            onCopy: { row in
                if let shift = job.finishedShifts.first(where: { $0.id == row.shiftID }) {
                    copying = CopyRequest(
                        shift: shift,
                        summary: row.dateText + ", " + row.detailText,
                        weekStartsOn: job.weekStartsOn
                    )
                }
            },
            onDelete: { id in delete([id], from: job) },
            onCopyWeek: { copyWeek(range, in: job) },
            onUndo: {
                undo?.undo?()
                undo = nil
            }
        )
        .fullScreenCover(isPresented: .constant(AppLaunch.previewsPDF)) {
            // Tests only: shows the PDF that would be shared, so it can be checked by eye.
            PDFPreview(data: TimesheetPDF.data(TimesheetPrintout(file.input)))
        }
    }

    /// The "From" and "To" pickers of a custom range.
    private func dayBinding(_ side: WritableKeyPath<DateRange, LocalDate>, job: Job) -> Binding<Date> {
        Binding(
            get: {
                WallClock.instant(on: shownRange(for: job)[keyPath: side], minuteOfDay: 720, in: .current).instant
            },
            set: { picked in
                var next = shownRange(for: job)
                next[keyPath: side] = LocalDate(picked, in: .current)
                // Keep the range the right way round.
                if next.from > next.through {
                    if side == \DateRange.from { next.through = next.from } else { next.from = next.through }
                }
                chosenRange = next
            }
        )
    }

    // MARK: - Changes, each with a way back

    private func offer(_ message: String, undo action: (() throws -> Void)?) {
        changes += 1
        guard let action else {
            undo = UndoOffer(message: message, undo: nil)
            return
        }
        undo = UndoOffer(message: message) {
            do {
                try action()
                changes += 1
            } catch {
                problem = "That couldn’t be undone. Nothing else was changed."
            }
        }
    }

    private func delete(_ ids: Set<UUID>, from job: Job) {
        do {
            let removed = try ShiftStore.remove(ids, job: job, context: context)
            guard !removed.isEmpty else { return }
            offer(removed.count == 1 ? "Shift deleted" : "\(removed.count) shifts deleted") {
                try ShiftStore.restore(removed, job: job, context: context)
            }
        } catch {
            problem = "The shift wasn’t deleted. Please try again."
        }
    }

    private func copy(_ shift: ShiftInput, to dates: [LocalDate], in job: Job) {
        add(ShiftCopy.copy(shift, to: dates), to: job, message: { count in
            count == 1 ? "Copied to 1 day" : "Copied to \(count) days"
        })
    }

    private func copyWeek(_ week: DateRange, in job: Job) {
        let copies = ShiftCopy.copyWeek(startingOn: week.from, shifts: job.finishedShifts, jobID: job.id)
        guard !copies.isEmpty else {
            offer("Next week already has these shifts", undo: nil)
            return
        }
        add(copies, to: job, message: { count in
            count == 1 ? "1 shift copied to next week" : "\(count) shifts copied to next week"
        })
    }

    private func add(_ copies: [ShiftInput], to job: Job, message: (Int) -> String) {
        guard !copies.isEmpty else { return }
        do {
            try ShiftStore.add(copies, job: job, at: AppClock.now(), context: context)
            let ids = Set(copies.map(\.id))
            offer(message(copies.count)) {
                try ShiftStore.remove(ids, job: job, context: context)
            }
        } catch {
            problem = "The shifts weren’t copied. Please try again."
        }
    }
}

struct CopyRequest: Identifiable {
    let shift: ShiftInput
    /// "Mon 7 Dec, 08:00 to 17:30, 30 min break"
    let summary: String
    /// The job's first day of the week (1 = Sunday), so the calendar lines up with the Timesheet.
    let weekStartsOn: Int

    var id: UUID { shift.id }
}

/// The Timesheet drawn from a ready-made model, so it can be previewed and tested with any data.
struct TimesheetLayout: View {
    let model: TimesheetScreenModel
    let mode: TimesheetMode
    /// The job's first day of the week (1 = Sunday).
    var weekStartsOn = 2
    /// These dates as a spreadsheet file, for the share button. Nil leaves the button out.
    var file: TimesheetFile?
    @Binding var from: Date
    @Binding var through: Date
    let undo: UndoOffer?
    let onStep: (_ forward: Bool) -> Void
    let onMode: (TimesheetMode) -> Void
    /// Nil adds a shift for today. A date adds one on that day.
    let onAdd: (LocalDate?) -> Void
    let onEdit: (UUID) -> Void
    let onCopy: (TimesheetRow) -> Void
    let onDelete: (UUID) -> Void
    let onCopyWeek: () -> Void
    let onUndo: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                header
                totals
                    .padding(.top, 18)
                if !model.lines.isEmpty {
                    breakdown
                        .padding(.top, 10)
                }
                if mode == .custom {
                    customDates
                        .padding(.top, 10)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)

            list
                .padding(.top, 12)
                .overlay(alignment: .bottom) {
                    if let undo {
                        UndoBar(offer: undo, onUndo: onUndo)
                            .padding(.horizontal, 24)
                            .padding(.bottom, 8)
                            .transition(.opacity.combined(with: .offset(y: 8)))
                            .id(undo.id)
                    }
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: undo?.id)

            modePicker
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .padding(.bottom, 12)
        }
        .background(Theme.ground.ignoresSafeArea())
    }

    // MARK: - Top

    private var stepWords: (back: String, forward: String) {
        switch mode {
        case .week: return ("Previous week", "Next week")
        case .payPeriod: return ("Previous pay period", "Next pay period")
        case .custom: return ("Earlier dates", "Later dates")
        }
    }

    private var header: some View {
        HStack(spacing: 4) {
            Button { onStep(false) } label: { RoundIcon(systemName: "chevron.left") }
                .buttonStyle(PressStyle())
                .accessibilityLabel(stepWords.back)
                .accessibilityIdentifier("previousRange")
            Text(model.title)
                .font(Theme.body(17, .semibold))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 8)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("timesheetTitle")
            Button { onStep(true) } label: { RoundIcon(systemName: "chevron.right") }
                .buttonStyle(PressStyle())
                .accessibilityLabel(stepWords.forward)
                .accessibilityIdentifier("nextRange")
            Spacer(minLength: 4)
            if let file {
                // One button, two kinds of file: a PDF for people, a spreadsheet for sums.
                Menu {
                    ShareLink(item: TimesheetPDFFile(input: file.input), preview: SharePreview(file.pdfName)) {
                        Label("PDF", systemImage: "doc.richtext")
                    }
                    ShareLink(item: file, preview: SharePreview(file.name)) {
                        Label("Spreadsheet (CSV)", systemImage: "tablecells")
                    }
                } label: {
                    RoundIcon(systemName: "square.and.arrow.up")
                }
                .buttonStyle(PressStyle())
                .disabled(model.isEmpty)
                .opacity(model.isEmpty ? 0.4 : 1)
                .accessibilityLabel("Export timesheet")
                .accessibilityHint(model.isEmpty ? "There are no shifts in these dates" : "Shares these dates as a PDF or a spreadsheet file")
                .accessibilityIdentifier("exportButton")
            }
            Button { onAdd(nil) } label: {
                RoundIcon(systemName: "plus", fill: Theme.accent, ink: Theme.onAccent, size: 18)
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("Add a shift")
            .accessibilityIdentifier("timesheetAddButton")
        }
    }

    private var totals: some View {
        HStack(alignment: .lastTextBaseline, spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Hours")
                    .font(Theme.body(14, .medium))
                    .foregroundStyle(Theme.muted)
                Text(model.hoursText)
                    .font(Theme.display(model.payText == nil ? 56 : 44))
                    .foregroundStyle(model.payText == nil ? Theme.accentInk : Theme.text)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("timesheetHours")
            Spacer(minLength: 0)
            if let pay = model.payText {
                VStack(alignment: .trailing, spacing: 0) {
                    Text("Pay before tax")
                        .font(Theme.body(14, .medium))
                        .foregroundStyle(Theme.muted)
                    Text(pay)
                        .font(Theme.display(56))
                        .foregroundStyle(Theme.accentInk)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("timesheetPay")
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }

    private var breakdown: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(model.lines, id: \.self) { line in
                HStack(spacing: 8) {
                    Text(line.label)
                    Spacer(minLength: 8)
                    if let amount = line.amount {
                        Text(amount)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("timesheetLine")
            }
        }
        .font(Theme.body(14))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .foregroundStyle(Theme.text)
        .padding(.vertical, 10)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var customDates: some View {
        HStack(spacing: 8) {
            dateChip("From", text: model.fromText, date: $from, identifier: "customFrom")
            Text("to")
                .font(Theme.body(15))
                .foregroundStyle(Theme.muted)
            dateChip("To", text: model.throughText, date: $through, identifier: "customThrough")
            Spacer(minLength: 0)
        }
    }

    /// One end of a custom range, in the app's own type. Tapping it opens a calendar.
    private func dateChip(_ label: String, text: String, date: Binding<Date>, identifier: String) -> some View {
        PickerButton(
            kind: .day,
            title: label,
            valueText: text,
            value: date,
            calendar: .picker(zone: .current, locale: locale, weekStartsOn: weekStartsOn),
            identifier: identifier
        ) {
            Text(text)
                .font(Theme.body(16, .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(minWidth: 120, minHeight: 44)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    // MARK: - The days

    private var list: some View {
        List {
            ForEach(model.rows) { row in
                rowButton(row)
                    .listRowInsets(EdgeInsets(top: 0, leading: 24, bottom: 0, trailing: 24))
                    .listRowBackground(Theme.ground)
                    .listRowSeparatorTint(Theme.line)
                    .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
            }
            if let footer {
                Text(footer)
                    .font(Theme.body(14))
                    .foregroundStyle(Theme.muted)
                    .padding(.vertical, 10)
                    .listRowInsets(EdgeInsets(top: 0, leading: 24, bottom: 0, trailing: 24))
                    .listRowBackground(Theme.ground)
                    .listRowSeparator(.hidden, edges: .bottom)
                    .listRowSeparatorTint(Theme.line)
                    .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 44)
    }

    private var footer: String? {
        if let note = model.roundingNote { return note }
        if model.isEmpty {
            return model.rows.isEmpty ? "No shifts in these dates." : "Nothing worked yet. Tap a day to add a shift."
        }
        return nil
    }

    @ViewBuilder private func rowButton(_ row: TimesheetRow) -> some View {
        switch row.kind {
        case .dayOff:
            Button { onAdd(row.date) } label: {
                HStack(spacing: 8) {
                    Text(row.dateText)
                        .font(Theme.body(16, .semibold))
                        .foregroundStyle(Theme.text)
                    Spacer(minLength: 8)
                    Text(row.paidText)
                        .font(Theme.body(14))
                        .foregroundStyle(Theme.muted)
                }
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(row.dateText), day off")
            .accessibilityHint("Adds a shift on this day")
            .accessibilityIdentifier("dayOffRow")
        case .running:
            shiftRow(row)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("runningRow")
        case .shift:
            Button {
                if let id = row.shiftID { onEdit(id) }
            } label: {
                shiftRow(row)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the shift to change it")
            .accessibilityIdentifier("shiftRow")
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button(role: .destructive) {
                    if let id = row.shiftID { onDelete(id) }
                } label: {
                    Label("Delete", systemImage: "trash")
                }
                Button { onCopy(row) } label: {
                    Label("Duplicate", systemImage: "plus.square.on.square")
                }
                .tint(Theme.track)
            }
            .contextMenu {
                Button {
                    if let id = row.shiftID { onEdit(id) }
                } label: {
                    Label("Change this shift", systemImage: "pencil")
                }
                Button { onCopy(row) } label: {
                    Label("Copy to other days", systemImage: "plus.square.on.square")
                }
                if mode == .week {
                    Button(action: onCopyWeek) {
                        Label("Copy this week to next week", systemImage: "calendar.badge.plus")
                    }
                }
                Button(role: .destructive) {
                    if let id = row.shiftID { onDelete(id) }
                } label: {
                    Label("Delete this shift", systemImage: "trash")
                }
            }
        }
    }

    private func shiftRow(_ row: TimesheetRow) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(row.dateText)
                    .font(Theme.body(16, .semibold))
                    .foregroundStyle(Theme.text)
                if row.kind == .running {
                    badge("On shift", fill: Theme.track, ink: Theme.text)
                }
                if let overtime = row.overtimeBadge {
                    badge(overtime, fill: Theme.accent, ink: Theme.onAccent)
                }
                Spacer(minLength: 8)
                Text(row.paidText)
                    .font(Theme.body(16, .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.text)
            }
            HStack(spacing: 6) {
                if row.isOvernight {
                    Image(systemName: "moon")
                        .font(.system(size: 12, weight: .semibold))
                        .accessibilityLabel("Night shift")
                }
                Text(row.detailText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 8)
                if let pay = row.payText {
                    Text(pay)
                        .monospacedDigit()
                }
            }
            .font(Theme.body(14))
            .foregroundStyle(Theme.muted)
            if let note = row.noteText {
                Text(note)
                    .font(Theme.body(14))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 9)
    }

    private func badge(_ text: String, fill: Color, ink: Color) -> some View {
        Text(text)
            .font(Theme.body(13, .semibold))
            .monospacedDigit()
            .foregroundStyle(ink)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(fill, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    // MARK: - Week, pay period or custom

    private func name(_ mode: TimesheetMode) -> String {
        switch mode {
        case .week: return "Week"
        case .payPeriod: return "Pay period"
        case .custom: return "Custom"
        }
    }

    private var modePicker: some View {
        HStack(spacing: 4) {
            ForEach(TimesheetMode.allCases, id: \.self) { item in
                Button { onMode(item) } label: {
                    Text(name(item))
                        .font(Theme.body(15, .semibold))
                        .foregroundStyle(item == mode ? Theme.ground : Theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(
                            item == mode ? Theme.text : Color.clear,
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityAddTraits(item == mode ? .isSelected : [])
                .accessibilityIdentifier("mode-\(item.rawValue)")
            }
        }
        .padding(4)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

#if DEBUG
#Preview("Week") {
    TimesheetLayout(
        model: DemoData.previewTimesheet(),
        mode: .week,
        from: .constant(Date()),
        through: .constant(Date()),
        undo: nil,
        onStep: { _ in },
        onMode: { _ in },
        onAdd: { _ in },
        onEdit: { _ in },
        onCopy: { _ in },
        onDelete: { _ in },
        onCopyWeek: {},
        onUndo: {}
    )
    .preferredColorScheme(.dark)
}
#endif
