import WidgetKit
import SwiftUI

/// Home and lock screen shortcut into the add-entry form. It shows no financial data.
struct QuickEntryEntry: TimelineEntry { let date: Date }

struct QuickEntryProvider: TimelineProvider {
    func placeholder(in context: Context) -> QuickEntryEntry { QuickEntryEntry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (QuickEntryEntry) -> Void) { completion(QuickEntryEntry(date: .now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<QuickEntryEntry>) -> Void) {
        completion(Timeline(entries: [QuickEntryEntry(date: .now)], policy: .never))
    }
}

private let expenseURL = URL(string: "cuadra://add/expense")!
private let incomeURL = URL(string: "cuadra://add/income")!

struct QuickEntryView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .systemMedium:
            HStack(spacing: 12) {
                tile("Nuevo gasto", icon: "minus", color: orange, url: expenseURL)
                tile("Nuevo ingreso", icon: "plus", color: blue, url: incomeURL)
            }
        case .accessoryRectangular:
            HStack(spacing: 8) {
                Image(systemName: "plus.circle.fill").font(.title2)
                VStack(alignment: .leading) { Text("Cuadra").font(.headline); Text("Nuevo gasto").font(.caption) }
            }
            .widgetURL(expenseURL)
        case .accessoryInline:
            Label("Nuevo gasto", systemImage: "plus.circle.fill").widgetURL(expenseURL)
        case .accessoryCircular:
            Image(systemName: "plus").font(.title2.weight(.semibold)).widgetURL(expenseURL)
        default:
            VStack(spacing: 8) {
                Image(systemName: "plus.circle.fill").font(.system(size: 38)).foregroundStyle(orange)
                Text("Nuevo gasto").font(.footnote.weight(.semibold)).foregroundStyle(.white)
            }
            .widgetURL(expenseURL)
        }
    }

    private func tile(_ title: LocalizedStringKey, icon: String, color: Color, url: URL) -> some View {
        Link(destination: url) {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 48, height: 48).background(color, in: Circle())
                Text(title).font(.footnote.weight(.semibold)).foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }
}

struct CuadraQuickEntryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CuadraQuickEntry", provider: QuickEntryProvider()) { _ in
            QuickEntryView().containerBackground(navy, for: .widget)
        }
        .configurationDisplayName("Registro rápido")
        .description("Un toque abre el formulario para anotar un gasto o un ingreso.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

/// Home screen summary: available money, this month's spending and the next payment. Reads what the app last saved.
struct SummaryView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family
    private let muted = mutedText

    var body: some View {
        Themed {
            if let s = entry.snapshot {
                if s.hidden { PrivateView() } else if family == .systemMedium { medium(s) } else { small(s) }
            } else {
                NoDataView(message: "Abre Cuadra para ver tu resumen", icon: "chart.pie.fill")
            }
        }
    }

    private func amount(_ value: Double, _ s: WidgetSnapshot) -> String { s.hidden ? "••••" : widgetMoney(value, s.currency) }

    private func small(_ s: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Disponible").font(.caption).foregroundStyle(muted)
            Text(amount(s.available, s)).font(.system(.title2, design: .rounded).weight(.bold)).foregroundStyle(.white).minimumScaleFactor(0.5).lineLimit(1)
            Spacer(minLength: 0)
            Text("Gastado este mes").font(.caption2).foregroundStyle(muted)
            Text(amount(s.spent, s)).font(.subheadline.weight(.semibold)).foregroundStyle(orange).minimumScaleFactor(0.6).lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func medium(_ s: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Disponible").font(.caption).foregroundStyle(muted)
                    Text(amount(s.available, s)).font(.system(.title, design: .rounded).weight(.bold)).foregroundStyle(.white).minimumScaleFactor(0.5).lineLimit(1)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Gastado este mes").font(.caption).foregroundStyle(muted)
                    Text(amount(s.spent, s)).font(.system(.title3, design: .rounded).weight(.bold)).foregroundStyle(orange).minimumScaleFactor(0.5).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if let title = s.nextBillTitle, let date = s.nextBillDate, let value = s.nextBillAmount {
                HStack(spacing: 8) {
                    Image(systemName: "calendar").foregroundStyle(blue)
                    Text("Próximo pago").font(.caption).foregroundStyle(muted)
                    Spacer(minLength: 4)
                    Text("\(title) · \(amount(value, s))").font(.caption.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                    Text(date, format: .dateTime.day().month(.abbreviated)).font(.caption).foregroundStyle(muted)
                }
                .padding(.horizontal, 10).frame(height: 34).background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }
}

struct CuadraSummaryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CuadraSummary", provider: SnapshotProvider()) { entry in
            SummaryView(entry: entry)
        }
        .configurationDisplayName("Resumen")
        .description("Disponible, gasto del mes y tu próximo pago.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct CuadraWidgetBundle: WidgetBundle {
    var body: some Widget {
        CuadraBudgetWidget()
        CuadraSummaryWidget()
        CuadraBillsWidget()
        CuadraGoalWidget()
        CuadraQuickEntryWidget()
        CuadraPresetsWidget()
    }
}
