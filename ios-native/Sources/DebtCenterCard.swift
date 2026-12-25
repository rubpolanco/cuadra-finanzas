import SwiftUI

struct DebtCenterSnapshot: Equatable {
    let totalCurrentCents: Int
    let totalMinimumCents: Int
    let nextDueDebt: Debt?
    let highestAprDebt: Debt?
    let daysToNextDue: Int?

    static func make(debts: [Debt], now: Date = Date(), calendar: Calendar = .current, convert: (Int, String) -> Int?) -> Self {
        let today = calendar.startOfDay(for: now)
        let total = debts.reduce(0) { $0 + (convert($1.currentCents, $1.currency) ?? 0) }
        let minimum = debts.reduce(0) { $0 + (convert($1.minimumCents, $1.currency) ?? 0) }
        let dated = debts.compactMap { debt -> (Debt, Date)? in
            guard let day = debt.dueDay, (1...31).contains(day) else { return nil }
            var components = calendar.dateComponents([.year, .month], from: today)
            let range = calendar.range(of: .day, in: .month, for: today) ?? 1..<29
            components.day = min(day, range.upperBound - 1)
            var date = calendar.date(from: components) ?? today
            if date < today {
                date = calendar.date(byAdding: .month, value: 1, to: date) ?? date
                let nextRange = calendar.range(of: .day, in: .month, for: date) ?? 1..<29
                var next = calendar.dateComponents([.year, .month], from: date)
                next.day = min(day, nextRange.upperBound - 1)
                date = calendar.date(from: next) ?? date
            }
            return (debt, date)
        }.sorted { $0.1 < $1.1 }
        let next = dated.first
        return Self(totalCurrentCents: total, totalMinimumCents: minimum, nextDueDebt: next?.0,
                    highestAprDebt: debts.max { $0.apr < $1.apr },
                    daysToNextDue: next.map { max(0, calendar.dateComponents([.day], from: today, to: $0.1).day ?? 0) })
    }
}

struct DebtCenterCard: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage("cuadra.private") private var privateMode = false
    @State private var showPlan = false

    var body: some View {
        let snapshot = DebtCenterSnapshot.make(debts: store.debts, convert: { cents, currency in
            Cents.from(store.converted(Double(cents) / 100, from: currency))
        })
        Button { showPlan = true } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Centro de deudas").font(.ui(.headline)).foregroundStyle(theme.ink)
                    Spacer()
                    Image(systemName: "chevron.right").font(.ui(.footnote, .semibold)).foregroundStyle(theme.muted).accessibilityHidden(true)
                }
                if let next = snapshot.nextDueDebt {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Próxima acción").font(.ui(.caption)).foregroundStyle(theme.muted)
                            Text(next.name).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                            if let days = snapshot.daysToNextDue {
                                Text(days == 0 ? tr("Vence hoy") : trf("Vence en %lld días", days)).font(.ui(.caption, .semibold)).foregroundStyle(days <= 3 ? theme.warnText : theme.muted)
                            }
                        }
                    } icon: {
                        Image(systemName: "calendar.badge.clock").foregroundStyle(theme.orange)
                    }
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { metrics(snapshot) }
                    VStack(alignment: .leading, spacing: 10) { metrics(snapshot) }
                }
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Abre el plan de pago")
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showPlan) { PayoffPlanView() }
    }

    @ViewBuilder private func metrics(_ snapshot: DebtCenterSnapshot) -> some View {
        metric("Pago mínimo total", moneyText(Double(snapshot.totalMinimumCents) / 100), tint: theme.ink)
        if let highest = snapshot.highestAprDebt {
            metric("Mayor APR", highest.apr.formatted(.number.precision(.fractionLength(2))) + "%", tint: theme.warnText, detail: highest.name)
        }
    }

    private func metric(_ title: String, _ value: String, tint: Color, detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(LocalizedStringKey(title)).font(.ui(.caption)).foregroundStyle(theme.muted)
            Text(value).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(tint).privacy(privateMode)
            if let detail { Text(detail).font(.ui(.caption2)).foregroundStyle(theme.muted).lineLimit(typeSize.isAccessibilitySize ? 2 : 1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
