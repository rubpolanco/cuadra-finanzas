import SwiftUI
import Charts

func centsText(_ cents: Int) -> String { moneyText(Double(cents) / 100) }

/// Names for what a report row stands for.
enum ReportLabels {
    static func name(_ key: String, group: ReportGroup) -> String {
        switch group {
        case .category: return tr(key)
        case .merchant: return merchant(key)
        case .account: return key
        case .month:
            guard let p = DayMath.parse(key + "-01"), let date = Fmt.day.date(from: DayMath.string(p.year, p.month, 1)) else { return key }
            return Spanish.monthShort.string(from: date).replacingOccurrences(of: ".", with: "").capitalizedFirst + " " + String(p.year)
        case .week:
            guard DayMath.parse(key) != nil, let date = Fmt.day.date(from: key) else { return key }
            return trf("Semana del %@", Spanish.dayMonth.string(from: date).replacingOccurrences(of: ".", with: ""))
        }
    }
    /// A transaction without a merchant is listed as such, never as a blank line.
    static func merchant(_ name: String) -> String { name.trimmingCharacters(in: .whitespaces).isEmpty ? tr("Sin descripción") : name }
    static func period(_ from: String, _ to: String) -> String {
        guard let a = Fmt.day.date(from: from), let b = Fmt.day.date(from: to) else { return trf("%@ a %@", from, to) }
        let f = DateFormatter(); f.locale = AppLanguage.current.locale; f.dateStyle = .medium
        return trf("%@ a %@", f.string(from: a), f.string(from: b))
    }
}

/// CSV and PDF buttons pinned at the bottom of a sheet. The file is made when a target is chosen, never while the app is locked.
struct ExportBar: View {
    let document: ReportDocument
    let enabled: Bool
    @Environment(\.cuadraTheme) private var theme
    var body: some View {
        HStack(spacing: 12) {
            ShareLink(item: ReportCSVFile(document: document), preview: SharePreview("Cuadra-\(document.stem).csv")) {
                Label("CSV", systemImage: "tablecells").font(.ui(.headline)).foregroundStyle(enabled ? theme.ink : theme.muted)
                    .frame(maxWidth: .infinity, minHeight: 52).glass(Capsule(), interactive: true)
            }
            ShareLink(item: ReportPDFFile(document: document), preview: SharePreview("Cuadra-\(document.stem).pdf")) {
                Label("PDF", systemImage: "doc.richtext").font(.ui(.headline))
                    .foregroundStyle(enabled ? (theme.isDark ? Color(hex: 0x06162F) : Color.white) : theme.muted)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Capsule().fill(enabled ? theme.accent : theme.muted.opacity(0.16)))
            }
        }
        .buttonStyle(.plain).disabled(!enabled)
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(.bar)
    }
}

/// Pick several names from a list; none picked means no filter.
struct ReportMultiPick: View {
    let title: LocalizedStringKey
    let options: [String]
    @Binding var selection: Set<String>
    var translate = false
    @Environment(\.cuadraTheme) private var theme
    var body: some View {
        List {
            if options.isEmpty { Text("Todavía no hay opciones.").foregroundStyle(theme.muted) }
            ForEach(options, id: \.self) { name in
                let picked = selection.contains(name)
                Button {
                    if picked { selection.remove(name) } else { selection.insert(name) }
                } label: {
                    HStack {
                        Text(translate ? tr(name) : name).foregroundStyle(theme.ink)
                        Spacer()
                        if picked { Image(systemName: "checkmark").foregroundStyle(theme.accent) }
                    }.frame(minHeight: 44)
                }
                .accessibilityAddTraits(picked ? .isSelected : [])
                .listRowBackground(RowGlass())
            }
        }
        .scrollContentBackground(.hidden).background(AuroraBackground())
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Quitar filtro") { selection = [] }.disabled(selection.isEmpty) } }
    }
}

/// Bars for named groups, a line for months and weeks. The text summary sits next to it for VoiceOver.
struct ReportChart: View {
    let result: ReportResult
    let summary: String
    @AppStorage("cuadra.private") private var privateMode = false
    @Environment(\.cuadraTheme) private var theme
    private var group: ReportGroup { result.query.groupBy }
    private var points: [(label: String, value: Double)] {
        let rows = group.isTime ? result.rows.sorted { $0.key < $1.key } : Array(result.rows.prefix(8))
        return rows.map { (ReportLabels.name($0.key, group: group), Double($0.value(result.query.kind)) / 100) }
    }
    var body: some View {
        let data = points
        Chart {
            ForEach(Array(data.enumerated()), id: \.offset) { _, point in
                if group.isTime {
                    LineMark(x: .value(tr(group.label), point.label), y: .value(tr("Monto"), point.value)).foregroundStyle(theme.accent)
                    PointMark(x: .value(tr(group.label), point.label), y: .value(tr("Monto"), point.value)).foregroundStyle(theme.accent)
                } else {
                    BarMark(x: .value(tr("Monto"), point.value), y: .value(tr(group.label), point.label)).foregroundStyle(theme.accent).cornerRadius(4)
                }
            }
        }
        .chartXAxis(privateMode ? .hidden : .automatic)
        .chartYAxis(privateMode && group.isTime ? .hidden : .automatic)
        .frame(height: group.isTime ? 200 : CGFloat(max(data.count, 1)) * 34 + 24)
        .privacy(privateMode)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Gráfico del informe"))
        .accessibilityValue(Text(privateMode ? "" : summary))
        .accessibilityHidden(privateMode)
    }
}

enum ReportSummaryText {
    static func make(_ result: ReportResult) -> String {
        guard !result.isEmpty else { return tr("Sin movimientos en este período.") }
        var text = trf("%@: %@ en %lld movimientos.", tr(result.query.kind.label), centsText(result.totalCents), result.transactionCount)
        if let top = result.rows.first {
            text += " " + trf("Mayor: %@, %@.", ReportLabels.name(top.key, group: result.query.groupBy), centsText(top.value(result.query.kind)))
        }
        return text
    }
}

struct ReportBuilderView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cuadra.private") private var privateMode = false
    @State private var query = ReportQuery()
    @State private var presets: [SavedReport] = ReportPresets.load()
    @State private var naming = false
    @State private var presetName = ""

    private var accountNames: [String] { Array(Set(store.accounts.map(\.name) + store.transactions.map(\.accountName))).sorted() }
    private var categoryNames: [String] {
        var names = Set(store.transactions.map(\.category))
        for tx in store.transactions { for split in tx.splits ?? [] { names.insert(split.category) } }
        return names.sorted { tr($0).localizedCaseInsensitiveCompare(tr($1)) == .orderedAscending }
    }
    private var transferRows: [ReportTransfer] {
        let names = Dictionary(store.accounts.compactMap { a in a.id.map { ($0, a.name) } }, uniquingKeysWith: { first, _ in first })
        return store.transfers.map { ReportTransfer(date: $0.date, cents: $0.sourceCents, currency: $0.sourceCurrency, from: names[$0.fromId] ?? "", to: names[$0.toId] ?? "") }
    }
    private func dateBinding(_ keyPath: WritableKeyPath<ReportQuery, String>) -> Binding<Date> {
        Binding(get: { Fmt.day.date(from: query[keyPath: keyPath]) ?? Date() }, set: { query[keyPath: keyPath] = Fmt.day.string(from: $0) })
    }
    private func countText(_ set: Set<String>) -> String { set.isEmpty ? tr("Todas") : "\(set.count)" }

    var body: some View {
        let result = ReportRunner.run(query, transactions: store.transactions, transfers: transferRows, convert: ReportRunner.converter(base: Money.base, rates: Store.rates))
        let summary = ReportSummaryText.make(result)
        NavigationStack {
            Form {
                Section("Período") {
                    Picker("Período", selection: $query.range) { ForEach(ReportRange.allCases) { Text(LocalizedStringKey($0.label)).tag($0) } }
                    if query.range == .custom {
                        DatePicker("Desde", selection: dateBinding(\.customFrom), displayedComponents: .date)
                        DatePicker("Hasta", selection: dateBinding(\.customTo), displayedComponents: .date)
                    }
                }.listRowBackground(RowGlass())
                Section("Mostrar") {
                    Picker("Tipo", selection: $query.kind) { ForEach(ReportKind.allCases) { Text(LocalizedStringKey($0.label)).tag($0) } }.pickerStyle(.segmented)
                    Picker("Agrupar por", selection: $query.groupBy) { ForEach(ReportGroup.allCases) { Text(LocalizedStringKey($0.label)).tag($0) } }
                    Picker("Orden", selection: $query.sort) { ForEach(ReportSort.allCases) { Text(LocalizedStringKey($0.label)).tag($0) } }
                }.listRowBackground(RowGlass())
                Section("Filtros") {
                    NavigationLink { ReportMultiPick(title: "Cuentas", options: accountNames, selection: $query.accounts) } label: { LabeledContent("Cuentas", value: countText(query.accounts)) }
                    NavigationLink { ReportMultiPick(title: "Categorías", options: categoryNames, selection: $query.categories, translate: true) } label: { LabeledContent("Categorías", value: countText(query.categories)) }
                    Toggle("Incluir transferencias", isOn: $query.includeTransfers)
                }.listRowBackground(RowGlass())
                resultSection(result, summary)
                if !presets.isEmpty {
                    Section("Informes guardados") {
                        ForEach(presets) { preset in
                            Button { query = preset.query; query.seedCustomDays() } label: { Text(preset.name).foregroundStyle(theme.ink).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading) }
                                .swipeActions { Button(role: .destructive) { remove(preset) } label: { Label("Borrar", systemImage: "trash") } }
                        }
                    }.listRowBackground(RowGlass())
                }
            }
            .sheetBackdrop()
            .onChange(of: query.range) { _, _ in query.seedCustomDays() }
            .navigationTitle("Constructor de informes").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Listo") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Guardar") { presetName = ""; naming = true } }
            }
            .alert("Guardar informe", isPresented: $naming) {
                TextField("Nombre", text: $presetName)
                Button("Guardar") { savePreset() }
                Button("Cancelar", role: .cancel) {}
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { ExportBar(document: ReportDocument.make(result), enabled: !result.isEmpty) }
        }
    }

    @ViewBuilder private func resultSection(_ result: ReportResult, _ summary: String) -> some View {
        Section {
            if result.isEmpty {
                EmptyState(icon: "tray", title: "Sin movimientos", message: "No hay movimientos con estos filtros. Cambia el período o quita filtros.")
                    .listRowBackground(Color.clear)
            } else {
                Text(ReportLabels.period(result.from, result.to)).font(.ui(.footnote)).foregroundStyle(theme.muted)
                Text(summary).font(.ui(.subheadline)).foregroundStyle(theme.ink).privacy(privateMode)
                if !result.rows.isEmpty { ReportChart(result: result, summary: summary) }
                ForEach(result.rows) { row in
                    let value = row.value(result.query.kind)
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ReportLabels.name(row.key, group: result.query.groupBy)).foregroundStyle(theme.ink)
                            Text(trf("%lld movimientos", row.count)).font(.ui(.caption)).foregroundStyle(theme.muted)
                        }
                        Spacer(minLength: 12)
                        Text(centsText(value)).font(.ui(.body, .semibold)).foregroundStyle(theme.ink).privacy(privateMode)
                    }
                    .frame(minHeight: 44).accessibilityElement(children: .combine)
                    .accessibilityLabel(privateMode ? Text(ReportLabels.name(row.key, group: result.query.groupBy)) : Text("\(ReportLabels.name(row.key, group: result.query.groupBy)), \(centsText(value)), \(row.count)"))
                }
                if result.query.kind == .both {
                    totalLine("Ingresos", result.incomeCents); totalLine("Gastos", result.expenseCents)
                }
                totalLine("Total", result.totalCents)
                if result.transferCount > 0 { totalLine("Transferencias entre cuentas", result.transferCents) }
                if !result.missingCurrencies.isEmpty {
                    Text(trf("Sin tasa de cambio para %@: %lld movimientos no están incluidos.", result.missingCurrencies.joined(separator: ", "), result.excludedCount))
                        .font(.ui(.footnote)).foregroundStyle(theme.dangerText)
                }
            }
        } header: { Text("Resultado") }.listRowBackground(RowGlass())
    }

    private func totalLine(_ title: String, _ cents: Int) -> some View {
        HStack { Text(LocalizedStringKey(title)).font(.ui(.body, .semibold)); Spacer(); Text(centsText(cents)).font(.ui(.body, .bold)).privacy(privateMode) }
            .foregroundStyle(theme.ink).frame(minHeight: 44).accessibilityElement(children: .combine)
            .accessibilityLabel(privateMode ? Text(LocalizedStringKey(title)) : Text("\(tr(title)), \(centsText(cents))"))
    }

    private func savePreset() {
        let name = presetName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        presets.append(SavedReport(id: UUID().uuidString, name: name, query: query))
        ReportPresets.save(presets)
    }
    private func remove(_ preset: SavedReport) {
        presets.removeAll { $0.id == preset.id }
        ReportPresets.save(presets)
    }
}
