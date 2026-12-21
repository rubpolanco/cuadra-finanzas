import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// Receipt photos in one folder the user can keep or move: Cuadra-recibos-<date>.cuadrareceipts holds
/// manifest.json plus one <id>.jpg per receipt. System frameworks only, nothing leaves the device unless the user shares it.
enum ReceiptPackage {
    static let ext = "cuadrareceipts"
    static let typeIdentifier = "com.techconnectdr.cuadra.receipts"
    static let formatName = "cuadra-receipts"
    static let maxBytes = 500_000_000
    static let maxCount = 20_000
    static let maxManifestBytes = 64_000_000
    /// A kept photo is about 1600 px and a few hundred KB; one file far past that is not ours and would be read whole into memory.
    static let maxPhotoBytes = 20_000_000
    static let type = UTType(exportedAs: typeIdentifier, conformingTo: .package)

    /// One receipt in the manifest. `sha256` is the original photo hash kept in the index; `fileSha256` is the hash of the JPEG in the package.
    struct Entry: Codable, Equatable {
        let id: String, txId: String, addedAt: String, bytes: Int, ocrText: String, sha256: String, fileSha256: String
    }
    struct Manifest: Codable { var format = ReceiptPackage.formatName; var version = 1; var entries: [Entry] }

    enum Problem: Error, Equatable { case notAPackage, tooLarge, tooMany, badName(String), notJPEG(String), hashMismatch(String), missingFile(String), unsafeFile, write }

    struct Outcome: Equatable { var imported = 0, duplicates = 0, unlinked = 0, skipped = 0 }

    static func validID(_ id: String) -> Bool {
        !id.isEmpty && id.utf8.count <= 64 && id.utf8.allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 90) || ($0 >= 97 && $0 <= 122) || $0 == 45 }
    }
    static func isJPEG(_ data: Data) -> Bool { data.count > 3 && data[data.startIndex] == 0xFF && data[data.startIndex + 1] == 0xD8 && data[data.startIndex + 2] == 0xFF }

    /// Writes a package into `directory` and returns its URL. Receipts whose photo is not on this phone are left out.
    static func export(_ refs: [ReceiptRef], uid: String, base: URL, to directory: URL, now: Date = Date()) throws -> URL {
        let fm = FileManager.default
        let present = refs.filter { fm.fileExists(atPath: ReceiptStore.imageURL($0, uid: uid, base: base).path) }
        guard present.count <= maxCount else { throw Problem.tooMany }
        guard present.reduce(0, { $0 + ($1.bytes) }) <= maxBytes else { throw Problem.tooLarge }
        let url = directory.appendingPathComponent("Cuadra-recibos-\(Fmt.day.string(from: now)).\(ext)", isDirectory: true)
        try? fm.removeItem(at: url)
        do {
            try fm.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete])
            var entries: [Entry] = []
            for ref in present {
                let data = try Data(contentsOf: ReceiptStore.imageURL(ref, uid: uid, base: base))
                try data.write(to: url.appendingPathComponent("\(ref.id).jpg"), options: [.atomic, .completeFileProtection])
                entries.append(Entry(id: ref.id, txId: ref.txId, addedAt: ref.addedAt, bytes: ref.bytes, ocrText: ref.ocrText, sha256: ref.sha256, fileSha256: ReceiptStore.sha256(data)))
            }
            try JSONEncoder().encode(Manifest(entries: entries)).write(to: url.appendingPathComponent("manifest.json"), options: [.atomic, .completeFileProtection])
        } catch { try? fm.removeItem(at: url); throw Problem.write }
        return url
    }

    /// Reads and checks the manifest and the folder contents without loading any photo.
    static func readManifest(at url: URL) throws -> Manifest {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { throw Problem.notAPackage }
        let names = (try? fm.contentsOfDirectory(atPath: url.path)) ?? []
        guard names.count <= maxCount + 1 else { throw Problem.tooMany }
        var total = 0
        for name in names {
            let attrs = try? fm.attributesOfItem(atPath: url.appendingPathComponent(name).path)
            // Only the manifest and plain .jpg files; links and anything else mean the folder is not ours.
            guard name == "manifest.json" || name.hasSuffix(".jpg"), attrs?[.type] as? FileAttributeType == .typeRegular else { throw Problem.unsafeFile }
            let size = (attrs?[.size] as? Int) ?? 0
            guard name == "manifest.json" || size <= maxPhotoBytes else { throw Problem.tooLarge }
            total += size
        }
        guard total <= maxBytes + maxManifestBytes else { throw Problem.tooLarge }
        let manifestURL = url.appendingPathComponent("manifest.json")
        guard let size = (try? fm.attributesOfItem(atPath: manifestURL.path))?[.size] as? Int, size <= maxManifestBytes,
              let data = try? Data(contentsOf: manifestURL), let manifest = try? JSONDecoder().decode(Manifest.self, from: data), manifest.format == formatName, manifest.version == 1 else { throw Problem.notAPackage }
        guard manifest.entries.count <= maxCount else { throw Problem.tooMany }
        var seen = Set<String>(), photoBytes = 0
        let nameSet = Set(names)
        for entry in manifest.entries {
            guard validID(entry.id), seen.insert(entry.id).inserted else { throw Problem.badName(String(entry.id.prefix(40))) }
            guard nameSet.contains("\(entry.id).jpg") else { throw Problem.missingFile(entry.id) }
            photoBytes += (try? fm.attributesOfItem(atPath: url.appendingPathComponent("\(entry.id).jpg").path))?[.size] as? Int ?? 0
        }
        guard photoBytes <= maxBytes else { throw Problem.tooLarge }
        return manifest
    }

    /// Adds the receipts of a package to this phone. Photos already kept (same id or same original hash) are skipped, nothing is overwritten.
    /// A receipt for a transaction this phone does not have is still kept, and the next launch sweep removes it; it is counted as unlinked.
    static func importPackage(at url: URL, uid: String, base: URL, txIds: Set<String>) throws -> Outcome {
        let manifest = try readManifest(at: url)
        // Check every photo first so a bad package adds nothing.
        for entry in manifest.entries {
            guard let data = try? Data(contentsOf: url.appendingPathComponent("\(entry.id).jpg")), isJPEG(data) else { throw Problem.notJPEG(entry.id) }
            guard ReceiptStore.sha256(data) == entry.fileSha256 else { throw Problem.hashMismatch(entry.id) }
        }
        var outcome = Outcome()
        for entry in manifest.entries {
            guard let data = try? Data(contentsOf: url.appendingPathComponent("\(entry.id).jpg")) else { outcome.skipped += 1; continue }
            let ref = ReceiptRef(id: entry.id, txId: entry.txId, addedAt: entry.addedAt, bytes: entry.bytes, ocrText: String(entry.ocrText.prefix(ReceiptStore.ocrCap)), sha256: entry.sha256)
            if ReceiptStore.adopt(ref, jpeg: data, uid: uid, base: base) {
                outcome.imported += 1
                if !txIds.contains(entry.txId) { outcome.unlinked += 1 }
            } else if ReceiptStore.loadIndex(uid: uid, base: base).contains(where: { $0.id == entry.id || $0.sha256 == entry.sha256 }) { outcome.duplicates += 1 }
            else { outcome.skipped += 1 }
        }
        return outcome
    }
}

/// Shared through a ShareLink. The package is made only when the user picks a target, and not while the app is locked.
struct ReceiptPackageFile: Transferable {
    let refs: [ReceiptRef]
    let uid: String
    let base: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: ReceiptPackage.type) { item in
            let url = try await MainActor.run { () throws -> URL in
                try ReportExport.guardUnlocked()
                return try ReceiptPackage.export(item.refs, uid: item.uid, base: item.base, to: FileManager.default.temporaryDirectory)
            }
            return SentTransferredFile(url)
        }
    }
}
