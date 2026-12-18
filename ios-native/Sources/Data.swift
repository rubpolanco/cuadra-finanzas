import Foundation
import SwiftUI
import Security

enum ClientError: LocalizedError {
    case message(String)
    var errorDescription: String? { switch self { case .message(let text): return text } }
}


enum Keychain {
    static func set(_ value: String, for key: String) {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.techconnectdr.cuadra", kSecAttrAccount as String: key]
        SecItemDelete(query as CFDictionary)
        var insert = query
        insert[kSecValueData as String] = Data(value.utf8)
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(insert as CFDictionary, nil)
    }
    static func get(_ key: String) -> String? {
        var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.techconnectdr.cuadra", kSecAttrAccount as String: key, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func remove(_ key: String) {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.techconnectdr.cuadra", kSecAttrAccount as String: key]
        SecItemDelete(query as CFDictionary)
    }
}

final class SupabaseClient {
    static let baseURL = "https://ukcxorhnarortizfqvcj.supabase.co"
    static let publishableKey = "sb_publishable_bKJ6u-eh1m16Y7-KIGKkJA_U1c8KWaw"
    @Published var accessToken: String? {
        didSet { if let accessToken { Keychain.set(accessToken, for: "accessToken") } else { Keychain.remove("accessToken") } }
    }
    @Published var refreshToken: String? {
        didSet { if let refreshToken { Keychain.set(refreshToken, for: "refreshToken") } else { Keychain.remove("refreshToken") } }
    }
    @Published var userId: String? {
        didSet { if let userId { Keychain.set(userId, for: "userId") } else { Keychain.remove("userId") } }
    }
    init() {
        accessToken = Keychain.get("accessToken")
        refreshToken = Keychain.get("refreshToken")
        userId = Keychain.get("userId")
    }
    var isSignedIn: Bool { accessToken != nil && userId != nil }
    func signOut() {
        accessToken = nil; refreshToken = nil; userId = nil
    }
    func refreshSession() async throws {
        guard let token = refreshToken else { throw ClientError.message("Sesión expirada") }
        let body = try JSONEncoder().encode(["refresh_token": token])
        let data = try await perform("/auth/v1/token?grant_type=refresh_token", method: "POST", body: body, auth: false)
        let decoded = try JSONDecoder().decode(AuthResponse.self, from: data.0)
        guard let newToken = decoded.accessToken else { throw ClientError.message("Sesión expirada") }
        accessToken = newToken
        if let newRefresh = decoded.refreshToken { refreshToken = newRefresh }
    }
    private func perform(_ path: String, method: String = "GET", body: Data? = nil, auth: Bool = true, preferReturn: Bool = false) async throws -> (Data, Int) {
        guard let url = URL(string: Self.baseURL + path) else { throw ClientError.message("URL inválida") }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue(Self.publishableKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if auth, let token = accessToken { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if preferReturn { req.setValue("return=representation", forHTTPHeaderField: "Prefer") }
        if let body { req.httpBody = body }
        let (data, response) = try await URLSession.shared.data(for: req)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
    private func request(_ path: String, method: String = "GET", body: Data? = nil, auth: Bool = true, preferReturn: Bool = false) async throws -> Data {
        var result = try await perform(path, method: method, body: body, auth: auth, preferReturn: preferReturn)
        if result.1 == 401 && auth && refreshToken != nil {
            try? await refreshSession()
            result = try await perform(path, method: method, body: body, auth: auth, preferReturn: preferReturn)
        }
        guard (200...299).contains(result.1) else {
            let decoded = try? JSONDecoder().decode(ErrorBody.self, from: result.0)
            throw ClientError.message(decoded?.message ?? decoded?.errorDescription ?? "Error de conexión")
        }
        return result.0
    }
    func signIn(email: String, password: String, signUp: Bool) async throws {
        let payload = ["email": email, "password": password]
        let body = try JSONEncoder().encode(payload)
        let path = signUp ? "/auth/v1/signup" : "/auth/v1/token?grant_type=password"
        let data = try await request(path, method: "POST", body: body, auth: false)
        let decoded = try JSONDecoder().decode(AuthResponse.self, from: data)
        guard let token = decoded.accessToken else { throw ClientError.message("Revisa tu correo para confirmar tu cuenta.") }
        accessToken = token
        refreshToken = decoded.refreshToken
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
    func updateGoalCurrent(id: String, cents: Int) async throws {
        let body = try JSONEncoder().encode(["current_cents": cents])
        _ = try await request("/rest/v1/savings_goals?id=eq.\(id)", method: "PATCH", body: body, preferReturn: true)
    }
    func patchTransaction(id: String, reviewed: Bool) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["reviewed": reviewed])
        _ = try await request("/rest/v1/transactions?id=eq.\(id)", method: "PATCH", body: body, preferReturn: true)
    }
    func deleteTransaction(id: String) async throws {
        _ = try await request("/rest/v1/transactions?id=eq.\(id)", method: "DELETE")
    }
    func insertGoal(payload: [String: Any]) async throws -> Goal {
        let body = try JSONSerialization.data(withJSONObject: payload)
        let data = try await request("/rest/v1/savings_goals", method: "POST", body: body, preferReturn: true)
        let rows = try JSONDecoder().decode([Goal].self, from: data)
        guard let created = rows.first else { throw ClientError.message("No se pudo guardar la meta") }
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
    func addToGoal(_ goal: Goal, amount: Double) async {
        guard amount > 0, let index = goals.firstIndex(where: { $0.id == goal.id }) else { return }
        let cents = Int((amount * 100).rounded())
        if isDemo { goals[index].currentCents += cents; return }
        let previous = goals[index].currentCents
        goals[index].currentCents += cents
        do { try await client.updateGoalCurrent(id: goal.id ?? "", cents: goals[index].currentCents) } catch { goals[index].currentCents = previous }
    }
    func toggleReviewed(_ tx: Tx) async {
        guard let index = transactions.firstIndex(where: { ($0.id ?? "x") == (tx.id ?? "x") && $0.merchant == tx.merchant && $0.occurredOn == tx.occurredOn }) else { return }
        transactions[index].reviewed.toggle()
        if isDemo { return }
        guard let id = tx.id else { return }
        do { try await client.patchTransaction(id: id, reviewed: transactions[index].reviewed) } catch { transactions[index].reviewed.toggle() }
    }
    func deleteTransaction(_ tx: Tx) async {
        guard let index = transactions.firstIndex(where: { ($0.id ?? "x") == (tx.id ?? "x") && $0.merchant == tx.merchant && $0.occurredOn == tx.occurredOn }) else { return }
        let removed = transactions.remove(at: index)
        if isDemo { return }
        guard let id = tx.id else { transactions.insert(removed, at: index); return }
        do { try await client.deleteTransaction(id: id) } catch { transactions.insert(removed, at: index) }
    }
    @discardableResult func addGoal(name: String, target: Double, current: Double) async -> Bool {
        if isDemo { goals.append(Goal(id: UUID().uuidString, name: name, targetCents: Int(target * 100), currentCents: Int(current * 100), currency: "DOP", deadline: nil)); return true }
        guard let uid = client.userId else { return false }
        let payload: [String: Any] = ["user_id": uid, "name": name, "target_cents": Int(target * 100), "current_cents": Int(current * 100), "currency": "DOP"]
        do { let saved = try await client.insertGoal(payload: payload); goals.append(saved); return true } catch { return false }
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