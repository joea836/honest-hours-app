import HoursStore
import SwiftData
import SwiftUI
import UIKit

@main
struct HonestHoursApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var container: ModelContainer
    /// When the widget or Siri last changed the hours, as far as this screen knows.
    @State private var seenChange = SharedStore.changeStamp

    init() {
        let container: ModelContainer
        do {
            container = try SharedStore.makeContainer(inMemory: AppLaunch.usesTemporaryStore)
        } catch {
            fatalError("Could not open the saved hours: \(error)")
        }
        _container = State(initialValue: container)
        SharedStore.appContainer = container
        #if DEBUG
        if AppLaunch.usesTemporaryStore {
            // Each test starts from the same place, whatever the last one left behind.
            UserDefaults.standard.removeObject(forKey: "timesheetMode")
            UserDefaults.standard.removeObject(forKey: "selectedJobID")
            UserDefaults.standard.removeObject(forKey: "hoursStyle")
            UserDefaults.standard.removeObject(forKey: "reminders")
            UserDefaults.standard.removeObject(forKey: "appearance")
            UserDefaults.standard.removeObject(forKey: "timesheetJob")
            SharedStore.settings.removeObject(forKey: "selectedJobID")
            SharedStore.settings.removeObject(forKey: "hoursStyle")
        }
        if let seed = AppLaunch.demoSeed {
            DemoData.seed(seed, now: AppClock.now(), into: container.mainContext)
        }
        #endif
        Self.styleTabBar()
        Self.shareSettings()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .appAppearance()
                .onReceive(NotificationCenter.default.publisher(for: SharedStore.changedNotification)) { _ in
                    // Siri changed the hours inside the app, through the app's own container.
                    seenChange = SharedStore.changeStamp
                }
        }
        .modelContainer(container)
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                reloadIfChangedElsewhere()
                // Puts the Lock Screen's live shift right if it went out of step, for example
                // after a shift was edited or deleted on the Timesheet.
                Task { await ShiftLiveActivity.sync() }
            case .background:
                Self.shareSettings()
                SharedStore.refreshWidgets()
            default:
                break
            }
        }
    }

    /// The widget saves to the same file but the app can't see that by itself, so it opens the
    /// file afresh whenever it comes back to the front after a change made outside it.
    private func reloadIfChangedElsewhere() {
        let stamp = SharedStore.changeStamp
        guard stamp != seenChange, !AppLaunch.usesTemporaryStore else { return }
        seenChange = stamp
        if let fresh = try? SharedStore.makeContainer() {
            container = fresh
            SharedStore.appContainer = fresh
        }
    }

    /// Copies the settings the widget needs into the folder it can read.
    static func shareSettings() {
        for key in ["selectedJobID", "hoursStyle"] {
            if let value = UserDefaults.standard.string(forKey: key) {
                SharedStore.settings.set(value, forKey: key)
            } else {
                SharedStore.settings.removeObject(forKey: key)
            }
        }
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
