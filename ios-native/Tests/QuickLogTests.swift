import Testing
import Foundation
@testable import Cuadra

/// Synthetic data only.
@Suite(.serialized) @MainActor
struct QuickLogTests {
    private func account(_ institution: String, _ name: String) -> Account {
        Account(id: UUID().uuidString, name: name, institution: institution, accountType: "checking", currency: "DOP", balanceCents: 0, lastFour: nil, origin: "manual")
    }
    private func demoStore() -> Store { let s = Store(); s.isDemo = true; return s }

    @Test func parserReadsAmountMerchantAndAccount() {
        let e = SmartEntry.parse("Cena 1,250 con Visa", accounts: [account("Banco", "Visa Oro")], isIncome: false, history: [])
        #expect(e.amount == 1250)
        #expect(e.merchant == "Cena")
        #expect(e.category == "Alimentación")
        #expect(e.account == "Banco · Visa Oro")
    }

    @Test func parserWithoutNumberStillFindsCategory() {
        let e = SmartEntry.parse("Uber al trabajo", accounts: [], isIncome: false, history: [])
        #expect(!e.hadNumber)
        #expect(e.category == "Transporte")
    }

    @Test func savesAnExpenseThroughTheNormalWritePath() async {
        let store = demoStore()
        let outcome = await QuickLog.record(amount: 350, description: "Almuerzo", account: nil, income: false, in: store)
        #expect(outcome == .saved(merchant: "Almuerzo", category: "Alimentación"))
        #expect(store.transactions.first?.amountCents == -35000)
        #expect(store.transactions.first?.accountName == "Efectivo")
    }

    @Test func savesIncomeAsPositive() async {
        let store = demoStore()
        _ = await QuickLog.record(amount: 5000, description: "Cobré proyecto", account: nil, income: true, in: store)
        #expect(store.transactions.first?.amountCents == 500000)
        #expect(store.transactions.first?.category == "Ingresos")
    }

    @Test func incomeKeywordOnAnExpenseDoesNotChangeCategory() async {
        let store = demoStore()
        _ = await QuickLog.record(amount: 100, description: "Ingreso al club", account: nil, income: false, in: store)
        #expect(store.transactions.first?.amountCents == -10000)
        #expect(store.transactions.first?.category == "Otros gastos")
    }

    @Test func namedAccountIsMatchedAndLearnedCategoryUsed() async {
        let store = demoStore()
        store.accounts = [account("Banco Uno", "Corriente")]
        store.transactions = [
            Tx(id: nil, merchant: "Gym Norte", category: "Salud", accountName: "x", amountCents: -100, currency: "DOP", occurredOn: "2026-01-01", reviewed: true, tags: nil)
        ]
        _ = await QuickLog.record(amount: 20, description: "Gym Norte", account: "corriente", income: false, in: store)
        #expect(store.transactions.first?.accountName == "Banco Uno · Corriente")
        #expect(store.transactions.first?.category == "Salud")
    }

    @Test(arguments: [0.0, -5, Double.nan])
    func badAmountIsRefused(amount: Double) async {
        let store = demoStore()
        #expect(await QuickLog.record(amount: amount, description: "Algo", account: nil, income: false, in: store) == .invalid)
        #expect(store.transactions.isEmpty)
    }

    @Test func emptyDescriptionIsRefused() async {
        let store = demoStore()
        #expect(await QuickLog.record(amount: 5, description: "   ", account: nil, income: false, in: store) == .invalid)
    }

    @Test func signedOutStoreIsNotReady() async {
        let store = Store()
        store.isDemo = false; store.signedIn = false
        #expect(await QuickLog.record(amount: 5, description: "Cafe", account: nil, income: false, in: store) == .notReady)
        #expect(store.transactions.isEmpty)
    }

    @Test func signedInEntryLandsInTheOutbox() async {
        let store = Store()
        store.client.userId = "unit-test-quicklog"
        store.client.accessToken = "unit-test-token"
        store.signedIn = true
        defer { store.signOutAll() }
        let outcome = await QuickLog.record(amount: 80, description: "Taxi", account: nil, income: false, in: store)
        #expect(outcome == .saved(merchant: "Taxi", category: "Transporte"))
        #expect(store.pendingCount == 1)
    }
}

@Suite struct TransactionDownloadTests {
    @Test func asksForTheNewestThousand() {
        #expect(SupabaseClient.transactionLimit == 1000)
        #expect(SupabaseClient.transactionsPath.contains("limit=1000"))
        #expect(SupabaseClient.transactionsPath.contains("order=occurred_on.desc"))
    }
}

@Suite(.serialized) @MainActor
struct BackTapRoundUpTests {
    @Test func expenseRoundsUpIntoTheChosenGoal() async {
        let defaults = UserDefaults.standard
        defaults.set(true, forKey: RoundUp.onKey); defaults.set("g1", forKey: RoundUp.goalKey)
        defer { defaults.removeObject(forKey: RoundUp.onKey); defaults.removeObject(forKey: RoundUp.goalKey) }
        let store = Store(); store.isDemo = true
        store.goals = [Goal(id: "g1", name: "Trip", targetCents: 100_000, currentCents: 0, currency: Money.base, deadline: nil)]
        _ = await QuickLog.record(amount: 187.40, description: "Cafe", account: nil, income: false, in: store)
        #expect(store.goals[0].currentCents == 60)
    }

    @Test func incomeNeverRoundsUp() async {
        let defaults = UserDefaults.standard
        defaults.set(true, forKey: RoundUp.onKey); defaults.set("g1", forKey: RoundUp.goalKey)
        defer { defaults.removeObject(forKey: RoundUp.onKey); defaults.removeObject(forKey: RoundUp.goalKey) }
        let store = Store(); store.isDemo = true
        store.goals = [Goal(id: "g1", name: "Trip", targetCents: 100_000, currentCents: 0, currency: Money.base, deadline: nil)]
        _ = await QuickLog.record(amount: 187.40, description: "Pago", account: nil, income: true, in: store)
        #expect(store.goals[0].currentCents == 0)
    }

    @Test func offByDefaultSavesNothing() async {
        UserDefaults.standard.removeObject(forKey: RoundUp.onKey)
        let store = Store(); store.isDemo = true
        store.goals = [Goal(id: "g1", name: "Trip", targetCents: 100_000, currentCents: 0, currency: Money.base, deadline: nil)]
        _ = await QuickLog.record(amount: 187.40, description: "Cafe", account: nil, income: false, in: store)
        #expect(store.goals[0].currentCents == 0)
    }
}
