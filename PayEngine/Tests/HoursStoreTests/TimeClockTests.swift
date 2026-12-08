#if canImport(SwiftData)
import Foundation
import SwiftData
import Testing
import PayEngine
@testable import HoursStore

@Suite struct TimeClockTests {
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

    private let start = Date(timeIntervalSince1970: 1_796_630_400)

    @Test @MainActor func clockInBreakAndOutSavesOneFinishedShift() throws {
        let (container, job) = try makeStore()
        let context = container.mainContext

        try TimeClock.clockIn(job: job, at: start, timeZoneID: "Europe/London", context: context)
        #expect(job.runningShift != nil)
        #expect(job.finishedShifts.isEmpty)

        try TimeClock.startBreak(job: job, at: start.addingTimeInterval(4 * 3600), context: context)
        #expect(job.runningShift?.clockSession?.isOnBreak == true)
        try TimeClock.endBreak(job: job, at: start.addingTimeInterval(4 * 3600 + 1800), context: context)
        #expect(job.runningShift?.clockSession?.isOnBreak == false)

        let saved = try TimeClock.clockOut(job: job, at: start.addingTimeInterval(8 * 3600 + 1800), context: context)
        #expect(job.runningShift == nil)
        #expect(saved.source == "clock")

        let finished = job.finishedShifts
        #expect(finished.count == 1)
        let range = DateRange(from: LocalDate(year: 2026, month: 12, day: 1), through: LocalDate(year: 2026, month: 12, day: 31))
        let result = PayEngine.calculate(jobs: [job.rules], shifts: finished, range: range)
        // 8 h 30 min on the clock less a 30 min unpaid break = 8 h paid = £101.68
        #expect(result.paidSeconds == 8 * 3600)
        #expect(result.totalPay == Decimal(string: "101.68")!)
    }

    @Test @MainActor func cannotClockInTwiceOnTheSameJob() throws {
        let (container, job) = try makeStore()
        let context = container.mainContext
        try TimeClock.clockIn(job: job, at: start, timeZoneID: "Europe/London", context: context)
        #expect(throws: ClockError.alreadyClockedIn) {
            try TimeClock.clockIn(job: job, at: start.addingTimeInterval(60), timeZoneID: "Europe/London", context: context)
        }
        #expect(try context.fetch(FetchDescriptor<Shift>()).count == 1)
    }

    @Test @MainActor func clockingOutOnABreakEndsTheBreakToo() throws {
        let (container, job) = try makeStore()
        let context = container.mainContext
        try TimeClock.clockIn(job: job, at: start, timeZoneID: "Europe/London", context: context)
        try TimeClock.startBreak(job: job, at: start.addingTimeInterval(3 * 3600), context: context)
        try TimeClock.clockOut(job: job, at: start.addingTimeInterval(3 * 3600 + 900), context: context)

        let input = try #require(job.finishedShifts.first)
        #expect(input.breaks.count == 1)
        #expect(input.breaks.first?.seconds == 900)
    }

    @Test @MainActor func runningShiftSurvivesReopeningTheStore() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("clock-\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: url) }
        let jobID: UUID
        do {
            let container = try ModelContainer(
                for: Job.self, Shift.self, BreakSegment.self,
                configurations: ModelConfiguration(url: url)
            )
            let job = Job()
            jobID = job.id
            container.mainContext.insert(job)
            try TimeClock.clockIn(job: job, at: start, timeZoneID: "Europe/London", context: container.mainContext)
        }
        // "Force quit": a brand new container on the same file.
        let reopened = try ModelContainer(
            for: Job.self, Shift.self, BreakSegment.self,
            configurations: ModelConfiguration(url: url)
        )
        let job = try #require(try reopened.mainContext.fetch(FetchDescriptor<Job>()).first { $0.id == jobID })
        let session = try #require(job.runningShift?.clockSession)
        #expect(session.start == start)
        // Reopened 8 h 15 min later: the timer shows the true elapsed time.
        #expect(session.elapsedSeconds(at: start.addingTimeInterval(29_700)) == 29_700)
    }

    @Test @MainActor func breakButtonsNeedARunningShift() throws {
        let (container, job) = try makeStore()
        let context = container.mainContext
        #expect(throws: ClockError.notClockedIn) {
            try TimeClock.startBreak(job: job, at: start, context: context)
        }
        try TimeClock.clockIn(job: job, at: start, timeZoneID: "Europe/London", context: context)
        #expect(throws: ClockError.notOnBreak) {
            try TimeClock.endBreak(job: job, at: start.addingTimeInterval(60), context: context)
        }
    }

    @Test @MainActor func aClockOutByMistakeCanBeTakenBack() throws {
        let (container, job) = try makeStore()
        let context = container.mainContext
        try TimeClock.clockIn(job: job, at: start, timeZoneID: "Europe/London", context: context)
        try TimeClock.startBreak(job: job, at: start.addingTimeInterval(3600), context: context)
        try TimeClock.endBreak(job: job, at: start.addingTimeInterval(5400), context: context)
        try TimeClock.startBreak(job: job, at: start.addingTimeInterval(7200), context: context)
        let before = try #require(job.runningShift?.clockSession)

        let out = start.addingTimeInterval(9000)
        let openBreak = TimeClock.openBreakID(job: job)
        #expect(openBreak != nil)
        let shift = try TimeClock.clockOut(job: job, at: out, context: context)
        #expect(job.runningShift == nil)
        #expect(job.finishedShifts.count == 1)

        try TimeClock.undoClockOut(shift, endedAt: out, openBreak: openBreak, context: context)
        #expect(job.finishedShifts.isEmpty)
        #expect(job.runningShift?.clockSession == before, "The shift and its running break carry on exactly as they were")
        #expect(try context.fetch(FetchDescriptor<Shift>()).count == 1)
        withExtendedLifetime(container) {}
    }

    @Test @MainActor func takingBackAClockOutDoesNotReopenAFinishedBreak() throws {
        let (container, job) = try makeStore()
        let context = container.mainContext
        try TimeClock.clockIn(job: job, at: start, timeZoneID: "Europe/London", context: context)
        try TimeClock.startBreak(job: job, at: start.addingTimeInterval(3600), context: context)
        try TimeClock.endBreak(job: job, at: start.addingTimeInterval(5400), context: context)
        let out = start.addingTimeInterval(9000)
        let shift = try TimeClock.clockOut(job: job, at: out, context: context)
        try TimeClock.undoClockOut(shift, endedAt: out, openBreak: nil, context: context)
        let session = try #require(job.runningShift?.clockSession)
        #expect(!session.isOnBreak)
        #expect(session.breaks.count == 1)
        withExtendedLifetime(container) {}
    }

    @Test @MainActor func aClockOutCannotBeTakenBackOnceClockedInAgainOrEdited() throws {
        let (container, job) = try makeStore()
        let context = container.mainContext
        try TimeClock.clockIn(job: job, at: start, timeZoneID: "Europe/London", context: context)
        let out = start.addingTimeInterval(3600)
        let shift = try TimeClock.clockOut(job: job, at: out, context: context)

        // The end time was edited since: leave it alone.
        #expect(throws: ClockError.notClockedIn) {
            try TimeClock.undoClockOut(shift, endedAt: out.addingTimeInterval(60), context: context)
        }
        // Clocked in again: two running shifts for one job must never happen.
        try TimeClock.clockIn(job: job, at: out.addingTimeInterval(600), timeZoneID: "Europe/London", context: context)
        #expect(throws: ClockError.alreadyClockedIn) {
            try TimeClock.undoClockOut(shift, endedAt: out, context: context)
        }
        #expect(job.finishedShifts.count == 1)
        withExtendedLifetime(container) {}
    }
}
#endif
