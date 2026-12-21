import Foundation

/// Proposes how one paycheck is spread until the next one. Pure: callers pass the clock, the calendar and a converter,
/// so month ends and leap days can be tested. Integer cents in the base currency, no Double anywhere in the split.
///
/// Rules, in this order of the user's priorities (default: bills, debt minimums, envelopes, goals):
/// - Bills and debt minimums due from the pay day up to the day before the next paycheck. A bill due on the next pay day is not counted: that paycheck covers it.
/// - Envelope top-up: the envelope's plan prorated to the period, `ceil(planned * days / daysInMonth)` capped at the plan,
///   minus what is still left in the envelope (never below zero).
/// - Goal share: the goal's monthly need (same math as safe to spend) prorated the same way, capped at the monthly need.
/// Each line takes `min(need, what is left of the paycheck)` in that order, so no line is ever negative and the paycheck is never exceeded.
/// Whatever remains goes to one last "Sin asignar" line, so the lines always add up to the paycheck exactly.
/// A paycheck too small for everything leaves later lines short; each line keeps its `needCents` so the shortfall is visible.
/// Inside a kind, lines go by due date (bills, debts), category name (envelopes) and deadline (goals), then id: the same input gives the same lines.
enum PaycheckPlan {
    enum Cadence: String, Codable, CaseIterable { case weekly, biweekly, semimonthly, monthly }

    enum Kind: String, Codable, CaseIterable { case bill, debt, envelope, goal, unassigned }

    /// Kinds the user can reorder. `unassigned` always comes last.
    static let defaultPriority: [Kind] = [.bill, .debt, .envelope, .goal]

    /// Why a line exists, as data. The screen turns it into a sentence in the user's language.
    enum Reason: Equatable {
        case billDue(Date)
        case debtMinimumDue(Date)
        case cardPaymentDue(Date)
        case envelopePeriod(plannedCents: Int, remainingCents: Int, days: Int)
        case goalShare(monthlyCents: Int, days: Int)
        case remainder
    }

    struct Line: Equatable, Identifiable {
        let id: String
        let kind: Kind
        /// Bill: the forecast event id. Debt: same. Envelope: the category. Goal: the goal id. Unassigned: empty.
        let targetId: String
        let title: String
        /// What the line asks for, before the paycheck ran out.
        let needCents: Int
        let cents: Int
        let reason: Reason
        var shortCents: Int { max(0, needCents - cents) }
    }

    struct Input {
        /// Base currency cents of the paycheck. Below zero counts as zero.
        var paycheckCents: Int
        var payDate: Date
        var nextPayDate: Date
        var today: Date
        /// Sum of the counted accounts in base cents. Shown next to the plan; the split does not depend on it.
        var balanceCents = 0
        var recurring: [RecurringItem] = []
        var debts: [Debt] = []
        var budgets: [BudgetRow] = []
        /// Cents left in each envelope this month (plan plus carry, minus spending), by category.
        var envelopeRemainingCents: [String: Int] = [:]
        var goals: [Goal] = []
        /// Contributed this month, by goal id, in the goal's own currency.
        var goalContributedCents: [String: Int] = [:]
        var priority: [Kind] = PaycheckPlan.defaultPriority
        var excludedEnvelopes: Set<String> = []
        var excludedGoals: Set<String> = []
        /// Base cents for an amount in a currency, or nil when that currency has no rate.
        var convert: (Int, String) -> Int?
        var calendar: Calendar = .current
    }

    struct Output: Equatable {
        var lines: [Line]
        var paycheckCents: Int
        /// First day covered and the last one (the day before the next paycheck).
        var from: Date
        var through: Date
        var days: Int
        var balanceCents: Int
        /// Names left out because their currency has no rate.
        var skipped: [String]
        var allocatedCents: Int { lines.filter { $0.kind != .unassigned }.reduce(0) { $0 + $1.cents } }
        var unassignedCents: Int { lines.first { $0.kind == .unassigned }?.cents ?? 0 }
        var shortfallCents: Int { lines.reduce(0) { $0 + $1.shortCents } }
        /// Bills and debt minimums set aside. Nothing is paid by the app.
        var reservedCents: Int { lines.filter { $0.kind == .bill || $0.kind == .debt }.reduce(0) { $0 + $1.cents } }
        func cents(of kind: Kind) -> Int { lines.filter { $0.kind == kind }.reduce(0) { $0 + $1.cents } }
    }

    // MARK: Proposal

    static func propose(_ input: Input) -> Output {
        let cal = input.calendar
        let paycheck = max(0, input.paycheckCents)
        let from = max(cal.startOfDay(for: input.payDate), cal.startOfDay(for: input.today))
        let minNext = cal.date(byAdding: .day, value: 1, to: from) ?? from
        let nextDay = max(cal.startOfDay(for: input.nextPayDate), minNext)
        let through = cal.date(byAdding: .day, value: -1, to: nextDay) ?? from
        let days = max(1, cal.dateComponents([.day], from: from, to: nextDay).day ?? 1)
        let monthDays = cal.range(of: .day, in: .month, for: from)?.count ?? 30

        // Bills and debt minimums come from the cash flow forecast, so the plan and the forecast never disagree.
        let forecast = CashFlowForecast.project(CashFlowForecast.Input(startCents: 0, today: from, days: max(1, days - 1), recurring: input.recurring.filter { $0.type != "income" }, debts: input.debts, convert: input.convert, calendar: cal))
        var skipped = forecast.skipped
        var bills: [Line] = [], debts: [Line] = []
        for event in forecast.events where event.cents < 0 && event.date < nextDay {
            switch event.kind {
            case .bill: bills.append(Line(id: event.id, kind: .bill, targetId: event.id, title: event.title, needCents: -event.cents, cents: 0, reason: .billDue(event.date)))
            case .debtMinimum: debts.append(Line(id: event.id, kind: .debt, targetId: event.id, title: event.title, needCents: -event.cents, cents: 0, reason: .debtMinimumDue(event.date)))
            case .cardPayment: debts.append(Line(id: event.id, kind: .debt, targetId: event.id, title: event.title, needCents: -event.cents, cents: 0, reason: .cardPaymentDue(event.date)))
            case .income, .goal: continue
            }
        }
        func byDate(_ a: Line, _ b: Line) -> Bool {
            let (x, y) = (date(of: a.reason) ?? .distantPast, date(of: b.reason) ?? .distantPast)
            return x != y ? x < y : a.id < b.id
        }
        bills.sort(by: byDate); debts.sort(by: byDate)

        var envelopes: [Line] = []
        for row in input.budgets.sorted(by: { $0.category < $1.category }) where row.plannedCents > 0 && !input.excludedEnvelopes.contains(row.category) {
            let left = input.envelopeRemainingCents[row.category] ?? row.plannedCents
            let target = min(row.plannedCents, ceilDiv(row.plannedCents, days, monthDays))
            let need = max(0, target - max(0, left))
            guard need > 0 else { continue }
            envelopes.append(Line(id: "env-\(row.category)", kind: .envelope, targetId: row.category, title: row.category, needCents: need, cents: 0, reason: .envelopePeriod(plannedCents: row.plannedCents, remainingCents: left, days: days)))
        }

        var goals: [Line] = []
        let ordered = input.goals.sorted { ($0.deadline ?? "9999-99-99", $0.name, $0.id ?? "") < ($1.deadline ?? "9999-99-99", $1.name, $1.id ?? "") }
        for goal in ordered {
            guard let id = goal.id, !input.excludedGoals.contains(id), goal.targetCents > goal.currentCents else { continue }
            guard let target = input.convert(goal.targetCents, goal.currency), let current = input.convert(goal.currentCents, goal.currency),
                  let done = input.convert(input.goalContributedCents[id] ?? 0, goal.currency) else { skipped.append(goal.name); continue }
            let monthly = SafeToSpend.goalNeedCents(targetCents: target, currentCents: current, deadline: goal.deadline.flatMap { CashFlowForecast.day($0, cal) }, contributedThisMonthCents: done, now: from, calendar: cal)
            let need = min(monthly, ceilDiv(monthly, days, monthDays))
            guard need > 0 else { continue }
            goals.append(Line(id: "goal-\(id)", kind: .goal, targetId: id, title: goal.name, needCents: need, cents: 0, reason: .goalShare(monthlyCents: monthly, days: days)))
        }

        let groups: [Kind: [Line]] = [.bill: bills, .debt: debts, .envelope: envelopes, .goal: goals]
        var left = paycheck
        var out: [Line] = []
        var seenIds = Set<String>()
        for kind in normalized(input.priority) {
            for line in groups[kind] ?? [] {
                let give = min(line.needCents, left)
                left -= give
                // Two recurring items with the same name and no id would share an id; the screen needs unique ones.
                var id = line.id
                while !seenIds.insert(id).inserted { id += "#" }
                out.append(Line(id: id, kind: line.kind, targetId: line.targetId, title: line.title, needCents: line.needCents, cents: give, reason: line.reason))
            }
        }
        out.append(Line(id: "rest", kind: .unassigned, targetId: "", title: "Sin asignar", needCents: 0, cents: left, reason: .remainder))
        return Output(lines: out, paycheckCents: paycheck, from: from, through: through, days: days, balanceCents: input.balanceCents, skipped: Array(Set(skipped)).sorted())
    }

    /// The user's order with repeats and `unassigned` dropped, then any missing kind in the default order.
    static func normalized(_ priority: [Kind]) -> [Kind] {
        var seen = Set<Kind>()
        let kept = priority.filter { defaultPriority.contains($0) && seen.insert($0).inserted }
        return kept + defaultPriority.filter { !seen.contains($0) }
    }

    /// `ceil(value * numerator / denominator)` for positive numbers.
    private static func ceilDiv(_ value: Int, _ numerator: Int, _ denominator: Int) -> Int {
        guard denominator > 0, value > 0, numerator > 0 else { return 0 }
        return (value * numerator + denominator - 1) / denominator
    }

    private static func date(of reason: Reason) -> Date? {
        switch reason {
        case .billDue(let d), .debtMinimumDue(let d), .cardPaymentDue(let d): return d
        default: return nil
        }
    }

    /// What is still free when the lines carry these amounts, in cents. Negative means the paycheck is exceeded.
    static func remainingCents(paycheckCents: Int, lineCents: [Int]) -> Int { max(0, paycheckCents) - lineCents.reduce(0) { $0 + max(0, $1) } }

    // MARK: Envelope remaining

    /// Cents left in each envelope this month: plan plus what rolled over, minus spending. Same formula as the Budgets screen.
    static func envelopeRemaining(budgets: [BudgetRow], lastBudgets: [BudgetRow], transactions: [Tx], monthKey: String, lastMonthKey: String, convert: Aggregates.Convert) -> [String: Int] {
        var out: [String: Int] = [:]
        for row in budgets {
            let aliases = Catalog.budgetCategories(for: row.category)
            func spent(_ prefix: String) -> Double { Aggregates.spent(in: aliases, monthPrefix: prefix, transactions, convert: convert) }
            let base = Double(row.plannedCents) / 100
            let lastPlan = lastBudgets.first { $0.category == row.category }.map { Double($0.plannedCents) / 100 } ?? base
            let carried = BudgetMath.carryIn(rollover: row.rollover ?? false, planned: lastPlan, spentLastMonth: spent(lastMonthKey))
            out[row.category] = Cents.clamped((base + carried - spent(monthKey)) * 100)
        }
        return out
    }

    // MARK: Next pay date

    /// The pay day after `date`. Weekly and biweekly add days. Monthly keeps the day of the month (`anchorDay`, or the day of `date`),
    /// held to the last day of short months and never drifting. Semimonthly pays on the 15th and the last day of the month.
    static func next(after date: Date, cadence: Cadence, anchorDay: Int? = nil, calendar cal: Calendar = .current) -> Date {
        let day = cal.startOfDay(for: date)
        func clamped(_ monthOffset: Int, _ wanted: Int) -> Date {
            let first = cal.date(from: cal.dateComponents([.year, .month], from: day)) ?? day
            guard let month = cal.date(byAdding: .month, value: monthOffset, to: first), let length = cal.range(of: .day, in: .month, for: month)?.count else { return day }
            var parts = cal.dateComponents([.year, .month], from: month)
            parts.day = min(max(1, wanted), length)
            return cal.date(from: parts) ?? day
        }
        switch cadence {
        case .weekly: return cal.date(byAdding: .day, value: 7, to: day) ?? day
        case .biweekly: return cal.date(byAdding: .day, value: 14, to: day) ?? day
        case .monthly: return clamped(1, anchorDay ?? cal.component(.day, from: day))
        case .semimonthly:
            let number = cal.component(.day, from: day)
            let last = clamped(0, 31)
            if number < 15 { return clamped(0, 15) }
            if day < last { return last }
            return clamped(1, 15)
        }
    }

    /// The main income: the active income item with the largest amount in the base currency. Ties go to the name, then the id.
    static func mainIncome(_ items: [RecurringItem], convert: (Int, String) -> Int?) -> RecurringItem? {
        items.filter { $0.active && $0.type == "income" }
            .compactMap { item in convert(abs(item.amountCents), item.currency).map { (item, $0) } }
            .max { a, b in a.1 != b.1 ? a.1 < b.1 : (a.0.name, a.0.id ?? "") > (b.0.name, b.0.id ?? "") }?.0
    }

    /// Next pay day after `payDate`: the user's date when it is later, else the chosen cadence, else the schedule of the main recurring income, else monthly.
    static func nextPayDate(after payDate: Date, override: Date?, cadence: Cadence?, recurring: [RecurringItem], convert: (Int, String) -> Int?, calendar cal: Calendar = .current) -> Date {
        let pay = cal.startOfDay(for: payDate)
        if let override, cal.startOfDay(for: override) > pay { return cal.startOfDay(for: override) }
        if let cadence { return next(after: pay, cadence: cadence, calendar: cal) }
        if let item = mainIncome(recurring, convert: convert), let anchor = CashFlowForecast.day(item.nextOn, cal),
           let from = cal.date(byAdding: .day, value: 1, to: pay), let to = cal.date(byAdding: .day, value: 400, to: pay),
           let hit = CashFlowForecast.dates(anchor: anchor, frequency: item.frequency, from: from, to: to, cal).first { return hit }
        return next(after: pay, cadence: .monthly, calendar: cal)
    }

    // MARK: Which paycheck

    struct Paycheck: Equatable {
        let cents: Int
        let date: Date
        /// True for a recurring income still to come; false for one already added as a transaction.
        let expected: Bool
        let name: String
    }

    /// Paychecks the planner can work with, best first: income added in the last `recentDays` days (newest first), then recurring income due in the next `lookaheadDays` days.
    /// With recurring income known, an added income must match one by name or by amount; without it, the largest added income counts.
    static func detect(transactions: [Tx], recurring: [RecurringItem], today: Date, recentDays: Int = 3, lookaheadDays: Int = 45, convert: (Int, String) -> Int?, calendar cal: Calendar = .current) -> [Paycheck] {
        let start = cal.startOfDay(for: today)
        guard let since = cal.date(byAdding: .day, value: -recentDays, to: start), let until = cal.date(byAdding: .day, value: lookaheadDays, to: start) else { return [] }
        let incomes = recurring.filter { $0.active && $0.type == "income" }
        var received: [Paycheck] = []
        for tx in transactions where tx.amountCents > 0 {
            guard let date = CashFlowForecast.day(tx.occurredOn, cal), date >= since, date <= start, let cents = convert(tx.amountCents, tx.currency) else { continue }
            if !incomes.isEmpty {
                let merchant = AskText.fold(tx.merchant)
                let known = incomes.contains { item in
                    let name = AskText.fold(item.name)
                    return (!name.isEmpty && !merchant.isEmpty && (name == merchant || (name.count >= 4 && merchant.count >= 4 && (name.contains(merchant) || merchant.contains(name)))))
                        || (item.amountCents == tx.amountCents && item.currency == tx.currency)
                }
                if !known { continue }
            }
            received.append(Paycheck(cents: cents, date: date, expected: false, name: tx.merchant))
        }
        received.sort { $0.date != $1.date ? $0.date > $1.date : ($0.cents != $1.cents ? $0.cents > $1.cents : $0.name < $1.name) }
        if incomes.isEmpty, let top = received.max(by: { $0.cents != $1.cents ? $0.cents < $1.cents : $0.date < $1.date }) { received = [top] }

        var expected: [Paycheck] = []
        for item in incomes {
            guard let anchor = CashFlowForecast.day(item.nextOn, cal), let cents = convert(abs(item.amountCents), item.currency) else { continue }
            guard let date = CashFlowForecast.dates(anchor: anchor, frequency: item.frequency, from: start, to: until, cal).first else { continue }
            if received.contains(where: { $0.date == date }) { continue }
            expected.append(Paycheck(cents: cents, date: date, expected: true, name: item.name))
        }
        expected.sort { $0.date != $1.date ? $0.date < $1.date : ($0.cents != $1.cents ? $0.cents > $1.cents : $0.name < $1.name) }
        return received + expected
    }
}
