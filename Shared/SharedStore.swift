import Foundation
import HoursStore
import PayEngine
import ScreenModels
import SwiftData
import WidgetKit

/// The saved hours live in a folder the app and its widget share (an "App Group"),
/// so a clock-in from the Home Screen and one from inside the app land in the same place.
enum SharedStore {
    static let groupID = "group.uk.co.strawberryworks.honesthours"

    /// Settings both halves read: the chosen job and how hours are written.
    /// The app copies its own settings here whenever it changes or goes to the background.
    static let settings: UserDefaults = UserDefaults(suiteName: groupID) ?? .standard

    /// The container the app has open. Siri actions run inside the app use it, so the screen
    /// updates straight away. The widget has no app container and opens the saved file itself.
    nonisolated(unsafe) static var appContainer: ModelContainer?

    /// Where the saved hours file lives. Falls back to the app's own folder if the shared one
    /// is missing, which only happens in a build without the App Group set up.
    static var storeURL: URL {
        let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)
            ?? URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: "HonestHours.store")
    }

    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let configuration = inMemory
            ? ModelConfiguration(isStoredInMemoryOnly: true)
            : ModelConfiguration(url: storeURL)
        return try ModelContainer(for: Job.self, Shift.self, BreakSegment.self, configurations: configuration)
    }

    /// The container to read or change the hours with, in whichever half is running.
    static func container() throws -> ModelContainer {
        if let appContainer { return appContainer }
        return try makeContainer()
    }

    // MARK: Telling the other half something changed

    private static let changedKey = "storeChangedAt"

    /// Called after the widget or Siri changes the hours, so the app reloads them when it opens.
    static func markChanged() {
        settings.set(Date().timeIntervalSinceReferenceDate, forKey: changedKey)
        NotificationCenter.default.post(name: changedNotification, object: nil)
    }

    static var changeStamp: Double {
        settings.double(forKey: changedKey)
    }

    static let changedNotification = Notification.Name("HonestHoursStoreChanged")

    /// Asks the widgets, and the Control Centre switch, to redraw with the latest hours.
    static func refreshWidgets() {
        WidgetCenter.shared.reloadAllTimelines()
        if #available(iOS 18.0, *) {
            ControlCenter.shared.reloadAllControls()
        }
    }

    // MARK: Which job

    /// The job the clock is on: one that is clocked in, then the one picked on the Clock
    /// screen, then the first job that is not archived.
    static func currentJob(in jobs: [Job]) -> Job? {
        let open = jobs.filter { !$0.isArchived }.sorted { $0.sortIndex < $1.sortIndex }
        let chosen = settings.string(forKey: "selectedJobID") ?? ""
        let running = open.filter { $0.runningShift != nil }
        return running.first { $0.id.uuidString == chosen }
            ?? running.first
            ?? open.first { $0.id.uuidString == chosen }
            ?? open.first
    }

    static var hoursStyle: HoursStyle {
        HoursStyle(rawValue: settings.string(forKey: "hoursStyle") ?? "") ?? .clock
    }

    static func clockModel(for job: Job, now: Date, locale: Locale = .current) -> ClockScreenModel {
        ClockScreenModel(ClockScreenInput(
            job: job.record,
            session: job.runningShift?.clockSession,
            shifts: job.finishedShifts,
            now: now,
            timeZone: .current,
            locale: locale,
            hoursStyle: hoursStyle
        ))
    }

    /// What the widget shows right now, or nil before any job has been set up.
    static func widgetModel(jobs: [Job], now: Date, locale: Locale = .current) -> ClockWidgetModel? {
        guard let job = currentJob(in: jobs) else { return nil }
        return ClockWidgetModel(
            clock: clockModel(for: job, now: now, locale: locale),
            jobID: job.id,
            session: job.runningShift?.clockSession
        )
    }

    @MainActor static func fetchJobs(_ context: ModelContext) -> [Job] {
        (try? context.fetch(FetchDescriptor<Job>(sortBy: [SortDescriptor(\.sortIndex)]))) ?? []
    }
}
