import Foundation
import Testing
@testable import Cuadra

/// Synthetic statements only.
@Suite struct BankImportTests {
    @Test func commaCSVWithAnAmountColumn() throws {
        let p = try BankImport.parse("Fecha,Descripcion,Monto\n2026-12-02,Super,-28.40\n2026-12-05,Nomina,18500.00\n")
        #expect(p.rows.map(\.cents) == [-2_840, 1_850_000])
        #expect(p.rows.map(\.date) == ["2026-12-02", "2026-12-05"])
        #expect(p.rows.map(\.merchant) == ["Super", "Nomina"])
    }

    @Test func semicolonCSVWithDebitAndCreditColumnsAndDayFirstDates() throws {
        let p = try BankImport.parse("Fecha;Concepto;Débito;Crédito\n02/12/2026;Uber;485,00;\n05/12/2026;Nómina;;18.500,00\n")
        #expect(p.rows.map(\.cents) == [-48_500, 1_850_000])
        #expect(p.rows.map(\.date) == ["2026-12-02", "2026-12-05"])
    }

    @Test func quotedFieldsKeepCommasAndLineBreaks() throws {
        let p = try BankImport.parse("Date,Description,Amount\n2026-12-02,\"Cafe, Bar\nCentro\",-12.50\n")
        #expect(p.rows.first?.merchant == "Cafe, Bar Centro")
        #expect(p.rows.first?.cents == -1_250)
    }

    @Test func amountFormats() {
        #expect(BankImport.parseAmount("1,234.56") == 123_456)
        #expect(BankImport.parseAmount("1.234,56") == 123_456)
        #expect(BankImport.parseAmount("(45.00)") == -4_500)
        #expect(BankImport.parseAmount("RD$ -45") == -4_500)
        #expect(BankImport.parseAmount("45-") == -4_500)
        #expect(BankImport.parseAmount("1,234") == 123_400)
        #expect(BankImport.parseAmount("12,34") == 1_234)
        #expect(BankImport.parseAmount("1,234,567") == 123_456_700)
        #expect(BankImport.parseAmount("abc") == nil)
    }

    @Test func dateFormats() {
        #expect(BankImport.parseDate("2026-12-02") == "2026-12-02")
        #expect(BankImport.parseDate("20261202") == "2026-12-02")
        #expect(BankImport.parseDate("02/12/2026") == "2026-12-02")
        #expect(BankImport.parseDate("12/25/2026") == "2026-12-25")
        #expect(BankImport.parseDate("02-12-26") == "2026-12-02")
        #expect(BankImport.parseDate("2026-12-02T10:30:00") == "2026-12-02")
        #expect(BankImport.parseDate("31/02/2026") == nil)
        #expect(BankImport.parseDate("Total") == nil)
    }

    @Test func ofxTransactions() throws {
        let ofx = """
        OFXHEADER:100
        <OFX><BANKMSGSRSV1><STMTTRNRS><STMTRS><BANKTRANLIST>
        <STMTTRN><TRNTYPE>DEBIT<DTPOSTED>20261202120000<TRNAMT>-28.40<FITID>1<NAME>SUPER NACIONAL</STMTTRN>
        <STMTTRN><TRNTYPE>CREDIT<DTPOSTED>20261205<TRNAMT>18500.00<FITID>2<MEMO>NOMINA</STMTTRN>
        <STMTTRN><TRNTYPE>DEBIT<DTPOSTED>bad<TRNAMT>-1.00<FITID>3</STMTTRN>
        </BANKTRANLIST></STMTRS></STMTTRNRS></BANKMSGSRSV1></OFX>
        """
        let p = try BankImport.parse(ofx)
        #expect(p.rows.map(\.cents) == [-2_840, 1_850_000])
        #expect(p.rows.map(\.merchant) == ["SUPER NACIONAL", "NOMINA"])
        #expect(p.unreadable == 1)
    }

    @Test func unreadableLinesAreCountedNotImported() throws {
        let p = try BankImport.parse("Fecha,Descripcion,Monto\n2026-12-02,Super,-28.40\nTotal,,\n2026-12-03,Raro,abc\n")
        #expect(p.rows.count == 1 && p.unreadable == 2)
    }

    @Test func aFileWithoutRecognizableColumnsFails() {
        #expect(throws: BankImport.Failure.noColumns) { try BankImport.parse("a,b,c\n1,2,3\n") }
        #expect(throws: BankImport.Failure.empty) { try BankImport.parse("  \n ") }
    }

    @Test func flippingSignsSwapsOutAndIn() throws {
        let p = try BankImport.parse("Fecha,Descripcion,Monto\n2026-12-02,Super,28.40\n", flipSigns: true)
        #expect(p.rows.first?.cents == -2_840)
    }

    @Test func identicalRowsGetDistinctStableFingerprints() throws {
        let text = "Fecha,Descripcion,Monto\n2026-12-02,Cafe,-5.00\n2026-12-02,Cafe,-5.00\n"
        let a = try BankImport.parse(text), b = try BankImport.parse(text)
        #expect(Set(a.rows.map(\.fingerprint)).count == 2)
        #expect(a.rows.map(\.fingerprint) == b.rows.map(\.fingerprint))
    }

    @Test func knownRowsAreSkippedByCount() throws {
        let p = try BankImport.parse("Fecha,Descripcion,Monto\n2026-12-02,Cafe,-5.00\n2026-12-02,Cafe,-5.00\n2026-12-03,Taxi,-9.00\n")
        let result = BankImport.removingKnown(p.rows, existing: [("2026-12-02", -500, "cafe"), ("2026-12-03", -900, "Taxi")])
        #expect(result.duplicates == 2)
        #expect(result.fresh.map(\.merchant) == ["Cafe"])
    }

    @Test func aLargeFileIsCapped() throws {
        let body = (0..<2_100).map { "2026-12-01,Item \($0),-1.00" }.joined(separator: "\n")
        let p = try BankImport.parse("Fecha,Descripcion,Monto\n" + body)
        #expect(p.rows.count == BankImport.maxRows && p.truncated)
    }

    @Test func theBundledSampleParses() throws {
        let p = try BankImport.parse(BankImport.sample)
        #expect(p.rows.count == 4 && p.unreadable == 0)
    }
}
