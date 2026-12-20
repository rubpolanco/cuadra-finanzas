# Cuadra Pro features: investigation and build plan

Status: investigation only. No app code was changed. Date: 2026-12-20. Source read: `ios-native/Sources` at origin/main, `docs/PLUS_PROPOSAL.md`, `docs/NEXT_LEVEL_PLAN.md`, `docs/options/FEATURES.md`, `docs/migrations/*`, `supabase/migrations/*`.

## 0. Ground rules that apply to every feature

- Money is integer cents. Note the real state: stored fields are cents (`Tx.amountCents`, `Account.balanceCents`, `Debt.currentCents`), but `Aggregates`, `BillCalendar`, `SubscriptionDetector`, `payoff()` and `Coach` compute in `Double` through `Aggregates.Convert` (`Store.converted`, which multiplies by `Store.rates`). New pure code must take and return `Int` cents and convert once at the edge with a cents-based converter (`convertCents: (Int, String) -> Int`, rounded with `Cents.clamped`). Do not widen the Double paths; wrap them.
- Plus gate: `PlusAccess.enabled` stays `false`. Every feature below ships unlocked. Each one may add a `PlusFeature` case and call `PlusAccess.isUnlocked(.x)` at its entry point so the later gate is one line, but there is no StoreKit, product, paywall or purchase code. `PlusAccessTests` iterates `PlusFeature.allCases` and keeps passing with new cases.
- Feature flags for anything that needs a table: follow the existing precedent `LentAndOwed.enabled` and `SettleUpPayments.enabled` (`static let enabled = false`, SQL in `docs/migrations/`, user runs it, flag flipped after). Nothing is fetched, queued, uploaded or shown while the flag is false. Migrations are NOT run by us.
- No third-party SDK, no new network call, no entitlement change without approval. No UI, copy or screenshot may suggest a bank connection (Feature 1 is memo only).
- Writes: local first, then `Store.queue(method, path, payload, upsert:)` into the outbox. Rows get a client UUID and use upsert so replays are safe. Backup: `Backup` struct gets new optional arrays (nil when empty), `count` and `uploadBatches` extended, `Store.apply` union-merges in local mode. Local-only mode (`activeUid == "local"`) must work for every feature (no `client.userId` means no outbox).
- Performance target: 10k transactions. Existing pattern is `store.transactions.filter` inside SwiftUI `body` computed properties (ReportsView, SubscriptionsView). New heavy work must be one pass, run off the main thread (`Task.detached`) or cached by a cheap key (`transactions.count` + last mutation counter), and never inside `body` per row. `Tx.occurredOn` is an ISO string; compare strings, do not parse dates per row (`Fmt.day.date(from:)` in a loop of 10k is the slow path in `SubscriptionDetector`).
- iOS 18 target. Anything using Foundation Models is wrapped in `#if canImport(FoundationModels)` and `@available(iOS 26.0, *)` like `CoachAI` and `ChatModel`, with a rule-based path that works on 18. Liquid Glass via the existing `glass`, `glassCard`, `GlassGroup` helpers in `Glass.swift` (they already fall back).
- Tests: Swift Testing (`@Suite`, `@Test`, `#expect`), synthetic data only, `@testable import Cuadra`, in `ios-native/Tests`.
- Accessibility baseline for every new screen: 44 pt targets, `accessibilityLabel` on icon buttons, `.accessibilityElement(children: .combine)` on cards, charts get `accessibilityLabel`/summary text, Dynamic Type with `ViewThatFits` like `SubscriptionsView`, amounts wrapped in `.privacy(privateMode)` so Face ID privacy mode hides them. Empty states use the `EmptyState` view.

Existing hazards found while reading (fix or respect, they affect the plan):
1. `Tx.splits` (`[Split]`, `Split.amount` is a `Double`, two-way UI only) is stored and synced but `Aggregates.spentByCategory`, budgets, reports and `Coach` ignore it: a split transaction counts fully in `tx.category`. Feature 9 must fix this before splits are promoted.
2. Settings CSV export (`App.swift`, `csvText`) joins fields with no quoting and writes `Double` amounts. A merchant containing a comma corrupts the row. Feature 5 replaces it with an RFC 4180 writer using cents.
3. `Store.rules.first(where:)` takes the first substring match in array order, with no priority, no amount or account condition, and applies only at add time and import, never retroactively.
4. `forecastSummary` (NativeExtra2) caps recurrences at 8 steps, uses `nextDueDate` with `min(dueDay, 28)`, sums all account balances including savings and investment, and ignores pace. `BillCalendar.events` projects one month only and debts only by `dueDay`.
5. `SubscriptionDetector` sets `nextDate = last + period.days` (30 for monthly), so predicted dates drift by up to a few days per month, and `id` is the lowercase merchant.
6. `Goal.photoUrl` stores a base64 data URL in the row (precedent and a warning: do not do this for receipts).

## 1. Feature summary table

| # | Feature | Status today | Migration | Effort |
|---|---|---|---|---|
| 1 | Bank sync via aggregator | none (and must not be implied) | n/a, decision memo only | memo |
| 2 | Ask Cuadra assistant | partial (`ChatModel`, 5 tools, iOS 26 only, no fallback) | no | M |
| 3 | Subscriptions and recurring upgrade | partial (`SubscriptionDetector`, `SubscriptionsView`, price-up flag) | optional (pause and cancel state) | M |
| 4 | Cash-flow forecast, 90 days | partial (`ForecastCard` 30 days, `BillCalendar`) | no | M |
| 5 | Custom reports, year-end summary, PDF and CSV | partial (`ReportsView` fixed periods, naive CSV) | no | L |
| 6 | Net worth, assets, timeline | partial (`NetWorthCard` today value only) | yes (assets, valuations) | M |
| 7 | Household shared views | partial (shared expenses, settle-up, no labels) | yes for household budget; no for labels | L |
| 8 | Debt payoff planner and loan calculator | partial (`payoff()`, `PayoffSheet` single debt) | no | M |
| 9 | Smart categorization | partial (`TxRule`, `Learner`, split field) | optional (rule columns) | M |
| 10 | Receipts, local | partial (OCR parse, photo discarded) | no (local only) | M |

## 2. Free versus Plus candidate limits (proposal only, nothing enforced)

Principle from `PLUS_PROPOSAL.md`: everything free today stays free. Plus candidates are things that cost money to run, or power-user depth. Limits below are proposals for you to approve; none are coded, `PlusAccess.enabled` stays false.

| Feature | Free | Plus candidate |
|---|---|---|
| Ask Cuadra | rule-based answers (spending, balances, bills, budget) | Foundation Models free-form answers (on-device, so no marginal cost; candidate for Plus only as a differentiator, your call) |
| Subscriptions | detector list, calendar, price-up badge | price-change alerts as notifications, pause and cancel reminders, split share |
| Forecast | 30 days (as today) | 90 days, low-balance alert, what-if |
| Reports | built-in periods, CSV of transactions | custom report builder, saved reports, PDF, year-end summary |
| Net worth | accounts minus debts (as today) | manual assets, valuation timeline |
| Households | shared expenses and settle-up (as today) | personal/partner/shared labels, household budget, filtered dashboards |
| Debt planner | single-debt simulator (as today) | multi-debt snowball and avalanche comparison, payoff schedule export |
| Categorization | 1 rule engine with up to 20 rules, learner | unlimited rules, bulk edit, split into more than 2 |
| Receipts | scan to fill a form (as today) | keep photos, search by receipt |
| History | all history stays | (do not limit history; see 10) |

"Unlimited-history behavior": the only limit that is easy to justify is a cap on stored receipt photos or saved reports, never on transactions. Mobills free plan syncs once a day (section 13; other free limits unverified); copying a transaction cap would break the "free core stays free" promise, so this plan does not propose one.

---

## Feature 1. Automatic bank sync via aggregator (decision memo, NOT buildable now)

Do not plan code. Cuadra today has no bank connection and says so; `NEXT_LEVEL_PLAN.md` rule: "No bank connection claims". Adding this changes privacy text, `PrivacyInfo.xcprivacy`, App Store privacy labels, adds a server component and a regulated data flow.

What the app would need (all outside the app's current architecture):
- A backend. Aggregator secrets cannot live in the app. Supabase Edge Functions are the nearest fit: token exchange, webhook receiver, transaction pull, dedupe on the existing `transactions.fingerprint` unique (`user_id, fingerprint`) so imports are idempotent. This is a new network surface and needs approval.
- Consent and link UI (SDK or web view hosted by the aggregator; Plaid Link and Belvo widgets are SDKs, which breaks the no-third-party-SDK rule unless a hosted web flow is used).
- Data model: `connections`, `connection_accounts`, cursors, and `Account.origin` (currently constrained to manual, paypal, wise, revolut, local_bank, international_bank in `202612170001_accounts_debts.sql`) would need a new value, a migration and a sync of balances that does not fight manual reconcile (`Store.reconcile`).
- Compliance: privacy policy, DPA with the aggregator, data residency, LGPD (Brazil), GDPR (EU), and user-initiated deletion (`delete_account` migration exists, would have to cascade to connections).
- Cost: per-connected-account or per-request pricing, so a free tier is not free to run. This is the strongest reason bank sync would be a Plus candidate.

Options (markets assumed: Latin America including Dominican Republic, Brazil, Mexico, Colombia; US/Canada; EU/UK. Tell me your real target markets, that decides everything):

| Option | Coverage | Verified facts | Unverified |
|---|---|---|---|
| Open Finance Brazil via a licensed participant (Pluggy, Belvo, or direct) | Brazil only | Belvo public plans page shows contact sales; a directory listing shows a USD 1,000 a month launch tier (third-party, treat as unconfirmed). Pluggy price not published in results found. | Whether a consumer app can connect directly without a regulated role. Direct participation requires BCB authorisation. |
| Belvo | Brazil, Mexico, Colombia (stated focus is LatAm) | pricing partly public, see above | Dominican Republic coverage: none known, unverified. |
| Plaid | US, Canada, UK and EU (unverified exact list) | Pricing page lists a pay-as-you-go plan at USD 0 a month with no minimum, billed per product. | Per-connection price, LatAm coverage (likely none), Link SDK requirement. |
| GoCardless Bank Account Data (ex-Nordigen) | EU and UK | Pricing page lists a free plan of 50 requisitions a month and pay-as-you-go at GBP 0.25 per requisition per month. Secondary sources (DEV Community post, Firefly III docs) say new signups are disabled; GoCardless' own pages still show it. No official closure announcement found. | Current signup status. Check the signup page before planning. |
| Teller | US | not checked | everything (US only, free tier, per my memory, unverified) |
| Mono | Africa (Nigeria, Kenya) | not checked | everything; not relevant unless you launch there |
| Statement import (what exists) | Any bank with CSV/OFX/QFX | `BankImport`, `ImportView` already parse CSV, OFX and QFX | none |

Recommendation:
1. Do not build bank sync in this cycle. Spend the effort on features 2 to 10, which need no server and no regulator.
2. Make import frictionless instead: Share-extension style "open in Cuadra" for statement files, `AlertParser` for alerts, and a saved column mapping per bank so a repeat import is one tap. All local, already half built.
3. If sync is approved later, pick one region and one aggregator after a pricing quote: Brazil with Pluggy or Belvo, EU with a GoCardless-class provider (confirm signups), US with Plaid. Only through a hosted flow with no SDK in the app, behind a new flag and a new privacy review. Decisions needed: target markets, budget per connected user, willingness to add a backend, willingness to change the privacy label.

---

## Feature 2. Ask Cuadra (on-device assistant)

Already built: `ChatData` (pure read-only facts: `spending(period:category:)`, `balancesText`, `upcoming(days:)`, `budgetLines`, `search`), `ChatModel` (`@MainActor`, `LanguageModelSession` held as `Any?`, five `Tool`s: spending, accountBalances, upcomingPayments, budgetStatus, findTransactions), `ChatView` (prompt chips, bubbles, Nueva conversación), `CoachAI.status` and `unavailableMessage`, `CoachAI.numbersPreserved` (guard that rewrites keep figures), `Coach.tips` rules. Entry: More tab, "Asistente" (`ShellSheet.chat`).

Missing:
- iOS 18 and no-Apple-Intelligence path: `ChatView` shows only an `EmptyState` with the unavailable message. There is no rule-based fallback, so "Ask" is dead for most devices.
- Questions the tools cannot answer: comparisons ("vs last month"), income, per-merchant totals, subscriptions total, forecast, net worth, debts, goals, "biggest expense", date ranges ("last week" works, "in November" does not). `ChatData.range` uses `-31` end bounds and ignores `tx.occurredOn` with time suffix (fine for strings).
- Privacy mode: tool outputs include amounts regardless of `cuadra.private`.
- Output guard: answers are free text from the model; only the Coach rewrite verifies numbers.

Plan (extend, do not replace):
- New pure file `AskIntent.swift`:
  ```swift
  enum AskIntent: Equatable {
      case spending(period: AskPeriod, category: String?)
      case compare(period: AskPeriod, against: AskPeriod, category: String?)
      case income(period: AskPeriod)
      case balances, netWorth, upcoming(days: Int), budget(category: String?)
      case subscriptions, topMerchants(period: AskPeriod, limit: Int)
      case largest(period: AskPeriod), forecast(days: Int), debts, goals
      case search(String), unknown
  }
  enum AskPeriod: Equatable { case today, week, month, lastMonth, year, named(year: Int, month: Int) }
  enum AskParser { static func parse(_ text: String, categories: [String], locale: Locale) -> AskIntent }
  struct AskAnswer: Equatable { let text: String; let figures: [String] }   // figures for numbersPreserved
  extension ChatData { func answer(_ intent: AskIntent) -> AskAnswer }
  ```
  The parser is keyword and regex based, Spanish and English (month names, "este mes", "mes pasado", "semana", "cuánto gasté en X", "compara"), category matching through `Catalog.all` and `tr(...)` like `spending` already does.
- Fallback chain in `ChatModel.send`: (1) if Foundation Models available, keep the tool session, but add tools `SubscriptionsTool`, `ForecastTool` (Feature 4 output), `NetWorthTool` (Feature 6), `CompareTool`, `DebtsTool`, all thin wrappers over `ChatData.answer`. (2) Else or on error, `AskParser` then `ChatData.answer`; unknown intent returns the list of supported questions as tappable chips. `ChatView` stops hiding the conversation when the model is absent.
- After a model answer, run `CoachAI.numbersPreserved`-style check against `AskAnswer.figures` of the tools actually called; if a number in the model text is not in any tool output, replace with the deterministic answer.
- Honour privacy mode: `ChatData` gets `masked: Bool` and `moneyText` replaced by a placeholder when `cuadra.private` is on.
- Safety: instructions already ban investment, tax and legal advice; keep. No network: Foundation Models is on-device. No history persistence by default (messages live in memory). If persisted later, it is a local file with `.completeFileProtection` and included in "Erase local data".

UI: no new tab. Keep More > Asistente; add a Home entry chip "Pregunta" next to the Coach card is optional. Empty state: prompt chips, localized, plus "Funciona sin Apple Intelligence con preguntas básicas." Accessibility: bubbles `accessibilityLabel` "Tú:" and "Cuadra:", live region announce on new answer (`AccessibilityNotification.Announcement`), 44 pt chips (already).

Data: none new. Migration: no. Backup: no.

Tests (new `AskTests.swift`): parser table in Spanish and English (parameterized `@Test(arguments:)`), month name parsing, category with accents, `ChatData.answer` for each intent against a fixed fixture, "no data" answers, cents rounding in compare percent, numbers-preserved guard rejects an invented figure, privacy mask hides amounts. Existing `ChatDataTests` keep passing.

Risks: model hallucination (mitigated by tools plus guard); 4k-token window on long chats (existing reset on error); date semantics in `ChatData.range` (`lastMonth` uses `-31` upper bound, safe because ISO string compare); localization drift between parser keywords and `tr`. iOS 18: whole point of the parser.

Slices: (a) `AskParser` + `answer` for existing five intents, fallback wired (S); (b) compare, income, merchants, largest, subscriptions (S); (c) forecast, net worth, debts tools after Features 4, 6, 8 (S); (d) privacy mask and guard (S).

Constraints called out: no network (on-device only), no entitlement (Foundation Models needs none), Plus: candidate for `.aiAssistant` already in `PlusFeature`; the rule fallback should stay free.

---

## Feature 3. Subscriptions and recurring tracker upgrade

Already built: `SubscriptionDetector.detect` (weekly, monthly, yearly with slack and amount ratio, min charges 3 monthly and 2 yearly, drops a subscription missed for 1.5 cycles, `previousAmount`, `priceWentUp`), `SubscriptionsView` (total per month, per year, rows, price-up label), `RecurringItem` (+ `RecurringView`, `RecurringSheet`, `Store.saveRecurring`, `toggleRecurringActive`, `recurrenceDate`), `detectRecurringSuggestions` (in `NativeExtra.swift`, used by `Coach` `.subscriptions` tip), `BillCalendar.events` and `BillCalendarView`, `Reminders.swift`, `LoanReminders.swift` (notification pattern: prefix `"cuadra-loan."`, `reschedule`), `Coach .billSoon`.

Missing:
- Price-change alerts as events (only a badge, only latest vs previous charge, not stored as "seen").
- An upcoming charges calendar for subscriptions specifically beyond `BillCalendarView` (which shows recurring and debts, not detected-but-unscheduled subscriptions).
- Pause, "split" (share a subscription with others, record my share), and cancel reminder. Detector is stateless, so there is nowhere to store paused, split share, "I cancelled on date X", or "dismissed".
- Drifting next dates (hazard 5) and no tolerance for monthly on the 31st.
- Detector runs in `body` over all transactions (10k perf).

Plan:
- State without a migration (first slice): `SubscriptionPrefs` stored locally, keyed by detector id (`merchant.lowercased()`), in a file `subscription-prefs-<uid>.json` through the same `Persistence` pattern (`fileURL`, `.completeFileProtection`), included in `Backup` as optional `subscriptionPrefs: [SubscriptionPref]?`. Later, if multi-device sync is wanted, promote to a table (`docs/migrations/2027-xx-subscription-prefs.sql`: `subscription_prefs(id, user_id, key, state, paused_until, split_parts, cancel_remind_on, last_seen_cents, updated_at)`, RLS owner only like `loans`). Decision for you: device-local first (recommended) or synced.
  ```swift
  struct SubscriptionPref: Codable, Identifiable, Hashable {
      var id: String            // detector key (merchant lowercased)
      var state: State          // .active, .paused(until: String?), .cancelled(on: String)
      var splitParts: Int       // 1 = not split; my share = amount / parts rounded up in my favour of the other side (see below)
      var cancelRemindOn: String?
      var lastSeenCents: Int?   // price the user acknowledged
  }
  ```
- Pure functions in new `SubscriptionPlan.swift`:
  ```swift
  enum SubscriptionPlan {
      struct Charge: Equatable { let key: String; let merchant: String; let date: String; let cents: Int }
      struct PriceChange: Equatable { let key: String; let fromCents: Int; let toCents: Int; var percentX10: Int }
      static func priceChanges(_ subs: [SubscriptionDetector.Subscription], prefs: [SubscriptionPref]) -> [PriceChange]   // unacknowledged only
      static func upcoming(_ subs: [SubscriptionDetector.Subscription], prefs: [SubscriptionPref], from: Date, days: Int, calendar: Calendar) -> [Charge]  // honours pause and cancel, steps by calendar month not 30 days
      static func myShareCents(_ cents: Int, parts: Int) -> Int   // ceil division, deterministic, documented; sum of shares >= total
      static func monthlyCostCents(_ subs: [...], prefs: [...]) -> Int  // excludes paused, uses my share
  }
  ```
  Fix `nextDate` to advance by calendar month/year (`calendar.date(byAdding:)`) and keep the original day-of-month (clamped), in `SubscriptionDetector`, with a new test; keep the old `Subscription` fields so `SubscriptionDetectorTests` still pass or update the one date expectation (`2027-01-04` becomes `2027-01-05`, an intended change; call it out in the commit).
- Cancel reminder and price alert notifications: clone `LoanReminders` into `SubscriptionReminders` (`prefix "cuadra-sub."`), scheduled from `SubscriptionPref.cancelRemindOn` and from "charge in 3 days" for non-paused items. Text carries no amounts (lock screen safe, same rule as `WeekReviewReminder`). Uses the existing notification permission only.
- Price-change alert surface: a banner in `SubscriptionsView` and a `Coach.Kind.priceUp` tip, plus an in-app item in the weekly review (`WeekReviewView`) when a change is unacknowledged. Tapping "Entendido" stores `lastSeenCents`.
- Detection cost: compute once per `transactions.count` change, cache in a small `@StateObject SubscriptionsModel`, with one pass grouping and a precomputed day index, instead of `Fmt.day.date` in loops.
- Pause means "hide from monthly total and calendar", not a claim that the service was paused; copy must say Cuadra only tracks, it does not contact the service. Cancel reminder is a local reminder, "no cancela nada por ti".

UI: stays in More > Suscripciones; row gets a menu (Pausar, Dividir, Recordarme cancelar, Ya cancelé). A segmented "Lista | Calendario" toggle reuses `BillCalendarView` grid (feed it detected subscription charges as extra `BillCalendar.Event`s through a new optional parameter, default empty so existing tests hold). Empty state exists. Accessibility: rows already `.combine`; add custom actions for the menu.

Data model: local prefs, optional migration later. Backup format: add optional `subscriptionPrefs` (nil when empty, `count` updated).

Tests: price change detected and acknowledged, monthly stepping across Jan 31 to Feb, leap year, paused excluded from total, split share rounding (e.g. 1,000 cents over 3 = 334), cancelled hidden, backup round trip with prefs, notification identifiers deterministic.

Risks: false positives (a recurring bill with variable amounts like electricity hits `amountRatio` 1.3 and shows as price change); mitigate by labelling category and by `lastSeenCents`. Merchant string variants split one subscription in two (`Netflix` vs `NETFLIX.COM`); use `Learner.tokens` normalization to group. Money: share math in integer cents only. Detector currently converts to base per charge; a subscription in USD on a DOP base would show rate-driven "price change". Compare in the transaction currency, convert only for totals.

Slices: (a) detector date fix, cache, price-change acknowledged (S); (b) prefs file + backup + pause/split/cancel state (M); (c) reminders and calendar mode (S).

Constraints: no network, no entitlement, notifications reuse existing permission, Plus candidate: alerts, pause, split (new `PlusFeature.subscriptionTools`).

---

## Feature 4. Cash-flow forecast (rest of month and 90 days)

Already built: `forecastSummary(store:)` and `ForecastCard` (30 day balance, recurring income and outflow, debt minimums), `BillCalendar.events` (single month), `SafeToSpend` (bills, goals, month income), `Aggregates.allowance` and `cumulativeSpending`, `Store.accountsTotalBase`, `recurrenceDate`, `CardCycle` (statement and due dates), `Debt.dueDay`, `Debt.minimumCents`.

Missing: day-by-day balance series; the 90 day horizon; spending pace for variable spend not covered by recurring items; which accounts count (cash and checking vs savings, investment, credit); credit card statement payments as a lump on the due date; a low-balance threshold and warning; recurrence safe stepping beyond 8 steps and for weekly 90 days (13 steps ok, but cap 8 is a bug for weekly over 60 days); correct month-end clamp for debt due days 29 to 31.

Plan: new pure `CashFlowForecast.swift`.
```swift
enum CashFlowForecast {
    struct Input {
        var startCents: Int                 // sum of included accounts, base currency
        var today: Date
        var days: Int                       // 30 or 90
        var recurring: [RecurringItem]
        var debts: [Debt]
        var budgets: [BudgetRow]            // planned cents per budget line
        var history: [Tx]                   // last 90 days, for pace
        var includedAccountTypes: Set<String>   // default ["checking","cash","wallet"]
        var lowBalanceCents: Int            // default 0, user can set
        var convertCents: (Int, String) -> Int
        var calendar: Calendar
    }
    struct Day: Equatable { let date: String; let balanceCents: Int; let events: [Event] }
    struct Event: Equatable { enum Kind { case bill, income, debtMinimum, cardPayment, pace }; let title: String; let cents: Int; let kind: Kind }
    struct Result: Equatable {
        var days: [Day]
        var minBalanceCents: Int; var minBalanceDate: String?
        var firstLowDate: String?           // first day balance < lowBalanceCents
        var endBalanceCents: Int
        var monthEndBalanceCents: Int
    }
    static func project(_ input: Input) -> Result
    /// Variable spend per day not already covered by recurring items: median of trailing 8 weeks of daily non-recurring spend, never negative. Documented as a shortcut.
    static func dailyPaceCents(history: [Tx], recurring: [RecurringItem], today: Date, convertCents: ...) -> Int
}
```
Rules: bills and income by `recurrenceDate` stepping to the horizon (no 8-step cap); debt minimums on the due day clamped to month length (reuse `CardCycle.occurrence`); credit cards with a `closingDay` pay the statement estimate (`CardCycle.statementCents`) on the due date instead of the minimum when the card is tracked as a debt, labelled as an estimate; pace subtracts `dailyPaceCents` each day, capped by remaining planned budget when budgets exist (`planned - spent` over days left, same math as `Aggregates.allowance`), so a forecast never double counts a bill that is also in a budget line (budget lines that equal recurring categories net the recurring amounts; this is the main correctness risk, write the test first).

UI: extend `ForecastCard` on Home to "30 días | 90 días" with a Swift Charts line (`Charts` already imported in `Insights.swift`), a min-balance marker and the first low-balance date; tap opens `ForecastView` sheet (new `ShellSheet.forecast`, entry also from More > "Flujo de caja") with day list grouped by week, what-if row (add one-off amount and date, local only, not saved), threshold setting. Low balance warning: a Home banner and an optional local notification scheduled for the day before `firstLowDate` ("Revisa tu saldo", no amounts). Empty state when no recurring items and no history: explain "agrega pagos recurrentes". Copy states it is an estimate from your entries, not from a bank. Accessibility: chart `accessibilityChartDescriptor` or a text summary, list is the accessible equivalent.

Data: none stored except `lowBalanceCents` and included account types in `UserDefaults` (device pref; fine). Migration: no. Backup: prefs not in backup (matches other `cuadra.*` defaults); decide if you want them in.

Tests: weekly 90 days gives 13 hits, monthly on the 31st clamps, income and bill ordering within a day (income first so a payday covers a same-day bill, documented), debt due day 31 in February, budget and recurring no double count, low-balance first date, empty input, currency conversion rounding, 10k transaction pace under a time bound (measure, no flaky assert; assert complexity by count of passes instead), result is deterministic.

Risks: false confidence (a forecast looks authoritative; label as estimate and show assumptions on tap, formula sheet like `SafeToSpend`); multi-currency conversion at today's rates; savings accounts excluded by default is a product decision; performance is trivial (90 iterations) except pace over history (one pass).

Slices: (a) pure `project` with recurring and debts, replace `forecastSummary` internals, 30 day parity test against old function (S); (b) pace and budgets (M); (c) 90 day UI and chart (S); (d) low-balance setting and notification (S).

Constraints: no network; no entitlement; Plus candidate: 90 days and low-balance alert (new `PlusFeature.forecast`), 30 day card stays free.

---

## Feature 5. Custom reports builder, year-end and tax summary, PDF and CSV export

Already built: `ReportsView` (hero, pace, donut, `CashFlowCard`, heatmap, merchants; fixed `ReportPeriod` month, quarter, year, all), `Aggregates` (totals, spentByCategory, spentByMerchant, monthlyTotals, savingsRate), `MonthSummary` and `MonthSummaryView`, `WeekReview`, Settings export (JSON backup via `Store.backupFile`, naive CSV), `BankImport` CSV reading (`parseCsvText`). Tags exist on `Tx` (`tags`, max 10 per DB check).

Missing: user-defined filters (date range, categories, accounts, tags, merchants, income/expense, min/max), grouping (category, merchant, month, tag, account), saved reports, PDF, a proper CSV writer, year-end summary, tax view. Split transactions (hazard 1) must be handled in grouping.

Plan: new pure `ReportBuilder.swift` (no UI, no store).
```swift
struct ReportSpec: Codable, Equatable, Identifiable {
    var id: String; var name: String
    var from: String; var to: String                 // yyyy-MM-dd inclusive
    var kinds: Set<Kind>                              // .expense, .income
    var categories: Set<String>; var accounts: Set<String>; var tags: Set<String>
    var merchantContains: String
    var minCents: Int?; var maxCents: Int?
    var groupBy: GroupBy                              // .category, .merchant, .month, .tag, .account
    enum Kind: String, Codable { case expense, income }
    enum GroupBy: String, Codable { case category, merchant, month, tag, account }
}
struct ReportResult: Equatable {
    struct Row: Equatable { let key: String; let cents: Int; let count: Int }
    var rows: [Row]; var totalCents: Int; var incomeCents: Int; var expenseCents: Int; var transactionCount: Int
}
enum ReportBuilder {
    static func run(_ spec: ReportSpec, _ txs: [Tx], convertCents: (Int, String) -> Int) -> ReportResult
    static func yearEnd(year: Int, _ txs: [Tx], budgets: ..., convertCents: ...) -> YearEnd   // totals, by category, by month, top merchants, savings rate, biggest month, tagged "deductible" total
    static func csv(_ rows: [CSVRow]) -> String        // RFC 4180: quote fields with comma, quote or newline, double the quotes, CRLF, amounts as decimal strings from cents (no Double), BOM optional off
    static func transactionsCSV(_ txs: [Tx]) -> String // replaces the naive Settings csvText
}
```
Splits: expand a `Tx` with `splits` into per-split rows during `run` (Feature 9 defines the split fix; this feature consumes `Tx.effectiveParts` from it). Spec is one pass over `txs` filtering by string comparison, grouped in a dictionary: O(n).

Tax and year-end: the tax helper was dropped from the core in `NEXT_LEVEL_PLAN.md` (rules differ per country). So ship a neutral "Resumen del año": totals, by category, by month, and a tag filter "deducible" (a user tag), exported as CSV and PDF with the line "Esto no es asesoría fiscal." as a footer. No country rules, no tax advice, no tax form output. A region pack can add formats later.

PDF: `UIGraphicsPDFRenderer` (system, no dependency) drawing a title, totals table and a category bar chart; or `ImageRenderer` of a SwiftUI view to PDF pages. Prefer `UIGraphicsPDFRenderer` with plain Core Text for predictable pagination (many rows). Write to a temp file with `.completeFileProtection` and share via `ShareLink` (as the backup export does). Privacy: a PDF share is the user's action; no network.

UI: More > Reportes (existing page) gets a toolbar "Crear reporte" opening `ReportBuilderView` (form: dates, kinds, categories picker reusing `CategoryPicker`, tags, grouping; live result preview; Guardar; Exportar CSV and PDF). Saved reports list stored as `savedReports-<uid>.json` locally (and in `Backup` optional `savedReports`). "Resumen del año" entry in More and at the end of December on Home (like `MonthSummaryReminder`; reuse the pattern for a Jan 2 notification, optional). Empty state: no data in range. Accessibility: result table as a list with combined labels; chart has text equivalent; share buttons labelled.

Data model: local only. Migration: no. Backup: optional `savedReports`.

Tests: CSV quoting (comma, quote, newline, unicode, leading `=` formula injection: prefix with an apostrophe or tab when a field starts with `= + - @`; note this applies to merchant strings from imports), cents to decimal string without floating error (`-1999` is `-19.99`), grouping, range inclusivity, filters, split expansion, year-end boundaries (Dec 31 / Jan 1), tags, 10k transactions single pass, spec Codable round trip, PDF produces non-empty data with page count > 0 for 500 rows.

Risks: money in the PDF must equal the on-screen figures: one shared `ReportResult` feeds both. CSV spreadsheet injection (above). Large export memory (stream rows). Currency mixing: report in base currency, include original currency column in CSV.

Slices: (a) CSV writer + replace Settings export + tests (S, also a bug fix); (b) `ReportSpec` and `run` with UI (M); (c) saved reports + backup (S); (d) year-end and PDF (M).

Constraints: no network; no entitlement; Plus candidate: builder, saved reports, PDF, year-end (`PlusFeature.advancedReports` exists). Basic CSV stays free.

---

## Feature 6. Net worth, manual investments and assets timeline

Already built: `Store.accountsTotalBase`, `debtsTotalBase`, `netWorthBase` (Double), `NetWorthCard` on Home (accounts and debts rows), `Account.accountType` includes `investment` (DB check allows checking, savings, cash, credit, wallet, investment), `Store.reconcile`, `Store.rates` and `currenciesMissingRate`, `CashFlowCard` (Charts usage).

Missing: assets that are not accounts (home, car, other), manual investment holdings, dated valuations, a net worth history (nothing stores past values, so a timeline cannot be reconstructed from transactions reliably), per-account "include in net worth", an `Account` with `credit` type counted twice with `Debt` (possible double count if a card is both an account and a debt).

Plan:
- Two new tables (migration `docs/migrations/2026-12-assets-valuations.sql`, flag `Assets.enabled = false`, mirroring `2026-12-lent-and-owed.sql`):
  - `assets(id uuid pk, user_id, name text 1..120, kind text check in ('property','vehicle','investment','crypto','cash_other','other'), currency text, include_in_net_worth boolean default true, archived boolean default false, created_at)`.
  - `asset_valuations(id uuid pk, user_id, asset_id fk on delete cascade, value_cents bigint check >= 0, valued_on date, note text <= 200, created_at, unique(asset_id, valued_on))`.
  - RLS identical to loans: enable and force, revoke anon, grant to authenticated, four owner policies per table with `user_id = (select auth.uid())`, valuation insert/update also checks the asset belongs to the same user (copy the `exists` pattern from `loan_repayments`). Rollback comment block at the bottom. User runs it; we do not.
- Net worth snapshots (the timeline): `net_worth_points` kept local first as `networth-<uid>.json` (`[NetWorthPoint(date: String, assetsCents: Int, debtsCents: Int)]`) appended at most once per day on app launch and after a reconcile or valuation, plus back-fill from valuations. Local first because it is derived data; if it must survive reinstall without a backup, add a third table `net_worth_snapshots(user_id, snapshot_on, assets_cents, debts_cents, unique(user_id, snapshot_on))` in the same migration. Decision for you: derived-and-local (recommended) or synced.
- Outbox: standard `queue("POST", "/rest/v1/assets", payload, upsert: true)` and `queue("POST", "/rest/v1/asset_valuations", ..., upsert: true)`; deleting an asset deletes valuations by cascade, queue only the asset DELETE. `RemoteSource` gets `fetchAssets()` and `fetchValuations()`; `Store.load` fetches only when `Assets.enabled`, exactly like loans (`applyLoans`, `Snapshot.loans` optional). `Snapshot` gets `assets: [Asset]?` and `valuations: [AssetValuation]?` optional (nil in old files, `snapshotVersion` stays 1 because decoding is optional).
- Backup: `Backup.assets`, `Backup.valuations` optional; `uploadBatches` appends `("/rest/v1/assets", ...)` then valuations, after `loans` pattern, only when enabled; local-mode union by id.
- Pure `NetWorth.swift`:
  ```swift
  enum NetWorth {
      struct Breakdown: Equatable { var cashCents, investmentsCents, otherAssetsCents, debtsCents: Int; var totalCents: Int { cashCents + investmentsCents + otherAssetsCents - debtsCents } }
      static func breakdown(accounts: [Account], debts: [Debt], assets: [Asset], valuations: [AssetValuation], convertCents: (Int, String) -> Int, excluding: Set<String>) -> Breakdown
      static func latestValueCents(_ asset: Asset, _ vals: [AssetValuation], asOf: String) -> Int?
      static func series(points: [NetWorthPoint], range: Range) -> [NetWorthPoint]   // downsample to <= 120 points (weekly or monthly) for charts
      static func change(points: [NetWorthPoint], days: Int) -> (cents: Int, percentX100: Int?)
  }
  ```
  Account type `credit` balances are treated as negative or excluded when a Debt with the same name exists (reuse `CardCycle.cardTransactions` name matching idea) to avoid a double count; test it.
- No market data, no network: investments are manual valuations only, labelled "valor manual". No price feed, no returns calculation beyond "change since last valuation".

UI: Home `NetWorthCard` gets a sparkline (existing `SpendSparkline` style) and taps to `NetWorthView` (new `ShellSheet.netWorth`, also More > Patrimonio): header total with change over 30 days, stacked breakdown, Charts line for 1M, 6M, 1Y, All, list of assets with "Actualizar valor" sheet (value and date), account include toggle. Empty state: "Agrega un activo para ver tu patrimonio completo." Accessibility: chart summary text ("Patrimonio subió X en 30 días"), toggles labelled, privacy mode masks values.

Tests: breakdown with mixed currencies and missing rate (counted 1 to 1 like today, warn), valuation lookup as of a date, back-dated valuation, series downsampling, change over 30 days with sparse data, double count avoidance, Codable and backup round trip, flag off means no fetch (mirror `LentAndOwed` tests, e.g. `SyncReliabilityTests` style fake `RemoteSource`).

Risks: a timeline with one point is empty (say so); stale valuations look like precision; mixed-currency timeline moves when rates change (store the base amounts in the point at the day's rates, accept that history does not revalue, and say it); `RemoteSource` protocol change requires updating the test fake.

Slices: (a) `NetWorth.breakdown` + local snapshots + timeline from accounts and debts only, no migration (M-small, ships value alone); (b) migration + assets + valuations + backup + UI (M); (c) sparkline on Home and Coach hooks (S).

Constraints: migration needs your approval and manual run; no network; no entitlement; Plus candidate: assets and timeline (`PlusFeature.netWorth`), today's value stays free.

---

## Feature 7. Shared views for households (personal, partner, shared)

Already built: `Household`, `HouseholdMember`, `SharedExpense`, `Settlement` and `household_settlements` (migration `202612200001_settle_up_payments.sql`, SettleUpPayments flag), `SettleUp.balances` (equal split, cents, deterministic leftover) and `payments`, `SharedView` (shared expenses UI), `Store.activeHouseholdId`, `selectHousehold`, `addSharedExpense`, RLS on households ("members read their households", "members add shared expenses", payer-only update and delete). Personal data is fully private to the user: `transactions` RLS is owner-only.

Missing: a label on the user's own accounts and transactions (personal, partner, shared); a household budget; dashboards filtered by label; reports "my share" (FEATURES.md item 12); non-equal splits. FEATURES.md notes a shared space holds expenses and balances only, no joint budget.

Plan, in two levels so the first needs no migration:
- Level 1, labels (no migration, private): `Scope` = `.personal`, `.partner`, `.shared`, stored locally as `scopes-<uid>.json`: `accountScope: [accountId: Scope]`, `txScope: [txId: Scope]` (only overrides; a transaction inherits its account's scope by default). Never uploaded, so it cannot leak to a partner. Backup optional `scopes`. Because `Tx` is `Codable` with `CodingKeys` mapped to the DB, do not add a field to `Tx` (would be encoded in `rows(transactions)` and rejected by PostgREST for an unknown column). Pure:
  ```swift
  enum Scope: String, Codable, CaseIterable { case personal, partner, shared }
  struct ScopeMap: Codable, Equatable { var accounts: [String: Scope]; var transactions: [String: Scope]
      func scope(of tx: Tx, accountId: String?) -> Scope }
  enum HouseholdView {
      static func filter(_ txs: [Tx], scope: Set<Scope>, map: ScopeMap, accounts: [Account]) -> [Tx]
      static func myShareCents(_ tx: Tx, shareBps: Int) -> Int        // shareBps 5000 = 50%; integer rounding, remainder to the payer
      static func householdTotals(...) -> Aggregates.Totals-like in cents
  }
  ```
  Filtering plugs into existing views by passing the filtered array: `ReportsView.periodTx`, Home aggregates, `TransactionsView` (add a scope chip row using `TypeChipBar` style). No change to `Aggregates`.
- Level 2, household budget and partner-visible data (migration needed): `household_budgets(id, household_id fk, category text, month date, planned_cents bigint, updated_by uuid, updated_at, unique(household_id, category, month))` with RLS "members read", "members write" using the membership `exists` check copied from `shared_expenses` policies, plus an optional `shared_expenses.split_bps jsonb` for non-equal shares only if decided. File `docs/migrations/2027-01-household-budgets.sql`, flag `HouseholdBudgets.enabled = false`. Outbox: `queue(... "/rest/v1/household_budgets", upsert: true)` with a composite conflict key (`on_conflict=household_id,category,month` as in `SupabaseClient.dedupedBudgetRows` for `budgets`); extend `nextBatch` dedupe for the new path. Backup: optional `householdBudgets`; `uploadBatches` only for owned households (same rule as shared expenses). Dashboard "Hogar": budget vs shared expenses by category from `SharedExpense` plus the user's `shared`-labelled transactions? No: personal transactions never auto-publish; to show them in the household, the user must add them as a shared expense (existing flow). Offer "Compartir este gasto con el hogar" action on a transaction that creates a `SharedExpense` (one explicit tap, confirm sheet explaining the partner will see merchant, amount and category).
- Privacy: the partner sees only `shared_expenses` and `household_budgets`, never personal rows. State this in the UI near the label picker. Removing a member must not delete shared history (settle-up already keeps leavers as participants).

UI: Accounts screen: scope picker per account (context menu and edit sheet). Transaction edit sheet (`EditTransactionSheet`) gets a scope picker. Home and Reports and Movimientos get a scope filter chip row (Todo, Personal, Pareja, Compartido). More > Espacio compartido (`SharedView`) gets a "Presupuesto del hogar" section when level 2 lands. Empty states: no household yet explains create or join (exists). Accessibility: chips with `.isSelected`, labels not color-only.

Tests: scope inheritance and override, filter combinations, share rounding (101 cents at 50% is 51 and 50 and the sum equals the total), backup round trip of `scopes`, flag off sends nothing, household budget upsert dedupe, RLS cannot be tested in Swift (include the SQL-level checks the user can run in the editor, like the earlier "ran the lent and owed SQL" verification query that lists tables, policies and grants).

Risks: confusing mental model ("is my partner seeing this?"), mitigated by copy and no auto-share; device-local labels do not follow the user to another device (say so, offer sync later via a `scope` column only if wanted, which needs migration and changes `Tx` coding); `Tx.accountName` is a label string, not an id, so scope by account maps by `Account.id` via `Store.account(forLabel:)` (fragile when names change; test rename).

Slices: (a) labels + filters, local (M); (b) "share this expense" action (S, no migration); (c) household budget + migration (M); (d) my-share report toggle (S).

Constraints: level 2 migration needs your approval and manual run; no network beyond existing Supabase; no entitlement; Plus candidate: labels, household budget (`PlusFeature.sharedGroups` exists; settle-up basics stay free).

---

## Feature 8. Debt payoff planner (snowball, avalanche) and loan calculator

Already built: `payoff(balance:apr:monthly:)` (Double, monthly compounding, caps 1200 months, nil if payment never covers interest), `PayoffSheet` (single debt, extra monthly slider, interest saved, months sooner), `monthsText`, `DebtsView`, `Debt` (apr, minimumCents, dueDay, closingDay), `DebtPayment`, `Store.payDebt`, `CardCycle.monthlyInterestCents` (cents, rounded), `Coach .debtRate`, `LoanReminders` (that is personal loans between people, not debts), `Envelope.swift`.

Missing: multi-debt strategies, a combined monthly budget, a payoff date and per-debt schedule, interest saved versus minimums-only across all debts, a standalone loan calculator (amortization for a new loan: principal, rate, term, payment; or payment to term), cents-exact math.

Plan: new pure `DebtPlanner.swift`, all `Int` cents, monthly step, interest each month = `balance * apr / 1200` rounded half away from zero to a cent (match `CardCycle.monthlyInterestCents` rounding via `Cents.clamped`).
```swift
enum DebtPlanner {
    enum Strategy: String, CaseIterable { case snowball, avalanche, custom }   // snowball: smallest balance first; avalanche: highest APR first; ties by name then id (deterministic)
    struct DebtInput: Equatable { let id: String; let name: String; let balanceCents: Int; let apr: Double; let minimumCents: Int }
    struct Step: Equatable { let month: Int; let debtId: String; let paymentCents: Int; let interestCents: Int; let balanceCents: Int }
    struct Plan: Equatable {
        var steps: [Step]; var months: Int; var totalInterestCents: Int; var totalPaidCents: Int
        var payoffOrder: [String]; var perDebtPayoffMonth: [String: Int]; var neverPaysOff: Bool
    }
    static func plan(_ debts: [DebtInput], monthlyBudgetCents: Int, strategy: Strategy, order: [String]? = nil) -> Plan
    /// Interest saved and months saved against paying only minimums (no rollover of freed payments).
    static func compare(_ debts: [DebtInput], monthlyBudgetCents: Int) -> (avalanche: Plan, snowball: Plan, minimumsOnly: Plan)
    static func payoffDate(months: Int, from: Date, calendar: Calendar) -> Date?
}
enum LoanCalculator {
    struct Schedule: Equatable { var paymentCents: Int; var totalInterestCents: Int; var months: Int; var rows: [Row] }
    static func payment(principalCents: Int, apr: Double, months: Int) -> Int          // standard annuity, 0% handled, last payment adjusts remainder
    static func months(principalCents: Int, apr: Double, paymentCents: Int) -> Int?    // nil if payment <= first month's interest
    static func schedule(principalCents: Int, apr: Double, months: Int) -> Schedule
}
```
Rules: budget must be at least the sum of minimums (otherwise the plan reports a shortfall and does not pretend); freed minimums roll to the next target (the point of snowball); last payment of a debt is `min(payment, balance + interest)`; 1200 month cap like the existing function, but report `neverPaysOff` instead of looping; different currencies converted to base once at the start (note the rate assumption). The old `payoff()` stays; `PayoffSheet` can call `DebtPlanner.plan` with one debt and be tested for parity within one cent per month (the old one is Double and does not round; document the small drift and update `PayoffSheet` only if tests agree, otherwise leave it).

UI: Debts page gets a "Plan de pago" card (hero: payoff date, total interest, interest saved versus minimums), opening `PayoffPlanView` (sheet): monthly budget stepper (defaults to sum of minimums plus a suggested extra), segmented Avalancha | Bola de nieve with a plain explanation of each, timeline Chart of total balance by month, per-debt payoff dates, "Exportar calendario" as CSV via Feature 5's writer. Loan calculator: More > Deudas > toolbar "Calculadora" sheet (inputs, payment result, schedule list). Never recommends taking a loan or gives advice; neutral copy. Empty state when there are no debts: only the calculator is offered. Accessibility: stepper with `accessibilityValue`, chart summary text.

Data: none stored (inputs are ephemeral; optional last budget in `UserDefaults`). Migration: no. Backup: no. Optionally the planned extra payment becomes a `RecurringItem` through the existing `saveRecurring`.

Tests: golden schedules computed by hand for a 2-debt case (avalanche vs snowball totals differ in the expected direction), 0% APR, payment equal to interest returns `neverPaysOff`, minimum only, rounding of cents sums (total paid equals total principal plus interest to the cent), tie-breaking determinism, last payment adjust, annuity formula against known values (e.g., principal 1,000,000 cents at 12% over 12 months gives 88,849 cents payment, verify at implementation), currency conversion once, long 1200 month cap.

Risks: rounding drift across months (use integer balances, no Double balances), user confusion between debts and "money lent and owed" (keep separate screens), credit card interest compounding differs by issuer (say "estimado"), minimums that change as balance falls (card minimums are often a percent; first slice keeps fixed minimums, documented shortcut).

Slices: (a) `DebtPlanner.plan` + tests (M); (b) plan UI on Debts (S); (c) `LoanCalculator` + UI (S); (d) CSV export (S, after Feature 5a).

Constraints: no migration, network or entitlement; Plus candidate: multi-debt comparison (`PlusFeature.debtPlanner`), single-debt simulator stays free.

---

## Feature 9. Smart categorization (rules, learning, bulk edit, split)

Already built: `TxRule` (`merchantContains`, `category`, `accountName?`, `tags?`) with `Store.addRule`/`deleteRule`, `RuleSheet`, rules list in Settings (`App.swift`); applied in `Store.addTransaction` and import (`rules.first(where:)` substring, case-insensitive); `Learner.suggest` (exact merchant match wins, else token vote with at least 2 supporting entries and 60 percent), used by `AddTransactionSheet`, `SmartEntry`, receipt scan; `Catalog` categories and `Catalog.frequent`; `Tx.reviewed` and `toggleReviewed`; `EditTransactionSheet`; `Tx.splits` with a two-way split UI in `AddTransactionSheet`; `transaction_rules` table.

Missing: rule matching options (starts with, regex-free "contains any of", amount range, account, income vs expense), priority and conflict visibility, "apply to existing" with preview, learning from corrections (nothing records that the user changed a category; `Learner` only reads history, so a correction does change the future vote, but needs two corrections to win), a review inbox, multi-select bulk edit in `TransactionsView`, split editing on an existing transaction, more than 2 splits, splits in aggregates (hazard 1).

Plan:
- Splits first, because they corrupt reports today. Model: keep `Split(category, amount: Double)` for storage compatibility (DB column `splits jsonb` array and old data). Add pure helpers in new `SplitMath.swift`:
  ```swift
  extension Tx {
      /// (category, cents) parts that sum exactly to abs(amountCents); no splits means one part. Falls back to one part when stored splits do not sum to the total within 1 cent.
      var parts: [(category: String, cents: Int)] { get }
  }
  enum SplitMath {
      static func validate(totalCents: Int, parts: [Int]) -> Bool
      static func evenSplit(totalCents: Int, ways: Int) -> [Int]       // remainder cents to the first parts
  }
  ```
  Then `Aggregates.spentByCategory`, `spent(in:monthPrefix:)`, `monthlyTotals` (category-independent, unchanged) and Coach/ChatData callers use `parts` for the category dimension only. Add a characterization test first (`MoneyCharacterizationTests` has 655 lines of precedent) that pins current outputs for transactions without splits so nothing moves, then tests that a split of 1,000 into 600 Food and 400 Home lands 600 and 400. Split edit UI: `EditTransactionSheet` gets "Dividir" with N rows, live remaining-to-assign, cannot save unless parts sum to the total (this is the existing quiet failure to prevent).
- Rules upgrade, backward compatible: add optional fields to `TxRule` (`matchKind`, `minCents`, `maxCents`, `appliesTo` "expense|income|any", `priority`). Optional, `Codable` with `decodeIfPresent` via CodingKeys; DB needs columns, so either (a) migration `docs/migrations/2027-01-rule-conditions.sql` adding nullable columns to `transaction_rules` (`alter table ... add column if not exists`, no RLS change since the table keeps its policies), or (b) keep the new conditions out of the table and store them in a local sidecar keyed by rule id. Recommended: (a), it is a small additive migration; until it is run, the new fields are never sent (flag `RuleConditions.enabled = false`, payload omits the keys, same as the loans pattern). Decision for you.
  ```swift
  enum RuleEngine {
      struct Match: Equatable { let rule: TxRule; let reason: String }
      static func firstMatch(merchant: String, cents: Int, account: String, rules: [TxRule]) -> Match?      // priority desc, then most specific (longest merchantContains), then id
      static func preview(rules: [TxRule], over txs: [Tx]) -> [(Tx, newCategory: String)]               // what a retro-apply would change, only where category differs
      static func conflicts(_ rules: [TxRule]) -> [(TxRule, TxRule)]                                     // same merchant text, different category
  }
  ```
  `Store.addTransaction` and import call `RuleEngine.firstMatch` instead of `rules.first(where:)`. Order change risk: today the first rule in array order wins; the new order must keep that result for existing data where there are no priorities (tie break by array order, then specificity; characterization test).
- Learning from corrections: when the user edits a category in `EditTransactionSheet` (`Store.updateTransaction`), call `CorrectionLog.record(merchant, from, to)` stored locally (`corrections-<uid>.json`, capped to 500, in `Backup` as optional). `Learner.suggest` gets an optional `corrections` parameter that weighs a correction 3 and so wins after one correction. After the second correction for the same merchant to the same category, offer a chip "¿Crear regla para X?" (one tap creates a `TxRule`). Show provenance per suggestion: regla, aprendido, historial (FEATURES: "show whether a category came from a rule or learning").
- Top two guesses: extend `Learner` with `suggestTop(2)` returning `[Suggestion]` (NEXT_LEVEL item 5), shown as two chips under the category field.
- Bulk edit: `TransactionsView` gets a Select mode (toolbar "Seleccionar"), multi-select with a bottom bar: Categoría, Etiquetas, Marcar revisado, Eliminar (confirm). `Store.bulkUpdate(ids:, category:, tags:, reviewed:)` mutates locally once and queues one PATCH per row, which `nextBatch` merges only for identical paths, so rows each need a `PATCH ...?id=eq.x`. For 500 selected rows prefer a single `PATCH ...?id=in.(a,b,c)` for category or reviewed (PostgREST supports `in`); chunk to 100 ids per request to keep URLs short. Undo: keep the previous values in memory for one "Deshacer" toast (reusing the `Haptics` and toast pattern).
- Review inbox: "Por revisar" count already computed in `WeekReview.Review.toReview`; add a screen listing `reviewed == false` with swipe to confirm and the two-guess chips.

UI entry points: Movimientos (Select, filter chip "Por revisar"), Settings rules list gains priority drag handles and "Aplicar a existentes" with a preview sheet showing count and a sample, `AddTransactionSheet` and `EditTransactionSheet` chips. Accessibility: selection state announced, bulk bar buttons 44 pt, swipe actions have button equivalents.

Data and migration: splits need none (column exists). Rules conditions: optional additive migration. Corrections: local. Backup: `rules` already included, add `corrections` optional; `TxRule` new fields decode as nil from old files.

Tests: split math and aggregate integration, rule priority/specificity/tie determinism, retro-apply preview does not touch rows whose category already matches or that the user manually set after the fact (need a rule: never override a category the user edited by hand; track `userEdited` ids in the corrections log), learner with corrections, bulk edit local state and generated outbox ops, URL chunking of `in.(...)`, large selection performance (10k rows regex-free matching, O(rules x txs) preview must stay under a second: precompute lowercase merchants once).

Risks: retro-apply silently re-categorizing history changes past reports and budgets (always preview, confirm, offer undo); splits that do not sum; Double `Split.amount` vs cents (convert with `Cents.from` and compare in cents, never `==` on Double); rule ordering regressions.

Slices: (a) `Tx.parts` + aggregates fix + characterization tests (M, highest value, a bug fix); (b) split editor (S); (c) `RuleEngine` + priority without schema (S); (d) corrections + two guesses + provenance (M); (e) bulk edit (M); (f) rule conditions + migration (S, after approval).

Constraints: no network; no entitlement; Plus candidate: unlimited rules (`PlusFeature.extraRules` exists; proposal: 20 free), bulk edit and more than two splits.

---

## Feature 10. Receipts: attach, keep, search, unlimited history

Already built: `ReceiptScanner.lines(from:)` (Vision `VNRecognizeTextRequest`, es-ES and en-US, on device, detached task), `ReceiptParser.parse` (merchant, total cents, date; skips labels, handles `tax` and `itbis` as non-total), `AddTransactionSheet.scanReceipt` (PhotosPicker, fills the form, then the image is dropped), `PhotosUI` usage for goals (`Goal.photoUrl` base64, a pattern not to copy), `.completeFileProtection` writes in `Persistence`, `RestoreSafety` (pre-restore copy in Application Support), `PrivacyInfo.xcprivacy`, backup export through `ShareLink`.

Missing: keeping the photo, a link from transaction to image, a viewer, search by receipt text, delete lifecycle, backup policy, storage accounting.

Plan: local only, no migration, no network.
- Storage: `Application Support/Receipts/<uid>/<receiptId>.jpg` (HEIC to JPEG at quality 0.7, long edge 1600 px, typical 150 to 400 KB) via a new `ReceiptStore` (static, like `Persistence`), written with `.atomic` and `.completeFileProtection`. Thumbnails (long edge 200) in the same folder as `<id>.thumb.jpg`, generated once. Never store base64 in rows.
- Index: `receipts-<uid>.json`: `[ReceiptRef(id, txId, addedAt, bytes, ocrText: String, sha256: String)]`. `ocrText` holds the recognised lines (already produced by `ReceiptScanner.lines`) lowercased and diacritic-folded for search, capped at 2 KB. It is a file, so it is local-only data and appears in "Erase local data" (`Store.eraseLocal`, `Persistence.clear` extended to remove the folder). Sign-out wipe path (`signOutAll`) must also remove it; test both.
- `Tx` gets no new field (it is mirrored to the DB). The link is `ReceiptRef.txId`. Transactions created with `Store.addTransaction` get a client id up front (it generates `UUID().uuidString`); the receipt is attached after save by id. Demo mode: do not persist receipts.
- Pure `ReceiptIndex`:
  ```swift
  struct ReceiptRef: Codable, Identifiable, Hashable { let id: String; var txId: String; let addedAt: String; let bytes: Int; let ocrText: String; let sha256: String }
  enum ReceiptIndex {
      static func search(_ query: String, refs: [ReceiptRef], txs: [Tx]) -> [Tx]    // merchant, note and OCR text; folded, token AND
      static func orphans(refs: [ReceiptRef], txs: [Tx]) -> [ReceiptRef]           // transaction deleted
      static func totalBytes(_ refs: [ReceiptRef]) -> Int
      static func duplicate(of sha: String, refs: [ReceiptRef]) -> ReceiptRef?
  }
  ```
- Lifecycle: `Store.deleteTransaction` removes its receipt files; orphan sweep on launch; storage screen in Settings shows count and size and "Borrar recibos de más de N años" (user choice, never automatic).
- Backup decision (needs you): (A) default recommended: JSON backup contains only `ReceiptRef` metadata (no images) so backups stay small, and receipts are covered by the user's iPhone backup (Application Support is included in iCloud and Finder device backups by default). A restore on a new phone from the JSON alone loses the photos but keeps the text. (B) "Include receipt photos" toggle writes a second file `Cuadra-recibos-<date>.cuadrareceipts`, a `FileWrapper` directory package shared via `ShareLink`, no third-party zip needed, not part of the JSON. (C) embed base64 in the JSON: rejected (a 300 KB photo times 1,000 receipts is hundreds of MB, and `JSONEncoder` memory spikes). Also decide `isExcludedFromBackup` (exclude to keep the user's iCloud quota small) or not; default recommended: not excluded, because losing receipts on a phone swap is worse than a few MB.
- Search: Movimientos search field extends to `ReceiptIndex.search`; a "Con recibo" filter chip; the transaction row shows a paperclip icon with `accessibilityLabel`.
- Unlimited-history behavior: transactions never expire. If Plus later limits anything, limit stored photos (e.g., a count), never transaction history, and never delete existing receipts when a user falls out of Plus: existing receipts stay viewable, only adding new ones is limited. This is a proposal, not coded.
- Tax lines: `ReceiptParser` already ignores `tax`/`itbis` for the total; a generic tax-amount extraction was in NEXT_LEVEL item 6; optional slice, not required here.

UI: `AddTransactionSheet` after a scan shows "Guardar foto del recibo" toggle (default on only after an explicit first-time prompt explaining local storage and size). `EditTransactionSheet` and a transaction detail show a thumbnail, tap to view full screen with share and delete. Empty state in the storage screen. Accessibility: images get a label ("Recibo de {merchant}, {date}"), zoomable viewer, delete confirm.

Camera: scanning uses `PhotosPicker` (no camera permission). Adding camera capture needs `NSCameraUsageDescription` in `project.yml` (an Info.plist change, not an entitlement) and `VNDocumentCameraViewController` (system, no SDK); treat as an optional slice and ask first.

Tests: save, load, thumbnail, delete with transaction, orphan sweep, sign-out and erase remove files (use a temp directory injected into `ReceiptStore` like `backupFile(to:)`), search folding (`Cafetería` finds `cafeteria`), duplicate by hash, backup JSON contains refs not bytes, restore merges refs by id, size accounting, files written with `completeFileProtection` (assert attribute when the platform exposes it, else skip with a comment), no network symbols (grep test not needed).

Risks: storage growth (cap long edge and quality, show usage); privacy (receipts show personal data: file protection, hidden from screenshots? use `.privacy(privateMode)` on thumbnails and require Face ID lock state like the app lock); orphans after restore; HEIC decode of large photos memory (downsample with `CGImageSourceCreateThumbnailAtIndex`, not full `UIImage`); Vision text accuracy (search is best effort).

Slices: (a) `ReceiptStore` + `ReceiptRef` + attach on scan + viewer (M); (b) search and filter chip (S); (c) cleanup, storage screen, wipe paths (S); (d) backup option B (S, after your decision); (e) camera capture (S, after approval of the usage string).

Constraints: no network, no entitlement, no migration; Plus candidate: keeping photos (`PlusFeature.receiptScan` exists), scan-to-fill stays free.

---

## 11. Build order and dependencies

Dependency logic: fix the shared money primitives first (splits, CSV, cents converter), then pure forecasting and planners, then features that need state, then anything with a migration last so approval does not block the rest.

0. Shared prep (S): `convertCents` helper next to `Store.converted`; `Tx.parts` and the aggregates fix (Feature 9a); RFC 4180 CSV writer (Feature 5a). These are bug fixes on their own.
1. Feature 8 Debt planner (pure, no deps, no migration, immediate user value).
2. Feature 4 Forecast (pure; needs `convertCents`; reuses `CardCycle` and `BillCalendar`).
3. Feature 9 Smart categorization slices b to e (needs 0).
4. Feature 3 Subscriptions upgrade (local prefs; wants the CSV and notification patterns; benefits from forecast events).
5. Feature 5 Reports builder, year-end, PDF (needs `Tx.parts` and CSV writer).
6. Feature 10 Receipts (independent; needs the sign-out wipe path; do after 5 so exports can reference it).
7. Feature 2 Ask Cuadra (last of the local group: its tools wrap the outputs of 3, 4, 6a and 8, and the parser gets richer as they land; the base fallback (slice a) can ship early because it needs none of them).
8. Feature 6 Net worth (slice a local, no migration; slice b needs the migration).
9. Feature 7 Household shared views (slices a, b local; slice c needs a migration).
10. Feature 1 Bank sync: memo only, no build.

Migrations to request, all optional and gated behind flags defaulting to false: assets and valuations (6b), household budgets (7c), rule conditions (9f), subscription prefs sync (3, only if you want multi-device). Each goes to `docs/migrations/` with a rollback block, you run it, then the flag flips (same procedure you used for lent and owed, including the read-only verification query listing tables, RLS on and forced, grants and policies).

## 12. Open decisions for you

1. Feature 1: target markets and willingness to add a backend and change the privacy label. Default: no bank sync now.
2. Backup format for receipts: A (metadata only), B (separate package), or neither; exclude receipts from iCloud device backup or not.
3. Device-local only versus synced for subscription prefs, scopes and net worth snapshots (local avoids migrations; sync needs tables).
4. Approve any of the four optional migrations, and when you will run them.
5. Rule conditions: additive columns on `transaction_rules` (recommended) or local sidecar.
6. Forecast: which account types count (default checking, cash, wallet) and whether savings are included.
7. Household: confirm personal labels never upload and nothing auto-shares; confirm "Compartir este gasto" as the only path to the partner.
8. Free versus Plus split in section 2 (proposal only, flag stays false), and the 20-rule free cap.
9. Optional camera capture and its `NSCameraUsageDescription` (Info.plist, no entitlement).
10. The `nextDate` fix changes one expected date in `SubscriptionDetectorTests` (2027-01-04 becomes 2027-01-05): approve the behaviour change.

## 13. Competitor facts

Verified by WebSearch on 2026-12-20 (secondary summaries of the sources named; re-check before quoting publicly):
- Mobills Premium: App Store listing and support pages describe unlimited accounts and cards, budgets, goals, import and export, custom graphs and reports, filters by category and tag, cloud sync; the free plan syncs once a day. Prices conflict across sources (BRL 42.90 a month and BRL 199.90 a year in one review, BRL 99.90 a year in another), trial 30 days in one and 7 days in another: treat prices as unverified. Sources: apps.apple.com/app/id921838244, mobills.zendesk.com help center.
- Monarch: USD 14.99 a month or 99.99 a year core, USD 199.99 a year Plus tier with forecasting and detailed investment tracking, 7-day trial; core includes net worth, investments view, household access, AI assistant (reviews: CNBC, Experian, Penny Hoarder, monarchmoney.com/pricing).
- GoCardless Bank Account Data: pricing page lists a free plan of 50 requisitions a month and GBP 0.25 pay-as-you-go; secondary sources report new signups disabled, no official announcement found.
- Plaid: pay-as-you-go listed at USD 0 a month, billed per product (plaid.com/pricing).
- Belvo: plans page is contact sales; a directory listing shows a USD 1,000 a month launch tier (unconfirmed).

Not verified in this pass (do not quote): YNAB, Copilot, Rocket Money, Goodbudget and Spendee prices and feature lists; Pluggy pricing; Teller and Mono coverage and pricing; any per-country coverage claims for Plaid or Belvo (including the Dominican Republic). `PLUS_PROPOSAL.md` already marks its YNAB, Monarch and Copilot rows as unverified; the Monarch figures above supersede its "about USD 15 a month or 100 a year" with sources.
