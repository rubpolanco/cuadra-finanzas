import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ImportedRow { var merchant: String; var amount: Double; var category: String; var date: String }

func parseCsvText(_ text: String) -> [[String]] {
    var rows: [[String]] = []
    var row: [String] = []
    var cell = ""
    var quoted = false
    let chars = Array(text)
    var index = 0
    while index < chars.count {
        let ch = chars[index]
        if quoted {
            if ch == "\"" && index + 1 < chars.count && chars[index + 1] == "\"" { cell.append("\""); index += 1 }
            else if ch == "\"" { quoted = false }
            else { cell.append(ch) }
        } else if ch == "\"" { quoted = true }
        else if ch == "," { row.append(cell); cell = "" }
        else if ch == "\n" { row.append(cell); rows.append(row); row = []; cell = "" }
        else if ch != "\r" { cell.append(ch) }
        index += 1
    }
    if !cell.isEmpty || !row.isEmpty { row.append(cell); rows.append(row) }
    return rows.filter { $0.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }
}

func parseImportAmount(_ raw: String) -> Double {
    var text = raw.replacingOccurrences(of: "RD$", with: "").replacingOccurrences(of: "$", with: "").trimmingCharacters(in: .whitespaces)
    let negative = text.hasPrefix("(")
    text = text.replacingOccurrences(of: "(", with: "").replacingOccurrences(of: ")", with: "").replacingOccurrences(of: " ", with: "")
    if text.contains(",") && text.contains(".") { text = text.replacingOccurrences(of: ",", with: "") }
    else if text.contains(",") { text = text.replacingOccurrences(of: ",", with: ".") }
    return (Double(text) ?? 0) * (negative ? -1 : 1)
}

func parseImportDate(_ raw: String) -> String {
    let text = raw.trimmingCharacters(in: .whitespaces)
    if text.count >= 10 {
        let prefix = String(text.prefix(10))
        let parts = prefix.split(separator: "-")
        if parts.count == 3 && parts[0].count == 4 { return prefix }
    }
    let parts = text.split(whereSeparator: { $0 == "/" || $0 == "-" }).map(String.init)
    guard parts.count == 3, let first = Int(parts[0]), let second = Int(parts[1]), let yearRaw = Int(parts[2]) else { return "" }
    let year = parts[2].count == 2 ? 2000 + yearRaw : yearRaw
    let day = first > 12 ? first : second
    let month = first > 12 ? second : first
    guard (1...31).contains(day), (1...12).contains(month) else { return "" }
    return String(format: "%04d-%02d-%02d", year, month, day)
}

func normalizeImportedCsv(_ rows: [[String]]) -> [ImportedRow] {
    guard let headRow = rows.first else { return [] }
    let head = headRow.map { $0.lowercased() }
    func find(_ keys: [String]) -> Int { head.firstIndex { cell in keys.contains { cell.contains($0) } } ?? -1 }
    let dateIdx = find(["fecha", "date"])
    let descIdx = find(["desc", "comercio", "merchant", "concepto", "detalle"])
    let amountIdx = find(["monto", "amount", "valor"])
    let debitIdx = find(["debito", "débito", "debit", "salida"])
    let creditIdx = find(["credito", "crédito", "credit", "entrada", "abono"])
    let catIdx = find(["categoria", "categoría", "category"])
    guard descIdx >= 0, amountIdx >= 0 || debitIdx >= 0 || creditIdx >= 0 else { return [] }
    let formatter = DateFormatter(); formatter.dateFormat = "yyyy-MM-dd"; formatter.locale = Locale(identifier: "en_US_POSIX")
    let today = formatter.string(from: Date())
    var output: [ImportedRow] = []
    for row in rows.dropFirst() {
        func cell(_ index: Int) -> String { (index >= 0 && index < row.count) ? row[index] : "" }
        var amount = amountIdx >= 0 ? parseImportAmount(cell(amountIdx)) : Double.nan
        if !amount.isFinite {
            let debit = debitIdx >= 0 ? abs(parseImportAmount(cell(debitIdx))) : 0
            let credit = creditIdx >= 0 ? abs(parseImportAmount(cell(creditIdx))) : 0
            amount = credit - debit
        }
        let merchant = cell(descIdx).trimmingCharacters(in: .whitespaces)
        let parsedDate = dateIdx >= 0 ? parseImportDate(cell(dateIdx)) : today
        let category = catIdx >= 0 && !cell(catIdx).trimmingCharacters(in: .whitespaces).isEmpty ? cell(catIdx).trimmingCharacters(in: .whitespaces) : "Sin categoría"
        guard !merchant.isEmpty, amount.isFinite, amount != 0, !parsedDate.isEmpty else { continue }
        output.append(ImportedRow(merchant: merchant, amount: amount, category: category, date: parsedDate))
        if output.count >= 500 { break }
    }
    return output
}

func advanceDateString(_ dateString: String, frequency: String) -> String {
    let formatter = DateFormatter(); formatter.dateFormat = "yyyy-MM-dd"; formatter.locale = Locale(identifier: "en_US_POSIX")
    guard let date = formatter.date(from: dateString) else { return dateString }
    let component: Calendar.Component = frequency == "weekly" ? .day : frequency == "yearly" ? .year : .month
    let amount = frequency == "weekly" ? 7 : 1
    let next = Calendar.current.date(byAdding: component, value: amount, to: date) ?? date
    return formatter.string(from: next)
}

func detectRecurringSuggestions(transactions: [Tx], existing: [RecurringItem]) -> [RecurringItem] {
    var groups: [String: [Tx]] = [:]
    for tx in transactions where tx.amount < 0 && !tx.occurredOn.isEmpty {
        let key = "\(tx.merchant.trimmingCharacters(in: .whitespaces).lowercased())|\(tx.currency)"
        groups[key, default: []].append(tx)
    }
    let formatter = DateFormatter(); formatter.dateFormat = "yyyy-MM-dd"; formatter.locale = Locale(identifier: "en_US_POSIX")
    var suggestions: [RecurringItem] = []
    for items in groups.values {
        let dates = items.map(\.occurredOn).sorted()
        guard let first = dates.first, let last = dates.last, let firstDate = formatter.date(from: first), let lastDate = formatter.date(from: last) else { continue }
        let distinctMonths = Set(dates.map { String($0.prefix(7)) }).count
        let spanDays = Calendar.current.dateComponents([.day], from: firstDate, to: lastDate).day ?? 0
        guard distinctMonths >= 3 || (items.count >= 4 && spanDays >= 20) else { continue }
        let merchant = items[0].merchant
        if existing.contains(where: { $0.name.trimmingCharacters(in: .whitespaces).lowercased() == merchant.trimmingCharacters(in: .whitespaces).lowercased() }) { continue }
        let amounts = items.map { abs($0.amount) }.sorted()
        let median = amounts[amounts.count / 2]
        var gaps: [Int] = []
        for index in 1..<dates.count {
            if let a = formatter.date(from: dates[index - 1]), let b = formatter.date(from: dates[index]) { gaps.append(Calendar.current.dateComponents([.day], from: a, to: b).day ?? 0) }
        }
        let averageGap = gaps.isEmpty ? 30 : gaps.reduce(0, +) / gaps.count
        let frequency = averageGap <= 10 ? "weekly" : "monthly"
        var categoryCounts: [String: Int] = [:]
        for item in items { categoryCounts[item.category, default: 0] += 1 }
        let category = categoryCounts.max(by: { $0.value < $1.value })?.key ?? "Servicios"
        suggestions.append(RecurringItem(id: nil, name: merchant, amountCents: Int((median * 100).rounded()), currency: items[0].currency, category: category, accountId: nil, type: "expense", frequency: frequency, nextOn: advanceDateString(last, frequency: frequency), active: true))
        if suggestions.count >= 5 { break }
    }
    return suggestions
}

func freqLabel(_ frequency: String) -> String { frequency == "weekly" ? "Semanal" : frequency == "yearly" ? "Anual" : "Mensual" }

struct RecurringView: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) var theme
    @State private var filter = "all"
    @State private var editing: RecurringItem?
    @State private var showAdd = false
    private var filtered: [RecurringItem] { filter == "all" ? store.recurringItems : store.recurringItems.filter { $0.type == filter } }
    private var monthlyCost: Double { store.recurringItems.filter { $0.active && $0.type != "income" }.reduce(0) { $0 + store.converted($1.amount * monthlyFactor($1), from: $1.currency) } }
    private func monthlyFactor(_ item: RecurringItem) -> Double { item.frequency == "weekly" ? 52.0 / 12.0 : item.frequency == "yearly" ? 1.0 / 12.0 : 1 }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Picker("Filtro", selection: $filter) { Text("Todos").tag("all"); Text("Gastos").tag("expense"); Text("Ingresos").tag("income") }.pickerStyle(.segmented)
                    HStack(spacing: 12) {
                        summaryCard(title: "Costo mensual", value: monthlyCost)
                        summaryCard(title: "Costo anual", value: monthlyCost * 12)
                    }
                    suggestionsSection
                    itemsList
                }.padding(16)
            }
            .background(theme.paper.ignoresSafeArea())
            .navigationTitle("Recurrentes")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { showAdd = true } label: { Image(systemName: "plus") } } }
            .sheet(isPresented: $showAdd) { RecurringSheet(item: nil) }
            .sheet(item: $editing) { item in RecurringSheet(item: item) }
            .refreshable { await store.load() }
        }
    }
    private func summaryCard(title: String, value: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) { Text(title).font(.caption).foregroundStyle(theme.muted); Text(moneyText(value)).font(.title3.weight(.bold)).foregroundStyle(theme.ink) }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading).background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(theme.line))
    }
    @ViewBuilder private var suggestionsSection: some View {
        let suggestions = detectRecurringSuggestions(transactions: store.transactions, existing: store.recurringItems)
        if !suggestions.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Suscripciones detectadas").font(.headline).foregroundStyle(theme.ink)
                ForEach(Array(suggestions.enumerated()), id: \.offset) { _, suggestion in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) { Text(suggestion.name).font(.subheadline.weight(.semibold)).foregroundStyle(theme.ink); Text("\(suggestion.frequency == "weekly" ? "Semanal" : "Mensual") · \(suggestion.category)").font(.caption).foregroundStyle(theme.muted) }
                        Spacer()
                        Text(moneyText(suggestion.amount, currency: suggestion.currency)).font(.subheadline.weight(.semibold)).foregroundStyle(theme.ink)
                        Button("Agregar") { Task { _ = await store.saveRecurring(suggestion) } }.buttonStyle(.bordered).tint(theme.accent)
                    }.padding(14).background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(theme.line))
                }
            }
        }
    }
    @ViewBuilder private var itemsList: some View {
        if filtered.isEmpty {
            ContentUnavailableView("Sin recurrentes", systemImage: "calendar", description: Text("Agrega un cobro o ingreso recurrente con el botón +."))
        } else {
            VStack(spacing: 0) {
                ForEach(filtered) { item in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.name).font(.subheadline.weight(.semibold)).foregroundStyle(theme.ink)
                            Text(item.category + " · " + freqLabel(item.frequency) + " · " + item.nextOn).font(.caption).foregroundStyle(theme.muted)
                        }
                        Spacer()
                        Text((item.type == "income" ? "+" : "−") + moneyText(item.amount, currency: item.currency)).font(.subheadline.weight(.semibold)).foregroundStyle(item.type == "income" ? Color(hex: 0x2F9E6E) : theme.ink)
                        if !item.active { Text("Pausado").font(.caption2.weight(.semibold)).padding(.horizontal, 7).padding(.vertical, 3).background(theme.raised).foregroundStyle(theme.muted).clipShape(Capsule()) }
                    }
                    .padding(14)
                    .contentShape(Rectangle())
                    .onTapGesture { editing = item }
                    .swipeActions(edge: .leading) { Button(item.active ? "Pausar" : "Reanudar") { Task { await store.toggleRecurringActive(item) } }.tint(.orange) }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) { Button(role: .destructive) { Task { await store.deleteRecurring(item) } } label: { Label("Borrar", systemImage: "trash") } }
                    .contextMenu { Button("Editar") { editing = item }; Button(item.active ? "Pausar" : "Reanudar") { Task { await store.toggleRecurringActive(item) } } }
                    Divider().overlay(theme.line)
                }
            }.background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.line))
        }
    }
}

struct RecurringSheet: View {
    let item: RecurringItem?
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var amountText = ""
    @State private var category = "Entretenimiento"
    @State private var frequency = "monthly"
    @State private var nextOn = Date()
    @State private var isIncome = false
    @State private var active = true
    var body: some View {
        NavigationStack {
            Form {
                Picker("Tipo", selection: $isIncome) { Text("Gasto").tag(false); Text("Ingreso").tag(true) }.pickerStyle(.segmented)
                Section("Recurrente") {
                    TextField("Nombre", text: $name)
                    TextField("Monto", text: $amountText).keyboardType(.decimalPad)
                    Picker("Categoría", selection: $category) { ForEach(["Alimentación", "Transporte", "Hogar", "Salud", "Entretenimiento", "Servicios", "Compras", "Ingresos"], id: \.self) { Text($0).tag($0) } }
                    Picker("Frecuencia", selection: $frequency) { Text("Semanal").tag("weekly"); Text("Mensual").tag("monthly"); Text("Anual").tag("yearly") }
                    DatePicker("Próxima fecha", selection: $nextOn, displayedComponents: .date)
                    Toggle("Activo", isOn: $active)
                }
            }
            .navigationTitle(item == nil ? "Nuevo recurrente" : "Editar recurrente")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        let amount = Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0
                        guard amount > 0, !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                        let formatter = DateFormatter(); formatter.dateFormat = "yyyy-MM-dd"; formatter.locale = Locale(identifier: "en_US_POSIX")
                        let updated = RecurringItem(id: item?.id, name: name.trimmingCharacters(in: .whitespaces), amountCents: Int((amount * 100).rounded()), currency: item?.currency ?? "DOP", category: category, accountId: item?.accountId, type: isIncome ? "income" : "expense", frequency: frequency, nextOn: formatter.string(from: nextOn), active: active)
                        Task { if await store.saveRecurring(updated) { dismiss() } }
                    }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                if let item {
                    name = item.name; amountText = "\(item.amount)"; category = item.category; frequency = item.frequency; isIncome = item.type == "income"; active = item.active
                    let formatter = DateFormatter(); formatter.dateFormat = "yyyy-MM-dd"; formatter.locale = Locale(identifier: "en_US_POSIX")
                    if let parsed = formatter.date(from: item.nextOn) { nextOn = parsed }
                }
            }
        }
    }
}

struct TransferSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var fromId: String = ""
    @State private var toId: String = ""
    @State private var amountText = ""
    @State private var noteText = ""
    @State private var errorText: String?
    private var amount: Double { Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0 }
    private var received: Double {
        guard let from = store.accounts.first(where: { $0.id == fromId }), let to = store.accounts.first(where: { $0.id == toId }) else { return amount }
        return amount * (Store.rates[from.currency] ?? 1) / (Store.rates[to.currency] ?? 1)
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Transferencia") {
                    Picker("Desde", selection: $fromId) { ForEach(store.accounts) { Text("\($0.institution) · \($0.name)").tag($0.id ?? "") } }
                    Picker("Hacia", selection: $toId) { ForEach(store.accounts) { Text("\($0.institution) · \($0.name)").tag($0.id ?? "") } }
                    TextField("Monto enviado", text: $amountText).keyboardType(.decimalPad)
                    LabeledContent("Monto recibido", value: moneyText(received, currency: store.accounts.first(where: { $0.id == toId })?.currency ?? "DOP"))
                    TextField("Nota (opcional)", text: $noteText)
                }
                if store.accounts.count < 2 { Text("Necesitas al menos dos cuentas.").foregroundStyle(.red) }
                if let errorText { Text(errorText).foregroundStyle(.red) }
            }
            .navigationTitle("Transferir")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Transferir") {
                        Task {
                            guard let from = store.accounts.first(where: { $0.id == fromId }), let to = store.accounts.first(where: { $0.id == toId }), from.id != to.id, amount > 0 else { errorText = "Selecciona dos cuentas distintas y un monto válido."; return }
                            if await store.recordTransfer(from: from, to: to, amount: amount, received: received, note: noteText.isEmpty ? nil : noteText) { dismiss() } else { errorText = "No pudimos guardar la transferencia." }
                        }
                    }.disabled(store.accounts.count < 2 || amount <= 0)
                }
            }
            .onAppear {
                if fromId.isEmpty { fromId = store.accounts.first?.id ?? "" }
                if toId.isEmpty { toId = store.accounts.dropFirst().first?.id ?? "" }
            }
        }
    }
}

struct ReconcileSheet: View {
    let account: Account
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var amountText = ""
    @State private var errorText: String?
    var body: some View {
        NavigationStack {
            Form {
                Section("Conciliar cuenta") {
                    Text(account.institution + " · " + account.name).font(.headline)
                    Text("Compara el saldo de Cuadra con el saldo de tu banco y guarda el valor verificado.").font(.footnote).foregroundStyle(.secondary)
                    TextField("Saldo verificado", text: $amountText).keyboardType(.decimalPad)
                }
                if let errorText { Text(errorText).foregroundStyle(.red) }
            }
            .navigationTitle("Conciliar")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar conciliación") {
                        let value = Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0
                        Task { if await store.reconcile(account: account, verified: value) { dismiss() } else { errorText = "No pudimos guardar la conciliación." } }
                    }
                }
            }
            .onAppear { amountText = "\(account.balance)" }
        }
    }
}

struct RuleSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var merchant = ""
    @State private var category = "Alimentación"
    @State private var account = ""
    @State private var tagsText = ""
    var body: some View {
        NavigationStack {
            Form {
                Section("Nueva regla") {
                    TextField("El comercio contiene", text: $merchant)
                    Picker("Categoría", selection: $category) { ForEach(["Alimentación", "Transporte", "Hogar", "Salud", "Entretenimiento", "Servicios", "Compras", "Ingresos"], id: \.self) { Text($0).tag($0) } }
                    TextField("Cuenta opcional", text: $account)
                    TextField("Etiquetas opcionales", text: $tagsText)
                }
            }
            .navigationTitle("Nueva regla")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar regla") {
                        let tags = tagsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                        Task { if await store.addRule(merchant: merchant.trimmingCharacters(in: .whitespaces).lowercased(), category: category, account: account, tags: tags) { dismiss() } }
                    }.disabled(merchant.trimmingCharacters(in: .whitespaces).count < 2)
                }
            }
        }
    }
}

struct SharedView: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) var theme
    @Environment(\.dismiss) private var dismiss
    @State private var spaceName = ""
    @State private var inviteCodeInput = ""
    @State private var merchant = ""
    @State private var amountText = ""
    @State private var category = "Hogar"
    @State private var expenseDate = Date()
    @State private var message: String?
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if store.isDemo {
                        ContentUnavailableView("Inicia sesión", systemImage: "person.2.fill", description: Text("Inicia sesión para crear un espacio compartido con otra persona."))
                    } else if store.households.isEmpty {
                        createForm
                        joinForm
                    } else if let space = store.households.first(where: { $0.id == store.activeHouseholdId }) ?? store.households.first {
                        spaceContent(space)
                    }
                    if let message { Text(message).font(.footnote).foregroundStyle(theme.muted) }
                }.padding(16)
            }
            .background(theme.paper.ignoresSafeArea())
            .navigationTitle("Espacio compartido")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
        }
    }
    private var createForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Un presupuesto para la casa").font(.headline).foregroundStyle(theme.ink)
            TextField("Nombre del espacio", text: $spaceName).textFieldStyle(.roundedBorder)
            Button("Crear espacio") { Task { message = await store.createHousehold(name: spaceName) ? "Espacio creado" : "No pudimos crear el espacio." } }.buttonStyle(.borderedProminent).tint(theme.accent).disabled(spaceName.trimmingCharacters(in: .whitespaces).isEmpty)
        }.padding(18).background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.line))
    }
    private var joinForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Tengo un código").font(.headline).foregroundStyle(theme.ink)
            TextField("Código de invitación", text: $inviteCodeInput).textFieldStyle(.roundedBorder).textInputAutocapitalization(.characters).autocorrectionDisabled()
            Button("Unirse") { Task { message = await store.joinHousehold(code: inviteCodeInput) ? "Te unes al espacio." : "Código no válido." } }.buttonStyle(.bordered).disabled(inviteCodeInput.trimmingCharacters(in: .whitespaces).isEmpty)
        }.padding(18).background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.line))
    }
    private func spaceContent(_ space: Household) -> some View {
        let total = store.sharedExpenses.reduce(0.0) { $0 + $1.amount }
        let memberCount = max(store.householdMembers.count, 1)
        let share = total / Double(memberCount)
        let myPaid = store.sharedExpenses.filter { $0.paidBy == store.client.userId }.reduce(0.0) { $0 + $1.amount }
        let myBalance = myPaid - share
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(space.name).font(.title3.weight(.bold)).foregroundStyle(theme.ink)
                    HStack(spacing: 6) { Text("Código:").font(.caption).foregroundStyle(theme.muted); Text(space.inviteCode).font(.caption.weight(.bold)).foregroundStyle(theme.accent); Button("Copiar") { UIPasteboard.general.string = space.inviteCode }.font(.caption) }
                    Text("\(memberCount) miembros").font(.caption).foregroundStyle(theme.muted)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) { Text("Mi balance").font(.caption).foregroundStyle(theme.muted); Text(moneyText(myBalance)).font(.headline).foregroundStyle(myBalance < 0 ? Color(hex: 0xE05260) : theme.ink) }
            }.padding(18).background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.line))
            HStack(spacing: 12) {
                statBox(title: "Total compartido", value: total)
                statBox(title: "Por persona", value: share)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Registrar gasto").font(.headline).foregroundStyle(theme.ink)
                TextField("Descripción", text: $merchant).textFieldStyle(.roundedBorder)
                HStack {
                    TextField("Monto", text: $amountText).keyboardType(.decimalPad).textFieldStyle(.roundedBorder)
                    Picker("Categoría", selection: $category) { ForEach(["Alimentación", "Transporte", "Hogar", "Salud", "Entretenimiento", "Compras"], id: \.self) { Text($0).tag($0) } }
                }
                DatePicker("Fecha", selection: $expenseDate, displayedComponents: .date)
                Button("Registrar gasto") {
                    let amount = Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0
                    guard amount > 0, !merchant.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                    let formatter = DateFormatter(); formatter.dateFormat = "yyyy-MM-dd"; formatter.locale = Locale(identifier: "en_US_POSIX")
                    Task { message = await store.addSharedExpense(merchant: merchant, amount: amount, category: category, date: formatter.string(from: expenseDate)) ? "Gasto registrado" : "No pudimos guardar el gasto."; merchant = ""; amountText = "" }
                }.buttonStyle(.borderedProminent).tint(theme.accent).disabled(merchant.trimmingCharacters(in: .whitespaces).isEmpty)
            }.padding(18).background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.line))
            VStack(spacing: 0) {
                ForEach(store.sharedExpenses) { expense in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) { Text(expense.merchant).font(.subheadline.weight(.semibold)).foregroundStyle(theme.ink); Text("\(expense.category) · \(expense.paidBy == store.client.userId ? "Pagado por ti" : "Otro miembro")").font(.caption).foregroundStyle(theme.muted) }
                        Spacer(); Text(moneyText(expense.amount)).font(.subheadline.weight(.semibold)).foregroundStyle(theme.ink)
                    }.padding(14)
                    Divider().overlay(theme.line)
                }
                if store.sharedExpenses.isEmpty { Text("Sin gastos compartidos todavía.").foregroundStyle(theme.muted).padding(16) }
            }.background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.line))
        }
    }
    private func statBox(title: String, value: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) { Text(title).font(.caption).foregroundStyle(theme.muted); Text(moneyText(value)).font(.headline).foregroundStyle(theme.ink) }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading).background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(theme.line))
    }
}

struct CommandPaletteSheet: View {
    @Binding var selection: Int
    var onNewTransaction: () -> Void
    var onOpenSettings: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.cuadraTheme) var theme
    @State private var query = ""
    private struct CommandAction { var title: String; var icon: String; var run: () -> Void }
    private var actions: [CommandAction] {
        [
            CommandAction(title: "Nuevo gasto", icon: "plus.circle.fill") { onNewTransaction() },
            CommandAction(title: "Movimientos", icon: "list.bullet") { selection = 1 },
            CommandAction(title: "Presupuesto", icon: "chart.pie.fill") { selection = 2 },
            CommandAction(title: "Metas", icon: "target") { selection = 3 },
            CommandAction(title: "Deudas", icon: "creditcard.fill") { selection = 4 },
            CommandAction(title: "Reportes", icon: "chart.bar.fill") { selection = 5 },
            CommandAction(title: "Recurrentes", icon: "calendar") { selection = 6 },
            CommandAction(title: "Ajustes", icon: "gearshape.fill") { onOpenSettings() },
        ].filter { query.isEmpty || $0.title.lowercased().contains(query.lowercased()) }
    }
    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(actions.enumerated()), id: \.offset) { _, action in
                    Button { action.run(); dismiss() } label: { Label(action.title, systemImage: action.icon) }
                }
            }
            .navigationTitle("Comando rápido")
            .searchable(text: $query, prompt: "Buscar acción")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
        }
    }
}
