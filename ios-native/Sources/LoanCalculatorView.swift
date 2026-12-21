import SwiftUI

/// Loan calculator: works without an existing debt. Inputs are ephemeral, nothing is saved.
struct LoanCalculatorView: View {
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cuadra.private") private var privateMode = false
    private enum Mode: String { case term, payment }
    @State private var mode = Mode.term
    @State private var amountText = ShotArgs.string("cuadra.loanAmount") ?? ""
    @State private var rateText = ShotArgs.string("cuadra.loanRate") ?? ""
    @State private var termText = ShotArgs.string("cuadra.loanTerm") ?? ""
    @State private var paymentText = ""
    @State private var showSchedule = false

    private func money(_ cents: Int) -> String { moneyText(Double(cents) / 100) }
    private var principal: Int { Cents.from(typedAmount(amountText) ?? 0) }
    private var apr: Double? {
        guard !rateText.trimmingCharacters(in: .whitespaces).isEmpty else { return 0 }
        return typedAmount(rateText).flatMap { (0...200).contains($0) ? $0 : nil }
    }

    private var schedule: LoanCalculator.Schedule? {
        guard principal > 0, let apr else { return nil }
        switch mode {
        case .term:
            guard let n = Int(termText.trimmingCharacters(in: .whitespaces)), (1...DebtPlanner.maxMonths).contains(n) else { return nil }
            return LoanCalculator.schedule(principalCents: principal, apr: apr, months: n)
        case .payment:
            let pay = Cents.from(typedAmount(paymentText) ?? 0)
            guard pay > 0 else { return nil }
            return LoanCalculator.schedule(principalCents: principal, apr: apr, paymentCents: pay)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    inputs
                    if apr == nil { Text("La tasa debe estar entre 0 y 200.").font(.ui(.footnote)).foregroundStyle(theme.warnText) }
                    if let s = schedule { results(s) } else {
                        Text("Escribe el monto, la tasa y el plazo o el pago para ver el resultado.").font(.ui(.subheadline)).foregroundStyle(theme.muted)
                    }
                    Text("Es una estimación. El pago real puede variar según el prestamista.").font(.ui(.footnote)).foregroundStyle(theme.muted)
                }.padding(16)
            }
            .dismissKeyboardOnScroll()
            .background(AuroraBackground())
            .navigationTitle("Calculadora de préstamos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Listo") { dismiss() } } }
        }
    }

    private var inputs: some View {
        VStack(alignment: .leading, spacing: 12) {
            field("Monto del préstamo", $amountText, "0")
            field("Tasa anual en porcentaje", $rateText, "0")
            Picker("Calcular a partir de", selection: $mode) {
                Text("Plazo").tag(Mode.term)
                Text("Pago mensual").tag(Mode.payment)
            }.pickerStyle(.segmented)
            if mode == .term { field("Plazo en meses", $termText, "12", integer: true) } else { field("Pago mensual", $paymentText, "0") }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
    }

    private func field(_ title: String, _ text: Binding<String>, _ prompt: String, integer: Bool = false) -> some View {
        HStack(spacing: 10) {
            Text(LocalizedStringKey(title)).font(.ui(.subheadline)).foregroundStyle(theme.ink)
            Spacer(minLength: 8)
            TextField(prompt, text: text).keyboardType(integer ? .numberPad : .decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 180).font(.ui(.subheadline, .semibold))
                .accessibilityLabel(LocalizedStringKey(title))
        }.frame(minHeight: 44)
    }

    @ViewBuilder private func results(_ s: LoanCalculator.Schedule) -> some View {
        if s.neverPaysOff {
            let interest = DebtPlanner.monthlyInterest(s.principalCents, apr: apr ?? 0)
            Label(s.paymentCents <= interest ? tr("El pago no cubre los intereses mensuales. La deuda no baja.") : tr("Con este pago no se salda en 100 años."), systemImage: "exclamationmark.triangle.fill")
                .font(.ui(.subheadline, .semibold)).foregroundStyle(theme.warnText)
                .padding(14).frame(maxWidth: .infinity, alignment: .leading).noticeCard(14)
                .accessibilityElement(children: .combine)
        } else {
            let end = DebtPlanner.payoffDate(months: s.months, from: Date()) ?? Date()
            VStack(alignment: .leading, spacing: 12) {
                Text("Pago mensual").font(.ui(.caption)).foregroundStyle(theme.muted)
                Text(money(s.paymentCents).replacingOccurrences(of: " ", with: "\u{00A0}")).font(.sora(size: 28, .bold)).foregroundStyle(theme.ink).lineLimit(nil).minimumScaleFactor(0.5).fixedSize(horizontal: false, vertical: true).privacy(privateMode)
                AdaptiveTiles {
                    tile("Intereses totales", money(s.totalInterestCents))
                    tile("Total pagado", money(s.totalPaidCents))
                }
                AdaptiveTiles {
                    tile("Plazo", monthsText(s.months), hide: false)
                    tile("Último pago", end.formatted(.dateTime.month(.wide).year().locale(AppLanguage.current.locale)), hide: false)
                }
                if let last = s.rows.last, abs(last.paymentCents - s.paymentCents) > 0 {
                    Text(trf("El último pago es de %@ para saldar lo que queda.", money(last.paymentCents))).font(.ui(.footnote)).foregroundStyle(theme.muted).privacy(privateMode)
                }
            }
            .padding(18).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
            table(s)
        }
    }

    private func tile(_ title: String, _ value: String, hide: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(LocalizedStringKey(title)).font(.ui(.caption)).foregroundStyle(theme.muted)
            Text(value.replacingOccurrences(of: " ", with: "\u{00A0}")).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(theme.ink).lineLimit(nil).fixedSize(horizontal: false, vertical: true).privacy(hide && privateMode)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).glassCard(14)
        .accessibilityElement(children: .combine)
    }

    private func table(_ s: LoanCalculator.Schedule) -> some View {
        let now = Date()
        return VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(.snappy) { showSchedule.toggle() } } label: {
                HStack {
                    Text("Tabla de amortización").font(.ui(.headline)).foregroundStyle(theme.ink)
                    Spacer()
                    Image(systemName: showSchedule ? "chevron.up" : "chevron.down").font(.ui(.footnote, .semibold)).foregroundStyle(theme.muted).accessibilityHidden(true)
                }.frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityValue(showSchedule ? tr("Abierto") : tr("Cerrado"))
            if showSchedule {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(s.rows, id: \.month) { row in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(trf("Mes %lld", row.month) + " · " + (DebtPlanner.payoffDate(months: row.month, from: now) ?? now).formatted(.dateTime.month(.abbreviated).year().locale(AppLanguage.current.locale))).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                                Spacer(minLength: 8)
                                Text(money(row.paymentCents)).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(theme.ink).privacy(privateMode)
                            }
                            Text(trf("Capital %@ · Intereses %@ · Saldo %@", money(row.principalCents), money(row.interestCents), money(row.balanceCents))).font(.ui(.caption)).foregroundStyle(theme.muted).privacy(privateMode)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
    }
}
