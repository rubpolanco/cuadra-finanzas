import CoreGraphics
import Foundation
import Testing
@testable import Cuadra

@Suite struct ReportExportTests {
    private func sampleResult() -> ReportResult {
        let txs = [Tx(id: "1", merchant: "Tienda, \"Central\"", category: "Alimentación", accountName: "Efectivo", amountCents: -123_456, currency: "DOP", occurredOn: "2026-11-05", reviewed: true, tags: nil),
                   Tx(id: "2", merchant: "=HYPERLINK(1)", category: "Otros gastos", accountName: "Efectivo", amountCents: -5_000, currency: "DOP", occurredOn: "2026-11-06", reviewed: true, tags: nil)]
        var q = ReportQuery(); q.groupBy = .merchant; q.range = .custom; q.customFrom = "2026-11-01"; q.customTo = "2026-11-30"
        return ReportRunner.run(q, transactions: txs) { cents, _ in cents }
    }

    @Test func csvQuotesGuardsAndUsesDecimalAmounts() {
        let csv = ReportDocument.make(sampleResult()).csv()
        #expect(csv.hasPrefix("\u{FEFF}"))
        #expect(csv.contains("\"Tienda, \"\"Central\"\"\""))
        #expect(csv.contains("'=HYPERLINK(1)"))
        #expect(csv.contains("1234.56"))
        #expect(csv.contains("\r\n") && !csv.contains("\r\r"))
    }

    @Test func aMissingMerchantIsNamedInExports() {
        let txs = [Tx(id: "1", merchant: "", category: "Otros gastos", accountName: "Efectivo", amountCents: -5_000, currency: "DOP", occurredOn: "2026-11-06", reviewed: true, tags: nil)]
        var q = ReportQuery(); q.groupBy = .merchant; q.range = .custom; q.customFrom = "2026-11-01"; q.customTo = "2026-11-30"
        let doc = ReportDocument.make(ReportRunner.run(q, transactions: txs) { cents, _ in cents })
        guard case .text(let name) = doc.sections[1].rows[0][0] else { Issue.record("no row"); return }
        #expect(!name.isEmpty && name == ReportLabels.merchant(""))
    }

    @Test func pdfHasPagesForManyRows() {
        let rows: [[ReportDocument.Cell]] = (0..<500).map { [.text("Comercio \($0)"), .money($0 * 100), .count($0)] }
        let doc = ReportDocument(title: "Informe", period: "2026-01-01 a 2026-12-31", stem: "t", sections: [ReportDocument.Section(heading: "Por comercio", header: ["Comercio", "Gastos", "Movimientos"], rows: rows, footer: [.text("Total"), .money(1), .count(500)])])
        let pdf = ReportPDF.render(doc)
        #expect(pdf.data.count > 1000 && pdf.pages > 5)
        #expect(CGPDFDocument(CGDataProvider(data: pdf.data as CFData)!)?.numberOfPages == pdf.pages)
    }

    @Test func tempFilesAreWrittenAndCleaned() throws {
        let url = try ReportExport.write(Data("x".utf8), name: "Cuadra-informe-prueba-\(UUID().uuidString).csv")
        #expect(FileManager.default.fileExists(atPath: url.path))
        ReportExport.cleanup()
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
}
