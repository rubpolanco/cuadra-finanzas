import SwiftUI

/// Moving money between budget envelopes. Whole cents, so no rounding drift.
enum EnvelopeMath {
    /// Only unspent plan can move: never more than the base plan, never more than what is left this month.
    static func movable(planned: Int, available: Int) -> Int { max(0, min(planned, available)) }

    /// New base plans after moving `cents` out of `from` into `to`, or nil when the move is not allowed.
    static func move(planned: [String: Int], from: String, to: String, cents: Int, available: Int) -> [String: Int]? {
        guard from != to, cents > 0, let source = planned[from], planned[to] != nil,
              cents <= movable(planned: source, available: available) else { return nil }
        var result = planned
        result[from] = source - cents
        result[to, default: 0] += cents
        return result
    }
}

/// Move unspent money from one category envelope to another for this month.
struct EnvelopeMoveSheet: View {
    struct Row: Identifiable, Hashable {
        let category: String
        let baseCents: Int
        let availableCents: Int
        var id: String { category }
    }
    let rows: [Row]
    let month: String
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var from = ""
    @State private var to = ""
    @State private var amountText = ""
    @State private var errorText: String?

    private var source: Row? { rows.first { $0.category == from } }
    private var cents: Int { Int((amountValue(amountText) * 100).rounded()) }
    private var movable: Int { source.map { EnvelopeMath.movable(planned: $0.baseCents, available: $0.availableCents) } ?? 0 }
    private var quick: [QuickAmount] { movable > 0 ? [QuickAmount(label: tr("Todo lo disponible"), value: Double(movable) / 100)] : [] }

    var body: some View {
        NavigationStack {
            Form {
                Section { AmountHero(title: "Monto a mover", text: $amountText, note: trf("Disponible para mover: %@", moneyText(Double(movable) / 100)), noteColor: cents > movable ? Color(hex: 0xD64545) : nil) }
                Section("Sobres") {
                    Picker("Desde", selection: $from) { ForEach(rows) { Text(tr($0.category)).tag($0.category) } }
                    Picker("Hacia", selection: $to) { ForEach(rows.filter { $0.category != from }) { Text(tr($0.category)).tag($0.category) } }
                }.listRowBackground(RowGlass())
                if let errorText { Text(tr(errorText)).foregroundStyle(.red).listRowBackground(RowGlass()) }
            }
            .quickAmounts(quick, text: $amountText)
            .sheetBackdrop().dismissKeyboardOnScroll()
            .pinnedAction("Mover", enabled: !(cents <= 0 || cents > movable || from == to)) { Task { await save() } }
            .navigationTitle("Mover dinero")
            .onAppear {
                if from.isEmpty { from = rows.max { $0.availableCents < $1.availableCents }?.category ?? "" }
                if to.isEmpty || to == from { to = rows.first { $0.category != from }?.category ?? "" }
            }
            .onChange(of: from) { _, _ in if to == from { to = rows.first { $0.category != from }?.category ?? "" } }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Mover") { Task { await save() } }.disabled(cents <= 0 || cents > movable || from == to)
                }
            }
        }
    }

    private func save() async {
        let base = Dictionary(uniqueKeysWithValues: rows.map { ($0.category, $0.baseCents) })
        guard let source, let next = EnvelopeMath.move(planned: base, from: from, to: to, cents: cents, available: source.availableCents) else { errorText = "Ese monto no está disponible en el sobre."; return }
        let items = rows.map { row in (category: row.category, cents: next[row.category] ?? 0, rollover: store.budgets.first { $0.category == row.category }?.rollover ?? false) }
        if await store.saveBudgets(month: month, items: items) { Haptics.success(); dismiss() } else { errorText = "No pudimos mover el dinero." }
    }
}
