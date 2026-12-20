import WidgetKit
import SwiftUI
import AppIntents

/// Up to three one-tap buttons for the expenses you log most. Without presets, or while amounts are hidden,
/// it falls back to the plain links that open the add form.
struct PresetsView: View {
    let entry: SnapshotEntry
    private let expenseURL = URL(string: "cuadra://add/expense")!
    private let incomeURL = URL(string: "cuadra://add/income")!

    var body: some View {
        Themed {
            if let s = entry.snapshot, !s.hidden, let presets = s.presets, !presets.isEmpty {
                HStack(spacing: 8) {
                    ForEach(Array(presets.prefix(3).enumerated()), id: \.offset) { _, preset in
                        Button(intent: LogPresetIntent(preset: preset)) {
                            VStack(spacing: 4) {
                                Image(systemName: "plus.circle.fill").font(.title3).foregroundStyle(orange)
                                Text(verbatim: preset.merchant).font(.caption.weight(.semibold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                                Text(verbatim: widgetMoney(Double(preset.cents) / 100, preset.currency)).font(.caption2).foregroundStyle(mutedText).lineLimit(1).minimumScaleFactor(0.7)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                HStack(spacing: 12) {
                    link("Nuevo gasto", icon: "minus", color: orange, url: expenseURL)
                    link("Nuevo ingreso", icon: "plus", color: blue, url: incomeURL)
                }
            }
        }
    }

    private func link(_ title: LocalizedStringKey, icon: String, color: Color, url: URL) -> some View {
        Link(destination: url) {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 22, weight: .bold)).foregroundStyle(.white).frame(width: 48, height: 48).background(color, in: Circle())
                Text(title).font(.footnote.weight(.semibold)).foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }
}

struct CuadraPresetsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CuadraPresets", provider: SnapshotProvider()) { entry in
            PresetsView(entry: entry)
        }
        .configurationDisplayName("Gastos frecuentes")
        .description("Un toque anota tus gastos más repetidos.")
        .supportedFamilies([.systemMedium])
    }
}
