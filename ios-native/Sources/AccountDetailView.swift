import SwiftUI

struct AccountDetailView: View {
    let account: Account
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.cuadraTheme) private var theme
    @AppStorage("cuadra.private") private var privateMode = false
    @State private var showTransfer = false
    @State private var showReconcile = false
    @State private var showEdit = false

    private var transactions: [Tx] {
        store.transactions.filter { store.account(forLabel: $0.accountName)?.id == account.id }.sorted { $0.occurredOn > $1.occurredOn }
    }
    private var transfers: [Transfer] {
        Array(store.transfers.filter { $0.fromId == account.id || $0.toId == account.id }.prefix(8))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(account.institution).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.muted)
                        Text(account.name).font(.ui(.title2, .bold)).foregroundStyle(theme.ink)
                        Text(moneyText(account.balance, currency: account.currency)).font(.sora(size: 34)).monospacedDigit().foregroundStyle(theme.ink).privacy(privateMode)
                        Text(trf("Saldo en %@", account.currency)).font(.ui(.caption)).foregroundStyle(theme.muted)
                    }
                    .padding(20).frame(maxWidth: .infinity, alignment: .leading).glassCard(20)

                    HStack(spacing: 10) {
                        quickAction("arrow.left.arrow.right", "Transferir") { showTransfer = true }
                        quickAction("checkmark.seal", "Conciliar") { showReconcile = true }
                        quickAction("pencil", "Editar") { showEdit = true }
                    }

                    if !transfers.isEmpty {
                        sectionTitle("Transferencias")
                        ForEach(transfers) { transfer in
                            let incoming = transfer.toId == account.id
                            HStack(spacing: 10) {
                                Image(systemName: incoming ? "arrow.down.left" : "arrow.up.right").foregroundStyle(incoming ? theme.incomeText : theme.orange)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(incoming ? tr("Transferencia recibida") : tr("Transferencia enviada")).font(.ui(.subheadline, .medium)).foregroundStyle(theme.ink)
                                    Text(transfer.date).font(.ui(.caption)).foregroundStyle(theme.muted)
                                }
                                Spacer()
                                Text(moneyText(Double(incoming ? transfer.destCents : transfer.sourceCents) / 100, currency: incoming ? transfer.destCurrency : transfer.sourceCurrency)).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(theme.ink)
                            }
                            .padding(14).glassCard(14)
                        }
                    }

                    sectionTitle("Movimientos recientes")
                    if transactions.isEmpty {
                        Text("No hay movimientos en esta cuenta.").font(.ui(.subheadline)).foregroundStyle(theme.muted).padding(.vertical, 8)
                    } else {
                        ForEach(transactions.prefix(10)) { tx in
                            HStack(spacing: 10) {
                                Image(systemName: tx.amountCents < 0 ? "arrow.down.right" : "arrow.up.right").foregroundStyle(tx.amountCents < 0 ? theme.orange : theme.incomeText)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tx.merchant).font(.ui(.subheadline, .medium)).foregroundStyle(theme.ink).lineLimit(1)
                                    Text(tx.occurredOn).font(.ui(.caption)).foregroundStyle(theme.muted)
                                }
                                Spacer()
                                Text(moneyText(tx.amount, currency: tx.currency)).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(theme.ink)
                            }
                            .padding(.vertical, 8)
                        }
                    }
                }
                .padding(16)
            }
            .background(AuroraBackground())
            .navigationTitle("Cuenta")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
            .sheet(isPresented: $showTransfer) { TransferSheet() }
            .sheet(isPresented: $showReconcile) { ReconcileSheet(account: account) }
            .sheet(isPresented: $showEdit) { AddAccountSheet(existing: account) }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title).font(.ui(.headline, .semibold)).foregroundStyle(theme.ink).padding(.top, 4)
    }

    private func quickAction(_ icon: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.ui(.caption, .semibold)).frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.borderedProminent)
        .tint(theme.accent)
    }
}
