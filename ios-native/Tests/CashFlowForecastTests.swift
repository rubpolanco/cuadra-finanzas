import Foundation
import Testing
@testable import Cuadra

struct CashFlowForecastTests {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    private func d(_ y: Int, _ m: Int, _ day: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: day))! }
    private func s(_ date: Date?) -> String? { date.map { String(format: "%04d-%02d-%02d", cal.component(.year, from: $0), cal.component(.month, from: $0), cal.component(.day, from: $0)) } }
    private let rates: (Int, String) -> Int? = { cents, cur in cur == "USD" ? cents : (cur == "EUR" ? cents * 2 : nil) }
    private func rec(_ name: String, _ cents: Int, _ next: String, _ freq: String = "monthly", income: Bool = false, cur: String = "USD") -> RecurringItem {
        RecurringItem(id: name, name: name, amountCents: cents, currency: cur, category: "x", accountId: nil, type: income ? "income" : "expense", frequency: freq, nextOn: next, active: true)
    }
    private func debt(_ name: String, current: Int = 100_000, min: Int = 5_000, due: Int?, closing: Int? = nil, cur: String = "USD") -> Debt {
        Debt(id: name, name: name, debtType: closing == nil ? "loan" : "credit_card", currency: cur, originalCents: current, currentCents: current, apr: 0, minimumCents: min, dueDay: due, closingDay: closing)
    }
    private func input(start: Int = 100_000, today: Date, days: Int = 90, recurring: [RecurringItem] = [], debts: [Debt] = []) -> CashFlowForecast.Input {
        CashFlowForecast.Input(startCents: start, today: today, days: days, recurring: recurring, debts: debts, convert: rates, calendar: cal)
    }
    private func tx(_ merchant: String, _ cents: Int, _ on: String, account: String = "Main", cur: String = "USD") -> Tx {
        Tx(id: nil, merchant: merchant, category: "x", accountName: account, amountCents: cents, currency: cur, occurredOn: on, reviewed: true)
    }

    @Test func noEventsStaysFlat() {
        let r = CashFlowForecast.project(input(today: d(2027, 1, 10)))
        #expect(r.days.count == 91)
        #expect(r.endCents == 100_000 && r.lowestCents == 100_000 && r.monthEndCents == 100_000)
        #expect(r.firstLowDate == nil && r.firstNegativeDate == nil && r.events.isEmpty)
    }
    @Test func monthEndBillStaysOnLastDay() {
        let r = CashFlowForecast.project(input(today: d(2027, 1, 31), recurring: [rec("Rent", 10_000, "2027-01-31")]))
        #expect(r.events.map { s($0.date)! } == ["2027-01-31", "2027-02-28", "2027-03-31", "2027-04-30"])
        #expect(r.endCents == 100_000 - 40_000)
    }
    @Test func leapDayYearlyReturnsOnLeapYears() {
        let dates = CashFlowForecast.dates(anchor: d(2028, 2, 29), frequency: "yearly", from: d(2028, 1, 1), to: d(2032, 12, 31), cal)
        #expect(dates.map { s($0)! } == ["2028-02-29", "2029-02-28", "2030-02-28", "2031-02-28", "2032-02-29"])
    }
    @Test func leapFebruaryHasTwentyNine() {
        let r = CashFlowForecast.project(input(today: d(2028, 1, 31), recurring: [rec("Rent", 10_000, "2028-01-31")]))
        #expect(s(r.events[1].date) == "2028-02-29")
    }
    @Test func closingDay31CardPaysOnLastDay() {
        let r = CashFlowForecast.project(input(today: d(2027, 1, 31), debts: [debt("Card", due: 31, closing: 31)]))
        #expect(r.events.map { s($0.date)! } == ["2027-01-31", "2027-02-28", "2027-03-31", "2027-04-30"])
        #expect(r.events.allSatisfy { $0.kind == .cardPayment })
    }
    @Test func cardFirstPaymentUsesStatementAndIsMarkedEstimate() {
        var i = input(today: d(2027, 1, 10), debts: [debt("Card", due: 20, closing: 5)])
        i.cardStatementCents = ["Card": 30_000]
        let r = CashFlowForecast.project(i)
        #expect(r.events[0].cents == -30_000 && r.events[0].isEstimate)
        #expect(r.events[1].cents == -5_000 && !r.events[1].isEstimate)
    }
    @Test func debtPaymentNeverExceedsBalance() {
        let r = CashFlowForecast.project(input(today: d(2027, 1, 10), debts: [debt("Loan", current: 3_000, min: 5_000, due: 20)]))
        #expect(r.events.first?.cents == -3_000)
    }
    @Test func weeklyKeepsAllNinetyDaysNotEight() {
        let r = CashFlowForecast.project(input(today: d(2027, 1, 1), recurring: [rec("Gym", 1_000, "2027-01-01", "weekly")]))
        #expect(r.events.count == 13)
    }
    @Test func biweeklyEveryFourteenDays() {
        let r = CashFlowForecast.project(input(today: d(2027, 1, 1), recurring: [rec("Pay", 50_000, "2027-01-01", "biweekly", income: true)]))
        #expect(r.events.count == 7 && s(r.events[1].date) == "2027-01-15")
    }
    @Test func pastDatesAreNotProjectedBackwards() {
        let r = CashFlowForecast.project(input(today: d(2027, 1, 10), recurring: [rec("Old", 1_000, "2026-12-01")]))
        #expect(s(r.events.first?.date) == "2027-02-01")
    }
    @Test func incomeAndExpenseSameDayNetOut() {
        let r = CashFlowForecast.project(input(start: 1_000, today: d(2027, 1, 10), days: 5, recurring: [rec("Pay", 5_000, "2027-01-12", income: true), rec("Rent", 5_000, "2027-01-12")]))
        #expect(r.days[2].balanceCents == 1_000 && r.lowestCents == 1_000)
        #expect(r.events.map(\.kind) == [.income, .bill])
    }
    @Test func negativeCrossingDate() {
        let r = CashFlowForecast.project(input(start: 10_000, today: d(2027, 1, 10), recurring: [rec("Rent", 15_000, "2027-01-15"), rec("Pay", 40_000, "2027-01-25", income: true)]))
        #expect(s(r.firstNegativeDate) == "2027-01-15" && s(r.firstLowDate) == "2027-01-15")
        #expect(r.lowestCents == -5_000 && s(r.lowestDate) == "2027-01-15")
    }
    @Test func thresholdWarnsBeforeZero() {
        var i = input(start: 100_000, today: d(2027, 1, 10), days: 30, recurring: [rec("Rent", 60_000, "2027-01-15")])
        i.lowBalanceCents = 50_000
        let r = CashFlowForecast.project(i)
        #expect(s(r.firstLowDate) == "2027-01-15" && r.firstNegativeDate == nil)
    }
    @Test func startingBelowThresholdWarnsToday() {
        var i = input(start: 100, today: d(2027, 1, 10))
        i.lowBalanceCents = 500
        #expect(s(CashFlowForecast.project(i).firstLowDate) == "2027-01-10")
    }
    @Test func missingRateIsSkippedAndListed() {
        let r = CashFlowForecast.project(input(today: d(2027, 1, 10), recurring: [rec("Foreign", 9_000, "2027-01-15", cur: "XYZ")], debts: [debt("Odd", due: 20, cur: "XYZ")]))
        #expect(r.events.isEmpty && r.skipped == ["Foreign", "Odd"] && r.endCents == 100_000)
    }
    @Test func otherCurrencyIsConverted() {
        let r = CashFlowForecast.project(input(today: d(2027, 1, 10), days: 10, recurring: [rec("Eur", 1_000, "2027-01-15", cur: "EUR")]))
        #expect(r.events.first?.cents == -2_000)
    }
    @Test func paceLowersEachDayExceptToday() {
        var i = input(start: 10_000, today: d(2027, 1, 10), days: 5)
        i.paceCentsPerDay = 100
        let r = CashFlowForecast.project(i)
        #expect(r.days[0].balanceCents == 10_000 && r.days[3].balanceCents == 9_700 && r.endCents == 9_500)
    }
    @Test func paceIsZeroWithoutOrWithSparseHistory() {
        let today = d(2027, 3, 1)
        func pace(_ h: [Tx]) -> Int { CashFlowForecast.dailyPaceCents(history: h, recurringNames: [], countedAccountNames: ["Main"], today: today, convert: rates, calendar: cal) }
        #expect(pace([]) == 0)
        #expect(pace([tx("A", -1_000, "2027-02-20"), tx("B", -1_000, "2027-02-21")]) == 0)
        // Three expenses but all within a few days: too little to read a pace from.
        #expect(pace([tx("A", -1_000, "2027-02-26"), tx("B", -1_000, "2027-02-27"), tx("C", -1_000, "2027-02-28")]) == 0)
    }
    @Test func paceAveragesOverHistorySpanAndSkipsRecurringCardsAndToday() {
        let today = d(2027, 3, 1)
        let h = [tx("Cafe", -10_000, "2027-02-01"), tx("Shop", -20_000, "2027-02-10"), tx("Taxi", -30_000, "2027-02-20"),
                 tx("Netflix", -99_999, "2027-02-15"), tx("Card buy", -99_999, "2027-02-16", account: "Visa"),
                 tx("Today", -99_999, "2027-03-01"), tx("Salary", 500_000, "2027-02-05"), tx("Old", -99_999, "2026-12-01")]
        // Earliest counted is Feb 1, 28 days before Mar 1: 60_000 / 28.
        #expect(CashFlowForecast.dailyPaceCents(history: h, recurringNames: ["Netflix"], countedAccountNames: ["Main"], today: today, convert: rates, calendar: cal) == 2_142)
    }
    @Test func paceSkipsMissingRateCurrency() {
        let h = [tx("A", -1_000, "2027-02-01"), tx("B", -1_000, "2027-02-10"), tx("C", -1_000, "2027-02-12"), tx("Z", -50_000, "2027-02-13", cur: "XYZ")]
        #expect(CashFlowForecast.dailyPaceCents(history: h, recurringNames: [], countedAccountNames: ["Main"], today: d(2027, 3, 1), convert: rates, calendar: cal) == 3_000 / 28)
    }
    @Test func billsAndGoalsMatchSafeToSpendWithoutDoubleCounting() {
        let today = d(2027, 1, 10)
        let recurring = [rec("Rent", 100_000, "2027-01-15"), rec("Pay", 300_000, "2027-01-20", income: true), rec("Early", 7_000, "2027-01-05")]
        let debts = [debt("Loan", current: 500_000, min: 20_000, due: 31)]
        var i = input(today: today, recurring: recurring, debts: debts)
        i.goalsCents = 25_000
        let r = CashFlowForecast.project(i)
        let thisMonth = r.events.filter { $0.date <= d(2027, 1, 31) }
        let calEvents = BillCalendar.events(month: today, recurring: recurring, debts: debts, calendar: cal) { amount, _ in amount }
        let safeBills = SafeToSpend.upcomingBillsCents(calEvents, today: 10)
        let bills = -thisMonth.filter { $0.kind == .bill || $0.kind == .debtMinimum }.reduce(0) { $0 + $1.cents }
        #expect(bills == safeBills)
        #expect(thisMonth.filter { $0.kind == .goal }.count == 1 && thisMonth.first { $0.kind == .goal }?.cents == -25_000)
        #expect(r.monthEndCents == 100_000 - safeBills - 25_000 + 300_000)
    }
}

struct CashFlowVisibleLowestTests {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    private func d(_ y: Int, _ m: Int, _ day: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: day))! }
    private func day(_ n: Int, _ cents: Int) -> CashFlowForecast.Day { .init(date: d(2027, 1, n), balanceCents: cents) }

    @Test func rangeExcludesLaterLow() {
        let days = [day(1, 500), day(2, 300), day(3, 100)]
        let low = CashFlowForecast.lowest(in: days, through: d(2027, 1, 2))
        #expect(low?.balanceCents == 300 && low?.date == d(2027, 1, 2))
    }
    @Test func tieTakesEarliestDay() {
        let days = [day(1, 500), day(2, 200), day(3, 200)]
        #expect(CashFlowForecast.lowest(in: days, through: d(2027, 1, 3))?.date == d(2027, 1, 2))
    }
    @Test func emptyRangeIsNil() {
        #expect(CashFlowForecast.lowest(in: [day(5, 1)], through: d(2027, 1, 4)) == nil)
        #expect(CashFlowForecast.lowest(in: [], through: d(2027, 1, 4)) == nil)
    }
    @Test func lastDayOfMonthIsIncluded() {
        let days = [day(30, 400), day(31, 50)]
        #expect(CashFlowForecast.lowest(in: days, through: d(2027, 1, 31))?.balanceCents == 50)
    }
    @Test func fromBoundIsInclusive() {
        let days = [day(1, 10), day(2, 20)]
        #expect(CashFlowForecast.lowest(in: days, from: d(2027, 1, 2), through: d(2027, 1, 31))?.balanceCents == 20)
    }
}
