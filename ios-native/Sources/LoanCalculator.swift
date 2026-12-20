import Foundation

/// Amortization for a loan that does not need to exist as a debt. Same rounding rule as `DebtPlanner`.
enum LoanCalculator {
    struct Row: Equatable {
        let month: Int
        let paymentCents: Int
        let interestCents: Int
        let principalCents: Int
        let balanceCents: Int
    }

    struct Schedule: Equatable {
        var principalCents = 0
        /// The regular payment. The last row adjusts to clear the remainder.
        var paymentCents = 0
        var months = 0
        var totalInterestCents = 0
        var totalPaidCents = 0
        var rows: [Row] = []
        /// The payment does not cover the interest, or the loan outlasts 100 years.
        var neverPaysOff = false
    }

    /// Standard annuity payment rounded half up to a cent. 0 percent is the principal split evenly.
    static func payment(principalCents: Int, apr: Double, months: Int) -> Int {
        let p = max(0, min(principalCents, 1_000_000_000_000_000)), n = min(max(1, months), DebtPlanner.maxMonths)
        guard p > 0 else { return 0 }
        let r = max(0, apr.isFinite ? apr : 0) / 1200
        if r == 0 { return Cents.clamped(Double(p) / Double(n)) }
        return Cents.clamped(Double(p) * r / (1 - pow(1 + r, -Double(n))))
    }

    /// Fixed term: the regular payment is computed, the last payment clears what is left.
    static func schedule(principalCents: Int, apr: Double, months: Int) -> Schedule {
        let n = min(max(1, months), DebtPlanner.maxMonths)
        return run(principalCents: principalCents, apr: apr, paymentCents: payment(principalCents: principalCents, apr: apr, months: n), finalMonth: n)
    }

    /// Payment target: pays until the balance is zero. `neverPaysOff` when the payment does not beat the first month's interest.
    static func schedule(principalCents: Int, apr: Double, paymentCents: Int) -> Schedule {
        run(principalCents: principalCents, apr: apr, paymentCents: paymentCents, finalMonth: nil)
    }

    private static func run(principalCents: Int, apr: Double, paymentCents: Int, finalMonth: Int?) -> Schedule {
        let p = max(0, min(principalCents, 1_000_000_000_000_000)), pay = max(0, paymentCents)
        var s = Schedule(principalCents: p, paymentCents: pay)
        guard p > 0 else { return s }
        if finalMonth == nil && pay <= DebtPlanner.monthlyInterest(p, apr: apr) { s.neverPaysOff = true; return s }
        var bal = p, month = 0
        while bal > 0 && month < DebtPlanner.maxMonths {
            month += 1
            let interest = DebtPlanner.monthlyInterest(bal, apr: apr)
            let due = bal + interest
            let paid = month == finalMonth ? due : min(pay, due)
            bal = due - paid
            s.totalInterestCents += interest
            s.totalPaidCents += paid
            s.rows.append(Row(month: month, paymentCents: paid, interestCents: interest, principalCents: paid - interest, balanceCents: bal))
        }
        s.months = month
        if bal > 0 { s.neverPaysOff = true }
        return s
    }
}
