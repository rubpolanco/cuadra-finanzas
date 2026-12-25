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
    // When both separators appear, the last one is the decimal mark. A lone comma followed by exactly
    // three digits (or repeated commas) is a thousands separator; otherwise it is a decimal comma.
    switch (text.lastIndex(of: ","), text.lastIndex(of: ".")) {
    case let (comma?, dot?):
        if comma > dot { text = text.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".") }
        else { text = text.replacingOccurrences(of: ",", with: "") }
    case let (comma?, nil):
        let digitsAfter = text.distance(from: comma, to: text.endIndex) - 1
        let repeated = text.filter { $0 == "," }.count > 1
        let thousands = repeated || (digitsAfter == 3 && !text.hasPrefix("0,"))
        text = text.replacingOccurrences(of: ",", with: thousands ? "" : ".")
    case (nil, .some):
        if text.filter({ $0 == "." }).count > 1 { text = text.replacingOccurrences(of: ".", with: "") }
    default: break
    }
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
    // Day first (the Dominican and Spanish convention) unless the second number cannot be a month.
    let monthFirst = second > 12
    let day = monthFirst ? second : first
    let month = monthFirst ? first : second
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
    let formatter = Fmt.day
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

/// The nth occurrence counted from the first date. Counting from the start keeps a bill on the 31st
/// on each month's last day instead of drifting to the 28th after a short month.
func recurrenceDate(from start: String, frequency: String, step: Int) -> String {
    let formatter = Fmt.day
    guard let date = formatter.date(from: start) else { return start }
    let component: Calendar.Component = frequency == "weekly" ? .day : frequency == "yearly" ? .year : .month
    let amount = (frequency == "weekly" ? 7 : 1) * step
    let next = Calendar.current.date(byAdding: component, value: amount, to: date) ?? date
    return formatter.string(from: next)
}

func advanceDateString(_ dateString: String, frequency: String) -> String {
    recurrenceDate(from: dateString, frequency: frequency, step: 1)
}

func detectRecurringSuggestions(transactions: [Tx], existing: [RecurringItem]) -> [RecurringItem] {
    var groups: [String: [Tx]] = [:]
    for tx in transactions where tx.amount < 0 && !tx.occurredOn.isEmpty {
        let key = "\(tx.merchant.trimmingCharacters(in: .whitespaces).lowercased())|\(tx.currency)"
        groups[key, default: []].append(tx)
    }
    let formatter = Fmt.day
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
        Group {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    GlassGroup(spacing: 8) {
                        HStack(spacing: 8) {
                            filterChip("Todos", "all"); filterChip("Gastos", "expense"); filterChip("Ingresos", "income")
                            Spacer(minLength: 0)
                        }
                    }.sensoryFeedback(.selection, trigger: filter)
                    HStack(spacing: 12) {
                        summaryCard(title: "Costo mensual", value: monthlyCost)
                        summaryCard(title: "Costo anual", value: monthlyCost * 12)
                    }
                    suggestionsSection
                    itemsList
                }.padding(16)
            }
            .background(AuroraBackground())
            .navigationTitle("Recurrentes")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { showAdd = true } label: { Image(systemName: "plus") }.accessibilityLabel("Agregar") } }
            .sheet(isPresented: $showAdd) { RecurringSheet(item: nil) }
            .sheet(item: $editing) { item in RecurringSheet(item: item) }
            .refreshable { await store.load() }
        }
    }
    private func filterChip(_ title: String, _ value: String) -> some View {
        Button { filter = value } label: {
            Text(LocalizedStringKey(title)).font(.ui(.subheadline, .semibold)).foregroundStyle(.primary).padding(.horizontal, 16).frame(minHeight: 44)
                .glass(Capsule(), tint: filter == value ? theme.accent.opacity(0.35) : nil, interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(filter == value ? .isSelected : [])
    }
    private func summaryCard(title: String, value: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) { Text(LocalizedStringKey(title)).font(.ui(.caption)).foregroundStyle(theme.muted); Text(moneyText(value)).font(.ui(.title3, .bold)).foregroundStyle(theme.ink) }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(14)
    }
    @ViewBuilder private var suggestionsSection: some View {
        let suggestions = detectRecurringSuggestions(transactions: store.transactions, existing: store.recurringItems)
        if !suggestions.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Suscripciones detectadas").font(.ui(.headline)).foregroundStyle(theme.ink)
                ForEach(Array(suggestions.enumerated()), id: \.offset) { _, suggestion in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) { Text(suggestion.name).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink); Text(tr(freqLabel(suggestion.frequency)) + " · " + tr(suggestion.category)).font(.ui(.caption)).foregroundStyle(theme.muted) }
                        Spacer()
                        Text(moneyText(suggestion.amount, currency: suggestion.currency)).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                        Button("Agregar") { Task { _ = await store.saveRecurring(suggestion) } }.glassButton().tint(theme.accent)
                    }.padding(14).glassCard(14)
                }
            }
        }
    }
    @ViewBuilder private var itemsList: some View {
        if filtered.isEmpty {
            EmptyState(icon: "calendar.badge.clock", title: "Sin recurrentes", message: "Programa tu renta, suscripciones o salario y Cuadra te avisa antes de cada fecha.", action: "Agregar recurrente") { showAdd = true }
        } else {
            VStack(spacing: 0) {
                ForEach(filtered) { item in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.name).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                            Text(tr(item.category) + " · " + tr(freqLabel(item.frequency)) + " · " + friendlyDay(item.nextOn)).font(.ui(.caption)).foregroundStyle(theme.muted)
                        }
                        Spacer()
                        Text((item.type == "income" ? "+" : "−") + moneyText(item.amount, currency: item.currency)).font(.ui(.subheadline, .semibold)).foregroundStyle(item.type == "income" ? Color(hex: 0x2F9E6E) : theme.ink)
                        if !item.active { Text("Pausado").font(.ui(.caption2, .semibold)).padding(.horizontal, 7).padding(.vertical, 3).background(theme.raised).foregroundStyle(theme.muted).clipShape(Capsule()) }
                    }
                    .padding(14)
                    .contentShape(Rectangle())
                    .onTapGesture { editing = item }
                    .swipeActions(edge: .leading) { Button(item.active ? "Pausar" : "Reanudar") { Task { await store.toggleRecurringActive(item) } }.tint(.orange) }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) { Button(role: .destructive) { Task { await store.deleteRecurring(item) } } label: { Label("Borrar", systemImage: "trash") } }
                    .contextMenu { Button("Editar") { editing = item }; Button(item.active ? "Pausar" : "Reanudar") { Task { await store.toggleRecurringActive(item) } } }
                    Divider().overlay(theme.line)
                }
            }.glassCard(16)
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
    @State private var gate = SaveGate()
    @State private var confirmDelete = false
    private var valid: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && (typedAmount(amountText) ?? 0) > 0 }
    private func saveTapped() {
        let amount = typedAmount(amountText) ?? 0
                            guard valid else { return }
                            let formatter = Fmt.day
                            let updated = RecurringItem(id: item?.id, name: name.trimmingCharacters(in: .whitespaces), amountCents: Cents.from(amount), currency: item?.currency ?? "DOP", category: category, accountId: item?.accountId, type: isIncome ? "income" : "expense", frequency: frequency, nextOn: formatter.string(from: nextOn), active: active)
                            gate.run { if await store.saveRecurring(updated) { dismiss() } }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section { AmountHero(title: "Monto", text: $amountText, currency: item?.currency ?? "DOP") }
                Section("Recurrente") {
                    TextField("Nombre", text: $name)
                    CategoryPicker(title: "Categoría", selection: $category, income: nil)
                    Picker("Frecuencia", selection: $frequency) { Text("Semanal").tag("weekly"); Text("Mensual").tag("monthly"); Text("Anual").tag("yearly") }
                    DatePicker("Próxima fecha", selection: $nextOn, displayedComponents: .date)
                    Toggle("Activo", isOn: $active)
                }.listRowBackground(RowGlass())
            }
            .sheetBackdrop().dismissKeyboardOnScroll()
            .safeAreaInset(edge: .top, spacing: 0) { TypeChipBar(isIncome: $isIncome) }
            .navigationTitle(item == nil ? "Nuevo recurrente" : "Editar recurrente")
            .pinnedAction("Guardar", enabled: valid) { saveTapped() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                if item != nil { ToolbarItem(placement: .destructiveAction) { Button("Borrar", role: .destructive) { confirmDelete = true } } }
            }
            .alert("Borrar recurrente", isPresented: $confirmDelete) {
                Button("Cancelar", role: .cancel) {}
                Button("Borrar", role: .destructive) {
                    guard let item else { return }
                    Task { await store.deleteRecurring(item); dismiss() }
                }
            } message: {
                Text("Se quitará este ingreso o gasto programado. Los movimientos ya registrados no cambian.")
            }
            .onAppear {
                if let item {
                    name = item.name; amountText = "\(item.amount)"; category = item.category; frequency = item.frequency; isIncome = item.type == "income"; active = item.active
                    let formatter = Fmt.day
                    if let parsed = formatter.date(from: item.nextOn) { nextOn = parsed }
                }
            }
        }
    }
}

struct TransferSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.cuadraTheme) private var theme
    @State private var fromId: String = ""
    @State private var toId: String = ""
    @State private var amountText = ""
    @State private var noteText = ""
    @State private var errorText: String?
    @State private var gate = SaveGate()
    private var amount: Double { typedAmount(amountText) ?? 0 }
    private var fromCurrency: String { store.accounts.first(where: { $0.id == fromId })?.currency ?? Money.base }
    private var toCurrency: String { store.accounts.first(where: { $0.id == toId })?.currency ?? Money.base }
    private var fromAccount: Account? { store.accounts.first(where: { $0.id == fromId }) }
    private var toAccount: Account? { store.accounts.first(where: { $0.id == toId }) }
    private var received: Double {
        guard let from = fromAccount, let to = toAccount else { return amount }
        return amount * (Store.rates[from.currency] ?? 1) / (Store.rates[to.currency] ?? 1)
    }
    private var exchangeText: String? {
        guard let from = fromAccount, let to = toAccount, from.currency != to.currency else { return nil }
        let rate = (Store.rates[from.currency] ?? 1) / (Store.rates[to.currency] ?? 1)
        return trf("1 %@ = %@ %@", from.currency, String(format: "%.4f", rate), to.currency)
    }
    private func balanceAfter(_ account: Account?, delta: Double) -> String {
        guard let account else { return tr("No disponible") }
        let cents = account.balanceCents + Cents.from(delta)
        return moneyText(Double(cents) / 100, currency: account.currency)
    }
    private func swapAccounts() {
        let previousFrom = fromId
        fromId = toId
        toId = previousFrom
    }
    private func saveTapped() {
        gate.run {
                                guard let from = store.accounts.first(where: { $0.id == fromId }), let to = store.accounts.first(where: { $0.id == toId }), from.id != to.id, amount > 0 else { errorText = "Selecciona dos cuentas distintas y un monto válido."; return }
                                if await store.recordTransfer(from: from, to: to, amount: amount, received: received, note: noteText.isEmpty ? nil : noteText) { Haptics.success(); dismiss() } else { Haptics.failure(); errorText = "No pudimos guardar la transferencia." }
                            }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Movimiento interno", systemImage: "arrow.left.arrow.right")
                            .font(.ui(.subheadline, .semibold)).foregroundStyle(theme.accent)
                        Text("El dinero cambia de cuenta, no cuenta como gasto ni ingreso.")
                            .font(.ui(.footnote)).foregroundStyle(theme.muted)
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(RowGlass())
                }
                Section {
                    VStack(spacing: 10) {
                        accountPicker(title: "Desde", selection: $fromId, account: fromAccount, balance: fromAccount.map { moneyText(Double($0.balanceCents) / 100, currency: $0.currency) })
                        Button(action: swapAccounts) {
                            Image(systemName: "arrow.up.arrow.down")
                                .font(.system(size: 15, weight: .bold))
                                .frame(width: 36, height: 36)
                                .foregroundStyle(theme.accent)
                                .background(theme.raised, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Intercambiar cuentas")
                        accountPicker(title: "Hacia", selection: $toId, account: toAccount, balance: toAccount.map { moneyText(Double($0.balanceCents) / 100, currency: $0.currency) })
                    }
                    .listRowBackground(RowGlass())
                }
                Section {
                    AmountHero(title: "Monto enviado", text: $amountText, currency: fromCurrency, note: trf("Recibe %@", moneyText(received, currency: toCurrency)))
                    if let exchangeText { Text(exchangeText).font(.ui(.caption)).foregroundStyle(theme.muted) }
                    if amount > 0, fromAccount != nil, toAccount != nil {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Saldo después").font(.ui(.caption, .semibold)).foregroundStyle(theme.muted)
                            HStack { Text(fromAccount?.name ?? "").lineLimit(1); Spacer(); Text(balanceAfter(fromAccount, delta: -amount)).monospacedDigit() }
                            HStack { Text(toAccount?.name ?? "").lineLimit(1); Spacer(); Text(balanceAfter(toAccount, delta: received)).monospacedDigit() }
                        }
                        .font(.ui(.footnote, .medium)).foregroundStyle(theme.ink)
                    }
                }
                Section("Transferencia") {
                    TextField("Nota (opcional)", text: $noteText)
                }.listRowBackground(RowGlass())
                if store.accounts.count < 2 { Text("Necesitas al menos dos cuentas.").foregroundStyle(.red).listRowBackground(RowGlass()) }
                if let errorText { Text(tr(errorText)).foregroundStyle(.red).listRowBackground(RowGlass()) }
            }
            .sheetBackdrop().dismissKeyboardOnScroll()
            .navigationTitle("Transferir")
            .pinnedAction("Transferir", enabled: !(store.accounts.count < 2 || amount <= 0)) { saveTapped() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
            }
            .onAppear {
                if fromId.isEmpty { fromId = store.accounts.first?.id ?? "" }
                if toId.isEmpty { toId = store.accounts.dropFirst().first?.id ?? "" }
            }
        }
    }

    private func accountPicker(title: String, selection: Binding<String>, account: Account?, balance: String?) -> some View {
        Picker(selection: selection) {
            ForEach(store.accounts) { item in
                Text("\(item.institution) · \(item.name)").tag(item.id ?? "")
            }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.ui(.caption, .semibold)).foregroundStyle(theme.muted)
                Text(account.map { "\($0.institution) · \($0.name)" } ?? "Selecciona una cuenta")
                    .font(.ui(.body, .medium)).foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.75)
                if let balance { Text(trf("Saldo actual: %@", balance)).font(.ui(.caption)).foregroundStyle(theme.muted) }
            }
        }
    }
}

struct EditTransferSheet: View {
    let transfer: Transfer
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.cuadraTheme) private var theme
    @State private var sourceText = ""
    @State private var destinationText = ""
    @State private var noteText = ""
    @State private var errorText: String?
    @State private var gate = SaveGate()

    private var sourceCents: Int { Cents.from(typedAmount(sourceText) ?? 0) }
    private var destinationCents: Int { Cents.from(typedAmount(destinationText) ?? 0) }
    private var fromName: String { store.accounts.first(where: { $0.id == transfer.fromId }).map { "\($0.institution) · \($0.name)" } ?? transfer.sourceCurrency }
    private var toName: String { store.accounts.first(where: { $0.id == transfer.toId }).map { "\($0.institution) · \($0.name)" } ?? transfer.destCurrency }

    private func saveTapped() {
        gate.run {
            guard sourceCents > 0, destinationCents > 0 else { errorText = "Escribe montos válidos para ambas cuentas."; return }
            if await store.updateTransfer(transfer, sourceCents: sourceCents, destCents: destinationCents, note: noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : noteText.trimmingCharacters(in: .whitespacesAndNewlines)) {
                Haptics.success(); dismiss()
            } else {
                Haptics.failure(); errorText = "No pudimos actualizar la transferencia."
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Editar transferencia").font(.ui(.headline, .semibold)).foregroundStyle(theme.ink)
                        Text("\(fromName) → \(toName)").font(.ui(.footnote)).foregroundStyle(theme.muted).lineLimit(2)
                    }
                    .listRowBackground(RowGlass())
                }
                Section("Montos") {
                    TextField(transfer.sourceCurrency, text: $sourceText).keyboardType(.decimalPad)
                    TextField(transfer.destCurrency, text: $destinationText).keyboardType(.decimalPad)
                }
                Section("Transferencia") {
                    TextField("Nota (opcional)", text: $noteText)
                }
                if let errorText { Text(tr(errorText)).foregroundStyle(theme.dangerText).listRowBackground(RowGlass()) }
            }
            .navigationTitle("Editar transferencia")
            .navigationBarTitleDisplayMode(.inline)
            .sheetBackdrop().dismissKeyboardOnScroll()
            .pinnedAction("Guardar cambios", enabled: sourceCents > 0 && destinationCents > 0) { saveTapped() }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
            .onAppear {
                sourceText = CSVWriter.decimal(cents: transfer.sourceCents)
                destinationText = CSVWriter.decimal(cents: transfer.destCents)
                noteText = transfer.note ?? ""
            }
        }
    }
}

struct ReconcileSheet: View {
    let account: Account
    var onSaved: (() -> Void)? = nil
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.cuadraTheme) private var theme
    @State private var amountText = ""
    @State private var errorText: String?
    @State private var gate = SaveGate()
    private var difference: Double { amountValue(amountText) - account.balance }
    private var differenceNote: String {
        abs(difference) < 0.005 ? tr("Coincide con Cuadra") : trf("Diferencia con Cuadra: %@", (difference < 0 ? "−" : "+") + moneyText(abs(difference), currency: account.currency))
    }
    private func saveTapped() {
        guard let value = typedAmount(amountText) else { return }
                            gate.run { if await store.reconcile(account: account, verified: value) { onSaved?(); dismiss() } else { errorText = "No pudimos guardar la conciliación." } }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section { AmountHero(title: "Saldo verificado", text: $amountText, currency: account.currency, note: differenceNote, noteColor: abs(difference) < 0.005 ? theme.incomeText : theme.orange) }
                Section("Conciliar cuenta") {
                    Text(account.institution + " · " + account.name).font(.ui(.headline))
                    LabeledContent("Saldo en Cuadra", value: moneyText(account.balance, currency: account.currency))
                    Text("Compara el saldo de Cuadra con el saldo de tu banco y guarda el valor verificado.").font(.ui(.footnote)).foregroundStyle(.secondary)
                }.listRowBackground(RowGlass())
                if let errorText { Text(tr(errorText)).foregroundStyle(.red).listRowBackground(RowGlass()) }
            }
            .sheetBackdrop().dismissKeyboardOnScroll()
            .navigationTitle("Conciliar")
            .pinnedAction("Guardar conciliación", enabled: typedAmount(amountText) != nil) { saveTapped() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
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
    @State private var matchKind = "contains"
    @State private var appliesTo = "any"
    @State private var minText = ""
    @State private var maxText = ""
    @State private var gate = SaveGate()
    private var minCents: Int? { SplitMath.cents(fromText: minText).flatMap { $0 > 0 ? $0 : nil } }
    private var maxCents: Int? { SplitMath.cents(fromText: maxText).flatMap { $0 > 0 ? $0 : nil } }
    private var valid: Bool {
        guard merchant.trimmingCharacters(in: .whitespaces).count >= 2 else { return false }
        if let low = minCents, let high = maxCents { return low <= high }
        return true
    }
    private func saveTapped() {
        let tags = tagsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                            gate.run { if await store.addRule(merchant: merchant.trimmingCharacters(in: .whitespaces).lowercased(), category: category, account: account, tags: tags, matchKind: matchKind == "contains" ? nil : matchKind, minCents: minCents, maxCents: maxCents, appliesTo: appliesTo == "any" ? nil : appliesTo) { dismiss() } }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("El comercio contiene", text: $merchant)
                    CategoryPicker(title: "Categoría", selection: $category, income: nil)
                    TextField("Cuenta opcional", text: $account)
                    TextField("Etiquetas opcionales", text: $tagsText)
                } footer: { Text("Cada movimiento nuevo de este comercio recibirá esa categoría.") }.listRowBackground(RowGlass())
                Section {
                    Picker("Coincidencia", selection: $matchKind) {
                        Text("Contiene").tag("contains"); Text("Empieza con").tag("startsWith"); Text("Contiene alguna palabra").tag("containsAny")
                    }
                    Picker("Tipo", selection: $appliesTo) {
                        Text("Gastos e ingresos").tag("any"); Text("Solo gastos").tag("expense"); Text("Solo ingresos").tag("income")
                    }
                    TextField("Monto mínimo (opcional)", text: $minText).keyboardType(.decimalPad)
                    TextField("Monto máximo (opcional)", text: $maxText).keyboardType(.decimalPad)
                } header: { Text("Condiciones") } footer: { Text(LocalizedStringKey(matchKind == "containsAny" ? "Separa las palabras con comas." : "Sin condiciones, la regla aplica a cualquier monto.")) }.listRowBackground(RowGlass())
            }
            .sheetBackdrop().dismissKeyboardOnScroll()
            .navigationTitle("Nueva regla")
            .pinnedAction("Guardar regla", enabled: valid) { saveTapped() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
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
    /// Screenshot workflow: -cuadra.sharedDemo 1 fills the demo session with a two-person space.
    private static let shotSeed = UserDefaults.standard.bool(forKey: "cuadra.sharedDemo")
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if store.isDemo && !Self.shotSeed {
                        EmptyState(icon: "person.2.fill", title: "Disponible con tu cuenta", message: "Crea una cuenta para compartir los gastos del hogar con otra persona.", action: "Crear cuenta") { dismiss(); store.signOutAll() }
                    } else if store.households.isEmpty {
                        createForm
                        joinForm
                    } else if let space = store.households.first(where: { $0.id == store.activeHouseholdId }) ?? store.households.first {
                        spaceContent(space)
                    }
                    if let message { Text(tr(message)).font(.ui(.footnote)).foregroundStyle(theme.muted) }
                }.padding(16)
            }
            .background(AuroraBackground())
            .dismissKeyboardOnScroll()
            .navigationTitle("Espacio compartido")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
        }
    }
    private var createForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Un presupuesto para la casa").font(.ui(.headline)).foregroundStyle(theme.ink)
            TextField("Nombre del espacio", text: $spaceName).textFieldStyle(.roundedBorder)
            Button("Crear espacio") { Task { message = await store.createHousehold(name: spaceName) ? "Espacio creado" : "No pudimos crear el espacio." } }.buttonStyle(.borderedProminent).tint(theme.accent).disabled(spaceName.trimmingCharacters(in: .whitespaces).isEmpty)
        }.padding(18).glassCard(16)
    }
    private var joinForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Tengo un código").font(.ui(.headline)).foregroundStyle(theme.ink)
            TextField("Código de invitación", text: $inviteCodeInput).textFieldStyle(.roundedBorder).textInputAutocapitalization(.characters).autocorrectionDisabled()
            Button("Unirse") { Task { message = await store.joinHousehold(code: inviteCodeInput) ? "Te unes al espacio." : "Código no válido." } }.buttonStyle(.bordered).disabled(inviteCodeInput.trimmingCharacters(in: .whitespaces).isEmpty)
        }.padding(18).glassCard(16)
    }
    private func spaceContent(_ space: Household) -> some View {
        let total = store.sharedExpenses.reduce(0.0) { $0 + $1.amount }
        let memberIds = store.householdMembers.map(\.userId)
        let memberCount = max(HouseholdPeople.participants(members: memberIds, settlements: store.activeSettlements, payers: store.sharedExpenses.map(\.paidBy)).count, 1)
        let share = total / Double(memberCount)
        let myPaid = store.sharedExpenses.filter { $0.paidBy == store.client.userId }.reduce(0.0) { $0 + $1.amount }
        let myBalance = myPaid - share
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(space.name).font(.ui(.title3, .bold)).foregroundStyle(theme.ink)
                    HStack(spacing: 6) { Text("Código:").font(.ui(.caption)).foregroundStyle(theme.muted); Text(space.inviteCode).font(.ui(.caption, .bold)).foregroundStyle(theme.accent); Button("Copiar") { UIPasteboard.general.string = space.inviteCode }.font(.ui(.caption)) }
                    Text("\(memberCount) miembros").font(.ui(.caption)).foregroundStyle(theme.muted)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) { Text("Mi balance").font(.ui(.caption)).foregroundStyle(theme.muted); Text(moneyText(myBalance)).font(.ui(.headline)).foregroundStyle(myBalance < 0 ? Color(hex: 0xE05260) : theme.ink) }
            }.padding(18).glassCard(16)
            HStack(spacing: 12) {
                statBox(title: "Total compartido", value: total)
                statBox(title: "Por persona", value: share)
            }
            settleCard
            if HouseholdBudgets.enabled { HouseholdBudgetSection(householdId: space.id ?? "") }
            VStack(alignment: .leading, spacing: 10) {
                Text("Registrar gasto").font(.ui(.headline)).foregroundStyle(theme.ink)
                TextField("Descripción", text: $merchant).textFieldStyle(.roundedBorder)
                HStack {
                    TextField("Monto", text: $amountText).keyboardType(.decimalPad).textFieldStyle(.roundedBorder)
                    CategoryPicker(title: "Categoría", selection: $category, income: nil)
                }
                DatePicker("Fecha", selection: $expenseDate, displayedComponents: .date)
                Button("Registrar gasto") {
                    let amount = Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0
                    guard amount > 0, !merchant.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                    let formatter = Fmt.day
                    Task { message = await store.addSharedExpense(merchant: merchant, amount: amount, category: category, date: formatter.string(from: expenseDate)) ? "Gasto registrado" : "No pudimos guardar el gasto."; merchant = ""; amountText = "" }
                }.buttonStyle(.borderedProminent).tint(theme.accent).disabled(merchant.trimmingCharacters(in: .whitespaces).isEmpty)
            }.padding(18).glassCard(16)
            VStack(spacing: 0) {
                ForEach(store.sharedExpenses) { expense in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) { Text(expense.merchant).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink); Text("\(expense.category) · \(HouseholdPeople.caption(HouseholdPeople.who(expense.paidBy, me: store.client.userId, members: memberIds)))").font(.ui(.caption)).foregroundStyle(theme.muted) }
                        Spacer(); Text(moneyText(expense.amount)).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                    }.padding(14)
                    Divider().overlay(theme.line)
                }
                if store.sharedExpenses.isEmpty { Text("Sin gastos compartidos todavía.").foregroundStyle(theme.muted).padding(16) }
            }.glassCard(16)
        }
    }
    private var settleCard: some View {
        let me = store.client.userId ?? ""
        let memberIds = store.householdMembers.map(\.userId)
        let balances = SettleUp.balances(paid: store.sharedExpenses.map { ($0.paidBy, $0.amountCents) }, members: HouseholdPeople.participants(members: memberIds, settlements: store.activeSettlements))
        let payments = SettleUpPayments.enabled ? SettleUp.payments(SettleUpPayments.applying(store.activeSettlements, to: balances)) : SettleUp.payments(balances)
        return VStack(alignment: .leading, spacing: 8) {
            Text("Cuentas claras").font(.ui(.headline)).foregroundStyle(theme.ink)
            if payments.isEmpty { Text("Todo está al día.").font(.ui(.subheadline)).foregroundStyle(theme.muted) }
            ForEach(Array(payments.enumerated()), id: \.offset) { _, p in
                let amount = moneyText(Double(p.cents) / 100)
                Text(HouseholdPeople.debtLine(p, me: me, members: memberIds, amount: amount))
                    .font(.ui(.subheadline)).foregroundStyle(theme.ink)
            }
            SettlePaymentsSection(payments: payments)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(18).glassCard(16)
    }
    private func statBox(title: String, value: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) { Text(LocalizedStringKey(title)).font(.ui(.caption)).foregroundStyle(theme.muted); Text(moneyText(value)).font(.ui(.headline)).foregroundStyle(theme.ink) }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading).glassCard(14)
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
                    Button { action.run(); dismiss() } label: {
                        Label { Text(LocalizedStringKey(action.title)).foregroundStyle(theme.ink) } icon: { Image(systemName: action.icon).foregroundStyle(theme.accent) }
                    }.listRowBackground(RowGlass())
                }
            }
            .sheetBackdrop()
            .navigationTitle("Comando rápido")
            .searchable(text: $query, prompt: "Buscar acción")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
        }
    }
}
