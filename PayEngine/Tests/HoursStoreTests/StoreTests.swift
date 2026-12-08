#if canImport(SwiftData)
import Foundation
import SwiftData
import Testing
import PayEngine
@testable import HoursStore

@Suite struct StoreTests {
    @Test @MainActor func savedShiftComesBackExactlyAsEngineInput() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Job.self, Shift.self, BreakSegment.self, configurations: config)
        let context = container.mainContext

        let job = Job()
        job.hourlyRate = Decimal(string: "12.71")!
        job.otMultiplier = Decimal(string: "1.3")!
        context.insert(job)

        let start = Date(timeIntervalSince1970: 1_796_630_400)
        let input = ShiftInput(
            jobID: job.id,
            start: start,
            end: start.addingTimeInterval(8 * 3600),
            timeZoneID: "Europe/London",
            unpaidBreakMinutes: 30,
            breaks: [BreakInput(start: start.addingTimeInterval(3600), end: start.addingTimeInterval(4500))],
            rateOverride: Decimal(string: "19.07")!,
            multiplierOverride: 2,
            note: "Bank holiday"
        )
        let shift = Shift()
        context.insert(shift)
        shift.apply(input, job: job, context: context)
        try context.save()

        let saved = try context.fetch(FetchDescriptor<Shift>())
        #expect(saved.count == 1)
        #expect(saved.first?.engineInput == input)
        #expect(job.rules.hourlyRate == Decimal(string: "12.71")!)
        #expect(job.rules.otMultiplier == Decimal(string: "1.3")!)
    }
}
#endif
