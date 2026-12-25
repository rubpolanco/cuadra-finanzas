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
    private var pendingCount: Int { transactions.filter { !$0.reviewed }.count }
    private var lastActivity: String? { transactions.first?.occurredOn ?? transfers.first?.date }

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
                    .accessibilityElement(children: .combine)

                    HStack(spacing: 10) {
                        quickAction("arrow.left.arrow.right", "Transferir") { showTransfer = true }
                        quickAction("checkmark.seal", "Conciliar") { showReconcile = true }
                        quickAction("pencil", "Editar") { showEdit = true }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label("Estado de la cuenta", systemImage: "waveform.path.ecg")
                                .font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                            Spacer()
                            Text(pendingCount == 0 ? tr("Al día") : trf("%lld por revisar", pendingCount))
                                .font(.ui(.caption, .semibold)).foregroundStyle(pendingCount == 0 ? theme.incomeText : theme.orange)
                        }
                        HStack(spacing: 0) {
                            accountStat("Movimientos", "\(transactions.count)")
                            Divider().frame(height: 28)
                            accountStat("Transferencias", "\(transfers.count)")
                            Divider().frame(height: 28)
                            accountStat("Última actividad", lastActivity ?? tr("Sin datos"))
                        }
                    }
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
                    .accessibilityElement(children: .combine)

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

    private func accountStat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.ui(.caption2)).foregroundStyle(theme.muted)
            Text(value).font(.ui(.caption, .semibold)).foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 8)
    }
}
