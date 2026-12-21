import Foundation
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

/// A receipt photo kept on this phone. The photo is a file; this row is the index entry.
/// Never uploaded and never part of a transaction row.
struct ReceiptRef: Codable, Identifiable, Hashable {
    let id: String
    var txId: String
    let addedAt: String
    let bytes: Int
    /// Recognised text, lowercased and diacritic-folded, capped at 2 KB. Used only for search.
    let ocrText: String
    /// Hash of the original photo bytes, to spot the same photo picked twice.
    let sha256: String
}

/// Pure search and bookkeeping over the receipt index.
enum ReceiptIndex {
    static func fold(_ text: String) -> String { text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil) }

    /// Transactions whose description or receipt text contains every word of the query, ignoring case and accents.
    static func search(_ query: String, refs: [ReceiptRef], txs: [Tx]) -> [Tx] {
        let tokens = fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
        guard !tokens.isEmpty else { return [] }
        var text: [String: String] = [:]
        for ref in refs { text[ref.txId, default: ""] += " " + ref.ocrText }
        return txs.filter { tx in
            let hay = fold(tx.merchant) + " " + (tx.id.flatMap { text[$0] } ?? "")
            return tokens.allSatisfy { hay.contains($0) }
        }
    }
    /// Receipts whose transaction no longer exists.
    static func orphans(refs: [ReceiptRef], txs: [Tx]) -> [ReceiptRef] {
        let ids = Set(txs.compactMap(\.id))
        return refs.filter { !ids.contains($0.txId) }
    }
    static func totalBytes(_ refs: [ReceiptRef]) -> Int { refs.reduce(0) { $0 + $1.bytes } }

    /// An index row from outside (a backup file) becomes file names and sums: the id must be plain, the size a real size, the text capped.
    static func clean(_ ref: ReceiptRef) -> ReceiptRef? {
        guard ReceiptPackage.validID(ref.id) else { return nil }
        return ReceiptRef(id: ref.id, txId: ref.txId, addedAt: ref.addedAt, bytes: min(max(ref.bytes, 0), ReceiptPackage.maxBytes), ocrText: String(ref.ocrText.prefix(ReceiptStore.ocrCap)), sha256: ref.sha256)
    }
    static func duplicate(of sha: String, refs: [ReceiptRef]) -> ReceiptRef? { refs.first { $0.sha256 == sha } }
}

/// Receipt photos on disk: Application Support/Receipts/<uid>/<id>.jpg plus a small thumbnail, and receipts-<uid>.json.
/// Every call takes a base folder so tests use a temporary one.
enum ReceiptStore {
    static let fullEdge = 1600, thumbEdge = 200, quality = 0.7, ocrCap = 2048
    static let lock = NSLock()

    enum Outcome: Equatable { case saved(ReceiptRef), duplicate(ReceiptRef), failed }

    static var defaultBase: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    static func folder(uid: String, base: URL) -> URL { base.appendingPathComponent("Receipts", isDirectory: true).appendingPathComponent(uid, isDirectory: true) }
    static func indexURL(uid: String, base: URL) -> URL { base.appendingPathComponent("receipts-\(uid).json") }
    static func imageURL(_ ref: ReceiptRef, uid: String, base: URL) -> URL { folder(uid: uid, base: base).appendingPathComponent("\(ref.id).jpg") }
    static func thumbURL(_ ref: ReceiptRef, uid: String, base: URL) -> URL { folder(uid: uid, base: base).appendingPathComponent("\(ref.id).thumb.jpg") }

    // MARK: index

    static func loadIndex(uid: String, base: URL) -> [ReceiptRef] {
        lock.lock(); defer { lock.unlock() }
        return readIndex(uid: uid, base: base)
    }
    private static func readIndex(uid: String, base: URL) -> [ReceiptRef] {
        guard let data = try? Data(contentsOf: indexURL(uid: uid, base: base)) else { return [] }
        return ((try? JSONDecoder().decode([ReceiptRef].self, from: data)) ?? []).compactMap(ReceiptIndex.clean)
    }
    @discardableResult
    private static func writeIndex(_ refs: [ReceiptRef], uid: String, base: URL) -> Bool {
        let url = indexURL(uid: uid, base: base)
        if refs.isEmpty { try? FileManager.default.removeItem(at: url); return true }
        do { try JSONEncoder().encode(refs).write(to: url, options: [.atomic, .completeFileProtection]); return true } catch { return false }
    }

    // MARK: images

    /// A JPEG whose long edge is at most `edge`. Decodes only the reduced image, never the full-size bitmap.
    static func downsampled(_ data: Data, edge: Int) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: edge, kCGImageSourceShouldCacheImmediately: true]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    static func sha256(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    /// Lowercase, accent-free text for search, capped so the index stays small.
    static func searchText(_ lines: [String]) -> String {
        var text = String(ReceiptIndex.fold(lines.joined(separator: " ")).split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(ocrCap))
        while text.utf8.count > ocrCap { text.removeLast() }
        return text
    }

    /// Stores a photo for a transaction. The same photo already kept returns `.duplicate` and writes nothing.
    static func save(_ data: Data, txId: String, ocrLines: [String], uid: String, base: URL, now: Date = Date()) -> Outcome {
        let sha = sha256(data)
        lock.lock(); defer { lock.unlock() }
        var refs = readIndex(uid: uid, base: base)
        if let existing = ReceiptIndex.duplicate(of: sha, refs: refs) { return .duplicate(existing) }
        guard let full = downsampled(data, edge: fullEdge), let thumb = downsampled(full, edge: thumbEdge) else { return .failed }
        let ref = ReceiptRef(id: UUID().uuidString, txId: txId, addedAt: ISO8601DateFormatter().string(from: now), bytes: full.count + thumb.count, ocrText: searchText(ocrLines), sha256: sha)
        let dir = folder(uid: uid, base: base)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try full.write(to: imageURL(ref, uid: uid, base: base), options: [.atomic, .completeFileProtection])
            try thumb.write(to: thumbURL(ref, uid: uid, base: base), options: [.atomic, .completeFileProtection])
        } catch {
            try? FileManager.default.removeItem(at: imageURL(ref, uid: uid, base: base)); try? FileManager.default.removeItem(at: thumbURL(ref, uid: uid, base: base))
            return .failed
        }
        refs.append(ref)
        guard writeIndex(refs, uid: uid, base: base) else { return .failed }
        return .saved(ref)
    }

    /// Removes the listed receipts (files and index rows). Returns what is left.
    @discardableResult
    static func remove(ids: Set<String>, uid: String, base: URL) -> [ReceiptRef] {
        lock.lock(); defer { lock.unlock() }
        let refs = readIndex(uid: uid, base: base)
        for ref in refs where ids.contains(ref.id) {
            try? FileManager.default.removeItem(at: imageURL(ref, uid: uid, base: base)); try? FileManager.default.removeItem(at: thumbURL(ref, uid: uid, base: base))
        }
        let kept = refs.filter { !ids.contains($0.id) }
        writeIndex(kept, uid: uid, base: base)
        return kept
    }
    @discardableResult
    static func remove(txId: String, uid: String, base: URL) -> [ReceiptRef] {
        remove(ids: Set(loadIndex(uid: uid, base: base).filter { $0.txId == txId }.map(\.id)), uid: uid, base: base)
    }
    /// Receipts added before `date`. The caller shows the count and asks first; nothing here runs on its own.
    static func older(than date: Date, refs: [ReceiptRef]) -> [ReceiptRef] {
        let cutoff = ISO8601DateFormatter().string(from: date)
        return refs.filter { $0.addedAt < cutoff }
    }
    /// Deletes receipts whose transaction is gone, plus image files the index does not know about.
    /// `dropUnlinked` is false when `txs` is only part of the history (the download is capped), so a receipt of an older row is not taken for an orphan.
    @discardableResult
    static func sweepOrphans(txs: [Tx], uid: String, base: URL, dropUnlinked: Bool = true) -> [ReceiptRef] {
        let refs = loadIndex(uid: uid, base: base)
        // An index file that exists but gave no rows could not be read (phone locked, damaged): it says nothing about which photos are strays.
        if refs.isEmpty, FileManager.default.fileExists(atPath: indexURL(uid: uid, base: base).path) { return refs }
        let kept = dropUnlinked ? remove(ids: Set(ReceiptIndex.orphans(refs: refs, txs: txs).map(\.id)), uid: uid, base: base) : refs
        let known = Set(kept.flatMap { ["\($0.id).jpg", "\($0.id).thumb.jpg"] })
        let dir = folder(uid: uid, base: base)
        for name in (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] where !known.contains(name) { try? FileManager.default.removeItem(at: dir.appendingPathComponent(name)) }
        return kept
    }
    /// Index rows from a backup join the local index by id. Photos are not in a backup, so these rows may have no file.
    static func merge(_ incoming: [ReceiptRef], uid: String, base: URL) -> [ReceiptRef] {
        lock.lock(); defer { lock.unlock() }
        let merged = Backup.union(readIndex(uid: uid, base: base), incoming.compactMap(ReceiptIndex.clean)) { $0.id }
        writeIndex(merged, uid: uid, base: base)
        return merged
    }
    /// Adds a photo that already exists as a JPEG (a package import). False when the id or the original hash is already kept; nothing is overwritten.
    static func adopt(_ ref: ReceiptRef, jpeg: Data, uid: String, base: URL) -> Bool {
        lock.lock(); defer { lock.unlock() }
        var refs = readIndex(uid: uid, base: base)
        if refs.contains(where: { $0.id == ref.id || $0.sha256 == ref.sha256 }) { return false }
        guard let thumb = downsampled(jpeg, edge: thumbEdge) else { return false }
        let kept = ReceiptRef(id: ref.id, txId: ref.txId, addedAt: ref.addedAt, bytes: jpeg.count + thumb.count, ocrText: ref.ocrText, sha256: ref.sha256)
        do {
            try FileManager.default.createDirectory(at: folder(uid: uid, base: base), withIntermediateDirectories: true)
            try jpeg.write(to: imageURL(kept, uid: uid, base: base), options: [.atomic, .completeFileProtection])
            try thumb.write(to: thumbURL(kept, uid: uid, base: base), options: [.atomic, .completeFileProtection])
        } catch {
            try? FileManager.default.removeItem(at: imageURL(kept, uid: uid, base: base)); try? FileManager.default.removeItem(at: thumbURL(kept, uid: uid, base: base))
            return false
        }
        refs.append(kept)
        return writeIndex(refs, uid: uid, base: base)
    }
    /// Moves everything kept under one user id to another (local data adopted by an account).
    static func move(from old: String, to new: String, base: URL) {
        lock.lock(); defer { lock.unlock() }
        let refs = readIndex(uid: old, base: base)
        guard !refs.isEmpty else { return }
        let source = folder(uid: old, base: base), target = folder(uid: new, base: base)
        try? FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        for name in (try? FileManager.default.contentsOfDirectory(atPath: source.path)) ?? [] { try? FileManager.default.moveItem(at: source.appendingPathComponent(name), to: target.appendingPathComponent(name)) }
        writeIndex(Backup.union(readIndex(uid: new, base: base), refs) { $0.id }, uid: new, base: base)
    }
    /// Deletes the receipts folder and the index for a user.
    static func wipe(uid: String, base: URL) {
        lock.lock(); defer { lock.unlock() }
        try? FileManager.default.removeItem(at: folder(uid: uid, base: base))
        try? FileManager.default.removeItem(at: indexURL(uid: uid, base: base))
    }
}
