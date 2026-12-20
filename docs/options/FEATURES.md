# Feature options for Cuadra

Read-only research. Nothing in the source was changed. Date: 2026-12-20.

## What exists today (from the source)

- Home has a per-day allowance card, "Puedes gastar hoy" (`Aggregates.allowance`, budget planned minus spent over days left). It ignores upcoming bills and account balances, so it is not yet a safe-to-spend number.
- Shared spaces compute equal-split balances and a minimal payment list (`SettleUp.swift`, used in `NativeExtra.swift`). Nothing records that a payment was made, so balances never close.
- `QuickAdd.swift` already has App Intents (`AddExpenseIntent`, `LogExpenseIntent`, `LogWalletPaymentIntent`) and an `AppShortcutsProvider`. Back Tap guide and Apple Pay guide exist.
- Four widgets (summary, budget, bills, goal) read a shared snapshot (`WidgetSync`, App Group). They are display only.
- Also present: envelope moves with rollover, recurring items, bill calendar, subscription detector, round-up, rules and a learner, month summary with reminder, reconcile, transfers, forecast card, net worth, cash flow, debts with payoff sheet, goals with photos, bank file import, receipt parser, alert parser, JSON backup, local-only offer sheet, coach, AI chat, lock with Face ID.
- Not present: Live Activity, Control Center control, interactive widgets, Watch app, iCloud, lent and owed, recorded settle-up payments, weekly review, card statement cycles, split-aware reports for shared spend, per-category goals tied to budget.

## Ranked options

Gates column: D = data layer change, M = Supabase migration, N = new network call, E = entitlement or new target. Any D, M, N or E needs your approval.

### 1. Safe to spend (true version)
- What: one number on Home = account balances minus bills due before the next income minus budget envelopes still unfunded, with a tap-to-explain breakdown.
- Who: everyone; it is the most-checked number in a budget app.
- Effort: S.
- Gates: none. Pure math over existing accounts, recurring items, debts and budgets. Add a widget line later through the existing snapshot.
- First slice: a tested `SafeToSpend` enum (like `MonthSummary`, no store) plus replace the Home card text, with the formula sheet. Keep the old daily allowance as the secondary line.

### 2. Weekly review
- What: a Sunday notification and a two minute screen: spent vs last week, top category, bills due next week, uncategorized items to clear, one suggested action.
- Who: people who budget but drift; builds the habit loop.
- Effort: M.
- Gates: none for data. Local notification only (same pattern as `MonthSummaryReminder`, no new permission beyond the existing one).
- First slice: `WeekSummary.make` reusing `Aggregates`, a read-only sheet reached from the notification, and the reminder scheduler cloned from the month one.

### 3. Settle-up payments in shared spaces
- What: tap a suggested payment to record "paid", which writes a settlement row that offsets the balances.
- Who: roommates, couples, trip groups.
- Effort: M.
- Gates: D, M (new `settlements` table or a typed row in shared expenses, with RLS like households). Backup format needs the new field.
- First slice: local-only settlement list stored in the shared expenses table as a negative-split row (no new table), so `SettleUp.balances` closes. Decide on the table vs row at approval.

### 4. Money lent and owed
- What: track money you lent or borrowed from a person, with partial repayments and an optional reminder date.
- Who: anyone who lends to friends or family; closes a gap against Splitwise-style use.
- Effort: M.
- Gates: D, M (new `loans_personal` table, `person`, `direction`, `amount_cents`, `currency`, `due_on`, payments child table). Backup and local-only mode must include it.
- First slice: one table, add and mark repaid, a list under Debts, and a net line in Net Worth. Reminder reuses `Reminders.swift`.

### 5. Interactive widgets and Lock Screen quick add
- What: a widget button that logs a preset expense (coffee, transit) with one tap, and a Lock Screen accessory showing safe to spend.
- Who: fast loggers; fewer app opens.
- Effort: M.
- Gates: E partial (the widget target exists with the App Group; the intents must be shared with the widget target, so a `project.yml` change). No network. D: none.
- First slice: `Button(intent:)` in the existing budget widget calling `LogExpenseIntent` with a stored default amount and category, plus an accessoryRectangular family for safe to spend.

### 6. Control Center control (iOS 18)
- What: a `ControlWidget` button that opens the quick add sheet or logs a stored preset.
- Who: people who want capture from any screen.
- Effort: S.
- Gates: E (widget extension change, iOS 18 `ControlWidget`; no new capability). No data or network.
- First slice: one `ControlWidgetButton` bound to `AddExpenseIntent` with `openAppWhenRun`.

### 7. Siri phrases and Shortcuts polish
- What: Spanish and English phrases for existing intents, plus "how much can I spend" and "next bill" answers by voice.
- Who: hands-free and CarPlay-adjacent users.
- Effort: S.
- Gates: none for phrases. Read intents reuse the widget snapshot, which respects the privacy and Face ID flags.
- First slice: localize `CuadraShortcuts` phrases and add `SafeToSpendIntent` returning a dialog, hidden when private mode is on.

### 8. Credit card statement cycles
- What: per card, statement balance vs current balance, days to cutoff, due date, interest avoided by paying the full statement.
- Who: card users; the core gap vs Monarch and Copilot credit views.
- Effort: M.
- Gates: D, M (fields on debts such as `statement_cents`, `statement_on`; `closing_day` and `due_day` exist already).
- First slice: compute a statement estimate from transactions since last `closing_day` with no new column, show cutoff and due countdown, add the stored statement field only after approval.

### 9. Live Activity for a budget near its limit
- What: a Lock Screen and Dynamic Island activity when a category crosses 80 percent, or while a trip budget is active.
- Who: people with a tight category (food, fuel).
- Effort: M.
- Gates: E (ActivityKit, `NSSupportsLiveActivities`). Local updates only, no push, so no network or server.
- First slice: start the activity from `BudgetAlerts` when the threshold fires, update on each saved transaction, end at month rollover.

### 10. iCloud Drive auto backup
- What: write the existing JSON backup to the app's iCloud container on a schedule and offer restore.
- Who: local-only users who fear losing the phone.
- Effort: M.
- Gates: E (iCloud Documents capability), D (none new; `Backup.swift` exists). Needs your OK per the plan.
- First slice: manual "Save to iCloud Drive" through the share sheet/document picker with no entitlement, then the automatic version after approval.

### 11. Recurring auto-match and subscription review
- What: match each imported or logged transaction to a recurring item, mark the bill paid, flag price increases and duplicates.
- Who: anyone with subscriptions; YNAB and Copilot both do recurring matching.
- Effort: M.
- Gates: D light (a `matched_recurring_id` could be derived, not stored, in the first slice).
- First slice: derive matches in memory from merchant and amount tolerance; show "paid" ticks in the bill calendar and a price-change badge in `SubscriptionsView`.

### 12. Split-aware reports and shared-space activity
- What: reports that separate "my share" from the full bill in shared expenses, and a per-person spend chart.
- Who: households.
- Effort: M.
- Gates: D light (reuse existing `splits` and shared expense rows); no migration if shares stay equal.
- First slice: a "my share" toggle in Reports that uses `SettleUp.balances` base values.

### 13. Goals tied to budget (funding plan)
- What: each goal gets a monthly contribution that appears as a budget line and a "behind or ahead" status; GoalPace exists.
- Who: savers; matches YNAB targets and Goodbudget envelopes.
- Effort: M.
- Gates: D (a `monthly_cents` on goals) and M. First slice can derive the amount from the deadline with no stored field.
- First slice: show required monthly amount from `GoalPace`, add a one-tap "add to budget" that creates a budget row for the month.

### 14. Apple Watch glance and quick add
- What: a Watch app with safe to spend, next bill, and a three-button quick add.
- Who: people who log at the register.
- Effort: L.
- Gates: E (new watchOS target, bundle, App Group on the Watch, signing and App Store assets). No network if it reads the snapshot via WatchConnectivity.
- First slice: a complication-only target reading the snapshot. Defer logging until the iPhone side of options 1 and 5 is stable.

### 15. Cash flow forecast with what-if
- What: extend `ForecastCard` to a 90 day projection with "what if I skip this bill or add this purchase".
- Who: planners; Monarch and Copilot show forward cash flow.
- Effort: M.
- Gates: none. Reads recurring items, debts and balances.
- First slice: a 30 day chart using bill calendar events, with a single what-if amount field.

## What other apps do that Cuadra lacks

Only items I am sure about. Everything else is marked unverified.

- YNAB: assigns every unit of income to a category ("give every dollar a job"), age of money metric, targets per category (weekly, monthly, by date), reconciliation, loan payoff planning. Cuadra has envelope moves and rollover but no "to be assigned" pool or age of money. Option 13 and option 1 cover the closest parts. YNAB bank sync needs a connection, which Cuadra does not offer by design.
- Monarch: net worth, recurring detection, shared household view, goals, and reports. Cuadra has most of these; the gap is the forward cash flow view (option 15) and household share reports (option 12). Whether Monarch's investment tracking depth is relevant to Cuadra: unverified.
- Copilot: recurring tracking with a calendar, category review queue, and a "to review" inbox. Cuadra has `reviewed` on transactions and a learner; a visible review inbox is the gap (fits inside the weekly review, option 2). Copilot's ML categorization quality compared to Cuadra: unverified.
- Goodbudget: envelope budgeting shared between two people on separate phones, with a free tier limited by envelope count. Cuadra has shared spaces and envelopes, but budgets inside a shared space are not shared: unverified whether the shared space can hold a joint budget, I saw expenses and balances only. Worth a product decision before option 12.
- Apple Wallet and Apple Card budgeting: spending summaries by category from Apple Card, with weekly and monthly views and color-coded merchants. Cuadra cannot read Wallet transactions, so the Apple Pay guide plus `LogWalletPaymentIntent` is the correct route. A Wallet Orders style receipt view: unverified.

## Recommended order of 5

1. Safe to spend (true version). Smallest, no gates, and it feeds options 5, 6, 7 and 14.
2. Weekly review. No gates, builds on `Aggregates` and the month reminder.
3. Interactive widget and Lock Screen quick add. Biggest daily-use gain; needs a `project.yml` change only.
4. Settle-up payments. Finishes a half-built feature; needs a migration approval.
5. Credit card statement cycles. Highest value for card users; start without a migration, then ask.

Approvals to request up front: option 3 (migration), option 4 (migration), option 8 (migration later), option 10 (iCloud entitlement), option 14 (new target).
