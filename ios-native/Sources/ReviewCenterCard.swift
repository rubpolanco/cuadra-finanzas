import SwiftUI

struct ReviewCenterSnapshot: Equatable {
    let transactionCount: Int
    let recurringCount: Int
    let unusualCount: Int
    var total: Int { transactionCount + recurringCount + unusualCount }

    @MainActor static func make(store: Store, now: Date = Date()) -> Self {
        let subscriptions = SubscriptionDetector.detect(store.transactions, now: now) { store.converted($0, from: $1) }
        let findings = RecurringReview.make(transactions: store.transactions, recurring: store.recurringItems, detected: subscriptions, now: now)
        let reviewed = RecurringReview.reviewed(uid: store.activeUid)
        return Self(transactionCount: store.transactions.filter { !$0.reviewed }.count,
                    recurringCount: findings.filter { !reviewed.contains($0.id) }.count,
                    unusualCount: UnusualSpending.recent(store.unusualOpen, now: now).count)
    }
}

struct ReviewCenterCard: View {
    let snapshot: ReviewCenterSnapshot
    let onOpen: () -> Void
    @Environment(\.cuadraTheme) private var theme

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Revisión pendiente", systemImage: "checklist")
                        .font(.ui(.headline))
                        .foregroundStyle(theme.ink)
                    Spacer()
                    Image(systemName: "chevron.right").font(.ui(.footnote, .semibold)).foregroundStyle(theme.muted).accessibilityHidden(true)
                }
                Text(trf("%lld elementos necesitan una decisión.", snapshot.total))
                    .font(.ui(.subheadline, .semibold))
                    .foregroundStyle(theme.ink)
                HStack(spacing: 14) {
                    reviewMetric("Movimientos", snapshot.transactionCount)
                    reviewMetric("Recurrentes", snapshot.recurringCount)
                    reviewMetric("Inusuales", snapshot.unusualCount)
                }
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading).noticeCard(16)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Abre la bandeja de revisión")
        }
        .buttonStyle(.plain)
    }

    private func reviewMetric(_ title: String, _ count: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(count)").font(.ui(.headline, .semibold)).monospacedDigit().foregroundStyle(count > 0 ? theme.warnText : theme.muted)
            Text(LocalizedStringKey(title)).font(.ui(.caption)).foregroundStyle(theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
