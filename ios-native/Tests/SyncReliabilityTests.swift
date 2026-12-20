import Testing
import Foundation
@testable import Cuadra

private func makeOp(_ method: String, _ path: String, _ body: [String: Any]? = nil, upsert: Bool = false) -> PendingOp {
    PendingOp(id: UUID().uuidString, method: method, path: path, body: body.flatMap { try? JSONSerialization.data(withJSONObject: $0) }, upsert: upsert)
}

private func rows(_ op: PendingOp) -> [[String: Any]] {
    guard let body = op.body, let json = try? JSONSerialization.jsonObject(with: body) else { return [] }
    return (json as? [[String: Any]]) ?? (json as? [String: Any]).map { [$0] } ?? []
}

@Suite(.serialized) @MainActor
struct OutboxBatchingTests {
    private func makeStore(uid: String) -> (Store, FakeRemote) {
        let remote = FakeRemote()
        let store = Store()
        store.client.userId = uid
        store.client.accessToken = "unit-test-token"
        store.signedIn = true
        store.remote = remote
        return (store, remote)
    }

    @Test func singleOpIsSentAsItIs() {
        let (store, _) = makeStore(uid: "unit-test-outbox-1")
        defer { store.signOutAll() }
        let op = makeOp("POST", "/rest/v1/goals", ["id": "g1"], upsert: true)
        store.outbox = [op]
        let batch = store.nextBatch()
        #expect(batch.count == 1)
        #expect(batch.op.id == op.id)
    }

    @Test func neighbouringUpsertsToOneEndpointBecomeOneArray() {
        let (store, _) = makeStore(uid: "unit-test-outbox-2")
        defer { store.signOutAll() }
        store.outbox = (1...3).map { makeOp("POST", "/rest/v1/goals", ["id": "g\($0)"], upsert: true) }
        let batch = store.nextBatch()
        #expect(batch.count == 3)
        #expect(rows(batch.op).compactMap { $0["id"] as? String } == ["g1", "g2", "g3"])
        #expect(batch.op.id == store.outbox[0].id)
    }

    @Test func aDifferentPathStopsTheMerge() {
        let (store, _) = makeStore(uid: "unit-test-outbox-3")
        defer { store.signOutAll() }
        store.outbox = [makeOp("POST", "/rest/v1/goals", ["id": "1"], upsert: true), makeOp("POST", "/rest/v1/goals", ["id": "2"], upsert: true), makeOp("POST", "/rest/v1/debts", ["id": "3"], upsert: true)]
        #expect(store.nextBatch().count == 2)
    }

    @Test func aDifferentUpsertFlagStopsTheMerge() {
        let (store, _) = makeStore(uid: "unit-test-outbox-4")
        defer { store.signOutAll() }
        store.outbox = [makeOp("POST", "/rest/v1/goals", ["id": "1"], upsert: true), makeOp("POST", "/rest/v1/goals", ["id": "2"], upsert: false)]
        #expect(store.nextBatch().count == 1)
    }

    @Test func repeatedPatchesOfOneRowBecomeOnePatchWithTheLatestValues() {
        let (store, _) = makeStore(uid: "unit-test-outbox-5")
        defer { store.signOutAll() }
        store.outbox = [makeOp("PATCH", "/rest/v1/accounts?id=eq.a1", ["balance_cents": 100, "name": "Old"]),
                        makeOp("PATCH", "/rest/v1/accounts?id=eq.a1", ["balance_cents": 250])]
        let batch = store.nextBatch()
        #expect(batch.count == 2)
        let merged = rows(batch.op)
        #expect(merged.count == 1)
        #expect(merged[0]["balance_cents"] as? Int == 250)
        #expect(merged[0]["name"] as? String == "Old")
    }

    @Test func patchesToDifferentRowsAreNotMerged() {
        let (store, _) = makeStore(uid: "unit-test-outbox-6")
        defer { store.signOutAll() }
        store.outbox = [makeOp("PATCH", "/rest/v1/accounts?id=eq.a1", ["name": "A"]), makeOp("PATCH", "/rest/v1/accounts?id=eq.a2", ["name": "B"])]
        #expect(store.nextBatch().count == 1)
    }

    @Test func deletesAndBodylessWritesAreNeverMerged() {
        let (store, _) = makeStore(uid: "unit-test-outbox-7")
        defer { store.signOutAll() }
        store.outbox = [makeOp("DELETE", "/rest/v1/goals?id=eq.1"), makeOp("DELETE", "/rest/v1/goals?id=eq.1")]
        #expect(store.nextBatch().count == 1)
        store.outbox = [makeOp("POST", "/rest/v1/goals"), makeOp("POST", "/rest/v1/goals")]
        #expect(store.nextBatch().count == 1)
    }

    @Test func mergedBudgetRowsKeepOnlyTheLatestPerCategory() {
        let (store, _) = makeStore(uid: "unit-test-outbox-8")
        defer { store.signOutAll() }
        let path = "/rest/v1/budgets?on_conflict=user_id,month,category"
        store.outbox = [makeOp("POST", path, ["month": "2026-12", "category": "Salud", "planned_cents": 100], upsert: true),
                        makeOp("POST", path, ["month": "2026-12", "category": "Salud", "planned_cents": 900], upsert: true)]
        let batch = store.nextBatch()
        #expect(batch.count == 2)
        #expect(rows(batch.op).count == 1)
        #expect(rows(batch.op).first?["planned_cents"] as? Int == 900)
    }

    @Test func acceptedBatchLeavesTheOutboxEmpty() async {
        let (store, remote) = makeStore(uid: "unit-test-outbox-9")
        defer { store.signOutAll() }
        store.outbox = (1...3).map { makeOp("POST", "/rest/v1/goals", ["id": "g\($0)"], upsert: true) }
        remote.sendOutcome = .done
        await store.flushOutbox()
        #expect(store.pendingCount == 0)
        #expect(store.rejected.isEmpty)
        #expect(!store.storageFailed)
    }

    @Test func refusedBatchMovesEveryMergedWriteToRejectedWithTheReason() async {
        let (store, remote) = makeStore(uid: "unit-test-outbox-10")
        defer { store.signOutAll() }
        let ops = (1...3).map { makeOp("POST", "/rest/v1/goals", ["id": "g\($0)"], upsert: true) }
        let debt = makeOp("POST", "/rest/v1/debts", ["id": "d"], upsert: true)
        store.outbox = ops + [debt]
        remote.sendOutcome = .rejected("400: bad row")
        await store.flushOutbox()
        // Every batch is refused here, so all four writes end up kept, none lost.
        #expect(store.pendingCount == 0)
        #expect(Set(store.rejected.map(\.op.id)) == Set((ops + [debt]).map(\.id)))
        #expect(store.rejected.count == 4)
        #expect(store.rejected.allSatisfy { $0.reason == "400: bad row" })
    }

    @Test func offlineFlushKeepsEverythingForTheNextTry() async {
        let (store, remote) = makeStore(uid: "unit-test-outbox-11")
        defer { store.signOutAll() }
        store.outbox = (1...3).map { makeOp("POST", "/rest/v1/goals", ["id": "g\($0)"], upsert: true) }
        remote.sendOutcome = .retry
        await store.flushOutbox()
        #expect(store.pendingCount == 3)
        #expect(store.rejected.isEmpty)
        #expect(Persistence.loadOutbox(uid: "unit-test-outbox-11").count == 3)
    }
}

@Suite(.serialized) struct PersistenceFileTests {
    private func clean(_ uid: String) {
        Persistence.clear(uid: uid)
        guard let dir = Persistence.fileURL("x")?.deletingLastPathComponent(), let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return }
        for name in names where name.contains(uid) { try? FileManager.default.removeItem(at: dir.appendingPathComponent(name)) }
    }
    private func asideFiles(_ uid: String, prefix: String) -> [URL] {
        guard let dir = Persistence.fileURL("x")?.deletingLastPathComponent(), let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return [] }
        return names.filter { $0.hasPrefix("\(prefix)-\(uid).unreadable-") }.map { dir.appendingPathComponent($0) }
    }
    private func snapshot(_ name: String) -> Snapshot {
        Snapshot(transactions: [], accounts: [Account(id: "a", name: name, institution: "I", accountType: "checking", currency: "USD", balanceCents: 1, lastFour: nil, origin: "manual")], debts: [], goals: [], budgets: [], transfers: [], recurring: [], rules: [])
    }

    @Test func unreadableOutboxIsMovedAsideNotOverwritten() throws {
        let uid = "unit-test-persist-1"; defer { clean(uid) }
        let url = try #require(Persistence.fileURL("outbox-\(uid)"))
        try Data("not json".utf8).write(to: url)
        #expect(Persistence.loadOutbox(uid: uid).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        let aside = asideFiles(uid, prefix: "outbox")
        #expect(aside.count == 1)
        #expect(try aside.first.map { try Data(contentsOf: $0) } == Data("not json".utf8))
    }

    @Test func unreadableSnapshotIsMovedAside() throws {
        let uid = "unit-test-persist-2"; defer { clean(uid) }
        let url = try #require(Persistence.fileURL("snapshot-\(uid)"))
        try Data("{broken".utf8).write(to: url)
        #expect(Persistence.load(uid: uid) == nil)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(asideFiles(uid, prefix: "snapshot").count == 1)
    }

    @Test func missingFileIsNilAndMovesNothing() {
        let uid = "unit-test-persist-3"; defer { clean(uid) }
        #expect(Persistence.load(uid: uid) == nil)
        #expect(Persistence.loadOutbox(uid: uid).isEmpty)
        #expect(asideFiles(uid, prefix: "snapshot").isEmpty && asideFiles(uid, prefix: "outbox").isEmpty)
    }

    @Test func olderWriteNeverReplacesNewerOne() throws {
        let uid = "unit-test-persist-4"; defer { clean(uid) }
        #expect(try Persistence.write(snapshot("first"), uid: uid, sequence: 5_000_010))
        #expect(try !Persistence.write(snapshot("stale"), uid: uid, sequence: 5_000_009))
        #expect(Persistence.load(uid: uid)?.accounts.first?.name == "first")
        #expect(try Persistence.write(snapshot("newer"), uid: uid, sequence: 5_000_011))
        #expect(Persistence.load(uid: uid)?.accounts.first?.name == "newer")
    }

    @Test func savingAnEmptyOutboxRemovesTheFileAndClearRemovesEverything() throws {
        let uid = "unit-test-persist-5"; defer { clean(uid) }
        #expect(Persistence.saveOutbox([makeOp("POST", "/rest/v1/goals", ["id": "1"])], uid: uid))
        #expect(Persistence.loadOutbox(uid: uid).count == 1)
        #expect(Persistence.saveOutbox([], uid: uid))
        #expect(Persistence.loadOutbox(uid: uid).isEmpty)
        try Persistence.saveNow(snapshot("x"), uid: uid)
        Persistence.saveOutbox([makeOp("POST", "/rest/v1/goals", ["id": "1"])], uid: uid)
        Persistence.clear(uid: uid)
        #expect(Persistence.load(uid: uid) == nil)
        #expect(Persistence.loadOutbox(uid: uid).isEmpty)
    }
}

@Suite(.serialized) @MainActor
struct RestoreStateTests {
    private func backup() -> Backup {
        var b = Backup(createdAt: "2026-12-20T10:00:00Z", baseCurrency: "USD", country: "US", rates: [:], month: "2026-12", lastMonth: "2026-11")
        b.accounts = [Account(id: "a1", name: "Checking", institution: "Bank", accountType: "checking", currency: "USD", balanceCents: 1_000, lastFour: nil, origin: "manual")]
        b.goals = [Goal(id: "g1", name: "Trip", targetCents: 5_000, currentCents: 100, currency: "USD", deadline: nil, photoUrl: nil)]
        return b
    }

    @Test func localRestoreMergesAndIsRepeatable() async {
        let store = Store()
        store.client.userId = nil
        store.isLocal = true; store.isDemo = false
        defer { Persistence.clear(uid: "local") }
        let first = await store.apply(backup(), uid: "local")
        let second = await store.apply(backup(), uid: "local")
        #expect(first == backup().count && second == first)
        #expect(store.accounts.count == 1 && store.goals.count == 1)
        #expect(store.pendingCount == 0)
    }

    @Test func signedInRestoreQueuesUpsertsAndDoesNotTouchLocalLists() async {
        let uid = "unit-test-restore-1"
        let store = Store()
        store.client.userId = uid; store.client.accessToken = "unit-test-token"; store.signedIn = true
        let remote = FakeRemote()
        remote.sendOutcome = .retry // load() flushes first; keep the queue so it can be inspected
        store.remote = remote
        defer { store.signOutAll() }
        _ = await store.apply(backup(), uid: uid)
        #expect(store.pendingCount == backup().uploadBatches(uid: uid).count)
        #expect(store.outbox.allSatisfy { $0.method == "POST" && $0.upsert })
    }

    @Test func demoModeRefusesRestoreAndGarbageIsRejected() async throws {
        let store = Store()
        store.isDemo = true
        let data = try JSONEncoder().encode(backup())
        #expect(await store.restore(from: data) == nil)
        store.isDemo = false; store.client.userId = nil; store.isLocal = true
        defer { Persistence.clear(uid: "local") }
        #expect(await store.restore(from: Data("nope".utf8)) == nil)
    }

    private func removeSafetyCopies() {
        guard let dir = Persistence.fileURL("x")?.deletingLastPathComponent(), let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return }
        for name in names where name.hasPrefix(Store.preRestorePrefix) { try? FileManager.default.removeItem(at: dir.appendingPathComponent(name)) }
    }
    private func safetyCopyCount() -> Int {
        guard let dir = Persistence.fileURL("x")?.deletingLastPathComponent(), let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return 0 }
        return names.filter { $0.hasPrefix(Store.preRestorePrefix) }.count
    }

    @Test func previewCountsOnlyTablesWithRowsAndRejectsGarbage() throws {
        let preview = try #require(RestorePreview.read(try JSONEncoder().encode(backup())))
        #expect(preview.lines.map(\.title) == ["Cuentas", "Metas"])
        #expect(preview.total == 2)
        #expect(preview.baseCurrency == "USD")
        #expect(RestorePreview.read(Data("nope".utf8)) == nil)
    }

    @Test func restoreKeepsASafetyCopyOfTheCurrentDataFirst() async throws {
        removeSafetyCopies(); defer { removeSafetyCopies(); Persistence.clear(uid: "local") }
        let store = Store()
        store.client.userId = nil; store.isLocal = true; store.isDemo = false
        store.accounts = [Account(id: "mine", name: "Mine", institution: "I", accountType: "checking", currency: "USD", balanceCents: 5, lastFour: nil, origin: "manual")]
        let count = await store.restore(from: try JSONEncoder().encode(backup()))
        #expect(count == backup().count)
        #expect(safetyCopyCount() == 1)
        #expect(Set(store.accounts.map(\.id)) == ["mine", "a1"])
    }

    @Test func onlyTheNewestSafetyCopiesAreKept() {
        removeSafetyCopies(); defer { removeSafetyCopies() }
        let store = Store()
        for step in 0..<5 { #expect(store.savePreRestoreBackup(now: Date(timeIntervalSince1970: 1_800_000_000 + Double(step) * 10))) }
        #expect(safetyCopyCount() == 3)
    }

    @Test func unsyncedCountIncludesRefusedWritesAndFlushUploadsWhatItCan() async {
        let uid = "unit-test-signout-1"
        let remote = FakeRemote()
        let store = Store()
        store.client.userId = uid; store.client.accessToken = "unit-test-token"; store.signedIn = true; store.remote = remote
        defer { store.signOutAll() }
        store.outbox = (1...2).map { makeOp("POST", "/rest/v1/goals", ["id": "g\($0)"], upsert: true) }
        remote.sendOutcome = .retry
        #expect(await store.unsyncedAfterFlush() == 2)
        remote.sendOutcome = .rejected("400: no")
        #expect(await store.unsyncedAfterFlush() == 2)
        #expect(store.rejected.count == 2 && store.pendingCount == 0)
        remote.sendOutcome = .done
        await store.retryRejected()
        #expect(await store.unsyncedAfterFlush() == 0)
    }

    @Test func uploadKeepsLocalFileOnlyUntilTheQueueIsOnDisk() async throws {
        let uid = "unit-test-upload-1"
        let store = Store()
        store.client.userId = uid; store.client.accessToken = "unit-test-token"; store.signedIn = true; store.remote = FakeRemote()
        defer { store.signOutAll(); Persistence.clear(uid: "local") }
        try Persistence.saveNow(Snapshot(transactions: [], accounts: backup().accounts, debts: [], goals: [], budgets: [], transfers: [], recurring: [], rules: []), uid: "local")
        #expect(store.hasPendingLocalData)
        let count = await store.uploadLocalData()
        #expect(count > 0)
        #expect(!store.storageFailed)
        #expect(Persistence.loadOutbox(uid: uid).count == store.pendingCount)
        #expect(!store.hasPendingLocalData)
    }

    @Test func backgroundTimeRunsTheWorkAndReturns() async {
        var ran = false
        await withBackgroundTime("unit-test") { ran = true }
        #expect(ran)
    }
}
