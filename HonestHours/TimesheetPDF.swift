import PDFKit
import ScreenModels
import SwiftUI
import UIKit

/// Draws a timesheet on paper: black on white, made to be printed or sent to a manager.
/// What it says comes from `TimesheetPrintout`; this file only decides where the ink goes.
enum TimesheetPDF {
    private static let margin: CGFloat = 40
    private static let ink = UIColor.black
    private static let soft = UIColor(white: 0.38, alpha: 1)
    private static let rule = UIColor(white: 0.82, alpha: 1)
    private static let band = UIColor(white: 0.95, alpha: 1)

    static func data(_ page: TimesheetPrintout) -> Data {
        let size = CGSize(width: page.paper.size.width, height: page.paper.size.height)
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: page.title + " " + page.jobLine,
            kCGPDFContextCreator as String: "Honest Hours",
        ]
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: size), format: format)
        return renderer.pdfData { context in
            var pen = Pen(context: context, size: size, page: page)
            pen.draw()
        }
    }

    private static func font(_ name: String, _ size: CGFloat, fallback: UIFont.Weight) -> UIFont {
        _ = Theme.hasBarlow
        return UIFont(name: name, size: size) ?? .monospacedDigitSystemFont(ofSize: size, weight: fallback)
    }

    private static func text(_ string: String, _ font: UIFont, _ colour: UIColor, align: NSTextAlignment = .left) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = align
        paragraph.lineBreakMode = .byWordWrapping
        return NSAttributedString(string: string, attributes: [
            .font: font, .foregroundColor: colour, .paragraphStyle: paragraph,
        ])
    }

    /// Moves down the page, starting a new one when it runs out of room.
    private struct Pen {
        let context: UIGraphicsPDFRendererContext
        let size: CGSize
        let page: TimesheetPrintout
        var y: CGFloat = 0
        var pageNumber = 0

        private let titleFont = TimesheetPDF.font("BarlowCondensed-Bold", 30, fallback: .bold)
        private let bigFont = TimesheetPDF.font("BarlowCondensed-Bold", 26, fallback: .bold)
        private let headFont = TimesheetPDF.font("Barlow-SemiBold", 9, fallback: .semibold)
        private let cellFont = TimesheetPDF.font("Barlow-Regular", 10.5, fallback: .regular)
        private let strongFont = TimesheetPDF.font("Barlow-SemiBold", 10.5, fallback: .semibold)
        private let smallFont = TimesheetPDF.font("Barlow-Regular", 9, fallback: .regular)
        private let subFont = TimesheetPDF.font("Barlow-Medium", 12, fallback: .medium)

        private var width: CGFloat { size.width - TimesheetPDF.margin * 2 }
        private var bottom: CGFloat { size.height - TimesheetPDF.margin - 18 }

        init(context: UIGraphicsPDFRendererContext, size: CGSize, page: TimesheetPrintout) {
            self.context = context
            self.size = size
            self.page = page
        }

        /// Where each column starts and how wide it is.
        private var frames: [CGRect] {
            let total = page.columns.reduce(0) { $0 + $1.share }
            var x = TimesheetPDF.margin
            return page.columns.map { column in
                let w = width * CGFloat(column.share / total)
                defer { x += w }
                return CGRect(x: x, y: 0, width: w, height: 0)
            }
        }

        mutating func draw() {
            newPage()
            heading()
            tableHead()
            for row in page.rows {
                line(row.cells, font: cellFont, note: row.note)
            }
            y += 2
            for (index, cells) in page.totals.enumerated() {
                let isLast = index == page.totals.count - 1
                line(cells, font: strongFont, note: "", filled: isLast)
            }
            y += 14
            for note in page.footnotes {
                paragraph(note)
            }
        }

        private mutating func newPage() {
            context.beginPage()
            pageNumber += 1
            y = TimesheetPDF.margin
            let foot = TimesheetPDF.text("Made with Honest Hours · page \(pageNumber)", smallFont, TimesheetPDF.soft, align: .right)
            foot.draw(in: CGRect(x: TimesheetPDF.margin, y: size.height - TimesheetPDF.margin - 6, width: width, height: 14))
        }

        private mutating func heading() {
            TimesheetPDF.text(page.title.uppercased(), titleFont, TimesheetPDF.ink)
                .draw(in: CGRect(x: TimesheetPDF.margin, y: y, width: width * 0.6, height: 36))
            // The two figures that matter, top right.
            let figures = page.payText.map { page.hoursText + "   " + $0 } ?? page.hoursText
            TimesheetPDF.text(figures, bigFont, TimesheetPDF.ink, align: .right)
                .draw(in: CGRect(x: TimesheetPDF.margin, y: y + 2, width: width, height: 32))
            y += 38
            TimesheetPDF.text(page.jobLine, subFont, TimesheetPDF.ink)
                .draw(in: CGRect(x: TimesheetPDF.margin, y: y, width: width * 0.6, height: 16))
            let caption = page.payText == nil ? "Paid hours" : "Paid hours and pay before tax"
            TimesheetPDF.text(caption, smallFont, TimesheetPDF.soft, align: .right)
                .draw(in: CGRect(x: TimesheetPDF.margin, y: y, width: width, height: 14))
            y += 17
            TimesheetPDF.text(page.datesLine, cellFont, TimesheetPDF.soft)
                .draw(in: CGRect(x: TimesheetPDF.margin, y: y, width: width, height: 14))
            y += 28
        }

        private mutating func tableHead() {
            for (column, frame) in zip(page.columns, frames) {
                TimesheetPDF.text(column.title.uppercased(), headFont, TimesheetPDF.soft, align: column.isNumber ? .right : .left)
                    .draw(in: CGRect(x: frame.minX, y: y, width: frame.width - 4, height: 12))
            }
            y += 15
            stroke(at: y, colour: TimesheetPDF.ink, thickness: 1)
            y += 1
        }

        private mutating func line(_ cells: [String], font: UIFont, note: String, filled: Bool = false) {
            let noteText = note.isEmpty ? nil : TimesheetPDF.text(note, smallFont, TimesheetPDF.soft)
            let noteHeight = noteText.map {
                ceil($0.boundingRect(with: CGSize(width: width - 8, height: 200), options: [.usesLineFragmentOrigin], context: nil).height) + 2
            } ?? 0
            let height: CGFloat = 21 + noteHeight
            if y + height > bottom {
                newPage()
                tableHead()
            }
            if filled {
                TimesheetPDF.band.setFill()
                UIRectFill(CGRect(x: TimesheetPDF.margin, y: y, width: width, height: height))
            }
            for (index, frame) in frames.enumerated() where index < cells.count {
                let isNumber = page.columns[index].isNumber
                TimesheetPDF.text(cells[index], font, TimesheetPDF.ink, align: isNumber ? .right : .left)
                    .draw(in: CGRect(x: frame.minX + (isNumber ? 0 : 4), y: y + 4, width: frame.width - 4, height: 15))
            }
            if let noteText {
                noteText.draw(with: CGRect(x: TimesheetPDF.margin + 4, y: y + 19, width: width - 8, height: noteHeight),
                              options: [.usesLineFragmentOrigin], context: nil)
            }
            y += height
            stroke(at: y, colour: TimesheetPDF.rule, thickness: 0.5)
        }

        private mutating func paragraph(_ string: String) {
            let words = TimesheetPDF.text(string, smallFont, TimesheetPDF.soft)
            let height = ceil(words.boundingRect(with: CGSize(width: width, height: 400), options: [.usesLineFragmentOrigin], context: nil).height)
            if y + height > bottom { newPage() }
            words.draw(with: CGRect(x: TimesheetPDF.margin, y: y, width: width, height: height), options: [.usesLineFragmentOrigin], context: nil)
            y += height + 4
        }

        private func stroke(at y: CGFloat, colour: UIColor, thickness: CGFloat) {
            colour.setFill()
            UIRectFill(CGRect(x: TimesheetPDF.margin, y: y, width: width, height: thickness))
        }
    }
}

/// A PDF shown on screen. Only used by tests, to look at what would be shared.
struct PDFPreview: UIViewRepresentable {
    let data: Data

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.backgroundColor = .white
        view.document = PDFDocument(data: data)
        view.accessibilityIdentifier = "pdfPreview"
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {}
}
