import SwiftUI
import Charts

/// The user's own list of categories to add up as deductible. Kept on this device only.
enum DeductibleCategories {
    static let key = "cuadra.deductibleCategories"
    static func load() -> Set<String> { Set((UserDefaults.standard.stringArray(forKey: key)) ?? []) }
    static func save(_ set: Set<String>) { UserDefaults.standard.set(set.sorted(), forKey: key) }
}

/// A calendar year in the base currency, ready to export.
struct YearSummaryView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cuadra.private") private var privateMode = false
    @State private var year = Calendar(identifier: .gregorian).component(.year, from: Date())
    @State private var deductible = DeductibleCategories.load()
    @State private var started = false

    private var years: [Int] {
        let now = Calendar(identifier: .gregorian).component(.year, from: Date())
        let seen = Set(store.transactions.compactMap { DayMath.parse($0.occurredOn)?.year } + [now])
        return seen.sorted(by: >)
    }
    private var categoryNames: [String] {
        Set(store.transactions.filter { $0.amountCents < 0 }.map(\.category)).sorted { tr($0).localizedCaseInsensitiveCompare(tr($1)) == .orderedAscending }
    }

    var body: some View {
        let data = YearSummary.make(year: year, transactions: store.transactions, deductibleCategories: deductible, convert: ReportRunner.converter(base: Money.base, rates: Store.rates))
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Picker("Año", selection: $year) { ForEach(years, id: \.self) { Text(String($0)).tag($0) } }.pickerStyle(.menu)
                    Text(trf("Resumen del año %lld", year)).font(.sora(size: 22)).foregroundStyle(theme.ink)
                    if data.isEmpty {
                        EmptyState(icon: "calendar.badge.clock", title: "Sin movimientos este año", message: "Cuando anotes gastos e ingresos, aquí verás el año completo.")
                    } else {
                        headline(data)
                        monthsCard(data)
                        if !data.topCategories.isEmpty { listCard("Categorías principales", data.topCategories, translate: true) }
                        if !data.topMerchants.isEmpty { listCard("Comercios principales", data.topMerchants, translate: false) }
                        if !data.biggest.isEmpty { biggestCard(data) }
                        deductibleCard(data)
                        if !data.missingCurrencies.isEmpty {
                            Text(trf("Sin tasa de cambio para %@: %lld movimientos no están incluidos.", data.missingCurrencies.joined(separator: ", "), data.excludedCount))
                                .font(.ui(.footnote)).foregroundStyle(theme.dangerText)
                        }
                    }
                }.padding(16)
            }
            .background(AuroraBackground())
            .navigationTitle("Resumen del año").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
            .safeAreaInset(edge: .bottom, spacing: 0) { ExportBar(document: ReportDocument.make(data), enabled: !data.isEmpty) }
            .onAppear {
                // Open on the latest year that has data when this year is still empty.
                guard !started else { return }
                started = true
                let withData = Set(store.transactions.compactMap { DayMath.parse($0.occurredOn)?.year })
                if !withData.contains(year), let latest = withData.max() { year = latest }
            }
            .onChange(of: deductible) { _, value in DeductibleCategories.save(value) }
        }
    }

    private func headline(_ data: YearSummary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(data.savedCents >= 0 ? "Ahorraste" : "Gastaste de más").font(.ui(.footnote, .semibold)).foregroundStyle(theme.muted)
            Text(centsText(abs(data.savedCents))).font(.sora(size: 32)).lineLimit(1).minimumScaleFactor(0.5)
                .foregroundStyle(data.savedCents >= 0 ? theme.ink : theme.dangerText).privacy(privateMode)
            if let rate = data.savingsRate { Text(trf("%lld%% de lo que entró", rate)).font(.ui(.subheadline)).foregroundStyle(theme.muted) }
            Divider()
            line("Entró", centsText(data.incomeCents))
            line("Salió", centsText(data.expenseCents))
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).glassCard(20)
        .accessibilityElement(children: .combine)
    }

    private func line(_ title: String, _ value: String) -> some View {
        HStack { Text(LocalizedStringKey(title)).foregroundStyle(theme.muted); Spacer(); Text(value).fontWeight(.semibold).foregroundStyle(theme.ink).privacy(privateMode) }
            .font(.ui(.subheadline)).frame(minHeight: 28)
    }

    private func monthName(_ month: Int) -> String {
        guard let date = Fmt.day.date(from: DayMath.string(year, month, 1)) else { return String(month) }
        return Spanish.monthShort.string(from: date).replacingOccurrences(of: ".", with: "").capitalizedFirst
    }

    private func monthsCard(_ data: YearSummary) -> some View {
        let spendiest = data.months.max { $0.expenseCents < $1.expenseCents }
        let text = spendiest.map { trf("Mes con más gastos: %@, %@.", monthName($0.month), centsText($0.expenseCents)) } ?? ""
        return VStack(alignment: .leading, spacing: 10) {
            Text("Mes a mes").font(.ui(.headline)).foregroundStyle(theme.ink)
            Chart {
                ForEach(data.months, id: \.month) { m in
                    BarMark(x: .value(tr("Mes"), monthName(m.month)), y: .value(tr("Monto"), Double(m.incomeCents) / 100)).foregroundStyle(by: .value(tr("Tipo"), tr("Ingresos"))).position(by: .value(tr("Tipo"), tr("Ingresos")))
                    BarMark(x: .value(tr("Mes"), monthName(m.month)), y: .value(tr("Monto"), Double(m.expenseCents) / 100)).foregroundStyle(by: .value(tr("Tipo"), tr("Gastos"))).position(by: .value(tr("Tipo"), tr("Gastos")))
                }
            }
            .chartForegroundStyleScale([tr("Ingresos"): theme.incomeText, tr("Gastos"): theme.orange])
            .chartYAxis(privateMode ? .hidden : .automatic)
            .chartXAxis { AxisMarks { _ in AxisValueLabel() } }
            .frame(height: 200).privacy(privateMode)
            .accessibilityElement(children: .ignore).accessibilityLabel(Text("Gráfico mes a mes")).accessibilityValue(Text(privateMode ? "" : text)).accessibilityHidden(privateMode)
            ForEach(data.months, id: \.month) { m in
                HStack {
                    Text(monthName(m.month)).foregroundStyle(theme.ink)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("+" + centsText(m.incomeCents)).foregroundStyle(theme.incomeText)
                        Text("−" + centsText(m.expenseCents)).foregroundStyle(theme.ink)
                    }.privacy(privateMode)
                }
                .font(.ui(.subheadline)).frame(minHeight: 44).accessibilityElement(children: .combine)
                .accessibilityLabel(privateMode ? Text(monthName(m.month)) : Text("\(monthName(m.month)), \(tr("Ingresos")) \(centsText(m.incomeCents)), \(tr("Gastos")) \(centsText(m.expenseCents))"))
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).glassCard(20)
    }

    private func listCard(_ title: String, _ items: [YearSummary.Item], translate: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(LocalizedStringKey(title)).font(.ui(.headline)).foregroundStyle(theme.ink)
            ForEach(items, id: \.name) { item in
                HStack {
                    Text(translate ? tr(item.name) : ReportLabels.merchant(item.name)).foregroundStyle(theme.ink)
                    Spacer()
                    Text("\(centsText(item.cents)) · \(item.share)%").foregroundStyle(theme.muted).privacy(privateMode)
                }
                .font(.ui(.subheadline)).frame(minHeight: 44).accessibilityElement(children: .combine)
                .accessibilityLabel(privateMode ? Text(translate ? tr(item.name) : ReportLabels.merchant(item.name)) : Text("\(translate ? tr(item.name) : ReportLabels.merchant(item.name)), \(centsText(item.cents)), \(item.share)%"))
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).glassCard(20)
    }

    private func biggestCard(_ data: YearSummary) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Mayores gastos").font(.ui(.headline)).foregroundStyle(theme.ink)
            ForEach(Array(data.biggest.enumerated()), id: \.offset) { _, e in
                HStack {
                    VStack(alignment: .leading, spacing: 2) { Text(ReportLabels.merchant(e.merchant)).foregroundStyle(theme.ink); Text("\(friendlyDay(e.date)) · \(tr(e.category))").font(.ui(.caption)).foregroundStyle(theme.muted) }
                    Spacer()
                    Text(centsText(e.cents)).fontWeight(.semibold).foregroundStyle(theme.ink).privacy(privateMode)
                }
                .font(.ui(.subheadline)).frame(minHeight: 44).accessibilityElement(children: .combine)
                .accessibilityLabel(privateMode ? Text(ReportLabels.merchant(e.merchant)) : Text("\(ReportLabels.merchant(e.merchant)), \(tr(e.category)), \(centsText(e.cents))"))
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).glassCard(20)
    }

    private func deductibleCard(_ data: YearSummary) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Deducible").font(.ui(.headline)).foregroundStyle(theme.ink)
            Text("Suma los gastos con la etiqueta deducible y las categorías que elijas.").font(.ui(.footnote)).foregroundStyle(theme.muted)
            Text(centsText(data.deductible.totalCents)).font(.sora(size: 24)).foregroundStyle(theme.ink).privacy(privateMode)
            ForEach(data.deductible.byCategory, id: \.name) { item in
                HStack { Text(tr(item.name)); Spacer(); Text(centsText(item.cents)).privacy(privateMode) }
                    .font(.ui(.subheadline)).foregroundStyle(theme.ink).frame(minHeight: 36).accessibilityElement(children: .combine)
            }
            NavigationLink { ReportMultiPick(title: "Categorías deducibles", options: categoryNames, selection: $deductible, translate: true) } label: {
                HStack { Text("Elegir categorías"); Spacer(); Text(deductible.isEmpty ? tr("Ninguna") : "\(deductible.count)").foregroundStyle(theme.muted); Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary) }
                    .font(.ui(.subheadline)).foregroundStyle(theme.accent).frame(minHeight: 44)
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).glassCard(20)
    }
}
