import Foundation

/// Read-only facts the on-device assistant may use. Pure: plain arrays in, numbers and short text out.
struct ChatData {
    var transactions: [Tx]
    var accounts: [Account]
    var budgets: [BudgetRow]
    var recurring: [RecurringItem]
    var debts: [Debt]
    var now: Date = Date()
    var calendar: Calendar = .current
    var convert: Aggregates.Convert

    struct Spending: Equatable {
        var spent = 0.0
        var income = 0.0
        var count = 0
        var top: [String] = []
    }

    /// Days of the period as "yyyy-MM-dd" bounds. Unknown names mean this month.
    private func range(_ period: String) -> (from: String, to: String) {
        let today = Fmt.day.string(from: now)
        switch period.lowercased().replacingOccurrences(of: " ", with: "") {
        case "week", "semana":
            let start = calendar.date(byAdding: .day, value: -6, to: now) ?? now
            return (Fmt.day.string(from: start), today)
        case "lastmonth", "mespasado":
            let last = calendar.date(byAdding: .month, value: -1, to: now) ?? now
            let key = Fmt.month.string(from: last)
            return (key + "-01", key + "-31")
        case "year", "año", "ano":
            return (String(today.prefix(4)) + "-01-01", today)
        default:
            let key = Fmt.month.string(from: now)
            return (key + "-01", key + "-31")
        }
    }

    func spending(period: String, category: String) -> Spending {
        let bounds = range(period)
        let wanted = category.trimmingCharacters(in: .whitespaces).lowercased()
        let matches: (String) -> Bool = { wanted.isEmpty || $0.lowercased().contains(wanted) || tr($0).lowercased().contains(wanted) }
        // A split transaction is in when any of its parts is, and then only those parts count.
        let rows = transactions.filter { tx in
            guard tx.occurredOn >= bounds.from && tx.occurredOn <= bounds.to else { return false }
            return tx.splits?.isEmpty == false ? TxParts.parts(tx).contains { matches($0.category) } : matches(tx.category)
        }
        let totals = wanted.isEmpty ? Aggregates.totals(rows, convert: convert) : Aggregates.totals(rows, matching: matches, convert: convert)
        let top = Aggregates.spentByCategory(rows, convert: convert).filter { matches($0.name) }.prefix(3).map { "\(tr($0.name)): \(moneyText($0.value))" }
        return Spending(spent: totals.spent, income: totals.income, count: rows.count, top: Array(top))
    }

    func spendingText(period: String, category: String) -> String {
        let s = spending(period: period, category: category)
        if s.count == 0 { return "No transactions found for that period." }
        var text = "Spent \(moneyText(s.spent)), received \(moneyText(s.income)), \(s.count) transactions."
        if !s.top.isEmpty { text += " Top categories: " + s.top.joined(separator: ", ") + "." }
        return text
    }

    func balancesText() -> String {
        if accounts.isEmpty { return "No accounts yet." }
        let lines = accounts.map { "\($0.institution) · \($0.name): \(moneyText($0.balance, currency: $0.currency))" }
        let total = accounts.reduce(0.0) { $0 + convert($1.balance, $1.currency) }
        return lines.joined(separator: "\n") + "\nTotal in \(Money.base): \(moneyText(total))"
    }

    struct Due: Equatable { let name: String; let days: Int; let amount: Double }

    /// Active recurring items and debts due in the next `days` days, soonest first.
    func upcoming(days: Int) -> [Due] {
        let today = calendar.startOfDay(for: now)
        let day = calendar.component(.day, from: now)
        let daysInMonth = calendar.range(of: .day, in: .month, for: now)?.count ?? 30
        var out: [Due] = []
        for item in recurring where item.active && item.type != "income" {
            guard let date = Fmt.day.date(from: item.nextOn), let gap = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: date)).day, (0...days).contains(gap) else { continue }
            out.append(Due(name: item.name, days: gap, amount: convert(item.amount, item.currency)))
        }
        for debt in debts where debt.currentCents > 0 {
            guard let due = debt.dueDay else { continue }
            let gap = due >= day ? due - day : daysInMonth - day + due
            if gap <= days { out.append(Due(name: debt.name, days: gap, amount: convert(debt.minimum, debt.currency))) }
        }
        return out.sorted { $0.days < $1.days }
    }

    func upcomingText(days: Int) -> String {
        let due = upcoming(days: min(max(days, 1), 60))
        if due.isEmpty { return "Nothing due in that time." }
        return due.map { "\($0.name): \(moneyText($0.amount)) in \($0.days) days" }.joined(separator: "\n")
    }

    struct BudgetLine: Equatable { let category: String; let planned: Double; let spent: Double; var left: Double { planned - spent } }

    func budgetLines() -> [BudgetLine] {
        let month = Fmt.month.string(from: now)
        return budgets.filter { $0.plannedCents > 0 }.map { row in
            BudgetLine(category: row.category, planned: Double(row.plannedCents) / 100,
                       spent: Aggregates.spent(in: Catalog.budgetCategories(for: row.category), monthPrefix: month, transactions, convert: convert))
        }
    }

    func budgetText() -> String {
        let lines = budgetLines()
        if lines.isEmpty { return "No budget set." }
        return lines.map { "\(tr($0.category)): planned \(moneyText($0.planned)), spent \(moneyText($0.spent)), left \(moneyText($0.left))" }.joined(separator: "\n")
    }

    func search(_ query: String, limit: Int = 8) -> [Tx] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return [] }
        return Array(transactions.filter { $0.merchant.lowercased().contains(q) }.sorted { $0.occurredOn > $1.occurredOn }.prefix(limit))
    }

    func searchText(_ query: String) -> String {
        let rows = search(query)
        if rows.isEmpty { return "No matching transactions." }
        return rows.map { "\($0.occurredOn) \($0.merchant) \(moneyText($0.amount, currency: $0.currency)) (\(tr($0.category)))" }.joined(separator: "\n")
    }
}
