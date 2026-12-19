import Testing
import Foundation
@testable import Cuadra

/// Synthetic data only.
@Suite(.serialized) @MainActor
struct CoachTests {
    private let now = Fmt.day.date(from: "2026-05-20")!
    private let id: Aggregates.Convert = { amount, _ in amount }

    private func tx(_ merchant: String, _ amount: Double, _ category: String, on day: String) -> Tx {
        Tx(id: UUID().uuidString, merchant: merchant, category: category, accountName: "Efectivo", amountCents: Int(amount * 100), currency: "DOP", occurredOn: day, reviewed: true, tags: nil)
    }
    private func tips(_ transactions: [Tx] = [], budgets: [BudgetRow] = [], recurring: [RecurringItem] = [], debts: [Debt] = []) -> [Coach.Tip] {
        Coach.tips(transactions: transactions, budgets: budgets, recurring: recurring, debts: debts, now: now, convert: id)
    }

    @Test func overspentBudgetIsFlaggedWithTheAmountOver() {
        let t = tips([tx("Super", -12_000, "Alimentación", on: "2026-05-10")], budgets: [BudgetRow(category: "Alimentación", plannedCents: 1_000_000)])
        let tip = t.first { $0.kind == .overBudget }
        #expect(tip?.subject == "Alimentación")
        #expect(tip?.amount == 2_000)
    }

    @Test func nearBudgetReportsPercentUsedAndWhatIsLeft() {
        let t = tips([tx("Super", -9_000, "Alimentación", on: "2026-05-10")], budgets: [BudgetRow(category: "Alimentación", plannedCents: 1_000_000)])
        let tip = t.first { $0.kind == .nearBudget }
        #expect(tip?.amount == 90)
        #expect(tip?.extra == 1_000)
    }

    @Test func comfortableBudgetGivesNoBudgetTip() {
        let t = tips([tx("Super", -2_000, "Alimentación", on: "2026-05-10")], budgets: [BudgetRow(category: "Alimentación", plannedCents: 1_000_000)])
        #expect(!t.contains { $0.kind == .overBudget || $0.kind == .nearBudget })
    }

    @Test func billDueInTwoDaysIsAReminder() {
        let item = RecurringItem(id: "r", name: "Internet", amountCents: 250_000, currency: "DOP", category: "Servicios", accountId: nil, type: "expense", frequency: "monthly", nextOn: "2026-05-22", active: true)
        let tip = tips(recurring: [item]).first { $0.kind == .billSoon }
        #expect(tip?.subject == "Internet")
        #expect(tip?.extra == 2)
        #expect(tip?.amount == 2_500)
    }

    @Test func billNextMonthAndPausedBillsAreIgnored() {
        let later = RecurringItem(id: "r", name: "Renta", amountCents: 1, currency: "DOP", category: "Vivienda", accountId: nil, type: "expense", frequency: "monthly", nextOn: "2026-06-01", active: true)
        let paused = RecurringItem(id: "p", name: "Gym", amountCents: 1, currency: "DOP", category: "Salud", accountId: nil, type: "expense", frequency: "monthly", nextOn: "2026-05-21", active: false)
        #expect(!tips(recurring: [later, paused]).contains { $0.kind == .billSoon })
    }

    @Test func spendingJumpComparedWithLastMonth() {
        let t = tips([
            tx("Cine", -1_000, "Entretenimiento", on: "2026-04-12"),
            tx("Cine", -3_000, "Entretenimiento", on: "2026-05-12"),
        ])
        let tip = t.first { $0.kind == .spendingUp }
        #expect(tip?.subject == "Entretenimiento")
        #expect(tip?.amount == 200)
        #expect(tip?.extra == 2_000)
    }

    @Test func lowSavingsRateNeedsIncomeAndTenDays() {
        let t = tips([tx("Sueldo", 10_000, "Ingresos", on: "2026-05-02"), tx("Todo", -9_500, "Alimentación", on: "2026-05-03")])
        #expect(t.contains { $0.kind == .lowSavings })
        let early = Coach.tips(transactions: [tx("Sueldo", 10_000, "Ingresos", on: "2026-05-02"), tx("Todo", -9_500, "Alimentación", on: "2026-05-03")], budgets: [], recurring: [], debts: [], now: Fmt.day.date(from: "2026-05-05")!, convert: id)
        #expect(!early.contains { $0.kind == .lowSavings })
    }

    @Test func goodSavingsRateIsPraised() {
        let t = tips([tx("Sueldo", 10_000, "Ingresos", on: "2026-05-02"), tx("Super", -5_000, "Alimentación", on: "2026-05-03")])
        let tip = t.first { $0.kind == .goodSavings }
        #expect(tip?.amount == 50)
        #expect(tip?.extra == 5_000)
    }

    @Test func costlyDebtGetsAnInterestTip() {
        let debt = Debt(id: "d", name: "Visa", debtType: "credit_card", currency: "DOP", originalCents: 5_000_000, currentCents: 4_800_000, apr: 48, minimumCents: 200_000, dueDay: 28, closingDay: nil)
        let tip = tips(debts: [debt]).first { $0.kind == .debtRate }
        #expect(tip?.extra == 48)
        #expect(tip?.amount == 1_920)
    }

    @Test func mostUrgentTipsComeFirst() {
        let t = tips([tx("Super", -12_000, "Alimentación", on: "2026-05-10"), tx("Sueldo", 100_000, "Ingresos", on: "2026-05-02")], budgets: [BudgetRow(category: "Alimentación", plannedCents: 1_000_000)])
        #expect(t.first?.kind == .overBudget)
    }

    @Test func rewriteMustKeepTheSameNumbers() {
        let source = "Llevas RD$2,000.00 sobre el plan."
        #expect(CoachAI.numbersPreserved(source: source, rewritten: "Te pasaste por RD$2,000.00 este mes."))
        #expect(!CoachAI.numbersPreserved(source: source, rewritten: "Te pasaste por RD$3,000.00 este mes."))
        #expect(!CoachAI.numbersPreserved(source: source, rewritten: "Te pasaste un poco."))
        #expect(!CoachAI.numbersPreserved(source: source, rewritten: ""))
    }
}
