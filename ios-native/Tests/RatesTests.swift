import Testing
import Foundation
@testable import Cuadra

@Suite struct RatesTests {
    private let sample = Data(#"{"result":"success","time_last_update_unix":1766188801,"base_code":"USD","rates":{"USD":1,"DOP":60,"EUR":0.5}}"#.utf8)

    @Test func parsesTheServiceReply() throws {
        let table = try #require(RatesService.parse(sample))
        #expect(table.perBase["DOP"] == 60)
        #expect(table.updated == Date(timeIntervalSince1970: 1_766_188_801))
    }

    @Test func rejectsErrorsAndGarbage() {
        #expect(RatesService.parse(Data(#"{"result":"error","error-type":"unsupported-code"}"#.utf8)) == nil)
        #expect(RatesService.parse(Data("nope".utf8)) == nil)
    }

    @Test func invertsToBaseUnitsPerCurrency() throws {
        let table = try #require(RatesService.parse(sample))
        let out = RatesService.apply(table, codes: ["DOP", "EUR", "XXX"], base: "USD", manual: [])
        #expect(abs(out["DOP"]! - 1.0 / 60) < 1e-12)
        #expect(out["EUR"] == 2)
        #expect(out["XXX"] == nil)
    }

    @Test func manualRatesAreNotOverwritten() throws {
        let table = try #require(RatesService.parse(sample))
        let out = RatesService.apply(table, codes: ["DOP", "EUR"], base: "USD", manual: ["EUR"])
        #expect(out["EUR"] == nil)
        #expect(out["DOP"] != nil)
    }

    @Test func urlCarriesOnlyTheBaseCode() {
        #expect(RatesService.url(base: "EUR")?.absoluteString == "https://open.er-api.com/v6/latest/EUR")
    }
}
