import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// What an export holds. One value feeds the screen, the CSV and the PDF, so the three always show the same figures.
struct ReportDocument: Sendable {
    enum Cell: Sendable, Equatable {
        case text(String), money(Int), count(Int), percent(Int)
        var isNumber: Bool { if case .text = self { return false }; return true }
    }
    struct Section: Sendable {
        var heading: String?
        var header: [String]
        var rows: [[Cell]]
        var footer: [Cell]? = nil
        var note: String? = nil
    }
    var title: String
    var period: String
    /// File name without extension.
    var stem: String
    var sections: [Section]
    var notes: [String] = []

    // MARK: CSV

    func csv() -> String {
        func text(_ cell: Cell) -> String {
            switch cell {
            case .text(let s): s
            case .money(let c): CSVWriter.decimal(cents: c)
            case .count(let n), .percent(let n): String(n)
            }
        }
        var rows: [[String]] = [[title, period]]
        for note in notes { rows.append([note]) }
        for section in sections {
            rows.append([])
            if let heading = section.heading { rows.append([heading]) }
            rows.append(section.header)
            rows += section.rows.map { $0.map(text) }
            if let footer = section.footer { rows.append(footer.map(text)) }
            if let note = section.note { rows.append([note]) }
        }
        return CSVWriter.document(rows, withBOM: true, spreadsheetSafe: true)
    }

    // MARK: builders

    private static func money(_ value: Int) -> Cell { .money(value) }

    static func make(_ result: ReportResult) -> ReportDocument {
        let kind = result.query.kind
        let group = tr(result.query.groupBy.label)
        var summary: [[Cell]] = []
        if kind != .expense { summary.append([.text(tr("Ingresos")), .money(result.incomeCents)]) }
        if kind != .income { summary.append([.text(tr("Gastos")), .money(result.expenseCents)]) }
        if kind == .both { summary.append([.text(tr("Neto")), .money(result.netCents)]) }
        summary.append([.text(tr("Movimientos")), .count(result.transactionCount)])
        if result.transferCount > 0 { summary.append([.text(tr("Transferencias entre cuentas")), .money(result.transferCents)]) }

        var header = [group]
        if kind != .expense { header.append(tr("Ingresos")) }
        if kind != .income { header.append(tr("Gastos")) }
        if kind == .both { header.append(tr("Neto")) }
        header.append(tr("Movimientos"))
        func cells(_ name: String, _ income: Int, _ expense: Int, _ count: Int) -> [Cell] {
            var row: [Cell] = [.text(name)]
            if kind != .expense { row.append(.money(income)) }
            if kind != .income { row.append(.money(expense)) }
            if kind == .both { row.append(.money(income - expense)) }
            row.append(.count(count))
            return row
        }
        let label: (String) -> String = { result.query.groupBy == .category ? tr($0) : result.query.groupBy == .merchant ? ReportLabels.merchant($0) : $0 }
        var notes: [String] = []
        if !result.missingCurrencies.isEmpty { notes.append(trf("Sin tasa de cambio para %@: esos movimientos no están incluidos.", result.missingCurrencies.joined(separator: ", "))) }
        return ReportDocument(
            title: tr("Informe"), period: trf("%@ a %@", result.from, result.to), stem: "informe-\(result.from)_\(result.to)",
            sections: [
                Section(heading: tr("Resumen"), header: [tr("Concepto"), trf("Monto (%@)", Money.base)], rows: summary),
                Section(heading: trf("Por %@", group.lowercased()), header: header,
                        rows: result.rows.map { cells(label($0.key), $0.incomeCents, $0.expenseCents, $0.count) },
                        footer: cells(tr("Total"), result.incomeCents, result.expenseCents, result.transactionCount)),
            ], notes: notes)
    }

    static func make(_ year: YearSummary) -> ReportDocument {
        let money: (String, Int) -> [Cell] = { [.text($0), .money($1)] }
        var sections: [Section] = [
            Section(heading: tr("Resumen"), header: [tr("Concepto"), trf("Monto (%@)", Money.base)], rows: [
                money(tr("Ingresos"), year.incomeCents), money(tr("Gastos"), year.expenseCents), money(tr("Ahorrado"), year.savedCents),
                [.text(tr("Tasa de ahorro")), year.savingsRate.map { .percent($0) } ?? .text(tr("Sin dato"))]]),
            Section(heading: tr("Mes a mes"), header: [tr("Mes"), tr("Ingresos"), tr("Gastos")],
                    rows: year.months.map { [.text(String(format: "%04d-%02d", year.year, $0.month)), .money($0.incomeCents), .money($0.expenseCents)] }),
        ]
        func items(_ heading: String, _ list: [YearSummary.Item], translate: Bool) {
            guard !list.isEmpty else { return }
            sections.append(Section(heading: heading, header: [tr("Nombre"), tr("Monto"), tr("Parte")], rows: list.map { [.text(translate ? tr($0.name) : ReportLabels.merchant($0.name)), .money($0.cents), .percent($0.share)] }))
        }
        items(tr("Categorías principales"), year.topCategories, translate: true)
        items(tr("Comercios principales"), year.topMerchants, translate: false)
        if !year.biggest.isEmpty {
            sections.append(Section(heading: tr("Mayores gastos"), header: [tr("Comercio"), tr("Fecha"), tr("Categoría"), tr("Monto")],
                                    rows: year.biggest.map { [.text(ReportLabels.merchant($0.merchant)), .text($0.date), .text(tr($0.category)), .money($0.cents)] }))
        }
        if year.deductible.count > 0 {
            sections.append(Section(heading: tr("Deducible"), header: [tr("Categoría"), tr("Monto"), tr("Parte")],
                                    rows: year.deductible.byCategory.map { [.text(tr($0.name)), .money($0.cents), .percent($0.share)] },
                                    footer: [.text(tr("Total")), .money(year.deductible.totalCents), .text("")],
                                    note: tr("Suma lo que marcaste como deducible.")))
        }
        var notes: [String] = []
        if !year.missingCurrencies.isEmpty { notes.append(trf("Sin tasa de cambio para %@: esos movimientos no están incluidos.", year.missingCurrencies.joined(separator: ", "))) }
        return ReportDocument(title: trf("Resumen del año %lld", year.year), period: trf("%@ a %@", "\(year.year)-01-01", "\(year.year)-12-31"), stem: "resumen-\(year.year)", sections: sections, notes: notes)
    }
}

enum ReportExport {
    enum Failure: Error { case locked, write }
    private static let prefixes = ["Cuadra-informe-", "Cuadra-resumen-", "Cuadra-recibos-"]

    /// Writes a file others can pick up, readable only while the phone is unlocked. Removed by `cleanup` on the next launch.
    static func write(_ data: Data, name: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do { try data.write(to: url, options: [.atomic, .completeFileProtection]) } catch { throw Failure.write }
        return url
    }

    /// Deletes export files left in the temp folder by earlier shares.
    static func cleanup(in directory: URL = FileManager.default.temporaryDirectory) {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where prefixes.contains(where: { file.lastPathComponent.hasPrefix($0) }) { try? FileManager.default.removeItem(at: file) }
    }

    /// No file is made while the app lock is up.
    @MainActor static func guardUnlocked() throws { if AppLock.live?.locked == true { throw Failure.locked } }
}

/// Shared through a ShareLink. The file is made only when the user picks a target, and not at all while locked.
struct ReportCSVFile: Transferable {
    let document: ReportDocument
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { item in
            let url = try await MainActor.run { () throws -> URL in
                try ReportExport.guardUnlocked()
                return try ReportExport.write(Data(item.document.csv().utf8), name: "Cuadra-\(item.document.stem).csv")
            }
            return SentTransferredFile(url)
        }
    }
}

struct ReportPDFFile: Transferable {
    let document: ReportDocument
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .pdf) { item in
            let url = try await MainActor.run { () throws -> URL in
                try ReportExport.guardUnlocked()
                return try ReportExport.write(ReportPDF.render(item.document).data, name: "Cuadra-\(item.document.stem).pdf")
            }
            return SentTransferredFile(url)
        }
    }
}

/// Plain Letter-size PDF drawn with UIKit: header with the app name and period, tables that break across pages, page numbers.
enum ReportPDF {
    static let page = CGRect(x: 0, y: 0, width: 612, height: 792)
    private static let margin: CGFloat = 40
    private static let ink = UIColor(red: 0.04, green: 0.11, blue: 0.2, alpha: 1)
    private static let muted = UIColor(red: 0.36, green: 0.42, blue: 0.51, alpha: 1)
    private static let accent = UIColor(red: 0.08, green: 0.4, blue: 0.78, alpha: 1)
    private static let band = UIColor(red: 0.94, green: 0.96, blue: 0.99, alpha: 1)

    private static func attributes(_ font: UIFont, _ color: UIColor, _ align: NSTextAlignment) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.alignment = align
        style.lineBreakMode = .byWordWrapping
        return [.font: font, .foregroundColor: color, .paragraphStyle: style]
    }
    private static func height(_ text: String, _ font: UIFont, _ width: CGFloat) -> CGFloat {
        ceil((text as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attributes(font, ink, .left), context: nil).height)
    }
    private static func draw(_ text: String, _ rect: CGRect, _ font: UIFont, _ color: UIColor = ink, _ align: NSTextAlignment = .left) {
        (text as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attributes(font, color, align), context: nil)
    }

    static func text(_ cell: ReportDocument.Cell) -> String {
        switch cell {
        case .text(let s): s
        case .money(let c): moneyText(Double(c) / 100)
        case .count(let n): String(n)
        case .percent(let n): "\(n)%"
        }
    }

    /// Two passes: the first counts the pages so every page can say "n of m".
    static func render(_ doc: ReportDocument) -> (data: Data, pages: Int) {
        let first = pass(doc, total: nil)
        return (pass(doc, total: first.pages).data, first.pages)
    }

    private static func pass(_ doc: ReportDocument, total: Int?) -> (data: Data, pages: Int) {
        let body = UIFont.systemFont(ofSize: 9.5), bold = UIFont.systemFont(ofSize: 9.5, weight: .semibold)
        let contentWidth = page.width - margin * 2
        var pages = 0
        let data = UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            var y = margin
            func newPage() {
                context.beginPage(); pages += 1
                draw("Cuadra", CGRect(x: margin, y: 24, width: 200, height: 16), UIFont.systemFont(ofSize: 11, weight: .bold), accent)
                draw(doc.period, CGRect(x: page.width - margin - 300, y: 25, width: 300, height: 14), UIFont.systemFont(ofSize: 9), muted, .right)
                let footer = total.map { trf("Página %lld de %lld", pages, $0) } ?? trf("Página %lld", pages)
                draw(footer, CGRect(x: margin, y: page.height - 30, width: contentWidth, height: 12), UIFont.systemFont(ofSize: 8.5), muted, .center)
                y = 52
            }
            func room(_ needed: CGFloat) { if y + needed > page.height - 48 { newPage() } }
            newPage()
            draw(doc.title, CGRect(x: margin, y: y, width: contentWidth, height: 26), UIFont.systemFont(ofSize: 20, weight: .bold)); y += 28
            draw(doc.period, CGRect(x: margin, y: y, width: contentWidth, height: 14), UIFont.systemFont(ofSize: 10.5), muted); y += 22
            for note in doc.notes { let h = height(note, body, contentWidth); room(h + 6); draw(note, CGRect(x: margin, y: y, width: contentWidth, height: h), body, muted); y += h + 6 }

            for section in doc.sections {
                let columns = section.header.count
                let sample = section.rows.first ?? section.footer ?? []
                var widths = (0..<columns).map { i -> CGFloat in
                    guard i > 0 else { return 0 }
                    switch i < sample.count ? sample[i] : .text("") {
                    case .money: return 96
                    case .count, .percent: return 58
                    case .text: return 100
                    }
                }
                widths[0] = max(contentWidth - widths.dropFirst().reduce(0, +), 90)
                func row(_ cells: [String], numeric: [Bool], font: UIFont, shaded: Bool) {
                    var h: CGFloat = 0
                    for (i, c) in cells.enumerated() where i < columns { h = max(h, height(c, font, widths[i] - 8)) }
                    h += 8
                    room(h)
                    if shaded { band.setFill(); UIBezierPath(rect: CGRect(x: margin, y: y, width: contentWidth, height: h)).fill() }
                    var x = margin
                    for (i, c) in cells.enumerated() where i < columns {
                        draw(c, CGRect(x: x + 4, y: y + 4, width: widths[i] - 8, height: h - 4), font, ink, numeric[i] ? .right : .left)
                        x += widths[i]
                    }
                    y += h
                }
                let numeric = (0..<columns).map { i in i > 0 && (i < sample.count ? sample[i].isNumber : false) }
                room(60)
                if let heading = section.heading { y += 8; draw(heading, CGRect(x: margin, y: y, width: contentWidth, height: 18), UIFont.systemFont(ofSize: 13, weight: .bold)); y += 22 }
                row(section.header, numeric: numeric, font: bold, shaded: true)
                for (index, cells) in section.rows.enumerated() { row(cells.map(text), numeric: numeric, font: body, shaded: index % 2 == 1) }
                if let footer = section.footer {
                    ink.setStroke(); let line = UIBezierPath(); line.move(to: CGPoint(x: margin, y: y)); line.addLine(to: CGPoint(x: margin + contentWidth, y: y)); line.lineWidth = 0.6; line.stroke()
                    row(footer.map(text), numeric: numeric, font: bold, shaded: false)
                }
                if let note = section.note { let h = height(note, body, contentWidth); room(h + 6); y += 4; draw(note, CGRect(x: margin, y: y, width: contentWidth, height: h), body, muted); y += h + 2 }
                y += 10
            }
        }
        return (data, pages)
    }
}
