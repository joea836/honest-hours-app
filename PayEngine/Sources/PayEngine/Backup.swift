import Foundation

/// Everything about a job that gets saved, including the bits the pay maths doesn't use.
public struct JobRecord: Hashable, Codable, Sendable {
    public var rules: JobRules
    public var colourHex: String
    public var sortIndex: Int
    public var isArchived: Bool
    public var defaultBreakMinutes: Int
    /// Usual start and end, as minutes of the day (480 = 08:00). Nil when not set.
    public var defaultStartMinute: Int?
    public var defaultEndMinute: Int?
    public var payPeriodKind: PayPeriodKind
    public var payPeriodAnchor: LocalDate

    public init(
        rules: JobRules,
        colourHex: String = "#2E9E5B",
        sortIndex: Int = 0,
        isArchived: Bool = false,
        defaultBreakMinutes: Int = 0,
        defaultStartMinute: Int? = nil,
        defaultEndMinute: Int? = nil,
        payPeriodKind: PayPeriodKind = .weekly,
        payPeriodAnchor: LocalDate = LocalDate(year: 2026, month: 1, day: 5)
    ) {
        self.rules = rules
        self.colourHex = colourHex
        self.sortIndex = sortIndex
        self.isArchived = isArchived
        self.defaultBreakMinutes = defaultBreakMinutes
        self.defaultStartMinute = defaultStartMinute
        self.defaultEndMinute = defaultEndMinute
        self.payPeriodKind = payPeriodKind
        self.payPeriodAnchor = payPeriodAnchor
    }
}

public enum BackupError: Error, Equatable, Sendable {
    /// The file was made by a newer (or unknown) version of the app.
    case unsupportedSchema(Int)
    /// The file isn't one of our backups.
    case unreadable
}

/// The single backup file: every job, shift, running clock and setting.
public struct BackupFile: Hashable, Codable, Sendable {
    public static let currentSchema = 1

    public var schema: Int
    public var exportedAt: Date
    public var jobs: [JobRecord]
    public var shifts: [ShiftInput]
    public var clock: ClockBoard
    public var settings: [String: String]

    public init(
        exportedAt: Date,
        jobs: [JobRecord],
        shifts: [ShiftInput],
        clock: ClockBoard = ClockBoard(),
        settings: [String: String] = [:]
    ) {
        self.schema = Self.currentSchema
        self.exportedAt = exportedAt
        self.jobs = jobs
        self.shifts = shifts
        self.clock = clock
        self.settings = settings
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    /// Reads a backup. Refuses files from versions it doesn't understand instead of crashing.
    public static func decode(_ data: Data) throws -> BackupFile {
        struct Header: Decodable { var schema: Int }
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: data) else { throw BackupError.unreadable }
        guard header.schema == currentSchema else { throw BackupError.unsupportedSchema(header.schema) }
        do {
            return try decoder.decode(BackupFile.self, from: data)
        } catch {
            throw BackupError.unreadable
        }
    }
}
