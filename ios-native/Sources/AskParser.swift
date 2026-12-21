import Foundation

/// Names from the user's own data that a question may mention.
struct AskVocabulary {
    var merchants: [String] = []
    var goals: [String] = []

    init(merchants: [String] = [], goals: [String] = []) {
        self.merchants = merchants
        self.goals = goals
    }

    init(_ data: AskData) {
        merchants = Array(Set(data.transactions.map(\.merchant)))
        goals = data.goals.map(\.name)
    }
}

/// Reads a Spanish or English question into an `AskIntent`. Keyword based and conservative: a word it does not
/// understand about time or scope makes the whole question unknown, so an answer never quietly uses the wrong period.
enum AskParser {
    private struct Query {
        let q: String
        let tokens: [String]
        let padded: String

        init(_ text: String) {
            q = AskText.fold(text)
            tokens = q.split(separator: " ").map { String($0) }
            padded = " " + q + " "
        }

        func has(_ phrases: String...) -> Bool {
            for phrase in phrases where padded.contains(" " + phrase + " ") { return true }
            return false
        }

        func word(_ words: String...) -> Bool {
            for token in tokens where words.contains(token) { return true }
            return false
        }

        func stem(_ prefixes: String...) -> Bool {
            for token in tokens {
                for prefix in prefixes where token.hasPrefix(prefix) { return true }
            }
            return false
        }
    }

    static func parse(_ text: String, vocabulary: AskVocabulary = AskVocabulary(), now: Date = Date(), calendar: Calendar = .current) -> AskIntent {
        let query = Query(text)
        guard !query.tokens.isEmpty, query.q.count <= 300 else { return .unknown }
        let months = namedMonths(query, now: now, calendar: calendar)

        // Safe to spend: a question about the allowance, not the budget.
        if query.has("libre para gastar", "safe to spend", "puedo gastar", "can i spend", "i can spend", "disponible para gastar", "available to spend") {
            return .safeToSpend
        }

        // Unusual charges: asked about before any spending word is read, since "gastos inusuales" also says "gastos".
        if query.stem("inusual", "unusual") || query.has("cargos raros", "cargo raro", "cobros raros", "cargos duplicados", "cobros duplicados", "duplicate charges", "strange charges", "suspicious charges", "algo raro") {
            return .unusual
        }
        // Splitting a paycheck: a verb for sharing out plus a word for the pay itself.
        if (query.stem("repart", "distribu", "divid", "split", "alloc", "asign") && query.word("pago", "sueldo", "salario", "nomina", "quincena", "cobro", "paycheck", "payday", "salary", "pay"))
            || query.has("what should i do with my paycheck", "que hago con mi pago", "que hago con mi sueldo") {
            return .paycheck
        }

        let category = matchCategory(query)
        let merchant = category == nil ? matchMerchant(query, vocabulary.merchants) : nil
        func usesPeriod(_ build: (AskPeriod) -> AskIntent) -> AskIntent {
            guard let span = resolvePeriod(query, months: months, now: now, calendar: calendar) else { return .unknown }
            return build(span)
        }

        if query.stem("compar") || query.word("vs", "versus", "than", "contra", "diferencia", "difference")
            || query.has("mas que", "menos que", "frente a") {
            return compare(query, months: months, category: category, merchant: merchant, now: now, calendar: calendar)
        }
        if query.has("mayor categoria", "categoria mas", "categoria principal", "categoria con mas", "biggest category", "largest category", "top category", "top categories", "most spent category",
                     "en que gaste mas", "en que gasto mas", "en que se me va", "where did i spend the most", "where do i spend the most", "where did i spend most", "where do i spend most") {
            return usesPeriod { .biggestCategory($0) }
        }
        if query.has("mayor gasto", "gasto mas grande", "gasto mas alto", "compra mas grande", "compra mas cara", "biggest expense", "largest expense", "biggest purchase", "largest purchase", "most expensive purchase", "biggest transaction") {
            return usesPeriod { .largestExpense($0) }
        }
        let leftWord = query.stem("qued", "sobr", "restan", "disponibl") || query.word("left", "remaining", "remain")
        let spendWord = query.stem("gast") || query.word("spend", "spent", "spending")
        let budgetWord = query.stem("presupuest") || query.word("budget", "budgets")
        if (leftWord && (spendWord || budgetWord || category != nil)) || budgetWord {
            return .budgetLeft(category: category)
        }
        if query.stem("suscripc", "subscri") { return .subscriptions }
        if query.stem("proxim", "venc", "factur", "pronto") || query.word("upcoming", "due", "bills", "bill", "soon", "vienen", "coming") {
            return .upcoming(days: upcomingDays(query))
        }
        if query.has("patrimonio", "net worth", "networth", "valor neto") { return .netWorth }
        if query.stem("deud", "debt") || query.word("debo", "owe", "owing") { return .debts }
        if query.stem("meta", "goal", "objetiv") {
            return .goals(name: matchGoal(query, vocabulary.goals))
        }
        if (query.stem("ingres", "gan", "cobr") || query.word("income", "earn", "earned", "earnings", "salary", "sueldo", "received")) && !spendWord {
            return usesPeriod { .income($0) }
        }
        if query.has("cuanto tengo", "how much do i have", "how much money do i have", "dinero tengo", "mis cuentas", "my accounts")
            || query.stem("saldo", "balanc") || query.word("cuentas", "accounts") {
            return .balances
        }
        if spendWord || category != nil || merchant != nil || query.word("pague", "paid", "compre", "bought") {
            // An unknown name ("gasté en Spotify" with no such merchant) must not turn into the month total.
            if category == nil, merchant == nil, hasUnknownWords(query) { return .unknown }
            return usesPeriod { .spending($0, category: category, merchant: merchant) }
        }
        return .unknown
    }

    private static let filler: Set<String> = [
        "cuanto", "cuanta", "cuantos", "gaste", "gasto", "gastos", "gastado", "en", "el", "la", "los", "las", "de", "del", "mi", "mis", "me", "he", "este", "esta", "mes", "pasado",
        "ano", "hoy", "semana", "semanas", "ultimos", "ultimas", "dias", "dia", "que", "fue", "fueron", "es", "total", "un", "una", "y", "por", "al", "a", "pague", "pagado", "llevo", "dinero",
        "how", "much", "did", "i", "do", "have", "spend", "spent", "spending", "my", "this", "last", "month", "year", "week", "weeks", "today", "in", "on", "at", "the", "of", "for",
        "all", "was", "were", "is", "are", "days", "day", "past", "previous", "paid", "expenses", "money", "may", "so", "far", "ya", "van", "va", "to", "date",
    ]

    /// True when the question has a word that is neither a known filler, a number nor a month name.
    private static func hasUnknownWords(_ query: Query) -> Bool {
        let months = Set(monthNames.map { $0.name })
        for token in query.tokens where token.count >= 3 && Int(token) == nil && !filler.contains(token) && !months.contains(token) { return true }
        return false
    }

    // MARK: Periods

    private static let monthNames: [(name: String, month: Int)] = [
        ("enero", 1), ("january", 1), ("febrero", 2), ("february", 2), ("marzo", 3), ("march", 3), ("abril", 4), ("april", 4),
        ("mayo", 5), ("junio", 6), ("june", 6), ("julio", 7), ("july", 7), ("agosto", 8), ("august", 8),
        ("septiembre", 9), ("setiembre", 9), ("september", 9), ("octubre", 10), ("october", 10),
        ("noviembre", 11), ("november", 11), ("diciembre", 12), ("december", 12),
    ]

    private static func year(_ token: String) -> Int? {
        guard token.count == 4, let value = Int(token), (1900...2200).contains(value) else { return nil }
        return value
    }

    /// Months named in the question, in order, each with an explicit year when one follows ("noviembre de 2025").
    private static func namedMonths(_ query: Query, now: Date, calendar: Calendar) -> [AskPeriod] {
        let tokens = query.tokens
        var found: [AskPeriod] = []
        for (index, token) in tokens.enumerated() {
            var month = monthNames.first(where: { $0.name == token })?.month
            let next = index + 1 < tokens.count ? tokens[index + 1] : ""
            if month == nil, token == "may" {
                let before = index > 0 ? tokens[index - 1] : ""
                if ["in", "en", "de", "of", "during", "for", "durante"].contains(before) || year(next) != nil { month = 5 }
            }
            guard let found1 = month else { continue }
            var explicit = year(next)
            if explicit == nil, next == "de", index + 2 < tokens.count { explicit = year(tokens[index + 2]) }
            found.append(resolve(month: found1, year: explicit, now: now, calendar: calendar))
        }
        return found
    }

    private static func resolve(month: Int, year: Int?, now: Date, calendar: Calendar) -> AskPeriod {
        let c = calendar.dateComponents([.year, .month], from: now)
        let cy = c.year ?? 2026
        let cm = c.month ?? 1
        let y = year ?? (month <= cm ? cy : cy - 1)
        if y == cy && month == cm { return .thisMonth }
        let prev = AskMath.previousMonth(year: cy, month: cm)
        if y == prev.year && month == prev.month { return .lastMonth }
        return .month(year: y, month: month)
    }

    /// nil when the question names a span the assistant cannot compute (yesterday, last week, three months, another year).
    private static func resolvePeriod(_ query: Query, months: [AskPeriod], now: Date, calendar: Calendar) -> AskPeriod? {
        if query.has("ayer", "anteayer", "yesterday", "semana pasada", "last week", "ano pasado", "last year", "trimestre", "quarter", "next month", "proximo mes") { return nil }
        if months.count > 1 { return nil }
        if let only = months.first { return only }
        if let span = lastDays(query) { return span }
        if query.word("meses", "months", "anos", "years", "semanas", "weeks") { return nil }
        for token in query.tokens {
            if let named = year(token) {
                let current = calendar.component(.year, from: now)
                return named == current ? .year : nil
            }
        }
        if query.has("mes pasado", "ultimo mes", "mes anterior", "last month", "previous month") { return .lastMonth }
        if query.has("este ano", "this year", "en el ano", "ano actual", "del ano") { return .year }
        if query.word("hoy", "today") { return .today }
        if query.stem("semana") || query.word("week") { return .week }
        return .thisMonth
    }

    /// "últimos 30 días", "last 2 weeks", "past 10 days".
    private static func lastDays(_ query: Query) -> AskPeriod? {
        let tokens = query.tokens
        for index in 0..<tokens.count {
            guard let n = Int(tokens[index]), n >= 1, index + 1 < tokens.count else { continue }
            let unit = tokens[index + 1]
            let before = index > 0 ? tokens[index - 1] : ""
            guard ["ultimos", "ultimas", "last", "past", "previous", "pasados"].contains(before) else { continue }
            if unit.hasPrefix("dia") || unit.hasPrefix("day") { return n <= 366 ? .days(n) : nil }
            if unit.hasPrefix("semana") || unit.hasPrefix("week") { return n <= 52 ? .days(n * 7) : nil }
        }
        return nil
    }

    private static func upcomingDays(_ query: Query) -> Int {
        let tokens = query.tokens
        for index in 0..<tokens.count {
            guard let n = Int(tokens[index]), index + 1 < tokens.count else { continue }
            let unit = tokens[index + 1]
            if unit.hasPrefix("dia") || unit.hasPrefix("day") { return min(max(n, 1), 60) }
            // n is typed text: clamp before multiplying, or a huge number overflows Int and traps.
            if unit.hasPrefix("semana") || unit.hasPrefix("week") { return min(max(min(n, 60) * 7, 1), 60) }
        }
        if query.has("next month", "proximo mes", "este mes", "this month", "del mes") { return 30 }
        if query.has("hoy", "today") { return 1 }
        if query.has("manana", "tomorrow") { return 2 }
        return 7
    }

    private static func compare(_ query: Query, months: [AskPeriod], category: String?, merchant: String?, now: Date, calendar: Calendar) -> AskIntent {
        if months.count > 2 { return .unknown }
        if months.count == 2 {
            // Only "a month against the one right before it" is computed; anything else is unknown.
            guard let first = ym(months[0], now: now, calendar: calendar), let second = ym(months[1], now: now, calendar: calendar) else { return .unknown }
            let later = (first.year, first.month) > (second.year, second.month) ? first : second
            let earlier = (first.year, first.month) > (second.year, second.month) ? second : first
            let prev = AskMath.previousMonth(year: later.year, month: later.month)
            guard prev.year == earlier.year, prev.month == earlier.month else { return .unknown }
            return .compare(resolve(month: later.month, year: later.year, now: now, calendar: calendar), category: category, merchant: merchant)
        }
        if query.has("ayer", "yesterday", "semana pasada", "last week", "ano pasado", "last year", "trimestre", "quarter") { return .unknown }
        if let only = months.first { return .compare(only, category: category, merchant: merchant) }
        return .compare(.thisMonth, category: category, merchant: merchant)
    }

    private static func ym(_ period: AskPeriod, now: Date, calendar: Calendar) -> (year: Int, month: Int)? {
        let c = calendar.dateComponents([.year, .month], from: now)
        let cy = c.year ?? 2026
        let cm = c.month ?? 1
        switch period {
        case .thisMonth: return (cy, cm)
        case .lastMonth: return AskMath.previousMonth(year: cy, month: cm)
        case .month(let y, let m): return (y, m)
        default: return nil
        }
    }

    // MARK: Names

    /// Everyday words that mean a catalog category, besides the category names themselves in both languages.
    private static let aliases: [(word: String, category: String)] = [
        ("comida", "Alimentación"), ("food", "Alimentación"), ("mercado", "Supermercado"), ("colmado", "Supermercado"), ("groceries", "Supermercado"), ("grocery", "Supermercado"),
        ("comer fuera", "Restaurantes"), ("eating out", "Restaurantes"), ("dining", "Restaurantes"), ("restaurante", "Restaurantes"), ("restaurant", "Restaurantes"),
        ("cafe", "Café y snacks"), ("coffee", "Café y snacks"), ("gasolina", "Combustible"), ("fuel", "Combustible"), ("gas station", "Combustible"),
        ("renta", "Alquiler"), ("rent", "Alquiler"), ("luz", "Electricidad"), ("electricity", "Electricidad"), ("internet", "Internet y teléfono"), ("telefono", "Internet y teléfono"),
        ("medicinas", "Farmacia"), ("pharmacy", "Farmacia"), ("doctor", "Salud"), ("gym", "Gimnasio y bienestar"), ("gimnasio", "Gimnasio y bienestar"),
        ("ropa", "Ropa y calzado"), ("clothes", "Ropa y calzado"), ("clothing", "Ropa y calzado"), ("travel", "Viajes"), ("viaje", "Viajes"), ("pets", "Mascotas"), ("mascota", "Mascotas"),
        ("gifts", "Regalos y donaciones"), ("regalos", "Regalos y donaciones"), ("school", "Educación"), ("taxi", "Transporte"), ("diversion", "Entretenimiento"), ("ocio", "Vida y ocio"),
    ]

    private static let englishBundle: Bundle? = Bundle.main.path(forResource: "en", ofType: "lproj").flatMap { Bundle(path: $0) }

    private static let categoryKeys: [(key: String, name: String)] = {
        var names = Catalog.expense.map(\.name)
        names += ["Hogar y servicios", "Vida y ocio"]
        var out: [(key: String, name: String)] = []
        for name in names {
            out.append((AskText.fold(name), name))
            if let english = englishBundle?.localizedString(forKey: name, value: name, table: nil), english != name {
                out.append((AskText.fold(english), name))
            }
        }
        for alias in aliases { out.append((AskText.fold(alias.word), alias.category)) }
        return out.filter { !$0.key.isEmpty }
    }()

    /// A word of the question equals `key`, or its plural or singular.
    private static func mentions(_ query: Query, _ key: String) -> Bool {
        if query.padded.contains(" " + key + " ") || query.padded.contains(" " + key + "s ") || query.padded.contains(" " + key + "es ") { return true }
        return key.hasSuffix("s") && query.padded.contains(" " + String(key.dropLast()) + " ")
    }

    private static func matchCategory(_ query: Query) -> String? {
        var best: (length: Int, name: String)?
        for entry in categoryKeys where mentions(query, entry.key) {
            if best == nil || entry.key.count > best?.length ?? 0 { best = (entry.key.count, entry.name) }
        }
        return best?.name
    }

    private static let notMerchants: Set<String> = [
        "gasto", "gastos", "pago", "pagos", "mes", "este", "hoy", "compra", "compras", "ingreso", "ingresos", "transferencia", "deposito", "retiro", "total",
        "bill", "bills", "payment", "transfer", "income", "other", "otro", "otros", "efectivo", "cash", "cuenta", "account", "pago de", "recibida", "recibido",
    ]

    private static func matchMerchant(_ query: Query, _ merchants: [String]) -> String? {
        var best: (length: Int, name: String)?
        var skip = Set(categoryKeys.map { $0.key })
        skip.formUnion(notMerchants)
        for merchant in merchants {
            let full = AskText.fold(merchant)
            var candidates: [(key: String, display: String)] = []
            if full.count >= 3 { candidates.append((full, merchant)) }
            if let first = full.split(separator: " ").first, full.contains(" "), first.count >= 4 {
                let display = merchant.split(separator: " ").first.map { String($0) } ?? merchant
                candidates.append((String(first), display))
            }
            for candidate in candidates where !skip.contains(candidate.key) && mentions(query, candidate.key) {
                if best == nil || candidate.key.count > best?.length ?? 0 { best = (candidate.key.count, candidate.display) }
            }
        }
        return best?.name
    }

    private static func matchGoal(_ query: Query, _ goals: [String]) -> String? {
        var best: (length: Int, name: String)?
        for goal in goals {
            let key = AskText.fold(goal)
            guard key.count >= 3, query.padded.contains(" " + key + " ") else { continue }
            if best == nil || key.count > best?.length ?? 0 { best = (key.count, goal) }
        }
        return best?.name
    }
}
