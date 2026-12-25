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

struct AccountsView: View {
    var embedded = false
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) var theme
    @Environment(\.dismiss) private var dismiss
    @State private var showAdd = false
    @State private var showTransfer = false
    @State private var showReconciliationCenter = false
    @State private var editing: Account?
    @State private var reconciling: Account?
    @State private var detail: Account?
    @State private var editingTransfer: Transfer?
    @State private var deletingTransfer: Transfer?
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
                            Button { editingTransfer = transfer } label: {
                                HStack {
                                    Image(systemName: "arrow.left.arrow.right").foregroundStyle(theme.accent)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text((store.accounts.first { $0.id == transfer.fromId }?.name ?? "") + " → " + (store.accounts.first { $0.id == transfer.toId }?.name ?? "")).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                                        Text(transfer.date).font(.ui(.caption)).foregroundStyle(theme.muted)
                                    }
                                    Spacer()
                                    Text(moneyText(Double(transfer.sourceCents) / 100, currency: transfer.sourceCurrency)).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(theme.ink)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Editar transferencia")
                            .listRowBackground(RowGlass())
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) { deletingTransfer = transfer } label: { Label("Borrar", systemImage: "trash") }
                            }
                        }
                    }
                }
                if store.accounts.isEmpty { EmptyState(icon: "building.columns", title: "Sin cuentas todavía", message: "Agrega tus cuentas bancarias, tarjetas y efectivo para ver tu saldo total.", action: "Agregar cuenta") { showAdd = true }.listRowBackground(Color.clear).listRowSeparator(.hidden) }
            }
            .scrollContentBackground(.hidden).foregroundStyle(theme.ink).bottomFade().background(AuroraBackground())
            .navigationTitle("Cuentas")
            .toolbar {
                if !embedded { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showTransfer = true } label: {
                        Image(systemName: "arrow.left.arrow.right")
                    }
                    .accessibilityLabel("Transferir entre cuentas")
                    .help("Transferir entre cuentas")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showReconciliationCenter = true } label: {
                        Image(systemName: "checkmark.seal")
                    }
                    .accessibilityLabel("Centro de conciliación")
                }
                ToolbarItem(placement: .topBarTrailing) { Button { showAdd = true } label: { Image(systemName: "plus") }.accessibilityLabel("Nueva cuenta") }
            }
            .sheet(isPresented: $showAdd) { AddAccountSheet() }
            .sheet(isPresented: $showTransfer) { TransferSheet() }
            .sheet(item: $editingTransfer) { transfer in EditTransferSheet(transfer: transfer) }
            .sheet(isPresented: $showReconciliationCenter) { ReconciliationCenterView() }
            .sheet(item: $editing) { account in AddAccountSheet(existing: account) }
            .sheet(item: $reconciling) { account in ReconcileSheet(account: account) }
            .sheet(item: $detail) { account in AccountDetailView(account: account) }
            .confirmationDialog("¿Borrar esta transferencia?", isPresented: Binding(get: { deletingTransfer != nil }, set: { if !$0 { deletingTransfer = nil } }), titleVisibility: .visible) {
                Button("Borrar", role: .destructive) {
                    guard let transfer = deletingTransfer else { return }
                    Task { _ = await store.deleteTransfer(transfer); deletingTransfer = nil }
                }
                Button("Cancelar", role: .cancel) { deletingTransfer = nil }
            } message: {
                Text("Se revertirán los dos saldos y se quitará el movimiento.")
            }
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
        .onTapGesture { detail = account }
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
    @State private var scope: Scope?
    @State private var errorText: String?
    @State private var gate = SaveGate()
    @State private var showSplit = false
    private var valid: Bool { !merchant.trimmingCharacters(in: .whitespaces).isEmpty && (typedAmount(amountText) ?? 0) > 0 }
    private func saveTapped() {
        let amount = typedAmount(amountText) ?? 0
                            guard amount > 0, !merchant.trimmingCharacters(in: .whitespaces).isEmpty else { errorText = "Completa descripción y monto."; return }
                            let formatter = Fmt.day
                            let tags = tagsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                            gate.run { if await store.editTransaction(tx, merchant: merchant.trimmingCharacters(in: .whitespaces), cents: Cents.from(isIncome ? amount : -amount), category: category, account: account, date: formatter.string(from: date), tags: tags, reviewed: reviewed) { store.setScope(transaction: tx, scope); dismiss() } else { errorText = "No pudimos guardar el cambio." } }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section { AmountHero(title: isIncome ? "Monto del ingreso" : "Monto del gasto", text: $amountText, currency: tx.currency) }
                Section("Movimiento") {
                    TextField("Descripción", text: $merchant)
                    CategoryPicker(title: "Categoría", selection: $category, income: nil)
                    let guesses = Learner.suggestTop(merchant: merchant, income: isIncome, history: store.transactions, corrections: store.corrections, rules: store.rules).filter { $0.category != category }
                    if !guesses.isEmpty { GuessChips(guesses: guesses) { category = $0 }.listRowBackground(RowGlass()).listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16)) }
                    TextField("Cuenta", text: $account)
                    DatePicker("Fecha", selection: $date, displayedComponents: .date)
                    TextField("Etiquetas (separadas por coma)", text: $tagsText)
                    Toggle("Marcar como revisado", isOn: $reviewed)
                    Button { showSplit = true } label: { Label("Dividir", systemImage: "rectangle.split.3x1").frame(minHeight: 44) }
                }.listRowBackground(RowGlass())
                ScopePickerSection(selection: $scope, inherit: "Igual que la cuenta")
                ShareToHouseholdSection(tx: tx)
                ReceiptSection(tx: tx)
                if let errorText { Text(tr(errorText)).foregroundStyle(.red).listRowBackground(RowGlass()) }
            }
            .sheetBackdrop().dismissKeyboardOnScroll()
            .sheet(isPresented: $showSplit) { SplitSheet(tx: tx) }
            .safeAreaInset(edge: .top, spacing: 0) { TypeChipBar(isIncome: $isIncome) }
            .navigationTitle("Editar movimiento")
            .pinnedAction("Guardar", enabled: valid) { saveTapped() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
            }
            .onAppear {
                merchant = tx.merchant; amountText = "\(abs(tx.amount))"; isIncome = tx.amount >= 0; category = tx.category; account = tx.accountName; reviewed = tx.reviewed; scope = tx.id.flatMap { store.scopes.transactions[$0] }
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
    @State private var addedCategories: [String] = []
    @State private var newCategoryText = ""
    @State private var gate = SaveGate()
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private let defaultCategories = ["Vivienda", "Alimentación", "Transporte", "Hogar y servicios", "Salud", "Vida y ocio", "Educación", "Entretenimiento"]
    private var categories: [String] {
        var result = defaultCategories
        for category in (store.budgets + store.lastMonthBudgets).map(\.category) where !category.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !result.contains(category) { result.append(category) }
        for category in addedCategories where !result.contains(category) { result.append(category) }
        return result
    }
    private var income: Double { Aggregates.totals(store.transactions, monthPrefix: Fmt.month.string(from: Date())) { store.converted($0, from: $1) }.income }
    private var assigned: Double { categories.reduce(0) { $0 + (Double((texts[$1] ?? "").replacingOccurrences(of: ",", with: ".")) ?? 0) } }
    private var historyMonths: [String] {
        let calendar = Calendar.current
        return (1...3).compactMap { offset in
            guard let date = calendar.date(byAdding: .month, value: -offset, to: Date()) else { return nil }
            return Fmt.month.string(from: date)
        }
    }
    private func recommendation(for category: String) -> Int? {
        let aliases = Catalog.budgetCategories(for: category)
        let samples = historyMonths.map { month in
            Cents.from(Aggregates.spent(in: aliases, monthPrefix: month, store.transactions) { store.converted($0, from: $1) })
        }.filter { $0 > 0 }
        return BudgetMath.averageCents(samples)
    }
    private var fixedCategories: Set<String> { ["Vivienda", "Hogar y servicios", "Salud" ] }
    private var fixedPlan: Double { categories.filter { fixedCategories.contains($0) }.reduce(0) { $0 + (Double((texts[$1] ?? "").replacingOccurrences(of: ",", with: ".")) ?? 0) } }
    private var flexiblePlan: Double { max(0, assigned - fixedPlan) }
    private var canCopyLastPlan: Bool { !store.lastMonthBudgets.isEmpty }
    private func copyLastPlan() {
        for category in categories {
            if let row = store.lastMonthBudgets.first(where: { $0.category == category }) {
                texts[category] = String(format: "%.2f", Double(row.plannedCents) / 100)
                rollovers[category] = row.rollover ?? false
            }
        }
    }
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
                    if canCopyLastPlan {
                        Button { copyLastPlan() } label: {
                            Label("Usar el plan anterior", systemImage: "arrow.counterclockwise")
                                .font(.ui(.subheadline, .semibold))
                                .frame(maxWidth: .infinity, minHeight: 40)
                        }
                        .buttonStyle(.bordered)
                        .tint(theme.accent)
                        .accessibilityHint("Carga el plan anterior sin guardarlo")
                    }
                } header: { Text("Presupuesto base cero") }.listRowBackground(RowGlass())
                Section("Asigna todo tu dinero") {
                    ForEach(categories, id: \.self) { category in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack { Circle().fill(categoryColor(category)).frame(width: 10, height: 10); Text(tr(category)).fontWeight(.semibold) }
                            (dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))) {
                                TextField(trf("Plan (%@)", Money.symbol), text: binding(for: category)).keyboardType(.decimalPad)
                                Toggle("Rollover", isOn: bindingBool(for: category))
                                    .labelsHidden()
                                    .accessibilityLabel("Rollover")
                            }
                            Text(LocalizedStringKey(rollovers[category] == true ? "El sobrante pasa al mes siguiente" : "Sin rollover")).font(.ui(.caption)).foregroundStyle(.secondary)
                        }
                    }
                }.listRowBackground(RowGlass())
                Section {
                    HStack(spacing: 10) {
                        TextField("Nombre de categoría", text: $newCategoryText)
                            .textInputAutocapitalization(.sentences)
                        Button {
                            let name = newCategoryText.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard name.count >= 2, !categories.contains(name) else { return }
                            addedCategories.append(name)
                            texts[name] = ""
                            newCategoryText = ""
                        } label: {
                            Image(systemName: "plus.circle.fill").font(.ui(.title3, .semibold))
                        }
                        .disabled(newCategoryText.trimmingCharacters(in: .whitespacesAndNewlines).count < 2 || categories.contains(newCategoryText.trimmingCharacters(in: .whitespacesAndNewlines)))
                        .accessibilityLabel("Agregar categoría")
                    }
                } header: { Text("Categoría personalizada") } footer: { Text("La categoría se guardará junto con tu plan al pulsar Guardar.") }
                    .listRowBackground(RowGlass())
                if categories.contains(where: { recommendation(for: $0) != nil }) {
                    Section {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Basado en tus últimos tres meses")
                                .font(.ui(.caption, .semibold))
                                .foregroundStyle(theme.muted)
                            ForEach(categories, id: \.self) { category in
                                if let cents = recommendation(for: category) {
                                    HStack(spacing: 10) {
                                        Circle().fill(categoryColor(category)).frame(width: 8, height: 8)
                                        Text(tr(category)).font(.ui(.subheadline, .medium))
                                        Spacer(minLength: 6)
                                        Text(moneyText(Double(cents) / 100)).font(.ui(.subheadline, .semibold)).monospacedDigit()
                                        Button("Usar") { texts[category] = String(format: "%.2f", Double(cents) / 100) }
                                            .font(.ui(.caption, .semibold))
                                            .foregroundStyle(theme.accent)
                                            .buttonStyle(.borderless)
                                    }
                                    .accessibilityElement(children: .combine)
                                    .accessibilityHint("Aplica este promedio al plan")
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    } header: { Text("Sugerencias") } footer: { Text("Solo se aplican si las eliges. No cambian tus movimientos.") }
                        .listRowBackground(RowGlass())
                }
                Section {
                    LabeledContent("Gastos fijos", value: moneyText(fixedPlan))
                    LabeledContent("Gastos flexibles", value: moneyText(flexiblePlan))
                    LabeledContent("Categorías con rollover", value: "\(rollovers.values.filter { $0 }.count)")
                } header: { Text("Vista del plan") } footer: { Text("Usa esta vista para equilibrar lo esencial y lo que puede variar.") }
                    .listRowBackground(RowGlass())
            }
            .sheetBackdrop().dismissKeyboardOnScroll()
            .navigationTitle("Editar presupuesto")
            .pinnedAction("Guardar plan", enabled: true) { saveTapped() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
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

struct BudgetReviewSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.cuadraTheme) private var theme
    private var month: String { Fmt.month.string(from: Date()) }
    private var unreviewed: Int { store.transactions.filter { $0.occurredOn.hasPrefix(month) && !$0.reviewed }.count }
    private var overPlan: Int {
        store.budgets.filter { row in
            let spent = Aggregates.spent(in: Catalog.budgetCategories(for: row.category), monthPrefix: month, store.transactions) { store.converted($0, from: $1) }
            return spent > Double(row.plannedCents) / 100
        }.count
    }
    private var unplanned: Int {
        let planned = Set(store.budgets.map(\.category))
        return Catalog.frequent(store.transactions.filter { $0.occurredOn.hasPrefix(month) && $0.amount < 0 }, income: false, limit: 100)
            .filter { category in
                !planned.contains(category) && !store.budgets.contains { row in Catalog.budgetCategories(for: row.category).contains(category) }
            }.count
    }
    private var total: Int { unreviewed + overPlan + unplanned }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Revisión del mes").font(.ui(.title2, .bold)).foregroundStyle(theme.ink)
                        Text(total == 0 ? "Todo está al día." : trf("%lld puntos necesitan atención", total)).font(.ui(.subheadline)).foregroundStyle(total == 0 ? theme.incomeText : theme.muted)
                    }
                    .padding(18).frame(maxWidth: .infinity, alignment: .leading).noticeCard(16)
                    reviewRow(icon: "checkmark.circle", title: "Movimientos sin revisar", count: unreviewed, note: "Confirma categoría y cuenta")
                    reviewRow(icon: "exclamationmark.triangle", title: "Categorías excedidas", count: overPlan, note: "Ajusta el plan o revisa el gasto")
                    reviewRow(icon: "questionmark.circle", title: "Gastos sin categoría de plan", count: unplanned, note: "Asigna una categoría para verlos en el presupuesto")
                }.padding(16)
            }
            .background(AuroraBackground())
            .navigationTitle("Revisión")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
        }
    }
    private func reviewRow(icon: String, title: String, count: Int, note: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.ui(.headline)).foregroundStyle(count == 0 ? theme.incomeText : theme.orange).frame(width: 32, height: 32).background((count == 0 ? theme.incomeText : theme.orange).opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 3) { Text(title).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink); Text(count == 0 ? "Sin pendientes" : note).font(.ui(.caption)).foregroundStyle(theme.muted) }
            Spacer(minLength: 8)
            Text("\(count)").font(.ui(.headline, .semibold)).monospacedDigit().foregroundStyle(theme.ink)
        }.padding(14).noticeCard(14).accessibilityElement(children: .combine)
    }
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
