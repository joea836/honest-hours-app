import Foundation

/// The current time. Test builds can pin it to a chosen moment so screenshots always match.
enum AppClock {
    private static let launch = Date()

    private static let pinned: Date? = {
        #if DEBUG
        guard let text = UserDefaults.standard.string(forKey: "demoNow") else { return nil }
        return ISO8601DateFormatter().date(from: text)
        #else
        return nil
        #endif
    }()

    static func now(_ real: Date = Date()) -> Date {
        guard let pinned else { return real }
        return pinned.addingTimeInterval(real.timeIntervalSince(launch))
    }
}

/// Switches read once at launch. All of them are off in the App Store build.
enum AppLaunch {
    /// UI tests start from an empty store that is thrown away afterwards.
    static var usesTemporaryStore: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "uiTesting")
        #else
        return false
        #endif
    }

    /// Tests only: the Timesheet opens showing its PDF, so the printout can be checked by eye.
    static var previewsPDF: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "previewPDF")
        #else
        return false
        #endif
    }

    /// Tests only: the app opens on a page showing the widgets, so they can be photographed and tapped.
    static var previewsWidget: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "previewWidget")
        #else
        return false
        #endif
    }

    /// Tests only: which page of widgets to show. "live" is the Lock Screen's live shift, the
    /// Dynamic Island and the Control Centre switch; anything else is the Home and Lock Screen widgets.
    static var widgetPage: String {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "widgetPage") ?? "home"
        #else
        return "home"
        #endif
    }

    /// "onShift", "onBreak" or "offShift": fills the app with the example week from the designs.
    static var demoSeed: String? {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "demoSeed")
        #else
        return nil
        #endif
    }
}
