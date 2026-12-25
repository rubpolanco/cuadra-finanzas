import Foundation
import SwiftUI
import Security
import Combine
import Network

enum ClientError: LocalizedError {
    case message(String)
    var errorDescription: String? { switch self { case .message(let text): return text } }
}


enum Keychain {
    /// Returns false when the item could not be saved (the failure is also logged, without the value).
    @discardableResult static func set(_ value: String, for key: String) -> Bool {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.techconnectdr.cuadra", kSecAttrAccount as String: key]
        var status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: Data(value.utf8)] as CFDictionary)
        if status == errSecItemNotFound {
            var insert = query
            insert[kSecValueData as String] = Data(value.utf8)
            insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(insert as CFDictionary, nil)
        }
        if status != errSecSuccess { Diagnostics.shared.record("keychain_failed", ["status": String(status), "key": key]) }
        return status == errSecSuccess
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

/// The server calls the Store depends on. SupabaseClient is the real one.
@MainActor
protocol RemoteSource {
    var isSignedIn: Bool { get }
    func fetchUserEmail() async
    func send(_ op: PendingOp) async -> SupabaseClient.SendOutcome
    func fetchTransactions() async throws -> [Tx]
    func fetchAccounts() async throws -> [Account]
    func fetchDebts() async throws -> [Debt]
    func fetchGoals() async throws -> [Goal]
    func fetchBudgets(month: String) async throws -> [BudgetRow]
    func fetchTransfers() async throws -> [Transfer]
    func fetchDebtPayments() async throws -> [DebtPayment]
    func fetchRecurring() async throws -> [RecurringItem]
    func fetchRules() async throws -> [TxRule]
    func fetchHouseholds() async throws -> [Household]
    func fetchMembers(householdId: String) async throws -> [HouseholdMember]
    func fetchSharedExpenses(householdId: String) async throws -> [SharedExpense]
    func fetchSettlements(householdId: String) async throws -> [Settlement]
    func fetchLoans() async throws -> [Loan]
    func fetchLoanRepayments() async throws -> [LoanRepayment]
}

@MainActor
final class SupabaseClient: RemoteSource {
    nonisolated static let baseURL = "https://ukcxorhnarortizfqvcj.supabase.co"
    nonisolated static let publishableKey = "sb_publishable_bKJ6u-eh1m16Y7-KIGKkJA_U1c8KWaw"
    @Published var accessToken: String? {
        didSet { if let accessToken { Keychain.set(accessToken, for: "accessToken") } else { Keychain.remove("accessToken") } }
    }
    @Published var refreshToken: String? {
        didSet { if let refreshToken { Keychain.set(refreshToken, for: "refreshToken") } else { Keychain.remove("refreshToken") } }
    }
    @Published var userId: String? {
        didSet { if let userId { Keychain.set(userId, for: "userId") } else { Keychain.remove("userId") } }
    }
    @Published var userEmail: String? {
        didSet { if let userEmail { Keychain.set(userEmail, for: "userEmail") } else { Keychain.remove("userEmail") } }
    }
    @Published var fullName: String? {
        didSet { UserDefaults.standard.set(fullName, forKey: "cuadra.name") }
    }
    init() {
        fullName = UserDefaults.standard.string(forKey: "cuadra.name")
        accessToken = Keychain.get("accessToken")
        refreshToken = Keychain.get("refreshToken")
        userId = Keychain.get("userId")
        userEmail = Keychain.get("userEmail")
    }
    var isSignedIn: Bool { accessToken != nil && userId != nil }
    func signOut() {
        accessToken = nil; refreshToken = nil; userId = nil; userEmail = nil; fullName = nil
    }
    func refreshSession() async throws {
        guard let token = refreshToken else { throw ClientError.message(tr("Sesión expirada")) }
        let body = try JSONEncoder().encode(["refresh_token": token])
        let data = try await perform("/auth/v1/token?grant_type=refresh_token", method: "POST", body: body, auth: false)
        let decoded = try JSONDecoder().decode(AuthResponse.self, from: data.0)
        guard let newToken = decoded.accessToken else { throw ClientError.message(tr("Sesión expirada")) }
        accessToken = newToken
        if let newRefresh = decoded.refreshToken { refreshToken = newRefresh }
    }
    private func perform(_ path: String, method: String = "GET", body: Data? = nil, auth: Bool = true, preferReturn: Bool = false, prefer: String? = nil) async throws -> (Data, Int) {
        guard let url = URL(string: Self.baseURL + path) else { throw ClientError.message(tr("URL inválida")) }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue(Self.publishableKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if auth, let token = accessToken { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if preferReturn { req.setValue("return=representation,resolution=merge-duplicates", forHTTPHeaderField: "Prefer") } else if let prefer { req.setValue(prefer, forHTTPHeaderField: "Prefer") }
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
            throw ClientError.message(decoded?.message ?? decoded?.errorDescription ?? tr("Error de conexión"))
        }
        return result.0
    }
    enum SendOutcome: Equatable { case done, retry, rejected(String) }

    /// merge-duplicates resolves conflicts on the primary key only. Budgets are unique per user, month and category,
    /// so that key has to be named or a second save of the same month fails with a 409.
    /// Also fixes writes queued before this existed, so Retry works on them.
    nonisolated static func upsertPath(_ path: String) -> String {
        if path == HouseholdBudgets.path { return path + "?on_conflict=household_id,category,month" }
        return path == "/rest/v1/budgets" ? path + "?on_conflict=user_id,month,category" : path
    }

    /// One upsert may not touch the same row twice, so repeated saves of a budget line collapse to the latest.
    nonisolated static func dedupedBudgetRows(_ rows: [[String: Any]]) -> [[String: Any]] {
        var latest: [String: Int] = [:]
        for (index, row) in rows.enumerated() { latest["\(row["household_id"] ?? "")|\(row["month"] ?? "")|\(row["category"] ?? "")"] = index }
        return rows.enumerated().filter { index, row in latest["\(row["household_id"] ?? "")|\(row["month"] ?? "")|\(row["category"] ?? "")"] == index }.map(\.element)
    }
    /// Replays one queued write. Network trouble and server errors keep it queued, other 4xx drop it so it cannot block the queue.
    func send(_ op: PendingOp) async -> SendOutcome {
        do {
            // Imports name the fingerprint key and must never overwrite a row that is already there.
            let skipsKnown = op.path.contains("on_conflict=user_id,fingerprint")
            let prefer = skipsKnown ? "resolution=ignore-duplicates,return=minimal,missing=default" : op.upsert ? "resolution=merge-duplicates,return=minimal,missing=default" : "return=minimal"
            let path = op.upsert ? Self.upsertPath(op.path) : op.path
            var result = try await perform(path, method: op.method, body: op.body, prefer: prefer)
            if result.1 == 401, refreshToken != nil { try? await refreshSession(); result = try await perform(path, method: op.method, body: op.body, prefer: prefer) }
            switch result.1 {
            case 200...299: return .done
            case 401, 408, 429, 500...599: return .retry
            default:
                let message = (try? JSONDecoder().decode(ErrorBody.self, from: result.0))?.message
                return .rejected("\(result.1): \(message ?? "sin detalle")")
            }
        } catch { return .retry }
    }
    func fetchUserEmail() async {
        guard userEmail == nil || fullName == nil else { return }
        if let data = try? await request("/auth/v1/user"), let decoded = try? JSONDecoder().decode(AuthResponse.AuthUser.self, from: data) {
            userEmail = decoded.email
            if let name = decoded.userMetadata?.fullName, !name.isEmpty { fullName = name }
        }
    }
    func updateProfile(name: String? = nil, password: String? = nil) async throws {
        var payload: [String: Any] = [:]
        if let name { payload["data"] = ["full_name": name] }
        if let password { payload["password"] = password }
        _ = try await request("/auth/v1/user", method: "PUT", body: try JSONSerialization.data(withJSONObject: payload))
    }
    func recover(email: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["email": email])
        _ = try await request("/auth/v1/recover", method: "POST", body: body, auth: false)
    }
    func signIn(email: String, password: String, signUp: Bool, name: String? = nil) async throws {
        var payload: [String: Any] = ["email": email, "password": password]
        if signUp, let name, !name.isEmpty { payload["data"] = ["full_name": name] }
        let body = try JSONSerialization.data(withJSONObject: payload)
        let path = signUp ? "/auth/v1/signup" : "/auth/v1/token?grant_type=password"
        let data = try await request(path, method: "POST", body: body, auth: false)
        guard let decoded = try? JSONDecoder().decode(AuthResponse.self, from: data), let token = decoded.accessToken else { throw ClientError.message(tr("Revisa tu correo para confirmar tu cuenta.")) }
        if let saved = decoded.user.userMetadata?.fullName, !saved.isEmpty { fullName = saved } else if signUp, let name, !name.isEmpty { fullName = name }
        accessToken = token
        refreshToken = decoded.refreshToken
        userId = decoded.user.id
        if let email = decoded.user.email { userEmail = email }
    }
    /// Newest first. 1000 is also PostgREST's default row cap, so a bigger number would be cut by the server anyway.
    nonisolated static let transactionLimit = 1000
    nonisolated static var transactionsPath: String { "/rest/v1/transactions?select=*&order=occurred_on.desc&limit=\(transactionLimit)" }

    func fetchTransactions() async throws -> [Tx] {
        let data = try await request(Self.transactionsPath)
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
        guard let created = rows.first else { throw ClientError.message(tr("No se pudo guardar el movimiento")) }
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
        guard let created = rows.first else { throw ClientError.message(tr("No se pudo guardar la meta")) }
        return created
    }

    func postJSON(_ path: String, _ payload: [String: Any]) async throws -> Data {
        try await request(path, method: "POST", body: try JSONSerialization.data(withJSONObject: payload), preferReturn: true)
    }
    func patchJSON(_ path: String, _ payload: [String: Any]) async throws -> Data {
        try await request(path, method: "PATCH", body: try JSONSerialization.data(withJSONObject: payload), preferReturn: true)
    }
    func deleteRow(_ path: String) async throws { _ = try await request(path, method: "DELETE") }
    func deleteAccountRemote() async throws {
        _ = try await request("/rest/v1/rpc/delete_my_account", method: "POST", body: Data("{}".utf8))
    }
    func fetchDebtPayments() async throws -> [DebtPayment] {
        let data = try await request("/rest/v1/debt_payments?select=id,debt_id,amount_cents,paid_on&order=paid_on.desc&limit=60")
        return try JSONDecoder().decode([DebtPayment].self, from: data)
    }
    func fetchTransfers() async throws -> [Transfer] {
        let data = try await request("/rest/v1/account_transfers?select=*&order=transferred_on.desc&limit=50")
        return try JSONDecoder().decode([Transfer].self, from: data)
    }
    func recordTransfer(fromId: String, toId: String, sourceCents: Int, destCents: Int, date: String, note: String?) async throws {
        let payload: [String: Any] = ["p_from": fromId, "p_to": toId, "p_source_cents": sourceCents, "p_destination_cents": destCents, "p_transferred_on": date, "p_note": note ?? NSNull()]
        _ = try await postJSON("/rest/v1/rpc/record_account_transfer", payload)
    }
    func fetchRecurring() async throws -> [RecurringItem] {
        let data = try await request("/rest/v1/recurring_items?select=*&order=next_on.asc")
        return try JSONDecoder().decode([RecurringItem].self, from: data)
    }
    func fetchRules() async throws -> [TxRule] {
        let data = try await request("/rest/v1/transaction_rules?select=*&order=created_at.asc")
        return try JSONDecoder().decode([TxRule].self, from: data)
    }
    func fetchHouseholds() async throws -> [Household] {
        guard let uid = userId else { return [] }
        let memberData = try await request("/rest/v1/household_members?select=household_id&user_id=eq.\(uid)")
        struct Membership: Decodable { let householdId: String; enum CodingKeys: String, CodingKey { case householdId = "household_id" } }
        let memberships = try JSONDecoder().decode([Membership].self, from: memberData)
        if memberships.isEmpty { return [] }
        let ids = memberships.map(\.householdId).joined(separator: ",")
        let data = try await request("/rest/v1/households?select=*&id=in.(\(ids))&order=created_at.asc")
        return try JSONDecoder().decode([Household].self, from: data)
    }
    func createHousehold(name: String) async throws -> Household {
        guard let uid = userId else { throw ClientError.message(tr("Inicia sesión")) }
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let code = (0..<6).map { _ in alphabet[Int.random(in: 0..<alphabet.count)] }
        let data = try await postJSON("/rest/v1/households", ["owner_id": uid, "name": name, "invite_code": String(code)])
        let created = try JSONDecoder().decode([Household].self, from: data).first
        guard let household = created else { throw ClientError.message(tr("No se pudo crear el espacio")) }
        _ = try await postJSON("/rest/v1/household_members", ["household_id": household.id ?? "", "user_id": uid, "role": "owner"])
        return household
    }
    func joinHousehold(code: String) async throws -> Household {
        let payload: [String: Any] = ["p_code": code.uppercased().trimmingCharacters(in: .whitespaces)]
        let data = try await postJSON("/rest/v1/rpc/join_household_by_code", payload)
        let decoded = try JSONSerialization.jsonObject(with: data)
        let householdId = (decoded as? String) ?? ""
        let fetched = try await request("/rest/v1/households?select=*&id=eq.\(householdId)")
        guard let household = try JSONDecoder().decode([Household].self, from: fetched).first else { throw ClientError.message(tr("Código no válido")) }
        return household
    }
    func fetchMembers(householdId: String) async throws -> [HouseholdMember] {
        let data = try await request("/rest/v1/household_members?select=*&household_id=eq.\(householdId)")
        return try JSONDecoder().decode([HouseholdMember].self, from: data)
    }
    func fetchSharedExpenses(householdId: String) async throws -> [SharedExpense] {
        let data = try await request("/rest/v1/shared_expenses?select=*&household_id=eq.\(householdId)&order=occurred_on.desc&limit=100")
        return try JSONDecoder().decode([SharedExpense].self, from: data)
    }
    func fetchLoans() async throws -> [Loan] {
        try JSONDecoder().decode([Loan].self, from: try await request("/rest/v1/loans?select=*&order=loan_date.desc&limit=500"))
    }
    func fetchLoanRepayments() async throws -> [LoanRepayment] {
        try JSONDecoder().decode([LoanRepayment].self, from: try await request("/rest/v1/loan_repayments?select=*&order=repaid_on.desc&limit=2000"))
    }
    func fetchSettlements(householdId: String) async throws -> [Settlement] {
        let data = try await request("/rest/v1/household_settlements?select=*&household_id=eq.\(householdId)&order=paid_on.desc&limit=200")
        return try JSONDecoder().decode([Settlement].self, from: data)
    }
    func fetchHouseholdBudgets(householdId: String) async throws -> [HouseholdBudgets.Row] {
        try JSONDecoder().decode([HouseholdBudgets.Row].self, from: try await request("\(HouseholdBudgets.path)?select=*&household_id=eq.\(householdId)&order=month.desc&limit=500"))
    }
    func addSharedExpense(householdId: String, merchant: String, amount: Double, category: String, date: String) async throws {
        guard let uid = userId else { return }
        _ = try await postJSON("/rest/v1/shared_expenses", ["household_id": householdId, "user_id": uid, "merchant": merchant, "category": category, "amount_cents": Cents.from(amount), "occurred_on": date])
    }

    func insertAccount(payload: [String: Any]) async throws -> Account {
        let data = try await postJSON("/rest/v1/financial_accounts", payload)
        guard let created = try JSONDecoder().decode([Account].self, from: data).first else { throw ClientError.message(tr("No se pudo guardar la cuenta")) }
        return created
    }
    func recordDebtPayment(debtId: String, amountCents: Int, date: String) async throws {
        let payload: [String: Any] = ["p_debt": debtId, "p_account": NSNull(), "p_amount_cents": amountCents, "p_paid_on": date, "p_note": NSNull()]
        let body = try JSONSerialization.data(withJSONObject: payload)
        _ = try await request("/rest/v1/rpc/record_debt_payment", method: "POST", body: body)
    }
}

struct LocalOffer: Identifiable {
    let id = UUID()
    let transactions: Int
    let accounts: Int
    let total: Int
}

@MainActor
final class Store: ObservableObject {
    @Published var transactions: [Tx] = []
    @Published var accounts: [Account] = []
    @Published var debts: [Debt] = []
    @Published var goals: [Goal] = []
    @Published var budgets: [BudgetRow] = []
    @Published var lastMonthBudgets: [BudgetRow] = []
    @Published var transfers: [Transfer] = []
    @Published var debtPayments: [DebtPayment] = []
    @Published var recurringItems: [RecurringItem] = []
    @Published var rules: [TxRule] = []
    @Published var households: [Household] = []
    @Published var householdMembers: [HouseholdMember] = []
    @Published var sharedExpenses: [SharedExpense] = []
    /// Recorded payments between members. Stays empty while SettleUpPayments.enabled is false.
    @Published var settlements: [Settlement] = []
    /// Money lent and owed. Both stay empty while LentAndOwed.enabled is false.
    @Published var loans: [Loan] = []
    @Published var loanRepayments: [LoanRepayment] = []
    /// Assets, valuations and net worth points. Kept only on this device, never uploaded.
    @Published var wealth = NetWorthBook()
    /// Personal, partner and shared labels. Kept only on this device, never uploaded.
    @Published var scopes = ScopeMap()
    /// Category changes the user made by hand. Kept only on this device.
    @Published var corrections = CorrectionLog()
    /// Paycheck planner choices and history, kept on this phone only.
    @Published var paycheck = PaycheckSettings()
    /// Unusual spending choices. Kept only on this device.
    @Published var unusual = UnusualState()
    /// Cached open findings (last 30 days), refreshed off the main thread.
    @Published var unusualOpen: [UnusualSpending.Finding] = []
    @Published var ruleOffer: RuleOffer?
    /// Household budget lines. Stays empty while HouseholdBudgets.enabled is false.
    @Published var householdBudgets: [HouseholdBudgets.Row] = []
    @Published var activeHouseholdId: String?
    /// Index of receipt photos kept on this phone. The photos themselves are files; see ReceiptStore.
    @Published var receipts: [ReceiptRef] = []
    /// Where receipt files live. Tests point it at a temporary folder.
    var receiptsBase: URL = ReceiptStore.defaultBase
    @Published var isDemo = false
    /// Local-only mode: real data kept on this iPhone under the fixed id "local", no account, nothing uploaded.
    @Published var isLocal = UserDefaults.standard.bool(forKey: "cuadra.local")
    /// The login screen is wanted while in local mode (to create an account and move the data).
    @Published var wantsSignIn = false
    @Published var localOffer: LocalOffer?
    @Published var signedIn = false
    @Published var loading = false
    /// Serializes callers that explicitly wait for an in-flight load. Without this reservation,
    /// two sign-in callbacks could both observe loading == false and start duplicate downloads.
    private var waitingLoad = false
    @Published var syncFailed = false
    @Published var storageFailed = false
    @Published var pendingCount = 0
    /// IDs from the most recent statement import. Session-only so undo never changes the backup format.
    @Published private(set) var lastImportIDs: [String] = []
    /// Internal, not private, so tests can load the queue directly.
    var outbox: [PendingOp] = []
    var activeUid: String? { client.userId ?? (isLocal ? "local" : nil) }
    /// True once the app has somewhere to keep data: an account or local mode.
    var isActive: Bool { signedIn || isLocal }
    @Published private(set) var rejected: [RejectedOp] = []
    private var flushing = false
    private var flushTask: Task<Void, Never>?
    private var monitor: NWPathMonitor?
    private var persistSink: AnyCancellable?
    init() {
        signedIn = client.isSignedIn
        if UserDefaults.standard.bool(forKey: "cuadra.demo") { isDemo = true }
        if let uid = activeUid, let snap = Persistence.load(uid: uid) {
            transactions = snap.transactions; accounts = snap.accounts; debts = snap.debts; goals = snap.goals
            budgets = snap.budgets; transfers = snap.transfers; recurringItems = snap.recurring; rules = snap.rules; debtPayments = snap.payments ?? []; lastMonthBudgets = snap.lastBudgets ?? []; applyLoans(snap)
        }
        if let uid = client.userId { outbox = Persistence.loadOutbox(uid: uid); rejected = Persistence.loadRejected(uid: uid); pendingCount = outbox.count }
        reloadWealth()
        sweepReceiptOrphans()
        monitor = Self.watchNetwork { [weak self] in Task { @MainActor in await self?.flushOutbox() } }
        persistSink = objectWillChange.debounce(for: .seconds(1.5), scheduler: RunLoop.main).sink { [weak self] _ in self?.persist() }
    }
    // Built outside the main actor because NWPathMonitor calls back on its own queue.
    nonisolated private static func watchNetwork(onReachable: @escaping @Sendable () -> Void) -> NWPathMonitor {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in if path.status == .satisfied { onReachable() } }
        monitor.start(queue: DispatchQueue(label: "cuadra.network"))
        return monitor
    }
    /// Writes apply locally first, then wait in the outbox until Supabase accepts them.
    func queue(_ method: String, _ path: String, _ payload: Any? = nil, upsert: Bool = false) async {
        guard !isDemo, let uid = client.userId else { return }
        let body = payload.flatMap { try? JSONSerialization.data(withJSONObject: $0) }
        outbox.append(PendingOp(id: UUID().uuidString, method: method, path: path, body: body, upsert: upsert))
        localEdits += 1
        storageFailed = !Persistence.saveOutbox(outbox, uid: uid); pendingCount = outbox.count
        scheduleFlush()
    }
    /// New changes wait 20 s so a burst of edits goes up as one batch instead of one request each.
    private func scheduleFlush() {
        flushTask?.cancel()
        flushTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            if !Task.isCancelled { await self?.flushOutbox() }
        }
    }
    /// Merges neighbouring writes to the same endpoint: bulk upserts become one array, repeated patches of one row become one patch.
    /// `single` sends the first write alone: used after a merged request was refused, to find which write the server objects to.
    func nextBatch(single: Bool = false) -> (op: PendingOp, count: Int) {
        let first = outbox[0]
        if single { return (first, 1) }
        func rows(_ body: Data?) -> [[String: Any]]? {
            guard let body, let json = try? JSONSerialization.jsonObject(with: body) else { return nil }
            return (json as? [[String: Any]]) ?? (json as? [String: Any]).map { [$0] }
        }
        guard first.method != "DELETE", var merged = rows(first.body) else { return (first, 1) }
        var count = 1
        while count < outbox.count, outbox[count].method == first.method, outbox[count].path == first.path, outbox[count].upsert == first.upsert, let more = rows(outbox[count].body) {
            if first.method == "PATCH" { merged[0].merge(more[0]) { _, new in new } } else { merged += more }
            count += 1
        }
        if first.path.hasPrefix("/rest/v1/budgets") || first.path.hasPrefix(HouseholdBudgets.path) { merged = SupabaseClient.dedupedBudgetRows(merged) }
        guard count > 1, let body = try? JSONSerialization.data(withJSONObject: first.method == "PATCH" ? merged[0] : merged) else { return (first, 1) }
        return (PendingOp(id: first.id, method: first.method, path: first.path, body: body, upsert: first.upsert), count)
    }
    func flushOutbox() async {
        guard !flushing, let uid = client.userId else { return }
        flushing = true; defer { flushing = false }
        flushTask?.cancel()
        var single = false
        queueLoop: while !outbox.isEmpty {
            let batch = nextBatch(single: single)
            // Removal is by id: the queue can change while the request is in flight (a retry inserts at the front, an account switch replaces it).
            let sentIds = Set(outbox.prefix(batch.count).map(\.id))
            let outcome = await remote.send(batch.op)
            guard client.userId == uid else {
                // The account changed mid-flight. The new account's queue is not ours to touch; only forget the write on the old account's disk copy.
                if case .done = outcome { Persistence.saveOutbox(Persistence.loadOutbox(uid: uid).filter { !sentIds.contains($0.id) }, uid: uid) }
                return
            }
            switch outcome {
            case .done: outbox.removeAll { sentIds.contains($0.id) }
            case .rejected(let reason):
                // One bad row refuses the whole merged request. Send the writes one by one so only the bad one is refused, not every neighbour.
                if batch.count > 1 { single = true; continue queueLoop }
                // Never delete a write the server refused: keep it, with the reason, so the user can retry or discard it.
                let moved = outbox.filter { sentIds.contains($0.id) }
                rejected += moved.map { RejectedOp(op: $0, reason: reason) }
                outbox.removeAll { sentIds.contains($0.id) }
                Diagnostics.shared.record("write_rejected", ["status": String(reason.prefix(3)), "path": String(batch.op.path.split(separator: "?").first ?? "")])
            case .retry: break queueLoop
            }
        }
        storageFailed = !(Persistence.saveOutbox(outbox, uid: uid) && Persistence.saveRejected(rejected, uid: uid)); pendingCount = outbox.count
    }
    /// Puts refused writes back at the front of the queue and tries them again.
    func retryRejected() async {
        guard let uid = client.userId, !rejected.isEmpty else { return }
        outbox.insert(contentsOf: rejected.map(\.op), at: 0)
        rejected = []; localEdits += 1
        storageFailed = !(Persistence.saveOutbox(outbox, uid: uid) && Persistence.saveRejected(rejected, uid: uid)); pendingCount = outbox.count
        await flushOutbox()
    }
    /// Gives up on refused writes. The affected changes disappear on the next sync.
    func discardRejected() {
        guard let uid = client.userId else { return }
        rejected = []
        Persistence.saveRejected([], uid: uid)
    }
    private func applyLoans(_ snap: Snapshot) {
        guard LentAndOwed.enabled else { return }
        loans = snap.loans ?? []; loanRepayments = snap.loanRepayments ?? []
    }
    private func currentSnapshot() -> Snapshot { Snapshot(transactions: transactions, accounts: accounts, debts: debts, goals: goals, budgets: budgets, transfers: transfers, recurring: recurringItems, rules: rules, payments: debtPayments, lastBudgets: lastMonthBudgets, loans: LentAndOwed.enabled ? loans : nil, loanRepayments: LentAndOwed.enabled ? loanRepayments : nil) }
    func backupFile(to directory: URL = FileManager.default.temporaryDirectory, name: String? = nil) -> URL? {
        var backup = Backup.make(snapshot: currentSnapshot(), households: households, sharedExpenses: sharedExpenses, settlements: settlements, loans: LentAndOwed.enabled ? loans : [], loanRepayments: LentAndOwed.enabled ? loanRepayments : [], netWorth: wealth.isEmpty ? nil : wealth, base: Money.base, country: AppLocale.country, rates: Self.rates)
        backup.reportPresets = ReportPresets.forBackup()
        backup.scopes = scopes.isEmpty ? nil : scopes
        backup.corrections = corrections.isEmpty ? nil : corrections
        backup.paycheck = paycheck.isDefault ? nil : paycheck
        backup.unusual = unusual.isEmpty ? nil : unusual
        if HouseholdBudgets.enabled && !householdBudgets.isEmpty { backup.householdBudgets = householdBudgets }
        backup.receipts = receipts.isEmpty ? nil : receipts
        guard let data = try? JSONEncoder().encode(backup) else { return nil }
        let url = directory.appendingPathComponent(name ?? "Cuadra-respaldo-\(Fmt.day.string(from: Date())).json")
        do { try data.write(to: url, options: [.atomic, .completeFileProtection]); return url } catch { return nil }
    }
    /// Puts a backup file back. With an account the rows go up as upserts (existing rows update, missing ones return); in local mode they merge into the data on this iPhone.
    func restore(from data: Data) async -> Int? {
        guard !isDemo, let uid = activeUid, let backup = Backup.decode(data) else { return nil }
        // A restore changes live data, so keep a copy of what is there now; no copy, no restore.
        guard savePreRestoreBackup() else { return nil }
        return await apply(backup, uid: uid)
    }
    @discardableResult func apply(_ backup: Backup, uid: String) async -> Int {
        if let incoming = backup.netWorth { mergeWealth(incoming) }
        if let incoming = backup.scopes { mergeScopes(incoming) }
        ReportPresets.merge(backup.reportPresets)
        if let incoming = backup.corrections { mergeCorrections(incoming) }
        if let incoming = backup.paycheck { mergePaycheck(incoming) }
        if let incoming = backup.unusual { mergeUnusual(incoming) }
        if let incoming = backup.receipts { mergeReceipts(incoming) }
        if client.userId == nil {
            transactions = Backup.union(transactions, backup.transactions) { $0.id }
            accounts = Backup.union(accounts, backup.accounts) { $0.id }
            debts = Backup.union(debts, backup.debts) { $0.id }
            goals = Backup.union(goals, backup.goals) { $0.id }
            // A plan belongs to its month: an older file must not overwrite this month's plan.
            let now = Date(), thisMonth = Fmt.month.string(from: now), lastMonth = Fmt.month.string(from: Calendar.current.date(byAdding: .month, value: -1, to: now) ?? now)
            for (rows, month) in [(backup.budgets, backup.month.isEmpty ? thisMonth : backup.month), (backup.lastBudgets, backup.lastMonth.isEmpty ? lastMonth : backup.lastMonth)] {
                if month == thisMonth { budgets = Backup.union(budgets, rows) { $0.category } }
                else if month == lastMonth { lastMonthBudgets = Backup.union(lastMonthBudgets, rows) { $0.category } }
            }
            transfers = Backup.union(transfers, backup.transfers) { $0.id }
            recurringItems = Backup.union(recurringItems, backup.recurring) { $0.id }
            rules = Backup.union(rules, backup.rules) { $0.id }
            debtPayments = Backup.union(debtPayments, backup.payments) { $0.id }
            if LentAndOwed.enabled {
                loans = Backup.union(loans, backup.loans ?? []) { $0.id }
                loanRepayments = Backup.union(loanRepayments, backup.loanRepayments ?? []) { $0.id }
            }
            persist()
            return backup.count
        }
        for (path, list) in backup.uploadBatches(uid: uid) {
            for start in stride(from: 0, to: list.count, by: 200) { await queue("POST", path, Array(list[start..<min(start + 200, list.count)]), upsert: true) }
        }
        await load()
        return backup.count
    }
    func persist() {
        guard !isDemo, let uid = activeUid else { return }
        recordNetWorth()
        Persistence.save(Snapshot(transactions: transactions, accounts: accounts, debts: debts, goals: goals, budgets: budgets, transfers: transfers, recurring: recurringItems, rules: rules, payments: debtPayments, lastBudgets: lastMonthBudgets, loans: LentAndOwed.enabled ? loans : nil, loanRepayments: LentAndOwed.enabled ? loanRepayments : nil), uid: uid)
        WidgetSync.publish(self)
    }
    let client = SupabaseClient()
    /// Where data comes from; tests replace it with a fake.
    lazy var remote: any RemoteSource = client
    private var localEdits = 0
    static var rates: [String: Double] = {
        if let data = UserDefaults.standard.data(forKey: "cuadra.rates"), let decoded = try? JSONDecoder().decode([String: Double].self, from: data), !decoded.isEmpty { return decoded }
        return ["DOP": 1, "USD": 60.5, "EUR": 64.2, "GBP": 77.1, "CAD": 43.1]
    }()
    static func persistRates() { if let data = try? JSONEncoder().encode(rates) { UserDefaults.standard.set(data, forKey: "cuadra.rates") } }
    func converted(_ amount: Double, from currency: String) -> Double { amount * (Self.rates[currency] ?? 1) }
    func convertCents(_ cents: Int, from currency: String) -> Int { Cents.convert(cents, rate: Self.rates[currency] ?? 1) }
    /// Currencies in use that have no rate; their amounts are counted 1 to 1 until a rate is added.
    var currenciesMissingRate: [String] {
        let used = Set(accounts.map(\.currency) + debts.map(\.currency) + goals.map(\.currency) + transactions.map(\.currency) + recurringItems.map(\.currency) + loans.map(\.currency))
        return used.filter { Self.rates[$0] == nil }.sorted()
    }
    var accountsTotalBase: Double { accounts.reduce(0) { $0 + converted($1.balance, from: $1.currency) } }
    var debtsTotalBase: Double { debts.reduce(0) { $0 + converted($1.balance, from: $1.currency) } }
    var netWorthBase: Double { accountsTotalBase - debtsTotalBase }
    var greetingName: String {
        let full = displayName
        return String(full.split(separator: " ").first ?? Substring(full))
    }
    var greetingInitial: String { String(greetingName.prefix(1)).uppercased() }
    /// `waitForRunning`: sign in must load the new account even when a download for the previous one is still in flight; that one discards its result.
    func load(waitForRunning: Bool = false) async {
        if loading {
            guard waitForRunning else { return }
            while loading || waitingLoad { try? await Task.sleep(nanoseconds: 50_000_000) }
            waitingLoad = true
            defer { waitingLoad = false }
        }
        loading = true; defer { loading = false }
        if isDemo {
            // Screenshot hook: demo session with no data, to look at empty states.
            if UserDefaults.standard.bool(forKey: "cuadra.empty") { return }
            if transactions.isEmpty {
                transactions = demoTransactions(); accounts = demoAccounts(); debts = demoDebts(); goals = demoGoals(); recurringItems = demoRecurring(); transfers = [Transfer(id: "demo-t1", fromId: "demo-a1", toId: "demo-a2", sourceCents: 2000000, destCents: 2000000, sourceCurrency: Money.base, destCurrency: Money.base, date: demoTransactions().first?.occurredOn ?? "", note: "Ahorro")]
                budgets = [BudgetRow(category: "Vivienda", plannedCents: 3200000), BudgetRow(category: "Alimentación", plannedCents: 1800000), BudgetRow(category: "Transporte", plannedCents: 900000), BudgetRow(category: "Hogar y servicios", plannedCents: 2700000), BudgetRow(category: "Salud", plannedCents: 450000), BudgetRow(category: "Vida y ocio", plannedCents: 1450000)]
            }
            return
        }
        guard remote.isSignedIn else { return }
        await flushOutbox()
        if !outbox.isEmpty || !rejected.isEmpty { syncFailed = true; return }
        await remote.fetchUserEmail()
        let editsAtStart = localEdits
        async let tx = remote.fetchTransactions()
        async let acc = remote.fetchAccounts()
        async let dbt = remote.fetchDebts()
        async let gls = remote.fetchGoals()
        async let bdg = remote.fetchBudgets(month: Fmt.month.string(from: Date()))
        async let lbd = remote.fetchBudgets(month: Fmt.month.string(from: Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()))
        async let trf = remote.fetchTransfers()
        async let pay = remote.fetchDebtPayments()
        async let rec = remote.fetchRecurring()
        async let rls = remote.fetchRules()
        async let hsh = remote.fetchHouseholds()
        let txResult = try? await tx, accResult = try? await acc, dbtResult = try? await dbt, glsResult = try? await gls
        let bdgResult = try? await bdg, lbdResult = try? await lbd, trfResult = try? await trf, payResult = try? await pay
        let recResult = try? await rec, rlsResult = try? await rls, hshResult = try? await hsh
        var loanResult: (loans: [Loan], repayments: [LoanRepayment])? = nil
        if LentAndOwed.enabled, let l = try? await remote.fetchLoans(), let r = try? await remote.fetchLoanRepayments() { loanResult = (l, r) }
        var members: [HouseholdMember] = [], shared: [SharedExpense] = [], settled: [Settlement]? = nil
        if let first = hshResult?.first {
            members = (try? await remote.fetchMembers(householdId: first.id ?? "")) ?? []
            shared = (try? await remote.fetchSharedExpenses(householdId: first.id ?? "")) ?? []
            if SettleUpPayments.enabled { settled = try? await remote.fetchSettlements(householdId: first.id ?? "") }
        }
        // A change made while the download was in flight is newer than what the server sent. Keep it
        // (it is still queued for upload) and let the next sync reconcile, instead of overwriting it.
        guard localEdits == editsAtStart else { return }
        var failed = false
        func keep<T>(_ value: T?, _ old: T) -> T { if value == nil { failed = true }; return value ?? old }
        transactions = keep(txResult, transactions)
        accounts = keep(accResult, accounts)
        debts = keep(dbtResult, debts)
        goals = keep(glsResult, goals)
        budgets = keep(bdgResult, budgets)
        lastMonthBudgets = keep(lbdResult, lastMonthBudgets)
        transfers = keep(trfResult, transfers)
        debtPayments = keep(payResult, debtPayments)
        recurringItems = keep(recResult, recurringItems)
        rules = RuleEngine.keepingLocalConditions(server: keep(rlsResult, rules), local: rules)
        households = keep(hshResult, households)
        if let first = households.first { activeHouseholdId = first.id; householdMembers = members; sharedExpenses = shared; if SettleUpPayments.enabled, let settled { settlements = settled } }
        if LentAndOwed.enabled { if let loanResult { loans = loanResult.loans; loanRepayments = loanResult.repayments } else { failed = true } }
        syncFailed = failed
        if !failed { UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "cuadra.lastSync") }
        if LentAndOwed.enabled { await LoanReminders.reschedule(loans: loans, repayments: loanRepayments) }
        await CashFlowNotice.refresh(store: self)
        await PaycheckNotice.refresh(store: self)
        await Reminders.reschedule(recurring: recurringItems, debts: debts)
    }
    /// Local data is the source of truth. Uploads batch up; a full download happens when the app opens and the last one is over two minutes old (or the cache is empty), so changes made on the web show up.
    func syncIfDue() async {
        guard signedIn, !isDemo else { return }
        await flushOutbox()
        let last = UserDefaults.standard.double(forKey: "cuadra.lastSync")
        let stale = Date().timeIntervalSince1970 - last > 120
        if stale || (transactions.isEmpty && accounts.isEmpty && debts.isEmpty) { await load() }
    }
    func signIn(email: String, password: String, signUp: Bool, name: String? = nil) async throws {
        let previous = client.userId
        if isLocal { try? Persistence.saveNow(currentSnapshot(), uid: "local") }
        try await client.signIn(email: email, password: password, signUp: signUp, name: name)
        // Whatever is on screen belongs to the last session or to the demo, never to the account that just signed in.
        // Writes of the account that was signed in stay on disk for its next sign in; they are never dropped here.
        if let previous, previous != client.userId { Persistence.saveOutbox(outbox, uid: previous); Persistence.saveRejected(rejected, uid: previous) }
        if previous != client.userId || isDemo { flushTask?.cancel(); flushTask = nil; localEdits += 1; clearInMemory(); outbox = []; rejected = []; pendingCount = 0 }
        if let uid = client.userId, previous != uid, let snap = Persistence.load(uid: uid) {
            transactions = snap.transactions; accounts = snap.accounts; debts = snap.debts; goals = snap.goals
            budgets = snap.budgets; transfers = snap.transfers; recurringItems = snap.recurring; rules = snap.rules; debtPayments = snap.payments ?? []; lastMonthBudgets = snap.lastBudgets ?? []; applyLoans(snap)
            outbox = Persistence.loadOutbox(uid: uid); rejected = Persistence.loadRejected(uid: uid); pendingCount = outbox.count
        }
        isDemo = false; signedIn = true; syncFailed = false
        isLocal = false; wantsSignIn = false; UserDefaults.standard.removeObject(forKey: "cuadra.local")
        reloadWealth()
        UserDefaults.standard.set(0, forKey: "cuadra.lastSync")
        await load(waitForRunning: true)
        refreshLocalOffer()
    }
    func enterLocal() {
        // Data kept from an earlier local session must come back on screen, or the next save would overwrite it with an empty snapshot.
        if transactions.isEmpty, accounts.isEmpty, debts.isEmpty, goals.isEmpty, let snap = Persistence.load(uid: "local") {
            transactions = snap.transactions; accounts = snap.accounts; debts = snap.debts; goals = snap.goals
            budgets = snap.budgets; transfers = snap.transfers; recurringItems = snap.recurring; rules = snap.rules; debtPayments = snap.payments ?? []; lastMonthBudgets = snap.lastBudgets ?? []; applyLoans(snap)
        }
        isLocal = true; wantsSignIn = false
        UserDefaults.standard.set(true, forKey: "cuadra.local")
        reloadWealth()
        Diagnostics.shared.record("local_mode")
    }
    /// Deletes the data kept on this iPhone and returns to the login screen.
    func eraseLocal() {
        Persistence.clear(uid: "local", receiptsBase: receiptsBase)
        Persistence.removeUnreadable(uid: "local")
        Store.removeBackupFiles()
        clearInMemory()
        isLocal = false; wantsSignIn = false
        UserDefaults.standard.removeObject(forKey: "cuadra.local")
        Task { await Reminders.clear(); await UnusualNotice.cancelAll() }
        Task { await PaycheckNotice.clear() }
        WidgetSync.clear()
    }
    /// Data written in local mode that was never moved to an account.
    var hasPendingLocalData: Bool {
        guard client.userId != nil, let url = Persistence.fileURL("snapshot-local") else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }
    func refreshLocalOffer() {
        guard hasPendingLocalData, let snap = Persistence.load(uid: "local") else { return }
        let backup = Backup.make(snapshot: snap, households: [], sharedExpenses: [], base: Money.base, country: AppLocale.country, rates: Self.rates)
        guard backup.count > 0 else { return }
        localOffer = LocalOffer(transactions: backup.transactions.count, accounts: backup.accounts.count, total: backup.count)
    }
    /// Moves the local data into the signed-in account. The local file is removed once its rows are queued for upload.
    @discardableResult func uploadLocalData() async -> Int {
        guard let uid = client.userId, let snap = Persistence.load(uid: "local") else { localOffer = nil; return 0 }
        var backup = Backup.make(snapshot: snap, households: [], sharedExpenses: [], base: Money.base, country: AppLocale.country, rates: Self.rates)
        backup.netWorth = Persistence.loadWealth(uid: "local")
        backup.scopes = Persistence.loadScopes(uid: "local")
        backup.corrections = Persistence.loadCorrections(uid: "local")
        backup.paycheck = Persistence.loadPaycheck(uid: "local")
        backup.unusual = Persistence.loadUnusual(uid: "local")
        let count = await apply(backup, uid: uid)
        // The local file is the only copy until the queued upload is safely on disk; keep it (and the offer) if that failed.
        guard Persistence.saveOutbox(outbox, uid: uid) else { storageFailed = true; return count }
        ReceiptStore.move(from: "local", to: uid, base: receiptsBase)
        Persistence.clear(uid: "local", receiptsBase: receiptsBase)
        reloadReceipts()
        localOffer = nil
        return count
    }
    private func clearInMemory() {
        ReportPresets.clear()
        GoalPaceLog.clear()
        transactions = []; accounts = []; debts = []; goals = []; budgets = []; transfers = []; recurringItems = []; rules = []; debtPayments = []; lastMonthBudgets = []; lastImportIDs = []
        households = []; householdMembers = []; sharedExpenses = []; settlements = []; loans = []; loanRepayments = []; activeHouseholdId = nil; wealth = NetWorthBook(); scopes = ScopeMap(); corrections = CorrectionLog(); paycheck = PaycheckSettings(); unusual = UnusualState(); unusualOpen = []; ruleOffer = nil; householdBudgets = []; receipts = []
    }
    func enterDemo() { isDemo = true }
    /// Deletes the cloud account first; local data is wiped only when that succeeds.
    func deleteAccount() async -> String? {
        do { try await client.deleteAccountRemote() } catch { return tr("No se pudo eliminar la cuenta. Revisa tu conexión e intenta de nuevo.") }
        signOutAll()
        return nil
    }
    /// Writes that have not reached the account: queued ones plus ones the server refused.
    var unsyncedCount: Int { outbox.count + rejected.count }
    /// Tries to upload what is queued, then reports how many writes are still only on this phone.
    func unsyncedAfterFlush() async -> Int {
        if client.userId != nil, !isDemo { await flushOutbox() }
        return unsyncedCount
    }
    /// Signs out and deletes this account's data from the phone, including writes not yet uploaded.
    /// Screens go through SignOutFlow first, which uploads and asks; call this directly only after the user agreed.
    func signOutAll() {
        if let uid = client.userId { Persistence.clear(uid: uid, receiptsBase: receiptsBase); Persistence.removeUnreadable(uid: uid); PaycheckDismissals.clear(uid: uid) }
        if isLocal { PaycheckDismissals.clear(uid: "local") }
        Store.removeBackupFiles()
        Task { await Reminders.clear(); await UnusualNotice.cancelAll() }
        Task { await PaycheckNotice.clear() }
        // Pending writes belong to the account that made them; they must not reach the next one.
        flushTask?.cancel(); flushTask = nil
        localEdits += 1 // a download still in flight belongs to the account that just left
        outbox = []; rejected = []; pendingCount = 0; storageFailed = false
        client.signOut(); signedIn = false; isDemo = false; syncFailed = false
        clearInMemory()
        WidgetSync.clear()
    }
    /// Adds a copy of an entry dated today: same description, amount, currency, category, account, tags and splits.
    @discardableResult func repeatTransaction(_ tx: Tx, on date: Date = Date()) async -> Bool {
        await addTransaction(merchant: tx.merchant, signedAmount: tx.amount, category: tx.category, account: tx.accountName, currency: tx.currency, date: Fmt.day.string(from: date), tags: tx.tags ?? [], splits: tx.splits ?? [])
    }
    @discardableResult func addTransaction(merchant: String, signedAmount: Double, category: String, account: String, currency: String, date: String, tags: [String], splits: [Split] = [], roundUp: Bool = false, id: String = UUID().uuidString) async -> Bool {
        Diagnostics.shared.record("transaction_added", ["income": signedAmount >= 0 ? "1" : "0"])
        let cents = Cents.from(signedAmount)
        var effectiveCategory = category; var effectiveAccount = account; var effectiveTags = tags
        if let rule = RuleEngine.firstMatch(merchant: merchant, cents: cents, account: account, rules: rules)?.rule { effectiveCategory = rule.category; if let ruleTags = rule.tags, !ruleTags.isEmpty { effectiveTags = ruleTags }; if let ruleAccount = rule.accountName, !ruleAccount.isEmpty { effectiveAccount = ruleAccount } }
        transactions.insert(Tx(id: id, merchant: merchant, category: effectiveCategory, accountName: effectiveAccount, amountCents: cents, currency: currency, occurredOn: date, reviewed: false, tags: effectiveTags, splits: splits.isEmpty ? nil : splits), at: 0)
        await adjustBalance(label: effectiveAccount, signedCents: cents, currency: currency)
        if roundUp, cents < 0, currency == Money.base { await applyRoundUp(expenseCents: -cents) }
        if cents < 0 { await BudgetAlerts.check(store: self); await UnusualNotice.check(store: self) }
        if isDemo { return true }
        guard let uid = activeUid else { return false }
        let payload: [String: Any] = ["id": id, "user_id": uid, "merchant": merchant, "category": effectiveCategory, "account_name": effectiveAccount, "amount_cents": cents, "currency": currency, "occurred_on": date, "reviewed": false, "fingerprint": "native|\(id)", "tags": effectiveTags, "splits": splits.map { ["category": $0.category, "amount": $0.amount] }]
        await queue("POST", "/rest/v1/transactions", payload, upsert: true)
        return true
    }
    /// Adds rows read from a bank file as one upload. Account balances are left alone: a statement describes money already in them.
    /// The unique key on the fingerprint makes the server skip a row sent twice.
    @discardableResult func importTransactions(_ rows: [BankImport.Row], account: String, currency: String) async -> Int {
        guard !rows.isEmpty, isDemo || activeUid != nil else { return 0 }
        var added: [Tx] = []; var payload: [[String: Any]] = []
        for row in rows {
            let income = row.cents > 0
            let parsed = SmartEntry.parse(row.merchant, accounts: accounts, isIncome: income, history: transactions)
            var category = income ? "Otros ingresos" : "Otros gastos"
            if let found = parsed.category, parsed.isIncome ?? income == income { category = found }
            var tags: [String] = []
            if let rule = RuleEngine.firstMatch(merchant: row.merchant, cents: row.cents, account: account, rules: rules)?.rule { category = rule.category; tags = rule.tags ?? [] }
            let id = UUID().uuidString
            added.append(Tx(id: id, merchant: row.merchant, category: category, accountName: account, amountCents: row.cents, currency: currency, occurredOn: row.date, reviewed: false, tags: tags))
            if let uid = activeUid {
                payload.append(["id": id, "user_id": uid, "merchant": row.merchant, "category": category, "account_name": account, "amount_cents": row.cents, "currency": currency, "occurred_on": row.date, "reviewed": false, "fingerprint": row.fingerprint, "tags": tags, "splits": [Any]()])
            }
        }
        transactions.insert(contentsOf: added, at: 0)
        lastImportIDs = added.compactMap(\.id)
        Diagnostics.shared.record("import_done", ["rows": String(added.count)])
        if !payload.isEmpty { await queue("POST", "/rest/v1/transactions?on_conflict=user_id,fingerprint", payload, upsert: true) }
        return added.count
    }
    /// Removes only the most recent import. Imported rows do not change account balances, so undo only removes the rows.
    @discardableResult func undoLastImport() async -> Int {
        let ids = Set(lastImportIDs)
        guard !ids.isEmpty else { return 0 }
        let removed = transactions.filter { tx in ids.contains(tx.id ?? "") }
        transactions.removeAll { ids.contains($0.id ?? "") }
        if !isDemo {
            for id in ids { await queue("DELETE", "/rest/v1/transactions?id=eq.\(id)") }
        }
        lastImportIDs = []
        return removed.count
    }
    /// Adds the round-up of one expense to the goal chosen in Settings. The expense itself and account balances are not touched.
    private func applyRoundUp(expenseCents: Int) async {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: RoundUp.onKey), let goalId = defaults.string(forKey: RoundUp.goalKey), let goal = goals.first(where: { $0.id == goalId }), goal.currency == Money.base else { return }
        let cents = RoundUp.capped(RoundUp.amount(expenseCents: expenseCents), current: goal.currentCents, target: goal.targetCents)
        guard cents > 0 else { return }
        await addToGoal(goal, amount: Double(cents) / 100)
    }
    func addToGoal(_ goal: Goal, amount: Double) async {
        guard amount > 0, let index = goals.firstIndex(where: { $0.id == goal.id }) else { return }
        goals[index].currentCents += Cents.from(amount)
        GoalPaceLog.record(goalId: goal.id ?? "", cents: Cents.from(amount))
        if let id = goal.id { await queue("PATCH", "/rest/v1/savings_goals?id=eq.\(id)", ["current_cents": goals[index].currentCents]) }
    }
    func toggleReviewed(_ tx: Tx) async {
        guard let index = transactions.firstIndex(where: { ($0.id ?? "x") == (tx.id ?? "x") && $0.merchant == tx.merchant && $0.occurredOn == tx.occurredOn }) else { return }
        transactions[index].reviewed.toggle()
        if let id = tx.id { await queue("PATCH", "/rest/v1/transactions?id=eq.\(id)", ["reviewed": transactions[index].reviewed]) }
    }
    func deleteTransaction(_ tx: Tx) async {
        guard let index = transactions.firstIndex(where: { ($0.id ?? "x") == (tx.id ?? "x") && $0.merchant == tx.merchant && $0.occurredOn == tx.occurredOn }) else { return }
        transactions.remove(at: index)
        if let id = tx.id { removeReceipts(txIds: [id]) }
        await adjustBalance(label: tx.accountName, signedCents: -tx.amountCents, currency: tx.currency)
        if let id = tx.id { await queue("DELETE", "/rest/v1/transactions?id=eq.\(id)") }
    }
    @discardableResult func addGoal(name: String, target: Double, current: Double, photo: String? = nil) async -> Bool {
        let id = UUID().uuidString
        goals.append(Goal(id: id, name: name, targetCents: Cents.from(target), currentCents: Cents.from(current), currency: Money.base, deadline: nil, photoUrl: photo))
        if isDemo { return true }
        guard let uid = activeUid else { return false }
        await queue("POST", "/rest/v1/savings_goals", ["id": id, "user_id": uid, "name": name, "target_cents": Cents.from(target), "current_cents": Cents.from(current), "currency": Money.base, "photo_url": photo ?? NSNull()], upsert: true)
        return true
    }
    /// The account a transaction label ("Institution · Name", a name or an institution) points at. Nil when unknown or ambiguous.
    func account(forLabel label: String) -> Account? { HouseholdView.account(forLabel: label, in: accounts) }
    /// Moves an account balance by a signed amount, converted to the account currency. Writes the absolute balance like transfers do.
    func adjustBalance(label: String, signedCents: Int, currency: String) async {
        guard signedCents != 0, let found = account(forLabel: label), let i = accounts.firstIndex(where: { $0.id == found.id }) else { return }
        let accountCurrency = accounts[i].currency
        let delta = currency == accountCurrency ? signedCents : Cents.clamped(Double(signedCents) * (Self.rates[currency] ?? 1) / (Self.rates[accountCurrency] ?? 1))
        accounts[i].balanceCents += delta
        if isDemo { return }
        guard let id = accounts[i].id else { return }
        await queue("PATCH", "/rest/v1/financial_accounts?id=eq.\(id)", ["balance_cents": accounts[i].balanceCents])
    }
    func todayString() -> String { let f = Fmt.day; return f.string(from: Date()) }
    @discardableResult func recordTransfer(from: Account, to: Account, amount: Double, received: Double, note: String?) async -> Bool {
        let sourceCents = Cents.from(amount); let destCents = Cents.from(received)
        guard sourceCents > 0, destCents > 0, let fi = accounts.firstIndex(where: { $0.id == from.id }), let ti = accounts.firstIndex(where: { $0.id == to.id }), fi != ti else { return false }
        let id = UUID().uuidString, day = todayString()
        accounts[fi].balanceCents -= sourceCents; accounts[ti].balanceCents += destCents
        let fromBalance = accounts[fi].balanceCents, toBalance = accounts[ti].balanceCents
        transfers.insert(Transfer(id: id, fromId: from.id ?? "", toId: to.id ?? "", sourceCents: sourceCents, destCents: destCents, sourceCurrency: from.currency, destCurrency: to.currency, date: day, note: note), at: 0)
        if isDemo { return true }
        guard let uid = activeUid, let fid = from.id, let tid = to.id else { return false }
        // Replay-safe: the transfer row has a client id and balances are written as absolute values.
        await queue("POST", "/rest/v1/account_transfers", ["id": id, "user_id": uid, "from_account_id": fid, "to_account_id": tid, "source_amount_cents": sourceCents, "destination_amount_cents": destCents, "source_currency": from.currency, "destination_currency": to.currency, "transferred_on": day, "note": note ?? NSNull()], upsert: true)
        await queue("PATCH", "/rest/v1/financial_accounts?id=eq.\(fid)", ["balance_cents": fromBalance])
        await queue("PATCH", "/rest/v1/financial_accounts?id=eq.\(tid)", ["balance_cents": toBalance])
        return true
    }
    /// Updates an existing transfer by reversing its original cent deltas, then applying the new ones.
    /// Account identities and currencies stay fixed so an edit cannot silently change the meaning of a stored balance.
    @discardableResult func updateTransfer(_ transfer: Transfer, sourceCents: Int, destCents: Int, note: String?) async -> Bool {
        guard sourceCents > 0, destCents > 0, let id = transfer.id,
              let index = transfers.firstIndex(where: { $0.id == id }),
              let fi = accounts.firstIndex(where: { $0.id == transfer.fromId }),
              let ti = accounts.firstIndex(where: { $0.id == transfer.toId }), fi != ti,
              accounts[fi].currency == transfer.sourceCurrency,
              accounts[ti].currency == transfer.destCurrency else { return false }
        guard isDemo || activeUid != nil else { return false }
        let current = transfers[index]
        accounts[fi].balanceCents += current.sourceCents - sourceCents
        accounts[ti].balanceCents += destCents - current.destCents
        let updated = Transfer(id: id, fromId: current.fromId, toId: current.toId, sourceCents: sourceCents, destCents: destCents, sourceCurrency: current.sourceCurrency, destCurrency: current.destCurrency, date: current.date, note: note)
        transfers[index] = updated
        if isDemo { return true }
        await queue("PATCH", "/rest/v1/account_transfers?id=eq.\(id)", ["source_amount_cents": sourceCents, "destination_amount_cents": destCents, "note": note.map { $0 as Any } ?? NSNull()])
        await queue("PATCH", "/rest/v1/financial_accounts?id=eq.\(transfer.fromId)", ["balance_cents": accounts[fi].balanceCents])
        await queue("PATCH", "/rest/v1/financial_accounts?id=eq.\(transfer.toId)", ["balance_cents": accounts[ti].balanceCents])
        return true
    }
    /// Removes a transfer and reverses the exact source and destination cents it recorded.
    @discardableResult func deleteTransfer(_ transfer: Transfer) async -> Bool {
        guard let id = transfer.id,
              let index = transfers.firstIndex(where: { $0.id == id }),
              let fi = accounts.firstIndex(where: { $0.id == transfer.fromId }),
              let ti = accounts.firstIndex(where: { $0.id == transfer.toId }), fi != ti,
              accounts[fi].currency == transfer.sourceCurrency,
              accounts[ti].currency == transfer.destCurrency else { return false }
        guard isDemo || activeUid != nil else { return false }
        let current = transfers[index]
        accounts[fi].balanceCents += current.sourceCents
        accounts[ti].balanceCents -= current.destCents
        transfers.remove(at: index)
        if isDemo { return true }
        await queue("DELETE", "/rest/v1/account_transfers?id=eq.\(id)")
        await queue("PATCH", "/rest/v1/financial_accounts?id=eq.\(transfer.fromId)", ["balance_cents": accounts[fi].balanceCents])
        await queue("PATCH", "/rest/v1/financial_accounts?id=eq.\(transfer.toId)", ["balance_cents": accounts[ti].balanceCents])
        return true
    }
    @discardableResult func saveRecurring(_ item: RecurringItem) async -> Bool {
        var saved = item
        let existed = item.id != nil && recurringItems.contains { $0.id == item.id }
        if saved.id == nil { saved.id = UUID().uuidString }
        if let i = recurringItems.firstIndex(where: { $0.id == saved.id }) { recurringItems[i] = saved } else { recurringItems.append(saved) }
        if isDemo { return true }
        guard let uid = activeUid, let id = saved.id else { return false }
        var payload: [String: Any] = ["name": saved.name, "amount_cents": saved.amountCents, "currency": saved.currency, "category": saved.category, "item_type": saved.type, "frequency": saved.frequency, "next_on": saved.nextOn, "active": saved.active, "account_id": saved.accountId ?? NSNull()]
        if existed { await queue("PATCH", "/rest/v1/recurring_items?id=eq.\(id)", payload) } else { payload["id"] = id; payload["user_id"] = uid; await queue("POST", "/rest/v1/recurring_items", payload, upsert: true) }
        return true
    }
    func deleteRecurring(_ item: RecurringItem) async {
        recurringItems.removeAll { $0.id == item.id }
        if let id = item.id { await queue("DELETE", "/rest/v1/recurring_items?id=eq.\(id)") }
    }
    func toggleRecurringActive(_ item: RecurringItem) async {
        guard let index = recurringItems.firstIndex(where: { $0.id == item.id }) else { return }
        recurringItems[index].active.toggle()
        if let id = item.id { await queue("PATCH", "/rest/v1/recurring_items?id=eq.\(id)", ["active": recurringItems[index].active]) }
    }
    @discardableResult func addRule(merchant: String, category: String, account: String, tags: [String], matchKind: String? = nil, minCents: Int? = nil, maxCents: Int? = nil, appliesTo: String? = nil, priority: Int? = nil) async -> Bool {
        let id = UUID().uuidString
        let rule = TxRule(id: id, merchantContains: merchant, category: category, accountName: account.isEmpty ? nil : account, tags: tags.isEmpty ? nil : tags, matchKind: matchKind, minCents: minCents, maxCents: maxCents, appliesTo: appliesTo, priority: priority)
        rules.append(rule)
        if isDemo { return true }
        guard let uid = activeUid else { return false }
        await queue("POST", "/rest/v1/transaction_rules", RuleEngine.payload(rule, uid: uid), upsert: true)
        return true
    }
    func deleteRule(_ rule: TxRule) async {
        rules.removeAll { $0.id == rule.id }
        if let id = rule.id { await queue("DELETE", "/rest/v1/transaction_rules?id=eq.\(id)") }
    }
    func reconcile(account: Account, verified: Double) async -> Bool {
        let cents = Cents.from(verified)
        guard let i = accounts.firstIndex(where: { $0.id == account.id }) else { return false }
        accounts[i].balanceCents = cents
        if isDemo { return true }
        guard let id = account.id else { return false }
        await queue("PATCH", "/rest/v1/financial_accounts?id=eq.\(id)", ["balance_cents": cents, "last_reconciled_at": ISO8601DateFormatter().string(from: Date())])
        return true
    }
    @discardableResult func createHousehold(name: String) async -> Bool {
        guard !isDemo, let uid = client.userId else { return false }
        let id = UUID().uuidString
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let code = String((0..<6).map { _ in alphabet[Int.random(in: 0..<alphabet.count)] })
        households.append(Household(id: id, name: name, ownerId: uid, inviteCode: code))
        activeHouseholdId = id; householdMembers = [HouseholdMember(userId: uid, role: "owner")]; sharedExpenses = []; settlements = []
        await queue("POST", "/rest/v1/households", ["id": id, "owner_id": uid, "name": name, "invite_code": code], upsert: true)
        await queue("POST", "/rest/v1/household_members", ["household_id": id, "user_id": uid, "role": "owner"], upsert: true)
        return true
    }
    @discardableResult func joinHousehold(code: String) async -> Bool {
        if isDemo { return false }
        do { let space = try await client.joinHousehold(code: code); if !households.contains(where: { $0.id == space.id }) { households.append(space) }; await selectHousehold(space.id ?? ""); return true } catch { return false }
    }
    func selectHousehold(_ id: String) async {
        activeHouseholdId = id
        if isDemo { return }
        householdMembers = (try? await client.fetchMembers(householdId: id)) ?? []
        sharedExpenses = (try? await client.fetchSharedExpenses(householdId: id)) ?? []
        if SettleUpPayments.enabled { settlements = (try? await client.fetchSettlements(householdId: id)) ?? settlements.filter { $0.householdId == id } }
    }
    /// Records that the signed in member paid `to`. Does nothing while SettleUpPayments.enabled is false.
    @discardableResult func recordSettlement(to: String, cents: Int, date: String) async -> Bool {
        guard SettleUpPayments.enabled, let householdId = activeHouseholdId, !isDemo, let uid = client.userId,
              SettleUpPayments.problem(from: uid, to: to, cents: cents, members: householdMembers.map(\.userId)) == nil else { return false }
        let id = UUID().uuidString
        settlements.insert(Settlement(id: id, householdId: householdId, from: uid, to: to, amountCents: cents, date: date), at: 0)
        await queue("POST", "/rest/v1/household_settlements", ["id": id, "household_id": householdId, "from_user": uid, "to_user": to, "amount_cents": cents, "paid_on": date], upsert: true)
        return true
    }
    /// Payments of the group on screen; a list kept from another group must not count in this group's balances.
    var activeSettlements: [Settlement] { settlements.filter { $0.householdId == activeHouseholdId } }
    // MARK: Lent and owed. Every method does nothing while LentAndOwed.enabled is false.
    @discardableResult func addLoan(counterparty: String, direction: String, amountCents: Int, currency: String, date: String, dueOn: String?, note: String?) async -> Bool {
        guard LentAndOwed.enabled, !isDemo, LentAndOwed.problem(counterparty: counterparty, direction: direction, cents: amountCents, date: date, dueOn: dueOn) == nil else { return false }
        let id = UUID().uuidString
        let clean = counterparty.trimmingCharacters(in: .whitespaces), due = (dueOn?.isEmpty ?? true) ? nil : dueOn, text = (note?.isEmpty ?? true) ? nil : note
        loans.insert(Loan(id: id, counterparty: clean, direction: direction, amountCents: amountCents, currency: currency, date: date, dueOn: due, note: text, status: "open"), at: 0)
        if let uid = client.userId {
            await queue("POST", "/rest/v1/loans", ["id": id, "user_id": uid, "counterparty": clean, "direction": direction, "amount_cents": amountCents, "currency": currency, "loan_date": date, "due_on": due ?? NSNull(), "note": text ?? NSNull(), "status": "open"], upsert: true)
        }
        await LoanReminders.reschedule(loans: loans, repayments: loanRepayments)
        return true
    }
    /// A payment above what is left only closes the loan.
    @discardableResult func recordLoanRepayment(_ loan: Loan, cents: Int, date: String) async -> Bool {
        guard LentAndOwed.enabled, !isDemo, let loanId = loan.id, let index = loans.firstIndex(where: { $0.id == loanId }) else { return false }
        guard LentAndOwed.repaymentDateIsValid(loans[index], date: date) else { return false }
        let applied = LentAndOwed.appliedCents(cents, remaining: LentAndOwed.remainingCents(loans[index], loanRepayments))
        guard applied > 0 else { return false }
        let id = UUID().uuidString
        loanRepayments.insert(LoanRepayment(id: id, loanId: loanId, amountCents: applied, date: date), at: 0)
        if let uid = client.userId {
            await queue("POST", "/rest/v1/loan_repayments", ["id": id, "user_id": uid, "loan_id": loanId, "amount_cents": applied, "repaid_on": date], upsert: true)
        }
        if LentAndOwed.remainingCents(loans[index], loanRepayments) == 0 { await markLoanSettled(loans[index]) } else { await LoanReminders.reschedule(loans: loans, repayments: loanRepayments) }
        return true
    }
    func markLoanSettled(_ loan: Loan) async {
        guard LentAndOwed.enabled, let id = loan.id, let index = loans.firstIndex(where: { $0.id == id }) else { return }
        loans[index].status = "settled"
        if client.userId != nil { await queue("PATCH", "/rest/v1/loans?id=eq.\(id)", ["status": "settled"]) }
        await LoanReminders.reschedule(loans: loans, repayments: loanRepayments)
    }
    func deleteLoan(_ loan: Loan) async {
        guard LentAndOwed.enabled, let id = loan.id else { return }
        loans.removeAll { $0.id == id }
        loanRepayments.removeAll { $0.loanId == id }
        if client.userId != nil { await queue("DELETE", "/rest/v1/loans?id=eq.\(id)") }
        await LoanReminders.reschedule(loans: loans, repayments: loanRepayments)
    }
    @discardableResult func deleteSettlement(_ settlement: Settlement) async -> Bool {
        guard SettleUpPayments.enabled, let id = settlement.id, settlement.from == client.userId else { return false }
        settlements.removeAll { $0.id == id }
        await queue("DELETE", "/rest/v1/household_settlements?id=eq.\(id)")
        return true
    }
    @discardableResult func addSharedExpense(merchant: String, amount: Double, category: String, date: String) async -> Bool {
        guard let householdId = activeHouseholdId, !isDemo, let uid = client.userId else { return false }
        let id = UUID().uuidString, cents = Cents.from(amount)
        sharedExpenses.insert(SharedExpense(id: id, householdId: householdId, merchant: merchant, category: category, amountCents: cents, date: date, paidBy: uid), at: 0)
        await queue("POST", "/rest/v1/shared_expenses", ["id": id, "household_id": householdId, "user_id": uid, "merchant": merchant, "category": category, "amount_cents": cents, "occurred_on": date], upsert: true)
        return true
    }
    @discardableResult func addAccount(name: String, institution: String, type: String, currency: String, balance: Double, last4: String, origin: String) async -> Bool {
        let cents = Cents.from(balance)
        let id = UUID().uuidString
        accounts.append(Account(id: id, name: name, institution: institution, accountType: type, currency: currency, balanceCents: cents, lastFour: last4.isEmpty ? nil : last4, origin: origin))
        if isDemo { return true }
        guard let uid = activeUid else { return false }
        await queue("POST", "/rest/v1/financial_accounts", ["id": id, "user_id": uid, "name": name, "institution": institution, "account_type": type, "currency": currency, "balance_cents": cents, "last_four": (last4.isEmpty ? NSNull() : last4) as Any, "origin": origin], upsert: true)
        return true
    }
    @discardableResult func updateAccount(_ account: Account) async -> Bool {
        if let i = accounts.firstIndex(where: { $0.id == account.id }) { accounts[i] = account }
        if let id = account.id { await queue("PATCH", "/rest/v1/financial_accounts?id=eq.\(id)", ["name": account.name, "institution": account.institution, "account_type": account.accountType, "currency": account.currency, "balance_cents": account.balanceCents, "last_four": account.lastFour ?? NSNull(), "origin": account.origin]) }
        return true
    }
    func deleteAccount(_ account: Account) async {
        accounts.removeAll { $0.id == account.id }
        if let id = account.id { await queue("DELETE", "/rest/v1/financial_accounts?id=eq.\(id)") }
    }
    @discardableResult func saveDebt(_ debt: Debt) async -> Bool {
        var saved = debt
        let existed = debt.id != nil && debts.contains { $0.id == debt.id }
        if saved.id == nil { saved.id = UUID().uuidString }
        if let i = debts.firstIndex(where: { $0.id == saved.id }) { debts[i] = saved } else { debts.append(saved) }
        if isDemo { return true }
        guard let uid = activeUid, let id = saved.id else { return false }
        var payload: [String: Any] = ["name": saved.name, "debt_type": saved.debtType, "currency": saved.currency, "original_balance_cents": saved.originalCents, "current_balance_cents": saved.currentCents, "apr": saved.apr, "minimum_payment_cents": saved.minimumCents, "due_day": saved.dueDay ?? NSNull(), "closing_day": saved.closingDay ?? NSNull()]
        if existed { await queue("PATCH", "/rest/v1/debts?id=eq.\(id)", payload) } else { payload["id"] = id; payload["user_id"] = uid; await queue("POST", "/rest/v1/debts", payload, upsert: true) }
        return true
    }
    func saveBudgets(month: String, items: [(category: String, cents: Int, rollover: Bool)]) async -> Bool {
        budgets = items.map { BudgetRow(category: $0.category, plannedCents: $0.cents, rollover: $0.rollover) }
        if isDemo { return true }
        guard let uid = activeUid else { return false }
        let stamp = ISO8601DateFormatter().string(from: Date())
        for item in items {
            await queue("POST", "/rest/v1/budgets", ["user_id": uid, "month": month, "category": item.category, "planned_cents": item.cents, "rollover": item.rollover, "updated_at": stamp], upsert: true)
        }
        return true
    }
    @discardableResult func editTransaction(_ tx: Tx, merchant: String, cents: Int, category: String, account: String, date: String, tags: [String], reviewed: Bool) async -> Bool {
        guard let index = transactions.firstIndex(where: { ($0.id ?? "x") == (tx.id ?? "x") && $0.merchant == tx.merchant && $0.occurredOn == tx.occurredOn }) else { return false }
        if transactions[index].category != category { recordCorrection(of: transactions[index], to: category) }
        transactions[index] = Tx(id: tx.id, merchant: merchant, category: category, accountName: account, amountCents: cents, currency: tx.currency, occurredOn: date, reviewed: reviewed, tags: tags, splits: transactions[index].splits)
        await adjustBalance(label: tx.accountName, signedCents: -tx.amountCents, currency: tx.currency)
        await adjustBalance(label: account, signedCents: cents, currency: tx.currency)
        if let id = tx.id { await queue("PATCH", "/rest/v1/transactions?id=eq.\(id)", ["merchant": merchant, "category": category, "account_name": account, "amount_cents": cents, "occurred_on": date, "tags": tags, "reviewed": reviewed]) }
        return true
    }
    func deleteGoal(_ goal: Goal) async {
        goals.removeAll { $0.id == goal.id }
        if let id = goal.id { await queue("DELETE", "/rest/v1/savings_goals?id=eq.\(id)") }
    }
    func deleteDebt(_ debt: Debt) async {
        debts.removeAll { $0.id == debt.id }
        if let id = debt.id { await queue("DELETE", "/rest/v1/debts?id=eq.\(id)") }
    }
    func payDebt(_ debt: Debt, amount: Double) async {
        let cents = Cents.from(amount)
        guard cents > 0, let index = debts.firstIndex(where: { $0.id == debt.id }) else { return }
        // Never record more than the outstanding balance. The displayed balance and payment history must agree.
        let appliedCents = min(cents, debts[index].currentCents)
        guard appliedCents > 0 else { return }
        let newBalance = debts[index].currentCents - appliedCents
        debts[index].currentCents = newBalance
        let paymentId = UUID().uuidString
        if let id = debt.id { debtPayments.insert(DebtPayment(id: paymentId, debtId: id, amountCents: appliedCents, paidOn: todayString()), at: 0) }
        if isDemo { return }
        guard let uid = activeUid, let id = debt.id else { return }
        await queue("POST", "/rest/v1/debt_payments", ["id": paymentId, "user_id": uid, "debt_id": id, "amount_cents": appliedCents, "paid_on": todayString()], upsert: true)
        await queue("PATCH", "/rest/v1/debts?id=eq.\(id)", ["current_balance_cents": newBalance])
    }
}
