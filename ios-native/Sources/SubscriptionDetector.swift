import Foundation

/// Finds charges that repeat on a steady schedule. Read-only: it never changes a transaction.
enum SubscriptionDetector {
    enum Period: String, Equatable {
        case weekly, monthly, yearly

        var days: Int { switch self { case .weekly: 7; case .monthly: 30; case .yearly: 365 } }
        /// How far a gap may stray from the period, in days.
        var slack: Int { switch self { case .weekly: 2; case .monthly: 5; case .yearly: 15 } }
        /// Largest allowed ratio between the highest and lowest charge.
        var amountRatio: Double { switch self { case .weekly: 1.1; case .monthly: 1.3; case .yearly: 1.3 } }
        var minimumCharges: Int { self == .yearly ? 2 : 3 }
        var perMonth: Double { switch self { case .weekly: 52.0 / 12; case .monthly: 1; case .yearly: 1.0 / 12 } }
    }

    struct Subscription: Identifiable, Equatable {
        var id: String { merchant.lowercased() }
        let merchant: String
        let amount: Double
        let period: Period
        let lastDate: Date
        let nextDate: Date
        /// The charge before the latest one, when the price changed.
        let previousAmount: Double?
        var monthlyCost: Double { amount * period.perMonth }
        var priceWentUp: Bool { previousAmount.map { amount > $0 + 0.005 } ?? false }
    }

    static func detect(_ transactions: [Tx], now: Date, calendar: Calendar = .current, convert: Aggregates.Convert) -> [Subscription] {
        let grouped = Dictionary(grouping: transactions.filter { $0.amount < 0 }) { $0.merchant.trimmingCharacters(in: .whitespaces).lowercased() }
        var found: [Subscription] = []
        for (key, charges) in grouped where !key.isEmpty {
            // One charge per day: two on the same day are one payment, not a gap of zero.
            var byDay: [Date: Double] = [:]
            for charge in charges {
                guard let day = Fmt.day.date(from: charge.occurredOn) else { continue }
                byDay[calendar.startOfDay(for: day)] = convert(abs(charge.amount), charge.currency)
            }
            let days = byDay.keys.sorted()
            guard days.count >= 2 else { continue }
            let gaps = zip(days, days.dropFirst()).map { calendar.dateComponents([.day], from: $0, to: $1).day ?? 0 }
            guard let period = [Period.weekly, .monthly, .yearly].first(where: { fits(gaps, days: days.count, $0) }) else { continue }
            let amounts = days.compactMap { byDay[$0] }
            guard let low = amounts.min(), let high = amounts.max(), low > 0, high / low <= period.amountRatio else { continue }
            guard let last = days.last, let next = calendar.date(byAdding: .day, value: period.days, to: last) else { continue }
            // A subscription that missed more than one cycle was probably cancelled.
            let overdue = calendar.dateComponents([.day], from: last, to: now).day ?? 0
            guard Double(overdue) <= Double(period.days) * 1.5 else { continue }
            let latest = amounts[amounts.count - 1]
            let before = amounts[amounts.count - 2]
            let name = charges.max { $0.occurredOn < $1.occurredOn }?.merchant ?? key
            found.append(Subscription(merchant: name, amount: latest, period: period, lastDate: last, nextDate: next, previousAmount: abs(latest - before) > 0.005 ? before : nil))
        }
        return found.sorted { $0.monthlyCost > $1.monthlyCost }
    }

    private static func fits(_ gaps: [Int], days: Int, _ period: Period) -> Bool {
        days >= period.minimumCharges && gaps.allSatisfy { abs($0 - period.days) <= period.slack }
    }

    static func monthlyTotal(_ subscriptions: [Subscription]) -> Double { subscriptions.reduce(0) { $0 + $1.monthlyCost } }
}
