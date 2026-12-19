import WidgetKit
import SwiftUI

/// The next payments due: rent, subscriptions and debt installments.
struct BillsWidgetView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Themed {
            if let s = entry.snapshot {
                if s.hidden { PrivateView() }
                else {
                    let today = Calendar.current.startOfDay(for: entry.date)
                    let rows = (s.bills ?? []).filter { $0.date >= today }
                    if rows.isEmpty { NoDataView(message: "Sin pagos próximos", icon: "calendar") } else { content(s, rows: rows) }
                }
            } else {
                NoDataView(message: "Abre Cuadra para ver tus pagos", icon: "calendar")
            }
        }
    }

    @ViewBuilder private func content(_ s: WidgetSnapshot, rows: [WidgetSnapshot.BillItem]) -> some View {
        switch family {
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(rows.prefix(2).enumerated()), id: \.offset) { index, bill in
                    HStack {
                        Text(bill.date, format: .dateTime.day().month(.abbreviated)).font(.caption2)
                        Text(verbatim: bill.title).font(index == 0 ? .headline : .caption).lineLimit(1).widgetAccentable(index == 0)
                    }
                    if index == 0 { Text(verbatim: widgetMoney(bill.amount, s.currency)).font(.caption2) }
                }
            }
        case .accessoryInline:
            Text("\(Image(systemName: "calendar")) \(rows[0].title) \(rows[0].date.formatted(.dateTime.day().month(.abbreviated)))")
        case .accessoryCircular:
            VStack(spacing: 0) {
                Text(rows[0].date, format: .dateTime.day()).font(.title3.weight(.bold))
                Text(rows[0].date, format: .dateTime.month(.abbreviated)).font(.caption2)
            }
        default:
            VStack(alignment: .leading, spacing: 10) {
                Text("Próximos pagos").font(.caption).foregroundStyle(mutedText)
                ForEach(Array(rows.prefix(family == .systemLarge ? 6 : 3).enumerated()), id: \.offset) { _, bill in
                    HStack {
                        VStack(spacing: 0) {
                            Text(bill.date, format: .dateTime.day()).font(.headline)
                            Text(bill.date, format: .dateTime.month(.abbreviated)).font(.caption2).foregroundStyle(mutedText)
                        }
                        .foregroundStyle(.white).frame(width: 40)
                        Text(verbatim: bill.title).font(.subheadline).foregroundStyle(.white).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(verbatim: widgetMoney(bill.amount, s.currency)).font(.subheadline.weight(.semibold)).foregroundStyle(orange).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

struct CuadraBillsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CuadraBills", provider: SnapshotProvider()) { entry in
            BillsWidgetView(entry: entry)
        }
        .configurationDisplayName("Próximos pagos")
        .description("Alquiler, suscripciones y cuotas que vencen pronto.")
        .supportedFamilies([.systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}
