import Foundation

/// Receipt photos kept on this phone, tied to transactions by id. Local only: nothing here is queued or uploaded.
extension Store {
    func reloadReceipts() {
        guard !isDemo, let uid = activeUid else { receipts = []; return }
        receipts = ReceiptStore.loadIndex(uid: uid, base: receiptsBase)
    }

    func receipts(for tx: Tx) -> [ReceiptRef] {
        guard let id = tx.id else { return [] }
        return receipts.filter { $0.txId == id }
    }

    /// Keeps a photo for a saved transaction. Demo mode stores nothing.
    @discardableResult
    func attachReceipt(_ data: Data, ocrLines: [String], txId: String) -> ReceiptStore.Outcome {
        guard !isDemo, let uid = activeUid else { return .failed }
        let outcome = ReceiptStore.save(data, txId: txId, ocrLines: ocrLines, uid: uid, base: receiptsBase)
        if case .saved = outcome { reloadReceipts() }
        return outcome
    }

    func removeReceipts(txIds: Set<String>) {
        guard !isDemo, let uid = activeUid else { return }
        let ids = Set(ReceiptStore.loadIndex(uid: uid, base: receiptsBase).filter { txIds.contains($0.txId) }.map(\.id))
        receipts = ReceiptStore.remove(ids: ids, uid: uid, base: receiptsBase)
    }

    func deleteReceipt(_ ref: ReceiptRef) {
        guard !isDemo, let uid = activeUid else { return }
        receipts = ReceiptStore.remove(ids: [ref.id], uid: uid, base: receiptsBase)
    }

    /// Restored index rows join the local ones by id.
    func mergeReceipts(_ incoming: [ReceiptRef]) {
        guard !isDemo, let uid = activeUid, !incoming.isEmpty else { return }
        receipts = ReceiptStore.merge(incoming, uid: uid, base: receiptsBase)
    }
}
