import SwiftUI

/// Stacked month bar and top movers for one month. Display only.
struct SpendingMixSection: View {
    let monthDate: Date
    @EnvironmentObject private var store: Store
    @Environment(\.cuadraTheme) private var theme
    @AppStorage("cuadra.private") private var privateMode = false

    private var month: String { Fmt.month.string(from: monthDate) }
    private var previous: String { Fmt.month.string(from: Calendar.current.date(byAdding: .month, value: -1, to: monthDate) ?? monthDate) }
    private func color(_ segment: SpendingMix.Segment) -> Color { segment.isOther ? theme.muted : categoryColor(segment.name) }
    private func label(_ name: String) -> String { tr(name) }

    var body: some View {
        let convert: Aggregates.Convert = { store.converted($0, from: $1) }
        let parts = SpendingMix.split(store.transactions, monthPrefix: month, convert: convert)
        let moved = SpendingMix.movers(store.transactions, month: month, previous: previous, convert: convert)
        VStack(alignment: .leading, spacing: 16) {
            if !parts.isEmpty { mix(parts) }
            if !moved.isEmpty { movers(moved) }
        }
    }

    private func mix(_ parts: [SpendingMix.Segment]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("El mes por categoría").font(.ui(.headline)).foregroundStyle(theme.ink)
            GeometryReader { proxy in
                HStack(spacing: 2) {
                    ForEach(parts, id: \.name) { part in
                        Rectangle().fill(color(part)).frame(width: max(proxy.size.width * part.share - 2, 3))
                    }
                }.clipShape(Capsule())
            }.frame(height: 16).accessibilityHidden(true)
            VStack(spacing: 8) {
                ForEach(parts, id: \.name) { part in
                    HStack(spacing: 10) {
                        Circle().fill(color(part)).frame(width: 10, height: 10).accessibilityHidden(true)
                        Text(label(part.name)).font(.ui(.subheadline)).foregroundStyle(theme.ink).lineLimit(1)
                        Spacer(minLength: 8)
                        Text("\(Int((part.share * 100).rounded()))%").font(.ui(.caption)).foregroundStyle(theme.muted)
                        Text(moneyText(part.amount)).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(theme.ink).privacy(privateMode)
                    }.accessibilityElement(children: .combine)
                }
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(18)
    }

    private func movers(_ moved: [SpendingMix.Mover]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Lo que más cambió").font(.ui(.headline)).foregroundStyle(theme.ink)
            ForEach(moved, id: \.name) { item in
                let up = item.delta > 0
                // Rising spend is the warning direction; both arrows also carry a sign, so color is not the only cue.
                let tone = up ? theme.warnText : theme.incomeText
                let percent = item.change.map { "\($0 > 0 ? "+" : "")\($0)%" } ?? tr("Nuevo")
                HStack(spacing: 10) {
                    CategoryTile(category: item.name, size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(label(item.name)).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink).lineLimit(1)
                        Text(trf("Antes %@", moneyText(item.previous))).font(.ui(.caption)).foregroundStyle(theme.muted).privacy(privateMode)
                    }
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text((up ? "+" : "−") + moneyText(abs(item.delta))).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(tone).privacy(privateMode)
                        Text(percent).font(.ui(.caption, .semibold)).foregroundStyle(tone)
                    }
                }.accessibilityElement(children: .combine)
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(18)
    }
}
