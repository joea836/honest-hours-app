import Foundation

public enum ClockError: Error, Equatable, Sendable {
    case alreadyClockedIn
    case notClockedIn
    case alreadyOnBreak
    case notOnBreak
    case timeBeforeStart
}

/// A shift that is running right now. It stores the moment it started, not a ticking counter,
/// so closing the app, restarting the phone or changing time zone can't lose or bend the time.
public struct ClockSession: Hashable, Codable, Sendable {
    public var shiftID: UUID
    public var jobID: UUID
    public var start: Date
    public var timeZoneID: String
    public var breaks: [BreakInput]
    public var openBreakStart: Date?
    public var openBreakIsPaid: Bool

    public init(shiftID: UUID = UUID(), jobID: UUID, start: Date, timeZoneID: String) {
        self.shiftID = shiftID
        self.jobID = jobID
        self.start = start
        self.timeZoneID = timeZoneID
        self.breaks = []
        self.openBreakStart = nil
        self.openBreakIsPaid = false
    }

    public var isOnBreak: Bool { openBreakStart != nil }

    public mutating func startBreak(at now: Date, isPaid: Bool = false) throws {
        guard openBreakStart == nil else { throw ClockError.alreadyOnBreak }
        guard now >= start else { throw ClockError.timeBeforeStart }
        openBreakStart = now
        openBreakIsPaid = isPaid
    }

    public mutating func endBreak(at now: Date) throws {
        guard let began = openBreakStart else { throw ClockError.notOnBreak }
        guard now >= began else { throw ClockError.timeBeforeStart }
        breaks.append(BreakInput(start: began, end: now, isPaid: openBreakIsPaid))
        openBreakStart = nil
        openBreakIsPaid = false
    }

    /// Seconds since clocking in.
    public func elapsedSeconds(at now: Date) -> Int {
        max(0, epochSeconds(now) - epochSeconds(start))
    }

    /// Seconds of unpaid break so far, including a break that is still running.
    public func unpaidBreakSeconds(at now: Date) -> Int {
        var total = breaks.filter { !$0.isPaid }.reduce(0) { $0 + $1.seconds }
        if let began = openBreakStart, !openBreakIsPaid {
            total += max(0, epochSeconds(now) - epochSeconds(began))
        }
        return total
    }

    /// Paid time so far. Drives the live timer and the live pay estimate.
    public func paidSeconds(at now: Date) -> Int {
        max(0, elapsedSeconds(at: now) - unpaidBreakSeconds(at: now))
    }

    /// Ends the shift. A break that is still running is ended at the same moment.
    public func clockOut(at now: Date) throws -> ShiftInput {
        guard now >= start else { throw ClockError.timeBeforeStart }
        var finished = self
        if finished.isOnBreak { try finished.endBreak(at: now) }
        return ShiftInput(
            id: shiftID,
            jobID: jobID,
            start: start,
            end: now,
            timeZoneID: timeZoneID,
            breaks: finished.breaks
        )
    }
}

/// Everything that is clocked in right now: at most one running shift per job.
public struct ClockBoard: Hashable, Codable, Sendable {
    public private(set) var sessions: [UUID: ClockSession]

    public init() {
        sessions = [:]
    }

    /// A board from shifts that are already running (for example when making a backup).
    public init(sessions running: [ClockSession]) {
        sessions = Dictionary(running.map { ($0.jobID, $0) }, uniquingKeysWith: { first, _ in first })
    }

    public func session(for jobID: UUID) -> ClockSession? {
        sessions[jobID]
    }

    public mutating func clockIn(jobID: UUID, at now: Date, timeZoneID: String) throws {
        guard sessions[jobID] == nil else { throw ClockError.alreadyClockedIn }
        sessions[jobID] = ClockSession(jobID: jobID, start: now, timeZoneID: timeZoneID)
    }

    public mutating func startBreak(jobID: UUID, at now: Date, isPaid: Bool = false) throws {
        guard var session = sessions[jobID] else { throw ClockError.notClockedIn }
        try session.startBreak(at: now, isPaid: isPaid)
        sessions[jobID] = session
    }

    public mutating func endBreak(jobID: UUID, at now: Date) throws {
        guard var session = sessions[jobID] else { throw ClockError.notClockedIn }
        try session.endBreak(at: now)
        sessions[jobID] = session
    }

    public mutating func clockOut(jobID: UUID, at now: Date) throws -> ShiftInput {
        guard let session = sessions[jobID] else { throw ClockError.notClockedIn }
        let shift = try session.clockOut(at: now)
        sessions[jobID] = nil
        return shift
    }
}
