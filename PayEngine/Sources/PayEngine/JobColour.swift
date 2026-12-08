import Foundation

/// The colours a job's dot can be. All of them are bright enough to read on the app's dark ground.
/// A colour is only ever a helper: the job's name is always shown beside it.
public enum JobColour: String, CaseIterable, Sendable {
    case yellow = "#E8FF3A"
    case orange = "#FF9F43"
    case coral = "#FF6B6B"
    case pink = "#FF7EB6"
    case purple = "#B18CFF"
    case blue = "#5CB8FF"
    case teal = "#3DDBC5"
    case green = "#7BE36B"

    public var hex: String { rawValue }

    /// "Yellow"
    public var name: String {
        let word = String(describing: self)
        return word.prefix(1).uppercased() + word.dropFirst()
    }

    /// The palette colour saved for a job. Anything else (an older build, a hand-edited backup) shows as yellow.
    public init(hex: String) {
        self = JobColour.allCases.first { $0.rawValue.caseInsensitiveCompare(hex) == .orderedSame } ?? .yellow
    }

    /// The first colour no other job is using, so a new job is easy to tell apart. Yellow when all are taken.
    public static func firstUnused(by taken: [String]) -> JobColour {
        let used = Set(taken.map { JobColour(hex: $0) })
        return allCases.first { !used.contains($0) } ?? .yellow
    }

    /// Red, green and blue, each from 0 to 1.
    public var parts: (red: Double, green: Double, blue: Double) {
        let digits = rawValue.dropFirst()
        let value = Int(digits, radix: 16) ?? 0
        return (Double((value >> 16) & 0xFF) / 255, Double((value >> 8) & 0xFF) / 255, Double(value & 0xFF) / 255)
    }
}
