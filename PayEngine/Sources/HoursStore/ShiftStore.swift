// Saving, copying and deleting finished shifts.
#if canImport(SwiftData)
import Foundation
import SwiftData
import PayEngine

/// A shift that was just deleted, kept in memory so "Undo" can put it back exactly as it was.
public struct RemovedShift: Hashable, Sendable {
    public var shift: ShiftInput
    public var source: String
    public var createdAt: Date
}

public enum ShiftStore {
    /// Saves a new shift, or the changes to one that is already saved (matched by its id).
    @discardableResult
    public static func save(_ input: ShiftInput, job: Job, at now: Date = Date.now, context: ModelContext) throws -> Shift {
        if let existing = (job.shifts ?? []).first(where: { $0.id == input.id }) {
            existing.apply(input, job: job, context: context)
            existing.updatedAt = now
            try context.save()
            return existing
        }
        let shift = insert(input, job: job, source: "manual", createdAt: now, context: context)
        try context.save()
        return shift
    }

    /// Adds several new shifts in one go (duplicating a shift, or copying a week).
    public static func add(_ inputs: [ShiftInput], job: Job, at now: Date = Date.now, context: ModelContext) throws {
        for input in inputs {
            insert(input, job: job, source: "manual", createdAt: now, context: context)
        }
        try context.save()
    }

    /// Deletes finished shifts and hands back what was deleted, so it can be undone.
    /// A shift that is still running is never touched.
    @discardableResult
    public static func remove(_ ids: Set<UUID>, job: Job, context: ModelContext) throws -> [RemovedShift] {
        var removed: [RemovedShift] = []
        let targets = (job.shifts ?? []).filter { ids.contains($0.id) }
        for shift in targets {
            guard let input = shift.engineInput else { continue }
            removed.append(RemovedShift(shift: input, source: shift.source, createdAt: shift.createdAt))
            // Taken off the job first, so nothing can read a deleted shift through the job.
            job.shifts?.removeAll { $0 === shift }
            context.delete(shift)
        }
        try context.save()
        return removed
    }

    /// Puts deleted shifts back.
    public static func restore(_ removed: [RemovedShift], job: Job, context: ModelContext) throws {
        let present = Set((job.shifts ?? []).map(\.id))
        for item in removed where !present.contains(item.shift.id) {
            insert(item.shift, job: job, source: item.source, createdAt: item.createdAt, context: context)
        }
        try context.save()
    }

    @discardableResult
    private static func insert(
        _ input: ShiftInput,
        job: Job,
        source: String,
        createdAt: Date,
        context: ModelContext
    ) -> Shift {
        let shift = Shift()
        context.insert(shift)
        shift.apply(input, job: job, context: context)
        shift.source = source
        shift.createdAt = createdAt
        return shift
    }
}
#endif
