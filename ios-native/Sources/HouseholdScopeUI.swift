import SwiftUI

/// Todo, Personal, Pareja, Compartido as chips. The selected one carries the selected trait and a solid fill; the text always names it.
struct ScopeFilterBar: View {
    @Binding var selection: Scope?
    @Environment(\.cuadraTheme) private var theme

    var body: some View {
        let chips = GlassGroup(spacing: 8) {
            HStack(spacing: 8) {
                chip("Todo", scope: nil)
                ForEach(Scope.allCases) { chip($0.title, scope: $0) }
            }
        }
        ViewThatFits(in: .horizontal) {
            chips
            ScrollView(.horizontal, showsIndicators: false) { chips }.scrollClipDisabled()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sensoryFeedback(.selection, trigger: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Filtrar por etiqueta")
    }

    private func chip(_ title: String, scope: Scope?) -> some View {
        let selected = selection == scope
        let fill = theme.isDark ? theme.accent.opacity(0.45) : theme.accent
        return Button { selection = scope } label: {
            Text(LocalizedStringKey(title)).font(.ui(.subheadline, .semibold))
                .foregroundStyle(selected && !theme.isDark ? Color.white : Color.primary).padding(.horizontal, 16).frame(minHeight: 44)
                .glass(Capsule(), tint: selected ? fill : nil, interactive: true, solid: selected ? fill : nil)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Picker for the label of an account or a transaction, with the plain statement of who sees it. `inherit` adds "Igual que la cuenta" for transactions.
struct ScopePickerSection: View {
    @Binding var selection: Scope?
    var inherit: String? = nil

    var body: some View {
        Section {
            Picker("Etiqueta", selection: $selection) {
                if let inherit { Text(LocalizedStringKey(inherit)).tag(Scope?.none) }
                ForEach(Scope.allCases) { Text(LocalizedStringKey($0.title)).tag(Scope?.some($0)) }
            }
        } footer: {
            Text("Las etiquetas se quedan en este dispositivo. Tu pareja nunca ve tus datos personales.")
        }
        .listRowBackground(RowGlass())
    }
}
