import Foundation
import Testing
@testable import Cuadra

struct PaycheckPlanTests {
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
    private func goal(_ id: String, target: Int, current: Int = 0, deadline: String?, cur: String = "USD") -> Goal {
        Goal(id: id, name: "Meta \(id)", targetCents: target, currentCents: current, currency: cur, deadline: deadline)
    }
    private func input(paycheck: Int, pay: Date, next: Date, recurring: [RecurringItem] = [], debts: [Debt] = [], budgets: [BudgetRow] = [], remaining: [String: Int] = [:], goals: [Goal] = []) -> PaycheckPlan.Input {
        PaycheckPlan.Input(paycheckCents: paycheck, payDate: pay, nextPayDate: next, today: pay, recurring: recurring, debts: debts, budgets: budgets, envelopeRemainingCents: remaining, goals: goals, convert: rates, calendar: cal)
    }

    // MARK: Sum and order

    private struct Generator {
        var state: UInt64
        mutating func next(_ bound: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 33) % UInt64(max(1, bound)))
        }
    }

    @Test func linesAlwaysSumToThePaycheckExactly() {
        var gen = Generator(state: 42)
        let categories = ["Alimentación", "Transporte", "Salud", "Vivienda"]
        for round in 0..<400 {
            let pay = d(2027 + gen.next(3), 1 + gen.next(12), 1 + gen.next(28))
            let next = cal.date(byAdding: .day, value: 1 + gen.next(40), to: pay)!
            let bills = (0..<gen.next(5)).map { rec("Bill\($0)", 1 + gen.next(90_000), s(cal.date(byAdding: .day, value: gen.next(35), to: pay))!, ["weekly", "biweekly", "monthly"][gen.next(3)], cur: ["USD", "EUR", "XXX"][gen.next(3)]) }
            let debts = (0..<gen.next(3)).map { debt("Debt\($0)", current: 1 + gen.next(500_000), min: gen.next(40_000), due: 1 + gen.next(31), closing: gen.next(2) == 0 ? nil : 1 + gen.next(28)) }
            let budgets = categories.prefix(gen.next(5)).map { BudgetRow(category: $0, plannedCents: gen.next(400_000), rollover: nil) }
            let remaining = Dictionary(uniqueKeysWithValues: budgets.map { ($0.category, gen.next(500_000) - 100_000) })
            let goals = (0..<gen.next(3)).map { goal("g\($0)", target: 1 + gen.next(900_000), current: gen.next(100_000), deadline: gen.next(3) == 0 ? nil : s(cal.date(byAdding: .day, value: gen.next(500), to: pay))) }
            var settings = input(paycheck: gen.next(2_000_000) - 50_000, pay: pay, next: next, recurring: bills, debts: debts, budgets: budgets, remaining: remaining, goals: goals)
            var rng = SeededRandom(seed: UInt64(round))
            settings.priority = PaycheckPlan.defaultPriority.shuffled(using: &rng)
            let out = PaycheckPlan.propose(settings)
            #expect(out.lines.reduce(0) { $0 + $1.cents } == max(0, settings.paycheckCents))
            #expect(out.lines.allSatisfy { $0.cents >= 0 && $0.cents <= max($0.needCents, $0.kind == .unassigned ? Int.max : 0) })
            #expect(Set(out.lines.map(\.id)).count == out.lines.count)
            #expect(out.lines.last?.kind == .unassigned)
            #expect(out.allocatedCents + out.unassignedCents == out.paycheckCents)
        }
    }

    private struct SeededRandom: RandomNumberGenerator {
        var state: UInt64
        init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
        mutating func next() -> UInt64 {
            state = state &+ 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
    }

    @Test func billsDebtsEnvelopesThenGoalsByDefault() {
        let i = input(paycheck: 500_000, pay: d(2027, 1, 1), next: d(2027, 2, 1), recurring: [rec("Renta", 100_000, "2027-01-05")], debts: [debt("Banco", due: 10)],
                      budgets: [BudgetRow(category: "Salud", plannedCents: 30_000, rollover: nil)], remaining: ["Salud": 0], goals: [goal("g", target: 600_000, deadline: "2027-12-31")])
        let out = PaycheckPlan.propose(i)
        #expect(out.lines.map(\.kind) == [.bill, .debt, .envelope, .goal, .unassigned])
        #expect(out.lines[0].cents == 100_000 && out.lines[1].cents == 5_000)
        #expect(out.shortfallCents == 0)
        #expect(out.reservedCents == 105_000)
    }

    @Test func userPriorityMovesGoalsAhead() {
        var i = input(paycheck: 10_000, pay: d(2027, 1, 1), next: d(2027, 2, 1), recurring: [rec("Renta", 100_000, "2027-01-05")], goals: [goal("g", target: 8_000, deadline: "2027-01-31")])
        i.priority = [.goal, .bill, .debt, .envelope]
        let out = PaycheckPlan.propose(i)
        #expect(out.lines.map(\.kind) == [.goal, .bill, .unassigned])
        #expect(out.lines[0].cents == 10_000 - out.lines[1].cents && out.lines[0].cents == out.lines[0].needCents)
        // A missing kind is appended in the default order, a repeat is dropped.
        #expect(PaycheckPlan.normalized([.goal, .goal, .unassigned]) == [.goal, .bill, .debt, .envelope])
    }

    @Test func aSmallPaycheckKeepsPriorityAndShowsTheShortfall() {
        let i = input(paycheck: 6_000, pay: d(2027, 1, 1), next: d(2027, 2, 1), recurring: [rec("Renta", 10_000, "2027-01-02"), rec("Luz", 3_000, "2027-01-20")], debts: [debt("Banco", due: 15)])
        let out = PaycheckPlan.propose(i)
        #expect(out.lines.map(\.title) == ["Renta", "Luz", "Banco", "Sin asignar"])
        #expect(out.lines.map(\.cents) == [6_000, 0, 0, 0])
        #expect(out.shortfallCents == 4_000 + 5_000 + 3_000)
        #expect(out.unassignedCents == 0)
    }

    @Test func zeroOrNegativePaycheckAllocatesNothing() {
        for pay in [0, -500] {
            let out = PaycheckPlan.propose(input(paycheck: pay, pay: d(2027, 1, 1), next: d(2027, 2, 1), recurring: [rec("Renta", 10_000, "2027-01-02")]))
            #expect(out.lines.allSatisfy { $0.cents == 0 })
            #expect(out.paycheckCents == 0 && out.lines.reduce(0) { $0 + $1.cents } == 0)
        }
    }

    @Test func noEnvelopesNoEnvelopeLines() {
        let none = PaycheckPlan.propose(input(paycheck: 50_000, pay: d(2027, 1, 1), next: d(2027, 2, 1)))
        #expect(none.lines.map(\.kind) == [.unassigned] && none.unassignedCents == 50_000)
        let zero = PaycheckPlan.propose(input(paycheck: 50_000, pay: d(2027, 1, 1), next: d(2027, 2, 1), budgets: [BudgetRow(category: "Salud", plannedCents: 0, rollover: nil)]))
        #expect(zero.lines.map(\.kind) == [.unassigned])
    }

    // MARK: Windows

    @Test func theDayBeforeTheNextPaycheckCountsAndTheDayOfDoesNot() {
        let items = [rec("Antes", 1_000, "2027-01-14"), rec("Mismo dia", 2_000, "2027-01-15"), rec("Inicio", 4_000, "2027-01-01"), rec("Despues", 8_000, "2027-01-16")]
        let out = PaycheckPlan.propose(input(paycheck: 100_000, pay: d(2027, 1, 1), next: d(2027, 1, 15), recurring: items))
        #expect(out.lines.filter { $0.kind == .bill }.map(\.title) == ["Inicio", "Antes"])
        #expect(s(out.through) == "2027-01-14" && out.days == 14)
    }

    @Test func aWeeklyBillCountsOncePerOccurrenceInsideTheWindow() {
        let out = PaycheckPlan.propose(input(paycheck: 100_000, pay: d(2027, 1, 1), next: d(2027, 1, 15), recurring: [rec("Gym", 1_000, "2027-01-03", "weekly")]))
        let bills = out.lines.filter { $0.kind == .bill }
        #expect(bills.count == 2)
        #expect(Set(bills.map(\.id)).count == 2)
    }

    @Test func aPaycheckInTheFutureStartsOnItsOwnDay() {
        var i = input(paycheck: 100_000, pay: d(2027, 1, 20), next: d(2027, 2, 20), recurring: [rec("Antes", 1_000, "2027-01-10", "yearly"), rec("Dentro", 2_000, "2027-01-25")])
        i.today = d(2027, 1, 5)
        let out = PaycheckPlan.propose(i)
        #expect(s(out.from) == "2027-01-20")
        #expect(out.lines.filter { $0.kind == .bill }.map(\.title) == ["Dentro"])
    }

    @Test func leapFebruaryWindowHasTwentyNineDays() {
        let out = PaycheckPlan.propose(input(paycheck: 100_000, pay: d(2028, 2, 1), next: d(2028, 3, 1)))
        #expect(out.days == 29)
        #expect(s(out.through) == "2028-02-29")
    }

    @Test func envelopeTopUpIsProratedAndCapped() {
        let budgets = [BudgetRow(category: "Salud", plannedCents: 30_000, rollover: nil)]
        // 10 of 30 days, nothing left: a third of the plan.
        let third = PaycheckPlan.propose(input(paycheck: 100_000, pay: d(2027, 4, 1), next: d(2027, 4, 11), budgets: budgets, remaining: ["Salud": 0]))
        #expect(third.lines.first { $0.kind == .envelope }?.needCents == 10_000)
        // Enough left: no line.
        let funded = PaycheckPlan.propose(input(paycheck: 100_000, pay: d(2027, 4, 1), next: d(2027, 4, 11), budgets: budgets, remaining: ["Salud": 10_000]))
        #expect(funded.lines.contains { $0.kind == .envelope } == false)
        // Overspent counts as empty, a long period never asks for more than the plan.
        let long = PaycheckPlan.propose(input(paycheck: 100_000, pay: d(2027, 4, 1), next: d(2027, 6, 1), budgets: budgets, remaining: ["Salud": -5_000]))
        #expect(long.lines.first { $0.kind == .envelope }?.needCents == 30_000)
    }

    @Test func goalShareIsProratedFromTheMonthlyNeed() {
        let g = goal("g", target: 120_000, deadline: "2027-06-30")
        let out = PaycheckPlan.propose(input(paycheck: 100_000, pay: d(2027, 1, 1), next: d(2027, 1, 16), goals: [g]))
        #expect(out.lines.first { $0.kind == .goal }?.needCents == (20_000 * 15 + 30) / 31)
        let noDeadline = PaycheckPlan.propose(input(paycheck: 100_000, pay: d(2027, 1, 1), next: d(2027, 1, 16), goals: [goal("h", target: 120_000, deadline: nil)]))
        #expect(noDeadline.lines.contains { $0.kind == .goal } == false)
    }

    @Test func exclusionsRemoveEnvelopesAndGoals() {
        var i = input(paycheck: 100_000, pay: d(2027, 4, 1), next: d(2027, 5, 1), budgets: [BudgetRow(category: "Salud", plannedCents: 30_000, rollover: nil)], remaining: ["Salud": 0], goals: [goal("g", target: 120_000, deadline: "2027-12-31")])
        #expect(PaycheckPlan.propose(i).lines.map(\.kind) == [.envelope, .goal, .unassigned])
        i.excludedEnvelopes = ["Salud"]; i.excludedGoals = ["g"]
        #expect(PaycheckPlan.propose(i).lines.map(\.kind) == [.unassigned])
    }

    // MARK: Currency

    @Test func foreignBillsConvertAndMissingRatesAreListedAndLeftOut() {
        let items = [rec("Euro", 1_000, "2027-01-03", cur: "EUR"), rec("Raro", 9_999, "2027-01-04", cur: "XXX")]
        let out = PaycheckPlan.propose(input(paycheck: 100_000, pay: d(2027, 1, 1), next: d(2027, 2, 1), recurring: items, goals: [goal("g", target: 100_000, deadline: "2027-06-30", cur: "XXX")]))
        #expect(out.lines.first { $0.title == "Euro" }?.needCents == 2_000)
        #expect(out.lines.contains { $0.title == "Raro" } == false)
        #expect(out.skipped.sorted() == ["Meta g", "Raro"])
    }

    // MARK: Determinism

    @Test func theSameInputGivesTheSameLines() {
        let i = input(paycheck: 123_457, pay: d(2027, 3, 31), next: d(2027, 4, 30), recurring: [rec("A", 1_001, "2027-03-31"), rec("B", 1_001, "2027-04-02", "weekly")], debts: [debt("D", due: 31, closing: 28)],
                      budgets: [BudgetRow(category: "Salud", plannedCents: 33_333, rollover: nil), BudgetRow(category: "Hogar", plannedCents: 33_333, rollover: nil)], goals: [goal("g", target: 99_999, deadline: "2027-12-31")])
        #expect(PaycheckPlan.propose(i) == PaycheckPlan.propose(i))
    }

    // MARK: Cadence

    @Test func nextPayDateForEachCadenceAcrossMonthEndsAndLeapYears() {
        func next(_ date: Date, _ cadence: PaycheckPlan.Cadence, anchor: Int? = nil) -> String { s(PaycheckPlan.next(after: date, cadence: cadence, anchorDay: anchor, calendar: cal))! }
        #expect(next(d(2028, 2, 28), .weekly) == "2028-03-06")
        #expect(next(d(2027, 2, 28), .weekly) == "2027-03-07")
        #expect(next(d(2027, 12, 25), .biweekly) == "2028-01-08")
        #expect(next(d(2028, 2, 15), .biweekly) == "2028-02-29")
        #expect(next(d(2028, 1, 31), .monthly) == "2028-02-29")
        #expect(next(d(2027, 1, 31), .monthly) == "2027-02-28")
        #expect(next(d(2028, 2, 29), .monthly, anchor: 31) == "2028-03-31")
        #expect(next(d(2027, 12, 31), .monthly) == "2028-01-31")
        #expect(next(d(2027, 5, 31), .monthly) == "2027-06-30")
        #expect(next(d(2027, 1, 10), .semimonthly) == "2027-01-15")
        #expect(next(d(2027, 1, 15), .semimonthly) == "2027-01-31")
        #expect(next(d(2027, 1, 31), .semimonthly) == "2027-02-15")
        #expect(next(d(2028, 2, 15), .semimonthly) == "2028-02-29")
        #expect(next(d(2028, 2, 29), .semimonthly) == "2028-03-15")
        #expect(next(d(2027, 2, 15), .semimonthly) == "2027-02-28")
        #expect(next(d(2027, 12, 31), .semimonthly) == "2028-01-15")
    }

    @Test func nextPayDateSourcesInOrder() {
        let pay = d(2027, 1, 1)
        let income = [rec("Sueldo", 500_000, "2027-01-01", "biweekly", income: true), rec("Extra", 10_000, "2027-01-08", income: true)]
        func resolve(override: Date? = nil, cadence: PaycheckPlan.Cadence? = nil, items: [RecurringItem] = income) -> String { s(PaycheckPlan.nextPayDate(after: pay, override: override, cadence: cadence, recurring: items, convert: rates, calendar: cal))! }
        #expect(resolve() == "2027-01-15")
        #expect(resolve(cadence: .weekly) == "2027-01-08")
        #expect(resolve(override: d(2027, 1, 20), cadence: .weekly) == "2027-01-20")
        // An override that is not after the pay day is ignored.
        #expect(resolve(override: d(2027, 1, 1)) == "2027-01-15")
        #expect(resolve(items: []) == "2027-02-01")
        #expect(PaycheckPlan.mainIncome(income, convert: rates)?.name == "Sueldo")
    }

    // MARK: Detection

    private func tx(_ merchant: String, _ cents: Int, _ on: String, cur: String = "USD") -> Tx {
        Tx(id: nil, merchant: merchant, category: "Ingresos", accountName: "Main", amountCents: cents, currency: cur, occurredOn: on, reviewed: true)
    }

    @Test func detectsARecentIncomeAndTheNextExpectedOne() {
        let income = [rec("Sueldo Acme", 500_000, "2027-01-15", income: true)]
        let found = PaycheckPlan.detect(transactions: [tx("Sueldo Acme", 500_000, "2027-01-14"), tx("Venta", 3_000, "2027-01-14"), tx("Viejo", 500_000, "2027-01-05")], recurring: income, today: d(2027, 1, 15), convert: rates, calendar: cal)
        #expect(found.map(\.expected) == [false, true])
        #expect(found.first?.name == "Sueldo Acme" && found.first?.expected == false && s(found.first?.date) == "2027-01-14")
        // The recurring one for today is still expected, since the received one is dated the day before.
        #expect(found.contains { $0.expected && s($0.date) == "2027-01-15" })
    }

    @Test func anIncomeAlreadyAddedOnTheExpectedDayIsNotListedTwice() {
        let income = [rec("Sueldo", 500_000, "2027-01-15", income: true)]
        let found = PaycheckPlan.detect(transactions: [tx("Sueldo", 500_000, "2027-01-15")], recurring: income, today: d(2027, 1, 15), convert: rates, calendar: cal)
        #expect(found.filter { s($0.date) == "2027-01-15" }.count == 1)
        #expect(found.first?.expected == false)
    }

    @Test func withoutRecurringIncomeTheLargestRecentIncomeCounts() {
        let found = PaycheckPlan.detect(transactions: [tx("Pequeño", 1_000, "2027-01-14"), tx("Grande", 90_000, "2027-01-13")], recurring: [], today: d(2027, 1, 15), convert: rates, calendar: cal)
        #expect(found.map(\.name) == ["Grande"])
        #expect(PaycheckPlan.detect(transactions: [tx("Viejo", 90_000, "2026-12-01")], recurring: [], today: d(2027, 1, 15), convert: rates, calendar: cal).isEmpty)
        #expect(PaycheckPlan.detect(transactions: [], recurring: [], today: d(2027, 1, 15), convert: rates, calendar: cal).isEmpty)
    }

    @Test func envelopeRemainingFollowsTheBudgetScreenFormula() {
        let budgets = [BudgetRow(category: "Salud", plannedCents: 30_000, rollover: true)]
        let last = [BudgetRow(category: "Salud", plannedCents: 20_000, rollover: true)]
        let spendNow = Tx(id: nil, merchant: "Farmacia", category: "Salud", accountName: "x", amountCents: -4_000, currency: "DOP", occurredOn: "2027-05-03", reviewed: true)
        let spendBefore = Tx(id: nil, merchant: "Farmacia", category: "Salud", accountName: "x", amountCents: -5_000, currency: "DOP", occurredOn: "2027-04-03", reviewed: true)
        let out = PaycheckPlan.envelopeRemaining(budgets: budgets, lastBudgets: last, transactions: [spendNow, spendBefore], monthKey: "2027-05", lastMonthKey: "2027-04") { amount, _ in amount }
        #expect(out["Salud"] == 30_000 + 15_000 - 4_000)
    }
}
