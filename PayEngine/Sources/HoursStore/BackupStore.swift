#if canImport(SwiftData)
import Foundation
import SwiftData
import PayEngine

/// Makes the backup file from what is saved, and puts a backup file back.
public enum BackupStore {
    /// Everything saved, as one backup file: every job (archived ones too), every finished shift
    /// and any shift that is clocked in right now.
    public static func make(jobs: [Job], settings: [String: String] = [:], at now: Date = Date.now) -> BackupFile {
        let ordered = jobs.sorted { ($0.sortIndex, $0.id.uuidString) < ($1.sortIndex, $1.id.uuidString) }
        let shifts = ordered
            .flatMap(\.finishedShifts)
            .sorted { ($0.start, $0.id.uuidString) < ($1.start, $1.id.uuidString) }
        let running = ordered.compactMap { $0.runningShift?.clockSession }
        return BackupFile(
            exportedAt: now,
            jobs: ordered.map(\.record),
            shifts: shifts,
            clock: ClockBoard(sessions: running),
            settings: settings
        )
    }

    /// Replaces everything saved with what is in the backup. Nothing is changed if it fails.
    public static func restore(_ file: BackupFile, context: ModelContext) throws {
        do {
            for old in try context.fetch(FetchDescriptor<Job>()) {
                context.delete(old)
            }
            // Anything left without a job (there should be none) goes too.
            for stray in try context.fetch(FetchDescriptor<Shift>()) {
                context.delete(stray)
            }
            for stray in try context.fetch(FetchDescriptor<BreakSegment>()) {
                context.delete(stray)
            }

            var byID: [UUID: Job] = [:]
            for record in file.jobs where byID[record.rules.id] == nil {
                let job = Job()
                context.insert(job)
                job.apply(record)
                byID[record.rules.id] = job
            }

            var seen = Set<UUID>()
            for input in file.shifts {
                // A shift whose job is missing from the file cannot be shown anywhere, so it is left out.
                guard let job = byID[input.jobID], seen.insert(input.id).inserted else { continue }
                let shift = Shift()
                context.insert(shift)
                shift.apply(input, job: job, context: context)
                shift.createdAt = file.exportedAt
                shift.updatedAt = file.exportedAt
            }

            for session in file.clock.sessions.values {
                guard let job = byID[session.jobID], seen.insert(session.shiftID).inserted else { continue }
                let shift = Shift()
                context.insert(shift)
                shift.id = session.shiftID
                shift.job = job
                shift.start = session.start
                shift.end = nil
                shift.timeZoneID = session.timeZoneID
                shift.source = "clock"
                shift.createdAt = session.start
                shift.updatedAt = file.exportedAt
                var segments: [BreakSegment] = []
                for item in session.breaks {
                    let segment = BreakSegment()
                    segment.start = item.start
                    segment.end = item.end
                    segment.isPaid = item.isPaid
                    context.insert(segment)
                    segment.shift = shift
                    segments.append(segment)
                }
                if let open = session.openBreakStart {
                    let segment = BreakSegment()
                    segment.start = open
                    segment.end = nil
                    segment.isPaid = session.openBreakIsPaid
                    context.insert(segment)
                    segment.shift = shift
                    segments.append(segment)
                }
                shift.breaks = segments
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}
#endif
