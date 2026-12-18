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
    if years == 0 { return "\(rest) \(rest == 1 ? "mes" : "meses")" }
    if rest == 0 { return "\(years) \(years == 1 ? "año" : "años")" }
    return "\(years) a \(rest) m"
}

struct NetWorthCard: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) var theme
    @AppStorage("cuadra.private") private var privateMode = false
    var body: some View {
        if !store.accounts.isEmpty || !store.debts.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack { Text("Patrimonio neto").font(.ui(.headline)).foregroundStyle(theme.ink); Spacer(); Text(moneyText(store.netWorthDOP)).font(.headline.monospacedDigit()).foregroundStyle(store.netWorthDOP < 0 ? Color(hex: 0xE05260) : theme.ink).privacy(privateMode) }
                row("Cuentas", store.accountsTotalDOP)
                row("Deudas", -store.debtsTotalDOP)
            }
            .padding(18).frame(maxWidth: .infinity, alignment: .leading).background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.line))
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
        var totals: [String: (income: Double, spent: Double)] = [:]
        for tx in store.transactions {
            let key = String(tx.occurredOn.prefix(7))
            let value = store.converted(abs(tx.amount), from: tx.currency)
            var entry = totals[key] ?? (0, 0)
            if tx.amount >= 0 { entry.income += value } else { entry.spent += value }
            totals[key] = entry
        }
        var out: [Point] = []
        for back in (0..<6).reversed() {
            guard let date = Calendar.current.date(byAdding: .month, value: -back, to: Date()) else { continue }
            let label = date.formatted(.dateTime.month(.abbreviated).locale(AppLanguage.current.locale))
            let entry = totals[Fmt.month.string(from: date)] ?? (0, 0)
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
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.line))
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
                }
                Section("Solo pago mínimo (\(moneyText(debt.minimum, currency: debt.currency)))") { outcome(base) }
                Section("Con pago extra") {
                    outcome(boosted)
                    if let base, let boosted, extra > 0 {
                        LabeledContent("Ahorras en intereses", value: moneyText(base.interest - boosted.interest, currency: debt.currency))
                        LabeledContent("Terminas antes", value: monthsText(base.months - boosted.months))
                    }
                }
            }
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
