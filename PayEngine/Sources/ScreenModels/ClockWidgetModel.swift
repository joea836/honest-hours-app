import Foundation
import PayEngine

/// What the Home Screen and Lock Screen widgets show. Built from the same numbers as the
/// Clock screen, so the widget can never disagree with the app.
public struct ClockWidgetModel: Hashable, Sendable {
    public var status: ClockScreenModel.Status
    public var jobID: UUID
    public var jobName: String
    public var jobColour: JobColour
    /// The widget's timer counts up from here: the clock-in time, or the start of the break.
    /// Nil when not clocked in.
    public var timerStart: Date?
    /// "On shift", "On break" or "Off shift".
    public var statusWord: String
    /// "Since 07:58", or "Not clocked in".
    public var sinceLine: String
    /// Paid time this week, the running shift included: "32:15".
    public var weekHours: String
    /// Pay this week before tax: "£409.93". Nil when the job has no rate.
    public var weekPay: String?
    /// "Clock in" or "Clock out".
    public var buttonTitle: String
    /// The second button while clocked in: "Break" on shift, "End break" on a break. Nil off shift.
    public var breakButtonTitle: String?
    /// Under the timer on the Lock Screen's live shift: "Since 07:58 · 30 min break off" on shift,
    /// "Break since 12:05" on a break. Only changes when a button is pressed, so it never goes stale.
    public var detailLine: String
    /// One sentence for VoiceOver.
    public var spokenSummary: String

    public var isClockedIn: Bool { status != .offShift }
    public var isOnBreak: Bool { status == .onBreak }

    public init(clock: ClockScreenModel, jobID: UUID, session: ClockSession?) {
        status = clock.status
        self.jobID = jobID
        jobName = clock.jobName
        jobColour = clock.jobColour
        weekHours = clock.weekPaidHours
        weekPay = clock.weekPay?.joined
        switch clock.status {
        case .offShift:
            timerStart = nil
            statusWord = "Off shift"
            sinceLine = "Not clocked in"
            buttonTitle = "Clock in"
            breakButtonTitle = nil
            detailLine = "Not clocked in"
        case .onShift:
            timerStart = session?.start
            statusWord = "On shift"
            sinceLine = Self.since(clock.statusLine, dropping: "On shift since ")
            buttonTitle = "Clock out"
            breakButtonTitle = "Break"
            detailLine = sinceLine + " · " + clock.breakLine
        case .onBreak:
            timerStart = session?.openBreakStart
            statusWord = "On break"
            sinceLine = Self.since(clock.statusLine, dropping: "On break since ")
            buttonTitle = "Clock out"
            breakButtonTitle = "End break"
            detailLine = "Break " + sinceLine.lowercased()
        }
        var spoken = clock.jobName + ". "
        switch clock.status {
        case .offShift: spoken += "Not clocked in. "
        case .onShift, .onBreak: spoken += clock.statusLine + ". "
        }
        spoken += weekHours + " this week"
        if let weekPay { spoken += ", " + weekPay }
        spokenSummary = spoken + "."
    }

    private static func since(_ line: String, dropping prefix: String) -> String {
        line.hasPrefix(prefix) ? "Since " + line.dropFirst(prefix.count) : line
    }
}

/// What Siri says back for the Shortcuts actions.
public enum ShortcutReply {
    /// "You've worked 32:15 this week, £409.93 before tax." With more than one job, a line each.
    public static func hoursThisWeek(_ jobs: [ClockScreenModel]) -> String {
        if jobs.isEmpty {
            return "You haven't set up a job yet. Open Honest Hours to add one."
        }
        if jobs.count == 1, let job = jobs.first {
            var reply = "You've worked " + job.weekPaidHours + " this week"
            if let pay = job.weekPay { reply += ", " + pay.joined + " before tax" }
            return reply + "."
        }
        let lines = jobs.map { job -> String in
            var line = job.jobName + ": " + job.weekPaidHours
            if let pay = job.weekPay { line += ", " + pay.joined }
            return line
        }
        return "This week. " + lines.joined(separator: ". ") + "."
    }

    /// "Clocked in at Warehouse at 07:58."
    public static func clockedIn(_ job: ClockScreenModel) -> String {
        "Clocked in at " + job.jobName + " " + job.statusLine.replacingOccurrences(of: "On shift since ", with: "at ") + "."
    }

    /// "You're already clocked in at Warehouse, since 07:58."
    public static func alreadyIn(_ job: ClockScreenModel) -> String {
        let since = job.statusLine
            .replacingOccurrences(of: "On shift since ", with: "since ")
            .replacingOccurrences(of: "On break since ", with: "on a break since ")
        return "You're already clocked in at " + job.jobName + ", " + since + "."
    }

    /// "Clocked out of Warehouse. 7:18 paid, £92.78."
    public static func clockedOut(_ job: ClockScreenModel) -> String {
        var reply = "Clocked out of " + job.jobName + "."
        if let summary = job.lastShiftSummary { reply += " " + summary.prefix(1).uppercased() + summary.dropFirst() + "." }
        return reply
    }

    public static let notClockedIn = "You're not clocked in."

    /// "Break started at 12:05."
    public static func breakStarted(_ job: ClockScreenModel) -> String {
        "Break started " + job.statusLine.replacingOccurrences(of: "On break since ", with: "at ") + "."
    }

    /// "Back on shift at Warehouse."
    public static func breakEnded(_ job: ClockScreenModel) -> String {
        "Break over. Back on shift at " + job.jobName + "."
    }

    public static let alreadyOnBreak = "You're already on a break."
    public static let notOnBreak = "You're not on a break."
}
