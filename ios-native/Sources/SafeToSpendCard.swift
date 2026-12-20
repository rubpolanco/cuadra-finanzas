import SwiftUI

/// Home card with the safe to spend figure. Tap for the breakdown.
struct SafeToSpendCard: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @State private var showWhy = UserDefaults.standard.string(forKey: "cuadra.sheet") == "safewhy"

    private var breakdown: SafeToSpend.Breakdown { Self.breakdown(store) }

    static func breakdown(_ store: Store, now: Date = Date()) -> SafeToSpend.Breakdown {
        let calendar = Calendar.current
        let convert: Aggregates.Convert = { store.converted($0, from: $1) }
        let totals = Aggregates.totals(store.transactions, monthPrefix: Fmt.month.string(from: now), convert: convert)
        let events = BillCalendar.events(month: now, recurring: store.recurringItems, debts: store.debts, convert: convert)
        let monthStart = calendar.dateInterval(of: .month, for: now)?.start ?? now
        let goals = store.goals.reduce(0) { sum, goal in
            let contributed = goal.id.map { GoalPaceLog.entries(goalId: $0).filter { $0.day >= monthStart }.reduce(0) { $0 + $1.cents } } ?? 0
            let rate = { (cents: Int) in Cents.from(store.converted(Double(cents) / 100, from: goal.currency)) }
            return sum + SafeToSpend.goalNeedCents(targetCents: rate(goal.targetCents), currentCents: rate(goal.currentCents), deadline: goal.deadline.flatMap { Fmt.day.date(from: $0) }, contributedThisMonthCents: rate(contributed), now: now, calendar: calendar)
        }
        return SafeToSpend.Breakdown(incomeCents: Cents.from(totals.income), spentCents: Cents.from(totals.spent), billsCents: SafeToSpend.upcomingBillsCents(events, today: calendar.component(.day, from: now)), goalsCents: goals)
    }

    var body: some View {
        if store.transactions.isEmpty { EmptyView() } else {
            let b = breakdown
            Button { showWhy = true } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Libre para gastar").font(.ui(.footnote, .semibold)).foregroundStyle(theme.muted)
                    Text(moneyText(Double(b.safeCents) / 100)).font(.sora(size: 26, .bold)).foregroundStyle(b.safeCents < 0 ? theme.warnText : theme.ink).lineLimit(1).minimumScaleFactor(0.6)
                    Text("Toca para ver cómo se calcula.").font(.ui(.footnote)).foregroundStyle(theme.muted)
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $showWhy) { SafeToSpendSheet(breakdown: b) }
        }
    }
}

struct SafeToSpendSheet: View {
    let breakdown: SafeToSpend.Breakdown
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    private func row(_ label: String, _ cents: Int, sign: String) -> some View {
        HStack {
            Text(LocalizedStringKey(label)).font(.ui(.subheadline)).foregroundStyle(theme.ink)
            Spacer()
            Text(sign + moneyText(Double(abs(cents)) / 100)).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(theme.ink)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        row("Ingresos de este mes", breakdown.incomeCents, sign: "")
                        row("Gastado este mes", breakdown.spentCents, sign: "- ")
                        row("Pagos pendientes del mes", breakdown.billsCents, sign: "- ")
                        row("Aporte pendiente a metas", breakdown.goalsCents, sign: "- ")
                        Divider()
                        HStack {
                            Text("Libre para gastar").font(.ui(.headline)).foregroundStyle(theme.ink)
                            Spacer()
                            Text(moneyText(Double(breakdown.safeCents) / 100)).font(.sora(size: 20, .bold)).lineLimit(1).minimumScaleFactor(0.5).foregroundStyle(breakdown.safeCents < 0 ? theme.warnText : theme.accent)
                        }
                    }.padding(16).glassCard(16)
                    Text("Los pagos pendientes incluyen gastos recurrentes y mínimos de deudas que vencen de hoy a fin de mes. Las metas con fecha límite aportan su parte mensual menos lo que ya aportaste este mes.").font(.ui(.footnote)).foregroundStyle(theme.muted)
                }.padding(16)
            }
            .background(AuroraBackground())
            .navigationTitle("Libre para gastar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Listo") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
