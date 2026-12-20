import SwiftUI

/// Statement cycle summary for a credit card debt. Shows nothing without closing and due days.
struct CardCycleCard: View {
    let debt: Debt
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme

    private func days(_ n: Int) -> String { n == 0 ? tr("hoy") : n == 1 ? tr("mañana") : trf("%lld días", n) }

    var body: some View {
        if debt.debtType == "credit_card", let closing = debt.closingDay, let due = debt.dueDay,
           let cycle = CardCycle.compute(closingDay: closing, dueDay: due, now: Date()) {
            let cardTx = CardCycle.cardTransactions(debtName: debt.name, accountNames: store.accounts.map(\.name), transactions: store.transactions)
            let statement = cardTx.map { CardCycle.statementCents(currentCents: debt.currentCents, transactions: $0, lastClosing: cycle.lastClosing) }
            let interest = CardCycle.monthlyInterestCents(balanceCents: statement ?? debt.currentCents, apr: debt.apr)
            VStack(alignment: .leading, spacing: 10) {
                Text("Ciclo de la tarjeta").font(.ui(.footnote, .semibold)).foregroundStyle(theme.ink)
                HStack(spacing: 16) {
                    cell("Días al corte", days(cycle.daysToClosing))
                    cell("Días al pago", days(cycle.daysToDue), tint: cycle.daysToDue <= 3 ? theme.orange : theme.ink)
                }
                HStack(spacing: 16) {
                    if let statement { cell("Saldo del estado de cuenta", moneyText(Double(statement) / 100, currency: debt.currency)) }
                    cell("Saldo actual", moneyText(debt.balance, currency: debt.currency))
                }
                if statement == nil {
                    Text("Sin una cuenta con el nombre de la tarjeta, solo se muestra el saldo actual.").font(.ui(.caption)).foregroundStyle(theme.muted)
                }
                if interest > 0 {
                    Text(trf("Si pagas el estado completo evitas %@ en intereses este mes.", moneyText(Double(interest) / 100, currency: debt.currency)))
                        .font(.ui(.caption, .semibold)).foregroundStyle(theme.accent)
                }
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .glass(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityElement(children: .combine)
        }
    }

    private func cell(_ label: String, _ value: String, tint: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(LocalizedStringKey(label)).font(.ui(.caption2)).foregroundStyle(theme.muted)
            Text(value).font(.ui(.subheadline, .semibold)).foregroundStyle(tint ?? theme.ink)
        }
    }
}
