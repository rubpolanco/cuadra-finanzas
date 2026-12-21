import Foundation

/// Everything the app stores, in one file. Files written before this format hold only a Snapshot and still restore.
struct Backup: Codable, Equatable {
    static let formatName = "cuadra-backup"
    var format = Backup.formatName
    var version = 2
    var createdAt = ""
    var baseCurrency = ""
    var country = ""
    var rates: [String: Double] = [:]
    var month = ""
    var lastMonth = ""
    var transactions: [Tx] = []
    var accounts: [Account] = []
    var debts: [Debt] = []
    var goals: [Goal] = []
    var budgets: [BudgetRow] = []
    var lastBudgets: [BudgetRow] = []
    var transfers: [Transfer] = []
    var recurring: [RecurringItem] = []
    var rules: [TxRule] = []
    var payments: [DebtPayment] = []
    var households: [Household] = []
    var sharedExpenses: [SharedExpense] = []
    /// Absent in older files and while payments between members are switched off.
    var settlements: [Settlement]? = nil
    /// Absent in older files and while lent and owed is switched off.
    var loans: [Loan]? = nil
    var loanRepayments: [LoanRepayment]? = nil
    /// Saved reports from this device; absent in older files.
    var reportPresets: [SavedReport]? = nil
    /// Assets, valuations and net worth points kept on the device. Absent in older files.
    var netWorth: NetWorthBook? = nil
    /// Personal, partner and shared labels from this device. Absent in older files. Never uploaded.
    var scopes: ScopeMap? = nil
    /// Category corrections made by hand on this device. Absent in older files.
    var corrections: CorrectionLog? = nil
    /// Paycheck planner choices and confirmed plans from this device. Absent in older files.
    var paycheck: PaycheckSettings? = nil
    /// Unusual spending choices from this device. Absent in older files.
    var unusual: UnusualState? = nil
    /// Household budget lines. Absent in older files and while household budgets are switched off.
    var householdBudgets: [HouseholdBudgets.Row]? = nil
    /// Receipt index rows (text and sizes, never the photos). Absent in older files and when no receipt is kept.
    var receipts: [ReceiptRef]? = nil

    /// Rows in the file, all tables together.
    var count: Int {
        let main: Int = transactions.count + accounts.count + debts.count + goals.count + budgets.count + lastBudgets.count + transfers.count
        let more: Int = recurring.count + rules.count + payments.count + households.count + sharedExpenses.count
        let optional: Int = (settlements?.count ?? 0) + (loans?.count ?? 0) + (loanRepayments?.count ?? 0)
        let device: Int = (netWorth?.count ?? 0) + (scopes?.count ?? 0) + (householdBudgets?.count ?? 0) + (receipts?.count ?? 0)
        return main + more + optional + device
    }

    static func make(snapshot s: Snapshot, households: [Household], sharedExpenses: [SharedExpense], settlements: [Settlement] = [], loans: [Loan] = [], loanRepayments: [LoanRepayment] = [], netWorth: NetWorthBook? = nil, base: String, country: String, rates: [String: Double], now: Date = Date()) -> Backup {
        let calendar = Calendar.current
        let previous = calendar.date(byAdding: .month, value: -1, to: now) ?? now
        return Backup(createdAt: ISO8601DateFormatter().string(from: now), baseCurrency: base, country: country, rates: rates,
                      month: Fmt.month.string(from: now), lastMonth: Fmt.month.string(from: previous),
                      transactions: s.transactions, accounts: s.accounts, debts: s.debts, goals: s.goals, budgets: s.budgets,
                      lastBudgets: s.lastBudgets ?? [], transfers: s.transfers, recurring: s.recurring, rules: s.rules,
                      payments: s.payments ?? [], households: households, sharedExpenses: sharedExpenses, settlements: settlements.isEmpty ? nil : settlements, loans: loans.isEmpty ? nil : loans, loanRepayments: loanRepayments.isEmpty ? nil : loanRepayments, netWorth: netWorth)
    }

    /// Reads a current backup or an older Snapshot file. Nil when the data is neither.
    /// A backup file comes from outside the app. Past this size, or with a number that would overflow the sums, it is refused.
    static let maxBytes = 25_000_000
    static let maxNumber = 1e15

    /// Checked on the file before it is read, so a huge file is never loaded into memory just to be refused.
    static func isWithinLimit(_ url: URL) -> Bool { ((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) <= maxBytes }

    static func isSane(_ node: Any) -> Bool {
        if let number = node as? NSNumber { return abs(number.doubleValue) <= maxNumber }
        if let list = node as? [Any] { return list.allSatisfy(isSane) }
        if let dict = node as? [String: Any] { return dict.values.allSatisfy(isSane) }
        return true
    }

    static func decode(_ data: Data, now: Date = Date()) -> Backup? {
        guard data.count <= maxBytes, let tree = try? JSONSerialization.jsonObject(with: data), isSane(tree) else { return nil }
        let decoder = JSONDecoder()
        if let backup = try? decoder.decode(Backup.self, from: data), backup.format == formatName { return backup.sanitized() }
        guard let snapshot = try? decoder.decode(Snapshot.self, from: data) else { return nil }
        return make(snapshot: snapshot, households: [], sharedExpenses: [], base: "", country: "", rates: [:], now: now).sanitized()
    }

    /// Row ids end up in request paths (`id=eq.<id>`), so a file from outside may only carry plain ones: letters, digits, "-" and "_", at most 64.
    /// A row with any other id is dropped; a row without an id is kept.
    static func isSafeID(_ id: String) -> Bool {
        !id.isEmpty && id.utf8.count <= 64 && id.utf8.allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 90) || ($0 >= 97 && $0 <= 122) || $0 == 45 || $0 == 95 }
    }

    func sanitized() -> Backup {
        func keep<T>(_ items: [T], _ id: (T) -> String?) -> [T] { items.filter { id($0).map(Backup.isSafeID) ?? true } }
        var out = self
        out.transactions = keep(transactions) { $0.id }
        out.accounts = keep(accounts) { $0.id }
        out.debts = keep(debts) { $0.id }
        out.goals = keep(goals) { $0.id }
        out.transfers = keep(transfers) { $0.id }
        out.recurring = keep(recurring) { $0.id }
        out.rules = keep(rules) { $0.id }
        out.payments = keep(payments) { $0.id }
        out.households = keep(households) { $0.id }
        out.sharedExpenses = keep(sharedExpenses) { $0.id }
        out.settlements = settlements.map { keep($0) { $0.id } }
        out.loans = loans.map { keep($0) { $0.id } }
        out.loanRepayments = loanRepayments.map { keep($0) { $0.id } }
        out.householdBudgets = householdBudgets.map { keep($0) { $0.id } }
        out.paycheck = paycheck?.sanitized()
        return out
    }

    /// Upload batches in dependency order (accounts and debts before the rows that point at them).
    /// Groups you do not own and expenses paid by others are skipped: the server would refuse them.
    /// Settlements go up only when the payer is `uid` and the feature is on, because the table may not exist yet.
    func uploadBatches(uid: String, settlementsEnabled: Bool = SettleUpPayments.enabled, loansEnabled: Bool = LentAndOwed.enabled, ruleConditionsEnabled: Bool = RuleConditions.enabled, householdBudgetsEnabled: Bool = HouseholdBudgets.enabled) -> [(path: String, rows: [[String: Any]])] {
        func rows<T: Encodable>(_ items: [T], _ extra: (inout [String: Any]) -> Void = { _ in }) -> [[String: Any]] {
            items.compactMap { item in
                guard let data = try? JSONEncoder().encode(item), var dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
                dict["user_id"] = uid
                extra(&dict)
                return dict
            }
        }
        let stamp = ISO8601DateFormatter().string(from: Date())
        let owned = households.filter { $0.ownerId == uid }
        let ownedIds = Set(owned.compactMap(\.id))
        let myShared = sharedExpenses.filter { $0.paidBy == uid && ownedIds.contains($0.householdId) }
        let members: [[String: Any]] = owned.compactMap { h in h.id.map { id -> [String: Any] in ["household_id": id, "user_id": uid, "role": "owner"] } }
        let owner: ([String: Any]) -> [String: Any] = { var d = $0; d["owner_id"] = uid; d.removeValue(forKey: "user_id"); return d }
        let all: [(path: String, rows: [[String: Any]])] = [
            ("/rest/v1/financial_accounts", rows(accounts)),
            ("/rest/v1/debts", rows(debts)),
            ("/rest/v1/savings_goals", rows(goals)),
            ("/rest/v1/transactions", rows(transactions) { $0["fingerprint"] = "native|\($0["id"] as? String ?? UUID().uuidString)" }),
            ("/rest/v1/account_transfers", rows(transfers)),
            ("/rest/v1/recurring_items", rows(recurring)),
            ("/rest/v1/transaction_rules", rows(rules) { dict in if !ruleConditionsEnabled { for key in RuleConditions.keys { dict.removeValue(forKey: key) } } }),
            ("/rest/v1/debt_payments", rows(payments)),
            ("/rest/v1/budgets", rows(budgets) { $0["month"] = month; $0["updated_at"] = stamp }),
            ("/rest/v1/budgets", rows(lastBudgets) { $0["month"] = lastMonth; $0["updated_at"] = stamp }),
            ("/rest/v1/households", rows(owned).map(owner)),
            ("/rest/v1/household_members", members),
            ("/rest/v1/shared_expenses", rows(myShared)),
            ("/rest/v1/household_settlements", settlementsEnabled ? rows((settlements ?? []).filter { $0.from == uid }) { $0.removeValue(forKey: "user_id") } : []),
            // Only lines of groups you own go up, and only while the feature is on, because the table may not exist yet.
            (HouseholdBudgets.path, householdBudgetsEnabled ? rows((householdBudgets ?? []).filter { ownedIds.contains($0.householdId) }) { dict in dict.removeValue(forKey: "user_id"); dict["updated_by"] = uid } : []),
        ]
        // Loans go first, then the repayments that point at them.
        let lent: [(path: String, rows: [[String: Any]])] = loansEnabled ? [("/rest/v1/loans", rows(loans ?? [])), ("/rest/v1/loan_repayments", rows(loanRepayments ?? []))] : []
        return (all + lent).filter { !$0.rows.isEmpty }
    }

    /// New items replace old ones with the same key; the rest are kept.
    static func union<T>(_ old: [T], _ new: [T], key: (T) -> String?) -> [T] {
        var result = old
        // Position of the first item with each key, so a large file does not rescan the list for every row.
        var position: [String: Int] = [:]
        for (i, item) in old.enumerated() { if let k = key(item), position[k] == nil { position[k] = i } }
        for item in new {
            if let k = key(item), let i = position[k] { result[i] = item } else {
                result.append(item)
                if let k = key(item) { position[k] = result.count - 1 }
            }
        }
        return result
    }
}
