import SwiftUI
import Charts

struct PayoffResult { let months: Int; let interest: Double }

/// Months and total interest to clear a balance with a fixed monthly payment. Nil when the payment never covers interest.
func payoff(balance: Double, apr: Double, monthly: Double) -> PayoffResult? {
    guard balance > 0 else { return PayoffResult(months: 0, interest: 0) }
    let rate = apr / 100 / 12
    guard monthly > balance * rate else { return nil }
    var remaining = balance, interest = 0.0, months = 0
    while remaining > 0.005 && months < 1200 {
        let charge = remaining * rate
        interest += charge
        remaining += charge - monthly
        months += 1
    }
    return PayoffResult(months: months, interest: interest)
}

func monthsText(_ months: Int) -> String {
    let years = months / 12, rest = months % 12
    if years == 0 { return "\(rest) " + tr(rest == 1 ? "mes" : "meses") }
    if rest == 0 { return "\(years) " + tr(years == 1 ? "año" : "años") }
    return trf("%lld a %lld m", years, rest)
}

struct NetWorthCard: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) var theme
    @AppStorage("cuadra.private") private var privateMode = false
    @State private var show = false
    var body: some View {
        if !store.accounts.isEmpty || !store.debts.isEmpty || !store.wealth.assets.isEmpty {
            let net = store.netWorthShownBase
            Button { show = true } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack { Text("Patrimonio neto").font(.ui(.headline)).foregroundStyle(theme.ink); Spacer(); Text(moneyText(net)).font(.headline.monospacedDigit()).foregroundStyle(net < 0 ? Color(hex: 0xE05260) : theme.ink).privacy(privateMode); Image(systemName: "chevron.right").font(.ui(.footnote, .semibold)).foregroundStyle(theme.muted).accessibilityHidden(true) }
                    row("Cuentas", store.accountsTotalBase)
                    if !store.wealth.assets.isEmpty { row("Activos", Double(store.wealthBreakdown().assets.totalCents) / 100) }
                    row("Deudas", -store.debtsTotalBase)
                }
                .padding(18).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Abre tu patrimonio")
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $show) { NetWorthView() }
        }
    }
    private func row(_ title: String, _ value: Double) -> some View {
        HStack { Text(LocalizedStringKey(title)).font(.ui(.subheadline)).foregroundStyle(theme.muted); Spacer(); Text((value < 0 ? "−" : "") + moneyText(abs(value))).font(.subheadline.monospacedDigit()).foregroundStyle(theme.ink).privacy(privateMode) }
    }
}

struct CashFlowCard: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) var theme
    private struct Point: Identifiable { let month: String; let kind: String; let value: Double; var id: String { month + kind } }
    private var points: [Point] {
        let totals = Aggregates.monthlyTotals(store.transactions) { store.converted($0, from: $1) }
        var out: [Point] = []
        for back in (0..<6).reversed() {
            guard let date = Calendar.current.date(byAdding: .month, value: -back, to: Date()) else { continue }
            let label = date.formatted(.dateTime.month(.abbreviated).locale(AppLanguage.current.locale))
            let entry = totals[Fmt.month.string(from: date)] ?? Aggregates.Totals()
            out.append(Point(month: label, kind: "Entró", value: entry.income))
            out.append(Point(month: label, kind: "Salió", value: entry.spent))
        }
        return out
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Entradas y salidas, 6 meses").font(.ui(.headline)).foregroundStyle(theme.ink)
            if store.transactions.isEmpty {
                Text("Registra movimientos para ver tu flujo mensual.").foregroundStyle(theme.muted)
            } else {
                Chart(points) { point in
                    BarMark(x: .value("Mes", point.month), y: .value("Monto", point.value))
                        .foregroundStyle(by: .value("Tipo", point.kind))
                        .position(by: .value("Tipo", point.kind))
                }
                .chartForegroundStyleScale(["Entró": Color(hex: 0x2F9E6E), "Salió": theme.orange])
                .chartYAxis { AxisMarks(position: .leading) { value in AxisGridLine(); AxisValueLabel { if let amount = value.as(Double.self) { Text(amount.formatted(.number.notation(.compactName))) } } } }
                .frame(height: 200)
                .accessibilityLabel(trf("Entradas y salidas de los últimos 6 meses. Este mes entró %@ y salió %@.", moneyText(points.suffix(2).first?.value ?? 0), moneyText(points.last?.value ?? 0)))
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
    }
}

struct PayoffSheet: View {
    let debt: Debt
    @Environment(\.dismiss) private var dismiss
    @State private var extra = 0.0
    private var base: PayoffResult? { payoff(balance: debt.balance, apr: debt.apr, monthly: debt.minimum) }
    private var boosted: PayoffResult? { payoff(balance: debt.balance, apr: debt.apr, monthly: debt.minimum + extra) }
    private var step: Double { max(500, (debt.minimum / 2 / 500).rounded() * 500) }
    var body: some View {
        NavigationStack {
            Form {
                Section("Pago extra mensual") {
                    Text(moneyText(extra, currency: debt.currency)).font(.title2.weight(.bold).monospacedDigit())
                    Slider(value: $extra, in: 0...(step * 20), step: step)
                }.listRowBackground(RowGlass())
                Section("Solo pago mínimo (\(moneyText(debt.minimum, currency: debt.currency)))") { outcome(base) }.listRowBackground(RowGlass())
                Section("Con pago extra") {
                    outcome(boosted)
                    if let base, let boosted, extra > 0 {
                        LabeledContent("Ahorras en intereses", value: moneyText(base.interest - boosted.interest, currency: debt.currency))
                        LabeledContent("Terminas antes", value: monthsText(base.months - boosted.months))
                    }
                }.listRowBackground(RowGlass())
            }
            .sheetBackdrop()
            .navigationTitle("Simular pago")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
        }
    }
    @ViewBuilder private func outcome(_ result: PayoffResult?) -> some View {
        if let result {
            LabeledContent("Tiempo para saldar", value: monthsText(result.months))
            LabeledContent("Intereses totales", value: moneyText(result.interest, currency: debt.currency))
        } else {
            Text("El pago no cubre los intereses mensuales. La deuda no baja.").foregroundStyle(.secondary)
        }
    }
}
