import Foundation
import WidgetKit

/// Keeps the summary widget in step with the app.
enum WidgetSync {
    struct Bill: Equatable {
        let title: String
        let amount: Double
        let date: Date
    }

    /// The next payment due today or later, looking this month and the next. Income is not a bill.
    static func nextBill(now: Date, recurring: [RecurringItem], debts: [Debt], calendar: Calendar = .current, convert: Aggregates.Convert) -> Bill? {
        let today = calendar.startOfDay(for: now)
        for offset in 0...1 {
            guard let month = calendar.date(byAdding: .month, value: offset, to: now) else { continue }
            let parts = calendar.dateComponents([.year, .month], from: month)
            let events = BillCalendar.events(month: month, recurring: recurring, debts: debts, calendar: calendar, convert: convert).filter { !$0.isIncome }
            for event in events {
                guard let date = calendar.date(from: DateComponents(year: parts.year, month: parts.month, day: event.day)), date >= today else { continue }
                return Bill(title: event.title, amount: event.amount, date: date)
            }
        }
        return nil
    }

    /// The widget sits on the home and lock screen, so it shows no amounts while private mode or the Face ID lock is on.
    nonisolated static func isHidden(_ defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: "cuadra.private") || defaults.bool(forKey: "cuadra.lock")
    }

    @MainActor static func publish(_ store: Store, now: Date = Date()) {
        guard !store.isDemo, store.signedIn else { return }
        let convert: Aggregates.Convert = { store.converted($0, from: $1) }
        let totals = Aggregates.totals(store.transactions, monthPrefix: Fmt.month.string(from: now)) { store.converted($0, from: $1) }
        let available = store.accounts.isEmpty ? store.transactions.reduce(0) { $0 + store.converted($1.amount, from: $1.currency) } : store.accountsTotalDOP
        let bill = nextBill(now: now, recurring: store.recurringItems, debts: store.debts, convert: convert)
        var next = WidgetSnapshot(updated: now, hidden: isHidden(UserDefaults.standard), available: available, spent: totals.spent, income: totals.income,
                                  currency: Money.base, nextBillTitle: bill?.title, nextBillAmount: bill?.amount, nextBillDate: bill?.date)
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
