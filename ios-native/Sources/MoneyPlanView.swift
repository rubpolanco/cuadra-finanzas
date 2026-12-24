import SwiftUI

/// Compact Home entry point for the full Plan surface.
struct MoneyPlanCard: View {
    @EnvironmentObject private var store: Store
    @Environment(\.cuadraTheme) private var theme
    @State private var show = false

    var body: some View {
        let output = CashFlowPlan.current(store: store)
        if output.hasData {
            Button { show = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: "point.3.connected.trianglepath.dotted")
                        .font(.title3.weight(.semibold)).foregroundStyle(theme.accent)
                        .frame(width: 42, height: 42).background(theme.accent.opacity(0.12), in: Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Plan de dinero").font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                        Text(output.result.firstNegativeDate == nil ? "Todo lo importante, en una ruta." : "Hay una fecha que merece atención.")
                            .font(.ui(.caption)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").font(.ui(.footnote, .semibold)).foregroundStyle(theme.muted)
                }
                .padding(14).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $show) { MoneyPlanView() }
        }
    }
}

/// Cuadra Plan is a decision surface over existing forecast, paycheck, debt and goal data.
/// It does not create a second source of truth or persist a new planning format.
struct MoneyPlanView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage("cuadra.private") private var privateMode = false
    @State private var showCashFlow = false
    @State private var showPaycheck = false
    @State private var showDebtPlan = false
    @State private var showGoals = false

    private var output: CashFlowPlan.Output { CashFlowPlan.current(store: store) }
    private var forecast: CashFlowForecast.Result { output.result }
    private var nextEvents: ArraySlice<CashFlowForecast.Event> { forecast.events.prefix(3) }
    private func money(_ cents: Int) -> String { moneyText(Double(cents) / 100) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if output.hasData {
                        routeHeader
                        routeCard
                        priorityCard
                        nextCard
                        actionRow
                        signalCard
                    } else {
                        EmptyState(icon: "point.3.connected.trianglepath.dotted", title: "Aún no hay un plan", message: "Agrega una cuenta, un pago o una meta para ver qué pasa después.")
                            .padding(.top, 28)
                    }
                }
                .padding(16)
            }
            .background(AuroraBackground())
            .navigationTitle("Plan de dinero")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
            .sheet(isPresented: $showCashFlow) { CashFlowView() }
            .sheet(isPresented: $showPaycheck) { PaycheckPlanView() }
            .sheet(isPresented: $showDebtPlan) { PayoffPlanView() }
            .sheet(isPresented: $showGoals) { GoalsView() }
        }
    }

    private var routeHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Tu ruta financiera").font(.ui(.title2, .bold)).foregroundStyle(.white)
            Text(forecast.firstNegativeDate == nil ? "Lo que tienes y lo que viene, en una sola vista." : "Hay una fecha que necesita atención antes de seguir.")
                .font(.ui(.subheadline)).foregroundStyle(Color.white.opacity(0.78)).fixedSize(horizontal: false, vertical: true)
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading).heroSurface(24)
        .accessibilityElement(children: .combine)
    }

    private var routeCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Cómo termina el mes", systemImage: "chart.line.uptrend.xyaxis").font(.ui(.headline)).foregroundStyle(theme.ink)
                Spacer()
                Text(forecast.firstNegativeDate == nil ? "En ruta" : "Revisar").font(.ui(.caption, .semibold)).foregroundStyle(forecast.firstNegativeDate == nil ? theme.incomeText : theme.warnText)
            }
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 12) {
                    metric("Saldo previsto", money(forecast.monthEndCents), warn: forecast.monthEndCents < 0)
                    metric("Punto más bajo", money(forecast.lowestCents), warn: forecast.lowestCents < 0)
                }
            } else {
                HStack(spacing: 12) {
                    metric("Saldo previsto", money(forecast.monthEndCents), warn: forecast.monthEndCents < 0)
                    metric("Punto más bajo", money(forecast.lowestCents), warn: forecast.lowestCents < 0)
                }
            }
            if let date = forecast.firstNegativeDate {
                Label(trf("Baja de cero el %@", date.formatted(.dateTime.day().month(.abbreviated).locale(AppLanguage.current.locale))), systemImage: "exclamationmark.triangle.fill")
                    .font(.ui(.footnote, .semibold)).foregroundStyle(theme.warnText)
            } else if let date = forecast.firstLowDate {
                Label(trf("Baja de tu límite el %@", date.formatted(.dateTime.day().month(.abbreviated).locale(AppLanguage.current.locale))), systemImage: "exclamationmark.circle.fill")
                    .font(.ui(.footnote, .semibold)).foregroundStyle(theme.orange)
            } else {
                Text("No hay una alerta en el periodo proyectado.").font(.ui(.footnote)).foregroundStyle(theme.muted)
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).glassCard(18)
        .accessibilityElement(children: .combine)
    }

    private var nextCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Lo siguiente").font(.ui(.headline)).foregroundStyle(theme.ink)
            if nextEvents.isEmpty {
                Text("No hay movimientos programados todavía.").font(.ui(.subheadline)).foregroundStyle(theme.muted)
            } else {
                ForEach(Array(nextEvents)) { event in
                    HStack(spacing: 12) {
                        Image(systemName: event.cents > 0 ? "arrow.down.left.circle.fill" : "arrow.up.right.circle.fill")
                            .font(.title3).foregroundStyle(event.cents > 0 ? theme.incomeText : theme.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(event.title).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(event.date.formatted(.dateTime.day().month(.abbreviated).locale(AppLanguage.current.locale)) + (event.isEstimate ? " · " + tr("Estimado") : ""))
                                .font(.ui(.caption)).foregroundStyle(theme.muted)
                        }
                        Spacer(minLength: 8)
                        Text((event.cents > 0 ? "+" : "−") + money(abs(event.cents))).font(.ui(.subheadline, .semibold)).monospacedDigit()
                            .foregroundStyle(event.cents > 0 ? theme.incomeText : theme.ink).privacy(privateMode)
                    }
                    .frame(minHeight: 44)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).glassCard(18)
    }

    private var priorityCard: some View {
        let debt = store.debts.filter { $0.currentCents > 0 }.reduce(0.0) { $0 + store.converted(Double($1.currentCents) / 100, from: $1.currency) }
        let openGoals = store.goals.filter { $0.targetCents > $0.currentCents }.count
        let title = forecast.firstNegativeDate == nil ? "Mantén la ruta" : "Protege tu saldo"
        let message = forecast.firstNegativeDate == nil
            ? (debt > 0 ? "Puedes seguir el flujo y priorizar tus deudas activas." : "No hay una alerta inmediata en tu proyección.")
            : "Revisa el primer movimiento que baja tu saldo antes de aumentar aportes o pagos."
        return VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: forecast.firstNegativeDate == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.ui(.headline)).foregroundStyle(forecast.firstNegativeDate == nil ? theme.incomeText : theme.warnText)
            Text(message).font(.ui(.subheadline)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
            AdaptiveTiles {
                planMetric("Deuda activa", moneyText(debt), warn: debt > 0)
                planMetric("Metas abiertas", "\(openGoals)", warn: false)
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).glassCard(18)
        .accessibilityElement(children: .combine)
    }

    private func planMetric(_ title: String, _ value: String, warn: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(LocalizedStringKey(title)).font(.ui(.caption)).foregroundStyle(theme.muted)
            Text(value).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(warn ? theme.orange : theme.ink).privacy(privateMode)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var actionRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Decide qué sigue").font(.ui(.headline)).foregroundStyle(theme.ink)
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 10) {
                    planButton("Flujo", icon: "chart.line.uptrend.xyaxis", tint: theme.accent) { showCashFlow = true }
                    planButton("Tu pago", icon: "banknote.fill", tint: theme.incomeText) { showPaycheck = true }
                    planButton("Deudas", icon: "creditcard.fill", tint: theme.orange) { showDebtPlan = true }
                    planButton("Metas", icon: "target", tint: theme.accent) { showGoals = true }
                }
            } else {
                HStack(spacing: 10) {
                    planButton("Flujo", icon: "chart.line.uptrend.xyaxis", tint: theme.accent) { showCashFlow = true }
                    planButton("Tu pago", icon: "banknote.fill", tint: theme.incomeText) { showPaycheck = true }
                }
                HStack(spacing: 10) {
                    planButton("Deudas", icon: "creditcard.fill", tint: theme.orange) { showDebtPlan = true }
                    planButton("Metas", icon: "target", tint: theme.accent) { showGoals = true }
                }
            }
        }
    }

    private var signalCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Qué está moviendo la ruta", systemImage: "waveform.path.ecg").font(.ui(.headline)).foregroundStyle(theme.ink)
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 10) {
                    signal("Entradas", value: money(forecast.incomeCents), color: theme.incomeText)
                    signal("Pagos", value: money(forecast.paymentsCents), color: theme.orange)
                    signal("Estimado", value: forecast.paceCentsPerDay > 0 ? money(forecast.paceCentsPerDay) + "/día" : "Sin datos", color: theme.muted)
                }
            } else {
                HStack {
                    signal("Entradas", value: money(forecast.incomeCents), color: theme.incomeText)
                    signal("Pagos", value: money(forecast.paymentsCents), color: theme.orange)
                    signal("Estimado", value: forecast.paceCentsPerDay > 0 ? money(forecast.paceCentsPerDay) + "/día" : "Sin datos", color: theme.muted)
                }
            }
            if !forecast.skipped.isEmpty {
                Text(trf("Falta una tasa para: %@", forecast.skipped.joined(separator: ", "))).font(.ui(.footnote)).foregroundStyle(theme.warnText)
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).glassCard(18)
        .accessibilityElement(children: .combine)
    }

    private func metric(_ title: String, _ value: String, warn: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(LocalizedStringKey(title)).font(.ui(.caption)).foregroundStyle(theme.muted)
            Text(value).font(.ui(.title3, .semibold)).monospacedDigit().foregroundStyle(warn ? theme.warnText : theme.ink).privacy(privateMode)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func signal(_ title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(LocalizedStringKey(title)).font(.ui(.caption2)).foregroundStyle(theme.muted)
            Text(value).font(.ui(.caption, .semibold)).monospacedDigit().foregroundStyle(color).privacy(privateMode)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func planButton(_ title: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(LocalizedStringKey(title), systemImage: icon).font(.ui(.subheadline, .semibold)).frame(maxWidth: .infinity, minHeight: 44)
        }
        .tint(tint)
        .glassButton()
        .accessibilityLabel(LocalizedStringKey(title))
    }
}
