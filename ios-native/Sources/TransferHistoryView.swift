import SwiftUI

struct TransferHistoryView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.cuadraTheme) private var theme
    @State private var editing: Transfer?
    @State private var deleting: Transfer?
    private var accountNames: [String: String] {
        Dictionary(uniqueKeysWithValues: store.accounts.compactMap { account in
            guard let id = account.id else { return nil }
            return (id, "\(account.institution) · \(account.name)")
        })
    }

    var body: some View {
        NavigationStack {
            List {
                if store.transfers.isEmpty {
                    EmptyState(icon: "arrow.left.arrow.right", title: "Sin transferencias", message: "Los movimientos entre tus cuentas aparecerán aquí.")
                        .listRowBackground(Color.clear)
                } else {
                    ForEach(store.transfers) { transfer in
                        Button { editing = transfer } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "arrow.left.arrow.right").foregroundStyle(theme.accent)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(accountNames[transfer.fromId] ?? tr("Cuenta desconocida")) → \(accountNames[transfer.toId] ?? tr("Cuenta desconocida"))").font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink).lineLimit(2)
                                    Text("\(transfer.date)\(transfer.note.map { " · \($0)" } ?? "")").font(.ui(.caption)).foregroundStyle(theme.muted).lineLimit(2)
                                }
                                Spacer()
                                Text(moneyText(Double(transfer.sourceCents) / 100, currency: transfer.sourceCurrency)).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(theme.ink)
                            }
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) { Button(role: .destructive) { deleting = transfer } label: { Label("Borrar", systemImage: "trash") } }
                        .listRowBackground(RowGlass())
                    }
                }
            }
            .scrollContentBackground(.hidden).background(AuroraBackground())
            .navigationTitle("Transferencias")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
            .sheet(item: $editing) { transfer in EditTransferSheet(transfer: transfer) }
            .confirmationDialog("¿Borrar esta transferencia?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
                Button("Borrar", role: .destructive) {
                    guard let transfer = deleting else { return }
                    Task { _ = await store.deleteTransfer(transfer); deleting = nil }
                }
                Button("Cancelar", role: .cancel) { deleting = nil }
            } message: { Text("Se revertirán los dos saldos y se quitará el movimiento.") }
        }
    }

}
