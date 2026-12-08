#if canImport(SwiftData)
import Foundation
import SwiftData
import Testing
import PayEngine
@testable import HoursStore

@Suite struct BackupStoreTests {
    /// An empty phone. The container has to be kept alive for as long as its context is used.
    @MainActor private func phone() throws -> ModelContainer {
        let config = ModelConfiguration(UUID().uuidString, isStoredInMemoryOnly: true)
        return try ModelContainer(for: Job.self, Shift.self, BreakSegment.self, configurations: config)
    }

    private let start = Date(timeIntervalSince1970: 1_796_630_400)

    /// Two jobs (one archived), finished shifts with breaks and notes, and one shift clocked in and on a break.
    @MainActor private func fill(_ context: ModelContext) throws -> [Job] {
        let warehouse = Job()
        context.insert(warehouse)
        warehouse.name = "Warehouse"
        warehouse.hourlyRate = Decimal(string: "12.71")!
        warehouse.otRule = "weekly"
        warehouse.otMultiplier = Decimal(string: "1.5")!
        warehouse.colourHex = "#E8FF3A"
        warehouse.defaultBreakMinutes = 30
        warehouse.defaultStartMinute = 22 * 60
        warehouse.defaultEndMinute = 6 * 60
        warehouse.payPeriodKind = "fortnightly"
        warehouse.payPeriodAnchor = LocalDate(year: 2026, month: 11, day: 30)
        warehouse.roundingMinutes = 15

        let bar = Job()
        context.insert(bar)
        bar.name = "Bar"
        bar.hourlyRate = Decimal(string: "11.00")!
        bar.currencyCode = "USD"
        bar.sortIndex = 1
        bar.isArchived = true

        for day in 0..<3 {
            let begin = start.addingTimeInterval(TimeInterval(day) * 86_400)
            let input = ShiftInput(
                jobID: warehouse.id,
                start: begin,
                end: begin.addingTimeInterval(8 * 3600),
                timeZoneID: "Europe/London",
                unpaidBreakMinutes: day == 0 ? 30 : 0,
                breaks: day == 1 ? [BreakInput(start: begin.addingTimeInterval(3600), end: begin.addingTimeInterval(4500))] : [],
                rateOverride: day == 2 ? Decimal(string: "19.07")! : nil,
                multiplierOverride: day == 2 ? 2 : nil,
                note: day == 2 ? "Bank holiday" : ""
            )
            let shift = Shift()
            context.insert(shift)
            shift.apply(input, job: warehouse, context: context)
        }
        let barShift = Shift()
        context.insert(barShift)
        barShift.apply(
            ShiftInput(jobID: bar.id, start: start, end: start.addingTimeInterval(5 * 3600), timeZoneID: "America/New_York"),
            job: bar, context: context
        )
        try context.save()

        let now = start.addingTimeInterval(5 * 86_400)
        try TimeClock.clockIn(job: warehouse, at: now, timeZoneID: "Europe/London", context: context)
        try TimeClock.startBreak(job: warehouse, at: now.addingTimeInterval(3600), context: context)
        try TimeClock.endBreak(job: warehouse, at: now.addingTimeInterval(5400), context: context)
        try TimeClock.startBreak(job: warehouse, at: now.addingTimeInterval(7200), isPaid: true, context: context)
        return [warehouse, bar]
    }

    /// T29: every field is identical after saving a backup and putting it back on an empty phone.
    @Test @MainActor func aBackupPutBackOnAnEmptyPhoneMatchesInEveryField() throws {
        let firstPhone = try phone()
        let first = firstPhone.mainContext
        let jobs = try fill(first)
        let made = BackupStore.make(jobs: jobs, settings: ["hoursStyle": "decimal"], at: start.addingTimeInterval(6 * 86_400))
        #expect(made.jobs.count == 2)
        #expect(made.shifts.count == 4)
        #expect(made.clock.sessions.count == 1)

        // Through the real file, as text.
        let read = try BackupFile.decode(try made.encoded())
        #expect(read == made)

        let secondPhone = try phone()
        let second = secondPhone.mainContext
        try BackupStore.restore(read, context: second)
        let restored = try second.fetch(FetchDescriptor<Job>())
        let again = BackupStore.make(jobs: restored, settings: ["hoursStyle": "decimal"], at: made.exportedAt)
        #expect(again == made)

        let warehouse = try #require(restored.first { $0.name == "Warehouse" })
        let session = try #require(warehouse.runningShift?.clockSession)
        #expect(session.breaks.count == 1)
        #expect(session.openBreakStart != nil)
        #expect(session.openBreakIsPaid)
        #expect(restored.first { $0.name == "Bar" }?.isArchived == true)
        withExtendedLifetime((firstPhone, secondPhone)) {}
    }

    @Test @MainActor func puttingABackupBackReplacesWhatWasThere() throws {
        let firstPhone = try phone()
        let first = firstPhone.mainContext
        let made = BackupStore.make(jobs: try fill(first), at: start)

        let secondPhone = try phone()
        let second = secondPhone.mainContext
        let other = Job()
        second.insert(other)
        other.name = "Old job"
        let old = Shift()
        second.insert(old)
        old.apply(
            ShiftInput(jobID: other.id, start: start, end: start.addingTimeInterval(3600), timeZoneID: "Europe/London"),
            job: other, context: second
        )
        try second.save()

        try BackupStore.restore(made, context: second)
        let jobs = try second.fetch(FetchDescriptor<Job>())
        #expect(Set(jobs.map(\.name)) == ["Warehouse", "Bar"])
        #expect(try second.fetch(FetchDescriptor<Shift>()).count == 5)
        #expect(BackupStore.make(jobs: jobs, at: start) == made)

        // Putting the same backup back twice changes nothing.
        try BackupStore.restore(made, context: second)
        #expect(BackupStore.make(jobs: try second.fetch(FetchDescriptor<Job>()), at: start) == made)
        withExtendedLifetime((firstPhone, secondPhone)) {}
    }

    @Test @MainActor func anEmptyPhoneMakesAnEmptyBackupThatCanBePutBack() throws {
        let contextPhone = try phone()
        let context = contextPhone.mainContext
        let made = BackupStore.make(jobs: [], at: start)
        #expect(made.jobs.isEmpty && made.shifts.isEmpty)
        try BackupStore.restore(made, context: context)
        #expect(try context.fetch(FetchDescriptor<Job>()).isEmpty)
        withExtendedLifetime(contextPhone) {}
    }
}
#endif
