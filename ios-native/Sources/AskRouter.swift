import Foundation

/// Where a tapped answer goes: a sheet of the shell or one of its numbered pages.
enum AskTarget: Equatable {
    case sheet(ShellSheet)
    case page(Int)
}

extension AskDestination {
    /// Pages: 0 inicio, 1 movimientos, 2 presupuesto, 3 plan, 4 deudas, 5 reportes, 6 recurrentes, 7 cuentas.
    var target: AskTarget {
        switch self {
        case .transactions: return .page(1)
        case .budget: return .page(2)
        case .goals: return .page(3)
        case .debts: return .page(4)
        case .reports: return .page(5)
        case .recurring: return .page(6)
        case .accounts: return .page(7)
        case .safeToSpend: return .page(0)
        case .calendar: return .sheet(.calendar)
        case .subscriptions: return .sheet(.subscriptions)
        case .summary: return .sheet(.summary)
        case .unusual: return .sheet(.unusual)
        case .paycheck: return .sheet(.paycheck)
        }
    }

    /// Spanish source text of the button, translated when shown.
    var title: String {
        switch self {
        case .transactions: return "Ver movimientos"
        case .budget: return "Ver presupuesto"
        case .goals: return "Ver metas"
        case .debts: return "Ver deudas"
        case .reports: return "Ver reportes"
        case .recurring: return "Ver recurrentes"
        case .accounts: return "Ver cuentas"
        case .safeToSpend: return "Ver libre para gastar"
        case .calendar: return "Ver calendario"
        case .subscriptions: return "Ver suscripciones"
        case .summary: return "Ver resumen"
        case .unusual: return "Ver cargos inusuales"
        case .paycheck: return "Ver plan de tu pago"
        }
    }
}

/// Holds a tapped answer's screen until the shell can show it, like NotificationRouter.
@MainActor
final class AskRouter: ObservableObject {
    static let shared = AskRouter()
    @Published var pending: AskDestination?
}
