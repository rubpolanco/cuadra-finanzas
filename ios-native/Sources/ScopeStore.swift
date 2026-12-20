import Foundation

extension Persistence {
    /// Scope labels of one user, in their own file under Application Support (file protected). Never uploaded.
    @discardableResult
    static func saveScopes(_ map: ScopeMap, uid: String) -> Bool {
        guard let url = fileURL("scopes-\(uid)") else { return false }
        if map.isEmpty { try? FileManager.default.removeItem(at: url); return true }
        do { try JSONEncoder().encode(map).write(to: url, options: [.atomic, .completeFileProtection]); return true }
        catch { Diagnostics.shared.record("persist_failed", ["file": "scopes", "error": String(describing: type(of: error))]); return false }
    }
    static func loadScopes(uid: String) -> ScopeMap? { load(ScopeMap.self, name: "scopes-\(uid)") }
}

extension Store {
    func reloadScopes() { scopes = activeUid.flatMap { Persistence.loadScopes(uid: $0) } ?? ScopeMap() }

    private func saveScopes() {
        guard !isDemo, let uid = activeUid else { return }
        if !Persistence.saveScopes(scopes, uid: uid) { storageFailed = true }
    }

    func mergeScopes(_ incoming: ScopeMap) {
        scopes.merge(incoming)
        saveScopes()
    }

    func setScope(account: Account, _ scope: Scope) {
        guard let id = account.id else { return }
        scopes.setAccount(id, scope)
        saveScopes()
    }

    func setScope(transaction: Tx, _ scope: Scope?) {
        guard let id = transaction.id else { return }
        scopes.setTransaction(id, scope)
        saveScopes()
    }

    func accountScope(_ account: Account) -> Scope { account.id.flatMap { scopes.accounts[$0] } ?? .personal }

    /// The label a transaction has now, from its own override or its account.
    func scope(of tx: Tx) -> Scope { HouseholdView.scope(of: tx, map: scopes, accounts: accounts) }

    /// Transactions seen through a scope filter. A nil filter is "Todo" and returns the same array.
    func scoped(_ txs: [Tx], _ filter: Scope?) -> [Tx] {
        guard let filter else { return txs }
        return HouseholdView.filter(txs, scope: [filter], map: scopes, accounts: accounts)
    }

    /// Share of a shared expense the user bears, in basis points: an equal split among the household, or between two people without one.
    var myShareBps: Int { HouseholdView.equalShareBps(people: activeHouseholdId != nil ? max(householdMembers.count, 1) : 2) }

    /// "Mi parte": shared spending cut to the user's share.
    func myShareView(_ txs: [Tx]) -> [Tx] { HouseholdView.myShare(txs, shareBps: myShareBps, map: scopes, accounts: accounts) }
}
