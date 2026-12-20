import Testing
import Foundation
@testable import Cuadra

@Suite struct CentsOverflowTests {
    @Test func normalAmountsKeepTheirRounding() {
        #expect(Cents.from(19.99) == 1_999)
        #expect(Cents.from(1_234_567.89) == 123_456_789)
    }
    @Test func hugeOrInvalidAmountsDoNotTrap() {
        #expect(Cents.from(1e30) == 1_000_000_000_000_000)
        #expect(Cents.from(-1e30) == -1_000_000_000_000_000)
        #expect(Cents.from(.infinity) == 1_000_000_000_000_000)
        #expect(Cents.from(.nan) == 0)
    }
    @Test func interestOnAnAbsurdRateDoesNotTrap() {
        #expect(CardCycle.monthlyInterestCents(balanceCents: 1_000_000, apr: 1e300) == 1_000_000_000_000_000)
    }
}

@Suite(.serialized) @MainActor
struct LocalDataSafetyTests {
    private func debtPaymentStore() -> Store {
        let store = Store()
        store.client.userId = nil; store.isLocal = true; store.isDemo = false
        store.debtPayments = [DebtPayment(id: "p1", debtId: "d1", amountCents: 5_000, paidOn: "2026-12-05")]
        store.lastMonthBudgets = [BudgetRow(category: "Alimentación", plannedCents: 35_000)]
        return store
    }

    @Test func backupFileKeepsDebtPaymentsAndLastMonthsBudgets() throws {
        let store = debtPaymentStore()
        let url = try #require(store.backupFile(name: "unit-test-backup-payments.json"))
        defer { try? FileManager.default.removeItem(at: url) }
        let backup = try #require(Backup.decode(try Data(contentsOf: url)))
        #expect(backup.payments.map(\.id) == ["p1"])
        #expect(backup.lastBudgets.map(\.category) == ["Alimentación"])
    }

    @Test func enteringLocalModeAgainBringsBackTheDataKeptOnThePhone() throws {
        defer { Persistence.clear(uid: "local"); UserDefaults.standard.removeObject(forKey: "cuadra.local") }
        let kept = Account(id: "a1", name: "Cash", institution: "Wallet", accountType: "cash", currency: "DOP", balanceCents: 100, lastFour: nil, origin: "manual")
        try Persistence.saveNow(Snapshot(transactions: [], accounts: [kept], debts: [], goals: [], budgets: [], transfers: [], recurring: [], rules: [], payments: nil, lastBudgets: nil), uid: "local")
        let store = Store()
        store.client.userId = nil; store.isLocal = false; store.isDemo = false
        store.accounts = []
        store.enterLocal()
        #expect(store.accounts.map(\.id) == ["a1"])
    }
}
