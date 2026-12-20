import SwiftUI
import UIKit

func nextDueDate(dueDay: Int?) -> Date? {
    guard let dueDay else { return nil }
    let calendar = Calendar.current
    let today = calendar.startOfDay(for: Date())
    let clamped = min(dueDay, 28)
    var candidate = calendar.date(bySetting: .day, value: clamped, of: today) ?? today
    if candidate < today { candidate = calendar.date(byAdding: .month, value: 1, to: candidate) ?? candidate }
    return candidate
}

@MainActor func forecastSummary(store: Store) -> (balance: Double, income: Double, outflow: Double, projected: Double, events: Int) {
    let today = Calendar.current.startOfDay(for: Date())
    let end = Calendar.current.date(byAdding: .day, value: 30, to: today) ?? today
    let formatter = Fmt.day
    var income = 0.0; var outflow = 0.0; var events = 0
    for item in store.recurringItems where item.active {
        var step = 0
        while step < 8 {
            let next = recurrenceDate(from: item.nextOn, frequency: item.frequency, step: step)
            step += 1
            guard let date = formatter.date(from: next) else { break }
            if date > end { break }
            if date >= today {
                let value = store.converted(item.amount, from: item.currency)
                if item.type == "income" { income += value } else { outflow += value }
                events += 1
            }
        }
    }
    for debt in store.debts {
        if let due = nextDueDate(dueDay: debt.dueDay), due <= end {
            outflow += store.converted(debt.minimum, from: debt.currency); events += 1
        }
    }
    let balance = store.accountsTotalBase
    return (balance, income, outflow, balance + income - outflow, events)
}

struct ForecastCard: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) var theme
    var body: some View {
        let summary = forecastSummary(store: store)
        if summary.events > 0 {
            VStack(alignment: .leading, spacing: 12) {
                HStack { VStack(alignment: .leading, spacing: 2) { Text("Proyección de 30 días").font(.ui(.headline)).foregroundStyle(theme.ink); Text("\(summary.events) eventos previstos").font(.ui(.caption)).foregroundStyle(theme.muted) }; Spacer(); Text(moneyText(summary.projected)).font(.ui(.headline)).foregroundStyle(theme.ink) }
                HStack(spacing: 12) {
                    forecastStat(title: "Saldo actual", value: moneyText(summary.balance))
                    forecastStat(title: "Entradas previstas", value: "+" + moneyText(summary.income))
                }
                HStack(spacing: 12) {
                    forecastStat(title: "Salidas previstas", value: "−" + moneyText(summary.outflow))
                    forecastStat(title: "Saldo proyectado", value: moneyText(summary.projected))
                }
            }.padding(18).glassCard(16)
        }
    }
    private func forecastStat(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) { Text(LocalizedStringKey(title)).font(.ui(.caption)).foregroundStyle(theme.muted); Text(value).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink) }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(theme.raised).clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct AccountsView: View {
    var embedded = false
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) var theme
    @Environment(\.dismiss) private var dismiss
    @State private var showAdd = false
    @State private var editing: Account?
    @State private var reconciling: Account?
    private var digitalOrigins: Set<String> { ["paypal", "wise", "revolut", "international_bank"] }
    var body: some View {
        NavigationStack {
            List {
                if !store.accounts.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Total en cuentas").font(.ui(.subheadline)).foregroundStyle(Color(hex: 0xA9BBD6))
                        Text(moneyText(store.accountsTotalBase)).font(.sora(size: 34)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
                        Text(trf("%lld cuentas, convertido a %@", store.accounts.count, Money.symbol)).font(.ui(.caption)).foregroundStyle(Color(hex: 0xA9BBD6))
                    }
                    .padding(20).frame(maxWidth: .infinity, alignment: .leading)
                    .heroSurface(shadow: false)
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 20, trailing: 0)).listRowBackground(Color.clear)
                }
                if store.accounts.contains(where: { !digitalOrigins.contains($0.origin) }) {
                    Section("Bancos y efectivo") {
                        ForEach(store.accounts.filter { !digitalOrigins.contains($0.origin) }) { account in accountRow(account).listRowBackground(RowGlass()) }
                    }
                }
                if store.accounts.contains(where: { digitalOrigins.contains($0.origin) }) {
                    Section("Digitales e internacionales") {
                        ForEach(store.accounts.filter { digitalOrigins.contains($0.origin) }) { account in accountRow(account).listRowBackground(RowGlass()) }
                    }
                }
                if !store.transfers.isEmpty {
                    Section("Transferencias recientes") {
                        ForEach(store.transfers.prefix(6)) { transfer in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text((store.accounts.first { $0.id == transfer.fromId }?.name ?? "") + " → " + (store.accounts.first { $0.id == transfer.toId }?.name ?? "")).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                                    Text(transfer.date).font(.ui(.caption)).foregroundStyle(theme.muted)
                                }
                                Spacer()
                                Text(moneyText(Double(transfer.sourceCents) / 100, currency: transfer.sourceCurrency)).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(theme.ink)
                            }.listRowBackground(RowGlass())
                        }
                    }
                }
                if store.accounts.isEmpty { EmptyState(icon: "building.columns", title: "Sin cuentas todavía", message: "Agrega tus cuentas bancarias, tarjetas y efectivo para ver tu saldo total.", action: "Agregar cuenta") { showAdd = true }.listRowBackground(Color.clear).listRowSeparator(.hidden) }
            }
            .scrollContentBackground(.hidden).foregroundStyle(theme.ink).bottomFade().background(AuroraBackground())
            .navigationTitle("Cuentas")
            .toolbar {
                if !embedded { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
                ToolbarItem(placement: .topBarTrailing) { Button { showAdd = true } label: { Image(systemName: "plus") }.accessibilityLabel("Nueva cuenta") }
            }
            .sheet(isPresented: $showAdd) { AddAccountSheet() }
            .sheet(item: $editing) { account in AddAccountSheet(existing: account) }
            .sheet(item: $reconciling) { account in ReconcileSheet(account: account) }
        }
    }
    /// Mark color by account type, so two accounts at the same bank are told apart at a glance.
    private func markColors(_ account: Account) -> [Color] {
        switch account.accountType {
        case "savings": return [Color(hex: 0x0F7B6C), Color(hex: 0x064E4A)]
        case "wallet", "cash": return [Color(hex: 0xB45F0E), Color(hex: 0x78350F)]
        case "credit", "credit_card": return [Color(hex: 0x6D3FD1), Color(hex: 0x3B1A8F)]
        default: return [theme.navy, theme.accent]
        }
    }
    private func accountRow(_ account: Account) -> some View {
        HStack(spacing: 12) {
            Text(monogram(account.institution)).font(.ui(.caption, .bold)).frame(width: 40, height: 40).background(LinearGradient(colors: markColors(account), startPoint: .topLeading, endPoint: .bottomTrailing)).foregroundStyle(.white).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(account.institution).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                Text("\(account.name)\(account.lastFour.map { " · \($0)" } ?? "") · \(account.currency)").font(.ui(.caption)).foregroundStyle(theme.muted)
            }
            Spacer()
            Text(moneyText(account.balance, currency: account.currency)).font(.ui(.subheadline, .bold)).monospacedDigit().foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.7)
        }
        .contentShape(Rectangle())
        .onTapGesture { editing = account }
        .contextMenu {
            Button("Conciliar cuenta") { reconciling = account }
            Button("Editar cuenta") { editing = account }
            Button("Borrar cuenta", role: .destructive) { Task { await store.deleteAccount(account) } }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) { Task { await store.deleteAccount(account) } } label: { Label("Borrar", systemImage: "trash") }
            Button("Conciliar") { reconciling = account }.tint(theme.accent)
        }
    }
}

struct DebtSheet: View {
    let item: Debt?
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var type = "credit_card"
    @State private var currency = Money.base
    @State private var originalText = ""
    @State private var balanceText = ""
    @State private var aprText = ""
    @State private var minimumText = ""
    @State private var dueDayText = ""
    @State private var closingDayText = ""
    @State private var errorText: String?
    @State private var gate = SaveGate()
    private func saveTapped() {
        gate.run {
                                let original = typedAmount(originalText) ?? 0
                                let balance = typedAmount(balanceText) ?? 0
                                let apr = typedAmount(aprText) ?? 0
                                let minimum = typedAmount(minimumText) ?? 0
                                guard !name.trimmingCharacters(in: .whitespaces).isEmpty, original > 0 else { errorText = "Completa nombre y saldo original."; return }
                                guard dueDayText.isEmpty || dayOfMonth(dueDayText) != nil, closingDayText.isEmpty || dayOfMonth(closingDayText) != nil else { errorText = "El día debe estar entre 1 y 31."; return }
                                let debt = Debt(id: item?.id, name: name.trimmingCharacters(in: .whitespaces), debtType: type, currency: currency, originalCents: Cents.from(original), currentCents: Cents.from(balance), apr: apr, minimumCents: Cents.from(minimum), dueDay: dayOfMonth(dueDayText), closingDay: dayOfMonth(closingDayText))
                                if await store.saveDebt(debt) { dismiss() } else { errorText = "No pudimos guardar la deuda." }
                            }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section { AmountHero(title: "Saldo pendiente", text: $balanceText, currency: currency) }
                Section(item == nil ? "Nueva deuda" : "Editar deuda") {
                    TextField("Nombre", text: $name)
                    Picker("Tipo", selection: $type) { Text("Tarjeta de crédito").tag("credit_card"); Text("Préstamo personal").tag("personal_loan"); Text("Préstamo vehículo").tag("auto_loan"); Text("Hipoteca").tag("mortgage"); Text("Otro").tag("other") }
                    Picker("Moneda", selection: $currency) { ForEach(Store.currencyCodes, id: \.self) { Text("\($0) · \(CurrencyInfo.name($0))").tag($0) } }
                    TextField("Saldo original", text: $originalText).keyboardType(.decimalPad)
                }.listRowBackground(RowGlass())
                Section("Pago y fechas") {
                    TextField("Tasa anual (APR)", text: $aprText).keyboardType(.decimalPad)
                    TextField("Pago mínimo", text: $minimumText).keyboardType(.decimalPad)
                    TextField("Día de pago (1-31)", text: $dueDayText).keyboardType(.numberPad)
                    TextField("Día de corte (opcional)", text: $closingDayText).keyboardType(.numberPad)
                }.listRowBackground(RowGlass())
                if let errorText { Text(tr(errorText)).foregroundStyle(.red).listRowBackground(RowGlass()) }
            }
            .sheetBackdrop().dismissKeyboardOnScroll()
            .navigationTitle(item == nil ? "Nueva deuda" : "Editar deuda")
            .pinnedAction("Guardar deuda", enabled: !(name.trimmingCharacters(in: .whitespaces).isEmpty)) { saveTapped() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar deuda") { saveTapped() }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                if let item {
                    name = item.name; type = item.debtType; currency = item.currency
                    originalText = "\(Double(item.originalCents) / 100)"; balanceText = "\(item.balance)"; aprText = "\(item.apr)"; minimumText = "\(item.minimum)"
                    dueDayText = item.dueDay.map(String.init) ?? ""; closingDayText = item.closingDay.map(String.init) ?? ""
                }
            }
        }
    }
}

struct EditTransactionSheet: View {
    let tx: Tx
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var merchant = ""
    @State private var amountText = ""
    @State private var isIncome = false
    @State private var category = "Alimentación"
    @State private var account = ""
    @State private var date = Date()
    @State private var tagsText = ""
    @State private var reviewed = true
    @State private var errorText: String?
    @State private var gate = SaveGate()
    private var valid: Bool { !merchant.trimmingCharacters(in: .whitespaces).isEmpty && (typedAmount(amountText) ?? 0) > 0 }
    private func saveTapped() {
        let amount = typedAmount(amountText) ?? 0
                            guard amount > 0, !merchant.trimmingCharacters(in: .whitespaces).isEmpty else { errorText = "Completa descripción y monto."; return }
                            let formatter = Fmt.day
                            let tags = tagsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                            gate.run { if await store.editTransaction(tx, merchant: merchant.trimmingCharacters(in: .whitespaces), cents: Cents.from(isIncome ? amount : -amount), category: category, account: account, date: formatter.string(from: date), tags: tags, reviewed: reviewed) { dismiss() } else { errorText = "No pudimos guardar el cambio." } }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section { AmountHero(title: isIncome ? "Monto del ingreso" : "Monto del gasto", text: $amountText, currency: tx.currency) }
                Section("Movimiento") {
                    TextField("Descripción", text: $merchant)
                    CategoryPicker(title: "Categoría", selection: $category, income: nil)
                    TextField("Cuenta", text: $account)
                    DatePicker("Fecha", selection: $date, displayedComponents: .date)
                    TextField("Etiquetas (separadas por coma)", text: $tagsText)
                    Toggle("Marcar como revisado", isOn: $reviewed)
                }.listRowBackground(RowGlass())
                if let errorText { Text(tr(errorText)).foregroundStyle(.red).listRowBackground(RowGlass()) }
            }
            .sheetBackdrop().dismissKeyboardOnScroll()
            .safeAreaInset(edge: .top, spacing: 0) { TypeChipBar(isIncome: $isIncome) }
            .navigationTitle("Editar movimiento")
            .pinnedAction("Guardar", enabled: valid) { saveTapped() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { saveTapped() }.disabled(!valid)
                }
            }
            .onAppear {
                merchant = tx.merchant; amountText = "\(abs(tx.amount))"; isIncome = tx.amount >= 0; category = tx.category; account = tx.accountName; reviewed = tx.reviewed
                tagsText = (tx.tags ?? []).joined(separator: ", ")
                let formatter = Fmt.day
                if let parsed = formatter.date(from: tx.occurredOn) { date = parsed }
            }
        }
    }
}

struct BudgetEditSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var texts: [String: String] = [:]
    @State private var rollovers: [String: Bool] = [:]
    @State private var gate = SaveGate()
    @Environment(\.cuadraTheme) private var theme
    private let categories = ["Vivienda", "Alimentación", "Transporte", "Hogar y servicios", "Salud", "Vida y ocio", "Educación", "Entretenimiento"]
    private var income: Double { Aggregates.totals(store.transactions, monthPrefix: Fmt.month.string(from: Date())) { store.converted($0, from: $1) }.income }
    private var assigned: Double { categories.reduce(0) { $0 + (Double((texts[$1] ?? "").replacingOccurrences(of: ",", with: ".")) ?? 0) } }
    private func saveTapped() {
        let formatter = Fmt.month
                            let items = categories.map { category in (category: category, cents: BudgetMath.plannedCents(texts[category] ?? ""), rollover: rollovers[category] ?? false) }
                            gate.run { if await store.saveBudgets(month: formatter.string(from: Date()), items: items) { dismiss() } }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    let left = income - assigned
                    LabeledContent("Ingresos del mes", value: moneyText(income))
                    LabeledContent("Asignado", value: moneyText(assigned))
                    HStack {
                        Text("Por asignar").fontWeight(.semibold)
                        Spacer()
                        Text((left < 0 ? "−" : "") + moneyText(abs(left))).fontWeight(.bold).monospacedDigit()
                            .foregroundStyle(abs(left) < 0.005 ? Color(hex: 0x2F9E6E) : (left < 0 ? theme.dangerText : theme.orange))
                    }
                    .accessibilityElement(children: .combine)
                    Text(LocalizedStringKey(abs(left) < 0.005 ? "Todo tu dinero tiene un destino." : (left < 0 ? "Asignaste más de lo que ganaste este mes." : "Todavía queda dinero sin destino."))).font(.ui(.caption)).foregroundStyle(.secondary)
                } header: { Text("Presupuesto base cero") }.listRowBackground(RowGlass())
                Section("Asigna todo tu dinero") {
                    ForEach(categories, id: \.self) { category in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack { Circle().fill(categoryColor(category)).frame(width: 10, height: 10); Text(tr(category)).fontWeight(.semibold) }
                            HStack {
                                TextField(trf("Plan (%@)", Money.symbol), text: binding(for: category)).keyboardType(.decimalPad)
                                Toggle("Rollover", isOn: bindingBool(for: category)).labelsHidden()
                            }
                            Text(LocalizedStringKey(rollovers[category] == true ? "El sobrante pasa al mes siguiente" : "Sin rollover")).font(.ui(.caption)).foregroundStyle(.secondary)
                        }
                    }
                }.listRowBackground(RowGlass())
            }
            .sheetBackdrop().dismissKeyboardOnScroll()
            .navigationTitle("Editar presupuesto")
            .pinnedAction("Guardar plan", enabled: true) { saveTapped() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar plan") { saveTapped() }
                }
            }
            .onAppear {
                for category in categories {
                    let row = store.budgets.first { $0.category == category }
                    texts[category] = row.map { "\(Double($0.plannedCents) / 100)" } ?? ""
                    rollovers[category] = row?.rollover ?? false
                }
            }
        }
    }
    private func binding(for category: String) -> Binding<String> { Binding(get: { texts[category] ?? "" }, set: { texts[category] = $0 }) }
    private func bindingBool(for category: String) -> Binding<Bool> { Binding(get: { rollovers[category] ?? false }, set: { rollovers[category] = $0 }) }
}

/// Statement close, first day to buy and days to pay, as on the web.
func closingInfo(_ debt: Debt) -> String? {
    guard let closingDay = debt.closingDay else { return nil }
    let calendar = Calendar.current
    let today = calendar.startOfDay(for: Date())
    func clamp(_ day: Int) -> Int { min(max(day, 1), 28) }
    let parts = calendar.dateComponents([.year, .month], from: today)
    guard var closing = calendar.date(from: DateComponents(year: parts.year, month: parts.month, day: clamp(closingDay))) else { return nil }
    if closing < today, let next = calendar.date(byAdding: .month, value: 1, to: closing) { closing = next }
    guard let bestStart = calendar.date(byAdding: .day, value: 1, to: closing) else { return nil }
    let startParts = calendar.dateComponents([.year, .month], from: bestStart)
    guard var due = calendar.date(from: DateComponents(year: startParts.year, month: startParts.month, day: clamp(debt.dueDay ?? 1))) else { return nil }
    if due < bestStart, let next = calendar.date(byAdding: .month, value: 1, to: due) { due = next }
    let grace = calendar.dateComponents([.day], from: bestStart, to: due).day ?? 0
    let format = { (date: Date) in Spanish.dayMonth.string(from: date).replacingOccurrences(of: ".", with: "") }
    return trf("Corte %@ · mejor día de compra %@ · %lld días para pagar", format(closing), format(bestStart), grace)
}
