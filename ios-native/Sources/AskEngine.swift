import Foundation

/// What a question asks for, after parsing. Names are canonical catalog, merchant or goal names, never raw text.
enum AskIntent: Equatable {
    case spending(AskPeriod, category: String?, merchant: String?)
    case income(AskPeriod)
    case biggestCategory(AskPeriod)
    case largestExpense(AskPeriod)
    case compare(AskPeriod, category: String?, merchant: String?)
    case budgetLeft(category: String?)
    case upcoming(days: Int)
    case subscriptions, debts, netWorth, balances, safeToSpend, unusual, paycheck
    case goals(name: String?)
    case unknown
}

/// The screen an answer can open.
enum AskDestination: Equatable {
    case transactions, budget, goals, debts, recurring, subscriptions, calendar, accounts, reports, safeToSpend, summary, unusual, paycheck
}

struct AskAnswer: Equatable {
    var text: String
    /// Every money figure in the text, in cents. A rewrite of the text must keep these.
    var figures: [Int] = []
    var destination: AskDestination? = nil
    /// False when the question was not understood; `text` then says so and `suggestions` has three questions to try.
    var understood = true
    var suggestions: [String] = []
}

/// Turns an intent into a short answer from the user's own data. Every number comes from `AskMath`; nothing is estimated.
enum AskEngine {
    /// Spanish source strings, translated when shown.
    static let suggestedQuestions = [
        "¿Cuánto gasté este mes?", "¿Cuál es mi mayor categoría?", "¿Cuánto me queda por gastar?",
        "¿Cuánto puedo gastar hoy?", "Compara con el mes pasado", "¿Qué pagos vienen pronto?",
        "¿Cuánto pago en suscripciones?", "¿Cuánto debo?", "¿Cómo van mis metas?", "¿Cuál es mi patrimonio?",
    ]

    static func answer(_ intent: AskIntent, _ data: AskData) -> AskAnswer {
        switch intent {
        case .spending(let period, let category, let merchant): return spending(period, category, merchant, data)
        case .income(let period): return income(period, data)
        case .biggestCategory(let period): return biggestCategory(period, data)
        case .largestExpense(let period): return largestExpense(period, data)
        case .compare(let period, let category, let merchant): return compare(period, category, merchant, data)
        case .budgetLeft(let category): return budgetLeft(category, data)
        case .upcoming(let days): return upcoming(days, data)
        case .subscriptions: return subscriptions(data)
        case .debts: return debts(data)
        case .netWorth: return netWorth(data)
        case .balances: return balances(data)
        case .safeToSpend: return safeToSpend(data)
        case .unusual: return unusual(data)
        case .paycheck: return paycheck(data)
        case .goals(let name): return goals(name, data)
        case .unknown: return unknown()
        }
    }

    static func unknown() -> AskAnswer {
        AskAnswer(text: tr("No entendí la pregunta. Prueba con una de estas."), understood: false, suggestions: Array(suggestedQuestions.prefix(3)))
    }

    // MARK: Text helpers

    static func money(_ cents: Int) -> String { moneyText(Double(cents) / 100) }

    static func label(_ period: AskPeriod, _ data: AskData) -> String {
        switch period {
        case .today: return tr("Hoy")
        case .week: return trf("Últimos %lld días", 7)
        case .days(let n): return trf("Últimos %lld días", min(max(n, 1), 366))
        case .thisMonth: return tr("Este mes")
        case .lastMonth: return tr("Mes pasado")
        case .year: return tr("Este año")
        case .month(let year, let month):
            let formatter = DateFormatter()
            formatter.locale = AppLocale.current
            formatter.calendar = data.calendar
            formatter.timeZone = data.calendar.timeZone
            formatter.dateFormat = "LLLL yyyy"
            guard let date = data.calendar.date(from: DateComponents(year: year, month: month, day: 1)) else { return "\(month)/\(year)" }
            let text = formatter.string(from: date)
            return text.prefix(1).uppercased() + text.dropFirst()
        }
    }

    private static func subject(_ category: String?, _ merchant: String?) -> String? {
        if let category { return tr(category) }
        return merchant
    }

    private static func withNote(_ answer: AskAnswer, currencies: [String], _ data: AskData) -> AskAnswer {
        let missing = AskMath.missing(currencies, data)
        guard !missing.isEmpty else { return answer }
        var out = answer
        out.text += "\n" + trf("Sin tasa de cambio para %@: se cuentan 1 a 1.", missing.joined(separator: ", "))
        return out
    }

    // MARK: Answers

    private static func spending(_ period: AskPeriod, _ category: String?, _ merchant: String?, _ data: AskData) -> AskAnswer {
        guard let range = AskMath.range(period, now: data.now, calendar: data.calendar) else { return unknown() }
        let filtered = category != nil || merchant != nil
        let rows = AskMath.rows(data, range, category: category, merchant: merchant)
        let name = label(period, data)
        let target = subject(category, merchant)
        if rows.isEmpty {
            let text = target.map { trf("%@, %@: sin movimientos.", name, $0) } ?? trf("%@: sin movimientos.", name)
            return AskAnswer(text: text, destination: .transactions)
        }
        let total = filtered ? AskMath.netSpentCents(rows, data, in: AskMath.categoryNames(category)) : AskMath.spentCents(rows, data)
        let count = rows.filter { $0.amountCents < 0 }.count
        let head = target.map { trf("%@, %@", name, $0) } ?? name
        let text = trf("%@: gastaste %@ en %lld movimientos.", head, money(total), count)
        return withNote(AskAnswer(text: text, figures: [total], destination: .transactions), currencies: rows.map(\.currency), data)
    }

    private static func income(_ period: AskPeriod, _ data: AskData) -> AskAnswer {
        guard let range = AskMath.range(period, now: data.now, calendar: data.calendar) else { return unknown() }
        let rows = AskMath.rows(data, range)
        let total = AskMath.incomeCents(rows, data)
        let name = label(period, data)
        if total == 0 { return AskAnswer(text: trf("%@: sin ingresos registrados.", name), destination: .transactions) }
        return withNote(AskAnswer(text: trf("%@: ingresaste %@.", name, money(total)), figures: [total], destination: .transactions), currencies: rows.map(\.currency), data)
    }

    private static func biggestCategory(_ period: AskPeriod, _ data: AskData) -> AskAnswer {
        guard let range = AskMath.range(period, now: data.now, calendar: data.calendar) else { return unknown() }
        let rows = AskMath.rows(data, range)
        let ranked = AskMath.ranked(rows, by: \.category, data)
        let name = label(period, data)
        guard let top = ranked.first else { return AskAnswer(text: trf("%@: sin gastos registrados.", name), destination: .reports) }
        let total = ranked.reduce(0) { $0 + $1.cents }
        let share = total > 0 ? Int((Double(top.cents) / Double(total) * 100).rounded()) : 0
        let text = trf("%@: tu mayor categoría es %@ con %@, el %lld%% de lo que gastaste.", name, tr(top.name), money(top.cents), share)
        return withNote(AskAnswer(text: text, figures: [top.cents], destination: .reports), currencies: rows.map(\.currency), data)
    }

    private static func largestExpense(_ period: AskPeriod, _ data: AskData) -> AskAnswer {
        guard let range = AskMath.range(period, now: data.now, calendar: data.calendar) else { return unknown() }
        let rows = AskMath.rows(data, range)
        let name = label(period, data)
        guard let best = AskMath.largestExpense(rows, data) else { return AskAnswer(text: trf("%@: sin gastos registrados.", name), destination: .transactions) }
        let text = trf("%@: tu gasto más grande fue %@ por %@, el %@.", name, best.tx.merchant, money(best.cents), best.tx.occurredOn)
        return withNote(AskAnswer(text: text, figures: [best.cents], destination: .transactions), currencies: rows.map(\.currency), data)
    }

    private static func compare(_ period: AskPeriod, _ category: String?, _ merchant: String?, _ data: AskData) -> AskAnswer {
        guard let result = AskMath.compare(period, category: category, merchant: merchant, data) else { return unknown() }
        let target = subject(category, merchant).map { " (\($0))" } ?? ""
        let now = label(result.currentPeriod, data)
        let before = label(result.previousPeriod, data)
        let head = trf("%@%@: %@, contra %@ en %@.", now, target, money(result.current), money(result.previous), before)
        let tail: String
        if result.current == 0 && result.previous == 0 {
            return AskAnswer(text: trf("%@%@ y %@: sin gastos registrados.", now, target, before), destination: .reports)
        } else if let change = result.changePercent {
            if change > 0 { tail = trf("Sube %lld%%.", change) } else if change < 0 { tail = trf("Baja %lld%%.", -change) } else { tail = tr("Sin cambio.") }
        } else {
            tail = tr("No hubo gastos en el período anterior.")
        }
        var out = AskAnswer(text: head + " " + tail, figures: [result.current, result.previous], destination: .reports)
        if let change = result.changePercent { out.figures += [abs(change)] }
        return out
    }

    private static func budgetLeft(_ category: String?, _ data: AskData) -> AskAnswer {
        guard let lines = AskMath.budget(category: category, data) else {
            return AskAnswer(text: tr("No tienes un presupuesto para este mes."), destination: .budget)
        }
        let planned = lines.reduce(0) { $0 + $1.plannedCents }
        let spent = lines.reduce(0) { $0 + $1.spentCents }
        let left = planned - spent
        let head = lines.count == 1 ? tr(lines[0].category) : tr("Presupuesto")
        let body = left >= 0 ? trf("te quedan %@ de %@.", money(left), money(planned)) : trf("te pasaste por %@ de %@.", money(-left), money(planned))
        return AskAnswer(text: head + ": " + body, figures: [abs(left), planned], destination: .budget)
    }

    private static func upcoming(_ days: Int, _ data: AskData) -> AskAnswer {
        let span = min(max(days, 1), 60)
        let chat = ChatData(transactions: [], accounts: [], budgets: [], recurring: data.recurring, debts: data.debts, now: data.now, calendar: data.calendar, convert: data.convert)
        let due = chat.upcoming(days: span)
        if due.isEmpty { return AskAnswer(text: trf("No hay pagos en los próximos %lld días.", span), destination: .calendar) }
        let amounts = due.map { Cents.from($0.amount) }
        let total = amounts.reduce(0, +)
        var lines = [trf("En los próximos %lld días: %lld pagos por %@.", span, due.count, money(total))]
        var figures = [total]
        for (item, cents) in zip(due.prefix(5), amounts) {
            lines.append(trf("%@: %@, en %lld días", item.name, money(cents), item.days))
            figures.append(cents)
        }
        return AskAnswer(text: lines.joined(separator: "\n"), figures: figures, destination: .calendar)
    }

    private static func subscriptions(_ data: AskData) -> AskAnswer {
        if data.subscriptionCount == 0 { return AskAnswer(text: tr("No detecté suscripciones."), destination: .subscriptions) }
        let text = trf("Tus %lld suscripciones suman %@ al mes.", data.subscriptionCount, money(data.subscriptionsMonthlyCents))
        return AskAnswer(text: text, figures: [data.subscriptionsMonthlyCents], destination: .subscriptions)
    }

    /// Open findings of the last 14 days from UnusualSpending; every amount is one of its own figures.
    private static func unusual(_ data: AskData) -> AskAnswer {
        let list = data.unusual
        if list.isEmpty { return AskAnswer(text: tr("No hay cargos inusuales en los últimos 14 días."), destination: .unusual) }
        var lines = [list.count == 1 ? tr("Encontré un cargo inusual en los últimos 14 días.") : trf("Encontré %lld cargos inusuales en los últimos 14 días.", list.count)]
        for finding in list.prefix(3) { lines.append(UnusualCopy.summaryLine(finding)) }
        return AskAnswer(text: lines.joined(separator: "\n"), figures: list.prefix(3).map { $0.reason.amountCents }, destination: .unusual)
    }

    private static func debts(_ data: AskData) -> AskAnswer {
        let open = data.debts.filter { $0.currentCents > 0 }
        if open.isEmpty { return AskAnswer(text: tr("No tienes deudas registradas."), destination: .debts) }
        let total = AskMath.debtsCents(data)
        let minimums = AskMath.debtMinimumsCents(data)
        let text = trf("Debes %@ en %lld deudas. Los pagos mínimos suman %@ al mes.", money(total), open.count, money(minimums))
        return withNote(AskAnswer(text: text, figures: [total, minimums], destination: .debts), currencies: open.map(\.currency), data)
    }

    private static func balances(_ data: AskData) -> AskAnswer {
        if data.accounts.isEmpty { return AskAnswer(text: tr("Aún no tienes cuentas."), destination: .accounts) }
        let total = AskMath.accountsCents(data)
        return withNote(AskAnswer(text: trf("Tienes %@ en %lld cuentas.", money(total), data.accounts.count), figures: [total], destination: .accounts), currencies: data.accounts.map(\.currency), data)
    }

    private static func netWorth(_ data: AskData) -> AskAnswer {
        if data.accounts.isEmpty && data.debts.isEmpty && data.assetsCents == 0 { return AskAnswer(text: tr("Aún no hay cuentas ni deudas para calcular tu patrimonio."), destination: .accounts) }
        let accounts = AskMath.accountsCents(data)
        let debts = AskMath.debtsCents(data)
        let net = AskMath.netWorthCents(data)
        let text = data.assetsCents == 0 ? trf("Tu patrimonio es %@: %@ en cuentas menos %@ en deudas.", money(net), money(accounts), money(debts)) : trf("Tu patrimonio es %@: %@ en cuentas y %@ en activos, menos %@ en deudas.", money(net), money(accounts), money(data.assetsCents), money(debts))
        return withNote(AskAnswer(text: text, figures: [net, accounts, debts], destination: .accounts), currencies: data.accounts.map(\.currency) + data.debts.map(\.currency), data)
    }

    private static func safeToSpend(_ data: AskData) -> AskAnswer {
        guard let safe = AskMath.safeToSpend(data) else { return AskAnswer(text: tr("Aún no hay datos para calcular cuánto puedes gastar."), destination: .safeToSpend) }
        if safe.monthCents <= 0 {
            return AskAnswer(text: trf("Este mes ya no queda margen: libre para gastar es %@.", money(safe.monthCents)), figures: [abs(safe.monthCents)], destination: .safeToSpend)
        }
        let text = trf("Puedes gastar hasta %@ por día durante %lld días. Libre este mes: %@.", money(safe.perDayCents), safe.daysLeft, money(safe.monthCents))
        return AskAnswer(text: text, figures: [safe.perDayCents, safe.monthCents], destination: .safeToSpend)
    }

    private static func paycheck(_ data: AskData) -> AskAnswer {
        guard let out = data.paycheck?.output else {
            return AskAnswer(text: tr("No encuentro un pago reciente ni un ingreso recurrente. Agrega tu sueldo en Recurrentes y te ayudo a repartirlo."), destination: .paycheck)
        }
        let reserved = out.reservedCents, envelopes = out.cents(of: .envelope), goals = out.cents(of: .goal), rest = out.unassignedCents
        var text = trf("Tu pago de %@ se reparte así: %@ reservados para pagos y deudas, %@ para sobres, %@ para metas y %@ sin asignar.", money(out.paycheckCents), money(reserved), money(envelopes), money(goals), money(rest))
        var figures = [out.paycheckCents, reserved, envelopes, goals, rest]
        if out.shortfallCents > 0 {
            text += "\n" + trf("Tu pago no cubre todo: faltan %@.", money(out.shortfallCents))
            figures.append(out.shortfallCents)
        }
        if !out.skipped.isEmpty { text += "\n" + trf("Sin tipo de cambio, no incluidos: %@.", out.skipped.joined(separator: ", ")) }
        return AskAnswer(text: text, figures: figures, destination: .paycheck)
    }

    private static func goals(_ name: String?, _ data: AskData) -> AskAnswer {
        let all = AskMath.goals(data)
        if all.isEmpty { return AskAnswer(text: tr("Aún no tienes metas."), destination: .goals) }
        if let name, let one = all.first(where: { $0.name == name }) {
            let text = trf("%@: llevas %@ de %@, el %lld%%. Faltan %@.", one.name, money(one.savedCents), money(one.targetCents), one.percent, money(one.leftCents))
            return AskAnswer(text: text, figures: [one.savedCents, one.targetCents, one.leftCents], destination: .goals)
        }
        let saved = all.reduce(0) { $0 + $1.savedCents }
        let target = all.reduce(0) { $0 + $1.targetCents }
        let percent = target > 0 ? min(100, Int((Double(saved) / Double(target) * 100).rounded(.down))) : 0
        var lines = [trf("%lld metas: llevas %@ de %@, el %lld%%.", all.count, money(saved), money(target), percent)]
        var figures = [saved, target]
        for goal in all.prefix(4) {
            lines.append(trf("%@: %lld%%, faltan %@", goal.name, goal.percent, money(goal.leftCents)))
            figures.append(goal.leftCents)
        }
        return withNote(AskAnswer(text: lines.joined(separator: "\n"), figures: figures, destination: .goals), currencies: data.goals.map(\.currency), data)
    }
}
