import Foundation

/// Safe to spend this month: income so far, minus spending so far, minus bills and debt minimums still due,
/// minus the monthly share of goals that have a deadline and are not funded yet. Integer cents, base currency.
enum SafeToSpend {
    struct Breakdown: Equatable {
        var incomeCents: Int
        var spentCents: Int
        var billsCents: Int
        var goalsCents: Int
        var safeCents: Int { incomeCents - spentCents - billsCents - goalsCents }
    }

    /// Bills and debt minimums that fall on `today` or later in the month. Income events never add to the result.
    static func upcomingBillsCents(_ events: [BillCalendar.Event], today: Int) -> Int {
        events.filter { !$0.isIncome && $0.day >= today }.reduce(0) { $0 + Cents.from($1.amount) }
    }

    /// What this goal still needs this month: remaining spread evenly over the months to its deadline
    /// (this month counts), minus what was already put in this month. Zero without a deadline or once it is past.
    static func goalNeedCents(targetCents: Int, currentCents: Int, deadline: Date?, contributedThisMonthCents: Int, now: Date, calendar: Calendar = .current) -> Int {
        let remaining = targetCents - currentCents
        guard remaining > 0, let deadline, deadline >= calendar.startOfDay(for: now),
              let start = calendar.dateInterval(of: .month, for: now)?.start,
              let end = calendar.dateInterval(of: .month, for: deadline)?.start else { return 0 }
        let months = max(1, (calendar.dateComponents([.month], from: start, to: end).month ?? 0) + 1)
        let perMonth = (remaining + months - 1) / months
        return max(0, perMonth - contributedThisMonthCents)
    }
}
