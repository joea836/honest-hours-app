import AppIntents

/// The phrases Siri knows without any setting up, and the actions listed in the Shortcuts app.
struct HonestHoursShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ClockInIntent(),
            phrases: [
                "Clock in with \(.applicationName)",
                "Start my shift in \(.applicationName)",
            ],
            shortTitle: "Clock in",
            systemImageName: "clock"
        )
        AppShortcut(
            intent: ClockOutIntent(),
            phrases: [
                "Clock out with \(.applicationName)",
                "End my shift in \(.applicationName)",
            ],
            shortTitle: "Clock out",
            systemImageName: "clock.badge.checkmark"
        )
        AppShortcut(
            intent: HoursThisWeekIntent(),
            phrases: [
                "How many hours this week in \(.applicationName)",
                "My hours this week in \(.applicationName)",
            ],
            shortTitle: "Hours this week",
            systemImageName: "list.bullet"
        )
    }
}
