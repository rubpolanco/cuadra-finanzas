import Testing
@testable import Cuadra

@Suite struct ReceiptParserTests {
    @Test func typicalSupermarketReceipt() {
        let r = ReceiptParser.parse(["SUPERMERCADO NACIONAL", "RNC 101-00000-1", "Fecha: 02/12/2026", "Leche 85.00", "Pan 40.50", "Subtotal 1,100.00", "ITBIS 198.00", "TOTAL 1,298.00", "Efectivo 1,500.00", "Cambio 202.00"])
        #expect(r == .init(merchant: "SUPERMERCADO NACIONAL", cents: 129_800, date: "2026-12-02"))
    }

    @Test func totalWinsOverSubtotalAndTax() {
        #expect(ReceiptParser.parse(["Cafe Central", "Subtotal 100.00", "Propina 10.00", "Total a pagar 110.00"]).cents == 11_000)
    }

    @Test func withoutATotalLineTheLargestAmountIsUsed() {
        #expect(ReceiptParser.parse(["Farmacia Carol", "Jarabe 250.00", "Vitamina 1,260.00"]).cents == 126_000)
    }

    @Test func phoneNumbersAndIdsAreNotMoney() {
        #expect(ReceiptParser.parse(["Taller Perez", "Tel 8095551234", "NCF B0100000001", "Total 3,500.00"]).cents == 350_000)
    }

    @Test func merchantSkipsLabelLines() {
        #expect(ReceiptParser.parse(["FACTURA 0001", "Fecha 02/12/2026", "Ferreteria Lopez", "Total 90.00"]).merchant == "Ferreteria Lopez")
    }

    @Test func unreadableTextGivesNothing() {
        #expect(ReceiptParser.parse(["~~~", "12", ""]) == .init(merchant: nil, cents: 1_200, date: nil))
        #expect(ReceiptParser.parse([]) == .init(merchant: nil, cents: nil, date: nil))
    }
}
