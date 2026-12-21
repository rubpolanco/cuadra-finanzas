import Testing
import Foundation
@testable import Cuadra

/// Hostile backup files, wipe paths and the receipt orphan sweep.
@Suite(.serialized) @MainActor
struct BugHuntBTests {
    private func makeStore(_ uid: String, base: URL, txs: [Tx]) -> Store {
        let store = Store()
        store.client.userId = uid; store.client.accessToken = "unit-test-token"; store.signedIn = true
        store.remote = FakeRemote()
        store.receiptsBase = base
        store.transactions = txs
        return store
    }

    // MARK: hostile backup files

    @Test func backupDropsRowsWhoseIdCouldChangeARequestPath() throws {
        var b = Backup(createdAt: "", baseCurrency: "", country: "", rates: [:], month: "2027-01", lastMonth: "2026-12")
        b.transactions = [ReceiptFixture.tx("good-1"), ReceiptFixture.tx("x&id=neq.0"), ReceiptFixture.tx("../up"), ReceiptFixture.tx(String(repeating: "a", count: 65)),
                          Tx(id: nil, merchant: "Sin id", category: "Otros gastos", accountName: "Efectivo", amountCents: -100, currency: "USD", occurredOn: "2027-01-01", reviewed: true, tags: nil)]
        b.rules = [TxRule(id: "r_1", merchantContains: "a", category: "Salud", accountName: nil, tags: nil), TxRule(id: "r,2)", merchantContains: "b", category: "Salud", accountName: nil, tags: nil)]
        let back = try #require(Backup.decode(try JSONEncoder().encode(b)))
        #expect(back.transactions.map(\.id) == ["good-1", nil])
        #expect(back.rules.map(\.id) == ["r_1"])
    }

    @Test func unionKeepsOrderAndReplacesTheFirstMatch() {
        let out = Backup.union(["a1", "b1", "a2"], ["b2", "c1", "c2"]) { String($0.prefix(1)) }
        #expect(out == ["a1", "b2", "a2", "c2"])
    }

    @Test func unionOfALargeFileDoesNotRescanTheListPerRow() {
        let old = (0..<40_000).map { "k\($0)" }, new = (20_000..<60_000).map { "k\($0)" }
        let clock = ContinuousClock()
        var out: [String] = []
        let took = clock.measure { out = Backup.union(old, new) { $0 } }
        #expect(out.count == 60_000)
        #expect(took < .seconds(5))
    }

    @Test func mergingAHugeCorrectionLogKeepsTheNewestEntriesOnly() {
        var other = CorrectionLog()
        other.entries = (0..<20_000).map { CorrectionLog.Entry(merchant: "m\($0)", from: "a", to: "b", at: "2027-01-01", txId: nil) }
        var log = CorrectionLog()
        log.merge(other)
        #expect(log.entries.count == CorrectionLog.maxEntries)
        #expect(log.entries.last?.merchant == "m19999")
    }

    @Test func restoredReceiptRowsAreCleanedBeforeTheyReachTheIndex() {
        let base = ReceiptFixture.tempBase()
        func ref(_ id: String, bytes: Int, text: String = "x") -> ReceiptRef { ReceiptRef(id: id, txId: "t", addedAt: "2027-01-01T00:00:00Z", bytes: bytes, ocrText: text, sha256: "s\(id)") }
        var rows = [ref("../../snapshot-u", bytes: 5), ref("ok-1", bytes: Int.max, text: String(repeating: "z", count: 5_000)), ref("ok-2", bytes: -7)]
        rows += (0..<30).map { ref("big-\($0)", bytes: Int.max) }
        let merged = ReceiptStore.merge(rows, uid: "u", base: base)
        #expect(!merged.contains { $0.id.contains("/") })
        #expect(merged.first { $0.id == "ok-1" }?.bytes == ReceiptPackage.maxBytes)
        #expect(merged.first { $0.id == "ok-1" }?.ocrText.count == ReceiptStore.ocrCap)
        #expect(merged.first { $0.id == "ok-2" }?.bytes == 0)
        #expect(ReceiptIndex.totalBytes(merged) == 31 * ReceiptPackage.maxBytes)
    }

    // MARK: orphan sweep

    @Test func launchSweepKeepsReceiptsOfRowsOutsideTheCappedDownload() {
        let base = ReceiptFixture.tempBase()
        let uid = "unit-test-bughuntb-window"
        let window = (0..<SupabaseClient.transactionLimit).map { ReceiptFixture.tx("t\($0)") }
        let store = makeStore(uid, base: base, txs: window)
        defer { store.signOutAll() }
        guard case .saved = ReceiptStore.save(ReceiptFixture.photo(width: 600, height: 400, seed: 0.3), txId: "older-than-the-window", ocrLines: [], uid: uid, base: base) else { Issue.record("not saved"); return }
        store.sweepReceiptOrphans()
        #expect(store.receipts.map(\.txId) == ["older-than-the-window"])
        // Below the cap the download is the whole history, so the receipt is a real orphan.
        store.transactions = Array(window.dropLast())
        store.sweepReceiptOrphans()
        #expect(store.receipts.isEmpty)
    }

    @Test func sweepLeavesPhotosAloneWhenTheIndexCannotBeRead() throws {
        let base = ReceiptFixture.tempBase()
        guard case .saved(let ref) = ReceiptStore.save(ReceiptFixture.photo(width: 600, height: 400), txId: "t", ocrLines: [], uid: "u", base: base) else { Issue.record("not saved"); return }
        try Data("not json".utf8).write(to: ReceiptStore.indexURL(uid: "u", base: base))
        ReceiptStore.sweepOrphans(txs: [ReceiptFixture.tx("t")], uid: "u", base: base)
        #expect(FileManager.default.fileExists(atPath: ReceiptStore.imageURL(ref, uid: "u", base: base).path))
    }

    // MARK: wipe paths

    @Test func signOutRemovesUnreadableCopiesMovedAside() throws {
        let uid = "unit-test-bughuntb-aside"
        let store = makeStore(uid, base: ReceiptFixture.tempBase(), txs: [])
        let url = try #require(Persistence.fileURL("snapshot-\(uid)"))
        let dir = url.deletingLastPathComponent()
        func asides() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.contains(uid) && $0.contains("unreadable") } }
        try Data("{broken".utf8).write(to: url)
        #expect(Persistence.load(uid: uid) == nil)
        #expect(asides().count == 1)
        store.signOutAll()
        #expect(asides().isEmpty)
    }

    @Test func signOutRemovesReceiptPackagesLeftInTheTempFolder() throws {
        let leftover = FileManager.default.temporaryDirectory.appendingPathComponent("Cuadra-recibos-bughuntb-\(UUID().uuidString).cuadrareceipts", isDirectory: true)
        try FileManager.default.createDirectory(at: leftover, withIntermediateDirectories: true)
        Store.removeBackupFiles()
        #expect(!FileManager.default.fileExists(atPath: leftover.path))
    }

    @Test func aPackagePhotoFarBeyondAReceiptIsRefusedBeforeItIsRead() throws {
        let dir = ReceiptFixture.tempBase().appendingPathComponent("x.cuadrareceipts", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try JSONEncoder().encode(ReceiptPackage.Manifest(entries: [])).write(to: dir.appendingPathComponent("manifest.json"))
        try Data(count: ReceiptPackage.maxPhotoBytes + 1).write(to: dir.appendingPathComponent("big.jpg"))
        #expect(throws: ReceiptPackage.Problem.tooLarge) { try ReceiptPackage.readManifest(at: dir) }
    }

    @Test func aBackupFilePastTheLimitIsRefusedByItsSizeAlone() throws {
        let dir = ReceiptFixture.tempBase()
        let small = dir.appendingPathComponent("small.json"), big = dir.appendingPathComponent("big.json")
        try Data("{}".utf8).write(to: small)
        try Data(count: Backup.maxBytes + 1).write(to: big)
        #expect(Backup.isWithinLimit(small))
        #expect(!Backup.isWithinLimit(big))
    }

    // MARK: sync

    @Test func oneRefusedRowDoesNotRefuseTheWritesMergedWithIt() async {
        let uid = "unit-test-bughuntb-merge"
        let remote = FakeRemote()
        remote.outcomeFor = { op in String(decoding: op.body ?? Data(), as: UTF8.self).contains("BAD") ? .rejected("400: check") : .done }
        let store = makeStore(uid, base: ReceiptFixture.tempBase(), txs: [])
        store.remote = remote
        defer { store.signOutAll() }
        for merchant in ["one", "BAD", "three"] { await store.queue("POST", "/rest/v1/transactions", ["id": merchant, "merchant": merchant], upsert: true) }
        let ids = store.outbox.map(\.id)
        await store.flushOutbox()
        #expect(store.outbox.isEmpty)
        #expect(store.rejected.map(\.op.id) == [ids[1]])
        #expect(remote.sent.count == 4)
    }

    // MARK: household

    @Test func anAmountThatConvertsToZeroOrATooLongDescriptionCannotBeShared() {
        let store = Store(); store.isDemo = false
        store.client.userId = "u1"; store.activeHouseholdId = "h1"
        defer { store.client.userId = nil }
        let fine = ReceiptFixture.tx("a")
        #expect(store.canShare(fine))
        var tiny = fine; tiny.amountCents = -1; tiny.currency = "ZZZ"
        Store.rates["ZZZ"] = 0.001
        defer { Store.rates["ZZZ"] = nil }
        #expect(!store.canShare(tiny))
        var long = fine; long.merchant = String(repeating: "m", count: 161)
        #expect(!store.canShare(long))
    }

    @Test func aBudgetLineWhoseEditorLeftStillDecodes() throws {
        let json = Data(#"[{"id":"a","household_id":"h1","category":"Hogar","month":"2027-01-01","planned_cents":500,"updated_by":null}]"#.utf8)
        let rows = try JSONDecoder().decode([HouseholdBudgets.Row].self, from: json)
        #expect(rows.count == 1 && rows[0].updatedBy == nil)
    }

    @Test func aQueuedBudgetLineIsReportedAsPendingSoARefreshDoesNotOverwriteIt() async {
        let store = Store(); store.isDemo = false
        store.client.userId = "unit-test-bughuntb-budget"; store.client.accessToken = "unit-test-token"; store.activeHouseholdId = "h1"
        defer { Persistence.clear(uid: "unit-test-bughuntb-budget"); store.client.userId = nil; store.client.accessToken = nil }
        #expect(!store.hasPendingHouseholdBudgetWrites)
        await store.saveHouseholdBudget(category: "Hogar", monthPrefix: "2027-01", plannedCents: 500)
        #expect(store.hasPendingHouseholdBudgetWrites)
    }
}
