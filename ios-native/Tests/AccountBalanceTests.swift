import Testing
import Foundation
@testable import Cuadra

/// Synthetic data only. New, edited and deleted entries move the balance of the account they name.
@Suite(.serialized) @MainActor
struct AccountBalanceTests {
    private func account(_ id: String, _ institution: String, _ name: String, _ cents: Int, currency: String = "DOP") -> Account {
        Account(id: id, name: name, institution: institution, accountType: "checking", currency: currency, balanceCents: cents, lastFour: nil, origin: "manual")
    }
    private func store(_ accounts: [Account]) -> Store { let s = Store(); s.isDemo = true; s.accounts = accounts; return s }
    private func add(_ s: Store, _ amount: Double, account: String, currency: String = "DOP") async {
        await s.addTransaction(merchant: "Prueba", signedAmount: amount, category: "Otros gastos", account: account, currency: currency, date: "2026-01-02", tags: [])
    }

    @Test func expenseLowersTheNamedAccount() async {
        let s = store([account("a", "Banco Uno", "Corriente", 100_000)])
        await add(s, -250, account: "Banco Uno · Corriente")
        #expect(s.accounts[0].balanceCents == 75_000)
    }

    @Test func incomeRaisesTheNamedAccount() async {
        let s = store([account("a", "Banco Uno", "Corriente", 100_000)])
        await add(s, 400, account: "Banco Uno · Corriente")
        #expect(s.accounts[0].balanceCents == 140_000)
    }

    @Test func deletingRestoresTheBalance() async {
        let s = store([account("a", "Banco Uno", "Corriente", 100_000)])
        await add(s, -250, account: "Banco Uno · Corriente")
        await s.deleteTransaction(s.transactions[0])
        #expect(s.accounts[0].balanceCents == 100_000)
    }

    @Test func editingMovesTheEntryBetweenAccounts() async {
        let s = store([account("a", "Banco Uno", "Corriente", 100_000), account("b", "Banco Dos", "Ahorros", 50_000)])
        await add(s, -100, account: "Banco Uno · Corriente")
        let tx = s.transactions[0]
        await s.editTransaction(tx, merchant: "Prueba", cents: -30_000, category: "Otros gastos", account: "Banco Dos · Ahorros", date: "2026-01-02", tags: [], reviewed: false)
        #expect(s.accounts.map(\.balanceCents) == [100_000, 20_000])
    }

    @Test func unknownAccountLeavesBalancesAlone() async {
        let s = store([account("a", "Banco Uno", "Corriente", 100_000)])
        await add(s, -250, account: "Visa · 7742")
        #expect(s.accounts[0].balanceCents == 100_000)
    }

    @Test func ambiguousInstitutionLeavesBalancesAlone() async {
        let s = store([account("a", "Banco Uno", "Corriente", 100_000), account("b", "Banco Uno", "Ahorros", 50_000)])
        await add(s, -250, account: "Banco Uno")
        #expect(s.accounts.map(\.balanceCents) == [100_000, 50_000])
    }

    @Test func foreignCurrencyEntryIsConvertedToTheAccountCurrency() async {
        let s = store([account("a", "Banco Uno", "Corriente", 1_000_000)])
        await add(s, -10, account: "Banco Uno · Corriente", currency: "USD")
        let rate = (Store.rates["USD"] ?? 1) / (Store.rates["DOP"] ?? 1)
        #expect(s.accounts[0].balanceCents == 1_000_000 + Int((-1000 * rate).rounded()))
    }
}
