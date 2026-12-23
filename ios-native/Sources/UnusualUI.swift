import SwiftUI

/// Shared tone for a finding: color plus an icon and a word, never color alone.
private func tone(_ severity: UnusualSpending.Severity, _ theme: CuadraTheme) -> Color {
    switch severity { case .high: return theme.warnText; case .medium: return theme.accent; case .low: return theme.muted }
}

/// Home card: open findings of the last 14 days, three at most.
struct UnusualCard: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @AppStorage("cuadra.private") private var privateMode = false
    @State private var show = false

    var body: some View {
        let list = UnusualSpending.recent(store.unusualOpen, now: Date())
        Group {
            if !list.isEmpty {
                Button { show = true } label: {
                    VStack(alignment: .leading, spacing: 12) {
                        header(count: list.count)
                        ForEach(list.prefix(3)) { row($0) }
                    }
                    .padding(18).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
                }
                .buttonStyle(.plain)
                .accessibilityHint(tr("Abre la lista de cargos inusuales"))
            }
        }
        .sheet(isPresented: $show) { UnusualView() }
    }

    @ViewBuilder private func header(count: Int) -> some View {
        let identity = HStack(spacing: 10) {
            Image(systemName: "exclamationmark.magnifyingglass")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.warnText)
                .frame(width: 34, height: 34)
                .background(theme.warnText.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)
            Text("Cargos inusuales").font(.ui(.headline)).foregroundStyle(theme.ink)
        }
        let countBadge = Text("\(count)")
            .font(.ui(.caption, .bold)).monospacedDigit()
            .foregroundStyle(theme.warnText)
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(theme.warnText.opacity(0.12), in: Capsule())
            .accessibilityHidden(true)
        ViewThatFits(in: .horizontal) {
            HStack {
                identity
                Spacer(minLength: 6)
                countBadge
                Text("Ver todos").font(.ui(.footnote, .semibold)).foregroundStyle(theme.accent)
                Image(systemName: "chevron.right").font(.ui(.footnote, .semibold)).foregroundStyle(theme.muted).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack { identity; Spacer(minLength: 6); countBadge }
                HStack(spacing: 4) {
                    Text("Ver todos").font(.ui(.footnote, .semibold)).foregroundStyle(theme.accent)
                    Image(systemName: "chevron.right").font(.ui(.footnote, .semibold)).foregroundStyle(theme.muted).accessibilityHidden(true)
                }
            }
        }
    }

    private func row(_ f: UnusualSpending.Finding) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: UnusualCopy.icon(f.kind)).font(.system(size: 15, weight: .semibold)).foregroundStyle(tone(f.severity, theme))
                .frame(width: 34, height: 34).background(tone(f.severity, theme).opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(UnusualCopy.kindTitle(f.kind)).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        Text(f.merchant).lineLimit(1)
                        Text(UnusualCopy.money(f.reason.amountCents)).monospacedDigit().privacy(privateMode)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.merchant)
                        Text(UnusualCopy.money(f.reason.amountCents)).monospacedDigit().privacy(privateMode)
                    }
                }
                .font(.ui(.caption)).foregroundStyle(theme.muted)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(privateMode ? "\(UnusualCopy.kindTitle(f.kind)), \(f.merchant)" : "\(UnusualCopy.kindTitle(f.kind)), \(f.merchant), \(UnusualCopy.money(f.reason.amountCents))")
    }
}

/// Full list with the actions for each finding.
struct UnusualView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cuadra.private") private var privateMode = false
    @State private var viewing: Tx?
    @State private var deleting: UnusualSpending.Finding?
    private let gate = SaveGate()

    private var findings: [UnusualSpending.Finding] { store.unusualOpen }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if findings.isEmpty {
                        EmptyState(icon: "checkmark.seal.fill", title: "Sin cargos inusuales", message: "Cuadra te avisa cuando un cargo se sale de lo habitual.")
                    }
                    ForEach(findings) { card($0) }
                }
                .padding(16)
            }
            .background(AuroraBackground())
            .navigationTitle("Cargos inusuales")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { NavigationLink { UnusualSettingsView() } label: { Image(systemName: "slider.horizontal.3") }.accessibilityLabel("Ajustes de cargos inusuales") }
                ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } }
            }
            .task { await store.refreshUnusual() }
            .sheet(item: $viewing) { tx in EditTransactionSheet(tx: tx) }
            .confirmationDialog("¿Eliminar el cargo duplicado?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { finding in
                Button("Eliminar duplicado", role: .destructive) { remove(finding) }
                Button("Cancelar", role: .cancel) {}
            } message: { _ in Text("Se elimina el cargo más reciente y su recibo, si tiene uno. No se puede deshacer.") }
        }
    }

    private func transaction(_ id: String?) -> Tx? { id.flatMap { id in store.transactions.first { $0.id == id } } }

    private func remove(_ finding: UnusualSpending.Finding) {
        guard let tx = transaction(finding.txIds.last) else { return }
        gate.run { await store.deleteTransaction(tx); await UnusualNotice.cancel(findingIds: [finding.id]) }
    }

    private func card(_ f: UnusualSpending.Finding) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(UnusualCopy.severityLabel(f.severity), systemImage: UnusualCopy.icon(f.kind)).font(.ui(.footnote, .semibold)).foregroundStyle(tone(f.severity, theme))
            Text(UnusualCopy.kindTitle(f.kind)).font(.ui(.headline)).foregroundStyle(theme.ink)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    Text(f.merchant).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(UnusualCopy.money(f.reason.amountCents)).monospacedDigit().privacy(privateMode)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(f.merchant)
                    Text(UnusualCopy.money(f.reason.amountCents)).monospacedDigit().privacy(privateMode)
                }
            }
            .font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
            Text(UnusualCopy.dateText(f.date)).font(.ui(.caption)).foregroundStyle(theme.muted)
            Text(UnusualCopy.sentence(f)).font(.ui(.subheadline)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true).privacy(privateMode)
            actions(f)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(18)
    }

    @ViewBuilder private func actions(_ f: UnusualSpending.Finding) -> some View {
        let normal = Button("Es normal") { store.silenceUnusual(f.kind, merchant: f.merchant); Task { await UnusualNotice.cancel(findingIds: [f.id]) } }
        let dismissIt = Button("Descartar") { store.dismissUnusual(f.id); Task { await UnusualNotice.cancel(findingIds: [f.id]) } }
        let view = Button("Ver movimiento") { viewing = transaction(f.txIds.last) }
        let delete = Button("Eliminar duplicado", role: .destructive) { deleting = f }
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { normal.glassButton(); dismissIt.glassButton(); view.glassButton(); if f.kind == .duplicate { delete.glassButton() } }
            VStack(alignment: .leading, spacing: 8) { normal.glassButton(); dismissIt.glassButton(); view.glassButton(); if f.kind == .duplicate { delete.glassButton() } }
        }
        .font(.ui(.subheadline, .semibold)).frame(minHeight: 44)
    }
}

/// Which findings to look for, how strict, and the optional note.
struct UnusualSettingsView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.cuadraTheme) private var theme

    var body: some View {
        List {
            Section("Qué revisar") {
                ForEach(UnusualSpending.Kind.allCases, id: \.self) { kind in
                    Toggle(UnusualCopy.kindName(kind), isOn: Binding(get: { store.unusual.enabled(kind) }, set: { on in store.updateUnusual { $0.setEnabled(on, kind) } }))
                }
            }.listRowBackground(RowGlass())
            Section {
                Picker("Sensibilidad", selection: Binding(get: { store.unusual.sensitivity }, set: { s in store.updateUnusual { $0.sensitivity = s } })) {
                    Text("Normal").tag(UnusualState.Sensitivity.normal)
                    Text("Menos avisos").tag(UnusualState.Sensitivity.fewer)
                }.pickerStyle(.segmented)
            } header: { Text("Sensibilidad") } footer: { Text("Menos avisos solo marca los cargos que se alejan mucho de lo habitual.") }
                .listRowBackground(RowGlass())
            Section {
                Toggle("Avisar con una notificación", isOn: Binding(get: { store.unusual.notify }, set: { on in Task { await UnusualNotice.toggle(on, store: store) } }))
            } footer: { Text("Como máximo una al día. Con Ocultar montos activo, la notificación no muestra importes.") }
                .listRowBackground(RowGlass())
            Section {
                Button("Volver a avisar de todo") { store.updateUnusual { $0.resetSuppressed() } }.disabled(store.unusual.dismissed.isEmpty && store.unusual.silenced.isEmpty)
            } footer: { Text("Recupera los cargos descartados y los comercios marcados como normales.") }
                .listRowBackground(RowGlass())
        }
        .scrollContentBackground(.hidden)
        .background(AuroraBackground())
        .navigationTitle("Cargos inusuales")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Row for the Settings notifications section.
struct UnusualSettingsLink: View {
    @Environment(\.cuadraTheme) private var theme
    var body: some View {
        NavigationLink { UnusualSettingsView() } label: {
            Label("Cargos inusuales", systemImage: "exclamationmark.magnifyingglass").labelStyle(.tile(theme.warnText))
        }
    }
}

/// Keeps the cached findings current: refreshes when transactions or the choices change. Applied once, on Home.
private struct UnusualRefresh: ViewModifier {
    @EnvironmentObject var store: Store
    private struct Key: Equatable { let count: Int; let sum: Int; let first: String?; let state: UnusualState; let recurring: Int }
    private var key: Key { Key(count: store.transactions.count, sum: store.transactions.reduce(0) { $0 &+ $1.amountCents }, first: store.transactions.first?.id, state: store.unusual, recurring: store.recurringItems.count) }
    func body(content: Content) -> some View { content.task(id: key) { await store.refreshUnusual() } }
}
extension View { func unusualRefresh() -> some View { modifier(UnusualRefresh()) } }
