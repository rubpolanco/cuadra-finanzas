import Foundation

/// Device-local choices for the cash-flow forecast. Not in the backup (it has no settings section), not synced.
enum CashFlowSettings {
    static let accountsKey = "cuadra.cash.accounts"
    static let lowKey = "cuadra.cash.low"
    static let notifyKey = "cuadra.cash.notify"
    /// Everyday money. Savings, investments and credit cards stay out unless the user adds them.
    static let defaultTypes: Set<String> = ["checking", "cash", "wallet"]

    static func isCounted(_ account: Account, overrides: [String: Bool]) -> Bool {
        account.id.flatMap { overrides[$0] } ?? defaultTypes.contains(account.accountType)
    }

    static func overrides(_ defaults: UserDefaults = .standard) -> [String: Bool] {
        defaults.dictionary(forKey: accountsKey) as? [String: Bool] ?? [:]
    }

    /// Stores a choice only when it differs from the account's default, so a type change later still follows the default.
    static func setCounted(_ on: Bool, account: Account, defaults: UserDefaults = .standard) {
        guard let id = account.id else { return }
        var all = overrides(defaults)
        if on == defaultTypes.contains(account.accountType) { all[id] = nil } else { all[id] = on }
        defaults.set(all, forKey: accountsKey)
    }

    /// Balance under which the forecast warns, in base cents. Zero by default; never negative.
    static func lowBalanceCents(_ defaults: UserDefaults = .standard) -> Int { max(0, defaults.integer(forKey: lowKey)) }
    /// What the limit field shows for the saved value, cents included ("10.50"), so the field and the forecast agree.
    static func lowFieldText(_ defaults: UserDefaults = .standard) -> String {
        let cents = lowBalanceCents(defaults)
        return cents == 0 ? "" : QuickAmounts.text(Double(cents) / 100)
    }
    static func setLowBalanceCents(_ cents: Int, _ defaults: UserDefaults = .standard) { defaults.set(max(0, cents), forKey: lowKey) }
    static func notifyEnabled(_ defaults: UserDefaults = .standard) -> Bool { defaults.bool(forKey: notifyKey) }
}

/// Turns store data into a projection: which accounts count, rates, card statements and the goal set-aside.
enum CashFlowPlan {
    struct Output {
        var result: CashFlowForecast.Result
        var counted: [Account]
        /// Not counted because of the user's choice or the account type.
        var notCounted: [Account]
        /// Would count, but their currency has no rate, so they are left out of the start balance.
        var missingRate: [Account]
        var hasData: Bool
    }

    static func compute(accounts: [Account], debts: [Debt], recurring: [RecurringItem], goals: [Goal], transactions: [Tx], overrides: [String: Bool],
                        lowBalanceCents: Int, days: Int = 90, today: Date, calendar: Calendar = .current,
                        rate: @escaping (String) -> Double?, goalContributedCents: (Goal) -> Int = { _ in 0 }) -> Output {
        let convert: (Int, String) -> Int? = { cents, currency in rate(currency).map { Cents.clamped(Double(cents) * $0) } }
        let wanted = accounts.filter { CashFlowSettings.isCounted($0, overrides: overrides) }
        let usable = wanted.filter { rate($0.currency) != nil }
        let start = usable.reduce(0) { $0 + (convert($1.balanceCents, $1.currency) ?? 0) }

        var statements: [String: Int] = [:]
        for debt in debts where debt.debtType == "credit_card" && debt.currentCents > 0 {
            guard let closing = debt.closingDay, let due = debt.dueDay, let cycle = CardCycle.compute(closingDay: closing, dueDay: due, now: today, calendar: calendar),
                  let cardTx = CardCycle.cardTransactions(debtName: debt.name, accountNames: accounts.map(\.name), transactions: transactions) else { continue }
            statements[debt.id ?? debt.name] = CardCycle.statementCents(currentCents: debt.currentCents, transactions: cardTx, lastClosing: cycle.lastClosing, calendar: calendar)
        }

        // Same per-goal math as the Home safe to spend card, so the two never count a goal twice.
        let goalsCents = goals.reduce(0) { sum, goal in
            let toBase = { (cents: Int) in convert(cents, goal.currency) ?? 0 }
            return sum + SafeToSpend.goalNeedCents(targetCents: toBase(goal.targetCents), currentCents: toBase(goal.currentCents), deadline: goal.deadline.flatMap { CashFlowForecast.day($0, calendar) }, contributedThisMonthCents: toBase(goalContributedCents(goal)), now: today, calendar: calendar)
        }

        let counted = Set(usable.map(\.name))
        let pace = CashFlowForecast.dailyPaceCents(history: transactions, recurringNames: recurring.filter(\.active).map(\.name), countedAccountNames: counted, today: today, convert: convert, calendar: calendar)
        let input = CashFlowForecast.Input(startCents: start, today: today, days: days, recurring: recurring, debts: debts, cardStatementCents: statements, goalsCents: goalsCents,
                                           paceCentsPerDay: pace, lowBalanceCents: lowBalanceCents, convert: convert, calendar: calendar)
        let result = CashFlowForecast.project(input)
        return Output(result: result, counted: usable, notCounted: accounts.filter { !CashFlowSettings.isCounted($0, overrides: overrides) },
                      missingRate: wanted.filter { rate($0.currency) == nil }, hasData: !usable.isEmpty || recurring.contains { $0.active } || debts.contains { $0.currentCents > 0 && $0.dueDay != nil })
    }
}

extension CashFlowPlan {
    /// The projection for the current store, with the device settings unless a screen passes its own.
    @MainActor static func current(store: Store, overrides: [String: Bool]? = nil, lowBalanceCents: Int? = nil, days: Int = 90, now: Date = Date()) -> Output {
        let calendar = Calendar.current
        let monthStart = calendar.dateInterval(of: .month, for: now)?.start ?? now
        return compute(accounts: store.accounts, debts: store.debts, recurring: store.recurringItems, goals: store.goals, transactions: store.transactions,
                       overrides: overrides ?? CashFlowSettings.overrides(), lowBalanceCents: lowBalanceCents ?? CashFlowSettings.lowBalanceCents(), days: days, today: now, calendar: calendar,
                       rate: { $0 == Money.base ? 1 : Store.rates[$0] },
                       goalContributedCents: { goal in goal.id.map { id in GoalPaceLog.entries(goalId: id).filter { $0.day >= monthStart }.reduce(0) { $0 + $1.cents } } ?? 0 })
    }
}
