import AppIntents
import SwiftUI
import UIKit

/// Hands a "new entry" request from Shortcuts, Siri or Back Tap to the screen that shows the add sheet.
@MainActor
final class QuickAddRouter: ObservableObject {
    static let shared = QuickAddRouter()
    /// nil: nothing waiting. false: new expense. true: new income.
    @Published var pendingIncome: Bool?
    func request(income: Bool) { pendingIncome = income }
}

/// Long-press actions on the app icon.
enum QuickActions {
    static let expenseType = "com.techconnectdr.cuadra.expense"
    static let incomeType = "com.techconnectdr.cuadra.income"
    /// nil for an action this app does not know.
    static func isIncome(_ type: String) -> Bool? {
        switch type { case expenseType: false; case incomeType: true; default: nil }
    }
    /// cuadra://add/expense and cuadra://add/income, opened from the widget.
    static func isIncome(url: URL) -> Bool? {
        guard url.scheme == "cuadra", url.host == "add" else { return nil }
        switch url.path { case "/expense": return false; case "/income": return true; default: return nil }
    }
    @MainActor static func install() {
        UIApplication.shared.shortcutItems = [
            UIApplicationShortcutItem(type: expenseType, localizedTitle: tr("Nuevo gasto"), localizedSubtitle: nil, icon: UIApplicationShortcutIcon(systemImageName: "minus.circle.fill"), userInfo: nil),
            UIApplicationShortcutItem(type: incomeType, localizedTitle: tr("Nuevo ingreso"), localizedSubtitle: nil, icon: UIApplicationShortcutIcon(systemImageName: "plus.circle.fill"), userInfo: nil),
        ]
    }
    @MainActor @discardableResult static func handle(_ item: UIApplicationShortcutItem) -> Bool {
        guard let income = isIncome(item.type) else { return false }
        QuickAddRouter.shared.request(income: income)
        return true
    }
}

final class CuadraAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        MainActor.assumeIsolated { QuickActions.install() }
        return true
    }
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let item = options.shortcutItem { MainActor.assumeIsolated { QuickActions.handle(item) } }
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = CuadraSceneDelegate.self
        return configuration
    }
}

final class CuadraSceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        completionHandler(MainActor.assumeIsolated { QuickActions.handle(shortcutItem) })
    }
}

struct AddExpenseIntent: AppIntent {
    static let title: LocalizedStringResource = "Nuevo gasto"
    static let description = IntentDescription("Abre Cuadra con el formulario de gasto listo.")
    static let openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        QuickAddRouter.shared.request(income: false)
        return .result()
    }
}

struct AddIncomeIntent: AppIntent {
    static let title: LocalizedStringResource = "Nuevo ingreso"
    static let description = IntentDescription("Abre Cuadra con el formulario de ingreso listo.")
    static let openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        QuickAddRouter.shared.request(income: true)
        return .result()
    }
}

/// Saves an entry without opening the app. Shortcuts asks for any value left empty, which suits a Back Tap binding.
struct LogExpenseIntent: AppIntent {
    static let title: LocalizedStringResource = "Anotar gasto sin abrir"
    static let description = IntentDescription("Guarda un gasto al instante, sin abrir Cuadra.")
    static let openAppWhenRun = false
    // Saved data is encrypted while the phone is locked, so the phone has to be unlocked to write it.
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    @Parameter(title: "Monto", requestValueDialog: "¿Cuánto fue?") var amount: Double
    @Parameter(title: "Descripción", requestValueDialog: "¿En qué fue?") var note: String
    @Parameter(title: "Cuenta") var account: String?
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        try await QuickLogIntentRunner.run(amount: amount, note: note, account: account, income: false)
    }
}

struct LogIncomeIntent: AppIntent {
    static let title: LocalizedStringResource = "Anotar ingreso sin abrir"
    static let description = IntentDescription("Guarda un ingreso al instante, sin abrir Cuadra.")
    static let openAppWhenRun = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    @Parameter(title: "Monto", requestValueDialog: "¿Cuánto fue?") var amount: Double
    @Parameter(title: "Descripción", requestValueDialog: "¿De qué fue?") var note: String
    @Parameter(title: "Cuenta") var account: String?
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        try await QuickLogIntentRunner.run(amount: amount, note: note, account: account, income: true)
    }
}

enum QuickLogError: Error, CustomLocalizedStringResourceConvertible {
    case invalid, notReady
    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .invalid: LocalizedStringResource(stringLiteral: tr("Revisa el monto y la descripción."))
        case .notReady: LocalizedStringResource(stringLiteral: tr("Abre Cuadra una vez e inicia sesión para anotar desde aquí."))
        }
    }
}

enum QuickLogIntentRunner {
    @MainActor static func run(amount: Double, note: String, account: String?, income: Bool) async throws -> some IntentResult & ProvidesDialog {
        switch await QuickLog.record(amount: amount, description: note, account: account, income: income, in: Store.shared) {
        case .saved(let merchant, let category):
            // The app may never open after this, so upload now instead of waiting for the 20 s timer.
            await Store.shared.flushOutbox()
            let text = trf(income ? "Ingreso guardado: %@ en %@" : "Gasto guardado: %@ en %@", merchant, tr(category))
            return .result(dialog: IntentDialog(stringLiteral: text))
        case .invalid: throw QuickLogError.invalid
        case .notReady: throw QuickLogError.notReady
        }
    }
}

struct CuadraShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddExpenseIntent(), phrases: ["Nuevo gasto en \(.applicationName)", "Anotar un gasto en \(.applicationName)", "New expense in \(.applicationName)"], shortTitle: "Nuevo gasto", systemImageName: "minus.circle.fill")
        AppShortcut(intent: AddIncomeIntent(), phrases: ["Nuevo ingreso en \(.applicationName)", "Anotar un ingreso en \(.applicationName)", "New income in \(.applicationName)"], shortTitle: "Nuevo ingreso", systemImageName: "plus.circle.fill")
        AppShortcut(intent: LogExpenseIntent(), phrases: ["Anotar gasto rápido en \(.applicationName)", "Quick log expense in \(.applicationName)"], shortTitle: "Anotar gasto sin abrir", systemImageName: "bolt.fill")
        AppShortcut(intent: LogIncomeIntent(), phrases: ["Anotar ingreso rápido en \(.applicationName)", "Quick log income in \(.applicationName)"], shortTitle: "Anotar ingreso sin abrir", systemImageName: "bolt.badge.checkmark.fill")
    }
}

/// Settings help for the Back Tap gesture. iOS runs a Shortcut on a double or triple tap on the back of the phone;
/// an app cannot detect the tap itself, so the gesture is wired in iOS Settings to the shortcuts above.
struct BackTapHelpView: View {
    @Environment(\.openURL) private var openURL
    var body: some View {
        List {
            Section {
                Text("Toca dos veces la parte trasera del teléfono para anotar un gasto sin abrir la app. Cuadra pregunta el monto y la descripción, y lo guarda.")
            }
            Section("Cómo activarlo") {
                Label("En Atajos, toca + y agrega la acción Anotar gasto sin abrir de Cuadra", systemImage: "1.circle.fill")
                Label("Abre Ajustes y entra en Accesibilidad", systemImage: "2.circle.fill")
                Label("Toca, y luego Toque trasero", systemImage: "3.circle.fill")
                Label("Elige Doble toque y selecciona ese atajo", systemImage: "4.circle.fill")
                Label("Para ingresos, crea otro atajo con Anotar ingreso sin abrir y úsalo en Triple toque", systemImage: "5.circle.fill")
            }
            Section {
                Button("Abrir la app Atajos") { if let url = URL(string: "shortcuts://") { openURL(url) } }
            } footer: { Text("El teléfono debe estar desbloqueado. Para abrir el formulario en vez de guardar al instante, usa la acción Nuevo gasto o Nuevo ingreso. Toque trasero funciona en iPhone 8 o posterior.") }
        }
        .navigationTitle("Toque trasero y atajos")
    }
}
