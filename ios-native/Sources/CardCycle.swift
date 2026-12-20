import Foundation

/// Credit card statement cycle math. Pure: callers pass the clock and calendar.
struct CardCycle: Equatable {
    let lastClosing: Date
    let nextClosing: Date
    let nextDue: Date
    let daysToClosing: Int
    let daysToDue: Int

    /// Days 29 to 31 clamp to the last day of shorter months. Returns nil for days outside 1...31.
    static func compute(closingDay: Int, dueDay: Int, now: Date, calendar: Calendar = .current) -> CardCycle? {
        guard (1...31).contains(closingDay), (1...31).contains(dueDay) else { return nil }
        let today = calendar.startOfDay(for: now)
        guard let nextClosing = occurrence(closingDay, from: today, step: 1, strict: false, calendar),
              let lastClosing = occurrence(closingDay, from: today, step: -1, strict: false, calendar),
              var due = occurrence(dueDay, from: lastClosing, step: 1, strict: true, calendar) else { return nil }
        // That payment date already passed, so show the one for the statement that closes next.
        if due < today, let later = occurrence(dueDay, from: nextClosing, step: 1, strict: true, calendar) { due = later }
        let toClosing = calendar.dateComponents([.day], from: today, to: nextClosing).day ?? 0
        let toDue = calendar.dateComponents([.day], from: today, to: due).day ?? 0
        return CardCycle(lastClosing: lastClosing, nextClosing: nextClosing, nextDue: due, daysToClosing: toClosing, daysToDue: toDue)
    }

    /// Nearest date with this day of month, searching forward or back from `date`, with month-length clamping.
    static func occurrence(_ day: Int, from date: Date, step: Int, strict: Bool, _ calendar: Calendar) -> Date? {
        for offset in 0..<4 {
            guard let month = calendar.date(byAdding: .month, value: offset * step, to: date) else { return nil }
            let parts = calendar.dateComponents([.year, .month], from: month)
            guard let first = calendar.date(from: parts), let length = calendar.range(of: .day, in: .month, for: first)?.count,
                  let candidate = calendar.date(from: DateComponents(year: parts.year, month: parts.month, day: min(day, length))) else { return nil }
            let ok: Bool
            switch (step > 0, strict) {
            case (true, true): ok = candidate > date
            case (true, false): ok = candidate >= date
            case (false, true): ok = candidate < date
            case (false, false): ok = candidate <= date
            }
            if ok { return candidate }
        }
        return nil
    }

    /// One month of interest on `cents` at an annual rate in percent, rounded to whole cents.
    static func monthlyInterestCents(balanceCents: Int, apr: Double) -> Int {
        guard balanceCents > 0, apr > 0 else { return 0 }
        return Int((Double(balanceCents) * apr / 100 / 12).rounded())
    }

    /// Balance at the last cutoff: today's balance undone by what posted after it (charges are negative, payments positive).
    static func statementCents(currentCents: Int, transactions: [Tx], lastClosing: Date, calendar: Calendar = .current) -> Int {
        let p = calendar.dateComponents([.year, .month, .day], from: lastClosing)
        let cutoff = String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
        let after = transactions.filter { String($0.occurredOn.prefix(10)) > cutoff }.reduce(0) { $0 + $1.amountCents }
        return max(0, currentCents + after)
    }

    /// Transactions on the account that carries this card's name, or nil when no such account is known.
    static func cardTransactions(debtName: String, accountNames: [String], transactions: [Tx]) -> [Tx]? {
        func match(_ a: String) -> Bool {
            let x = a.lowercased(), y = debtName.lowercased()
            return !y.isEmpty && (x == y || x.contains(y) || y.contains(x) && !x.isEmpty)
        }
        let known = accountNames.contains(where: match) || transactions.contains { match($0.accountName) }
        return known ? transactions.filter { match($0.accountName) } : nil
    }
}
