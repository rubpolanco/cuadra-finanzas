import SwiftUI
import Charts
import UIKit
import PhotosUI

func categoryColor(_ name: String) -> Color {
    let palette: [String: UInt32] = ["Vivienda": 0x4F9CE9, "Alimentación": 0xF07C1E, "Transporte": 0x2F9E6E, "Hogar": 0x8B6FD8, "Hogar y servicios": 0x8B6FD8, "Servicios": 0x94A3B8, "Salud": 0xE05260, "Vida y ocio": 0x12A5A5, "Entretenimiento": 0x12A5A5, "Educación": 0xD9A404, "Compras": 0xE06BA8, "Ingresos": 0x2F9E6E]
    return Color(hex: palette[name] ?? 0x94A3B8)
}

func monogram(_ text: String) -> String {
    let words = text.split(separator: " ")
    if words.count > 1 { return String([words[0].first ?? "?", words[1].first ?? "?"]).uppercased() }
    return String(text.prefix(2)).uppercased()
}

struct DashboardView: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) var theme
    @Binding var selection: Int
    @AppStorage("cuadra.private") private var privateMode = false
    @State private var showAccounts = false
    @State private var showAdd = false
    @State private var addIncome = false
    @State private var showSettings = false
    @State private var showAddAccount = false
    @State private var showTransfer = false
    @State private var showShared = false
    @State private var showCommand = false
    @State private var reconciling: Account?
    @State private var animatedAvailable = 0.0
    private var available: Double {
        if !store.accounts.isEmpty { return store.accountsTotalDOP }
        return store.transactions.reduce(0) { $0 + store.converted($1.amount, from: $1.currency) }
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    greetingHeader
                    if store.syncFailed || store.pendingCount > 0 { syncBanner }
                    if store.signedIn && !store.isDemo && store.accounts.isEmpty { onboardingCard }
                    balanceCard
                    NetWorthCard()
                    quickActions
                    if !store.accounts.isEmpty { accountsSection }
                    if !store.transactions.isEmpty { recentSection }
                    ForecastCard()
                }.padding(16)
            }
            .background(theme.paper.ignoresSafeArea())
            .navigationTitle("Tu dinero hoy")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button { showSettings = true } label: { Image(systemName: "gearshape") }.accessibilityLabel("Ajustes") }
            }
            .refreshable { await store.load() }
            .sheet(isPresented: $showAdd) { AddTransactionSheet(isIncome: addIncome) }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showAddAccount) { AddAccountSheet() }
            .sheet(isPresented: $showAccounts) { AccountsView() }
            .sheet(isPresented: $showTransfer) { TransferSheet() }
            .sheet(isPresented: $showShared) { SharedView() }
            .sheet(isPresented: $showCommand) { CommandPaletteSheet(selection: $selection, onNewTransaction: { addIncome = false; showAdd = true }, onOpenSettings: { showSettings = true }) }
            .sheet(item: $reconciling) { account in ReconcileSheet(account: account) }
        }
    }
    private static let greetingFormatter: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "es_DO"); f.dateFormat = "EEEE, d 'de' MMMM"; return f }()
    private var greetingDate: String { Self.greetingFormatter.string(from: Date()) }
    private var greetingHeader: some View {
        HStack(spacing: 12) {
            Text(store.greetingInitial).font(.sora(size: 17, .bold)).frame(width: 44, height: 44).background(theme.accent).foregroundStyle(.white).clipShape(Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(greetingDate).font(.ui(.caption)).foregroundStyle(theme.muted)
                Text("Hola, \(store.greetingName)").font(.ui(.title3, .bold)).foregroundStyle(theme.ink)
            }
            Spacer()
            Menu {
                Button("Ver reportes") { selection = 5 }
                Button("Presupuesto") { selection = 2 }
                Button("Movimientos") { selection = 1 }
                Divider()
                Button("Recurrentes") { selection = 6 }
                Button("Espacio compartido") { showShared = true }
                Button("Comando rápido") { showCommand = true }
                Button(privateMode ? "Mostrar montos" : "Ocultar montos") { privateMode.toggle() }
                Button("Ver cuentas") { showAccounts = true }
                Button("Ajustes") { showSettings = true }
                Divider()
                Button("Cerrar sesión", role: .destructive) { store.signOutAll() }
            } label: { Image(systemName: "ellipsis.circle").font(.ui(.title2)).foregroundStyle(theme.accent).frame(width: 44, height: 44) }.accessibilityLabel("Más opciones")
        }
    }
    private var syncBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "wifi.slash").foregroundStyle(theme.orange)
            Text(store.pendingCount > 0 ? "\(store.pendingCount) cambios pendientes de subir. Se sincronizan al volver la conexión." : "Sin conexión. Mostrando tus últimos datos guardados.").font(.ui(.footnote)).foregroundStyle(theme.ink)
            Spacer()
            Button("Reintentar") { Task { await store.load() } }.font(.ui(.footnote, .semibold)).frame(minHeight: 44)
        }.padding(.horizontal, 14).background(theme.raised).clipShape(RoundedRectangle(cornerRadius: 12))
    }
    private var onboardingCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "wallet.pass.fill").font(.ui(.title2)).foregroundStyle(theme.accent)
            Text("Comencemos con tu primera cuenta").font(.ui(.headline)).foregroundStyle(theme.ink)
            Text("Agrega una cuenta para ver tus saldos en el panorama general. Tus datos viajan contigo, sincronizados y privados.").font(.ui(.subheadline)).foregroundStyle(theme.muted)
            HStack(spacing: 10) {
                Button("Agregar cuenta") { showAddAccount = true }.buttonStyle(.borderedProminent).tint(theme.accent)
                Button("Registrar movimiento") { addIncome = false; showAdd = true }.buttonStyle(.bordered)
            }
        }.padding(20).frame(maxWidth: .infinity, alignment: .leading).background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.line))
    }
    private var balanceCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack { Text("Disponible hoy").foregroundStyle(Color(hex: 0xB8C8DF)); Spacer(); Text(store.isDemo ? "Demo" : "DOP").font(.ui(.caption, .semibold)).foregroundStyle(Color(hex: 0x7DB6F7)) }
            Text(moneyText(animatedAvailable)).font(.sora(size: 42, .bold)).foregroundStyle(.white).contentTransition(.numericText()).privacy(privateMode, radius: 6)
            HStack(spacing: 16) {
                stat(label: "Entró", value: "+" + moneyText(store.transactions.filter { $0.amount > 0 }.reduce(0) { $0 + store.converted($1.amount, from: $1.currency) }))
                stat(label: "Salió", value: "−" + moneyText(abs(store.transactions.filter { $0.amount < 0 }.reduce(0) { $0 + store.converted($1.amount, from: $1.currency) })))
                stat(label: "Pendientes", value: "\(store.transactions.filter { !$0.reviewed }.count)")
            }
            flowBars
        }
        .padding(22).frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [theme.navy, Color(hex: 0x12376F)], startPoint: .topLeading, endPoint: .bottomTrailing))
        .overlay { Circle().stroke(Color.white.opacity(0.14), lineWidth: 26).frame(width: 230, height: 230).offset(x: 118, y: -78) }
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .onAppear { animatedAvailable = available }
        .onChange(of: available) { _, newValue in withAnimation(.easeOut(duration: 0.8)) { animatedAvailable = newValue } }
    }
    private func stat(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) { Text(label).font(.ui(.caption)).foregroundStyle(Color(hex: 0x8FA4C2)); Text(value).font(.ui(.subheadline, .semibold)).foregroundStyle(.white) }
    }
    private var flowBars: some View {
        let recent = Array(store.transactions.prefix(7).reversed())
        let maxValue = max(recent.map { abs($0.amount) }.max() ?? 1, 1)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(Array(recent.enumerated()), id: \.offset) { _, tx in
                    RoundedRectangle(cornerRadius: 4).fill(tx.amount >= 0 ? Color(hex: 0x58A6F4) : Color(hex: 0xF28A43))
                        .frame(width: 18, height: max(6, 44 * abs(tx.amount) / maxValue))
                }
            }.frame(height: 48, alignment: .bottom)
            Text("Últimos 7 movimientos").font(.ui(.caption2)).foregroundStyle(Color(hex: 0x8399B6))
        }
    }
    private var quickActions: some View {
        HStack(spacing: 10) {
            quickButton(icon: "plus", title: "Gasto", filled: true) { addIncome = false; showAdd = true }
            quickButton(icon: "arrow.up.right", title: "Ingreso", filled: false) { addIncome = true; showAdd = true }
            quickButton(icon: "arrow.right.arrow.left", title: "Transferir", filled: false) { showTransfer = true }
            quickButton(icon: "building.columns.fill", title: "Cuenta", filled: false) { showAddAccount = true }
        }
    }
    private func quickButton(icon: String, title: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: 17, weight: .semibold))
                    .frame(width: 46, height: 46)
                    .background(filled ? theme.accent : theme.raised)
                    .foregroundStyle(filled ? .white : theme.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                Text(title).font(.ui(.caption, .medium)).foregroundStyle(theme.ink)
            }.frame(maxWidth: .infinity)
        }.buttonStyle(.plain)
    }
    private var accountsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text("Cuentas").font(.ui(.headline)).foregroundStyle(theme.ink); Spacer(); Button("Ver todas") { showAccounts = true }.font(.ui(.subheadline)).foregroundStyle(theme.accent) }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(store.accounts) { account in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Text(monogram(account.institution)).font(.ui(.caption, .bold)).frame(width: 34, height: 34).background(theme.navy).foregroundStyle(.white).clipShape(RoundedRectangle(cornerRadius: 9))
                                Text(account.institution).font(.ui(.subheadline, .medium)).foregroundStyle(theme.ink).lineLimit(1)
                                Spacer(); Text(account.currency).font(.ui(.caption2)).foregroundStyle(theme.muted)
                            }
                            Text(moneyText(account.balance, currency: account.currency)).font(.ui(.headline)).foregroundStyle(theme.ink).privacy(privateMode, radius: 4)
                            Text(account.name + (account.lastFour.map { " · \($0)" } ?? "")).font(.ui(.caption)).foregroundStyle(theme.muted)
                        }
                        .padding(16).frame(width: 210).background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 16)).contextMenu { Button("Conciliar cuenta") { reconciling = account } }
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.line))
                    }
                }
            }
        }
    }
    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Movimientos recientes").font(.ui(.headline)).foregroundStyle(theme.ink)
            VStack(spacing: 0) {
                ForEach(store.transactions.prefix(4)) { tx in TransactionRow(tx: tx) }
            }.background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.line))
        }
    }
}

struct TransactionRow: View {
    let tx: Tx
    @Environment(\.cuadraTheme) var theme
    @AppStorage("cuadra.private") private var privateMode = false
    var body: some View {
        HStack(spacing: 12) {
            Text(tx.merchant.isEmpty ? "?" : monogram(tx.merchant)).font(.ui(.caption, .bold)).frame(width: 38, height: 38).background(theme.raised).foregroundStyle(theme.accent).clipShape(RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(tx.merchant).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink).lineLimit(1)
                    if !tx.reviewed { Circle().fill(theme.orange).frame(width: 7, height: 7) }
                }
                HStack(spacing: 5) { Circle().fill(categoryColor(tx.category)).frame(width: 7, height: 7); Text("\(tx.category) · \(tx.accountName) · \(tx.occurredOn)").font(.ui(.caption)).foregroundStyle(theme.muted).lineLimit(1) }
                if let tags = tx.tags, !tags.isEmpty {
                    HStack(spacing: 5) { ForEach(tags, id: \.self) { tag in Text(tag).font(.ui(.caption2, .medium)).padding(.horizontal, 7).padding(.vertical, 2).background(theme.raised).foregroundStyle(theme.accent).clipShape(Capsule()) } }
                }
            }
            Spacer(minLength: 8)
            Text((tx.amount >= 0 ? "+" : "−") + moneyText(abs(tx.amount), currency: tx.currency)).font(.ui(.subheadline, .semibold)).foregroundStyle(tx.amount >= 0 ? Color(hex: 0x2F9E6E) : theme.ink).privacy(privateMode, radius: 5)
        }.padding(.vertical, 10).padding(.horizontal, 14)
    }
}

struct TransactionsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) var theme
    @State private var search = ""
    @State private var showAdd = false
    @State private var showImporter = false
    @State private var importSummary: String?
    @State private var editingTx: Tx?
    private var filtered: [Tx] {
        guard !search.isEmpty else { return store.transactions }
        let query = search.lowercased()
        return store.transactions.filter { "\($0.merchant) \($0.category) \($0.accountName) \(($0.tags ?? []).joined(separator: " "))".lowercased().contains(query) }
    }
    var body: some View {
        NavigationStack {
            Group {
                if filtered.isEmpty {
                    ContentUnavailableView("Sin movimientos", systemImage: "list.bullet", description: Text("Agrega tu primer movimiento con el botón +."))
                } else {
                    List {
                        ForEach(filtered) { tx in
                        TransactionRow(tx: tx)
                            .listRowBackground(theme.surface)
                            .swipeActions(edge: .leading) { Button { Task { await store.toggleReviewed(tx) } } label: { Label(tx.reviewed ? "Marcar pendiente" : "Marcar revisado", systemImage: "eye") }.tint(.green) }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) { Button(role: .destructive) { Task { await store.deleteTransaction(tx) } } label: { Label("Borrar", systemImage: "trash") } }
                            .contextMenu { Button("Marcar revisado") { Task { await store.toggleReviewed(tx) } }; Button("Copiar monto") { UIPasteboard.general.string = "\(tx.amount)" }; Button("Editar") { editingTx = tx } }
                            .onTapGesture { editingTx = tx }
                    }
                    }.listStyle(.plain).scrollContentBackground(.hidden)
                }
            }
            .background(theme.paper.ignoresSafeArea())
            .navigationTitle("Movimientos")
            .searchable(text: $search, prompt: "Buscar movimientos")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Menu { Button("Nuevo movimiento") { showAdd = true }; Button("Importar CSV") { showImporter = true } } label: { Image(systemName: "plus.circle.fill") }.accessibilityLabel("Agregar movimiento") } }
            .sheet(isPresented: $showAdd) { AddTransactionSheet(isIncome: false) }
            .sheet(item: $editingTx) { tx in EditTransactionSheet(tx: tx) }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
                if case .success(let url) = result { Task { await importCsv(url) } }
            }
            .alert("Importación", isPresented: Binding(get: { importSummary != nil }, set: { if !$0 { importSummary = nil } })) { Button("OK") { importSummary = nil } } message: { Text(importSummary ?? "") }
            .refreshable { await store.load() }
        }
    }
}

extension TransactionsView {
    func importCsv(_ url: URL) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { importSummary = "No pudimos leer el archivo."; return }
        let rows = normalizeImportedCsv(parseCsvText(text))
        var seen = Set(store.transactions.map { "\($0.merchant.lowercased())|\($0.amount)|\($0.accountName)|\($0.occurredOn)" })
        var added = 0; var skipped = 0
        for row in rows {
            let key = "\(row.merchant.lowercased())|\(row.amount)|Importado|\(row.date)"
            if seen.contains(key) { skipped += 1; continue }
            seen.insert(key)
            if await store.addTransaction(merchant: row.merchant, signedAmount: row.amount, category: row.category, account: "Importado", currency: "DOP", date: row.date, tags: []) { added += 1 }
        }
        importSummary = "Importados: \(added)" + (skipped > 0 ? " · Omitidos: \(skipped)" : "")
    }
}

struct AddTransactionSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var isIncome: Bool
    @State private var merchant = ""
    @State private var amountText = ""
    @State private var category = "Alimentación"
    @State private var account = "Efectivo"
    @State private var date = Date()
    @State private var tagsText = ""
    @State private var smartText = ""
    @State private var currency = "DOP"
    @StateObject private var voice = VoiceCapture()
    @State private var useSplits = false
    @State private var splitCategory1 = "Alimentación"
    @State private var splitCategory2 = "Hogar"
    @State private var splitAmount1Text = ""
    @State private var splitAmount2Text = ""
    @State private var errorText: String?
    @State private var busy = false
    init(isIncome: Bool) { _isIncome = State(initialValue: isIncome) }
    private let categories = ["Alimentación", "Transporte", "Hogar", "Salud", "Entretenimiento", "Servicios", "Compras", "Ingresos"]
    var body: some View {
        NavigationStack {
            Form {
                Section("Entrada rápida") {
                    HStack {
                        TextField("Ej. Cena 1,250 con Visa", text: $smartText).onChange(of: smartText) { _, newValue in parseSmart(newValue) }
                        Button { Task { await voice.toggle() } } label: { Image(systemName: voice.listening ? "mic.fill" : "mic").foregroundStyle(voice.listening ? Color.red : Color.accentColor).frame(width: 44, height: 44) }
                            .buttonStyle(.plain).accessibilityLabel(voice.listening ? "Detener dictado" : "Dictar movimiento")
                    }
                    if voice.unavailable { Text("Activa el micrófono y el reconocimiento de voz en Ajustes de iOS.").font(.ui(.caption)).foregroundStyle(.secondary) }
                }
                Picker("Tipo", selection: $isIncome) { Text("Gasto").tag(false); Text("Ingreso").tag(true) }.pickerStyle(.segmented)
                Section("Movimiento") {
                    TextField("Descripción", text: $merchant)
                    TextField("Monto", text: $amountText).keyboardType(.decimalPad)
                    Picker("Moneda", selection: $currency) { ForEach(["DOP", "USD", "EUR", "GBP", "CAD"], id: \.self) { Text($0).tag($0) } }
                    Picker("Categoría", selection: $category) { ForEach(categories, id: \.self) { Text($0).tag($0) } }
                    Picker("Cuenta", selection: $account) {
                        ForEach(store.accounts.isEmpty ? ["Efectivo"] : store.accounts.map { "\($0.institution) · \($0.name)" }, id: \.self) { Text($0).tag($0) }
                        if !store.accounts.isEmpty { Text("Efectivo").tag("Efectivo") }
                    }
                    DatePicker("Fecha", selection: $date, displayedComponents: .date)
                    TextField("Etiquetas (separadas por coma)", text: $tagsText)
                    Toggle("Dividir en dos categorías", isOn: $useSplits)
                    if useSplits {
                        Picker("Primera categoría", selection: $splitCategory1) { ForEach(categories, id: \.self) { Text($0).tag($0) } }
                        TextField("Monto primera parte", text: $splitAmount1Text).keyboardType(.decimalPad)
                        Picker("Segunda categoría", selection: $splitCategory2) { ForEach(categories, id: \.self) { Text($0).tag($0) } }
                        TextField("Monto segunda parte", text: $splitAmount2Text).keyboardType(.decimalPad)
                        Text("El total dividido debe coincidir con el movimiento").font(.ui(.caption)).foregroundStyle(.secondary)
                    }
                }
                if let errorText { Text(errorText).foregroundStyle(.red) }
            }
            .navigationTitle(isIncome ? "Nuevo ingreso" : "Nuevo gasto")
            .onChange(of: voice.transcript) { _, text in smartText = text }
            .onDisappear { voice.stop() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { Task { await save() } }.disabled(busy || merchant.trimmingCharacters(in: .whitespaces).isEmpty || parsedAmount <= 0)
                }
            }
        }
    }
    private var parsedAmount: Double { Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0 }
    private func parseSmart(_ text: String) {
        guard let range = text.range(of: "[0-9][0-9,.]*", options: .regularExpression) else { return }
        let raw = String(text[range])
        let amount = Double(raw.replacingOccurrences(of: ",", with: "")) ?? 0
        if amount > 0 { amountText = "\(amount)" }
        var rest = text.replacingOccurrences(of: raw, with: " ")
        for word in ["con", "desde", "en", "ayer", "hoy", "por", "visa", "popular", "bhd", "efectivo"] { rest = rest.replacingOccurrences(of: word, with: " ", options: .caseInsensitive) }
        let merchantText = rest.split(separator: " ").joined(separator: " ").trimmingCharacters(in: .whitespaces)
        if !merchantText.isEmpty { merchant = merchantText.prefix(1).uppercased() + merchantText.dropFirst() }
        let lower = text.lowercased()
        if lower.contains("popular") { account = store.accounts.first { $0.institution.lowercased().contains("popular") }.map { "\($0.institution) · \($0.name)" } ?? account }
        else if lower.contains("bhd") { account = store.accounts.first { $0.institution.lowercased().contains("bhd") }.map { "\($0.institution) · \($0.name)" } ?? account }
        else if lower.contains("visa") { account = store.accounts.first { $0.name.lowercased().contains("visa") || $0.institution.lowercased().contains("visa") }.map { "\($0.institution) · \($0.name)" } ?? account }
        if lower.contains("uber") || lower.contains("taxi") || lower.contains("combustible") || lower.contains("gasolina") { category = "Transporte" }
        else if lower.contains("super") || lower.contains("comida") || lower.contains("cena") || lower.contains("almuerzo") || lower.contains("desayuno") { category = "Alimentación" }
        else if lower.contains("farmacia") || lower.contains("salud") || lower.contains("médico") { category = "Salud" }
        else if lower.contains("cobré") || lower.contains("cobre") || lower.contains("ingreso") || lower.contains("nómina") || lower.contains("nomina") || lower.contains("me pagaron") { category = "Ingresos"; isIncome = true }
        else if let past = store.transactions.first(where: { $0.merchant.lowercased() == merchantText.lowercased() }) { category = past.category }
    }
    private func save() async {
        busy = true; defer { busy = false }
        let formatter = Fmt.day
        let tags = tagsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let splitAmount1 = Double(splitAmount1Text.replacingOccurrences(of: ",", with: ".")) ?? 0
        let splitAmount2 = Double(splitAmount2Text.replacingOccurrences(of: ",", with: ".")) ?? 0
        let splitRows: [Split] = useSplits ? [Split(category: splitCategory1, amount: splitAmount1), Split(category: splitCategory2, amount: splitAmount2)].filter { $0.amount > 0 } : []
        if useSplits && (splitRows.count < 2 || abs(splitRows.reduce(0) { $0 + $1.amount } - parsedAmount) > 0.01) { errorText = "Las divisiones deben sumar el total."; return }
        let ok = await store.addTransaction(merchant: merchant.trimmingCharacters(in: .whitespaces), signedAmount: isIncome ? parsedAmount : -parsedAmount, category: category, account: account, currency: currency, date: formatter.string(from: date), tags: tags, splits: splitRows)
        if ok { dismiss() } else { errorText = "No pudimos guardar el movimiento. Revisa tu conexión e inténtalo otra vez." }
    }
}

struct BudgetsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) var theme
    @State private var showBudgetEdit = false
    private let categories = ["Vivienda", "Alimentación", "Transporte", "Hogar y servicios", "Salud", "Vida y ocio", "Educación", "Entretenimiento"]
    private var monthKey: String { let f = Fmt.month; return f.string(from: Date()) }
    private func spent(_ category: String) -> Double {
        let aliases: [String] = ["Hogar y servicios": ["Hogar y servicios", "Hogar", "Servicios"], "Vida y ocio": ["Vida y ocio", "Entretenimiento"]][category] ?? [category]
        return store.transactions.filter { $0.amount < 0 && aliases.contains($0.category) && $0.occurredOn.hasPrefix(monthKey) }.reduce(0) { $0 + store.converted(abs($1.amount), from: $1.currency) }
    }
    private var income: Double { store.transactions.filter { $0.amount > 0 && $0.occurredOn.hasPrefix(monthKey) }.reduce(0) { $0 + store.converted($1.amount, from: $1.currency) } }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    let plannedTotal = store.budgets.reduce(0.0) { $0 + Double($1.plannedCents) / 100 }
                    HStack(spacing: 12) {
                        summaryCard(title: "Ingresos", value: income)
                        summaryCard(title: "Por asignar", value: income - plannedTotal)
                    }
                    VStack(spacing: 0) {
                        ForEach(categories, id: \.self) { category in
                            let planned = Double(store.budgets.first { $0.category == category }?.plannedCents ?? 0) / 100
                            let used = spent(category)
                            VStack(alignment: .leading, spacing: 8) {
                                HStack { Circle().fill(categoryColor(category)).frame(width: 10, height: 10); Text(category).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink); Spacer(); Text(moneyText(planned - used)).font(.ui(.subheadline, .semibold)).foregroundStyle(planned - used < 0 ? Color(hex: 0xE05260) : theme.ink) }
                                ProgressView(value: planned > 0 ? min(used / planned, 1) : 0).tint(categoryColor(category))
                                HStack { Text("Gastado " + moneyText(used)).font(.ui(.caption)).foregroundStyle(theme.muted); Spacer(); Text("Plan " + moneyText(planned)).font(.ui(.caption)).foregroundStyle(theme.muted) }
                            }.padding(14)
                        }
                    }.background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.line))
                }.padding(16)
            }
            .background(theme.paper.ignoresSafeArea())
            .navigationTitle("Presupuesto")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Editar") { showBudgetEdit = true } } }
            .sheet(isPresented: $showBudgetEdit) { BudgetEditSheet() }
            .refreshable { await store.load() }
        }
    }
    private func summaryCard(title: String, value: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) { Text(title).font(.ui(.caption)).foregroundStyle(theme.muted); Text(moneyText(value)).font(.ui(.title3, .bold)).foregroundStyle(theme.ink) }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading).background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(theme.line))
    }
}

struct GoalsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) var theme
    @State private var contributing: Goal?
    @State private var showAddGoal = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    let totalCurrent = store.goals.reduce(0.0) { $0 + store.converted(Double($1.currentCents) / 100, from: $1.currency) }
                    let totalTarget = store.goals.reduce(0.0) { $0 + store.converted(Double($1.targetCents) / 100, from: $1.currency) }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Metas de ahorro").font(.ui(.caption)).foregroundStyle(theme.muted)
                        Text(moneyText(totalCurrent)).font(.sora(size: 34, .bold)).foregroundStyle(theme.ink)
                        Text("\(moneyText(totalTarget)) · \(totalTarget > 0 ? Int(totalCurrent / totalTarget * 100) : 0)%").font(.ui(.subheadline)).foregroundStyle(theme.muted)
                    }
                    ForEach(store.goals) { goal in
                        VStack(alignment: .leading, spacing: 10) {
                            if let photoUrl = goal.photoUrl, let photoData = Data(base64Encoded: photoUrl.components(separatedBy: ",").last ?? ""), let uiImage = UIImage(data: photoData) { Image(uiImage: uiImage).resizable().scaledToFill().frame(height: 120).clipped().clipShape(RoundedRectangle(cornerRadius: 12)) }
                            HStack { Text(goal.name).font(.ui(.headline)).foregroundStyle(theme.ink); Spacer(); Text("\(Int(goal.progress * 100))%").font(.ui(.caption, .bold)).padding(.horizontal, 9).padding(.vertical, 4).background(theme.raised).foregroundStyle(theme.accent).clipShape(Capsule()) }
                            ProgressView(value: goal.progress).tint(theme.accent)
                            Text("\(moneyText(Double(goal.currentCents) / 100, currency: goal.currency)) / \(moneyText(Double(goal.targetCents) / 100, currency: goal.currency))").font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                            if let deadline = goal.deadline, !deadline.isEmpty { Text("Fecha límite: \(deadline)").font(.ui(.caption)).foregroundStyle(theme.muted) }
                            Button("Aportar") { contributing = goal }.font(.ui(.subheadline, .semibold)).foregroundStyle(theme.accent)
                        }.padding(18).background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.line)).contextMenu { Button("Eliminar meta", role: .destructive) { Task { await store.deleteGoal(goal) } } }
                    }
                    if store.goals.isEmpty { ContentUnavailableView("Sin metas todavía", systemImage: "target", description: Text("Tus metas aparecerán aquí.")) }
                }.padding(16)
            }
            .background(theme.paper.ignoresSafeArea())
            .navigationTitle("Plan y metas")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { showAddGoal = true } label: { Image(systemName: "plus") }.accessibilityLabel("Nueva meta") } }
            .refreshable { await store.load() }
            .sheet(isPresented: $showAddGoal) { AddGoalSheet() }
            .sheet(item: $contributing) { goal in GoalContributeSheet(goal: goal) }
        }
    }
}

struct DebtsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) var theme
    @State private var paying: Debt?
    @State private var showAddDebt = false
    @State private var editingDebt: Debt?
    @State private var simulating: Debt?
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Saldo pendiente").font(.ui(.caption)).foregroundStyle(Color(hex: 0xAABBD2))
                        Text(moneyText(store.debtsTotalDOP)).font(.sora(size: 36, .bold)).foregroundStyle(.white)
                        Text("\(store.debts.count) deudas · \(moneyText(store.debts.reduce(0) { $0 + store.converted($1.minimum, from: $1.currency) })) / mes").font(.ui(.subheadline)).foregroundStyle(Color(hex: 0xAABBD2))
                    }.padding(20).frame(maxWidth: .infinity, alignment: .leading).background(theme.navy).clipShape(RoundedRectangle(cornerRadius: 18))
                    ForEach(store.debts) { debt in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack { Text(debt.debtType == "credit_card" ? "Tarjeta de crédito" : "Préstamo").font(.ui(.caption)).foregroundStyle(theme.muted); Spacer(); Text(debt.name).font(.ui(.caption, .semibold)).foregroundStyle(theme.accent) }
                            Text(moneyText(debt.balance, currency: debt.currency)).font(.sora(size: 28, .bold)).foregroundStyle(theme.ink)
                            ProgressView(value: debt.paidRatio).tint(theme.accent)
                            HStack { Text("\(Int(debt.paidRatio * 100))% pagado").font(.ui(.caption)).foregroundStyle(theme.muted); Spacer(); Text("APR \(String(format: "%.2f", debt.apr))%").font(.ui(.caption)).foregroundStyle(theme.muted) }
                            HStack(spacing: 16) {
                                detail(label: "Pago mínimo", value: moneyText(debt.minimum, currency: debt.currency))
                                if let due = debt.dueDay { detail(label: "Vence el día", value: "\(due)") }
                                if let closing = debt.closingDay { detail(label: "Corte", value: "\(closing)") }
                            }
                            HStack(spacing: 10) { Button("Registrar pago") { paying = debt }.buttonStyle(.borderedProminent).tint(theme.accent); Button("Simular") { simulating = debt }.buttonStyle(.bordered); Button("Editar") { editingDebt = debt }.buttonStyle(.bordered) }
                        }.padding(18).background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.line)).contextMenu { Button("Eliminar deuda", role: .destructive) { Task { await store.deleteDebt(debt) } } }
                    }
                    if store.debts.isEmpty { ContentUnavailableView("Sin deudas", systemImage: "creditcard", description: Text("Tus deudas aparecerán aquí.")) }
                }.padding(16)
            }
            .background(theme.paper.ignoresSafeArea())
            .navigationTitle("Deudas")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { showAddDebt = true } label: { Image(systemName: "plus") }.accessibilityLabel("Nueva deuda") } }
            .sheet(item: $paying) { debt in PayDebtSheet(debt: debt) }
            .sheet(isPresented: $showAddDebt) { DebtSheet(item: nil) }
            .sheet(item: $editingDebt) { debt in DebtSheet(item: debt) }
            .sheet(item: $simulating) { debt in PayoffSheet(debt: debt) }
            .refreshable { await store.load() }
        }
    }
    private func detail(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) { Text(label).font(.ui(.caption2)).foregroundStyle(theme.muted); Text(value).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink) }
    }
}

struct PayDebtSheet: View {
    let debt: Debt
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var amountText = ""
    var body: some View {
        NavigationStack {
            Form {
                Section("Pago de deuda") {
                    Text(debt.name).font(.ui(.headline))
                    TextField("Monto", text: $amountText).keyboardType(.decimalPad)
                }
            }
            .navigationTitle("Registrar pago")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Confirmar pago") {
                        let amount = Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0
                        guard amount > 0 else { return }
                        Task { await store.payDebt(debt, amount: amount); dismiss() }
                    }.disabled((Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0) <= 0)
                }
            }
            .onAppear { amountText = "\(Int(debt.minimum))" }
        }
    }
}

struct ReportsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) var theme
    private var categoryTotals: [(name: String, value: Double)] {
        var totals: [String: Double] = [:]
        for tx in store.transactions where tx.amount < 0 { totals[tx.category, default: 0] += store.converted(abs(tx.amount), from: tx.currency) }
        return totals.map { (name: $0.key, value: $0.value) }.sorted { $0.value > $1.value }
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    donutSection
                    CashFlowCard()
                    heatmapSection
                    merchantsSection
                }.padding(16)
            }
            .background(theme.paper.ignoresSafeArea())
            .navigationTitle("Reportes")
            .refreshable { await store.load() }
        }
    }
    private var donutSection: some View {
        let slices = categoryTotals
        let total = slices.reduce(0) { $0 + $1.value }
        return VStack(alignment: .leading, spacing: 14) {
            Text("Gasto por categoría").font(.ui(.headline)).foregroundStyle(theme.ink)
            if slices.isEmpty {
                Text("Agrega un gasto para ver su distribución.").foregroundStyle(theme.muted)
            } else {
                Chart(slices, id: \.name) { slice in
                    SectorMark(angle: .value("Gasto", slice.value), innerRadius: .ratio(0.62), angularInset: 1.5)
                        .foregroundStyle(by: .value("Categoría", slice.name))
                }
                .frame(height: 210)
                .chartForegroundStyleScale(domain: slices.map(\.name), range: slices.map { categoryColor($0.name) })
                .overlay { VStack { Text(moneyText(total)).font(.ui(.headline)).foregroundStyle(theme.ink); Text("este período").font(.ui(.caption)).foregroundStyle(theme.muted) } }
                VStack(spacing: 0) {
                    ForEach(slices, id: \.name) { slice in
                        HStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: 3).fill(categoryColor(slice.name)).frame(width: 10, height: 10)
                            Text(slice.name).font(.ui(.subheadline)).foregroundStyle(theme.ink)
                            Spacer()
                            Text("\(total > 0 ? Int(slice.value / total * 100) : 0)%").font(.ui(.caption)).foregroundStyle(theme.muted)
                            Text(moneyText(slice.value)).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                        }.padding(.vertical, 8)
                    }
                }
            }
        }.padding(18).background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.line))
    }
    private var heatmapSection: some View {
        let calendar = Calendar.current
        let now = Date()
        let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? now
        let dayCount = calendar.range(of: .day, in: .month, for: now)?.count ?? 30
        let firstWeekday = (calendar.component(.weekday, from: monthStart) + 5) % 7 // Monday-first offset
        let formatter = Fmt.day
        var daily: [Int: Double] = [:]
        let monthPrefix = String(formatter.string(from: now).prefix(7))
        for tx in store.transactions where tx.amount < 0 && tx.occurredOn.hasPrefix(monthPrefix) {
            if let day = Int(tx.occurredOn.suffix(2)) { daily[day, default: 0] += store.converted(abs(tx.amount), from: tx.currency) }
        }
        let maxValue = max(daily.values.max() ?? 0, 1)
        let monthName = now.formatted(.dateTime.month(.wide).year())
        return VStack(alignment: .leading, spacing: 12) {
            Text("Mapa de gasto · \(monthName)").font(.ui(.headline)).foregroundStyle(theme.ink)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 7), spacing: 5) {
                ForEach(0..<firstWeekday, id: \.self) { _ in Color.clear.aspectRatio(1, contentMode: .fit) }
                ForEach(1...dayCount, id: \.self) { day in
                    let value = daily[day] ?? 0
                    let ratio = value / maxValue
                    Text("\(day)").font(.ui(.caption2, .medium))
                        .frame(maxWidth: .infinity).aspectRatio(1, contentMode: .fit)
                        .background(theme.accent.opacity(value > 0 ? 0.12 + 0.78 * ratio : 0))
                        .foregroundStyle(ratio > 0.55 ? .white : theme.ink)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(theme.line))
                }
            }
        }.padding(18).background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.line))
    }
    private var merchantsSection: some View {
        var totals: [String: Double] = [:]
        for tx in store.transactions where tx.amount < 0 { totals[tx.merchant, default: 0] += store.converted(abs(tx.amount), from: tx.currency) }
        let top = totals.sorted { $0.value > $1.value }.prefix(5)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Top comercios").font(.ui(.headline)).foregroundStyle(theme.ink)
            ForEach(Array(top.enumerated()), id: \.offset) { _, entry in
                HStack { Text(entry.key).foregroundStyle(theme.ink); Spacer(); Text(moneyText(entry.value)).fontWeight(.semibold).foregroundStyle(theme.ink) }
            }
            if top.isEmpty { Text("Sin gastos registrados.").foregroundStyle(theme.muted) }
        }.padding(18).background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.line))
    }
}

struct GoalContributeSheet: View {
    let goal: Goal
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var amountText = ""
    var body: some View {
        NavigationStack {
            Form {
                Section("Aporte") {
                    Text(goal.name).font(.ui(.headline))
                    TextField("Monto", text: $amountText).keyboardType(.decimalPad)
                }
            }
            .navigationTitle("Aportar")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        let amount = Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0
                        guard amount > 0 else { return }
                        Task { await store.addToGoal(goal, amount: amount); dismiss() }
                    }.disabled((Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0) <= 0)
                }
            }
        }
    }
}

struct AddGoalSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var targetText = ""
    @State private var currentText = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var photoDataUrl: String?
    private static func loadPhoto(_ item: PhotosPickerItem?) async -> String? {
        guard let item, let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return nil }
        let scale = min(1, 480 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: size)
        let resized = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let jpeg = resized.jpegData(compressionQuality: 0.62) else { return nil }
        return "data:image/jpeg;base64,\(jpeg.base64EncodedString())"
    }
    @State private var errorText: String?
    var body: some View {
        NavigationStack {
            Form {
                Section("Nueva meta") {
                    TextField("Nombre", text: $name)
                    TextField("Meta (RD$)", text: $targetText).keyboardType(.decimalPad)
                    TextField("Ahorrado (RD$)", text: $currentText).keyboardType(.decimalPad)
                }
                Section("Foto (opcional)") {
                    PhotosPicker(selection: $photoItem, matching: .images) { Label("Elegir foto", systemImage: "photo") }
                        .onChange(of: photoItem) { _, newItem in Task { photoDataUrl = await Self.loadPhoto(newItem) } }
                    if let photoDataUrl, let data = Data(base64Encoded: photoDataUrl.components(separatedBy: ",").last ?? ""), let uiImage = UIImage(data: data) { Image(uiImage: uiImage).resizable().scaledToFill().frame(height: 130).clipped().clipShape(RoundedRectangle(cornerRadius: 12)) }
                }
                if let errorText { Text(errorText).foregroundStyle(.red) }
            }
            .navigationTitle("Nueva meta")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        Task {
                            let target = Double(targetText.replacingOccurrences(of: ",", with: ".")) ?? 0
                            let current = Double(currentText.replacingOccurrences(of: ",", with: ".")) ?? 0
                            guard !name.trimmingCharacters(in: .whitespaces).isEmpty, target > 0 else { errorText = "Completa nombre y meta."; return }
                            if await store.addGoal(name: name.trimmingCharacters(in: .whitespaces), target: target, current: current, photo: photoDataUrl) { dismiss() } else { errorText = "No pudimos guardar la meta." }
                        }
                    }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

struct AddAccountSheet: View {
    var existing: Account? = nil
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var institution = ""
    @State private var type = "checking"
    @State private var currency = "DOP"
    @State private var balanceText = ""
    @State private var last4 = ""
    @State private var origin = "manual"
    @State private var errorText: String?
    var body: some View {
        NavigationStack {
            Form {
                Section("Cuenta nueva") {
                    TextField("Nombre de la cuenta", text: $name)
                    TextField("Institución u origen", text: $institution)
                    Picker("Tipo", selection: $type) { Text("Corriente").tag("checking"); Text("Ahorros").tag("savings"); Text("Efectivo").tag("cash"); Text("Tarjeta de crédito").tag("credit"); Text("Billetera digital").tag("wallet"); Text("Inversión").tag("investment") }
                    Picker("Moneda", selection: $currency) { Text("DOP · RD$").tag("DOP"); Text("USD").tag("USD"); Text("EUR").tag("EUR"); Text("GBP").tag("GBP"); Text("CAD").tag("CAD") }
                    TextField("Saldo actual", text: $balanceText).keyboardType(.decimalPad)
                    TextField("Últimos 4 dígitos (opcional)", text: $last4).keyboardType(.numberPad)
                    Picker("Origen", selection: $origin) { Text("Manual").tag("manual"); Text("Banco RD").tag("local_bank"); Text("Banco internacional").tag("international_bank"); Text("PayPal").tag("paypal"); Text("Wise").tag("wise"); Text("Revolut").tag("revolut") }
                }
                if let errorText { Text(errorText).foregroundStyle(.red) }
            }
            .navigationTitle(existing == nil ? "Nueva cuenta" : "Editar cuenta")
            .onAppear { if let existing { name = existing.name; institution = existing.institution; type = existing.accountType; currency = existing.currency; balanceText = "\(existing.balance)"; last4 = existing.lastFour ?? ""; origin = existing.origin } }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar cuenta") {
                        Task {
                            let balance = Double(balanceText.replacingOccurrences(of: ",", with: ".")) ?? 0
                            let trimmedName = name.trimmingCharacters(in: .whitespaces); let trimmedInstitution = institution.trimmingCharacters(in: .whitespaces); let trimmedLast4 = last4.trimmingCharacters(in: .whitespaces)
                            let savedOk: Bool
                            if let existing { savedOk = await store.updateAccount(Account(id: existing.id, name: trimmedName, institution: trimmedInstitution, accountType: type, currency: currency, balanceCents: Int((balance * 100).rounded()), lastFour: trimmedLast4.isEmpty ? nil : trimmedLast4, origin: origin)) }
                            else { savedOk = await store.addAccount(name: trimmedName, institution: trimmedInstitution, type: type, currency: currency, balance: balance, last4: trimmedLast4, origin: origin) }
                            if savedOk { dismiss() } else { errorText = "No pudimos guardar la cuenta." }
                        }
                    }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || institution.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
