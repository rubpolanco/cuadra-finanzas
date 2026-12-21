import Testing
import Foundation
import UIKit
import ImageIO
@testable import Cuadra

/// Shared helpers for the receipt suites: a temporary base folder and a synthetic photo.
enum ReceiptFixture {
    static func tempBase() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("receipts-test-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    /// A JPEG with a gradient so two different seeds give different bytes.
    static func photo(width: Int = 3000, height: Int = 2000, seed: CGFloat = 0.2) -> Data {
        let size = CGSize(width: width, height: height)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(white: seed, alpha: 1).setFill(); context.fill(CGRect(origin: .zero, size: size))
            UIColor.white.setFill(); context.fill(CGRect(x: 100, y: 100, width: 600, height: 300))
        }
        return image.jpegData(compressionQuality: 0.9) ?? Data()
    }
    static func longEdge(_ data: Data) -> Int {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return 0 }
        return max(props[kCGImagePropertyPixelWidth] as? Int ?? 0, props[kCGImagePropertyPixelHeight] as? Int ?? 0)
    }
    static func tx(_ id: String, _ merchant: String = "Tienda") -> Tx {
        Tx(id: id, merchant: merchant, category: "Alimentación", accountName: "Efectivo", amountCents: -1000, currency: "USD", occurredOn: "2026-12-01", reviewed: true, tags: nil)
    }
}

@Suite @MainActor struct ReceiptStoreTests {
    @Test func saveWritesDownsampledPhotoThumbnailAndIndex() throws {
        let base = ReceiptFixture.tempBase()
        let photo = ReceiptFixture.photo()
        guard case .saved(let ref) = ReceiptStore.save(photo, txId: "t1", ocrLines: ["Cafetería La Esquina", "Total 10.00"], uid: "u", base: base) else { Issue.record("not saved"); return }
        let full = try Data(contentsOf: ReceiptStore.imageURL(ref, uid: "u", base: base))
        let thumb = try Data(contentsOf: ReceiptStore.thumbURL(ref, uid: "u", base: base))
        #expect(ReceiptFixture.longEdge(full) == ReceiptStore.fullEdge)
        #expect(ReceiptFixture.longEdge(thumb) == ReceiptStore.thumbEdge)
        #expect(full.count < photo.count)
        #expect(ref.bytes == full.count + thumb.count)
        #expect(ReceiptStore.loadIndex(uid: "u", base: base) == [ref])
        #expect(ReceiptStore.loadIndex(uid: "other", base: base).isEmpty)
    }

    @Test func smallPhotosAreNotEnlarged() throws {
        let base = ReceiptFixture.tempBase()
        guard case .saved(let ref) = ReceiptStore.save(ReceiptFixture.photo(width: 800, height: 500), txId: "t1", ocrLines: [], uid: "u", base: base) else { Issue.record("not saved"); return }
        let full = try Data(contentsOf: ReceiptStore.imageURL(ref, uid: "u", base: base))
        #expect(ReceiptFixture.longEdge(full) <= 800)
    }

    @Test func filesUseCompleteProtectionWhereExposed() throws {
        let base = ReceiptFixture.tempBase()
        guard case .saved(let ref) = ReceiptStore.save(ReceiptFixture.photo(width: 400, height: 300), txId: "t1", ocrLines: [], uid: "u", base: base) else { Issue.record("not saved"); return }
        // The simulator may not report a protection class; assert only when it does.
        for url in [ReceiptStore.imageURL(ref, uid: "u", base: base), ReceiptStore.thumbURL(ref, uid: "u", base: base), ReceiptStore.indexURL(uid: "u", base: base)] {
            if let level = try FileManager.default.attributesOfItem(atPath: url.path)[.protectionKey] as? FileProtectionType { #expect(level == .complete) }
        }
    }

    @Test func notAnImageFailsAndLeavesNothing() {
        let base = ReceiptFixture.tempBase()
        #expect(ReceiptStore.save(Data("not a photo".utf8), txId: "t1", ocrLines: [], uid: "u", base: base) == .failed)
        #expect(ReceiptStore.loadIndex(uid: "u", base: base).isEmpty)
    }

    @Test func searchTextIsFoldedAndCapped() {
        let text = ReceiptStore.searchText(["Cafetería   LA Esquina", String(repeating: "ñandú ", count: 1000)])
        #expect(text.hasPrefix("cafeteria la esquina"))
        #expect(text.utf8.count <= ReceiptStore.ocrCap)
    }

    @Test func demoModeStoresNothing() {
        let store = Store(); store.isDemo = true
        let base = ReceiptFixture.tempBase(); store.receiptsBase = base
        #expect(store.attachReceipt(ReceiptFixture.photo(width: 400, height: 300), ocrLines: [], txId: "t1") == .failed)
        #expect(!FileManager.default.fileExists(atPath: base.appendingPathComponent("Receipts").path))
        #expect(store.receipts.isEmpty)
    }
}

@Suite struct ReceiptIndexTests {
    private func ref(_ id: String, tx: String, ocr: String, sha: String = "s", bytes: Int = 100) -> ReceiptRef {
        ReceiptRef(id: id, txId: tx, addedAt: "2026-12-01T10:00:00Z", bytes: bytes, ocrText: ocr, sha256: sha)
    }

    @Test func searchFoldsCaseAndAccents() {
        let txs = [ReceiptFixture.tx("1", "Cafetería La Esquina"), ReceiptFixture.tx("2", "Farmacia")]
        #expect(ReceiptIndex.search("cafeteria", refs: [], txs: txs).map(\.id) == ["1"])
        #expect(ReceiptIndex.search("CAFETERÍA", refs: [], txs: txs).map(\.id) == ["1"])
        #expect(ReceiptIndex.search("farmacía", refs: [], txs: txs).map(\.id) == ["2"])
    }

    @Test func searchReadsReceiptTextAndRequiresEveryWord() {
        let txs = [ReceiptFixture.tx("1", "Tienda"), ReceiptFixture.tx("2", "Tienda")]
        let refs = [ref("a", tx: "1", ocr: "leche entera pan integral"), ref("b", tx: "2", ocr: "leche de soya")]
        #expect(ReceiptIndex.search("leche", refs: refs, txs: txs).count == 2)
        #expect(ReceiptIndex.search("leche pan", refs: refs, txs: txs).map(\.id) == ["1"])
        #expect(ReceiptIndex.search("tienda soya", refs: refs, txs: txs).map(\.id) == ["2"])
        #expect(ReceiptIndex.search("   ", refs: refs, txs: txs).isEmpty)
        #expect(ReceiptIndex.search("queso", refs: refs, txs: txs).isEmpty)
    }

    @Test func orphansAreReceiptsWithoutATransaction() {
        let refs = [ref("a", tx: "1", ocr: ""), ref("b", tx: "gone", ocr: "")]
        #expect(ReceiptIndex.orphans(refs: refs, txs: [ReceiptFixture.tx("1")]).map(\.id) == ["b"])
    }

    @Test func totalBytesAddsUp() {
        #expect(ReceiptIndex.totalBytes([ref("a", tx: "1", ocr: "", bytes: 150), ref("b", tx: "2", ocr: "", bytes: 250)]) == 400)
        #expect(ReceiptIndex.totalBytes([]) == 0)
    }

    @Test func duplicateIsFoundByHash() {
        let refs = [ref("a", tx: "1", ocr: "", sha: "abc"), ref("b", tx: "2", ocr: "", sha: "def")]
        #expect(ReceiptIndex.duplicate(of: "def", refs: refs)?.id == "b")
        #expect(ReceiptIndex.duplicate(of: "zzz", refs: refs) == nil)
    }

    @Test func samePhotoIsNotStoredTwice() {
        let base = ReceiptFixture.tempBase()
        let photo = ReceiptFixture.photo(width: 600, height: 400)
        guard case .saved(let first) = ReceiptStore.save(photo, txId: "t1", ocrLines: [], uid: "u", base: base) else { Issue.record("not saved"); return }
        #expect(ReceiptStore.save(photo, txId: "t2", ocrLines: [], uid: "u", base: base) == .duplicate(first))
        #expect(ReceiptStore.loadIndex(uid: "u", base: base).count == 1)
        guard case .saved = ReceiptStore.save(ReceiptFixture.photo(width: 600, height: 400, seed: 0.7), txId: "t2", ocrLines: [], uid: "u", base: base) else { Issue.record("different photo refused"); return }
    }

    @Test func storedBytesMatchTheFilesOnDisk() throws {
        let base = ReceiptFixture.tempBase()
        guard case .saved(let ref) = ReceiptStore.save(ReceiptFixture.photo(width: 900, height: 600), txId: "t1", ocrLines: [], uid: "u", base: base) else { Issue.record("not saved"); return }
        let dir = ReceiptStore.folder(uid: "u", base: base)
        let onDisk = try FileManager.default.contentsOfDirectory(atPath: dir.path).reduce(0) { $0 + ((try? Data(contentsOf: dir.appendingPathComponent($1)).count) ?? 0) }
        #expect(ReceiptIndex.totalBytes([ref]) == onDisk)
    }
}
