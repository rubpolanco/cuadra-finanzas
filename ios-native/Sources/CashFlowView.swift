import SwiftUI
import Charts

private func cashDate(_ date: Date, weekday: Bool = false) -> String {
    let locale = AppLanguage.current.locale
    return weekday ? date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(locale)) : date.formatted(.dateTime.day().month(.abbreviated).locale(locale))
}

enum CashFlowEventFilter: String, CaseIterable, Identifiable {
    case all, income, outflow, estimated
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: return "Todos"
        case .income: return "Entradas"
        case .outflow: return "Salidas"
        case .estimated: return "Estimados"
        }
    }
    func matches(_ event: CashFlowForecast.Event) -> Bool {
        switch self {
        case .all: return true
        case .income: return event.cents > 0
        case .outflow: return event.cents < 0
        case .estimated: return event.isEstimate
        }
    }
}

/// Home card: where the balance is heading this month. Tap opens the full forecast.
struct ForecastCard: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @AppStorage("cuadra.private") private var privateMode = false
    @State private var show = false

    var body: some View {
        let out = CashFlowPlan.current(store: store)
        if out.hasData {
            let r = out.result
            Button { show = true } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Flujo de caja").font(.ui(.headline)).foregroundStyle(theme.ink)
                        Spacer()
                        Image(systemName: "chevron.right").font(.ui(.footnote, .semibold)).foregroundStyle(theme.muted).accessibilityHidden(true)
                    }
                    AdaptiveTiles {
                        stat("Saldo a fin de mes", moneyText(Double(r.monthEndCents) / 100), warn: r.monthEndCents < 0)
                        stat("Más bajo previsto", moneyText(Double(r.lowestCents) / 100), warn: r.lowestCents < 0)
                    }
                    if let low = r.firstLowDate {
                        Label(trf("Baja del límite el %@", cashDate(low)), systemImage: "exclamationmark.triangle.fill").font(.ui(.footnote, .semibold)).foregroundStyle(theme.warnText)
                    } else {
                        Text("Sin saldo bajo en los próximos 90 días").font(.ui(.footnote)).foregroundStyle(theme.muted)
                    }
                }
                .padding(18).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Abre el pronóstico")
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $show) { CashFlowView() }
        }
    }

    private func stat(_ title: String, _ value: String, warn: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(LocalizedStringKey(title)).font(.ui(.caption)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
            Text(value.replacingOccurrences(of: " ", with: "\u{00A0}"))
                .font(.ui(.subheadline, .semibold))
                .monospacedDigit()
                .foregroundStyle(warn ? theme.warnText : theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .privacy(privateMode)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(theme.raised).clipShape(RoundedRectangle(cornerRadius: 12))
    }
}


/// Side by side tiles that stack when the amounts no longer fit on one line (large Dynamic Type).
struct AdaptiveTiles<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { content() }
            VStack(spacing: 12) { content() }
        }
    }
}

struct CashFlowView: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cuadra.private") private var privateMode = false
    @AppStorage(CashFlowSettings.notifyKey) private var notifyOn = false
    @State private var ninety = false
    @State private var overrides = CashFlowSettings.overrides()
    @State private var lowText = CashFlowSettings.lowFieldText()
    @State private var eventFilter: CashFlowEventFilter = .all
    @Environment(\.dynamicTypeSize) private var typeSize

    private var lowCents: Int { Cents.from(Double(lowText.replacingOccurrences(of: ",", with: ".")) ?? 0) }
    private func money(_ cents: Int) -> String { moneyText(Double(cents) / 100) }

    var body: some View {
        let out = CashFlowPlan.current(store: store, overrides: overrides, lowBalanceCents: max(0, lowCents))
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !out.hasData {
                        EmptyState(icon: "chart.line.uptrend.xyaxis", title: "Aún no hay nada que proyectar", message: "Agrega cuentas y pagos recurrentes para ver cómo se mueve tu saldo.")
                    } else {
                        content(out)
                    }
                    settings(out)
                }.padding(16)
            }
            .background(AuroraBackground())
            .navigationTitle("Flujo de caja")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Listo") { dismiss() } } }
            .onChange(of: lowText) { _, _ in CashFlowSettings.setLowBalanceCents(lowCents); Task { await CashFlowNotice.refresh(store: store) } }
            .onChange(of: overrides) { _, _ in Task { await CashFlowNotice.refresh(store: store) } }
        }
    }

    @ViewBuilder private func content(_ out: CashFlowPlan.Output) -> some View {
        let r = out.result
        let calendar = Calendar.current
        let monthLast = calendar.dateInterval(of: .month, for: Date()).flatMap { calendar.date(byAdding: .day, value: -1, to: $0.end) } ?? Date()
        let shownDays = ninety ? r.days : r.days.filter { $0.date <= monthLast }
        let shownEnd = shownDays.last?.date ?? Date()
        let events = r.events.filter { $0.date <= shownEnd }
        // Lowest inside the visible range, so the tile, sentence and dot match the chart. The 90 day engine value still drives notifications.
        let low = CashFlowForecast.lowest(in: shownDays, through: shownEnd) ?? CashFlowForecast.Day(date: r.days.first?.date ?? Date(), balanceCents: r.startCents)
        Picker("Periodo", selection: $ninety) { Text("Este mes").tag(false); Text("90 días").tag(true) }.pickerStyle(.segmented)
        CashFlowCommandCenter(snapshot: CashFlowCommandSnapshot.make(events: events, days: shownDays, from: r.days.first?.date ?? Date()), privateMode: privateMode)
        confidence(r, events: events)
        warnings(r)
        chart(shownDays, r, low: low)
        AdaptiveTiles {
            tile("Saldo hoy", money(r.startCents), warn: r.startCents < 0)
            tile("Saldo al final", money(shownDays.last?.balanceCents ?? r.startCents), warn: (shownDays.last?.balanceCents ?? 0) < 0)
        }
        tile("Saldo más bajo", money(low.balanceCents), detail: trf("el %@", cashDate(low.date)), warn: low.balanceCents < 0)
        drivers(r, events: events, days: shownDays.count - 1)
        eventFilterMenu
        eventList(events.filter(eventFilter.matches), total: events.count)
        if let reserved = store.paycheckReserved() {
            Text(trf("Reservado de tu pago hasta el %@: %@. Cuadra no paga por ti.", cashDate(reserved.until), money(reserved.cents))).font(.ui(.footnote)).foregroundStyle(theme.muted).privacy(privateMode)
        }
        Text("Es una estimación hecha con tus propios datos, no con datos del banco.").font(.ui(.footnote)).foregroundStyle(theme.muted)
    }

    private var eventFilterMenu: some View {
        Menu {
            ForEach(CashFlowEventFilter.allCases) { filter in
                Button { eventFilter = filter } label: {
                    if filter == eventFilter { Label(LocalizedStringKey(filter.title), systemImage: "checkmark") }
                    else { Text(LocalizedStringKey(filter.title)) }
                }
            }
        } label: {
            Label(trf("Movimientos: %@", tr(eventFilter.title)), systemImage: "line.3.horizontal.decrease.circle")
                .font(.ui(.subheadline, .semibold)).foregroundStyle(theme.accent)
        }
        .accessibilityLabel("Filtrar movimientos")
    }

    private func confidence(_ result: CashFlowForecast.Result, events: [CashFlowForecast.Event]) -> some View {
        let scheduled = events.filter { !$0.isEstimate }.count
        let estimated = events.filter(\.isEstimate).count + (result.paceCentsPerDay > 0 ? 1 : 0)
        return VStack(alignment: .leading, spacing: 8) {
            Text("Confianza del pronóstico").font(.ui(.headline)).foregroundStyle(theme.ink)
            Label("Confirmado: saldo actual de tus cuentas", systemImage: "checkmark.circle.fill").foregroundStyle(theme.incomeText)
            Label(trf("Programado: %lld movimientos", scheduled), systemImage: "calendar.badge.clock").foregroundStyle(theme.accent)
            Label(trf("Estimado: %lld elementos", estimated), systemImage: "chart.line.uptrend.xyaxis").foregroundStyle(theme.orange)
            if result.skipped.isEmpty == false {
                Label(trf("Faltante: falta una tasa para %@", result.skipped.joined(separator: ", ")), systemImage: "questionmark.circle.fill").foregroundStyle(theme.warnText)
            }
            Divider().overlay(theme.line)
            Text("Por qué cambió").font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
            if result.paceCentsPerDay > 0 {
                Text(trf("Incluye gasto variable estimado de %@ por día.", moneyText(Double(result.paceCentsPerDay) / 100))).foregroundStyle(theme.muted)
            } else if scheduled == 0 && result.skipped.isEmpty {
                Text("No hay movimientos futuros confirmados para mover la línea.").foregroundStyle(theme.muted)
            }
            if !result.skipped.isEmpty {
                Text("La proyección no incluye cuentas o pagos sin tipo de cambio.").foregroundStyle(theme.warnText)
            }
        }
        .font(.ui(.caption, .semibold))
        .fixedSize(horizontal: false, vertical: true)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.raised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(theme.line, lineWidth: 0.75))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func warnings(_ r: CashFlowForecast.Result) -> some View {
        if let low = r.firstLowDate, lowCents > 0 {
            banner(trf("Tu saldo previsto baja de %@ el %@.", money(lowCents), cashDate(low)))
        }
        if let neg = r.firstNegativeDate {
            banner(trf("Tu saldo previsto baja de cero el %@.", cashDate(neg)))
        }
    }

    private func banner(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle.fill").font(.ui(.subheadline, .semibold)).foregroundStyle(theme.warnText)
            .padding(14).frame(maxWidth: .infinity, alignment: .leading).noticeCard(14)
            .privacy(privateMode).accessibilityElement(children: .combine)
    }

    private func chart(_ days: [CashFlowForecast.Day], _ r: CashFlowForecast.Result, low: CashFlowForecast.Day) -> some View {
        let summary = privateMode ? tr("Los montos están ocultos.") : trf("Saldo previsto: hoy %@, el más bajo %@ el %@, al final %@.", money(r.startCents), money(low.balanceCents), cashDate(low.date), money(days.last?.balanceCents ?? r.startCents))
        return VStack(alignment: .leading, spacing: 8) {
            Chart {
                ForEach(days, id: \.date) { day in
                    AreaMark(x: .value("Día", day.date, unit: .day), y: .value("Saldo", Double(day.balanceCents) / 100)).foregroundStyle(theme.accent.opacity(0.12))
                    LineMark(x: .value("Día", day.date, unit: .day), y: .value("Saldo", Double(day.balanceCents) / 100)).foregroundStyle(theme.accent).interpolationMethod(.stepEnd)
                }
                RuleMark(y: .value("Cero", 0)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3])).foregroundStyle(theme.muted)
                PointMark(x: .value("Día", low.date, unit: .day), y: .value("Saldo", Double(low.balanceCents) / 100)).foregroundStyle(low.balanceCents < 0 ? theme.warnText : theme.orange).symbolSize(70)
            }
            .chartYAxis { AxisMarks(position: .leading) { value in AxisGridLine(); AxisValueLabel { if let amount = value.as(Double.self) { Text(amount.formatted(.number.notation(.compactName))) } } } }
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: typeSize.isAccessibilitySize ? 2 : (typeSize >= .xxLarge ? 3 : 4))) { _ in AxisGridLine(); AxisValueLabel(format: .dateTime.day().month(.abbreviated).locale(AppLanguage.current.locale)) } }
            .frame(height: 220)
            .privacy(privateMode, radius: 8)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Gráfica del saldo previsto")
            .accessibilityValue(summary)
            Text(summary).font(.ui(.footnote)).foregroundStyle(theme.muted).privacy(privateMode)
        }
        .padding(16).glassCard(16)
    }

    private func tile(_ title: String, _ value: String, detail: String? = nil, warn: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(LocalizedStringKey(title)).font(.ui(.caption)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
            // Non-breaking space keeps the currency symbol and the figure together when the tile is narrow.
            Text(value.replacingOccurrences(of: " ", with: "\u{00A0}")).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(warn ? theme.warnText : theme.ink).lineLimit(nil).fixedSize(horizontal: false, vertical: true).privacy(privateMode)
            if let detail { Text(detail).font(.ui(.caption)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).glassCard(14)
        .accessibilityElement(children: .combine)
    }

    private func drivers(_ r: CashFlowForecast.Result, events: [CashFlowForecast.Event], days: Int) -> some View {
        let income = events.filter { $0.cents > 0 }.reduce(0) { $0 + $1.cents }
        let fixed = -events.filter { $0.cents < 0 && $0.kind != .goal }.reduce(0) { $0 + $1.cents }
        let goals = -events.filter { $0.kind == .goal }.reduce(0) { $0 + $1.cents }
        return VStack(alignment: .leading, spacing: 10) {
            Text("Qué mueve la línea").font(.ui(.headline)).foregroundStyle(theme.ink)
            driverRow("Entradas conocidas", "+" + money(income))
            driverRow("Pagos conocidos", "−" + money(fixed))
            if goals > 0 { driverRow("Aporte pendiente a metas", "−" + money(goals)) }
            driverRow("Gasto variable estimado", r.paceCentsPerDay > 0 ? "−" + money(r.paceCentsPerDay * max(0, days)) : money(0))
            Text(r.paceCentsPerDay > 0 ? trf("El gasto variable es un estimado de %@ por día, según los últimos 60 días sin contar pagos recurrentes.", money(r.paceCentsPerDay)) : tr("Aún no hay suficientes gastos para estimar tu gasto variable, así que no se incluye."))
                .font(.ui(.footnote)).foregroundStyle(theme.muted).privacy(privateMode)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
    }

    private func driverRow(_ label: String, _ value: String) -> some View {
        HStack { Text(LocalizedStringKey(label)).font(.ui(.subheadline)).foregroundStyle(theme.ink); Spacer(); Text(value).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(theme.ink).privacy(privateMode) }
            .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func eventList(_ events: [CashFlowForecast.Event], total: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Próximos movimientos").font(.ui(.headline)).foregroundStyle(theme.ink)
            if events.isEmpty {
                Text("No hay pagos ni entradas previstos en este periodo.").font(.ui(.subheadline)).foregroundStyle(theme.muted)
            }
            ForEach(Array(events.prefix(40))) { event in
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(event.kind == .goal ? tr(event.title) : event.title).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                        Text(cashDate(event.date, weekday: true) + (event.isEstimate ? " · " + tr("Estimado") : "")).font(.ui(.caption)).foregroundStyle(theme.muted)
                    }
                    Spacer(minLength: 8)
                    Text((event.cents > 0 ? "+" : "−") + money(abs(event.cents))).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(event.cents > 0 ? theme.incomeText : theme.ink).privacy(privateMode)
                }
                .accessibilityElement(children: .combine)
            }
            if total > events.count { Text(trf("Mostrando %lld de %lld movimientos.", events.count, total)).font(.ui(.footnote)).foregroundStyle(theme.muted) }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
    }

    private func settings(_ out: CashFlowPlan.Output) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Ajustes del pronóstico").font(.ui(.headline)).foregroundStyle(theme.ink)
            if !out.result.skipped.isEmpty {
                Text(trf("Sin tipo de cambio, no incluidos: %@.", out.result.skipped.joined(separator: ", "))).font(.ui(.footnote)).foregroundStyle(theme.warnText)
            }
            if store.accounts.isEmpty {
                Text("Agrega una cuenta para elegir cuáles cuentan.").font(.ui(.subheadline)).foregroundStyle(theme.muted)
            }
            ForEach(store.accounts) { account in
                Toggle(isOn: Binding(get: { CashFlowSettings.isCounted(account, overrides: overrides) }, set: { on in
                    CashFlowSettings.setCounted(on, account: account)
                    overrides = CashFlowSettings.overrides()
                })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(account.name).font(.ui(.subheadline)).foregroundStyle(theme.ink)
                        if out.missingRate.contains(where: { $0.id == account.id }) {
                            Text("Sin tipo de cambio, no incluida").font(.ui(.caption)).foregroundStyle(theme.warnText)
                        } else {
                            Text(account.currency).font(.ui(.caption)).foregroundStyle(theme.muted)
                        }
                    }
                }
            }
            HStack {
                Text("Avisar si el saldo baja de").font(.ui(.subheadline)).foregroundStyle(theme.ink)
                Spacer()
                TextField("0", text: $lowText).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 120).font(.ui(.subheadline, .semibold)).privacy(privateMode)
                    .accessibilityLabel("Límite de saldo bajo")
            }
            Toggle(isOn: $notifyOn) { Text("Avisarme del saldo bajo previsto").font(.ui(.subheadline)).foregroundStyle(theme.ink) }
                .onChange(of: notifyOn) { _, on in Task { await CashFlowNotice.toggle(on, store: store) } }
            Text("Las cuentas de ahorro, inversión y tarjetas no cuentan a menos que las actives. Estos ajustes se guardan solo en este iPhone.").font(.ui(.footnote)).foregroundStyle(theme.muted)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
    }
}
