// Adding jobs, saving their settings, archiving and reordering them.
#if canImport(SwiftData)
import Foundation
import SwiftData
import PayEngine

public enum JobStoreError: Error, Equatable, Sendable {
    /// The app always keeps one open job to clock in to.
    case lastOpenJob
    /// A job cannot be archived while its clock is running.
    case clockedIn
}

public enum JobStore {
    /// Saves changed settings onto a job.
    public static func save(_ record: JobRecord, to job: Job, context: ModelContext) throws {
        job.apply(record)
        try context.save()
    }

    /// Adds a job at the end of the list. Currency and week start are copied from `like`,
    /// so a second job starts out matching the first.
    @discardableResult
    public static func add(
        name: String,
        like other: Job?,
        today: LocalDate,
        among jobs: [Job],
        context: ModelContext
    ) throws -> Job {
        let job = Job()
        job.name = name
        job.colourHex = JobColour.firstUnused(by: jobs.map(\.colourHex)).hex
        job.currencyCode = other?.currencyCode ?? "GBP"
        job.weekStartsOn = other?.weekStartsOn ?? 2
        job.payPeriodAnchor = today.startOfWeek(weekStartsOn: job.weekStartsOn)
        job.sortIndex = (jobs.map(\.sortIndex).max() ?? -1) + 1
        context.insert(job)
        try context.save()
        return job
    }

    /// Archives a job: it leaves the Clock and Timesheet but keeps every shift.
    public static func archive(_ job: Job, among jobs: [Job], context: ModelContext) throws {
        guard job.runningShift == nil else { throw JobStoreError.clockedIn }
        guard jobs.contains(where: { !$0.isArchived && $0.id != job.id }) else { throw JobStoreError.lastOpenJob }
        job.isArchived = true
        try context.save()
    }

    /// Brings an archived job back.
    public static func restore(_ job: Job, context: ModelContext) throws {
        job.isArchived = false
        try context.save()
    }

    /// Saves a new order: the first job in the list is shown first everywhere.
    public static func reorder(_ jobs: [Job], context: ModelContext) throws {
        for (index, job) in jobs.enumerated() {
            job.sortIndex = index
        }
        try context.save()
    }
}
#endif
