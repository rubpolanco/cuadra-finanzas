import Testing
import Foundation
@testable import Cuadra

/// Synthetic data only. The model itself cannot run in CI, so these cover the check that guards its answer.
@Suite(.serialized) @MainActor
struct SmartEntryAITests {
    private let accounts = [Account(id: "a", name: "Corriente", institution: "Banco Uno", accountType: "checking", currency: "DOP", balanceCents: 0, lastFour: nil, origin: "manual")]
    private func rule(_ text: String) -> SmartEntry { SmartEntry.parse(text, accounts: accounts, isIncome: false, history: []) }

    @Test func goodAnswerFillsMerchantCategoryAndAccount() throws {
        let r = rule("pagué la luz 2,300 con Banco Uno")
        let e = try #require(SmartEntryAI.merge(rule: r, amount: 2300, merchant: "Luz", category: "Servicios", isIncome: false, account: "Banco Uno", accounts: accounts))
        #expect(e.amount == 2300)
        #expect(e.merchant == "Luz")
        #expect(e.category == "Servicios")
        #expect(e.account == "Banco Uno · Corriente")
    }

    @Test func answerWithADifferentAmountIsRejected() {
        #expect(SmartEntryAI.merge(rule: rule("Cena 1,250"), amount: 1520, merchant: "Cena", category: "Alimentación", isIncome: false, account: "", accounts: accounts) == nil)
    }

    @Test func zeroOrNonFiniteAmountIsRejected() {
        #expect(SmartEntryAI.merge(rule: rule("Cena 1,250"), amount: 0, merchant: "Cena", category: "Alimentación", isIncome: false, account: "", accounts: accounts) == nil)
        #expect(SmartEntryAI.merge(rule: rule("Cena 1,250"), amount: .nan, merchant: "Cena", category: "Alimentación", isIncome: false, account: "", accounts: accounts) == nil)
    }

    @Test func madeUpCategoryKeepsTheRuleCategory() throws {
        let r = rule("Uber 300")
        let e = try #require(SmartEntryAI.merge(rule: r, amount: 300, merchant: "Uber", category: "Viajes espaciales", isIncome: false, account: "", accounts: accounts))
        #expect(e.category == "Transporte")
    }

    @Test func unknownAccountIsIgnored() throws {
        let e = try #require(SmartEntryAI.merge(rule: rule("Cena 100"), amount: 100, merchant: "Cena", category: "Alimentación", isIncome: false, account: "Banco Fantasma", accounts: accounts))
        #expect(e.account == nil)
    }

    @Test func expenseAnswerDoesNotFlipAnIncomeSheet() throws {
        var r = rule("Cobré 5,000")
        r.isIncome = true
        let e = try #require(SmartEntryAI.merge(rule: r, amount: 5000, merchant: "Cobro", category: "Alimentación", isIncome: false, account: "", accounts: accounts))
        #expect(e.isIncome == true)
        #expect(e.category != "Alimentación")
    }
}
