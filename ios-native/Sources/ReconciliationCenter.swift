import SwiftUI

enum ReconciliationState {
    private static let prefix = "cuadra.reconciliation.checked."

    static func load(uid: String?, month: String = Fmt.month.string(from: Date()), defaults: UserDefaults = .standard) -> Set<String> {
        guard let uid, !uid.isEmpty else { return [] }
        return Set(defaults.stringArray(forKey: prefix + uid + "." + month) ?? [])
    }

    static func save(_ ids: Set<String>, uid: String?, month: String = Fmt.month.string(from: Date()), defaults: UserDefaults = .standard) {
        guard let uid, !uid.isEmpty else { return }
        defaults.set(Array(ids).sorted(), forKey: prefix + uid + "." + month)
    }
}

/// A focused review surface for comparing recorded account balances with a statement.
/// It deliberately stays local and reuses the existing reconciliation write path.
struct ReconciliationCenterView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Account?
    @State private var checked: Set<String> = []

    private var pendingCount: Int {
        store.accounts.filter { !checked.contains(key(for: $0)) }.count
    }

    var body: some View {
        NavigationStack {
            List {
                summary
                if store.accounts.isEmpty {
                    EmptyState(
                        icon: "checkmark.seal",
                        title: "Sin cuentas para conciliar",
                        message: "Agrega una cuenta para comparar su saldo con un estado de cuenta."
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } else {
                    Section("Cuentas") {
                        ForEach(store.accounts) { account in
                            accountRow(account)
                                .listRowBackground(RowGlass())
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(AuroraBackground())
            .foregroundStyle(theme.ink)
            .navigationTitle("Conciliación")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
            .sheet(item: $selected) { account in
                ReconcileSheet(account: account) {
                    checked.insert(key(for: account))
                    ReconciliationState.save(checked, uid: store.activeUid)
                }
            }
            .onAppear { checked = ReconciliationState.load(uid: store.activeUid) }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Revisión de saldos")
                        .font(.ui(.headline, .semibold))
                    Text(pendingCount == 0 ? tr("Todas las cuentas revisadas en esta sesión") : trf("%lld cuentas pendientes de revisar", pendingCount))
                        .font(.ui(.subheadline))
                        .foregroundStyle(theme.muted)
                }
                Spacer()
                Image(systemName: pendingCount == 0 ? "checkmark.circle.fill" : "clock")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(pendingCount == 0 ? theme.incomeText : theme.orange)
            }
            Text("Compara el saldo registrado en Cuadra con el saldo de tu estado de cuenta. Conciliar no crea movimientos nuevos.")
                .font(.ui(.footnote))
                .foregroundStyle(theme.muted)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .noticeCard()
        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 12, trailing: 0))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func accountRow(_ account: Account) -> some View {
        Button { selected = account } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: icon(for: account))
                        .frame(width: 30, height: 30)
                        .foregroundStyle(theme.accent)
                        .background(theme.accent.opacity(0.12), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(account.institution)
                            .font(.ui(.subheadline, .semibold))
                        Text(account.name + (account.lastFour.map { " · \($0)" } ?? ""))
                            .font(.ui(.caption))
                            .foregroundStyle(theme.muted)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.muted)
                }
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Saldo en Cuadra")
                            .font(.ui(.caption))
                            .foregroundStyle(theme.muted)
                        Text(moneyText(account.balance, currency: account.currency))
                            .font(.ui(.body, .semibold))
                            .monospacedDigit()
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Movimientos")
                            .font(.ui(.caption))
                            .foregroundStyle(theme.muted)
                        Text("\(transactionCount(for: account))")
                            .font(.ui(.body, .semibold))
                            .monospacedDigit()
                    }
                }
                Text(checked.contains(key(for: account)) ? "Revisada en esta sesión" : "Pendiente de revisar")
                    .font(.ui(.caption, .semibold))
                    .foregroundStyle(checked.contains(key(for: account)) ? theme.incomeText : theme.orange)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Abre la conciliación de esta cuenta")
    }

    private func transactionCount(for account: Account) -> Int {
        store.transactions.filter { store.account(forLabel: $0.accountName)?.id == account.id }.count
    }

    private func key(for account: Account) -> String {
        account.id ?? "\(account.institution)|\(account.name)"
    }

    private func icon(for account: Account) -> String {
        switch account.accountType {
        case "credit", "credit_card": return "creditcard"
        case "wallet", "cash": return "wallet.pass"
        case "savings": return "leaf"
        default: return "building.columns"
        }
    }
}
