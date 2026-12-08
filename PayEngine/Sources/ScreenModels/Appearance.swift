import Foundation

/// Whether the app shows its night look, its daylight look, or follows the phone.
public enum AppAppearance: String, Sendable, CaseIterable {
    case dark
    case light
    case system

    /// What was saved, or the night look when nothing (or something unknown) was.
    public init(stored: String) {
        self = AppAppearance(rawValue: stored) ?? .dark
    }

    /// The name shown in Settings.
    public var title: String {
        switch self {
        case .dark: "Dark"
        case .light: "Light"
        case .system: "Match phone"
        }
    }
}
