import Foundation
import Testing
@testable import Cuadra

@Suite struct CashFlowFilterTests {
    @Test func eventFiltersSeparateDirectionAndEstimates() {
        let date = Date(timeIntervalSince1970: 0)
        let income = CashFlowForecast.Event(id: "i", date: date, title: "Ingreso", cents: 100, kind: .income, isEstimate: false)
        let expense = CashFlowForecast.Event(id: "e", date: date, title: "Pago", cents: -100, kind: .bill, isEstimate: false)
        let estimate = CashFlowForecast.Event(id: "v", date: date, title: "Variable", cents: -50, kind: .bill, isEstimate: true)
        #expect([income, expense, estimate].filter { CashFlowEventFilter.income.matches($0) }.count == 1)
        #expect([income, expense, estimate].filter { CashFlowEventFilter.outflow.matches($0) }.count == 2)
        #expect([income, expense, estimate].filter { CashFlowEventFilter.estimated.matches($0) }.count == 1)
    }
}
