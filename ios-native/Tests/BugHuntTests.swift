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

@Suite(.serialized) @MainActor
struct SessionRaceTests {
    @Test func signingOutDuringADownloadDoesNotPutTheOldAccountsDataBack() async {
        let remote = FakeRemote()
        remote.transactionsResult = [Tx(id: "old", merchant: "Old account", category: "C", accountName: "A", amountCents: -500, currency: "DOP", occurredOn: "2026-01-01", reviewed: true, tags: nil)]
        let store = Store()
        store.client.userId = "unit-test-race-1"; store.client.accessToken = "unit-test-token"; store.signedIn = true; store.remote = remote
        remote.duringDownload = { store.signOutAll() }
        await store.load()
        #expect(store.transactions.isEmpty)
    }

    @Test func aLocalRestoreOfAnOldMonthKeepsThisMonthsPlan() async {
        let store = Store()
        store.client.userId = nil; store.isLocal = true; store.isDemo = false
        defer { Persistence.clear(uid: "local") }
        let now = Date()
        let thisMonth = Fmt.month.string(from: now)
        store.budgets = [BudgetRow(category: "Alimentación", plannedCents: 50_000)]
        var old = Backup(createdAt: "2020-02-01T10:00:00Z", baseCurrency: "DOP", country: "DO", rates: [:], month: "2020-01", lastMonth: "2019-12")
        old.budgets = [BudgetRow(category: "Alimentación", plannedCents: 1_000)]
        old.lastBudgets = [BudgetRow(category: "Transporte", plannedCents: 2_000)]
        await store.apply(old, uid: "local")
        #expect(store.budgets.map(\.plannedCents) == [50_000])
        #expect(store.lastMonthBudgets.isEmpty)
        var current = old
        current.month = thisMonth
        current.budgets = [BudgetRow(category: "Salud", plannedCents: 3_000)]
        await store.apply(current, uid: "local")
        #expect(Set(store.budgets.map(\.category)) == ["Alimentación", "Salud"])
    }
}

@Suite struct ReceiptTotalTests {
    @Test func aDateIsNotTheTotalWhenTheAmountIsOnItsOwnLine() {
        let lines = ["Farmacia Carol", "15/03/2026", "Leche 85.00", "TOTAL", "125.50", "Cant 2"]
        #expect(ReceiptParser.parse(lines).cents == 12_550)
    }
    @Test func aBareNumberDoesNotBeatAnAmountWithCents() {
        #expect(ReceiptParser.parse(["Ferreteria Lopez", "Factura No 45871", "Clavos 90.00"]).cents == 9_000)
    }
}

@Suite struct SmartEntryAmountTests {
    private func amount(_ text: String) -> Double? { SmartEntry.parse(text, accounts: [], isIncome: false, history: []).amount }
    @Test func commaThousandsAndDotDecimalsStayAsBefore() {
        #expect(amount("Cena 1,250 con Visa") == 1_250)
        #expect(amount("Uber 350.50") == 350.5)
        #expect(amount("Super 1,250.75") == 1_250.75)
    }
    @Test func aSentenceEndingDotDoesNotLoseTheAmount() {
        #expect(amount("Almuerzo 350.50.") == 350.5)
        #expect(amount("Almuerzo 350,") == 350)
    }
    @Test func dotThousandsWithCommaDecimalsAreRead() {
        #expect(amount("Cena 1.250,50") == 1_250.5)
    }
}
