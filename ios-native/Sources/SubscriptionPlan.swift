import Foundation

/// What the user decided about one subscription. Stays on this device: there is no server table for it.
struct SubscriptionPref: Codable, Hashable, Identifiable {
    var key: String
    var id: String { key }
    var paused = false
    /// People who share the charge, the user included. 1 means not shared.
    var people = 1
    /// yyyy-MM-dd the user wants to be done by.
    var cancelOn: String?
    var note: String?
    /// Signature of the last price change the user was told about.
    var notifiedChange: String?

    init(key: String) { self.key = key }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        paused = try c.decodeIfPresent(Bool.self, forKey: .paused) ?? false
        people = try c.decodeIfPresent(Int.self, forKey: .people) ?? 1
        cancelOn = try c.decodeIfPresent(String.self, forKey: .cancelOn)
        note = try c.decodeIfPresent(String.self, forKey: .note)
        notifiedChange = try c.decodeIfPresent(String.self, forKey: .notifiedChange)
    }
    /// True when nothing is set, so the entry need not be stored.
    var isDefault: Bool { !paused && people <= 1 && cancelOn == nil && (note ?? "").isEmpty && notifiedChange == nil }
}

/// Pure logic for the subscriptions screen: dates, totals, shares, price changes. Money is integer cents.
/// Every date function takes its calendar, so tests use a fixed one and daylight saving cannot move a day.
enum SubscriptionPlan {
    enum Cadence: String, Codable, Equatable {
        case weekly, biweekly, monthly, yearly
        init(_ period: SubscriptionDetector.Period) {
            switch period { case .weekly: self = .weekly; case .monthly: self = .monthly; case .yearly: self = .yearly }
        }
        var perYear: Int { switch self { case .weekly: 52; case .biweekly: 26; case .monthly: 12; case .yearly: 1 } }
    }

    // MARK: Keys and days

    static func key(merchant: String, cadence: Cadence) -> String {
        "\(merchant.trimmingCharacters(in: .whitespaces).lowercased())|\(cadence.rawValue)"
    }
    static func key(_ sub: SubscriptionDetector.Subscription) -> String { key(merchant: sub.merchant, cadence: Cadence(sub.period)) }

    static func dayString(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    // MARK: Dates

    /// The charge `step` cycles after `anchor`. Months count from the anchor, so a 31st gives Feb 28 or 29, then Mar 31 again.
    /// shortcut: the anchor is the last charge seen, so a charge that already slid to the 28th stays on the 28th; keep the first day if history is added.
    static func chargeDate(anchor: Date, step: Int, cadence: Cadence, calendar: Calendar) -> Date? {
        let day = calendar.startOfDay(for: anchor)
        switch cadence {
        case .weekly: return calendar.date(byAdding: .day, value: 7 * step, to: day)
        case .biweekly: return calendar.date(byAdding: .day, value: 14 * step, to: day)
        case .monthly: return calendar.date(byAdding: .month, value: step, to: day)
        case .yearly: return calendar.date(byAdding: .year, value: step, to: day)
        }
    }

    /// The first charge after `anchor` that falls on or after the start of `from`.
    static func nextCharge(anchor: Date, cadence: Cadence, from: Date, calendar: Calendar) -> Date? {
        let start = calendar.startOfDay(for: from)
        for step in 1...400 {
            guard let date = chargeDate(anchor: anchor, step: step, cadence: cadence, calendar: calendar) else { return nil }
            if date >= start { return date }
        }
        return nil
    }

    // MARK: Totals and shares

    static func annualCents(_ cents: Int, _ cadence: Cadence) -> Int { cents * cadence.perYear }
    /// A twelfth of the year, rounded to the nearest cent.
    static func monthlyCents(_ cents: Int, _ cadence: Cadence) -> Int {
        let year = annualCents(cents, cadence)
        return year >= 0 ? (year + 6) / 12 : -((-year + 6) / 12)
    }

    static let maxPeople = 20
    /// The user's part of a charge split between `people`, in cents. The user pays the extra cents, so the others never pay more than an even part
    /// and the shares always add up to the charge.
    static func shareCents(_ cents: Int, people: Int) -> Int {
        let n = min(max(people, 1), maxPeople)
        let sign = cents < 0 ? -1 : 1
        let whole = abs(cents)
        return sign * (whole / n + whole % n)
    }

    // MARK: Upcoming charges

    struct Charge: Identifiable, Equatable {
        let key: String
        let merchant: String
        let date: Date
        let amountCents: Int
        /// The user's part, equal to `amountCents` when not shared.
        let shareCents: Int
        var id: String { "\(key)@\(date.timeIntervalSince1970)" }
    }

    /// Charges due from the start of `from` up to, not including, `days` days later. Paused ones are left out, and so are
    /// charges after the day the user wants to be done by.
    static func upcoming(_ subs: [SubscriptionDetector.Subscription], prefs: [SubscriptionPref], from: Date, days: Int, calendar: Calendar) -> [Charge] {
        let start = calendar.startOfDay(for: from)
        guard let end = calendar.date(byAdding: .day, value: days, to: start) else { return [] }
        let byKey = Dictionary(prefs.map { ($0.key, $0) }, uniquingKeysWith: { $1 })
        var out: [Charge] = []
        for sub in subs {
            let subKey = key(sub), pref = byKey[subKey]
            if pref?.paused == true { continue }
            let cents = Cents.from(sub.amount), share = shareCents(cents, people: pref?.people ?? 1)
            for step in 1...400 {
                guard let date = chargeDate(anchor: sub.lastDate, step: step, cadence: Cadence(sub.period), calendar: calendar), date < end else { break }
                guard date >= start else { continue }
                if let stop = pref?.cancelOn, dayString(date, calendar: calendar) > stop { break }
                out.append(Charge(key: subKey, merchant: sub.merchant, date: date, amountCents: cents, shareCents: share))
            }
        }
        return out.sorted { $0.date != $1.date ? $0.date < $1.date : $0.merchant < $1.merchant }
    }

    struct Week: Equatable { let start: Date; let totalCents: Int; let count: Int }

    /// One entry per week of the window, the user's share only. Week one starts at `from`.
    static func weeklyTotals(_ charges: [Charge], from: Date, days: Int, calendar: Calendar) -> [Week] {
        let start = calendar.startOfDay(for: from)
        let weeks = (max(days, 1) + 6) / 7
        var totals = [Int](repeating: 0, count: weeks), counts = [Int](repeating: 0, count: weeks)
        for charge in charges {
            let gap = calendar.dateComponents([.day], from: start, to: charge.date).day ?? 0
            guard gap >= 0, gap / 7 < weeks else { continue }
            totals[gap / 7] += charge.shareCents; counts[gap / 7] += 1
        }
        return (0..<weeks).map { Week(start: calendar.date(byAdding: .day, value: 7 * $0, to: start) ?? start, totalCents: totals[$0], count: counts[$0]) }
    }

    // MARK: Price changes

    struct PriceChange: Equatable {
        let key: String
        let merchant: String
        let currency: String
        let oldCents: Int
        let newCents: Int
        /// Whole percent, rounded half away from zero; negative when the price went down.
        let percent: Int
        /// Changes with every new price, so the user hears about each one once.
        let signature: String
        var isIncrease: Bool { newCents > oldCents }
    }

    /// Two amounts within one percent are the same price.
    private static func same(_ a: Int, _ b: Int) -> Bool { abs(a - b) * 100 <= max(a, b) }

    /// Compares the latest charge of a subscription with the ones before it, in the currency of the latest charge.
    /// Refunds and other income are ignored. A single odd charge between two equal ones is a one-off, not a change.
    /// shortcut: the first charge at a new price shows as a change; if it was a one-off, the next normal charge clears it.
    static func priceChange(merchant: String, cadence: Cadence, transactions: [Tx]) -> PriceChange? {
        let name = merchant.trimmingCharacters(in: .whitespaces).lowercased()
        let mine = transactions.filter { $0.amountCents < 0 && $0.merchant.trimmingCharacters(in: .whitespaces).lowercased() == name }
        guard let currency = mine.max(by: { $0.occurredOn < $1.occurredOn })?.currency else { return nil }
        var byDay: [String: Int] = [:]
        for tx in mine where tx.currency == currency {
            let day = String(tx.occurredOn.prefix(10))
            byDay[day] = max(byDay[day] ?? 0, -tx.amountCents)
        }
        let days = byDay.keys.sorted(), amounts = days.compactMap { byDay[$0] }
        guard amounts.count >= 2, let latest = amounts.last else { return nil }
        var run = 1
        while run < amounts.count, same(amounts[amounts.count - 1 - run], latest) { run += 1 }
        guard run <= 2, run < amounts.count else { return nil }
        let old = amounts[amounts.count - 1 - run]
        if run == 1, amounts.count >= 3, same(amounts[amounts.count - 3], latest) { return nil }
        let diff = latest - old
        let percent = (diff < 0 ? -1 : 1) * ((abs(diff) * 200 + old) / (2 * old))
        return PriceChange(key: key(merchant: merchant, cadence: cadence), merchant: merchant, currency: currency, oldCents: old, newCents: latest, percent: percent,
                           signature: "\(days[days.count - run])|\(old)>\(latest)|\(currency)")
    }

    /// Changes the user has not been told about yet.
    static func unannounced(_ changes: [PriceChange], prefs: [SubscriptionPref]) -> [PriceChange] {
        let seen = Dictionary(prefs.map { ($0.key, $0.notifiedChange) }, uniquingKeysWith: { $1 })
        return changes.filter { seen[$0.key] != $0.signature }
    }

    // MARK: Cancelling

    enum CancelState: Equatable {
        case none
        /// The user wants to be done by this day, which has not passed.
        case planned(String)
        /// Charged again after the day the user wanted to be done.
        case stillCharging(String)
        /// The day passed and no later charge was seen.
        case done(String)
    }

    static func cancelState(_ pref: SubscriptionPref?, lastCharge: String?, today: String) -> CancelState {
        guard let day = pref?.cancelOn, !day.isEmpty else { return .none }
        if let last = lastCharge, last > day { return .stillCharging(day) }
        return day >= today ? .planned(day) : .done(day)
    }

    /// 9:00 on the day before the next charge, the first one whose reminder is still ahead. Nil unless the user asked to cancel and it is not done.
    static func cancelReminder(_ sub: SubscriptionDetector.Subscription, pref: SubscriptionPref?, now: Date, calendar: Calendar) -> Date? {
        let state = cancelState(pref, lastCharge: dayString(sub.lastDate, calendar: calendar), today: dayString(now, calendar: calendar))
        switch state { case .none, .done: return nil; case .planned, .stillCharging: break }
        for step in 1...400 {
            guard let charge = chargeDate(anchor: sub.lastDate, step: step, cadence: Cadence(sub.period), calendar: calendar),
                  let eve = calendar.date(byAdding: .day, value: -1, to: charge),
                  let fire = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: eve) else { return nil }
            if fire > now { return fire }
        }
        return nil
    }
}
