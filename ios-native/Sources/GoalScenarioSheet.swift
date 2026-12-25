import SwiftUI

struct GoalScenarioSheet: View {
    let goal: Goal
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var extra = ""
    @State private var incomeDrop = ""
    @State private var debtIncrease = ""

    private func cents(_ text: String) -> Int { max(0, Cents.from(Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0)) }
    private var result: GoalScenario.Result { GoalScenario.project(goal: goal, monthlyExtraCents: cents(extra), incomeDropCents: cents(incomeDrop), debtIncreaseCents: cents(debtIncrease)) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Prueba cambios sin modificar tu meta ni tus movimientos.").font(.ui(.subheadline)).foregroundStyle(theme.muted)
                }
                Section("Escenarios rápidos") {
                    HStack(spacing: 8) {
                        scenarioButton("+" + moneyText(300, currency: goal.currency), systemImage: "plus") {
                            extra = "300"; incomeDrop = ""; debtIncrease = ""
                        }
                        scenarioButton("−" + moneyText(300, currency: goal.currency), systemImage: "arrow.down") {
                            extra = ""; incomeDrop = "300"; debtIncrease = ""
                        }
                        scenarioButton("+" + moneyText(300, currency: goal.currency), systemImage: "creditcard") {
                            extra = ""; incomeDrop = ""; debtIncrease = "300"
                        }
                    }
                }
                Section("Cada mes") {
                    TextField("Aporte adicional", text: $extra).keyboardType(.decimalPad)
                    TextField("Baja de ingresos", text: $incomeDrop).keyboardType(.decimalPad)
                    TextField("Aumento de deuda", text: $debtIncrease).keyboardType(.decimalPad)
                }
                Section("Resultado") {
                    LabeledContent("Aporte mensual", value: moneyText(Double(result.monthlyCents) / 100, currency: goal.currency))
                    if let months = result.months, months > 0 {
                        LabeledContent("Tiempo estimado", value: trf("%lld meses", months))
                    }
                    if let finish = result.finish {
                        LabeledContent("Llegas a la meta", value: finish.formatted(.dateTime.month(.wide).year().locale(AppLanguage.current.locale)))
                    } else {
                        Text("Con estos cambios no hay un aporte mensual suficiente para proyectar una fecha.").font(.ui(.subheadline)).foregroundStyle(theme.warnText)
                    }
                }.listRowBackground(RowGlass())
            }
            .navigationTitle("Escenarios de meta")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
            .sheetBackdrop().dismissKeyboardOnScroll()
        }
    }

    private func scenarioButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.ui(.caption, .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 40)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel(title)
    }
}
