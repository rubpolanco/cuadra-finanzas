import SwiftUI
import UniformTypeIdentifiers

/// Brings in a bank statement (CSV, OFX or QFX). Nothing is saved until the preview is confirmed.
struct ImportView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cuadra.private") private var privateMode = false
    @State private var account = ""
    @State private var flip = false
    @State private var text = UserDefaults.standard.bool(forKey: "cuadra.importSample") ? BankImport.sample : ""
    @State private var picking = false
    @State private var message: String?
    @State private var saving = false
    @State private var done: Int?

    private var accountLabels: [String] { store.accounts.isEmpty ? ["Efectivo"] : store.accounts.map { "\($0.institution) · \($0.name)" } }
    private var selected: String { account.isEmpty ? (accountLabels.first ?? "Efectivo") : account }
    private var currency: String { store.accounts.first { "\($0.institution) · \($0.name)" == selected }?.currency ?? Money.base }

    private var outcome: Result<Preview, BankImport.Failure>? {
        guard !text.isEmpty else { return nil }
        do {
            let parsed = try BankImport.parse(text, flipSigns: flip)
            let known = store.transactions.map { (date: $0.occurredOn, cents: $0.amountCents, merchant: $0.merchant) }
            let split = BankImport.removingKnown(parsed.rows, existing: known)
            return .success(Preview(parsed: parsed, fresh: split.fresh, duplicates: split.duplicates))
        } catch { return .failure(error as? BankImport.Failure ?? .empty) }
    }
    private func shown(_ iso: String) -> String {
        guard let date = Fmt.day.date(from: iso) else { return iso }
        return date.formatted(.dateTime.day().month(.abbreviated).year().locale(AppLanguage.current.locale))
    }
    private struct Preview { let parsed: BankImport.Parsed; let fresh: [BankImport.Row]; let duplicates: Int }

    var body: some View {
        Form {
            Section {
                Picker("Cuenta", selection: $account) { ForEach(accountLabels, id: \.self) { Text(tr($0)).tag($0) } }
                Toggle("Invertir signos", isOn: $flip)
                Button { picking = true } label: { Label(text.isEmpty ? "Elegir archivo" : "Elegir otro archivo", systemImage: "doc.badge.plus") }
            } header: { Text("Archivo del banco") } footer: { Text("Acepta CSV, OFX y QFX. Si tu banco muestra los gastos como positivos, activa Invertir signos.") }.listRowBackground(RowGlass())
            switch outcome {
            case .success(let preview): previewSections(preview)
            case .failure(let failure):
                Section { Text(failure == .noColumns ? "No encontramos las columnas de fecha y monto." : "El archivo está vacío.").foregroundStyle(theme.dangerText) }.listRowBackground(RowGlass())
            case nil: EmptyView()
            }
            if let message { Section { Text(message).foregroundStyle(theme.muted) }.listRowBackground(RowGlass()) }
        }
        .sheetBackdrop()
        .onAppear { if account.isEmpty { account = accountLabels.first ?? "Efectivo" } }
        .navigationTitle("Importar movimientos").navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.commaSeparatedText, .plainText, .data]) { result in load(result) }
        .alert("Importación lista", isPresented: Binding(get: { done != nil }, set: { if !$0 { done = nil; dismiss() } })) {
            Button("Deshacer", role: .destructive) {
                Task {
                    let removed = await store.undoLastImport()
                    done = nil
                    message = removed > 0 ? trf("Se deshicieron %lld movimientos.", removed) : tr("No pudimos deshacer la importación.")
                }
            }
            Button("Listo") { done = nil; dismiss() }
        } message: { Text(trf("Se agregaron %lld movimientos.", done ?? 0)) }
    }

    @ViewBuilder private func previewSections(_ preview: Preview) -> some View {
        Section {
            LabeledContent("Nuevos", value: "\(preview.fresh.count)")
            LabeledContent("Ya estaban", value: "\(preview.duplicates)")
            if preview.duplicates > 0 { Text("Los duplicados se omiten antes de guardar.").font(.ui(.caption)).foregroundStyle(theme.muted) }
            if preview.parsed.unreadable > 0 { LabeledContent("No se pudieron leer", value: "\(preview.parsed.unreadable)") }
            if let first = preview.fresh.map(\.date).min(), let last = preview.fresh.map(\.date).max() { LabeledContent("Fechas", value: first == last ? shown(first) : trf("%@ a %@", shown(first), shown(last))) }
            LabeledContent("Gastos", value: moneyText(Double(preview.fresh.filter { $0.cents < 0 }.reduce(0) { $0 - $1.cents }) / 100, currency: currency)).privacy(privateMode)
            LabeledContent("Ingresos", value: moneyText(Double(preview.fresh.filter { $0.cents > 0 }.reduce(0) { $0 + $1.cents }) / 100, currency: currency)).privacy(privateMode)
        } header: { Text("Vista previa") } footer: {
            Text(preview.parsed.truncated ? trf("Solo se leen los primeros %lld movimientos del archivo.", BankImport.maxRows) : tr("Los saldos de la cuenta no cambian: el estado de cuenta ya está reflejado en ellos."))
        }.listRowBackground(RowGlass())
        Section("Primeros movimientos") {
            ForEach(Array(preview.fresh.prefix(5).enumerated()), id: \.offset) { _, row in
                HStack {
                    VStack(alignment: .leading) { Text(row.merchant).lineLimit(2); Text(shown(row.date)).font(.ui(.caption)).foregroundStyle(theme.muted) }
                    Spacer(minLength: 8)
                    Text(moneyText(Double(row.cents) / 100, currency: currency)).monospacedDigit().foregroundStyle(row.cents < 0 ? theme.ink : theme.accent).privacy(privateMode)
                }
            }
        }.listRowBackground(RowGlass())
        Section {
            Button { Task { await save(preview.fresh) } } label: { Text(trf("Importar %lld movimientos", preview.fresh.count)).frame(maxWidth: .infinity) }
                .glassButton(prominent: true).tint(theme.accent).disabled(preview.fresh.isEmpty || saving)
        }.listRowBackground(Color.clear)
    }

    private func load(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), data.count <= 5_000_000 else { message = tr("No pudimos abrir el archivo."); return }
        text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) ?? ""
        message = text.isEmpty ? tr("No pudimos abrir el archivo.") : nil
    }

    private func save(_ rows: [BankImport.Row]) async {
        saving = true; defer { saving = false }
        let count = await store.importTransactions(rows, account: selected, currency: currency)
        if count > 0 { store.persist(); Haptics.success(); text = ""; done = count } else { Haptics.failure(); message = tr("No pudimos guardar los movimientos. Revisa tu conexión e inténtalo otra vez.") }
    }
}
