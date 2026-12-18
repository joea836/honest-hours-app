import ActivityKit
import Foundation
import HoursStore
import PayEngine
import ScreenModels
import SwiftData

/// The live shift on the Lock Screen and in the Dynamic Island: what stays the same for the
/// whole shift (the job), and what changes when a button is pressed (`ContentState`).
struct ShiftActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        enum Phase: String, Codable, Hashable {
            case onShift, onBreak, saved
        }

        var phase: Phase
        /// The timer counts up from here: the clock-in, or the start of the break.
        var timerStart: Date
        /// "Since 07:58 · 30 min break off", "Break since 12:05", or after clocking out
        /// "7:18 paid, £92.78".
        var detail: String
        /// "Week 32:15", as it stood at the last button press.
        var week: String
    }

    var jobID: UUID
    var jobName: String
    var red: Double
    var green: Double
    var blue: Double
}

extension ShiftActivityAttributes.ContentState {
    var isOnShift: Bool { phase == .onShift }
    var isOnBreak: Bool { phase == .onBreak }
    var isRunning: Bool { phase != .saved }

    var statusWord: String {
        switch phase {
        case .onShift: "On shift"
        case .onBreak: "On break"
        case .saved: "Shift saved"
        }
    }
}

/// Keeps the live shift in step with the saved hours. Called after every clock button,
/// wherever it was pressed. Only the app can do this; in the widget it quietly does nothing.
enum ShiftLiveActivity {
    typealias Content = ActivityContent<ShiftActivityAttributes.ContentState>

    /// How long the "Shift saved" card stays on the Lock Screen after clocking out.
    private static let savedCardSeconds: TimeInterval = 5 * 60

    @MainActor
    static func sync(now: Date = AppClock.now()) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled,
              let context = try? SharedStore.container().mainContext
        else { return }
        let jobs = SharedStore.fetchJobs(context)
        let running = Activity<ShiftActivityAttributes>.activities

        guard let job = SharedStore.currentJob(in: jobs), let model = SharedStore.widgetModel(jobs: jobs, now: now),
              model.isClockedIn, let start = model.timerStart
        else {
            // Off shift: say what was saved for a few minutes, then go.
            for activity in running where activity.content.state.isRunning {
                let saved = savedState(for: activity.attributes.jobID, jobs: jobs, now: now)
                await activity.end(
                    Content(state: saved ?? activity.content.state, staleDate: nil),
                    dismissalPolicy: saved == nil ? .immediate : .after(Date().addingTimeInterval(savedCardSeconds))
                )
            }
            return
        }

        let state = ShiftActivityAttributes.ContentState(
            phase: model.isOnBreak ? .onBreak : .onShift,
            timerStart: onRealClock(start, now: now),
            detail: model.detailLine,
            week: "Week " + model.weekHours
        )

        var kept = false
        for activity in running {
            if activity.attributes.jobID == job.id, activity.content.state.isRunning, !kept {
                kept = true
                if activity.content.state != state {
                    await activity.update(Content(state: state, staleDate: nil))
                }
            } else if activity.content.state.isRunning {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        guard !kept else { return }

        let colour = model.jobColour.parts
        let attributes = ShiftActivityAttributes(
            jobID: job.id,
            jobName: model.jobName,
            red: colour.red,
            green: colour.green,
            blue: colour.blue
        )
        // A refusal (too many live activities, or turned off in Settings) changes nothing else:
        // the shift is saved either way.
        _ = try? Activity<ShiftActivityAttributes>.request(attributes: attributes, content: Content(state: state, staleDate: nil))
    }

    /// The card shown for a few minutes after clocking out: "7:18 paid, £92.78".
    @MainActor
    private static func savedState(for jobID: UUID, jobs: [Job], now: Date) -> ShiftActivityAttributes.ContentState? {
        guard let job = jobs.first(where: { $0.id == jobID }), job.runningShift == nil else { return nil }
        let clock = SharedStore.clockModel(for: job, now: now)
        guard let summary = clock.lastShiftSummary else { return nil }
        return ShiftActivityAttributes.ContentState(
            phase: .saved,
            timerStart: now,
            detail: summary,
            week: "Week " + clock.weekPaidHours
        )
    }

    /// Test runs pin the app's clock to a day in the example week, but the Lock Screen's timer
    /// always runs on the phone's real clock. Outside tests the two are the same.
    private static func onRealClock(_ date: Date, now: Date) -> Date {
        date.addingTimeInterval(Date().timeIntervalSince(now))
    }
}
