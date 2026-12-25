import SwiftUI

struct CashFlowCommandSnapshot: Equatable {
    let nextEvent: CashFlowForecast.Event?
    let sevenDayNetCents: Int
    let sevenDayLowest: CashFlowForecast.Day?
    let estimatedCount: Int

    static func make(events: [CashFlowForecast.Event], days: [CashFlowForecast.Day], from start: Date, calendar: Calendar = .current) -> Self {
        let through = calendar.date(byAdding: .day, value: 7, to: start) ?? start
        let windowEvents = events.filter { $0.date >= start && $0.date <= through }
        return Self(
            nextEvent: windowEvents.first,
            sevenDayNetCents: windowEvents.reduce(0) { $0 + $1.cents },
            sevenDayLowest: CashFlowForecast.lowest(in: days, through: through),
            estimatedCount: windowEvents.filter(\.isEstimate).count
        )
    }
}

struct CashFlowCommandCenter: View {
    let snapshot: CashFlowCommandSnapshot
    let privateMode: Bool
    @Environment(\.cuadraTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Qué pasa después")
                    .font(.ui(.headline))
                    .foregroundStyle(theme.ink)
                Spacer()
                Text("7 días")
                    .font(.ui(.caption, .semibold))
                    .foregroundStyle(theme.accent)
            }

            if let event = snapshot.nextEvent {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: event.cents >= 0 ? "arrow.down.left.circle.fill" : "arrow.up.right.circle.fill")
                        .font(.ui(.title3))
                        .foregroundStyle(event.cents >= 0 ? theme.incomeText : theme.orange)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Siguiente movimiento")
                            .font(.ui(.caption))
                            .foregroundStyle(theme.muted)
                        Text(event.title)
                            .font(.ui(.subheadline, .semibold))
                            .foregroundStyle(theme.ink)
                        Text(commandDate(event.date) + (event.isEstimate ? " · " + tr("Estimado") : ""))
                            .font(.ui(.caption))
                            .foregroundStyle(theme.muted)
                    }
                    Spacer(minLength: 8)
                    Text((event.cents >= 0 ? "+" : "−") + moneyText(Double(abs(event.cents)) / 100))
                        .font(.ui(.subheadline, .semibold))
                        .monospacedDigit()
                        .foregroundStyle(event.cents >= 0 ? theme.incomeText : theme.ink)
                        .privacy(privateMode)
                }
            } else {
                Text("No hay movimientos previstos en los próximos siete días.")
                    .font(.ui(.subheadline))
                    .foregroundStyle(theme.muted)
            }

            Divider().overlay(theme.line)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { metrics }
                VStack(alignment: .leading, spacing: 10) { metrics }
            }

            if snapshot.estimatedCount > 0 {
                Label(trf("%lld movimientos son estimados.", snapshot.estimatedCount), systemImage: "chart.line.uptrend.xyaxis")
                    .font(.ui(.caption, .semibold))
                    .foregroundStyle(theme.orange)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(16)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var metrics: some View {
        commandMetric("Movimiento neto", value: signed(snapshot.sevenDayNetCents), tint: snapshot.sevenDayNetCents >= 0 ? theme.incomeText : theme.warnText)
        if let lowest = snapshot.sevenDayLowest {
            commandMetric("Saldo más bajo", value: moneyText(Double(lowest.balanceCents) / 100), tint: lowest.balanceCents < 0 ? theme.warnText : theme.ink)
        }
    }

    private func commandMetric(_ title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(LocalizedStringKey(title)).font(.ui(.caption)).foregroundStyle(theme.muted)
            Text(value.replacingOccurrences(of: " ", with: "\u{00A0}"))
                .font(.ui(.subheadline, .semibold))
                .monospacedDigit()
                .foregroundStyle(tint)
                .fixedSize(horizontal: false, vertical: true)
                .privacy(privateMode)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func signed(_ cents: Int) -> String {
        let prefix = cents >= 0 ? "+" : "−"
        return prefix + moneyText(Double(abs(cents)) / 100)
    }

    private func commandDate(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(AppLanguage.current.locale))
    }
}
