import WidgetKit
import SwiftUI

/// Month budget as a ring, with what can be spent today and the biggest categories.
struct BudgetWidgetView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Themed {
            if let s = entry.snapshot {
                if s.hidden { PrivateView() }
                else if let planned = s.budgetPlanned, let spent = s.budgetSpent, planned > 0 { content(s, planned: planned, spent: spent) }
                else { NoDataView(message: "Define tu presupuesto en Cuadra", icon: "chart.pie.fill") }
            } else {
                NoDataView(message: "Abre Cuadra para ver tu presupuesto", icon: "chart.pie.fill")
            }
        }
    }

    @ViewBuilder private func content(_ s: WidgetSnapshot, planned: Double, spent: Double) -> some View {
        let fraction = spent / planned
        let color = budgetColor(fraction)
        switch family {
        case .accessoryCircular:
            Gauge(value: min(fraction, 1)) { Image(systemName: "creditcard") } currentValueLabel: {
                Text(fraction, format: .percent.precision(.fractionLength(0)))
            }
            .gaugeStyle(.accessoryCircular)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text(fraction > 1 ? "Presupuesto superado" : "Puedes gastar hoy").font(.caption2)
                Text(verbatim: widgetMoney(fraction > 1 ? planned - spent : (s.perDay ?? 0), s.currency)).font(.headline).widgetAccentable()
                Gauge(value: min(fraction, 1)) { EmptyView() }.gaugeStyle(.accessoryLinearCapacity)
            }
        case .accessoryInline:
            Label { Text("\(widgetMoney(s.perDay ?? 0, s.currency)) por día") } icon: { Image(systemName: "creditcard") }
        case .systemSmall:
            VStack(spacing: 8) {
                ZStack {
                    Ring(fraction: fraction, color: color, lineWidth: 10)
                    Text(fraction, format: .percent.precision(.fractionLength(0))).font(.system(.title3, design: .rounded).weight(.bold)).foregroundStyle(.white)
                }
                .padding(.horizontal, 6)
                Text(verbatim: fraction > 1 ? widgetMoney(spent - planned, s.currency) : widgetMoney(s.perDay ?? 0, s.currency) + "/día")
                    .font(.caption.weight(.semibold)).foregroundStyle(fraction > 1 ? alertRed : mutedText).lineLimit(1).minimumScaleFactor(0.7)
            }
        case .systemLarge:
            VStack(alignment: .leading, spacing: 14) {
                header(s, planned: planned, spent: spent, fraction: fraction, color: color)
                categories(s, limit: 4)
                Divider().overlay(.white.opacity(0.15))
                bills(s, limit: 3)
                Spacer(minLength: 0)
            }
        default:
            HStack(spacing: 16) {
                ZStack {
                    Ring(fraction: fraction, color: color, lineWidth: 11)
                    Text(fraction, format: .percent.precision(.fractionLength(0))).font(.system(.title3, design: .rounded).weight(.bold)).foregroundStyle(.white)
                }
                .frame(width: 92, height: 92)
                VStack(alignment: .leading, spacing: 10) {
                    perDayBlock(s, planned: planned, spent: spent, fraction: fraction)
                    categories(s, limit: 2)
                }
            }
        }
    }

    private func header(_ s: WidgetSnapshot, planned: Double, spent: Double, fraction: Double, color: Color) -> some View {
        HStack(spacing: 16) {
            ZStack {
                Ring(fraction: fraction, color: color, lineWidth: 11)
                Text(fraction, format: .percent.precision(.fractionLength(0))).font(.system(.title3, design: .rounded).weight(.bold)).foregroundStyle(.white)
            }
            .frame(width: 96, height: 96)
            perDayBlock(s, planned: planned, spent: spent, fraction: fraction)
        }
    }

    private func perDayBlock(_ s: WidgetSnapshot, planned: Double, spent: Double, fraction: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(fraction > 1 ? "Presupuesto superado" : "Puedes gastar hoy").font(.caption).foregroundStyle(mutedText)
            Text(verbatim: widgetMoney(fraction > 1 ? spent - planned : (s.perDay ?? 0), s.currency))
                .font(.system(.title2, design: .rounded).weight(.bold)).foregroundStyle(fraction > 1 ? alertRed : .white).minimumScaleFactor(0.6).lineLimit(1)
            Text("\(widgetMoney(spent, s.currency)) de \(widgetMoney(planned, s.currency))").font(.caption2).foregroundStyle(mutedText).lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    @ViewBuilder private func categories(_ s: WidgetSnapshot, limit: Int) -> some View {
        if let rows = s.topCategories?.prefix(limit), let peak = rows.first?.amount, peak > 0 {
            VStack(spacing: 6) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    BarRow(title: row.name, value: widgetMoney(row.amount, s.currency), fraction: row.amount / peak, color: blue)
                }
            }
        }
    }

    @ViewBuilder private func bills(_ s: WidgetSnapshot, limit: Int) -> some View {
        let today = Calendar.current.startOfDay(for: entry.date)
        let rows = (s.bills ?? []).filter { $0.date >= today }.prefix(limit)
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Próximos pagos").font(.caption).foregroundStyle(mutedText)
                ForEach(Array(rows.enumerated()), id: \.offset) { _, bill in
                    HStack {
                        Text(bill.date, format: .dateTime.day().month(.abbreviated)).font(.caption).foregroundStyle(mutedText).frame(width: 52, alignment: .leading)
                        Text(verbatim: bill.title).font(.caption).foregroundStyle(.white).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(verbatim: widgetMoney(bill.amount, s.currency)).font(.caption.weight(.semibold)).foregroundStyle(.white)
                    }
                }
            }
        }
    }
}

struct CuadraBudgetWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CuadraBudget", provider: SnapshotProvider()) { entry in
            BudgetWidgetView(entry: entry)
        }
        .configurationDisplayName("Presupuesto")
        .description("Cuánto llevas del presupuesto del mes, cuánto puedes gastar hoy y tus categorías más altas.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}
