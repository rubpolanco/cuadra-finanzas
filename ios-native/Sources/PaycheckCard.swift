import SwiftUI

private func cardDateText(_ date: Date) -> String {
    date.formatted(.dateTime.day().month(.abbreviated).locale(AppLanguage.current.locale))
}

/// Home card: a paycheck arrived in the last 3 days, or one arrives within 3, and no plan is confirmed for it.
struct PaycheckCard: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @AppStorage("cuadra.private") private var privateMode = false
    @State private var show = false

    var body: some View {
        if store.isActive || store.isDemo, let check = store.paycheckForCard() {
            let title = check.expected ? trf("Tu pago llega el %@", cardDateText(check.date)) : tr("Llegó tu pago")
            let amount = moneyText(Double(check.cents) / 100)
            Button { show = true } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Image(systemName: "banknote.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(theme.incomeText)
                            .frame(width: 34, height: 34)
                            .background(theme.incomeText.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .accessibilityHidden(true)
                        Text("Tu próximo pago").font(.ui(.footnote, .semibold)).foregroundStyle(theme.muted)
                    }
                    Text(title).font(.ui(.headline)).foregroundStyle(theme.ink).fixedSize(horizontal: false, vertical: true)
                    if check.expected {
                        Label("Estimado", systemImage: "questionmark.circle")
                            .font(.ui(.caption, .semibold))
                            .foregroundStyle(theme.muted)
                    }
                    Text(amount).font(.sora(size: 26, .bold)).foregroundStyle(theme.ink).fixedSize(horizontal: false, vertical: true).privacy(privateMode)
                    Label("Planificar", systemImage: "chevron.right").labelStyle(TrailingIconLabel()).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.accent)
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Tu próximo pago"))
                .accessibilityValue(Text(privateMode ? title : "\(title), \(amount)"))
                .accessibilityHint(Text("Abre el plan de tu pago"))
            }
            .buttonStyle(.plain)
            .overlay(alignment: .topTrailing) {
                Menu {
                    Button("Ocultar este pago", systemImage: "eye.slash") { store.dismissPaycheckCard(on: check.date) }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.system(size: 17, weight: .semibold)).foregroundStyle(theme.muted).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Opciones del pago")
                .padding(6)
            }
            .sheet(isPresented: $show) { PaycheckPlanView() }
        }
    }
}

private struct TrailingIconLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) { configuration.title; configuration.icon.font(.footnote.weight(.semibold)) }
    }
}
