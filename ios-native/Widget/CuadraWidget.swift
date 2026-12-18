import WidgetKit
import SwiftUI

/// Home and lock screen shortcut into the add-entry form. It shows no financial data, so it needs no shared storage with the app.
struct QuickEntryEntry: TimelineEntry { let date: Date }

struct QuickEntryProvider: TimelineProvider {
    func placeholder(in context: Context) -> QuickEntryEntry { QuickEntryEntry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (QuickEntryEntry) -> Void) { completion(QuickEntryEntry(date: .now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<QuickEntryEntry>) -> Void) {
        completion(Timeline(entries: [QuickEntryEntry(date: .now)], policy: .never))
    }
}

private let navy = Color(red: 0.027, green: 0.094, blue: 0.19)
private let blue = Color(red: 0.12, green: 0.4, blue: 0.82)
private let orange = Color(red: 0.94, green: 0.49, blue: 0.12)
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
        .description("Abre el formulario de gasto o ingreso con un toque.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

@main
struct CuadraWidgetBundle: WidgetBundle {
    var body: some Widget { CuadraQuickEntryWidget() }
}
