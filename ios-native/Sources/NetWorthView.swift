import SwiftUI
import Charts

/// Net worth: accounts and assets less debts, a monthly line, and the assets you keep by hand.
struct NetWorthView: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cuadra.private") private var privateMode = false
    @State private var span: NetWorth.Span = .m12
    @State private var adding = false
    @State private var openId: AssetRef?

    private struct AssetRef: Identifiable { let id: String }
    private func money(_ cents: Int) -> String { moneyText(Double(cents) / 100) }
    private var hasAnything: Bool { !store.accounts.isEmpty || !store.debts.isEmpty || !store.wealth.assets.isEmpty }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if hasAnything { content } else {
                        EmptyState(icon: "chart.line.uptrend.xyaxis", title: "Patrimonio", message: "Agrega un activo para ver tu patrimonio completo.", action: "Agregar activo") { adding = true }
                    }
                }.padding(16)
            }
            .background(AuroraBackground())
            .navigationTitle("Patrimonio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Listo") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { Button { adding = true } label: { Label("Agregar activo", systemImage: "plus") } }
            }
            .sheet(isPresented: $adding) { AssetSheet() }
            .sheet(item: $openId) { AssetDetailSheet(assetId: $0.id) }
        }
    }

    @ViewBuilder private var content: some View {
        let b = store.wealthBreakdown()
        let timeline = store.wealthTimeline()
        let shown = NetWorth.window(timeline, span, today: Store.today())
        header(b, NetWorth.change(timeline, today: Store.today()))
        if !b.assets.notIncluded.isEmpty {
            Label(trf("No se incluyen activos en %@ porque falta la tasa de cambio. Agrégala en Moneda y tasas.", b.assets.notIncluded.joined(separator: ", ")), systemImage: "exclamationmark.triangle.fill")
                .font(.ui(.footnote, .semibold)).foregroundStyle(theme.warnText).frame(maxWidth: .infinity, alignment: .leading)
                .padding(14).noticeCard(14)
        }
        timelineCard(shown)
        if let change = NetWorth.change(timeline, today: Store.today()), change.cents != 0 {
            explanationCard(change.cents, month: Store.today().prefix(7).description)
        }
        breakdownCard(b)
        assetsCard
        Text("Los valores de tus activos los escribes tú. Cuadra no consulta precios de mercado.").font(.ui(.footnote)).foregroundStyle(theme.muted)
    }

    // MARK: Header

    private func header(_ b: NetWorth.Breakdown, _ change: NetWorth.Change?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Patrimonio neto").font(.ui(.subheadline, .semibold)).foregroundStyle(theme.muted)
            Text(money(b.totalCents)).font(.sora(size: 38)).monospacedDigit().foregroundStyle(b.totalCents < 0 ? theme.warnText : theme.ink)
                .lineLimit(1).minimumScaleFactor(0.5).privacy(privateMode)
            if let change { Text(changeText(change)).font(.ui(.subheadline)).foregroundStyle(change.cents >= 0 ? theme.incomeText : theme.warnText).fixedSize(horizontal: false, vertical: true).privacy(privateMode) }
            else { Text("El cambio frente al mes pasado aparece cuando haya dos meses registrados.").font(.ui(.footnote)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).glassCard(20)
        .accessibilityElement(children: .combine)
    }

    private func changeText(_ c: NetWorth.Change) -> String {
        if c.cents == 0 { return tr("Sin cambio frente al mes pasado") }
        let amount = money(abs(c.cents))
        let percent = c.percentTenths.map { " (" + netWorthPercentText($0) + ")" } ?? ""
        return trf(c.cents > 0 ? "Subió %@ frente al mes pasado" : "Bajó %@ frente al mes pasado", amount + percent)
    }

    // MARK: Chart

    private func chartDate(_ point: NetWorth.TimelinePoint) -> Date { Fmt.day.date(from: point.date) ?? Date() }

    private func timelineCard(_ points: [NetWorth.TimelinePoint]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Historial").font(.ui(.headline)).foregroundStyle(theme.ink)
            Picker("Periodo", selection: $span) { ForEach(NetWorth.Span.allCases) { Text(LocalizedStringKey($0.title)).tag($0) } }.pickerStyle(.segmented)
            if points.count < 2 {
                Text("Tu patrimonio se guarda una vez al mes cuando abres la app. La gráfica aparece desde el segundo mes.").font(.ui(.subheadline)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
            } else {
                let summary = summaryText(points)
                Chart {
                    ForEach(points.filter { !$0.assetsOnly }) { p in
                        LineMark(x: .value("Fecha", chartDate(p)), y: .value("Patrimonio", Double(p.totalCents) / 100), series: .value("Serie", "total")).foregroundStyle(theme.accent)
                        PointMark(x: .value("Fecha", chartDate(p)), y: .value("Patrimonio", Double(p.totalCents) / 100)).foregroundStyle(theme.accent).symbolSize(points.count > 24 ? 8 : 32)
                    }
                    ForEach(points.filter(\.assetsOnly)) { p in
                        LineMark(x: .value("Fecha", chartDate(p)), y: .value("Solo activos", Double(p.totalCents) / 100), series: .value("Serie", "assets")).foregroundStyle(theme.muted).lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 3]))
                    }
                    RuleMark(y: .value("Cero", 0)).lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3])).foregroundStyle(theme.muted.opacity(0.5))
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXScale(range: .plotDimension(padding: 8))
                .chartYAxis { AxisMarks(position: .leading) { value in AxisGridLine(); AxisValueLabel { if let amount = value.as(Double.self) { Text(amount.formatted(.number.notation(.compactName))) } } } }
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisGridLine(); AxisValueLabel(format: points.count > 12 ? .dateTime.month(.abbreviated).year(.twoDigits).locale(AppLanguage.current.locale) : .dateTime.month(.abbreviated).locale(AppLanguage.current.locale)) } }
                .frame(height: 220)
                .privacy(privateMode, radius: 8)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Gráfica del patrimonio")
                .accessibilityValue(summary)
                Text(summary).font(.ui(.footnote)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true).privacy(privateMode)
                if points.contains(where: \.assetsOnly) {
                    Text("La línea punteada muestra solo tus activos, antes del primer registro completo.").font(.ui(.footnote)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
    }

    private func summaryText(_ points: [NetWorth.TimelinePoint]) -> String {
        guard privateMode == false else { return tr("Los montos están ocultos.") }
        guard let first = points.first, let last = points.last else { return "" }
        return trf("De %@ a %@, tu patrimonio pasó de %@ a %@.", netWorthDayLabel(first.date), netWorthDayLabel(last.date), money(first.totalCents), money(last.totalCents))
    }

    private func explanationCard(_ delta: Int, month: String) -> some View {
        let reasons = NetWorthExplanation.make(month: month, deltaCents: delta, transactions: store.transactions, payments: store.debtPayments, assets: store.wealth.assets, valuations: store.wealth.valuations) { Cents.clamped(store.converted(Double($0) / 100, from: $1) * 100) }
        return VStack(alignment: .leading, spacing: 10) {
            Text("Por qué cambió").font(.ui(.headline)).foregroundStyle(theme.ink)
            Text("Desglose de los movimientos registrados frente al mes pasado.").font(.ui(.caption)).foregroundStyle(theme.muted)
            ForEach(reasons) { reason in
                HStack(spacing: 10) {
                    Image(systemName: reasonIcon(reason.id))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(reason.cents >= 0 ? theme.incomeText : theme.warnText)
                        .frame(width: 30, height: 30)
                        .background((reason.cents >= 0 ? theme.incomeText : theme.warnText).opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .accessibilityHidden(true)
                    Text(LocalizedStringKey(reason.title)).foregroundStyle(theme.ink)
                    Spacer(minLength: 8)
                    Text((reason.cents >= 0 ? "+" : "−") + money(abs(reason.cents)))
                        .monospacedDigit()
                        .foregroundStyle(reason.cents >= 0 ? theme.incomeText : theme.warnText)
                        .privacy(privateMode)
                }
                .frame(minHeight: 44)
            }
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(theme.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(theme.line, lineWidth: 0.75)).accessibilityElement(children: .combine)
    }

    private func reasonIcon(_ id: String) -> String {
        switch id {
        case "income": return "arrow.down.left"
        case "spending": return "cart"
        case "debt": return "creditcard"
        case "assets": return "chart.line.uptrend.xyaxis"
        default: return "arrow.left.arrow.right"
        }
    }

    // MARK: Breakdown

    private func breakdownCard(_ b: NetWorth.Breakdown) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Desglose").font(.ui(.headline)).foregroundStyle(theme.ink)
            line("Cuentas", money(b.accountsCents))
            ForEach(b.assets.byKind, id: \.kind) { entry in line(entry.kind.title, money(entry.cents)) }
            line("Deudas", b.debtsCents == 0 ? money(0) : "−" + money(abs(b.debtsCents)))
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
    }

    private func line(_ title: String, _ value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack { Text(LocalizedStringKey(title)).foregroundStyle(theme.muted); Spacer(minLength: 8); Text(value).monospacedDigit().foregroundStyle(theme.ink).privacy(privateMode) }
            VStack(alignment: .leading, spacing: 2) { Text(LocalizedStringKey(title)).foregroundStyle(theme.muted); Text(value).monospacedDigit().foregroundStyle(theme.ink).privacy(privateMode) }
        }
        .font(.ui(.subheadline))
        .accessibilityElement(children: .combine)
    }

    // MARK: Assets

    private var assetsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Activos").font(.ui(.headline)).foregroundStyle(theme.ink)
            if store.wealth.assets.isEmpty {
                Text("Agrega inversiones, propiedades, un vehículo u otros bienes para incluirlos en tu patrimonio.").font(.ui(.subheadline)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(store.wealth.assets) { asset in assetRow(asset) }
            Button { adding = true } label: {
                Label("Agregar activo", systemImage: "plus.circle.fill").font(.ui(.subheadline, .semibold)).frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.plain).foregroundStyle(theme.accent)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
    }

    private func assetRow(_ asset: Asset) -> some View {
        let latest = NetWorth.latestValuation(of: asset.id, in: store.wealth.valuations)
        let gain = NetWorth.gain(of: asset, store.wealth.valuations)
        return Button { openId = AssetRef(id: asset.id) } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: asset.kind.icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(theme.accent)
                    .frame(width: 40, height: 40).background(theme.raised).clipShape(Circle()).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(asset.name).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink).fixedSize(horizontal: false, vertical: true)
                    Text(latest.map { trf("%@, actualizado el %@", tr(asset.kind.title), netWorthDayLabel($0.date)) } ?? tr("Sin valor registrado")).font(.ui(.caption)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
                    if let gain {
                        let up = gain.gainCents >= 0
                        let amount = moneyText(Double(abs(gain.gainCents)) / 100, currency: asset.currency)
                        Text(gain.percentTenths.map { trf(up ? "Ganancia de %@ (%@)" : "Pérdida de %@ (%@)", amount, netWorthPercentText($0)) } ?? trf(up ? "Ganancia de %@" : "Pérdida de %@", amount))
                            .font(.ui(.caption, .semibold)).foregroundStyle(up ? theme.incomeText : theme.warnText).fixedSize(horizontal: false, vertical: true).privacy(privateMode)
                    }
                }
                Spacer(minLength: 8)
                if let latest { Text(moneyText(Double(latest.valueCents) / 100, currency: asset.currency)).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(theme.ink).privacy(privateMode) }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Abre el activo para actualizar su valor")
    }
}
