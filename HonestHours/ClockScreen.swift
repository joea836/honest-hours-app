import HoursStore
import PayEngine
import ScreenModels
import SwiftData
import SwiftUI

/// The home screen: one big button to clock in, and a live timer and pay while on shift.
struct ClockScreen: View {
    @Environment(\.modelContext) private var context
    @Environment(\.locale) private var locale
    @AppStorage("hoursStyle") private var hoursStyleName = HoursStyle.clock.rawValue
    @Query(sort: \Job.sortIndex) private var jobs: [Job]
    @AppStorage("selectedJobID") private var selectedJobID = ""
    @State private var problem: String?
    @State private var taps = 0
    @State private var adding: ShiftDraft?
    @State private var undo: UndoOffer?

    private var openJobs: [Job] {
        jobs.filter { !$0.isArchived }
    }

    private var job: Job? {
        openJobs.first { $0.id.uuidString == selectedJobID } ?? openJobs.first
    }

    var body: some View {
        Group {
            if let job {
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    ClockLayout(
                        model: model(for: job, now: AppClock.now(timeline.date)),
                        jobs: openJobs.map { JobChoice(id: $0.id, name: $0.name) },
                        onSelectJob: {
                            selectedJobID = $0.uuidString
                            HonestHoursApp.shareSettings()
                            SharedStore.refreshWidgets()
                        },
                        onAddShift: {
                            adding = ShiftDraft.new(
                                job: job.record,
                                date: LocalDate(AppClock.now(), in: .current),
                                timeZoneID: TimeZone.current.identifier
                            )
                        },
                        onClockIn: { run { try TimeClock.clockIn(job: job, at: AppClock.now(), context: context) } },
                        onClockOut: { clockOut(job) },
                        onStartBreak: { run { try TimeClock.startBreak(job: job, at: AppClock.now(), context: context) } },
                        onEndBreak: { run { try TimeClock.endBreak(job: job, at: AppClock.now(), context: context) } },
                        undo: undo,
                        onUndo: {
                            undo?.undo?()
                            undo = nil
                        }
                    )
                }
            } else {
                Theme.ground.ignoresSafeArea()
            }
        }
        .sensoryFeedback(.success, trigger: taps)
        .task(id: undo?.id) {
            // The offer to undo goes away by itself.
            guard undo != nil else { return }
            try? await Task.sleep(for: .seconds(AppLaunch.usesTemporaryStore ? 30 : 8))
            if !Task.isCancelled { undo = nil }
        }
        .sheet(item: $adding) { draft in
            if let job {
                ShiftEditorSheet(job: job, draft: draft)
            }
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

    private func model(for job: Job, now: Date) -> ClockScreenModel {
        ClockScreenModel(ClockScreenInput(
            job: job.record,
            session: job.runningShift?.clockSession,
            shifts: job.finishedShifts,
            now: now,
            timeZone: .current,
            locale: locale,
            hoursStyle: HoursStyle(rawValue: hoursStyleName) ?? .clock
        ))
    }

    /// Clocks out, then offers to take it back for a few seconds in case it was a slip of the thumb.
    private func clockOut(_ job: Job) {
        let now = AppClock.now()
        let openBreak = TimeClock.openBreakID(job: job)
        do {
            let shift = try TimeClock.clockOut(job: job, at: now, context: context)
            taps += 1
            SharedStore.refreshWidgets()
            Task { await ShiftLiveActivity.sync() }
            let summary = model(for: job, now: now).lastShiftSummary
            undo = UndoOffer(message: summary.map { "Shift saved: " + $0 } ?? "Shift saved") {
                do {
                    try TimeClock.undoClockOut(shift, endedAt: now, openBreak: openBreak, context: context)
                    taps += 1
                    SharedStore.refreshWidgets()
                    Task { await ShiftLiveActivity.sync() }
                } catch {
                    problem = "That couldn’t be undone. Your shift is saved as it was."
                }
            }
        } catch {
            problem = "Your hours are safe, but that button didn’t go through. Please try again."
        }
    }

    private func run(_ action: () throws -> Void) {
        do {
            try action()
            taps += 1
            SharedStore.refreshWidgets()
            Task { await ShiftLiveActivity.sync() }
            // Any other button means the clock-out was meant.
            undo = nil
        } catch {
            problem = "Your hours are safe, but that button didn’t go through. Please try again."
        }
    }
}

struct JobChoice: Identifiable, Hashable {
    let id: UUID
    let name: String
}

/// The Clock screen drawn from a ready-made model, so it can be previewed and tested with any state.
struct ClockLayout: View {
    let model: ClockScreenModel
    let jobs: [JobChoice]
    let onSelectJob: (UUID) -> Void
    let onAddShift: () -> Void
    let onClockIn: () -> Void
    let onClockOut: () -> Void
    let onStartBreak: () -> Void
    let onEndBreak: () -> Void
    /// "Shift saved", with a way back, for a few seconds after clocking out.
    var undo: UndoOffer?
    var onUndo: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.height < 640
            VStack(alignment: .leading, spacing: 0) {
                header
                if model.status == .offShift {
                    offShift(compact: compact)
                } else {
                    onShift(compact: compact)
                }
                Spacer(minLength: 12)
                if let undo {
                    UndoBar(offer: undo, onUndo: onUndo)
                        .padding(.bottom, 12)
                        .transition(.opacity.combined(with: .offset(y: 8)))
                        .id(undo.id)
                }
                buttons
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: undo?.id)
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .background(Theme.ground.ignoresSafeArea())
    }

    // MARK: - Top row

    private var header: some View {
        HStack(spacing: 12) {
            if jobs.count > 1 {
                Menu {
                    ForEach(jobs) { choice in
                        Button(choice.name) { onSelectJob(choice.id) }
                    }
                } label: {
                    jobPill(showsArrow: true)
                }
                .accessibilityLabel("Job: \(model.jobName)")
                .accessibilityHint("Switches job")
            } else {
                jobPill(showsArrow: false)
            }
            Spacer(minLength: 8)
            Text(model.dateText)
                .font(Theme.body(14, .medium))
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
        }
    }

    private func jobPill(showsArrow: Bool) -> some View {
        HStack(spacing: 10) {
            JobDot(colour: model.jobColour)
            Text(model.jobName)
                .font(Theme.body(16, .semibold))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
            if showsArrow {
                Image(systemName: "chevron.down")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.muted)
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
        .background(Theme.surface, in: Capsule())
    }

    // MARK: - On shift

    private func onShift(compact: Bool) -> some View {
        let onBreak = model.status == .onBreak
        let statusColour = onBreak ? Theme.text : Theme.accentInk
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Circle()
                    .fill(statusColour)
                    .frame(width: 10, height: 10)
                Text(model.statusLine.uppercased())
                    .font(Theme.label(18))
                    .tracking(2)
                    .foregroundStyle(statusColour)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityIdentifier("statusLine")
            }
            .padding(.top, compact ? 20 : 40)

            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(model.timerMain)
                    .font(Theme.display(compact ? 88 : 112))
                    .foregroundStyle(Theme.text)
                Text(model.timerSeconds)
                    .font(Theme.display(compact ? 44 : 56))
                    .foregroundStyle(Theme.muted)
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.top, 4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(onBreak ? "Break timer" : "Shift timer")
            .accessibilityValue(model.timerMain + model.timerSeconds)

            earnedCard(onBreak: onBreak)
                .padding(.top, compact ? 16 : 24)

            weekBlock(title: "This week, " + model.weekHours, trailing: model.weekPay?.joined)
                .padding(.top, 20)
        }
    }

    private func earnedCard(onBreak: Bool) -> some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(model.showsPay ? "Earned so far this shift" : "Paid time so far this shift")
                    .font(Theme.body(14, .semibold))
                Text(model.earnedThisShift ?? model.paidThisShift)
                    .font(Theme.display(60))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .accessibilityIdentifier("earnedThisShift")
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 2) {
                if onBreak {
                    Text(model.showsPay ? "Pay paused" : "On a break")
                } else if let rate = model.rateLine {
                    Text(rate)
                }
                Text(model.breakLine)
            }
            .font(Theme.body(14, .medium))
            .multilineTextAlignment(.trailing)
            .padding(.bottom, 6)
        }
        .foregroundStyle(onBreak ? Theme.text : Theme.onAccent)
        .padding(.vertical, 18)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            onBreak ? Theme.surface : Theme.accent,
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
    }

    // MARK: - Off shift

    private func offShift(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(model.showsPay ? "EARNED THIS WEEK" : "HOURS THIS WEEK")
                .font(Theme.label(18))
                .tracking(2)
                .foregroundStyle(Theme.muted)
                .padding(.top, compact ? 20 : 36)
                .accessibilityIdentifier("statusLine")

            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(model.weekPay?.whole ?? model.weekPaidHours)
                    .font(Theme.display(compact ? 84 : 104))
                    .foregroundStyle(Theme.text)
                Text(model.weekPay?.fraction ?? "")
                    .font(Theme.display(compact ? 42 : 52))
                    .foregroundStyle(Theme.muted)
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .padding(.top, 2)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(model.showsPay ? "Earned this week" : "Hours this week")
            .accessibilityValue(model.weekPay?.joined ?? model.weekPaidHours)

            weekBlock(title: model.weekHours + " worked", trailing: nil)
                .padding(.top, compact ? 12 : 20)

            if let periodLine = model.periodLine, let periodTotal = model.periodTotal {
                VStack(alignment: .leading, spacing: 2) {
                    Text(periodLine)
                        .font(Theme.body(14, .medium))
                        .foregroundStyle(Theme.muted)
                    Text(periodTotal)
                        .font(Theme.display(34))
                        .monospacedDigit()
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .padding(.vertical, 16)
                .padding(.horizontal, 20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(.top, compact ? 16 : 24)
            }

            if let last = model.lastShiftLine {
                Text(last)
                    .font(Theme.body(14))
                    .monospacedDigit()
                    .foregroundStyle(Theme.muted)
                    .padding(.top, 12)
                    .accessibilityIdentifier("lastShiftLine")
            }
        }
    }

    // MARK: - This week

    private func weekBlock(title: String, trailing: String?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(title)
                Spacer(minLength: 8)
                if let trailing {
                    Text(trailing)
                }
            }
            .font(Theme.body(15, .medium))
            .monospacedDigit()
            .foregroundStyle(Theme.text)
            .lineLimit(1)

            if let progress = model.weekProgress {
                WeekBar(progress: progress)
            }
            if let overtime = model.overtimeLine {
                Text(overtime)
                    .font(Theme.body(14))
                    .monospacedDigit()
                    .foregroundStyle(Theme.muted)
            }
        }
    }

    // MARK: - Buttons

    @ViewBuilder private var buttons: some View {
        switch model.status {
        case .offShift:
            VStack(spacing: 12) {
                Button(action: onAddShift) {
                    Label("Add a shift you worked", systemImage: "plus")
                        .font(Theme.body(18, .semibold))
                        .foregroundStyle(Theme.text)
                        .frame(maxWidth: .infinity)
                        .frame(height: 60)
                        .background {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(Theme.ring, lineWidth: 2)
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityIdentifier("addShiftButton")
                Button(action: onClockIn) {
                    BigButtonLabel(title: "CLOCK IN", height: 96, fontSize: 40)
                }
                .buttonStyle(PressStyle())
                .accessibilityIdentifier("clockInButton")
            }
        case .onShift:
            VStack(spacing: 12) {
                Button(action: onStartBreak) {
                    Label("Start break", systemImage: "pause.fill")
                        .font(Theme.body(18, .semibold))
                        .foregroundStyle(Theme.text)
                        .frame(maxWidth: .infinity)
                        .frame(height: 60)
                        .background {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(Theme.ring, lineWidth: 2)
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityIdentifier("breakButton")
                clockOutButton
            }
        case .onBreak:
            VStack(spacing: 12) {
                Button(action: onEndBreak) {
                    Label("End break", systemImage: "play.fill")
                        .font(Theme.body(18, .semibold))
                        .foregroundStyle(Theme.onAccent)
                        .frame(maxWidth: .infinity)
                        .frame(height: 60)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityIdentifier("breakButton")
                clockOutButton
            }
        }
    }

    private var clockOutButton: some View {
        Button(action: onClockOut) {
            BigButtonLabel(title: "CLOCK OUT", fill: Theme.text, ink: Theme.ground)
        }
        .buttonStyle(PressStyle())
        .accessibilityIdentifier("clockOutButton")
    }
}

/// Five blocks that fill up towards the weekly overtime point.
struct WeekBar: View {
    let progress: Double

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<5, id: \.self) { index in
                // A sliver under a tenth of a block reads as a smudge, so it is left empty.
                let share = min(1, max(0, progress * 5 - Double(index)))
                let fill = share < 0.1 ? 0 : share
                GeometryReader { proxy in
                    Capsule()
                        .fill(Theme.track)
                        .overlay(alignment: .leading) {
                            Rectangle()
                                .fill(Theme.text)
                                .frame(width: proxy.size.width * fill)
                        }
                        .clipShape(Capsule())
                }
                .frame(height: 10)
            }
        }
        .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview("On shift") {
    ClockLayout(
        model: DemoData.previewModel(seed: "onShift"),
        jobs: [],
        onSelectJob: { _ in },
        onAddShift: {},
        onClockIn: {},
        onClockOut: {},
        onStartBreak: {},
        onEndBreak: {}
    )
    .preferredColorScheme(.dark)
}
#endif
