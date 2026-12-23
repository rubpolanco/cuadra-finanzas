import Testing
import Foundation
@testable import Cuadra

private func row(_ id: String, _ merchant: String = "Uber", _ category: String = "Otros gastos", tags: [String]? = nil, reviewed: Bool = false, cents: Int = -1000) -> Tx {
    Tx(id: id, merchant: merchant, category: category, accountName: "Cuenta", amountCents: cents, currency: "DOP", occurredOn: "2026-01-05", reviewed: reviewed, tags: tags)
}
private func json(_ op: PendingOp) -> [String: Any] {
    (op.body.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:]
}

struct BulkPathsTests {
    @Test func chunksOfAHundredKeepEveryIdOnce() {
        let ids = (1...250).map { "id-\($0)" }
        let paths = BulkPaths.paths(table: "transactions", ids: ids)
        #expect(paths.count == 3)
        func listed(_ path: String) -> [String] {
            let inside = path.drop { $0 != "(" }.dropFirst().dropLast()
            return inside.split(separator: ",").map(String.init)
        }
        #expect(listed(paths[0]).count == 100 && listed(paths[1]).count == 100 && listed(paths[2]).count == 50)
        #expect(paths.flatMap(listed) == ids)
        #expect(paths[0].hasPrefix("/rest/v1/transactions?id=in.(id-1,id-2,"))
    }

    @Test func repeatedAndOddIdsAreHandled() {
        #expect(BulkPaths.paths(table: "t", ids: ["a", "a", "b"]) == ["/rest/v1/t?id=in.(a,b)"])
        #expect(BulkPaths.paths(table: "t", ids: []).isEmpty)
        #expect(BulkPaths.paths(table: "t", ids: ["a", "x),y"]) == ["/rest/v1/t?id=in.(a)", "/rest/v1/t?id=eq.x),y"])
        #expect(BulkPaths.paths(table: "t", ids: ["a", "b", "c"], chunk: 2) == ["/rest/v1/t?id=in.(a,b)", "/rest/v1/t?id=in.(c)"])
    }
}

@Suite(.serialized) @MainActor
struct BulkEditTests {
    private func makeStore(_ uid: String, _ txs: [Tx]) -> Store {
        let store = Store()
        store.client.userId = uid
        store.client.accessToken = "unit-test-token"
        store.signedIn = true
        store.remote = FakeRemote()
        store.transactions = txs
        return store
    }

    @Test func categoryForManyRowsIsOneLocalUpdateAndChunkedPatches() async {
        let rows = (1...250).map { row("id-\($0)") } + [row("other")]
        let store = makeStore("unit-test-bulk-1", rows)
        defer { store.signOutAll() }
        let before = await store.bulkUpdate(ids: Set((1...250).map { "id-\($0)" }), category: "Transporte")
        #expect(before.count == 250)
        #expect(store.transactions.filter { $0.category == "Transporte" }.count == 250)
        #expect(store.transactions.first { $0.id == "other" }?.category == "Otros gastos")
        #expect(store.outbox.count == 3)
        #expect(store.outbox.allSatisfy { $0.method == "PATCH" && $0.path.hasPrefix("/rest/v1/transactions?id=in.(") })
        #expect(json(store.outbox[0])["category"] as? String == "Transporte")
        #expect(json(store.outbox[0])["reviewed"] == nil)
        #expect(Set(store.corrections.editedIds).count == 250)
    }

    @Test func reviewedOnlySendsReviewed() async {
        let store = makeStore("unit-test-bulk-2", [row("a"), row("b", reviewed: true)])
        defer { store.signOutAll() }
        let before = await store.bulkUpdate(ids: ["a", "b"], reviewed: true)
        #expect(before.map(\.id) == ["a"])
        #expect(store.outbox.count == 1)
        #expect(json(store.outbox[0]) as NSDictionary == ["reviewed": true] as NSDictionary)
        #expect(store.corrections.editedIds.isEmpty)
    }

    @Test func tagsAreAddedPerRowWithoutDuplicates() async {
        let store = makeStore("unit-test-bulk-3", [row("a", tags: ["viaje"]), row("b"), row("c", tags: ["viaje", "trabajo"])])
        defer { store.signOutAll() }
        await store.bulkUpdate(ids: ["a", "b", "c"], addTags: ["viaje", "trabajo"])
        #expect(store.transactions.map { $0.tags ?? [] } == [["viaje", "trabajo"], ["viaje", "trabajo"], ["viaje", "trabajo"]])
        #expect(store.outbox.map(\.path) == ["/rest/v1/transactions?id=eq.a", "/rest/v1/transactions?id=eq.b"])
    }

    @Test func nothingToChangeQueuesNothing() async {
        let store = makeStore("unit-test-bulk-4", [row("a", "Uber", "Transporte")])
        defer { store.signOutAll() }
        #expect(await store.bulkUpdate(ids: ["a"], category: "Transporte").isEmpty)
        #expect(await store.bulkUpdate(ids: [], category: "Hogar").isEmpty)
        #expect(await store.bulkUpdate(ids: ["a"]).isEmpty)
        #expect(store.outbox.isEmpty)
    }

    @Test func undoPutsCategoryReviewedAndTagsBack() async {
        let store = makeStore("unit-test-bulk-5", [row("a", tags: ["x"]), row("b", "Otro", "Hogar", reviewed: true)])
        defer { store.signOutAll() }
        let original = store.transactions
        let before = await store.bulkUpdate(ids: ["a", "b"], category: "Salud", addTags: ["y"], reviewed: false)
        #expect(store.transactions != original)
        await store.restoreRows(before)
        #expect(store.transactions == original)
        let restorePaths = store.outbox.suffix(from: store.outbox.count - 3).map(\.path)
        #expect(restorePaths.allSatisfy { $0.hasPrefix("/rest/v1/transactions?id=") })
    }

    @Test func sameRowsPatchedTwiceMergeIntoOneRequestWithLatestValues() async {
        let store = makeStore("unit-test-bulk-6", [row("a"), row("b")])
        defer { store.signOutAll() }
        await store.bulkUpdate(ids: ["a", "b"], category: "Salud")
        await store.bulkUpdate(ids: ["a", "b"], reviewed: true)
        await store.bulkUpdate(ids: ["a", "b"], category: "Hogar")
        let batch = store.nextBatch()
        #expect(batch.count == 3)
        #expect(batch.op.path == "/rest/v1/transactions?id=in.(a,b)")
        #expect(json(batch.op) as NSDictionary == ["category": "Hogar", "reviewed": true] as NSDictionary)
    }

    @Test func differentIdListsAreNeverMerged() async {
        let store = makeStore("unit-test-bulk-7", [row("a"), row("b"), row("c")])
        defer { store.signOutAll() }
        await store.bulkUpdate(ids: ["a", "b"], category: "Salud")
        await store.bulkUpdate(ids: ["c"], category: "Hogar")
        #expect(store.nextBatch().count == 1)
        #expect(store.outbox.count == 2)
    }

    @Test func bulkDeleteRemovesRowsAndSendsChunkedDeletes() async {
        let rows = (1...120).map { row("id-\($0)") } + [row("keep")]
        let store = makeStore("unit-test-bulk-8", rows)
        defer { store.signOutAll() }
        #expect(await store.bulkDelete(ids: Set((1...120).map { "id-\($0)" })) == 120)
        #expect(store.transactions.map(\.id) == ["keep"])
        let deletes = store.outbox.filter { $0.method == "DELETE" }
        #expect(deletes.count == 2)
        #expect(deletes.allSatisfy { $0.path.hasPrefix("/rest/v1/transactions?id=in.(") })
    }

    @Test func retroApplyChangesCategoriesWithoutCountingAsHandEdits() async {
        let store = makeStore("unit-test-bulk-9", [row("a", "Uber"), row("b", "Uber"), row("c", "Colmado")])
        defer { store.signOutAll() }
        let rules = [TxRule(id: "r", merchantContains: "uber", category: "Transporte", accountName: nil, tags: nil)]
        let changes = RuleEngine.preview(rules: rules, over: store.transactions)
        let before = await store.applyRuleChanges(changes)
        #expect(before.count == 2)
        #expect(store.transactions.map(\.category) == ["Transporte", "Transporte", "Otros gastos"])
        #expect(store.corrections.editedIds.isEmpty)
        await store.restoreRows(before)
        #expect(store.transactions.map(\.category) == ["Otros gastos", "Otros gastos", "Otros gastos"])
    }

    @Test func retroApplyPreviewSkipsRowsEditedByHand() async {
        let store = makeStore("unit-test-bulk-10", [row("a", "Uber"), row("b", "Uber")])
        defer { store.signOutAll() }
        let edited = store.transactions[0]
        await store.editTransaction(edited, merchant: "Uber", cents: -1000, category: "Vida y ocio", account: "Cuenta", date: "2026-01-05", tags: [], reviewed: false)
        let rules = [TxRule(id: "r", merchantContains: "uber", category: "Transporte", accountName: nil, tags: nil)]
        let changes = RuleEngine.preview(rules: rules, over: store.transactions, skipping: Set(store.corrections.editedIds))
        #expect(changes.map { $0.tx.id } == ["b"])
        #expect(store.transactions[0].category == "Vida y ocio")
    }

    @Test func undoingBulkCategoryClearsOnlyNewHandEditMarks() async {
        let store = makeStore("unit-test-bulk-11", [row("a"), row("b")])
        defer { store.signOutAll() }
        store.corrections.markEdited(["a"])
        let before = await store.bulkUpdate(ids: ["a", "b"], category: "Transporte")
        #expect(Set(store.corrections.editedIds) == ["a", "b"])
        await store.restoreRows(before, clearHandEdited: ["b"])
        #expect(store.corrections.editedIds == ["a"])
    }
}

@Suite(.serialized) @MainActor
struct CorrectionLogTests {
    @Test func recordsOnlyRealChangesAndKeepsTheLastFiveHundred() {
        var log = CorrectionLog()
        log.record(merchant: "Uber", from: "A", to: "A", txId: "x", at: "2026-01-01")
        #expect(log.isEmpty)
        for i in 0..<520 { log.record(merchant: "M\(i)", from: "A", to: "B", txId: "t\(i)", at: "2026-01-01") }
        #expect(log.entries.count == 500)
        #expect(log.entries.first?.merchant == "M20")
        #expect(log.editedIds.count == 520)
    }

    @Test func countIgnoresCaseAndAccents() {
        var log = CorrectionLog()
        log.record(merchant: "Café Sol", from: "A", to: "Alimentación", txId: "1", at: "d")
        log.record(merchant: "CAFE SOL", from: "B", to: "Alimentación", txId: "2", at: "d")
        log.record(merchant: "Cafe Sol", from: "A", to: "Hogar", txId: "3", at: "d")
        #expect(log.count(merchant: "cafe sol", to: "Alimentación") == 2)
        #expect(log.count(merchant: "cafe sol", to: "Hogar") == 1)
    }

    @Test func oldAndEmptyFilesDecodeAndMergeDoesNotDuplicate() throws {
        let empty = try JSONDecoder().decode(CorrectionLog.self, from: Data("{}".utf8))
        #expect(empty.isEmpty)
        var a = CorrectionLog(); a.record(merchant: "X", from: "A", to: "B", txId: "1", at: "d")
        var b = a; b.record(merchant: "Y", from: "A", to: "B", txId: "2", at: "d")
        a.merge(b); a.merge(b)
        #expect(a.entries.count == 2)
        #expect(a.editedIds == ["1", "2"])
    }

    @Test func editingACategoryRecordsItAndSameCategoryDoesNot() async {
        let store = Store(); store.client.userId = "unit-test-corr-1"; store.client.accessToken = "t"; store.signedIn = true; store.remote = FakeRemote()
        store.transactions = [row("a", "Uber", "Otros gastos")]
        defer { store.signOutAll() }
        await store.editTransaction(store.transactions[0], merchant: "Uber", cents: -1000, category: "Otros gastos", account: "Cuenta", date: "2026-01-05", tags: [], reviewed: false)
        #expect(store.corrections.isEmpty)
        await store.editTransaction(store.transactions[0], merchant: "Uber", cents: -1000, category: "Transporte", account: "Cuenta", date: "2026-01-05", tags: [], reviewed: false)
        #expect(store.corrections.entries.map(\.to) == ["Transporte"])
        #expect(store.corrections.editedIds == ["a"])
    }

    @Test func fileIsProtectedAndWipedOnSignOut() async throws {
        let store = Store(); store.client.userId = "unit-test-corr-2"; store.client.accessToken = "t"; store.signedIn = true; store.remote = FakeRemote()
        store.transactions = [row("a", "Uber", "Otros gastos")]
        await store.editTransaction(store.transactions[0], merchant: "Uber", cents: -1000, category: "Transporte", account: "Cuenta", date: "2026-01-05", tags: [], reviewed: false)
        let url = try #require(Persistence.fileURL("corrections-unit-test-corr-2"))
        #expect(FileManager.default.fileExists(atPath: url.path))
        #expect(Persistence.loadCorrections(uid: "unit-test-corr-2") == store.corrections)
        store.signOutAll()
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(store.corrections.isEmpty)
    }

    @Test func backupCarriesCorrectionsAndOldBackupsHaveNone() throws {
        let store = Store(); store.client.userId = "unit-test-corr-3"; store.client.accessToken = "t"; store.signedIn = true; store.remote = FakeRemote()
        defer { store.signOutAll() }
        store.corrections.record(merchant: "Uber", from: "A", to: "B", txId: "1", at: "d")
        let dir = FileManager.default.temporaryDirectory
        let url = try #require(store.backupFile(to: dir, name: "corr-test.json"))
        let decoded = try #require(Backup.decode(try Data(contentsOf: url)))
        #expect(decoded.corrections == store.corrections)
        try? FileManager.default.removeItem(at: url)
        let old = #"{"format":"cuadra-backup","version":2,"transactions":[]}"#
        #expect(Backup.decode(Data(old.utf8))?.corrections == nil)
    }
}
