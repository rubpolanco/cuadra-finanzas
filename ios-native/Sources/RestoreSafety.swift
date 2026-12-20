import Foundation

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
            Line(title: "Gastos compartidos", count: backup.sharedExpenses.count),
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

    /// Writes the current data to Application Support before a restore changes it. False when it could not be written.
    func savePreRestoreBackup(now: Date = Date()) -> Bool {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return false }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX"); stamp.dateFormat = "yyyyMMdd-HHmmss"
        guard backupFile(to: dir, name: "\(Self.preRestorePrefix)\(stamp.string(from: now)).json") != nil else { return false }
        let old = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasPrefix(Self.preRestorePrefix) }.sorted(by: >).dropFirst(Self.keptSafetyCopies)
        for name in old { try? FileManager.default.removeItem(at: dir.appendingPathComponent(name)) }
        return true
    }
}
