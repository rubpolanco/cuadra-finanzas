import SwiftUI

struct BudgetComparisonLine: Equatable, Identifiable {
    let category: String
    let currentCents: Int
    let previousCents: Int
    var id: String { category }
    var deltaCents: Int { currentCents - previousCents }
}

struct BudgetComparisonSnapshot: Equatable {
    let plannedCents: Int
    let currentSpentCents: Int
    let previousSpentCents: Int
    let topChanges: [BudgetComparisonLine]

    @MainActor static func make(store: Store, now: Date = Date()) -> Self {
        let calendar = Calendar.current
        let currentMonth = Fmt.month.string(from: now)
        let previousMonth = Fmt.month.string(from: calendar.date(byAdding: .month, value: -1, to: now) ?? now)
        let categories = Array(Set(store.budgets.map(\.category))).sorted()
        let lines = categories.map { category in
            let aliases = Catalog.budgetCategories(for: category)
            let current = Cents.from(Aggregates.spent(in: aliases, monthPrefix: currentMonth, store.transactions) { store.converted($0, from: $1) })
            let previous = Cents.from(Aggregates.spent(in: aliases, monthPrefix: previousMonth, store.transactions) { store.converted($0, from: $1) })
            return BudgetComparisonLine(category: category, currentCents: current, previousCents: previous)
        }
        return Self(plannedCents: store.budgets.reduce(0) { $0 + $1.plannedCents },
                    currentSpentCents: lines.reduce(0) { $0 + $1.currentCents },
                    previousSpentCents: lines.reduce(0) { $0 + $1.previousCents },
                    topChanges: lines.filter { $0.deltaCents != 0 }.sorted { abs($0.deltaCents) > abs($1.deltaCents) }.prefix(3).map { $0 })
    }
}

struct BudgetComparisonCard: View {
    let snapshot: BudgetComparisonSnapshot
    @Environment(\.cuadraTheme) private var theme
    @AppStorage("cuadra.private") private var privateMode = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Este mes frente al anterior").font(.ui(.headline)).foregroundStyle(theme.ink)
                Spacer()
                Image(systemName: "chart.bar.xaxis").foregroundStyle(theme.accent).accessibilityHidden(true)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { summary("Plan", snapshot.plannedCents, theme.ink); summary("Gastado", snapshot.currentSpentCents, theme.ink); summary("Mes anterior", snapshot.previousSpentCents, theme.muted) }
                VStack(alignment: .leading, spacing: 10) { summary("Plan", snapshot.plannedCents, theme.ink); summary("Gastado", snapshot.currentSpentCents, theme.ink); summary("Mes anterior", snapshot.previousSpentCents, theme.muted) }
            }
            if snapshot.topChanges.isEmpty {
                Text("Aún no hay una variación que explicar.").font(.ui(.caption)).foregroundStyle(theme.muted)
            } else {
                Divider().overlay(theme.line)
                Text("Qué cambió").font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                ForEach(snapshot.topChanges) { line in
                    HStack {
                        Text(tr(line.category)).font(.ui(.caption)).foregroundStyle(theme.ink)
                        Spacer(minLength: 8)
                        Text((line.deltaCents >= 0 ? "+" : "−") + moneyText(Double(abs(line.deltaCents)) / 100))
                            .font(.ui(.caption, .semibold)).monospacedDigit().foregroundStyle(line.deltaCents > 0 ? theme.warnText : theme.incomeText).privacy(privateMode)
                    }
                }
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
        .accessibilityElement(children: .combine)
    }

    private func summary(_ title: String, _ cents: Int, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(LocalizedStringKey(title)).font(.ui(.caption)).foregroundStyle(theme.muted)
            Text(moneyText(Double(cents) / 100)).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(tint).privacy(privateMode)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
