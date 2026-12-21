import Foundation
import Testing
@testable import Cuadra

struct CashFlowPlanTests {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    private func d(_ y: Int, _ m: Int, _ day: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: day))! }
    private let rate: (String) -> Double? = { ["USD": 1, "EUR": 2][$0] }
    private func acct(_ id: String, _ type: String, _ cents: Int, cur: String = "USD") -> Account {
        Account(id: id, name: id, institution: "", accountType: type, currency: cur, balanceCents: cents, lastFour: nil, origin: "manual")
    }
    private func plan(_ accounts: [Account], overrides: [String: Bool] = [:], debts: [Debt] = [], goals: [Goal] = [], tx: [Tx] = []) -> CashFlowPlan.Output {
        CashFlowPlan.compute(accounts: accounts, debts: debts, recurring: [], goals: goals, transactions: tx, overrides: overrides, lowBalanceCents: 0, today: d(2027, 1, 10), calendar: cal, rate: rate)
    }
    private func suite() -> UserDefaults { let name = "cashflow.\(UUID().uuidString)"; let u = UserDefaults(suiteName: name)!; u.removePersistentDomain(forName: name); return u }

    @Test func defaultsCountCheckingCashWalletOnly() {
        let accounts = [acct("a", "checking", 100_000), acct("b", "cash", 5_000), acct("c", "wallet", 1_000), acct("d", "savings", 900_000), acct("e", "credit", -50_000), acct("f", "investment", 700_000)]
        let o = plan(accounts)
        #expect(o.result.startCents == 106_000)
        #expect(o.notCounted.map(\.id) == ["d", "e", "f"])
    }
    @Test func overridesIncludeAndExclude() {
        let accounts = [acct("a", "checking", 100_000), acct("d", "savings", 900_000)]
        let o = plan(accounts, overrides: ["a": false, "d": true])
        #expect(o.result.startCents == 900_000 && o.counted.map(\.id) == ["d"])
    }
    @Test func missingRateAccountIsListedNotCounted() {
        let o = plan([acct("a", "checking", 100_000), acct("x", "cash", 500_000, cur: "XYZ"), acct("y", "cash", 1_000, cur: "EUR")])
        #expect(o.result.startCents == 102_000)
        #expect(o.missingRate.map(\.id) == ["x"] && !o.counted.contains { $0.id == "x" })
    }
    @Test func emptyWithoutAccountsOrRecurring() {
        #expect(!plan([]).hasData)
        #expect(!plan([acct("d", "savings", 1_000)]).hasData)
        #expect(plan([acct("a", "checking", 1_000)]).hasData)
    }
    @Test func settingsStoreOnlyDifferencesFromDefault() {
        let u = suite()
        let saving = acct("d", "savings", 0)
        CashFlowSettings.setCounted(true, account: saving, defaults: u)
        #expect(CashFlowSettings.overrides(u) == ["d": true])
        CashFlowSettings.setCounted(false, account: saving, defaults: u)
        #expect(CashFlowSettings.overrides(u).isEmpty)
    }
    @Test func thresholdDefaultsToZeroAndNeverNegative() {
        let u = suite()
        #expect(CashFlowSettings.lowBalanceCents(u) == 0 && !CashFlowSettings.notifyEnabled(u))
        CashFlowSettings.setLowBalanceCents(-5, u)
        #expect(CashFlowSettings.lowBalanceCents(u) == 0)
        CashFlowSettings.setLowBalanceCents(25_000, u)
        #expect(CashFlowSettings.lowBalanceCents(u) == 25_000)
    }
    @Test func goalSetAsideMatchesSafeToSpendAndAppearsOnce() {
        let goal = Goal(id: "g", name: "Trip", targetCents: 150_000, currentCents: 50_000, currency: "USD", deadline: "2027-04-15")
        let o = plan([acct("a", "checking", 500_000)], goals: [goal])
        let expected = SafeToSpend.goalNeedCents(targetCents: 150_000, currentCents: 50_000, deadline: d(2027, 4, 15), contributedThisMonthCents: 0, now: d(2027, 1, 10), calendar: cal)
        #expect(expected > 0)
        #expect(o.result.events.filter { $0.kind == .goal }.map(\.cents) == [-expected])
    }
    @Test func cardStatementComesFromCardAccountHistory() {
        let card = Debt(id: "c", name: "Visa", debtType: "credit_card", currency: "USD", originalCents: 100_000, currentCents: 80_000, apr: 0, minimumCents: 4_000, dueDay: 25, closingDay: 5)
        // Charge after the Jan 5 closing is not in the statement: 80_000 - 20_000.
        let o = plan([acct("a", "checking", 500_000)], debts: [card], tx: [Tx(id: nil, merchant: "Shop", category: "x", accountName: "Visa", amountCents: -20_000, currency: "USD", occurredOn: "2027-01-08", reviewed: true)])
        #expect(o.result.events.first?.cents == -60_000 && o.result.events.first?.isEstimate == true)
    }
}

@Suite struct CentsFieldTextTests {
    private func defaults() -> UserDefaults {
        let d = UserDefaults(suiteName: "cuadra.test.fieldtext.\(UUID().uuidString)")!
        return d
    }
    @Test func lowLimitKeepsItsCents() {
        let d = defaults()
        #expect(CashFlowSettings.lowFieldText(d) == "")
        CashFlowSettings.setLowBalanceCents(1_050, d)
        #expect(CashFlowSettings.lowFieldText(d) == "10.50")
        CashFlowSettings.setLowBalanceCents(2_000, d)
        #expect(CashFlowSettings.lowFieldText(d) == "20")
    }
    @Test func extraPaymentKeepsItsCents() {
        let d = defaults()
        #expect(DebtPlanSettings.extraFieldText(d) == "")
        d.set(1_050, forKey: DebtPlanSettings.extraKey)
        #expect(DebtPlanSettings.extraFieldText(d) == "10.50")
    }
}
