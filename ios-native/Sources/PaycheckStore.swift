import Foundation

enum PaycheckApplyResult: Equatable {
    case applied
    /// A plan for this pay date is already confirmed (or being confirmed).
    case alreadyConfirmed
    case overAllocated
    case nothingToApply
    case failed
}

/// Why the last plan cannot be taken back.
enum PaycheckUndo: Equatable {
    case available
    case noPlan
    /// Goal contributions have no reverse operation, so a plan that made one stays.
    case hasGoalContributions
    case otherMonth
    /// An envelope plan was changed since, so taking the top-up back would move other edits.
    case envelopeChanged
}

extension Store {
    // MARK: State (local only)

    func reloadPaycheck() { paycheck = activeUid.flatMap { Persistence.loadPaycheck(uid: $0) } ?? PaycheckSettings() }

    private func savePaycheck() {
        guard !isDemo, let uid = activeUid else { return }
        if !Persistence.savePaycheck(paycheck, uid: uid) { storageFailed = true }
    }

    func updatePaycheck(_ change: (inout PaycheckSettings) -> Void) {
        var next = paycheck
        change(&next)
        next = next.sanitized()
        guard next != paycheck else { return }
        paycheck = next
        savePaycheck()
    }

    func mergePaycheck(_ incoming: PaycheckSettings) {
        var next = paycheck
        if next.isDefault { next = incoming.sanitized() } else { next.mergeConfirmed(incoming) }
        guard next != paycheck else { return }
        paycheck = next
        savePaycheck()
    }

    // MARK: Inputs

    private var paycheckConvert: (Int, String) -> Int? { { cents, currency in Store.rates[currency].map { Cents.clamped(Double(cents) * $0) } } }

    /// Paychecks to plan, best first. See `PaycheckPlan.detect`.
    func paycheckCandidates(now: Date = Date(), calendar: Calendar = .current) -> [PaycheckPlan.Paycheck] {
        // A recent income without a recurring definition is not enough evidence to call it a paycheck.
        // Keep the pure detector's fallback for its standalone use, but never surface that guess in the app.
        guard recurringItems.contains(where: { $0.active && $0.type == "income" }) else { return [] }
        return PaycheckPlan.detect(transactions: transactions, recurring: recurringItems, today: now, convert: paycheckConvert, calendar: calendar)
    }

    /// The paycheck the screen and Ask work on: the first one without a confirmed plan, else the first one.
    func paycheckPick(now: Date = Date(), calendar: Calendar = .current) -> PaycheckPlan.Paycheck? {
        let found = paycheckCandidates(now: now, calendar: calendar)
        return found.first { paycheck.confirmed[PaycheckSettings.key($0.date, calendar: calendar)] == nil } ?? found.first
    }

    /// The recurring income that produced a paycheck candidate, when the candidate can be matched safely.
    func paycheckRecurringSource(for check: PaycheckPlan.Paycheck) -> RecurringItem? {
        let folded = AskText.fold(check.name)
        return recurringItems.filter { $0.active && $0.type == "income" }.first { item in
            let name = AskText.fold(item.name)
            let nameMatch = !name.isEmpty && !folded.isEmpty && (name == folded || (name.count >= 4 && folded.count >= 4 && (name.contains(folded) || folded.contains(name))))
            return nameMatch || (item.amountCents == check.cents && item.currency == Money.base)
        }
    }

    /// The paycheck the Home card is about: nothing is confirmed for it and it arrived in the last 3 days or arrives within the next 3.
    func paycheckForCard(now: Date = Date(), calendar: Calendar = .current) -> PaycheckPlan.Paycheck? {
        let today = calendar.startOfDay(for: now)
        let dismissed = PaycheckDismissals.dates(uid: activeUid)
        return paycheckCandidates(now: now, calendar: calendar).first { check in
            guard !dismissed.contains(PaycheckSettings.key(check.date, calendar: calendar)) else { return false }
            guard paycheck.confirmed[PaycheckSettings.key(check.date, calendar: calendar)] == nil else { return false }
            let away = calendar.dateComponents([.day], from: today, to: check.date).day ?? 99
            return check.expected ? away <= 3 : true
        }
    }

    /// Hides one paycheck card without deleting or changing its transaction or recurring income.
    func dismissPaycheckCard(on date: Date, calendar: Calendar = .current) {
        PaycheckDismissals.add(PaycheckSettings.key(date, calendar: calendar), uid: activeUid)
    }

    func paycheckNextDate(after payDate: Date, calendar: Calendar = .current) -> Date {
        PaycheckPlan.nextPayDate(after: payDate, override: paycheck.nextPayOverride.flatMap { CashFlowForecast.day($0, calendar) }, cadence: paycheck.cadence, recurring: recurringItems, convert: paycheckConvert, calendar: calendar)
    }

    func paycheckInput(cents: Int, payDate: Date, now: Date = Date(), calendar: Calendar = .current) -> PaycheckPlan.Input {
        let convert = paycheckConvert
        let monthKey = Fmt.month.string(from: now)
        let lastKey = Fmt.month.string(from: calendar.date(byAdding: .month, value: -1, to: now) ?? now)
        let remaining = PaycheckPlan.envelopeRemaining(budgets: budgets, lastBudgets: lastMonthBudgets, transactions: transactions, monthKey: monthKey, lastMonthKey: lastKey) { [self] in converted($0, from: $1) }
        let monthStart = calendar.dateInterval(of: .month, for: now)?.start ?? now
        var contributed: [String: Int] = [:]
        for goal in goals { if let id = goal.id { contributed[id] = GoalPaceLog.entries(goalId: id).filter { $0.day >= monthStart }.reduce(0) { $0 + $1.cents } } }
        let overrides = CashFlowSettings.overrides()
        let balance = accounts.filter { CashFlowSettings.isCounted($0, overrides: overrides) }.reduce(0) { $0 + (convert($1.balanceCents, $1.currency) ?? 0) }
        return PaycheckPlan.Input(paycheckCents: cents, payDate: payDate, nextPayDate: paycheckNextDate(after: payDate, calendar: calendar), today: now, balanceCents: balance,
                                  recurring: recurringItems, debts: debts, budgets: budgets, envelopeRemainingCents: remaining, goals: goals, goalContributedCents: contributed,
                                  priority: paycheck.priority, excludedEnvelopes: Set(paycheck.excludedEnvelopes), excludedGoals: Set(paycheck.excludedGoals), convert: convert, calendar: calendar)
    }

    func paycheckOutput(for check: PaycheckPlan.Paycheck, cents: Int? = nil, now: Date = Date(), calendar: Calendar = .current) -> PaycheckPlan.Output {
        PaycheckPlan.propose(paycheckInput(cents: cents ?? check.cents, payDate: check.date, now: now, calendar: calendar))
    }

    // MARK: Apply

    /// Confirms a plan. Only existing operations run: the envelope plans go up through `saveBudgets` (one call, so sync and the outbox behave as for any budget edit)
    /// and each goal contribution through `addToGoal`. Bills and debt minimums are only recorded as reserved: nothing is paid and no transaction is made.
    /// The pay date is claimed before the first await, so a second tap or a second call for the same pay date does nothing.
    @discardableResult
    func confirmPaycheckPlan(payDate: Date, nextPayDate: Date, paycheckCents: Int, lines: [PaycheckPlan.Line], now: Date = Date(), calendar: Calendar = .current) async -> PaycheckApplyResult {
        let key = PaycheckSettings.key(payDate, calendar: calendar)
        guard paycheck.confirmed[key] == nil else { return .alreadyConfirmed }
        let used = lines.filter { $0.kind != .unassigned }
        guard used.reduce(0, { $0 + max(0, $1.cents) }) <= max(0, paycheckCents) else { return .overAllocated }
        guard used.contains(where: { $0.cents > 0 }) else { return .nothingToApply }

        var tops: [String: Int] = [:]
        for line in used where line.kind == .envelope && line.cents > 0 && budgets.contains(where: { $0.category == line.targetId }) { tops[line.targetId, default: 0] += line.cents }
        var goalBase: [String: Int] = [:]
        for line in used where line.kind == .goal && line.cents > 0 && goals.contains(where: { $0.id == line.targetId }) { goalBase[line.targetId, default: 0] += line.cents }
        let reserved = used.filter { $0.kind == .bill || $0.kind == .debt }.reduce(0) { $0 + max(0, $1.cents) }
        let month = Fmt.month.string(from: now)
        let record = PaycheckSettings.Confirmed(payDate: key, nextPayDate: PaycheckSettings.key(nextPayDate, calendar: calendar), paycheckCents: max(0, paycheckCents),
                                                confirmedAt: ISO8601DateFormatter().string(from: now), month: month, envelopeCents: tops, reservedCents: reserved)
        updatePaycheck { $0.confirmed[key] = record }

        if !tops.isEmpty {
            let items = budgets.map { (category: $0.category, cents: $0.plannedCents + (tops[$0.category] ?? 0), rollover: $0.rollover ?? false) }
            guard await saveBudgets(month: month, items: items) else {
                updatePaycheck { $0.confirmed[key] = nil }
                return .failed
            }
        }
        var goalCents: [String: Int] = [:]
        for goal in goals {
            guard let id = goal.id, let base = goalBase[id] else { continue }
            // The plan is in the base currency; the goal keeps its own.
            let own = goal.currency == Money.base ? base : Cents.clamped(Double(base) / (Store.rates[goal.currency] ?? 1))
            guard own > 0 else { continue }
            await addToGoal(goal, amount: Double(own) / 100)
            goalCents[id] = own
        }
        if !goalCents.isEmpty { updatePaycheck { $0.confirmed[key]?.goalCents = goalCents } }
        persist()
        return .applied
    }

    // MARK: Undo

    /// Whether the last confirmed plan can be taken back. Top-ups are reversed by lowering the same envelope plans; goal contributions cannot be reversed, so a plan with one stays.
    func paycheckUndoState(now: Date = Date()) -> PaycheckUndo {
        guard let last = paycheck.latestConfirmed else { return .noPlan }
        guard last.goalCents.isEmpty else { return .hasGoalContributions }
        guard last.month == Fmt.month.string(from: now) else { return .otherMonth }
        for (category, cents) in last.envelopeCents where (budgets.first { $0.category == category }?.plannedCents ?? 0) < cents { return .envelopeChanged }
        return .available
    }

    @discardableResult
    func undoPaycheckPlan(now: Date = Date()) async -> Bool {
        guard paycheckUndoState(now: now) == .available, let last = paycheck.latestConfirmed else { return false }
        if !last.envelopeCents.isEmpty {
            let items = budgets.map { (category: $0.category, cents: $0.plannedCents - (last.envelopeCents[$0.category] ?? 0), rollover: $0.rollover ?? false) }
            guard await saveBudgets(month: last.month, items: items) else { return false }
        }
        updatePaycheck { $0.confirmed[last.payDate] = nil }
        persist()
        return true
    }

    // MARK: Forecast note

    /// Bills and minimums set aside by a confirmed plan whose period is running today, for the cash flow notes.
    func paycheckReserved(now: Date = Date(), calendar: Calendar = .current) -> (cents: Int, until: Date)? {
        let today = PaycheckSettings.key(now, calendar: calendar)
        let live = paycheck.confirmed.values.filter { $0.reservedCents > 0 && $0.payDate <= today && today < $0.nextPayDate }
        guard let latest = live.max(by: { $0.payDate < $1.payDate }), let until = CashFlowForecast.day(latest.nextPayDate, calendar) else { return nil }
        return (latest.reservedCents, until)
    }
}
