import SwiftUI

/// Charges that repeat every week, month or year, with what they cost per month.
struct SubscriptionsView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cuadra.private") private var privateMode = false

    private var subscriptions: [SubscriptionDetector.Subscription] {
        SubscriptionDetector.detect(store.transactions, now: Date()) { store.converted($0, from: $1) }
    }

    var body: some View {
        NavigationStack {
            let items = subscriptions
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if items.isEmpty {
                        EmptyState(icon: "arrow.triangle.2.circlepath", title: "Sin suscripciones detectadas", message: "Cuadra las encuentra cuando un cobro se repite cada semana, mes o año.")
                    } else {
                        total(items)
                        ForEach(items) { row($0) }
                    }
                }
                .padding(16)
            }
            .background(AuroraBackground())
            .navigationTitle("Suscripciones")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
        }
    }

    private func total(_ items: [SubscriptionDetector.Subscription]) -> some View {
        let monthly = SubscriptionDetector.monthlyTotal(items)
        return VStack(alignment: .leading, spacing: 4) {
            Text("Cuestan al mes").font(.ui(.footnote, .semibold)).foregroundStyle(theme.muted)
            Text(moneyText(monthly)).font(.sora(size: 32)).foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.5).privacy(privateMode)
            Text(trf("%@ al año", moneyText(monthly * 12))).font(.ui(.subheadline)).foregroundStyle(theme.muted).privacy(privateMode)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(18)
        .accessibilityElement(children: .combine)
    }

    private func row(_ item: SubscriptionDetector.Subscription) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    Text(item.merchant).font(.ui(.headline)).foregroundStyle(theme.ink).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(moneyText(item.amount)).font(.ui(.headline)).foregroundStyle(theme.ink).lineLimit(1).privacy(privateMode)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.merchant).font(.ui(.headline)).foregroundStyle(theme.ink)
                    Text(moneyText(item.amount)).font(.ui(.headline)).foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.6).privacy(privateMode)
                }
            }
            Text(trf("%@ · próximo cobro %@", tr(label(item.period)), item.nextDate.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(AppLanguage.current.locale))))
                .font(.ui(.subheadline)).foregroundStyle(theme.muted)
            if item.priceWentUp, let before = item.previousAmount {
                Label(trf("Subió de %@ a %@", moneyText(before), moneyText(item.amount)), systemImage: "arrow.up.right").font(.ui(.footnote, .semibold)).foregroundStyle(theme.warnText).privacy(privateMode)
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(18)
        .accessibilityElement(children: .combine)
    }

    private func label(_ period: SubscriptionDetector.Period) -> String {
        switch period { case .weekly: "Cada semana"; case .monthly: "Cada mes"; case .yearly: "Cada año" }
    }
}
