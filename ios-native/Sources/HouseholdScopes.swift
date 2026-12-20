import Foundation

/// Who a movement is for. A label kept on this device only: it is never uploaded and the partner never sees it.
enum Scope: String, Codable, CaseIterable, Identifiable {
    case personal, partner, shared
    var id: String { rawValue }
    /// Spanish source text, also the key of the English entry.
    var title: String {
        switch self { case .personal: return "Personal"; case .partner: return "Pareja"; case .shared: return "Compartido" }
    }
}

/// Labels by account id and by transaction id (overrides only). A transaction takes its account's label unless it has its own.
/// Tx is encoded to PostgREST, so the label lives here and never on Tx.
struct ScopeMap: Codable, Equatable {
    var accounts: [String: Scope] = [:]
    var transactions: [String: Scope] = [:]

    var isEmpty: Bool { accounts.isEmpty && transactions.isEmpty }
    var count: Int { accounts.count + transactions.count }

    /// Override, else the account's label, else personal.
    func scope(of tx: Tx, accountId: String?) -> Scope {
        if let id = tx.id, let own = transactions[id] { return own }
        if let accountId, let inherited = accounts[accountId] { return inherited }
        return .personal
    }

    /// Personal is the default, so it is stored as no entry.
    mutating func setAccount(_ id: String, _ scope: Scope) { accounts[id] = scope == .personal ? nil : scope }
    /// Nil removes the override, so the transaction follows its account again.
    mutating func setTransaction(_ id: String, _ scope: Scope?) { transactions[id] = scope }

    /// Entries in `other` win over this map's.
    mutating func merge(_ other: ScopeMap) {
        accounts.merge(other.accounts) { _, new in new }
        transactions.merge(other.transactions) { _, new in new }
    }
}

enum HouseholdView {
    /// The account a transaction label ("Institution · Name", a name or an institution) points at. Nil when unknown or ambiguous.
    static func account(forLabel label: String, in accounts: [Account]) -> Account? {
        let wanted = label.trimmingCharacters(in: .whitespaces).lowercased()
        guard !wanted.isEmpty else { return nil }
        let exact = accounts.filter { "\($0.institution) · \($0.name)".lowercased() == wanted }
        if exact.count == 1 { return exact[0] }
        let loose = accounts.filter { $0.name.lowercased() == wanted || $0.institution.lowercased() == wanted }
        return loose.count == 1 ? loose[0] : nil
    }

    /// Label of each transaction, resolving each distinct account label once.
    static func scope(of tx: Tx, map: ScopeMap, accounts: [Account]) -> Scope {
        map.scope(of: tx, accountId: account(forLabel: tx.accountName, in: accounts)?.id)
    }

    /// An empty set means no filter: the same array comes back, so every number stays as it is today.
    static func filter(_ txs: [Tx], scope wanted: Set<Scope>, map: ScopeMap, accounts: [Account]) -> [Tx] {
        guard !wanted.isEmpty else { return txs }
        var resolved: [String: String?] = [:]
        return txs.filter { tx in
            let accountId: String?
            if let known = resolved[tx.accountName] { accountId = known } else {
                accountId = account(forLabel: tx.accountName, in: accounts)?.id
                resolved[tx.accountName] = accountId
            }
            return wanted.contains(map.scope(of: tx, accountId: accountId))
        }
    }

    /// Basis points for an equal split among `people`, floored. The payer keeps the remainder through `myShareCents`.
    static func equalShareBps(people: Int) -> Int { 10_000 / max(people, 1) }

    /// What the user bears of a movement they paid, in cents (always zero or more). `shareBps` 5000 is 50%.
    /// The partner's part is rounded down and the payer keeps the remainder, so the two parts always add up to the total.
    static func myShareCents(_ tx: Tx, shareBps: Int) -> Int {
        let total = abs(tx.amountCents)
        return total - othersShareCents(total: total, shareBps: shareBps)
    }

    private static func othersShareCents(total: Int, shareBps: Int) -> Int {
        let other = 10_000 - min(max(shareBps, 0), 10_000)
        // Split before multiplying so a very large amount cannot overflow.
        return total / 10_000 * other + total % 10_000 * other / 10_000
    }

    /// The transactions as seen in "Mi parte": shared spending is cut to the user's share; everything else is untouched.
    static func myShare(_ txs: [Tx], shareBps: Int, map: ScopeMap, accounts: [Account]) -> [Tx] {
        var resolved: [String: String?] = [:]
        return txs.map { tx in
            guard tx.amountCents < 0 else { return tx }
            let accountId: String?
            if let known = resolved[tx.accountName] { accountId = known } else {
                accountId = account(forLabel: tx.accountName, in: accounts)?.id
                resolved[tx.accountName] = accountId
            }
            guard map.scope(of: tx, accountId: accountId) == .shared else { return tx }
            var mine = tx
            mine.amountCents = -myShareCents(tx, shareBps: shareBps)
            return mine
        }
    }
}
