import Foundation
import PayEngine

/// Everything needed to export a timesheet: the jobs picked, their shifts and the dates.
public struct TimesheetExportInput: Sendable {
    /// The jobs to include, in the order they are shown in the app. Archived jobs are fine.
    public var jobs: [JobRecord]
    /// Every saved shift for those jobs (not just the ones in the range: weekly overtime needs the whole week).
    public var shifts: [ShiftInput]
    /// Shifts that are clocked in right now. They are counted up to `now`, exactly as on the Timesheet.
    public var sessions: [ClockSession]
    public var range: DateRange
    public var now: Date
    public var locale: Locale

    public init(
        jobs: [JobRecord],
        shifts: [ShiftInput],
        sessions: [ClockSession] = [],
        range: DateRange,
        now: Date,
        locale: Locale
    ) {
        self.jobs = jobs
        self.shifts = shifts
        self.sessions = sessions
        self.range = range
        self.now = now
        self.locale = locale
    }
}

/// A timesheet as a table: one row per shift, then the totals. The CSV file is made from this,
/// and the PDF will be too, so the two can never disagree.
public struct TimesheetExport: Hashable, Sendable {
    public static let columns = [
        "Date", "Day", "Job", "Start", "End", "Ends next day", "Unpaid break (min)",
        "Paid hours (h:mm)", "Paid hours (decimal)", "Regular (h:mm)", "Overtime (h:mm)", "Double (h:mm)",
        "Rate", "Multiplier", "Pay", "Note",
    ]

    /// The pay disclaimer that goes at the foot of every export.
    public static let disclaimer = "Estimates of gross pay before tax. Overtime rules depend on your contract and local law."

    /// "Timesheet_Warehouse_2026-12-07_to_2026-12-13", with no ending.
    public var fileName: String
    /// One row per shift, oldest first. Each row has one cell per column.
    public var rows: [[String]]
    /// The day each row belongs to, in the same order as `rows`.
    public var rowDays: [LocalDate]
    /// One row per job when more than one job has shifts, then the final TOTAL row.
    public var totals: [[String]]
    /// Plain sentences for the foot of the page.
    public var footnotes: [String]
    /// All paid hours, as on the Timesheet screen: "45:30".
    public var hoursText: String
    /// All pay, as on the Timesheet screen: "£613.26". Nil when no job has a rate, or the jobs are in different currencies.
    public var payText: String?
    public var isEmpty: Bool

    public init(_ input: TimesheetExportInput) {
        let locale = input.locale
        let range = input.range
        let rules = input.jobs.map(\.rules)
        let names = Dictionary(rules.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let jobIDs = Set(rules.map(\.id))

        let running = input.sessions
            .filter { jobIDs.contains($0.jobID) }
            .compactMap { try? $0.clockOut(at: input.now) }
        let runningIDs = Set(running.map(\.id))
        let saved = input.shifts.filter { jobIDs.contains($0.jobID) && !runningIDs.contains($0.id) }
        let all = saved + running
        let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let result = PayEngine.calculate(jobs: rules, shifts: all, range: range, live: runningIDs)

        func hm(_ seconds: Int) -> String {
            HoursStyle.clock.text(seconds, locale: locale)
        }
        func decimal(_ seconds: Int) -> String {
            HoursStyle.decimal.text(seconds, locale: locale)
        }
        func extra(_ seconds: Int) -> String {
            seconds == 0 ? "" : hm(seconds)
        }

        // One row per shift, oldest first across every job.
        struct Line {
            var start: Date
            var id: String
            var day: LocalDate
            var cells: [String]
        }
        var lines: [Line] = []
        var includesRunning = false
        for job in result.jobs {
            func money(_ amount: Decimal) -> String {
                MoneyText.string(amount, currencyCode: job.currencyCode, locale: locale)
            }
            for shift in job.shifts {
                let source = byID[shift.shiftID]
                let zone = source.flatMap { TimeZone(identifier: $0.timeZoneID) } ?? TimeZone(identifier: "UTC")!
                let isRunning = runningIDs.contains(shift.shiftID)
                if isRunning { includesRunning = true }
                lines.append(Line(
                    start: shift.start,
                    id: shift.shiftID.uuidString,
                    day: shift.workday,
                    cells: [
                        shift.workday.description,
                        TimeText.weekday(shift.workday, locale: locale),
                        names[job.jobID] ?? "",
                        TimeText.time(shift.start, in: zone, locale: locale),
                        isRunning ? "now" : TimeText.time(shift.end, in: zone, locale: locale),
                        shift.endsNextDay ? "Yes" : "",
                        String(shift.unpaidBreakSeconds / 60),
                        hm(shift.paidSeconds),
                        decimal(shift.paidSeconds),
                        hm(shift.regularSeconds),
                        extra(shift.overtimeSeconds),
                        extra(shift.doubleSeconds),
                        job.showsPay ? money(shift.rate) : "",
                        job.showsPay ? shift.baseMultiplier.formatted(.number.locale(locale)) : "",
                        job.showsPay ? money(shift.pay) : "",
                        source?.note ?? "",
                    ]
                ))
            }
        }
        lines.sort { ($0.start, $0.id) < ($1.start, $1.id) }
        rows = lines.map(\.cells)
        rowDays = lines.map(\.day)
        isEmpty = rows.isEmpty

        // Totals. Each job's pay is the sum of its rounded pay lines, exactly as on the Timesheet.
        func totalRow(
            label: String, job: String, breakSeconds: Int, paid: Int, regular: Int, overtime: Int, double: Int, pay: String
        ) -> [String] {
            [
                label, "", job, "", "", "", String(breakSeconds / 60),
                hm(paid), decimal(paid), hm(regular), hm(overtime), hm(double),
                "", "", pay, "",
            ]
        }

        let paying = result.jobs.filter(\.showsPay)
        var currencies = Set(paying.map(\.currencyCode))
        if result.jobs.isEmpty {
            // Nothing worked in these dates. A job with a rate still reads "£0.00", as on the Timesheet.
            currencies = Set(rules.filter { $0.hourlyRate > 0 }.map(\.currencyCode))
        }
        var grandPay: String?
        if let code = currencies.first, currencies.count == 1 {
            grandPay = MoneyText.string(paying.reduce(Decimal(0)) { $0 + $1.totalPay }, currencyCode: code, locale: locale)
        }

        var made: [[String]] = []
        if result.jobs.count > 1 {
            for job in result.jobs {
                made.append(totalRow(
                    label: "Subtotal",
                    job: names[job.jobID] ?? "",
                    breakSeconds: job.unpaidBreakSeconds,
                    paid: job.paidSeconds,
                    regular: job.regularSeconds,
                    overtime: job.overtimeSeconds,
                    double: job.doubleSeconds,
                    pay: job.showsPay ? MoneyText.string(job.totalPay, currencyCode: job.currencyCode, locale: locale) : ""
                ))
            }
        }
        let totalJob: String
        if rules.count == 1 {
            totalJob = rules[0].name
        } else if result.jobs.count == 1 {
            totalJob = names[result.jobs[0].jobID] ?? ""
        } else {
            totalJob = "All jobs"
        }
        made.append(totalRow(
            label: "TOTAL",
            job: totalJob,
            breakSeconds: result.unpaidBreakSeconds,
            paid: result.paidSeconds,
            regular: result.regularSeconds,
            overtime: result.overtimeSeconds,
            double: result.doubleSeconds,
            pay: grandPay ?? ""
        ))
        totals = made
        hoursText = hm(result.paidSeconds)
        payText = grandPay

        var notes: [String] = []
        if paying.contains(where: \.shiftAmountsAreApproximate) {
            notes.append("Each shift is rounded on its own. The total is the exact figure.")
        }
        if currencies.count > 1 {
            notes.append("These jobs are paid in different currencies, so their pay is not added together.")
        }
        if includesRunning {
            notes.append("Includes a shift that was still running when this was made.")
        }
        notes.append(Self.disclaimer)
        footnotes = notes

        fileName = Self.fileName(jobs: input.jobs, range: range)
    }

    /// "Timesheet_Warehouse_2026-12-07_to_2026-12-13", or "Timesheet_2-jobs_…" for more than one job.
    public static func fileName(jobs: [JobRecord], range: DateRange) -> String {
        let subject = jobs.count == 1 ? fileSafe(jobs[0].rules.name) : "\(jobs.count)-jobs"
        return "Timesheet_\(subject)_\(range.from.description)_to_\(range.through.description)"
    }
}

// MARK: - CSV

extension TimesheetExport {
    /// The spreadsheet file as text: a heading row, the shifts, the totals, then the footnotes.
    public var csv: String {
        var records: [[String]] = [Self.columns]
        records.append(contentsOf: rows)
        records.append(contentsOf: totals)
        records.append([])
        records.append(contentsOf: footnotes.map { [$0] })
        return records.map { $0.map(Self.csvCell).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    /// The file's bytes. It starts with the mark that tells Excel the text is UTF-8, so £ shows correctly.
    public var csvData: Data {
        Data([0xEF, 0xBB, 0xBF]) + Data(csv.utf8)
    }

    /// One cell, made safe for a spreadsheet.
    static func csvCell(_ text: String) -> String {
        var cell = text
        // A note that starts like a formula ("=", "+", "-", "@") must never run as one when the
        // file is opened. A leading apostrophe makes spreadsheets treat it as plain text.
        if let first = cell.unicodeScalars.first, "=+-@\t\r".unicodeScalars.contains(first) {
            cell = "'" + cell
        }
        let needsQuotes = cell.contains { $0 == "," || $0 == "\"" || $0.isNewline }
            || cell.hasPrefix(" ") || cell.hasSuffix(" ")
        guard needsQuotes else { return cell }
        return "\"" + cell.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// A job name with only what is safe in a file name: "Bar & Grill / nights" → "Bar-Grill-nights".
    static func fileSafe(_ name: String) -> String {
        var words: [String] = []
        var word = ""
        for character in name {
            if character.isLetter || character.isNumber {
                word.append(character)
            } else if !word.isEmpty {
                words.append(word)
                word = ""
            }
        }
        if !word.isEmpty { words.append(word) }
        let joined = String(words.joined(separator: "-").prefix(40))
        return joined.isEmpty ? "Job" : joined
    }
}
