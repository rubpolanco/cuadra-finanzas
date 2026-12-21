import Testing
import Foundation
@testable import Cuadra

/// Characterization: category-dimension outputs for transactions WITHOUT splits. They must not move when splits are
/// counted by part. Synthetic data only.
@Suite(.serialized) @MainActor
struct NoSplitCategoryTests {
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC") ?? .current
        return c
    }
    private func tx(_ merchant: String, _ cents: Int, _ category: String, _ day: String, currency: String = "DOP") -> Tx {
        Tx(id: UUID().uuidString, merchant: merchant, category: category, accountName: "Efectivo", amountCents: cents, currency: currency, occurredOn: day, reviewed: true, tags: nil)
    }
    private let identity: Aggregates.Convert = { amount, _ in amount }
    private var sample: [Tx] {
        [tx("Super", -10000, "Alimentación", "2026-05-02"), tx("Cena", -5000, "Alimentación", "2026-05-03"),
         tx("Casa", -2500, "Hogar", "2026-05-04"), tx("Reembolso", 1000, "Alimentación", "2026-05-05"),
         tx("Abril", -4000, "Alimentación", "2026-04-10")]
    }

    @Test func spentByCategoryRanksExpensesOnly() {
        let list = Aggregates.spentByCategory(sample, convert: identity)
        #expect(list.map(\.name) == ["Alimentación", "Hogar"])
        #expect(list.map(\.value) == [190, 25])
    }

    @Test func spentByCategoryConvertsAndBreaksTiesByName() {
        let items = [tx("A", -300, "Hogar", "2026-05-01", currency: "USD"), tx("B", -600, "Salud", "2026-05-01"), tx("C", -600, "Alimentación", "2026-05-01")]
        let list = Aggregates.spentByCategory(items) { amount, currency in currency == "USD" ? amount * 2 : amount }
        #expect(list.map(\.name) == ["Alimentación", "Hogar", "Salud"])
        #expect(list.map(\.value) == [6, 6, 6])
    }

    @Test func spentInCategoriesCountsTheMonthsExpensesOnly() {
        let value = Aggregates.spent(in: ["Alimentación", "Hogar"], monthPrefix: "2026-05", sample, convert: identity)
        #expect(value == 175)
        #expect(Aggregates.spent(in: ["Salud"], monthPrefix: "2026-05", sample, convert: identity) == 0)
    }

    @Test func askRowsSpendRankAndCompareStayTheSame() {
        var d = AskData()
        d.transactions = sample
        d.now = cal.date(from: DateComponents(year: 2026, month: 5, day: 20, hour: 12)) ?? Date()
        d.calendar = cal
        d.budgets = [BudgetRow(category: "Alimentación", plannedCents: 20000)]
        let month = AskMath.range(.thisMonth, now: d.now, calendar: cal)!
        let rows = AskMath.rows(d, month)
        #expect(rows.count == 4)
        #expect(AskMath.spentCents(rows, d) == 17500)
        #expect(AskMath.incomeCents(rows, d) == 1000)
        #expect(AskMath.ranked(rows, by: \.category, d).map(\.cents) == [15000, 2500])
        let food = AskMath.rows(d, month, category: "Alimentación")
        #expect(food.count == 3)
        #expect(AskMath.netSpentCents(food, d) == 14000)
        let cmp = AskMath.compare(.thisMonth, category: "Alimentación", d)
        #expect(cmp?.current == 14000)
        #expect(cmp?.previous == 4000)
        #expect(AskMath.budget(d)?.first?.spentCents == 15000)
    }

    @Test func chatSpendingWithACategoryFilterIsUnchanged() {
        let now = Fmt.day.date(from: "2026-05-20")!
        let items = [tx("Super", -10000, "Alimentación", "2026-05-02"), tx("Casa", -2500, "Hogar", "2026-05-04"), tx("Reembolso", 1000, "Alimentación", "2026-05-05")]
        let chat = ChatData(transactions: items, accounts: [], budgets: [], recurring: [], debts: [], now: now) { amount, _ in amount }
        let s = chat.spending(period: "month", category: "alimentación")
        #expect(s.spent == 100)
        #expect(s.income == 10)
        #expect(s.count == 2)
        #expect(s.top.count == 1)
    }
}
