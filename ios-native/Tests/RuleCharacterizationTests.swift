import Testing
import Foundation
@testable import Cuadra

/// Pins what rules do today, through the real Store paths: the first rule in array order whose text is
/// contained (lowercased) in the merchant wins. Written before the rule engine replaced rules.first(where:).
@Suite(.serialized) @MainActor
struct RuleCharacterizationTests {
    private func rule(_ text: String, _ category: String, account: String? = nil, tags: [String]? = nil) -> TxRule {
        TxRule(id: UUID().uuidString, merchantContains: text, category: category, accountName: account, tags: tags)
    }
    private func added(_ merchant: String, _ amount: Double = -10, rules: [TxRule]) async -> Tx {
        let store = Store(); store.isDemo = true; store.rules = rules
        await store.addTransaction(merchant: merchant, signedAmount: amount, category: "Otros gastos", account: "Efectivo", currency: "DOP", date: "2026-01-05", tags: ["manual"])
        return store.transactions[0]
    }

    @Test func firstRuleInArrayOrderWins() async {
        #expect(await added("UBER Eats", rules: [rule("uber", "Transporte"), rule("ube", "Otros")]).category == "Transporte")
    }

    @Test func arrayOrderBeatsSpecificity() async {
        #expect(await added("UBER Eats", rules: [rule("ube", "Otros"), rule("uber eats", "Transporte")]).category == "Otros")
    }

    @Test func noMatchKeepsTheChosenCategory() async {
        let result = await added("Colmado Pepe", rules: [rule("uber", "Transporte")])
        #expect(result.category == "Otros gastos")
        #expect(result.tags == ["manual"])
    }

    @Test func matchIgnoresCaseOnBothSides() async {
        #expect(await added("netflix mensual", rules: [rule("NETFLIX", "Entretenimiento")]).category == "Entretenimiento")
    }

    @Test func accentsAreNotFolded() async {
        #expect(await added("Café Sol", rules: [rule("cafe", "Alimentación")]).category == "Otros gastos")
        #expect(await added("Café Sol", rules: [rule("café", "Alimentación")]).category == "Alimentación")
    }

    @Test func ruleTagsAndAccountOverrideOnlyWhenPresent() async {
        let full = await added("Gym Norte", rules: [rule("gym", "Salud", account: "Visa", tags: ["fit"])])
        #expect(full.category == "Salud"); #expect(full.tags == ["fit"]); #expect(full.accountName == "Visa")
        let bare = await added("Gym Norte", rules: [rule("gym", "Salud", account: "", tags: [])])
        #expect(bare.tags == ["manual"]); #expect(bare.accountName == "Efectivo")
    }

    @Test func incomeMatchesToo() async {
        #expect(await added("Uber refund", 50, rules: [rule("uber", "Transporte")]).category == "Transporte")
    }

    @Test func importUsesTheSameFirstMatch() async {
        let store = Store(); store.isDemo = true
        store.rules = [rule("uber", "Transporte", tags: ["viaje"]), rule("ube", "Otros")]
        let rows = [BankImport.Row(date: "2026-01-05", merchant: "UBER TRIP", cents: -500, fingerprint: "f1"), BankImport.Row(date: "2026-01-05", merchant: "Otro sitio", cents: -500, fingerprint: "f2")]
        await store.importTransactions(rows, account: "Importado", currency: "DOP")
        let byMerchant = Dictionary(uniqueKeysWithValues: store.transactions.map { ($0.merchant, $0) })
        #expect(byMerchant["UBER TRIP"]?.category == "Transporte")
        #expect(byMerchant["UBER TRIP"]?.tags == ["viaje"])
        #expect(byMerchant["Otro sitio"]?.category != "Transporte")
    }
}
