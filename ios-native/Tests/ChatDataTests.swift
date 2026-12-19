import Testing
import Foundation
@testable import Cuadra

/// Synthetic data only. The model cannot run in CI, so these cover the facts its tools return.
@Suite(.serialized) @MainActor
struct ChatDataTests {
    private let now = Fmt.day.date(from: "2026-05-20")!

    private func tx(_ merchant: String, _ amount: Double, _ category: String, on day: String) -> Tx {
        Tx(id: UUID().uuidString, merchant: merchant, category: category, accountName: "Efectivo", amountCents: Int((amount * 100).rounded()), currency: "DOP", occurredOn: day, reviewed: true, tags: nil)
    }
    private func data(_ txs: [Tx] = [], accounts: [Account] = [], budgets: [BudgetRow] = [], recurring: [RecurringItem] = [], debts: [Debt] = []) -> ChatData {
        ChatData(transactions: txs, accounts: accounts, budgets: budgets, recurring: recurring, debts: debts, now: now) { amount, _ in amount }
    }

    @Test func monthSpendingTotalsOnlyThisMonth() {
        let s = data([tx("Super", -1_000, "Alimentación", on: "2026-05-02"), tx("Cine", -500, "Entretenimiento", on: "2026-05-10"), tx("Sueldo", 9_000, "Ingresos", on: "2026-05-01"), tx("Viejo", -7_000, "Alimentación", on: "2026-04-28")]).spending(period: "month", category: "")
        #expect(s.spent == 1_500)
        #expect(s.income == 9_000)
        #expect(s.count == 3)
    }

    @Test func lastMonthLooksBack() {
        let s = data([tx("Viejo", -7_000, "Alimentación", on: "2026-04-28"), tx("Nuevo", -1_000, "Alimentación", on: "2026-05-02")]).spending(period: "lastMonth", category: "")
        #expect(s.spent == 7_000)
    }

    @Test func weekCoversTheLastSevenDays() {
        let s = data([tx("A", -100, "Alimentación", on: "2026-05-14"), tx("B", -200, "Alimentación", on: "2026-05-13")]).spending(period: "week", category: "")
        #expect(s.spent == 100)
    }

    @Test func categoryFilterMatchesPartOfTheName() {
        let s = data([tx("Super", -1_000, "Alimentación", on: "2026-05-02"), tx("Cine", -500, "Entretenimiento", on: "2026-05-10")]).spending(period: "month", category: "aliment")
        #expect(s.spent == 1_000)
        #expect(s.count == 1)
    }

    @Test func emptyPeriodSaysSo() {
        #expect(data().spendingText(period: "month", category: "").contains("No transactions"))
    }

    @Test func balancesListEveryAccountAndTotal() {
        let a = Account(id: "a", name: "Corriente", institution: "Banco Uno", accountType: "checking", currency: "DOP", balanceCents: 100_000, lastFour: nil, origin: "manual")
        let b = Account(id: "b", name: "Ahorros", institution: "Banco Dos", accountType: "savings", currency: "DOP", balanceCents: 50_000, lastFour: nil, origin: "manual")
        let text = data(accounts: [a, b]).balancesText()
        #expect(text.contains("Banco Uno · Corriente"))
        #expect(text.contains("Banco Dos · Ahorros"))
        #expect(text.contains("Total"))
    }

    @Test func upcomingOrdersBillsAndDebtsBySoonest() {
        let bill = RecurringItem(id: "r", name: "Internet", amountCents: 250_000, currency: "DOP", category: "Servicios", accountId: nil, type: "expense", frequency: "monthly", nextOn: "2026-05-25", active: true)
        let debt = Debt(id: "d", name: "Visa", debtType: "credit_card", currency: "DOP", originalCents: 5_000_000, currentCents: 4_000_000, apr: 30, minimumCents: 200_000, dueDay: 22, closingDay: nil)
        let due = data(recurring: [bill], debts: [debt]).upcoming(days: 10)
        #expect(due.map(\.name) == ["Visa", "Internet"])
        #expect(due.map(\.days) == [2, 5])
    }

    @Test func upcomingIgnoresIncomePausedAndFarOffItems() {
        let pay = RecurringItem(id: "i", name: "Sueldo", amountCents: 1, currency: "DOP", category: "Ingresos", accountId: nil, type: "income", frequency: "monthly", nextOn: "2026-05-21", active: true)
        let paused = RecurringItem(id: "p", name: "Gym", amountCents: 1, currency: "DOP", category: "Salud", accountId: nil, type: "expense", frequency: "monthly", nextOn: "2026-05-21", active: false)
        let far = RecurringItem(id: "f", name: "Seguro", amountCents: 1, currency: "DOP", category: "Servicios", accountId: nil, type: "expense", frequency: "yearly", nextOn: "2026-09-01", active: true)
        #expect(data(recurring: [pay, paused, far]).upcoming(days: 10).isEmpty)
    }

    @Test func budgetLinesShowSpentAndLeft() {
        let lines = data([tx("Super", -3_000, "Alimentación", on: "2026-05-02")], budgets: [BudgetRow(category: "Alimentación", plannedCents: 1_000_000)]).budgetLines()
        #expect(lines.count == 1)
        #expect(lines[0].spent == 3_000)
        #expect(lines[0].left == 7_000)
    }

    @Test func searchFindsMerchantsNewestFirstAndCapsResults() {
        let rows = (1...12).map { tx("Uber", -10, "Transporte", on: "2026-05-\(String(format: "%02d", $0))") } + [tx("Otro", -1, "Otros gastos", on: "2026-05-15")]
        let found = data(rows).search("uber")
        #expect(found.count == 8)
        #expect(found.first?.occurredOn == "2026-05-12")
        #expect(data(rows).search("").isEmpty)
    }
}
