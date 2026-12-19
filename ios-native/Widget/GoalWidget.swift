import WidgetKit
import SwiftUI

/// Progress of the savings goal that is closest to done.
struct GoalWidgetView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Themed {
            if let s = entry.snapshot {
                if s.hidden { PrivateView() }
                else if let name = s.goalName, let current = s.goalCurrent, let target = s.goalTarget, target > 0 { content(s, name: name, current: current, target: target) }
                else { NoDataView(message: "Crea una meta de ahorro en Cuadra", icon: "target") }
            } else {
                NoDataView(message: "Abre Cuadra para ver tu meta", icon: "target")
            }
        }
    }

    @ViewBuilder private func content(_ s: WidgetSnapshot, name: String, current: Double, target: Double) -> some View {
        let fraction = min(current / target, 1)
        let code = s.goalCurrency ?? s.currency
        switch family {
        case .accessoryCircular:
            Gauge(value: fraction) { Image(systemName: "target") } currentValueLabel: {
                Text(fraction, format: .percent.precision(.fractionLength(0)))
            }
            .gaugeStyle(.accessoryCircular)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: name).font(.headline).lineLimit(1).widgetAccentable()
                Text("\(widgetMoney(current, code)) de \(widgetMoney(target, code))").font(.caption2).lineLimit(1)
                Gauge(value: fraction) { EmptyView() }.gaugeStyle(.accessoryLinearCapacity)
            }
        case .accessoryInline:
            Text("\(Image(systemName: "target")) \(name) \(Int((fraction * 100).rounded()))%")
        case .systemMedium:
            HStack(spacing: 16) {
                ZStack {
                    Ring(fraction: fraction, color: orange, lineWidth: 11)
                    Text(fraction, format: .percent.precision(.fractionLength(0))).font(.system(.title3, design: .rounded).weight(.bold)).foregroundStyle(.white)
                }
                .frame(width: 92, height: 92)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: name).font(.headline).foregroundStyle(.white).lineLimit(1)
                    Text(verbatim: widgetMoney(current, code)).font(.system(.title2, design: .rounded).weight(.bold)).foregroundStyle(.white).minimumScaleFactor(0.6).lineLimit(1)
                    Text("Faltan \(widgetMoney(target - current, code))").font(.caption).foregroundStyle(mutedText).lineLimit(1)
                }
            }
        default:
            VStack(spacing: 8) {
                ZStack {
                    Ring(fraction: fraction, color: orange, lineWidth: 10)
                    Text(fraction, format: .percent.precision(.fractionLength(0))).font(.system(.title3, design: .rounded).weight(.bold)).foregroundStyle(.white)
                }
                .padding(.horizontal, 6)
                Text(verbatim: name).font(.caption.weight(.semibold)).foregroundStyle(mutedText).lineLimit(1)
            }
        }
    }
}

struct CuadraGoalWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CuadraGoal", provider: SnapshotProvider()) { entry in
            GoalWidgetView(entry: entry)
        }
        .configurationDisplayName("Meta de ahorro")
        .description("El avance de la meta que está más cerca de cumplirse.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}
