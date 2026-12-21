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
