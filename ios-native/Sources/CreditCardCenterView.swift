import SwiftUI

/// A focused command center for credit cards already recorded as debts.
/// It deliberately uses the existing debt and cycle fields, so no new storage or migration is needed.
struct CreditCardCenterView: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cuadra.private") private var privateMode = false

    private var cards: [Debt] { store.debts.filter { $0.debtType == "credit_card" } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    intro
                    if cards.isEmpty {
                        EmptyState(icon: "creditcard", title: "Sin tarjetas", message: "Agrega una deuda de tipo tarjeta de crédito para ver sus cortes y vencimientos.", action: "Agregar deuda") {
                            dismiss()
                        }
                    } else {
                        ForEach(cards) { card in cardRow(card) }
                    }
                }
                .padding(16)
            }
            .background(AuroraBackground())
            .navigationTitle("Tarjetas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Centro de tarjetas").font(.sora(size: 24, .bold)).foregroundStyle(theme.ink)
            Text("Consulta qué debes, cuándo vence y cuánto conviene pagar para evitar intereses.")
                .font(.ui(.subheadline)).foregroundStyle(theme.muted)
        }
    }

    private func cardRow(_ card: Debt) -> some View {
        let cycle = card.closingDay.flatMap { closing in
            card.dueDay.flatMap { due in CardCycle.compute(closingDay: closing, dueDay: due, now: Date()) }
        }
        let cardTx = CardCycle.cardTransactions(debtName: card.name, accountNames: store.accounts.map(\.name), transactions: store.transactions)
        let statement = cycle.flatMap { cycle in
            cardTx.map { CardCycle.statementCents(currentCents: card.currentCents, transactions: $0, lastClosing: cycle.lastClosing) }
        }
        let payable = statement ?? card.currentCents
        let interest = CardCycle.monthlyInterestCents(balanceCents: payable, apr: card.apr)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(card.name).font(.ui(.headline, .semibold)).foregroundStyle(theme.ink)
                    Text(card.currency).font(.ui(.caption, .semibold)).foregroundStyle(theme.muted)
                }
                Spacer()
                Image(systemName: "creditcard.fill").foregroundStyle(theme.accent).accessibilityHidden(true)
            }
            HStack(spacing: 12) {
                metric("Saldo actual", moneyText(card.balance, currency: card.currency))
                metric("Pago mínimo", moneyText(card.minimum, currency: card.currency))
            }
            HStack(spacing: 12) {
                if let statement { metric("Estado de cuenta", moneyText(Double(statement) / 100, currency: card.currency)) }
                if let due = card.dueDay { metric("Vence el día", "\(due)") }
            }
            if let cycle {
                HStack(spacing: 12) {
                    metric("Días al corte", cycle.daysToClosing == 0 ? tr("Hoy") : "\(cycle.daysToClosing)")
                    metric("Días al pago", cycle.daysToDue == 0 ? tr("Hoy") : "\(cycle.daysToDue)")
                }
            } else {
                Text("Agrega el día de corte y de vencimiento para completar este resumen.")
                    .font(.ui(.caption)).foregroundStyle(theme.muted)
            }
            Divider().overlay(theme.line)
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Pagar para evitar intereses").font(.ui(.caption)).foregroundStyle(theme.muted)
                    Text(moneyText(Double(payable) / 100, currency: card.currency)).font(.ui(.headline, .semibold)).foregroundStyle(theme.ink).privacy(privateMode)
                }
                Spacer()
                if interest > 0 {
                    Text(trf("Intereses estimados %@", moneyText(Double(interest) / 100, currency: card.currency)))
                        .font(.ui(.caption, .semibold)).foregroundStyle(theme.warnText).multilineTextAlignment(.trailing).privacy(privateMode)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.raised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(theme.line, lineWidth: 0.75))
        .accessibilityElement(children: .contain)
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(LocalizedStringKey(label)).font(.ui(.caption)).foregroundStyle(theme.muted)
            Text(value).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.7).privacy(privateMode)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
