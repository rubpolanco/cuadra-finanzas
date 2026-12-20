import Foundation

/// Pure multi debt payoff planner. All money is whole cents (Int), no Double balances, no store, no UI.
///
/// Rounding rule: each month, interest on a balance is `balance * apr / 1200` rounded half up to a whole cent
/// (the same rule as `CardCycle.monthlyInterestCents`), then added to the balance before the payment.
/// The older Double `payoff(balance:apr:monthly:)` does not round; both agree within a month and a few cents (see the tests).
///
/// Simplifications, stated so the screen can say "estimado": minimums stay fixed (card minimums that fall with the balance are not modeled),
/// the rate is constant, every debt is paid at month end, and foreign currencies are converted once with today's rate.
enum DebtPlanner {
    /// 100 years. A plan that is not paid off by then reports `neverPaysOff` instead of looping.
    static let maxMonths = 1200

    enum Strategy: String, CaseIterable, Identifiable {
        /// Smallest balance first.
        case snowball
        /// Highest rate first.
        case avalanche
        /// The order the debts are given in.
        case listed
        var id: String { rawValue }
    }

    struct DebtInput: Equatable, Identifiable {
        let id: String
        let name: String
        let balanceCents: Int
        let apr: Double
        let minimumCents: Int
    }

    struct Step: Equatable {
        let month: Int
        let debtId: String
        let paymentCents: Int
        let interestCents: Int
        /// Balance after this month's interest and payment.
        let balanceCents: Int
    }

    struct MonthTotal: Equatable {
        let month: Int
        let paymentCents: Int
        let interestCents: Int
        let balanceCents: Int
        /// Debts whose balance reached zero this month.
        let clearedIds: [String]
    }

    struct Plan: Equatable {
        /// Per debt, per month. When the plan never pays off only the first 12 months are kept.
        var steps: [Step] = []
        var monthly: [MonthTotal] = []
        /// Total balance at the end of each month; index 0 is the start.
        var balanceByMonth: [Int] = []
        var months = 0
        var totalInterestCents = 0
        var totalPaidCents = 0
        var startBalanceCents = 0
        /// Interest of the first month, and the monthly money available (minimums plus extra), for the warning text.
        var firstMonthInterestCents = 0
        var monthlyPoolCents = 0
        var payoffOrder: [String] = []
        var payoffMonth: [String: Int] = [:]
        /// Not paid off within `maxMonths`: the payment does not cover the interest.
        var neverPaysOff = false
        /// Debts that still had a balance at the cap.
        var remainingIds: [String] = []
        func interestCents(of id: String) -> Int { steps.filter { $0.debtId == id }.reduce(0) { $0 + $1.interestCents } }
    }

    static func monthlyInterest(_ balanceCents: Int, apr: Double) -> Int {
        CardCycle.monthlyInterestCents(balanceCents: balanceCents, apr: apr)
    }

    /// Debts to attack first, as indexes. Fixed at the start; ties break by name, then id, so the order is deterministic.
    static func targetOrder(_ debts: [DebtInput], strategy: Strategy) -> [Int] {
        let idx = Array(debts.indices)
        func tie(_ a: Int, _ b: Int) -> Bool {
            let c = debts[a].name.localizedCaseInsensitiveCompare(debts[b].name)
            return c != .orderedSame ? c == .orderedAscending : debts[a].id < debts[b].id
        }
        switch strategy {
        case .listed: return idx
        case .snowball:
            return idx.sorted { debts[$0].balanceCents != debts[$1].balanceCents ? debts[$0].balanceCents < debts[$1].balanceCents : tie($0, $1) }
        case .avalanche:
            return idx.sorted { debts[$0].apr != debts[$1].apr ? debts[$0].apr > debts[$1].apr : (debts[$0].balanceCents != debts[$1].balanceCents ? debts[$0].balanceCents < debts[$1].balanceCents : tie($0, $1)) }
        }
    }

    /// Month by month simulation.
    /// With `rollover` the money available each month is the sum of the minimums plus `extraCents`; every debt gets its minimum
    /// (never more than it owes) and what is left goes to the target debt, then the next, so a cleared debt's minimum is freed for the rest.
    /// Without `rollover` every debt just gets its own minimum and `extraCents` is ignored: the "minimums only" baseline.
    static func plan(_ debts: [DebtInput], extraCents: Int = 0, strategy: Strategy, rollover: Bool = true) -> Plan {
        let live = debts.filter { $0.balanceCents > 0 }.map {
            DebtInput(id: $0.id, name: $0.name, balanceCents: min($0.balanceCents, 1_000_000_000_000_000), apr: max(0, $0.apr.isFinite ? $0.apr : 0), minimumCents: max(0, $0.minimumCents))
        }
        var plan = Plan()
        guard !live.isEmpty else { plan.balanceByMonth = [0]; return plan }
        var bal = live.map(\.balanceCents)
        let order = targetOrder(live, strategy: strategy)
        let pool = rollover ? live.reduce(0) { $0 + $1.minimumCents } + max(0, extraCents) : live.reduce(0) { $0 + $1.minimumCents }
        plan.startBalanceCents = bal.reduce(0, +)
        plan.monthlyPoolCents = pool
        plan.balanceByMonth = [plan.startBalanceCents]
        var month = 0
        while bal.contains(where: { $0 > 0 }) && month < maxMonths {
            month += 1
            var monthSteps: [Step] = []
            var interest = Array(repeating: 0, count: live.count)
            var pay = Array(repeating: 0, count: live.count)
            for i in live.indices where bal[i] > 0 {
                interest[i] = monthlyInterest(bal[i], apr: live[i].apr)
                bal[i] = min(bal[i] + interest[i], 1_000_000_000_000_000)
                pay[i] = min(live[i].minimumCents, bal[i])
            }
            if month == 1 { plan.firstMonthInterestCents = interest.reduce(0, +) }
            if rollover {
                var left = pool - pay.reduce(0, +)
                for i in order where left > 0 && bal[i] - pay[i] > 0 {
                    let extra = min(left, bal[i] - pay[i])
                    pay[i] += extra; left -= extra
                }
            }
            var cleared: [String] = []
            for i in live.indices where interest[i] > 0 || pay[i] > 0 || bal[i] > 0 {
                let was = bal[i]
                bal[i] -= pay[i]
                if was > 0 { monthSteps.append(Step(month: month, debtId: live[i].id, paymentCents: pay[i], interestCents: interest[i], balanceCents: bal[i])) }
                if was > 0 && bal[i] == 0 { cleared.append(live[i].id); plan.payoffMonth[live[i].id] = month; plan.payoffOrder.append(live[i].id) }
            }
            let paid = pay.reduce(0, +), charged = interest.reduce(0, +)
            plan.totalPaidCents += paid
            plan.totalInterestCents += charged
            let total = bal.reduce(0, +)
            plan.balanceByMonth.append(total)
            plan.monthly.append(MonthTotal(month: month, paymentCents: paid, interestCents: charged, balanceCents: total, clearedIds: cleared))
            plan.steps.append(contentsOf: monthSteps)
        }
        plan.months = month
        if bal.contains(where: { $0 > 0 }) {
            plan.neverPaysOff = true
            plan.remainingIds = live.indices.filter { bal[$0] > 0 }.map { live[$0].id }
            plan.steps = plan.steps.filter { $0.month <= 12 }
        }
        return plan
    }

    /// What the plan achieves against paying only the minimums on each debt.
    struct Outcome: Equatable {
        var plan: Plan
        var baseline: Plan
        /// nil when the baseline never pays off, so there is nothing to compare with.
        var interestSavedCents: Int? { baseline.neverPaysOff || plan.neverPaysOff ? nil : max(0, baseline.totalInterestCents - plan.totalInterestCents) }
        var monthsSaved: Int? { baseline.neverPaysOff || plan.neverPaysOff ? nil : max(0, baseline.months - plan.months) }
    }

    static func outcome(_ debts: [DebtInput], extraCents: Int, strategy: Strategy) -> Outcome {
        Outcome(plan: plan(debts, extraCents: extraCents, strategy: strategy), baseline: plan(debts, strategy: strategy, rollover: false))
    }

    /// Debts ready for the planner, in whole cents of the base currency, plus the currencies left out for lack of a rate.
    /// `convert` is `Store.converted`: it is linear, so it is applied to cents and the result rounded once.
    static func inputs(from debts: [Debt], base: String, rates: [String: Double], convert: (Double, String) -> Double) -> (inputs: [DebtInput], skipped: [String]) {
        var skipped = Set<String>()
        var out: [DebtInput] = []
        for (i, debt) in debts.enumerated() where debt.currentCents > 0 {
            if debt.currency != base && rates[debt.currency] == nil { skipped.insert(debt.currency); continue }
            let same = debt.currency == base
            out.append(DebtInput(
                id: debt.id ?? "debt\(i)", name: debt.name,
                balanceCents: same ? debt.currentCents : Cents.clamped(convert(Double(debt.currentCents), debt.currency)),
                apr: debt.apr,
                minimumCents: same ? max(0, debt.minimumCents) : max(0, Cents.clamped(convert(Double(debt.minimumCents), debt.currency)))))
        }
        return (out, skipped.sorted())
    }

    /// The date `months` months after `from`. Month 1 is the first payment, one month ahead.
    static func payoffDate(months: Int, from: Date, calendar: Calendar = .current) -> Date? {
        calendar.date(byAdding: .month, value: months, to: from)
    }
}
