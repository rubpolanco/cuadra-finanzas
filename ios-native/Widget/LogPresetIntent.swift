import AppIntents
import WidgetKit

/// Logs a preset expense from the widget without opening the app. It only appends to the shared hand-off list;
/// Cuadra turns the list into transactions the next time it is active.
struct LogPresetIntent: AppIntent {
    static let title: LocalizedStringResource = "Anotar gasto"
    static let openAppWhenRun = false

    @Parameter(title: "Comercio") var merchant: String
    @Parameter(title: "Monto") var cents: Int
    @Parameter(title: "Categoría") var category: String
    @Parameter(title: "Moneda") var currency: String

    init() {}
    init(preset: QuickPreset) {
        merchant = preset.merchant; cents = preset.cents; category = preset.category; currency = preset.currency
    }

    func perform() async throws -> some IntentResult {
        guard cents > 0, let defaults = WidgetSnapshot.groupDefaults else { return .result() }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        PendingExpenses.append(PendingExpense(id: UUID().uuidString, merchant: merchant, cents: cents, category: category, currency: currency, date: formatter.string(from: Date())), to: defaults)
        WidgetCenter.shared.reloadTimelines(ofKind: "CuadraPresets")
        return .result()
    }
}
