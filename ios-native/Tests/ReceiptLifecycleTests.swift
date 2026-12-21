import Testing
import Foundation
@testable import Cuadra

@Suite(.serialized) @MainActor
struct ReceiptLifecycleTests {
    private func makeStore(_ uid: String, base: URL, txs: [Tx]) -> Store {
        let store = Store()
        store.client.userId = uid; store.client.accessToken = "unit-test-token"; store.signedIn = true
        store.remote = FakeRemote()
        store.receiptsBase = base
        store.transactions = txs
        return store
    }
    private func photo(_ seed: CGFloat = 0.2) -> Data { ReceiptFixture.photo(width: 600, height: 400, seed: seed) }
    private func exists(_ base: URL, _ uid: String) -> Bool { FileManager.default.fileExists(atPath: ReceiptStore.folder(uid: uid, base: base).path) || FileManager.default.fileExists(atPath: ReceiptStore.indexURL(uid: uid, base: base).path) }

    @Test func deletingATransactionRemovesItsReceiptFilesOnly() async {
        let base = ReceiptFixture.tempBase()
        let keep = ReceiptFixture.tx("keep"), gone = ReceiptFixture.tx("gone")
        let store = makeStore("unit-test-rc-delete", base: base, txs: [keep, gone])
        defer { store.signOutAll() }
        store.attachReceipt(photo(0.2), ocrLines: [], txId: "gone")
        store.attachReceipt(photo(0.6), ocrLines: [], txId: "keep")
        let goneRef = store.receipts(for: gone)[0]
        await store.deleteTransaction(gone)
        #expect(store.receipts.map(\.txId) == ["keep"])
        #expect(!FileManager.default.fileExists(atPath: ReceiptStore.imageURL(goneRef, uid: "unit-test-rc-delete", base: base).path))
        #expect(!FileManager.default.fileExists(atPath: ReceiptStore.thumbURL(goneRef, uid: "unit-test-rc-delete", base: base).path))
        #expect(ReceiptStore.loadIndex(uid: "unit-test-rc-delete", base: base).count == 1)
    }

    @Test func bulkDeleteRemovesReceiptsToo() async {
        let base = ReceiptFixture.tempBase()
        let store = makeStore("unit-test-rc-bulk", base: base, txs: [ReceiptFixture.tx("a"), ReceiptFixture.tx("b")])
        defer { store.signOutAll() }
        store.attachReceipt(photo(0.2), ocrLines: [], txId: "a")
        await store.bulkDelete(ids: ["a"])
        #expect(store.receipts.isEmpty)
    }

    @Test func orphanSweepDeletesReceiptsWithoutATransactionAndStrayFiles() throws {
        let base = ReceiptFixture.tempBase()
        guard case .saved(let live) = ReceiptStore.save(photo(0.2), txId: "live", ocrLines: [], uid: "u", base: base),
              case .saved(let dead) = ReceiptStore.save(photo(0.6), txId: "dead", ocrLines: [], uid: "u", base: base) else { Issue.record("not saved"); return }
        let stray = ReceiptStore.folder(uid: "u", base: base).appendingPathComponent("stray.jpg")
        try Data("x".utf8).write(to: stray)
        let kept = ReceiptStore.sweepOrphans(txs: [ReceiptFixture.tx("live")], uid: "u", base: base)
        #expect(kept == [live])
        #expect(FileManager.default.fileExists(atPath: ReceiptStore.imageURL(live, uid: "u", base: base).path))
        #expect(!FileManager.default.fileExists(atPath: ReceiptStore.imageURL(dead, uid: "u", base: base).path))
        #expect(!FileManager.default.fileExists(atPath: stray.path))
    }

    @Test func launchSweepSkipsWhenNoTransactionsAreLoaded() {
        let base = ReceiptFixture.tempBase()
        let store = makeStore("unit-test-rc-sweep", base: base, txs: [])
        defer { store.signOutAll() }
        _ = ReceiptStore.save(photo(), txId: "x", ocrLines: [], uid: "unit-test-rc-sweep", base: base)
        store.sweepReceiptOrphans()
        #expect(ReceiptStore.loadIndex(uid: "unit-test-rc-sweep", base: base).count == 1)
    }

    @Test func signOutRemovesTheReceiptsFolderAndIndex() {
        let base = ReceiptFixture.tempBase()
        let store = makeStore("unit-test-rc-signout", base: base, txs: [ReceiptFixture.tx("a")])
        store.attachReceipt(photo(), ocrLines: ["x"], txId: "a")
        #expect(exists(base, "unit-test-rc-signout"))
        store.signOutAll()
        #expect(!exists(base, "unit-test-rc-signout"))
        #expect(store.receipts.isEmpty)
    }

    @Test func eraseLocalDataRemovesLocalReceipts() {
        let base = ReceiptFixture.tempBase()
        let store = Store(); store.client.userId = nil; store.isLocal = true; store.receiptsBase = base
        store.transactions = [ReceiptFixture.tx("a")]
        store.attachReceipt(photo(), ocrLines: [], txId: "a")
        #expect(exists(base, "local"))
        store.eraseLocal()
        #expect(!exists(base, "local"))
        #expect(store.receipts.isEmpty)
    }

    @Test func persistenceClearRemovesReceiptsForThatUserOnly() {
        let base = ReceiptFixture.tempBase()
        _ = ReceiptStore.save(photo(0.2), txId: "a", ocrLines: [], uid: "one", base: base)
        _ = ReceiptStore.save(photo(0.6), txId: "b", ocrLines: [], uid: "two", base: base)
        Persistence.clear(uid: "one", receiptsBase: base)
        #expect(!exists(base, "one"))
        #expect(exists(base, "two"))
    }

    @Test func localReceiptsMoveToTheAccountThatAdoptsTheData() {
        let base = ReceiptFixture.tempBase()
        guard case .saved(let ref) = ReceiptStore.save(photo(), txId: "a", ocrLines: ["leche"], uid: "local", base: base) else { Issue.record("not saved"); return }
        ReceiptStore.move(from: "local", to: "acct", base: base)
        #expect(ReceiptStore.loadIndex(uid: "acct", base: base) == [ref])
        #expect(FileManager.default.fileExists(atPath: ReceiptStore.imageURL(ref, uid: "acct", base: base).path))
        Persistence.clear(uid: "local", receiptsBase: base)
        #expect(FileManager.default.fileExists(atPath: ReceiptStore.imageURL(ref, uid: "acct", base: base).path))
    }

    @Test func olderThanDeletesOnlyWhatTheUserAsksFor() {
        let base = ReceiptFixture.tempBase()
        let store = makeStore("unit-test-rc-age", base: base, txs: [ReceiptFixture.tx("old"), ReceiptFixture.tx("new")])
        defer { store.signOutAll() }
        let longAgo = Calendar.current.date(byAdding: .year, value: -5, to: Date()) ?? Date()
        _ = ReceiptStore.save(photo(0.2), txId: "old", ocrLines: [], uid: "unit-test-rc-age", base: base, now: longAgo)
        store.reloadReceipts()
        store.attachReceipt(photo(0.6), ocrLines: [], txId: "new")
        #expect(store.receipts.count == 2)
        #expect(store.deleteReceipts(olderThanYears: 3) == 1)
        #expect(store.receipts.map(\.txId) == ["new"])
        #expect(store.deleteReceipts(olderThanYears: 3) == 0)
    }

    @Test func backupCarriesRefsNotPhotoBytes() throws {
        let base = ReceiptFixture.tempBase()
        let store = makeStore("unit-test-rc-backup", base: base, txs: [ReceiptFixture.tx("a")])
        defer { store.signOutAll() }
        store.attachReceipt(photo(), ocrLines: ["Total 10.00"], txId: "a")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("bk-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = try #require(store.backupFile(to: dir))
        let data = try Data(contentsOf: url)
        let back = try #require(Backup.decode(data))
        #expect(back.receipts == store.receipts)
        let photoSize = try #require(store.receipts.first?.bytes)
        #expect(data.count < photoSize)
        #expect(!String(decoding: data, as: UTF8.self).contains("/9j/"))
    }

    @Test func oldBackupFilesWithoutReceiptsStillDecode() throws {
        var backup = Backup(createdAt: "2026-12-20T10:00:00Z", baseCurrency: "USD", country: "US", rates: [:], month: "2026-12", lastMonth: "2026-11")
        backup.receipts = nil
        var tree = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(backup)) as? [String: Any])
        tree.removeValue(forKey: "receipts")
        let data = try JSONSerialization.data(withJSONObject: tree)
        let back = try #require(Backup.decode(data))
        #expect(back.receipts == nil)
        #expect(RestorePreview(back).lines.allSatisfy { $0.title != "Recibos" })
    }

    @Test func restoreMergesReceiptRefsById() throws {
        let base = ReceiptFixture.tempBase()
        let store = makeStore("unit-test-rc-restore", base: base, txs: [ReceiptFixture.tx("a")])
        defer { store.signOutAll() }
        store.attachReceipt(photo(), ocrLines: ["uno"], txId: "a")
        let mine = try #require(store.receipts.first)
        let other = ReceiptRef(id: "from-backup", txId: "a", addedAt: "2026-01-01T00:00:00Z", bytes: 10, ocrText: "dos", sha256: "zz")
        let edited = ReceiptRef(id: mine.id, txId: "a", addedAt: mine.addedAt, bytes: mine.bytes, ocrText: "uno dos", sha256: mine.sha256)
        store.mergeReceipts([other, edited])
        #expect(store.receipts.count == 2)
        #expect(store.receipts.first { $0.id == mine.id }?.ocrText == "uno dos")
        store.mergeReceipts([other])
        #expect(store.receipts.count == 2)
        #expect(ReceiptStore.loadIndex(uid: "unit-test-rc-restore", base: base).count == 2)
    }
}
