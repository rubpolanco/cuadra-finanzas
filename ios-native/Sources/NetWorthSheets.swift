import SwiftUI

/// "12 dic 2026" from a stored `yyyy-MM-dd` day.
func netWorthDayLabel(_ day: String) -> String {
    guard let date = Fmt.day.date(from: day) else { return day }
    return date.formatted(.dateTime.day().month(.abbreviated).year().locale(AppLanguage.current.locale))
}

/// "12,3" for 123 tenths of a percent, the sign left to the words around it.
func netWorthPercentText(_ tenths: Int) -> String {
    (Double(abs(tenths)) / 10).formatted(.number.precision(.fractionLength(1)).locale(AppLocale.current)) + " %"
}

/// Add an asset (with its first value) or edit its details.
struct AssetSheet: View {
    var existing: Asset? = nil
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var kind: AssetKind = .investment
    @State private var currency = Money.base
    @State private var valueText = ""
    @State private var costText = ""
    @State private var notes = ""
    @State private var date = Date()
    @State private var errorText: String?
    @State private var gate = SaveGate()

    private var value: Double? { typedAmount(valueText).flatMap { $0 >= 0 ? $0 : nil } }
    private var cost: Double? { typedAmount(costText).flatMap { $0 >= 0 ? $0 : nil } }
    private var canSave: Bool {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if !costText.trimmingCharacters(in: .whitespaces).isEmpty, cost == nil, kind.tracksCostBasis { return false }
        return existing != nil || value != nil
    }

    private func saveTapped() {
        gate.run {
            let asset = Asset(id: existing?.id ?? UUID().uuidString, name: name, kind: kind, currency: currency, notes: notes,
                              costBasisCents: kind.tracksCostBasis ? cost.map { Cents.from($0) } : nil)
            let first = existing == nil ? value.map { Cents.from($0) } : nil
            if store.saveAsset(asset, valueCents: first, on: Fmt.day.string(from: date)) { dismiss() } else { errorText = "No pudimos guardar el activo." }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if existing == nil { Section { AmountHero(title: "Valor actual", text: $valueText, currency: currency) } }
                Section("Activo") {
                    TextField("Nombre", text: $name)
                    Picker("Tipo", selection: $kind) { ForEach(AssetKind.allCases) { Text(LocalizedStringKey($0.title)).tag($0) } }
                    if existing == nil {
                        Picker("Moneda", selection: $currency) { ForEach(Store.currencyCodes, id: \.self) { Text("\($0) · \(CurrencyInfo.name($0))").tag($0) } }
                        DatePicker("Fecha del valor", selection: $date, in: ...Date(), displayedComponents: .date)
                    } else {
                        LabeledContent("Moneda", value: currency)
                    }
                    if kind.tracksCostBasis {
                        TextField("Costo de compra (opcional)", text: $costText).keyboardType(.decimalPad)
                    }
                    TextField("Notas (opcional)", text: $notes, axis: .vertical).lineLimit(1...4)
                }.listRowBackground(RowGlass())
                if let errorText { Text(tr(errorText)).foregroundStyle(.red).listRowBackground(RowGlass()) }
            }
            .sheetBackdrop().dismissKeyboardOnScroll()
            .navigationTitle(existing == nil ? "Nuevo activo" : "Editar activo")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                guard let existing else { return }
                name = existing.name; kind = existing.kind; currency = existing.currency; notes = existing.notes ?? ""
                costText = existing.costBasisCents.map { QuickAmounts.text(Double($0) / 100) } ?? ""
            }
            .pinnedAction("Guardar activo", enabled: canSave) { saveTapped() }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
        }
    }
}

/// One asset: record a new value, see the history and the gain or loss, edit or delete.
struct AssetDetailSheet: View {
    let assetId: String
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.cuadraTheme) private var theme
    @AppStorage("cuadra.private") private var privateMode = false
    @State private var valueText = ""
    @State private var date = Date()
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var gate = SaveGate()

    private var asset: Asset? { store.wealth.assets.first { $0.id == assetId } }
    private var value: Double? { typedAmount(valueText).flatMap { $0 >= 0 ? $0 : nil } }

    private func saveTapped() {
        gate.run {
            guard let value = self.value else { return }
            if store.setValuation(assetId: assetId, on: Fmt.day.string(from: date), valueCents: Cents.from(value)) { valueText = ""; dismiss() }
        }
    }

    var body: some View {
        NavigationStack {
            if let asset {
                let history = store.wealth.valuations.filter { $0.assetId == assetId }.sorted { $0.date != $1.date ? $0.date > $1.date : $0.id > $1.id }
                Form {
                    Section { AmountHero(title: "Valor nuevo", text: $valueText, currency: asset.currency, note: privateMode ? nil : history.first.map { trf("Último valor: %@ el %@.", moneyText(Double($0.valueCents) / 100, currency: asset.currency), netWorthDayLabel($0.date)) }) }
                    Section { DatePicker("Fecha del valor", selection: $date, in: ...Date(), displayedComponents: .date) }.listRowBackground(RowGlass())
                    if let gain = NetWorth.gain(of: asset, store.wealth.valuations) { Section { gainRow(gain, asset.currency) }.listRowBackground(RowGlass()) }
                    Section("Historial") {
                        if history.isEmpty { Text("Aún no hay valores guardados.").foregroundStyle(theme.muted) }
                        ForEach(history) { v in
                            HStack {
                                Text(netWorthDayLabel(v.date)).foregroundStyle(theme.ink)
                                Spacer()
                                Text(moneyText(Double(v.valueCents) / 100, currency: asset.currency)).monospacedDigit().foregroundStyle(theme.ink).privacy(privateMode)
                            }
                            .accessibilityElement(children: .combine)
                            .swipeActions { Button(role: .destructive) { store.deleteValuation(v.id) } label: { Label("Eliminar valor", systemImage: "trash") } }
                        }
                    }.listRowBackground(RowGlass())
                    Section {
                        Button("Editar datos") { editing = true }
                        Button("Eliminar activo", role: .destructive) { confirmDelete = true }
                    }.listRowBackground(RowGlass())
                }
                .sheetBackdrop().dismissKeyboardOnScroll()
                .navigationTitle(asset.name)
                .navigationBarTitleDisplayMode(.inline)
                .pinnedAction("Guardar valor", enabled: value != nil) { saveTapped() }
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
                .sheet(isPresented: $editing) { AssetSheet(existing: asset) }
                .confirmationDialog("¿Eliminar este activo?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Eliminar activo", role: .destructive) { store.deleteAsset(assetId); dismiss() }
                } message: { Text("Se borran también sus valores guardados y se recalculan los meses ya registrados.") }
            }
        }
    }

    private func gainRow(_ gain: NetWorth.Gain, _ currency: String) -> some View {
        let up = gain.gainCents >= 0
        let amount = moneyText(Double(abs(gain.gainCents)) / 100, currency: currency)
        let text = gain.percentTenths.map { trf(up ? "Ganancia de %@ (%@)" : "Pérdida de %@ (%@)", amount, netWorthPercentText($0)) } ?? trf(up ? "Ganancia de %@" : "Pérdida de %@", amount)
        return VStack(alignment: .leading, spacing: 4) {
            Text(text).font(.ui(.subheadline, .semibold)).foregroundStyle(up ? theme.incomeText : theme.warnText).privacy(privateMode)
            Text(trf("Costo de compra: %@", moneyText(Double(gain.costCents) / 100, currency: currency))).font(.ui(.footnote)).foregroundStyle(theme.muted).privacy(privateMode)
        }
        .accessibilityElement(children: .combine)
    }
}
