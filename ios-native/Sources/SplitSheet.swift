import SwiftUI

/// Divide an existing transaction across two or more categories. Saves only when the parts add up to the total.
struct SplitSheet: View {
    let tx: Tx
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.cuadraTheme) private var theme
    @State private var rows: [Row] = []
    @State private var errorText: String?
    @State private var gate = SaveGate()

    struct Row: Identifiable {
        let id = UUID()
        var category: String
        var amountText: String
    }

    private var live: Tx { store.rowIndex(of: tx).map { store.transactions[$0] } ?? tx }
    private var total: Int { abs(live.amountCents) }
    private var isIncome: Bool { live.amountCents > 0 }
    private var cents: [Int] { rows.map { SplitMath.cents(fromText: $0.amountText) ?? 0 } }
    private var left: Int { SplitMath.remaining(totalCents: total, parts: cents) }
    private var valid: Bool { SplitMath.validate(totalCents: total, parts: cents) }
    private func money(_ value: Int) -> String { moneyText(Double(abs(value)) / 100, currency: live.currency) }

    private func evenly() {
        let amounts = SplitMath.evenSplit(totalCents: total, ways: rows.count)
        for index in rows.indices { rows[index].amountText = CSVWriter.decimal(cents: amounts[index]) }
    }
    private func saveTapped() {
        guard valid else { return }
        let list = SplitMath.splits(categories: rows.map(\.category), cents: cents)
        gate.run { if await store.setSplits(tx, to: list) { dismiss() } else { errorText = "No pudimos guardar el cambio." } }
    }
    private func removeSplit() {
        gate.run { if await store.setSplits(tx, to: []) { dismiss() } else { errorText = "No pudimos guardar el cambio." } }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Total del movimiento", value: money(total))
                    HStack {
                        Text(LocalizedStringKey(left < 0 ? "Te pasaste" : "Por asignar")).fontWeight(.semibold)
                        Spacer()
                        Text(money(left)).fontWeight(.bold).monospacedDigit()
                            .foregroundStyle(left == 0 ? theme.incomeText : (left < 0 ? theme.dangerText : theme.orange))
                    }
                    .accessibilityElement(children: .combine)
                } footer: { Text("Las partes deben sumar exactamente el total.") }.listRowBackground(RowGlass())
                Section("Partes") {
                    ForEach($rows) { $row in
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 6) {
                                CategoryPicker(title: "Categoría", selection: $row.category, income: isIncome)
                                HStack(spacing: 8) {
                                    Text("Monto").foregroundStyle(theme.muted)
                                    Spacer(minLength: 8)
                                    TextField("0", text: $row.amountText).keyboardType(.decimalPad).monospacedDigit().multilineTextAlignment(.trailing)
                                        .accessibilityLabel(trf("Monto de la parte %lld", (rows.firstIndex { $0.id == row.id } ?? 0) + 1))
                                    Text(live.currency).font(.ui(.footnote)).foregroundStyle(theme.muted).accessibilityHidden(true)
                                }
                            }
                            if rows.count > 2 {
                                Button { rows.removeAll { $0.id == row.id } } label: { Image(systemName: "minus.circle.fill").foregroundStyle(theme.dangerText).frame(width: 44, height: 44) }
                                    .buttonStyle(.plain).accessibilityLabel("Quitar parte")
                            }
                        }
                    }
                    .onDelete(perform: rows.count > 2 ? { rows.remove(atOffsets: $0) } : nil)
                    if rows.count < SplitMath.maxParts {
                        Button { rows.append(Row(category: live.category, amountText: left > 0 ? CSVWriter.decimal(cents: left) : "")) } label: { Label("Agregar parte", systemImage: "plus.circle").frame(minHeight: 44) }
                    }
                    Button { evenly() } label: { Label("Repartir en partes iguales", systemImage: "equal.circle").frame(minHeight: 44) }
                }.listRowBackground(RowGlass())
                if let splits = live.splits, !splits.isEmpty {
                    Section { Button("Quitar división", role: .destructive) { removeSplit() }.frame(minHeight: 44) }.listRowBackground(RowGlass())
                }
                if let errorText { Text(tr(errorText)).foregroundStyle(theme.dangerText).listRowBackground(RowGlass()) }
            }
            .sheetBackdrop().dismissKeyboardOnScroll()
            .navigationTitle("Dividir movimiento")
            .navigationBarTitleDisplayMode(.inline)
            .pinnedAction("Guardar división", enabled: valid) { saveTapped() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
            }
            .onAppear {
                guard rows.isEmpty else { return }
                if let splits = live.splits, splits.count >= 2 {
                    rows = splits.map { Row(category: $0.category, amountText: CSVWriter.decimal(cents: Cents.from($0.amount))) }
                } else {
                    let parts = SplitMath.evenSplit(totalCents: total, ways: 2)
                    rows = [Row(category: live.category, amountText: CSVWriter.decimal(cents: parts[0])),
                            Row(category: isIncome ? "Otros ingresos" : "Otros gastos", amountText: CSVWriter.decimal(cents: parts[1]))]
                }
            }
        }
    }
}
