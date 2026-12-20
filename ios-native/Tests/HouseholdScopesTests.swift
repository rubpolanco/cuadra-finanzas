import Foundation
import Testing
@testable import Cuadra

@Suite struct HouseholdScopesTests {
    private func account(_ id: String, _ name: String, inst: String = "Banco") -> Account {
        Account(id: id, name: name, institution: inst, accountType: "checking", currency: "DOP", balanceCents: 0, lastFour: nil, origin: "manual")
    }
    private func tx(_ id: String, _ cents: Int, account: String = "Banco · Corriente", merchant: String = "Tienda", day: String = "2026-12-05") -> Tx {
        Tx(id: id, merchant: merchant, category: "Alimentación", accountName: account, amountCents: cents, currency: "DOP", occurredOn: day, reviewed: true, tags: nil)
    }

    @Test func inheritsAccountScopeAndOverrideWins() {
        let a = account("a1", "Corriente"), b = account("a2", "Efectivo")
        var map = ScopeMap()
        map.setAccount("a1", .shared)
        let inherited = tx("t1", -1_000)
        let cash = tx("t2", -500, account: "Efectivo")
        #expect(HouseholdView.scope(of: inherited, map: map, accounts: [a, b]) == .shared)
        #expect(HouseholdView.scope(of: cash, map: map, accounts: [a, b]) == .personal)
        map.setTransaction("t1", .partner)
        #expect(HouseholdView.scope(of: inherited, map: map, accounts: [a, b]) == .partner)
        map.setTransaction("t1", nil)
        #expect(HouseholdView.scope(of: inherited, map: map, accounts: [a, b]) == .shared)
        // Setting personal on an account is stored as no entry.
        map.setAccount("a1", .personal)
        #expect(map.accounts.isEmpty)
    }

    @Test func unknownAccountLabelFallsBackToPersonal() {
        var map = ScopeMap(); map.setAccount("a1", .shared)
        #expect(HouseholdView.scope(of: tx("t1", -1, account: "Otra cosa"), map: map, accounts: [account("a1", "Corriente")]) == .personal)
    }

    @Test func filterCombinations() {
        let list = [account("a1", "Corriente"), account("a2", "Efectivo")]
        var map = ScopeMap()
        map.setAccount("a1", .shared); map.setAccount("a2", .partner)
        map.setTransaction("t3", .personal)
        let txs = [tx("t1", -100), tx("t2", -200, account: "Efectivo"), tx("t3", -300), tx("t4", -400, account: "Sin cuenta")]
        func ids(_ s: Set<Scope>) -> [String?] { HouseholdView.filter(txs, scope: s, map: map, accounts: list).map(\.id) }
        #expect(ids([.shared]) == ["t1"])
        #expect(ids([.partner]) == ["t2"])
        #expect(ids([.personal]) == ["t3", "t4"])
        #expect(ids([.shared, .partner]) == ["t1", "t2"])
        #expect(ids(Set(Scope.allCases)) == ["t1", "t2", "t3", "t4"])
    }

    @Test func renamedAccountKeepsItsScopeByIdAndOldLabelsStopResolving() {
        var map = ScopeMap(); map.setAccount("a1", .shared)
        let before = [account("a1", "Corriente")]
        let renamed = [account("a1", "Nomina")]
        #expect(HouseholdView.scope(of: tx("t1", -1, account: "Banco · Corriente"), map: map, accounts: before) == .shared)
        // Same account id, new name: a transaction that carries the new label is still shared.
        #expect(HouseholdView.scope(of: tx("t2", -1, account: "Banco · Nomina"), map: map, accounts: renamed) == .shared)
        // A transaction still carrying the old label no longer resolves and is personal until edited. Documented limit.
        #expect(HouseholdView.scope(of: tx("t3", -1, account: "Banco · Corriente"), map: map, accounts: renamed) == .personal)
    }

    @Test func todoIsIdenticalToToday() {
        let list = [account("a1", "Corriente")]
        var map = ScopeMap(); map.setAccount("a1", .shared)
        let txs = [tx("t1", -12_345), tx("t2", 50_000), tx("t3", -999, merchant: "Cafe", day: "2026-11-30")]
        let convert: Aggregates.Convert = { amount, _ in amount }
        let same = HouseholdView.filter(txs, scope: [], map: map, accounts: list)
        #expect(same == txs)
        #expect(Aggregates.totals(same, convert: convert) == Aggregates.totals(txs, convert: convert))
        #expect(Aggregates.spentByCategory(same, convert: convert).map(\.name) == Aggregates.spentByCategory(txs, convert: convert).map(\.name))
        #expect(Aggregates.monthlyTotals(same, convert: convert) == Aggregates.monthlyTotals(txs, convert: convert))
    }

    @Test func shareRoundingRemainderToThePayer() {
        let t = tx("t", -101)
        #expect(HouseholdView.myShareCents(t, shareBps: 5_000) == 51)
        #expect(101 - HouseholdView.myShareCents(t, shareBps: 5_000) == 50)
        for bps in [0, 1, 3_333, 5_000, 6_667, 9_999, 10_000] {
            for cents in [0, 1, 2, 99, 101, 10_001, 123_457] {
                let mine = HouseholdView.myShareCents(tx("x", -cents), shareBps: bps)
                #expect(mine >= 0 && mine <= cents)
                #expect(mine >= cents * bps / 10_000)
            }
        }
        #expect(HouseholdView.myShareCents(tx("x", -777), shareBps: 10_000) == 777)
        #expect(HouseholdView.myShareCents(tx("x", -777), shareBps: 0) == 0)
        #expect(HouseholdView.myShareCents(tx("x", -777), shareBps: 99_999) == 777)
        #expect(HouseholdView.myShareCents(tx("x", -1_000_000_000_000_000), shareBps: 3_333) > 0)
        #expect(HouseholdView.equalShareBps(people: 2) == 5_000 && HouseholdView.equalShareBps(people: 3) == 3_333 && HouseholdView.equalShareBps(people: 0) == 10_000)
    }

    @Test func myShareScalesOnlySharedSpending() {
        let list = [account("a1", "Corriente"), account("a2", "Efectivo")]
        var map = ScopeMap(); map.setAccount("a1", .shared)
        let txs = [tx("t1", -101), tx("t2", -300, account: "Efectivo"), tx("t3", 10_000)]
        let out = HouseholdView.myShare(txs, shareBps: 5_000, map: map, accounts: list)
        #expect(out.map(\.amountCents) == [-51, -300, 10_000])
        #expect(out.map(\.id) == txs.map(\.id))
    }

    @Test func mergeLetsIncomingWin() {
        var a = ScopeMap(); a.setAccount("a1", .shared); a.setTransaction("t1", .partner)
        var b = ScopeMap(); b.setAccount("a1", .partner); b.setAccount("a2", .shared)
        a.merge(b)
        #expect(a.accounts == ["a1": .partner, "a2": .shared] && a.transactions == ["t1": .partner])
    }
}
