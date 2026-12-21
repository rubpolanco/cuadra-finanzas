import SwiftUI
import Charts

private func planMonth(_ date: Date) -> String {
    date.formatted(.dateTime.month(.wide).year().locale(AppLanguage.current.locale))
}

/// Device-local choices for the payoff planner. Not in the backup, not synced.
enum DebtPlanSettings {
    static let extraKey = "cuadra.debtplan.extra"
    static let strategyKey = "cuadra.debtplan.strategy"
    /// Extra monthly payment in base cents. Never negative.
    static func extraCents(_ defaults: UserDefaults = .standard) -> Int { max(0, defaults.integer(forKey: extraKey)) }
    /// What the extra field shows for the saved value. Cents are kept ("10.50"); cutting to whole units made the field disagree with the plan.
    static func extraFieldText(_ defaults: UserDefaults = .standard) -> String {
        let cents = extraCents(defaults)
        return cents == 0 ? "" : QuickAmounts.text(Double(cents) / 100)
    }
    static func strategy(_ defaults: UserDefaults = .standard) -> DebtPlanner.Strategy {
        defaults.string(forKey: strategyKey).flatMap(DebtPlanner.Strategy.init(rawValue:)) ?? .avalanche
    }
}

/// The planner run on the store's debts with the saved choices.
struct DebtPlanData {
    let inputs: [DebtPlanner.DebtInput]
    let skipped: [String]
    let outcome: DebtPlanner.Outcome

    @MainActor static func make(store: Store, extraCents: Int, strategy: DebtPlanner.Strategy) -> DebtPlanData {
        let r = DebtPlanner.inputs(from: store.debts, base: Money.base, rates: Store.rates) { store.converted($0, from: $1) }
        return DebtPlanData(inputs: r.inputs, skipped: r.skipped, outcome: DebtPlanner.outcome(r.inputs, extraCents: extraCents, strategy: strategy))
    }
}

/// Card on the Debts screen: payoff date, interest and what the plan saves. Tap opens the planner.
struct DebtPlanCard: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @AppStorage("cuadra.private") private var privateMode = false
    @State private var show = false

    var body: some View {
        let data = DebtPlanData.make(store: store, extraCents: DebtPlanSettings.extraCents(), strategy: DebtPlanSettings.strategy())
        let plan = data.outcome.plan
        Button { show = true } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Plan de pago").font(.ui(.headline)).foregroundStyle(theme.ink)
                    Spacer()
                    Image(systemName: "chevron.right").font(.ui(.footnote, .semibold)).foregroundStyle(theme.muted).accessibilityHidden(true)
                }
                if data.inputs.isEmpty {
                    Text("Calcula cuándo terminas de pagar y cuánto pagas en intereses.").font(.ui(.footnote)).foregroundStyle(theme.muted)
                } else if plan.neverPaysOff {
                    Label("Con este pago el saldo no baja lo suficiente para saldarse.", systemImage: "exclamationmark.triangle.fill").font(.ui(.footnote, .semibold)).foregroundStyle(theme.warnText)
                } else {
                    HStack(spacing: 12) {
                        stat("Sin deudas en", planMonth(DebtPlanner.payoffDate(months: plan.months, from: Date()) ?? Date()), privacy: false)
                        stat("Intereses", moneyText(Double(plan.totalInterestCents) / 100), privacy: true)
                    }
                    if let saved = data.outcome.interestSavedCents, saved > 0 {
                        Text(trf("Ahorras %@ en intereses frente a pagar solo los mínimos.", moneyText(Double(saved) / 100))).font(.ui(.footnote)).foregroundStyle(theme.muted).privacy(privateMode)
                    }
                }
            }
            .padding(18).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Abre el plan de pago")
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $show) { PayoffPlanView() }
    }

    private func stat(_ title: String, _ value: String, privacy hide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(LocalizedStringKey(title)).font(.ui(.caption)).foregroundStyle(theme.muted)
            Text(value).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.6).privacy(hide && privateMode)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(theme.raised).clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct PayoffPlanView: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cuadra.private") private var privateMode = false
    @AppStorage(DebtPlanSettings.extraKey) private var extraCents = 0
    @AppStorage(DebtPlanSettings.strategyKey) private var strategyRaw = DebtPlanner.Strategy.avalanche.rawValue
    @State private var extraText = DebtPlanSettings.extraFieldText()
    @State private var showLoan = false
    @State private var showSchedule = false

    private var strategy: DebtPlanner.Strategy { DebtPlanner.Strategy(rawValue: strategyRaw) ?? .avalanche }
    private func money(_ cents: Int) -> String { moneyText(Double(cents) / 100) }

    var body: some View {
        let data = DebtPlanData.make(store: store, extraCents: extraCents, strategy: strategy)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if data.inputs.isEmpty {
                        EmptyState(icon: "creditcard", title: "Sin deudas", message: "Cuando agregues una deuda verás aquí su plan de pago. Mientras tanto puedes calcular un préstamo.", action: "Calculadora de préstamos") { showLoan = true }
                        skipped(data)
                    } else {
                        controls(data)
                        skipped(data)
                        results(data)
                    }
                }.padding(16)
            }
            .dismissKeyboardOnScroll()
            .background(AuroraBackground())
            .navigationTitle("Plan de pago")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button { showLoan = true } label: { Label("Calculadora de préstamos", systemImage: "function") } }
                ToolbarItem(placement: .topBarTrailing) { Button("Listo") { dismiss() } }
            }
            .pinnedAction("Listo", enabled: true) { dismiss() }
            .sheet(isPresented: $showLoan) { LoanCalculatorView() }
        }
    }

    // MARK: Inputs

    private func controls(_ data: DebtPlanData) -> some View {
        let totalMin = data.inputs.reduce(0) { $0 + $1.minimumCents }
        let step = max(500.0, (Double(totalMin) / 100 / 2 / 500).rounded() * 500)
        return VStack(alignment: .leading, spacing: 12) {
            Picker("Estrategia", selection: $strategyRaw) {
                Text("Bola de nieve").tag(DebtPlanner.Strategy.snowball.rawValue)
                Text("Avalancha").tag(DebtPlanner.Strategy.avalanche.rawValue)
                Text("Mi orden").tag(DebtPlanner.Strategy.listed.rawValue)
            }.pickerStyle(.segmented)
            Text(LocalizedStringKey(Self.explanation(strategy))).font(.ui(.footnote)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
            Divider()
            HStack(spacing: 10) {
                Text("Pago extra mensual").font(.ui(.subheadline)).foregroundStyle(theme.ink)
                Spacer(minLength: 8)
                TextField("0", text: $extraText).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 110).font(.ui(.subheadline, .semibold)).privacy(privateMode)
                    .accessibilityLabel("Pago extra mensual")
                    .onChange(of: extraText) { _, text in extraCents = max(0, Cents.from(amountValue(text))) }
                Stepper("Ajustar pago extra", value: Binding(get: { Double(extraCents) / 100 }, set: { v in
                    let cents = max(0, Cents.from(v))
                    extraCents = cents
                    extraText = cents == 0 ? "" : (cents % 100 == 0 ? String(cents / 100) : String(format: "%.2f", Double(cents) / 100))
                }), in: 0...1_000_000_000, step: step).labelsHidden()
                    .accessibilityValue(privateMode ? tr("Oculto") : money(extraCents))
            }
            Text(trf("Pagos mínimos: %@ al mes. Con el extra pagas %@ al mes.", money(totalMin), money(totalMin + extraCents))).font(.ui(.footnote)).foregroundStyle(theme.muted).privacy(privateMode)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
    }

    static func explanation(_ s: DebtPlanner.Strategy) -> String {
        switch s {
        case .snowball: return "Empieza por el saldo más pequeño. Al saldar una deuda, su pago pasa a la siguiente."
        case .avalanche: return "Empieza por la tasa más alta. Al saldar una deuda, su pago pasa a la siguiente."
        case .listed: return "Sigue el orden de tu lista de deudas. Al saldar una deuda, su pago pasa a la siguiente."
        }
    }

    @ViewBuilder private func skipped(_ data: DebtPlanData) -> some View {
        if !data.skipped.isEmpty {
            Text(trf("Sin tipo de cambio, no incluidos: %@.", data.skipped.joined(separator: ", "))).font(.ui(.footnote)).foregroundStyle(theme.warnText)
        }
    }

    // MARK: Results

    @ViewBuilder private func results(_ data: DebtPlanData) -> some View {
        let plan = data.outcome.plan
        if plan.neverPaysOff {
            warning(data)
        } else {
            hero(data)
            chart(data)
            debtList(data)
            schedule(data)
        }
        Text("Es una estimación. Los pagos mínimos se mantienen fijos y los intereses se calculan cada mes sobre el saldo.").font(.ui(.footnote)).foregroundStyle(theme.muted)
    }

    private func warning(_ data: DebtPlanData) -> some View {
        let plan = data.outcome.plan
        let names = data.inputs.filter { plan.remainingIds.contains($0.id) }.map(\.name).joined(separator: ", ")
        let text = plan.monthlyPoolCents < plan.firstMonthInterestCents
            ? trf("El pago mensual de %@ no cubre los intereses del primer mes (%@). El saldo no baja.", money(plan.monthlyPoolCents), money(plan.firstMonthInterestCents))
            : tr("Con este pago no se salda en 100 años.")
        return VStack(alignment: .leading, spacing: 8) {
            Label(text, systemImage: "exclamationmark.triangle.fill").font(.ui(.subheadline, .semibold)).foregroundStyle(theme.warnText).privacy(privateMode)
            if !names.isEmpty { Text(trf("No se saldan: %@.", names)).font(.ui(.footnote)).foregroundStyle(theme.muted) }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glass(RoundedRectangle(cornerRadius: 14, style: .continuous), tint: theme.orange.opacity(0.18))
        .accessibilityElement(children: .combine)
    }

    private func hero(_ data: DebtPlanData) -> some View {
        let out = data.outcome, plan = out.plan
        let end = DebtPlanner.payoffDate(months: plan.months, from: Date()) ?? Date()
        return VStack(alignment: .leading, spacing: 12) {
            Text("Sin deudas en").font(.ui(.caption)).foregroundStyle(theme.muted)
            Text(planMonth(end)).font(.sora(size: 28, .bold)).foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.6)
            Text(monthsText(plan.months)).font(.ui(.subheadline)).foregroundStyle(theme.muted)
            HStack(spacing: 12) {
                tile("Intereses totales", money(plan.totalInterestCents))
                tile("Total pagado", money(plan.totalPaidCents))
            }
            if let saved = out.interestSavedCents {
                tile("Ahorro en intereses", money(saved) + (out.monthsSaved.map { $0 > 0 ? " · " + trf("%@ antes", monthsText($0)) : "" } ?? ""))
                Text("Frente a pagar solo los mínimos de cada deuda.").font(.ui(.footnote)).foregroundStyle(theme.muted)
            } else {
                Text("Pagando solo los mínimos de cada deuda no se saldaría en 100 años.").font(.ui(.footnote)).foregroundStyle(theme.muted)
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
    }

    private func tile(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(LocalizedStringKey(title)).font(.ui(.caption)).foregroundStyle(theme.muted)
            Text(value).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(theme.ink).fixedSize(horizontal: false, vertical: true).privacy(privateMode)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).glass(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private struct Point: Identifiable { let id: Int; let date: Date; let value: Double }

    /// At most about 120 points so a 100 year plan still draws quickly; the last month is always kept.
    private func points(_ balances: [Int], through months: Int) -> [Point] {
        let now = Date(), stride = max(1, months / 120)
        let picked = Array(Swift.stride(from: 0, through: min(months, balances.count - 1), by: stride))
        let all = picked.last == min(months, balances.count - 1) ? picked : picked + [min(months, balances.count - 1)]
        return all.map { Point(id: $0, date: DebtPlanner.payoffDate(months: $0, from: now) ?? now, value: Double(balances[$0]) / 100) }
    }

    private func chart(_ data: DebtPlanData) -> some View {
        let out = data.outcome, plan = out.plan
        let mine = points(plan.balanceByMonth, through: plan.months)
        let base = out.baseline.neverPaysOff ? [] : points(out.baseline.balanceByMonth, through: min(out.baseline.months, DebtPlanner.maxMonths))
        let end = DebtPlanner.payoffDate(months: plan.months, from: Date()) ?? Date()
        let summary = privateMode ? tr("Los montos están ocultos.") : trf("Saldo total: hoy %@, en cero en %@.", money(plan.startBalanceCents), planMonth(end))
        return VStack(alignment: .leading, spacing: 8) {
            Text("Saldo mes a mes").font(.ui(.headline)).foregroundStyle(theme.ink)
            Chart {
                ForEach(mine) { p in
                    AreaMark(x: .value("Mes", p.date), y: .value("Saldo", p.value)).foregroundStyle(theme.accent.opacity(0.12))
                    LineMark(x: .value("Mes", p.date), y: .value("Saldo", p.value), series: .value("Serie", "plan")).foregroundStyle(theme.accent)
                }
                ForEach(base) { p in
                    LineMark(x: .value("Mes", p.date), y: .value("Saldo", p.value), series: .value("Serie", "min")).foregroundStyle(theme.muted).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }
            }
            .chartYAxis { AxisMarks(position: .leading) { value in AxisGridLine(); AxisValueLabel { if let amount = value.as(Double.self) { Text(amount.formatted(.number.notation(.compactName))) } } } }
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisGridLine(); AxisValueLabel(format: .dateTime.month(.abbreviated).year().locale(AppLanguage.current.locale)) } }
            .frame(height: 200)
            .privacy(privateMode, radius: 8)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Gráfica del saldo de tus deudas")
            .accessibilityValue(summary)
            if !base.isEmpty {
                HStack(spacing: 14) {
                    legend(theme.accent, "Con este plan", dashed: false)
                    legend(theme.muted, "Solo mínimos", dashed: true)
                }.accessibilityHidden(true)
            }
            Text(summary).font(.ui(.footnote)).foregroundStyle(theme.muted).privacy(privateMode)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
    }

    private func legend(_ color: Color, _ title: String, dashed: Bool) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 1).fill(color).frame(width: 16, height: dashed ? 1.5 : 3)
            Text(LocalizedStringKey(title)).font(.ui(.caption)).foregroundStyle(theme.muted)
        }
    }

    private func debtList(_ data: DebtPlanData) -> some View {
        let plan = data.outcome.plan
        let byId = Dictionary(data.inputs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return VStack(alignment: .leading, spacing: 12) {
            Text("Orden de pago").font(.ui(.headline)).foregroundStyle(theme.ink)
            ForEach(Array(plan.payoffOrder.enumerated()), id: \.element) { index, id in
                if let debt = byId[id], let month = plan.payoffMonth[id] {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("\(index + 1)").font(.ui(.subheadline, .bold)).foregroundStyle(theme.accent).frame(width: 22, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(debt.name).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                            Text(trf("Intereses: %@", money(plan.interestCents(of: id)))).font(.ui(.caption)).foregroundStyle(theme.muted).privacy(privateMode)
                        }
                        Spacer(minLength: 8)
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(planMonth(DebtPlanner.payoffDate(months: month, from: Date()) ?? Date())).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                            Text(monthsText(month)).font(.ui(.caption)).foregroundStyle(theme.muted)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
    }

    private func schedule(_ data: DebtPlanData) -> some View {
        let plan = data.outcome.plan
        let names = Dictionary(data.inputs.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let now = Date()
        return VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(.snappy) { showSchedule.toggle() } } label: {
                HStack {
                    Text("Calendario mes a mes").font(.ui(.headline)).foregroundStyle(theme.ink)
                    Spacer()
                    Image(systemName: showSchedule ? "chevron.up" : "chevron.down").font(.ui(.footnote, .semibold)).foregroundStyle(theme.muted).accessibilityHidden(true)
                }.frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityValue(showSchedule ? tr("Abierto") : tr("Cerrado"))
            if showSchedule {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(plan.monthly, id: \.month) { m in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(planMonth(DebtPlanner.payoffDate(months: m.month, from: now) ?? now)).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                                Spacer(minLength: 8)
                                Text(money(m.paymentCents)).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(theme.ink).privacy(privateMode)
                            }
                            Text(trf("Intereses %@ · Saldo %@", money(m.interestCents), money(m.balanceCents))).font(.ui(.caption)).foregroundStyle(theme.muted).privacy(privateMode)
                            if !m.clearedIds.isEmpty {
                                Text(trf("Se salda: %@", m.clearedIds.compactMap { names[$0] }.joined(separator: ", "))).font(.ui(.caption, .semibold)).foregroundStyle(theme.incomeText)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
    }
}
