import AppIntents
import Foundation
import HoursStore
import ScreenModels
import SwiftData

// The actions behind the widget's button and the Siri and Shortcuts phrases.
// They run in whichever half of the app asked: inside the widget for a Home Screen tap,
// inside the app for Siri when the app is already open.

struct ClockInIntent: AppIntent {
    static var title: LocalizedStringResource = "Clock in"
    static var description = IntentDescription("Starts a shift now on the job you last picked.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let reply = try ClockActions.clockIn(now: AppClock.now())
        return .result(dialog: IntentDialog(stringLiteral: reply))
    }
}

struct ClockOutIntent: AppIntent {
    static var title: LocalizedStringResource = "Clock out"
    static var description = IntentDescription("Ends the shift that is running and saves it.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let reply = try ClockActions.clockOut(now: AppClock.now())
        return .result(dialog: IntentDialog(stringLiteral: reply))
    }
}

struct HoursThisWeekIntent: AppIntent {
    static var title: LocalizedStringResource = "Hours this week"
    static var description = IntentDescription("Says how many hours you've worked this week, and the pay before tax.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let reply = try ClockActions.hoursThisWeek(now: AppClock.now())
        return .result(dialog: IntentDialog(stringLiteral: reply))
    }
}

/// The work behind each action, kept apart from the intents so the app's own debug screens can
/// use it too. Every reply is plain words, said by Siri or shown in Shortcuts.
enum ClockActions {
    @MainActor
    static func clockIn(now: Date) throws -> String {
        let container = try SharedStore.container()
        let context = container.mainContext
        let jobs = SharedStore.fetchJobs(context)
        guard let job = SharedStore.currentJob(in: jobs) else {
            return "You haven't set up a job yet. Open Honest Hours to add one."
        }
        if job.runningShift != nil {
            return ShortcutReply.alreadyIn(SharedStore.clockModel(for: job, now: now))
        }
        try TimeClock.clockIn(job: job, at: now, context: context)
        SharedStore.markChanged()
        SharedStore.refreshWidgets()
        return ShortcutReply.clockedIn(SharedStore.clockModel(for: job, now: now))
    }

    @MainActor
    static func clockOut(now: Date) throws -> String {
        let container = try SharedStore.container()
        let context = container.mainContext
        let jobs = SharedStore.fetchJobs(context)
        guard let job = SharedStore.currentJob(in: jobs), job.runningShift != nil else {
            return ShortcutReply.notClockedIn
        }
        try TimeClock.clockOut(job: job, at: now, context: context)
        SharedStore.markChanged()
        SharedStore.refreshWidgets()
        return ShortcutReply.clockedOut(SharedStore.clockModel(for: job, now: now))
    }

    @MainActor
    static func hoursThisWeek(now: Date) throws -> String {
        let container = try SharedStore.container()
        let jobs = SharedStore.fetchJobs(container.mainContext).filter { !$0.isArchived }
        return ShortcutReply.hoursThisWeek(jobs.map { SharedStore.clockModel(for: $0, now: now) })
    }
}
