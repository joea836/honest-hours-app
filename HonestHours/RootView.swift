import HoursStore
import PayEngine
import ScreenModels
import SwiftData
import SwiftUI

/// First run shows the one-question welcome. After that, the three tabs.
struct RootView: View {
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \Job.sortIndex) private var jobs: [Job]
    @AppStorage("reminders") private var reminders = ""

    /// Every shift that is clocked in right now.
    private var running: [RunningShift] {
        jobs.compactMap { job in
            guard let session = job.runningShift?.clockSession else { return nil }
            return RunningShift(jobName: job.name, session: session)
        }
    }

    /// Changes whenever the waiting reminders might need to change: a setting, a clock-in or
    /// clock-out, a renamed job, or the app coming back to the front.
    private var reminderKey: String {
        let shifts = running.map { shift in
            "\(shift.session.shiftID.uuidString)@\(shift.session.start.timeIntervalSinceReferenceDate)@\(shift.jobName)"
        }
        return ([reminders, scenePhase == .active ? "front" : "back"] + shifts).joined(separator: "|")
    }

    var body: some View {
        Group {
            if jobs.isEmpty {
                WelcomeScreen()
            } else if AppLaunch.previewsWidget {
                WidgetGallery()
            } else {
                TabView {
                    ClockScreen()
                        .tabItem { Label("Clock", systemImage: "clock") }
                    TimesheetScreen()
                        .tabItem { Label("Timesheet", systemImage: "list.bullet") }
                    SettingsScreen()
                        .tabItem { Label("Settings", systemImage: "slider.horizontal.3") }
                }
            }
        }
        .background(Theme.ground.ignoresSafeArea())
        .task(id: reminderKey) {
            await ReminderScheduler.refresh(
                settings: ReminderSettings(stored: reminders),
                running: running,
                now: AppClock.now(),
                locale: locale
            )
        }
    }
}
