import Foundation

/// Day by day balance projection for the rest of the month and the next 90 days. Pure: callers pass the clock, the calendar and a
/// converter, so month ends, leap days and closing day 31 can be tested. Integer cents in the base currency.
/// The line is an estimate built from the user's own entries, not from a bank.
enum CashFlowForecast {
    enum Kind: String { case income, bill, debtMinimum, cardPayment, goal }

    struct Event: Equatable, Identifiable {
        let id: String
        let date: Date
        let title: String
        /// Signed: income is positive, payments are negative.
        let cents: Int
        let kind: Kind
        var isEstimate = false
    }

    struct Day: Equatable {
        let date: Date
        let balanceCents: Int
    }

    struct Input {
        /// Sum of the counted accounts, already converted to the base currency.
        var startCents: Int
        var today: Date
        var days = 90
        var recurring: [RecurringItem] = []
        var debts: [Debt] = []
        /// Statement balance of a credit card, by debt id, in the debt's own currency. Used for the first payment only.
        var cardStatementCents: [String: Int] = [:]
        /// What SafeToSpend still sets aside for goals this month. Placed on the last day of the current month, once.
        var goalsCents = 0
        /// Estimated variable spending per day (positive cents), from `dailyPaceCents`.
        var paceCentsPerDay = 0
        var lowBalanceCents = 0
        /// Base cents for an amount in a currency, or nil when that currency has no rate.
        var convert: (Int, String) -> Int?
        var calendar: Calendar = .current
    }

    struct Result: Equatable {
        var days: [Day]
        var events: [Event]
        var startCents: Int
        var lowestCents: Int
        var lowestDate: Date
        /// First day the balance is under the threshold (today counts), and first day it is under zero.
        var firstLowDate: Date?
        var firstNegativeDate: Date?
        var endCents: Int
        var monthEndCents: Int
        var paceCentsPerDay: Int
        /// Names left out because their currency has no rate.
        var skipped: [String]
        var incomeCents: Int { events.filter { $0.cents > 0 }.reduce(0) { $0 + $1.cents } }
        var paymentsCents: Int { -events.filter { $0.cents < 0 }.reduce(0) { $0 + $1.cents } }
    }

    static func project(_ input: Input) -> Result {
        let cal = input.calendar
        let today = cal.startOfDay(for: input.today)
        let horizon = max(1, input.days)
        let end = cal.date(byAdding: .day, value: horizon, to: today) ?? today
        var events: [Event] = []
        var skipped: [String] = []

        for item in input.recurring where item.active {
            guard let anchor = day(item.nextOn, cal) else { continue }
            guard let unit = input.convert(abs(item.amountCents), item.currency) else { skipped.append(item.name); continue }
            let sign = item.type == "income" ? 1 : -1
            for (n, date) in dates(anchor: anchor, frequency: item.frequency, from: today, to: end, cal).enumerated() {
                events.append(Event(id: "rec-\(item.id ?? item.name)-\(n)", date: date, title: item.name, cents: sign * unit, kind: sign > 0 ? .income : .bill))
            }
        }

        for debt in input.debts where debt.currentCents > 0 {
            guard let due = debt.dueDay, (1...31).contains(due) else { continue }
            let isCard = debt.closingDay != nil
            let statement = isCard ? input.cardStatementCents[debt.id ?? debt.name] : nil
            var first = true
            var cursor = today
            while let date = CardCycle.occurrence(due, from: cursor, step: 1, strict: false, cal), date <= end {
                let useStatement = first && statement != nil
                // A payment is never more than what is owed.
                let raw = min(useStatement ? statement! : debt.minimumCents, debt.currentCents)
                first = false
                cursor = cal.date(byAdding: .day, value: 1, to: date) ?? end
                guard raw > 0 else { continue }
                guard let cents = input.convert(raw, debt.currency) else { skipped.append(debt.name); break }
                events.append(Event(id: "debt-\(debt.id ?? debt.name)-\(Int(date.timeIntervalSince1970))", date: date, title: debt.name, cents: -cents, kind: isCard ? .cardPayment : .debtMinimum, isEstimate: useStatement))
            }
        }

        if input.goalsCents > 0, let month = cal.dateInterval(of: .month, for: today), let last = cal.date(byAdding: .day, value: -1, to: month.end), last >= today, last <= end {
            events.append(Event(id: "goals", date: last, title: "Metas", cents: -input.goalsCents, kind: .goal, isEstimate: true))
        }

        events.sort { $0.date != $1.date ? $0.date < $1.date : ($0.cents != $1.cents ? $0.cents > $1.cents : $0.id < $1.id) }

        var balance = input.startCents
        var out: [Day] = []
        var index = 0
        for offset in 0...horizon {
            guard let date = cal.date(byAdding: .day, value: offset, to: today) else { break }
            // Today's spending is already in the balance, so the pace starts tomorrow.
            if offset > 0 { balance -= input.paceCentsPerDay }
            while index < events.count, events[index].date <= date { balance += events[index].cents; index += 1 }
            out.append(Day(date: date, balanceCents: balance))
        }
        let lowest = out.min { $0.balanceCents != $1.balanceCents ? $0.balanceCents < $1.balanceCents : $0.date < $1.date } ?? Day(date: today, balanceCents: input.startCents)
        let monthLast = cal.dateInterval(of: .month, for: today).flatMap { cal.date(byAdding: .day, value: -1, to: $0.end) } ?? today
        let monthEnd = out.last { $0.date <= monthLast }?.balanceCents ?? input.startCents
        return Result(days: out, events: events, startCents: input.startCents, lowestCents: lowest.balanceCents, lowestDate: lowest.date,
                      firstLowDate: out.first { $0.balanceCents < input.lowBalanceCents }?.date,
                      firstNegativeDate: out.first { $0.balanceCents < 0 }?.date,
                      endCents: out.last?.balanceCents ?? input.startCents, monthEndCents: monthEnd, paceCentsPerDay: input.paceCentsPerDay, skipped: Array(Set(skipped)).sorted())
    }

    /// Each occurrence counted from the first date, so a bill on the 31st stays on each month's last day and a Feb 29 bill returns every leap year.
    static func dates(anchor: Date, frequency: String, from: Date, to: Date, _ cal: Calendar) -> [Date] {
        let (component, step): (Calendar.Component, Int) = frequency == "weekly" ? (.day, 7) : frequency == "biweekly" ? (.day, 14) : frequency == "yearly" ? (.year, 1) : (.month, 1)
        var out: [Date] = []
        for n in 0..<5000 {
            guard let date = cal.date(byAdding: component, value: n * step, to: anchor), date <= to else { break }
            if date >= from { out.append(date) }
        }
        return out
    }

    static func day(_ text: String, _ cal: Calendar) -> Date? {
        let p = text.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }

    /// Average variable spending per day over the last 60 days (today excluded), skipping recurring payments and cards.
    /// Returns 0 with fewer than 3 expenses or under 7 days of history: a guess from nothing would only scare. Estimate, not a promise.
    static func dailyPaceCents(history: [Tx], recurringNames: [String], countedAccountNames: Set<String>, today: Date, convert: (Int, String) -> Int?, calendar: Calendar = .current) -> Int {
        let start = calendar.startOfDay(for: today)
        guard let from = calendar.date(byAdding: .day, value: -60, to: start) else { return 0 }
        let names = recurringNames.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
        var total = 0, count = 0
        var earliest: Date?
        for tx in history where tx.amountCents < 0 && countedAccountNames.contains(tx.accountName) {
            guard let date = day(tx.occurredOn, calendar), date >= from, date < start else { continue }
            let merchant = tx.merchant.trimmingCharacters(in: .whitespaces).lowercased()
            if names.contains(where: { $0 == merchant || ($0.count >= 4 && merchant.count >= 4 && ($0.contains(merchant) || merchant.contains($0))) }) { continue }
            guard let cents = convert(tx.amountCents, tx.currency) else { continue }
            total += -cents; count += 1
            if earliest.map({ date < $0 }) ?? true { earliest = date }
        }
        guard count >= 3, let earliest else { return 0 }
        let span = min(60, (calendar.dateComponents([.day], from: earliest, to: start).day ?? 0))
        guard span >= 7 else { return 0 }
        return total / span
    }
}

extension CashFlowForecast {
    /// Lowest balance among days inside the closed range [from, through]; the earliest day wins a tie. Display only, the engine's own lowest is unchanged.
    static func lowest(in days: [Day], from: Date = .distantPast, through: Date) -> Day? {
        days.filter { $0.date >= from && $0.date <= through }
            .min { $0.balanceCents != $1.balanceCents ? $0.balanceCents < $1.balanceCents : $0.date < $1.date }
    }
}
