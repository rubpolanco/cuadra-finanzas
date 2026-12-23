import SwiftUI

/// What a backup file holds, shown to the user before anything is applied.
struct RestorePreview: Equatable {
    struct Line: Equatable { let title: String; let count: Int }
    let baseCurrency: String
    let lines: [Line]
    var total: Int { lines.reduce(0) { $0 + $1.count } }

    init(_ backup: Backup) {
        baseCurrency = backup.baseCurrency
        let all: [Line] = [
            Line(title: "Movimientos", count: backup.transactions.count), Line(title: "Cuentas", count: backup.accounts.count),
            Line(title: "Deudas", count: backup.debts.count), Line(title: "Metas", count: backup.goals.count),
            Line(title: "Presupuestos", count: backup.budgets.count + backup.lastBudgets.count), Line(title: "Transferencias", count: backup.transfers.count),
            Line(title: "Recurrentes", count: backup.recurring.count), Line(title: "Reglas", count: backup.rules.count),
            Line(title: "Pagos de deudas", count: backup.payments.count), Line(title: "Grupos", count: backup.households.count),
            Line(title: "Gastos compartidos", count: backup.sharedExpenses.count), Line(title: "Recibos", count: backup.receipts?.count ?? 0),
        ]
        lines = all.filter { $0.count > 0 }
    }

    /// Nil when the data is not a Cuadra backup.
    static func read(_ data: Data) -> RestorePreview? { Backup.decode(data).map(RestorePreview.init) }

    /// One line per table, in the app language.
    var summary: String {
        var text = lines.map { "\(tr($0.title)): \($0.count)" }.joined(separator: "\n")
        if text.isEmpty { text = tr("La copia no tiene datos.") }
        if !baseCurrency.isEmpty { text += "\n" + trf("Moneda base de la copia: %@", baseCurrency) }
        return text
    }
}

/// A backup file the user picked and has not confirmed yet.
struct PendingRestore {
    let data: Data
    let preview: RestorePreview
}

extension Store {
    static let preRestorePrefix = "Cuadra-antes-de-restaurar-"
    private static let keptSafetyCopies = 3

    /// Removes every safety copy and every shared backup file. Sign out, delete account and erase must not leave financial data behind.
    static func removeBackupFiles() {
        let manager = FileManager.default
        let folders = [manager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first, manager.temporaryDirectory].compactMap { $0 }
        for dir in folders {
            for name in (try? manager.contentsOfDirectory(atPath: dir.path)) ?? [] where name.hasPrefix(preRestorePrefix) || name.hasPrefix("Cuadra-respaldo-") { try? manager.removeItem(at: dir.appendingPathComponent(name)) }
        }
        // Reports, year summaries and receipt packages shared from this phone sit in the temp folder until the next launch.
        ReportExport.cleanup()
    }

    /// Writes the current data to Application Support before a restore changes it. False when it could not be written.
    func savePreRestoreBackup(now: Date = Date()) -> Bool {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return false }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX"); stamp.calendar = Calendar(identifier: .gregorian); stamp.dateFormat = "yyyyMMdd-HHmmss"
        let name = "\(Self.preRestorePrefix)\(stamp.string(from: now)).json"
        guard var copy = backupFile(to: dir, name: name) else { return false }
        var keepOutOfCloud = URLResourceValues(); keepOutOfCloud.isExcludedFromBackup = true
        try? copy.setResourceValues(keepOutOfCloud)
        let old = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasPrefix(Self.preRestorePrefix) }.sorted(by: >).dropFirst(Self.keptSafetyCopies)
        for name in old { try? FileManager.default.removeItem(at: dir.appendingPathComponent(name)) }
        return true
    }
}

/// Confirmation shown after a backup file is picked: what it holds, then restore or cancel.
struct RestoreConfirm: ViewModifier {
    @EnvironmentObject var store: Store
    @Binding var pending: PendingRestore?
    @Binding var isPresented: Bool
    @Binding var note: String?

    func body(content: Content) -> some View {
        content.confirmationDialog("¿Restaurar esta copia?", isPresented: $isPresented, titleVisibility: .visible) {
            Button("Restaurar") {
                guard let picked = pending else { return }
                pending = nil
                Task {
                    if let count = await store.restore(from: picked.data) {
                        note = trf(store.isLocal ? "Restauradas %lld filas en este iPhone." : "Restauradas %lld filas. Se sincronizan con tu cuenta.", count)
                    } else { note = tr("No se pudo restaurar. Tus datos no cambiaron.") }
                }
            }
            Button("Cancelar", role: .cancel) { pending = nil }
        } message: {
            Text((pending?.preview.summary ?? "") + "\n\n" + tr("Antes de restaurar se guarda una copia de tus datos actuales en este iPhone."))
        }
    }
}

extension View {
    func restoreConfirm(pending: Binding<PendingRestore?>, isPresented: Binding<Bool>, note: Binding<String?>) -> some View {
        modifier(RestoreConfirm(pending: pending, isPresented: isPresented, note: note))
    }
}
