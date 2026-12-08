import Foundation
import PayEngine

/// A timesheet laid out for paper: what the PDF says, with nothing about how it is drawn.
/// It is made from the same table as the CSV file, so the two can never disagree.
public struct TimesheetPrintout: Hashable, Sendable {
    /// The paper the phone's region prints on.
    public enum Paper: String, Sendable {
        case a4
        case letter

        /// Width and height in points (72 to the inch).
        public var size: (width: Double, height: Double) {
            switch self {
            case .a4: return (595.2, 841.8)
            case .letter: return (612, 792)
            }
        }

        /// Letter where it is the everyday size, A4 everywhere else.
        public init(locale: Locale) {
            let letterRegions: Set<String> = ["US", "CA", "MX", "PH", "CL", "CO", "VE", "CR", "PA", "GT", "DO", "PR"]
            let region = locale.region?.identifier ?? ""
            self = letterRegions.contains(region) ? .letter : .a4
        }
    }

    public struct Column: Hashable, Sendable {
        public var title: String
        /// Numbers sit against the right edge so they line up.
        public var isNumber: Bool
        /// How much of the page width it takes, compared with the others.
        public var share: Double
    }

    public struct Row: Hashable, Sendable {
        /// One cell per column.
        public var cells: [String]
        /// The shift's note, printed small under the row. Empty for none.
        public var note: String
    }

    public var paper: Paper
    /// "Timesheet"
    public var title: String
    /// "Warehouse", or "Warehouse and Bar", or "3 jobs".
    public var jobLine: String
    /// "Mon 7 Dec 2026 to Sun 13 Dec 2026"
    public var datesLine: String
    /// "45:30"
    public var hoursText: String
    /// "£613.26". Nil when there is no single pay figure.
    public var payText: String?
    public var columns: [Column]
    public var rows: [Row]
    /// Subtotals per job when there is more than one, then the total. One cell per column.
    public var totals: [[String]]
    public var footnotes: [String]
    /// "Timesheet_Warehouse_2026-12-07_to_2026-12-13", with no ending.
    public var fileName: String

    public init(_ input: TimesheetExportInput) {
        self.init(TimesheetExport(input), input: input)
    }

    init(_ table: TimesheetExport, input: TimesheetExportInput) {
        let locale = input.locale
        paper = Paper(locale: locale)
        title = "Timesheet"
        fileName = table.fileName
        hoursText = table.hoursText
        payText = table.payText
        footnotes = table.footnotes

        let names = input.jobs.map(\.rules.name)
        switch names.count {
        case 1: jobLine = names[0]
        case 2: jobLine = names[0] + " and " + names[1]
        default: jobLine = "\(names.count) jobs"
        }
        let range = input.range
        datesLine = TimeText.weekday(range.from, locale: locale) + " " + TimeText.dayMonthYear(range.from, locale: locale)
            + " to "
            + TimeText.weekday(range.through, locale: locale) + " " + TimeText.dayMonthYear(range.through, locale: locale)

        // Which columns are worth their space on paper.
        let everything = table.rows + table.totals
        let showsJob = table.totals.count > 1
        let showsDouble = table.rows.contains { !$0[11].isEmpty }
        let showsPay = everything.contains { !$0[14].isEmpty }

        var made: [Column] = [Column(title: "Date", isNumber: false, share: 2.3)]
        if showsJob { made.append(Column(title: "Job", isNumber: false, share: 2.2)) }
        made.append(Column(title: "Start", isNumber: true, share: 1.3))
        made.append(Column(title: "End", isNumber: true, share: 1.9))
        made.append(Column(title: "Unpaid break", isNumber: true, share: 1.7))
        made.append(Column(title: "Paid hours", isNumber: true, share: 1.5))
        made.append(Column(title: "Overtime", isNumber: true, share: 1.4))
        if showsDouble { made.append(Column(title: "Double", isNumber: true, share: 1.3)) }
        if showsPay { made.append(Column(title: "Pay", isNumber: true, share: 1.8)) }
        columns = made

        func breakText(_ minutes: String) -> String {
            minutes == "0" || minutes.isEmpty ? "" : minutes + " min"
        }

        rows = zip(table.rows, table.rowDays).map { cells, day in
            var line = [TimeText.shortDate(day, locale: locale)]
            if showsJob { line.append(cells[2]) }
            line.append(cells[3])
            line.append(cells[5].isEmpty ? cells[4] : cells[4] + " +1 day")
            line.append(breakText(cells[6]))
            line.append(cells[7])
            line.append(cells[10])
            if showsDouble { line.append(cells[11]) }
            if showsPay { line.append(cells[14]) }
            return Row(cells: line, note: cells[15])
        }

        totals = table.totals.map { cells in
            let isSubtotal = cells[0] == "Subtotal"
            var line = [isSubtotal && !showsJob ? "Subtotal " + cells[2] : (isSubtotal ? "Subtotal" : "Total")]
            if showsJob { line.append(isSubtotal ? cells[2] : "") }
            line.append("")
            line.append("")
            line.append(breakText(cells[6]))
            line.append(cells[7])
            line.append(cells[10] == "0:00" ? "" : cells[10])
            if showsDouble { line.append(cells[11] == "0:00" ? "" : cells[11]) }
            if showsPay { line.append(cells[14]) }
            return line
        }
    }
}
