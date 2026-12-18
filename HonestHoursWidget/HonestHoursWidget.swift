import HoursStore
import ScreenModels
import SwiftData
import SwiftUI
import WidgetKit

@main
struct HonestHoursWidgets: WidgetBundle {
    var body: some Widget {
        ClockWidget()
        ClockButtonWidget()
        ShiftLiveActivityWidget()
        if #available(iOSApplicationExtension 18.0, *) {
            ShiftControl()
        }
    }
}

/// One widget in four sizes: small and wide on the Home Screen, round and wide on the Lock Screen.
struct ClockWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ClockWidget", provider: ClockTimeline()) { entry in
            ClockWidgetView(entry: entry)
        }
        .configurationDisplayName("Clock in and out")
        .description("Your shift timer and this week's hours, with buttons to clock in, take a break and clock out.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular])
    }
}

/// A round Lock Screen button: press once to clock in, again to clock out.
struct ClockButtonWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ClockButtonWidget", provider: ClockTimeline()) { entry in
            CircularButtonFace(model: entry.model)
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Clock in button")
        .description("One press clocks in. The next press clocks out.")
        .supportedFamilies([.accessoryCircular])
    }
}

struct ClockEntry: TimelineEntry {
    let date: Date
    let model: ClockWidgetModel?
}

struct ClockWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ClockEntry

    var body: some View {
        switch family {
        case .accessoryRectangular:
            RectangularClockFace(model: entry.model)
                .containerBackground(.clear, for: .widget)
        case .accessoryCircular:
            CircularClockFace(model: entry.model)
                .containerBackground(.clear, for: .widget)
        case .systemMedium:
            MediumClockFace(model: entry.model)
                .containerBackground(Face.ground, for: .widget)
        default:
            SmallClockFace(model: entry.model)
                .containerBackground(Face.ground, for: .widget)
        }
    }
}

struct ClockTimeline: TimelineProvider {
    func placeholder(in context: Context) -> ClockEntry {
        ClockEntry(date: Date(), model: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (ClockEntry) -> Void) {
        Task { @MainActor in
            let jobs = Self.savedJobs()
            completion(ClockEntry(date: Date(), model: SharedStore.widgetModel(jobs: jobs.list, now: Date())))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ClockEntry>) -> Void) {
        Task { @MainActor in
            let now = Date()
            let jobs = Self.savedJobs()
            let first = SharedStore.widgetModel(jobs: jobs.list, now: now)
            var entries = [ClockEntry(date: now, model: first)]
            // The timer ticks by itself. The week's hours only move while on shift, so
            // a fresh entry every 15 minutes keeps them close without waking the phone often.
            if first?.isClockedIn == true {
                for step in 1...8 {
                    let later = now.addingTimeInterval(Double(step) * 15 * 60)
                    entries.append(ClockEntry(date: later, model: SharedStore.widgetModel(jobs: jobs.list, now: later)))
                }
            }
            let policy: TimelineReloadPolicy = first?.isClockedIn == true ? .atEnd : .after(now.addingTimeInterval(3600))
            completion(Timeline(entries: entries, policy: policy))
        }
    }

    /// Reads the saved hours afresh each time, so a change made in the app always shows.
    /// The container is kept alongside the jobs, because the jobs can't be read once it is gone.
    @MainActor
    private static func savedJobs() -> (container: ModelContainer?, list: [Job]) {
        guard let container = try? SharedStore.makeContainer() else { return (nil, []) }
        return (container, SharedStore.fetchJobs(container.mainContext))
    }
}
