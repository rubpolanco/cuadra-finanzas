import Testing
import Foundation
@testable import Cuadra

/// Synthetic data only. Every figure is whole cents in the base currency (DOP here).
@Suite(.serialized)
struct AskMathTests {
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC") ?? .current
        return c
    }
    private func at(_ year: Int, _ month: Int, _ day: Int) -> Date {
        cal.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date()
    }
    private func tx(_ merchant: String, _ cents: Int, _ category: String, _ day: String, currency: String = "DOP") -> Tx {
        Tx(id: UUID().uuidString, merchant: merchant, category: category, accountName: "Efectivo", amountCents: cents, currency: currency, occurredOn: day, reviewed: true, tags: nil)
    }
    private let rates: [String: Double] = ["DOP": 1, "USD": 60.5]
    private func data(_ txs: [Tx] = [], now: Date? = nil, missing: Set<String> = []) -> AskData {
        var d = AskData()
        d.transactions = txs
        d.now = now ?? at(2026, 5, 20)
        d.calendar = cal
        d.missingRates = missing
        let table = rates
        d.convert = { amount, currency in amount * (table[currency] ?? 1) }
        return d
    }

    // MARK: Ranges

    @Test func monthRangesCoverWholeMonths() {
        let now = at(2026, 5, 20)
        #expect(AskMath.range(.thisMonth, now: now, calendar: cal) == AskRange(from: "2026-05-01", to: "2026-05-31"))
        #expect(AskMath.range(.lastMonth, now: now, calendar: cal) == AskRange(from: "2026-04-01", to: "2026-04-30"))
        #expect(AskMath.range(.month(year: 2028, month: 2), now: now, calendar: cal) == AskRange(from: "2028-02-01", to: "2028-02-29"))
        #expect(AskMath.range(.month(year: 2026, month: 2), now: now, calendar: cal) == AskRange(from: "2026-02-01", to: "2026-02-28"))
    }

    @Test func lastMonthCrossesTheYear() {
        #expect(AskMath.range(.lastMonth, now: at(2026, 1, 15), calendar: cal) == AskRange(from: "2025-12-01", to: "2025-12-31"))
    }

    @Test func shortSpansEndToday() {
        let now = at(2026, 5, 20)
        #expect(AskMath.range(.today, now: now, calendar: cal) == AskRange(from: "2026-05-20", to: "2026-05-20"))
        #expect(AskMath.range(.week, now: now, calendar: cal) == AskRange(from: "2026-05-14", to: "2026-05-20"))
        #expect(AskMath.range(.days(30), now: now, calendar: cal) == AskRange(from: "2026-04-21", to: "2026-05-20"))
        #expect(AskMath.range(.days(0), now: now, calendar: cal) == AskRange(from: "2026-05-20", to: "2026-05-20"))
        #expect(AskMath.range(.year, now: now, calendar: cal) == AskRange(from: "2026-01-01", to: "2026-12-31"))
    }

    @Test func impossibleMonthsHaveNoRange() {
        #expect(AskMath.range(.month(year: 2026, month: 13), now: at(2026, 5, 20), calendar: cal) == nil)
        #expect(AskMath.range(.month(year: 2026, month: 0), now: at(2026, 5, 20), calendar: cal) == nil)
        #expect(AskMath.range(.month(year: 99, month: 5), now: at(2026, 5, 20), calendar: cal) == nil)
    }

    // MARK: Spending

    @Test func monthBoundariesAreInclusiveAndTimeSuffixIsIgnored() {
        let d = data([tx("A", -100, "Compras", "2026-05-01"), tx("B", -200, "Compras", "2026-05-31T23:59:00"), tx("C", -400, "Compras", "2026-04-30"), tx("D", -800, "Compras", "2026-06-01")])
        let rows = AskMath.rows(d, AskMath.range(.thisMonth, now: d.now, calendar: cal)!)
        #expect(AskMath.spentCents(rows, d) == 300)
    }

    @Test func categoryGroupIncludesItsSubcategories() {
        let d = data([tx("Colmado", -1_000, "Alimentación", "2026-05-02"), tx("Super", -2_000, "Supermercado", "2026-05-03"), tx("Cine", -500, "Entretenimiento", "2026-05-04")])
        let range = AskMath.range(.thisMonth, now: d.now, calendar: cal)!
        #expect(AskMath.spentCents(AskMath.rows(d, range, category: "Alimentación"), d) == 3_000)
        #expect(AskMath.spentCents(AskMath.rows(d, range, category: "Supermercado"), d) == 2_000)
    }

    @Test func merchantMatchIgnoresCaseAndAccents() {
        let d = data([tx("Café Lima", -300, "Café y snacks", "2026-05-02"), tx("Otro", -900, "Compras", "2026-05-02")])
        let range = AskMath.range(.thisMonth, now: d.now, calendar: cal)!
        #expect(AskMath.spentCents(AskMath.rows(d, range, merchant: "cafe lima"), d) == 300)
    }

    @Test func refundsReduceCategorySpendingButNeverBelowZero() {
        let d = data([tx("Tienda", -5_000, "Compras", "2026-05-02"), tx("Tienda", 1_500, "Compras", "2026-05-05")])
        let range = AskMath.range(.thisMonth, now: d.now, calendar: cal)!
        let rows = AskMath.rows(d, range, category: "Compras")
        #expect(AskMath.netSpentCents(rows, d) == 3_500)
        #expect(AskMath.spentCents(rows, d) == 5_000)
        let onlyRefund = data([tx("Tienda", 1_500, "Compras", "2026-05-05")])
        #expect(AskMath.netSpentCents(AskMath.rows(onlyRefund, range, category: "Compras"), onlyRefund) == 0)
    }

    @Test func zeroDataGivesZeroAndNoRanking() {
        let d = data()
        let range = AskMath.range(.thisMonth, now: d.now, calendar: cal)!
        #expect(AskMath.spentCents([], d) == 0)
        #expect(AskMath.ranked(AskMath.rows(d, range), by: \.category, d).isEmpty)
        #expect(AskMath.largestExpense([], d) == nil)
        #expect(AskMath.netWorthCents(d) == 0)
        #expect(AskMath.safeToSpend(d) == nil)
        #expect(AskMath.budget(d) == nil)
    }

    @Test func rankingIsLargestFirstWithNameTiebreak() {
        let d = data([tx("a", -300, "Salud", "2026-05-02"), tx("b", -300, "Compras", "2026-05-02"), tx("c", -900, "Hogar", "2026-05-02"), tx("d", 5_000, "Ingresos", "2026-05-02")])
        let ranked = AskMath.ranked(AskMath.rows(d, AskMath.range(.thisMonth, now: d.now, calendar: cal)!), by: \.category, d)
        #expect(ranked.map(\.name) == ["Hogar", "Compras", "Salud"])
        #expect(ranked.first?.cents == 900)
    }

    @Test func largestExpenseTakesTheLatestOnATie() {
        let d = data([tx("Viejo", -900, "Compras", "2026-05-01"), tx("Nuevo", -900, "Compras", "2026-05-09"), tx("Chico", -100, "Compras", "2026-05-10")])
        let best = AskMath.largestExpense(d.transactions, d)
        #expect(best?.tx.merchant == "Nuevo")
        #expect(best?.cents == 900)
    }

    // MARK: Currency

    @Test func foreignAmountsConvertToBaseCents() {
        let d = data([tx("Amazon", -1_000, "Compras", "2026-05-02", currency: "USD")])
        // 10.00 USD at 60.5 is 605.00 DOP.
        #expect(AskMath.spentCents(d.transactions, d) == 60_500)
    }

    @Test func missingRatesCountOneToOneAndAreReported() {
        let d = data([tx("Shop", -1_000, "Compras", "2026-05-02", currency: "CHF")], missing: ["CHF"])
        #expect(AskMath.spentCents(d.transactions, d) == 1_000)
        #expect(AskMath.missing(d.transactions.map(\.currency), d) == ["CHF"])
        #expect(AskMath.missing(["DOP", "USD"], d).isEmpty)
        let answer = AskEngine.answer(.spending(.thisMonth, category: nil, merchant: nil), d)
        #expect(answer.text.contains("CHF"))
    }

    // MARK: Compare

    @Test func runningMonthIsComparedWithTheSameDaysOfLastMonth() {
        let d = data([
            tx("now", -5_000, "Compras", "2026-05-10"),
            tx("early", -4_000, "Compras", "2026-04-10"),
            tx("late", -9_000, "Compras", "2026-04-25"),
        ])
        let result = AskMath.compare(.thisMonth, d)
        #expect(result?.current == 5_000)
        #expect(result?.previous == 4_000)
        #expect(result?.changePercent == 25)
        #expect(result?.previousRange == AskRange(from: "2026-04-01", to: "2026-04-20"))
    }

    @Test func finishedMonthIsComparedWholeAndZeroPreviousHasNoPercent() {
        let d = data([tx("a", -700, "Compras", "2026-04-10"), tx("b", -900, "Compras", "2026-03-31")])
        let april = AskMath.compare(.lastMonth, d)
        #expect(april?.current == 700 && april?.previous == 900)
        #expect(april?.changePercent == -22)
        let none = AskMath.compare(.month(year: 2026, month: 2), d)
        #expect(none?.current == 0 && none?.previous == 0 && none?.changePercent == nil)
        let fresh = AskMath.compare(.thisMonth, data([tx("x", -100, "Compras", "2026-05-02")]))
        #expect(fresh?.changePercent == nil)
    }

    @Test func dayThirtyOneComparesWithTheShortMonthBefore() {
        let d = data([tx("a", -100, "Compras", "2026-03-31"), tx("b", -300, "Compras", "2026-02-28")], now: at(2026, 3, 31))
        let result = AskMath.compare(.thisMonth, d)
        #expect(result?.previousRange == AskRange(from: "2026-02-01", to: "2026-02-28"))
        #expect(result?.previous == 300)
    }

    // MARK: Budget, balances, safe to spend, goals

    @Test func budgetLineCountsItsSubcategoriesAndGoesNegativeWhenOver() {
        var d = data([tx("a", -1_500, "Supermercado", "2026-05-02"), tx("b", -2_000, "Alimentación", "2026-05-03"), tx("old", -9_000, "Alimentación", "2026-04-03")])
        d.budgets = [BudgetRow(category: "Alimentación", plannedCents: 3_000), BudgetRow(category: "Salud", plannedCents: 0)]
        let lines = AskMath.budget(d)
        #expect(lines?.count == 1)
        #expect(lines?.first?.spentCents == 3_500)
        #expect(lines?.first?.leftCents == -500)
        #expect(AskMath.budget(category: "Supermercado", d)?.count == 1)
        #expect(AskMath.budget(category: "Salud", d) == nil)
    }

    @Test func netWorthIsAccountsMinusDebtsInBase() {
        var d = data()
        d.accounts = [Account(id: "a", name: "A", institution: "B", accountType: "checking", currency: "DOP", balanceCents: 100_000, lastFour: nil, origin: "manual"),
                      Account(id: "b", name: "U", institution: "B", accountType: "savings", currency: "USD", balanceCents: 1_000, lastFour: nil, origin: "manual")]
        d.debts = [Debt(id: "d", name: "Visa", debtType: "credit_card", currency: "DOP", originalCents: 90_000, currentCents: 40_000, apr: 30, minimumCents: 5_000, dueDay: 10, closingDay: nil)]
        #expect(AskMath.accountsCents(d) == 160_500)
        #expect(AskMath.debtsCents(d) == 40_000)
        #expect(AskMath.netWorthCents(d) == 120_500)
        #expect(AskMath.debtMinimumsCents(d) == 5_000)
    }

    @Test func safeToSpendSpreadsOverRemainingDaysAndNeverGoesNegativePerDay() {
        var d = data(now: at(2026, 5, 20))
        d.safe = SafeToSpend.Breakdown(incomeCents: 100_000, spentCents: 20_000, billsCents: 10_000, goalsCents: 0)
        let safe = AskMath.safeToSpend(d)
        #expect(safe?.monthCents == 70_000)
        #expect(safe?.daysLeft == 12)
        #expect(safe?.perDayCents == 5_833)
        d.safe = SafeToSpend.Breakdown(incomeCents: 0, spentCents: 5_000, billsCents: 0, goalsCents: 0)
        #expect(AskMath.safeToSpend(d)?.perDayCents == 0)
        #expect(AskMath.safeToSpend(d)?.monthCents == -5_000)
    }

    @Test func goalPercentRoundsDownSoItNeverShowsDoneEarly() {
        var d = data()
        d.goals = [Goal(id: "g", name: "Viaje", targetCents: 30_000, currentCents: 29_999, currency: "DOP", deadline: nil)]
        let goal = AskMath.goals(d).first
        #expect(goal?.percent == 99)
        #expect(goal?.leftCents == 1)
    }

    // MARK: Engine answers

    @Test func spendingAnswerCarriesTheFigureAndDestination() {
        let d = data([tx("Super", -250_000, "Supermercado", "2026-05-02"), tx("Sueldo", 900_000, "Ingresos", "2026-05-01")])
        let answer = AskEngine.answer(.spending(.thisMonth, category: nil, merchant: nil), d)
        #expect(answer.figures == [250_000])
        #expect(answer.destination == .transactions)
        #expect(answer.understood)
    }

    @Test func emptyPeriodsAnswerWithoutNumbers() {
        let d = data()
        for intent in [AskIntent.spending(.thisMonth, category: nil, merchant: nil), .income(.thisMonth), .biggestCategory(.thisMonth), .largestExpense(.thisMonth), .compare(.thisMonth, category: nil, merchant: nil), .budgetLeft(category: nil), .upcoming(days: 7), .subscriptions, .debts, .netWorth, .balances, .safeToSpend, .goals(name: nil)] {
            let answer = AskEngine.answer(intent, d)
            #expect(answer.figures.isEmpty)
            #expect(answer.understood)
            #expect(answer.destination != nil)
        }
    }

    @Test func biggestCategoryShareIsAWholePercentOfSpending() {
        let d = data([tx("a", -7_500, "Hogar", "2026-05-02"), tx("b", -2_500, "Salud", "2026-05-03")])
        let answer = AskEngine.answer(.biggestCategory(.thisMonth), d)
        #expect(answer.figures == [7_500])
        #expect(answer.text.contains("75"))
    }

    @Test func unknownAnswersWithThreeSuggestionsAndNoFigures() {
        let answer = AskEngine.unknown()
        #expect(!answer.understood)
        #expect(answer.suggestions.count == 3)
        #expect(answer.figures.isEmpty)
        #expect(AskEngine.suggestedQuestions.count >= 3)
    }

    @Test func upcomingListsDueItemsInCents() {
        var d = data(now: at(2026, 5, 20))
        d.recurring = [RecurringItem(id: "r", name: "Internet", amountCents: 250_000, currency: "DOP", category: "Servicios", accountId: nil, type: "expense", frequency: "monthly", nextOn: "2026-05-25", active: true)]
        let answer = AskEngine.answer(.upcoming(days: 10), d)
        #expect(answer.figures.first == 250_000)
        #expect(answer.destination == .calendar)
    }
}
