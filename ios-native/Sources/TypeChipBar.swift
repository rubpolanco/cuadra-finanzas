import SwiftUI

/// Gasto / Ingreso switch as glass chips. Pin it above a Form with `safeAreaInset`: glass inside a Form row draws a grey band.
struct TypeChipBar: View {
    @Binding var isIncome: Bool
    @Environment(\.cuadraTheme) private var theme

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) { chip("Gasto", income: false); chip("Ingreso", income: true); Spacer(minLength: 0) }
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .sensoryFeedback(.selection, trigger: isIncome)
    }

    private func chip(_ title: String, income: Bool) -> some View {
        Button { isIncome = income } label: {
            Text(LocalizedStringKey(title)).font(.ui(.subheadline, .semibold)).foregroundStyle(.primary).padding(.horizontal, 20).frame(minHeight: 44)
                .glass(Capsule(), tint: isIncome == income ? theme.accent.opacity(0.35) : nil, interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isIncome == income ? .isSelected : [])
    }
}
