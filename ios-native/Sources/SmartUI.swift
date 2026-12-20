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
