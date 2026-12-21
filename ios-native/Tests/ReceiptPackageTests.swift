import Testing
import Foundation
@testable import Cuadra

@Suite struct ReceiptPackageTests {
    private func photo(_ seed: CGFloat) -> Data { ReceiptFixture.photo(width: 500, height: 300, seed: seed) }
    /// A source phone with two receipts, exported to a package.
    private func exported() throws -> (package: URL, refs: [ReceiptRef]) {
        let base = ReceiptFixture.tempBase()
        guard case .saved(let a) = ReceiptStore.save(photo(0.2), txId: "t1", ocrLines: ["leche"], uid: "src", base: base),
              case .saved(let b) = ReceiptStore.save(photo(0.6), txId: "t2", ocrLines: ["pan"], uid: "src", base: base) else { throw ReceiptPackage.Problem.write }
        let package = try ReceiptPackage.export([a, b], uid: "src", base: base, to: ReceiptFixture.tempBase())
        return (package, [a, b])
    }
    private func rewriteManifest(_ package: URL, _ change: (inout ReceiptPackage.Manifest) -> Void) throws {
        let url = package.appendingPathComponent("manifest.json")
        var manifest = try JSONDecoder().decode(ReceiptPackage.Manifest.self, from: Data(contentsOf: url))
        change(&manifest)
        try JSONEncoder().encode(manifest).write(to: url)
    }
    private func entry(_ id: String, file: String = "x") -> ReceiptPackage.Entry { .init(id: id, txId: "t", addedAt: "2026-12-01T10:00:00Z", bytes: 1, ocrText: "", sha256: "s\(id)", fileSha256: file) }

    @Test func packageUsesTheDeclaredCuadraType() {
        #expect(ReceiptPackage.type.identifier == ReceiptPackage.typeIdentifier)
        #expect(ReceiptPackage.type.conforms(to: .package))
    }

    @Test func packageHasManifestAndOneJPEGPerReceipt() throws {
        let (package, refs) = try exported()
        #expect(package.pathExtension == ReceiptPackage.ext)
        let names = Set(try FileManager.default.contentsOfDirectory(atPath: package.path))
        #expect(names == Set(["manifest.json"] + refs.map { "\($0.id).jpg" }))
        let manifest = try ReceiptPackage.readManifest(at: package)
        #expect(manifest.entries.map(\.id) == refs.map(\.id))
        #expect(manifest.entries.map(\.sha256) == refs.map(\.sha256))
    }

    @Test func roundTripCarriesPhotosAndSearchText() throws {
        let (package, refs) = try exported()
        let target = ReceiptFixture.tempBase()
        let outcome = try ReceiptPackage.importPackage(at: package, uid: "dst", base: target, txIds: ["t1", "t2"])
        #expect(outcome == .init(imported: 2, duplicates: 0, unlinked: 0, skipped: 0))
        let index = ReceiptStore.loadIndex(uid: "dst", base: target)
        #expect(index.map(\.id) == refs.map(\.id))
        #expect(index.map(\.ocrText) == ["leche", "pan"])
        for ref in index {
            #expect(FileManager.default.fileExists(atPath: ReceiptStore.imageURL(ref, uid: "dst", base: target).path))
            #expect(FileManager.default.fileExists(atPath: ReceiptStore.thumbURL(ref, uid: "dst", base: target).path))
        }
    }

    @Test func importingTwiceSkipsDuplicatesAndOverwritesNothing() throws {
        let (package, _) = try exported()
        let target = ReceiptFixture.tempBase()
        _ = try ReceiptPackage.importPackage(at: package, uid: "dst", base: target, txIds: ["t1", "t2"])
        let before = ReceiptStore.loadIndex(uid: "dst", base: target)
        let again = try ReceiptPackage.importPackage(at: package, uid: "dst", base: target, txIds: ["t1", "t2"])
        #expect(again == .init(imported: 0, duplicates: 2, unlinked: 0, skipped: 0))
        #expect(ReceiptStore.loadIndex(uid: "dst", base: target) == before)
    }

    @Test func samePhotoUnderAnotherIdIsADuplicate() throws {
        let (package, refs) = try exported()
        let target = ReceiptFixture.tempBase()
        // The phone already holds the first photo under its own id; the original hash matches.
        _ = ReceiptStore.save(photo(0.2), txId: "t1", ocrLines: [], uid: "dst", base: target)
        let outcome = try ReceiptPackage.importPackage(at: package, uid: "dst", base: target, txIds: ["t1", "t2"])
        #expect(outcome.imported == 1 && outcome.duplicates == 1)
        #expect(!ReceiptStore.loadIndex(uid: "dst", base: target).contains { $0.id == refs[0].id })
    }

    @Test func receiptsForMissingTransactionsAreKeptAsUnlinkedUntilTheSweep() throws {
        let (package, _) = try exported()
        let target = ReceiptFixture.tempBase()
        let outcome = try ReceiptPackage.importPackage(at: package, uid: "dst", base: target, txIds: ["t1"])
        #expect(outcome.imported == 2 && outcome.unlinked == 1)
        #expect(ReceiptStore.loadIndex(uid: "dst", base: target).count == 2)
        let kept = ReceiptStore.sweepOrphans(txs: [ReceiptFixture.tx("t1")], uid: "dst", base: target)
        #expect(kept.map(\.txId) == ["t1"])
    }

    @Test func aChangedPhotoFailsTheHashCheckAndImportsNothing() throws {
        let (package, refs) = try exported()
        var bytes = try Data(contentsOf: package.appendingPathComponent("\(refs[1].id).jpg"))
        bytes[bytes.count / 2] ^= 0xFF
        try bytes.write(to: package.appendingPathComponent("\(refs[1].id).jpg"))
        let target = ReceiptFixture.tempBase()
        #expect(throws: ReceiptPackage.Problem.hashMismatch(refs[1].id)) { try ReceiptPackage.importPackage(at: package, uid: "dst", base: target, txIds: []) }
        #expect(ReceiptStore.loadIndex(uid: "dst", base: target).isEmpty)
    }

    @Test func idsThatCouldEscapeTheFolderAreRefused() throws {
        for bad in ["../evil", "a/b", "..", "a.b", "", "x\u{0}y", String(repeating: "a", count: 65)] {
            let (package, _) = try exported()
            try rewriteManifest(package) { $0.entries = [entry(bad)] }
            #expect(throws: ReceiptPackage.Problem.self) { try ReceiptPackage.readManifest(at: package) }
        }
        #expect(ReceiptPackage.validID("3F2A-9b"))
    }

    @Test func duplicateIdsInTheManifestAreRefused() throws {
        let (package, refs) = try exported()
        try rewriteManifest(package) { $0.entries = [$0.entries[0], $0.entries[0]] }
        #expect(throws: ReceiptPackage.Problem.badName(String(refs[0].id.prefix(40)))) { try ReceiptPackage.readManifest(at: package) }
    }

    @Test func onlyJPEGFilesAreAccepted() throws {
        let (package, _) = try exported()
        try Data("x".utf8).write(to: package.appendingPathComponent("script.sh"))
        #expect(throws: ReceiptPackage.Problem.unsafeFile) { try ReceiptPackage.readManifest(at: package) }

        let (second, refs) = try exported()
        let file = second.appendingPathComponent("\(refs[0].id).jpg")
        let fake = Data("not a jpeg".utf8)
        try fake.write(to: file)
        try rewriteManifest(second) { $0.entries[0] = .init(id: refs[0].id, txId: "t1", addedAt: "x", bytes: 1, ocrText: "", sha256: "s", fileSha256: ReceiptStore.sha256(fake)) }
        #expect(throws: ReceiptPackage.Problem.notJPEG(refs[0].id)) { try ReceiptPackage.importPackage(at: second, uid: "dst", base: ReceiptFixture.tempBase(), txIds: []) }
    }

    @Test func linksInsideThePackageAreRefused() throws {
        let (package, _) = try exported()
        try FileManager.default.createSymbolicLink(at: package.appendingPathComponent("link.jpg"), withDestinationURL: URL(fileURLWithPath: "/etc/hosts"))
        #expect(throws: ReceiptPackage.Problem.unsafeFile) { try ReceiptPackage.readManifest(at: package) }
    }

    @Test func tooManyReceiptsAreRefused() throws {
        let (package, _) = try exported()
        try rewriteManifest(package) { $0.entries = (0...ReceiptPackage.maxCount).map { entry("r\($0)") } }
        #expect(throws: ReceiptPackage.Problem.tooMany) { try ReceiptPackage.readManifest(at: package) }
    }

    @Test func oversizedPackagesAreRefusedBeforeAnythingIsRead() throws {
        let (package, _) = try exported()
        let handle = try { () throws -> FileHandle in
            let url = package.appendingPathComponent("huge.jpg")
            FileManager.default.createFile(atPath: url.path, contents: nil)
            return try FileHandle(forWritingTo: url)
        }()
        try handle.truncate(atOffset: 700_000_000)
        try handle.close()
        #expect(throws: ReceiptPackage.Problem.tooLarge) { try ReceiptPackage.readManifest(at: package) }
    }

    @Test func aPlainFileIsNotAPackage() throws {
        let file = ReceiptFixture.tempBase().appendingPathComponent("x.cuadrareceipts")
        try Data("x".utf8).write(to: file)
        #expect(throws: ReceiptPackage.Problem.notAPackage) { try ReceiptPackage.readManifest(at: file) }
        #expect(throws: ReceiptPackage.Problem.notAPackage) { try ReceiptPackage.readManifest(at: ReceiptFixture.tempBase()) }
    }

    @Test func exportLeavesOutReceiptsWhosePhotoIsMissing() throws {
        let base = ReceiptFixture.tempBase()
        guard case .saved(let a) = ReceiptStore.save(photo(0.2), txId: "t1", ocrLines: [], uid: "src", base: base) else { throw ReceiptPackage.Problem.write }
        let ghost = ReceiptRef(id: "ghost", txId: "t9", addedAt: "x", bytes: 1, ocrText: "", sha256: "g")
        let package = try ReceiptPackage.export([a, ghost], uid: "src", base: base, to: ReceiptFixture.tempBase())
        #expect(try ReceiptPackage.readManifest(at: package).entries.map(\.id) == [a.id])
    }

    @Test func exportedFilesAreProtectedWhereExposed() throws {
        let (package, refs) = try exported()
        let file = package.appendingPathComponent("\(refs[0].id).jpg")
        if let level = try FileManager.default.attributesOfItem(atPath: file.path)[.protectionKey] as? FileProtectionType { #expect(level == .complete) }
    }

    @Test func shareFilesAreCleanedOnTheNextLaunch() throws {
        let dir = ReceiptFixture.tempBase()
        let leftover = dir.appendingPathComponent("Cuadra-recibos-2026-12-20.cuadrareceipts", isDirectory: true)
        try FileManager.default.createDirectory(at: leftover, withIntermediateDirectories: true)
        ReportExport.cleanup(in: dir)
        #expect(!FileManager.default.fileExists(atPath: leftover.path))
    }
}
