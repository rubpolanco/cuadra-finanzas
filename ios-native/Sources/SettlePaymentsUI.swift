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
                ForEach(payments.filter { $0.from == me }) { p in
                    Button("Registrar pago") { settling = p }.glassButton().frame(minHeight: 44)
                }
                if !store.settlements.isEmpty {
                    Divider()
                    Text("Pagos registrados").font(.ui(.footnote, .semibold)).foregroundStyle(theme.muted)
                    ForEach(store.settlements) { s in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.from == me ? "Pagaste a otro miembro" : s.to == me ? "Otro miembro te pagó" : "Pago entre miembros").font(.ui(.subheadline)).foregroundStyle(theme.ink)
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

    private var cents: Int { Cents.from(Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0) }

    private func saveTapped() {
        Task {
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
            .pinnedAction("Guardar", enabled: true) { saveTapped() }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Guardar") { saveTapped() }
                }
            }
            .onAppear { if amountText.isEmpty { amountText = String(format: "%.2f", Double(payment.cents) / 100) } }
        }
        .presentationDetents([.medium])
    }
}
