import Foundation
import Testing
@testable import Cuadra

@Suite(.serialized) struct ScopeStoreTests {
    private func sample() -> Backup {
        var b = Backup(createdAt: "2026-12-20T10:00:00Z", baseCurrency: "USD", country: "US", rates: [:], month: "2026-12", lastMonth: "2026-11")
        b.accounts = [Account(id: "a1", name: "Corriente", institution: "Banco", accountType: "checking", currency: "USD", balanceCents: 100, lastFour: nil, origin: "manual")]
        b.transactions = [Tx(id: "t1", merchant: "Super", category: "Alimentación", accountName: "Banco · Corriente", amountCents: -2_500, currency: "USD", occurredOn: "2026-12-01", reviewed: true, tags: nil)]
        return b
    }

    @Test func backupRoundTripKeepsScopes() throws {
        var b = sample()
        var map = ScopeMap(); map.setAccount("a1", .shared); map.setTransaction("t1", .partner)
        b.scopes = map
        let back = try #require(Backup.decode(try JSONEncoder().encode(b)))
        #expect(back.scopes == map)
        #expect(back.count == sample().count + 2)
    }

    @Test func filesWithoutScopesStillDecode() throws {
        let b = sample()
        let data = try JSONEncoder().encode(b)
        let text = try #require(String(data: data, encoding: .utf8))
        #expect(!text.contains("scopes"))
        let back = try #require(Backup.decode(data))
        #expect(back.scopes == nil && back.transactions.count == 1)
        // A file that never heard of scopes, written by hand.
        let old = #"{"format":"cuadra-backup","version":2,"transactions":[],"accounts":[],"debts":[],"goals":[],"budgets":[],"lastBudgets":[],"transfers":[],"recurring":[],"rules":[],"payments":[],"households":[],"sharedExpenses":[]}"#
        #expect(Backup.decode(Data(old.utf8))?.scopes == nil)
    }

    @Test func scopesAreNeverUploaded() throws {
        var b = sample()
        var map = ScopeMap(); map.setAccount("a1", .shared); map.setTransaction("t1", .shared)
        b.scopes = map
        let batches = b.uploadBatches(uid: "u1")
        #expect(!batches.contains { $0.path.contains("scope") })
        for batch in batches { for row in batch.rows { #expect(!row.keys.contains { $0.lowercased().contains("scope") }) } }
        let encoded = try JSONEncoder().encode(b.transactions[0])
        let keys = try #require(try JSONSerialization.jsonObject(with: encoded) as? [String: Any]).keys
        #expect(!keys.contains { $0.lowercased().contains("scope") })
    }

    @Test func fileRoundTripAndClear() {
        let uid = "scopes-test-\(UUID().uuidString)"
        var map = ScopeMap(); map.setAccount("a1", .partner)
        #expect(Persistence.saveScopes(map, uid: uid))
        #expect(Persistence.loadScopes(uid: uid) == map)
        Persistence.clear(uid: uid)
        #expect(Persistence.loadScopes(uid: uid) == nil)
        // An empty map removes the file.
        #expect(Persistence.saveScopes(map, uid: uid))
        #expect(Persistence.saveScopes(ScopeMap(), uid: uid))
        #expect(Persistence.loadScopes(uid: uid) == nil)
    }
}
