import SwiftUI

/// Ask questions about your own money. Rule-based answers run on every iPhone; Apple Intelligence, when present, handles free-form questions. Nothing leaves the phone.
struct ChatView: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @StateObject private var model = ChatModel()
    @State private var draft = ""
    @FocusState private var focused: Bool
    @AppStorage("cuadra.private") private var privateMode = false
    @AppStorage("cuadra.lock") private var lockOn = false

    private let prompts = Array(AskEngine.suggestedQuestions.prefix(6))

    private func snapshot() -> AskData { store.askData() }

    var body: some View {
        NavigationStack {
            Group {
                if PlusAccess.isUnlocked(.aiAssistant) {
                    conversation
                } else {
                    ScrollView { EmptyState(icon: "sparkles", title: "Pregunta a Cuadra", message: tr("Disponible con Plus.")).padding(.top, 40) }
                }
            }
            .background(AuroraBackground())
            .navigationTitle("Pregunta a Cuadra")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
                if !model.messages.isEmpty { ToolbarItem(placement: .primaryAction) { Button("Nueva conversación") { model.reset() } } }
            }
        }
        // The lock hides the app when it goes to the background; the conversation must not wait behind it.
        .onChange(of: phase) { _, new in if new == .background && lockOn { model.reset() } }
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if model.messages.isEmpty { emptyState }
                    ForEach(model.messages) { message in bubble(message).id(message.id) }
                    if model.busy { ProgressView().padding(.leading, 8).id("busy").accessibilityLabel("Buscando la respuesta") }
                }.padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: model.messages.count) { _, _ in
                guard let last = model.messages.last else { return }
                withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                if !last.fromUser && !privateMode { AccessibilityNotification.Announcement(last.text).post() }
            }
            .safeAreaInset(edge: .bottom) { inputBar }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "sparkles").font(.system(size: 26, weight: .semibold)).foregroundStyle(theme.accent)
                .frame(width: 60, height: 60).background(theme.raised).clipShape(Circle()).accessibilityHidden(true)
            Text("Pregunta sobre tus finanzas").font(.sora(size: 22)).foregroundStyle(theme.ink).fixedSize(horizontal: false, vertical: true)
            Text("Las respuestas se calculan en tu iPhone con tus datos. Nada sale del teléfono.").font(.ui(.subheadline)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
            if !ChatModel.isAvailable {
                Text("Funciona sin Apple Intelligence con preguntas básicas.").font(.ui(.footnote)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            Text("Prueba con").font(.ui(.footnote, .semibold)).foregroundStyle(theme.muted).padding(.top, 4)
            ForEach(prompts, id: \.self) { chip($0) }
        }.padding(.top, 8)
    }

    private func chip(_ prompt: String) -> some View {
        Button { ask(tr(prompt)) } label: {
            Text(tr(prompt)).font(.ui(.subheadline, .medium)).foregroundStyle(theme.ink).multilineTextAlignment(.leading)
                .padding(.horizontal, 14).padding(.vertical, 10).frame(minHeight: 44, alignment: .leading)
                .background(theme.surface, in: Capsule()).overlay(Capsule().stroke(theme.line, lineWidth: 0.75))
        }.buttonStyle(.plain)
    }

    private func bubble(_ message: ChatModel.Message) -> some View {
        VStack(alignment: message.fromUser ? .trailing : .leading, spacing: 8) {
            HStack {
                if message.fromUser { Spacer(minLength: 40) }
                Text(message.text).font(.ui(.subheadline)).foregroundStyle(message.fromUser ? Color.white : theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(message.fromUser ? theme.accent : theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(message.fromUser ? Color.clear : theme.line, lineWidth: 0.75))
                    .privacy(privateMode && !message.fromUser)
                    .textSelection(.enabled)
                    .accessibilityLabel(tr(message.fromUser ? "Tú" : "Cuadra") + ": " + message.text)
                if !message.fromUser { Spacer(minLength: 40) }
            }
            if let destination = message.destination { openButton(destination) }
            ForEach(message.suggestions, id: \.self) { chip($0) }
        }
    }

    private func openButton(_ destination: AskDestination) -> some View {
        Button {
            focused = false
            dismiss()
            // Let this sheet finish closing before the shell opens the next screen.
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 450_000_000)
                AskRouter.shared.pending = destination
            }
        } label: {
            Label(tr(destination.title), systemImage: "arrow.up.right").font(.ui(.footnote, .semibold)).foregroundStyle(theme.accent)
                .padding(.horizontal, 14).frame(minHeight: 44)
                .background(theme.surface, in: Capsule()).overlay(Capsule().stroke(theme.line, lineWidth: 0.75))
        }.buttonStyle(.plain)
    }

    private var inputBar: some View {
        GlassGroup(spacing: 10) {
            HStack(spacing: 10) {
                TextField("Escribe tu pregunta", text: $draft, axis: .vertical).lineLimit(1...4).focused($focused)
                    .padding(.horizontal, 16).frame(minHeight: 48)
                    .glass(Capsule())
                    .submitLabel(.send).onSubmit { ask(draft) }
                Button { ask(draft) } label: {
                    Image(systemName: "arrow.up").font(.system(size: 17, weight: .bold)).foregroundStyle(.white).frame(width: 48, height: 48)
                        .glass(Circle(), tint: theme.accent, interactive: true)
                }
                .buttonStyle(.plain).disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty || model.busy)
                .accessibilityLabel("Enviar")
            }
        }.padding(.horizontal, 16).padding(.vertical, 8)
    }

    private func ask(_ text: String) {
        let question = text
        draft = ""
        Task { await model.send(question) { snapshot() } }
    }
}
