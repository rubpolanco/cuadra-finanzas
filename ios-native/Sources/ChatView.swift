import SwiftUI

/// Ask questions about your own money. Runs on the iPhone; needs Apple Intelligence.
struct ChatView: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = ChatModel()
    @State private var draft = ""
    @FocusState private var focused: Bool

    private let prompts = ["¿Cuánto gasté este mes?", "¿Cuánto tengo en mis cuentas?", "¿Qué pagos vienen pronto?", "¿Cómo va mi presupuesto?"]

    private func snapshot() -> ChatData {
        ChatData(transactions: store.transactions, accounts: store.accounts, budgets: store.budgets, recurring: store.recurringItems, debts: store.debts) { store.converted($0, from: $1) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if !ChatModel.isAvailable {
                    ScrollView { EmptyState(icon: "sparkles", title: "Asistente en tu iPhone", message: "Necesita Apple Intelligence. Actívalo en Ajustes de iOS en un iPhone compatible. Mientras tanto, los consejos de Inicio siguen funcionando.").padding(.top, 40) }
                } else {
                    conversation
                }
            }
            .background(AuroraBackground())
            .navigationTitle("Asistente")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
                if !model.messages.isEmpty { ToolbarItem(placement: .primaryAction) { Button("Nueva conversación") { model.reset() } } }
            }
        }
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if model.messages.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Pregunta sobre tus finanzas").font(.sora(size: 20)).foregroundStyle(theme.ink)
                            Text("Las respuestas se calculan en tu iPhone con tus datos. Nada sale del teléfono.").font(.ui(.subheadline)).foregroundStyle(theme.muted)
                            ForEach(prompts, id: \.self) { prompt in
                                Button { ask(tr(prompt)) } label: {
                                    Text(LocalizedStringKey(prompt)).font(.ui(.subheadline, .medium)).foregroundStyle(theme.ink)
                                        .padding(.horizontal, 14).frame(minHeight: 44, alignment: .leading)
                                        .background(theme.surface, in: Capsule()).overlay(Capsule().stroke(theme.line, lineWidth: 0.75))
                                }.buttonStyle(.plain)
                            }
                        }.padding(.top, 8)
                    }
                    ForEach(model.messages) { message in bubble(message).id(message.id) }
                    if model.busy { ProgressView().padding(.leading, 8).id("busy") }
                }.padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: model.messages.count) { _, _ in
                if let last = model.messages.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
            }
            .safeAreaInset(edge: .bottom) { inputBar }
        }
    }

    private func bubble(_ message: ChatModel.Message) -> some View {
        HStack {
            if message.fromUser { Spacer(minLength: 40) }
            Text(message.text).font(.ui(.subheadline)).foregroundStyle(message.fromUser ? Color.white : theme.ink)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(message.fromUser ? theme.accent : theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(message.fromUser ? Color.clear : theme.line, lineWidth: 0.75))
                .textSelection(.enabled)
            if !message.fromUser { Spacer(minLength: 40) }
        }
    }

    private var inputBar: some View {
        GlassEffectContainer(spacing: 10) {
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
