import SwiftUI

/// A change that can be taken back for a few seconds. Lives in memory only.
struct UndoState: Identifiable {
    let id = UUID()
    let message: String
    let undo: () async -> Void
}

/// Toast with a Deshacer button, pinned to the bottom of a screen.
struct UndoBar: View {
    let state: UndoState
    let finished: () -> Void
    @Environment(\.cuadraTheme) private var theme
    @State private var busy = false

    var body: some View {
        HStack(spacing: 12) {
            Text(state.message).font(.ui(.subheadline, .semibold)).foregroundStyle(.primary).lineLimit(2)
            Spacer(minLength: 8)
            Button {
                guard !busy else { return }
                busy = true
                Task { await state.undo(); finished() }
            } label: { Text("Deshacer").font(.ui(.subheadline, .bold)).foregroundStyle(theme.accent).frame(minWidth: 44, minHeight: 44) }
                .buttonStyle(.plain)
        }
        .padding(.horizontal, 16).padding(.vertical, 6)
        .glassCard(18)
        .padding(.horizontal, 16).padding(.bottom, 8)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .accessibilityElement(children: .contain)
        .task(id: state.id) {
            UIAccessibility.post(notification: .announcement, argument: state.message)
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            if !Task.isCancelled { finished() }
        }
    }
}

/// Up to two category guesses with where each came from.
struct GuessChips: View {
    let guesses: [Learner.Guess]
    let onPick: (String) -> Void

    private func caption(_ source: Learner.Source) -> String {
        switch source {
        case .rule: tr("Regla")
        case .learned: tr("Aprendido")
        case .history: tr("Historial")
        }
    }

    @ViewBuilder private var chips: some View {
        ForEach(guesses, id: \.category) { guess in
            SuggestionChip(category: guess.category, caption: caption(guess.source), detail: tr(guess.category), strong: guess.source != .history || guess.confidence >= 0.95, hint: tr("Usa esta categoría")) { onPick(guess.category) }
        }
    }

    var body: some View {
        if !guesses.isEmpty {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { chips; Spacer(minLength: 0) }
                VStack(alignment: .leading, spacing: 8) { chips }
            }
        }
    }
}

/// "Create a rule for X?" after the same correction twice. One tap creates it.
struct RuleOfferBanner: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme

    var body: some View {
        if let offer = store.ruleOffer {
            HStack(spacing: 8) {
                Button { Task { await store.acceptRuleOffer() } } label: {
                    Text(trf("¿Crear regla para %@?", offer.merchant)).font(.ui(.subheadline, .semibold)).foregroundStyle(.primary).lineLimit(2)
                        .padding(.horizontal, 14).frame(minHeight: 44)
                        .glass(Capsule(), tint: theme.accent.opacity(0.35), interactive: true)
                }
                .buttonStyle(.plain)
                .accessibilityHint(tr("Las próximas veces usará la categoría") + " " + tr(offer.category))
                Button("Ahora no") { store.ruleOffer = nil }.font(.ui(.subheadline)).frame(minHeight: 44)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
        }
    }
}
