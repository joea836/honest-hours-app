import HoursStore
import SwiftData
import SwiftUI

/// First run shows the one-question welcome. After that, the three tabs.
struct RootView: View {
    @Query(sort: \Job.sortIndex) private var jobs: [Job]

    var body: some View {
        Group {
            if jobs.isEmpty {
                WelcomeScreen()
            } else {
                TabView {
                    ClockScreen()
                        .tabItem { Label("Clock", systemImage: "clock") }
                    ComingSoonScreen(
                        title: "Timesheet",
                        message: "Your week, pay period and every shift will be listed here. This screen is next to be built."
                    )
                    .tabItem { Label("Timesheet", systemImage: "list.bullet") }
                    ComingSoonScreen(
                        title: "Settings",
                        message: "Jobs, pay rules, reminders and backup will live here. This screen is being built after the Timesheet."
                    )
                    .tabItem { Label("Settings", systemImage: "slider.horizontal.3") }
                }
            }
        }
        .background(Theme.ground.ignoresSafeArea())
    }
}

/// Stands in for a tab that has not been built yet. Removed before release.
struct ComingSoonScreen: View {
    let title: String
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title.uppercased())
                .font(Theme.label(18))
                .tracking(2)
                .foregroundStyle(Theme.muted)
            Text(message)
                .font(Theme.body(17))
                .foregroundStyle(Theme.text)
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(24)
        .background(Theme.ground.ignoresSafeArea())
    }
}
