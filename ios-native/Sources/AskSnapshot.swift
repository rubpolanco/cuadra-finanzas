import Foundation

extension Store {
    /// A read-only copy of what the assistant may use. Amounts convert through `converted`; currencies without a rate are listed.
    @MainActor func askData(now: Date = Date()) -> AskData {
        var data = AskData()
        data.transactions = transactions
        data.accounts = accounts
        data.budgets = budgets
        data.debts = debts
        data.goals = goals
        data.recurring = recurringItems
        data.now = now
        data.missingRates = Set(currenciesMissingRate)
        data.assetsCents = wealthBreakdown().assets.totalCents
        let convert: Aggregates.Convert = { [self] amount, currency in converted(amount, from: currency) }
        data.convert = convert
        let subscriptions = SubscriptionDetector.detect(transactions, now: now, convert: convert)
        data.subscriptionCount = subscriptions.count
        data.subscriptionsMonthlyCents = Cents.from(SubscriptionDetector.monthlyTotal(subscriptions))
        data.unusual = UnusualSpending.recent(unusualOpen, now: now)
        data.safe = transactions.isEmpty ? nil : SafeToSpendCard.breakdown(self, now: now)
        data.paycheck = paycheckPick(now: now).map { (check: $0, output: paycheckOutput(for: $0, now: now)) }
        return data
    }
}
