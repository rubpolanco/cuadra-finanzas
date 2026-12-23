import SwiftUI

/// "Prestado y debido": open loans grouped by person, with totals in the base currency.
struct LoansView: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var adding = false
    @State private var repaying: Loan?
    @State private var confirmDelete: Loan?

    private var groups: [LentAndOwed.Group] { LentAndOwed.groups(store.loans, store.loanRepayments) { store.converted($0, from: $1) } }

    var body: some View {
        NavigationStack {
            let groups = groups
            let totals = LentAndOwed.totals(groups)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        totalCard("Te deben", totals.lentCents, color: theme.accent)
                        totalCard("Debes", totals.owedCents, color: theme.orange)
                    }
                    if groups.isEmpty {
                        EmptyState(icon: "person.2.fill", title: "Sin préstamos abiertos", message: "Anota lo que prestaste o lo que te prestaron para no perderle el rastro.", action: "Agregar préstamo") { adding = true }
                    }
                    ForEach(groups, id: \.person) { group in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(group.person).font(.ui(.headline)).foregroundStyle(theme.ink)
                            ForEach(group.loans) { loan in loanRow(loan) }
                        }
                        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
                    }
                }.padding(16)
            }
            .background(AuroraBackground())
            .navigationTitle("Prestado y debido")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Listo") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) { Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("Agregar préstamo") }
            }
            .sheet(isPresented: $adding) { AddLoanSheet() }
            .sheet(item: $repaying) { loan in LoanRepaymentSheet(loan: loan) }
            .confirmationDialog("¿Eliminar este préstamo?", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }), titleVisibility: .visible) {
                Button("Eliminar", role: .destructive) { if let loan = confirmDelete { Task { await store.deleteLoan(loan) } }; confirmDelete = nil }
                Button("Cancelar", role: .cancel) { confirmDelete = nil }
            } message: { Text("Se borran también sus pagos. No se puede deshacer.") }
        }
    }

    private func totalCard(_ title: String, _ cents: Int, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(LocalizedStringKey(title)).font(.ui(.caption)).foregroundStyle(theme.muted)
            Text(moneyText(Double(cents) / 100)).font(.sora(size: 20, .bold)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading).glassCard(14)
        .accessibilityElement(children: .combine)
    }

    private func loanRow(_ loan: Loan) -> some View {
        let remaining = LentAndOwed.remainingCents(loan, store.loanRepayments)
        let paidRatio = min(max(Double(loan.amountCents - remaining) / Double(max(loan.amountCents, 1)), 0), 1)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(loan.isLent ? "Le prestaste" : "Te prestó").font(.ui(.subheadline)).foregroundStyle(theme.ink)
                Spacer()
                Text(moneyText(Double(remaining) / 100, currency: loan.currency)).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(loan.isLent ? theme.accent : theme.orange)
            }
            ProgressView(value: paidRatio)
                .tint(loan.isLent ? theme.accent : theme.orange)
                .accessibilityValue("\(Int((paidRatio * 100).rounded()))%")
            if remaining < loan.amountCents {
                Text(trf("De %@ en total", moneyText(Double(loan.amountCents) / 100, currency: loan.currency))).font(.ui(.caption)).foregroundStyle(theme.muted)
            }
            if let due = loan.dueOn, !due.isEmpty { Text(trf("Vence el %@", due)).font(.ui(.caption)).foregroundStyle(theme.muted) }
            if let note = loan.note, !note.isEmpty { Text(note).font(.ui(.caption)).foregroundStyle(theme.muted) }
            GlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    Button("Registrar pago") { repaying = loan }.glassButton(prominent: true).tint(theme.accent)
                    Button("Liquidar") { Task { await store.markLoanSettled(loan) } }.glassButton()
                    Button { confirmDelete = loan } label: { Image(systemName: "trash") }.glassButton().accessibilityLabel("Eliminar")
                }
            }
        }
    }
}

struct AddLoanSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var person = ""
    @State private var lent = true
    @State private var amountText = ""
    @State private var currency = Money.base
    @State private var date = Date()
    @State private var hasDue = false
    @State private var due = Date()
    @State private var note = ""
    @State private var failed = false
    @State private var gate = SaveGate()

    private var cents: Int { Cents.from(typedAmount(amountText) ?? 0) }
    private var canSave: Bool { LentAndOwed.problem(counterparty: person, direction: lent ? "lent" : "owed", cents: cents, date: Fmt.day.string(from: date), dueOn: hasDue ? Fmt.day.string(from: due) : nil) == nil }
    private var currencies: [String] { Array(Set(store.accounts.map(\.currency) + [Money.base])).sorted() }

    private func saveTapped() {
        guard canSave else { return }
                            gate.run {
                                let ok = await store.addLoan(counterparty: person, direction: lent ? "lent" : "owed", amountCents: cents, currency: currency, date: Fmt.day.string(from: date), dueOn: hasDue ? Fmt.day.string(from: due) : nil, note: note.trimmingCharacters(in: .whitespaces))
                                if ok { dismiss() } else { failed = true }
                            }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Persona", text: $person)
                    Picker("Tipo", selection: $lent) { Text("Presté").tag(true); Text("Me prestaron").tag(false) }.pickerStyle(.segmented)
                    TextField("Monto", text: $amountText).keyboardType(.decimalPad)
                    Picker("Moneda", selection: $currency) { ForEach(currencies, id: \.self) { Text($0).tag($0) } }
                    DatePicker("Fecha", selection: $date, in: ...Date(), displayedComponents: .date)
                    Toggle("Fecha de pago", isOn: $hasDue)
                    if hasDue { DatePicker("Vence", selection: $due, in: date..., displayedComponents: .date) }
                    TextField("Nota", text: $note)
                }.listRowBackground(RowGlass())
                if failed { Text("Revisa la persona y el monto.").foregroundStyle(theme.warnText) }
            }
            .scrollContentBackground(.hidden)
            .background(AuroraBackground())
            .navigationTitle("Nuevo préstamo")
            .navigationBarTitleDisplayMode(.inline)
            .pinnedAction("Guardar", enabled: canSave) { saveTapped() }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancelar") { dismiss() } }
            }
        }
    }
}

struct LoanRepaymentSheet: View {
    let loan: Loan
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var amountText = ""
    @State private var date = Date()
    @State private var failed = false
    @State private var gate = SaveGate()

    private var cents: Int { Cents.from(typedAmount(amountText) ?? 0) }
    private var dateText: String { Fmt.day.string(from: date) }
    private var canSave: Bool { cents > 0 && LentAndOwed.repaymentDateIsValid(loan, date: dateText) }
    private var loanDate: Date { Fmt.day.date(from: loan.date) ?? .distantPast }
    private func saveTapped() {
        guard canSave else { return }
        let amount = cents
                            gate.run { if await store.recordLoanRepayment(loan, cents: amount, date: dateText) { dismiss() } else { failed = true } }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Monto", text: $amountText).keyboardType(.decimalPad)
                    DatePicker("Fecha", selection: $date, in: loanDate...Date(), displayedComponents: .date)
                } footer: {
                    Text(trf("Pendiente: %@", moneyText(Double(LentAndOwed.remainingCents(loan, store.loanRepayments)) / 100, currency: loan.currency)))
                }.listRowBackground(RowGlass())
                if !LentAndOwed.repaymentDateIsValid(loan, date: dateText) {
                    Text("La fecha no puede ser anterior al préstamo.").foregroundStyle(theme.warnText)
                } else if failed {
                    Text("Revisa el monto.").foregroundStyle(theme.warnText)
                }
            }
            .scrollContentBackground(.hidden)
            .background(AuroraBackground())
            .navigationTitle("Registrar pago")
            .navigationBarTitleDisplayMode(.inline)
            .pinnedAction("Guardar", enabled: canSave) { saveTapped() }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancelar") { dismiss() } }
            }
            .onAppear { if amountText.isEmpty { amountText = String(format: "%.2f", Double(LentAndOwed.remainingCents(loan, store.loanRepayments)) / 100) } }
        }
        .presentationDetents([.medium])
    }
}
