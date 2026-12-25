import SwiftUI

/// Charges that repeat every week, month or year, with what they cost per month.
struct SubscriptionsView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cuadra.private") private var privateMode = false
    @State private var reviewed = Set<String>()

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
                        reviewQueue(items)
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
            .onAppear { reviewed = RecurringReview.reviewed(uid: store.activeUid) }
        }
    }

    private func reviewQueue(_ items: [SubscriptionDetector.Subscription]) -> some View {
        let findings = RecurringReview.make(transactions: store.transactions, recurring: store.recurringItems, detected: items).filter { !reviewed.contains($0.id) }
        return Group {
            if !findings.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Revisar recurrentes").font(.ui(.headline)).foregroundStyle(theme.ink)
                        Spacer(minLength: 8)
                        Button("Revisado") {
                            reviewed.formUnion(findings.map(\.id))
                            RecurringReview.saveReviewed(reviewed, uid: store.activeUid)
                        }
                        .font(.ui(.caption, .semibold))
                        .foregroundStyle(theme.accent)
                        .frame(minHeight: 44)
                        .accessibilityLabel("Marcar todos como revisados")
                    }
                    Text("Cuadra no cambia tus datos sin que lo confirmes.").font(.ui(.caption)).foregroundStyle(theme.muted)
                    ForEach(findings) { finding in
                        HStack(spacing: 10) {
                            Image(systemName: finding.icon).foregroundStyle(theme.orange).frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) { Text(finding.title).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink); Text(LocalizedStringKey(finding.detail)).font(.ui(.caption)).foregroundStyle(theme.muted) }
                            Spacer()
                            Button("Revisado") {
                                reviewed.insert(finding.id)
                                RecurringReview.saveReviewed(reviewed, uid: store.activeUid)
                            }.font(.ui(.caption, .semibold)).foregroundStyle(theme.accent).buttonStyle(.plain)
                        }.frame(minHeight: 44)
                    }
                }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(theme.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(theme.line, lineWidth: 0.75))
            }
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
