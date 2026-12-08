// Clocking in and out against the saved data.
// A running shift is a saved Shift with no end time, so closing the app or
// restarting the phone can never lose it.
#if canImport(SwiftData)
import Foundation
import SwiftData
import PayEngine

extension Shift {
    /// The running shift in the form the clock maths takes. Nil once the shift has ended.
    public var clockSession: ClockSession? {
        guard end == nil, let job else { return nil }
        var session = ClockSession(shiftID: id, jobID: job.id, start: start, timeZoneID: timeZoneID)
        let segments = (breaks ?? []).sorted { $0.start < $1.start }
        for segment in segments {
            if let segmentEnd = segment.end {
                session.breaks.append(BreakInput(start: segment.start, end: segmentEnd, isPaid: segment.isPaid))
            } else {
                session.openBreakStart = segment.start
                session.openBreakIsPaid = segment.isPaid
            }
        }
        return session
    }
}

extension Job {
    /// The shift that is clocked in right now, if any.
    public var runningShift: Shift? {
        (shifts ?? []).first { $0.end == nil }
    }

    /// Every finished shift, ready for the pay maths.
    public var finishedShifts: [ShiftInput] {
        (shifts ?? []).compactMap(\.engineInput)
    }
}

public enum TimeClock {
    /// Starts a shift now. Throws if this job is already clocked in.
    @discardableResult
    public static func clockIn(
        job: Job,
        at now: Date,
        timeZoneID: String = TimeZone.current.identifier,
        context: ModelContext
    ) throws -> Shift {
        guard job.runningShift == nil else { throw ClockError.alreadyClockedIn }
        let shift = Shift()
        shift.start = now
        shift.end = nil
        shift.timeZoneID = timeZoneID
        shift.source = "clock"
        shift.createdAt = now
        shift.updatedAt = now
        context.insert(shift)
        shift.job = job
        try context.save()
        return shift
    }

    public static func startBreak(job: Job, at now: Date, isPaid: Bool = false, context: ModelContext) throws {
        guard let shift = job.runningShift, var session = shift.clockSession else { throw ClockError.notClockedIn }
        try session.startBreak(at: now, isPaid: isPaid)
        let segment = BreakSegment()
        segment.start = now
        segment.end = nil
        segment.isPaid = isPaid
        context.insert(segment)
        segment.shift = shift
        shift.updatedAt = now
        try context.save()
    }

    public static func endBreak(job: Job, at now: Date, context: ModelContext) throws {
        guard let shift = job.runningShift, var session = shift.clockSession else { throw ClockError.notClockedIn }
        try session.endBreak(at: now)
        guard let open = (shift.breaks ?? []).first(where: { $0.end == nil }) else { throw ClockError.notOnBreak }
        open.end = now
        shift.updatedAt = now
        try context.save()
    }

    /// Ends the shift now. A break that is still running ends at the same moment.
    @discardableResult
    public static func clockOut(job: Job, at now: Date, context: ModelContext) throws -> Shift {
        guard let shift = job.runningShift, let session = shift.clockSession else { throw ClockError.notClockedIn }
        _ = try session.clockOut(at: now)
        for segment in shift.breaks ?? [] where segment.end == nil {
            segment.end = now
        }
        shift.end = now
        shift.updatedAt = now
        try context.save()
        return shift
    }
}
#endif
