import SwiftUI

/// Home shortcut to the question box.
struct AskEntryCard: View {
    @Environment(\.cuadraTheme) private var theme
    @State private var show = false

    var body: some View {
        if PlusAccess.isUnlocked(.aiAssistant) {
            Button { show = true } label: {
                HStack(spacing: 14) {
                    Image(systemName: "sparkles").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 34, height: 34).background(theme.accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous)).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Pregunta a Cuadra").font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                        Text("¿Cuánto gasté este mes?").font(.ui(.caption)).foregroundStyle(theme.muted)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
                }
                .padding(16).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).glassCard(16)
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $show) { ChatView() }
        }
    }
}
