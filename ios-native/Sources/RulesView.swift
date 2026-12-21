import SwiftUI

/// Rules in the order they are tried, with conflicts and a way to apply them to what is already recorded.
struct RulesView: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @State private var showNew = false
    @State private var showApply = false
    @State private var undo: UndoState?

    private var ordered: [TxRule] { RuleEngine.compile(store.rules).map(\.rule) }
    private var conflicts: [(TxRule, TxRule)] { RuleEngine.conflicts(store.rules) }

    static func summary(_ rule: TxRule) -> String {
        var parts: [String] = []
        switch rule.matchKind {
        case "startsWith": parts.append(tr("Empieza con"))
        case "containsAny": parts.append(tr("Contiene alguna palabra"))
        default: break
        }
        switch rule.appliesTo {
        case "expense": parts.append(tr("Solo gastos"))
        case "income": parts.append(tr("Solo ingresos"))
        default: break
        }
        if let low = rule.minCents, let high = rule.maxCents { parts.append(moneyText(Double(low) / 100) + " " + tr("a") + " " + moneyText(Double(high) / 100)) }
        else if let low = rule.minCents { parts.append(tr("Desde") + " " + moneyText(Double(low) / 100)) }
        else if let high = rule.maxCents { parts.append(tr("Hasta") + " " + moneyText(Double(high) / 100)) }
        return parts.joined(separator: " · ")
    }

    private func row(_ rule: TxRule) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(rule.merchantContains).fontWeight(.semibold)
            Text(tr(rule.category)).font(.ui(.caption)).foregroundStyle(.secondary)
            let extra = Self.summary(rule)
            if !extra.isEmpty { Text(extra).font(.ui(.caption)).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .accessibilityElement(children: .combine)
        .swipeActions(edge: .trailing) { Button(role: .destructive) { Task { await store.deleteRule(rule) } } label: { Label("Borrar regla", systemImage: "trash") } }
        .contextMenu {
            Button { Task { await store.moveRule(rule, by: -1) } } label: { Label("Subir prioridad", systemImage: "arrow.up") }
            Button { Task { await store.moveRule(rule, by: 1) } } label: { Label("Bajar prioridad", systemImage: "arrow.down") }
            Button(role: .destructive) { Task { await store.deleteRule(rule) } } label: { Label("Borrar regla", systemImage: "trash") }
        }
    }

    var body: some View {
        List {
            if store.rules.isEmpty {
                Section { Text("Sin reglas todavía").foregroundStyle(theme.muted) }.listRowBackground(RowGlass())
            } else {
                Section {
                    ForEach(ordered, id: \.id) { rule in row(rule) }
                        .onMove { from, to in
                            var ids = ordered.compactMap(\.id)
                            ids.move(fromOffsets: from, toOffset: to)
                            Task { await store.setRuleOrder(ids) }
                        }
                } header: { Text("Orden de prioridad") } footer: { Text("Se aplica la primera regla que coincide. Toca Editar para cambiar el orden.") }.listRowBackground(RowGlass())
            }
            if !conflicts.isEmpty {
                Section {
                    ForEach(Array(conflicts.enumerated()), id: \.offset) { _, pair in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(pair.0.merchantContains).fontWeight(.semibold)
                            Text(trf("Gana %@. La categoría %@ no se usa en esos movimientos.", tr(pair.0.category), tr(pair.1.category))).font(.ui(.caption)).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .accessibilityElement(children: .combine)
                    }
                } header: { Text("Conflictos") } footer: { Text("Estas reglas coinciden con los mismos movimientos y dan categorías distintas.") }.listRowBackground(RowGlass())
            }
            Section {
                Button { showApply = true } label: { Label("Aplicar a existentes", systemImage: "wand.and.stars").frame(minHeight: 44) }.disabled(store.rules.isEmpty)
                Button { showNew = true } label: { Label("Nueva regla", systemImage: "plus.circle").frame(minHeight: 44) }
            }.listRowBackground(RowGlass())
        }
        .scrollContentBackground(.hidden)
        .background(AuroraBackground())
        .navigationTitle("Reglas de movimientos")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if store.rules.count > 1 { ToolbarItem(placement: .topBarTrailing) { EditButton() } } }
        .sheet(isPresented: $showNew) { RuleSheet() }
        .sheet(isPresented: $showApply) {
            RetroApplySheet { before in
                undo = UndoState(message: trf("Se actualizaron %lld movimientos", before.count)) { await store.restoreRows(before) }
            }
        }
        .overlay(alignment: .bottom) { if let undo { UndoBar(state: undo) { withAnimation { self.undo = nil } } } }
        .animation(.default, value: undo?.id)
    }
}

/// What applying the rules to existing movements would change, before anything changes.
struct RetroApplySheet: View {
    let onApplied: ([Tx]) -> Void
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.cuadraTheme) private var theme
    @State private var changes: [RuleEngine.Change]?
    @State private var respected = 0
    @State private var confirming = false
    @State private var showAll = false
    @State private var gate = SaveGate()
    private let previewCap = 100

    private func apply() {
        guard let changes, !changes.isEmpty else { return }
        gate.run {
            let before = await store.applyRuleChanges(changes)
            onApplied(before)
            dismiss()
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if let changes {
                    Section {
                        Text(changes.isEmpty ? tr("Ningún movimiento cambiaría.") : trf("%lld movimientos cambiarían de categoría.", changes.count)).font(.ui(.headline))
                        if respected > 0 { Text(trf("%lld editados por ti se respetan.", respected)).font(.ui(.footnote)).foregroundStyle(theme.muted) }
                    } footer: { if !changes.isEmpty { Text("Esto puede cambiar tus reportes y presupuestos de meses pasados. Podrás deshacerlo.") } }.listRowBackground(RowGlass())
                    if !changes.isEmpty {
                        Section("Ejemplos") {
                            ForEach(Array(changes.prefix(showAll ? previewCap : 5).enumerated()), id: \.offset) { _, change in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(change.tx.merchant).fontWeight(.semibold)
                                    Text(trf("Antes: %@", tr(change.tx.category))).font(.ui(.caption)).foregroundStyle(.secondary)
                                    Text(trf("Después: %@", tr(change.newCategory))).font(.ui(.caption)).foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .accessibilityElement(children: .combine)
                            }
                            let shown = min(changes.count, showAll ? previewCap : 5)
                            if changes.count > shown {
                                Text(trf("y %lld más", changes.count - shown)).font(.ui(.footnote)).foregroundStyle(theme.muted).frame(minHeight: 44, alignment: .leading)
                            }
                            if !showAll && changes.count > 5 {
                                Button { showAll = true } label: { Text(trf("Ver los %lld", min(changes.count, previewCap))).frame(minHeight: 44) }
                            }
                        }.listRowBackground(RowGlass())
                    }
                } else {
                    Section { HStack { ProgressView(); Text("Calculando").padding(.leading, 8) } }.listRowBackground(RowGlass())
                }
            }
            .scrollContentBackground(.hidden)
            .background(AuroraBackground())
            .navigationTitle("Aplicar a existentes")
            .navigationBarTitleDisplayMode(.inline)
            .pinnedAction("Aplicar", enabled: !(changes?.isEmpty ?? true)) { confirming = true }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
            .confirmationDialog(trf("¿Aplicar a %lld movimientos?", changes?.count ?? 0), isPresented: $confirming, titleVisibility: .visible) {
                Button("Aplicar") { apply() }
                Button("Cancelar", role: .cancel) {}
            } message: { Text("Cambia la categoría de movimientos ya registrados. Podrás deshacerlo.") }
            .task {
                let rules = store.rules, txs = store.transactions, skip = Set(store.corrections.editedIds)
                let result = await Task.detached(priority: .userInitiated) { () -> ([RuleEngine.Change], Int) in
                    let mine = RuleEngine.preview(rules: rules, over: txs, skipping: skip)
                    let all = skip.isEmpty ? mine.count : RuleEngine.preview(rules: rules, over: txs).count
                    return (mine, all - mine.count)
                }.value
                changes = result.0; respected = result.1
            }
        }
    }
}
