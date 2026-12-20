import Testing
@testable import Cuadra

@Suite struct AskRouterTests {
    private let all: [AskDestination] = [.transactions, .budget, .goals, .debts, .recurring, .subscriptions, .calendar, .accounts, .reports, .safeToSpend, .summary]

    @Test func everyDestinationHasATargetAndAButton() {
        for destination in all {
            #expect(!destination.title.isEmpty)
            _ = destination.target
        }
    }

    @Test func pagesMatchTheShellNumbers() {
        #expect(AskDestination.transactions.target == .page(1))
        #expect(AskDestination.budget.target == .page(2))
        #expect(AskDestination.goals.target == .page(3))
        #expect(AskDestination.debts.target == .page(4))
        #expect(AskDestination.reports.target == .page(5))
        #expect(AskDestination.recurring.target == .page(6))
        #expect(AskDestination.accounts.target == .page(7))
        #expect(AskDestination.calendar.target == .sheet(.calendar))
        #expect(AskDestination.subscriptions.target == .sheet(.subscriptions))
    }

    @Test func assistantStaysUnlockedWhilePlusIsOff() {
        #expect(PlusAccess.isUnlocked(.aiAssistant))
    }
}
