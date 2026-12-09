import HoursStore
import SwiftData
import SwiftUI
import UIKit

@main
struct HonestHoursApp: App {
    private let container: ModelContainer

    init() {
        do {
            let configuration = ModelConfiguration(isStoredInMemoryOnly: AppLaunch.usesTemporaryStore)
            container = try ModelContainer(
                for: Job.self, Shift.self, BreakSegment.self,
                configurations: configuration
            )
        } catch {
            fatalError("Could not open the saved hours: \(error)")
        }
        #if DEBUG
        if AppLaunch.usesTemporaryStore {
            // Each test starts from the same place, whatever the last one left behind.
            UserDefaults.standard.removeObject(forKey: "timesheetMode")
            UserDefaults.standard.removeObject(forKey: "selectedJobID")
            UserDefaults.standard.removeObject(forKey: "hoursStyle")
            UserDefaults.standard.removeObject(forKey: "reminders")
            UserDefaults.standard.removeObject(forKey: "appearance")
            UserDefaults.standard.removeObject(forKey: "timesheetJob")
        }
        if let seed = AppLaunch.demoSeed {
            DemoData.seed(seed, now: AppClock.now(), into: container.mainContext)
        }
        #endif
        Self.styleTabBar()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .appAppearance()
        }
        .modelContainer(container)
    }

    private static func styleTabBar() {
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = Theme.groundUI
        appearance.shadowColor = Theme.lineUI
        let layouts = [
            appearance.stackedLayoutAppearance,
            appearance.inlineLayoutAppearance,
            appearance.compactInlineLayoutAppearance,
        ]
        for layout in layouts {
            layout.normal.iconColor = Theme.mutedUI
            layout.normal.titleTextAttributes = [.foregroundColor: Theme.mutedUI]
            layout.selected.iconColor = Theme.accentInkUI
            layout.selected.titleTextAttributes = [.foregroundColor: Theme.accentInkUI]
        }
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }
}
