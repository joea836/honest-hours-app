#if canImport(SwiftData)
import Foundation
import SwiftData
import Testing
import PayEngine
@testable import HoursStore

@Suite struct ShiftStoreTests {
    private let london = TimeZone(identifier: "Europe/London")!

    @MainActor private func makeStore() throws -> (ModelContainer, Job) {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Job.self, Shift.self, BreakSegment.self, configurations: config)
        let job = Job()
        job.name = "Warehouse"
        job.hourlyRate = Decimal(string: "12.71")!
        container.mainContext.insert(job)
        try container.mainContext.save()
        return (container, job)
    }

    private func night(_ job: Job, day: Int) -> ShiftInput {
        let date = LocalDate(year: 2026, month: 12, day: day)
        let resolved = WallClock.shift(on: date, startMinute: 22 * 60, endMinute: 6 * 60, in: london)
        return ShiftInput(
            jobID: job.id,
            start: resolved.start,
            end: resolved.end,
            timeZoneID: london.identifier,
            unpaidBreakMinutes: 30,
            note: "Nights"
        )
    }

    @Test @MainActor func savingANewShiftThenEditingItKeepsOneShift() throws {
        let (container, job) = try makeStore()
        let context = container.mainContext

        var input = night(job, day: 8)
        let saved = try ShiftStore.save(input, job: job, context: context)
        #expect(saved.source == "manual")
        #expect(job.finishedShifts == [input])

        input.unpaidBreakMinutes = 45
        input.end = input.end.addingTimeInterval(900)
        try ShiftStore.save(input, job: job, context: context)
        #expect(try context.fetch(FetchDescriptor<Shift>()).count == 1, "Editing must never make a second copy")
        #expect(job.finishedShifts == [input])
    }

    @Test @MainActor func deletingCanBeUndoneExactly() throws {
        let (container, job) = try makeStore()
        let context = container.mainContext
        let first = night(job, day: 8)
        let second = night(job, day: 9)
        try ShiftStore.add([first, second], job: job, context: context)
        #expect(job.finishedShifts.count == 2)

        let removed = try ShiftStore.remove([first.id], job: job, context: context)
        #expect(removed.map(\.shift) == [first])
        #expect(job.finishedShifts == [second])

        try ShiftStore.restore(removed, job: job, context: context)
        #expect(Set(job.finishedShifts) == Set([first, second]))

        // Undoing twice must not bring it back twice.
        try ShiftStore.restore(removed, job: job, context: context)
        #expect(try context.fetch(FetchDescriptor<Shift>()).count == 2)
    }

    @Test @MainActor func aRunningShiftIsNeverDeletedFromTheList() throws {
        let (container, job) = try makeStore()
        let context = container.mainContext
        let running = try TimeClock.clockIn(job: job, at: Date(timeIntervalSince1970: 1_796_630_400), timeZoneID: london.identifier, context: context)
        let removed = try ShiftStore.remove([running.id], job: job, context: context)
        #expect(removed.isEmpty)
        #expect(job.runningShift != nil)
    }

    @Test @MainActor func aClockedShiftKeepsItsBreaksThroughDeleteAndUndo() throws {
        let (container, job) = try makeStore()
        let context = container.mainContext
        let start = Date(timeIntervalSince1970: 1_796_630_400)
        try TimeClock.clockIn(job: job, at: start, timeZoneID: london.identifier, context: context)
        try TimeClock.startBreak(job: job, at: start.addingTimeInterval(3600), context: context)
        try TimeClock.endBreak(job: job, at: start.addingTimeInterval(5400), context: context)
        try TimeClock.clockOut(job: job, at: start.addingTimeInterval(8 * 3600), context: context)
        let before = job.finishedShifts
        #expect(before.first?.breaks.count == 1)

        let removed = try ShiftStore.remove(Set(before.map(\.id)), job: job, context: context)
        #expect(job.finishedShifts.isEmpty)
        #expect(try context.fetch(FetchDescriptor<BreakSegment>()).isEmpty, "Deleting a shift takes its breaks with it")
        try ShiftStore.restore(removed, job: job, context: context)
        #expect(job.finishedShifts == before)
        #expect(try context.fetch(FetchDescriptor<Shift>()).first?.source == "clock")
    }
}
#endif
