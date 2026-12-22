import SwiftUI
import Foundation

/// The named views are local preferences, not financial records or a sync format.
struct TransactionViewPreset: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var kind: Kind

    enum Kind: String, Codable, CaseIterable {
        case paypal, international, subscriptions, debtPayments, household, needsReview
    }

    static let defaults: [TransactionViewPreset] = [
        .init(id: "paypal", name: "PayPal", kind: .paypal),
        .init(id: "international", name: "Cuentas internacionales", kind: .international),
        .init(id: "subscriptions", name: "Suscripciones", kind: .subscriptions),
        .init(id: "debt", name: "Pagos de deudas", kind: .debtPayments),
        .init(id: "household", name: "Hogar", kind: .household),
        .init(id: "review", name: "Por revisar", kind: .needsReview)
    ]
}

enum TransactionViewPresets {
    private static let key = "cuadra.transactionViewPresets"

    static func load() -> [TransactionViewPreset] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let saved = try? JSONDecoder().decode([TransactionViewPreset].self, from: data),
              !saved.isEmpty else { return TransactionViewPreset.defaults }
        return saved
    }

    static func save(_ values: [TransactionViewPreset]) {
        guard let data = try? JSONEncoder().encode(values) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    static func matches(_ preset: TransactionViewPreset, tx: Tx, accounts: [Account], recurring: [RecurringItem], debts: [Debt], scope: Scope?) -> Bool {
        switch preset.kind {
        case .paypal:
            return accounts.first(where: { "\($0.institution) \($0.name)".localizedCaseInsensitiveContains(tx.accountName) })?.origin == "paypal"
                || tx.accountName.localizedCaseInsensitiveContains("paypal")
                || tx.merchant.localizedCaseInsensitiveContains("paypal")
        case .international:
            let account = accounts.first { "\($0.institution) \($0.name)".localizedCaseInsensitiveContains(tx.accountName) }
            return account?.origin == "international_bank" || account?.origin == "wise" || account?.origin == "revolut" || (account?.currency != nil && account?.currency != Money.base)
        case .subscriptions:
            return recurring.contains { $0.active && tx.merchant.localizedCaseInsensitiveCompare($0.name) == .orderedSame }
        case .debtPayments:
            return tx.category.localizedCaseInsensitiveContains("deuda") || tx.category.localizedCaseInsensitiveContains("préstamo") || tx.category.localizedCaseInsensitiveContains("prestamo") || debts.contains { tx.merchant.localizedCaseInsensitiveContains($0.name) }
        case .household:
            return scope != nil && scope != .personal
        case .needsReview:
            return !tx.reviewed
        }
    }
}

struct TransactionViewsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var values: [TransactionViewPreset]
    let onSave: ([TransactionViewPreset]) -> Void

    init(values: [TransactionViewPreset], onSave: @escaping ([TransactionViewPreset]) -> Void) {
        _values = State(initialValue: values)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Vistas guardadas") {
                    ForEach(values) { value in
                        Label(LocalizedStringKey(value.name), systemImage: "line.3.horizontal.decrease.circle")
                    }
                    .onDelete { offsets in values.remove(atOffsets: offsets) }
                }
                Section {
                    Button("Restaurar vistas predeterminadas") { values = TransactionViewPreset.defaults }
                }
            }
            .navigationTitle("Vistas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Guardar") { onSave(values); dismiss() } }
            }
        }
    }
}
