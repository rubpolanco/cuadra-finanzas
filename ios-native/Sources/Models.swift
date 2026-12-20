import Foundation

struct AuthResponse: Decodable {
    let accessToken: String?
    let refreshToken: String?
    let user: AuthUser
    enum CodingKeys: String, CodingKey { case accessToken = "access_token", refreshToken = "refresh_token", user }
    struct AuthUser: Decodable {
        let id: String; let email: String?; let userMetadata: Meta?
        struct Meta: Decodable { let fullName: String?; enum CodingKeys: String, CodingKey { case fullName = "full_name" } }
        enum CodingKeys: String, CodingKey { case id, email, userMetadata = "user_metadata" }
    }
}

struct Tx: Identifiable, Codable, Hashable {
    var id: String?
    var merchant: String
    var category: String
    var accountName: String
    var amountCents: Int
    var currency: String
    var occurredOn: String
    var reviewed: Bool
    var tags: [String]?
    var splits: [Split]? = nil
    enum CodingKeys: String, CodingKey { case id, merchant, category, accountName = "account_name", amountCents = "amount_cents", currency, occurredOn = "occurred_on", reviewed, tags, splits }
    var amount: Double { Double(amountCents) / 100 }
}

struct Account: Identifiable, Codable, Hashable {
    var id: String?
    var name: String
    var institution: String
    var accountType: String
    var currency: String
    var balanceCents: Int
    var lastFour: String?
    var origin: String
    enum CodingKeys: String, CodingKey { case id, name, institution, accountType = "account_type", currency, balanceCents = "balance_cents", lastFour = "last_four", origin }
    var balance: Double { Double(balanceCents) / 100 }
}

struct Debt: Identifiable, Codable, Hashable {
    var id: String?
    var name: String
    var debtType: String
    var currency: String
    var originalCents: Int
    var currentCents: Int
    var apr: Double
    var minimumCents: Int
    var dueDay: Int?
    var closingDay: Int?
    enum CodingKeys: String, CodingKey { case id, name, debtType = "debt_type", currency, originalCents = "original_balance_cents", currentCents = "current_balance_cents", apr, minimumCents = "minimum_payment_cents", dueDay = "due_day", closingDay = "closing_day" }
    var balance: Double { Double(currentCents) / 100 }
    var minimum: Double { Double(minimumCents) / 100 }
    var paidRatio: Double { originalCents > 0 ? min(1, max(0, 1 - Double(currentCents) / Double(originalCents))) : 0 }
}

struct Goal: Identifiable, Codable, Hashable {
    var id: String?
    var name: String
    var targetCents: Int
    var currentCents: Int
    var currency: String
    var deadline: String?
    var photoUrl: String? = nil
    enum CodingKeys: String, CodingKey { case id, name, targetCents = "target_cents", currentCents = "current_cents", currency, deadline, photoUrl = "photo_url" }
    var progress: Double { targetCents > 0 ? min(1, Double(currentCents) / Double(targetCents)) : 0 }
}

struct BudgetRow: Codable, Hashable {
    var category: String
    var plannedCents: Int
    var rollover: Bool? = nil
    enum CodingKeys: String, CodingKey { case category, plannedCents = "planned_cents", rollover }
}

struct NewTransaction: Encodable {
    var userId: String
    var merchant: String
    var category: String
    var accountName: String
    var amountCents: Int
    var currency: String
    var occurredOn: String
    var reviewed: Bool
    var tags: [String]
    var splits: [Split] = []
    enum CodingKeys: String, CodingKey { case userId = "user_id", merchant, category, accountName = "account_name", amountCents = "amount_cents", currency, occurredOn = "occurred_on", reviewed, tags, splits }
}

struct ErrorBody: Decodable { let message: String?; let errorDescription: String? }

func demoTransactions() -> [Tx] {
    let day: (Int) -> String = { offset in
        let date = Calendar.current.date(byAdding: .day, value: offset, to: Date()) ?? Date()
        let f = Fmt.day
        return f.string(from: date)
    }
    return [
        Tx(id: "demo-1", merchant: "Supermercado Central", category: "Alimentación", accountName: "Visa · 7742", amountCents: -284000, currency: Money.base, occurredOn: day(0), reviewed: false, tags: ["casa"]),
        Tx(id: "demo-2", merchant: "Internet", category: "Servicios", accountName: "Banco Uno · 4821", amountCents: -219500, currency: Money.base, occurredOn: day(0), reviewed: true, tags: nil),
        Tx(id: "demo-3", merchant: "Transferencia recibida", category: "Ingresos", accountName: "Banco Dos · 1056", amountCents: 1850000, currency: Money.base, occurredOn: day(-1), reviewed: false, tags: nil),
        Tx(id: "demo-4", merchant: "Uber", category: "Transporte", accountName: "Visa · 7742", amountCents: -48500, currency: Money.base, occurredOn: day(-1), reviewed: true, tags: nil),
        Tx(id: "demo-5", merchant: "Farmacia Central", category: "Salud", accountName: "Banco Uno · 4821", amountCents: -126000, currency: Money.base, occurredOn: day(-3), reviewed: false, tags: ["salud"]),
        Tx(id: "demo-6", merchant: "Tienda del hogar", category: "Hogar", accountName: "Visa · 7742", amountCents: -374000, currency: Money.base, occurredOn: day(-4), reviewed: true, tags: nil),
    ] + demoSubscriptionHistory(day: day)
}

/// Older, evenly spaced charges so the subscription tracker has something to show in the demo.
private func demoSubscriptionHistory(day: (Int) -> String) -> [Tx] {
    func charge(_ id: String, _ merchant: String, _ category: String, _ amountCents: Int, _ offset: Int) -> Tx {
        Tx(id: id, merchant: merchant, category: category, accountName: "Visa · 7742", amountCents: -amountCents, currency: Money.base, occurredOn: day(offset), reviewed: true, tags: nil)
    }
    return [
        charge("demo-s1", "Netflix", "Ocio", 79900, -62), charge("demo-s2", "Netflix", "Ocio", 79900, -32), charge("demo-s3", "Netflix", "Ocio", 99900, -2),
        charge("demo-s4", "Spotify", "Ocio", 29900, -75), charge("demo-s5", "Spotify", "Ocio", 29900, -45), charge("demo-s6", "Spotify", "Ocio", 29900, -15),
        charge("demo-s7", "Gimnasio", "Salud", 250000, -80), charge("demo-s8", "Gimnasio", "Salud", 250000, -50), charge("demo-s9", "Gimnasio", "Salud", 250000, -20),
    ]
}

func demoAccounts() -> [Account] {
    [
        Account(id: "demo-a1", name: "Nómina", institution: "Banco Uno", accountType: "checking", currency: Money.base, balanceCents: 8364000, lastFour: "4821", origin: "local_bank"),
        Account(id: "demo-a2", name: "Ahorros", institution: "Banco Dos", accountType: "savings", currency: Money.base, balanceCents: 16420000, lastFour: "1056", origin: "local_bank"),
        Account(id: "demo-a3", name: "Ahorros USD", institution: "Banco Uno", accountType: "savings", currency: "USD", balanceCents: 285000, lastFour: "9014", origin: "local_bank"),
        Account(id: "demo-a4", name: "Pagos internacionales", institution: "PayPal", accountType: "wallet", currency: "USD", balanceCents: 62000, lastFour: nil, origin: "paypal"),
    ]
}

func demoDebts() -> [Debt] {
    [
        Debt(id: "demo-d1", name: "Visa Platinum", debtType: "credit_card", currency: Money.base, originalCents: 7500000, currentCents: 1845000, apr: 48, minimumCents: 420000, dueDay: 19, closingDay: 24),
        Debt(id: "demo-d2", name: "Préstamo vehículo", debtType: "personal_loan", currency: Money.base, originalCents: 62000000, currentCents: 42860000, apr: 12.8, minimumCents: 1874000, dueDay: 24, closingDay: nil),
    ]
}

func demoGoals() -> [Goal] {
    [
        Goal(id: "demo-g1", name: "Fondo de emergencia", targetCents: 30000000, currentCents: 18400000, currency: Money.base, deadline: nil),
        Goal(id: "demo-g2", name: "Viaje a España", targetCents: 18000000, currentCents: 9200000, currency: Money.base, deadline: nil),
        Goal(id: "demo-g3", name: "Inicial para vehículo", targetCents: 60000000, currentCents: 24500000, currency: Money.base, deadline: nil),
    ]
}

struct Split: Codable, Hashable { var category: String; var amount: Double }

struct Transfer: Identifiable, Codable, Hashable {
    var id: String?
    var fromId: String
    var toId: String
    var sourceCents: Int
    var destCents: Int
    var sourceCurrency: String
    var destCurrency: String
    var date: String
    var note: String?
    enum CodingKeys: String, CodingKey { case id, fromId = "from_account_id", toId = "to_account_id", sourceCents = "source_amount_cents", destCents = "destination_amount_cents", sourceCurrency = "source_currency", destCurrency = "destination_currency", date = "transferred_on", note }
}

struct DebtPayment: Identifiable, Codable, Hashable {
    var id: String
    var debtId: String
    var amountCents: Int
    var paidOn: String
    enum CodingKeys: String, CodingKey { case id, debtId = "debt_id", amountCents = "amount_cents", paidOn = "paid_on" }
}

struct RecurringItem: Identifiable, Codable, Hashable {
    var id: String?
    var name: String
    var amountCents: Int
    var currency: String
    var category: String
    var accountId: String?
    var type: String
    var frequency: String
    var nextOn: String
    var active: Bool
    enum CodingKeys: String, CodingKey { case id, name, amountCents = "amount_cents", currency, category, accountId = "account_id", type = "item_type", frequency, nextOn = "next_on", active }
    var amount: Double { Double(amountCents) / 100 }
}

struct TxRule: Identifiable, Codable, Hashable {
    var id: String?
    var merchantContains: String
    var category: String
    var accountName: String?
    var tags: [String]?
    /// Optional conditions (RuleEngine). Absent in old data and old files, which behave as "contains", any amount, any type, no priority.
    var matchKind: String? = nil
    var minCents: Int? = nil
    var maxCents: Int? = nil
    var appliesTo: String? = nil
    var priority: Int? = nil
    enum CodingKeys: String, CodingKey { case id, merchantContains = "merchant_contains", category, accountName = "account_name", tags, matchKind = "match_kind", minCents = "min_cents", maxCents = "max_cents", appliesTo = "applies_to", priority }
}

struct Household: Identifiable, Codable, Hashable {
    var id: String?
    var name: String
    var ownerId: String
    var inviteCode: String
    enum CodingKeys: String, CodingKey { case id, name, ownerId = "owner_id", inviteCode = "invite_code" }
}

struct HouseholdMember: Codable, Hashable {
    var userId: String
    var role: String
    enum CodingKeys: String, CodingKey { case userId = "user_id", role }
}

struct SharedExpense: Identifiable, Codable, Hashable {
    var id: String?
    var householdId: String
    var merchant: String
    var category: String
    var amountCents: Int
    var date: String
    var paidBy: String
    enum CodingKeys: String, CodingKey { case id, householdId = "household_id", merchant, category, amountCents = "amount_cents", date = "occurred_on", paidBy = "user_id" }
    var amount: Double { Double(amountCents) / 100 }
}

func demoRecurring() -> [RecurringItem] {
    let formatter = Fmt.day
    let plus = { (days: Int) in formatter.string(from: Calendar.current.date(byAdding: .day, value: days, to: Date()) ?? Date()) }
    return [
        RecurringItem(id: "demo-r1", name: "Netflix", amountCents: 89900, currency: Money.base, category: "Entretenimiento", accountId: nil, type: "expense", frequency: "monthly", nextOn: plus(1), active: true),
        RecurringItem(id: "demo-r2", name: "Spotify", amountCents: 59900, currency: Money.base, category: "Entretenimiento", accountId: nil, type: "expense", frequency: "monthly", nextOn: plus(9), active: true),
    ]
}
