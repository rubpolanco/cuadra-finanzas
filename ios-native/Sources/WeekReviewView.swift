import SwiftUI

/// Two minute look back at the last seven days.
struct WeekReviewView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    private var review: WeekReview.Review {
        let convert: Aggregates.Convert = { store.converted($0, from: $1) }
        let key = Fmt.month.string(from: Date())
        let lines = store.budgets.filter { $0.plannedCents > 0 }.map { row in
            WeekReview.BudgetLine(category: row.category, spentCents: Cents.from(Aggregates.spent(in: Catalog.budgetCategories(for: row.category), monthPrefix: key, store.transactions, convert: convert)), plannedCents: row.plannedCents)
        }
        return WeekReview.make(store.transactions, budgets: lines, today: Date(), convert: convert)
    }
    private func money(_ cents: Int) -> String { moneyText(Double(cents) / 100) }

    var body: some View {
        NavigationStack {
            let r = review
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if r.isEmpty {
                        EmptyState(icon: "calendar.badge.clock", title: "Sin movimientos esta semana", message: "Cuando anotes gastos, aquí verás cómo te fue.")
                    } else {
                        card {
                            Text("Gastaste esta semana").font(.ui(.footnote, .semibold)).foregroundStyle(theme.muted)
                            Text(money(r.spentCents)).font(.sora(size: 30, .bold)).lineLimit(1).minimumScaleFactor(0.5).foregroundStyle(theme.ink)
                            Text(trf("Semana anterior: %@", money(r.previousCents))).font(.ui(.footnote)).foregroundStyle(theme.muted)
                            if let change = Aggregates.spendingChange(spent: Double(r.spentCents), previous: Double(r.previousCents)) {
                                Text(trf("%lld%% frente a la semana anterior", change)).font(.ui(.footnote, .semibold)).foregroundStyle(change > 0 ? theme.warnText : theme.accent)
                            }
                        }
                        if !r.topCategories.isEmpty {
                            card {
                                Text("Dónde se fue").font(.ui(.headline)).foregroundStyle(theme.ink)
                                ForEach(r.topCategories, id: \.name) { item in
                                    HStack { Text(LocalizedStringKey(item.name)).font(.ui(.subheadline)).foregroundStyle(theme.ink); Spacer(); Text(money(item.cents)).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(theme.ink) }
                                }
                            }
                        }
                        if !r.nearLimit.isEmpty {
                            card {
                                Text("Presupuestos cerca del límite").font(.ui(.headline)).foregroundStyle(theme.ink)
                                ForEach(r.nearLimit, id: \.category) { line in
                                    HStack {
                                        Text(LocalizedStringKey(line.category)).font(.ui(.subheadline)).foregroundStyle(theme.ink)
                                        Spacer()
                                        Text("\(line.spentCents * 100 / max(line.plannedCents, 1))%").font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(line.spentCents > line.plannedCents ? theme.warnText : theme.orange)
                                    }
                                }
                            }
                        }
                        if r.toReview > 0 {
                            card {
                                Text(trf("%lld movimientos por revisar", r.toReview)).font(.ui(.headline)).foregroundStyle(theme.ink)
                                Text("Revisa las categorías en Movimientos para mantener tus reportes al día.").font(.ui(.footnote)).foregroundStyle(theme.muted)
                            }
                        }
                    }
                }.padding(16)
            }
            .background(AuroraBackground())
            .navigationTitle("Revisión semanal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Listo") { dismiss() } } }
        }
    }

    private func card<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8, content: content).padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
    }
}
