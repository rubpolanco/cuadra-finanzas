import Foundation

/// On-device money coach. Plain rules over the user's own data: no network, nothing leaves the phone.
enum Coach {
    enum Kind: String, Equatable { case overBudget, nearBudget, billSoon, debtRate, spendingUp, subscriptions, lowSavings, trimIdea, goodSavings, unusual }

    struct Tip: Identifiable, Equatable {
        let kind: Kind
        /// Category, bill or debt name. Empty when the tip is about the whole month.
        let subject: String
        /// Money, or a percent, depending on the kind.
        let amount: Double
        /// A second figure: days, a count, money left or a rate, depending on the kind.
        var extra: Double = 0
        var id: String { "\(kind.rawValue)|\(subject)" }
        var severity: Int {
            switch kind {
            case .overBudget, .billSoon: return 3
            case .nearBudget, .debtRate, .spendingUp, .lowSavings, .unusual: return 2
            case .subscriptions, .trimIdea, .goodSavings: return 1
            }
        }
    }

    /// Lines treated as optional spending for the trim idea.
    static let discretionary = ["Vida y ocio", "Entretenimiento"]

    static func tips(transactions: [Tx], budgets: [BudgetRow], recurring: [RecurringItem], debts: [Debt], unusualMore: Int = 0, now: Date = Date(), calendar: Calendar = .current, convert: Aggregates.Convert) -> [Tip] {
        var out: [Tip] = []
        let month = Fmt.month.string(from: now)
        let previous = calendar.date(byAdding: .month, value: -1, to: now).map { Fmt.month.string(from: $0) } ?? ""
        let day = calendar.component(.day, from: now)
        let daysInMonth = calendar.range(of: .day, in: .month, for: now)?.count ?? 30
        let today = calendar.startOfDay(for: now)

        for row in budgets where row.plannedCents > 0 {
            let planned = Double(row.plannedCents) / 100
            let used = Aggregates.spent(in: Catalog.budgetCategories(for: row.category), monthPrefix: month, transactions, convert: convert)
            if used > planned { out.append(Tip(kind: .overBudget, subject: row.category, amount: used - planned)) }
            else if used >= planned * 0.85 { out.append(Tip(kind: .nearBudget, subject: row.category, amount: (used / planned * 100).rounded(), extra: planned - used)) }
        }

        for item in recurring where item.active && item.type != "income" {
            guard let date = Fmt.day.date(from: item.nextOn), let days = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: date)).day, (0...3).contains(days) else { continue }
            out.append(Tip(kind: .billSoon, subject: item.name, amount: convert(item.amount, item.currency), extra: Double(days)))
        }
        for debt in debts where debt.currentCents > 0 {
            guard let due = debt.dueDay else { continue }
            let days = due >= day ? due - day : daysInMonth - day + due
            if days <= 3 { out.append(Tip(kind: .billSoon, subject: debt.name, amount: convert(debt.minimum, debt.currency), extra: Double(days))) }
        }
        if let worst = debts.filter({ $0.currentCents > 0 && $0.apr >= 24 }).max(by: { $0.apr < $1.apr }) {
            out.append(Tip(kind: .debtRate, subject: worst.name, amount: convert(worst.balance * worst.apr / 100 / 12, worst.currency), extra: worst.apr))
        }

        let thisMonth = transactions.filter { $0.occurredOn.hasPrefix(month) }
        let lastMonth = transactions.filter { $0.occurredOn.hasPrefix(previous) }
        let spentNow = Dictionary(uniqueKeysWithValues: Aggregates.spentByCategory(thisMonth, convert: convert).map { ($0.name, $0.value) })
        let before = Dictionary(uniqueKeysWithValues: Aggregates.spentByCategory(lastMonth, convert: convert).map { ($0.name, $0.value) })
        // shortcut: the 500 floor is in base currency units, upgrade to a share of income if it matters.
        let rising = spentNow.compactMap { name, value -> (String, Double, Double)? in
            guard let prior = before[name], prior > 0, value >= prior * 1.25, value - prior >= 500 else { return nil }
            return (name, ((value - prior) / prior * 100).rounded(), value - prior)
        }.max { $0.2 < $1.2 }
        if let rising { out.append(Tip(kind: .spendingUp, subject: rising.0, amount: rising.1, extra: rising.2)) }

        let found = detectRecurringSuggestions(transactions: transactions, existing: recurring)
        if !found.isEmpty {
            let monthly = found.reduce(0.0) { $0 + convert($1.amount * ($1.frequency == "weekly" ? 52.0 / 12.0 : $1.frequency == "yearly" ? 1.0 / 12.0 : 1), $1.currency) }
            out.append(Tip(kind: .subscriptions, subject: "", amount: monthly, extra: Double(found.count)))
        }

        // The Home card shows three unusual charges; the tip only speaks for the ones beyond them, so the two never repeat each other.
        if unusualMore > 0 { out.append(Tip(kind: .unusual, subject: "", amount: Double(unusualMore))) }

        let totals = Aggregates.totals(thisMonth, convert: convert)
        if day >= 10, let rate = Aggregates.savingsRate(totals) {
            if rate < 10 { out.append(Tip(kind: .lowSavings, subject: "", amount: Double(rate))) }
            else if rate >= 20 { out.append(Tip(kind: .goodSavings, subject: "", amount: Double(rate), extra: totals.income - totals.spent)) }
        }

        let optional = discretionary.map { line in (line, Aggregates.spent(in: Catalog.budgetCategories(for: line), monthPrefix: month, thisMonth, convert: convert)) }
        if let top = optional.max(by: { $0.1 < $1.1 }), top.1 >= 1000 {
            out.append(Tip(kind: .trimIdea, subject: top.0, amount: top.1 * 0.10 * 12, extra: top.1))
        }

        return out.sorted { $0.severity != $1.severity ? $0.severity > $1.severity : $0.amount > $1.amount }
    }
}

extension Coach.Tip {
    var icon: String {
        switch kind {
        case .overBudget: return "exclamationmark.triangle.fill"
        case .nearBudget: return "exclamationmark.circle.fill"
        case .billSoon: return "bell.badge.fill"
        case .debtRate: return "percent"
        case .spendingUp: return "chart.line.uptrend.xyaxis"
        case .subscriptions: return "arrow.triangle.2.circlepath"
        case .lowSavings: return "banknote.fill"
        case .goodSavings: return "leaf.fill"
        case .trimIdea: return "scissors"
        case .unusual: return "exclamationmark.magnifyingglass"
        }
    }

    var title: String {
        switch kind {
        case .overBudget: return trf("Te pasaste en %@", tr(subject))
        case .nearBudget: return trf("%@ va casi al límite", tr(subject))
        case .billSoon:
            if extra < 1 { return trf("%@ vence hoy", subject) }
            if extra < 2 { return trf("%@ vence mañana", subject) }
            return trf("%@ vence en %lld días", subject, Int(extra))
        case .debtRate: return trf("%@ cuesta mucho en intereses", subject)
        case .spendingUp: return trf("%@ subió %lld%%", tr(subject), Int(amount))
        case .subscriptions: return trf("%lld cobros repetidos sin programar", Int(extra))
        case .lowSavings: return tr("Ahorro bajo este mes")
        case .goodSavings: return tr("Buen ritmo de ahorro")
        case .trimIdea: return trf("Recorta 10%% en %@", tr(subject))
        case .unusual: return amount < 2 ? tr("Un cargo inusual más por revisar") : trf("%lld cargos inusuales más por revisar", Int(amount))
        }
    }

    var detail: String {
        switch kind {
        case .overBudget: return trf("Llevas %@ sobre el plan.", moneyText(amount))
        case .nearBudget: return trf("Usaste %lld%% y te quedan %@.", Int(amount), moneyText(extra))
        case .billSoon: return trf("Ten %@ disponible.", moneyText(amount))
        case .debtRate: return trf("Con APR de %lld%% pagas cerca de %@ al mes. Un pago extra la baja más rápido.", Int(extra.rounded()), moneyText(amount))
        case .spendingUp: return trf("Gastaste %@ más que el mes pasado.", moneyText(extra))
        case .subscriptions: return trf("Suman cerca de %@ al mes. Agrégalos en Recurrentes.", moneyText(amount))
        case .lowSavings: return trf("Estás guardando %lld%% de tus ingresos. Una meta común es 20%%.", Int(amount))
        case .goodSavings: return trf("Guardas %lld%% de tus ingresos, unos %@. Considera moverlo a una meta.", Int(amount), moneyText(extra))
        case .unusual: return tr("Ábrelos desde la tarjeta Cargos inusuales.")
        case .trimIdea: return trf("Si repites este mes, ahorras cerca de %@ al año.", moneyText(amount))
        }
    }
}
