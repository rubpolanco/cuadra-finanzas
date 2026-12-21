import SwiftUI

/// Confirm sheet for "Compartir este gasto con el hogar". Nothing reaches the partner before the button here is tapped.
struct ShareToHouseholdSheet: View {
    let tx: Tx
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.cuadraTheme) private var theme
    @State private var gate = SaveGate()
    @State private var failed = false

    private var householdName: String { store.households.first { $0.id == store.activeHouseholdId }?.name ?? "" }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Comercio", value: tx.merchant)
                    LabeledContent("Monto", value: moneyText(Double(store.sharedAmountCents(tx)) / 100))
                    LabeledContent("Categoría", value: tr(tx.category))
                    if !householdName.isEmpty { LabeledContent("Hogar", value: householdName) }
                }.listRowBackground(RowGlass())
                Section {
                    Text("Tu pareja verá el comercio, el monto y la categoría de este gasto. No verá tus cuentas, tus etiquetas ni tus otros movimientos.")
                    if tx.currency != Money.base { Text(trf("El monto se comparte en %@.", Money.base)) }
                } footer: { Text("Solo se comparte lo que tú eliges compartir.") }.listRowBackground(RowGlass())
                if failed { Text("No pudimos compartir el gasto.").foregroundStyle(theme.dangerText).listRowBackground(RowGlass()) }
            }
            .sheetBackdrop()
            .navigationTitle("Compartir este gasto con el hogar")
            .navigationBarTitleDisplayMode(.inline)
            .pinnedAction("Compartir con el hogar", enabled: store.canShare(tx) && !store.isShared(tx)) { share() }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func share() {
        gate.run { if await store.shareWithHousehold(tx) { dismiss() } else { failed = true } }
    }
}

/// Row for the edit sheet: opens the confirm sheet. Hidden without an active household, and for income.
struct ShareToHouseholdSection: View {
    let tx: Tx
    @EnvironmentObject var store: Store
    @State private var confirming = false

    var body: some View {
        if store.canShare(tx) {
            Section {
                if store.isShared(tx) {
                    Label("Ya compartido con el hogar", systemImage: "checkmark.circle")
                } else {
                    Button { confirming = true } label: { Label("Compartir este gasto con el hogar", systemImage: "person.2") }.frame(minHeight: 44)
                }
            } footer: { Text("Es la única forma de que tu pareja vea un gasto tuyo.") }
            .listRowBackground(RowGlass())
            .sheet(isPresented: $confirming) { ShareToHouseholdSheet(tx: tx) }
        }
    }
}
