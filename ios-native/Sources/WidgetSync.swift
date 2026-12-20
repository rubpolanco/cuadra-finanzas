import Foundation
import WidgetKit

/// Keeps the summary widget in step with the app.
enum WidgetSync {
    struct Bill: Equatable {
        let title: String
        let amount: Double
        let date: Date
    }

    /// Payments due today or later, soonest first, looking this month and the next. Income is not a bill.
    static func upcomingBills(now: Date, limit: Int, recurring: [RecurringItem], debts: [Debt], calendar: Calendar = .current, convert: Aggregates.Convert) -> [Bill] {
        let today = calendar.startOfDay(for: now)
        var found: [Bill] = []
        for offset in 0...1 {
            guard let month = calendar.date(byAdding: .month, value: offset, to: now) else { continue }
            let parts = calendar.dateComponents([.year, .month], from: month)
            let events = BillCalendar.events(month: month, recurring: recurring, debts: debts, calendar: calendar, convert: convert).filter { !$0.isIncome }
            for event in events {
                guard let date = calendar.date(from: DateComponents(year: parts.year, month: parts.month, day: event.day)), date >= today else { continue }
                found.append(Bill(title: event.title, amount: event.amount, date: date))
            }
        }
        return Array(found.sorted { $0.date < $1.date }.prefix(limit))
    }

    static func nextBill(now: Date, recurring: [RecurringItem], debts: [Debt], calendar: Calendar = .current, convert: Aggregates.Convert) -> Bill? {
        upcomingBills(now: now, limit: 1, recurring: recurring, debts: debts, calendar: calendar, convert: convert).first
    }

    /// The goal closest to done that is not done yet.
    static func featuredGoal(_ goals: [Goal]) -> Goal? {
        goals.filter { $0.targetCents > 0 && $0.currentCents < $0.targetCents }.max { $0.progress < $1.progress }
    }

    /// The widget sits on the home and lock screen, so it shows no amounts while private mode or the Face ID lock is on.
    nonisolated static func isHidden(_ defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: "cuadra.private") || defaults.bool(forKey: "cuadra.lock")
    }

    @MainActor static func publish(_ store: Store, now: Date = Date()) {
        guard !store.isDemo, store.isActive else { return }
        let convert: Aggregates.Convert = { store.converted($0, from: $1) }
        let totals = Aggregates.totals(store.transactions, monthPrefix: Fmt.month.string(from: now)) { store.converted($0, from: $1) }
        let available = store.accounts.isEmpty ? store.transactions.reduce(0) { $0 + store.converted($1.amount, from: $1.currency) } : store.accountsTotalBase
        let bills = upcomingBills(now: now, limit: 3, recurring: store.recurringItems, debts: store.debts, convert: convert)
        let bill = bills.first
        let month = Fmt.month.string(from: now)
        let lines = store.budgets.filter { $0.plannedCents > 0 }
        let planned = Double(lines.reduce(0) { $0 + $1.plannedCents }) / 100
        let budgetSpent = lines.reduce(0.0) { $0 + Aggregates.spent(in: Catalog.budgetCategories(for: $1.category), monthPrefix: month, store.transactions, convert: convert) }
        let calendar = Calendar.current
        let allowance = Aggregates.allowance(planned: planned, spent: budgetSpent, today: calendar.component(.day, from: now), daysInMonth: calendar.range(of: .day, in: .month, for: now)?.count ?? 30)
        let top = Aggregates.spentByCategory(store.transactions.filter { $0.occurredOn.hasPrefix(month) }, convert: convert).prefix(4)
        let goal = featuredGoal(store.goals)
        var next = WidgetSnapshot(updated: now, hidden: isHidden(UserDefaults.standard), available: available, spent: totals.spent, income: totals.income,
                                  currency: Money.base, nextBillTitle: bill?.title, nextBillAmount: bill?.amount, nextBillDate: bill?.date,
                                  budgetPlanned: planned > 0 ? planned : nil, budgetSpent: planned > 0 ? budgetSpent : nil, perDay: allowance?.perDay, daysLeft: allowance?.daysLeft,
                                  topCategories: top.isEmpty ? nil : top.map { .init(name: tr($0.name), amount: $0.value) },
                                  bills: bills.isEmpty ? nil : bills.map { .init(title: $0.title, amount: $0.amount, date: $0.date) },
                                  goalName: goal?.name, goalCurrent: goal.map { Double($0.currentCents) / 100 }, goalTarget: goal.map { Double($0.targetCents) / 100 }, goalCurrency: goal?.currency,
                                  presets: { let p = QuickPresets.select(store.transactions, now: now); return p.isEmpty ? nil : p }())
        if let old = WidgetSnapshot.load() {
            next.updated = old.updated
            if old == next { return }
            next.updated = now
        }
        next.save()
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func clear() {
        WidgetSnapshot.clear()
        WidgetCenter.shared.reloadAllTimelines()
    }
}
