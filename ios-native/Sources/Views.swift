import SwiftUI
import Charts
import UIKit
import PhotosUI
import VisionKit

func categoryColor(_ name: String) -> Color {
    Color(hex: Catalog.info(name)?.hex ?? 0x94A3B8)
}

func categoryIcon(_ name: String) -> String {
    Catalog.info(name)?.icon ?? (name == "Transferencia" ? "arrow.left.arrow.right" : "tag.fill")
}

struct CategoryTile: View {
    let category: String
    var size: CGFloat = 40
    var body: some View {
        Image(systemName: categoryIcon(category)).font(.system(size: size * 0.4, weight: .semibold)).foregroundStyle(categoryColor(category)).accessibilityHidden(true)
            .frame(width: size, height: size).background(categoryColor(category).opacity(0.16)).clipShape(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
    }
}

func monogram(_ text: String) -> String {
    let words = text.split(separator: " ")
    if words.count > 1 { return String([words[0].first ?? "?", words[1].first ?? "?"]).uppercased() }
    return String(text.prefix(2)).uppercased()
}

struct TransactionRow: View {
    let tx: Tx
    /// Hidden inside day groups, where the section header already says the day.
    var showDate = true
    /// A receipt photo is kept for this entry.
    var hasReceipt = false
    /// Household label, passed only when it is not the default and the user has labels at all.
    var scope: Scope? = nil
    @Environment(\.cuadraTheme) var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage("cuadra.private") private var privateMode = false
    private var spokenSummary: String {
        let kind = tr(tx.amount >= 0 ? "Ingreso" : "Gasto")
        let amount = privateMode ? tr("Monto oculto") : moneyText(abs(tx.amount), currency: tx.currency)
        var parts = [tx.merchant, tr(tx.category), tx.accountName, friendlyDay(tx.occurredOn), "\(kind) \(amount)"]
        if !tx.reviewed { parts.append(tr("Por revisar")) }
        if hasReceipt { parts.append(tr("Con recibo")) }
        if let scope { parts.append(tr(scope.title)) }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }
    var body: some View {
        // At accessibility sizes the amount drops below the text; side by side it squeezed the merchant to one letter per line.
        let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            CategoryTile(category: tx.category)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(tx.merchant).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink).lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                    if hasReceipt { Image(systemName: "paperclip").font(.ui(.caption)).foregroundStyle(theme.muted).accessibilityLabel("Con recibo") }
                }
                Text((showDate ? "\(tr(tx.category)) · \(tx.accountName) · \(friendlyDay(tx.occurredOn))" : "\(tr(tx.category)) · \(tx.accountName)") + (scope.map { " · " + tr($0.title) } ?? "")).font(.ui(.caption)).foregroundStyle(theme.muted).lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
                if !tx.reviewed { Text("Por revisar").font(.ui(.caption2, .semibold)).foregroundStyle(theme.warnText).padding(.horizontal, 7).padding(.vertical, 2).background(theme.orange.opacity(theme.isDark ? 0.20 : 0.14), in: Capsule()) }
                if let tags = tx.tags, !tags.isEmpty {
                    HStack(spacing: 5) { ForEach(tags, id: \.self) { tag in Text(tag).font(.ui(.caption2, .medium)).padding(.horizontal, 7).padding(.vertical, 2).background(theme.raised).foregroundStyle(theme.accent).clipShape(Capsule()) } }
                }
            }
            Spacer(minLength: 8)
            Text((tx.amount >= 0 ? "+" : "−") + moneyText(abs(tx.amount), currency: tx.currency)).font(.ui(.subheadline, .semibold)).foregroundStyle(tx.amount >= 0 ? theme.incomeText : theme.ink)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: false)
                .privacy(privateMode, radius: 5)
        }.padding(.vertical, 10).padding(.horizontal, 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenSummary)
        .accessibilityAddTraits(.isButton)
    }
}

struct TransactionsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) var theme
    /// Shown on a row only once the user has any label, and never for the default.
    private func rowScope(_ tx: Tx) -> Scope? {
        guard !store.scopes.isEmpty else { return nil }
        let scope = HouseholdView.scope(of: tx, map: store.scopes, accounts: store.accounts)
        return scope == .personal ? nil : scope
    }
    @State private var search = ""
    @State private var onlyPending = false
    @State private var onlyReceipts = false
    @State private var showAdd = false
    @State private var showTransfer = false
    @State private var showTransferHistory = false
    @State private var showImporter = false
    @State private var importSummary: String?
    @State private var editingTx: Tx?
    @State private var sharing: Tx?
    @State private var selecting = ShotArgs.flag("cuadra.select")
    @State private var selected = Set<String>()
    @State private var undo: UndoState?
    @State private var scopeFilter: Scope? = Scope(rawValue: ShotArgs.string("cuadra.scope") ?? "")
    @State private var savedViews = TransactionViewPresets.load()
    @State private var activeView: TransactionViewPreset?
    @State private var showSavedViews = false
    private var scoped: [Tx] { store.scoped(store.transactions, scopeFilter) }
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var receiptTxIds: Set<String> { Set(store.receipts.map(\.txId)) }
    private var pendingCount: Int { store.transactions.filter { !$0.reviewed }.count }
    private var filtered: [Tx] {
        var base = onlyPending ? scoped.filter { !$0.reviewed } : scoped
        if onlyReceipts { let ids = receiptTxIds; base = base.filter { $0.id.map(ids.contains) ?? false } }
        if let activeView {
            base = base.filter { TransactionViewPresets.matches(activeView, tx: $0, accounts: store.accounts, recurring: store.recurringItems, debts: store.debts, scope: rowScope($0)) }
        }
        guard !search.isEmpty else { return base }
        let query = search.lowercased()
        // Receipt text and accents: "Cafetería" finds "cafeteria", and words printed on the receipt find the entry.
        let hits = Set(ReceiptIndex.search(search, refs: store.receipts, txs: base).compactMap(\.id))
        return base.filter { "\($0.merchant) \($0.category) \($0.accountName) \(($0.tags ?? []).joined(separator: " "))".lowercased().contains(query) || ($0.id.map(hits.contains) ?? false) }
    }
    private var groups: [(key: String, items: [Tx])] {
        var order: [String] = []
        var buckets: [String: [Tx]] = [:]
        for tx in filtered {
            let key = tx.occurredOn
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(tx)
        }
        return order.map { (key: $0, items: buckets[$0] ?? []) }
    }
    private func dayHeader(_ group: (key: String, items: [Tx])) -> some View {
        let net = group.items.reduce(0) { $0 + store.converted($1.amount, from: $1.currency) }
        return HStack {
            Text(friendlyDay(group.key)).font(.ui(.footnote, .semibold)).foregroundStyle(theme.muted).textCase(nil)
            Spacer()
            Text((net >= 0 ? "+" : "−") + moneyText(abs(net))).font(.ui(.footnote, .semibold)).monospacedDigit().foregroundStyle(theme.muted).textCase(nil)
        }
    }
    private var reviewBar: some View {
        let key = Fmt.month.string(from: Date())
        let month = Aggregates.totals(scoped, monthPrefix: key) { store.converted($0, from: $1) }
        let income = month.income, spent = month.spent
        let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        return VStack(spacing: 10) {
            layout {
                summaryTile("Entró", "+" + moneyText(income), theme.incomeText)
                summaryTile("Salió", "−" + moneyText(spent), theme.ink)
            }
                GlassGroup(spacing: 8) {
                    HStack(spacing: 8) {
                    filterChip("Todos", selected: !onlyPending) { onlyPending = false }
                    filterChip("Por revisar", count: pendingCount, selected: onlyPending) { onlyPending = true }
                    if !store.receipts.isEmpty || onlyReceipts { filterChip("Con recibo", selected: onlyReceipts) { onlyReceipts.toggle() } }
                    Spacer(minLength: 0)
                }
            }.sensoryFeedback(.selection, trigger: onlyPending)
            if !savedViews.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(savedViews) { view in
                            filterChip(view.name, selected: activeView?.id == view.id) { activeView = activeView?.id == view.id ? nil : view }
                        }
                        Button { showSavedViews = true } label: { Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44) }
                            .accessibilityLabel("Administrar vistas guardadas")
                    }.padding(.horizontal, 16)
                }
            }
            ScopeFilterBar(selection: $scopeFilter)
        }.padding(.horizontal, 16).padding(.vertical, 10)
    }
    private func filterChip(_ title: String, count: Int = 0, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(LocalizedStringKey(title)).font(.ui(.subheadline, .semibold))
                if count > 0 { Text("\(count)").font(.ui(.caption, .bold)).monospacedDigit() }
            }
            .foregroundStyle(selected && !theme.isDark ? Color.white : Color.primary).padding(.horizontal, 16).frame(minHeight: 44)
            // Selected is a solid brand fill: the old 35% tint was a pale blob on the light page.
            .glass(Capsule(), tint: selected ? (theme.isDark ? theme.accent.opacity(0.45) : theme.accent) : nil, interactive: true, solid: selected ? (theme.isDark ? theme.accent.opacity(0.45) : theme.accent) : nil)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
    private func summaryTile(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(LocalizedStringKey(title)).font(.ui(.caption)).foregroundStyle(theme.muted)
            Text(value).font(.ui(.subheadline, .bold)).monospacedDigit().foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.6)
        }.padding(12).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
    }
    private func saveViews(_ values: [TransactionViewPreset]) {
        savedViews = values
        TransactionViewPresets.save(values)
        if let activeView, !values.contains(activeView) { self.activeView = nil }
    }
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                reviewBar
                RuleOfferBanner()
                if filtered.isEmpty {
                    ScrollView {
                        if onlyPending { EmptyState(icon: "checkmark.circle", title: "Todo revisado", message: "No tienes movimientos por revisar.") }
                        else if onlyReceipts && search.isEmpty { EmptyState(icon: "paperclip", title: "Sin recibos", message: "Los movimientos con foto de recibo aparecen aquí.") }
                        else if !search.isEmpty { EmptyState(icon: "magnifyingglass", title: "Sin resultados", message: "Prueba con otra búsqueda.") }
                        else { EmptyState(icon: "list.bullet", title: "Sin movimientos", message: "Registra tu primer gasto o ingreso, o importa el CSV de tu banco.", action: "Agregar movimiento") { showAdd = true } }
                    }
                } else {
                    let withReceipt = receiptTxIds
                    List {
                        ForEach(groups, id: \.key) { group in
                            Section {
                                ForEach(group.items) { tx in
                                    TransactionRow(tx: tx, showDate: false, hasReceipt: tx.id.map(withReceipt.contains) ?? false, scope: rowScope(tx))
                                        .listRowInsets(EdgeInsets()).listRowBackground(RowGlass())
                                        .swipeActions(edge: .leading) { Button { Task { await store.toggleReviewed(tx) } } label: { Label(tx.reviewed ? "Marcar pendiente" : "Marcar revisado", systemImage: "eye") }.tint(.green) }
                                        .swipeActions(edge: .trailing, allowsFullSwipe: false) { Button { Task { await store.repeatTransaction(tx) } } label: { Label("Repetir hoy", systemImage: "arrow.2.squarepath") }.tint(.blue); Button(role: .destructive) { Task { await store.deleteTransaction(tx) } } label: { Label("Borrar", systemImage: "trash") } }
                                        .contextMenu { Button("Repetir hoy") { Task { await store.repeatTransaction(tx) } }; Button("Marcar revisado") { Task { await store.toggleReviewed(tx) } }; Button("Copiar monto") { UIPasteboard.general.string = "\(tx.amount)" }; Button("Editar") { editingTx = tx }; if store.canShare(tx) && !store.isShared(tx) { Button("Compartir con el hogar") { sharing = tx } } }
                                        .modifier(SelectableRow(selecting: selecting, isSelected: selected.contains(tx.id ?? ""), toggle: { if let id = tx.id { if selected.contains(id) { selected.remove(id) } else { selected.insert(id) } } }, open: { editingTx = tx }))
                                }
                            } header: {
                                dayHeader(group)
                            }
                        }
                    }.listStyle(.insetGrouped).scrollContentBackground(.hidden)
                }
            }
            .bottomFade()
            .background(AuroraBackground())
            .navigationTitle("Movimientos")
            .modifier(BulkChrome(selecting: $selecting, selected: $selected, undo: $undo, visible: filtered.compactMap(\.id)))
            .task(id: store.transactions.count) { if ShotArgs.flag("cuadra.select"), selected.isEmpty { selected = Set(filtered.prefix(3).compactMap(\.id)) } }
            .searchable(text: $search, prompt: "Buscar movimientos")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Menu { Button("Nuevo movimiento") { showAdd = true }; Button { showTransfer = true } label: { Label("Transferir entre cuentas", systemImage: "arrow.left.arrow.right") }; Button { showTransferHistory = true } label: { Label("Ver transferencias", systemImage: "list.bullet.rectangle") }; Button("Importar CSV") { showImporter = true } } label: { Image(systemName: "plus.circle.fill") }.accessibilityLabel("Agregar movimiento") } }
            .sheet(isPresented: $showAdd) { AddTransactionSheet(isIncome: false) }
            .sheet(isPresented: $showTransfer) { TransferSheet() }
            .sheet(isPresented: $showTransferHistory) { TransferHistoryView() }
            .sheet(item: $editingTx) { tx in EditTransactionSheet(tx: tx) }
            .sheet(item: $sharing) { tx in ShareToHouseholdSheet(tx: tx) }
            .sheet(isPresented: $showSavedViews) { TransactionViewsSheet(values: savedViews, onSave: saveViews) }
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
        guard (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 <= 5_000_000, let text = try? String(contentsOf: url, encoding: .utf8) else { importSummary = tr("No pudimos leer el archivo."); return }
        let rows = normalizeImportedCsv(parseCsvText(text))
        var seen = Set(store.transactions.map { "\($0.merchant.lowercased())|\($0.amount)|\($0.accountName)|\($0.occurredOn)" })
        var added = 0; var skipped = 0
        for row in rows {
            let key = "\(row.merchant.lowercased())|\(row.amount)|Importado|\(row.date)"
            if seen.contains(key) { skipped += 1; continue }
            seen.insert(key)
            if await store.addTransaction(merchant: row.merchant, signedAmount: row.amount, category: row.category, account: "Importado", currency: Money.base, date: row.date, tags: []) { added += 1 }
        }
        importSummary = trf("Importados: %lld", added) + (skipped > 0 ? " · " + trf("Omitidos: %lld", skipped) : "")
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
    @State private var smartResult: SmartEntry?
    @State private var currency = Money.base
    @Environment(\.cuadraTheme) private var theme
    @StateObject private var voice = VoiceCapture()
    @State private var useSplits = false
    @State private var splitCategory1 = "Alimentación"
    @State private var splitCategory2 = "Servicios"
    @State private var splitAmount1Text = ""
    @State private var splitAmount2Text = ""
    @State private var errorText: String?
    @State private var busy = false
    @State private var receiptItem: PhotosPickerItem?
    @State private var scanning = false
    /// The scanned photo and its text, kept in memory only until the movement is saved.
    @State private var showCamera = false
    @State private var receiptData: Data? = ShotArgs.flag("cuadra.shotReceipt") ? ShotImages.receipt(0) : nil
    @State private var receiptLines: [String] = []
    @State private var keepPhoto = ShotArgs.flag("cuadra.shotReceipt")
    @State private var receiptNote: String?
    @State private var askKeepPhoto = false
    @State private var receiptSaveFailed = false
    @State private var receiptReviewRequired = false
    @State private var receiptConfirmed = false
    @State private var receiptConfidence = 0
    @AppStorage("cuadra.receipts.prompted") private var keepPrompted = false
    init(isIncome: Bool) { _isIncome = State(initialValue: isIncome) }
    private func typeChip(_ title: String, income: Bool) -> some View {
        Button { isIncome = income } label: {
            Text(LocalizedStringKey(title)).font(.ui(.subheadline, .semibold)).foregroundStyle(.primary).lineLimit(1).fixedSize(horizontal: true, vertical: false).padding(.horizontal, 20).frame(minHeight: 44)
                .glass(Capsule(), tint: isIncome == income ? theme.accent.opacity(0.35) : nil, interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isIncome == income ? .isSelected : [])
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Entrada rápida") {
                    HStack {
                        TextField("Ej. Cena 1,250 con Visa", text: $smartText).onChange(of: smartText) { _, newValue in parseSmart(newValue) }
                        Button { Task { await voice.toggle() } } label: { Image(systemName: voice.listening ? "mic.fill" : "mic").foregroundStyle(voice.listening ? Color.red : Color.accentColor).frame(width: 44, height: 44) }
                            .buttonStyle(.plain).accessibilityLabel(voice.listening ? "Detener dictado" : "Dictar movimiento")
                    }
                    if let result = smartResult, let amount = result.amount {
                        HStack { SuggestionChip(category: result.category ?? category, caption: tr("Entendido"), detail: [result.merchant, moneyText(amount, currency: currency), tr(result.category ?? category)].compactMap { $0 }.joined(separator: " · ")); Spacer(minLength: 0) }
                            .listRowBackground(RowGlass()).listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    }
                    if voice.unavailable { Text("Activa el micrófono y el reconocimiento de voz en Ajustes de iOS.").font(.ui(.caption)).foregroundStyle(.secondary) }
                    PhotosPicker(selection: $receiptItem, matching: .images) { Label(scanning ? "Leyendo recibo" : "Escanear recibo", systemImage: "doc.viewfinder").font(.ui(.footnote)) }
                        .disabled(scanning)
                        .onChange(of: receiptItem) { _, item in if let item { Task { await scanReceipt(item) } } }
                    if DocumentCamera.isSupported {
                        Button { if DocumentCamera.denied { errorText = "Activa la cámara para Cuadra en Ajustes de iOS." } else { errorText = nil; showCamera = true } } label: { Label("Escanear con la cámara", systemImage: "camera.viewfinder").font(.ui(.footnote)) }.disabled(scanning)
                    }
                    if receiptData != nil {
                        Toggle("Guardar foto del recibo", isOn: Binding(get: { keepPhoto }, set: { on in if on && !keepPrompted { askKeepPhoto = true } else { keepPhoto = on } }))
                    }
                    if let receiptNote { Text(receiptNote).font(.ui(.caption)).foregroundStyle(.secondary) }
                    if receiptConfidence > 0 {
                        Label(
                            receiptReviewRequired
                                ? trf("La lectura tiene %lld%% de confianza. Revisa los campos antes de guardar.", receiptConfidence)
                                : tr("Revisado"),
                            systemImage: receiptReviewRequired ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"
                        )
                        .font(.ui(.caption, .semibold))
                        .foregroundStyle(receiptReviewRequired ? theme.warnText : theme.incomeText)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .combine)
                    }
                    Button { pasteAlert() } label: { Label("Pegar alerta del banco", systemImage: "text.badge.plus").font(.ui(.footnote)) }
                    NavigationLink { BackTapGuideView() } label: { Label("Anota con doble toque", systemImage: "hand.tap.fill").font(.ui(.footnote)) }
                }.listRowBackground(RowGlass())
                Section { AmountHero(title: isIncome ? "Monto del ingreso" : "Monto del gasto", text: $amountText, currency: currency) }
                Section("Movimiento") {
                    TextField("Descripción", text: $merchant)
                    Picker("Moneda", selection: $currency) { ForEach(Store.currencyCodes, id: \.self) { Text("\($0) · \(CurrencyInfo.name($0))").tag($0) } }
                    CategoryPicker(title: "Categoría", selection: $category, income: isIncome)
                    let guesses = Learner.suggestTop(merchant: merchant, income: isIncome, history: store.transactions, corrections: store.corrections, rules: store.rules).filter { $0.category != category }
                    if !guesses.isEmpty { GuessChips(guesses: guesses) { category = $0 }.listRowBackground(RowGlass()).listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16)) }
                    let frequent = Catalog.frequent(store.transactions, income: isIncome)
                    if !frequent.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(frequent, id: \.self) { name in
                                    Button { category = name } label: {
                                        Label(LocalizedStringKey(name), systemImage: categoryIcon(name)).font(.ui(.footnote, .medium)).padding(.horizontal, 12).frame(minHeight: 36)
                                            .background(category == name ? theme.orange.opacity(0.2) : theme.raised, in: Capsule())
                                            .overlay(Capsule().stroke(category == name ? theme.orange : Color.clear, lineWidth: 1))
                                            .foregroundStyle(theme.ink)
                                    }
                                    .buttonStyle(.plain).accessibilityAddTraits(category == name ? .isSelected : [])
                                }
                            }
                        }
                    }
                    Picker("Cuenta", selection: $account) {
                        ForEach(store.accounts.isEmpty ? ["Efectivo"] : store.accounts.map { "\($0.institution) · \($0.name)" }, id: \.self) { Text(tr($0)).tag($0) }
                        if !store.accounts.isEmpty { Text("Efectivo").tag("Efectivo") }
                    }
                    DatePicker("Fecha", selection: $date, displayedComponents: .date)
                    TextField("Etiquetas (separadas por coma)", text: $tagsText)
                    TagSuggestions(text: $tagsText)
                    Toggle("Dividir en dos categorías", isOn: $useSplits)
                    if useSplits {
                        CategoryPicker(title: "Primera categoría", selection: $splitCategory1)
                        TextField("Monto primera parte", text: $splitAmount1Text).keyboardType(.decimalPad)
                        CategoryPicker(title: "Segunda categoría", selection: $splitCategory2)
                        TextField("Monto segunda parte", text: $splitAmount2Text).keyboardType(.decimalPad)
                        Text("El total dividido debe coincidir con el movimiento").font(.ui(.caption)).foregroundStyle(.secondary)
                    }
                }.listRowBackground(RowGlass())
                if let errorText { Text(tr(errorText)).foregroundStyle(.red).listRowBackground(RowGlass()) }
            }
            // Outside the list rows: glass chips inside a Form row draw a faint band behind them.
            .safeAreaInset(edge: .top, spacing: 0) {
                GlassGroup(spacing: 8) {
                    HStack(spacing: 8) { typeChip("Gasto", income: false); typeChip("Ingreso", income: true); Spacer(minLength: 0) }
                }.padding(.horizontal, 16).padding(.vertical, 8)
            }
            .sensoryFeedback(.selection, trigger: isIncome)
            .onChange(of: isIncome) { _, income in
                let list = income ? Catalog.income : Catalog.expense
                if !list.contains(where: { $0.name == category }) { category = list[0].name }
            }
            .sheetBackdrop().dismissKeyboardOnScroll()
            .navigationTitle(isIncome ? "Nuevo ingreso" : "Nuevo gasto")
            .onChange(of: voice.transcript) { _, text in smartText = text }
            .fullScreenCover(isPresented: $showCamera) {
                DocumentCamera(onImage: { data in showCamera = false; Task { scanning = true; defer { scanning = false }; await processReceipt(data) } }, onCancel: { showCamera = false }, onError: { showCamera = false; errorText = "No pudimos usar la cámara." }).ignoresSafeArea()
            }
            .alert("¿Guardar fotos de recibos?", isPresented: $askKeepPhoto) {
                Button("Guardar fotos") { keepPrompted = true; keepPhoto = true }
                Button("Ahora no", role: .cancel) {}
            } message: { Text("La foto se guarda solo en este iPhone y no se sube a ninguna parte. Ocupa unos 150 a 400 KB por recibo y puedes borrarla cuando quieras.") }
            .alert("El movimiento se guardó", isPresented: $receiptSaveFailed) {
                Button("Cerrar") { dismiss() }
            } message: { Text("No pudimos guardar la foto del recibo.") }
            .alert("Confirma los datos del recibo", isPresented: $receiptReviewRequired) {
                Button("Usar estos datos") { receiptConfirmed = true }
                Button("Revisar ahora", role: .cancel) { receiptConfirmed = false }
            } message: {
                Text(trf("La lectura tiene %lld%% de confianza. Revisa comercio, monto, moneda, fecha y categoría antes de guardar.", receiptConfidence))
            }
            .task(id: smartText) { await refineSmart(smartText) }
            .onDisappear { voice.stop() }
            .onAppear {
                // Launch arguments used by the screenshot workflow.
                if let text = UserDefaults.standard.string(forKey: "cuadra.smart"), smartText.isEmpty { smartText = text; parseSmart(text) }
                if let text = UserDefaults.standard.string(forKey: "cuadra.merchant"), merchant.isEmpty { merchant = text }
            }
            .pinnedAction("Guardar", enabled: !(busy || merchant.trimmingCharacters(in: .whitespaces).isEmpty || parsedAmount <= 0)) { Task { await save() } }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
            }
        }
    }
    private func pasteAlert() {
        let r = AlertParser.parse(UIPasteboard.general.string ?? "")
        guard let cents = r.cents else { errorText = "No encontramos un monto en el texto copiado."; return }
        errorText = nil
        isIncome = r.isIncome
        amountText = String(format: "%.2f", Double(cents) / 100)
        if let code = r.currency, Store.currencyCodes.contains(code) { currency = code }
        if let name = r.merchant { merchant = name; if let learned = Learner.suggest(merchant: name, income: r.isIncome, history: store.transactions) { category = learned.category } }
        if let iso = r.date, let day = Fmt.day.date(from: iso) { date = day }
        Haptics.success()
    }
    private func scanReceipt(_ item: PhotosPickerItem) async {
        scanning = true; errorText = nil
        defer { scanning = false; receiptItem = nil }
        guard let data = try? await item.loadTransferable(type: Data.self) else { errorText = "No pudimos leer el recibo."; return }
        await processReceipt(data)
    }
    /// Reads a receipt photo from the picker or the camera and fills the form.
    private func processReceipt(_ data: Data) async {
        errorText = nil
        let lines = await ReceiptScanner.lines(from: data)
        let result = ReceiptParser.parse(lines)
        guard result.cents != nil || result.merchant != nil else { errorText = "No pudimos leer el recibo."; return }
        receiptData = store.isDemo ? nil : data; receiptLines = lines; receiptNote = nil
        if let kept = ReceiptIndex.duplicate(of: ReceiptStore.sha256(data), refs: store.receipts) {
            keepPhoto = false; receiptData = nil
            receiptNote = store.transactions.first { $0.id == kept.txId }.map { trf("Esta foto ya está guardada en %@.", $0.merchant) } ?? tr("Esta foto ya está guardada.")
        } else { keepPhoto = keepPrompted }
        isIncome = false
        if let cents = result.cents { amountText = String(format: "%.2f", Double(cents) / 100) }
        if let name = result.merchant { merchant = name; if let learned = Learner.suggest(merchant: name, income: false, history: store.transactions) { category = learned.category } }
        if let iso = result.date, let day = Fmt.day.date(from: iso) { date = day }
        if let code = ReceiptParser.currency(lines), Store.currencyCodes.contains(code) { currency = code }
        receiptConfidence = ReceiptParser.confidence(result, lines: lines)
        receiptConfirmed = receiptConfidence >= 80
        receiptReviewRequired = receiptConfidence < 80
        Haptics.success()
    }
    private var parsedAmount: Double { Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0 }
    private func parseSmart(_ text: String) {
        let entry = SmartEntry.parse(text, accounts: store.accounts, isIncome: isIncome, history: store.transactions)
        smartResult = entry.hadNumber ? entry : nil
        guard entry.hadNumber else { return }
        apply(entry)
    }
    /// Understands longer notes with the on-device model once typing pauses. The rule result stays if the model is absent or unsure.
    private func refineSmart(_ text: String) async {
        guard SmartEntryAI.isAvailable, text.split(separator: " ").count >= 2 else { return }
        try? await Task.sleep(for: .milliseconds(800))
        guard !Task.isCancelled else { return }
        let rule = SmartEntry.parse(text, accounts: store.accounts, isIncome: isIncome, history: store.transactions)
        guard rule.hadNumber, let better = await SmartEntryAI.parse(text, accounts: store.accounts, rule: rule), !Task.isCancelled, smartText == text, better != rule else { return }
        smartResult = better
        apply(better)
    }
    private func apply(_ entry: SmartEntry) {
        if let amount = entry.amount { amountText = "\(amount)" }
        if let name = entry.merchant { merchant = name }
        if let found = entry.account { account = found }
        if let found = entry.category { category = found }
        if let income = entry.isIncome { isIncome = income }
    }
    private func save() async {
        // A low-confidence extraction must be confirmed even when the photo is not kept.
        if !receiptConfirmed && !receiptLines.isEmpty {
            receiptReviewRequired = true
            return
        }
        busy = true; defer { busy = false }
        let formatter = Fmt.day
        let tags = tagsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let splitAmount1 = Double(splitAmount1Text.replacingOccurrences(of: ",", with: ".")) ?? 0
        let splitAmount2 = Double(splitAmount2Text.replacingOccurrences(of: ",", with: ".")) ?? 0
        let splitRows: [Split] = useSplits ? [Split(category: splitCategory1, amount: splitAmount1), Split(category: splitCategory2, amount: splitAmount2)].filter { $0.amount > 0 } : []
        if useSplits && (splitRows.count < 2 || abs(splitRows.reduce(0) { $0 + $1.amount } - parsedAmount) > 0.01) { errorText = "Las divisiones deben sumar el total."; return }
        let newId = UUID().uuidString
        let ok = await store.addTransaction(merchant: merchant.trimmingCharacters(in: .whitespaces), signedAmount: isIncome ? parsedAmount : -parsedAmount, category: category, account: account, currency: currency, date: formatter.string(from: date), tags: tags, splits: splitRows, roundUp: true, id: newId)
        if ok, keepPhoto, let data = receiptData {
            guard case .saved = store.attachReceipt(data, ocrLines: receiptLines, txId: newId) else {
                Haptics.failure(); receiptSaveFailed = true; return
            }
        }
        if ok { Haptics.success(); dismiss() } else { Haptics.failure(); errorText = "No pudimos guardar el movimiento. Revisa tu conexión e inténtalo otra vez." }
    }
}

struct BudgetsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) var theme
    @State private var showBudgetEdit = false
    @State private var showPaycheck = false
    @State private var showBudgetReview = false
    @State private var showMove = UserDefaults.standard.string(forKey: "cuadra.sheet") == "envelope"
    private let defaultCategories = ["Vivienda", "Alimentación", "Transporte", "Hogar y servicios", "Salud", "Vida y ocio", "Educación", "Entretenimiento"]
    private var categories: [String] {
        var result = defaultCategories
        for category in store.budgets.map(\.category) where !category.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !result.contains(category) { result.append(category) }
        return result
    }
    private var monthKey: String { let f = Fmt.month; return f.string(from: Date()) }
    private func spent(_ category: String, monthPrefix: String? = nil) -> Double {
        let aliases = Catalog.budgetCategories(for: category)
        return Aggregates.spent(in: aliases, monthPrefix: monthPrefix ?? monthKey, store.transactions) { store.converted($0, from: $1) }
    }
    private var lastMonthKey: String { Fmt.month.string(from: Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()) }
    private var historyMonths: [String] {
        (1...3).compactMap { offset in
            guard let date = Calendar.current.date(byAdding: .month, value: -offset, to: Date()) else { return nil }
            return Fmt.month.string(from: date)
        }
    }
    private func historicalAverage(_ category: String) -> Int? {
        let aliases = Catalog.budgetCategories(for: category)
        let samples = historyMonths.map { month in
            Cents.from(Aggregates.spent(in: aliases, monthPrefix: month, store.transactions) { store.converted($0, from: $1) })
        }.filter { $0 > 0 }
        return BudgetMath.averageCents(samples)
    }
    private var attentionCategories: [String] {
        categories.filter { category in
            let plan = store.budgets.first { $0.category == category }?.plannedCents ?? 0
            let used = Cents.from(spent(category))
            let history = historicalAverage(category) ?? 0
            return used > plan || (plan == 0 && history > 0)
        }
    }
    private func carry(_ category: String, planned: Double) -> Double {
        // Last month's own plan when it was saved; otherwise this month's stands in for it.
        let lastPlan = store.lastMonthBudgets.first { $0.category == category }.map { Double($0.plannedCents) / 100 } ?? planned
        return BudgetMath.carryIn(rollover: store.budgets.first { $0.category == category }?.rollover ?? false, planned: lastPlan, spentLastMonth: spent(category, monthPrefix: lastMonthKey))
    }
    private var income: Double { Aggregates.totals(store.transactions, monthPrefix: monthKey) { store.converted($0, from: $1) }.income }
    /// One row per envelope: base plan and what is left after spending, in cents.
    private var moveRows: [EnvelopeMoveSheet.Row] {
        categories.map { category in
            let base = store.budgets.first { $0.category == category }?.plannedCents ?? 0
            let carried = carry(category, planned: Double(base) / 100)
            return EnvelopeMoveSheet.Row(category: category, baseCents: base, availableCents: Int(((Double(base) / 100 + carried - spent(category)) * 100).rounded()))
        }
    }
    var body: some View {
        Group {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    let plannedTotal = store.budgets.reduce(0.0) { $0 + Double($1.plannedCents) / 100 }
                    let left = income - plannedTotal
                    let incomeCard = summaryCard(title: "Ingresos", value: income)
                    let leftCard = assignCard(income: income, planned: plannedTotal)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { incomeCard; leftCard }
                        VStack(spacing: 12) { incomeCard; leftCard }
                    }
                    if !store.budgets.isEmpty {
                        Button { showMove = true } label: { Label("Mover entre sobres", systemImage: "arrow.left.arrow.right").font(.ui(.subheadline, .semibold)).lineLimit(2).multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 44) }
                            .glassButton()
                    }
                    Button { showPaycheck = true } label: { Label("Plan de tu pago", systemImage: "banknote").font(.ui(.subheadline, .semibold)).lineLimit(2).multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 44) }
                        .glassButton()
                    if !store.transactions.isEmpty {
                        Button { showBudgetReview = true } label: { Label("Revisión del mes", systemImage: "checklist").font(.ui(.subheadline, .semibold)).lineLimit(2).multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 44) }
                            .glassButton()
                    }
                    if !store.budgets.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Salud del presupuesto", systemImage: attentionCategories.isEmpty ? "checkmark.circle.fill" : "eye.circle.fill")
                                .font(.ui(.subheadline, .semibold))
                                .foregroundStyle(attentionCategories.isEmpty ? theme.incomeText : theme.orange)
                            if attentionCategories.isEmpty {
                                Text("Tu plan está alineado con tus gastos recientes.")
                                    .font(.ui(.caption))
                                    .foregroundStyle(theme.muted)
                            } else {
                                Text(trf("%lld categorías necesitan revisión", attentionCategories.count))
                                    .font(.ui(.caption, .semibold))
                                    .foregroundStyle(theme.ink)
                                Text(attentionCategories.map(tr).joined(separator: " · "))
                                    .font(.ui(.caption))
                                    .foregroundStyle(theme.muted)
                                    .lineLimit(2)
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .noticeCard(14)
                        .accessibilityElement(children: .combine)
                        BudgetComparisonCard(snapshot: BudgetComparisonSnapshot.make(store: store))
                    }
                    if store.budgets.isEmpty {
                        EmptyState(icon: "chart.pie", title: "Define tu presupuesto", message: "Asigna un monto a cada categoría y mira cuánto te queda en el mes.", action: "Definir presupuesto") { showBudgetEdit = true }
                    } else {
                    VStack(spacing: 0) {
                        ForEach(categories, id: \.self) { category in
                            let basePlan = Double(store.budgets.first { $0.category == category }?.plannedCents ?? 0) / 100
                            let carried = carry(category, planned: basePlan)
                            let planned = basePlan + carried
                            let used = spent(category)
                            let recentAverage = historicalAverage(category)
                            VStack(alignment: .leading, spacing: 8) {
                                let name = HStack { CategoryTile(category: category, size: 30); Text(tr(category)).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink) }
                                let left = Text(planned - used < 0 ? moneyText(planned - used) : trf("Quedan %@", moneyText(planned - used))).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(planned - used < 0 ? theme.dangerText : theme.ink).lineLimit(1)
                                ViewThatFits(in: .horizontal) {
                                    HStack { name; Spacer(); left }
                                    VStack(alignment: .leading, spacing: 4) { name; left }
                                }
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(categoryColor(category).opacity(0.16))
                                        Capsule().fill(planned > 0 && used > planned ? Color(hex: 0xD64545) : (planned > 0 && used >= planned * 0.85 ? theme.orange : categoryColor(category))).frame(width: geo.size.width * (planned > 0 ? min(used / planned, 1) : 0))
                                    }
                                }.frame(height: 10)
                                let spentText = Text(trf("Gastado %@", moneyText(used))).font(.ui(.caption)).foregroundStyle(theme.muted)
                                let over = Label("Excedido", systemImage: "exclamationmark.triangle.fill").font(.ui(.caption, .semibold)).foregroundStyle(theme.dangerText)
                                let near = Label("Casi al límite", systemImage: "exclamationmark.circle.fill").font(.ui(.caption, .semibold)).foregroundStyle(theme.warnText)
                                let nearLimit = planned > 0 && used >= planned * 0.85 && used <= planned
                                let planText = Text(carried > 0 ? trf("Plan %@ + %@ del mes pasado", moneyText(basePlan), moneyText(carried)) : trf("Plan %@", moneyText(planned))).font(.ui(.caption)).foregroundStyle(theme.muted)
                                let historyText = recentAverage.map { Text(trf("Promedio reciente %@", moneyText(Double($0) / 100))).font(.ui(.caption)).foregroundStyle(theme.muted) }
                                ViewThatFits(in: .horizontal) {
                                    HStack { spentText; if planned > 0 && used > planned { over } else if nearLimit { near }; Spacer(); planText; if let historyText { historyText } }
                                    VStack(alignment: .leading, spacing: 2) { spentText; if planned > 0 && used > planned { over } else if nearLimit { near }; planText; if let historyText { historyText } }
                                }
                            }.padding(14).accessibilityElement(children: .combine)
                            .overlay(alignment: .bottom) { if category != categories.last { Divider().overlay(theme.line).padding(.horizontal, 14) } }
                        }
                    }.glassCard(16)
                    }
                }.padding(16)
            }
            .bottomFade()
            .background(AuroraBackground())
            .navigationTitle("Presupuesto")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Editar") { showBudgetEdit = true } } }
            .sheet(isPresented: $showBudgetEdit) { BudgetEditSheet() }
            .sheet(isPresented: $showMove) { EnvelopeMoveSheet(rows: moveRows, month: monthKey) }
            .sheet(isPresented: $showPaycheck) { PaycheckPlanView() }
            .sheet(isPresented: $showBudgetReview) { BudgetReviewSheet() }
            .refreshable { await store.load() }
        }
    }
    /// Income minus what the envelopes hold, with a plain-words state so a red number does not read as an error screen.
    private func assignCard(income: Double, planned: Double) -> some View {
        let left = income - planned
        let state = BudgetMath.assignState(income: income, planned: planned)
        let tint = state == .balanced ? theme.incomeText : (state == .over ? theme.dangerText : theme.warnText)
        let icon = state == .balanced ? "checkmark.circle.fill" : (state == .over ? "exclamationmark.triangle.fill" : "circle.dashed")
        let note = state == .balanced ? "Todo el ingreso tiene sobre" : (state == .over ? "Asignaste más de lo que entra" : "Aún sin sobre")
        return VStack(alignment: .leading, spacing: 4) {
            Text("Por asignar").font(.ui(.caption)).foregroundStyle(theme.muted)
            Text((left < -0.005 ? "−" : "") + moneyText(abs(left))).font(.ui(.title3, .bold)).foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.6)
            Label(LocalizedStringKey(note), systemImage: icon).font(.ui(.caption, .semibold)).foregroundStyle(tint)
            Text(trf("Presupuestado %@", moneyText(planned))).font(.ui(.caption)).foregroundStyle(theme.muted).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(14)
        .accessibilityElement(children: .combine)
    }
    private func summaryCard(title: String, value: Double, tint: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) { Text(LocalizedStringKey(title)).font(.ui(.caption)).foregroundStyle(theme.muted); Text((value < -0.005 ? "−" : "") + moneyText(abs(value))).font(.ui(.title3, .bold)).foregroundStyle(tint ?? theme.ink).lineLimit(1).minimumScaleFactor(0.6) }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(14)
    }
}

struct GoalsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) var theme
    @State private var contributing: Goal?
    @State private var scenarioGoal: Goal?
    @State private var showAddGoal = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private func late(_ outlook: GoalPace.Outlook) -> Bool { if case .late = outlook { true } else { false } }
    private func outlookText(_ outlook: GoalPace.Outlook) -> String {
        func month(_ date: Date) -> String { Spanish.monthYear.string(from: date) }
        switch outlook {
        case .onTrack(let finish): return trf("A tu ritmo llegas en %@, a tiempo", month(finish))
        case .noDeadline(let finish): return trf("A tu ritmo llegas en %@", month(finish))
        case .late(let finish, let days): return trf("A tu ritmo llegas en %@, %@ tarde", month(finish), days < 45 ? trf("%lld días", days) : monthsText(days / 30))
        }
    }
    var body: some View {
        Group {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    let totalCurrent = store.goals.reduce(0.0) { $0 + store.converted(Double($1.currentCents) / 100, from: $1.currency) }
                    let totalTarget = store.goals.reduce(0.0) { $0 + store.converted(Double($1.targetCents) / 100, from: $1.currency) }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Metas de ahorro").font(.ui(.subheadline)).foregroundStyle(Color(hex: 0xA9BBD6))
                        Text(moneyText(totalCurrent)).font(.sora(size: 38, .bold)).lineLimit(1).minimumScaleFactor(0.5).foregroundStyle(.white)
                        Text("\(moneyText(totalTarget)) · \(totalTarget > 0 ? Int(totalCurrent / totalTarget * 100) : 0)%").font(.ui(.subheadline)).foregroundStyle(Color(hex: 0xA9BBD6))
                    }.padding(22).frame(maxWidth: .infinity, alignment: .leading).heroSurface()
                    ForEach(store.goals) { goal in
                        VStack(alignment: .leading, spacing: 10) {
                            if let photoUrl = goal.photoUrl, let photoData = Data(base64Encoded: photoUrl.components(separatedBy: ",").last ?? ""), let uiImage = UIImage(data: photoData) { Image(uiImage: uiImage).resizable().scaledToFill().frame(height: 120).clipped().clipShape(RoundedRectangle(cornerRadius: 12)) }
                            (dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 16))) {
                                ProgressRing(progress: goal.progress, color: theme.accent, size: 58, lineWidth: 7)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(goal.name).font(.ui(.headline)).foregroundStyle(theme.ink)
                                    Text("\(moneyText(Double(goal.currentCents) / 100, currency: goal.currency)) / \(moneyText(Double(goal.targetCents) / 100, currency: goal.currency))").font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(theme.ink).lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1).minimumScaleFactor(0.7)
                                    if let deadline = goal.deadline, !deadline.isEmpty { Text("Fecha límite: \(deadline)").font(.ui(.caption)).foregroundStyle(theme.muted) }
                                    if let outlook = GoalPace.outlook(for: goal, entries: GoalPaceLog.entries(goalId: goal.id ?? ""), now: Date()) { Text(outlookText(outlook)).font(.ui(.caption, .semibold)).foregroundStyle(late(outlook) ? theme.warnText : theme.accent) }
                                    if let need = goal.monthlyNeeded() { Text(trf("Necesitas %@ al mes", moneyText(need, currency: goal.currency))).font(.ui(.caption, .semibold)).foregroundStyle(theme.accent) }
                                }
                                Spacer(minLength: 0)
                            }
                            // Tonal pill: a solid full-width button on every card made the list a stack of blue slabs.
                            HStack {
                                if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
                                Button { contributing = goal } label: {
                                    Text("Aportar").font(.ui(.subheadline, .semibold)).foregroundStyle(theme.accent).padding(.horizontal, 20).frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil, minHeight: 44)
                                        .background(theme.accent.opacity(theme.isDark ? 0.20 : 0.12), in: Capsule())
                                }.buttonStyle(Pressable())
                                Button { scenarioGoal = goal } label: {
                                    Image(systemName: "slider.horizontal.3").font(.ui(.subheadline, .semibold)).foregroundStyle(theme.muted).frame(width: 44, height: 44)
                                }.buttonStyle(.plain).accessibilityLabel("Escenarios de meta")
                            }
                        }.padding(18).glassCard(16).contextMenu { Button("Eliminar meta", role: .destructive) { Task { await store.deleteGoal(goal) } } }
                    }
                    if store.goals.isEmpty { EmptyState(icon: "target", title: "Sin metas todavía", message: "Crea una meta de ahorro con monto y fecha, y sigue tu avance.", action: "Crear meta") { showAddGoal = true } }
                }.padding(16)
            }
            .bottomFade()
            .background(AuroraBackground())
            .navigationTitle("Plan y metas")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { showAddGoal = true } label: { Image(systemName: "plus") }.accessibilityLabel("Nueva meta") } }
            .refreshable { await store.load() }
            .sheet(isPresented: $showAddGoal) { AddGoalSheet() }
            .sheet(item: $contributing) { goal in GoalContributeSheet(goal: goal) }
            .sheet(item: $scenarioGoal) { goal in GoalScenarioSheet(goal: goal) }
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
    @State private var scrollID: String?
    var body: some View {
        Group {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Saldo pendiente").font(.ui(.caption)).foregroundStyle(Color(hex: 0xAABBD2))
                        Text(moneyText(store.debtsTotalBase)).font(.sora(size: 36, .bold)).lineLimit(1).minimumScaleFactor(0.5).foregroundStyle(.white)
                        Text("\(store.debts.count) deudas · \(moneyText(store.debts.reduce(0) { $0 + store.converted($1.minimum, from: $1.currency) })) / mes").font(.ui(.subheadline)).foregroundStyle(Color(hex: 0xAABBD2))
                    }.padding(22).frame(maxWidth: .infinity, alignment: .leading).heroSurface()
                    if !store.debts.isEmpty {
                        DebtCenterCard()
                        DebtPlanCard()
                    }
                    ForEach(store.debts) { debt in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack { Text(LocalizedStringKey(debt.debtType == "credit_card" ? "Tarjeta de crédito" : "Préstamo")).font(.ui(.caption)).foregroundStyle(theme.muted); Spacer(); Text(debt.name).font(.ui(.caption, .semibold)).foregroundStyle(theme.accent) }
                            if let due = debt.dueDay, let chip = dueChip(due) { chip }
                            Text(moneyText(debt.balance, currency: debt.currency)).font(.sora(size: 28, .bold)).lineLimit(1).minimumScaleFactor(0.5).foregroundStyle(theme.ink)
                            paidBar(debt.paidRatio)
                            HStack { Text("\(Int(debt.paidRatio * 100))% pagado").font(.ui(.caption)).foregroundStyle(theme.muted); Spacer(); Text("APR \(String(format: "%.2f", debt.apr))%").font(.ui(.caption)).foregroundStyle(theme.muted) }
                            HStack(spacing: 16) {
                                detail(label: "Pago mínimo", value: moneyText(debt.minimum, currency: debt.currency))
                                if let due = debt.dueDay { detail(label: "Vence el día", value: "\(due)") }
                                if let closing = debt.closingDay { detail(label: "Corte", value: "\(closing)") }
                            }
                            if let info = closingInfo(debt) { Text(info).font(.ui(.caption)).foregroundStyle(theme.muted) }
                            CardCycleCard(debt: debt)
                            GlassGroup(spacing: 10) {
                                VStack(spacing: 6) {
                                    Button("Registrar pago") { paying = debt }.glassButton(prominent: true).tint(theme.accent).frame(maxWidth: .infinity)
                                    HStack(spacing: 24) {
                                        Button("Simular") { simulating = debt }
                                        Button("Editar") { editingDebt = debt }
                                    }.font(.ui(.subheadline, .semibold)).foregroundStyle(theme.accent).buttonStyle(.plain).frame(minHeight: 44)
                                }
                            }
                        }.padding(18).glassCard(16).contextMenu { Button("Eliminar deuda", role: .destructive) { Task { await store.deleteDebt(debt) } } }
                    }
                    if !store.debtPayments.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Pagos recientes").font(.ui(.headline)).foregroundStyle(theme.ink)
                            ForEach(store.debtPayments.prefix(8)) { payment in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(store.debts.first { $0.id == payment.debtId }?.name ?? tr("Deuda")).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                                        Text(payment.paidOn).font(.ui(.caption)).foregroundStyle(theme.muted)
                                    }
                                    Spacer()
                                    Text(moneyText(Double(payment.amountCents) / 100, currency: store.debts.first { $0.id == payment.debtId }?.currency ?? Money.base)).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(theme.ink)
                                }
                            }
                        }.padding(18).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
                    }
                    if store.debts.isEmpty { EmptyState(icon: "creditcard", title: "Sin deudas", message: "Registra una deuda para ver su plan de pago y cuánto te falta.", action: "Agregar deuda") { showAddDebt = true } }
                    Color.clear.frame(height: 1).id("end")
                }.scrollTargetLayout().padding(16)
            }
            .scrollPosition(id: $scrollID, anchor: .bottom)
            // Screenshot workflow: -cuadra.scroll end brings the last card, with its buttons, into view.
            .onAppear { if UserDefaults.standard.string(forKey: "cuadra.scroll") == "end" { scrollID = "end" } }
            .bottomFade()
            .background(AuroraBackground())
            .navigationTitle("Deudas")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { showAddDebt = true } label: { Image(systemName: "plus") }.accessibilityLabel("Nueva deuda") } }
            .sheet(item: $paying) { debt in PayDebtSheet(debt: debt) }
            .sheet(isPresented: $showAddDebt) { DebtSheet(item: nil) }
            .sheet(item: $editingDebt) { debt in DebtSheet(item: debt) }
            .sheet(item: $simulating) { debt in PayoffSheet(debt: debt) }
            .refreshable { await store.load() }
        }
    }
    private func daysUntil(day: Int) -> Int {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        var comps = cal.dateComponents([.year, .month], from: today)
        let range = cal.range(of: .day, in: .month, for: today) ?? 1..<29
        comps.day = min(day, range.upperBound - 1)
        var target = cal.date(from: comps) ?? today
        if target < today {
            let next = cal.date(byAdding: .month, value: 1, to: cal.date(from: cal.dateComponents([.year, .month], from: today)) ?? today) ?? today
            let nr = cal.range(of: .day, in: .month, for: next) ?? 1..<29
            var nc = cal.dateComponents([.year, .month], from: next); nc.day = min(day, nr.upperBound - 1)
            target = cal.date(from: nc) ?? today
        }
        return cal.dateComponents([.day], from: today, to: target).day ?? 0
    }
    private func dueChip(_ day: Int) -> AnyView? {
        let n = daysUntil(day: day)
        let text = n == 0 ? tr("Vence hoy") : (n == 1 ? tr("Vence mañana") : trf("Vence en %lld días", n))
        let urgent = n <= 3
        let tone = urgent ? theme.warnText : theme.muted
        return AnyView(Text(text).font(.ui(.caption, .semibold)).foregroundStyle(tone)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Capsule().fill(urgent ? theme.orange.opacity(theme.isDark ? 0.2 : 0.14) : theme.muted.opacity(0.12))))
    }
    private func paidBar(_ ratio: Double) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(theme.muted.opacity(0.18))
                Capsule().fill(theme.accent).frame(width: max(0, min(1, ratio)) * geo.size.width)
            }
        }.frame(height: 10)
        .accessibilityElement().accessibilityLabel("\(Int(ratio * 100))% pagado")
    }
    private func detail(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) { Text(LocalizedStringKey(label)).font(.ui(.caption2)).foregroundStyle(theme.muted); Text(value).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink) }
    }
}

struct PayDebtSheet: View {
    let debt: Debt
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var amountText = ""
    private var quickOptions: [QuickAmount] {
        let floor = min(debt.minimum, debt.balance)
        return QuickAmounts.debt(minimum: debt.minimum, balance: debt.balance).map { value in
            QuickAmount(label: tr(value == debt.balance ? "Total" : (value == floor ? "Mínimo" : "Mitad")), value: value)
        }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section { AmountHero(title: "Monto del pago", text: $amountText, currency: debt.currency, note: debt.name) }
                Section {
                    LabeledContent("Saldo pendiente", value: moneyText(debt.balance, currency: debt.currency))
                    LabeledContent("Saldo después del pago", value: moneyText(max(debt.balance - amountValue(amountText), 0), currency: debt.currency))
                }.listRowBackground(RowGlass())
            }
            .quickAmounts(quickOptions, text: $amountText)
            .sheetBackdrop().dismissKeyboardOnScroll()
            .pinnedAction("Confirmar pago", enabled: amountValue(amountText) > 0) {
                let amount = amountValue(amountText)
                guard amount > 0 else { return }
                Task { await store.payDebt(debt, amount: amount); Haptics.success(); dismiss() }
            }
            .navigationTitle("Registrar pago")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
            }
            .onAppear { amountText = "\(Int(debt.minimum))" }
        }
    }
}

enum ReportPeriod: String, CaseIterable, Identifiable {
    case month, quarter, year, all
    var id: String { rawValue }
    var label: String {
        switch self { case .month: return "Este mes"; case .quarter: return "3 meses"; case .year: return "Año"; case .all: return "Todo" }
    }
    /// Earliest yyyy-MM-dd day included. ISO dates compare correctly as strings.
    var cutoff: String {
        let calendar = Calendar.current
        let now = Date()
        let start: Date
        switch self {
        case .month: start = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? now
        case .quarter: start = calendar.date(byAdding: .month, value: -2, to: calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? now) ?? now
        case .year: start = calendar.date(from: calendar.dateComponents([.year], from: now)) ?? now
        case .all: return "0000-00-00"
        }
        return Fmt.day.string(from: start)
    }
}

struct ReportsView: View {
    @EnvironmentObject var store: Store
    @State private var showAdd = false
    @State private var showBuilder = false
    @State private var period = ReportPeriod.month
    @State private var scopeFilter: Scope? = Scope(rawValue: ShotArgs.string("cuadra.scope") ?? "")
    @State private var mine = ShotArgs.flag("cuadra.mine")
    @State private var donutAngle: Double?
    @State private var scrollID: String?
    /// The movements the report sees: Todo (same array as before), a label, and optionally only the user's share of shared spending.
    private var scopedTx: [Tx] { let base = store.scoped(store.transactions, scopeFilter); return mine ? store.myShareView(base) : base }
    private var unfiltered: Bool { scopeFilter == nil && !mine }
    private var periodTx: [Tx] { let cutoff = period.cutoff; return scopedTx.filter { $0.occurredOn >= cutoff } }
    @Environment(\.cuadraTheme) var theme
    private var categoryTotals: [(name: String, value: Double)] {
        Aggregates.spentByCategory(periodTx) { store.converted($0, from: $1) }
    }
    var body: some View {
        Group {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if store.transactions.isEmpty {
                        EmptyState(icon: "chart.bar.xaxis", title: "Aún no hay reportes", message: "Registra tus gastos e ingresos y aquí verás en qué se va tu dinero.", action: "Agregar movimiento") { showAdd = true }
                    } else {
                        let chips = GlassGroup(spacing: 8) {
                            HStack(spacing: 8) {
                                ForEach(ReportPeriod.allCases) { p in
                                    Button { period = p } label: {
                                        Text(LocalizedStringKey(p.label)).font(.ui(.subheadline, .semibold)).foregroundStyle(.primary).padding(.horizontal, 16).frame(minHeight: 44)
                                            .glass(Capsule(), tint: period == p ? theme.accent.opacity(0.35) : nil, interactive: true)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(period == p ? .isSelected : [])
                                }
                            }
                        }
                        ViewThatFits(in: .horizontal) {
                            chips
                            ScrollView(.horizontal, showsIndicators: false) { chips }.scrollClipDisabled()
                        }.sensoryFeedback(.selection, trigger: period)
                        scopeSection
                        heroCard
                        if period == .month { if unfiltered { SpendingMixSection(monthDate: Date()).id("mix") }; paceSection }
                        donutSection.id("donut")
                        if unfiltered { CashFlowCard() }
                        heatmapSection
                        merchantsSection
                    }
                }.scrollTargetLayout().padding(16)
            }
            .scrollPosition(id: $scrollID, anchor: .top)
            .onAppear {
                // Screenshot workflow: -cuadra.scroll donut and -cuadra.selectSlice N. Same state a tap on the ring sets.
                let defaults = UserDefaults.standard
                if let target = defaults.string(forKey: "cuadra.scroll"), target == "donut" || target == "mix" { scrollID = target }
                if defaults.object(forKey: "cuadra.selectSlice") != nil {
                    let index = defaults.integer(forKey: "cuadra.selectSlice")
                    let slices = categoryTotals
                    if index >= 0, index < slices.count {
                        let before: Double = slices.prefix(index).reduce(0.0) { $0 + $1.value }
                        donutAngle = before + slices[index].value / 2
                    }
                }
            }
            .bottomFade()
            .background(AuroraBackground())
            .navigationTitle("Reportes")
            .refreshable { await store.load() }
            .sheet(isPresented: $showAdd) { AddTransactionSheet(isIncome: false) }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { showBuilder = true } label: { Image(systemName: "slider.horizontal.3") }.accessibilityLabel("Constructor de informes") } }
            .sheet(isPresented: $showBuilder) { ReportBuilderView() }
        }
    }
    private var scopeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScopeFilterBar(selection: $scopeFilter)
            if !store.scopes.isEmpty {
                Toggle("Mi parte", isOn: $mine).font(.ui(.subheadline, .semibold)).frame(minHeight: 44)
                Text("Solo tu parte de los gastos compartidos, en partes iguales entre los miembros del hogar.").font(.ui(.caption)).foregroundStyle(theme.muted)
            }
        }
    }
    private var heroCard: some View {
        let current = Aggregates.totals(periodTx) { store.converted($0, from: $1) }
        let spent = current.spent, income = current.income
        let rate = Aggregates.savingsRate(current)
        var delta: (text: String, good: Bool)?
        if period == .month, let previous = Calendar.current.date(byAdding: .month, value: -1, to: Date()) {
            let key = Fmt.month.string(from: previous)
            let before = Aggregates.totals(scopedTx, monthPrefix: key) { store.converted($0, from: $1) }.spent
            if let change = Aggregates.spendingChange(spent: spent, previous: before) {
                delta = (trf("%@%lld%% frente al mes anterior", change > 0 ? "↑ " : "↓ ", abs(change)), change <= 0)
            }
        }
        return VStack(alignment: .leading, spacing: 14) {
            Text("Gastaste").font(.ui(.subheadline)).foregroundStyle(Color(hex: 0xA9BBD6))
            Text(moneyText(spent)).font(.sora(size: 40, .bold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
            if let delta { Text(delta.text).font(.ui(.footnote, .semibold)).foregroundStyle(delta.good ? Color(hex: 0x5FD3A0) : Color(hex: 0xF5A266)) }
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 3) { Text("Ingresos").font(.ui(.caption)).foregroundStyle(Color(hex: 0xA9BBD6)); Text("+" + moneyText(income)).font(.ui(.subheadline, .semibold)).foregroundStyle(.white) }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) { Text("Tasa de ahorro").font(.ui(.caption)).foregroundStyle(Color(hex: 0xA9BBD6)); Text(rate.map { "\($0)%" } ?? "-").font(.ui(.subheadline, .semibold)).foregroundStyle(.white) }
            }
        }.padding(22).frame(maxWidth: .infinity, alignment: .leading).heroSurface()
    }
    /// This month's running spending against last month's, day by day.
    private var paceSection: some View {
        let calendar = Calendar.current
        let today = calendar.component(.day, from: Date())
        let previousDate = calendar.date(byAdding: .month, value: -1, to: Date()) ?? Date()
        let convert: Aggregates.Convert = { store.converted($0, from: $1) }
        let thisMonth = Aggregates.cumulativeSpending(monthPrefix: Fmt.month.string(from: Date()), days: calendar.range(of: .day, in: .month, for: Date())?.count ?? 30, scopedTx, convert: convert)
        let lastMonth = Aggregates.cumulativeSpending(monthPrefix: Fmt.month.string(from: previousDate), days: calendar.range(of: .day, in: .month, for: previousDate)?.count ?? 30, scopedTx, convert: convert)
        let now = thisMonth.isEmpty ? 0 : thisMonth[min(today, thisMonth.count) - 1]
        let before = lastMonth.isEmpty ? 0 : lastMonth[min(today, lastMonth.count) - 1]
        let hasData = (thisMonth.last ?? 0) > 0 || (lastMonth.last ?? 0) > 0
        return Group {
            if hasData {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Ritmo del mes").font(.ui(.headline)).foregroundStyle(theme.ink)
                    Text(trf("Llevas %@ y a esta fecha el mes pasado llevabas %@.", moneyText(now), moneyText(before))).font(.ui(.footnote)).foregroundStyle(theme.muted)
                    Chart {
                        ForEach(Array(lastMonth.enumerated()), id: \.offset) { index, value in
                            LineMark(x: .value("Día", index + 1), y: .value("Gasto", value), series: .value("Mes", "prev"))
                                .foregroundStyle(theme.muted.opacity(0.8)).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                        }
                        ForEach(Array(thisMonth.prefix(today).enumerated()), id: \.offset) { index, value in
                            LineMark(x: .value("Día", index + 1), y: .value("Gasto", value), series: .value("Mes", "now"))
                                .foregroundStyle(theme.orange).lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                        }
                        // Direct label on the last point so the number is read off the line, not the axis.
                        PointMark(x: .value("Día", today), y: .value("Gasto", now)).foregroundStyle(theme.orange).symbolSize(70)
                            .annotation(position: .topLeading, spacing: 4) { Text(moneyText(now)).font(.ui(.caption2, .semibold)).foregroundStyle(theme.warnText) }
                    }
                    .chartXAxis { AxisMarks(values: [1, 8, 15, 22]) { _ in AxisValueLabel() } }
                    .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                        AxisGridLine().foregroundStyle(theme.line)
                        AxisValueLabel { if let amount = value.as(Double.self) { Text(amount.formatted(.number.notation(.compactName))) } }
                    } }
                    .chartLegend(.hidden).frame(height: 160)
                    .accessibilityLabel(trf("Gasto acumulado del mes. Llevas %@ y el mes pasado a esta fecha %@.", moneyText(now), moneyText(before)))
                    HStack(spacing: 16) {
                        Label { Text("Este mes") } icon: { Image(systemName: "circle.fill").foregroundStyle(theme.orange) }
                        Label { Text("Mes pasado") } icon: { Image(systemName: "minus").foregroundStyle(theme.muted) }
                    }.font(.ui(.caption)).foregroundStyle(theme.muted).labelStyle(.titleAndIcon)
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
            }
        }
    }
    private var donutSection: some View {
        let slices = categoryTotals
        let total = slices.reduce(0) { $0 + $1.value }
        var picked: (name: String, value: Double)?
        if let angle = donutAngle {
            var running = 0.0
            for slice in slices { running += slice.value; if angle <= running { picked = slice; break } }
        }
        return VStack(alignment: .leading, spacing: 14) {
            Text("Gasto por categoría").font(.ui(.headline)).foregroundStyle(theme.ink)
            if slices.isEmpty {
                Text("Agrega un gasto para ver su distribución.").foregroundStyle(theme.muted)
            } else {
                Chart(slices, id: \.name) { slice in
                    SectorMark(angle: .value("Gasto", slice.value), innerRadius: .ratio(0.62), angularInset: 1.5)
                        .foregroundStyle(by: .value("Categoría", slice.name))
                        .opacity(picked == nil || picked?.name == slice.name ? 1 : 0.35)
                }
                .chartAngleSelection(value: $donutAngle)
                .frame(height: 210)
                .accessibilityLabel(trf("Gasto por categoría. Total %@. La mayor es %@.", moneyText(total), tr(slices.max(by: { $0.value < $1.value })?.name ?? "")))
                .chartForegroundStyleScale(domain: slices.map(\.name), range: slices.map { categoryColor($0.name) })
                .overlay {
                    VStack {
                        Text(moneyText(picked?.value ?? total)).font(.ui(.headline)).foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.6)
                        Text(picked.map { tr($0.name) } ?? tr("este período")).font(.ui(.caption)).foregroundStyle(theme.muted).lineLimit(1).minimumScaleFactor(0.7)
                    }.frame(maxWidth: 120).allowsHitTesting(false)
                }
                if let top = slices.max(by: { $0.value < $1.value }), total > 0 {
                    Text(trf("%@ es el %lld%% de tus gastos del período.", tr(top.name), Int(top.value / total * 100))).font(.ui(.footnote)).foregroundStyle(theme.muted)
                }
                VStack(spacing: 0) {
                    ForEach(slices, id: \.name) { slice in
                        HStack(spacing: 10) {
                            CategoryTile(category: slice.name, size: 30)
                            Text(tr(slice.name)).font(.ui(.subheadline)).foregroundStyle(theme.ink)
                            Spacer()
                            Text("\(total > 0 ? Int(slice.value / total * 100) : 0)%").font(.ui(.caption)).foregroundStyle(theme.muted)
                            Text(moneyText(slice.value)).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                        }.padding(.vertical, 8).accessibilityElement(children: .combine)
                    }
                }
            }
        }.padding(18).glassCard(16)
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
        for tx in scopedTx where tx.amount < 0 && tx.occurredOn.hasPrefix(monthPrefix) {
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
                        .accessibilityElement().accessibilityLabel(value > 0 ? trf("Día %lld: %@", day, moneyText(value)) : trf("Día %lld: sin gasto", day))
                }
            }
            HStack(spacing: 6) {
                Text("Menos").font(.ui(.caption2)).foregroundStyle(theme.muted)
                ForEach([0.12, 0.35, 0.6, 0.9], id: \.self) { level in
                    RoundedRectangle(cornerRadius: 4).fill(theme.accent.opacity(level)).frame(width: 16, height: 16)
                }
                Text("Más").font(.ui(.caption2)).foregroundStyle(theme.muted)
                Spacer()
                if let peak = daily.max(by: { $0.value < $1.value }), peak.value > 0 {
                    Text(trf("Día más alto: %lld · %@", peak.key, moneyText(peak.value))).font(.ui(.caption2)).foregroundStyle(theme.muted)
                }
            }.accessibilityElement(children: .combine)
        }.padding(18).glassCard(16)
    }
    private var merchantsSection: some View {
        let top = Aggregates.spentByMerchant(periodTx) { store.converted($0, from: $1) }.prefix(5)
        let biggest = max(top.map(\.value).max() ?? 1, 1)
        return VStack(alignment: .leading, spacing: 12) {
            Text("Top comercios").font(.ui(.headline)).foregroundStyle(theme.ink)
            ForEach(Array(top.enumerated()), id: \.offset) { _, entry in
                VStack(spacing: 6) {
                    HStack(spacing: 12) {
                        Text(monogram(entry.name)).font(.ui(.caption, .bold)).foregroundStyle(theme.accent).frame(width: 34, height: 34).background(theme.accent.opacity(0.12)).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        Text(entry.name).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink).lineLimit(1)
                        Spacer()
                        Text(moneyText(entry.value)).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(theme.ink)
                    }
                    ProgressView(value: entry.value, total: biggest).tint(theme.accent).accessibilityHidden(true)
                }.accessibilityElement(children: .combine)
            }
            if top.isEmpty { Text("Sin gastos registrados.").foregroundStyle(theme.muted) }
        }.padding(18).glassCard(16)
    }
}

struct GoalContributeSheet: View {
    let goal: Goal
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var amountText = ""
    @State private var gate = SaveGate()
    private var remaining: Double { Double(goal.targetCents - goal.currentCents) / 100 }
    private var afterPercent: Int {
        guard goal.targetCents > 0 else { return 0 }
        return min(100, Cents.clamped((Double(goal.currentCents) / 100 + amountValue(amountText)) / (Double(goal.targetCents) / 100) * 100))
    }
    private func saveTapped() {
        let amount = typedAmount(amountText) ?? 0
        guard amount > 0 else { return }
        gate.run { await store.addToGoal(goal, amount: amount); Haptics.success(); dismiss() }
    }
    private var quickOptions: [QuickAmount] {
        QuickAmounts.goal(remaining: remaining).map { value in
            QuickAmount(label: remaining > 0 && value == remaining ? tr("Lo que falta") : "+" + Int(value).formatted(), value: value)
        }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section { AmountHero(title: "Monto del aporte", text: $amountText, currency: goal.currency, note: goal.name) }
                Section {
                    LabeledContent("Ahorrado", value: moneyText(Double(goal.currentCents) / 100, currency: goal.currency))
                    LabeledContent("Meta", value: moneyText(Double(goal.targetCents) / 100, currency: goal.currency))
                    LabeledContent("Después del aporte", value: "\(afterPercent)%")
                }.listRowBackground(RowGlass())
            }
            .quickAmounts(quickOptions, text: $amountText)
            .sheetBackdrop().dismissKeyboardOnScroll()
            .pinnedAction("Guardar", enabled: (typedAmount(amountText) ?? 0) > 0) { saveTapped() }
            .navigationTitle("Aportar")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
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
    @State private var gate = SaveGate()
    private func saveTapped() {
        gate.run {
                                let target = Double(targetText.replacingOccurrences(of: ",", with: ".")) ?? 0
                                let current = Double(currentText.replacingOccurrences(of: ",", with: ".")) ?? 0
                                guard !name.trimmingCharacters(in: .whitespaces).isEmpty, target > 0 else { errorText = "Completa nombre y meta."; return }
                                if await store.addGoal(name: name.trimmingCharacters(in: .whitespaces), target: target, current: current, photo: photoDataUrl) { dismiss() } else { errorText = "No pudimos guardar la meta." }
                            }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section { AmountHero(title: "Meta de ahorro", text: $targetText) }
                Section("Nueva meta") {
                    TextField("Nombre", text: $name)
                    TextField(trf("Ahorrado (%@)", Money.symbol), text: $currentText).keyboardType(.decimalPad)
                }.listRowBackground(RowGlass())
                Section("Foto (opcional)") {
                    PhotosPicker(selection: $photoItem, matching: .images) { Label("Elegir foto", systemImage: "photo") }
                        .onChange(of: photoItem) { _, newItem in Task { photoDataUrl = await Self.loadPhoto(newItem) } }
                    if let photoDataUrl, let data = Data(base64Encoded: photoDataUrl.components(separatedBy: ",").last ?? ""), let uiImage = UIImage(data: data) { Image(uiImage: uiImage).resizable().scaledToFill().frame(height: 130).clipped().clipShape(RoundedRectangle(cornerRadius: 12)) }
                }.listRowBackground(RowGlass())
                if let errorText { Text(tr(errorText)).foregroundStyle(.red).listRowBackground(RowGlass()) }
            }
            .sheetBackdrop().dismissKeyboardOnScroll()
            .navigationTitle("Nueva meta")
            .pinnedAction("Guardar", enabled: !(name.trimmingCharacters(in: .whitespaces).isEmpty)) { saveTapped() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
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
    @State private var currency = Money.base
    @State private var balanceText = ""
    @State private var last4 = ""
    @State private var origin = "manual"
    @State private var scope: Scope? = .personal
    @State private var errorText: String?
    @State private var gate = SaveGate()
    private func saveTapped() {
        gate.run {
                                let balance = Double(balanceText.replacingOccurrences(of: ",", with: ".")) ?? 0
                                let trimmedName = name.trimmingCharacters(in: .whitespaces); let trimmedInstitution = institution.trimmingCharacters(in: .whitespaces); let trimmedLast4 = last4.trimmingCharacters(in: .whitespaces)
                                let savedOk: Bool
                                if let existing { savedOk = await store.updateAccount(Account(id: existing.id, name: trimmedName, institution: trimmedInstitution, accountType: type, currency: currency, balanceCents: Cents.from(balance), lastFour: trimmedLast4.isEmpty ? nil : trimmedLast4, origin: origin)) }
                                else { savedOk = await store.addAccount(name: trimmedName, institution: trimmedInstitution, type: type, currency: currency, balance: balance, last4: trimmedLast4, origin: origin) }
                                if savedOk, let existing { store.setScope(account: existing, scope ?? .personal) }
                                if savedOk { dismiss() } else { errorText = "No pudimos guardar la cuenta." }
                            }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section { AmountHero(title: "Saldo actual", text: $balanceText, currency: currency) }
                Section("Cuenta nueva") {
                    TextField("Nombre de la cuenta", text: $name)
                    TextField("Institución u origen", text: $institution)
                    Picker("Tipo", selection: $type) { Text("Corriente").tag("checking"); Text("Ahorros").tag("savings"); Text("Efectivo").tag("cash"); Text("Tarjeta de crédito").tag("credit"); Text("Billetera digital").tag("wallet"); Text("Inversión").tag("investment") }
                    Picker("Moneda", selection: $currency) { ForEach(Store.currencyCodes, id: \.self) { Text("\($0) · \(CurrencyInfo.name($0))").tag($0) } }
                    TextField("Últimos 4 dígitos (opcional)", text: $last4).keyboardType(.numberPad)
                    Picker("Origen", selection: $origin) { Text("Manual").tag("manual"); Text("Banco RD").tag("local_bank"); Text("Banco internacional").tag("international_bank"); Text("PayPal").tag("paypal"); Text("Wise").tag("wise"); Text("Revolut").tag("revolut") }
                }.listRowBackground(RowGlass())
                if existing != nil { ScopePickerSection(selection: $scope) }
                if let errorText { Text(tr(errorText)).foregroundStyle(.red).listRowBackground(RowGlass()) }
            }
            .sheetBackdrop().dismissKeyboardOnScroll()
            .navigationTitle(existing == nil ? "Nueva cuenta" : "Editar cuenta")
            .onAppear { if let existing { name = existing.name; institution = existing.institution; type = existing.accountType; currency = existing.currency; balanceText = "\(existing.balance)"; last4 = existing.lastFour ?? ""; origin = existing.origin; scope = store.accountScope(existing) } }
            .pinnedAction("Guardar cuenta", enabled: !(name.trimmingCharacters(in: .whitespaces).isEmpty || institution.trimmingCharacters(in: .whitespaces).isEmpty)) { saveTapped() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
            }
        }
    }
}
