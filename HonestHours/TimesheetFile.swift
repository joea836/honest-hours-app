import CoreTransferable
import Foundation
import ScreenModels
import UniformTypeIdentifiers

/// A timesheet ready to be shared as a spreadsheet file (CSV). The file is only written when it
/// is actually shared, into the app's temporary folder, and goes wherever the user sends it.
struct TimesheetFile: Transferable {
    let input: TimesheetExportInput

    /// "Timesheet_Warehouse_2026-12-07_to_2026-12-13.csv"
    var name: String {
        TimesheetExport.fileName(jobs: input.jobs, range: input.range) + ".csv"
    }

    /// "Timesheet_Warehouse_2026-12-07_to_2026-12-13.pdf"
    var pdfName: String {
        TimesheetExport.fileName(jobs: input.jobs, range: input.range) + ".pdf"
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { file in
            let folder = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let place = folder.appendingPathComponent(file.name)
            try TimesheetExport(file.input).csvData.write(to: place, options: .atomic)
            return SentTransferredFile(place)
        }
    }
}

/// The same timesheet as a PDF, laid out for paper. Also only written when it is shared.
struct TimesheetPDFFile: Transferable {
    let input: TimesheetExportInput

    /// "Timesheet_Warehouse_2026-12-07_to_2026-12-13.pdf"
    var name: String {
        TimesheetExport.fileName(jobs: input.jobs, range: input.range) + ".pdf"
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .pdf) { file in
            let folder = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let place = folder.appendingPathComponent(file.name)
            let data = await MainActor.run { TimesheetPDF.data(TimesheetPrintout(file.input)) }
            try data.write(to: place, options: .atomic)
            return SentTransferredFile(place)
        }
    }
}
