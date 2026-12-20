import SwiftUI

/// How a month went: money in and out, what was kept, where it went.
struct MonthSummaryView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cuadra.private") private var privateMode = false
    @State private var showLast = true
    @State private var scrollID: String?

    private var monthDate: Date { Calendar.current.date(byAdding: .month, value: showLast ? -1 : 0, to: Date()) ?? Date() }
    private func prefix(_ date: Date) -> String { Fmt.month.string(from: date) }
    private var summary: MonthSummary.Summary {
        let before = Calendar.current.date(byAdding: .month, value: -1, to: monthDate) ?? monthDate
        return MonthSummary.make(store.transactions, month: prefix(monthDate), previous: prefix(before)) { store.converted($0, from: $1) }
    }

    var body: some View {
        NavigationStack {
            let data = summary
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Picker("Mes", selection: $showLast) {
                        Text("Mes pasado").tag(true)
                        Text("Este mes").tag(false)
                    }.pickerStyle(.segmented)
                    Text(Spanish.monthYear.string(from: monthDate).capitalized).font(.sora(size: 22)).foregroundStyle(theme.ink)
                    if data.isEmpty {
                        EmptyState(icon: "calendar.badge.clock", title: "Sin movimientos este mes", message: "Cuando anotes gastos e ingresos, aquí verás cómo te fue.")
                    } else {
                        headline(data)
                        if !data.topCategories.isEmpty { categories(data) }
                        SpendingMixSection(monthDate: monthDate)
                        if let biggest = data.biggest { biggestCard(biggest) }
                    }
                    Color.clear.frame(height: 1).id("end")
                }.scrollTargetLayout().padding(16)
            }
            .scrollPosition(id: $scrollID, anchor: .bottom)
            // Screenshot workflow: -cuadra.scroll end shows the lower cards.
            .onAppear { if UserDefaults.standard.string(forKey: "cuadra.scroll") == "end" { scrollID = "end" } }
            .background(AuroraBackground())
            .navigationTitle("Resumen del mes").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
        }
    }

    private func headline(_ data: MonthSummary.Summary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(data.saved >= 0 ? "Ahorraste" : "Gastaste de más").font(.ui(.footnote, .semibold)).foregroundStyle(theme.muted)
            Text(moneyText(abs(data.saved))).font(.sora(size: 32)).lineLimit(1).minimumScaleFactor(0.5).foregroundStyle(data.saved >= 0 ? theme.ink : theme.dangerText)
                .lineLimit(1).minimumScaleFactor(0.5).privacy(privateMode)
            if let rate = data.savingsRate { Text(trf("%lld%% de lo que entró", rate)).font(.ui(.subheadline)).foregroundStyle(theme.muted) }
            Divider()
            row("Entró", moneyText(data.income))
            row("Salió", moneyText(data.spent))
            if let change = data.spendingChange {
                row("Contra el mes anterior", trf(change > 0 ? "+%lld%% en gastos" : "%lld%% en gastos", change))
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(18)
        .accessibilityElement(children: .combine)
    }

    private func row(_ title: LocalizedStringKey, _ value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack { Text(title); Spacer(minLength: 8); Text(value).privacy(privateMode) }
            VStack(alignment: .leading, spacing: 2) { Text(title); Text(value).privacy(privateMode) }
        }.font(.ui(.subheadline)).foregroundStyle(theme.ink)
    }

    private func categories(_ data: MonthSummary.Summary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("A dónde se fue").font(.ui(.headline)).foregroundStyle(theme.ink)
            ForEach(data.topCategories, id: \.name) { item in
                HStack(alignment: .top, spacing: 10) {
                    CategoryTile(category: item.name, size: 32)
                    VStack(alignment: .leading, spacing: 6) {
                        row(LocalizedStringKey(item.name), moneyText(item.amount))
                        GeometryReader { proxy in
                            Capsule().fill(categoryColor(item.name).opacity(0.16)).overlay(alignment: .leading) {
                                Capsule().fill(categoryColor(item.name)).frame(width: proxy.size.width * CGFloat(item.share) / 100)
                            }
                        }.frame(height: 8)
                        Text(trf("%lld%% de tus gastos", item.share)).font(.ui(.caption)).foregroundStyle(theme.muted)
                    }
                }.accessibilityElement(children: .combine)
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(18)
    }

    private func biggestCard(_ item: MonthSummary.Expense) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Tu gasto más grande").font(.ui(.footnote, .semibold)).foregroundStyle(theme.muted)
            Text(item.merchant).font(.ui(.headline)).foregroundStyle(theme.ink)
            Text(moneyText(item.amount)).font(.ui(.subheadline)).foregroundStyle(theme.muted).privacy(privateMode)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(18)
        .accessibilityElement(children: .combine)
    }
}
