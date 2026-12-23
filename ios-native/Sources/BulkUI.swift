import SwiftUI

/// Row look and tap behavior while selecting transactions.
struct SelectableRow: ViewModifier {
    let selecting: Bool
    let isSelected: Bool
    let toggle: () -> Void
    let open: () -> Void
    @Environment(\.cuadraTheme) private var theme

    private var traits: AccessibilityTraits {
        var out: AccessibilityTraits = []
        if selecting { out.insert(.isButton) }
        if selecting, isSelected { out.insert(.isSelected) }
        return out
    }

    func body(content: Content) -> some View {
        content
            .padding(.leading, selecting ? 40 : 0)
            .overlay(alignment: .leading) {
                if selecting {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle").font(.title3)
                        .foregroundStyle(isSelected ? theme.accent : theme.muted).padding(.leading, 12).accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { if selecting { toggle() } else { open() } }
            .accessibilityAddTraits(traits)
    }
}

/// Seleccionar mode for Movimientos: toolbar buttons, the bottom action bar and the undo toast.
struct BulkChrome: ViewModifier {
    @Binding var selecting: Bool
    @Binding var selected: Set<String>
    @Binding var undo: UndoState?
    let visible: [String]
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @State private var pickCategory = false
    @State private var pickTags = false
    @State private var confirmDelete = false

    private func exit() { selecting = false; selected = [] }
    private func report(_ before: [Tx], clearHandEdited: Set<String> = []) {
        guard !before.isEmpty else { return }
        undo = UndoState(message: trf("Se actualizaron %lld movimientos", before.count)) { await store.restoreRows(before, clearHandEdited: clearHandEdited) }
    }
    private func applyCategory(_ category: String) {
        let ids = selected
        let previouslyEdited = Set(store.corrections.editedIds)
        exit()
        Task { report(await store.bulkUpdate(ids: ids, category: category), clearHandEdited: ids.subtracting(previouslyEdited)) }
    }
    private func applyTags(_ tags: [String]) { let ids = selected; exit(); Task { report(await store.bulkUpdate(ids: ids, addTags: tags)) } }
    private func markReviewed() { let ids = selected; exit(); Task { report(await store.bulkUpdate(ids: ids, reviewed: true)) } }
    private func deleteSelected() { let ids = selected; exit(); Task { await store.bulkDelete(ids: ids) } }

    private func barButton(_ title: String, _ icon: String, label: String? = nil, role: ButtonRole? = nil, _ action: @escaping () -> Void) -> some View {
        Button(role: role, action: action) {
            VStack(spacing: 2) {
                Image(systemName: icon).font(.title3)
                Text(LocalizedStringKey(title)).font(.ui(.caption2, .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .foregroundStyle(role == .destructive ? theme.dangerText : Color.primary)
        }
        .buttonStyle(.plain).disabled(selected.isEmpty)
        .accessibilityLabel(LocalizedStringKey(label ?? title))
    }

    private var bar: some View {
        VStack(spacing: 4) {
            HStack {
                Text(trf("%lld seleccionados", selected.count)).font(.ui(.subheadline, .semibold)).monospacedDigit()
                Spacer()
                Button(LocalizedStringKey(!visible.isEmpty && selected.count == visible.count ? "Ninguno" : "Todos")) {
                    selected = (!visible.isEmpty && selected.count == visible.count) ? [] : Set(visible)
                }.font(.ui(.subheadline)).frame(minHeight: 44)
            }
            HStack(spacing: 4) {
                barButton("Categoría", "tag") { pickCategory = true }
                barButton("Etiquetas", "number") { pickTags = true }
                barButton("Revisado", "checkmark.circle", label: "Marcar revisado") { markReviewed() }
                barButton("Eliminar", "trash", role: .destructive) { confirmDelete = true }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 6)
        .glassCard(20)
        .padding(.horizontal, 12).padding(.bottom, 4)
    }

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button(LocalizedStringKey(selecting ? "Listo" : "Seleccionar")) { if selecting { exit() } else { selecting = true } }.frame(minHeight: 44)
                    if !selecting {
                        NavigationLink { ReviewInboxView() } label: { Image(systemName: "tray.full").frame(minWidth: 44, minHeight: 44) }.accessibilityLabel("Por revisar")
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { if selecting { bar } }
            .overlay(alignment: .bottom) { if let undo, !selecting { UndoBar(state: undo) { withAnimation { self.undo = nil } } } }
            .sheet(isPresented: $pickCategory) { BulkCategorySheet(count: selected.count) { applyCategory($0) } }
            .sheet(isPresented: $pickTags) { BulkTagsSheet(count: selected.count) { applyTags($0) } }
            .confirmationDialog(trf("¿Eliminar %lld movimientos?", selected.count), isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Eliminar", role: .destructive) { deleteSelected() }
                Button("Cancelar", role: .cancel) {}
            } message: { Text("Esta acción no se puede deshacer.") }
            .onChange(of: selected.count) { _, count in if selecting { UIAccessibility.post(notification: .announcement, argument: trf("%lld seleccionados", count)) } }
    }
}

struct BulkCategorySheet: View {
    let count: Int
    let onPick: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var category = "Alimentación"

    var body: some View {
        NavigationStack {
            Form {
                Section { CategoryPicker(title: "Categoría", selection: $category, income: nil) } footer: { Text(trf("Se aplica a %lld movimientos.", count)) }.listRowBackground(RowGlass())
            }
            .sheetBackdrop()
            .navigationTitle("Cambiar categoría")
            .navigationBarTitleDisplayMode(.inline)
            .pinnedAction("Aplicar", enabled: count > 0) { onPick(category); dismiss() }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
        }
        .presentationDetents([.medium])
    }
}

struct BulkTagsSheet: View {
    let count: Int
    let onPick: ([String]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    private var tags: [String] { text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }

    var body: some View {
        NavigationStack {
            Form {
                Section { TextField("Etiquetas (separadas por coma)", text: $text) } footer: { Text(trf("Se agregan a %lld movimientos.", count)) }.listRowBackground(RowGlass())
            }
            .sheetBackdrop()
            .navigationTitle("Agregar etiquetas")
            .navigationBarTitleDisplayMode(.inline)
            .pinnedAction("Aplicar", enabled: !tags.isEmpty && count > 0) { onPick(tags); dismiss() }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
        }
        .presentationDetents([.medium])
    }
}

/// Everything not yet reviewed, with two category guesses per row and a confirm action.
struct ReviewInboxView: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @State private var index: Learner.Index?
    @State private var undo: UndoState?
    @State private var editing: Tx?
    private let pageSize = 100
    private var pending: [Tx] { store.transactions.filter { !$0.reviewed } }

    private func rowScope(_ tx: Tx) -> Scope? {
        guard !store.scopes.isEmpty else { return nil }
        let scope = HouseholdView.scope(of: tx, map: store.scopes, accounts: store.accounts)
        return scope == .personal ? nil : scope
    }

    private func confirm(_ tx: Tx) {
        guard let id = tx.id else { return }
        Task {
            let before = await store.bulkUpdate(ids: [id], reviewed: true)
            if !before.isEmpty { undo = UndoState(message: tr("Movimiento revisado")) { await store.restoreRows(before) } }
        }
    }

    private func guesses(_ tx: Tx) -> [Learner.Guess] {
        guard let index else { return [] }
        return Learner.suggestTop(index: index, merchant: tx.merchant, income: tx.amountCents > 0, rules: store.rules).filter { $0.category != tx.category }
    }

    var body: some View {
        let rows = pending
        List {
            if store.ruleOffer != nil { RuleOfferBanner().listRowBackground(Color.clear).listRowInsets(EdgeInsets()) }
            if rows.isEmpty {
                EmptyState(icon: "checkmark.circle", title: "Todo revisado", message: "No tienes movimientos por revisar.").listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(rows.prefix(pageSize)) { tx in
                        VStack(alignment: .leading, spacing: 6) {
                            TransactionRow(tx: tx, showDate: true, scope: rowScope(tx)).contentShape(Rectangle()).onTapGesture { editing = tx }
                            GuessChips(guesses: guesses(tx)) { category in Task { await store.confirmGuess(tx, category: category) } }.padding(.horizontal, 16)
                            Button { confirm(tx) } label: { Label("Confirmar", systemImage: "checkmark.circle").font(.ui(.subheadline, .semibold)).frame(minHeight: 44) }
                                .padding(.horizontal, 16)
                        }
                        .listRowInsets(EdgeInsets()).listRowBackground(RowGlass())
                        .swipeActions(edge: .leading) { Button { confirm(tx) } label: { Label("Confirmar", systemImage: "checkmark") }.tint(.green) }
                        .contextMenu { Button("Confirmar") { confirm(tx) }; Button("Editar") { editing = tx } }
                    }
                } footer: { if rows.count > pageSize { Text(trf("Mostrando %lld de %lld", pageSize, rows.count)) } }
            }
        }
        .listStyle(.insetGrouped).scrollContentBackground(.hidden)
        .background(AuroraBackground())
        .navigationTitle("Por revisar")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { tx in EditTransactionSheet(tx: tx) }
        .overlay(alignment: .bottom) { if let undo { UndoBar(state: undo) { withAnimation { self.undo = nil } } } }
        .task(id: store.transactions.count + store.corrections.entries.count) {
            let history = store.transactions, corrections = store.corrections
            index = await Task.detached(priority: .userInitiated) { Learner.Index(history: history, corrections: corrections) }.value
        }
    }
}
