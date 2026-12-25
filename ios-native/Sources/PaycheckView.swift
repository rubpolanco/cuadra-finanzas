import SwiftUI
import Charts

private func payDateText(_ date: Date) -> String {
    date.formatted(.dateTime.day().month(.abbreviated).locale(AppLanguage.current.locale))
}

private func kindTitle(_ kind: PaycheckPlan.Kind) -> String {
    switch kind {
    case .bill: return "Pagos reservados"
    case .debt: return "Mínimos de deudas"
    case .envelope: return "Sobres"
    case .goal: return "Metas"
    case .unassigned: return "Sin asignar"
    }
}

private func kindIcon(_ kind: PaycheckPlan.Kind) -> String {
    switch kind {
    case .bill: return "calendar.badge.clock"
    case .debt: return "creditcard.fill"
    case .envelope: return "chart.pie.fill"
    case .goal: return "target"
    case .unassigned: return "circle.dashed"
    }
}

struct PaycheckPlanView: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cuadra.private") private var privateMode = false
    @State private var check: PaycheckPlan.Paycheck?
    @State private var output: PaycheckPlan.Output?
    @State private var amountText = ""
    @State private var edits: [String: String] = [:]
    @State private var showSettings = false
    @State private var editingIncome: RecurringItem?
    @State private var failure: PaycheckApplyResult?
    @State private var gate = SaveGate()

    private var paycheckCents: Int { BudgetMath.plannedCents(amountText) }
    private var planLines: [PaycheckPlan.Line] { (output?.lines ?? []).filter { $0.kind != .unassigned } }
    private func cents(_ line: PaycheckPlan.Line) -> Int { BudgetMath.plannedCents(edits[line.id] ?? "0") }
    private var assigned: Int { planLines.reduce(0) { $0 + cents($1) } }
    private var remaining: Int { PaycheckPlan.remainingCents(paycheckCents: paycheckCents, lineCents: planLines.map(cents)) }
    private var canConfirm: Bool { remaining >= 0 && assigned > 0 && !gate.busy }
    private var confirmed: PaycheckSettings.Confirmed? { check.flatMap { store.paycheck.confirmed[PaycheckSettings.key($0.date)] } }
    private func money(_ cents: Int) -> String { moneyText(Double(cents) / 100) }

    var body: some View {
        NavigationStack {
            Group {
                if let check, let output {
                    if let confirmed { scroll { confirmedContent(confirmed) } }
                    else { scroll { planContent(check, output) }.pinnedAction("Confirmar plan", enabled: canConfirm) { confirm() } }
                } else {
                    scroll { empty }
                }
            }
            .background(AuroraBackground())
            .navigationTitle("Plan de tu pago")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button { showSettings = true } label: { Image(systemName: "slider.horizontal.3") }.accessibilityLabel("Ajustes del plan") }
                ToolbarItem(placement: .topBarTrailing) { Button("Listo") { dismiss() } }
            }
            .sheet(isPresented: $showSettings) { PaycheckSettingsSheet() }
            .sheet(item: $editingIncome) { item in RecurringSheet(item: item) }
            .onAppear(perform: load)
            .onChange(of: amountText) { _, _ in rebuild() }
            .onChange(of: store.paycheck.priority) { _, _ in rebuild() }
            .onChange(of: store.paycheck.cadence) { _, _ in rebuild() }
            .onChange(of: store.paycheck.nextPayOverride) { _, _ in rebuild() }
            .onChange(of: store.paycheck.excludedGoals) { _, _ in rebuild() }
            .onChange(of: store.paycheck.excludedEnvelopes) { _, _ in rebuild() }
        }
    }

    private func scroll<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView { VStack(alignment: .leading, spacing: 16) { content() }.padding(16) }.dismissKeyboardOnScroll()
    }

    // MARK: State

    private func load() {
        let pick = store.paycheckPick()
        check = pick
        amountText = pick.map { QuickAmounts.text(Double($0.cents) / 100) } ?? ""
        rebuild()
    }

    private func rebuild() {
        guard let check else { output = nil; return }
        let out = store.paycheckOutput(for: check, cents: paycheckCents)
        output = out
        edits = Dictionary(out.lines.filter { $0.kind != .unassigned }.map { ($0.id, QuickAmounts.text(Double($0.cents) / 100)) }, uniquingKeysWith: { first, _ in first })
    }

    private func confirm() {
        guard let check, canConfirm else { return }
        let lines = planLines.map { PaycheckPlan.Line(id: $0.id, kind: $0.kind, targetId: $0.targetId, title: $0.title, needCents: $0.needCents, cents: cents($0), reason: $0.reason) }
        let next = store.paycheckNextDate(after: check.date)
        let total = paycheckCents
        failure = nil
        gate.run {
            let result = await store.confirmPaycheckPlan(payDate: check.date, nextPayDate: next, paycheckCents: total, lines: lines)
            if result == .applied { Haptics.success(); await PaycheckNotice.refresh(store: store) } else { Haptics.failure(); failure = result }
        }
    }

    // MARK: Plan

    @ViewBuilder private func planContent(_ check: PaycheckPlan.Paycheck, _ out: PaycheckPlan.Output) -> some View {
        let next = Calendar.current.date(byAdding: .day, value: 1, to: out.through) ?? out.through
        let note = check.expected
            ? trf("Llega el %@. El siguiente pago es el %@.", payDateText(check.date), payDateText(next))
            : trf("Llegó el %@. El siguiente pago es el %@.", payDateText(check.date), payDateText(next))
        AmountHero(title: "Monto de tu pago", text: $amountText, note: note, hideAmount: privateMode)
        if let source = store.paycheckRecurringSource(for: check) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "arrow.triangle.2.circlepath.circle.fill").foregroundStyle(theme.accent).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Este pago viene de un ingreso recurrente").font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink)
                    Text(source.name + " · " + moneyText(source.amount, currency: source.currency)).font(.ui(.caption)).foregroundStyle(theme.muted).privacy(privateMode)
                }
                Spacer(minLength: 8)
                Button("Editar") { editingIncome = source }.font(.ui(.subheadline, .semibold))
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading).noticeCard(14)
            .accessibilityElement(children: .contain)
        }
        remainingCard(out)
        if paycheckCents > 0 { chartCard }
        if !out.skipped.isEmpty {
            Text(trf("Sin tipo de cambio, no incluidos: %@.", out.skipped.joined(separator: ", "))).font(.ui(.footnote)).foregroundStyle(theme.warnText).fixedSize(horizontal: false, vertical: true)
        }
        if planLines.isEmpty {
            Text("No hay pagos, sobres ni metas que cubrir hasta tu siguiente pago.").font(.ui(.subheadline)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
        }
        ForEach(PaycheckPlan.normalized(store.paycheck.priority), id: \.self) { kind in
            let rows = planLines.filter { $0.kind == kind }
            if !rows.isEmpty { section(kind, rows) }
        }
        if let failure { Text(failureText(failure)).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.dangerText).fixedSize(horizontal: false, vertical: true) }
        Text("Confirmar sube los sobres y suma a las metas. Los pagos y las deudas quedan reservados, Cuadra no paga nada por ti.").font(.ui(.footnote)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
    }

    private func failureText(_ result: PaycheckApplyResult) -> String {
        switch result {
        case .alreadyConfirmed: return tr("Ya confirmaste el plan de este pago.")
        case .overAllocated: return tr("Los montos superan tu pago.")
        case .nothingToApply: return tr("No hay nada que aplicar.")
        default: return tr("No pudimos confirmar el plan. Inténtalo otra vez.")
        }
    }

    private func remainingCard(_ out: PaycheckPlan.Output) -> some View {
        let over = remaining < 0
        let tint = over ? theme.dangerText : (remaining == 0 ? theme.incomeText : theme.ink)
        let state = over ? tr("Te pasas del pago") : (remaining == 0 ? tr("Todo asignado") : tr("Sin asignar"))
        let icon = over ? "exclamationmark.triangle.fill" : (remaining == 0 ? "checkmark.circle.fill" : "circle.dashed")
        let short = out.shortfallCents
        return VStack(alignment: .leading, spacing: 6) {
            Text("Por asignar").font(.ui(.caption)).foregroundStyle(theme.muted)
            Text((over ? "−" : "") + money(abs(remaining))).font(.sora(size: 30, .bold)).foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.5).privacy(privateMode)
            Label(state, systemImage: icon).font(.ui(.subheadline, .semibold)).foregroundStyle(tint)
            if short > 0 {
                Label(trf("Tu pago no cubre todo, faltan %@", money(short)), systemImage: "exclamationmark.circle.fill").font(.ui(.footnote, .semibold)).foregroundStyle(theme.warnText).fixedSize(horizontal: false, vertical: true).privacy(privateMode)
            }
            if out.balanceCents != 0 {
                Text(trf("Saldo disponible hoy: %@", money(out.balanceCents))).font(.ui(.footnote)).foregroundStyle(theme.muted).privacy(privateMode)
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Por asignar"))
        .accessibilityValue(Text(privateMode ? state : "\(over ? tr("Te pasas por") : "") \(money(abs(remaining))), \(state)"))
    }

    private struct Segment: Identifiable { let kind: PaycheckPlan.Kind; let cents: Int; var id: PaycheckPlan.Kind { kind } }

    private var segments: [Segment] {
        var out = PaycheckPlan.defaultPriority.map { kind in Segment(kind: kind, cents: planLines.filter { $0.kind == kind }.reduce(0) { $0 + cents($1) }) }
        out.append(Segment(kind: .unassigned, cents: max(0, remaining)))
        return out.filter { $0.cents > 0 }
    }

    private func color(_ kind: PaycheckPlan.Kind) -> Color {
        switch kind {
        case .bill: return theme.orange
        case .debt: return theme.dangerText
        case .envelope: return theme.accent
        case .goal: return theme.incomeText
        case .unassigned: return theme.muted
        }
    }

    private var chartCard: some View {
        let parts = segments
        let summary = parts.map { "\(tr(kindTitle($0.kind))) \(money($0.cents))" }.joined(separator: ", ")
        return VStack(alignment: .leading, spacing: 12) {
            Text("Cómo se reparte").font(.ui(.headline)).foregroundStyle(theme.ink)
            Chart(parts) { part in
                BarMark(x: .value("Monto", part.cents), y: .value("Pago", "pago"))
                    .foregroundStyle(by: .value("Tipo", tr(kindTitle(part.kind))))
            }
            .chartForegroundStyleScale(domain: parts.map { tr(kindTitle($0.kind)) }, range: parts.map { color($0.kind) })
            .chartXScale(domain: 0...max(1, max(paycheckCents, assigned)))
            .chartLegend(.hidden).chartXAxis(.hidden).chartYAxis(.hidden)
            .frame(height: 30)
            .accessibilityHidden(true)
            // The same numbers as text, with an icon per kind, so no meaning rests on color.
            ForEach(parts) { part in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: kindIcon(part.kind)).foregroundStyle(color(part.kind)).frame(width: 22).accessibilityHidden(true)
                    Text(LocalizedStringKey(kindTitle(part.kind))).font(.ui(.subheadline)).foregroundStyle(theme.ink)
                    Spacer(minLength: 8)
                    Text(money(part.cents)).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(theme.ink).fixedSize(horizontal: false, vertical: true).privacy(privateMode)
                }
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Cómo se reparte"))
        .accessibilityValue(Text(privateMode ? tr("Montos ocultos") : summary))
    }

    private func section(_ kind: PaycheckPlan.Kind, _ rows: [PaycheckPlan.Line]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: kindIcon(kind)).foregroundStyle(color(kind)).accessibilityHidden(true)
                Text(LocalizedStringKey(kindTitle(kind))).font(.ui(.headline)).foregroundStyle(theme.ink)
                if kind == .bill || kind == .debt {
                    Text("Reservado").font(.ui(.caption, .semibold)).foregroundStyle(theme.muted).padding(.horizontal, 8).padding(.vertical, 2).background(theme.raised, in: Capsule())
                }
            }.padding(14).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            ForEach(rows) { row in
                Divider().overlay(theme.line).padding(.horizontal, 14)
                lineRow(row)
            }
        }.glassCard(16)
    }

    private func reasonText(_ line: PaycheckPlan.Line) -> String {
        switch line.reason {
        case .billDue(let date): return trf("Vence el %@", payDateText(date))
        case .debtMinimumDue(let date): return trf("Mínimo de la deuda, vence el %@", payDateText(date))
        case .cardPaymentDue(let date): return trf("Pago de tarjeta, vence el %@", payDateText(date))
        case .envelopePeriod(let planned, let left, let days): return trf("Plan del mes %@, quedan %@ para %lld días", money(planned), money(max(0, left)), days)
        case .goalShare(let monthly, let days): return trf("Aporte mensual %@, la parte de %lld días", money(monthly), days)
        case .remainder: return tr("Lo que sobra después de tus prioridades")
        }
    }

    private func lineRow(_ line: PaycheckPlan.Line) -> some View {
        let binding = Binding(get: { edits[line.id] ?? "" }, set: { edits[line.id] = $0 })
        let now = cents(line)
        let short = max(0, line.needCents - now)
        let title = line.kind == .envelope ? tr(line.title) : line.title
        let text = VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink).fixedSize(horizontal: false, vertical: true)
            Text(reasonText(line)).font(.ui(.caption)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
            if short > 0 {
                Label(trf("Faltan %@", money(short)), systemImage: "exclamationmark.circle.fill").font(.ui(.caption, .semibold)).foregroundStyle(theme.warnText).fixedSize(horizontal: false, vertical: true).privacy(privateMode)
            }
        }
        let field = HStack(spacing: 4) {
            Text(currencySymbol(Money.base)).font(.ui(.subheadline)).foregroundStyle(theme.muted).accessibilityHidden(true)
            TextField("0", text: binding).keyboardType(.decimalPad).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(theme.ink)
                .multilineTextAlignment(.trailing).frame(minWidth: 80, maxWidth: 140)
                .accessibilityLabel(Text(title)).accessibilityValue(Text("\(edits[line.id] ?? "0") \(Money.base)"))
        }
        .padding(.horizontal, 10).frame(minHeight: 44).background(theme.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .privacy(privateMode)
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 12) { text; Spacer(minLength: 8); field }
            VStack(alignment: .leading, spacing: 8) { text; field }
        }.padding(14)
    }

    // MARK: Confirmed

    @ViewBuilder private func confirmedContent(_ done: PaycheckSettings.Confirmed) -> some View {
        let tops = done.envelopeCents.values.reduce(0, +)
        VStack(alignment: .leading, spacing: 10) {
            Label("Plan confirmado", systemImage: "checkmark.circle.fill").font(.ui(.headline)).foregroundStyle(theme.incomeText)
            confirmedRow("Pago", money(done.paycheckCents))
            if tops > 0 { confirmedRow("Subiste los sobres en", money(tops)) }
            if !done.goalCents.isEmpty { confirmedRow("Metas con aporte", "\(done.goalCents.count)") }
            if done.reservedCents > 0 { confirmedRow("Reservado para pagos y deudas", money(done.reservedCents)) }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glassCard(16)
        .accessibilityElement(children: .contain)
        Text("Los pagos reservados aparecen en las notas de tu flujo de caja. Cuadra no paga nada por ti.").font(.ui(.footnote)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
        let undo = store.paycheckUndoState()
        if undo == .available {
            Button { Task { await store.undoPaycheckPlan() } } label: {
                Text("Deshacer plan").font(.ui(.headline)).frame(maxWidth: .infinity, minHeight: 48)
            }.glassButton()
            Text("Baja los sobres a como estaban.").font(.ui(.footnote)).foregroundStyle(theme.muted)
        } else if let why = undoReason(undo) {
            Text(why).font(.ui(.footnote)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func undoReason(_ state: PaycheckUndo) -> String? {
        switch state {
        case .hasGoalContributions: return tr("Este plan incluye aportes a metas, que no se pueden deshacer desde aquí.")
        case .otherMonth: return tr("El presupuesto de ese mes ya cambió, así que este plan no se puede deshacer.")
        case .envelopeChanged: return tr("Cambiaste los sobres después de confirmar, así que este plan no se puede deshacer.")
        case .available, .noPlan: return nil
        }
    }

    private func confirmedRow(_ label: String, _ value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) { Text(LocalizedStringKey(label)); Spacer(minLength: 8); Text(value).monospacedDigit().privacy(privateMode) }
            VStack(alignment: .leading, spacing: 2) { Text(LocalizedStringKey(label)); Text(value).monospacedDigit().privacy(privateMode) }
        }.font(.ui(.subheadline)).foregroundStyle(theme.ink)
    }

    // MARK: Empty

    private var empty: some View {
        VStack(spacing: 16) {
            EmptyState(icon: "banknote", title: "Aún no sé cuándo cobras", message: "Agrega tu sueldo como ingreso recurrente en Recurrentes, con su monto y su fecha, y Cuadra planifica cada pago. También puedes registrar el ingreso cuando llegue.")
            Button { showSettings = true } label: { Text("Ajustes del plan").font(.ui(.headline)).frame(maxWidth: .infinity, minHeight: 48) }.glassButton()
        }
    }
}

/// Cadence, next pay date, priorities, exclusions and the payday note.
struct PaycheckSettingsSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    private static let cadences: [PaycheckPlan.Cadence?] = [nil, .weekly, .biweekly, .semimonthly, .monthly]

    private func cadenceTitle(_ cadence: PaycheckPlan.Cadence?) -> String {
        switch cadence {
        case nil: return "Automática"
        case .weekly: return "Cada semana"
        case .biweekly: return "Cada dos semanas"
        case .semimonthly: return "El 15 y el último día"
        case .monthly: return "Una vez al mes"
        }
    }

    private var overrideDate: Binding<Date> {
        Binding(get: { store.paycheck.nextPayOverride.flatMap { Fmt.day.date(from: $0) } ?? Date() },
                set: { date in store.updatePaycheck { $0.nextPayOverride = Fmt.day.string(from: date) } })
    }

    private func move(_ kind: PaycheckPlan.Kind, by step: Int) {
        store.updatePaycheck { settings in
            var order = PaycheckPlan.normalized(settings.priority)
            guard let from = order.firstIndex(of: kind), (0..<order.count).contains(from + step) else { return }
            order.swapAt(from, from + step)
            settings.priority = order
        }
    }

    private func included(_ id: String, goal: Bool) -> Binding<Bool> {
        Binding(get: { !(goal ? store.paycheck.excludedGoals : store.paycheck.excludedEnvelopes).contains(id) },
                set: { on in store.updatePaycheck { s in
                    if goal { s.excludedGoals.removeAll { $0 == id }; if !on { s.excludedGoals.append(id) } }
                    else { s.excludedEnvelopes.removeAll { $0 == id }; if !on { s.excludedEnvelopes.append(id) } }
                } })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Frecuencia", selection: Binding(get: { store.paycheck.cadence }, set: { value in store.updatePaycheck { $0.cadence = value } })) {
                        ForEach(Self.cadences, id: \.self) { Text(LocalizedStringKey(cadenceTitle($0))).tag($0) }
                    }
                } header: { Text("Cada cuánto cobras") } footer: { Text("Automática usa tu ingreso recurrente más grande.") }.listRowBackground(RowGlass())
                Section {
                    Toggle("Fijar la fecha", isOn: Binding(get: { store.paycheck.nextPayOverride != nil }, set: { on in store.updatePaycheck { $0.nextPayOverride = on ? Fmt.day.string(from: Date()) : nil } }))
                    if store.paycheck.nextPayOverride != nil { DatePicker("Próximo pago", selection: overrideDate, displayedComponents: .date) }
                } header: { Text("Próximo pago") }.listRowBackground(RowGlass())
                Section {
                    ForEach(PaycheckPlan.normalized(store.paycheck.priority), id: \.self) { kind in
                        HStack {
                            Image(systemName: kindIcon(kind)).foregroundStyle(theme.accent).accessibilityHidden(true)
                            Text(LocalizedStringKey(kindTitle(kind))).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            Button { move(kind, by: -1) } label: { Image(systemName: "arrow.up").frame(minWidth: 44, minHeight: 44) }.buttonStyle(.borderless).accessibilityLabel(Text(trf("Subir %@", tr(kindTitle(kind)))))
                            Button { move(kind, by: 1) } label: { Image(systemName: "arrow.down").frame(minWidth: 44, minHeight: 44) }.buttonStyle(.borderless).accessibilityLabel(Text(trf("Bajar %@", tr(kindTitle(kind)))))
                        }
                    }
                } header: { Text("Prioridades") } footer: { Text("El pago cubre primero lo de arriba. Lo que sobra queda sin asignar.") }.listRowBackground(RowGlass())
                if !store.budgets.isEmpty {
                    Section {
                        ForEach(store.budgets.map(\.category).sorted(), id: \.self) { Toggle(tr($0), isOn: included($0, goal: false)) }
                    } header: { Text("Sobres incluidos") }.listRowBackground(RowGlass())
                }
                if !store.goals.isEmpty {
                    Section {
                        ForEach(store.goals) { goal in if let id = goal.id { Toggle(goal.name, isOn: included(id, goal: true)) } }
                    } header: { Text("Metas incluidas") }.listRowBackground(RowGlass())
                }
                Section {
                    Toggle("Avisarme cuando llegue mi pago", isOn: Binding(get: { store.paycheck.notify }, set: { on in
                        store.updatePaycheck { $0.notify = on }
                        Task { await PaycheckNotice.toggle(on, store: store) }
                    }))
                } footer: { Text("El aviso no muestra montos.") }.listRowBackground(RowGlass())
            }
            .sheetBackdrop()
            .navigationTitle("Ajustes del plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
        }
    }
}
