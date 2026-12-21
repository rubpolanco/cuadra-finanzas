import SwiftUI

extension SettleUp.Payment: Identifiable { var id: String { "\(from)>\(to)" } }

/// Rows under "Cuentas claras": the button to record a payment and the payments already recorded.
/// Rendered only while SettleUpPayments.enabled is true.
struct SettlePaymentsSection: View {
    let payments: [SettleUp.Payment]
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @State private var settling: SettleUp.Payment?

    var body: some View {
        if SettleUpPayments.enabled {
            let me = store.client.userId ?? ""
            VStack(alignment: .leading, spacing: 8) {
                let memberIds = store.householdMembers.map(\.userId)
                // A former member cannot be paid through the app (the table needs a current member), so no dead end button.
                ForEach(payments.filter { $0.from == me && HouseholdPeople.who($0.to, me: me, members: memberIds) != .former }) { p in
                    Button("Registrar pago") { settling = p }.glassButton().frame(minHeight: 44)
                }
                if !store.activeSettlements.isEmpty {
                    Divider()
                    Text("Pagos registrados").font(.ui(.footnote, .semibold)).foregroundStyle(theme.muted)
                    ForEach(store.activeSettlements) { s in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(HouseholdPeople.settlementLine(s, me: me, members: memberIds)).font(.ui(.subheadline)).foregroundStyle(theme.ink)
                                Text(s.date).font(.ui(.caption)).foregroundStyle(theme.muted)
                            }
                            Spacer()
                            Text(moneyText(Double(s.amountCents) / 100)).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(theme.ink)
                            if s.from == me {
                                Button(role: .destructive) { Task { await store.deleteSettlement(s) } } label: { Image(systemName: "trash") }.accessibilityLabel("Eliminar pago").frame(minWidth: 44, minHeight: 44)
                            }
                        }
                    }
                }
            }
            .sheet(item: $settling) { p in SettleRecordSheet(payment: p) }
        }
    }
}

struct SettleRecordSheet: View {
    let payment: SettleUp.Payment
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var amountText = ""
    @State private var date = Date()
    @State private var failed = false
    @State private var gate = SaveGate()

    private var cents: Int { Cents.from(typedAmount(amountText) ?? 0) }

    private func saveTapped() {
        guard cents > 0 else { return }
        gate.run {
                                if await store.recordSettlement(to: payment.to, cents: cents, date: Fmt.day.string(from: date)) { dismiss() } else { failed = true }
                            }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Monto", text: $amountText).keyboardType(.decimalPad)
                    DatePicker("Fecha", selection: $date, in: ...Date(), displayedComponents: .date)
                } footer: {
                    Text(trf("Sugerido: %@", moneyText(Double(payment.cents) / 100)))
                }
                if failed { Text("Revisa el monto.").foregroundStyle(theme.warnText) }
            }
            .scrollContentBackground(.hidden)
            .background(AuroraBackground())
            .navigationTitle("Registrar pago")
            .navigationBarTitleDisplayMode(.inline)
            .pinnedAction("Guardar", enabled: cents > 0) { saveTapped() }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Guardar") { saveTapped() }.disabled(cents <= 0)
                }
            }
            .onAppear { if amountText.isEmpty { amountText = String(format: "%.2f", Double(payment.cents) / 100) } }
        }
        .presentationDetents([.medium])
    }
}
