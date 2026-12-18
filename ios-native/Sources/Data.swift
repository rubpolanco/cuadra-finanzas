import Foundation
import SwiftUI

enum ClientError: LocalizedError {
    case message(String)
    var errorDescription: String? { switch self { case .message(let text): return text } }
}

final class SupabaseClient {
    static let baseURL = "https://ukcxorhnarortizfqvcj.supabase.co"
    static let publishableKey = "sb_publishable_bKJ6u-eh1m16Y7-KIGKkJA_U1c8KWaw"
    @Published var accessToken: String? {
        didSet { UserDefaults.standard.set(accessToken, forKey: "cuadra.accessToken") }
    }
    @Published var userId: String? {
        didSet { UserDefaults.standard.set(userId, forKey: "cuadra.userId") }
    }
    init() {
        accessToken = UserDefaults.standard.string(forKey: "cuadra.accessToken")
        userId = UserDefaults.standard.string(forKey: "cuadra.userId")
    }
    var isSignedIn: Bool { accessToken != nil && userId != nil }
    func signOut() {
        accessToken = nil; userId = nil
        UserDefaults.standard.removeObject(forKey: "cuadra.accessToken")
        UserDefaults.standard.removeObject(forKey: "cuadra.userId")
    }
    private func request(_ path: String, method: String = "GET", body: Data? = nil, auth: Bool = true, preferReturn: Bool = false) async throws -> Data {
        guard let url = URL(string: Self.baseURL + path) else { throw ClientError.message("URL inválida") }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue(Self.publishableKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if auth, let token = accessToken { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if preferReturn { req.setValue("return=representation", forHTTPHeaderField: "Prefer") }
        if let body { req.httpBody = body }
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let decoded = try? JSONDecoder().decode(ErrorBody.self, from: data)
            let hostText = response.url?.absoluteString ?? "sin conexión"
            throw ClientError.message(decoded?.message ?? decoded?.errorDescription ?? "Error de conexión (\(hostText))")
        }
        return data
    }
    func signIn(email: String, password: String, signUp: Bool) async throws {
        let payload = ["email": email, "password": password]
        let body = try JSONEncoder().encode(payload)
        let path = signUp ? "/auth/v1/signup" : "/auth/v1/token?grant_type=password"
        let data = try await request(path, method: "POST", body: body, auth: false)
        let decoded = try JSONDecoder().decode(AuthResponse.self, from: data)
        accessToken = decoded.accessToken
        userId = decoded.user.id
    }
    func fetchTransactions() async throws -> [Tx] {
        let data = try await request("/rest/v1/transactions?select=*&order=occurred_on.desc&limit=200")
        return try JSONDecoder().decode([Tx].self, from: data)
    }
    func fetchAccounts() async throws -> [Account] {
        let data = try await request("/rest/v1/financial_accounts?select=*&order=created_at.asc")
        return try JSONDecoder().decode([Account].self, from: data)
    }
    func fetchDebts() async throws -> [Debt] {
        let data = try await request("/rest/v1/debts?select=*&order=apr.desc")
        return try JSONDecoder().decode([Debt].self, from: data)
    }
    func fetchGoals() async throws -> [Goal] {
        let data = try await request("/rest/v1/savings_goals?select=*&order=created_at.asc")
        return try JSONDecoder().decode([Goal].self, from: data)
    }
    func fetchBudgets(month: String) async throws -> [BudgetRow] {
        let data = try await request("/rest/v1/budgets?select=*&month=eq.\(month)")
        return try JSONDecoder().decode([BudgetRow].self, from: data)
    }
    func insertTransaction(_ tx: NewTransaction) async throws -> Tx {
        let data = try await request("/rest/v1/transactions", method: "POST", body: try JSONEncoder().encode(tx), preferReturn: true)
        let rows = try JSONDecoder().decode([Tx].self, from: data)
        guard let created = rows.first else { throw ClientError.message("No se pudo guardar el movimiento") }
        return created
    }
    func recordDebtPayment(debtId: String, amountCents: Int, date: String) async throws {
        let payload: [String: Any] = ["p_debt": debtId, "p_account": NSNull(), "p_amount_cents": amountCents, "p_paid_on": date, "p_note": NSNull()]
        let body = try JSONSerialization.data(withJSONObject: payload)
        _ = try await request("/rest/v1/rpc/record_debt_payment", method: "POST", body: body)
    }
}

@MainActor
final class Store: ObservableObject {
    @Published var transactions: [Tx] = []
    @Published var accounts: [Account] = []
    @Published var debts: [Debt] = []
    @Published var goals: [Goal] = []
    @Published var budgets: [BudgetRow] = []
    @Published var isDemo = false
    @Published var signedIn = false
    @Published var loading = false
    init() { signedIn = client.isSignedIn }
    let client = SupabaseClient()
    static let rates: [String: Double] = ["DOP": 1, "USD": 60.5, "EUR": 64.2, "GBP": 77.1, "CAD": 43.1]
    func converted(_ amount: Double, from currency: String) -> Double { amount * (Self.rates[currency] ?? 1) }
    var accountsTotalDOP: Double { accounts.reduce(0) { $0 + converted($1.balance, from: $1.currency) } }
    var debtsTotalDOP: Double { debts.reduce(0) { $0 + converted($1.balance, from: $1.currency) } }
    var netWorthDOP: Double { accountsTotalDOP - debtsTotalDOP }
    func load() async {
        loading = true; defer { loading = false }
        if isDemo {
            if transactions.isEmpty {
                transactions = demoTransactions(); accounts = demoAccounts(); debts = demoDebts(); goals = demoGoals()
                budgets = [BudgetRow(category: "Vivienda", plannedCents: 3200000), BudgetRow(category: "Alimentación", plannedCents: 1800000), BudgetRow(category: "Transporte", plannedCents: 900000), BudgetRow(category: "Hogar y servicios", plannedCents: 2700000), BudgetRow(category: "Salud", plannedCents: 450000), BudgetRow(category: "Vida y ocio", plannedCents: 1450000)]
            }
            return
        }
        guard client.isSignedIn else { return }
        async let tx = client.fetchTransactions()
        async let acc = client.fetchAccounts()
        async let dbt = client.fetchDebts()
        async let gls = client.fetchGoals()
        let monthFormatter = DateFormatter(); monthFormatter.dateFormat = "yyyy-MM"; monthFormatter.locale = Locale(identifier: "en_US_POSIX")
        async let bdg = client.fetchBudgets(month: monthFormatter.string(from: Date()))
        transactions = (try? await tx) ?? transactions
        accounts = (try? await acc) ?? accounts
        debts = (try? await dbt) ?? debts
        goals = (try? await gls) ?? goals
        budgets = (try? await bdg) ?? budgets
    }
    func signIn(email: String, password: String, signUp: Bool) async throws {
        try await client.signIn(email: email, password: password, signUp: signUp)
        signedIn = true
        await load()
    }
    func enterDemo() { isDemo = true }
    func signOutAll() {
        client.signOut(); signedIn = false; isDemo = false
        transactions = []; accounts = []; debts = []; goals = []; budgets = []
    }
    @discardableResult func addTransaction(merchant: String, signedAmount: Double, category: String, account: String, currency: String, date: String, tags: [String]) async -> Bool {
        let cents = Int((signedAmount * 100).rounded())
        let local = Tx(id: nil, merchant: merchant, category: category, accountName: account, amountCents: cents, currency: currency, occurredOn: date, reviewed: false, tags: tags)
        if isDemo { transactions.insert(local, at: 0); return true }
        guard let uid = client.userId else { return false }
        let payload = NewTransaction(userId: uid, merchant: merchant, category: category, accountName: account, amountCents: cents, currency: currency, occurredOn: date, reviewed: false, tags: tags)
        do { let saved = try await client.insertTransaction(payload); transactions.insert(saved, at: 0); return true } catch { return false }
    }
    func payDebt(_ debt: Debt, amount: Double) async {
        let cents = Int((amount * 100).rounded())
        if isDemo {
            if let index = debts.firstIndex(where: { $0.id == debt.id }) { debts[index].currentCents = max(0, debts[index].currentCents - cents) }
            return
        }
        guard let id = debt.id else { return }
        let formatter = DateFormatter(); formatter.dateFormat = "yyyy-MM-dd"; formatter.locale = Locale(identifier: "en_US_POSIX")
        try? await client.recordDebtPayment(debtId: id, amountCents: cents, date: formatter.string(from: Date()))
        await load()
    }
}