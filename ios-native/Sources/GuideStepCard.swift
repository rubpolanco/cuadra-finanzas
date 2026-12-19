import SwiftUI

/// A numbered setup step: title, explanation and an optional action button.
struct GuideStepCard<Action: View>: View {
    let number: Int
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    @ViewBuilder var action: Action
    @Environment(\.cuadraTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(number)").font(.sora(size: 15, .semibold)).foregroundStyle(.white).frame(width: 28, height: 28).background(theme.accent, in: Circle()).accessibilityHidden(true)
                Text(title).font(.ui(.headline)).foregroundStyle(theme.ink)
            }
            Text(detail).font(.ui(.subheadline)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
            action.buttonStyle(.glass).frame(minHeight: 44)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(18)
        .accessibilityElement(children: .contain)
    }
}
