import SwiftUI

/// Top tips from the on-device coach, shown on Home.
struct CoachCard: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @State private var phrased: [String: String] = [:]

    private var tips: [Coach.Tip] {
        Array(Coach.tips(transactions: store.transactions, budgets: store.budgets, recurring: store.recurringItems, debts: store.debts) { store.converted($0, from: $1) }.prefix(3))
    }

    var body: some View {
        let list = tips
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    Label("Consejos para ti", systemImage: "sparkles").font(.ui(.headline)).foregroundStyle(theme.ink)
                    Spacer()
                    Text("En tu iPhone").font(.ui(.caption2, .semibold)).foregroundStyle(theme.muted)
                }
                ForEach(list) { tip in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: tip.icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(color(tip))
                            .frame(width: 34, height: 34).background(color(tip).opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous)).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tip.title).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                            Text(phrased[tip.id] ?? tip.detail).font(.ui(.caption)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
                        }
                    }.accessibilityElement(children: .combine)
                }
            }
            .padding(18).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
            .task(id: list.map(\.id)) { phrased = await CoachAI.rewrite(list) }
        }
    }

    private func color(_ tip: Coach.Tip) -> Color {
        switch tip.severity { case 3: return theme.orange; case 2: return theme.accent; default: return Color(hex: 0x2F9E6E) }
    }
}
