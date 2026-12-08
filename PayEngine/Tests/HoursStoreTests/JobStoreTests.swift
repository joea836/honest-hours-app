#if canImport(SwiftData)
import Foundation
import SwiftData
import Testing
import PayEngine
@testable import HoursStore

@Suite struct JobStoreTests {
    private let today = LocalDate(year: 2026, month: 12, day: 8)

    @MainActor private func makeStore() throws -> (ModelContainer, Job) {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Job.self, Shift.self, BreakSegment.self, configurations: config)
        let job = Job()
        job.name = "Warehouse"
        job.hourlyRate = Decimal(string: "12.71")!
        job.currencyCode = "USD"
        job.weekStartsOn = 1
        container.mainContext.insert(job)
        try container.mainContext.save()
        return (container, job)
    }

    @Test @MainActor func changedSettingsAreSavedAndReadBackTheSame() throws {
        let (container, job) = try makeStore()
        var record = job.record
        record.rules.otRule = .dailyDouble
        record.rules.otMultiplier = Decimal(string: "1.3")!
        record.rules.weeklyOTAfterMinutes = 2250
        record.payPeriodKind = .fourWeekly
        record.payPeriodAnchor = LocalDate(year: 2026, month: 11, day: 30)
        record.defaultStartMinute = 1320
        record.defaultEndMinute = 360
        try JobStore.save(record, to: job, context: container.mainContext)
        #expect(job.record == record)
    }

    @Test @MainActor func aSecondJobCopiesCurrencyAndWeekStartAndGoesLast() throws {
        let (container, first) = try makeStore()
        let second = try JobStore.add(name: "Bar", like: first, today: today, among: [first], context: container.mainContext)
        #expect(second.currencyCode == "USD")
        #expect(second.weekStartsOn == 1)
        #expect(second.sortIndex == first.sortIndex + 1)
        #expect(second.hourlyRate == 0)
        #expect(second.payPeriodAnchor == LocalDate(year: 2026, month: 12, day: 6), "The Sunday that starts this week")
    }

    @Test @MainActor func theLastOpenJobCannotBeArchived() throws {
        let (container, first) = try makeStore()
        let context = container.mainContext
        #expect(throws: JobStoreError.lastOpenJob) {
            try JobStore.archive(first, among: [first], context: context)
        }
        let second = try JobStore.add(name: "Bar", like: first, today: today, among: [first], context: context)
        try JobStore.archive(first, among: [first, second], context: context)
        #expect(first.isArchived)
        #expect(throws: JobStoreError.lastOpenJob) {
            try JobStore.archive(second, among: [first, second], context: context)
        }
        try JobStore.restore(first, context: context)
        #expect(!first.isArchived)
    }

    @Test @MainActor func aJobWithTheClockRunningCannotBeArchived() throws {
        let (container, first) = try makeStore()
        let context = container.mainContext
        let second = try JobStore.add(name: "Bar", like: first, today: today, among: [first], context: context)
        try TimeClock.clockIn(job: first, at: Date(timeIntervalSince1970: 1_796_000_000), context: context)
        #expect(throws: JobStoreError.clockedIn) {
            try JobStore.archive(first, among: [first, second], context: context)
        }
        #expect(!first.isArchived)
    }

    @Test @MainActor func reorderingSavesTheNewOrder() throws {
        let (container, first) = try makeStore()
        let context = container.mainContext
        let second = try JobStore.add(name: "Bar", like: first, today: today, among: [first], context: context)
        try JobStore.reorder([second, first], context: context)
        #expect(second.sortIndex == 0)
        #expect(first.sortIndex == 1)
    }
}
#endif
