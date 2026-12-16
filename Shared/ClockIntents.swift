import AppIntents
import Foundation
import HoursStore
import ScreenModels
import SwiftData

// The actions behind the widget buttons, the Control Centre switch, the live shift on the
// Lock Screen and the Siri and Shortcuts phrases.
//
// Every one is a LiveActivityIntent. That tells iOS to run it inside the app (woken quietly in
// the background, never opened on screen), which is the only place allowed to start, change or
// end the live shift timer on the Lock Screen. It also means every tap writes through the same
// saved-hours container the app itself uses.

struct ClockInIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Clock in"
    static var description = IntentDescription("Starts a shift now on the job you last picked.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let reply = try ClockActions.clockIn(now: AppClock.now())
        await ShiftLiveActivity.sync()
        return .result(dialog: IntentDialog(stringLiteral: reply))
    }
}

struct ClockOutIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Clock out"
    static var description = IntentDescription("Ends the shift that is running and saves it.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let reply = try ClockActions.clockOut(now: AppClock.now())
        await ShiftLiveActivity.sync()
        return .result(dialog: IntentDialog(stringLiteral: reply))
    }
}

struct StartBreakIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Start a break"
    static var description = IntentDescription("Starts an unpaid break on the shift that is running.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let reply = try ClockActions.startBreak(now: AppClock.now())
        await ShiftLiveActivity.sync()
        return .result(dialog: IntentDialog(stringLiteral: reply))
    }
}

struct EndBreakIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "End my break"
    static var description = IntentDescription("Ends the break and carries on with the shift.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let reply = try ClockActions.endBreak(now: AppClock.now())
        await ShiftLiveActivity.sync()
        return .result(dialog: IntentDialog(stringLiteral: reply))
    }
}

/// The Control Centre, Lock Screen and Action button switch: on clocks in, off clocks out.
struct ShiftSwitchIntent: SetValueIntent, LiveActivityIntent {
    static var title: LocalizedStringResource = "Clock in or out"
    static var description = IntentDescription("Clocks in if you're off shift, or clocks out if you're on one.")
    static var isDiscoverable = false

    @Parameter(title: "On shift")
    var value: Bool

    init() {}

    init(value: Bool) {
        self.value = value
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        if value {
            _ = try ClockActions.clockIn(now: AppClock.now())
        } else {
            _ = try ClockActions.clockOut(now: AppClock.now())
        }
        await ShiftLiveActivity.sync()
        return .result()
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
        let context = try SharedStore.container().mainContext
        guard let job = SharedStore.currentJob(in: SharedStore.fetchJobs(context)) else {
            return "You haven't set up a job yet. Open Honest Hours to add one."
        }
        if job.runningShift != nil {
            return ShortcutReply.alreadyIn(SharedStore.clockModel(for: job, now: now))
        }
        try TimeClock.clockIn(job: job, at: now, context: context)
        changed()
        return ShortcutReply.clockedIn(SharedStore.clockModel(for: job, now: now))
    }

    @MainActor
    static func clockOut(now: Date) throws -> String {
        let context = try SharedStore.container().mainContext
        guard let job = SharedStore.currentJob(in: SharedStore.fetchJobs(context)), job.runningShift != nil else {
            return ShortcutReply.notClockedIn
        }
        try TimeClock.clockOut(job: job, at: now, context: context)
        changed()
        return ShortcutReply.clockedOut(SharedStore.clockModel(for: job, now: now))
    }

    @MainActor
    static func startBreak(now: Date) throws -> String {
        let context = try SharedStore.container().mainContext
        guard let job = SharedStore.currentJob(in: SharedStore.fetchJobs(context)), job.runningShift != nil else {
            return ShortcutReply.notClockedIn
        }
        if TimeClock.openBreakID(job: job) != nil { return ShortcutReply.alreadyOnBreak }
        try TimeClock.startBreak(job: job, at: now, context: context)
        changed()
        return ShortcutReply.breakStarted(SharedStore.clockModel(for: job, now: now))
    }

    @MainActor
    static func endBreak(now: Date) throws -> String {
        let context = try SharedStore.container().mainContext
        guard let job = SharedStore.currentJob(in: SharedStore.fetchJobs(context)), job.runningShift != nil else {
            return ShortcutReply.notClockedIn
        }
        guard TimeClock.openBreakID(job: job) != nil else { return ShortcutReply.notOnBreak }
        try TimeClock.endBreak(job: job, at: now, context: context)
        changed()
        return ShortcutReply.breakEnded(SharedStore.clockModel(for: job, now: now))
    }

    @MainActor
    static func hoursThisWeek(now: Date) throws -> String {
        let container = try SharedStore.container()
        let jobs = SharedStore.fetchJobs(container.mainContext).filter { !$0.isArchived }
        return ShortcutReply.hoursThisWeek(jobs.map { SharedStore.clockModel(for: $0, now: now) })
    }

    private static func changed() {
        SharedStore.markChanged()
        SharedStore.refreshWidgets()
    }
}
