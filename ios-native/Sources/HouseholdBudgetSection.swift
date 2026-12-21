import SwiftUI

/// "Presupuesto del hogar" inside Espacio compartido. Only built while HouseholdBudgets.enabled is true.
struct HouseholdBudgetSection: View {
    let householdId: String
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @AppStorage("cuadra.private") private var privateMode = false
    @State private var editing = false
    private var month: String { Fmt.month.string(from: Date()) }

    var body: some View {
        let lines = HouseholdBudgets.lines(rows: store.householdBudgets, expenses: store.sharedExpenses, householdId: householdId, monthPrefix: month)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Presupuesto del hogar").font(.ui(.headline)).foregroundStyle(theme.ink)
                Spacer()
                Button("Editar") { editing = true }.font(.ui(.footnote, .semibold)).frame(minHeight: 44)
            }
            if lines.isEmpty { Text("Aún no hay un presupuesto del hogar para este mes.").font(.ui(.subheadline)).foregroundStyle(theme.muted) }
            ForEach(lines) { line in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(tr(line.category)).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                        Spacer()
                        Text(trf("%@ de %@", moneyText(Double(line.spentCents) / 100), moneyText(Double(line.plannedCents) / 100))).font(.ui(.footnote)).monospacedDigit().foregroundStyle(line.isOver ? theme.dangerText : theme.muted).privacy(privateMode)
                    }
                    if line.plannedCents > 0 { ProgressView(value: min(Double(line.spentCents), Double(line.plannedCents)), total: Double(line.plannedCents)).tint(line.isOver ? theme.dangerText : theme.accent).privacy(privateMode) }
                    if line.isOver { Text("Superado").font(.ui(.caption, .semibold)).foregroundStyle(theme.dangerText) }
                }.accessibilityElement(children: .combine)
            }
            Text("Tu pareja ve este presupuesto y los gastos compartidos, nunca tus datos personales.").font(.ui(.caption)).foregroundStyle(theme.muted)
        }
        .padding(18).glassCard(16)
        .task { await store.refreshHouseholdBudgets() }
        .sheet(isPresented: $editing) { HouseholdBudgetEditSheet(householdId: householdId, monthPrefix: month) }
    }
}

struct HouseholdBudgetEditSheet: View {
    let householdId: String
    let monthPrefix: String
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var texts: [String: String] = [:]
    @State private var gate = SaveGate()
    private let categories = ["Vivienda", "Alimentación", "Transporte", "Hogar y servicios", "Salud", "Vida y ocio", "Educación", "Entretenimiento"]

    var body: some View {
        NavigationStack {
            Form {
                Section("Plan del mes para el hogar") {
                    ForEach(categories, id: \.self) { category in
                        TextField(trf("%@ (%@)", tr(category), Money.symbol), text: Binding(get: { texts[category] ?? "" }, set: { texts[category] = $0 })).keyboardType(.decimalPad)
                    }
                }.listRowBackground(RowGlass())
            }
            .sheetBackdrop().dismissKeyboardOnScroll()
            .navigationTitle("Presupuesto del hogar")
            .pinnedAction("Guardar plan", enabled: true) { save() }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
            .onAppear {
                for row in store.householdBudgets where row.householdId == householdId && row.month == HouseholdBudgets.monthStart(monthPrefix) { texts[row.category] = "\(Double(row.plannedCents) / 100)" }
            }
        }
    }

    private func save() {
        gate.run {
            for category in categories {
                let cents = BudgetMath.plannedCents(texts[category] ?? "")
                let current = store.householdBudgets.first { $0.householdId == householdId && $0.category == category && $0.month == HouseholdBudgets.monthStart(monthPrefix) }?.plannedCents ?? 0
                if cents != current { await store.saveHouseholdBudget(category: category, monthPrefix: monthPrefix, plannedCents: cents) }
            }
            dismiss()
        }
    }
}
